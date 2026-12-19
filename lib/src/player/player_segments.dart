import 'dart:math' as math;

import '../models/media_metadata.dart';

/// A skippable section (intro/outro) drawn on the scrubber.
enum SkipSegmentKind { intro, outro }

/// One intro/outro range in the episode timeline.
class SkipSegment {
  const SkipSegment({
    required this.kind,
    required this.start,
    required this.end,
  });

  final SkipSegmentKind kind;
  final Duration start;
  final Duration end;

  /// Stable identity used to remember a dismissed/skipped prompt.
  String get id => '${kind.name}:${start.inMilliseconds}:${end.inMilliseconds}';

  bool contains(Duration position) => position >= start && position < end;
}

/// Deterministic demo "most replayed" heatmap used so the player chart can be
/// previewed even when the source does not expose YouTube's heatmap.
List<HeatmapPoint> demoHeatmap(Duration duration, {int buckets = 100}) {
  final totalMs = duration.inMilliseconds;
  if (totalMs <= 0 || buckets <= 0) return const [];

  double bump(double t, double center, double width, double height) {
    final d = (t - center) / width;
    return height * math.exp(-d * d);
  }

  return List.generate(buckets, (index) {
    final start = totalMs * index ~/ buckets;
    final end = totalMs * (index + 1) ~/ buckets;
    final t = (index + 0.5) / buckets;
    final value =
        (0.08 +
                bump(t, 0.06, 0.035, 0.82) +
                bump(t, 0.28, 0.05, 0.55) +
                bump(t, 0.52, 0.09, 0.34) +
                bump(t, 0.77, 0.045, 0.68) +
                bump(t, 0.95, 0.03, 0.58))
            .clamp(0.05, 1.0);
    return HeatmapPoint(
      startMs: start,
      endMs: end,
      value: value.toDouble(),
    );
  });
}

/// Demo intro/outro markers (15–45 s and the last 30 s for a normal episode)
/// so the skip prompt and blue scrubber ranges can be previewed.
List<SkipSegment> demoSkipSegments(Duration duration) {
  final totalMs = duration.inMilliseconds;
  if (totalMs < 90_000) return const [];

  final introStartMs = math.min(15_000, (totalMs * 0.04).round());
  final introLengthMs = math.min(30_000, (totalMs * 0.07).round());
  final introEndMs = math.min(
    introStartMs + introLengthMs,
    (totalMs * 0.22).round(),
  );
  final outroLengthMs = math.min(
    30_000,
    math.max(8_000, (totalMs * 0.05).round()),
  );
  final outroStartMs = math.max(introEndMs + 1_000, totalMs - outroLengthMs);

  return [
    SkipSegment(
      kind: SkipSegmentKind.intro,
      start: Duration(milliseconds: introStartMs),
      end: Duration(milliseconds: introEndMs),
    ),
    SkipSegment(
      kind: SkipSegmentKind.outro,
      start: Duration(milliseconds: outroStartMs),
      end: Duration(milliseconds: totalMs),
    ),
  ];
}
