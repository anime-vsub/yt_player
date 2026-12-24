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
