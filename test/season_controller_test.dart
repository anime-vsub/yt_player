import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yt_player_kit/yt_player_kit.dart';

PlayerEpisode _episode(int index) => PlayerEpisode(
  index: index,
  label: 'Tập $index',
  title: 'Episode $index',
  episodeNumber: '$index',
  sources: [PlayerSource.fromUrl('https://example.com/$index.mp4')],
);

PlayerGroup _group(int first, int last, {String label = 'Vietsub'}) =>
    PlayerGroup(
      label: label,
      episodes: [for (var i = first; i <= last; i++) _episode(i)],
    );

PlayerMediaDetail _detail({
  List<PlayerSeason> seasons = const [],
  required List<PlayerGroup> groups,
}) => PlayerMediaDetail(
  card: const PlayerMediaCard(
    id: 'series',
    url: 'https://example.com/series',
    title: 'Series',
  ),
  seasons: seasons,
  groups: groups,
);

void main() {
  test('flat detail synthesizes one fallback season without a loader', () {
    final controller = PlayerSeasonController(
      detail: _detail(groups: [_group(1, 3)]),
      fallbackTitle: () => 'Full Season',
    );
    addTearDown(controller.dispose);

    expect(controller.realSeasons, hasLength(1));
    expect(controller.realSeasons.single.id, 'series');
    expect(controller.realSeasons.single.title, 'Full Season');
    expect(controller.effectiveSeasons, hasLength(1));
    expect(controller.selectedSeasonId, 'series');
    expect(controller.currentGroups.single.episodes, hasLength(3));
    expect(controller.loading, isFalse);
    expect(controller.error, isNull);
  });

  test('real seasons load through the season loader and cache by id', () async {
    var loads = 0;
    final controller = PlayerSeasonController(
      detail: _detail(
        seasons: const [
          PlayerSeason(id: 's1', title: 'Season 1'),
          PlayerSeason(id: 's2', title: 'Season 2'),
        ],
        groups: [_group(1, 2)],
      ),
      loader: (seasonId) async {
        loads++;
        expect(seasonId, 's2');
        return PlayerResult.ok([_group(3, 4, label: 'Season 2')]);
      },
    );
    addTearDown(controller.dispose);

    expect(controller.effectiveSeasons.map((s) => s.title), [
      'Season 1',
      'Season 2',
    ]);
    expect(controller.currentGroups.single.episodes.first.index, 1);

    await controller.selectSeason('s2');
    expect(loads, 1);
    expect(controller.loading, isFalse);
    expect(controller.selectedSeasonId, 's2');
    expect(controller.currentGroups.single.episodes.first.index, 3);
    expect(controller.currentDetail.groups, controller.currentGroups);

    await controller.selectSeason('s1');
    expect(controller.currentGroups.single.episodes.first.index, 1);
    await controller.selectSeason('s2');
    expect(loads, 1, reason: 'cached season must not hit the network again');
  });

  test('season load failure surfaces error and retry succeeds', () async {
    var attempts = 0;
    final controller = PlayerSeasonController(
      detail: _detail(
        seasons: const [
          PlayerSeason(id: 's1', title: 'Season 1'),
          PlayerSeason(id: 's2', title: 'Season 2'),
        ],
        groups: [_group(1, 2)],
      ),
      loader: (seasonId) async {
        attempts++;
        if (attempts == 1) {
          return PlayerResult.err(
            const PlayerFailure(
              code: 'network',
              message: 'offline',
              retryable: true,
            ),
          );
        }
        return PlayerResult.ok([_group(10, 12, label: 'Season 2')]);
      },
    );
    addTearDown(controller.dispose);

    await controller.selectSeason('s2');
    expect(controller.error, 'offline');
    expect(controller.currentGroups, isEmpty);
    expect(controller.selectedSeasonId, 's2');

    await controller.retry();
    expect(attempts, 2);
    expect(controller.error, isNull);
    expect(controller.currentGroups.single.episodes, hasLength(3));
  });

  test('long seasons split into 50-episode virtual chunks locally', () async {
    var loads = 0;
    final controller = PlayerSeasonController(
      detail: _detail(
        seasons: const [
          PlayerSeason(id: 's1', title: 'Season 1'),
          PlayerSeason(id: 's2', title: 'Season 2'),
        ],
        groups: [_group(1, 120)],
      ),
      loader: (seasonId) async {
        loads++;
        return PlayerResult.ok([_group(1, 5, label: 'Season 2')]);
      },
      virtualTitle: (first, last) => 'Tập $first-$last',
      initialGroupIndex: 0,
      initialEpisodeIndex: 75,
    );
    addTearDown(controller.dispose);

    expect(controller.realSeasons.map((s) => s.id), ['s1', 's2']);
    expect(controller.effectiveSeasons.map((s) => s.title), [
      'Tập 1-50',
      'Tập 51-100',
      'Tập 101-120',
      'Season 2',
    ]);
    expect(controller.selectedSeasonId, 's1#1');
    expect(controller.selectedVirtualSeasonId, 's1#1');
    expect(controller.selectedRealSeasonId, 's1');
    final episodes = controller.currentGroups.single.episodes;
    expect(episodes, hasLength(50));
    expect(episodes.first.index, 51);
    expect(episodes.last.index, 100);

    await controller.selectSeason('s1#2');
    expect(controller.currentGroups.single.episodes.first.index, 101);
    expect(controller.currentGroups.single.episodes, hasLength(20));
    expect(loads, 0);

    await controller.selectSeason('s2');
    expect(loads, 1);
    expect(controller.effectiveSeasons.first.title, 'Season 1');
    expect(controller.effectiveSeasons.first.id, 's1');
    expect(controller.currentGroups.single.episodes.first.index, 1);
  });

  test('auto-next crosses virtual chunk boundaries and selects next chunk', () {
    final controller = PlayerSeasonController(
      detail: _detail(
        seasons: const [PlayerSeason(id: 's1', title: 'Season 1')],
        groups: [_group(1, 55)],
      ),
      virtualTitle: (first, last) => '$first-$last',
    );
    addTearDown(controller.dispose);

    expect(controller.selectedVirtualSeasonId, 's1#0');
    final endOfChunk = controller.currentGroups.single.episodes.last;
    expect(endOfChunk.index, 50);
    expect(controller.nextEpisodeAcrossChunks(0, 49)?.episode.index, 50);
    final next = controller.nextEpisodeAcrossChunks(0, 50);
    expect(next?.episode.index, 51);
    expect(controller.selectedVirtualSeasonId, 's1#1');
    expect(controller.currentGroups.single.episodes.first.index, 51);
    // Last chunk has no successor and there is no second real season.
    expect(controller.nextEpisodeAcrossChunks(0, 55), isNull);
  });

  test('async season loads ignore stale responses', () async {
    final first = Completer<PlayerResult<List<PlayerGroup>>>();
    final second = Completer<PlayerResult<List<PlayerGroup>>>();
    final controller = PlayerSeasonController(
      detail: _detail(
        seasons: const [
          PlayerSeason(id: 's1', title: 'Season 1'),
          PlayerSeason(id: 's2', title: 'Season 2'),
          PlayerSeason(id: 's3', title: 'Season 3'),
        ],
        groups: [_group(1, 2)],
      ),
      loader: (seasonId) => seasonId == 's2' ? first.future : second.future,
    );
    addTearDown(controller.dispose);

    final s2 = controller.selectSeason('s2');
    expect(controller.loading, isTrue);
    final s3 = controller.selectSeason('s3');
    second.complete(PlayerResult.ok([_group(30, 31)]));
    await s3;
    first.complete(PlayerResult.ok([_group(20, 21)]));
    await s2;

    expect(controller.selectedSeasonId, 's3');
    expect(controller.currentGroups.single.episodes.first.index, 30);
  });
}
