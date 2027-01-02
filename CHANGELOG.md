# Changelog

All notable changes to Venera Lean are documented in this file, newest release first.

The format follows [Keep a Changelog 2.0.0](https://keepachangelog.com/en/2.0.0/), and versions use [Calendar Versioning](https://calver.org/) (`YYYY.MM.N`) with a separate build number in `pubspec.yaml`.

## [2027.1.1] - 2027-01-03

### Changed

- Comic details: Download and Re-download use the same surface style as Like and Comments instead of an outlined style.
- Comic source settings: options, account rows, library entries and the readability check use the Settings row layout, with the value shown in the row and choices picked from a pop-up menu.
- Page navigation: search results and comic lists share one page selector with filled Back and Next buttons; when the last page is unknown, Next stays enabled.
- Jump to page: the dialog starts with the current page filled in, shows an invalid page message inside the field, submits with Enter and has a Cancel button.
- Menus: long-press and action menus use 35dp items instead of 48dp.
- Text selection: copy, cut, paste, select all and other selection menus in text fields, selectable text, comments, logs and error details use the app menu panel with icons.
- Favorites and local comics search: tags match any part of a tag or its Chinese translation instead of the exact tag or the text after its first colon.
- Local comics search: keywords follow the favorites search rules, splitting on spaces so every word must match, ignoring case unless the query contains a capital letter, and matching simplified and traditional Chinese interchangeably.

### Fixed

- Settings: the divider between the settings list and the detail pane stays visible over the blurred header on wide windows.

## [2027.1.0] - 2027-01-01

### Changed

- Appearance: light and dark themes use warm paper-toned neutral surfaces, a shared type scale and pill-shaped buttons; accent colors follow the chosen theme color.
- Navigation: the selected row in the main sidebar, Settings categories and the favorites sidebar shares one rounded highlight instead of a left indicator bar.
- Settings: rows are grouped into cards with dividers, search uses a rounded field, and sub-pages keep consistent spacing.
- Categories: switching sub-tabs slides in the direction of the selected tab, as in Explore.
- Comic details: the main button reads Start before the first read and Continue afterwards, with the saved chapter and page shown after Continue.
- Comic details: Start over is in the more menu and on a long press of Continue; the separate Start button and history chip are gone.
- Comic details: the Share button is removed from the action bar.
- Comic details: on compact screens Start and Favorite share the first row, with Download, Re-download, Like and Comments below.
- Comic details: tags use neutral chips, and the first tag group's labels are shown as headings instead of per-tag colors.
- Comic sources: the source list, library, binding and update-check pages are restyled around cards and compact row actions.
- Favorites: folder cards and the local and network favorites screens share the new card styling.
- Dialogs: the remaining system dialogs, including background task details, random comic, project notice, read later search, update prompt and WebDAV fields, use the app dialog layout with a header and close button.
- Dialogs: the update prompt is titled "Update available" with the release name and version in the body, and the unavailable search source chooser is titled "Choose search source".
- Overlays: dialogs, side bars, pop-ups, flyouts, the loading dialog and the task panel dim the background by one shared amount, 28% in light and 42% in dark.
- Background tasks: the expanded task card uses the theme's container color with an outline.
- Window: the desktop title bar no longer shows the "Venera Lean" label, leaving the whole strip for dragging the window.
- Theme colors: the color picker previews with the same paper surfaces as the app.

### Fixed

- Reader: turning a page manually restarts the auto page turn countdown.
- Pages: bottom padding includes the system navigation bar, so the end of a page is no longer hidden behind it.
- Contrast: switches, scrollbars, text fields and outlined buttons use stronger outlines, and filled buttons pick a readable text color for custom colors.
- Dialogs: destructive confirm buttons use the error color's readable text, and dialogs without a close action no longer show a disabled close button.
- Accessibility: setting rows, switches and icon buttons have 48×48 touch targets, switches announce their on/off state, disabled rows announce they are disabled, and icon-only buttons carry tooltips.

## [2026.12.13] - 2026-12-27

### Fixed

- Reader: on Android, the system bars reappear while the toolbar slides in, so the toolbar no longer shifts by the system bar height when the slide finishes.

## [2026.12.12] - 2026-12-26

### Added

- Settings: a search box (Ctrl+F on desktop) finds settings by name, description and synonyms, then opens the category and highlights the matching row.
- Settings: rows that differ from their default show a reset button.
- Settings: Restore default settings resets app preferences on the device while keeping accounts, sources, favorites, history, block lists, page lists and per-comic overrides.
- Sidebar: on wide windows the main sidebar collapses to an icon rail from its toggle or the Sidebar setting, and the choice is remembered.

### Changed

- Settings: categories are now Reading, Appearance, Browse & Search, Favorites, Local & Downloads, Backup & Sync, Network & Security, Advanced and About.
- Settings: detail pages open inside the settings pane instead of as overlay dialogs.
- Settings: Reading shows whether it edits global, this-device or this-comic settings.
- Settings: setting rows share one consistent control layout.
- Settings: switching categories or leaving an unfinished form asks before discarding unsaved changes.
- Explore: sub-tabs slide in the direction of the selected tab instead of crossfading.
- Explore: jumping across several tabs slides one page and skips the tabs in between.
- Navigation: pushed pages slide in while the page beneath shifts back and darkens.
- Navigation: pages opened from the wide sidebar or between siblings in a wide detail pane still fade.
- Explore: returning to the Explore tab keeps its scroll position.
- Explore: tapping the active Explore tab scrolls the page to the top.
- Reader: local pages decode directly from the file path.
- Reader: local pages that fit the reader's pixel budget are no longer decoded at full size and rescaled.
- Reader: dragging the page slider combines rapid jumps so only the latest target is decoded before switching.
- Reader: cancelling a slider drag returns to the page where the drag started.
- Scrolling: mouse wheel and touchpad scrolling ease with a damped spring instead of restarting a tween on every event.

### Removed

- Main page: the Customize home and Search pane actions are removed.

### Fixed

- Settings: per-comic and per-device reader overrides now apply to all reader settings instead of being ignored by some of them.
- Settings: changing or resetting per-comic and per-device reader settings saves immediately.
- Settings: toggle rows respond to taps anywhere on the row.
- Settings: settings that depend on another setting follow its effective value.
- Favorites: switching tabs in the compact layout no longer flashes or shifts the fading pages.
- Favorites: the compact favorites overview keeps its top offset when a detail opens.
- Favorites: a detail selected in the wide layout no longer carries over into the compact layout, which now opens on the favorites overview.
- Favorites: the folder header no longer flashes a back arrow while navigating nested folders on a wide window.
- Tabs: switching tabs while a page is open over the tabs changes tabs without crossfading behind the closing page.
- Scrolling: reversing the scroll direction at the top or bottom edge no longer jumps to the target position.

## [2026.12.11] - 2026-12-24

### Changed

- Settings: detail rows fill the whole detail pane instead of stopping at 840px on wide windows.
- Navigation: opening a page from a wide sidebar and switching between sibling pages in a detail pane fade instead of sliding, while opening a detail from a list keeps the slide transition.
- Tabs: category and Explore tab switches crossfade over an opaque surface instead of sliding, so the pages no longer overlap mid-switch.
- Favorites: switching to another tab and back returns to the same folder, and tapping the Favorites tab while already on it returns to the folder list.

### Fixed

- Comic details: preview images cropped from a sprite sheet show one page per frame instead of overlapping pages or blank frames.
- Android: the app no longer stops updating the screen after launch when background sync starts, so taps no longer need a rotation to show their result.
- Settings: switching categories slides the new page in over the previous one instead of letting the outgoing page cover it.
- Settings and Favorites: on a narrow window the list page no longer shifts when a detail page opens over it.
- Favorites: a Favorites tab hidden in a background tab no longer hides the Home shell header.
- Startup: tag data, the cookie jar and cache and favorites maintenance wait for the first rendered frame instead of starting during startup.
- History: clearing history while the History tab is in the background no longer drops the entries added right after the clear.
- Reader: changing chapters prefetches the new chapter's pages instead of keeping the previous chapter's prefetch state when the page number stays the same.
- Local comics: deleting a comic whose folder was replaced by a symlink no longer deletes the linked folder outside the library.

## [2026.12.10] - 2026-12-23

### Added

- Source management: tapping a source header collapses or expands its settings and account section.

### Changed

- Startup: the main window appears after the first frame is rendered, and comic sources load after the home screen appears instead of during startup.
- Tabs: switching tabs keeps each tab's page state, scroll position and loaded content.
- Home: recent items and favorite folder previews show placeholders while local data loads, and changing one folder refreshes only that preview.
- Details: favorite folder information loads after the comic details appear, so the details open sooner.
- Reader: tapping the left or right edge turns the page immediately, and double-tap zoom applies to the center area.
- Reader: the page slider previews the target page while dragging and turns to it on release.
- Reader: long strips and very large gallery pages are decoded within memory limits, so extreme pages may render at reduced resolution; JXL and AVIF images are decoded in background workers.
- Search: suggestions wait for a short pause while typing and stay unchanged during IME composition.
- Settings: slider changes are applied and saved when the thumb is released.
- Loading dialogs: progress and message updates keep the dialog width steady, and identical toast messages are merged with at most three shown at once.
- Local comics and image favorites: chapter thumbnails are listed once per chapter and cached, and thumbnails load without blocking the window.
- Source editor: script files are read and written asynchronously.
- Window: window position and size are saved shortly after resizing or moving instead of on every timer tick.
- Library sorting: source and library order changes are saved once when the drag ends.
- Reader: the status clock updates once a minute and toolbar visibility animations no longer rebuild the page.

### Fixed

- WebView login: progress and title updates no longer rebuild the whole login page.
- Loading dialogs: cancelling an archive extraction or CBZ import no longer blocks the window and cleans up temporary files.
- App updates and verification: file hashes and database checks run in background workers instead of freezing the window.

## [2026.12.9] - 2026-12-23

### Changed

- Window layout: resizing across a breakpoint switches between the phone, rail and expanded layouts in the same frame instead of playing a size animation.
- Header: every page uses one 52px header, and a detail page on a narrow window no longer stacks a second header under the shell bar.
- Favorites: a folder's search text, multi-select state, scroll position and nested network folders are kept when the window is resized between the side-by-side and single-page layouts.
- Favorites: on a narrow window the hidden sidebar is no longer reachable with Tab or read by screen readers.
- Settings: the selected category and its page are kept when the window is resized between the side-by-side and single-page layouts, and Back from a category on a narrow window returns to the category list.
- Settings: rows are capped at 840px wide and aligned to the left on wide windows.
- Motion: tab switches, detail navigation, menus, dialogs, flyouts and toasts use the same durations and curves, and they become instant when the system reduce-motion setting is on.
- Comic details: opening a comic uses the horizontal page transition.
- Scrolling: dialogs, menus and the image favorites chart use the app's smooth mouse-wheel scrolling.
- Sidebar: each item on the folded rail shows a tooltip on hover.
- Sidebar: the current item is marked as selected for screen readers.

### Removed

- Comic details: cover images no longer animate from a list tile into the detail page.

## [2026.12.8] - 2026-12-22

### Added

- Search: tag suggestions can be navigated with the arrow keys, accepted with Tab or Enter, and dismissed with Esc without clearing the field, and the highlighted suggestion scrolls into view.

### Changed

- Download queue: pause, resume, retry, cancel and Move to First controls now live on each download's row in Background tasks, which shows the download speed and a Queued state for waiting downloads.
- Background tasks: the panel uses one card layout with a status icon, an inline primary action and an expandable section for errors and secondary actions, and the list is capped in width on large screens.
- Favorites: on wide windows the sidebar is the folder root and the selected folder is restored on the next launch, while on narrow windows folders open over the Favorites overview with a slide transition.
- Local favorites: back exits multi-select and search before leaving the folder, and tapping the Favorites tab returns to the bottom of the folder stack.
- Favorites: local and network folder actions moved from the top app bar into menus on the Local and Network sections of the sidebar and overview.
- Local comics and local favorites: opening search starts with an empty field, and closing search clears it.

### Removed

- Settings → Local Favorites: the "Tap favorite folder name" option is removed, and tapping a folder title no longer opens the folder sidebar or returns to the overview.
- Download queue: the separate downloading page and the "Tasks" button on the local page are removed.

### Fixed

- Local comics: cached sizes saved without page counts are measured again so the JXL and Partial JXL badges appear for comics already in the size cache.
- Search: accepting a tag suggestion whose translated name was typed replaces the typed text instead of appending the tag after it.
- Downloads: a cancelled download keeps a Cancelled record in Background tasks after cleanup, and a failed download stays pinned with Retry until it is retried or cancelled.
- Downloads: removing the running download starts the next queued one, and downloading the same comic again replaces the finished record.
- Archive downloads: the approval prompt says when a single file inside the archive exceeds the limit instead of reporting the archive's expanded size.
- Read later: pressing Enter in the search dialog applies the search.

## [2026.12.7] - 2026-12-21

### Added

- Local comics: tiles show a "JXL" badge on the cover when every page is already JPEG XL and "Partial JXL" when only some pages are, and "Compress to JPEG XL" is hidden when every selected comic is already fully JPEG XL.
- Comic tiles: a comic in the online favorites of a logged-in source shows an orange badge beside the local favorite mark, controlled by "Show online favorite status on comic tile" in Settings → Explore.
- Favorites: "Sync online favorites" in the overview menu reads every page of the logged-in sources' online favorites as a cancellable background task and updates the tile badges from the result without changing the favorites, with progress shown per source.

### Changed

- Compress to JPEG XL: a page whose JPEG XL output is not smaller than the original is left untouched and counted as skipped, instead of growing the file and deleting the original.
- Comic details: opening the favorite panel reuses the folders and favorite state the page already loaded instead of requesting them again.
- Requests: open comments and preview thumbnails on comic details no longer send the same request twice when loading starts or finishes, and repeated taps while an explore or favorites page loads no longer repeat the request.

### Fixed

- Explore pages and multi-folder favorites: a failed request shows its error and stops loading instead of spinning indefinitely.
- Comments: a page that finishes loading after the comment thread was reloaded no longer overwrites the newer list.
- History covers: a cover missing from the cache waits for the refreshed cover from the source instead of loading the stale one alongside it.

## [2026.12.6] - 2026-12-19

### Added

- JPEG XL: local comics with `.jxl` pages open in the reader on Windows and Android, with the libjxl and Brotli libraries bundled in the Windows installer, portable zip and APKs.
- Local comics: "Compress to JPEG XL" recompresses a comic's pages at distance 1, deletes the replaced originals and refreshes the cover and library size; the action starts directly as a background task with progress, cancellation and a saved-size summary.
- Comic details: the chapter picker and archive download dialog offer "Convert to JPEG XL" for that download, defaulting to the automatic compression setting and persisted in the download queue.
- Settings → Network: "Compress downloaded comics to JPEG XL" turns on automatic compression after downloads where libjxl is available, off by default.
- Background tasks: actionable rows expand in place to show Cancel, full errors with Copy, or the result action, with an animated expansion and right-aligned buttons.
- Reader: local comics preload upcoming pages through the image cache, so page turns do not wait on decoding.

### Changed

- Local page: tag chips are laid out once and reused, and the first frame stays within the frame budget.
- Search: long suggestion text stays on one line and fades out horizontally instead of wrapping.
- JPEG XL: decoding uses libjxl's thread pool and persistent worker isolates, compression overlaps decoding the next page with encoding the current one, and opaque pages skip premultiplying, making page turns and compression faster.
- Compress to JPEG XL: animated pages such as animated WebP are left untouched instead of being flattened to their first frame, and the faster encoder preset produces about the same size in roughly half the time.
- Background tasks: task rows and detail dialogs use one compact summary for progress, phase and errors, and loading dialogs keep a fixed title separate from phase text.
- Confirm dialogs: the dialog fades out smoothly before the confirmed action starts.

### Fixed

- Reader: a comic that resolves to zero pages renders an empty page instead of throwing a RangeError.
- CBZ export: JPEG XL pages and covers are converted to PNG so the exported archive opens in other readers.

## [2026.12.5] - 2026-12-14

### Fixed

- Reader: toggling fullscreen with F12 no longer flashes a white screen.

## [2026.12.4] - 2026-12-14

### Changed

- Windows: the window is driven through the platform's own window layer instead of the plugin that wrapped it, so the first start after this update moves the window once while its saved position is rewritten; it stays put from then on.

## [2026.12.3] - 2026-12-13

### Changed

- Comic details page: the comments, favourites and download chapter side bars open inside the page instead of over the whole window, so the navigation pane stays in view.

### Fixed

- Comic details page: a link in a comment opens its page and stays there, and Back returns to the comment page. The target used to be pushed and popped again before its first frame, which made the link look dead.
- Search: the settings dialog's Confirm button is pinned to the bottom of the card instead of sitting on its edge, and it no longer scrolls away when a source offers many option groups.

## [2026.12.2] - 2026-12-11

### Changed

- App update dialog: the title and the buttons stay fixed and only the release notes scroll, so a long body no longer pushes Update below the fold.

### Fixed

- App update dialog: the release notes are rendered as formatted text — headings, lists, bold, inline code, tables and links that open in the browser — instead of showing `##` and `**` as typed.
- Comic sources: a long image-processing script from a source reaches the app again. JM's descramble script used to arrive empty, so its page images came out with their strips in the wrong order.
- Comic sources: page images cached before that fix are downloaded once more instead of staying scrambled until the seven-day cache expires.

## [2026.12.1] - 2026-12-08

### Added

- Tag chips: the icons the e-hentai database draws for 19 tags, among them school swimsuit, yuri, pokemon, love live and touhou project, appear before the translated name on cards and on the details page.

### Changed

- Tag suggestions: the bundled tables take upstream's five new tags and the rename of `artist:3x3`.
- Scoop: the manifest refreshes as soon as a release is published instead of waiting for the six-hour schedule.

### Fixed

- Tag chips: a translated name shows the name alone again. The current e-hentai tables carry an image in front of 66 names, and the chip printed that markup instead of the name.

## [2026.12.0] - 2026-12-06

### Added

- Network favorites: a source with folders offers its search action before a folder is opened, and the search page has a scope bar that switches between all favorites and one folder and re-runs the keyword on every change.
- Network favorites: the search page suggests tags while typing, and a picked tag is inserted into the field without starting a search.
- Settings → App: "Extraction size limit" sets the budget for downloaded and imported archives from 256 MB to 64 GB, 1 GB by default.
- Comic details: a downloaded comic's action reads Re-download, opens the usual chapter picker with downloaded chapters selectable and preselected, and still opens an archive source's resolution list.
- Local page: sorting gains ascending and descending storage usage, and a size sort measures comics that have no stored size in the background while a progress row counts them.
- Tag suggestions: location tags are suggested and translated.

### Changed

- Tag suggestions: the bundled e-hentai tables are rebuilt from the current upstream database, 45,116 tags instead of 34,956, so names added since October 2024 are suggested.
- Downloads: a re-download writes into a staging folder and replaces a chapter only when it is complete, so cancelling, pausing or a crash leaves the published copy readable.

### Fixed

- Tag suggestions: a multi-word prefix narrows the list to that whole span, so `big b` no longer lists every tag that starts with `b`, and a span that matches nothing falls back to its last word.
- Tag suggestions: a typed namespace such as `female:big` keeps the list inside that table, and picking a candidate replaces the typed token instead of inserting a second prefix.
- Search: a multi-word tag is inserted with double quotes, which e-hentai matches; single quotes were searched literally.
- Download: an archive that expands past the extraction limit is kept and waits in the task center with its measured size instead of failing after the transfer, and "Allow once" on its row extracts the file already on disk.
- Favorites: long folder names truncate with an ellipsis instead of wrapping or overflowing, in the sidebar, the folder tiles, the move/copy list, the export and reorder dialogs and the details page's favorite panel.

## [2026.11.2] - 2026-11-28

### Added

- Reader: `Ctrl` plus an arrow key steps a single image when a screen shows several, instead of turning the whole screen. Works in a multi-image gallery and in a two-page spread.
- Reader: the step follows the existing arrow mapping — right-to-left reading advances with `Ctrl+Left`, the vertical gallery uses `Ctrl+Down` — and holding the key keeps stepping. At the end of a chapter the key still changes the chapter.

### Fixed

- Reader: shortcuts no longer fire while a text field has focus. `Ctrl+Left` and `Ctrl+Right` inside a chapter comment field move the caret, a space stays a space, and `F12` no longer toggles fullscreen.

## [2026.11.1] - 2026-11-23

### Changed

- Local page: cards show their source and on-disk size from a cached value measured once on a worker isolate, instead of walking the comic directory on every visit.
- Local page: covers decode at card size, so the first 36 cards need 36.6 MiB of image cache instead of 118.0 MiB, and a second visit does not decode them again.
- Local page: favorite and history badges are read once per list instead of once per card, and clipped tags no longer take part in layout.
- Search: the local page, favorites and history read the database once and filter in memory, with the same simplified/traditional, case and hyphen handling in favorites.
- Search: network favorites search through the source and page through its results.
- History: `history.db` gains a time index, so the home history strip and the history page open and refresh faster.
- History: the "finished" filter is one snapshot query.
- Cards: in detailed mode the corner badge is pinned to the cover label corner, and brief and detailed modes share one set of cover labels.
- Toolchain: Flutter 3.50.1 with the design library moved to `material_ui`, quickjs-ng 0.18.0, archive 4.7.1, and Android Gradle 9 / AGP 9.3, which makes building need JDK 21.

### Fixed

- Windows: fast scrolling through the local page or any long list no longer crashes. Flutter 3.50's ANGLE submits frames and uploads textures on the same D3D11 context, which the driver aborts without a Dart-side log; the Windows runner now enables D3D11 multithread protection for the ANGLE device.

## [2026.11.0] - 2026-11-17

### Added

- Reader: space toggles auto page turning, with a play/pause icon in the centre of the screen.
- Reader: several images on one screen keep their own aspect ratio and fill the screen as one group, and neighbouring page sizes are resolved before the turn, so the layout does not shift on the first frame after it.
- Local page and the home "Local" block: a click opens the reader directly, with the details page in the context menu.
- Settings → App: a one-shot "Migrate from Venera Prime" entry that imports an upstream `.venera` backup.

### Changed

- **Breaking:** the install identity is Venera Lean's own — Android package `io.github.arteiimis.venera`, Windows data directory `%APPDATA%\Arteiimis\Venera Lean`, executable `venera-lean.exe`. It installs alongside Venera Prime instead of updating it, and the two apps do not read each other's data.
- Version line is CalVer (`YYYY.MM.N`) with build numbers from 30001, and the in-app updater only checks this repository's releases and only accepts assets under its `releases/download/` path.
- **Breaking:** backups move to `format: 2` with a `product: venera-lean` marker and the `lean-` prefix on WebDAV file names. Venera Prime cannot read these backups and this app reads Prime backups only through the migration entry, but both can keep their files in one remote directory.

### Removed

- **Breaking:** reading statistics, follow updates, the toolbox and the reader page margin setting. Migrating from Venera Prime does not bring reading statistics or follow updates back.

### Fixed

- Database work no longer stalls the UI under disk pressure: WAL commits, batched cache access writes and a single schema check at startup, and the Windows watchdog stops exiting the app after a few seconds of jank.

[2027.1.1]: https://github.com/Arteiimis/venera-lean/compare/v2027.1.0...v2027.1.1
[2027.1.0]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.13...v2027.1.0
[2026.12.13]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.12...v2026.12.13
[2026.12.12]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.11...v2026.12.12
[2026.12.11]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.10...v2026.12.11
[2026.12.10]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.9...v2026.12.10
[2026.12.9]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.8...v2026.12.9
[2026.12.8]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.7...v2026.12.8
[2026.12.7]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.6...v2026.12.7
[2026.12.6]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.5...v2026.12.6
[2026.12.5]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.4...v2026.12.5
[2026.12.4]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.3...v2026.12.4
[2026.12.3]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.2...v2026.12.3
[2026.12.2]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.1...v2026.12.2
[2026.12.1]: https://github.com/Arteiimis/venera-lean/compare/v2026.12.0...v2026.12.1
[2026.12.0]: https://github.com/Arteiimis/venera-lean/compare/v2026.11.2...v2026.12.0
[2026.11.2]: https://github.com/Arteiimis/venera-lean/compare/v2026.11.1...v2026.11.2
[2026.11.1]: https://github.com/Arteiimis/venera-lean/compare/v2026.11.0...v2026.11.1
[2026.11.0]: https://github.com/Arteiimis/venera-lean/releases/tag/v2026.11.0
