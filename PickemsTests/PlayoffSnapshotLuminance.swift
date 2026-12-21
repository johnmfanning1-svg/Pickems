import SwiftUI
import UIKit
@testable import Pickems

enum PlayoffSnapshotLuminance {
    /// WCAG contrast ratio for white (#FFF) on a gamma-encoded background luma.
    static func contrastRatioWhiteOnBackground(_ backgroundLuminance: CGFloat) -> CGFloat {
        contrastRatio(
            foreground: ColorContrast.RGB(r: 1, g: 1, b: 1),
            backgroundLuminance: backgroundLuminance
        )
    }

    /// Contrast ratio using foreground relative luminance vs gamma-encoded background sample.
    static func contrastRatio(foreground: ColorContrast.RGB, backgroundLuminance: CGFloat) -> CGFloat {
        let peak = min(1, max(0, backgroundLuminance))
        let background = ColorContrast.RGB(r: Double(peak), g: Double(peak), b: Double(peak))
        return contrastRatio(foreground: foreground, background: background)
    }

    static func contrastRatio(foreground: ColorContrast.RGB, background: ColorContrast.RGB) -> CGFloat {
        CGFloat(ColorContrast.contrastRatio(foreground, background))
    }
}

/// One sampled pixel from a normalized card snapshot.
struct PlayoffSnapshotPixelSample: Sendable {
    let luminance: CGFloat
    /// Normalized top-left rect coordinates (0…1) at pixel center.
    let normalizedCenter: CGPoint
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    var rgbDescription: String {
        String(
            format: "RGB(%.3f, %.3f, %.3f) luma=%.4f @(%.3f, %.3f)",
            red, green, blue, luminance, normalizedCenter.x, normalizedCenter.y
        )
    }
}

extension UIImage {
    /// Peak gamma-encoded luma in a normalized top-left rect.
    func peakLuminance(in normalizedRect: CGRect) -> CGFloat {
        rasterSnapshot(in: normalizedRect).luminances.max() ?? 0
    }

    /// Mean gamma-encoded luma in a normalized top-left rect.
    func meanLuminance(in normalizedRect: CGRect) -> CGFloat {
        let values = rasterSnapshot(in: normalizedRect).luminances
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / CGFloat(values.count)
    }

    /// Diagnostic: luminance-filtered peak (not used for pass/fail — avoids circular band exclusion).
    func peakBackgroundLuminanceFiltered(
        in normalizedRect: CGRect,
        surfaceLuminanceCap: CGFloat = 0.96
    ) -> CGFloat {
        let surface = rasterSnapshot(in: normalizedRect).luminances.filter { $0 <= surfaceLuminanceCap }
        return surface.max() ?? 1
    }

    /// Legacy cutoff kept for diagnostics only (included antialiased white labels as “background”).
    func peakBackgroundLuminanceLegacyGlyphCutoff(in normalizedRect: CGRect, textCutoff: CGFloat = 0.82) -> CGFloat {
        rasterSnapshot(in: normalizedRect).luminances.filter { $0 < textCutoff }.max() ?? 0
    }

    /// Darkest pixel in `normalizedRect` (ink-hidden contrast sampling for light cards).
    func darkestPixel(in normalizedRect: CGRect) -> PlayoffSnapshotPixelSample? {
        let snapshot = rasterSnapshot(in: normalizedRect)
        var best: (index: Int, luma: CGFloat)?
        for (offset, luma) in snapshot.luminances.enumerated() {
            if best == nil || luma < best!.luma {
                best = (offset, luma)
            }
        }
        return best.map { samplePixel(snapshot: snapshot, index: $0.index, luma: $0.luma) }
    }

    /// Background sample for WCAG contrast: min luma (light host) or max luma (dark host).
    func contrastBackgroundRGB(in normalizedRect: CGRect, hostScheme: ColorScheme) -> ColorContrast.RGB {
        let sample = hostScheme == .light
            ? darkestPixel(in: normalizedRect)
            : brightestPixel(in: normalizedRect)
        guard let sample else {
            return hostScheme == .light
                ? ColorContrast.RGB(r: 1, g: 1, b: 1)
                : ColorContrast.RGB(r: 0, g: 0, b: 0)
        }
        return ColorContrast.RGB(r: Double(sample.red), g: Double(sample.green), b: Double(sample.blue))
    }

    func contrastBackgroundLuminance(in normalizedRect: CGRect, hostScheme: ColorScheme) -> CGFloat {
        hostScheme == .light
            ? (darkestPixel(in: normalizedRect)?.luminance ?? 1)
            : peakLuminance(in: normalizedRect)
    }

    /// Brightest pixel in `normalizedRect`, optionally capped at `maxLuminance`.
    func brightestPixel(in normalizedRect: CGRect, maxLuminance: CGFloat? = nil) -> PlayoffSnapshotPixelSample? {
        let snapshot = rasterSnapshot(in: normalizedRect)
        var best: (index: Int, luma: CGFloat)?
        for (offset, luma) in snapshot.luminances.enumerated() {
            if let cap = maxLuminance, luma > cap { continue }
            if best == nil || luma > best!.luma {
                best = (offset, luma)
            }
        }
        guard let best else { return nil }
        return samplePixel(snapshot: snapshot, index: best.index, luma: best.luma)
    }

    private func samplePixel(snapshot: RasterSnapshot, index: Int, luma: CGFloat) -> PlayoffSnapshotPixelSample {
        let rgba = snapshot.rgba
        let base = index * 4
        let r = CGFloat(rgba[base]) / 255
        let g = CGFloat(rgba[base + 1]) / 255
        let b = CGFloat(rgba[base + 2]) / 255
        let px = snapshot.pixelCoordinate(forLinearIndex: index)
        let normX = (CGFloat(px.x) + 0.5) / CGFloat(snapshot.fullPixelWidth)
        let normY = (CGFloat(px.y) + 0.5) / CGFloat(snapshot.fullPixelHeight)
        return PlayoffSnapshotPixelSample(
            luminance: luma,
            normalizedCenter: CGPoint(x: normX, y: normY),
            red: r,
            green: g,
            blue: b
        )
    }

    /// Largest absolute luminance delta between adjacent glass pixels (ignores text / pick edges).
    func maxAdjacentLuminanceStep(
        in normalizedRect: CGRect,
        surfaceRange: ClosedRange<CGFloat> = 0.015...0.38
    ) -> CGFloat {
        let snapshot = rasterSnapshot(in: normalizedRect)
        let width = snapshot.sampleWidth
        let height = snapshot.sampleHeight
        guard width > 1, height > 1 else { return 0 }
        let luminances = snapshot.luminances
        var peak: CGFloat = 0

        func considersSurface(_ luma: CGFloat) -> Bool {
            surfaceRange.contains(luma)
        }

        for y in 0..<height {
            let row = y * width
            for x in 0..<(width - 1) {
                let left = luminances[row + x]
                let right = luminances[row + x + 1]
                guard considersSurface(left), considersSurface(right) else { continue }
                let delta = abs(left - right)
                if delta > peak { peak = delta }
            }
        }
        for y in 0..<(height - 1) {
            let row = y * width
            let nextRow = (y + 1) * width
            for x in 0..<width {
                let above = luminances[row + x]
                let below = luminances[nextRow + x]
                guard considersSurface(above), considersSurface(below) else { continue }
                let delta = abs(above - below)
                if delta > peak { peak = delta }
            }
        }
        return peak
    }

    /// Crop a normalized top-left rect from the image (1× scale in normalized space).
    func cropped(normalizedRect: CGRect) -> UIImage? {
        guard let cgImage else { return nil }
        let pixelWidth = CGFloat(cgImage.width)
        let pixelHeight = CGFloat(cgImage.height)
        let rect = CGRect(
            x: normalizedRect.minX * pixelWidth,
            y: normalizedRect.minY * pixelHeight,
            width: normalizedRect.width * pixelWidth,
            height: normalizedRect.height * pixelHeight
        ).integral
        guard let cropped = cgImage.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: scale, orientation: imageOrientation)
    }

    private struct RasterSnapshot {
        let luminances: [CGFloat]
        let rgba: [UInt8]
        let fullPixelWidth: Int
        let fullPixelHeight: Int
        let sampleOriginX: Int
        let sampleOriginY: Int
        let sampleWidth: Int
        let sampleHeight: Int

        func pixelCoordinate(forLinearIndex index: Int) -> (x: Int, y: Int) {
            let localX = index % sampleWidth
            let localY = index / sampleWidth
            return (sampleOriginX + localX, sampleOriginY + localY)
        }
    }

    private func rasterSnapshot(in normalizedRect: CGRect) -> RasterSnapshot {
        guard let cgImage else {
            return RasterSnapshot(
                luminances: [],
                rgba: [],
                fullPixelWidth: 0,
                fullPixelHeight: 0,
                sampleOriginX: 0,
                sampleOriginY: 0,
                sampleWidth: 0,
                sampleHeight: 0
            )
        }
        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        guard pixelWidth > 0, pixelHeight > 0 else {
            return RasterSnapshot(
                luminances: [],
                rgba: [],
                fullPixelWidth: pixelWidth,
                fullPixelHeight: pixelHeight,
                sampleOriginX: 0,
                sampleOriginY: 0,
                sampleWidth: 0,
                sampleHeight: 0
            )
        }

        let sampleRect = CGRect(
            x: normalizedRect.minX * CGFloat(pixelWidth),
            y: normalizedRect.minY * CGFloat(pixelHeight),
            width: normalizedRect.width * CGFloat(pixelWidth),
            height: normalizedRect.height * CGFloat(pixelHeight)
        ).integral

        let width = Int(sampleRect.width)
        let height = Int(sampleRect.height)
        guard width > 0, height > 0 else {
            return RasterSnapshot(
                luminances: [],
                rgba: [],
                fullPixelWidth: pixelWidth,
                fullPixelHeight: pixelHeight,
                sampleOriginX: 0,
                sampleOriginY: 0,
                sampleWidth: 0,
                sampleHeight: 0
            )
        }

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return RasterSnapshot(
                luminances: [],
                rgba: [],
                fullPixelWidth: pixelWidth,
                fullPixelHeight: pixelHeight,
                sampleOriginX: 0,
                sampleOriginY: 0,
                sampleWidth: 0,
                sampleHeight: 0
            )
        }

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

        var luminances: [CGFloat] = []
        luminances.reserveCapacity(width * height)
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let r = CGFloat(rgba[index]) / 255
            let g = CGFloat(rgba[index + 1]) / 255
            let b = CGFloat(rgba[index + 2]) / 255
            luminances.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
        }

        return RasterSnapshot(
            luminances: luminances,
            rgba: rgba,
            fullPixelWidth: pixelWidth,
            fullPixelHeight: pixelHeight,
            sampleOriginX: Int(sampleRect.origin.x),
            sampleOriginY: Int(sampleRect.origin.y),
            sampleWidth: width,
            sampleHeight: height
        )
    }
}
