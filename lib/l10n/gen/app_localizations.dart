import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of YtPlayerLocalizations
/// returned by `YtPlayerLocalizations.of(context)`.
///
/// Applications need to include `YtPlayerLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: YtPlayerLocalizations.localizationsDelegates,
///   supportedLocales: YtPlayerLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the YtPlayerLocalizations.supportedLocales
/// property.
abstract class YtPlayerLocalizations {
  YtPlayerLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static YtPlayerLocalizations of(BuildContext context) {
    return Localizations.of<YtPlayerLocalizations>(
      context,
      YtPlayerLocalizations,
    )!;
  }

  static const LocalizationsDelegate<YtPlayerLocalizations> delegate =
      _YtPlayerLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi'),
  ];

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get actionCopyLink;

  /// No description provided for @stateErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load data'**
  String get stateErrorTitle;

  /// No description provided for @stateErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get stateErrorGeneric;

  /// No description provided for @apiErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'No network connection. Check Wi-Fi and try again.'**
  String get apiErrorNetwork;

  /// No description provided for @apiErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'The server took too long to respond. Try again.'**
  String get apiErrorTimeout;

  /// No description provided for @apiErrorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'You\'re going a little fast. Wait a few seconds and try again.'**
  String get apiErrorRateLimited;

  /// No description provided for @apiErrorHttp.
  ///
  /// In en, this message translates to:
  /// **'The source returned an error. Try again later.'**
  String get apiErrorHttp;

  /// No description provided for @apiErrorParse.
  ///
  /// In en, this message translates to:
  /// **'Could not read the movie data (the source may have changed).'**
  String get apiErrorParse;

  /// No description provided for @apiErrorNoStream.
  ///
  /// In en, this message translates to:
  /// **'This episode has no playable source yet.'**
  String get apiErrorNoStream;

  /// No description provided for @apiErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'The source does not support this feature.'**
  String get apiErrorUnsupported;

  /// No description provided for @apiErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'This content is no longer on the source.'**
  String get apiErrorNotFound;

  /// No description provided for @apiErrorInternal.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong inside the app. Please try again.'**
  String get apiErrorInternal;

  /// No description provided for @apiErrorUnknownSource.
  ///
  /// In en, this message translates to:
  /// **'Source \"{id}\" was not found.'**
  String apiErrorUnknownSource(String id);

  /// No description provided for @apiErrorMissingHelper.
  ///
  /// In en, this message translates to:
  /// **'YouTube playback needs yt-dlp. Install it with \"pip install -U yt-dlp\" or set ANI_DUB_YTDL to the executable.'**
  String get apiErrorMissingHelper;

  /// No description provided for @apiErrorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get apiErrorUnknown;

  /// No description provided for @playerErrorYoutubeBridge.
  ///
  /// In en, this message translates to:
  /// **'The YouTube stream extractor is not connected.'**
  String get playerErrorYoutubeBridge;

  /// No description provided for @playerErrorOpenSource.
  ///
  /// In en, this message translates to:
  /// **'Could not open the stream: {detail}'**
  String playerErrorOpenSource(String detail);

  /// No description provided for @playerErrorDub.
  ///
  /// In en, this message translates to:
  /// **'Could not load dub audio: {detail}'**
  String playerErrorDub(String detail);

  /// No description provided for @playerErrorQuality.
  ///
  /// In en, this message translates to:
  /// **'Could not switch playback quality: {detail}'**
  String playerErrorQuality(String detail);

  /// No description provided for @playerErrorSubtitleBridge.
  ///
  /// In en, this message translates to:
  /// **'The subtitle downloader is not connected.'**
  String get playerErrorSubtitleBridge;

  /// No description provided for @playerErrorSubtitleEmpty.
  ///
  /// In en, this message translates to:
  /// **'The subtitle file is empty or could not be read.'**
  String get playerErrorSubtitleEmpty;

  /// No description provided for @playerErrorEpisodeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This episode is no longer available.'**
  String get playerErrorEpisodeUnavailable;

  /// No description provided for @playerErrorYoutubeInit.
  ///
  /// In en, this message translates to:
  /// **'Could not start the YouTube player.'**
  String get playerErrorYoutubeInit;

  /// No description provided for @playerErrorYoutubeRejected.
  ///
  /// In en, this message translates to:
  /// **'YouTube refused to play (code {code}).'**
  String playerErrorYoutubeRejected(String code);

  /// No description provided for @playerErrorYoutubeError.
  ///
  /// In en, this message translates to:
  /// **'YouTube playback error: {detail}'**
  String playerErrorYoutubeError(String detail);

  /// No description provided for @playerBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get playerBrightness;

  /// No description provided for @playerVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get playerVolume;

  /// No description provided for @playerPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get playerPlay;

  /// No description provided for @playerPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get playerPause;

  /// No description provided for @playerPlayPauseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Play/Pause (K)'**
  String get playerPlayPauseTooltip;

  /// No description provided for @playerMuteTooltip.
  ///
  /// In en, this message translates to:
  /// **'Mute/Unmute (M)'**
  String get playerMuteTooltip;

  /// No description provided for @playerSubtitlesOnTooltip.
  ///
  /// In en, this message translates to:
  /// **'Turn subtitles off (C)'**
  String get playerSubtitlesOnTooltip;

  /// No description provided for @playerSubtitlesOffTooltip.
  ///
  /// In en, this message translates to:
  /// **'Turn subtitles on (C)'**
  String get playerSubtitlesOffTooltip;

  /// No description provided for @playerAutoplayOnTooltip.
  ///
  /// In en, this message translates to:
  /// **'Turn autoplay off'**
  String get playerAutoplayOnTooltip;

  /// No description provided for @playerAutoplayOffTooltip.
  ///
  /// In en, this message translates to:
  /// **'Turn autoplay on'**
  String get playerAutoplayOffTooltip;

  /// No description provided for @playerSkipIntro.
  ///
  /// In en, this message translates to:
  /// **'Intro'**
  String get playerSkipIntro;

  /// No description provided for @playerSkipOutro.
  ///
  /// In en, this message translates to:
  /// **'Outro'**
  String get playerSkipOutro;

  /// No description provided for @playerSkipPrompt.
  ///
  /// In en, this message translates to:
  /// **'Skip this part?'**
  String get playerSkipPrompt;

  /// No description provided for @playerSkipAction.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get playerSkipAction;

  /// No description provided for @playerSkipDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get playerSkipDismiss;

  /// No description provided for @playerSettingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get playerSettingsTooltip;

  /// No description provided for @playerEpisodesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get playerEpisodesTooltip;

  /// No description provided for @playerFullscreenTooltip.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen (F)'**
  String get playerFullscreenTooltip;

  /// No description provided for @playerExitFullscreenTooltip.
  ///
  /// In en, this message translates to:
  /// **'Exit fullscreen (F)'**
  String get playerExitFullscreenTooltip;

  /// No description provided for @playerDubOnTooltip.
  ///
  /// In en, this message translates to:
  /// **'Turn dub off'**
  String get playerDubOnTooltip;

  /// No description provided for @playerDubOffTooltip.
  ///
  /// In en, this message translates to:
  /// **'Turn dub on'**
  String get playerDubOffTooltip;

  /// No description provided for @playerDubOffsetTooltip.
  ///
  /// In en, this message translates to:
  /// **'Adjust dub offset'**
  String get playerDubOffsetTooltip;

  /// No description provided for @playerDubActive.
  ///
  /// In en, this message translates to:
  /// **'Dub'**
  String get playerDubActive;

  /// No description provided for @playerAudioOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original audio'**
  String get playerAudioOriginal;

  /// No description provided for @playerDubOffsetTitle.
  ///
  /// In en, this message translates to:
  /// **'Dub offset'**
  String get playerDubOffsetTitle;

  /// No description provided for @playerDubOffsetHelp.
  ///
  /// In en, this message translates to:
  /// **'Positive: dub audio lags behind the video. Saved per episode.'**
  String get playerDubOffsetHelp;

  /// No description provided for @playerCinemaMode.
  ///
  /// In en, this message translates to:
  /// **'Cinema mode'**
  String get playerCinemaMode;

  /// No description provided for @playerSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get playerSettingsTitle;

  /// No description provided for @playerQualityTitle.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get playerQualityTitle;

  /// No description provided for @playerSpeedTitle.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get playerSpeedTitle;

  /// No description provided for @playerSubtitlesTitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get playerSubtitlesTitle;

  /// No description provided for @playerAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get playerAuto;

  /// No description provided for @playerHighest.
  ///
  /// In en, this message translates to:
  /// **'Highest'**
  String get playerHighest;

  /// No description provided for @playerOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get playerOff;

  /// No description provided for @playerNormalSpeed.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get playerNormalSpeed;

  /// No description provided for @playerLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get playerLoading;

  /// No description provided for @playerLoadingSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Loading subtitles…'**
  String get playerLoadingSubtitles;

  /// No description provided for @playerSourceTooltip.
  ///
  /// In en, this message translates to:
  /// **'Video source'**
  String get playerSourceTooltip;

  /// No description provided for @playerSubtitleTrackAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get playerSubtitleTrackAuto;

  /// No description provided for @playerSubtitlesOptions.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get playerSubtitlesOptions;

  /// No description provided for @playerCaptionStyleTitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitle style'**
  String get playerCaptionStyleTitle;

  /// No description provided for @playerCaptionFontSize.
  ///
  /// In en, this message translates to:
  /// **'Font size'**
  String get playerCaptionFontSize;

  /// No description provided for @playerCaptionFontFamily.
  ///
  /// In en, this message translates to:
  /// **'Font family'**
  String get playerCaptionFontFamily;

  /// No description provided for @playerCaptionTextColor.
  ///
  /// In en, this message translates to:
  /// **'Font color'**
  String get playerCaptionTextColor;

  /// No description provided for @playerCaptionBackgroundOpacity.
  ///
  /// In en, this message translates to:
  /// **'Background opacity'**
  String get playerCaptionBackgroundOpacity;

  /// No description provided for @playerCaptionEdgeStyle.
  ///
  /// In en, this message translates to:
  /// **'Character edge style'**
  String get playerCaptionEdgeStyle;

  /// No description provided for @playerCaptionFontSans.
  ///
  /// In en, this message translates to:
  /// **'Proportional sans-serif'**
  String get playerCaptionFontSans;

  /// No description provided for @playerCaptionFontSerif.
  ///
  /// In en, this message translates to:
  /// **'Serif'**
  String get playerCaptionFontSerif;

  /// No description provided for @playerCaptionFontMono.
  ///
  /// In en, this message translates to:
  /// **'Monospaced sans-serif'**
  String get playerCaptionFontMono;

  /// No description provided for @playerCaptionColorWhite.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get playerCaptionColorWhite;

  /// No description provided for @playerCaptionColorYellow.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get playerCaptionColorYellow;

  /// No description provided for @playerCaptionColorGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get playerCaptionColorGreen;

  /// No description provided for @playerCaptionColorCyan.
  ///
  /// In en, this message translates to:
  /// **'Cyan'**
  String get playerCaptionColorCyan;

  /// No description provided for @playerCaptionColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get playerCaptionColorBlue;

  /// No description provided for @playerCaptionColorRed.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get playerCaptionColorRed;

  /// No description provided for @playerCaptionEdgeNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get playerCaptionEdgeNone;

  /// No description provided for @playerCaptionEdgeOutline.
  ///
  /// In en, this message translates to:
  /// **'Outline'**
  String get playerCaptionEdgeOutline;

  /// No description provided for @playerCaptionEdgeShadow.
  ///
  /// In en, this message translates to:
  /// **'Drop shadow'**
  String get playerCaptionEdgeShadow;

  /// No description provided for @playerCaptionEdgeRaised.
  ///
  /// In en, this message translates to:
  /// **'Raised'**
  String get playerCaptionEdgeRaised;

  /// No description provided for @playerCaptionFontMonoSerif.
  ///
  /// In en, this message translates to:
  /// **'Monospaced serif'**
  String get playerCaptionFontMonoSerif;

  /// No description provided for @playerCaptionFontCasual.
  ///
  /// In en, this message translates to:
  /// **'Casual'**
  String get playerCaptionFontCasual;

  /// No description provided for @playerCaptionFontSmallCaps.
  ///
  /// In en, this message translates to:
  /// **'Small capitals'**
  String get playerCaptionFontSmallCaps;

  /// No description provided for @playerCaptionFontOpacity.
  ///
  /// In en, this message translates to:
  /// **'Font opacity'**
  String get playerCaptionFontOpacity;

  /// No description provided for @playerCaptionBackgroundColor.
  ///
  /// In en, this message translates to:
  /// **'Background color'**
  String get playerCaptionBackgroundColor;

  /// No description provided for @playerCaptionWindowColor.
  ///
  /// In en, this message translates to:
  /// **'Window color'**
  String get playerCaptionWindowColor;

  /// No description provided for @playerCaptionWindowOpacity.
  ///
  /// In en, this message translates to:
  /// **'Window opacity'**
  String get playerCaptionWindowOpacity;

  /// No description provided for @playerCaptionColorMagenta.
  ///
  /// In en, this message translates to:
  /// **'Magenta'**
  String get playerCaptionColorMagenta;

  /// No description provided for @playerCaptionColorBlack.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get playerCaptionColorBlack;

  /// No description provided for @playerCaptionEdgeDepressed.
  ///
  /// In en, this message translates to:
  /// **'Depressed'**
  String get playerCaptionEdgeDepressed;

  /// No description provided for @playerCaptionReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get playerCaptionReset;

  /// No description provided for @drawerPlaylistProgress.
  ///
  /// In en, this message translates to:
  /// **'Episodes · {current}/{total}'**
  String drawerPlaylistProgress(int current, int total);

  /// No description provided for @drawerPlaylistTotal.
  ///
  /// In en, this message translates to:
  /// **'Episodes · {total, plural, =1{1 episode} other{{total} episodes}}'**
  String drawerPlaylistTotal(int total);

  /// No description provided for @drawerSourceCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 source} other{{count} sources}}'**
  String drawerSourceCount(int count);

  /// No description provided for @externalOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'This source only plays in a browser'**
  String get externalOnlyTitle;

  /// No description provided for @youtubeUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'YouTube player is not ready'**
  String get youtubeUnavailableTitle;

  /// No description provided for @youtubeUnavailableMessage.
  ///
  /// In en, this message translates to:
  /// **'yt-dlp is missing or this build has no webview. Install yt-dlp (or set ANI_DUB_YTDL) and try again.'**
  String get youtubeUnavailableMessage;

  /// No description provided for @youtubeOpenOnYoutube.
  ///
  /// In en, this message translates to:
  /// **'Open on YouTube'**
  String get youtubeOpenOnYoutube;

  /// No description provided for @playerCopiedSourceLink.
  ///
  /// In en, this message translates to:
  /// **'Source link copied.'**
  String get playerCopiedSourceLink;

  /// No description provided for @playerTitleEpisodeCount.
  ///
  /// In en, this message translates to:
  /// **'Episode {number}'**
  String playerTitleEpisodeCount(int number);

  /// No description provided for @episodeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by episode number…'**
  String get episodeSearchHint;

  /// No description provided for @episodesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No episodes in this season yet'**
  String get episodesEmpty;

  /// No description provided for @episodesEmptySearch.
  ///
  /// In en, this message translates to:
  /// **'No episodes match your search'**
  String get episodesEmptySearch;

  /// No description provided for @episodesLoadErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load the episode list'**
  String get episodesLoadErrorTitle;

  /// No description provided for @seasonPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a season ({count})'**
  String seasonPickerTitle(int count);

  /// No description provided for @seasonFallbackFull.
  ///
  /// In en, this message translates to:
  /// **'Full Season'**
  String get seasonFallbackFull;

  /// No description provided for @cdSeasonList.
  ///
  /// In en, this message translates to:
  /// **'Season list'**
  String get cdSeasonList;

  /// No description provided for @cdSort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get cdSort;

  /// No description provided for @cdToggleView.
  ///
  /// In en, this message translates to:
  /// **'Change view'**
  String get cdToggleView;

  /// No description provided for @virtualSeasonTitle.
  ///
  /// In en, this message translates to:
  /// **'Episodes {first}-{last}'**
  String virtualSeasonTitle(String first, String last);

  /// No description provided for @episodesLoadErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get episodesLoadErrorGeneric;

  /// No description provided for @seasonEpisodesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This source does not provide episode lists for other seasons.'**
  String get seasonEpisodesUnavailable;

  /// No description provided for @playerSeekPreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to choose a frame'**
  String get playerSeekPreviewHint;
}

class _YtPlayerLocalizationsDelegate
    extends LocalizationsDelegate<YtPlayerLocalizations> {
  const _YtPlayerLocalizationsDelegate();

  @override
  Future<YtPlayerLocalizations> load(Locale locale) {
    return SynchronousFuture<YtPlayerLocalizations>(
      lookupYtPlayerLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_YtPlayerLocalizationsDelegate old) => false;
}

YtPlayerLocalizations lookupYtPlayerLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return YtPlayerLocalizationsEn();
    case 'vi':
      return YtPlayerLocalizationsVi();
  }

  throw FlutterError(
    'YtPlayerLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
