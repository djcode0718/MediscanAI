import XCTest

// MARK: - Scan Flow UI Tests (Phase 7 Camera, Inspection & OCR Pipeline)

final class ScanUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchAuthenticatedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append("-UITest_AuthenticatedUser")
        app.launch()
        return app
    }

    func testScanTabDirectNavigationAndControls() {
        let app = launchAuthenticatedApp()

        let scanTab = app.tabBars.buttons["Scan"]
        XCTAssertTrue(scanTab.waitForExistence(timeout: 5.0), "Scan tab button should exist in tab bar.")
        scanTab.tap()

        let scanTitle = app.staticTexts["Medicine Scan"]
        XCTAssertTrue(scanTitle.waitForExistence(timeout: 5.0), "Medicine Scan header should appear when tapping Scan tab.")

        let shutter = app.buttons["ShutterCaptureButton"]
        let captureButton = shutter.exists ? shutter : app.buttons["Capture Photo"]
        XCTAssertTrue(captureButton.waitForExistence(timeout: 5.0), "Shutter capture button should be visible.")

        let flash = app.buttons["FlashModeButton"]
        let flashButton = flash.exists ? flash : app.buttons["Flash Mode"]
        XCTAssertTrue(flashButton.exists, "Flash mode button should be visible.")

        let torch = app.buttons["TorchToggleButton"]
        let torchButton = torch.exists ? torch : app.buttons["Torch Light"]
        XCTAssertTrue(torchButton.exists, "Torch toggle button should be visible.")
    }

    func testHomeHeroCardNavigatesToScanView() {
        let app = launchAuthenticatedApp()

        let scanHero = app.buttons["Home_ScanMedicineCard"]
        XCTAssertTrue(scanHero.waitForExistence(timeout: 5.0), "Scan Medicine hero card should exist on Home screen.")
        scanHero.tap()

        let scanTitle = app.staticTexts["Medicine Scan"]
        XCTAssertTrue(scanTitle.waitForExistence(timeout: 5.0), "Medicine Scan header should appear after tapping Home hero scan card.")
    }

    func testFlashAndTorchInteractions() {
        let app = launchAuthenticatedApp()

        let scanTab = app.tabBars.buttons["Scan"]
        XCTAssertTrue(scanTab.waitForExistence(timeout: 5.0))
        scanTab.tap()

        let flash = app.buttons["FlashModeButton"]
        let flashButton = flash.exists ? flash : app.buttons["Flash Mode"]
        XCTAssertTrue(flashButton.waitForExistence(timeout: 5.0))
        flashButton.tap()

        let torch = app.buttons["TorchToggleButton"]
        let torchButton = torch.exists ? torch : app.buttons["Torch Light"]
        XCTAssertTrue(torchButton.exists)
        torchButton.tap()
    }
}
