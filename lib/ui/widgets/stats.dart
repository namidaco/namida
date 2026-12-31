import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:history_manager/history_manager.dart';
import 'package:intl/intl.dart';

import 'package:namida/class/history_stats.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/tracks_info.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/three_arched_circle.dart';
import 'package:namida/ui/dialogs/tracks_info_dialog.dart';
import 'package:namida/ui/pages/subpages/your_year_page.dart';
import 'package:namida/ui/widgets/creative_animations.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/stats_charts.dart';
import 'package:namida/ui/widgets/stats_widgets.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/yt_utils.dart';

class StatsPage extends StatelessWidget with NamidaRouteWidget {
  final bool isYoutube;
  final bool isLibraryTab;
  const StatsPage({super.key, required this.isYoutube, this.isLibraryTab = false});

  @override
  RouteType get route => RouteType.PAGE_stats;

  @override
  Widget build(BuildContext context) {
    return BackgroundWrapper(
      child: SmoothCustomScrollView(
        controller: isLibraryTab ? LibraryTab.stats.scrollController : null,
        slivers: [
          const SliverToBoxAdapter(
            child: StatsSection(),
          ),
          // if (kEnableFancyAnimations) const SliverToBoxAdapter(child: ListensTrendSection()),
          StatsChartsSlivers(
            isYoutube: isYoutube,
          ),
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: Dimensions.inst.globalBottomPaddingTotalR,
            ),
          ),
        ],
      ),
    );
  }
}

class StatsSection extends StatelessWidget {
  final bool showViewAll;
  const StatsSection({super.key, this.showViewAll = false});

  @override
  Widget build(BuildContext context) {
    return StatsChartCard(
      title: lang.stats,
      subtitle: lang.statsSubtitle,
      icon: Broken.chart_21,
      onViewAll: showViewAll ? const StatsPage(isYoutube: false).navigate : showLibraryTracksInfoDialog,
      copyText: () {
        final map = Player.inst.totalListenedTimeInSec;
        final localSec = (map?[LibraryCategory.localTracks] ?? 0) + (map?[LibraryCategory.localVideos] ?? 0);
        return [
          '${lang.tracks}: ${Indexer.inst.tracksInfoList.value.length}',
          '${lang.albums}: ${Indexer.inst.mainMapAlbums.value.keys.length}',
          '${lang.artists}: ${Indexer.inst.mainMapArtists.value.length}',
          '${lang.genres}: ${Indexer.inst.mainMapGenres.value.length}',
          '${lang.totalTracksDuration}: ${Indexer.inst.tracksInfoList.value.totalDurationFormatted}',
          '${lang.totalListenTime}: ${localSec.secondsFormatted}',
          '${lang.totalListenTime} (${lang.youtube}): ${(map?[LibraryCategory.youtube] ?? 0).secondsFormatted}',
        ].join('\n');
      },
      child: SizedBox(
        width: context.width,
        child: Obx(
          (context) {
            final allTracks = Indexer.inst.tracksInfoList.valueR;
            final stylesR = Indexer.inst.mainMapStyles.valueR;
            final languagesLength = Indexer.inst.mainMapLanguages.valueR.length;
            int? stylesLength = stylesR.length;
            if (stylesLength <= 1) {
              final firstStyle = stylesR.keys.firstOrNull;
              if (firstStyle == null || firstStyle == UnknownTags.STYLE) {
                stylesLength = null;
              }
            }
            return Wrap(
              alignment: WrapAlignment.start,
              children: [
                StatsMiniTile(
                  icon: MediaType.track.toIcon(),
                  label: lang.tracks,
                  value: allTracks.length.formatDecimal(),
                ),
                StatsMiniTile(
                  icon: MediaType.album.toIcon(),
                  label: lang.albums,
                  value: Indexer.inst.mainMapAlbums.valueR.keys.length.formatDecimal(),
                ),
                StatsMiniTile(
                  icon: MediaType.artist.toIcon(),
                  label: lang.artists,
                  value: Indexer.inst.mainMapArtists.valueR.length.formatDecimal(),
                ),
                StatsMiniTile(
                  icon: MediaType.genre.toIcon(),
                  label: lang.genres,
                  value: Indexer.inst.mainMapGenres.valueR.length.formatDecimal(),
                ),
                if (stylesLength != null)
                  StatsMiniTile(
                    icon: MediaType.style.toIcon(),
                    label: lang.styles,
                    value: stylesLength.formatDecimal(),
                  ),
                if (languagesLength > 1)
                  StatsMiniTile(
                    icon: MediaType.language.toIcon(),
                    label: lang.languages,
                    value: languagesLength.formatDecimal(),
                  ),
                StatsMiniTile(
                  icon: Broken.music_library_2,
                  label: lang.totalTracksDuration,
                  value: allTracks.totalDurationFormatted,
                ),
                Obx(
                  (context) {
                    final map = Player.inst.totalListenedTimeInSec;
                    final trSec = map?[LibraryCategory.localTracks] ?? 0;
                    final vidSec = map?[LibraryCategory.localVideos] ?? 0;
                    final totalSec = trSec + vidSec;
                    return StatsMiniTile(
                      icon: Broken.timer_1,
                      label: lang.totalListenTime,
                      value: totalSec.secondsFormatted,
                      valueWidget: _ListenTimeOdometer(seconds: totalSec),
                    );
                  },
                ),
                Obx(
                  (context) {
                    final map = Player.inst.totalListenedTimeInSec;
                    final sec = map?[LibraryCategory.youtube] ?? 0;
                    return StatsMiniTile(
                      leading: const StackedIcon(
                        baseIcon: Broken.timer_1,
                        secondaryIcon: Broken.video_square,
                        secondaryIconSize: 10.0,
                        iconSize: 16.0,
                      ),
                      icon: Broken.timer_1,
                      label: '${lang.totalListenTime} (${lang.youtube})',
                      value: sec.secondsFormatted,
                      valueWidget: _ListenTimeOdometer(seconds: sec),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// by claude
class _ListenTimeOdometer extends StatelessWidget {
  final int seconds;

  const _ListenTimeOdometer({required this.seconds});

  @override
  Widget build(BuildContext context) {
    return CAMagnitudeOdometer(
      value: seconds.secondsFormatted,
      magnitude: seconds,
      // -- an hour of extra listening is a full length roll.
      magnitudeRange: 3600,
    );
  }
}

// by claude
// class ListensTrendSection extends StatefulWidget {
//   const ListensTrendSection({super.key});

//   @override
//   State<ListensTrendSection> createState() => _ListensTrendSectionState();
// }

// class _ListensTrendSectionState extends State<ListensTrendSection> {
//   static const _days = 30;

//   late final List<KineticDataPoint> _points;
//   int _peakListens = 0;

//   @override
//   void initState() {
//     super.initState();
//     _points = _buildPoints();
//   }

//   List<KineticDataPoint> _buildPoints() {
//     final historyMap = HistoryController.inst.historyMap.value;
//     final today = DateTime.now().toDaysSince1970();

//     final points = <KineticDataPoint>[];
//     int peakDay = -1;
//     for (int i = _days - 1; i >= 0; i--) {
//       final day = today - i;
//       final listens = historyMap[day]?.length ?? 0;
//       if (listens > _peakListens) {
//         _peakListens = listens;
//         peakDay = _days - 1 - i;
//       }
//       points.add(KineticDataPoint(x: (_days - 1 - i).toDouble(), y: listens.toDouble()));
//     }

//     // -- only the peak gets a label, anything more turns the line into a wall of text.
//     if (peakDay >= 0 && _peakListens > 0) {
//       points[peakDay] = KineticDataPoint(
//         x: points[peakDay].x,
//         y: points[peakDay].y,
//         label: lang.countTracks(count: _peakListens),
//       );
//     }
//     return points;
//   }

//   @override
//   Widget build(BuildContext context) {
//     if (_peakListens <= 0) return const SizedBox();
//     return SettingsCard(
//       title: lang.totalListens,
//       subtitle: lang.countDays(count: _days),
//       icon: Broken.chart_success,
//       child: Padding(
//         padding: const EdgeInsets.only(top: 4.0, bottom: 8.0),
//         child: CAKineticPathReveal(
//           points: _points,
//           height: 150.0,
//           minY: 0.0,
//         ),
//       ),
//     );
//   }
// }

// ======================================== charts ========================================

// all below by claude
class StatsChartsSlivers extends StatefulWidget {
  final bool isYoutube;
  const StatsChartsSlivers({super.key, required this.isYoutube});

  @override
  State<StatsChartsSlivers> createState() => _StatsChartsSliversState();
}

class _StatsChartsSliversState extends State<StatsChartsSlivers> {
  static const _periods = [
    MostPlayedTimeRange.week,
    MostPlayedTimeRange.month,
    MostPlayedTimeRange.month3,
    MostPlayedTimeRange.month6,
    MostPlayedTimeRange.year,
    MostPlayedTimeRange.allTime,
  ];

  static const _donutTypes = [
    MediaType.genre,
    MediaType.style,
    MediaType.language,
    MediaType.mood,
    MediaType.tag,
    MediaType.artist,
    MediaType.albumArtist,
    MediaType.composer,
    MediaType.album,
  ];

  MostPlayedTimeRange _mptr = MostPlayedTimeRange.allTime;
  DateRange? _custom;
  final _donutType = ValueNotifier(MediaType.genre);
  final _isListensLineCumulative = ValueNotifier(true);
  final _isBitrateShown = ValueNotifier(false);
  bool _isYoutube = false;
  late Future<void> _computing;
  final _shownCounts = <_ExpandableStatsList, int>{};
  bool _sharingAll = false;
  int _requestId = 0;

  final _local = ValueNotifier<HistoryStatsSnapshot<Track>?>(null);
  final _youtube = ValueNotifier<HistoryStatsSnapshot<String>?>(null);
  HistoryStatsSnapshot<Track>? _localPrev;
  HistoryStatsSnapshot<String>? _youtubePrev;
  List<ForgottenTrack> _forgottenTracks = const [];
  List<Track> _neverPlayedTracks = const [];

  bool get _hasYoutubeHistory => YoutubeHistoryController.inst.historyMap.value.isNotEmpty;
  bool get _loading => (_isYoutube ? _youtube.value : _local.value) == null;

  @override
  void initState() {
    super.initState();
    _isYoutube = widget.isYoutube;
    StatsController.inst.registerShareAll(_shareAll);
    _computing = _compute();
  }

  @override
  void dispose() {
    StatsController.inst.unregisterShareAll(_shareAll);
    StatsController.inst.clearCache();
    _local.dispose();
    _youtube.dispose();
    _donutType.dispose();
    _isListensLineCumulative.dispose();
    _isBitrateShown.dispose();
    super.dispose();
  }

  DateRange _resolveRange() {
    final now = DateTime.now();
    final custom = _custom;
    if (_mptr == MostPlayedTimeRange.custom && custom != null) return custom;
    if (_mptr == MostPlayedTimeRange.allTime) {
      final localOldest = HistoryController.inst.oldestTrack?.dateAddedMS;
      final ytOldest = YoutubeHistoryController.inst.oldestTrack?.dateAddedMS;
      int? oldest = localOldest;
      if (ytOldest != null && (oldest == null || ytOldest < oldest)) oldest = ytOldest;
      return DateRange(oldest: oldest == null ? now : DateTime.fromMillisecondsSinceEpoch(oldest), newest: now);
    }
    final oldest = HistoryController.inst.resolveOldDate(_mptr, now, true, null) ?? now;
    return DateRange(oldest: oldest, newest: now);
  }

  Future<void> _compute() async {
    final id = ++_requestId;
    bool isOutdated() => id != _requestId || !mounted;

    await Future.wait([
      HistoryController.inst.waitForHistoryAndMostPlayedLoad,
      YoutubeHistoryController.inst.waitForHistoryAndMostPlayedLoad,
    ]);
    if (isOutdated()) return;
    final range = _resolveRange();
    final isAllTime = _mptr == MostPlayedTimeRange.allTime;
    final prevRange = isAllTime ? null : StatsController.previousRange(range);

    Future<void> computeLocal() async {
      final local = await StatsController.inst.local(range);
      if (isOutdated()) return;
      final localPrev = prevRange == null ? null : await StatsController.inst.localPrevious(prevRange);
      if (isOutdated()) return;
      // -- about the whole history, other periods would show it out of place
      _forgottenTracks = isAllTime ? ForgottenTracksCollector.ofWholeHistory() : const [];
      final allTimeListens = HistoryController.inst.topTracksMapListens.value;
      _neverPlayedTracks = Indexer.inst.tracksInfoList.value.where((e) => allTimeListens[e] == null).toFixedList();
      _localPrev = localPrev;
      _local.value = local;
      if (!_isYoutube) setState(() {});
    }

    Future<void> computeYoutube() async {
      final youtube = await StatsController.inst.youtube(range);
      if (isOutdated()) return;
      final youtubePrev = prevRange == null ? null : await StatsController.inst.youtubePrevious(prevRange);
      if (isOutdated()) return;
      _youtubePrev = youtubePrev;
      _youtube.value = youtube;
      if (_isYoutube) setState(() {});
    }

    final isYoutubeFirst = _isYoutube;
    await (isYoutubeFirst ? computeYoutube() : computeLocal());
    if (isOutdated()) return;
    await (isYoutubeFirst ? computeLocal() : computeYoutube());
  }

  void _selectPeriod(MostPlayedTimeRange mptr, [DateRange? custom]) {
    setState(() {
      _mptr = mptr;
      _custom = custom;
      _shownCounts.clear();
      _local.value = null;
      _youtube.value = null;
    });
    _computing = _compute();
  }

  int _shownCountOf(_ExpandableStatsList list) => _shownCounts[list] ?? list.initialCount;

  List<T> _shownItemsOf<T>(_ExpandableStatsList list, List<T> all) {
    final shownCount = _shownCountOf(list);
    return all.length > shownCount ? all.sublist(0, shownCount) : all;
  }

  void _onShowMoreTap(_ExpandableStatsList list, int totalCount) {
    final shownCount = _shownCountOf(list);
    final newShownCount = shownCount >= totalCount ? list.initialCount : shownCount + list.step;
    setState(() => _shownCounts[list] = newShownCount);
  }

  void _openCustomCalendar() {
    showCalendarDialog(
      title: lang.choose,
      buttonText: lang.confirm,
      useHistoryDates: true,
      historyController: HistoryController.inst,
      onGenerate: (dates) {
        NamidaNavigator.inst.closeDialog();
        _selectPeriod(MostPlayedTimeRange.custom, DateRange(oldest: dates.first, newest: dates.last));
      },
    );
  }

  Future<void> _shareAll() async {
    await _computing;
    if (!mounted || _loading || _sharingAll) return;
    _sharingAll = true;
    final cards = _buildCards();
    final width = (context.findRenderObject() as RenderSliver).constraints.crossAxisExtent;
    final boundaries = <GlobalKey>[];
    final entry = OverlayEntry(
      builder: (context) => StatsExportOffstage(
        width: width,
        child: StatsExportScope(
          boundaries: boundaries,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const StatsSection(),
              for (final card in cards) Builder(builder: card),
            ],
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final paths = await StatsExport.capture(boundaries, (i) => 'namida_stats_${ts}_${i + 1}.png');
    entry.remove();
    entry.dispose();
    _sharingAll = false;
    await StatsExport.share(paths);
  }

  Widget _buildHeader(BuildContext context) {
    final years = _isYoutube ? YoutubeHistoryController.inst.getHistoryYears() : HistoryController.inst.getHistoryYears();
    final customText = _custom == null ? '' : '${_custom!.oldest.dateFormattedOriginalNoYears(_custom!.newest)} → ${_custom!.newest.dateFormattedOriginalNoYears(_custom!.oldest)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 8.0, 12.0, 4.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Row(
              children: [
                NIcon(
                  Broken.chart_2,
                  size: 22.0,
                  color: NColors.defaultIcon(),
                ),
                const SizedBox(width: 10.0),
                Expanded(
                  child: NamidaText(
                    lang.charts,
                    style: const NText(.large, size: .s18),
                  ),
                ),
                if (_hasYoutubeHistory) ...[
                  StatsPeriodChip(
                    text: '',
                    icon: Broken.music_circle,
                    isActive: !_isYoutube,
                    dense: true,
                    onTap: () => setState(() => _isYoutube = false),
                  ),
                  StatsPeriodChip(
                    text: '',
                    icon: Broken.video_square,
                    isActive: _isYoutube,
                    dense: true,
                    onTap: () => setState(() => _isYoutube = true),
                  ),
                  const SizedBox(width: 6.0),
                ],
                if (years.isNotEmpty)
                  NamidaInkWell(
                    borderRadius: 10.0,
                    bgColor: NColors.card,
                    padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                    onTap: () => YourYearPage(year: years.first, isYoutube: _isYoutube).navigate(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NIcon(
                          Broken.magic_star,
                          size: 16.0,
                          color: NColors.defaultIcon(),
                        ),
                        const SizedBox(width: 6.0),
                        NamidaText(
                          lang.yourYear(year: years.first.toString()),
                          style: const NText(.small, weight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8.0),
          Row(
            children: [
              StatsPeriodChip(
                text: customText,
                icon: Broken.calendar,
                isActive: _mptr == MostPlayedTimeRange.custom,
                onTap: _openCustomCalendar,
                dense: true,
              ),
              Expanded(
                child: SmoothSingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _periods
                        .map(
                          (p) => StatsPeriodChip(
                            text: p.toText(),
                            isActive: _mptr == p,
                            onTap: () => _selectPeriod(p),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _categoryCountText(MediaType type, int count) => switch (type) {
    MediaType.style => lang.countStyles(count: count),
    MediaType.language => lang.countLanguages(count: count),
    MediaType.mood => lang.countMoods(count: count),
    MediaType.tag => lang.countTags(count: count),
    MediaType.artist => lang.countArtists(count: count),
    MediaType.albumArtist => lang.countAlbumArtists(count: count),
    MediaType.composer => lang.countComposers(count: count),
    MediaType.album => lang.countAlbums(count: count),
    _ => lang.countGenres(count: count),
  };

  List<Widget Function(BuildContext)> _buildCards() {
    final local = _local.value;
    final HistoryStatsSnapshot? s = _isYoutube ? _youtube.value : local;
    if (s == null || s.isEmpty) return [(context) => const StatsEmptyHint()];

    final isYoutube = _isYoutube;
    final itemsLabel = isYoutube ? lang.videos : lang.tracks;
    final artistsLabel = isYoutube ? lang.channels : lang.artists;

    // -- videos have no popup of their own, their charts only show the numbers
    final tracksSnapshot = isYoutube ? null : local;

    void Function(int index)? tracksOpener(List<Track> Function(HistoryStatsSnapshot<Track> snapshot, int index) collect, String label, String Function(int index) toText) {
      if (tracksSnapshot == null) return null;
      return (index) {
        final tracks = collect(tracksSnapshot, index);
        if (tracks.isNotEmpty) showTracksOfValueDialog(toText(index), label, tracks);
      };
    }

    VoidCallback? categoryListOpener(MediaType type) {
      if (tracksSnapshot == null) return null;
      final resolver = tracksSnapshot.resolver;
      return () => _showGroupsDialog(
        title: type.toText(),
        icon: type.toIcon(),
        groups: tracksSnapshot.groupItems((track) => resolver.categoryKeys(track, type).where((key) => resolver.categoryName(key).isNotEmpty)),
        toText: resolver.categoryName,
      );
    }

    final cards = <Widget Function(BuildContext)>[];

    // -- summary tiles, deltas against the previous equal-length period
    final HistoryStatsSnapshot? prev = isYoutube ? _youtubePrev : _localPrev;
    final hasPrev = prev != null && !prev.isEmpty;
    cards.add(
      (context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              children: [
                StatsMiniTile(
                  icon: Broken.music_playlist,
                  label: lang.totalListens,
                  value: s.totalListens.formatDecimal(),
                  trailing: hasPrev
                      ? StatsDelta(
                          now: s.totalListens,
                          previous: prev.totalListens,
                        )
                      : null,
                ),
                StatsMiniTile(
                  icon: Broken.timer_1,
                  label: lang.totalListenTime,
                  value: StatsFormat.listenTime(s),
                  trailing: hasPrev
                      ? StatsDelta(
                          now: s.listenSeconds,
                          previous: prev.listenSeconds,
                        )
                      : null,
                ),
                StatsMiniTile(
                  icon: isYoutube ? Broken.video_square : Broken.music_circle,
                  label: itemsLabel,
                  value: s.uniqueItems.formatDecimal(),
                  trailing: hasPrev
                      ? StatsDelta(
                          now: s.uniqueItems,
                          previous: prev.uniqueItems,
                        )
                      : null,
                ),
                StatsMiniTile(
                  icon: isYoutube ? Broken.profile_2user : Broken.microphone,
                  label: artistsLabel,
                  value: s.uniqueArtists.formatDecimal(),
                  trailing: hasPrev
                      ? StatsDelta(
                          now: s.uniqueArtists,
                          previous: prev.uniqueArtists,
                        )
                      : null,
                ),
                StatsMiniTile(
                  icon: Broken.calendar_1,
                  label: lang.days,
                  value: '${s.daysWithListens.formatDecimal()} / ${s.totalDays.formatDecimal()}',
                  trailing: hasPrev
                      ? StatsDelta(
                          now: s.daysWithListens,
                          previous: prev.daysWithListens,
                        )
                      : null,
                ),
                StatsMiniTile(
                  icon: Broken.flash,
                  label: lang.streak,
                  value: lang.countDays(count: s.currentStreak),
                ),
              ],
            ),
            if (hasPrev)
              Padding(
                padding: const EdgeInsets.only(left: 4.0, top: 2.0),
                child: NamidaText(
                  '${lang.previous}: ${StatsFormat.rangeText(prev)}',
                  style: const NText(.small, size: .s10p5),
                ),
              ),
          ],
        ),
      ),
    );

    // -- listens per month, tap sets the period to that month
    if (s.totalDays > 31) {
      cards.add(
        (context) {
          final monthFmt = DateFormat.MMM();
          final data = List.generate(12, (m) => ChartData(monthFmt.format(DateTime(2024, m + 1)), s.months[m]), growable: false);
          final lastDate = HistoryManager.daysSince1970ToDate(s.lastDay);
          return StatsChartCard(
            title: lang.months,
            subtitle: s.totalDays > 366 ? lang.allTime : lastDate.year.toString(),
            icon: Broken.calendar,
            copyText: () => data.map((e) => '${e.label} • ${e.value}').join('\n'),
            child: VerticalBarsChart(
              data: data,
              height: 110.0,
              onTap: (m) {
                var year = lastDate.year;
                if (m + 1 > lastDate.month) year--;
                final start = DateTime(year, m + 1);
                final end = DateTime(year, m + 2).subtract(const Duration(milliseconds: 1));
                if (start.toDaysSince1970() < s.firstDay) return;
                _selectPeriod(MostPlayedTimeRange.custom, DateRange(oldest: start, newest: end));
              },
            ),
          );
        },
      );
    }

    void openHistoryAtDay(int day) {
      final ms = HistoryManager.daysSince1970ToMilliseconds(day) + (Duration.millisecondsPerDay ~/ 2);
      if (isYoutube) {
        YTUtils.onYoutubeHistoryPlaylistTap(initialListen: ms);
      } else {
        NamidaOnTaps.inst.onHistoryPlaylistTap(initialListen: ms);
      }
    }

    // -- listens line, local vs youtube
    late final peakMonth = HistoryStatsSnapshot.peakMonthOf(s.listensPerDay, s.firstDay);
    cards.add(
      (context) => ListenableBuilder(
        listenable: Listenable.merge([_isListensLineCumulative, _local, _youtube]),
        builder: (context, _) {
          final isCumulative = _isListensLineCumulative.value;
          final local = _local.value;
          final yt = _youtube.value;
          final series = <ChartSeries>[];
          int firstDay = s.firstDay;
          if (local != null && !local.isEmpty && local.firstDay < firstDay) firstDay = local.firstDay;
          if (yt != null && !yt.isEmpty && yt.firstDay < firstDay) firstDay = yt.firstDay;
          if (local != null && !local.isEmpty) series.add(ChartSeries(label: lang.local, perDay: _aligned(local, firstDay, s.lastDay)));
          if (yt != null && !yt.isEmpty) series.add(ChartSeries(label: lang.youtube, perDay: _aligned(yt, firstDay, s.lastDay)));
          return StatsChartCard(
            title: isCumulative ? lang.totalListens : '${lang.totalListens} • ${lang.daily}',
            subtitle: StatsFormat.rangeText(s),
            icon: isCumulative ? Broken.trend_up : Broken.activity,
            copyText: () => series.map((e) => '${e.label}: ${_sum(e.perDay).formatDecimal()}').join('\n'),
            trailing: NamidaIconButton(
              icon: isCumulative ? Broken.activity : Broken.trend_up,
              iconSize: 18.0,
              horizontalPadding: 8.0,
              verticalPadding: 4.0,
              onPressed: () => _isListensLineCumulative.value = !isCumulative,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (peakMonth != null)
                  StatsMiniTile(
                    icon: Broken.crown_1,
                    label: lang.peakMonth,
                    value: '${DateFormat.yMMM().format(peakMonth.month)} • ${peakMonth.listens.formatDecimal()}',
                    onTap: () => openHistoryAtDay(peakMonth.firstListenDay),
                  ),
                ListensLineChart(
                  series: series,
                  firstDay: firstDay,
                  isCumulative: isCumulative,
                ),
              ],
            ),
          );
        },
      ),
    );

    // -- heatmap
    cards.add(
      (context) {
        final streak = s.longestStreak;
        return StatsChartCard(
          title: lang.days,
          subtitle: streak == null
              ? null
              : '${lang.longestStreak}: ${lang.countDays(count: streak.days)} • ${lang.busiestDay}: ${StatsFormat.day(s.peakDay)} (${s.peakDayListens.formatDecimal()})',
          icon: Broken.calendar_1,
          copyText: () => '${lang.longestStreak}: ${lang.countDays(count: streak?.days ?? 0)}\n${lang.busiestDay}: ${StatsFormat.day(s.peakDay)} • ${s.peakDayListens}',
          child: ListensHeatmapChart(
            values: s.listensPerDay,
            firstDay: s.firstDay,
            onDayLongPress: (day, listens) {
              if (listens > 0) openHistoryAtDay(day);
            },
          ),
        );
      },
    );

    // -- clock + weekdays
    cards.add(
      (context) {
        final weekdayFmt = DateFormat.E();
        final sunday = DateTime(2024, 1, 7);
        final weekdays = List.generate(7, (i) => ChartData(weekdayFmt.format(sunday.add(Duration(days: i))), s.weekdays[i]), growable: false);
        return StatsChartCard(
          title: lang.listeningClock,
          icon: Broken.clock,
          copyText: () {
            final buf = StringBuffer();
            for (int h = 0; h < 24; h++) {
              buf.writeln('${h.toString().padLeft(2, '0')}:00 • ${s.hours[h]}');
            }
            for (final w in weekdays) {
              buf.writeln('${w.label} • ${w.value}');
            }
            return buf.toString();
          },
          child: LayoutWidthProvider(
            builder: (context, maxWidth) {
              final wide = maxWidth > 420;
              final clock = ListeningClockChart(
                hours: s.hours,
                size: wide ? 200.0 : (maxWidth * 0.62).clamp(160.0, 220.0),
                onTap: tracksOpener(
                  (snapshot, hour) => snapshot.collectItemsListenedAt(HistoryController.inst.topTracksMapListens.value, hour: hour),
                  lang.listeningClock,
                  (hour) => '${statsMinuteOfDay(hour * 60)} - ${statsMinuteOfDay(hour * 60 + 59)}',
                ),
              );
              final bars = VerticalBarsChart(
                data: weekdays,
                height: 90.0,
                onTap: tracksOpener(
                  (snapshot, weekday) => snapshot.collectItemsListenedAt(HistoryController.inst.topTracksMapListens.value, weekday: weekday),
                  lang.listeningClock,
                  (weekday) => DateFormat.EEEE().format(sunday.add(Duration(days: weekday))),
                ),
              );
              final grid = GridHeatmapChart(
                values: s.weekHours,
                rows: 7,
                cols: 24,
                rowLabels: weekdays.map((e) => e.label).toFixedList(),
                colLabels: List.generate(24, (h) => h.toString().padLeft(2, '0'), growable: false),
                colLabelStep: 3,
                tipBuilder: (row, col, value) => '${weekdays[row].label} ${col.toString().padLeft(2, '0')}:00\n${lang.countTracks(count: value)}',
              );
              final top = wide
                  ? Row(
                      children: [
                        clock,
                        const SizedBox(width: 12.0),
                        Expanded(child: bars),
                      ],
                    )
                  : Column(
                      children: [
                        clock,
                        const SizedBox(height: 8.0),
                        bars,
                      ],
                    );
              return Column(
                children: [
                  top,
                  const SizedBox(height: 14.0),
                  grid,
                ],
              );
            },
          ),
        );
      },
    );

    // -- habits: simple numbers combined
    cards.add(
      (context) {
        final repeatPct = s.totalListens <= 1 ? 0 : (s.repeatListens * 100 / (s.totalListens - 1)).round();
        final libraryCount = isYoutube ? 0 : Indexer.inst.tracksInfoList.value.length;
        final neverPlayedTracks = _neverPlayedTracks;
        final reachPct = libraryCount == 0 ? 0 : (s.uniqueItems * 100 / libraryCount).round();
        final streak = s.longestItemStreak;
        final rangeMS = (HistoryManager.daysSince1970ToMilliseconds(s.firstDay), HistoryManager.daysSince1970ToMilliseconds(s.lastDay + 1) - 1);
        return StatsChartCard(
          title: lang.habits,
          icon: Broken.activity,
          copyText: () => [
            '${lang.repeatRate}: $repeatPct%',
            '${lang.totalListens} = 1: ${s.oneTimeItems} $itemsLabel',
            '${lang.totalListens} ≥ ${HistoryStatsSnapshot.heavyRotationCount}: ${s.heavyRotationItems} $itemsLabel',
            if (libraryCount > 0) '${lang.libraryReach}: $reachPct%',
            if (libraryCount > 0) '${lang.never}: ${neverPlayedTracks.length}',
            '${lang.firstListen}: ${statsMinuteOfDay(s.avgFirstMinute)}',
            '${lang.lastListen}: ${statsMinuteOfDay(s.avgLastMinute)}',
          ].join('\n'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                children: [
                  StatsMiniTile(
                    icon: Broken.repeat,
                    label: lang.repeatRate,
                    value: '$repeatPct%',
                  ),
                  StatsMiniTile(
                    icon: Broken.music_square,
                    label: '${lang.totalListens} = 1',
                    value: '${s.oneTimeItems.formatDecimal()} $itemsLabel',
                  ),
                  StatsMiniTile(
                    icon: Broken.flash,
                    label: '${lang.totalListens} ≥ ${HistoryStatsSnapshot.heavyRotationCount}',
                    value: '${s.heavyRotationItems.formatDecimal()} $itemsLabel',
                  ),
                  if (libraryCount > 0)
                    StatsMiniTile(
                      icon: Broken.music_library_2,
                      label: lang.libraryReach,
                      value: '$reachPct%',
                    ),
                  if (libraryCount > 0)
                    StatsMiniTile(
                      icon: Broken.eye,
                      label: '${lang.never} • ${lang.tracks}',
                      value: neverPlayedTracks.length.formatDecimal(),
                      onTap: neverPlayedTracks.isEmpty ? null : () => showTracksOfValueDialog(lang.neverPlayed, lang.habits, neverPlayedTracks),
                    ),
                  if (s.avgFirstMinute >= 0)
                    StatsMiniTile(
                      icon: Broken.sun_1,
                      label: lang.firstListen,
                      value: statsMinuteOfDay(s.avgFirstMinute),
                    ),
                  if (s.avgLastMinute >= 0)
                    StatsMiniTile(
                      icon: Broken.moon,
                      label: lang.lastListen,
                      value: statsMinuteOfDay(s.avgLastMinute),
                    ),
                ],
              ),
              if (streak != null) ...[
                const SizedBox(height: 6.0),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6.0, 0.0, 6.0, 6.0),
                  child: NamidaText(
                    '${lang.streak} • ${lang.countDays(count: streak.days)} • ${StatsFormat.day(streak.endDay - streak.days + 1)} → ${StatsFormat.day(streak.endDay)}',
                    style: const NText(.small, weight: FontWeight.w600),
                  ),
                ),
                _buildSingleItem(context, s, streak.item, s.topItems.firstWhereEff((e) => e.key == streak.item)?.count ?? streak.days, listensRangeMS: rangeMS),
              ],
            ],
          ),
        );
      },
    );

    // -- obsession & longest session
    if (s.obsessions.isNotEmpty || s.longestSession != null) {
      cards.add(
        (context) {
          final obsessions = s.obsessions;
          final shownObsessions = _shownItemsOf(_ExpandableStatsList.obsessions, obsessions);
          final session = s.longestSession;
          return StatsChartCard(
            title: lang.obsession,
            subtitle: obsessions.isEmpty ? null : '${lang.mostPlayed} • ${lang.day}',
            icon: Broken.repeat,
            copyText: () => [
              ...obsessions.map((o) => '${o.count}× • ${StatsFormat.day(o.day)}'),
              if (session != null)
                '${lang.longestSession}: ${StatsFormat.durationMS(session.durationMS)} • ${lang.countTracks(count: session.listens)} • ${session.startMS.dateFormattedOriginal}',
            ].join('\n'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (obsessions.isNotEmpty)
                  _buildItemsList(
                    context,
                    s,
                    shownObsessions.map((o) => StatsRankEntry(o.item, o.count)).toList(),
                    trailingTexts: shownObsessions.map((o) => StatsFormat.day(o.day)).toList(),
                    listensRangeMS: shownObsessions.map((o) => (HistoryManager.daysSince1970ToMilliseconds(o.day), HistoryManager.daysSince1970ToMilliseconds(o.day + 1) - 1)).toList(),
                  ),
                if (obsessions.length > _ExpandableStatsList.obsessions.initialCount)
                  _ShowMoreButton(
                    isFullyShown: shownObsessions.length >= obsessions.length,
                    onTap: () => _onShowMoreTap(_ExpandableStatsList.obsessions, obsessions.length),
                  ),
                if (session != null) ...[
                  const SizedBox(height: 10.0),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6.0, 0.0, 6.0, 6.0),
                    child: NamidaText(
                      '${lang.longestSession} • ${session.startMS.dateFormattedOriginal}',
                      style: const NText(.small, weight: FontWeight.w600),
                    ),
                  ),
                  Wrap(
                    children: [
                      StatsMiniTile(
                        icon: Broken.timer_1,
                        label: '${session.startMS.clockFormatted} → ${session.endMS.clockFormatted}',
                        value: StatsFormat.durationMS(session.durationMS),
                      ),
                      StatsMiniTile(
                        icon: Broken.music_playlist,
                        label: lang.totalListens,
                        value: session.listens.formatDecimal(),
                        onTap: () {
                          if (isYoutube) {
                            YTUtils.onYoutubeHistoryPlaylistTap(initialListen: session.endMS);
                          } else {
                            NamidaOnTaps.inst.onHistoryPlaylistTap(initialListen: session.endMS);
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    // -- discoveries
    cards.add(
      (context) {
        final oldest = s.oldestFavorite;
        final newArtists = s.newArtists;
        final newItems = s.newItemsTop;
        final shownNewItems = _shownItemsOf(_ExpandableStatsList.discoveries, newItems);
        final captionStyle = NText.small.of(context).copyWith(fontWeight: FontWeight.w600);
        final rangeMS = (HistoryManager.daysSince1970ToMilliseconds(s.firstDay), HistoryManager.daysSince1970ToMilliseconds(s.lastDay + 1) - 1);
        final playlistRangeText = StatsFormat.rangeTextWithYears(s);
        return StatsChartCard(
          title: lang.discoveries,
          subtitle: '${lang.firstListen} • ${StatsFormat.rangeText(s)}',
          icon: Broken.discover,
          trailing: newItems.isEmpty
              ? null
              : StatsPlaylistMenu(
                  playlistName: '${lang.discoveries} • $playlistRangeText',
                  snapshot: s,
                  list: StatsPlaylistList.discoveries,
                ),
          copyText: () => [
            '${lang.tracks}: ${s.newItems}',
            if (newArtists != null) '${lang.artists}: $newArtists',
            ...s.newArtistsTop.map((e) => '${e.key.name} • ${e.count}'),
          ].join('\n'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                children: [
                  StatsMiniTile(
                    icon: isYoutube ? Broken.video_square : Broken.music_circle,
                    label: itemsLabel,
                    value: s.newItems.formatDecimal(),
                  ),
                  if (newArtists != null)
                    StatsMiniTile(
                      icon: isYoutube ? Broken.profile_2user : Broken.microphone,
                      label: artistsLabel,
                      value: newArtists.formatDecimal(),
                    ),
                ],
              ),
              if (newItems.isNotEmpty) ...[
                const SizedBox(height: 4.0),
                _buildItemsList(
                  context,
                  s,
                  shownNewItems.map((e) => StatsRankEntry(e.item, e.count)).toList(),
                  trailingTexts: shownNewItems.map((e) => e.firstListenMS.dateFormattedOriginal).toList(),
                  listensRangeMS: rangeMS,
                ),
                if (newItems.length > _ExpandableStatsList.discoveries.initialCount)
                  _ShowMoreButton(
                    isFullyShown: shownNewItems.length >= newItems.length,
                    onTap: () => _onShowMoreTap(_ExpandableStatsList.discoveries, newItems.length),
                  ),
              ],
              if (s.newArtistsTop.isNotEmpty) ...[
                const SizedBox(height: 8.0),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6.0, 0.0, 6.0, 6.0),
                  child: Text(
                    '${lang.top} $artistsLabel • ${lang.firstListen}',
                    style: captionStyle,
                  ),
                ),
                Wrap(
                  children: s.newArtistsTop
                      .map(
                        (e) => StatsMiniTile(
                          icon: isYoutube ? Broken.profile_2user : Broken.microphone,
                          label: e.count.formatDecimal(),
                          value: e.key.name,
                          onTap: isYoutube ? null : () => NamidaOnTaps.inst.onArtistTap(e.key, MediaType.artist),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (oldest != null) ...[
                const SizedBox(height: 8.0),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6.0, 0.0, 6.0, 6.0),
                  child: Text(
                    '${lang.oldestFavorite} • ${oldest.firstListenMS.dateFormattedOriginal}',
                    style: captionStyle,
                  ),
                ),
                _buildSingleItem(context, s, oldest.item, oldest.count, listensRangeMS: rangeMS),
              ],
            ],
          ),
        );
      },
    );

    // -- top items
    cards.add(
      (context) {
        final playlistRangeText = StatsFormat.rangeTextWithYears(s);
        final playlistMenu = StatsPlaylistMenu(
          playlistName: '${lang.top} $itemsLabel • $playlistRangeText',
          snapshot: s,
          list: StatsPlaylistList.topItems,
        );
        if (isYoutube) {
          final items = (s as HistoryStatsSnapshot<String>).topItems;
          return StatsChartCard(
            title: '${lang.top} $itemsLabel',
            icon: Broken.video_square,
            trailing: playlistMenu,
            copyText: () => items.map((e) => '${e.key} • ${e.count}').join('\n'),
            child: StatsTopVideosRow(items: items),
          );
        }
        final items = (s as HistoryStatsSnapshot<Track>).topItems;
        final shown = _shownItemsOf(_ExpandableStatsList.topItems, items);
        final queue = shown.map((e) => e.key).toList();
        return StatsChartCard(
          title: '${lang.top} $itemsLabel',
          icon: Broken.music_circle,
          trailing: playlistMenu,
          copyText: () => items.map((e) => '${e.key.toTrackExt().originalArtist} - ${e.key.toTrackExt().title} • ${e.count}').join('\n'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...List.generate(
                shown.length,
                (i) => StatsTopTrackTile(
                  track: shown[i].key,
                  index: i,
                  count: shown[i].count,
                  queue: queue,
                  listensRangeMS: (HistoryManager.daysSince1970ToMilliseconds(s.firstDay), HistoryManager.daysSince1970ToMilliseconds(s.lastDay + 1) - 1),
                  rankChange: hasPrev
                      ? RankChange.between(
                          rank: s.rankOfItem(shown[i].key),
                          previousRank: prev.rankOfItem(shown[i].key),
                        )
                      : null,
                ),
                growable: false,
              ),
              if (items.length > _ExpandableStatsList.topItems.initialCount)
                _ShowMoreButton(
                  isFullyShown: shown.length >= items.length,
                  onTap: () => _onShowMoreTap(_ExpandableStatsList.topItems, items.length),
                ),
            ],
          ),
        );
      },
    );

    // -- most played: artist / album / genre (or channel)
    {
      final topArtist = s.topArtists.firstOrNull;
      final topArtistName = topArtist == null ? null : StatsRankEntry(topArtist.key.name, topArtist.count);
      final rows = <(IconData, String, StatsRankEntry<String>?)>[
        (isYoutube ? Broken.profile_2user : Broken.microphone, isYoutube ? lang.channel : lang.artist, topArtistName),
        if (!isYoutube) (MediaType.album.toIcon(), lang.album, s.topAlbums.firstOrNull),
        if (!isYoutube) (MediaType.genre.toIcon(), lang.genre, s.topGenres.firstOrNull),
      ].where((e) => e.$3 != null).toList();
      if (rows.isNotEmpty) {
        cards.add(
          (context) {
            return StatsChartCard(
              title: lang.mostPlayed,
              icon: Broken.cup,
              copyText: () => rows.map((r) => '${r.$2}: ${r.$3!.key} • ${r.$3!.count}').join('\n'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: rows
                    .map(
                      (r) => NamidaInkWell(
                        borderRadius: 10.0,
                        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
                        onTap: isYoutube
                            ? null
                            : () {
                                if (r.$2 == lang.artist) NamidaOnTaps.inst.onArtistTap(topArtist!.key, MediaType.artist);
                                if (r.$2 == lang.genre) NamidaOnTaps.inst.onGenreTap(r.$3!.key);
                              },
                        child: Row(
                          children: [
                            NIcon(
                              r.$1,
                              size: 18.0,
                              color: NColors.defaultIcon(),
                            ),
                            const SizedBox(width: 10.0),
                            SizedBox(
                              width: 64.0,
                              child: NamidaText(
                                r.$2,
                                style: const NText(.small, size: .s11p5),
                              ),
                            ),
                            Expanded(
                              child: NamidaText(
                                r.$3!.key,
                                style: const NText(.medium, size: .s13p5, weight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8.0),
                            NamidaText(
                              r.$3!.count.formatDecimal(),
                              style: const NText(.medium, size: .s13, weight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            );
          },
        );
      }
    }

    // -- top artists bars
    if (s.topArtists.isNotEmpty) {
      cards.add(
        (context) {
          final all = s.topArtists;
          final shown = _shownItemsOf(_ExpandableStatsList.topArtists, all);
          final data = shown.map(
            (e) {
              final rankChange = hasPrev ? RankChange.between(rank: s.rankOfArtist(e.key), previousRank: prev.rankOfArtist(e.key)) : null;
              return ChartData(e.key.name, e.count, rankChange: rankChange);
            },
          ).toFixedList();
          return StatsChartCard(
            title: '${lang.top} $artistsLabel',
            icon: isYoutube ? Broken.profile_2user : Broken.microphone,
            onViewAll: categoryListOpener(MediaType.artist),
            copyText: () => all.map((e) => '${e.key.name} • ${e.count}').join('\n'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RankBarsChart(
                  data: data,
                  onTap: isYoutube ? null : (i) => NamidaOnTaps.inst.onArtistTap(shown[i].key, MediaType.artist),
                ),
                if (all.length > _ExpandableStatsList.topArtists.initialCount)
                  _ShowMoreButton(
                    isFullyShown: shown.length >= all.length,
                    onTap: () => _onShowMoreTap(_ExpandableStatsList.topArtists, all.length),
                  ),
              ],
            ),
          );
        },
      );
    }

    // -- forgotten (local)
    if (!isYoutube && _forgottenTracks.isNotEmpty) {
      cards.add((context) => ForgottenTracksCard(forgottenTracks: _forgottenTracks));
    }

    // -- rediscoveries
    if (s.rediscoveries.isNotEmpty) {
      cards.add(
        (context) {
          final rangeMS = (HistoryManager.daysSince1970ToMilliseconds(s.firstDay), HistoryManager.daysSince1970ToMilliseconds(s.lastDay + 1) - 1);
          return StatsChartCard(
            title: lang.rediscoveries,
            subtitle: '${lang.lastListen} > ${lang.countDays(count: HistoryStatsSnapshot.rediscoveryGapDays)}',
            icon: Broken.refresh,
            copyText: () => s.rediscoveries.map((e) => '${e.item} • ${e.count} • ${lang.countDays(count: e.gapDays)}').join('\n'),
            child: _buildItemsList(
              context,
              s,
              s.rediscoveries.map((e) => StatsRankEntry(e.item, e.count)).toList(),
              trailingTexts: s.rediscoveries.map((e) => lang.countDays(count: e.gapDays)).toList(),
              listensRangeMS: rangeMS,
            ),
          );
        },
      );
    }

    // -- completed albums (local)
    if (s.completedAlbums.isNotEmpty) {
      cards.add(
        (context) {
          final shown = _shownItemsOf(_ExpandableStatsList.completedAlbums, s.completedAlbums);
          return StatsChartCard(
            title: lang.completedAlbums,
            subtitle: lang.countAlbums(count: s.completedAlbums.length),
            icon: Broken.music_dashboard,
            copyText: () => s.completedAlbums.map((e) => '${e.name} • ${lang.countTracks(count: e.tracks)} • ${e.listens}').join('\n'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...shown.map(
                  (e) => NamidaInkWell(
                    borderRadius: 10.0,
                    padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
                    onTap: () => NamidaOnTaps.inst.onAlbumTap(e.key as AlbumIdentifierWrapper),
                    child: Row(
                      children: [
                        NIcon(
                          Broken.music_dashboard,
                          size: 18.0,
                          color: NColors.defaultIcon(),
                        ),
                        const SizedBox(width: 10.0),
                        Expanded(
                          child: NamidaText(
                            e.name,
                            style: const NText(.medium, size: .s13p5, weight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8.0),
                        NamidaText(
                          lang.countTracks(count: e.tracks),
                          style: const NText(.small, size: .s11),
                        ),
                        const SizedBox(width: 8.0),
                        NamidaText(
                          e.listens.formatDecimal(),
                          style: const NText(.medium, size: .s13, weight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                if (s.completedAlbums.length > _ExpandableStatsList.completedAlbums.initialCount)
                  _ShowMoreButton(
                    isFullyShown: shown.length >= s.completedAlbums.length,
                    onTap: () => _onShowMoreTap(_ExpandableStatsList.completedAlbums, s.completedAlbums.length),
                  ),
              ],
            ),
          );
        },
      );
    }

    // -- categories donut (local), sources donut when imported
    if (!isYoutube) {
      cards.add(
        (context) => ValueListenableBuilder(
          valueListenable: _donutType,
          builder: (context, type, _) {
            final rank = s.rankCategory(type);
            final all = rank.top;
            final top = all.length > 8 ? all.sublist(0, 8) : all;
            int other = rank.otherListens;
            for (int i = top.length; i < all.length; i++) {
              other += all[i].count;
            }
            final data = top.map((e) => ChartData(e.key, e.count)).toFixedList();
            final categoryIcon = type.toIcon();
            final categoryTextCount = _categoryCountText(type, rank.unique);
            final categoryText = type.toText();
            return StatsChartCard(
              title: lang.totalListens,
              subtitle: categoryTextCount,
              icon: categoryIcon,
              trailing: NamidaPopupWrapper(
                childrenDefault: () => _donutTypes.map(
                  (t) => NamidaPopupItem(
                    icon: t.toIcon(),
                    title: t.toText(),
                    selected: t == type,
                    onTap: () => _donutType.value = t,
                  ),
                ),
                child: _CardSwitcherLabel(text: categoryText),
              ),
              onViewAll: data.isEmpty ? null : categoryListOpener(type),
              copyText: () => all.map((e) => '${e.key} • ${e.count}').join('\n'),
              child: data.isEmpty
                  ? NamidaText(
                      lang.none,
                      style: NText.small,
                    )
                  : DonutChart(
                      data: data,
                      otherValue: other,
                      centerLabel: lang.totalListens,
                      onLabelTap: tracksOpener(
                        (snapshot, i) =>
                            i < top.length ? snapshot.collectItemsOfCategory(type, top[i].key) : snapshot.collectItemsOutsideCategories(type, top.map((e) => e.key).toSet()),
                        categoryText,
                        (i) => i < top.length ? top[i].key : lang.others,
                      ),
                    ),
            );
          },
        ),
      );
    }

    // -- audio quality (local)
    if (tracksSnapshot != null && (s.losslessListens + s.lossyListens > 0 || s.bitrateBuckets.any((e) => e > 0))) {
      late final formats = tracksSnapshot.groupItems((track) => [?track.toTrackExtOrNull()?.formatText]);
      late final qualities = tracksSnapshot.groupItems((track) => [?TracksAudioQuality.ofTrack(track)]);
      cards.add(
        (context) => _AudioCard(
          snapshot: tracksSnapshot,
          formats: formats,
          qualities: qualities,
          isBitrateShown: _isBitrateShown,
        ),
      );
    }

    if (s.sources.length > 1) {
      cards.add(
        (context) {
          final entries = s.sources.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          final data = entries.map((e) => ChartData(e.key.toText(), e.value)).toFixedList();
          return StatsChartCard(
            title: lang.source,
            icon: Broken.import_1,
            copyText: () => data.map((e) => '${e.label} • ${e.value}').join('\n'),
            child: DonutChart(
              data: data,
              centerLabel: lang.totalListens,
              onLabelTap: tracksOpener(
                (snapshot, i) => snapshot.collectItemsOfSource(HistoryController.inst, entries[i].key),
                lang.source,
                (i) => data[i].label,
              ),
            ),
          );
        },
      );
    }

    // -- gauge: total listen time vs library duration
    if (!isYoutube) {
      cards.add(
        (context) {
          final map = Player.inst.totalListenedTimeInSec;
          final listenSec = (map?[LibraryCategory.localTracks] ?? 0) + (map?[LibraryCategory.localVideos] ?? 0);
          int librarySec = 0;
          for (final tr in Indexer.inst.tracksInfoList.value) {
            librarySec += tr.durationMS;
          }
          librarySec ~/= 1000;
          final fraction = librarySec == 0 ? 0.0 : listenSec / librarySec;
          return StatsChartCard(
            title: lang.totalListenTime,
            subtitle: '${lang.totalTracksDuration}: ${librarySec.secondsFormatted}',
            icon: Broken.timer_1,
            copyText: () => '${lang.totalListenTime}: ${listenSec.secondsFormatted}\n${lang.totalTracksDuration}: ${librarySec.secondsFormatted}',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Center(
                child: GaugeChart(
                  fraction: fraction,
                  valueText: listenSec.secondsFormatted,
                  subText: '${(fraction * 100).toStringAsFixed(fraction >= 10 ? 0 : 1)}%',
                  size: 160.0,
                ),
              ),
            ),
          );
        },
      );
    }

    // -- release decades (local)
    if (s.decades.isNotEmpty) {
      cards.add(
        (context) {
          final data = s.decades.map((e) => ChartData('${e.key}s', e.count)).toFixedList();
          return StatsChartCard(
            title: lang.year,
            icon: Broken.cake,
            copyText: () => data.map((e) => '${e.label} • ${e.value}').join('\n'),
            child: VerticalBarsChart(
              data: data,
              height: 110.0,
              onTap: tracksOpener(
                (snapshot, i) => snapshot.collectItems((track) => snapshot.resolver.releaseYear(track) ~/ 10 * 10 == s.decades[i].key),
                lang.year,
                (i) => data[i].label,
              ),
            ),
          );
        },
      );
    }

    return cards;
  }

  Widget _buildSingleItem(BuildContext context, HistoryStatsSnapshot s, Object item, int count, {(int, int)? listensRangeMS}) {
    if (item is Track) {
      return StatsTopTrackTile(
        track: item,
        index: 0,
        count: count,
        queue: [item],
        showIndex: false,
        listensRangeMS: listensRangeMS,
      );
    }
    if (item is String) {
      return StatsTopVideosRow(items: [StatsRankEntry(item, count)]);
    }
    return const SizedBox();
  }

  Widget _buildItemsList(
    BuildContext context,
    HistoryStatsSnapshot s,
    List<StatsRankEntry> items, {
    List<String>? trailingTexts,
    Object? listensRangeMS,
  }) {
    if (items.isEmpty) return const SizedBox();
    if (items.first.key is String) {
      return StatsTopVideosRow(items: items.map((e) => StatsRankEntry(e.key as String, e.count)).toFixedList());
    }
    final tracks = items.map((e) => e.key as Track).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        items.length,
        (i) => StatsTopTrackTile(
          track: tracks[i],
          index: i,
          count: items[i].count,
          queue: tracks,
          showIndex: false,
          trailingText: trailingTexts?[i],
          listensRangeMS: listensRangeMS is List<(int, int)> ? listensRangeMS[i] : listensRangeMS as (int, int)?,
        ),
        growable: false,
      ),
    );
  }

  static Int32List _aligned(HistoryStatsSnapshot s, int firstDay, int lastDay) {
    if (s.firstDay == firstDay && s.lastDay == lastDay) return s.listensPerDay;
    final out = Int32List(lastDay - firstDay + 1);
    final offset = s.firstDay - firstDay;
    for (int i = 0; i < s.listensPerDay.length; i++) {
      final j = i + offset;
      if (j >= 0 && j < out.length) out[j] = s.listensPerDay[i];
    }
    return out;
  }

  static int _sum(Int32List l) {
    int t = 0;
    for (final v in l) {
      t += v;
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final cards = _loading ? const <Widget Function(BuildContext)>[] : _buildCards();
    final loadingWidget = Padding(
      padding: const EdgeInsets.all(32.0),
      child: Center(
        child: NBuilder(
          builder: (context, colors) => ThreeArchedCircle(
            color: colors.secondary.withOpacityExt(0.5),
            size: 48.0,
          ),
        ),
      ),
    );
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          if (index == 0) return _buildHeader(context);
          if (_loading) return loadingWidget;
          return cards[index - 1](context);
        },
        childCount: 1 + (_loading ? 1 : cards.length),
      ),
    );
  }
}

/// all [groups] in a searchable list.
void _showGroupsDialog<K>({
  required String title,
  required IconData icon,
  required List<StatsItemsGroup<K, Track>> groups,
  required String Function(K key) toText,
}) {
  final listensByKey = {for (final group in groups) group.key: group.listens};
  showTracksValuesDialog(
    title: title,
    icon: icon,
    group: TracksInfoGroup(groups.map((e) => TracksInfoValue(e.key, e.items)).toFixedList(), const []),
    toText: toText,
    isNameFirst: true,
    toTrailingText: (key) => listensByKey[key]!.formatDecimal(),
  );
}

class _AudioCard extends StatelessWidget {
  final HistoryStatsSnapshot<Track> snapshot;
  final List<StatsItemsGroup<String, Track>> formats;
  final List<StatsItemsGroup<TracksAudioQuality, Track>> qualities;

  /// the donut shows formats otherwise.
  final ValueNotifier<bool> isBitrateShown;

  const _AudioCard({
    required this.snapshot,
    required this.formats,
    required this.qualities,
    required this.isBitrateShown,
  });

  static const _bitratesTexts = ['< 128 kbps', '128 – 255 kbps', '256 – 319 kbps', '320+ kbps'];
  static const _maxShownQualities = 8;

  void _showTracks(String text, bool Function(Track track) test) {
    showTracksOfValueDialog(text, lang.audio, snapshot.collectItems(test));
  }

  bool _hasBitrate(Track track, int bucket) {
    final kbps = snapshot.resolver.bitrate(track);
    return kbps > 0 && HistoryStatsSnapshot.bitrateBucketOf(kbps) == bucket;
  }

  @override
  Widget build(BuildContext context) {
    final resolver = snapshot.resolver;
    final losslessListens = snapshot.losslessListens;
    final lossyListens = snapshot.lossyListens;
    final knownListens = losslessListens + lossyListens;
    final losslessPercentage = knownListens == 0 ? 0 : (losslessListens * 100 / knownListens).round();
    final hiResListens = qualities.fold(0, (total, e) => e.key.isHiRes ? total + e.listens : total);

    final formatsData = formats.map((e) => ChartData(e.key, e.listens)).toFixedList();
    final bitrateBuckets = List.generate(_bitratesTexts.length, (i) => i, growable: false).where((i) => snapshot.bitrateBuckets[i] > 0).toFixedList();
    final bitratesData = bitrateBuckets.map((i) => ChartData(_bitratesTexts[i], snapshot.bitrateBuckets[i])).toFixedList();
    final qualitiesData = qualities.map((e) => ChartData(e.key.toText(), e.listens)).toFixedList();

    return ValueListenableBuilder(
      valueListenable: isBitrateShown,
      builder: (context, isBitrateShown, _) {
        final donutTitle = isBitrateShown ? lang.bitrate : lang.format;
        final donutData = isBitrateShown ? bitratesData : formatsData;
        return StatsChartCard(
          title: lang.audio,
          subtitle: knownListens == 0 ? null : '${lang.lossless}: $losslessPercentage%',
          icon: Broken.audio_square,
          trailing: NamidaPopupWrapper(
            childrenDefault: () => [
              NamidaPopupItem(
                icon: Broken.voice_cricle,
                title: lang.format,
                selected: !isBitrateShown,
                onTap: () => this.isBitrateShown.value = false,
              ),
              NamidaPopupItem(
                icon: Broken.sound,
                title: lang.bitrate,
                selected: isBitrateShown,
                onTap: () => this.isBitrateShown.value = true,
              ),
            ],
            child: _CardSwitcherLabel(text: donutTitle),
          ),
          onViewAll: qualities.length > _maxShownQualities
              ? () => _showGroupsDialog(
                  title: lang.audio,
                  icon: Broken.audio_square,
                  groups: qualities,
                  toText: (quality) => quality.toText(),
                )
              : null,
          copyText: () => [
            if (knownListens > 0) '${lang.lossless}: $losslessListens / $knownListens',
            ...donutData.map((e) => '${e.label} • ${e.value}'),
            ...qualitiesData.map((e) => '${e.label} • ${e.value}'),
          ].join('\n'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (donutData.isNotEmpty)
                DonutChart(
                  data: donutData,
                  centerLabel: donutTitle,
                  onLabelTap: isBitrateShown
                      ? (i) => _showTracks(donutData[i].label, (track) => _hasBitrate(track, bitrateBuckets[i]))
                      : (i) => showTracksOfValueDialog(donutData[i].label, lang.audio, formats[i].items),
                ),
              const SizedBox(height: 8.0),
              Wrap(
                children: [
                  if (hiResListens > 0)
                    StatsMiniTile(
                      icon: Broken.flash,
                      label: 'Hi-Res',
                      value: hiResListens.formatDecimal(),
                      onTap: () => _showTracks('Hi-Res', (track) => TracksAudioQuality.ofTrack(track)?.isHiRes == true),
                    ),
                  if (losslessListens > 0)
                    StatsMiniTile(
                      icon: Broken.musicnote,
                      label: lang.lossless,
                      value: losslessListens.formatDecimal(),
                      onTap: () => _showTracks(lang.lossless, (track) => resolver.isLossless(track) == true),
                    ),
                  if (lossyListens > 0)
                    StatsMiniTile(
                      icon: Broken.music,
                      label: lang.others,
                      value: lossyListens.formatDecimal(),
                      onTap: () => _showTracks(lang.others, (track) => resolver.isLossless(track) == false),
                    ),
                ],
              ),
              if (qualitiesData.length > 1)
                RankBarsChart(
                  data: qualitiesData.take(_maxShownQualities).toFixedList(),
                  onTap: (i) => showTracksOfValueDialog(qualitiesData[i].label, lang.audio, qualities[i].items),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// what a card shows now, tapping it switches.
class _CardSwitcherLabel extends StatelessWidget {
  final String text;

  const _CardSwitcherLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      child: Row(
        children: [
          NIcon(
            Broken.category_2,
            size: 14.0,
            color: NColors.defaultIcon(),
          ),
          const SizedBox(width: 6.0),
          NamidaText(
            text,
            style: NText.small,
          ),
        ],
      ),
    );
  }
}

class _ShowMoreButton extends StatelessWidget {
  final bool isFullyShown;
  final void Function() onTap;

  const _ShowMoreButton({
    required this.isFullyShown,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: NamidaInkWell(
        borderRadius: 6.0,
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isFullyShown) ...[
              NamidaText(
                lang.showMore,
                style: const NText(.small, weight: FontWeight.w600),
              ),
              const SizedBox(width: 4.0),
            ],
            Icon(
              isFullyShown ? Broken.arrow_up_3 : Broken.arrow_down_2,
              size: 14.0,
            ),
          ],
        ),
      ),
    );
  }
}

enum _ExpandableStatsList {
  obsessions(initialCount: 5, step: 5),
  discoveries(initialCount: 5, step: 10),
  topItems(initialCount: 10, step: 10),
  topArtists(initialCount: 10, step: 10),
  completedAlbums(initialCount: 10, step: 10),
  ;

  final int initialCount;
  final int step;
  const _ExpandableStatsList({required this.initialCount, required this.step});
}
