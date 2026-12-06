import CoreText
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum RunExport {
    static let dpi = 300
    static let pageSize = CGSize(width: 2550, height: 3300)

    private static let margin: CGFloat = 45
    private static let gutter: CGFloat = 30
    private static let tileSize = CGSize(
        width: (pageSize.width - 2 * margin - 2 * gutter) / 3,
        height: (pageSize.height - 2 * margin - 2 * gutter) / 3
    )

    static func makeDocument(map: UIImage, directions: String) throws -> URL {
        let mapGrid = try autoreleasepool { try gridPNG(for: map) }
        let directionsGrid = try autoreleasepool {
            let tile = try directionsPNG(directions)
            guard let image = UIImage(data: tile) else { throw ExportError.invalidImage }
            return try gridPNG(for: image)
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = directory.appendingPathComponent("Grid My Run.docx")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try WordDocument.write(mapGrid: mapGrid, directionsGrid: directionsGrid, to: file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    static func gridPNG(for image: UIImage) throws -> Data {
        guard image.size.width > 0, image.size.height > 0 else { throw ExportError.invalidImage }

        let scale = min(tileSize.width / image.size.width, tileSize.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let page = renderer(size: pageSize).image { context in
            let canvas = context.cgContext
            canvas.setFillColor(gray: 1, alpha: 1)
            canvas.fill(CGRect(origin: .zero, size: pageSize))
            canvas.interpolationQuality = .high

            for row in 0..<3 {
                for column in 0..<3 {
                    let x = margin + CGFloat(column) * (tileSize.width + gutter)
                    let y = margin + CGFloat(row) * (tileSize.height + gutter)
                    image.draw(in: CGRect(
                        x: x + (tileSize.width - drawSize.width) / 2,
                        y: y + (tileSize.height - drawSize.height) / 2,
                        width: drawSize.width,
                        height: drawSize.height
                    ))
                }
            }
        }
        return try pngData(for: page)
    }

    static func directionsPNG(_ directions: String) throws -> Data {
        let side = tileSize.width
        let size = CGSize(width: side, height: side)
        let padding: CGFloat = 24
        let bounds = CGRect(x: padding, y: padding, width: side - 2 * padding, height: side - 2 * padding)
        let path = CGPath(rect: bounds, transform: nil)
        let text = directions
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n") + "\u{200B}"
        let textLength = text.utf16.count
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping

        func layout(fontSize: CGFloat) -> CTFrame {
            let attributed = NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: UIColor.black,
                .paragraphStyle: paragraph,
            ])
            let setter = CTFramesetterCreateWithAttributedString(attributed)
            return CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        }

        func fits(_ frame: CTFrame) -> Bool {
            CTFrameGetVisibleStringRange(frame).length == textLength
        }

        var minimum: CGFloat = 1
        var maximum: CGFloat = 42
        var bestFrame = layout(fontSize: minimum)
        guard fits(bestFrame) else { throw ExportError.directionsTooLong }

        while maximum - minimum > 0.125 {
            let size = (minimum + maximum) / 2
            let frame = layout(fontSize: size)
            if fits(frame) {
                minimum = size
                bestFrame = frame
            } else {
                maximum = size
            }
        }

        let image = renderer(size: size).image { context in
            let canvas = context.cgContext
            canvas.setFillColor(gray: 1, alpha: 1)
            canvas.fill(CGRect(origin: .zero, size: size))
            canvas.translateBy(x: 0, y: side)
            canvas.scaleBy(x: 1, y: -1)
            canvas.textMatrix = .identity
            CTFrameDraw(bestFrame, canvas)
        }
        return try pngData(for: image)
    }

    private static func renderer(size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    private static func pngData(for image: UIImage) throws -> Data {
        let result = NSMutableData()
        guard let raster = image.cgImage,
              let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil)
        else { throw ExportError.invalidImage }

        CGImageDestinationAddImage(destination, raster, [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExportError.invalidImage }
        return result as Data
    }
}

enum ExportError: LocalizedError {
    case invalidImage
    case directionsTooLong
    case documentTooLarge

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            "The image could not be rendered. Try a different map photo."
        case .directionsTooLong:
            "The directions are too long to fit in one square. Shorten them and try again."
        case .documentTooLarge:
            "The document is too large to save."
        }
    }
}
