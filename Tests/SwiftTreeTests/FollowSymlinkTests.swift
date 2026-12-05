import Foundation
import Testing

@testable import SwiftTree

/// `followedSymlinks`: host-listed links act as folders under their link path.
/// The workspace root holds `local/` and `link -> ../mirror/repo` (outside the root).
@MainActor
struct FollowSymlinkTests {
  let dir: TempDir
  var root: URL { dir.url.child("ws") }
  var link: URL { root.child("link") }

  init() throws {
    dir = try TempDir()
    try dir.make(
      "ws/local/a.txt", "ws/z.txt", "mirror/repo/src/main.swift", "mirror/repo/README.md")
    try symlink(root.child("link"), to: dir.url.child("mirror/repo"))
  }

  func symlink(_ at: URL, to target: URL) throws {
    try FileManager.default.createSymbolicLink(at: at, withDestinationURL: target)
  }

  func tree() -> FileTree {
    var options = FileTreeOptions()
    options.detectGit = false
    return FileTree(root: root, options: options, watcher: FakeWatcher(), lister: Directory.list)
  }

  func names(_ tree: FileTree, _ url: URL) -> [String] { tree.children(of: url).map(\.name) }

  @Test func unlistedLinkStaysALeaf() {
    let tree = tree()
    let node = tree.children(of: root).first { $0.name == "link" }
    #expect(node?.isDirectory == false)
    #expect(node?.isSymlink == true)
  }

  @Test func followedLinkIsAFolderWithLinkSpelledChildren() {
    let tree = tree()
    tree.followedSymlinks = [link]

    #expect(names(tree, root) == ["link", "local", "z.txt"], "sorted with the folders")
    tree.setExpanded(link, true)
    #expect(tree.children(of: link).map(\.url) == [link.child("src"), link.child("README.md")])
    let info = tree.info(for: link)
    #expect(info.isDirectory && info.isSymlink)
    #expect(tree.info(for: link.child("README.md")).relativePath == "link/README.md")
  }

  @Test func revealOpensThroughTheLink() {
    let tree = tree()
    tree.followedSymlinks = [link]
    let file = link.child("src/main.swift")

    tree.reveal(file)

    #expect(tree.selection == file)
    #expect(tree.isExpanded(link) && tree.isExpanded(link.child("src")))
    #expect(
      tree.visibleRows().contains {
        $0.kind
          == .node(TreeNode(url: file, name: "main.swift", isDirectory: false, isSymlink: false))
      })
  }

  @Test func anyUrlSpellingIsAccepted() {
    let tree = tree()
    tree.followedSymlinks = [URL(filePath: root.path + "/./link/", directoryHint: .isDirectory)]
    #expect(tree.followedSymlinks == [link])
    #expect(tree.children(of: root).first { $0.name == "link" }?.isDirectory == true)
  }

  @Test func linkInsideAFollowedTargetIsNotFollowed() throws {
    try symlink(dir.url.child("mirror/repo/inner"), to: dir.url.child("mirror/repo/src"))
    let tree = tree()
    tree.followedSymlinks = [link]

    let inner = tree.children(of: link).first { $0.name == "inner" }
    #expect(inner?.isDirectory == false)
  }

  @Test func liveAddAndRemoveKeepOtherFoldersOpen() {
    let tree = tree()
    tree.setExpanded(root.child("local"), true)
    _ = tree.visibleRows()

    tree.followedSymlinks = [link]
    tree.setExpanded(link, true)
    tree.setExpanded(link.child("src"), true)
    #expect(tree.visibleRows().count == 8)

    tree.followedSymlinks = []
    #expect(tree.children(of: root).first { $0.name == "link" }?.isDirectory == false)
    #expect(!tree.isExpanded(link.child("src")), "descendants dropped")
    #expect(tree.isExpanded(root.child("local")))
    #expect(names(tree, root) == ["local", "link", "z.txt"])
  }

  @Test func brokenLinkAndLinkToAFileStayLeaves() throws {
    try symlink(root.child("broken"), to: dir.url.child("nowhere"))
    try symlink(root.child("filelink"), to: root.child("z.txt"))
    let tree = tree()
    tree.followedSymlinks = [root.child("broken"), root.child("filelink")]

    for name in ["broken", "filelink"] {
      let node = tree.children(of: root).first { $0.name == name }
      #expect(node?.isDirectory == false, "\(name)")
      #expect(node?.isSymlink == true, "\(name)")
    }
  }

  @Test func cyclicLinkExpandsOneLevel() throws {
    try symlink(root.child("loop"), to: root)
    let tree = tree()
    tree.followedSymlinks = [root.child("loop")]
    tree.setExpanded(root.child("loop"), true)

    let inner = tree.children(of: root.child("loop")).first { $0.name == "loop" }
    #expect(inner?.isDirectory == false, "the copy inside isn't listed, so it's a leaf")
    tree.setExpanded(root.child("loop/loop"), true)
    #expect(tree.visibleRows().count < 20)
  }
}

@MainActor
struct BadgeTests {
  @Test func badgesNormalizeAndClearLive() {
    let tree = FileTree(
      root: URL(filePath: "/r"), options: .init(), watcher: FakeWatcher(), lister: { _ in [] })
    #expect(tree.badges.isEmpty)

    tree.badges = [URL(filePath: "/r/./repo/", directoryHint: .isDirectory): "mirror"]
    #expect(tree.badges == [URL(filePath: "/r/repo"): "mirror"])

    tree.badges = [:]
    #expect(tree.badges[URL(filePath: "/r/repo")] == nil)
  }
}
