import 'package:material_ui/material_ui.dart' show immutable;

/// Playback checkpoint emitted by the player to the host app.
@immutable
class PlayerProgress {
  const PlayerProgress({
    required this.seriesId,
    required this.seriesTitle,
    required this.poster,
    required this.groupIndex,
    required this.episodeIndex,
    required this.episodeLabel,
    required this.positionMs,
    required this.durationMs,
    required this.offsetMs,
    required this.dubEnabled,
    required this.updatedAt,
  });

  final String seriesId;
  final String seriesTitle;
  final String? poster;
  final int groupIndex;
  final int episodeIndex;
  final String episodeLabel;
  final int positionMs;
  final int durationMs;
  final int offsetMs;
  final bool dubEnabled;
  final DateTime updatedAt;

  double get percent {
    if (durationMs <= 0) return 0;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  bool get isFinished => durationMs > 0 && percent > 0.92;
}

/// Persistence hooks for resume position, dub offset/state and autoplay.
///
/// The host app passes an implementation backed by its own storage. The
/// defaults are in-memory/no-op so the player works standalone in demos/tests.
abstract class PlayerProgressDelegate {
  bool get autoplayEnabled => true;

  Future<void> saveAutoplayEnabled(bool enabled) async {}

  /// Stored dub offset for one episode; 0 when nothing was tuned.
  int offsetFor(String seriesId, int episodeIndex) => 0;

  Future<void> saveOffset(
    String seriesId,
    int episodeIndex,
    int offsetMs,
  ) async {}

  String? get savedDubEnabled => null;

  /// Highest episode index considered watched; used by drawer check marks.
  int watchedThrough(String seriesId) => -1;

  /// Saved progress fraction in `0..1` for one episode row, or zero.
  double episodeProgressFraction(String seriesId, int episodeIndex) => 0;

  Future<void> saveProgress(
    PlayerProgress progress, {
    bool force = false,
  }) async {}
}

/// Useful default for demos: keeps state for the lifetime of the player.
class MemoryPlayerProgressDelegate extends PlayerProgressDelegate {
  bool _autoplay = true;
  final Map<String, int> _offsets = {};
  final Map<String, PlayerProgress> _progress = {};

  @override
  bool get autoplayEnabled => _autoplay;

  @override
  Future<void> saveAutoplayEnabled(bool enabled) async {
    _autoplay = enabled;
  }

  @override
  int offsetFor(String seriesId, int episodeIndex) =>
      _offsets['$seriesId.$episodeIndex'] ?? 0;

  @override
  Future<void> saveOffset(
    String seriesId,
    int episodeIndex,
    int offsetMs,
  ) async {
    _offsets['$seriesId.$episodeIndex'] = offsetMs;
  }

  @override
  Future<void> saveProgress(
    PlayerProgress progress, {
    bool force = false,
  }) async {
    _progress[progress.seriesId] = progress;
  }

  PlayerProgress? progressFor(String seriesId) => _progress[seriesId];

  @override
  int watchedThrough(String seriesId) {
    final progress = _progress[seriesId];
    if (progress == null) return -1;
    return progress.isFinished
        ? progress.episodeIndex
        : progress.episodeIndex - 1;
  }

  @override
  double episodeProgressFraction(String seriesId, int episodeIndex) {
    final progress = _progress[seriesId];
    if (progress == null || progress.episodeIndex != episodeIndex) return 0;
    return progress.percent;
  }
}
