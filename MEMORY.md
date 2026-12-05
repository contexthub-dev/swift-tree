# swift-tree Memory

Repo-specific facts. One per line, terse.

## Build, format, release
- `make format-check` / `make format` / `make test` are the only spellings of those commands; CI
  calls the targets. Stock `swift format` defaults (2-space) — no `.swift-format` on purpose.
- Tests: Swift Testing (`import Testing`), hermetic, ~2s. They shell out to the REAL git in temp
  dirs; git on PATH is a test prerequisite.
- Release = bare semver tag (`0.2.0`, no `v`), cut ONLY by `release.yml` (Actions → Release → run
  with `version`). It commits the devicon font on a detached release commit on top of main and pushes
  just the tag. Never push a tag by hand: it would ship without the font. `ci.yml` has no tag trigger.
- `make fonts` fetches the latest devicon (TTF, license, map from its CSS) into
  `Sources/SwiftTree/Resources/DevIcons/`. Gitignored except README.md, which must stay committed:
  SwiftPM fails the build if a declared `.copy` resource folder is missing.
- Package targets macOS 14: `Mutex` (Synchronization) is macOS 15 — use `OSAllocatedUnfairLock`.
- A SwiftPM test target with no sources fails the build; add the target with its first test.

## Invariants in the code
- ONE URL spelling everywhere: build with `URL.child(_:)` / `.parent` (no trailing slash).
  URLs are dictionary keys (`listings`, `expanded`, status maps); `deletingLastPathComponent()`
  adds a trailing slash and silently misses every lookup.
- `FileTree.listings` is `@ObservationIgnored` because `children(of:)` fills it lazily while the
  view draws; changes to a loaded listing bump the observed `listingVersion` instead.
- `--no-optional-locks` on every `git status` is load-bearing: without it status rewrites
  `.git/index`, the git-dir watch fires, and the engine refreshes itself forever.
- Repo roots come from walking up by `rev-parse --show-prefix` depth, never `--show-toplevel`
  (resolved `/private/var` spelling). FSEvents paths map back through `resolvedRoot`.
- Nested-repo candidates = untracked AND ignored `dir/` entries holding `.git`, plus
  `.gitmodules` paths (a clean submodule never appears in status).
- A replaced `FileTree` isn't freed at once: `register`'s first-snapshot Task holds it ~0.2s.
  Tests that assert release must poll.
- `register` with `detectGit = false` does NOT throw (the README says it does); it just never
  calls back. Only `snapshot` throws `gitDetectionDisabled`.

- DevIcons: public `FileTree` init passes `DevIcons.shared` (when `useDevIcons`); the internal init
  defaults `devIcons: nil`, so every existing test is hermetic with or without the font. The one
  real-font test is `.enabled(if:)` the bundled TTF exists (skipped locally until `make fonts`).
- devicon's minified CSS holds glyphs as LITERAL private-use chars (not `\e…`) and groups selectors
  (`.a:before,.b:before{…}`): v2.17.0 = 1,491 names. `less` and `toml` have no icon. Table entries
  were checked against the map; re-check when adding one.
- `swift scripts/x.swift` (script mode) rejects bare `/regex/` literals; use `#/…/#`.
- (0.5.0) `reveal(url)` expands ancestors, sets `selection`, and leaves `revealTarget` set. The view
  consumes it in `.onChange(of:initial: true)`, so a reveal made while no view exists (e.g. a
  collapsed sidebar) still applies when one appears. `scrollTo` runs on the next main-loop turn,
  after the just-expanded rows exist.
- The view's on-screen row set is a CLASS held in `@State` (`OnScreenRows`). As a `Set` in `@State`,
  every row `onAppear`/`onDisappear` while scrolling would redraw the whole list.
- (0.6.0) `sortOrder = .gitStatus` partitions in `children(of:)` at READ time, never in the cached
  `listings`. Reading `status(of:)` there makes `git` an observed dependency, so each status publish
  re-sorts with no cache invalidation. Sorting inside `load` would go stale on the next refresh.

- (0.7.0) Followed symlinks: `FileTree.follow(_:)` runs after EVERY lister call (`load`, `relist`), turning a listed link to a folder into `isDirectory: true, isSymlink: true` and re-sorting. `Directory.list` stays policy-free.
- (0.7.0) `spellings` (real path prefix → tree spelling) replaced `resolvedRoot`: the root's realpath plus each followed link's realpath. `localized` takes the longest prefix, root wins ties. The single tree watch is `[root] + targets`, rebuilt in `followedChanged`.
- (0.7.0) git lists a symlink as `! name`, never `name/`, so links never become nested candidates on their own. The engine adds followed links to `load`'s candidate list; `discover` walks up from the link path, so the repo registers in link spelling. A link in a root that is no repo registers itself (`refreshFollowed`).
- `resolvingSymlinksInPath()` STRIPS `/private` (gives `/var/…`), unlike `realpath(3)`. Tests that compare against FSEvents paths must use `realpath`.
- `FakeWatcher.watched` holds the engine's git-dir watches too; pick the tree's watch by `first == root`.

- (0.10.0) `scrollIndicatorHideDelay`: `.scrollIndicators(.never)` + `ThinScrollIndicator` overlay. The
  offset comes from a `GeometryReader` preference in the named space `swift-tree.scroll` (macOS 14;
  `onScrollGeometryChange` is 15). Only an offset change shows it, so a folder opening doesn't.
  `onPreferenceChange`'s closure is nonisolated under Swift 6: wrap the body in
  `MainActor.assumeIsolated`. Thumb math is `IndicatorThumb` (unit-tested).

## Testing seams
- `FileTree(root:options:watcher:lister:git:onError:)` is the internal init: inject
  `FakeWatcher` (per-subscription `emit`), a fake `GitRunner`, or a counting lister.
- `await tree.started?.value` = first full git load done. Later async effects: `eventually { }`.
- Simulate a git command: run it, then `watcher.emit` a path inside the repo's
  `--absolute-git-dir`, which is what FSEvents would report.

## Demo app
- `demo/` is its own SwiftPM package (path dep `..`), so consumers never resolve it. `make demo`
  = build + launch (`ROOT=<folder>` optional); `make demo-test` = build + test, the CI gate.
  Never point CI at `make demo`: it opens a window and never exits. Format paths list `demo/Package.swift demo/Sources demo/Tests`, never plain
  `demo` (that would lint `demo/.build`).
- `swift run --package-path demo SwiftTreeDemo -root <folder>` skips the picker. A bare path arg
  opens no window (AppKit treats it as a file to open).
- Apply rebuilds the `FileTree` (options are `let`); only `showHiddenFiles` applies live.
- The view is flat rows, not `List`: `ScrollView` + `LazyVStack(spacing: 0)` over
  `FileTree.visibleRows()` (depth-first, reads only expanded folders). macOS `List` adds row insets
  and a minimum height that break compact, gap-free rows and indent guides.
- ALL row geometry (height, indent, icon width, branch font) comes from `RowMetrics(fontSize:)`.
  Tune ratios there only. Indent guides are drawn per row at full height so segments join.
- The tree paints `.background(.background)` inside the theme environment; without it, a
  light-theme tree over a dark host is unreadable.
- To screenshot expanded folders without clicking: temporarily `setExpanded` paths in
  `DemoModel.rebuild`, capture, revert.
- README screenshots = `docs/screenshots/demo-{dark,light}.png`, the demo opened on this repo at
  1280×1000. Recipe: temp patch in `DemoApp.init` (theme from a `-theme` default, branch names on,
  expand `.github/workflows` + `Sources/SwiftTree`), and after ~4 s `NSApp.activate()`, set the
  window frame, and call `model.clicked(info(README.md))` (earlier = inspector shows no git status
  yet; inactive window = gray toggles). Capture by window id, then `git checkout` the patch.
- `options.theme` (a SwiftUI `ColorScheme`, default `.dark`) is applied by `FileTreeView` via
  `.environment(\.colorScheme)`, scoped to the tree. Never `.preferredColorScheme` in the library:
  that changes the host's window. Default dark changed 0.1.0's follow-the-system look.
- (0.8.0) Decorations: pill text comes from `FileTree.decoration(of:)` (mode → badge / `git.branches` / nil, then `hiddenDecorations`), so modes are unit-tested without rendering; the view only styles. `.gitBranch` makes `branch(of:)` nil so the branch shows once. Overrides key on pill text, not branches, so they also cover badges like "mirror".
- (0.9.0) `FileTree.options` is a settable `var` (sol-app themes swap explorer colors on the dark/light
  toggle). The view reads `tree.options` each draw, so display fields apply live; the git engine, lister
  and devicons capture theirs at init — keep it that way rather than rebuilding them on set.
