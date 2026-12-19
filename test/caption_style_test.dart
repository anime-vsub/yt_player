import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:yt_player_kit/yt_player_kit.dart';

void main() {
  test('caption style round-trips through preferences', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = CaptionStyleStore(prefs);
    expect(store.style.fontSizePercent, 100);
    expect(store.style.edge, CaptionEdge.dropShadow);
    expect(CaptionStyle.sizePresets.last, 400);
    expect(CaptionStyle.colorPresets, hasLength(8));

    await store.setStyle(
      const CaptionStyle(
        fontSizePercent: 150,
        font: CaptionFont.smallCaps,
        colorValue: 0xFFFFFF00,
        fontOpacity: 0.75,
        backgroundColorValue: 0xFF0000FF,
        backgroundOpacity: 0.5,
        windowColorValue: 0xFFFF0000,
        windowOpacity: 0.25,
        edge: CaptionEdge.depressed,
      ),
    );

    final reloaded = CaptionStyleStore(prefs);
    expect(reloaded.style.fontSizePercent, 150);
    expect(reloaded.style.font, CaptionFont.smallCaps);
    expect(reloaded.style.colorValue, 0xFFFFFF00);
    expect(reloaded.style.fontOpacity, 0.75);
    expect(reloaded.style.backgroundColorValue, 0xFF0000FF);
    expect(reloaded.style.backgroundOpacity, 0.5);
    expect(reloaded.style.windowColorValue, 0xFFFF0000);
    expect(reloaded.style.windowOpacity, 0.25);
    expect(reloaded.style.edge, CaptionEdge.depressed);
  });

  test('legacy monospace preference maps to monospaced sans', () async {
    SharedPreferences.setMockInitialValues({
      'player.captionStyle':
          '{"font":"monospace","backgroundOpacity":0.5,"edge":"dropShadow"}',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = CaptionStyleStore(prefs);
    expect(store.style.font, CaptionFont.monoSans);
    expect(store.style.backgroundOpacity, 0.5);
    expect(store.style.windowOpacity, 0.0);
  });

  test('caption style falls back to defaults for corrupt values', () {
    final style = CaptionStyle.fromJson({
      'fontSizePercent': 999,
      'font': 'nope',
      'colorValue': 123,
      'fontOpacity': 0.4,
      'backgroundColorValue': 42,
      'backgroundOpacity': 0.33,
      'windowColorValue': 7,
      'windowOpacity': 0.4,
      'edge': 'unknown',
    });
    expect(style.fontSizePercent, 100);
    expect(style.font, CaptionFont.sans);
    expect(style.colorValue, 0xFFFFFFFF);
    expect(style.fontOpacity, 1.0);
    expect(style.backgroundColorValue, 0xFF000000);
    expect(style.backgroundOpacity, 0.75);
    expect(style.windowColorValue, 0xFF000000);
    expect(style.windowOpacity, 0.0);
    expect(style.edge, CaptionEdge.dropShadow);
  });

  test('legacy tint and uniform edge migrate to YouTube values', () {
    final style = CaptionStyle.fromJson({
      'colorValue': 0xFFFFEB3B,
      'backgroundColorValue': 0xFF448AFF,
      'windowColorValue': 0xFFE040FB,
      'edge': 'uniform',
    });
    expect(style.colorValue, 0xFFFFFF00);
    expect(style.backgroundColorValue, 0xFF0000FF);
    expect(style.windowColorValue, 0xFFFF00FF);
    expect(style.edge, CaptionEdge.outline);
  });
}
