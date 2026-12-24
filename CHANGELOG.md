## [0.6.5](https://github.com/anime-vsub/yt_player/compare/v0.6.4...v0.6.5) (2026-12-24)

### Bug Fixes

* **player:** group fullscreen actions into one blurred icon-only capsule

## [0.6.4](https://github.com/anime-vsub/yt_player/compare/v0.6.3...v0.6.4) (2026-12-24)

### Bug Fixes

* **player:** blur fullscreen action pills and align them to the right

## [0.6.3](https://github.com/anime-vsub/yt_player/compare/v0.6.2...v0.6.3) (2026-12-24)

### Bug Fixes

* **player:** always render ambient fallback palette before a frame is sampled

## [0.6.2](https://github.com/anime-vsub/yt_player/compare/v0.6.1...v0.6.2) (2026-12-24)

### Bug Fixes

* **player:** match cinema mode switch size to the autoplay control

## [0.6.1](https://github.com/anime-vsub/yt_player/compare/v0.6.0...v0.6.1) (2026-12-24)

### Bug Fixes

* **player:** prevent double toggle when tapping the cinema mode switch

# [0.6.0](https://github.com/anime-vsub/yt_player/compare/v0.5.0...v0.6.0) (2026-12-24)

### Features

* **player:** add fullscreen host actions, cinema mode toggle and ambient off mode

# [0.5.0](https://github.com/anime-vsub/yt_player/compare/v0.4.0...v0.5.0) (2026-12-24)


### Features

* **player:** expose source metadata, label builders and safer season/preview UX ([cbe2f3b](https://github.com/anime-vsub/yt_player/commit/cbe2f3b7ef7155a1003670af0db8d9800d205c77))

# [0.4.0](https://github.com/anime-vsub/yt_player/compare/v0.3.0...v0.4.0) (2026-12-24)


### Features

* **player:** add season browser and swipe-up storyboard preview ([d72b792](https://github.com/anime-vsub/yt_player/commit/d72b79293c134009c509fdf63fd460a3b62b4df5))

# [0.3.0](https://github.com/anime-vsub/yt_player/compare/v0.2.1...v0.3.0) (2026-12-21)


### Bug Fixes

* **hook:** build the Rust core from typed code-asset config ([a8c1511](https://github.com/anime-vsub/yt_player/commit/a8c1511116a12e161bb5f5a9a4d5820018ab892b))


### Features

* **player:** play YouTube natively on every platform ([e2d731f](https://github.com/anime-vsub/yt_player/commit/e2d731ff75a6eb16a71b6988f9bb72d1b612bcb9))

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
