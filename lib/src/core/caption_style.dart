import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Typeface choices offered by the subtitle style settings, mirroring
/// YouTube's caption settings menu.
enum CaptionFont { sans, monoSerif, serif, monoSans, casual, smallCaps }

/// How glyphs are separated from the video behind them.
enum CaptionEdge { none, dropShadow, raised, depressed, outline }

/// User-tunable subtitle appearance, persisted across launches.
@immutable
class CaptionStyle {
  const CaptionStyle({
    this.fontSizePercent = 100,
    this.font = CaptionFont.sans,
    this.colorValue = 0xFFFFFFFF,
    this.fontOpacity = 1.0,
    this.backgroundColorValue = 0xFF000000,
    this.backgroundOpacity = 0.75,
    this.windowColorValue = 0xFF000000,
    this.windowOpacity = 0.0,
    this.edge = CaptionEdge.dropShadow,
  });

  static const List<int> sizePresets = [
    50,
    75,
    100,
    125,
    150,
    175,
    200,
    225,
    250,
    275,
    300,
    325,
    350,
    375,
    400,
  ];
  static const List<double> opacityPresets = [0.0, 0.25, 0.5, 0.75, 1.0];
  static const List<int> colorPresets = [
    0xFFFFFFFF, // white
    0xFFFFFF00, // yellow
    0xFF00FF00, // green
    0xFF00FFFF, // cyan
    0xFF0000FF, // blue
    0xFFFF00FF, // magenta
    0xFFFF0000, // red
    0xFF000000, // black
  ];

  /// Older releases stored Material tints instead of YouTube's pure colors.
  static const Map<int, int> _legacyColors = {
    0xFFFFEB3B: 0xFFFFFF00,
    0xFF69F0AE: 0xFF00FF00,
    0xFF40C4FF: 0xFF00FFFF,
    0xFF448AFF: 0xFF0000FF,
    0xFFE040FB: 0xFFFF00FF,
    0xFFFF5252: 0xFFFF0000,
  };

  final int fontSizePercent;
  final CaptionFont font;
  final int colorValue;
  final double fontOpacity;
  final int backgroundColorValue;
  final double backgroundOpacity;
  final int windowColorValue;
  final double windowOpacity;
  final CaptionEdge edge;

  double get fontSizeScale => fontSizePercent / 100.0;

  /// Text fill color including the configured font opacity.
  Color get textColor =>
      Color(colorValue).withValues(alpha: fontOpacity.clamp(0.0, 1.0));

  Color get backgroundColor => Color(backgroundColorValue);

  Color get windowColor => Color(windowColorValue);

  String? get fontFamily => switch (font) {
    CaptionFont.sans || CaptionFont.smallCaps => null,
    CaptionFont.monoSerif || CaptionFont.serif => 'serif',
    CaptionFont.monoSans => 'monospace',
    CaptionFont.casual => 'cursive',
  };

  List<FontFeature>? get fontFeatures => switch (font) {
    CaptionFont.smallCaps => const [FontFeature.enable('smcp')],
    _ => null,
  };

  List<String>? get fontFamilyFallback => switch (font) {
    CaptionFont.monoSerif => const ['monospace'],
    CaptionFont.casual => const ['Comic Sans MS', 'cursive'],
    _ => null,
  };

  CaptionStyle copyWith({
    int? fontSizePercent,
    CaptionFont? font,
    int? colorValue,
    double? fontOpacity,
    int? backgroundColorValue,
    double? backgroundOpacity,
    int? windowColorValue,
    double? windowOpacity,
    CaptionEdge? edge,
  }) => CaptionStyle(
    fontSizePercent: fontSizePercent ?? this.fontSizePercent,
    font: font ?? this.font,
    colorValue: colorValue ?? this.colorValue,
    fontOpacity: fontOpacity ?? this.fontOpacity,
    backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    windowColorValue: windowColorValue ?? this.windowColorValue,
    windowOpacity: windowOpacity ?? this.windowOpacity,
    edge: edge ?? this.edge,
  );

  Map<String, Object?> toJson() => {
    'fontSizePercent': fontSizePercent,
    'font': font.name,
    'colorValue': colorValue,
    'fontOpacity': fontOpacity,
    'backgroundColorValue': backgroundColorValue,
    'backgroundOpacity': backgroundOpacity,
    'windowColorValue': windowColorValue,
    'windowOpacity': windowOpacity,
    'edge': edge.name,
  };

  static CaptionStyle fromJson(Map<String, Object?> json) {
    final size = (json['fontSizePercent'] as num?)?.toInt() ?? 100;
    final font = (json['fontOpacity'] as num?)?.toDouble() ?? 1.0;
    final backgroundOpacity =
        (json['backgroundOpacity'] as num?)?.toDouble() ?? 0.75;
    final windowOpacity = (json['windowOpacity'] as num?)?.toDouble() ?? 0.0;
    final color = (json['colorValue'] as num?)?.toInt() ?? 0xFFFFFFFF;
    final background =
        (json['backgroundColorValue'] as num?)?.toInt() ?? 0xFF000000;
    final window = (json['windowColorValue'] as num?)?.toInt() ?? 0xFF000000;
    final rawFont = switch (json['font']) {
      'monospace' => 'monoSans',
      _ => json['font'],
    };
    final rawEdge = switch (json['edge']) {
      'uniform' => 'outline',
      _ => json['edge'],
    };
    int? normalizeColor(int value) {
      final mapped = _legacyColors[value] ?? value;
      return colorPresets.contains(mapped) ? mapped : null;
    }

    return CaptionStyle(
      fontSizePercent: sizePresets.contains(size) ? size : 100,
      font: CaptionFont.values.firstWhere(
        (value) => value.name == rawFont,
        orElse: () => CaptionFont.sans,
      ),
      colorValue: normalizeColor(color) ?? 0xFFFFFFFF,
      fontOpacity: opacityPresets.contains(font) ? font : 1.0,
      backgroundColorValue: normalizeColor(background) ?? 0xFF000000,
      backgroundOpacity: opacityPresets.contains(backgroundOpacity)
          ? backgroundOpacity
          : 0.75,
      windowColorValue: normalizeColor(window) ?? 0xFF000000,
      windowOpacity: opacityPresets.contains(windowOpacity)
          ? windowOpacity
          : 0.0,
      edge: CaptionEdge.values.firstWhere(
        (value) => value.name == rawEdge,
        orElse: () => CaptionEdge.dropShadow,
      ),
    );
  }
}

/// Persisted subtitle appearance. Passing no [SharedPreferences] gives an
/// in-memory store for widget tests.
class CaptionStyleStore extends ChangeNotifier {
  CaptionStyleStore([this._prefs]) {
    final raw = _prefs?.getString(_key);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        _style = CaptionStyle.fromJson(decoded);
      }
    } catch (_) {
      // Corrupted preference: keep the defaults.
    }
  }

  static const _key = 'player.captionStyle';

  final SharedPreferences? _prefs;
  CaptionStyle _style = const CaptionStyle();

  CaptionStyle get style => _style;

  Future<void> setStyle(CaptionStyle style) async {
    if (style == _style) return;
    _style = style;
    notifyListeners();
    await _prefs?.setString(_key, jsonEncode(style.toJson()));
  }
}

