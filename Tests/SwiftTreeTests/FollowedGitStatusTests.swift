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

/// Watching a followed link's real target and mapping its events back to link paths.
@MainActor
struct FollowedWatchTests {
  let base: FollowedGitStatusTests
  var root: URL { base.root }
  var link: URL { base.link }
  /// The target as FSEvents spells it (`/private/var/…`).
  var realTarget: URL {
    let resolved = realpath(link.path, nil)!
    defer { free(resolved) }
    return URL(filePath: String(cString: resolved))
  }
  /// The tree's own watch (the engine adds git-dir watches too).
  var treeWatches: [[URL]] { base.watcher.watched.filter { $0.first == root } }

  init() throws { base = try FollowedGitStatusTests() }

  @Test func watchCoversTheTargetAndFollowsTheSet() async {
    let tree = await base.tree()
    #expect(treeWatches == [[root]])
    tree.followedSymlinks = [link]
    #expect(treeWatches == [[root, realTarget]], "rebuilt, old watch cancelled")
    tree.followedSymlinks = []
    #expect(treeWatches == [[root]])
  }

  @Test func targetEventRelistsTheLinkPathFolder() async throws {
    let tree = await base.tree()
    tree.followedSymlinks = [link]
    #expect(tree.children(of: link.child("src")).map(\.name) == ["main.swift"])

    try Data().write(to: base.mirror.child("src/new.swift"))
    base.watcher.emit(FileChangeBatch(paths: [realTarget.child("src/new.swift")]))

    #expect(await eventually { tree.children(of: link.child("src")).count == 2 })
    #expect(tree.children(of: link.child("src")).contains { $0.url == link.child("src/new.swift") })
  }

  @Test func gitCommandInTheTargetRefreshesItsStatus() async throws {
    let tree = await base.tree()
    tree.followedSymlinks = [link]
    #expect(await eventually { tree.status(of: link.child("README.md")) == .modified })

    try git("add", "README.md", in: base.mirror)
    let gitDir = try git("rev-parse", "--absolute-git-dir", in: base.mirror)
      .trimmingCharacters(in: .newlines)
    base.watcher.emit(FileChangeBatch(paths: [URL(filePath: gitDir).child("index")]))

    #expect(await eventually { tree.status(of: link.child("README.md")) == .staged })
  }

  @Test func deletedTargetIsALeafUntilItComesBack() async throws {
    let tree = await base.tree()
    tree.followedSymlinks = [link]
    tree.setExpanded(link, true)
    #expect(!tree.children(of: link).isEmpty)
    let target = realTarget

    let moved = base.mirror.parent.child("moved")
    try FileManager.default.moveItem(at: base.mirror, to: moved)
    base.watcher.emit(FileChangeBatch(paths: [target], rootChanged: true))
    #expect(
      await eventually { tree.children(of: root).first { $0.name == "link" }?.isDirectory == false }
    )

    try FileManager.default.moveItem(at: moved, to: base.mirror)
    base.watcher.emit(FileChangeBatch(paths: [target], rootChanged: true))
    #expect(
      await eventually { tree.children(of: root).first { $0.name == "link" }?.isDirectory == true })
  }
}

/// Real FSEvents: a file written in the mirror shows up under the link path.
@MainActor
struct FollowedRealWatchTests {
  @Test func fileWrittenInTheTargetAppearsUnderTheLink() async throws {
    let base = try FollowedGitStatusTests()
    let tree = FileTree(root: base.root)
    await tree.started?.value
    tree.followedSymlinks = [base.link]
    let src = base.link.child("src")
    #expect(tree.children(of: src).count == 1)
    try await Task.sleep(for: .milliseconds(200))  // let FSEvents settle before acting

    try Data().write(to: base.mirror.child("src/new.swift"))

    #expect(await eventually(within: .seconds(2)) { tree.children(of: src).count == 2 })
    #expect(
      await eventually(within: .seconds(2)) {
        tree.status(of: src.child("new.swift")) == .untracked
      })
  }
}
