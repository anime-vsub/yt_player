import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yt_player_kit/yt_player_kit.dart';

PlayerEpisode _episode(int index) => PlayerEpisode(
  index: index,
  label: 'Tập $index',
  title: 'Episode $index',
  sources: [PlayerSource.fromUrl('https://example.com/$index.mp4')],
);

PlayerGroup _group(String label, int first, int last) => PlayerGroup(
  label: label,
  episodes: [for (var i = first; i <= last; i++) _episode(i)],
);

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('vi'),
  localizationsDelegates: YtPlayerLocalizations.localizationsDelegates,
  supportedLocales: YtPlayerLocalizations.supportedLocales,
  home: Scaffold(body: SizedBox(width: 420, height: 640, child: child)),
);

void main() {
  testWidgets('EpisodeBrowser shows seasons, groups, search and view toggle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? selectedSeason;
    int? selectedGroup;
    final picked = <int>[];
    await tester.pumpWidget(
      _host(
        EpisodeBrowser(
          seasons: const [
            PlayerSeason(id: 's1', title: 'Phần 1'),
            PlayerSeason(id: 's2', title: 'Phần 2'),
          ],
          selectedSeasonId: 's1',
          onSeasonSelected: (id) => selectedSeason = id,
          groups: [_group('Vietsub', 1, 4), _group('Lồng tiếng', 1, 4)],
          selectedGroupIndex: 0,
          onGroupSelected: (index) => selectedGroup = index,
          activeEpisodeIndex: 2,
          activeGroupIndex: 0,
          watchedThrough: 1,
          episodeProgress: (ep) => ep.index == 2 ? 0.4 : 0,
          onSelectEpisode: (_, ep) => picked.add(ep.index),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Phần 1'), findsOneWidget);
    expect(find.text('Phần 2'), findsOneWidget);
    expect(find.text('Vietsub'), findsOneWidget);
    expect(find.text('Lồng tiếng'), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);

    await tester.tap(find.text('Phần 2'));
    expect(selectedSeason, 's2');

    await tester.tap(find.text('Lồng tiếng'));
    expect(selectedGroup, 1);

    await tester.tap(find.text('Episode 3'));
    expect(picked, [3]);

    // Search filters the list down to one row.
    await tester.enterText(find.byType(TextField), '4');
    await tester.pumpAndSettle();
    expect(find.text('Episode 4'), findsOneWidget);
    expect(find.text('Episode 3'), findsNothing);

    // Toggle from list to grid keeps every matching episode visible.
    await tester.tap(find.byTooltip('Đổi kiểu hiển thị'));
    await tester.pumpAndSettle();
    expect(find.text('Tập 4'), findsOneWidget);
  });

  testWidgets('EpisodeBrowser renders skeleton, empty and error states', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(
        const EpisodeBrowser(
          seasons: [],
          selectedSeasonId: null,
          onSeasonSelected: _noopSeason,
          groups: [],
          activeEpisodeIndex: null,
          loading: true,
          onSelectEpisode: _noop,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ListView), findsWidgets);

    await tester.pumpWidget(
      _host(
        const EpisodeBrowser(
          seasons: [],
          selectedSeasonId: null,
          onSeasonSelected: _noopSeason,
          groups: [],
          activeEpisodeIndex: null,
          onSelectEpisode: _noop,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Season này chưa có tập nào'), findsOneWidget);

    var retried = false;
    await tester.pumpWidget(
      _host(
        EpisodeBrowser(
          seasons: const [],
          selectedSeasonId: null,
          onSeasonSelected: _noopSeason,
          groups: const [],
          activeEpisodeIndex: null,
          error: 'Mất kết nối',
          onRetry: () => retried = true,
          onSelectEpisode: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Không thể tải danh sách tập'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(retried, isTrue);
  });
}

void _noop(int groupIndex, PlayerEpisode episode) {}
void _noopSeason(String seasonId) {}
