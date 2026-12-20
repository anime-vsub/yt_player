import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Requests browser fullscreen for the whole page.
///
/// Browsers require a user gesture and may reject the promise (for example
/// when the document is embedded in a permission-restricted iframe); failures
/// are ignored so playback simply stays windowed.
Future<void> setBrowserFullscreen(bool value) async {
  try {
    final document = web.document;
    if (value) {
      if (document.fullscreenElement == null) {
        await document.documentElement?.requestFullscreen().toDart;
      }
    } else if (document.fullscreenElement != null) {
      await document.exitFullscreen().toDart;
    }
  } catch (_) {
    // Fullscreen is a progressive enhancement.
  }
}
