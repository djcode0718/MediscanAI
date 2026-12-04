# tests/api/test_transcribe_api.py
import pytest
from io import BytesIO
from unittest.mock import patch, MagicMock
from backend.models.analysis import Analysis
from backend.main import transcribe_slot_manager


class TestTranscribeAPI:
    """API tests for POST /api/transcribe endpoint."""

    @pytest.fixture
    def valid_m4a_bytes(self):
        # Header with 'ftyp' at index 4-7, total length > 4 bytes
        return b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom" + (b"\x00" * 100)

    @pytest.fixture
    def valid_wav_bytes(self):
        # Header with 'RIFF' at 0-3 and 'WAVE' at 8-11
        return b"RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00" + (b"\x00" * 100)

    def test_transcribe_unauthenticated_rejected(self, client, valid_m4a_bytes):
        """Unauthenticated requests must be rejected with 401."""
        res = client.post(
            "/api/transcribe",
            files={"file": ("test.m4a", BytesIO(valid_m4a_bytes), "audio/m4a")}
        )
        assert res.status_code == 401

    def test_transcribe_missing_file_rejected(self, client, auth_headers):
        """Requests without audio file must be rejected with 400."""
        res = client.post(
            "/api/transcribe",
            headers=auth_headers
        )
        assert res.status_code == 400
        assert "Audio file is required" in res.json()["detail"]

    def test_transcribe_invalid_extension_rejected(self, client, auth_headers):
        """Disallowed extensions must return 400."""
        res = client.post(
            "/api/transcribe",
            files={"file": ("notes.txt", BytesIO(b"Hello world"), "text/plain")},
            headers=auth_headers
        )
        assert res.status_code == 400
        assert "Unsupported audio format" in res.json()["detail"]

    def test_transcribe_invalid_magic_bytes_rejected(self, client, auth_headers):
        """Files with valid extension but corrupt/invalid magic bytes must return 400."""
        corrupt_bytes = b"NOT_REAL_AUDIO_BYTES_HEADER"
        res = client.post(
            "/api/transcribe",
            files={"file": ("recording.m4a", BytesIO(corrupt_bytes), "audio/m4a")},
            headers=auth_headers
        )
        assert res.status_code == 400
        assert "Invalid audio file signature" in res.json()["detail"]

    def test_transcribe_empty_file_rejected(self, client, auth_headers):
        """Files smaller than 4 bytes must return 400."""
        res = client.post(
            "/api/transcribe",
            files={"file": ("empty.m4a", BytesIO(b"ab"), "audio/m4a")},
            headers=auth_headers
        )
        assert res.status_code == 400
        assert "Audio file is empty or corrupted" in res.json()["detail"]

    def test_transcribe_oversized_audio_rejected(self, client, auth_headers):
        """Files exceeding 25MB limit must return 400."""
        large_bytes = b"\x00\x00\x00\x1cftypM4A " + (b"\x00" * (26 * 1024 * 1024))
        res = client.post(
            "/api/transcribe",
            files={"file": ("large.m4a", BytesIO(large_bytes), "audio/m4a")},
            headers=auth_headers
        )
        assert res.status_code == 400
        assert "exceeds maximum limit" in res.json()["detail"]

    def test_transcribe_success_with_meta(self, client, auth_headers, valid_m4a_bytes):
        """Successful transcription returns text, language, duration_ms, and inference_ms."""
        mock_transcriber = MagicMock()
        mock_transcriber.transcribe_with_meta.return_value = {
            "text": "Severe headache and mild dizziness for two days",
            "language": "en",
            "duration_ms": 3500,
            "inference_ms": 180
        }

        with patch("backend.main.get_transcriber", return_value=mock_transcriber):
            res = client.post(
                "/api/transcribe",
                files={"file": ("voice_note.m4a", BytesIO(valid_m4a_bytes), "audio/m4a")},
                headers=auth_headers
            )
            assert res.status_code == 200
            data = res.json()
            assert data["text"] == "Severe headache and mild dizziness for two days"
            assert data["language"] == "en"
            assert data["duration_ms"] == 3500
            assert data["inference_ms"] == 180
            assert transcribe_slot_manager.active_slots == 0

    def test_transcribe_concurrency_saturation_503(self, client, auth_headers, valid_m4a_bytes):
        """When transcription slots are saturated, returns 503 with Retry-After header."""
        transcribe_slot_manager.try_acquire()
        transcribe_slot_manager.try_acquire()
        assert transcribe_slot_manager.available_slots == 0

        try:
            res = client.post(
                "/api/transcribe",
                files={"file": ("burst.m4a", BytesIO(valid_m4a_bytes), "audio/m4a")},
                headers=auth_headers
            )
            assert res.status_code == 503
            assert "maximum concurrent audio transcriptions" in res.json()["detail"]
            assert "retry-after" in res.headers
        finally:
            transcribe_slot_manager.release()
            transcribe_slot_manager.release()
            assert transcribe_slot_manager.available_slots == 2

    def test_transcribe_does_not_create_analysis_record(self, client, auth_headers, db_session, valid_m4a_bytes):
        """Transcribe endpoint must strictly not create an Analysis database record."""
        count_before = db_session.query(Analysis).count()

        mock_transcriber = MagicMock()
        mock_transcriber.transcribe_with_meta.return_value = {
            "text": "Testing voice symptom transcription",
            "language": "en",
            "duration_ms": 2000,
            "inference_ms": 120
        }

        with patch("backend.main.get_transcriber", return_value=mock_transcriber):
            res = client.post(
                "/api/transcribe",
                files={"audio": ("voice.wav", BytesIO(valid_m4a_bytes), "audio/wav")},
                headers=auth_headers
            )
            assert res.status_code == 200

        count_after = db_session.query(Analysis).count()
        assert count_after == count_before

    @pytest.mark.asyncio
    async def test_transcribe_cancellation_preserves_slot_until_worker_thread_completes(
        self, db_session, test_user, valid_m4a_bytes
    ):
        """
        Verify that cancelling an active transcription request does NOT prematurely
        release the concurrency slot while the worker thread is still executing,
        and does NOT delete the temporary audio file while inference is reading it.
        """
        import asyncio
        import time
        import os
        import threading
        from starlette.datastructures import UploadFile
        from unittest.mock import MagicMock, patch
        from backend.main import transcribe_audio, transcribe_slot_manager

        worker_started = threading.Event()
        worker_should_finish = threading.Event()
        worker_file_existed = []

        def slow_transcribe(path):
            worker_started.set()
            # Verify file exists when worker runs
            worker_file_existed.append(os.path.exists(path))
            worker_should_finish.wait(timeout=2.0)
            worker_file_existed.append(os.path.exists(path))
            return {"text": "Delayed transcript", "language": "en", "duration_ms": 1000, "inference_ms": 100}

        mock_transcriber = MagicMock()
        mock_transcriber.transcribe_with_meta.side_effect = slow_transcribe

        mock_request = MagicMock()
        mock_request.client.host = "127.0.0.1"
        mock_request.headers = {}

        upload = UploadFile(
            file=BytesIO(valid_m4a_bytes),
            filename="test_cancel.m4a"
        )

        with patch("backend.main.get_transcriber", return_value=mock_transcriber):
            task = asyncio.create_task(
                transcribe_audio(
                    request=mock_request,
                    file=upload,
                    current_user=test_user,
                    db=db_session
                )
            )

            # Wait until worker thread starts and enters slow_transcribe
            await asyncio.to_thread(worker_started.wait, 2.0)
            assert worker_started.is_set()

            # Now cancel the outer asyncio task (simulating client disconnect/timeout)
            task.cancel()
            try:
                await task
            except asyncio.CancelledError:
                pass

            # CRITICAL ASSERTION: Slot must still be occupied while worker thread runs
            assert transcribe_slot_manager.active_slots == 1

            # Signal worker thread to finish
            worker_should_finish.set()

            # Wait for worker thread to exit
            await asyncio.sleep(0.1)

            # Slot is safely released ONLY after worker thread finishes
            assert transcribe_slot_manager.active_slots == 0
            assert all(worker_file_existed)
