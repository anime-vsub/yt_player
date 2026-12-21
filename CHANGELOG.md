## [0.2.1](https://github.com/anime-vsub/yt_player/compare/v0.2.0...v0.2.1) (2026-12-21)


### Bug Fixes

* **deps:** bump media_kit_video to 2.0.1 and add a runnable example ([a196440](https://github.com/anime-vsub/yt_player/commit/a19644069640dc8c6fdefdede295bbc1c2aac08f))

# [0.2.0](https://github.com/anime-vsub/yt_player/compare/v0.1.0...v0.2.0) (2026-12-20)


### Features

* support web alongside android, ios, linux, macos and windows ([d380586](https://github.com/anime-vsub/yt_player/commit/d380586f55a6ad4cded4e7a5169bf982ca269747))

# Changelog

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
