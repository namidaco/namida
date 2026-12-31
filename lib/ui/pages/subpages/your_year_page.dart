import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:basic_audio_handler/basic_audio_handler.dart';
import 'package:history_manager/history_manager.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/history_stats.dart';
import 'package:namida/class/listener_type.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/temp_player_voice.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/audio_cache_controller.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/controller/vibrator_controller.dart';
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
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/mix_dialog.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/creative_animations.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/stats_charts.dart';
import 'package:namida/ui/widgets/stats_widgets.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';

// by claude
class YourYearPage extends StatefulWidget with NamidaRouteWidget {
  final int year;
  final bool isYoutube;

  const YourYearPage({super.key, required this.year, this.isYoutube = false});

  @override
  RouteType get route => RouteType.PAGE_yourYear;

  @override
  String? get name => isYoutube ? '${year}_yt' : '$year';

  @override
  State<YourYearPage> createState() => _YourYearPageState();
}

class _YourYearPageState extends State<YourYearPage> with SingleTickerProviderStateMixin {
  static const _slideDuration = Duration(seconds: 7);

  late int _year = widget.year;
  late bool _isYoutube = widget.isYoutube;
  late List<int> _years = _historyYearsOf(_isYoutube);
  late final PageController _pageController = PageController();
  final _hasYoutubeHistory = YoutubeHistoryController.inst.historyMap.value.isNotEmpty;

  bool _loading = true;
  late Future<void> _computing;
  int _requestId = 0;
  int _currentPage = 0;
  List<_StoryPage> _pages = const [];
  late _StoryYear _storyYear;
  _YearMix? _mix;

  _StoryKind? get _currentKind => _pages.elementAtOrNull(_currentPage)?.kind;

  Map<_StoryPage, GlobalKey>? _exporting;
  double _cardWidth = 0.0;

  @override
  void initState() {
    super.initState();
    StatsController.inst.registerShareAll(_exportAll);
    _compute();
  }

  @override
  void dispose() {
    _releaseSlideshow();
    _slideTimer?.dispose();
    StatsController.inst.unregisterShareAll(_exportAll);
    StatsController.inst.clearCache();
    _pageController.dispose();
    super.dispose();
  }

  void _compute() {
    final stats = StatsController.inst;
    _computing = _isYoutube
        ? _computePages(stats.youtube, stats.youtubePrevious, const _YoutubeStoryAdapter(), stats.local, const _TrackStoryAdapter())
        : _computePages(stats.local, stats.localPrevious, const _TrackStoryAdapter(), stats.youtube, const _YoutubeStoryAdapter());
  }

  /// shows the pages once their own source is ready, the page of the other source joins later.
  Future<void> _computePages<E, O>(
    _YearStatsCallback<E> computeStats,
    Future<HistoryStatsSnapshot<E>> Function(DateRange range) computePrevious,
    _StoryAdapter<E> adapter,
    _YearStatsCallback<O> computeOther,
    _StoryAdapter<O> otherAdapter,
  ) async {
    final id = ++_requestId;
    bool isOutdated() => id != _requestId || !mounted;

    if (!_loading) setState(() => _loading = true);
    final year = _year;
    final range = StatsController.yearRange(year);
    final s = await computeStats(range, monthlyTopYear: year);
    if (isOutdated()) return;
    final prevRange = StatsController.previousYearRange(year);
    final prev = await computePrevious(prevRange);
    if (isOutdated()) return;

    final pages = _buildPages(year, s, adapter, prev);
    final storyYear = _StoryYear(year: year, months: s.months);
    final mix = _YearMix(s.topItems, adapter);
    void showPages(List<_StoryPage> newPages) {
      final previousKind = _currentKind;
      final pageIndex = previousKind == null ? 0 : _StoryKind.pageIndexOf(newPages, previousKind);
      final didIndexChange = pageIndex != _currentPage;
      setState(() {
        _pages = newPages;
        _storyYear = storyYear;
        _mix = mix;
        _loading = false;
        _currentPage = pageIndex;
      });
      if (didIndexChange && _pageController.hasClients) _pageController.jumpToPage(pageIndex);
    }

    final shouldWaitForOther = pages.isEmpty || _currentKind == _StoryKind.otherSource;
    if (!shouldWaitForOther) showPages(pages);

    final other = await computeOther(range, monthlyTopYear: year);
    if (isOutdated()) return;
    if (!other.isEmpty) {
      final otherPage = _buildOtherSourcePage(other, otherAdapter);
      final otherPageIndex = pages.isEmpty ? 0 : _StoryKind.pageIndexOf(pages, otherPage.kind);
      showPages([...pages]..insert(otherPageIndex, otherPage));
    } else if (shouldWaitForOther) {
      showPages(pages);
    }
  }

  void _onPageChanged(int index) {
    final slideTimer = _slideTimer;
    if (_isSlideshowOn && slideTimer != null) {
      _isAutoScrollOn = true;
      slideTimer.forward(from: 0.0);
    }
    setState(() => _currentPage = index);
  }

  void _selectYear(int year) {
    if (year == _year) return;
    _stopSlideshow();
    _year = year;
    _compute();
  }

  static List<int> _historyYearsOf(bool isYoutube) => isYoutube ? YoutubeHistoryController.inst.getHistoryYears() : HistoryController.inst.getHistoryYears();

  void _selectSource({required bool isYoutube}) {
    if (isYoutube == _isYoutube) return;
    _stopSlideshow();
    _isYoutube = isYoutube;
    final years = _historyYearsOf(isYoutube);
    _years = years;
    if (years.isNotEmpty && !years.contains(_year)) {
      final year = _year;
      _year = years.reduce((a, b) => (a - year).abs() <= (b - year).abs() ? a : b);
    }
    _compute();
  }

  AnimationController? _slideTimer;
  AppLifecycleListener? _lifecycleListener;
  bool _isSlideshowOn = false;
  bool _isAutoScrollOn = true;

  void _toggleSlideshow() {
    if (_isSlideshowOn) {
      _stopSlideshow();
    } else {
      _startSlideshow(withMix: true);
    }
  }

  void _onTicketPeeled() => _startSlideshow(withMix: true);

  bool get _canStartSlideshow => !_isSlideshowOn && !_loading && _pages.length > 1;

  void _startSlideshow({required bool withMix}) {
    if (!_canStartSlideshow) return;
    final slideTimer = _slideTimer ??= AnimationController(vsync: this, duration: _slideDuration)..addStatusListener(_onSlideStatus);
    _isAutoScrollOn = true;
    _lifecycleListener = AppLifecycleListener(onHide: _stopSlideshow);
    NamidaNavigator.inst.currentWidgetStack.addListener(_onRouteStackChanged);
    if (withMix) _mix?.start();
    setState(() => _isSlideshowOn = true);
    slideTimer.forward(from: 0.0);
  }

  void _stopSlideshow() {
    if (!_isSlideshowOn) return;
    _releaseSlideshow();
    setState(() => _isSlideshowOn = false);
  }

  void _releaseSlideshow() {
    if (!_isSlideshowOn) return;
    _slideTimer?.stop();
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    NamidaNavigator.inst.currentWidgetStack.removeListener(_onRouteStackChanged);
    _mix?.stop();
  }

  void _onRouteStackChanged() {
    final currentRoute = NamidaNavigator.inst.currentRoute;
    if (currentRoute != null && widget.isSameRouteAs(currentRoute)) return;
    _stopSlideshow();
  }

  void _onSlideStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final nextPage = _currentPage + 1;
    if (nextPage >= _pages.length) {
      _stopSlideshow();
      return;
    }
    _pageController.animateToPage(nextPage, duration: const Duration(milliseconds: 500), curve: Curves.fastEaseInToSlowEaseOut);
  }

  void _onPointerDown(PointerDownEvent _) {
    if (!_isSlideshowOn) return;
    _slideTimer?.stop();
    if (_isAutoScrollOn) setState(() => _isAutoScrollOn = false);
  }

  void _onPointerUp(PointerEvent _) {
    if (!_isSlideshowOn) return;
    _slideTimer?.forward();
  }

  List<_StoryPage> _buildPages<E>(
    int year,
    HistoryStatsSnapshot<E> s,
    _StoryAdapter<E> a,
    HistoryStatsSnapshot? prev,
  ) {
    final pages = <_StoryPage>[];
    final topItem = s.topItems.firstOrNull?.key;
    final yearText = year.toString();
    final rangeMS = (HistoryManager.daysSince1970ToMilliseconds(s.firstDay), HistoryManager.daysSince1970ToMilliseconds(s.lastDay + 1) - 1);

    if (!s.isEmpty) {
      // -- intro
      final monthlyPoints = _monthlyPoints(s, _curveMonthsCount(year));
      pages.add(
        _StoryPage(
          kind: _StoryKind.intro,
          builder: (context, style) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lang.yourYear(year: yearText),
                style: style.title,
              ),
              if (a.isYoutube)
                Text(
                  lang.youtube,
                  style: style.subtitle,
                ),
              const SizedBox(height: 12.0),
              if (monthlyPoints.length >= 2) ...[
                CAKineticPathReveal(
                  points: monthlyPoints,
                  height: 110.0,
                  minY: 0.0,
                  maxX: DateTime.monthsPerYear - 1.0,
                  showMarkers: false,
                ),
                const SizedBox(height: 12.0),
              ],
              _BigStat(value: s.totalListens.formatDecimal(), label: lang.totalListens, style: style),
              const SizedBox(height: 16.0),
              _BigStat(value: StatsFormat.listenTime(s), label: lang.totalListenTime, style: style),
              const SizedBox(height: 16.0),
              _BigStat(
                value: lang.countDays(count: s.daysWithListens),
                label: lang.days,
                style: style,
              ),
              const SizedBox(height: 16.0),
              _BigStat(value: s.uniqueItems.formatDecimal(), label: a.itemsLabel, style: style),
            ],
          ),
        ),
      );

      // -- top items
      if (s.topItems.isNotEmpty) {
        final shown = s.topItems.length > 5 ? s.topItems.sublist(0, 5) : s.topItems;
        pages.add(
          _StoryPage(
            kind: _StoryKind.topItems,
            playlistMenu: StatsPlaylistMenu(
              playlistName: '${lang.top} ${a.itemsLabel} $yearText',
              snapshot: s,
              list: StatsPlaylistList.topItems,
              iconSize: 20.0,
              verticalPadding: 0.0,
            ),
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${lang.top} ${a.itemsLabel}',
                  style: style.title,
                ),
                const SizedBox(height: 16.0),
                a.list(shown, listensRangeMS: rangeMS, big: true),
              ],
            ),
          ),
        );
      }

      // -- top artists / channels
      if (s.topArtists.isNotEmpty) {
        final shown = s.topArtists.length > 8 ? s.topArtists.sublist(0, 8) : s.topArtists;
        final data = shown.map((e) => ChartData(e.key.name, e.count)).toFixedList();
        pages.add(
          _StoryPage(
            kind: _StoryKind.topArtists,
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${lang.top} ${a.artistsLabel}',
                  style: style.title,
                ),
                const SizedBox(height: 6.0),
                Text(
                  '${s.uniqueArtists.formatDecimal()} ${a.artistsLabel}',
                  style: style.subtitle,
                ),
                const SizedBox(height: 16.0),
                RankBarsChart(
                  data: data,
                  rowHeight: 32.0,
                  onTap: a.isYoutube ? null : (i) => NamidaOnTaps.inst.onArtistTap(shown[i].key, MediaType.artist),
                ),
                if (s.topAlbums.isNotEmpty || s.topGenres.isNotEmpty) ...[
                  const SizedBox(height: 20.0),
                  Wrap(
                    children: [
                      if (s.topAlbums.isNotEmpty)
                        StatsMiniTile(
                          icon: MediaType.album.toIcon(),
                          label: lang.album,
                          value: s.topAlbums.first.key,
                        ),
                      if (s.topGenres.isNotEmpty)
                        StatsMiniTile(
                          icon: MediaType.genre.toIcon(),
                          label: lang.genre,
                          value: s.topGenres.first.key,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      }

      // -- genres
      if (s.topGenres.isNotEmpty) {
        final top = s.topGenres.length > 6 ? s.topGenres.sublist(0, 6) : s.topGenres;
        int other = s.otherGenresListens;
        for (int i = top.length; i < s.topGenres.length; i++) {
          other += s.topGenres[i].count;
        }
        final data = top.map((e) => ChartData(e.key, e.count)).toFixedList();
        pages.add(
          _StoryPage(
            kind: _StoryKind.genres,
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lang.genres,
                  style: style.title,
                ),
                const SizedBox(height: 6.0),
                Text(
                  lang.countGenres(count: s.uniqueGenres),
                  style: style.subtitle,
                ),
                const SizedBox(height: 16.0),
                DonutChart(
                  data: data,
                  otherValue: other,
                  size: 160.0,
                  centerLabel: lang.totalListens,
                ),
              ],
            ),
          ),
        );
      }

      // -- clock
      {
        final weekdayFmt = DateFormat.E();
        final sunday = DateTime(2024, 1, 7);
        final weekdays = List.generate(7, (i) => ChartData(weekdayFmt.format(sunday.add(Duration(days: i))), s.weekdays[i]), growable: false);
        pages.add(
          _StoryPage(
            kind: _StoryKind.clock,
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lang.listeningClock,
                  style: style.title,
                ),
                const SizedBox(height: 16.0),
                Center(
                  child: ListeningClockChart(
                    hours: s.hours,
                    size: 220.0,
                  ),
                ),
                const SizedBox(height: 16.0),
                VerticalBarsChart(
                  data: weekdays,
                  height: 90.0,
                ),
              ],
            ),
          ),
        );
      }

      // -- heatmap + streak
      {
        final streak = s.longestStreak;
        pages.add(
          _StoryPage(
            kind: _StoryKind.heatmap,
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lang.days,
                  style: style.title,
                ),
                const SizedBox(height: 16.0),
                ListensHeatmapChart(
                  values: s.listensPerDay,
                  firstDay: s.firstDay,
                  cellMaxSize: 12.0,
                ),
                const SizedBox(height: 20.0),
                if (streak != null)
                  _BigStat(
                    value: lang.countDays(count: streak.days),
                    label: '${lang.longestStreak} • ${StatsFormat.day(streak.startDay)}',
                    style: style,
                  ),
                const SizedBox(height: 12.0),
                _BigStat(value: s.peakDayListens.formatDecimal(), label: '${lang.busiestDay} • ${StatsFormat.day(s.peakDay)}', style: style),
              ],
            ),
          ),
        );
      }

      // -- discoveries
      if (s.newItems > 0 || s.oldestFavorite != null) {
        final oldest = s.oldestFavorite;
        final newArtists = s.newArtists;
        final newItemsShown = s.newItemsTop.length > 5 ? s.newItemsTop.sublist(0, 5) : s.newItemsTop;
        pages.add(
          _StoryPage(
            kind: _StoryKind.discoveries,
            playlistMenu: s.newItemsTop.isEmpty
                ? null
                : StatsPlaylistMenu(
                    playlistName: '${lang.discoveries} $yearText',
                    snapshot: s,
                    list: StatsPlaylistList.discoveries,
                    iconSize: 20.0,
                    verticalPadding: 0.0,
                  ),
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lang.discoveries,
                  style: style.title,
                ),
                const SizedBox(height: 6.0),
                Text(
                  lang.firstListen,
                  style: style.subtitle,
                ),
                const SizedBox(height: 16.0),
                Row(
                  children: [
                    Expanded(
                      child: _BigStat(value: s.newItems.formatDecimal(), label: a.itemsLabel, style: style),
                    ),
                    if (newArtists != null)
                      Expanded(
                        child: _BigStat(
                          value: newArtists.formatDecimal(),
                          label: a.artistsLabel,
                          style: style,
                        ),
                      ),
                  ],
                ),
                if (newItemsShown.isNotEmpty) ...[
                  const SizedBox(height: 12.0),
                  a.list(
                    newItemsShown.map((e) => StatsRankEntry(e.item, e.count)).toList(),
                    trailingTexts: newItemsShown.map((e) => e.firstListenMS.dateFormattedOriginal).toList(),
                    listensRangeMS: rangeMS,
                  ),
                ],
                if (s.newArtistsTop.isNotEmpty) ...[
                  const SizedBox(height: 12.0),
                  Wrap(
                    children: s.newArtistsTop
                        .take(6)
                        .map(
                          (e) => StatsMiniTile(
                            icon: a.isYoutube ? Broken.profile_2user : Broken.microphone,
                            label: e.count.formatDecimal(),
                            value: e.key.name,
                            onTap: a.isYoutube ? null : () => NamidaOnTaps.inst.onArtistTap(e.key, MediaType.artist),
                          ),
                        )
                        .toList(),
                  ),
                ],
                if (oldest != null) ...[
                  const SizedBox(height: 16.0),
                  Text(
                    '${lang.oldestFavorite} • ${oldest.firstListenMS.dateFormattedOriginal}',
                    style: style.subtitle,
                  ),
                  const SizedBox(height: 10.0),
                  a.item(oldest.item, oldest.count, big: true, listensRangeMS: rangeMS),
                ],
              ],
            ),
          ),
        );
      }

      // -- year in N songs
      final monthly = s.monthlyTop;
      if (monthly != null && monthly.any((e) => e.isNotEmpty)) {
        final monthFmt = DateFormat.MMM();
        final songsCount = monthly.where((e) => e.isNotEmpty).length;
        pages.add(
          _StoryPage(
            kind: _StoryKind.monthlyTop,
            playlistMenu: StatsPlaylistMenu(
              playlistName: '${lang.yearInSongs(count: songsCount)} $yearText',
              snapshot: s,
              list: StatsPlaylistList.monthlyTop,
              iconSize: 20.0,
              verticalPadding: 0.0,
            ),
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lang.yearInSongs(count: songsCount),
                  style: style.title,
                ),
                const SizedBox(height: 16.0),
                LayoutWidthProvider(
                  builder: (context, maxWidth) {
                    final columns = maxWidth > 360 ? (a.isYoutube ? 3 : 4) : (a.isYoutube ? 2 : 3);
                    final cell = (maxWidth - (columns - 1) * 8.0) / columns;
                    return Wrap(
                      spacing: 8.0,
                      runSpacing: 8.0,
                      children: List.generate(
                        12,
                        (m) {
                          final month = DateTime(year, m + 1);
                          return SizedBox(
                            width: cell,
                            child: a.monthCell(
                              monthly[m],
                              month,
                              label: monthFmt.format(month),
                              size: cell,
                              onOpeningMix: _stopSlideshow,
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      }

      // -- obsession & session
      if (s.obsessions.isNotEmpty || s.longestSession != null) {
        final obsessions = s.obsessions.length > 5 ? s.obsessions.sublist(0, 5) : s.obsessions;
        final session = s.longestSession;
        pages.add(
          _StoryPage(
            kind: _StoryKind.obsessions,
            builder: (context, style) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lang.obsession,
                  style: style.title,
                ),
                if (obsessions.isNotEmpty) ...[
                  const SizedBox(height: 6.0),
                  Text(
                    '${lang.mostPlayed} • ${lang.day}',
                    style: style.subtitle,
                  ),
                  const SizedBox(height: 12.0),
                  a.list(
                    obsessions.map((o) => StatsRankEntry(o.item, o.count)).toList(),
                    trailingTexts: obsessions.map((o) => StatsFormat.day(o.day)).toList(),
                    listensRangeMS: rangeMS,
                    big: true,
                  ),
                ],
                if (session != null) ...[
                  const SizedBox(height: 24.0),
                  _BigStat(value: StatsFormat.durationMS(session.durationMS), label: '${lang.longestSession} • ${session.startMS.dateFormattedOriginal}', style: style),
                  const SizedBox(height: 6.0),
                  Text(
                    '${session.startMS.clockFormatted} → ${session.endMS.clockFormatted} • ${lang.totalListens}: ${session.listens.formatDecimal()}',
                    style: style.subtitle,
                  ),
                ],
              ],
            ),
          ),
        );
      }
    }

    // -- habits
    if (!s.isEmpty) {
      final repeatPct = s.totalListens <= 1 ? 0 : (s.repeatListens * 100 / (s.totalListens - 1)).round();
      final itemStreak = s.longestItemStreak;
      final rediscoveries = s.rediscoveries.length > 3 ? s.rediscoveries.sublist(0, 3) : s.rediscoveries;
      final listener = ListenerType.of(s, previous: prev);
      pages.add(
        _StoryPage(
          kind: _StoryKind.habits,
          builder: (context, style) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lang.habits,
                style: style.title,
              ),
              if (listener != null)
                Text(
                  _listenerText(listener.type, listener.percentage, a),
                  style: style.subtitle,
                ),
              const SizedBox(height: 16.0),
              Row(
                children: [
                  Expanded(
                    child: _BigStat(value: '$repeatPct%', label: lang.repeatRate, style: style),
                  ),
                  Expanded(
                    child: _BigStat(
                      value: '${s.heavyRotationItems.formatDecimal()} ${a.itemsLabel}',
                      label: '${lang.totalListens} ≥ ${HistoryStatsSnapshot.heavyRotationCount}',
                      style: style,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12.0),
              Row(
                children: [
                  Expanded(
                    child: _BigStat(value: statsMinuteOfDay(s.avgFirstMinute), label: lang.firstListen, style: style),
                  ),
                  Expanded(
                    child: _BigStat(value: statsMinuteOfDay(s.avgLastMinute), label: lang.lastListen, style: style),
                  ),
                ],
              ),
              if (s.completedAlbums.isNotEmpty) ...[
                const SizedBox(height: 12.0),
                _BigStat(
                  value: lang.countAlbums(count: s.completedAlbums.length),
                  label: lang.completedAlbums,
                  style: style,
                ),
              ],
              if (itemStreak != null) ...[
                const SizedBox(height: 16.0),
                Text(
                  '${lang.streak} • ${lang.countDays(count: itemStreak.days)}',
                  style: style.subtitle,
                ),
                const SizedBox(height: 10.0),
                a.item(itemStreak.item, s.topItems.firstWhereEff((e) => e.key == itemStreak.item)?.count ?? itemStreak.days, big: true, listensRangeMS: rangeMS),
              ],
              if (rediscoveries.isNotEmpty) ...[
                const SizedBox(height: 16.0),
                Text(
                  lang.rediscoveries,
                  style: style.subtitle,
                ),
                const SizedBox(height: 10.0),
                a.list(
                  rediscoveries.map((e) => StatsRankEntry(e.item, e.count)).toList(),
                  trailingTexts: rediscoveries.map((e) => lang.countDays(count: e.gapDays)).toList(),
                  listensRangeMS: rangeMS,
                ),
              ],
            ],
          ),
        ),
      );
    }

    // -- summary
    if (!s.isEmpty) {
      final isYearRunning = year == DateTime.now().year;
      final previousEndText = isYearRunning && prev != null ? DateFormat.MMMd().format(HistoryManager.daysSince1970ToDate(prev.lastDay)) : null;
      pages.add(
        _StoryPage(
          kind: _StoryKind.summary,
          playlistMenu: StatsPlaylistMenu(
            playlistName: lang.yourYear(year: yearText),
            snapshot: s,
            list: StatsPlaylistList.topItems,
            iconSize: 20.0,
            verticalPadding: 0.0,
          ),
          builder: (context, style) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lang.yourYear(year: yearText),
                style: style.title,
              ),
              const SizedBox(height: 20.0),
              if (topItem != null) ...[
                Center(child: a.hero(topItem)),
                const SizedBox(height: 8.0),
                Center(
                  child: Text(
                    a.title(topItem),
                    style: style.subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 20.0),
              ],
              Row(
                children: [
                  Expanded(
                    child: _BigStat(value: s.totalListens.formatDecimal(), label: lang.totalListens, style: style),
                  ),
                  Expanded(
                    child: _BigStat(value: StatsFormat.listenTime(s), label: lang.totalListenTime, style: style),
                  ),
                ],
              ),
              const SizedBox(height: 12.0),
              Row(
                children: [
                  Expanded(
                    child: _BigStat(value: s.topArtists.firstOrNull?.key.name ?? '', label: '${lang.top} ${a.isYoutube ? lang.channel : lang.artist}', style: style),
                  ),
                  Expanded(
                    child: s.topGenres.isNotEmpty
                        ? _BigStat(value: s.topGenres.first.key, label: lang.genre, style: style)
                        : s.topAlbums.isNotEmpty
                        ? _BigStat(value: s.topAlbums.first.key, label: lang.album, style: style)
                        : _BigStat(value: s.uniqueItems.formatDecimal(), label: a.itemsLabel, style: style),
                  ),
                ],
              ),
              const SizedBox(height: 12.0),
              Row(
                children: [
                  Expanded(
                    child: _BigStat(
                      value: lang.countDays(count: s.daysWithListens),
                      label: lang.days,
                      style: style,
                    ),
                  ),
                  Expanded(
                    child: _BigStat(
                      value: lang.countDays(count: s.longestStreak?.days ?? 0),
                      label: lang.longestStreak,
                      style: style,
                    ),
                  ),
                ],
              ),
              if (prev != null && !prev.isEmpty) ...[
                const SizedBox(height: 20.0),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _BigStat(value: prev.totalListens.formatDecimal(), label: lang.totalListens, style: style),
                          const SizedBox(width: 8.0),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16.0),
                            child: StatsDelta(
                              now: s.totalListens,
                              previous: prev.totalListens,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _BigStat(value: prev.topArtists.firstOrNull?.key.name ?? '', label: '${lang.top} ${a.isYoutube ? lang.channel : lang.artist}', style: style),
                    ),
                  ],
                ),
                const SizedBox(height: 8.0),
                Text.rich(
                  TextSpan(
                    text: '${lang.previous} • ${year - 1}',
                    style: style.subtitle,
                    children: [
                      if (previousEndText != null)
                        TextSpan(
                          text: '  → $previousEndText',
                          style: style.label,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return pages;
  }

  _StoryPage _buildOtherSourcePage<O>(HistoryStatsSnapshot<O> other, _StoryAdapter<O> otherAdapter) {
    final shown = other.topItems.length > 5 ? other.topItems.sublist(0, 5) : other.topItems;
    return _StoryPage(
      kind: _StoryKind.otherSource,
      builder: (context, style) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            otherAdapter.isYoutube ? lang.youtube : lang.local,
            style: style.title,
          ),
          const SizedBox(height: 16.0),
          Row(
            children: [
              Expanded(
                child: _BigStat(value: other.totalListens.formatDecimal(), label: lang.totalListens, style: style),
              ),
              Expanded(
                child: _BigStat(value: StatsFormat.listenTime(other), label: lang.totalListenTime, style: style),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          Row(
            children: [
              Expanded(
                child: _BigStat(value: other.uniqueItems.formatDecimal(), label: otherAdapter.itemsLabel, style: style),
              ),
              Expanded(
                child: _BigStat(value: other.uniqueArtists.formatDecimal(), label: otherAdapter.artistsLabel, style: style),
              ),
            ],
          ),
          const SizedBox(height: 16.0),
          otherAdapter.list(shown),
        ],
      ),
    );
  }

  static String _listenerText(ListenerType type, int percentage, _StoryAdapter adapter) {
    String hoursText((int, int) hours) => '${statsMinuteOfDay(hours.$1 * 60)} - ${statsMinuteOfDay(hours.$2 * 60 + 59)}';
    final reasonText = switch (type) {
      ListenerType.explorer => '${lang.newLabel} ${adapter.artistsLabel}',
      ListenerType.loyal => '${lang.top} ${ListenerType.topItemsPercentage}% ${adapter.itemsLabel}',
      ListenerType.nightOwl => hoursText(ListenerType.nightHours),
      ListenerType.earlyBird => hoursText(ListenerType.morningHours),
      ListenerType.allRounder => null,
    };
    return reasonText == null ? type.toText() : '${type.toText()} • $reasonText: $percentage%';
  }

  /// the running year shows finished months only, the running month joins when there are too few to draw.
  static int _curveMonthsCount(int year) {
    final now = DateTime.now();
    if (year != now.year) return 12;
    final finishedMonths = now.month - 1;
    if (finishedMonths >= 2) return finishedMonths;
    return now.month;
  }

  static List<KineticDataPoint> _monthlyPoints(HistoryStatsSnapshot s, int monthsCount) {
    final months = s.months;
    int peak = 0;
    for (int i = 1; i < monthsCount; i++) {
      if (months[i] > months[peak]) peak = i;
    }
    final fmt = DateFormat.MMM();
    return List.generate(
      monthsCount,
      (i) => KineticDataPoint(
        x: i.toDouble(),
        y: months[i].toDouble(),
        label: i == peak && months[i] > 0 ? '${fmt.format(DateTime(2024, i + 1))} • ${months[i].formatDecimal()}' : null,
      ),
      growable: false,
    );
  }

  Future<void> _exportPages(List<int> indices) async {
    if (_loading || _exporting != null || indices.isEmpty) return;
    final exporting = {for (final i in indices) _pages[i]: GlobalKey()};
    setState(() => _exporting = exporting);
    final year = _year;
    final paths = await StatsExport.capture(exporting.values.toList(), (i) => 'namida_${year}_${indices[i] + 1}.png');
    if (mounted) setState(() => _exporting = null);
    await StatsExport.share(paths);
  }

  Future<void> _exportAll() async {
    await _computing;
    if (mounted) await _exportPages(List.generate(_pages.length, (i) => i));
  }

  @override
  Widget build(BuildContext context) {
    final slideTimer = _slideTimer;
    final slideProgress = _isSlideshowOn ? slideTimer : null;
    final autoScrollProgress = _isAutoScrollOn ? slideProgress : null;
    final inactiveDotColor = NText.small.of(context).color?.withOpacityExt(0.25);
    final activeDotColor = CurrentColor.inst.currentColorScheme;
    final onTicketPeeled = _canStartSlideshow ? _onTicketPeeled : null;
    final onToggleSlideshow = _pages.length > 1 ? _toggleSlideshow : null;
    return BackgroundWrapper(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12.0, 8.0, 12.0, 4.0),
            child: Row(
              children: [
                if (_hasYoutubeHistory) ...[
                  StatsPeriodChip(
                    text: '',
                    icon: Broken.music_circle,
                    isActive: !_isYoutube,
                    dense: true,
                    onTap: () => _selectSource(isYoutube: false),
                  ),
                  StatsPeriodChip(
                    text: '',
                    icon: Broken.video_square,
                    isActive: _isYoutube,
                    dense: true,
                    onTap: () => _selectSource(isYoutube: true),
                  ),
                  const SizedBox(width: 6.0),
                ],
                Expanded(
                  child: SmoothSingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _years
                          .map(
                            (y) => StatsPeriodChip(
                              text: y.toString(),
                              isActive: y == _year,
                              onTap: () => _selectYear(y),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _pages.isNotEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      _cardWidth = math.min(480.0, constraints.maxWidth - 24.0);
                      final exporting = _exporting;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Listener(
                            onPointerDown: _onPointerDown,
                            onPointerUp: _onPointerUp,
                            onPointerCancel: _onPointerUp,
                            child: AnimatedOpacity(
                              opacity: _loading ? 0.5 : 1.0,
                              duration: NColorsData.targetDurationOf(context, const Duration(milliseconds: 250)),
                              child: PageView.builder(
                                controller: _pageController,
                                clipBehavior: Clip.none,
                                itemCount: _pages.length,
                                onPageChanged: _onPageChanged,
                                itemBuilder: (context, index) {
                                  final page = _pages[index];
                                  final isFirstPage = index == 0;
                                  return page.build(
                                    context,
                                    _storyYear,
                                    autoScrollProgress: index == _currentPage ? autoScrollProgress : null,
                                    isTicketTorn: isFirstPage && _isSlideshowOn,
                                    onTicketPeeled: isFirstPage ? onTicketPeeled : null,
                                    actions: _CardActions(
                                      isSlideshowOn: _isSlideshowOn,
                                      onToggleSlideshow: onToggleSlideshow,
                                      playlistMenu: page.playlistMenu,
                                      onShare: () => _exportPages([index]),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          if (exporting != null)
                            StatsExportOffstage(
                              width: _cardWidth,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final e in exporting.entries) e.key.buildForExport(context, _storyYear, _cardWidth, e.value),
                                ],
                              ),
                            ),
                          if (_loading) const Positioned.fill(child: _YearLoadingIndicator()),
                        ],
                      );
                    },
                  )
                : _loading
                ? const _YearLoadingIndicator()
                : const StatsEmptyHint(),
          ),
          if (_pages.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _pages.length,
                (i) {
                  final isCurrent = i == _currentPage;
                  final progress = isCurrent ? slideProgress : null;
                  return TapDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _pageController.animateToPage(i, duration: const Duration(milliseconds: 500), curve: Curves.fastEaseInToSlowEaseOut),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(3.0, 6.0, 3.0, 8.0),
                      child: AnimatedContainer(
                        duration: NColorsData.targetDurationOf(context, const Duration(milliseconds: 250)),
                        width: isCurrent ? 18.0 : 6.0,
                        height: 6.0,
                        decoration: BoxDecoration(
                          color: isCurrent && progress == null ? activeDotColor : inactiveDotColor,
                          borderRadius: BorderRadius.circular(3.0),
                        ),
                        child: progress == null
                            ? null
                            : CustomPaint(
                                painter: _SlideProgressPainter(
                                  progress: progress,
                                  color: activeDotColor,
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
          SizedBox(height: Dimensions.inst.globalBottomPaddingTotalR),
        ],
      ),
    );
  }
}

// ======================================== adapters ========================================

abstract class _StoryAdapter<E> {
  const _StoryAdapter();

  bool get isYoutube;
  String get itemsLabel;
  String get artistsLabel;

  Future<UriSource?> mixSource(E item);
  String title(E item);
  Widget hero(E item);
  Widget item(E item, int count, {bool big = false, String? trailingText, (int, int)? listensRangeMS});
  Widget list(List<StatsRankEntry<E>> items, {List<String>? trailingTexts, (int, int)? listensRangeMS, bool big = false});
  Widget monthCell(List<StatsRankEntry<E>> entries, DateTime month, {required String label, required double size, required VoidCallback onOpeningMix});

  static String _monthMixTitle(DateTime month) => DateFormat('MMMM yyyy').format(month);
}

class _TrackStoryAdapter extends _StoryAdapter<Track> {
  const _TrackStoryAdapter();

  @override
  bool get isYoutube => false;

  @override
  String get itemsLabel => lang.tracks;

  @override
  String get artistsLabel => lang.artists;

  @override
  Future<UriSource?> mixSource(Track item) async => item.toAudioSource(0, 0, null, cache: false);

  @override
  String title(Track item) {
    final ext = item.toTrackExt();
    return '${ext.displayArtist()} - ${ext.title}';
  }

  @override
  Widget hero(Track item) => ArtworkWidget(
    key: Key(item.path),
    track: item,
    path: item.pathToImage,
    thumbnailSize: 160.0,
    forceSquared: true,
    borderRadius: 16.0,
    blur: 0.0,
  );

  @override
  Widget item(Track item, int count, {bool big = false, String? trailingText, (int, int)? listensRangeMS}) => StatsTopTrackTile(
    track: item,
    index: 0,
    count: count,
    queue: [item],
    showIndex: false,
    thumbnailSize: big ? 60.0 : 42.0,
    trailingText: trailingText,
    listensRangeMS: listensRangeMS,
  );

  @override
  Widget list(List<StatsRankEntry<Track>> items, {List<String>? trailingTexts, (int, int)? listensRangeMS, bool big = false}) {
    final queue = items.map((e) => e.key).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        items.length,
        (i) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.0),
          child: StatsTopTrackTile(
            track: items[i].key,
            index: i,
            count: items[i].count,
            queue: queue,
            showIndex: trailingTexts == null,
            thumbnailSize: big ? (i == 0 ? 64.0 : 48.0) : 42.0,
            trailingText: trailingTexts?[i],
            listensRangeMS: listensRangeMS,
          ),
        ),
        growable: false,
      ),
    );
  }

  @override
  Widget monthCell(List<StatsRankEntry<Track>> entries, DateTime month, {required String label, required double size, required VoidCallback onOpeningMix}) {
    final topEntry = entries.firstOrNull;
    if (topEntry == null) return _MonthCell.empty(label: label, size: size, height: size);

    final topTrack = topEntry.key;
    final heroTag = 'year_mix_$month';

    void openMix() {
      onOpeningMix();
      final nextMonth = DateTime(month.year, month.month + 1);
      final monthRangeMS = (month.millisecondsSinceEpoch, nextMonth.millisecondsSinceEpoch - 1);
      showTracksMixDialog(
        title: _StoryAdapter._monthMixTitle(month),
        heroTag: heroTag,
        tracks: entries.map((e) => e.key).toFixedList(),
        queueSource: QueueSource.mostPlayed,
        listensCounts: entries.map((e) => e.count).toFixedList(),
        onListensTap: (track) => StatsTopTrackTile.openListens(track, monthRangeMS),
      );
    }

    return _MonthCell(
      label: label,
      size: size,
      height: size,
      count: topEntry.count,
      title: topTrack.toTrackExt().title,
      onTap: openMix,
      onLongPress: () => NamidaDialogs.inst.showTrackDialog(topTrack, source: QueueSource.mostPlayed, index: 0),
      child: NamidaHero(
        tag: heroTag,
        child: ArtworkWidget(
          key: Key(topTrack.path),
          track: topTrack,
          path: topTrack.pathToImage,
          thumbnailSize: size,
          forceSquared: true,
          borderRadius: 10.0,
          blur: 0.0,
        ),
      ),
    );
  }
}

class _YoutubeStoryAdapter extends _StoryAdapter<String> {
  const _YoutubeStoryAdapter();

  @override
  bool get isYoutube => true;

  @override
  String get itemsLabel => lang.videos;

  @override
  String get artistsLabel => lang.channels;

  @override
  Future<UriSource?> mixSource(String item) async {
    final cachedAudio = await AudioCacheController.inst.getCachedAudioForId(item);
    if (cachedAudio == null) return null;
    return AudioVideoSource.file(cachedAudio.file.path);
  }

  @override
  String title(String item) => YoutubeInfoController.utils.getVideoNameSync(item) ?? item;

  @override
  Widget hero(String item) => YoutubeThumbnail(
    key: Key(item),
    videoId: item,
    type: ThumbnailType.video,
    width: 240.0,
    height: 135.0,
    borderRadius: 14.0,
    isImportantInCache: false,
  );

  @override
  Widget item(String item, int count, {bool big = false, String? trailingText, (int, int)? listensRangeMS}) => StatsTopVideosColumn(
    items: [StatsRankEntry(item, count)],
    trailingTexts: trailingText == null ? null : [trailingText],
  );

  @override
  Widget list(List<StatsRankEntry<String>> items, {List<String>? trailingTexts, (int, int)? listensRangeMS, bool big = false}) => StatsTopVideosColumn(
    items: items,
    trailingTexts: trailingTexts,
  );

  @override
  Widget monthCell(List<StatsRankEntry<String>> entries, DateTime month, {required String label, required double size, required VoidCallback onOpeningMix}) {
    final height = size * 9 / 16;
    final topEntry = entries.firstOrNull;
    if (topEntry == null) return _MonthCell.empty(label: label, size: size, height: height);

    final topVideoId = topEntry.key;
    final heroTag = 'year_ytmix_$month';

    void openMix() {
      onOpeningMix();
      showVideosMixDialog(
        title: _StoryAdapter._monthMixTitle(month),
        heroTag: heroTag,
        videoIds: entries.map((e) => e.key).toFixedList(),
        queueSource: QueueSourceYoutubeID.ytMostPlayed,
        listensCounts: entries.map((e) => e.count).toFixedList(),
      );
    }

    return _MonthCell(
      label: label,
      size: size,
      height: height,
      count: topEntry.count,
      title: title(topVideoId),
      onTap: openMix,
      child: NamidaHero(
        tag: heroTag,
        child: YoutubeThumbnail(
          key: Key(topVideoId),
          videoId: topVideoId,
          type: ThumbnailType.video,
          width: size,
          height: height,
          borderRadius: 10.0,
          isImportantInCache: false,
        ),
      ),
    );
  }
}

// ======================================== mix ========================================

/// clips on its own temp players, the main player is only paused and resumed.
class _YearMix<E> {
  static const _clipStart = Duration(seconds: 2);
  static const _clipMS = 7000;
  static const _crossfadeMS = 3000;
  static const _fadeOutMS = 1000;
  static const _userVolumeFactor = 0.5;

  final List<StatsRankEntry<E>> _items;
  final _StoryAdapter<E> _adapter;

  _YearMix(this._items, this._adapter);

  TempPlayerVoice? _active;
  TempPlayerVoice? _idle;
  Timer? _timer;
  int _runId = 0;
  int _nextIndex = 0;
  bool _isRunning = false;
  bool _didPauseMain = false;
  double _gain = 0.0;

  void start() {
    if (_isRunning || _items.isEmpty) return;
    _isRunning = true;
    _didPauseMain = false;
    final userVolume = settings.player.volume.value;
    _gain = BasicAudioHandler.userVolumeToGain(userVolume * _userVolumeFactor);
    Player.inst.playWhenReady.addListener(_onMainPlayWhenReadyChanged);
    _idle = TempPlayerVoice();
    _playNext(++_runId);
  }

  void stop() => _stop(isImmediate: false);

  void _onMainPlayWhenReadyChanged() {
    if (!Player.inst.playWhenReady.value) return;
    _didPauseMain = false;
    _stop(isImmediate: true);
  }

  void _stop({required bool isImmediate}) {
    if (!_isRunning) return;
    _isRunning = false;
    _runId++;
    _timer?.cancel();
    Player.inst.playWhenReady.removeListener(_onMainPlayWhenReadyChanged);
    final active = _active;
    final idle = _idle;
    _active = null;
    _idle = null;
    if (isImmediate) {
      active?.releaseNow();
      idle?.releaseNow();
    } else {
      active?.release(_fadeOutMS);
      idle?.release(_fadeOutMS);
    }
    if (_didPauseMain) Player.inst.play();
  }

  Future<void> _playNext(int runId) async {
    for (int attempt = 0; attempt < _items.length; attempt++) {
      final item = _items[_nextIndex].key;
      _nextIndex = (_nextIndex + 1) % _items.length;
      final didPlay = await _tryPlay(item, runId);
      if (runId != _runId) return;
      if (didPlay) {
        _timer = Timer(const Duration(milliseconds: _clipMS - _crossfadeMS), () => _playNext(runId));
        return;
      }
    }
  }

  Future<bool> _tryPlay(E item, int runId) async {
    final voice = _idle;
    if (voice == null) return false;
    try {
      final source = await _adapter.mixSource(item);
      if (source == null || runId != _runId) return false;
      await voice.player.setVolume(0.0);
      await voice.player.setSource(
        ItemPrepareConfig(
          source,
          index: 0,
          initialPosition: _clipStart,
          audioTrackId: null,
          videoOptions: null,
        ),
      );
    } catch (_) {
      return false;
    }
    if (runId != _runId) return false;

    final ending = _active;
    if (ending == null) {
      _didPauseMain = Player.inst.playWhenReady.value;
      if (_didPauseMain) Player.inst.pause();
    }
    voice.player.play().ignoreError(); // -- on android it only completes once playback ends
    voice.fadeTo(_gain, _crossfadeMS);
    ending?.fadeTo(0.0, _crossfadeMS, onDone: ending.player.pause);
    _active = voice;
    _idle = ending ?? TempPlayerVoice();
    return true;
  }
}

// ======================================== pieces ========================================

class _YearTicket extends StatefulWidget {
  final _StoryYear storyYear;
  final NColors cardColor;
  final bool isTorn;
  final VoidCallback? onPeeled;

  const _YearTicket({
    required this.storyYear,
    required this.cardColor,
    required this.isTorn,
    required this.onPeeled,
  });

  static const _stubWidth = 42.0;
  static const _logoSize = 26.0;

  static Color colorOf(NColorsData colors, NColors cardColor) {
    final tint = CurrentColor.inst.currentColorScheme;
    final resolvedCardColor = cardColor.resolve(colors);
    final tintedCardColor = Color.alphaBlend(tint.withOpacityExt(0.15), resolvedCardColor);
    return Color.alphaBlend(colors.onSurface.withOpacityExt(0.05), tintedCardColor);
  }

  @override
  State<_YearTicket> createState() => _YearTicketState();
}

class _YearTicketState extends State<_YearTicket> with SingleTickerProviderStateMixin {
  static const _tearDistance = 64.0;
  static const _tearTicks = 5;
  static const _tearAngle = 0.45;
  static const _fallAngle = 0.9;
  static const _fallOffset = Offset(-40.0, 24.0);
  static const _hintDelay = Duration(milliseconds: 1200);
  static const _hintTear = 0.3;

  /// 0 to 1 tears the stub along the perforation, 1 to 2 drops it.
  AnimationController? _peel;
  Timer? _hintTimer;
  double _dragDX = 0.0;
  int _tearTick = 0;
  bool _isRipped = false;

  @override
  void initState() {
    super.initState();
    if (widget.onPeeled != null) _hintTimer = Timer(_hintDelay, _playHint);
  }

  @override
  void didUpdateWidget(covariant _YearTicket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isTorn || widget.isTorn) return;
    _isRipped = false;
    _peel?.value = 0.0;
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _peel?.dispose();
    super.dispose();
  }

  AnimationController _ensurePeel() {
    final peel = _peel;
    if (peel != null) return peel;
    final created = AnimationController(vsync: this, upperBound: 2.0);
    setState(() => _peel = created);
    return created;
  }

  void _playHint() {
    if (_isRipped || widget.onPeeled == null) return;
    final peel = _ensurePeel();
    final hintTearing = peel.animateTo(_hintTear, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    hintTearing.then((_) => peel.animateBack(0.0, duration: const Duration(milliseconds: 500)));
  }

  void _onDragStart(DragStartDetails _) {
    if (_isRipped) return;
    _hintTimer?.cancel();
    _dragDX = 0.0;
    _tearTick = 0;
    _ensurePeel().stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final peel = _peel;
    if (_isRipped || peel == null) return;
    _dragDX += details.delta.dx;
    final tear = (-_dragDX / _tearDistance).withMinimum(0.0).withMaximum(1.0);
    peel.value = tear;
    final tearTick = (tear * _tearTicks).floor();
    if (tearTick > _tearTick) VibratorController.verylight();
    _tearTick = tearTick;
    if (tear < 1.0) return;
    _isRipped = true;
    VibratorController.high();
    peel.animateTo(2.0, duration: const Duration(milliseconds: 600), curve: Curves.easeIn);
    widget.onPeeled?.call();
  }

  void _onDragEnd([DragEndDetails? _]) {
    if (_isRipped) return;
    _peel?.animateBack(0.0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    final tint = CurrentColor.inst.currentColorScheme;
    final onSurface = colors.onSurface;
    final ticketColor = _YearTicket.colorOf(colors, widget.cardColor);
    final logoColor = Color.alphaBlend(tint.withOpacityExt(0.1), onSurface).withOpacityExt(0.8);
    final perforationColor = onSurface.withOpacityExt(0.25);
    final barColor = tint.withOpacityExt(0.35);
    final radius = 8.0.multipliedRadius;
    final canPeel = widget.onPeeled != null;
    final peel = _peel;
    final stubWidget = CustomPaint(
      painter: _TicketPainter.stub(
        color: ticketColor,
        radius: radius,
      ),
      child: Center(
        child: Image.asset(
          NamidaChannel.defaultLayerIconForPlatform,
          width: _YearTicket._logoSize,
          height: _YearTicket._logoSize,
          cacheWidth: 104,
          cacheHeight: 104,
          color: logoColor,
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _YearTicketBody(
          storyYear: widget.storyYear,
          tint: tint,
          ticketColor: ticketColor,
          perforationColor: perforationColor,
          barColor: barColor,
          radius: radius,
        ),
        Positioned(
          left: 0.0,
          top: 0.0,
          bottom: 0.0,
          width: _YearTicket._stubWidth,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: canPeel ? _onDragStart : null,
            onHorizontalDragUpdate: canPeel ? _onDragUpdate : null,
            onHorizontalDragEnd: canPeel ? _onDragEnd : null,
            onHorizontalDragCancel: canPeel ? _onDragEnd : null,
            child: AnimatedOpacity(
              opacity: widget.isTorn ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 400),
              child: AnimatedBuilder(
                animation: peel ?? kAlwaysDismissedAnimation,
                child: stubWidget,
                builder: (context, child) {
                  final value = peel?.value ?? 0.0;
                  final tear = value.withMaximum(1.0);
                  final fall = (value - 1.0).withMinimum(0.0);
                  final angle = -(tear * _tearAngle + fall * _fallAngle);
                  final offset = _fallOffset * fall;
                  final transform = Matrix4.translationValues(offset.dx, offset.dy, 0.0)..rotateZ(angle);
                  return Transform(
                    alignment: Alignment.bottomRight,
                    transform: transform,
                    child: child,
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _YearTicketBody extends StatelessWidget {
  final _StoryYear storyYear;
  final Color tint;
  final Color ticketColor;
  final Color perforationColor;
  final Color barColor;
  final double radius;

  const _YearTicketBody({
    required this.storyYear,
    required this.tint,
    required this.ticketColor,
    required this.perforationColor,
    required this.barColor,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final onSurface = NColorsData.of(context).onSurface;
    return CustomPaint(
      painter: _TicketPainter.body(
        color: ticketColor,
        perforationColor: perforationColor,
        perforationX: _YearTicket._stubWidth,
        radius: radius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: _YearTicket._stubWidth,
            height: _YearTicket._logoSize,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12.0, 8.0, 14.0, 8.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'NAMIDA',
                      style: NText.small
                          .of(context)
                          .copyWith(
                            fontSize: 9.0,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.6,
                            color: onSurface.withOpacityExt(0.6),
                          ),
                    ),
                    Text(
                      storyYear.year.toString(),
                      style: NText.large
                          .of(context)
                          .copyWith(
                            fontSize: 18.0,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                    ),
                  ],
                ),
                const SizedBox(width: 8.0),
                CustomPaint(
                  size: _MonthBarsPainter.barsSize,
                  painter: _MonthBarsPainter(
                    months: storyYear.months,
                    color: barColor,
                    peakColor: tint,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// stub and body are painted apart so the stub can be torn off.
class _TicketPainter extends CustomPainter {
  final bool isStub;
  final Color color;
  final Color? perforationColor;
  final double perforationX;
  final double radius;

  _TicketPainter.stub({
    required this.color,
    required this.radius,
  }) : isStub = true,
       perforationColor = null,
       perforationX = 0.0;

  _TicketPainter.body({
    required this.color,
    required Color this.perforationColor,
    required this.perforationX,
    required this.radius,
  }) : isStub = false;

  static const _notchRadius = 6.0;
  static const _dashLength = 3.0;
  static const _dashGap = 3.0;
  static const _dashWidth = 1.5;

  // -- body goes under the stub a bit so no seam shows
  static const _seamOverlap = 1.0;

  Size _size = Size.zero;
  Path _ticketPath = Path();
  late final _fillPaint = Paint()..color = color;

  Path _buildTicketPath(Size size) {
    final corner = Radius.circular(radius);
    final notchX = isStub ? size.width : perforationX;
    final shape = isStub
        ? RRect.fromLTRBAndCorners(0.0, 0.0, size.width, size.height, topLeft: corner, bottomLeft: corner)
        : RRect.fromLTRBAndCorners(perforationX - _seamOverlap, 0.0, size.width, size.height, topRight: corner, bottomRight: corner);
    final body = Path()..addRRect(shape);
    final notches = Path()
      ..addOval(Rect.fromCircle(center: Offset(notchX, 0.0), radius: _notchRadius))
      ..addOval(Rect.fromCircle(center: Offset(notchX, size.height), radius: _notchRadius));
    return Path.combine(PathOperation.difference, body, notches);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (_size != size) {
      _size = size;
      _ticketPath = _buildTicketPath(size);
    }
    canvas.drawPath(_ticketPath, _fillPaint);

    final perforationColor = this.perforationColor;
    if (perforationColor == null) return;
    final dashPaint = Paint()
      ..color = perforationColor
      ..strokeWidth = _dashWidth;
    const dashStart = _notchRadius + 3.0;
    const dashInset = _dashWidth / 2.0;
    final dashX = perforationX + dashInset;
    final dashEnd = size.height - dashStart;
    for (double y = dashStart; y < dashEnd; y += _dashLength + _dashGap) {
      final segmentEnd = (y + _dashLength).withMaximum(dashEnd);
      canvas.drawLine(Offset(dashX, y), Offset(dashX, segmentEnd), dashPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TicketPainter oldDelegate) =>
      oldDelegate.isStub != isStub ||
      oldDelegate.color != color ||
      oldDelegate.perforationColor != perforationColor ||
      oldDelegate.perforationX != perforationX ||
      oldDelegate.radius != radius;
}

class _MonthBarsPainter extends CustomPainter {
  final Int32List months;
  final Color color;
  final Color peakColor;

  const _MonthBarsPainter({
    required this.months,
    required this.color,
    required this.peakColor,
  });

  static const _barWidth = 2.5;
  static const _barGap = 2.0;
  static const _minBarHeight = 2.0;
  static const barsSize = Size(12 * _barWidth + 11 * _barGap, 22.0);

  @override
  void paint(Canvas canvas, Size size) {
    int max = 0;
    int peak = 0;
    for (int i = 0; i < months.length; i++) {
      if (months[i] > max) {
        max = months[i];
        peak = i;
      }
    }
    final paint = Paint();
    const barRadius = Radius.circular(_barWidth / 2);
    for (int i = 0; i < months.length; i++) {
      final fraction = max == 0 ? 0.0 : months[i] / max;
      final barHeight = (size.height * fraction).withMinimum(_minBarHeight);
      final left = i * (_barWidth + _barGap);
      paint.color = max > 0 && i == peak ? peakColor : color;
      final bar = RRect.fromLTRBR(left, size.height - barHeight, left + _barWidth, size.height, barRadius);
      canvas.drawRRect(bar, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MonthBarsPainter oldDelegate) => !identical(oldDelegate.months, months) || oldDelegate.color != color || oldDelegate.peakColor != peakColor;
}

class _CardActions extends StatelessWidget {
  final bool isSlideshowOn;
  final VoidCallback? onToggleSlideshow;
  final Widget? playlistMenu;
  final VoidCallback onShare;

  const _CardActions({
    required this.isSlideshowOn,
    required this.onToggleSlideshow,
    required this.playlistMenu,
    required this.onShare,
  });

  static const _buttonPadding = 6.0;

  @override
  Widget build(BuildContext context) {
    final onToggleSlideshow = this.onToggleSlideshow;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onToggleSlideshow != null)
          NamidaIconButton(
            icon: isSlideshowOn ? Broken.stop_circle : Broken.play_circle,
            iconSize: 20.0,
            horizontalPadding: _buttonPadding,
            onPressed: onToggleSlideshow,
          ),
        NamidaIconButton(
          icon: Broken.share,
          iconSize: 20.0,
          horizontalPadding: _buttonPadding,
          onPressed: onShare,
        ),
        ?playlistMenu,
      ],
    );
  }
}

class _CardActionsPill extends StatelessWidget {
  final NColors cardColor;
  final Widget child;

  const _CardActionsPill({
    required this.cardColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return NContainer(
      padding: const EdgeInsets.symmetric(horizontal: 4.0),
      decoration: (colors) => BoxDecoration(
        color: _YearTicket.colorOf(colors, cardColor),
        borderRadius: BorderRadius.circular(8.0.multipliedRadius),
      ),
      child: child,
    );
  }
}

class _YearLoadingIndicator extends StatelessWidget {
  const _YearLoadingIndicator();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: NBuilder(
        builder: (context, colors) => ThreeArchedCircle(
          color: colors.secondary.withOpacityExt(0.5),
          size: 48.0,
        ),
      ),
    );
  }
}

class _SlideProgressPainter extends CustomPainter {
  final Animation<double> progress;
  final Color color;

  _SlideProgressPainter({required this.progress, required this.color}) : super(repaint: progress);

  late final _paint = Paint()..color = color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * progress.value;
    final radius = Radius.circular(size.height / 2.0);
    final bar = RRect.fromLTRBR(0.0, 0.0, width, size.height, radius);
    canvas.drawRRect(bar, _paint);
  }

  @override
  bool shouldRepaint(covariant _SlideProgressPainter oldDelegate) => oldDelegate.progress != progress || oldDelegate.color != color;
}

class _SlideAutoScroll extends StatefulWidget {
  final Animation<double>? progress;
  final Widget child;

  const _SlideAutoScroll({required this.progress, required this.child});

  @override
  State<_SlideAutoScroll> createState() => _SlideAutoScrollState();
}

class _SlideAutoScrollState extends State<_SlideAutoScroll> {
  static const _interval = Interval(0.15, 0.85, curve: Curves.easeInOut);

  late final _scrollable = context.findAncestorStateOfType<ScrollableState>();
  double? _startOffset;

  @override
  void initState() {
    super.initState();
    widget.progress?.addListener(_onProgress);
  }

  @override
  void didUpdateWidget(covariant _SlideAutoScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress == widget.progress) return;
    oldWidget.progress?.removeListener(_onProgress);
    widget.progress?.addListener(_onProgress);
    _startOffset = null;
  }

  @override
  void dispose() {
    widget.progress?.removeListener(_onProgress);
    super.dispose();
  }

  void _onProgress() {
    final progress = widget.progress;
    final position = _scrollable?.position;
    if (progress == null || position == null || !position.hasContentDimensions) return;
    final startOffset = _startOffset ??= position.pixels;
    final maxScrollExtent = position.maxScrollExtent;
    if (maxScrollExtent <= startOffset) return;
    final scrollProgress = _interval.transform(progress.value);
    position.jumpTo(startOffset + (maxScrollExtent - startOffset) * scrollProgress);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

enum _StoryKind {
  intro,
  topItems,
  topArtists,
  genres,
  clock,
  heatmap,
  discoveries,
  monthlyTop,
  obsessions,
  habits,
  otherSource,
  summary,
  ;

  /// pages are added in this order, a kind the year doesn't have lands on the one after it.
  static int pageIndexOf(List<_StoryPage> pages, _StoryKind kind) {
    for (int i = 0; i < pages.length; i++) {
      if (pages[i].kind.index >= kind.index) return i;
    }
    return pages.length - 1;
  }
}

class _StoryYear {
  final int year;
  final Int32List months;

  const _StoryYear({required this.year, required this.months});
}

class _StoryStyle {
  final TextStyle title;
  final TextStyle subtitle;
  final TextStyle bigValue;
  final TextStyle label;

  const _StoryStyle({
    required this.title,
    required this.subtitle,
    required this.bigValue,
    required this.label,
  });
}

class _StoryPage {
  final _StoryKind kind;
  final Widget Function(BuildContext context, _StoryStyle style) builder;
  final Widget? playlistMenu;
  final GlobalKey key = GlobalKey();

  _StoryPage({required this.kind, required this.builder, this.playlistMenu});

  static const _radius = 24.0;
  static const _contentPadding = EdgeInsets.fromLTRB(20.0, 24.0, 20.0, 68.0);

  // -- content scrolls under the bottom bar, this fades it out on the way
  static const _bottomFeatherExtent = 88.0;

  _StoryStyle _style(BuildContext context) {
    return _StoryStyle(
      title: NText.large.of(context).copyWith(fontSize: 28.0, fontWeight: FontWeight.w800),
      subtitle: NText.medium.of(context).copyWith(fontSize: 13.5, color: NText.medium.of(context).color?.withOpacityExt(0.8)),
      bigValue: NText.large.of(context).copyWith(fontSize: 26.0, fontWeight: FontWeight.w700),
      label: NText.small.of(context).copyWith(fontSize: 11.5, fontWeight: FontWeight.w600),
    );
  }

  Widget _card(
    BuildContext context,
    _StoryYear storyYear, {
    required Widget content,
    required bool clipContent,
    required bool isTicketTorn,
    required VoidCallback? onTicketPeeled,
    required Widget? actions,
  }) {
    final bgTintOpacity = context.isDarkMode ? 0.16 : 0.12;
    final bg = NColors.custom((colors) => Color.alphaBlend(CurrentColor.inst.currentColorScheme.withOpacityExt(bgTintOpacity), colors.scaffold));
    return NContainer(
      clipBehavior: Clip.antiAlias,
      decoration: (colors) => BoxDecoration(
        color: bg.resolve(colors),
        borderRadius: BorderRadius.circular(_radius.multipliedRadius),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withOpacityExt(0.16),
            blurRadius: 12.0,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -60,
            right: -60,
            child: NContainer(
              width: 220.0,
              height: 220.0,
              decoration: (colors) => BoxDecoration(
                shape: BoxShape.circle,
                color: CurrentColor.inst.currentColorScheme.withOpacityExt(0.10),
              ),
            ),
          ),
          Positioned(
            bottom: -80,
            left: -40,
            child: NContainer(
              width: 200.0,
              height: 200.0,
              decoration: (colors) => BoxDecoration(
                shape: BoxShape.circle,
                color: CurrentColor.inst.currentColorScheme.withOpacityExt(0.07),
              ),
            ),
          ),
          if (clipContent)
            Positioned.fill(
              child: NBuilder(
                builder: (context, colors) => NamidaEndEdgeFeather(
                  axis: Axis.vertical,
                  extent: _bottomFeatherExtent,
                  color: bg.resolve(colors),
                  child: content,
                ),
              ),
            )
          else
            content,
          Positioned(
            left: 12.0,
            right: 12.0,
            bottom: 12.0,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (actions != null)
                    _CardActionsPill(
                      cardColor: bg,
                      child: actions,
                    ),
                  const Spacer(),
                  _YearTicket(
                    storyYear: storyYear,
                    cardColor: bg,
                    isTorn: isTicketTorn,
                    onPeeled: onTicketPeeled,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget build(
    BuildContext context,
    _StoryYear storyYear, {
    required Animation<double>? autoScrollProgress,
    required bool isTicketTorn,
    required VoidCallback? onTicketPeeled,
    required Widget actions,
  }) {
    final style = _style(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0).add(const EdgeInsetsGeometry.only(top: 8.0)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480.0),
          child: RepaintBoundary(
            key: key,
            child: _card(
              context,
              storyYear,
              clipContent: true,
              isTicketTorn: isTicketTorn,
              onTicketPeeled: onTicketPeeled,
              actions: actions,
              content: LayoutBuilder(
                builder: (context, constraints) => SmoothSingleChildScrollView(
                  padding: _contentPadding,
                  child: _SlideAutoScroll(
                    progress: autoScrollProgress,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight - _contentPadding.vertical),
                      child: builder(context, style),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// full height, nothing scrolls, so the whole page fits in one image.
  Widget buildForExport(BuildContext context, _StoryYear storyYear, double width, GlobalKey exportKey) {
    final style = _style(context);
    return SizedBox(
      width: width,
      child: RepaintBoundary(
        key: exportKey,
        child: _card(
          context,
          storyYear,
          clipContent: false,
          isTicketTorn: false,
          onTicketPeeled: null,
          actions: null,
          content: Padding(
            padding: _contentPadding,
            child: builder(context, style),
          ),
        ),
      ),
    );
  }
}

class _BigStat extends StatelessWidget {
  final String value;
  final String label;
  final _StoryStyle style;

  const _BigStat({required this.value, required this.label, required this.style});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: style.bigValue,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          label,
          style: style.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _MonthCell extends StatelessWidget {
  final String label;
  final double size;
  final double height;
  final int? count;
  final String? title;
  final Widget? child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _MonthCell({
    required this.label,
    required this.size,
    required this.height,
    required this.count,
    required this.title,
    required this.child,
    required this.onTap,
    this.onLongPress,
  });

  const _MonthCell.empty({
    required this.label,
    required this.size,
    required this.height,
  }) : count = null,
       title = null,
       child = null,
       onTap = null,
       onLongPress = null;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        NamidaInkWell(
          borderRadius: 10.0,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Stack(
            children: [
              child ??
                  NContainer(
                    width: size,
                    height: height,
                    decoration: (colors) => BoxDecoration(
                      color: colors.onSurface.withOpacityExt(0.06),
                      borderRadius: BorderRadius.circular(10.0.multipliedRadius),
                    ),
                  ),
              Positioned(
                top: 4.0,
                left: 4.0,
                child: NContainer(
                  padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
                  decoration: (colors) => BoxDecoration(
                    color: colors.scaffold.withOpacityExt(0.85),
                    borderRadius: BorderRadius.circular(6.0.multipliedRadius),
                  ),
                  child: NamidaText(
                    label,
                    style: const NText(.small, size: .s10p5, weight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4.0),
        NamidaText(
          title ?? label,
          style: const NText(.small, size: .s11, weight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (count != null)
          NamidaText(
            count!.formatDecimal(),
            style: const NText(.small, size: .s10),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

typedef _YearStatsCallback<E> = Future<HistoryStatsSnapshot<E>> Function(DateRange range, {int? monthlyTopYear});
