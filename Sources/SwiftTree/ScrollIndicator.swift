import SwiftUI

/// Where the tree's content sits in its scroll view, reported by a preference
/// (macOS 15's `onScrollGeometryChange` is out of reach on 14).
struct ScrollMetrics: Equatable {
  static let space = "swift-tree.scroll"
  var offset: CGFloat = 0
  var content: CGFloat = 0
}

struct ScrollMetricsKey: PreferenceKey {
  static let defaultValue = ScrollMetrics()
  static func reduce(value: inout ScrollMetrics, nextValue: () -> ScrollMetrics) {
    value = nextValue()
  }
}

/// The indicator's position and length along a `viewport`-tall track.
struct IndicatorThumb: Equatable {
  static let minLength: CGFloat = 24
  let y: CGFloat
  let length: CGFloat

  /// nil when the content fits and there is nothing to scroll.
  init?(offset: CGFloat, content: CGFloat, viewport: CGFloat) {
    guard viewport > 0, content > viewport else { return nil }
    let length = max(viewport * viewport / content, min(Self.minLength, viewport))
    let progress = min(max(offset / (content - viewport), 0), 1)
    self.length = length
    self.y = progress * (viewport - length)
  }
}

/// A thin capsule at the trailing edge that shows while the content scrolls and
/// fades `hideDelay` seconds after the last movement. No-op when `hideDelay` is nil.
struct ThinScrollIndicator: ViewModifier {
  static let width: CGFloat = 4
  let hideDelay: TimeInterval?
  @State private var metrics = ScrollMetrics()
  @State private var isVisible = false
  @State private var hideTask: Task<Void, Never>?

  func body(content: Content) -> some View {
    if let hideDelay {
      content
        .onPreferenceChange(ScrollMetricsKey.self) { new in
          MainActor.assumeIsolated { update(new, hideDelay: hideDelay) }
        }
        .overlay(alignment: .topTrailing) {
          GeometryReader { viewport in
            if let thumb = IndicatorThumb(
              offset: metrics.offset, content: metrics.content, viewport: viewport.size.height)
            {
              Capsule()
                .fill(.secondary)
                .frame(width: Self.width, height: thumb.length)
                .offset(x: viewport.size.width - Self.width - 2, y: thumb.y)
                .opacity(isVisible ? 1 : 0)
            }
          }
          .allowsHitTesting(false)
        }
    } else {
      content
    }
  }

  /// Only a change of offset counts as scrolling; content growing (a folder
  /// opening) moves the thumb without showing it.
  private func update(_ new: ScrollMetrics, hideDelay: TimeInterval) {
    let scrolled = new.offset != metrics.offset
    metrics = new
    guard scrolled else { return }
    isVisible = true
    hideTask?.cancel()
    hideTask = Task {
      try? await Task.sleep(for: .seconds(hideDelay))
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.3)) { isVisible = false }
    }
  }
}
