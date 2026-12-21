import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// How a YouTube episode can be played on the current platform.
///
/// Two mechanisms exist, and picking the wrong one is what makes a platform
/// look "broken":
///
/// * **libmpv + yt-dlp** — every platform now. A host resolves the watch page
///   into plain stream urls first (the on-device yt-dlp plugin on Android and
///   iOS, the bundled helper on Linux/Windows), then `media_kit` plays the
///   result like a local file: seeking, rate, volume and the dub audio sync all
///   work.
/// * **WebView iframe** — only Web, where no engine can run. Real YouTube
///   player inside the page, but it cannot be driven sample-accurately.
///
/// There is deliberately no "open it in your browser" path.
enum YoutubeStrategy {
  /// Native `media_kit` playback of a resolved stream.
  native,

  /// YouTube IFrame inside a `webview_all` page.
  webview,

  /// No way to play it at all.
  unsupported,
}

abstract final class YoutubeEmbedPolicy {
  static YoutubeStrategy get strategy {
    // A browser cannot spawn an engine, so the iframe is the only real player.
    if (kIsWeb) return YoutubeStrategy.webview;
    return switch (defaultTargetPlatform) {
      // Resolved through the on-device yt-dlp plugin on mobile and the bundled
      // helper on desktop — the host injects the resolver either way.
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS ||
      TargetPlatform.linux ||
      TargetPlatform.windows => YoutubeStrategy.native,
      _ => YoutubeStrategy.unsupported,
    };
  }

  static bool get supported => strategy != YoutubeStrategy.unsupported;

  /// Public watch page, which both mpv and the fallback card consume.
  static String watchUrl(String videoId) =>
      'https://www.youtube.com/watch?v=$videoId';

  static String url({
    required String videoId,
    bool muted = false,
    bool autoplay = true,
    bool controls = false,
  }) {
    final query = {
      'autoplay': autoplay ? '1' : '0',
      'controls': controls ? '1' : '0',
      'rel': '0',
      'modestbranding': '1',
      'playsinline': '1',
      'iv_load_policy': '3',
      'disablekb': '1',
      'fs': '0',
      if (muted) 'mute': '1',
    };
    return Uri.https(
      'www.youtube-nocookie.com',
      '/embed/$videoId',
      query,
    ).toString();
  }
}
