import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../core/player_l10n.dart';
import '../core/player_theme.dart';
import '../models/player_models.dart';

/// YouTube/Komorei-style episode browser shared by the player drawer and host
/// sheets: season chips with a vertical season picker, group chips, search,
/// ascending/descending sort, grid/list toggle, skeleton/empty/error states,
/// per-view saved scroll offsets and one-time auto-scroll to the active
/// episode.
class EpisodeBrowser extends StatefulWidget {
  const EpisodeBrowser({
    super.key,
    required this.seasons,
    required this.selectedSeasonId,
    required this.onSeasonSelected,
    required this.groups,
    this.selectedGroupIndex = 0,
    this.onGroupSelected,
    required this.activeEpisodeIndex,
    this.activeGroupIndex,
    this.watchedThrough = -1,
    this.posterUrl,
    this.episodeProgress,
    this.loading = false,
    this.error,
    this.onRetry,
    this.labels,
    required this.onSelectEpisode,
  });

  final List<PlayerSeason> seasons;
  final String? selectedSeasonId;
  final ValueChanged<String>? onSeasonSelected;
  final List<PlayerGroup> groups;
  final int selectedGroupIndex;
  final ValueChanged<int>? onGroupSelected;

  /// [PlayerEpisode.index] of the playing episode, or null when unavailable.
  final int? activeEpisodeIndex;

  /// Group the playing episode belongs to; when null the active index matches
  /// in any group.
  final int? activeGroupIndex;

  /// Highest episode index considered watched; rows at or below it get a check.
  final int watchedThrough;
  final String? posterUrl;

  /// Optional per-episode progress fraction in `0..1` for list rows.
  final double Function(PlayerEpisode episode)? episodeProgress;

  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  final PlayerLabelBuilders? labels;
  final void Function(int groupIndex, PlayerEpisode episode) onSelectEpisode;

  @override
  State<EpisodeBrowser> createState() => _EpisodeBrowserState();
}

class _EpisodeBrowserState extends State<EpisodeBrowser> {
  final TextEditingController _search = TextEditingController();
  bool _isGridView = false;
  bool _isAscending = true;
  bool _showSeasonList = false;

  final Map<String, ScrollController> _listControllers = {};
  final Map<String, ScrollController> _gridControllers = {};
  final Set<String> _autoScrolled = {};
  final Map<String, GlobalKey> _seasonChipKeys = {};
  final ScrollController _seasonRowController = ScrollController();

  @override
  void dispose() {
    _search.dispose();
    _seasonRowController.dispose();
    for (final controller in [
      ..._listControllers.values,
      ..._gridControllers.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant EpisodeBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedSeasonId != widget.selectedSeasonId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSelectedSeason();
      });
    }
  }

  void _revealSelectedSeason() {
    final key = _seasonChipKeys[widget.selectedSeasonId];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String get _viewContentKey =>
      '${widget.selectedSeasonId ?? ''}|${widget.selectedGroupIndex}|'
      '${_isAscending ? 'asc' : 'desc'}|${_search.text.trim()}';

  List<PlayerEpisode> _filtered(PlayerGroup? group) {
    if (group == null) return const [];
    final query = _search.text.trim().toLowerCase();
    final list = <PlayerEpisode>[];
    for (final ep in group.episodes) {
      if (query.isEmpty ||
          ep.label.toLowerCase().contains(query) ||
          ep.index.toString().contains(query) ||
          (ep.title?.toLowerCase().contains(query) ?? false)) {
        list.add(ep);
      }
    }
    list.sort(
      (a, b) => _isAscending
          ? a.index.compareTo(b.index)
          : b.index.compareTo(a.index),
    );
    return list;
  }

  bool _isActive(PlayerEpisode ep, int groupIndex) {
    if (widget.activeEpisodeIndex == null) return false;
    if (widget.activeGroupIndex != null &&
        widget.activeGroupIndex != groupIndex) {
      return false;
    }
    return ep.index == widget.activeEpisodeIndex;
  }

  void _scheduleAutoScroll({
    required String key,
    required int activeIndex,
    required bool grid,
    double gridWidth = 0,
  }) {
    if (activeIndex < 0 || _autoScrolled.contains(key)) return;
    if (widget.loading || widget.error != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _autoScrolled.contains(key)) return;
      final controller = (grid ? _gridControllers : _listControllers)[key];
      if (controller == null || !controller.hasClients) return;
      double target;
      if (grid) {
        final count = math.max(
          1,
          ((gridWidth + _gridSpacing) / (_gridExtent + _gridSpacing)).ceil(),
        );
        target = (activeIndex ~/ count) * (_gridTileHeight + _gridSpacing);
      } else {
        target = activeIndex * _listItemExtent;
      }
      controller.jumpTo(
        target.clamp(0.0, controller.position.maxScrollExtent).toDouble(),
      );
      _autoScrolled.add(key);
    });
  }

  void _selectSeason(String id) {
    setState(() => _showSeasonList = false);
    widget.onSeasonSelected?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    final palette = context.playerTheme;
    final groupIndex = widget.groups.isEmpty
        ? 0
        : widget.selectedGroupIndex.clamp(0, widget.groups.length - 1);
    final group = widget.groups.isEmpty ? null : widget.groups[groupIndex];
    final episodes = _filtered(group);
    final activeIndex = episodes.indexWhere((ep) => _isActive(ep, groupIndex));

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final isSeasonPane = child.key == const ValueKey('season-picker');
        final incomingOffset = isSeasonPane
            ? const Offset(0.12, 0)
            : const Offset(-0.12, 0);
        final outgoingOffset = isSeasonPane
            ? const Offset(0.06, 0)
            : const Offset(-0.06, 0);
        final offset = Tween<Offset>(
          begin: animation.status == AnimationStatus.reverse
              ? outgoingOffset
              : incomingOffset,
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: _showSeasonList
          ? KeyedSubtree(
              key: const ValueKey('season-picker'),
              child: _SeasonPickerPane(
                seasons: widget.seasons,
                selectedSeasonId: widget.selectedSeasonId,
                onSelect: _selectSeason,
                onClose: () => setState(() => _showSeasonList = false),
              ),
            )
          : Column(
              key: const ValueKey('episode-content'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.seasons.isNotEmpty) ...[
                  _buildSeasonRow(context, palette, l10n),
                  const SizedBox(height: 10),
                ],
                if (widget.groups.length > 1) ...[
                  _buildGroupRow(context, palette, groupIndex),
                  const SizedBox(height: 10),
                ],
                _buildControls(context, palette, l10n),
                const SizedBox(height: 10),
                Expanded(
                  child: _buildBody(
                    context,
                    palette,
                    l10n,
                    group,
                    groupIndex,
                    episodes,
                    activeIndex,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSeasonRow(
    BuildContext context,
    PlayerTheme palette,
    YtPlayerLocalizations l10n,
  ) {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 34,
            child: ListView.separated(
              controller: _seasonRowController,
              scrollDirection: Axis.horizontal,
              itemCount: widget.seasons.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final season = widget.seasons[index];
                final selected = season.id == widget.selectedSeasonId;
                final key = _seasonChipKeys.putIfAbsent(
                  season.id,
                  GlobalKey.new,
                );
                return Material(
                  key: key,
                  color: selected
                      ? palette.progressColor.withValues(alpha: 0.18)
                      : palette.drawerChip,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: selected
                          ? palette.progressColor
                          : palette.drawerChip,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _selectSeason(season.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected
                                  ? palette.progressColor
                                  : Colors.transparent,
                            ),
                          ),
                          if (selected) const SizedBox(width: 6),
                          Text(
                            season.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? palette.progressColor
                                  : palette.drawerTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        _SquareButton(
          icon: Icons.list_alt_rounded,
          tooltip: l10n.cdSeasonList,
          palette: palette,
          onPressed: () => setState(() => _showSeasonList = true),
        ),
      ],
    );
  }

  Widget _buildGroupRow(
    BuildContext context,
    PlayerTheme palette,
    int selectedGroupIndex,
  ) {
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: widget.groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final selected = index == selectedGroupIndex;
          final group = widget.groups[index];
          return Material(
            color: selected
                ? palette.progressColor.withValues(alpha: 0.18)
                : palette.drawerChip,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => widget.onGroupSelected?.call(index),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                child: Center(
                  child: Text(
                    widget.labels?.group?.call(group) ?? group.displayNameSync,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? palette.progressColor
                          : palette.drawerText,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildControls(
    BuildContext context,
    PlayerTheme palette,
    YtPlayerLocalizations l10n,
  ) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: palette.drawerChip,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: palette.drawerChip.withValues(alpha: 0.9),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 16,
                  color: palette.drawerTextMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: palette.drawerText, fontSize: 12.5),
                    cursorColor: palette.progressColor,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                      hintText: l10n.episodeSearchHint,
                      hintStyle: TextStyle(
                        color: palette.drawerTextMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        _SquareButton(
          icon: Icons.sort_rounded,
          tooltip: l10n.cdSort,
          palette: palette,
          active: !_isAscending,
          onPressed: () => setState(() => _isAscending = !_isAscending),
        ),
        const SizedBox(width: 8),
        _SquareButton(
          icon: _isGridView ? Icons.grid_view_rounded : Icons.view_list_rounded,
          tooltip: l10n.cdToggleView,
          palette: palette,
          active: _isGridView,
          onPressed: () => setState(() => _isGridView = !_isGridView),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    PlayerTheme palette,
    YtPlayerLocalizations l10n,
    PlayerGroup? group,
    int groupIndex,
    List<PlayerEpisode> episodes,
    int activeIndex,
  ) {
    if (widget.error != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: palette.drawerTextMuted,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.episodesLoadErrorTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.drawerText,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.drawerTextMuted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: widget.onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.progressColor,
                  foregroundColor: Colors.white,
                ),
                child: Text(l10n.actionRetry),
              ),
            ],
          ),
        ),
      );
    }

    if (widget.loading && episodes.isEmpty) {
      return _EpisodesSkeleton(isGridView: _isGridView, palette: palette);
    }

    if (episodes.isEmpty && !widget.loading) {
      final searched = _search.text.trim().isNotEmpty;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.article_outlined,
                size: 40,
                color: palette.drawerTextMuted,
              ),
              const SizedBox(height: 12),
              Text(
                searched ? l10n.episodesEmptySearch : l10n.episodesEmpty,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.drawerTextMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    if (_isGridView) {
      return _buildGrid(palette, groupIndex, episodes, activeIndex);
    }
    return _buildList(palette, group, groupIndex, episodes, activeIndex);
  }

  Widget _buildGrid(
    PlayerTheme palette,
    int groupIndex,
    List<PlayerEpisode> episodes,
    int activeIndex,
  ) {
    final key = 'grid|$_viewContentKey';
    final controller = _gridControllers.putIfAbsent(key, ScrollController.new);
    return LayoutBuilder(
      builder: (context, constraints) {
        _scheduleAutoScroll(
          key: key,
          activeIndex: activeIndex,
          grid: true,
          gridWidth: constraints.maxWidth,
        );
        return GridView.builder(
          key: PageStorageKey(key),
          controller: controller,
          padding: const EdgeInsets.only(bottom: 28),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: _gridExtent,
            mainAxisExtent: _gridTileHeight,
            crossAxisSpacing: _gridSpacing,
            mainAxisSpacing: _gridSpacing,
          ),
          itemCount: episodes.length,
          itemBuilder: (context, index) {
            final ep = episodes[index];
            final active = _isActive(ep, groupIndex);
            final playable = ep.sources.isNotEmpty && !ep.locked;
            return Material(
              color: active
                  ? palette.progressColor.withValues(alpha: 0.2)
                  : palette.drawerChip,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                  color: active ? palette.progressColor : palette.drawerChip,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: playable
                    ? () => widget.onSelectEpisode(groupIndex, ep)
                    : null,
                child: Opacity(
                  opacity: playable ? 1 : 0.38,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        ep.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: active
                              ? palette.progressColor
                              : palette.drawerText,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildList(
    PlayerTheme palette,
    PlayerGroup? group,
    int groupIndex,
    List<PlayerEpisode> episodes,
    int activeIndex,
  ) {
    final key = 'list|$_viewContentKey';
    final controller = _listControllers.putIfAbsent(key, ScrollController.new);
    _scheduleAutoScroll(key: key, activeIndex: activeIndex, grid: false);
    return ListView.separated(
      key: PageStorageKey(key),
      controller: controller,
      padding: const EdgeInsets.only(bottom: 28),
      itemCount: episodes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final ep = episodes[index];
        final active = _isActive(ep, groupIndex);
        final playable = ep.sources.isNotEmpty && !ep.locked;
        final watched =
            widget.watchedThrough >= 0 &&
            ep.index <= widget.watchedThrough &&
            !active;
        final progress = widget.episodeProgress?.call(ep) ?? 0.0;
        final title = (ep.title?.isNotEmpty ?? false) ? ep.title! : ep.label;
        final source = ep.sources.isNotEmpty ? ep.sources.first : null;
        final bylineParts = <String>[];
        void addByline(String? value) {
          final text = value?.trim();
          if (text == null || text.isEmpty || bylineParts.contains(text)) {
            return;
          }
          bylineParts.add(text);
        }

        if (source != null) {
          final sourceName = source.name?.trim();
          addByline(
            sourceName != null && sourceName.isNotEmpty
                ? sourceName
                : source.kindLabel,
          );
          addByline(source.quality ?? ep.quality);
          addByline(source.language ?? ep.language);
        } else {
          addByline(ep.quality);
          addByline(ep.language);
          addByline(group?.displayNameSync);
        }
        final defaultByline = bylineParts.join(' · ');
        final byline =
            widget.labels?.episodeSubtitle?.call(ep, group) ?? defaultByline;
        final thumb = ep.thumbnail?.trim();

        return _EpisodeListCard(
          episode: ep,
          title: title,
          byline: byline,
          posterUrl: thumb != null && thumb.isNotEmpty
              ? thumb
              : widget.posterUrl,
          active: active,
          watched: watched,
          playable: playable,
          progress: progress.clamp(0.0, 1.0),
          palette: palette,
          onTap: playable ? () => widget.onSelectEpisode(groupIndex, ep) : null,
        );
      },
    );
  }

  static const double _gridExtent = 72;
  static const double _gridSpacing = 8;
  static const double _gridTileHeight = 42;
  // 54px poster + 8px vertical padding + 8px gap + 8px row border allowance.
  static const double _listItemExtent = 78;
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.icon,
    required this.tooltip,
    required this.palette,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final PlayerTheme palette;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active
            ? palette.progressColor.withValues(alpha: 0.18)
            : palette.drawerChip,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: active ? palette.progressColor : palette.drawerChip,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              size: 17,
              color: active ? palette.progressColor : palette.drawerTextMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SeasonPickerPane extends StatelessWidget {
  const _SeasonPickerPane({
    required this.seasons,
    required this.selectedSeasonId,
    required this.onSelect,
    required this.onClose,
  });

  final List<PlayerSeason> seasons;
  final String? selectedSeasonId;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.playerL10n;
    final palette = context.playerTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.seasonPickerTitle(seasons.length),
                style: TextStyle(
                  color: palette.drawerText,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              onPressed: onClose,
              tooltip: l10n.actionClose,
              icon: Icon(Icons.close_rounded, color: palette.drawerTextMuted),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: seasons.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final season = seasons[index];
              final selected = season.id == selectedSeasonId;
              return Material(
                color: selected
                    ? palette.progressColor.withValues(alpha: 0.18)
                    : palette.drawerChip,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: selected
                        ? palette.progressColor
                        : palette.drawerChip,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelect(season.id),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            season.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? palette.progressColor
                                  : palette.drawerTextMuted,
                            ),
                          ),
                        ),
                        if (selected)
                          Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: palette.progressColor,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EpisodeListCard extends StatelessWidget {
  const _EpisodeListCard({
    required this.episode,
    required this.title,
    required this.byline,
    required this.posterUrl,
    required this.active,
    required this.watched,
    required this.playable,
    required this.progress,
    required this.palette,
    required this.onTap,
  });

  final PlayerEpisode episode;
  final String title;
  final String byline;
  final String? posterUrl;
  final bool active;
  final bool watched;
  final bool playable;
  final double progress;
  final PlayerTheme palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? palette.progressColor.withValues(alpha: 0.12)
          : palette.drawerChip.withValues(alpha: 0.72),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: active ? palette.progressColor : palette.drawerChip,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: playable ? 1 : 0.42,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                _Thumb(
                  posterUrl: posterUrl,
                  active: active,
                  watched: watched,
                  progress: progress,
                  palette: palette,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: active
                              ? palette.progressColor
                              : palette.drawerText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        byline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.drawerTextMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (watched)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: palette.drawerTextMuted,
                    ),
                  ),
                Icon(
                  episode.locked
                      ? Icons.lock_outline_rounded
                      : active
                      ? Icons.volume_up_rounded
                      : Icons.play_arrow_rounded,
                  size: 20,
                  color: active ? palette.progressColor : palette.drawerText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.posterUrl,
    required this.active,
    required this.watched,
    required this.progress,
    required this.palette,
  });

  final String? posterUrl;
  final bool active;
  final bool watched;
  final double progress;
  final PlayerTheme palette;

  @override
  Widget build(BuildContext context) {
    final url = posterUrl;
    return SizedBox(
      width: 88,
      height: 54,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url == null || url.isEmpty)
              _placeholder()
            else
              Image.network(
                url,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _placeholder(),
              ),
            ColoredBox(color: Colors.black.withValues(alpha: 0.28)),
            Center(
              child: Icon(
                active ? Icons.volume_up_rounded : Icons.play_arrow_rounded,
                size: 20,
                color: active ? palette.progressColor : Colors.white,
              ),
            ),
            if (watched)
              Positioned(
                right: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 11,
                    color: Colors.white,
                  ),
                ),
              ),
            if (progress > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 3,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress,
                    child: ColoredBox(color: palette.progressColor),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          palette.drawerCoverPlaceholder,
          palette.drawerCoverPlaceholderDark,
        ],
      ),
    ),
    child: Center(
      child: Icon(
        Icons.movie_outlined,
        size: 20,
        color: palette.drawerCoverIcon,
      ),
    ),
  );
}

class _EpisodesSkeleton extends StatefulWidget {
  const _EpisodesSkeleton({required this.isGridView, required this.palette});

  final bool isGridView;
  final PlayerTheme palette;

  @override
  State<_EpisodesSkeleton> createState() => _EpisodesSkeletonState();
}

class _EpisodesSkeletonState extends State<_EpisodesSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    lowerBound: 0.45,
    upperBound: 0.9,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.palette.drawerChip;
    return FadeTransition(
      opacity: _controller,
      child: widget.isGridView
          ? GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 72,
                mainAxisExtent: 42,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: 24,
              itemBuilder: (_, _) => DecoratedBox(
                decoration: BoxDecoration(
                  color: block,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            )
          : ListView.separated(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 8,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, _) => Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: widget.palette.drawerChip.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 88,
                      height: 54,
                      decoration: BoxDecoration(
                        color: block,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FractionallySizedBox(
                            widthFactor: 0.45,
                            child: Container(
                              height: 12,
                              decoration: BoxDecoration(
                                color: block,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          FractionallySizedBox(
                            widthFactor: 0.25,
                            child: Container(
                              height: 10,
                              decoration: BoxDecoration(
                                color: block,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
