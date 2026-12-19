import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:yt_player_kit/yt_player_kit.dart';

const _firstValues = [0x102030, 0x405060, 0x708090, 0x112233, 0x445566];

// 1x1 transparent PNG so `Image.memory` has valid encoded input.
final _tinyPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('palette parser maps the five Rust colors in order', () {
    final palette = AmbientPalette.fromRgbValues(_firstValues);
    expect(palette.left, const Color(0xFF102030));
    expect(palette.right, const Color(0xFF405060));
    expect(palette.bottom, const Color(0xFF708090));
    expect(palette.top, const Color(0xFF112233));
    expect(palette.primary, const Color(0xFF445566));
    expect(palette, AmbientPalette.fromRgbValues(_firstValues));
    expect(AmbientPalette.fromRgbValues([1, 2, 3]), AmbientPalette.fallback);
  });

  testWidgets('controller stores frame snapshots and notifies only on change', (
    tester,
  ) async {
    final palette = AmbientPalette.fromRgbValues(_firstValues);
    final frame = AmbientFrame(pngBytes: _tinyPng, width: 48, height: 27);
    final snapshot = AmbientSnapshot(palette: palette, frame: frame);
    final controller = AmbientLightController(
      analyzer: (rgba, width, height) async => _firstValues,
      frameDecoder: (bytes) async => snapshot,
    );
    addTearDown(controller.dispose);
    var notifications = 0;
    controller.addListener(() => notifications++);

    await controller.submitFrameBytes(Uint8List.fromList([1, 2, 3]));

    expect(controller.palette, palette);
    expect(controller.frame, same(frame));
    expect(notifications, 1);

    await controller.submitFrameBytes(Uint8List.fromList([1, 2, 3]));
    expect(notifications, 1, reason: 'identical snapshot should not repaint');
  });

  testWidgets('corrupt frames are ignored and keep the previous snapshot', (
    tester,
  ) async {
    final palette = AmbientPalette.fromRgbValues(_firstValues);
    final controller = AmbientLightController(
      analyzer: (rgba, width, height) async => _firstValues,
      initialPalette: palette,
      frameDecoder: (bytes) async => null,
    );
    addTearDown(controller.dispose);
    var notifications = 0;
    controller.addListener(() => notifications++);

    await controller.submitFrameBytes(Uint8List.fromList([1, 2, 3, 4]));

    expect(controller.palette, palette);
    expect(controller.frame, isNull);
    expect(notifications, 0);
  });

  testWidgets('palette mode animates toward a newly sampled palette', (
    tester,
  ) async {
    final oldPalette = AmbientPalette.fromRgbValues(_firstValues);
    final newValues = [0x22AA44, 0x33BB55, 0x44CC66, 0x55DD77, 0x66EE88];
    final newPalette = AmbientPalette.fromRgbValues(newValues);
    final controller = AmbientLightController(
      analyzer: (rgba, width, height) async => newValues,
      frameDecoder: (_) async => AmbientSnapshot(palette: newPalette),
      initialPalette: oldPalette,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 360,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AmbientWash(
                  controller: controller,
                  mode: AmbientLightMode.palette,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(AmbientWash), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    Iterable<Color> gradientColors() sync* {
      for (final box in tester.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      )) {
        final decoration = box.decoration;
        if (decoration is BoxDecoration) {
          final gradient = decoration.gradient;
          if (gradient is RadialGradient) yield* gradient.colors;
          if (gradient is LinearGradient) yield* gradient.colors;
        }
      }
    }

    bool hasHue(Color color) => gradientColors().any(
      (candidate) =>
          (candidate.r - color.r).abs() < 0.01 &&
          (candidate.g - color.g).abs() < 0.01 &&
          (candidate.b - color.b).abs() < 0.01,
    );

    expect(hasHue(oldPalette.left), isTrue);

    await controller.submitFrameBytes(Uint8List.fromList([1, 2, 3]));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(controller.palette, newPalette);
    expect(hasHue(newPalette.left), isTrue);
    expect(hasHue(oldPalette.left), isFalse);
  });

  testWidgets('YouTube mode defaults to the blurred frame backdrop', (
    tester,
  ) async {
    final palette = AmbientPalette.fromRgbValues(_firstValues);
    final frame = AmbientFrame(pngBytes: _tinyPng, width: 48, height: 27);
    final controller = AmbientLightController(
      analyzer: (rgba, width, height) async => _firstValues,
      frameDecoder: (_) async =>
          AmbientSnapshot(palette: palette, frame: frame),
      initialPalette: palette,
      initialFrame: frame,
    );
    addTearDown(controller.dispose);

    Widget host(AmbientLightMode? mode) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 360,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (mode == null)
                AmbientWash(controller: controller)
              else
                AmbientWash(controller: controller, mode: mode),
            ],
          ),
        ),
      ),
    );

    await tester.pumpWidget(host(null));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(host(AmbientLightMode.palette));
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.byType(AmbientWash), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ambient shadows carry all five palette hues', (tester) async {
    final palette = AmbientPalette.fromRgbValues(_firstValues);
    final shadows = ambientGlowShadows(palette);
    expect(shadows, hasLength(5));
    expect(shadows[0].color.r, closeTo(palette.primary.r, 0.01));
    expect(shadows[1].color.b, closeTo(palette.left.b, 0.01));
    expect(shadows[4].color.g, closeTo(palette.top.g, 0.01));
  });
}
