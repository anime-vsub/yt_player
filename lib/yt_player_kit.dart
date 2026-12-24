/// Standalone cross-platform video player package.
///
/// Public API:
/// * [PlayerScreen] — full playback screen (embedded or route).
/// * [PlayerOverlay] / [PlayerTheme] — customizable control surface + tokens.
/// * [PlayerSource] / [PlayerMediaDetail] — engine-agnostic media models for
///   YouTube, HLS, MP4 and embedded sources.
/// * [PlayerServices] — injectable resolver/subtitle/ambient callbacks; ambient
///   analysis is backed by this package's Rust core by default.
/// * [AmbientLightController] and `Ambient*` widgets — YouTube-style backdrop.
library;

export 'l10n/gen/app_localizations.dart';
export 'src/core/caption_style.dart';
export 'src/core/player_core.dart';
export 'src/core/player_error_view.dart';
export 'src/core/player_helpers.dart';
export 'src/core/player_theme.dart';
export 'src/core/system_brightness.dart';
export 'src/core/system_controls.dart';
export 'src/models/media_metadata.dart';
export 'src/models/player_models.dart';
export 'src/models/player_progress.dart';
export 'src/player/ambient_light.dart';
export 'src/player/episode_browser.dart';
export 'src/player/playback_engine.dart';
export 'src/player/player_controller.dart'
    show PlayerController, PlayerStateView;
export 'src/player/player_overlay.dart'
    show PlayerOverlay, isCompactPlayerLayout;
export 'src/player/player_screen.dart' show PlayerScreen, PlayerScreenState;
export 'src/player/player_season_controller.dart';
export 'src/player/player_segments.dart';
export 'src/player/player_zoom.dart';
export 'src/player/subtitle_cues.dart';
export 'src/player/youtube_policy.dart';
export 'src/player/youtube_view.dart';
