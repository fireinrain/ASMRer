# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/), and this
project adheres to [Semantic Versioning](https://semver.org/).

## [2.0.0] - 2026-12-20

### Changed

- Renamed the project from Lisentme to **ASMRer**: SwiftPM package, module,
  executable, test target, bundle identifier, scripts, docs and environment
  variables. Existing settings and the saved login are migrated automatically.
- Apple Music inspired interface: collapsible sidebar, centered search,
  editorial home with a hero carousel and shelves, album-style work page with
  a track table, full-screen now playing with a lyrics mode, redesigned queue
  panel, always-on mini player and a three-column settings sheet.

### Added

- AirPlay route picker in the player bar and the now-playing screen.
- Menu bar extra: transport, shuffle/repeat, volume, sleep timer, open,
  settings and quit. The app stays resident after its window closes.
- Subtitle charset detection (BOM, UTF-16, ISO-2022-JP, UTF-8, Shift_JIS,
  EUC-JP, GB18030, Big5, EUC-KR, Windows-125x) with script consistency checks.
- RJ source id on the work detail page, DLsite review count and a review /
  translation entry point.
- Search result rows with tabs, and an album-style playlist detail page.

### Fixed

- The queue was limited to the first folder of a work; it now uses the whole
  selected media group, and repeated enqueues are de-duplicated.
- Player progress no longer re-renders the whole UI four times per second.
- Sidebar collapse state is shared through `AppModel`, so the toolbar button
  actually toggles it.
- Subtitle files are no longer decoded with the first charset that happens to
  accept the bytes (which produced mojibake).

## [1.0.0] - 2026-12-20

### Added

- Native SwiftUI macOS app that ports the ASMR.ONE VS Code extension.
- Browse the recommended, latest and popular catalogs, search works and
  filter by circle, voice actor, tag and price.
- Work detail page with tracks, subtitles, similar works, DLsite reviews
  and translation, resource preview and image cropping.
- Audio player with queue, shuffle, repeat, speed, volume and subtitle
  timeline; AVPlayer-backed with a `PlayerController` state machine.
- Favorites, playlists, history, downloads, local files and statistics.
- Account login/registration, guest mode, proxy detection and configuration,
  and a local HTTP media proxy written on top of Network.framework.
- Light and dark appearance with seven accent colors, and an in-app
  localization (Simplified Chinese, Traditional Chinese, English, Japanese).
- Universal app bundle (Apple Silicon and Intel) and GitHub Actions release
  workflow.

[2.0.0]: https://github.com/fireinrain/ASMRer/releases/tag/v2.0.0
[1.0.0]: https://github.com/fireinrain/ASMRer/releases/tag/v1.0.0
