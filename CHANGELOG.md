# Changelog

All notable changes to Venera Lean are documented in this file.

The format follows [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/), and versions use CalVer (`YYYY.MM.N`) with a separate build number in `pubspec.yaml`. Since 2026.11.0 the Android package `io.github.arteiimis.venera`, the Windows data directory `%APPDATA%\Arteiimis\Venera Lean` and the backup format (`format: 2`, `product: venera-lean`) are stable; a release that changes them must say so in its own section.

## [Unreleased]

## [2026.11.2] - 2026-11-28

### Added

- Reader: `Ctrl` with the arrow keys steps a single image per press when a screen shows several (multi-image gallery or two-page spread) instead of a whole screen; the direction follows the existing arrow mapping (right-to-left reading advances with `Ctrl+Left`, the vertical gallery uses `Ctrl+Down`/`Ctrl+Up`), holding the key keeps stepping, and single-image screens, chapter boundaries and continuous or waterfall modes still turn pages and chapters as before.

### Fixed

- Reader: shortcuts no longer fire while a text field has focus, so `Ctrl+Left`/`Ctrl+Right` inside a chapter comment field move the caret instead of the page, a space no longer toggles auto page turning and `F12` no longer toggles fullscreen.
- Reader: a one-image step taken while a page-turn animation was still running cancelled the turn but let the animation land afterwards and undo the step; the step now stops the controller on the visible page first.

## [2026.11.1] - 2026-11-23

### Changed

- Local page: the card shows its source and on-disk size from a cached per-comic value measured on a worker isolate instead of walking the directory on every visit; covers decode at card size, so the first 36 cards dropped from 118.0 MiB to 36.6 MiB of image cache and a second visit no longer re-decodes them; favorite and history badges are read once per list instead of once per card, and clipped tags no longer all take part in layout.
- Search: the local page, favorites and history read the database once and filter against an in-memory index, keeping simplified/traditional, case and hyphen handling consistent in favorites; network favorites search through the source and page through results.
- History: `history.db` gains a time index so the home history strip and the history page open and refresh faster, and the "finished" filter is one snapshot query.
- Cards: the corner badge in detailed mode is pinned to the cover label corner, and brief and detailed modes share one set of cover labels.
- Toolchain: Flutter 3.41.4 → 3.50.1 with the design library moved to `material_ui`, quickjs-ng 0.18.0, archive 4.7.1, Android Gradle 9 / AGP 9.3 (building needs JDK 21; artifacts and install flow unchanged).

### Fixed

- Windows: fast scrolling through the local page or any long list no longer crashes. Flutter 3.50's ANGLE submits frames and uploads textures on the same D3D11 context, which the driver aborts without a Dart-side log; the Windows runner now enables D3D11 multithread protection for the ANGLE device, and 120 consecutive flicks of the local page produced no crash and no dump.

## [2026.11.0] - 2026-11-17

### Added

- Reader: space toggles auto page turning and shows a play/pause icon in the centre of the screen.
- Reader: several images on one screen keep their own aspect ratio and fill the screen as one group, and the neighbouring page sizes are resolved before the turn so the layout does not shift on the first frame after it.
- Local page and the home "Local" block: a click opens the reader directly, with the details page in the context menu.
- Settings → App: a one-shot "Migrate from Venera Prime" entry for upstream `.venera` backups.

### Changed

- Version line is CalVer (`YYYY.MM.N`) with build numbers from 30001, and the in-app updater only checks this repository's releases and only accepts assets under its `releases/download/` path.
- Own install identity: Android package `io.github.arteiimis.venera`, Windows data directory `%APPDATA%\Arteiimis\Venera Lean` and executable `venera-lean.exe`, so both apps can be installed side by side.
- Backups move to `format: 2` with a `product: venera-lean` marker and the `lean-` prefix on WebDAV file names, so they coexist with Prime backups in one remote directory.

### Removed

- Reading statistics, follow updates, the toolbox and the reader page margin setting.

### Fixed

- Database work no longer stalls the UI under disk pressure: WAL commits, batched cache access writes and a single schema check at startup, and the Windows watchdog stops exiting the app after a few seconds of jank.

[Unreleased]: https://github.com/Arteiimis/venera-lean/compare/v2026.11.2...HEAD
[2026.11.2]: https://github.com/Arteiimis/venera-lean/compare/v2026.11.1...v2026.11.2
[2026.11.1]: https://github.com/Arteiimis/venera-lean/compare/v2026.11.0...v2026.11.1
[2026.11.0]: https://github.com/Arteiimis/venera-lean/releases/tag/v2026.11.0
