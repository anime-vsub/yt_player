import 'package:material_ui/material_ui.dart';

/// Color/surface tokens used by the player chrome and episode drawer.
///
/// Defaults match the YouTube-inspired dark look. Host apps can pass a custom
/// instance to [PlayerScreen] / [PlayerOverlay] to restyle every control.
@immutable
class PlayerTheme {
  const PlayerTheme({
    this.progressColor = const Color(0xFFFF0033),
    this.skipSegmentColor = const Color(0xFF3EA6FF),
    this.glassTint = const Color(0x4D000000),
    this.pillRadius = 28.0,
    this.frostMenuTint = const Color(0x99151515),
    this.tonalBackground = const Color(0x1AFFFFFF),
    this.tonalHover = const Color(0x33FFFFFF),
    this.hoverWash = const Color(0x0DFFFFFF),
    this.drawerBackground = const Color(0xFF0F0F0F),
    this.drawerHeader = const Color(0xFF212121),
    this.drawerChip = const Color(0xFF272727),
    this.drawerText = const Color(0xFFF1F1F1),
    this.drawerTextMuted = const Color(0xFFAAAAAA),
    this.drawerActiveBackground = const Color(0xFFF1F1F1),
    this.drawerActiveForeground = const Color(0xFF0F0F0F),
    this.drawerSelectedRow = const Color(0x1AFFFFFF),
    this.drawerCoverPlaceholder = const Color(0xFF333333),
    this.drawerCoverPlaceholderDark = const Color(0xFF1C1C1C),
    this.drawerCoverIcon = const Color(0xFF8A8A8A),
    this.errorAccent = const Color(0xFFFF4D6D),
    this.errorAmber = const Color(0xFFFFC46B),
    this.surface = const Color(0xFF111318),
    this.surfaceHigh = const Color(0xFF191C23),
    this.text = const Color(0xFFF3F5F9),
    this.textMuted = const Color(0xFF9BA3B4),
  });

  /// Default YouTube-like player dark theme.
  static const dark = PlayerTheme();

  final Color progressColor;
  final Color skipSegmentColor;
  final Color glassTint;
  final double pillRadius;
  final Color frostMenuTint;
  final Color tonalBackground;
  final Color tonalHover;
  final Color hoverWash;
  final Color drawerBackground;
  final Color drawerHeader;
  final Color drawerChip;
  final Color drawerText;
  final Color drawerTextMuted;
  final Color drawerActiveBackground;
  final Color drawerActiveForeground;
  final Color drawerSelectedRow;
  final Color drawerCoverPlaceholder;
  final Color drawerCoverPlaceholderDark;
  final Color drawerCoverIcon;
  final Color errorAccent;
  final Color errorAmber;
  final Color surface;
  final Color surfaceHigh;
  final Color text;
  final Color textMuted;

  PlayerTheme copyWith({
    Color? progressColor,
    Color? skipSegmentColor,
    Color? glassTint,
    double? pillRadius,
    Color? frostMenuTint,
    Color? tonalBackground,
    Color? tonalHover,
    Color? hoverWash,
    Color? drawerBackground,
    Color? drawerHeader,
    Color? drawerChip,
    Color? drawerText,
    Color? drawerTextMuted,
    Color? drawerActiveBackground,
    Color? drawerActiveForeground,
    Color? drawerSelectedRow,
    Color? drawerCoverPlaceholder,
    Color? drawerCoverPlaceholderDark,
    Color? drawerCoverIcon,
    Color? errorAccent,
    Color? errorAmber,
    Color? surface,
    Color? surfaceHigh,
    Color? text,
    Color? textMuted,
  }) => PlayerTheme(
    progressColor: progressColor ?? this.progressColor,
    skipSegmentColor: skipSegmentColor ?? this.skipSegmentColor,
    glassTint: glassTint ?? this.glassTint,
    pillRadius: pillRadius ?? this.pillRadius,
    frostMenuTint: frostMenuTint ?? this.frostMenuTint,
    tonalBackground: tonalBackground ?? this.tonalBackground,
    tonalHover: tonalHover ?? this.tonalHover,
    hoverWash: hoverWash ?? this.hoverWash,
    drawerBackground: drawerBackground ?? this.drawerBackground,
    drawerHeader: drawerHeader ?? this.drawerHeader,
    drawerChip: drawerChip ?? this.drawerChip,
    drawerText: drawerText ?? this.drawerText,
    drawerTextMuted: drawerTextMuted ?? this.drawerTextMuted,
    drawerActiveBackground:
        drawerActiveBackground ?? this.drawerActiveBackground,
    drawerActiveForeground:
        drawerActiveForeground ?? this.drawerActiveForeground,
    drawerSelectedRow: drawerSelectedRow ?? this.drawerSelectedRow,
    drawerCoverPlaceholder:
        drawerCoverPlaceholder ?? this.drawerCoverPlaceholder,
    drawerCoverPlaceholderDark:
        drawerCoverPlaceholderDark ?? this.drawerCoverPlaceholderDark,
    drawerCoverIcon: drawerCoverIcon ?? this.drawerCoverIcon,
    errorAccent: errorAccent ?? this.errorAccent,
    errorAmber: errorAmber ?? this.errorAmber,
    surface: surface ?? this.surface,
    surfaceHigh: surfaceHigh ?? this.surfaceHigh,
    text: text ?? this.text,
    textMuted: textMuted ?? this.textMuted,
  );
}

/// Makes [PlayerTheme] available to player descendants without forcing the
/// host app's theme type.
class PlayerConfigScope extends InheritedWidget {
  const PlayerConfigScope({
    super.key,
    required this.theme,
    required super.child,
  });

  final PlayerTheme theme;

  static PlayerConfigScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerConfigScope>();

  static PlayerTheme themeOf(BuildContext context) =>
      maybeOf(context)?.theme ?? PlayerTheme.dark;

  @override
  bool updateShouldNotify(PlayerConfigScope oldWidget) =>
      oldWidget.theme != theme;
}

extension PlayerConfigContext on BuildContext {
  PlayerTheme get playerTheme => PlayerConfigScope.themeOf(this);
}
