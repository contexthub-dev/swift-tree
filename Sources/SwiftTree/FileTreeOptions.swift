import SwiftUI

/// How a `FileTree` behaves. Every default matches the common IDE case.
public struct FileTreeOptions: Sendable {
  /// Off: no status colors, no branch labels, and no git command ever runs.
  public var detectGit = true
  /// Off: nested repos are ignored and everything resolves against the repo containing the root.
  public var canHaveMultipleGitRepositories = true
  /// Initial value of `FileTree.showHiddenFiles`.
  public var showHiddenFiles = true
  /// Label each repo-root folder with its branch (or short SHA when detached).
  public var showBranchNames = false
  /// Light or dark rendering of the tree, independent of the system appearance.
  /// Seeds `FileTree.theme`, which can change later.
  public var theme = ColorScheme.dark
  /// Vertical guide lines beside the contents of each open folder.
  public var showIndentGuides = true
  /// Point size of row names; icons, branch labels, row height and indent scale with it.
  /// Clamped to 8...32.
  public var fontSize: CGFloat {
    get { _fontSize }
    set { _fontSize = min(max(newValue, 8), 32) }
  }
  private var _fontSize: CGFloat = 12
  /// Font family of row names and branch labels; nil uses the system font. A family
  /// that isn't installed falls back to the system font too. Devicon glyphs keep their own font.
  public var fontFamily: String?
  /// devicon file-type glyphs on file rows; `doc` when off, unmapped, or the font is missing.
  public var useDevIcons = true
  /// Override any status color: `options.colors.modified = .orange`.
  public var colors = StatusColors.zed
  /// Order of each folder's children. Both keep folders before files and sort by name;
  /// `gitStatus` first lists changed entries ahead of untouched ones.
  public enum SortOrder: Sendable { case alphabetical, gitStatus }
  /// `.gitStatus`: changed entries (modified, staged, untracked, deleted; folders by their
  /// rolled-up status) before untouched ones, re-sorted on every status refresh.
  public var sortOrder = SortOrder.alphabetical
  /// Which text the pill after a row's name shows: `.symlink` the host's `FileTree.badges`,
  /// `.gitBranch` each repo root's branch (or short SHA), which then replaces the plain
  /// branch label so it shows once.
  public enum DecorationMode: Sendable { case none, symlink, gitBranch }
  public var decorationMode = DecorationMode.symlink
  /// Pill text color; the capsule is filled with it at 15% opacity.
  public var decorationColor = Color(red: 0x37 / 255, green: 0x7B / 255, blue: 0xF7 / 255)
  /// Font family of the pill; nil uses `fontFamily`.
  public var decorationFontFamily: String?
  public var decorationBold = false
  public var decorationItalic = true
  /// Pill text that is never drawn, matched exactly: `["main"]`.
  public var hiddenDecorations: Set<String> = []
  /// Per-text pill color, matched exactly: `["main": .green]`. Others use `decorationColor`.
  public var decorationColors: [String: Color] = [:]
  /// nil: the system scrollers. Otherwise the tree hides them and draws a thin
  /// position indicator while scrolling, fading it this many seconds after the
  /// last scroll. The indicator can't be dragged.
  public var scrollIndicatorHideDelay: TimeInterval?
  public init() {}

  /// The override for `text`, else `decorationColor`.
  func decorationColor(for text: String) -> Color {
    decorationColors[text] ?? decorationColor
  }
}
