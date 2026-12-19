import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/player_l10n.dart';
import '../core/player_theme.dart';
import 'youtube_policy.dart';

/// Renders the controller-owned WebView, or the desktop fallback card.
///
/// The iframe is wrapped in [AbsorbPointer]: every transport action goes through
/// the app's own overlay, so YouTube's chrome stays hidden and the two control
/// surfaces can never fight each other.
class YoutubeStage extends StatelessWidget {
  const YoutubeStage({
    super.key,
    required this.videoId,
    required this.webController,
  });

  final String videoId;
  final WebViewController? webController;

  @override
  Widget build(BuildContext context) {
    final controller = webController;
    if (!YoutubeEmbedPolicy.supported || controller == null) {
      return YoutubeDesktopFallback(videoId: videoId);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        WebViewWidget(controller: controller),
        const Positioned.fill(child: AbsorbPointer(child: SizedBox.expand())),
      ],
    );
  }
}

/// Poster + explicit external link used on desktop, where no embed exists.
///
/// Nothing is played here on purpose: the video lives on YouTube, and pretending
/// otherwise would leave a silently frozen progress bar behind the card.
class YoutubeDesktopFallback extends StatelessWidget {
  const YoutubeDesktopFallback({super.key, required this.videoId});

  final String videoId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.network(
          'https://i.ytimg.com/vi/$videoId/maxresdefault.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black38, Colors.black87],
            ),
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.smart_display_outlined,
                    size: 46,
                    color: context.playerTheme.textMuted,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.youtubeUnavailableTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.youtubeUnavailableMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.playerTheme.textMuted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(YoutubeEmbedPolicy.watchUrl(videoId)),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(l10n.youtubeOpenOnYoutube),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
