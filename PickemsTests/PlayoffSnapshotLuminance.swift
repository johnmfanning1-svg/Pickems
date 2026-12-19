import UIKit

enum PlayoffSnapshotLuminance {
    /// WCAG contrast ratio for white (#FFF) on a gamma-encoded background luma.
    static func contrastRatioWhiteOnBackground(_ backgroundLuminance: CGFloat) -> CGFloat {
        let foreground = 1.0
        let background = min(1, max(0, backgroundLuminance))
        return (foreground + 0.05) / (background + 0.05)
    }
}

extension UIImage {
    /// Peak gamma-encoded luma in a normalized top-left rect.
    func peakLuminance(in normalizedRect: CGRect) -> CGFloat {
        rasterLuminanceValues(in: normalizedRect).max() ?? 0
    }

    /// Peak composited surface luma behind labels (excludes near-white glyph pixels).
    func peakBackgroundLuminance(in normalizedRect: CGRect, textLuminanceCutoff: CGFloat = 0.82) -> CGFloat {
        rasterLuminanceValues(in: normalizedRect)
            .filter { $0 < textLuminanceCutoff }
            .max() ?? 0
    }

    private func rasterLuminanceValues(in normalizedRect: CGRect) -> [CGFloat] {
        guard let cgImage else { return [] }
        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        guard pixelWidth > 0, pixelHeight > 0 else { return [] }

        let sampleRect = CGRect(
            x: normalizedRect.minX * CGFloat(pixelWidth),
            y: normalizedRect.minY * CGFloat(pixelHeight),
            width: normalizedRect.width * CGFloat(pixelWidth),
            height: normalizedRect.height * CGFloat(pixelHeight)
        ).integral

        let width = Int(sampleRect.width)
        let height = Int(sampleRect.height)
        guard width > 0, height > 0 else { return [] }

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }

        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(
            cgImage,
            in: CGRect(
                x: -sampleRect.origin.x,
                y: -sampleRect.origin.y,
                width: CGFloat(pixelWidth),
                height: CGFloat(pixelHeight)
            )
        )

        var values: [CGFloat] = []
        values.reserveCapacity(width * height)
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let r = CGFloat(rgba[index]) / 255
            let g = CGFloat(rgba[index + 1]) / 255
            let b = CGFloat(rgba[index + 2]) / 255
            values.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        return values
    }
}
