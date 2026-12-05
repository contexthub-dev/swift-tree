import CoreGraphics
import Testing

@testable import SwiftTree

struct ScrollIndicatorTests {
  @Test func noThumbWhenContentFits() {
    #expect(IndicatorThumb(offset: 0, content: 300, viewport: 300) == nil)
    #expect(IndicatorThumb(offset: 0, content: 100, viewport: 300) == nil)
  }

  @Test func lengthIsTheVisibleFraction() {
    let thumb = IndicatorThumb(offset: 0, content: 400, viewport: 200)
    #expect(thumb?.length == 100)
    #expect(thumb?.y == 0)
  }

  @Test func thumbReachesTheBottomAtTheEnd() {
    let thumb = IndicatorThumb(offset: 200, content: 400, viewport: 200)
    #expect(thumb?.y == 100)
  }

  @Test func thumbIsMidwayHalfwayDown() {
    #expect(IndicatorThumb(offset: 100, content: 400, viewport: 200)?.y == 50)
  }

  @Test func lengthNeverDropsBelowTheMinimum() {
    let thumb = IndicatorThumb(offset: 0, content: 100_000, viewport: 200)
    #expect(thumb?.length == IndicatorThumb.minLength)
  }

  @Test func overscrollIsClamped() {
    #expect(IndicatorThumb(offset: -50, content: 400, viewport: 200)?.y == 0)
    #expect(IndicatorThumb(offset: 900, content: 400, viewport: 200)?.y == 100)
  }
}
