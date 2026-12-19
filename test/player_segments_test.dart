import 'package:flutter_test/flutter_test.dart';

import 'package:yt_player_kit/yt_player_kit.dart';

void main() {
  test('demo heatmap covers the timeline with a visible peak', () {
    const duration = Duration(minutes: 24);
    final heatmap = demoHeatmap(duration);
    expect(heatmap, hasLength(100));
    expect(heatmap.first.startMs, 0);
    expect(heatmap.last.endMs, duration.inMilliseconds);
    expect(
      heatmap.map((point) => point.value).reduce((a, b) => a > b ? a : b),
      greaterThan(0.8),
    );
    expect(
      heatmap.every((point) => point.value >= 0.05 && point.value <= 1.0),
      isTrue,
    );
  });

  test('demo skip segments provide intro and outro inside the timeline', () {
    const duration = Duration(minutes: 24);
    final segments = demoSkipSegments(duration);
    expect(segments.map((segment) => segment.kind), [
      SkipSegmentKind.intro,
      SkipSegmentKind.outro,
    ]);
    for (final segment in segments) {
      expect(segment.start, lessThan(segment.end));
      expect(segment.start.inMilliseconds, greaterThanOrEqualTo(0));
      expect(segment.end, lessThanOrEqualTo(duration));
    }
    expect(segments[0].contains(const Duration(seconds: 25)), isTrue);
    expect(segments[1].contains(duration - const Duration(seconds: 5)), isTrue);
  });

  test('short videos have no demo skip segments', () {
    expect(demoSkipSegments(const Duration(seconds: 45)), isEmpty);
    expect(demoHeatmap(Duration.zero), isEmpty);
  });
}
