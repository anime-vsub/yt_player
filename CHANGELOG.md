# [0.2.0](https://github.com/anime-vsub/yt_player/compare/v0.1.0...v0.2.0) (2026-12-20)


### Features

* support web alongside android, ios, linux, macos and windows ([d380586](https://github.com/anime-vsub/yt_player/commit/d380586f55a6ad4cded4e7a5169bf982ca269747))

# Changelog

## Unreleased

### Added

- Web support: the package now declares and builds for Android, iOS, Linux,
  macOS, Windows and web. HLS/MP4 playback uses `media_kit`'s web player, the
  YouTube IFrame renders inside `webview_all`, and browser fullscreen is
  requested through the Fullscreen API.
- `SystemBrightnessCapabilities` / `SystemBrightnessWriteSupport`: package-owned
  brightness capability types so hosts no longer depend on
  `device_screen_brightness` types.

### Changed

- WebView playback moved from `webview_flutter` to `webview_all`, which
  implements the same API on Android, iOS, macOS, Windows, Linux and web.
- Ambient analysis falls back to a pure-Dart palette and blurred-frame encoder
  on web (and when the Rust bridge fails); poster fetching uses `package:http`
  and omits forbidden browser headers on web.
- System volume/brightness moved behind a conditional backend: native keeps
  `volume_controller`, `device_screen_brightness` and the Linux logind path,
  web reports them unavailable so playback falls back to player volume and
  software dimming.
- `PlayerController` applies mpv properties (`load-scripts`, `audio-file`)
  through a conditional helper so the native backend is only touched on
  platforms with libmpv; browser media requests skip forbidden headers.

### Fixed

- `release.yml` now verifies and releases on `main` and publishes to pub.dev
  from the same workflow on the new tag ref (required by pub.dev OIDC);
  `publish.yml` was merged into it.

## 0.1.0

- Initial standalone release (published on pub.dev as `yt_player_kit`).
- Cross-platform native HLS/MP4 playback through `media_kit`, with YouTube
  IFrame playback on Android/iOS/macOS.
- Customizable YouTube-style overlay: theme tokens, caption styles, progress
  delegate, system volume/brightness controls, pinch zoom, skip prompts,
  heatmap/storyboard previews and ambient lighting.
- English/Vietnamese ARB localizations (`YtPlayerLocalizations`).
- Ambient palette/frame analysis shipped through a Native Assets Rust core;
  media resolution and subtitle fetching are injected by the host through
  `PlayerServices`.
