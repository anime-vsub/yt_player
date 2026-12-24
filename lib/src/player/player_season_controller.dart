import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/player_core.dart';
import '../models/player_models.dart';

/// Maximum episodes shown in one virtual season chunk.
const int kVirtualSeasonChunkSize = 50;

/// Owns the effective season list, episode cache, virtual-season chunks and
/// loading/error state shared by the detail page and the player.
///
/// Sources with one flat episode list expose no real seasons; this controller
/// synthesizes a single fallback season containing [PlayerMediaDetail.groups]
/// so every surface can render the same season-aware UI. Real seasons are
/// fetched on demand through [loader] and cached by id. Any season with more
/// than [kVirtualSeasonChunkSize] episodes is split into local virtual seasons
/// (`"<seasonId>#0"`, `"<seasonId>#1"`, …); switching between chunks never
/// touches the network.
class PlayerSeasonController extends ChangeNotifier {
  PlayerSeasonController({
    required PlayerMediaDetail detail,
    SeasonEpisodesLoader? loader,
    String Function()? fallbackTitle,
    String Function(String first, String last)? virtualTitle,
    String Function()? unavailableMessage,
    String? initialSeasonId,
    int? initialGroupIndex,
    int? initialEpisodeIndex,
  }) : _detail = detail,
       // ignore: prefer_initializing_formals
       _loader = loader,
       _fallbackTitle = fallbackTitle ?? (() => 'Full Season'),
       _virtualTitle =
           virtualTitle ?? ((first, last) => 'Episodes $first-$last'),
       _unavailableMessage =
           unavailableMessage ??
           (() =>
               'This source does not provide episode lists for other seasons.') {
    final real = detail.seasons.isNotEmpty
        ? List<PlayerSeason>.unmodifiable(detail.seasons)
        : List<PlayerSeason>.unmodifiable([
            PlayerSeason(id: detail.card.id, title: _fallbackTitle()),
          ]);
    _realSeasons = real;

    PlayerSeason initial = real.first;
    var matched = false;
    if (initialSeasonId != null && initialSeasonId.isNotEmpty) {
      for (final season in real) {
        if (season.id == initialSeasonId) {
          initial = season;
          matched = true;
          break;
        }
      }
    }
    if (!matched) {
      for (final season in real) {
        if (season.id == detail.card.id) {
          initial = season;
          break;
        }
      }
    }

    _pendingInitialGroupIndex = initialGroupIndex;
    _pendingInitialEpisodeIndex = initialEpisodeIndex;
    _selectedRealId = initial.id;
    _realCache[initial.id] = detail.groups;
    _applyLoaded(initial.id, detail.groups);
  }

  final PlayerMediaDetail _detail;
  final SeasonEpisodesLoader? _loader;
  final String Function() _fallbackTitle;
  final String Function(String first, String last) _virtualTitle;
  final String Function() _unavailableMessage;

  late final List<PlayerSeason> _realSeasons;
  final Map<String, List<PlayerGroup>> _realCache = {};
  final Map<String, List<PlayerGroup>> _chunkCache = {};

  String _selectedRealId = '';
  String? _selectedVirtualId;
  int? _pendingInitialGroupIndex;
  int? _pendingInitialEpisodeIndex;
  List<PlayerSeason> _virtualSeasons = const [];
  List<PlayerGroup> _currentGroups = const [];
  bool _loading = false;
  String? _error;
  int _requestSerial = 0;
  bool _disposed = false;

  /// Series metadata only; seasons/groups live on the controller.
  PlayerMediaDetail get detail => _detail;

  /// Real seasons reported by the source, including the synthesized fallback.
  List<PlayerSeason> get realSeasons => _realSeasons;

  /// Effective seasons in display order; the selected real season is replaced
  /// by its virtual chunks while splitting is active.
  List<PlayerSeason> get effectiveSeasons {
    if (_virtualSeasons.isEmpty) return _realSeasons;
    return [
      for (final season in _realSeasons)
        if (season.id == _selectedRealId) ..._virtualSeasons else season,
    ];
  }

  /// Effective id used by season chips: virtual chunk id when active, otherwise
  /// the selected real season id.
  String get selectedSeasonId => _selectedVirtualId ?? _selectedRealId;

  /// Id of the parent real season backing the current episode list.
  String get selectedRealSeasonId => _selectedRealId;

  /// Selected virtual chunk id, if the current real season was split.
  String? get selectedVirtualSeasonId => _selectedVirtualId;

  /// True when a network season fetch is in flight.
  bool get loading => _loading;

  /// Failure message for the selected season, or null.
  String? get error => _error;

  /// Episode groups for the selected season/virtual chunk.
  List<PlayerGroup> get currentGroups => _currentGroups;

  /// Full episode groups of the selected real season before chunk splitting.
  List<PlayerGroup> get fullGroups =>
      _realCache[_selectedRealId] ?? _currentGroups;

  /// A detail snapshot combining the base metadata with the current season.
  PlayerMediaDetail get currentDetail =>
      _detail.copyWith(seasons: effectiveSeasons, groups: _currentGroups);

  /// Switches to an effective season id (real season or virtual chunk).
  Future<void> selectSeason(String seasonId) async {
    final virtual = _virtualSeasons
        .where((season) => season.id == seasonId)
        .firstOrNull;
    if (virtual != null) {
      _selectVirtual(virtual, _selectedRealId);
      return;
    }

    final real = _realSeasons
        .where((season) => season.id == seasonId)
        .firstOrNull;
    if (real == null) return;

    if (seasonId == selectedSeasonId && _error == null && !_loading) return;

    final cached = _realCache[real.id];
    if (cached != null) {
      _selectedRealId = real.id;
      _applyLoaded(real.id, cached);
      _loading = false;
      _error = null;
      notifyListeners();
      return;
    }

    await _loadReal(real);
  }

  /// Next playable episode after [episodeIndex], crossing into the next
  /// virtual 50-episode chunk when the current chunk ends.
  ///
  /// Virtual chunks are artificial slices of one real season, so auto-next
  /// must keep playing across the slice boundary. Switching chunks updates
  /// the selected effective season and notifies listeners before returning.
  ({int groupIndex, PlayerEpisode episode})? nextEpisodeAcrossChunks(
    int groupIndex,
    int episodeIndex,
  ) {
    final within = currentDetail.nextEpisode(groupIndex, episodeIndex);
    if (within != null) return (groupIndex: groupIndex, episode: within);

    if (_selectedVirtualId == null || _virtualSeasons.isEmpty) return null;
    final seasons = effectiveSeasons;
    final currentIndex = seasons.indexWhere(
      (season) => season.id == _selectedVirtualId,
    );
    if (currentIndex < 0 || currentIndex + 1 >= seasons.length) return null;
    final nextSeason = seasons[currentIndex + 1];
    if (!nextSeason.id.startsWith('$_selectedRealId#')) return null;
    final nextChunk = _chunkCache[nextSeason.id];
    if (nextChunk == null || nextChunk.isEmpty) return null;

    final currentGroup = groupIndex >= 0 && groupIndex < _currentGroups.length
        ? _currentGroups[groupIndex]
        : null;
    var nextGroupIndex = groupIndex.clamp(0, nextChunk.length - 1);
    if (currentGroup != null) {
      final matched = nextChunk.indexWhere(
        (group) =>
            group.label == currentGroup.label &&
            group.provider == currentGroup.provider,
      );
      if (matched >= 0) nextGroupIndex = matched;
    }
    final nextGroup = nextChunk[nextGroupIndex];
    final nextEpisode =
        nextGroup.episodes
            .where((episode) => episode.sources.isNotEmpty)
            .firstOrNull ??
        nextGroup.episodes.firstOrNull;
    if (nextEpisode == null) return null;

    _selectVirtual(nextSeason, _selectedRealId);
    return (groupIndex: nextGroupIndex, episode: nextEpisode);
  }

  /// Retries the selected real season after a failed load.
  Future<void> retry() async {
    if (_loading) return;
    final real = _realSeasons
        .where((season) => season.id == _selectedRealId)
        .firstOrNull;
    if (real == null) return;
    final cached = _realCache[real.id];
    if (cached != null) {
      _applyLoaded(real.id, cached);
      _error = null;
      _loading = false;
      notifyListeners();
      return;
    }
    await _loadReal(real);
  }

  Future<void> _loadReal(PlayerSeason season) async {
    _selectedRealId = season.id;
    _selectedVirtualId = null;
    _virtualSeasons = const [];
    _currentGroups = const [];
    _loading = true;
    _error = null;
    final serial = ++_requestSerial;
    notifyListeners();

    final loader = _loader;
    if (loader == null) {
      _loading = false;
      _error = _unavailableMessage();
      notifyListeners();
      return;
    }

    PlayerResult<List<PlayerGroup>> result;
    try {
      result = await loader(season.id);
    } catch (error) {
      result = PlayerResult.err(
        PlayerFailure(code: 'internal', message: '$error'),
      );
    }
    if (_disposed || serial != _requestSerial) return;
    if (_selectedRealId != season.id) return;

    result.when(
      ok: (groups) {
        _realCache[season.id] = groups;
        _applyLoaded(season.id, groups);
        _loading = false;
        _error = null;
        notifyListeners();
      },
      err: (failure) {
        _currentGroups = const [];
        _virtualSeasons = const [];
        _selectedVirtualId = null;
        _loading = false;
        _error = failure.message;
        notifyListeners();
      },
    );
  }

  void _selectVirtual(PlayerSeason season, String realId) {
    final chunk = _chunkCache[season.id];
    if (chunk == null) return;
    _selectedRealId = realId;
    _selectedVirtualId = season.id;
    _currentGroups = chunk;
    _error = null;
    _loading = false;
    notifyListeners();
  }

  void _applyLoaded(String realId, List<PlayerGroup> full) {
    final chunks = _splitIntoChunks(realId, full);
    if (chunks.isEmpty) {
      _selectedRealId = realId;
      _selectedVirtualId = null;
      _virtualSeasons = const [];
      _currentGroups = full;
      return;
    }

    if (chunks.length <= 1) {
      _selectedRealId = realId;
      _selectedVirtualId = null;
      _virtualSeasons = const [];
      _currentGroups = full;
      return;
    }

    final virtual = <PlayerSeason>[];
    _chunkCache.removeWhere((key, _) => key.startsWith('$realId#'));
    for (var i = 0; i < chunks.length; i++) {
      final id = '$realId#$i';
      _chunkCache[id] = chunks[i];
      final episodes = chunks[i].expand((group) => group.episodes).toList();
      String rangeLabel(PlayerEpisode episode) {
        final number = episode.episodeNumber?.trim();
        return number != null && number.isNotEmpty ? number : episode.label;
      }

      final first = rangeLabel(episodes.first);
      final last = rangeLabel(episodes.last);
      virtual.add(PlayerSeason(id: id, title: _virtualTitle(first, last)));
    }
    var selectedChunk = 0;
    final targetEpisode = _pendingInitialEpisodeIndex;
    if (targetEpisode != null) {
      final targetGroup = _pendingInitialGroupIndex ?? 0;
      for (var i = 0; i < chunks.length; i++) {
        final chunk = chunks[i];
        if (chunk.isEmpty) continue;
        var matched = false;
        if (targetGroup >= 0 && targetGroup < chunk.length) {
          matched = chunk[targetGroup].episodes.any(
            (episode) => episode.index == targetEpisode,
          );
        }
        if (!matched) {
          matched = chunk.any(
            (group) =>
                group.episodes.any((episode) => episode.index == targetEpisode),
          );
        }
        if (matched) {
          selectedChunk = i;
          break;
        }
      }
    }
    _pendingInitialGroupIndex = null;
    _pendingInitialEpisodeIndex = null;

    _selectedRealId = realId;
    _virtualSeasons = List<PlayerSeason>.unmodifiable(virtual);
    _selectedVirtualId = virtual[selectedChunk].id;
    _currentGroups = chunks[selectedChunk];
  }

  /// Splits every group's episode list into [kVirtualSeasonChunkSize] slices.
  List<List<PlayerGroup>> _splitIntoChunks(
    String realId,
    List<PlayerGroup> groups,
  ) {
    var maxLength = 0;
    for (final group in groups) {
      maxLength = math.max(maxLength, group.episodes.length);
    }
    if (maxLength <= kVirtualSeasonChunkSize) return [groups];
    final count = (maxLength / kVirtualSeasonChunkSize).ceil();
    final chunks = <List<PlayerGroup>>[];
    for (var index = 0; index < count; index++) {
      final start = index * kVirtualSeasonChunkSize;
      final end = start + kVirtualSeasonChunkSize;
      final sliced = <PlayerGroup>[];
      for (final group in groups) {
        if (start >= group.episodes.length) continue;
        final episodes = group.episodes.sublist(
          start,
          math.min(end, group.episodes.length),
        );
        if (episodes.isEmpty) continue;
        sliced.add(
          PlayerGroup(
            label: group.label,
            provider: group.provider,
            quality: group.quality,
            language: group.language,
            isDub: group.isDub,
            episodes: episodes,
          ),
        );
      }
      if (sliced.isNotEmpty) chunks.add(sliced);
    }
    return chunks;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
