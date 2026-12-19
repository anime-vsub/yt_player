import 'package:flutter_test/flutter_test.dart';

import 'package:yt_player_kit/yt_player_kit.dart';

void main() {
  test('parses a WebVTT track with settings and inline tags', () {
    const raw = '''
WEBVTT
Kind: captions
Language: vi

00:00:01.000 --> 00:00:03.500 align:start position:0%
<v Speaker>Xin <c>chào</c> &amp; hẹn gặp lại</v>

00:01:02.250 --> 00:01:04.000
Dòng một
Dòng hai
''';

    final cues = parseSubtitleCues(raw);
    expect(cues, hasLength(2));
    expect(cues[0].start, const Duration(seconds: 1));
    expect(cues[0].end, const Duration(milliseconds: 3500));
    expect(cues[0].text, 'Xin chào & hẹn gặp lại');
    expect(
      cues[1].start,
      const Duration(minutes: 1, seconds: 2, milliseconds: 250),
    );
    expect(cues[1].text, 'Dòng một\nDòng hai');
  });

  test('parses SubRip comma timestamps', () {
    const raw = '''
1
00:00:00,500 --> 00:00:02,000
Hello

2
00:00:02,500 --> 00:00:04,000
World
''';

    final cues = parseSubtitleCues(raw);
    expect(cues, hasLength(2));
    expect(cues[0].start, const Duration(milliseconds: 500));
    expect(cues[0].end, const Duration(seconds: 2));
    expect(cues[1].text, 'World');
  });

  test('drops rolling duplicate lines from automatic captions', () {
    const raw = '''
WEBVTT

00:00:00.000 --> 00:00:01.000
I

00:00:01.000 --> 00:00:02.000
I
think

00:00:02.000 --> 00:00:03.000
I
think
so

00:00:03.000 --> 00:00:04.000
so
''';

    final cues = parseSubtitleCues(raw);
    expect(cues.map((cue) => cue.text).toList(), ['I', 'think', 'so']);
  });

  test('skips malformed blocks without losing the rest', () {
    const raw = '''
not a cue

00:00:05.000 --> 00:00:04.000
Backwards timing

00:00:06.000 --> 00:00:07.000
Fine
''';

    final cues = parseSubtitleCues(raw);
    expect(cues, hasLength(1));
    expect(cues.single.text, 'Fine');
  });
}
