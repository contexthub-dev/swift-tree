import Foundation
import SwiftUI
import Testing

@testable import SwiftTree

/// `decoration(of:)` per mode, over a root repo on `main` holding a nested repo on `feat`.
@MainActor
struct DecorationTests {
  let dir: TempDir
  let watcher = FakeWatcher()
  var root: URL { dir.url }
  var nested: URL { root.child("nested") }

  init() throws {
    dir = try TempDir()
    try dir.make("a.txt", "plain/b.txt", "nested/c.txt")
    try "nested/\n".write(to: root.child(".gitignore"), atomically: true, encoding: .utf8)
    try git("init", "-q", "-b", "main", in: root)
    try git("add", ".", in: root)
    try git("commit", "-qm", "a", in: root)
    try git("init", "-q", "-b", "feat", in: nested)
    try git("add", ".", in: nested)
    try git("commit", "-qm", "c", in: nested)
  }

  func tree(_ configure: (inout FileTreeOptions) -> Void = { _ in }) async -> FileTree {
    var options = FileTreeOptions()
    configure(&options)
    let tree = FileTree(root: root, options: options, watcher: watcher, lister: Directory.list)
    await tree.started?.value
    tree.badges = [nested: "mirror"]
    return tree
  }

  @Test func defaults() {
    let options = FileTreeOptions()
    #expect(options.decorationMode == .symlink)
    #expect(options.decorationColor == Color(red: 0x37 / 255, green: 0x7B / 255, blue: 0xF7 / 255))
    #expect(options.decorationFontFamily == nil)
    #expect(!options.decorationBold)
    #expect(options.decorationItalic)
    #expect(options.hiddenDecorations.isEmpty && options.decorationColors.isEmpty)
  }

  @Test func symlinkModeShowsTheBadge() async {
    let tree = await tree()
    #expect(tree.decoration(of: nested) == "mirror")
    #expect(tree.decoration(of: root) == nil)
  }

  @Test func noneModeShowsNothingButKeepsTheBranchLabel() async {
    let tree = await tree {
      $0.decorationMode = .none
      $0.showBranchNames = true
    }
    #expect(tree.decoration(of: nested) == nil)
    #expect(tree.branch(of: root) == "main")
  }

  @Test func gitBranchModeDecoratesRepoRootsOnly() async {
    let tree = await tree {
      $0.decorationMode = .gitBranch
      $0.showBranchNames = true
    }
    #expect(await eventually { tree.decoration(of: nested) == "feat" }, "branch, not the badge")
    #expect(tree.decoration(of: root) == "main")
    #expect(tree.decoration(of: root.child("plain")) == nil)
    #expect(tree.branch(of: root) == nil, "the pill replaces the plain label")
  }

  @Test func gitBranchModeWithoutGitShowsNothing() async {
    let tree = await tree {
      $0.decorationMode = .gitBranch
      $0.detectGit = false
    }
    #expect(tree.decoration(of: root) == nil)
  }

  @Test func gitBranchPillFollowsACheckout() async throws {
    let tree = await tree { $0.decorationMode = .gitBranch }
    #expect(tree.decoration(of: root) == "main")

    try git("checkout", "-q", "-b", "next", in: root)
    let gitDir = try git("rev-parse", "--absolute-git-dir", in: root)
      .trimmingCharacters(in: .newlines)
    watcher.emit(FileChangeBatch(paths: [URL(filePath: gitDir).child("HEAD")]))

    #expect(await eventually { tree.decoration(of: root) == "next" })
  }

  @Test func hiddenTextIsNotDrawnInAnyMode() async {
    let branches = await tree {
      $0.decorationMode = .gitBranch
      $0.hiddenDecorations = ["main"]
    }
    #expect(await eventually { branches.decoration(of: nested) == "feat" })
    #expect(branches.decoration(of: root) == nil)

    let badges = await tree { $0.hiddenDecorations = ["mirror"] }
    #expect(badges.decoration(of: nested) == nil)
  }

  @Test func overridesMatchExactly() async {
    let tree = await tree {
      $0.decorationMode = .gitBranch
      $0.hiddenDecorations = ["Main", "mai", "main-fix"]
    }
    #expect(tree.decoration(of: root) == "main")
  }

  @Test func optionsChangeOnALiveTreeKeepsExpansionAndSelection() async {
    let tree = await tree()
    tree.setExpanded(root.child("plain"), true)
    tree.selection = root.child("a.txt")
    var options = tree.options
    options.decorationMode = .gitBranch
    options.colors = StatusColors(all: .red)
    tree.options = options
    #expect(await eventually { tree.decoration(of: nested) == "feat" })
    #expect(tree.options.colors.modified == .red)
    #expect(tree.isExpanded(root.child("plain")))
    #expect(tree.selection == root.child("a.txt"))
  }

  @Test func colorOverrideOrDefault() {
    var options = FileTreeOptions()
    options.decorationColors = ["main": .green]
    #expect(options.decorationColor(for: "main") == .green)
    #expect(options.decorationColor(for: "feat") == options.decorationColor)
  }
}
