import SwiftUI
import Testing
import UIKit
@testable import Pickems

struct PickemsCardsAccessoryRowLayoutTests {
    @Test func segmentedTitlesFitAtSectionHeaderWidth() {
        #expect(PickemsCardsAccessoryRowLayout.segmentTitlesFitAtNarrowWidth(dynamicTypeSize: .medium))
        #expect(PickemsCardsAccessoryRowLayout.segmentTitlesFitAtNarrowWidth(dynamicTypeSize: .xLarge))
    }

    @Test func segmentedTitlesFitAtSectionHeaderWidthInDarkMode() {
        #expect(PickemsCardsAccessoryRowLayout.segmentTitlesFitAtNarrowWidth(dynamicTypeSize: .medium))
    }
}

@MainActor
struct PickemsCardsAccessoryRowRenderLayoutTests {
    @Test func narrowRowImageRendererSucceedsAtSectionHeaderWidth() {
        for colorScheme: ColorScheme in [.light, .dark] {
            for dynamicTypeSize: DynamicTypeSize in [.medium, .xLarge] {
                let image = PickemsCardsAccessoryRowRenderer.render(
                    playoffScope: .playoffs,
                    isDense: false,
                    colorScheme: colorScheme,
                    width: PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth,
                    dynamicTypeSize: dynamicTypeSize
                )
                #expect(image != nil)
                let expectedCanvas = PickemsCardsAccessoryRowLayout.sectionHeaderContentWidth
                    + (PickemsSpacing.md * 2)
                #expect(image?.size.width == expectedCanvas * 2)
            }
        }
    }
}