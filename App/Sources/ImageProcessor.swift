import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ProcessedImage: Sendable {
    let data: Data
    let fileExtension: String
}

enum ImageProcessingError: Error, Sendable {
    case unreadable
    case tooLarge
    case encodeFailed
}

enum ImageProcessor {
    static func downscale(_ data: Data, maxPixel: Int = 1_600) throws -> ProcessedImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ImageProcessingError.unreadable
        }

        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int {
            if width <= 0 || height <= 0 || Int64(width) * Int64(height) > 60_000_000 {
                throw ImageProcessingError.tooLarge
            }
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageProcessingError.unreadable
        }

        let hasAlpha = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyHasAlpha] as? Bool ?? false
        let outputType = hasAlpha ? UTType.png.identifier : UTType.jpeg.identifier
        let destinationData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            destinationData as CFMutableData,
            outputType as CFString,
            1,
            nil
        ) else {
            throw ImageProcessingError.encodeFailed
        }

        if hasAlpha {
            CGImageDestinationAddImage(destination, thumbnail, nil)
        } else {
            let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.72]
            CGImageDestinationAddImage(destination, thumbnail, properties as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessingError.encodeFailed
        }

        return ProcessedImage(
            data: destinationData as Data,
            fileExtension: hasAlpha ? "png" : "jpg"
        )
    }
}
