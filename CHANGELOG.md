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
