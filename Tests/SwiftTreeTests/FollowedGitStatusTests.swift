import Foundation
import Testing

@testable import SwiftTree

/// Git status through a followed link, laid out like an rfleet workspace: the root `ws` is a
/// repo that gitignores `link`, and `link -> ../mirror/repo`, a repo with one modified file.
@MainActor
struct FollowedGitStatusTests {
  let dir: TempDir
  let watcher = FakeWatcher()
  var root: URL { dir.url.child("ws") }
  var link: URL { root.child("link") }
  var mirror: URL { dir.url.child("mirror/repo") }

  init() throws {
    dir = try TempDir()
    try dir.make("ws/local/a.txt", "mirror/repo/src/main.swift", "mirror/repo/README.md")
    try "link\n".write(to: root.child(".gitignore"), atomically: true, encoding: .utf8)
    try git("init", "-q", "-b", "main", in: root)
    try git("add", ".", in: root)
    try git("commit", "-qm", "init", in: root)
    try git("init", "-q", "-b", "main", in: mirror)
    try git("add", ".", in: mirror)
    try git("commit", "-qm", "init", in: mirror)
    try "edit".write(to: mirror.child("README.md"), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: mirror)
  }

  func tree(_ configure: (inout FileTreeOptions) -> Void = { _ in }) async -> FileTree {
    var options = FileTreeOptions()
    configure(&options)
    let tree = FileTree(root: root, options: options, watcher: watcher, lister: Directory.list)
    await tree.started?.value
    return tree
  }

  @Test func unfollowedLinkIsJustIgnored() async {
    let tree = await tree()
    #expect(tree.status(of: link) == .ignored)
  }

  @Test func followedRepoShowsStatusUnderLinkPaths() async {
    let tree = await tree { $0.showBranchNames = true }
    tree.followedSymlinks = [link]

    #expect(await eventually { tree.status(of: link.child("README.md")) == .modified })
    #expect(tree.status(of: link.child("src/main.swift")) == .unmodified)
    #expect(tree.status(of: link) == .modified, "the link row rolls up, not ignored")
    #expect(tree.branch(of: link) == "main")
    #expect(tree.info(for: link.child("README.md")).repoRoot == link)
  }

  @Test func gitStatusSortPutsTheChangedLinkFirst() async {
    let tree = await tree { $0.sortOrder = .gitStatus }
    tree.followedSymlinks = [link]
    #expect(await eventually { tree.children(of: root).first?.name == "link" })
  }

  @Test func snapshotAndRegisterUseLinkSpelling() async throws {
    let tree = await tree()
    tree.followedSymlinks = [link]
    #expect(await eventually { tree.status(of: link.child("README.md")) == .modified })

    let snapshot = try await tree.snapshot(of: link)
    #expect(snapshot[link.child("README.md")] == .modified)
    #expect(snapshot[link.child("src/main.swift")] == .unmodified)
    #expect(!snapshot.keys.contains { $0.path.hasPrefix(mirror.path) })
  }

  @Test func unfollowingGivesTheParentItsIgnoredEntryBack() async {
    let tree = await tree()
    tree.followedSymlinks = [link]
    #expect(await eventually { tree.status(of: link) == .modified })

    tree.followedSymlinks = []
    #expect(await eventually { tree.status(of: link) == .ignored })
  }

  @Test func linkInARootThatIsNoRepoStillGetsStatus() async throws {
    try FileManager.default.removeItem(at: root.child(".git"))
    let tree = await tree()
    tree.followedSymlinks = [link]
    #expect(await eventually { tree.status(of: link.child("README.md")) == .modified })
  }
}
