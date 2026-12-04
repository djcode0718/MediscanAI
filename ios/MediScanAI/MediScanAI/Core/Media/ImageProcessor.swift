import UIKit
import SwiftUI
import PhotosUI

// MARK: - Image Processing Errors

public enum ImageProcessingError: LocalizedError, Equatable {
    case invalidImageData
    case emptyImage
    case imageTooLarge(Int)
    case compressionFailed
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "The selected or captured image data is invalid or corrupt."
        case .emptyImage:
            return "The image contains no data or has zero dimensions."
        case .imageTooLarge(let bytes):
            let mb = Double(bytes) / (1024.0 * 1024.0)
            return String(format: "Image size (%.1f MB) exceeds the 10 MB maximum upload limit.", mb)
        case .compressionFailed:
            return "Failed to compress the image for secure upload."
        case .decodingFailed:
            return "Failed to decode the selected photo from the photo library."
        }
    }
}

// MARK: - Processed Image Result

public struct ProcessedImage: Equatable, Sendable {
    public let image: UIImage
    public let jpegData: Data
    public let byteSize: Int
    public let width: Int
    public let height: Int

    public init(
        image: UIImage,
        jpegData: Data,
        byteSize: Int,
        width: Int,
        height: Int
    ) {
        self.image = image
        self.jpegData = jpegData
        self.byteSize = byteSize
        self.width = width
        self.height = height
    }
}

// MARK: - Image Processor

public enum ImageProcessor {
    public static let maxDimension: CGFloat = 2048.0
    public static let maxUploadBytes: Int = 10 * 1024 * 1024 // 10 MB backend limit
    public static let defaultQuality: CGFloat = 0.85
    public static let minDataBytes: Int = 8

    /// Processes an input UIImage: normalizes orientation, downscales if > 2048px,
    /// and compresses to JPEG adhering to the 10 MB payload ceiling.
    public static func process(
        image: UIImage,
        targetQuality: CGFloat = defaultQuality
    ) throws -> ProcessedImage {
        guard image.size.width > 0 && image.size.height > 0 else {
            throw ImageProcessingError.emptyImage
        }

        // 1. Normalize orientation so bitmap matches display
        let orientedImage = fixOrientation(of: image)

        // 2. Downscale if dimensions exceed maxDimension
        let scaledImage = downscaleIfNeeded(image: orientedImage, maxDimension: maxDimension)

        // 3. Compress to JPEG
        var currentQuality = targetQuality
        var jpegData = scaledImage.jpegData(compressionQuality: currentQuality)

        // Adaptive compression if file exceeds 10 MB
        while let data = jpegData, data.count > maxUploadBytes && currentQuality > 0.35 {
            currentQuality -= 0.15
            jpegData = scaledImage.jpegData(compressionQuality: currentQuality)
        }

        guard let finalData = jpegData, finalData.count >= minDataBytes else {
            throw ImageProcessingError.compressionFailed
        }

        if finalData.count > maxUploadBytes {
            throw ImageProcessingError.imageTooLarge(finalData.count)
        }

        return ProcessedImage(
            image: scaledImage,
            jpegData: finalData,
            byteSize: finalData.count,
            width: Int(scaledImage.size.width),
            height: Int(scaledImage.size.height)
        )
    }

    /// Decodes raw image data, normalizes, scales, and prepares for upload.
    public static func process(data: Data) throws -> ProcessedImage {
        guard data.count >= minDataBytes else {
            throw ImageProcessingError.invalidImageData
        }
        guard let image = UIImage(data: data) else {
            throw ImageProcessingError.invalidImageData
        }
        return try process(image: image)
    }

    /// Normalizes UIImage orientation to `.up` using UIGraphicsImageRenderer.
    public static func fixOrientation(of image: UIImage) -> UIImage {
        if image.imageOrientation == .up {
            return image
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)

        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// Downscales image to fit within maxDimension bounding box while preserving aspect ratio.
    public static func downscaleIfNeeded(image: UIImage, maxDimension: CGFloat) -> UIImage {
        let width = image.size.width
        let height = image.size.height

        guard width > maxDimension || height > maxDimension else {
            return image
        }

        let scaleFactor = min(maxDimension / width, maxDimension / height)
        let targetSize = CGSize(
            width: floor(width * scaleFactor),
            height: floor(height * scaleFactor)
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)

        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    /// Loads image data from a SwiftUI PhotosPickerItem and processes it.
    @MainActor
    public static func loadFromPickerItem(_ item: PhotosPickerItem) async throws -> ProcessedImage {
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw ImageProcessingError.decodingFailed
        }
        return try process(data: data)
    }
}
