// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class YtPlayerLocalizationsEn extends YtPlayerLocalizations {
  YtPlayerLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get actionRetry => 'Try again';

  @override
  String get actionBack => 'Back';

  @override
  String get actionClose => 'Close';

  @override
  String get actionSave => 'Save';

  @override
  String get actionCopyLink => 'Copy link';

  @override
  String get stateErrorTitle => 'Could not load data';

  @override
  String get stateErrorGeneric => 'Something went wrong. Please try again.';

  @override
  String get apiErrorNetwork =>
      'No network connection. Check Wi-Fi and try again.';

  @override
  String get apiErrorTimeout =>
      'The server took too long to respond. Try again.';

  @override
  String get apiErrorRateLimited =>
      'You\'re going a little fast. Wait a few seconds and try again.';

  @override
  String get apiErrorHttp => 'The source returned an error. Try again later.';

  @override
  String get apiErrorParse =>
      'Could not read the movie data (the source may have changed).';

  @override
  String get apiErrorNoStream => 'This episode has no playable source yet.';

  @override
  String get apiErrorUnsupported => 'The source does not support this feature.';

  @override
  String get apiErrorNotFound => 'This content is no longer on the source.';

  @override
  String get apiErrorInternal =>
      'Something went wrong inside the app. Please try again.';

  @override
  String apiErrorUnknownSource(String id) {
    return 'Source \"$id\" was not found.';
  }

  @override
  String get apiErrorMissingHelper =>
      'YouTube playback needs yt-dlp. Install it with \"pip install -U yt-dlp\" or set ANI_DUB_YTDL to the executable.';

  @override
  String get apiErrorUnknown => 'Something went wrong. Please try again.';

  @override
  String get playerErrorYoutubeBridge =>
      'The YouTube stream extractor is not connected.';

  @override
  String playerErrorOpenSource(String detail) {
    return 'Could not open the stream: $detail';
  }

  @override
  String playerErrorDub(String detail) {
    return 'Could not load dub audio: $detail';
  }

  @override
  String playerErrorQuality(String detail) {
    return 'Could not switch playback quality: $detail';
  }

  @override
  String get playerErrorSubtitleBridge =>
      'The subtitle downloader is not connected.';

  @override
  String get playerErrorSubtitleEmpty =>
      'The subtitle file is empty or could not be read.';

  @override
  String get playerErrorEpisodeUnavailable =>
      'This episode is no longer available.';

  @override
  String get playerErrorYoutubeInit => 'Could not start the YouTube player.';

  @override
  String playerErrorYoutubeRejected(String code) {
    return 'YouTube refused to play (code $code).';
  }

  @override
  String playerErrorYoutubeError(String detail) {
    return 'YouTube playback error: $detail';
  }

  @override
  String get playerBrightness => 'Brightness';

  @override
  String get playerVolume => 'Volume';

  @override
  String get playerPlay => 'Play';

  @override
  String get playerPause => 'Pause';

  @override
  String get playerPlayPauseTooltip => 'Play/Pause (K)';

  @override
  String get playerMuteTooltip => 'Mute/Unmute (M)';

  @override
  String get playerSubtitlesOnTooltip => 'Turn subtitles off (C)';

  @override
  String get playerSubtitlesOffTooltip => 'Turn subtitles on (C)';

  @override
  String get playerAutoplayOnTooltip => 'Turn autoplay off';

  @override
  String get playerAutoplayOffTooltip => 'Turn autoplay on';

  @override
  String get playerSkipIntro => 'Intro';

  @override
  String get playerSkipOutro => 'Outro';

  @override
  String get playerSkipPrompt => 'Skip this part?';

  @override
  String get playerSkipAction => 'Skip';

  @override
  String get playerSkipDismiss => 'Dismiss';

  @override
  String get playerSettingsTooltip => 'Settings';

  @override
  String get playerEpisodesTooltip => 'Episodes';

  @override
  String get playerFullscreenTooltip => 'Fullscreen (F)';

  @override
  String get playerExitFullscreenTooltip => 'Exit fullscreen (F)';

  @override
  String get playerDubOnTooltip => 'Turn dub off';

  @override
  String get playerDubOffTooltip => 'Turn dub on';

  @override
  String get playerDubOffsetTooltip => 'Adjust dub offset';

  @override
  String get playerDubActive => 'Dub';

  @override
  String get playerAudioOriginal => 'Original audio';

  @override
  String get playerDubOffsetTitle => 'Dub offset';

  @override
  String get playerDubOffsetHelp =>
      'Positive: dub audio lags behind the video. Saved per episode.';

  @override
  String get playerCinemaMode => 'Cinema mode';

  @override
  String get playerSettingsTitle => 'Settings';

  @override
  String get playerQualityTitle => 'Quality';

  @override
  String get playerSpeedTitle => 'Playback speed';

  @override
  String get playerSubtitlesTitle => 'Subtitles';

  @override
  String get playerAuto => 'Auto';

  @override
  String get playerHighest => 'Highest';

  @override
  String get playerOff => 'Off';

  @override
  String get playerNormalSpeed => 'Normal';

  @override
  String get playerLoading => 'Loading…';

  @override
  String get playerLoadingSubtitles => 'Loading subtitles…';

  @override
  String get playerSourceTooltip => 'Video source';

  @override
  String get playerSubtitleTrackAuto => 'Auto';

  @override
  String get playerSubtitlesOptions => 'Options';

  @override
  String get playerCaptionStyleTitle => 'Subtitle style';

  @override
  String get playerCaptionFontSize => 'Font size';

  @override
  String get playerCaptionFontFamily => 'Font family';

  @override
  String get playerCaptionTextColor => 'Font color';

  @override
  String get playerCaptionBackgroundOpacity => 'Background opacity';

  @override
  String get playerCaptionEdgeStyle => 'Character edge style';

  @override
  String get playerCaptionFontSans => 'Proportional sans-serif';

  @override
  String get playerCaptionFontSerif => 'Serif';

  @override
  String get playerCaptionFontMono => 'Monospaced sans-serif';

  @override
  String get playerCaptionColorWhite => 'White';

  @override
  String get playerCaptionColorYellow => 'Yellow';

  @override
  String get playerCaptionColorGreen => 'Green';

  @override
  String get playerCaptionColorCyan => 'Cyan';

  @override
  String get playerCaptionColorBlue => 'Blue';

  @override
  String get playerCaptionColorRed => 'Red';

  @override
  String get playerCaptionEdgeNone => 'None';

  @override
  String get playerCaptionEdgeOutline => 'Outline';

  @override
  String get playerCaptionEdgeShadow => 'Drop shadow';

  @override
  String get playerCaptionEdgeRaised => 'Raised';

  @override
  String get playerCaptionFontMonoSerif => 'Monospaced serif';

  @override
  String get playerCaptionFontCasual => 'Casual';

  @override
  String get playerCaptionFontSmallCaps => 'Small capitals';

  @override
  String get playerCaptionFontOpacity => 'Font opacity';

  @override
  String get playerCaptionBackgroundColor => 'Background color';

  @override
  String get playerCaptionWindowColor => 'Window color';

  @override
  String get playerCaptionWindowOpacity => 'Window opacity';

  @override
  String get playerCaptionColorMagenta => 'Magenta';

  @override
  String get playerCaptionColorBlack => 'Black';

  @override
  String get playerCaptionEdgeDepressed => 'Depressed';

  @override
  String get playerCaptionReset => 'Reset';

  @override
  String drawerPlaylistProgress(int current, int total) {
    return 'Episodes · $current/$total';
  }

  @override
  String drawerPlaylistTotal(int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total episodes',
      one: '1 episode',
    );
    return 'Episodes · $_temp0';
  }

  @override
  String drawerSourceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String get externalOnlyTitle => 'This source only plays in a browser';

  @override
  String get youtubeUnavailableTitle => 'YouTube player is not ready';

  @override
  String get youtubeUnavailableMessage =>
      'yt-dlp is missing or this build has no webview. Install yt-dlp (or set ANI_DUB_YTDL) and try again.';

  @override
  String get youtubeOpenOnYoutube => 'Open on YouTube';

  @override
  String get playerCopiedSourceLink => 'Source link copied.';

  @override
  String playerTitleEpisodeCount(int number) {
    return 'Episode $number';
  }

  @override
  String get episodeSearchHint => 'Search by episode number…';

  @override
  String get episodesEmpty => 'No episodes in this season yet';

  @override
  String get episodesEmptySearch => 'No episodes match your search';

  @override
  String get episodesLoadErrorTitle => 'Could not load the episode list';

  @override
  String seasonPickerTitle(int count) {
    return 'Choose a season ($count)';
  }

  @override
  String get seasonFallbackFull => 'Full Season';

  @override
  String get cdSeasonList => 'Season list';

  @override
  String get cdSort => 'Sort';

  @override
  String get cdToggleView => 'Change view';

  @override
  String virtualSeasonTitle(String first, String last) {
    return 'Episodes $first-$last';
  }

  @override
  String get episodesLoadErrorGeneric => 'Check your connection and try again.';

  @override
  String get seasonEpisodesUnavailable =>
      'This source does not provide episode lists for other seasons.';

  @override
  String get playerSeekPreviewHint => 'Drag to choose a frame';
}
