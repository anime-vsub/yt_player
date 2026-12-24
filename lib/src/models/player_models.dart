import 'package:material_ui/material_ui.dart' show IconData, VoidCallback, immutable;

import 'media_metadata.dart'
    show Chapter, HeatmapPoint, Storyboard, SubtitleTrack;

/// How a [PlayerSource] must be played.
enum PlayerSourceKind {
  /// Direct progressive stream such as MP4.
  direct,

  /// HTTP Live Streaming playlist (`.m3u8`).
  hls,

  /// YouTube watch page or video id.
  youtube,

  /// Arbitrary embedded page that cannot be played in-app.
  embed,
}

/// A request header a native player should send with the media request.
@immutable
class PlayerHeader {
  const PlayerHeader({required this.name, required this.value});

  final String name;
  final String value;

  @override
  int get hashCode => name.hashCode ^ value.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerHeader &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          value == other.value;
}

/// Separate dub audio stream and its offset relative to the video.
@immutable
class PlayerDubTrack {
  const PlayerDubTrack({
    required this.url,
    this.offsetMs = 0,
    this.mime,
    this.muteVideo = true,
  });

  final String url;
  final int offsetMs;
  final String? mime;
  final bool muteVideo;

  PlayerDubTrack copyWith({
    String? url,
    int? offsetMs,
    String? mime,
    bool? muteVideo,
  }) => PlayerDubTrack(
    url: url ?? this.url,
    offsetMs: offsetMs ?? this.offsetMs,
    mime: mime ?? this.mime,
    muteVideo: muteVideo ?? this.muteVideo,
  );

  @override
  int get hashCode =>
      url.hashCode ^ offsetMs.hashCode ^ mime.hashCode ^ muteVideo.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerDubTrack &&
          runtimeType == other.runtimeType &&
          url == other.url &&
          offsetMs == other.offsetMs &&
          mime == other.mime &&
          muteVideo == other.muteVideo;
}

/// One speed override range in an episode's playback hint.
@immutable
class PlayerSpeedSegment {
  const PlayerSpeedSegment({
    required this.startMs,
    required this.endMs,
    required this.rate,
  });

  final int startMs;
  final int endMs;
  final double rate;

  @override
  int get hashCode => startMs.hashCode ^ endMs.hashCode ^ rate.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerSpeedSegment &&
          runtimeType == other.runtimeType &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          rate == other.rate;
}

/// Speed timeline supplied by a source (e.g. sped-up recaps or endings).
@immutable
class PlayerPlaybackHint {
  const PlayerPlaybackHint({
    this.speedSegments = const [],
    this.defaultSpeed = 1.0,
  });

  final List<PlayerSpeedSegment> speedSegments;
  final double defaultSpeed;

  /// Rate to use at [positionMs]; falls back to [defaultSpeed].
  double rateAtMs(int positionMs) {
    for (final segment in speedSegments) {
      final start = segment.startMs;
      final end = segment.endMs;
      if (positionMs >= start && positionMs < end) return segment.rate;
    }
    return defaultSpeed <= 0 ? 1.0 : defaultSpeed;
  }

  /// Segments whose bounds are sane and non-empty, sorted by start.
  List<PlayerSpeedSegment> get usableSegments => [
    for (final segment in speedSegments)
      if (segment.endMs > segment.startMs) segment,
  ]..sort((a, b) => a.startMs.compareTo(b.startMs));

  @override
  int get hashCode => speedSegments.hashCode ^ defaultSpeed.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerPlaybackHint &&
          runtimeType == other.runtimeType &&
          speedSegments == other.speedSegments &&
          defaultSpeed == other.defaultSpeed;
}

/// A millisecond range on the playback timeline (intro/outro markers).
@immutable
class PlayerTimeRange {
  const PlayerTimeRange({required this.startMs, required this.endMs});

  final int startMs;
  final int endMs;

  bool get isValid => endMs > startMs;

  @override
  int get hashCode => startMs.hashCode ^ endMs.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerTimeRange &&
          runtimeType == other.runtimeType &&
          startMs == other.startMs &&
          endMs == other.endMs;
}

/// One playable stream of an episode.
///
/// Direct MP4 and HLS URLs play through the native `media_kit` engine with the
/// optional headers, referer/user-agent and separate dub audio below. YouTube
/// sources resolve through the injected `PlayerServices.mediaResolver` on
/// desktop or the embedded IFrame bridge on mobile/macOS.
@immutable
class PlayerSource {
  const PlayerSource({
    required this.kind,
    required this.url,
    this.videoId,
    this.name,
    this.quality,
    this.language,
    this.isContent,
    this.intro,
    this.outro,
    this.referer,
    this.userAgent,
    this.headers = const [],
    this.dub,
    this.dubFallbackUrl,
    this.hint = const PlayerPlaybackHint(),
    this.subtitles,
    this.storyboard,
    this.chapters = const [],
    this.heatmap = const [],
  });

  /// Convenience constructor for a progressive MP4/direct URL.
  const PlayerSource.direct(
    String url, {
    List<PlayerHeader> headers = const [],
    String? referer,
    String? userAgent,
    PlayerDubTrack? dub,
    PlayerPlaybackHint hint = const PlayerPlaybackHint(),
    List<SubtitleTrack>? subtitles,
    Storyboard? storyboard,
    List<Chapter> chapters = const [],
    List<HeatmapPoint> heatmap = const [],
  }) : this(
         kind: PlayerSourceKind.direct,
         url: url,
         headers: headers,
         referer: referer,
         userAgent: userAgent,
         dub: dub,
         hint: hint,
         subtitles: subtitles,
         storyboard: storyboard,
         chapters: chapters,
         heatmap: heatmap,
       );

  /// Convenience constructor for an HLS playlist.
  const PlayerSource.hls(
    String url, {
    List<PlayerHeader> headers = const [],
    String? referer,
    String? userAgent,
    PlayerDubTrack? dub,
    PlayerPlaybackHint hint = const PlayerPlaybackHint(),
    List<SubtitleTrack>? subtitles,
    Storyboard? storyboard,
    List<Chapter> chapters = const [],
    List<HeatmapPoint> heatmap = const [],
  }) : this(
         kind: PlayerSourceKind.hls,
         url: url,
         headers: headers,
         referer: referer,
         userAgent: userAgent,
         dub: dub,
         hint: hint,
         subtitles: subtitles,
         storyboard: storyboard,
         chapters: chapters,
         heatmap: heatmap,
       );

  /// Convenience constructor for a YouTube watch URL or video id.
  const PlayerSource.youtube(
    String videoId, {
    String url = '',
    PlayerDubTrack? dub,
    PlayerPlaybackHint hint = const PlayerPlaybackHint(),
  }) : this(
         kind: PlayerSourceKind.youtube,
         url: url,
         videoId: videoId,
         headers: const [],
         dub: dub,
         hint: hint,
       );

  /// Convenience constructor for an external/embedded page.
  const PlayerSource.embed(String url)
    : this(kind: PlayerSourceKind.embed, url: url, headers: const []);

  /// Builds the right source kind from an arbitrary URL.
  ///
  /// `*.m3u8` becomes [PlayerSourceKind.hls], YouTube watch/youtu.be links
  /// become [PlayerSourceKind.youtube], and everything else is treated as a
  /// progressive direct stream (MP4/WebM/etc).
  static PlayerSource fromUrl(
    String url, {
    List<PlayerHeader> headers = const [],
    String? referer,
    String? userAgent,
    PlayerDubTrack? dub,
    PlayerPlaybackHint hint = const PlayerPlaybackHint(),
    List<SubtitleTrack>? subtitles,
    Storyboard? storyboard,
    List<Chapter> chapters = const [],
    List<HeatmapPoint> heatmap = const [],
  }) {
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    final path = uri?.path.toLowerCase() ?? '';
    final id = uri == null
        ? null
        : (host.contains('youtu.be')
              ? uri.pathSegments.where((s) => s.isNotEmpty).firstOrNull
              : uri.queryParameters['v']);
    if (id != null && id.isNotEmpty) {
      return PlayerSource.youtube(id, url: url, dub: dub, hint: hint);
    }
    if (path.endsWith('.m3u8') || url.toLowerCase().contains('.m3u8')) {
      return PlayerSource.hls(
        url,
        headers: headers,
        referer: referer,
        userAgent: userAgent,
        dub: dub,
        hint: hint,
        subtitles: subtitles,
        storyboard: storyboard,
        chapters: chapters,
        heatmap: heatmap,
      );
    }
    return PlayerSource.direct(
      url,
      headers: headers,
      referer: referer,
      userAgent: userAgent,
      dub: dub,
      hint: hint,
      subtitles: subtitles,
      storyboard: storyboard,
      chapters: chapters,
      heatmap: heatmap,
    );
  }

  final PlayerSourceKind kind;
  final String url;
  final String? videoId;

  /// Human name of the upstream server/stream, e.g. `"Ani-One"`.
  final String? name;

  /// Quality label reported by the source, e.g. `"1080p"`.
  final String? quality;

  /// Audio/subtitle language reported by the source, e.g. `"vi"`.
  final String? language;

  /// Whether [url] already holds raw media content instead of a page/url.
  final bool? isContent;

  /// Intro range reported by the source.
  final PlayerTimeRange? intro;

  /// Outro/ending range reported by the source.
  final PlayerTimeRange? outro;

  final String? referer;
  final String? userAgent;
  final List<PlayerHeader> headers;
  final PlayerDubTrack? dub;
  final String? dubFallbackUrl;
  final PlayerPlaybackHint hint;

  /// Optional metadata for non-YouTube sources. YouTube metadata comes from
  /// the host's resolved media callback.
  final List<SubtitleTrack>? subtitles;
  final Storyboard? storyboard;
  final List<Chapter> chapters;
  final List<HeatmapPoint> heatmap;

  bool get hasDub => dub != null && dub!.url.isNotEmpty;

  String get kindLabel => switch (kind) {
    PlayerSourceKind.direct => 'MP4',
    PlayerSourceKind.hls => 'HLS',
    PlayerSourceKind.youtube => 'YouTube',
    PlayerSourceKind.embed => 'Embed',
  };

  /// Friendly source name, falling back to the stream kind label.
  String get displayName {
    final value = name?.trim();
    if (value != null && value.isNotEmpty) return value;
    return kindLabel;
  }

  /// `"1080p · vi"` when the source reports quality/language, else empty.
  String get metaLabel {
    final parts = <String>[];
    for (final value in [quality, language]) {
      final text = value?.trim();
      if (text == null || text.isEmpty || parts.contains(text)) continue;
      parts.add(text);
    }
    return parts.join(' · ');
  }

  /// Full picker label: `"Ani-One · 1080p · vi"`.
  String get displayLabel {
    final meta = metaLabel;
    return meta.isEmpty ? displayName : '$displayName · $meta';
  }

  /// `https://i.ytimg.com/vi/<id>/hqdefault.jpg` or null.
  String? get youtubeThumbnail {
    final id = videoId;
    if (id == null || id.isEmpty) return null;
    return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  }

  PlayerSource copyWith({
    PlayerSourceKind? kind,
    String? url,
    String? videoId,
    String? name,
    String? quality,
    String? language,
    bool? isContent,
    PlayerTimeRange? intro,
    PlayerTimeRange? outro,
    String? referer,
    String? userAgent,
    List<PlayerHeader>? headers,
    PlayerDubTrack? dub,
    String? dubFallbackUrl,
    PlayerPlaybackHint? hint,
    List<SubtitleTrack>? subtitles,
    Storyboard? storyboard,
    List<Chapter>? chapters,
    List<HeatmapPoint>? heatmap,
  }) => PlayerSource(
    kind: kind ?? this.kind,
    url: url ?? this.url,
    videoId: videoId ?? this.videoId,
    name: name ?? this.name,
    quality: quality ?? this.quality,
    language: language ?? this.language,
    isContent: isContent ?? this.isContent,
    intro: intro ?? this.intro,
    outro: outro ?? this.outro,
    referer: referer ?? this.referer,
    userAgent: userAgent ?? this.userAgent,
    headers: headers ?? this.headers,
    dub: dub ?? this.dub,
    dubFallbackUrl: dubFallbackUrl ?? this.dubFallbackUrl,
    hint: hint ?? this.hint,
    subtitles: subtitles ?? this.subtitles,
    storyboard: storyboard ?? this.storyboard,
    chapters: chapters ?? this.chapters,
    heatmap: heatmap ?? this.heatmap,
  );

  @override
  int get hashCode =>
      kind.hashCode ^
      url.hashCode ^
      videoId.hashCode ^
      name.hashCode ^
      quality.hashCode ^
      language.hashCode ^
      isContent.hashCode ^
      intro.hashCode ^
      outro.hashCode ^
      referer.hashCode ^
      userAgent.hashCode ^
      headers.hashCode ^
      dub.hashCode ^
      dubFallbackUrl.hashCode ^
      hint.hashCode ^
      subtitles.hashCode ^
      storyboard.hashCode ^
      chapters.hashCode ^
      heatmap.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerSource &&
          runtimeType == other.runtimeType &&
          kind == other.kind &&
          url == other.url &&
          videoId == other.videoId &&
          name == other.name &&
          quality == other.quality &&
          language == other.language &&
          isContent == other.isContent &&
          intro == other.intro &&
          outro == other.outro &&
          referer == other.referer &&
          userAgent == other.userAgent &&
          headers == other.headers &&
          dub == other.dub &&
          dubFallbackUrl == other.dubFallbackUrl &&
          hint == other.hint &&
          subtitles == other.subtitles &&
          storyboard == other.storyboard &&
          chapters == other.chapters &&
          heatmap == other.heatmap;
}

/// One episode in a server group.
@immutable
class PlayerEpisode {
  const PlayerEpisode({
    required this.index,
    required this.label,
    this.title,
    this.episodeNumber,
    this.thumbnail,
    this.quality,
    this.language,
    this.locked = false,
    required this.sources,
  });

  final int index;
  final String label;
  final String? title;
  final String? episodeNumber;
  final String? thumbnail;
  final String? quality;
  final String? language;
  final bool locked;
  final List<PlayerSource> sources;

  @override
  int get hashCode =>
      index.hashCode ^
      label.hashCode ^
      title.hashCode ^
      episodeNumber.hashCode ^
      thumbnail.hashCode ^
      quality.hashCode ^
      language.hashCode ^
      locked.hashCode ^
      sources.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerEpisode &&
          runtimeType == other.runtimeType &&
          index == other.index &&
          label == other.label &&
          title == other.title &&
          episodeNumber == other.episodeNumber &&
          thumbnail == other.thumbnail &&
          quality == other.quality &&
          language == other.language &&
          locked == other.locked &&
          sources == other.sources;
}

/// One server/dub group of episodes.
@immutable
class PlayerGroup {
  const PlayerGroup({
    required this.label,
    this.provider,
    this.quality,
    this.language,
    this.isDub,
    required this.episodes,
  });

  final String label;
  final String? provider;
  final String? quality;
  final String? language;
  final bool? isDub;
  final List<PlayerEpisode> episodes;

  String get displayNameSync {
    final parts = <String>[];
    void add(String? value) {
      final text = value?.trim();
      if (text == null || text.isEmpty || parts.contains(text)) return;
      parts.add(text);
    }

    add(label);
    add(provider);
    add(quality);
    add(language);
    return parts.join(' · ');
  }

  @override
  int get hashCode =>
      label.hashCode ^
      provider.hashCode ^
      quality.hashCode ^
      language.hashCode ^
      isDub.hashCode ^
      episodes.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerGroup &&
          runtimeType == other.runtimeType &&
          label == other.label &&
          provider == other.provider &&
          quality == other.quality &&
          language == other.language &&
          isDub == other.isDub &&
          episodes == other.episodes;
}

/// Host-provided label overrides for player components.
///
/// Every callback receives the already-resolved model and returns the text to
/// display; returning `null` keeps the package default. This lets an app extend
/// source rows, group chips and episode subtitles without forking the package.
@immutable
class PlayerLabelBuilders {
  const PlayerLabelBuilders({this.source, this.group, this.episodeSubtitle});

  final String? Function(PlayerSource source, int index)? source;
  final String? Function(PlayerGroup group)? group;
  final String? Function(PlayerEpisode episode, PlayerGroup? group)?
  episodeSubtitle;
}

/// One selectable season/part (or virtual chunk) shown by the episode browser.
@immutable
class PlayerSeason {
  const PlayerSeason({required this.id, required this.title});

  final String id;
  final String title;

  @override
  int get hashCode => id.hashCode ^ title.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerSeason &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title;
}

/// Minimal series metadata shown by the player drawer/header.
@immutable
class PlayerMediaCard {
  const PlayerMediaCard({
    required this.id,
    required this.url,
    required this.title,
    this.titleVn,
    this.titleEn,
    this.poster,
    this.latestEpisode,
    this.badges = const [],
    this.year,
  });

  final String id;
  final String url;
  final String title;
  final String? titleVn;
  final String? titleEn;
  final String? poster;
  final String? latestEpisode;
  final List<String> badges;
  final int? year;

  String get displayTitle => (titleVn?.isNotEmpty ?? false) ? titleVn! : title;

  @override
  int get hashCode =>
      id.hashCode ^
      url.hashCode ^
      title.hashCode ^
      titleVn.hashCode ^
      titleEn.hashCode ^
      poster.hashCode ^
      latestEpisode.hashCode ^
      badges.hashCode ^
      year.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerMediaCard &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          url == other.url &&
          title == other.title &&
          titleVn == other.titleVn &&
          titleEn == other.titleEn &&
          poster == other.poster &&
          latestEpisode == other.latestEpisode &&
          badges == other.badges &&
          year == other.year;
}

/// Series detail consumed by the standalone player.
@immutable
class PlayerMediaDetail {
  const PlayerMediaDetail({
    required this.card,
    this.synopsis,
    this.genres = const [],
    this.country,
    this.year,
    this.status,
    this.director,
    this.cast = const [],
    this.backdrop,
    this.seasons = const [],
    required this.groups,
    this.playableEpisodeCount = 0,
  });

  final PlayerMediaCard card;
  final String? synopsis;
  final List<String> genres;
  final String? country;
  final int? year;
  final String? status;
  final String? director;
  final List<String> cast;
  final String? backdrop;

  /// Real seasons (or virtual chunks) in display order. Empty for a single
  /// flat episode list.
  final List<PlayerSeason> seasons;
  final List<PlayerGroup> groups;
  final int playableEpisodeCount;

  /// Copy with a different season list/groups while keeping the metadata.
  PlayerMediaDetail copyWith({
    List<PlayerSeason>? seasons,
    List<PlayerGroup>? groups,
  }) => PlayerMediaDetail(
    card: card,
    synopsis: synopsis,
    genres: genres,
    country: country,
    year: year,
    status: status,
    director: director,
    cast: cast,
    backdrop: backdrop,
    seasons: seasons ?? this.seasons,
    groups: groups ?? this.groups,
    playableEpisodeCount: playableEpisodeCount,
  );

  /// All episodes across groups, de-duplicated by index, ordered by index.
  List<PlayerEpisode> get allEpisodes {
    final byIndex = <int, PlayerEpisode>{};
    for (final group in groups) {
      for (final episode in group.episodes) {
        byIndex.putIfAbsent(episode.index, () => episode);
      }
    }
    final list = byIndex.values.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return list;
  }

  PlayerEpisode? episodeAt(int groupIndex, int episodeIndex) {
    if (groupIndex < 0 || groupIndex >= groups.length) return null;
    for (final episode in groups[groupIndex].episodes) {
      if (episode.index == episodeIndex) return episode;
    }
    return null;
  }

  /// Next playable episode after [episodeIndex] within the same group.
  PlayerEpisode? nextEpisode(int groupIndex, int episodeIndex) {
    if (groupIndex < 0 || groupIndex >= groups.length) return null;
    final episodes =
        groups[groupIndex].episodes.where((e) => e.sources.isNotEmpty).toList()
          ..sort((a, b) => a.index.compareTo(b.index));
    for (final episode in episodes) {
      if (episode.index > episodeIndex) return episode;
    }
    return null;
  }

  @override
  int get hashCode =>
      card.hashCode ^
      synopsis.hashCode ^
      genres.hashCode ^
      country.hashCode ^
      year.hashCode ^
      status.hashCode ^
      director.hashCode ^
      cast.hashCode ^
      backdrop.hashCode ^
      seasons.hashCode ^
      groups.hashCode ^
      playableEpisodeCount.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerMediaDetail &&
          runtimeType == other.runtimeType &&
          card == other.card &&
          synopsis == other.synopsis &&
          genres == other.genres &&
          country == other.country &&
          year == other.year &&
          status == other.status &&
          director == other.director &&
          cast == other.cast &&
          backdrop == other.backdrop &&
          seasons == other.seasons &&
          groups == other.groups &&
          playableEpisodeCount == other.playableEpisodeCount;
}

/// Host-provided action rendered in the fullscreen player above the progress
/// bar (YouTube-style action row).
@immutable
class PlayerOverlayAction {
  const PlayerOverlayAction({
    required this.id,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
  });

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool active;
}
