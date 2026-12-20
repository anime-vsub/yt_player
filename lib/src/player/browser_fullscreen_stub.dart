/// Requests browser fullscreen for the whole page.
///
/// Only the web implementation does anything; native targets keep using the
/// `media_kit_video` window channel or `SystemChrome` handled by the screen.
Future<void> setBrowserFullscreen(bool value) async {}
