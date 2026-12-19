/// One timed caption line, parsed from the VTT/SRT text the core downloads.
class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;

  bool contains(Duration position) => position >= start && position < end;
}

/// Parses WebVTT or SubRip into cues sorted by start time.
///
/// YouTube's automatic captions are WebVTT with inline `<c>`/timestamp tags and
/// rolling duplicate lines from the previous cue; both are cleaned up here so
/// the renderer only ever shows plain text. Unrecognised blocks are skipped,
/// which keeps a truncated download from breaking the whole track.
List<SubtitleCue> parseSubtitleCues(String source) {
  final normalized = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final blocks = normalized.split(RegExp(r'\n{2,}'));
  final cues = <SubtitleCue>[];
  var previousRawLines = <String>[];

  for (final rawBlock in blocks) {
    final block = rawBlock.trim();
    if (block.isEmpty) continue;
    if (block.startsWith('WEBVTT') ||
        block.startsWith('NOTE') ||
        block.startsWith('STYLE') ||
        block.startsWith('REGION')) {
      continue;
    }

    final lines = block.split('\n');
    final timingIndex = lines.indexWhere((line) => line.contains('-->'));
    if (timingIndex < 0) continue;

    final timing = lines[timingIndex];
    final parts = timing.split('-->');
    if (parts.length < 2) continue;
    final start = _parseTime(parts[0].trim());
    // Cue settings (`align:start position:0%`) follow the end timestamp.
    final endToken = parts[1].trim().split(RegExp(r'\s+')).first;
    final end = _parseTime(endToken);
    if (start == null || end == null || end <= start) continue;

    final rawLines = <String>[];
    for (final line in lines.skip(timingIndex + 1)) {
      final cleaned = _cleanLine(line);
      if (cleaned.isNotEmpty) rawLines.add(cleaned);
    }
    if (rawLines.isEmpty) continue;

    // Auto-generated tracks repeat the previous raw lines at the top of the
    // next cue while the new words appear underneath. Drop that rolling prefix
    // and skip cues that only repeat the previous one.
    var textLines = rawLines;
    if (cues.isNotEmpty) {
      final previous = cues.last;
      final previousShown = previous.text.split('\n');
      final adjacent = start - previous.end <= const Duration(milliseconds: 120);
      if (adjacent) {
        if (_hasPrefix(rawLines, previousRawLines)) {
          final remainder = rawLines.sublist(previousRawLines.length);
          if (remainder.isEmpty) continue;
          textLines = remainder;
        } else if (_sameLines(rawLines, previousShown)) {
          continue;
        }
      }
    }

    cues.add(
      SubtitleCue(
        start: start,
        end: end,
        text: textLines.join('\n'),
      ),
    );
    previousRawLines = rawLines;
  }

  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

bool _hasPrefix(List<String> lines, List<String> prefix) {
  if (prefix.length >= lines.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (lines[i] != prefix[i]) return false;
  }
  return true;
}

bool _sameLines(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _cleanLine(String raw) {
  var text = raw.replaceAll(RegExp(r'<[^>]*>'), '');
  text = text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text;
}

Duration? _parseTime(String raw) {
  final match = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})$')
      .firstMatch(raw.trim());
  if (match == null) return null;
  final hours = int.tryParse(match.group(1) ?? '') ?? 0;
  final minutes = int.parse(match.group(2)!);
  final seconds = int.parse(match.group(3)!);
  final fraction = match.group(4)!;
  final millis = int.parse(fraction.padRight(3, '0').substring(0, 3));
  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: millis,
  );
}
