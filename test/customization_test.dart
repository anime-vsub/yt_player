import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yt_player_kit/yt_player_kit.dart';
import 'package:yt_player_kit/src/core/player_l10n.dart';

class _Failure implements PlayerErrorLike {
  const _Failure({required this.code, required this.retryable});

  @override
  final String code;

  @override
  final bool retryable;
}

SystemControls _system() => SystemControls(
  readVolume: () async => 1,
  writeVolume: (_) async {},
  readMuted: () async => false,
  writeMuted: (_) async {},
  readBrightness: () async => 100,
  writeBrightness: (_) async {},
  observeVolume: false,
);

void main() {
  testWidgets('PlayerConfigScope and PlayerErrorView honor theme and vi ARB', (
    tester,
  ) async {
    const custom = PlayerTheme(
      progressColor: Color(0xFF00FF88),
      pillRadius: 12,
      errorAccent: Color(0xFF00AAFF),
    );
    late PlayerTheme seen;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('vi'),
        localizationsDelegates: YtPlayerLocalizations.localizationsDelegates,
        supportedLocales: YtPlayerLocalizations.supportedLocales,
        home: PlayerConfigScope(
          theme: custom,
          child: Builder(
            builder: (context) {
              seen = context.playerTheme;
              return PlayerErrorView(
                error: const _Failure(code: 'timeout', retryable: true),
                onRetry: () {},
              );
            },
          ),
        ),
      ),
    );

    expect(seen.progressColor, const Color(0xFF00FF88));
    expect(seen.pillRadius, 12);
    expect(seen.errorAccent, const Color(0xFF00AAFF));
    expect(find.text('Không tải được dữ liệu'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets(
    'player localizations fall back to English without the delegate',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final l10n = context.playerL10n;
              expect(l10n.playerSettingsTooltip, 'Settings');
              expect(l10n.actionCopyLink, 'Copy link');
              return const SizedBox();
            },
          ),
        ),
      );
      final en = lookupYtPlayerLocalizations(const Locale('en'));
      final vi = lookupYtPlayerLocalizations(const Locale('vi'));
      expect(en.playerSettingsTooltip, 'Settings');
      expect(vi.playerSettingsTooltip, 'Cài đặt');
      expect(
        YtPlayerLocalizations.supportedLocales,
        containsAll(const [Locale('en'), Locale('vi')]),
      );
      expect(
        PlayerTheme.dark.copyWith(progressColor: Colors.green).pillRadius,
        PlayerTheme.dark.pillRadius,
      );
    },
  );

  testWidgets('PlayerScreen accepts injected customization and embed sources', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const custom = PlayerTheme(progressColor: Color(0xFF112233));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('vi'),
        localizationsDelegates: YtPlayerLocalizations.localizationsDelegates,
        supportedLocales: YtPlayerLocalizations.supportedLocales,
        home: PlayerScreen(
          detail: const PlayerMediaDetail(
            card: PlayerMediaCard(
              id: 'arbitrary',
              url: 'https://example.com/watch',
              title: 'Arbitrary Series',
            ),
            groups: [
              PlayerGroup(
                label: 'Default',
                episodes: [
                  PlayerEpisode(
                    index: 1,
                    label: 'Tập 1',
                    sources: [
                      PlayerSource.embed('https://example.com/embed/1'),
                    ],
                  ),
                ],
              ),
            ],
            playableEpisodeCount: 1,
          ),
          groupIndex: 0,
          episodeIndex: 1,
          theme: custom,
          progress: MemoryPlayerProgressDelegate(),
          captionStyles: CaptionStyleStore(),
          systemControls: _system(),
          services: PlayerServices(
            mediaResolver: (_) async => const PlayerErr(
              PlayerFailure(code: 'unsupported', message: 'not used'),
            ),
            subtitleFetcher: (_, _, _) async => const PlayerErr(
              PlayerFailure(code: 'unsupported', message: 'not used'),
            ),
            ambientAnalyzer: (_, _, _) async => const [],
            ambientFrameEncoder: (_, _, _) async => null,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final scope = tester.widget<PlayerConfigScope>(
      find.byType(PlayerConfigScope).first,
    );
    expect(scope.theme.progressColor, const Color(0xFF112233));
    expect(
      find.text('Nguồn này chỉ phát được trên trình duyệt'),
      findsOneWidget,
    );
    expect(find.text('Sao chép liên kết'), findsOneWidget);
  });
}
