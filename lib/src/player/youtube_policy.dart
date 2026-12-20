import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// How a YouTube episode can be played on the current platform.
///
/// Two very different mechanisms exist, and picking the wrong one is what makes
/// a desktop build look "broken":
///
/// * **WebView iframe** — Android, iOS, macOS and Web. Real YouTube player
///   inside the app, but the iframe cannot be driven sample-accurately from
///   Dart.
/// * **libmpv + yt-dlp** — Linux and Windows. `media_kit` hands the watch URL to
///   mpv, which resolves the streams itself and then behaves exactly like a
///   local file: seeking, rate, volume and the dub audio sync all work.
///
/// There is deliberately no "open it in your browser" path: the desktop player
/// is a full player, just like on Android.
enum YoutubeStrategy {
  /// Native `media_kit` playback through mpv's ytdl hook.
  native,

  /// YouTube IFrame inside a `webview_all` page.
  webview,

  /// No way to play it at all.
  unsupported,
}

abstract final class YoutubeEmbedPolicy {
  static YoutubeStrategy get strategy {
    if (kIsWeb) return YoutubeStrategy.webview;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => YoutubeStrategy.webview,
      // Linux and Windows: mpv resolves the watch URL through yt-dlp.
      TargetPlatform.linux || TargetPlatform.windows => YoutubeStrategy.native,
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
