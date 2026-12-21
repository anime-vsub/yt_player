import 'package:material_ui/material_ui.dart';
import 'package:yt_player_kit/yt_player_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExampleApp());
}

/// Minimal host for the package's dark player stage.
///
/// The player owns its own theming and overlay, so a host only supplies
/// content: a `PlayerMediaDetail` with at least one playable episode and the
/// resume position it already knows from its own catalog.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  static const _detail = PlayerMediaDetail(
    card: PlayerMediaCard(
      id: 'big-buck-bunny',
      url: 'https://example.com/big-buck-bunny',
      title: 'Big Buck Bunny',
    ),
    synopsis: 'A short open movie used to exercise HLS playback.',
    groups: [
      PlayerGroup(
        label: 'Full movie',
        episodes: [
          PlayerEpisode(
            index: 1,
            label: 'Tập 1',
            sources: [
              PlayerSource.hls(
                'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
              ),
            ],
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'yt_player_kit example',
      home: PlayerScreen(
        detail: _detail,
        groupIndex: 0,
        episodeIndex: 1,
      ),
    );
  }
}
