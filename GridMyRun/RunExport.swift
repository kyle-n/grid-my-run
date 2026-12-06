import CoreText
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum RunExport {
    static let dpi = 300
    static let pageSize = CGSize(width: 2550, height: 3300)
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private static let margin: CGFloat = 45
    private static let gutter: CGFloat = 30
    private static let tileSize = CGSize(
        width: (pageSize.width - 2 * margin - 2 * gutter) / 3,
        height: (pageSize.height - 2 * margin - 2 * gutter) / 3
    )

    static func makeFiles(map: UIImage, directions: NSAttributedString) throws -> [URL] {
        let mapGrid = try autoreleasepool { try gridPNG(for: map) }
        let directionsGrid = try autoreleasepool {
            let tile = try directionsPNG(directions)
            guard let image = UIImage(data: tile) else { throw ExportError.invalidImage }
            return try gridPNG(for: image)
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        // Files can reject the entire batch when any destination filename already exists.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss.SSS"
        let name = "Grid My Run \(formatter.string(from: .now))"
        let documentURL = directory.appendingPathComponent("\(name).docx")
        let mapURL = directory.appendingPathComponent("\(name) - Map Grid.png")
        let directionsURL = directory.appendingPathComponent("\(name) - Directions Grid.png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try WordDocument.write(mapGrid: mapGrid, directionsGrid: directionsGrid, to: documentURL)
            try mapGrid.write(to: mapURL)
            try directionsGrid.write(to: directionsURL)
            return [documentURL, mapURL, directionsURL]
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    static func gridPNG(for image: UIImage) throws -> Data {
        guard image.size.width > 0, image.size.height > 0 else { throw ExportError.invalidImage }

        let scale = min(tileSize.width / image.size.width, tileSize.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return try renderPNG(size: pageSize) { canvas in
            canvas.translateBy(x: 0, y: pageSize.height)
            canvas.scaleBy(x: 1, y: -1)
            canvas.interpolationQuality = .high
            UIGraphicsPushContext(canvas)
            defer { UIGraphicsPopContext() }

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
    }

    static func directionsPNG(_ directions: NSAttributedString) throws -> Data {
        let side = tileSize.width
        let size = CGSize(width: side, height: side)
        let padding: CGFloat = 24
        let bounds = CGRect(x: padding, y: padding, width: side - 2 * padding, height: side - 2 * padding)
        let path = CGPath(rect: bounds, transform: nil)
        let text = NSMutableAttributedString(string: directions.string + "\u{200B}")
        let textLength = text.length
        let range = NSRange(location: 0, length: textLength)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        text.addAttributes([.foregroundColor: UIColor.black, .paragraphStyle: paragraph], range: range)

        let paperTraits = UITraitCollection(userInterfaceStyle: .light)
        directions.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: directions.length)) { value, span, _ in
            if let ink = value as? UIColor {
                text.addAttribute(.foregroundColor, value: ink.resolvedColor(with: paperTraits), range: span)
            }
        }

        func layout(fontSize: CGFloat) -> CTFrame {
            text.addAttribute(.font, value: UIFont.systemFont(ofSize: fontSize, weight: .medium), range: range)
            let attributed = NSAttributedString(attributedString: text)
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

        return try renderPNG(size: size) { canvas in
            CTFrameDraw(bestFrame, canvas)
        }
    }

    private static func renderPNG(size: CGSize, draw: (CGContext) -> Void) throws -> Data {
        guard let canvas = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw ExportError.invalidImage }

        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(origin: .zero, size: size))
        draw(canvas)

        let result = NSMutableData()
        guard let raster = canvas.makeImage(),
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
