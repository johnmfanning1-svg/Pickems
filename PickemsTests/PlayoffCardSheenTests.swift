import SwiftUI
import Testing
import UIKit
@testable import Pickems

struct PlayoffCardSheenTests {
    /// Normalized band on comfortable CFP card chrome (clear of team/score labels).
    private static let sheenSample = CGRect(x: 0.52, y: 0.18, width: 0.14, height: 0.38)

    @Test @MainActor func metallicSheenVisibleInDarkHostAppearanceStaticFrame() {
        assertSheenReadable(hostScheme: .dark)
    }

    @Test @MainActor func metallicSheenVisibleInLightHostAppearanceStaticFrame() {
        assertSheenReadable(hostScheme: .light)
    }

    @MainActor
    private func assertSheenReadable(hostScheme: ColorScheme) {
        #if DEBUG
        guard let image = renderFrozenSheenCard(hostScheme: hostScheme) else {
            Issue.record("Failed to render CFP sheen regression card (\(hostScheme))")
            return
        }
        let peak = image.peakLuminance(in: Self.sheenSample)
        #expect(peak > 0.11, "Sheen band should exceed flat black (\(hostScheme)) peak=\(peak)")
        #else
        #endif
    }

    #if DEBUG
    @MainActor
    private func renderFrozenSheenCard(hostScheme: ColorScheme) -> UIImage? {
        PlayoffFinalCardRenderer.renderComfortableCFP(
            game: PlayoffCFPCardSamples.liveIowaTennessee,
            liveCard: PlayoffCFPCardSamples.liveIowaTennesseeCard,
            selectedTeamId: PlayoffCFPCardSamples.liveIowaTennessee.awayTeamId,
            isDisabled: false,
            colorScheme: hostScheme
        )
    }
    #endif
}

#if DEBUG
private extension UIImage {
    func peakLuminance(in normalizedRect: CGRect) -> CGFloat {
        guard let cgImage else { return 0 }
        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        guard pixelWidth > 0, pixelHeight > 0 else { return 0 }

        let sampleRect = CGRect(
            x: normalizedRect.minX * CGFloat(pixelWidth),
            y: normalizedRect.minY * CGFloat(pixelHeight),
            width: normalizedRect.width * CGFloat(pixelWidth),
            height: normalizedRect.height * CGFloat(pixelHeight)
        ).integral

        let width = Int(sampleRect.width)
        let height = Int(sampleRect.height)
        guard width > 0, height > 0 else { return 0 }

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }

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

        var peak: CGFloat = 0
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let r = CGFloat(rgba[index]) / 255
            let g = CGFloat(rgba[index + 1]) / 255
            let b = CGFloat(rgba[index + 2]) / 255
            peak = max(peak, 0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        return peak
    }
}
#endif