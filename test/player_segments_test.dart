import 'package:flutter_test/flutter_test.dart';

import 'package:yt_player_kit/yt_player_kit.dart';

void main() {
  test('skip segment reports positions inside its range only', () {
    const segment = SkipSegment(
      kind: SkipSegmentKind.intro,
      start: Duration(seconds: 10),
      end: Duration(seconds: 40),
    );

    expect(segment.contains(const Duration(seconds: 9)), isFalse);
    expect(segment.contains(const Duration(seconds: 10)), isTrue);
    expect(segment.contains(const Duration(seconds: 39)), isTrue);
    expect(segment.contains(const Duration(seconds: 40)), isFalse);
    expect(segment.id, 'intro:10000:40000');
  });
}
