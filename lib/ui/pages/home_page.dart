// ignore_for_file: unused_element, unused_element_parameter

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:history_manager/history_manager.dart';
import 'package:playlist_manager/playlist_manager.dart';

import 'package:namida/base/generator_base.dart';
import 'package:namida/base/loading_items_delay.dart';
import 'package:namida/base/pull_to_refresh.dart';
import 'package:namida/class/color_m.dart';
import 'package:namida/class/queue.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/generators_controller.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/pinned_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/screenshots_driver.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/smart_playlists/smart_playlists_controller.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/controller/time_ago_controller.dart';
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
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/general_popup_dialog.dart';
import 'package:namida/ui/pages/queues_page.dart';
import 'package:namida/ui/pages/subpages/smart_playlist_tracks_subpage.dart';
import 'package:namida/ui/pages/subpages/your_year_page.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/creative_animations.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/library/album_card.dart';
import 'package:namida/ui/widgets/library/artist_card.dart';
import 'package:namida/ui/widgets/library/multi_artwork_container.dart';
import 'package:namida/ui/widgets/library/queue_card.dart';
import 'package:namida/ui/widgets/library/track_tile.dart';
import 'package:namida/ui/widgets/reorderable_active_items_list.dart';
import 'package:namida/ui/widgets/stats.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';
import 'package:namida/youtube/controller/yt_generators_controller.dart';
import 'package:namida/youtube/pages/yt_playlist_subpage.dart';
import 'package:namida/youtube/widgets/yt_history_video_card.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

final int _lowestDateMSSEToDisplay = DateTime(1980).millisecondsSinceEpoch + 1;

class HomePageLocal extends StatefulWidget with NamidaRouteWidget {
  const HomePageLocal({super.key});

  @override
  RouteType get route => RouteType.PAGE_Home;

  @override
  State<HomePageLocal> createState() => _TracksHomePageState();
}

class YTHomePageLocal extends StatefulWidget with NamidaRouteWidget {
  const YTHomePageLocal({super.key});

  @override
  RouteType get route => RouteType.YOUTUBE_HOME_LOCAL;

  @override
  State<YTHomePageLocal> createState() => _YoutubeHomePageState();
}

class HomePageRefresher {
  HomePageRefresher._();

  static final _requests = 0.obs;
  static void requestRefresh() => _requests.refresh();
}

abstract class _HomePageStateBase<T extends ItemWithDate, E, S extends StatefulWidget> extends State<S> with TickerProviderStateMixin, PullToRefreshMixin {
  bool get isStatsTypeYT;
  LibraryTab get libraryTab;

  HistoryManager<T, E> get historyManager;
  NamidaGeneratorBase<T, E> get generator;

  RxBaseCore<List<HomePageItems>> get homePageItemsRx;
  List<HomePageItems> get supportedHomePageItems;
  int get minimumActiveHomePageItems;
  void saveHomePageItems(List<HomePageItems> activeItems);

  List<E> getAllItemsInLibrary();

  List<E>? getRecentlyAddedItems();

  E? getCurrentPlayingItem();
  String? getItemTitle(E item);
  int getItemDateAdded(E item);
  bool isItemFavourite(E item);
  int getItemRating(E item);
  List<E> getFavouritesSample(int count);

  void removeInvalidMixesItems(List<MapEntry<String, List<E>>> mixes) {}

  Future<void> fillExtraLists(DateTime timeNow) async {}
  void onTopRecentsUpdated() {}
  void emptyExtraLists() {}

  Widget buildRecentListensSliver(BuildContext context, HomePageItems element);
  Widget buildTopRecentListensSliver(BuildContext context, HomePageItems element, Widget daysChips);
  Widget buildLostMemoriesSliver(BuildContext context, HomePageItems element, String subtitle, Widget yearsChips);
  Widget buildMixesCard(BuildContext context, int index, MapEntry<String, List<E>>? entry);
  Widget buildOtherSectionSliver(BuildContext context, HomePageItems element);

  final _shimmerList = List.filled(20, null, growable: true);
  late bool _isLoading;
  int _fillGeneration = 0;

  List<E>? _recentlyAddedFull;
  final _recentlyAdded = <E>[];
  final _randomItems = <E>[];
  final _recentListened = <T>[];
  var _topRecentListened = <MapEntry<E, List<int>>>[];
  var _sameTimeYearAgo = <MapEntry<E, List<int>>>[];

  final _mixes = <MapEntry<String, List<E>>>[];

  int? _yourYearSuggestion;

  var _lostMemoriesYears = <int>[];
  final _topRecentsDaysList = List<int>.generate(21, (index) => index == 0 ? 1 : index * 3);

  int currentYearLostMemories = 0;
  DateRange? currentYearLostMemoriesDateRange;
  int currentTopRecentsDaysAgo = 0;
  late final ScrollController _scrollController;
  late final ScrollController _lostMemoriesScrollController;
  late final ScrollController _topRecentsScrollController;

  List<E>? _allItemsInLibraryCached;
  List<E> get _allItemsInLibrary => _allItemsInLibraryCached ??= getAllItemsInLibrary();

  @override
  void initState() {
    super.initState();
    _scrollController = NamidaScrollController.create();
    _lostMemoriesScrollController = NamidaScrollController.create();
    _topRecentsScrollController = NamidaScrollController.create();
    ScrollSearchController.inst.registerPageScrollController(libraryTab, _scrollController);
    HomePageRefresher._requests.addListener(_refreshAll);
    _fillLists();
  }

  @override
  void dispose() {
    HomePageRefresher._requests.removeListener(_refreshAll);
    _emptyAll();
    ScrollSearchController.inst.unregisterPageScrollController(libraryTab, _scrollController);
    _scrollController.dispose();
    _lostMemoriesScrollController.dispose();
    _topRecentsScrollController.dispose();
    super.dispose();
  }

  void _refreshAll() {
    _emptyAll();
    _fillLists();
  }

  void _emptyAll() {
    _allItemsInLibraryCached = null;
    _recentlyAddedFull?.clear();
    _recentlyAdded.clear();
    _randomItems.clear();
    _recentListened.clear();
    _topRecentListened.clear();
    _sameTimeYearAgo.clear();
    _mixes.clear();
    emptyExtraLists();
  }

  /// lets the frame render between the heavy phases below, all of this runs on the main isolate
  /// right as the home tab is being built.
  static Future<void> _yieldFrame() => Future.delayed(Duration.zero);

  void _fillLists() async {
    final generation = ++_fillGeneration;
    try {
      await _fillListsOrThrow(generation);
    } catch (e, st) {
      logger.error('Error filling home lists', e: e, st: st);
      if (generation != _fillGeneration) return;
      // -- all or nothing, a half filled home looks broken
      _emptyAll();
      _isLoading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _fillListsOrThrow(int generation) async {
    final historyManager = this.historyManager;
    if (historyManager.isHistoryLoaded) {
      _isLoading = false;
    } else {
      _isLoading = true;
      await historyManager.waitForHistoryAndMostPlayedLoad;
      if (generation != _fillGeneration) return;
    }

    final timeNow = DateTime.now();

    // -- Recently Added --
    final allRecentlyAddedItems = getRecentlyAddedItems();
    if (allRecentlyAddedItems != null) {
      _recentlyAddedFull = allRecentlyAddedItems;
      _recentlyAdded.addAll(allRecentlyAddedItems.take(40));
    }

    // -- Recent Listens --
    if (_recentListened.isEmpty) {
      _recentListened.addAll(
        generator.generateItemsFromHistoryDates(DateTime(timeNow.year, timeNow.month, timeNow.day - 3), timeNow, sortByListensInRangeIfRequired: false).take(40),
      );
    }

    // -- Top Recents --
    if (_topRecentListened.isEmpty) {
      _updateTopRecents(3);
    }

    final historyYears = historyManager.getHistoryYears();
    final yearInReviewPre = StatsController.yearInReviewToShow();
    _yourYearSuggestion = historyYears.contains(yearInReviewPre) ? yearInReviewPre : null;

    // -- Lost Memories --
    _lostMemoriesYears = historyYears..remove(timeNow.year);
    final oldestYear = _lostMemoriesYears.lastOrNull ?? 0;

    final minusYearClamped = (timeNow.year - 1).withMinimum(oldestYear);

    _updateSameTimeNYearsAgo(timeNow, minusYearClamped);

    await fillExtraLists(timeNow);
    if (generation != _fillGeneration) return;

    // ==== Mixes ====
    if (_mixes.isEmpty) {
      await _yieldFrame();
      if (generation != _fillGeneration) return;
      final topTracksMapListens = historyManager.topTracksMapListens.value;

      // -- each mix draws on its own, one mix's picks don't move another's
      final newRandom = kScreenshotsMode ? ScreenshotsDriver.inst.newMixesRandom : math.Random.new;

      // -- Random --
      if (_randomItems.isEmpty) _randomItems.addAll(NamidaGeneratorBase.getRandomItems(_allItemsInLibrary, min: 25, max: 26, random: newRandom()));

      // -- averaged over what actually exists (previously hardcoded 20)
      int topListensTotal = 0;
      int topListensEntries = 0;
      for (final listens in topTracksMapListens.values.take(20)) {
        topListensTotal += listens.length;
        topListensEntries++;
      }
      final avgTopListensCount = topListensEntries == 0 ? 0 : topListensTotal ~/ topListensEntries;
      final topListensRatio = LogScaledRatio(avgTopListensCount);
      final timeNowMSSE = timeNow.millisecondsSinceEpoch;
      final int within1MonthsDaysMSSE = timeNow.subtract(const Duration(days: 30 * 1)).millisecondsSinceEpoch;
      // final int within3MonthsDaysMSSE = timeNow.subtract(const Duration(days: 30 * 3)).millisecondsSinceEpoch;
      // final int within6MonthsDaysMSSE = timeNow.subtract(const Duration(days: 30 * 6)).millisecondsSinceEpoch;
      final int within12MonthsDaysMSSE = timeNow.subtract(const Duration(days: 30 * 12)).millisecondsSinceEpoch;
      await _yieldFrame();
      if (generation != _fillGeneration) return;
      final lostPartners = avgTopListensCount <= 0
          ? <E>[] // -- not enough history for the percentages below to mean anything
          : _allItemsInLibrary.getRandomSampleWhere(100, (item) {
              final listens = topTracksMapListens[item];
              if (listens == null) return false;

              // -- old tiers, each one implied the last one (>= 0.50 && 1 month) so only that one ever decided
              // X -- if log listens ratio >= p and there is no listen in the last n days
              // X -- ex: log(1+50)/log(1+100) = 0.85 >= 0.80 && no listens within 6 months (where 100 is avg top listens)
              // if (listens.isNotEmpty) {
              //   final lastListen = listens.last;
              //   final listensRatio = topListensRatio.of(listens.length);
              //   return switch (listensRatio) {
              //     >= 0.95 when within12MonthsDaysMSSE > lastListen => true,
              //     >= 0.80 when within6MonthsDaysMSSE > lastListen => true,
              //     >= 0.65 when within3MonthsDaysMSSE > lastListen => true,
              //     >= 0.50 when within1MonthsDaysMSSE > lastListen => true,
              //     _ => false,
              //   };
              // }

              final listensCount = listens.length;
              if (listensCount < 3) return false; // too few to know its usual pace
              if (topListensRatio.of(listensCount) < 0.50) return false; // not loved enough

              // -- lost if it got at most 1 listen within its last 4 usual gaps (kept between 1 and 12 months)
              final usualGapMS = (listens.last - listens.first) ~/ (listensCount - 1);
              final windowStartMSSE = (timeNowMSSE - usualGapMS * 4).clampInt(within12MonthsDaysMSSE, within1MonthsDaysMSSE);
              int listensInWindow = 0;
              for (int i = listensCount - 1; i >= 0; i--) {
                if (listens[i] < windowStartMSSE) break;
                listensInWindow++;
                if (listensInWindow > 1) return false;
              }
              return true;
            }, newRandom());

      await _yieldFrame();
      if (generation != _fillGeneration) return;
      bool isItemLiked(E item) => isItemFavourite(item) || getItemRating(item) >= 60;

      final int mostRecentAdded7DaysMSSE = timeNow.subtract(const Duration(days: 7)).millisecondsSinceEpoch;
      final int mostRecentListened14DaysMSSE = timeNow.subtract(const Duration(days: 14)).millisecondsSinceEpoch;
      final underrated = _allItemsInLibrary.getRandomSampleWhere(100, (item) {
        final listens = topTracksMapListens[item];
        if (listens == null || listens.isEmpty) return false; // never listened, not underrated
        if (listens.last > mostRecentListened14DaysMSSE) return false; // recently listened
        final listensCount = listens.length;
        if (topListensRatio.of(listensCount) >= 0.50) return false; // alr listened enough
        if (listensCount < 3 && !isItemLiked(item)) return false; // barely heard, thats discover
        if (getItemDateAdded(item) > mostRecentAdded7DaysMSSE) return false; // its very recently added
        return true;
      }, newRandom());
      underrated.sortBy((item) => topTracksMapListens[item]?.last ?? 0);

      // -- never or barely listened items, liked ones go to underrated
      final discover = _allItemsInLibrary.getRandomSampleWhere(100, (item) {
        final listens = topTracksMapListens[item];
        if (listens != null && listens.length > 2) return false;
        return !isItemLiked(item);
      }, newRandom());

      await _yieldFrame();
      if (generation != _fillGeneration) return;
      // -- supermacy
      final ct = getCurrentPlayingItem();
      final maxCount = settings.queueInsertion.value[QueueInsertionType.algorithm]?.numberOfTracks.withMinimum(10) ?? 50;
      MapEntry<String, List<E>>? supremacyEntry;
      if (ct != null) {
        final sameAsCurrent = generator.generateRecommendedItemsFor(ct, historyManager.mainItemToSubItem).take(maxCount);
        if (sameAsCurrent.isNotEmpty) {
          final supremacy = [ct, ...sameAsCurrent];
          final currentItemTitle = getItemTitle(ct);
          supremacyEntry = MapEntry(currentItemTitle == null || currentItemTitle.isEmpty ? lang.supremacy : '"$currentItemTitle" ${lang.supremacy}', supremacy);
        }
      }

      await _yieldFrame();
      if (generation != _fillGeneration) return;
      final nowAgoTime = kScreenshotsMode ? ScreenshotsDriver.inst.nowAgoTime(timeNow) : timeNow;
      final nowAgo = NamidaGeneratorBase.getItemsAroundTimeOfDay(topTracksMapListens.entriesSortedByValue, nowAgoTime, count: 100, random: newRandom());

      final favsSample = getFavouritesSample(25);
      final topRecentListenedKeys = _topRecentListened.map((e) => e.key).toList();

      final recentTopSortedByTotalListens = List<E>.from(topRecentListenedKeys)..sortByReverse((e) => topTracksMapListens[e]?.length ?? 0);
      final recent30Items = historyManager.historyTracks.take(30).map(historyManager.mainItemToSubItem).toList();

      final topRecentListenedExpanded = historyManager.getMostListensInTimeRange(
        mptr: MostPlayedTimeRange.custom,
        customDate: DateRange(
          oldest: timeNow.subtract(const Duration(days: 14)),
          newest: timeNow,
        ),
        isStartOfDay: false,
        mainItemToSubItem: historyManager.mainItemToSubItem,
      );
      recent30Items.sortByReverse((item) => topRecentListenedExpanded[item]?.length ?? 0);

      final sameTimeAyearAgo = historyManager
          .getMostListensInTimeRange(
            mptr: MostPlayedTimeRange.custom,
            customDate: DateRange.wholeDays(
              oldest: DateTime(timeNow.year - 1, timeNow.month, timeNow.day - 9),
              newest: DateTime(timeNow.year - 1, timeNow.month, timeNow.day + 9),
            ),
            isStartOfDay: false,
            mainItemToSubItem: historyManager.mainItemToSubItem,
          )
          .keysSortedByValue
          .take(40);

      final recommendedMixItems = <E>{
        // -- top recents, sorted by total listens
        ...recentTopSortedByTotalListens,

        // -- top recents, but only from favourites
        ...topRecentListenedKeys.where(isItemFavourite),

        // -- recents, sorted by listens count in a wider recent date range
        ...recent30Items,

        // -- top items in the same time, a year ago
        ...sameTimeAyearAgo,
      }.toList();
      recommendedMixItems.shuffle(newRandom());
      if (kScreenshotsMode) ScreenshotsDriver.inst.pinRecommendedFirst(recommendedMixItems, getItemTitle, _allItemsInLibrary);

      _mixes.addAll([
        MapEntry(lang.newTracksRecommended, recommendedMixItems),
        ?supremacyEntry,
        MapEntry(lang.topRecents, topRecentListenedKeys),
        MapEntry(lang.nowAgo, nowAgo),
        MapEntry(lang.lostPartners, lostPartners),
        MapEntry(lang.underrated, underrated),
        MapEntry(lang.discover, discover),
        MapEntry(lang.favourites, favsSample),
        MapEntry(lang.randomPicks, _randomItems),
      ]);

      // -- if any one is empty, remove it and add it to the end
      List<MapEntry<String, List<E>>>? emptyOnes;
      _mixes.removeWhere(
        (m) {
          if (m.value.isEmpty) {
            emptyOnes ??= [];
            emptyOnes!.add(m);
            return true;
          }
          return false;
        },
      );
      if (emptyOnes != null) _mixes.addAll(emptyOnes!);
    }

    removeInvalidMixesItems(_mixes);

    _isLoading = false;

    if (mounted) setState(() {});
  }

  void _updateSameTimeNYearsAgo(DateTime timeNow, int year) {
    final dateRange = DateRange.wholeDays(
      oldest: DateTime(year, timeNow.month, timeNow.day - 5),
      newest: DateTime(year, timeNow.month, timeNow.day + 5),
    );
    currentYearLostMemories = year;
    currentYearLostMemoriesDateRange = dateRange;
    final sortedMap = historyManager.getMostListensInTimeRange(
      mptr: MostPlayedTimeRange.custom,
      customDate: dateRange,
      isStartOfDay: false,
      mainItemToSubItem: historyManager.mainItemToSubItem,
    );
    _sameTimeYearAgo = sortedMap.entriesSortedByValue.toList();
    if (_lostMemoriesScrollController.hasClients) _lostMemoriesScrollController.jumpTo(0);
  }

  DateRange _getDateRangeFromNow(int days) {
    final end = DateTime.now();
    final start = end.subtract(Duration(days: days));
    return DateRange(oldest: start, newest: end);
  }

  void _updateTopRecents(int days) {
    final sortedMap = historyManager.getMostListensInTimeRange(
      mptr: MostPlayedTimeRange.custom,
      customDate: _getDateRangeFromNow(days),
      isStartOfDay: false,
      mainItemToSubItem: historyManager.mainItemToSubItem,
    );
    currentTopRecentsDaysAgo = days;
    _topRecentListened = sortedMap.entriesSortedByValue.toList();
    onTopRecentsUpdated();
    if (_topRecentsScrollController.hasClients) _topRecentsScrollController.jumpTo(0);
  }

  List<Item?> _listOrShimmer<Item>(List<Item> listy) {
    return _isLoading ? _shimmerList : listy;
  }

  void showReorderHomeItemsDialog() async {
    final mainListController = NamidaScrollController.create();

    await NamidaNavigator.inst.navigateDialog(
      scale: 1.0,
      onDisposing: () {
        mainListController.dispose();
      },
      dialog: CustomBlurryDialog(
        title: "${lang.configure} (${lang.reorderable})",
        actions: const [DoneButton()],
        child: SizedBox(
          width: namida.width,
          height: namida.height * 0.5,
          child: NamidaReorderableActiveItemsList(
            items: supportedHomePageItems,
            activeItems: homePageItemsRx.value,
            toText: (item) => item.toText(),
            toIcon: (item) => item.toMainIcon(),
            toSecondaryIcon: (item) => item.toIcon(),
            minimumItems: minimumActiveHomePageItems,
            onChanged: saveHomePageItems,
          ),
        ),
      ),
    );
  }

  Widget _buildTopRecentsDaysChips(BuildContext context) {
    return SizedBox(
      height: 32.0,
      width: context.width,
      child: SmoothSingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.only(top: 4.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: _topRecentsDaysList
                .map(
                  (daysAgo) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.0),
                    child: TapDetector(
                      onTap: () {
                        _updateTopRecents(daysAgo);
                        if (mounted) setState(() {});
                      },
                      child: _HomePageChip(
                        text: lang.countDays(count: daysAgo),
                        isSelected: currentTopRecentsDaysAgo == daysAgo,
                      ),
                    ),
                  ),
                )
                .toFixedList(),
          ),
        ),
      ),
    );
  }

  Widget _buildLostMemoriesYearsChips(BuildContext context) {
    return SizedBox(
      height: 32.0,
      width: context.width,
      child: SmoothSingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.only(top: 4.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: _lostMemoriesYears
                .map(
                  (e) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.0),
                    child: TapDetector(
                      onTap: () {
                        _updateSameTimeNYearsAgo(DateTime.now(), e);
                        if (mounted) setState(() {});
                      },
                      child: _HomePageChip(
                        text: '$e',
                        isSelected: currentYearLostMemories == e,
                      ),
                    ),
                  ),
                )
                .toFixedList(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BackgroundWrapper(
      child: Listener(
        onPointerMove: (event) {
          onPointerMove(_scrollController, event);
        },
        onPointerUp: (event) {
          onRefresh(_refreshAll);
        },
        onPointerCancel: (event) => onVerticalDragFinish(),
        child: NamidaScrollbar(
          controller: _scrollController,
          child: Stack(
            children: [
              ShimmerWrapper(
                shimmerDurationMS: 550,
                shimmerDelayMS: 250,
                shimmerEnabled: _isLoading,
                child: AnimationLimiter(
                  child: ObxO(
                    rx: homePageItemsRx,
                    builder: (context, homePageItems) => SmoothCustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        const SliverPadding(padding: EdgeInsets.only(bottom: 12.0)),
                        SliverPadding(
                          padding: const EdgeInsets.all(24.0),
                          sliver: SliverToBoxAdapter(
                            child: Row(
                              children: [
                                const Expanded(
                                  child: NamidaText(
                                    'Namida',
                                    style: NText(.large, size: .s32),
                                  ),
                                ),
                                NamidaIconButton(
                                  icon: Broken.chart_21,
                                  tooltip: () => lang.stats,
                                  onPressed: StatsPage(isYoutube: isStatsTypeYT).navigate,
                                ),
                                NamidaIconButton(
                                  icon: Broken.setting_4,
                                  tooltip: () => lang.configure,
                                  onPressed: showReorderHomeItemsDialog,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_yourYearSuggestion != null)
                          SliverToBoxAdapter(
                            child: _YourYearBanner(
                              year: _yourYearSuggestion!,
                              isYoutube: isStatsTypeYT,
                            ),
                          ),
                        ...homePageItems
                            .map(
                              (element) {
                                switch (element) {
                                  case HomePageItems.mixes:
                                    return SliverToBoxAdapter(
                                      child: _HorizontalList(
                                        homepageItem: element,
                                        isLoading: _isLoading,
                                        icon: element.toMainIcon(),
                                        title: element.toText(),
                                        height: 186.0 + 12.0 + 2.0,
                                        itemCount: _isLoading ? _shimmerList.length : _mixes.length,
                                        itemExtent: 240.0,
                                        itemBuilder: (context, index) {
                                          final entry = _isLoading ? null : _mixes[index];
                                          return buildMixesCard(context, index, entry);
                                        },
                                      ),
                                    );

                                  case HomePageItems.recentListens:
                                    return buildRecentListensSliver(context, element);

                                  case HomePageItems.topRecentListens:
                                    return buildTopRecentListensSliver(context, element, _buildTopRecentsDaysChips(context));

                                  case HomePageItems.lostMemories:
                                    final subtitle = lang.lostMemoriesSubtitle(number: currentYearLostMemories == 0 ? 0 : DateTime.now().year - currentYearLostMemories);
                                    return buildLostMemoriesSliver(context, element, subtitle, _buildLostMemoriesYearsChips(context));

                                  case HomePageItems.recentQueues:
                                  case HomePageItems.recentlyAdded:
                                  case HomePageItems.recentlyAddedAlbums:
                                  case HomePageItems.recentAlbums:
                                  case HomePageItems.recentArtists:
                                  case HomePageItems.topRecentAlbums:
                                  case HomePageItems.topRecentArtists:
                                  case HomePageItems.forgottenAlbums:
                                  case HomePageItems.pinned:
                                    return buildOtherSectionSliver(context, element);
                                }
                              },
                            )
                            .addSeparators(
                              separator: const SliverPadding(padding: EdgeInsets.only(bottom: 12.0)),
                            ),
                        kBottomPaddingWidgetSliver,
                      ],
                    ),
                  ),
                ),
              ),
              pullToRefreshWidget,
            ],
          ),
        ),
      ),
    );
  }
}

class _TracksHomePageState extends _HomePageStateBase<TrackWithDate, Track, HomePageLocal> {
  @override
  bool get isStatsTypeYT => false;

  @override
  LibraryTab get libraryTab => LibraryTab.home;

  @override
  HistoryManager<TrackWithDate, Track> get historyManager => HistoryController.inst;

  @override
  NamidaGeneratorBase<TrackWithDate, Track> get generator => NamidaGenerator.inst;

  @override
  RxBaseCore<List<HomePageItems>> get homePageItemsRx => settings.homePageItems;

  @override
  List<HomePageItems> get supportedHomePageItems => HomePageItems.values;

  @override
  int get minimumActiveHomePageItems => 3;

  @override
  void saveHomePageItems(List<HomePageItems> activeItems) {
    if (historyManager.isHistoryLoaded) _fillAlbumsSections(activeItems, DateTime.now());
    settings.homePageItems.replace(activeItems);
  }

  @override
  List<Track> getAllItemsInLibrary() => allTracksInLibrary;

  @override
  List<Track>? getRecentlyAddedItems() => Indexer.inst.recentlyAddedTracksSorted();

  @override
  Track? getCurrentPlayingItem() => Player.inst.currentTrack?.track;

  @override
  String? getItemTitle(Track item) => item.title;

  @override
  int getItemDateAdded(Track item) => item.dateAdded;

  @override
  bool isItemFavourite(Track item) => PlaylistController.inst.favouritesPlaylist.isSubItemFavourite(item);

  @override
  int getItemRating(Track item) => item.effectiveRating;

  @override
  List<Track> getFavouritesSample(int count) => PlaylistController.inst.favouritesPlaylist.value.tracks.getRandomSample(count).tracks.toList();

  @override
  void removeInvalidMixesItems(List<MapEntry<String, List<Track>>> mixes) {
    for (final m in mixes) {
      m.value.removeWhere((tr) => !tr.hasInfoInLibrary());
    }
  }

  final _recentAlbums = <AlbumIdentifierWrapper>[];
  final _recentArtists = <String>[];
  final _topRecentAlbums = <AlbumIdentifierWrapper, int>{};
  final _topRecentArtists = <String, int>{};

  Map<AlbumIdentifierWrapper, int>? _recentlyAddedAlbumsDateAdded;
  Map<AlbumIdentifierWrapper, int>? _forgottenAlbumsLastListen;

  static const _kAlbumsSectionMaxCount = 25;

  var _recentsItemsList = <Queue>[];
  QueueSourceEnum? currentRecentsSourceType = QueueSourceEnum.playlist;
  late final ScrollController _recentsScrollController;

  @override
  void initState() {
    _recentsScrollController = NamidaScrollController.create();
    super.initState();
  }

  @override
  void dispose() {
    _recentsScrollController.dispose();
    super.dispose();
  }

  @override
  void emptyExtraLists() {
    _recentAlbums.clear();
    _recentArtists.clear();
    _topRecentAlbums.clear();
    _topRecentArtists.clear();
    _recentlyAddedAlbumsDateAdded = null;
    _forgottenAlbumsLastListen = null;
  }

  @override
  Future<void> fillExtraLists(DateTime timeNow) async {
    _updateCurrentRecentsSourceTypeAndSetState(currentRecentsSourceType);

    // -- Recent Albums --
    if (_recentAlbums.isEmpty) _recentAlbums.addAll(_recentListened.mappedUniquedList((e) => e.track.albumsIdentifiersModified).take(25));

    // -- Recent Artists --
    if (_recentArtists.isEmpty) {
      const maxCount = 25;
      final addedLowercase = <String>{};
      artistsLoop:
      for (final e in _recentListened) {
        for (final artist in e.track.artistsList) {
          if (addedLowercase.add(artist.toLowerCase())) {
            _recentArtists.add(artist);
            if (_recentArtists.length >= maxCount) break artistsLoop;
          }
        }
      }
    }

    _fillAlbumsSections(homePageItemsRx.value, timeNow);
  }

  void _fillAlbumsSections(List<HomePageItems> activeItems, DateTime timeNow) {
    if (_recentlyAddedAlbumsDateAdded == null && activeItems.contains(HomePageItems.recentlyAddedAlbums)) {
      _recentlyAddedAlbumsDateAdded = _computeRecentlyAddedAlbums();
    }
    if (_forgottenAlbumsLastListen == null && activeItems.contains(HomePageItems.forgottenAlbums)) {
      _forgottenAlbumsLastListen = _computeForgottenAlbums(timeNow);
    }
  }

  Map<AlbumIdentifierWrapper, int> _computeRecentlyAddedAlbums() {
    final albumsDateAdded = <MapEntry<AlbumIdentifierWrapper, int>>[];
    for (final e in Indexer.inst.mainMapAlbums.value.entries) {
      final dateAdded = e.value.getDateAddedEffective();
      if (dateAdded != null) albumsDateAdded.add(MapEntry(e.key, dateAdded));
    }
    albumsDateAdded.sortByReverse((e) => e.value);
    return Map.fromEntries(albumsDateAdded.take(_kAlbumsSectionMaxCount));
  }

  Map<AlbumIdentifierWrapper, int> _computeForgottenAlbums(DateTime timeNow) {
    final topTracksMapListens = historyManager.topTracksMapListens.value;
    final albumsListens = <_AlbumListens>[];
    for (final e in Indexer.inst.mainMapAlbums.value.entries) {
      int listensCount = 0;
      int listenedTracksCount = 0;
      int lastListen = 0;
      for (final tr in e.value) {
        final listens = topTracksMapListens[tr];
        if (listens == null || listens.isEmpty) continue;
        listensCount += listens.length;
        listenedTracksCount++;
        final trackLastListen = listens.last;
        if (trackLastListen > lastListen) lastListen = trackLastListen;
      }
      if (listenedTracksCount < 2) continue;
      albumsListens.add((album: e.key, listensCount: listensCount, lastListen: lastListen));
    }

    final forgottenAlbums = <AlbumIdentifierWrapper, int>{};
    if (albumsListens.isEmpty) return forgottenAlbums;
    albumsListens.sortByReverse((e) => e.listensCount);

    int topListensTotal = 0;
    int topListensEntries = 0;
    for (final e in albumsListens.take(20)) {
      topListensTotal += e.listensCount;
      topListensEntries++;
    }
    final topListensRatio = LogScaledRatio(topListensTotal ~/ topListensEntries);
    final forgottenBeforeMSSE = timeNow.subtract(const Duration(days: 30 * 3)).millisecondsSinceEpoch;

    for (final e in albumsListens) {
      if (topListensRatio.of(e.listensCount) < 0.50) break; // not loved enough, nor the rest
      if (e.lastListen > forgottenBeforeMSSE) continue;
      forgottenAlbums[e.album] = e.lastListen;
      if (forgottenAlbums.length >= _kAlbumsSectionMaxCount) break;
    }
    return forgottenAlbums;
  }

  static String? _dateFromNowOf(int? dateMSSE) {
    if (dateMSSE == null) return null;
    return TimeAgoController.dateMSSEFromNow(dateMSSE, long: false);
  }

  @override
  void onTopRecentsUpdated() {
    _topRecentAlbums.clear();
    _topRecentArtists.clear();
    for (var e in _topRecentListened) {
      final listensCount = e.value.length;

      // -- Top Recent Albums --
      for (var identifier in e.key.albumsIdentifiersModified) {
        _topRecentAlbums.update(identifier, (value) => value + listensCount, ifAbsent: () => listensCount);
      }

      // -- Top Recent Artists --
      for (var e in e.key.artistsList) {
        _topRecentArtists.update(e, (value) => value + listensCount, ifAbsent: () => listensCount);
      }
    }
    _topRecentAlbums.sortByReverse((e) => e.value);
    _topRecentArtists.sortByReverse((e) => e.value);
  }

  Future<void> _updateCurrentRecentsSourceTypeAndSetState(QueueSourceEnum? type) async {
    await QueueController.inst.loadAllQueues();

    currentRecentsSourceType = type;

    final map = QueueController.inst.queuesMap.value;
    final keysSortedByLatest = map.keys.toList().reversed;
    final addedSources = <QueueSourceBase>{};
    final queuesToTake = <Queue>[];
    for (final k in keysSortedByLatest) {
      final q = map[k];
      if (q != null) {
        if (type == null || q.source.s == type) {
          if (addedSources.add(q.source)) {
            queuesToTake.add(q);
            if (queuesToTake.length >= 30) {
              break;
            }
          }
        }
      }
    }

    _recentsItemsList = queuesToTake;

    if (_recentsScrollController.hasClients) _recentsScrollController.jumpTo(0);

    if (mounted) setState(() {});
  }

  void _navigateToRecentlyListened() {
    final recentlyAdded = _recentlyAddedFull;
    if (recentlyAdded != null && recentlyAdded.isNotEmpty) {
      RecentlyAddedTracksPage(tracksSorted: recentlyAdded).navigate();
    }
  }

  void _navigateToRecentsPage() {
    const QueuesPage().navigate();
  }

  @override
  Widget buildMixesCard(BuildContext context, int index, MapEntry<String, List<Track>>? entry) {
    return _MixesCard(
      key: entry == null ? const Key("") : Key("${entry.key}_${entry.value.firstOrNull}"),
      title: entry?.key ?? '',
      width: 240.0,
      height: 186.0 + 12.0,
      index: index,
      dummyContainer: entry == null,
      tracks: entry?.value ?? [],
    );
  }

  @override
  Widget buildRecentListensSliver(BuildContext context, HomePageItems element) {
    return _TracksList(
      listId: 'recentListens',
      homepageItem: element,
      isLoading: _isLoading,
      icon: element.toMainIcon(),
      title: element.toText(),
      listy: _recentListened,
      onTap: NamidaOnTaps.inst.onHistoryPlaylistTap,
      topRightText: (track) {
        if (track?.trackWithDate == null) return null;
        return TimeAgoController.dateMSSEFromNow(track!.trackWithDate!.dateAdded, long: false);
      },
    );
  }

  @override
  Widget buildTopRecentListensSliver(BuildContext context, HomePageItems element, Widget daysChips) {
    return _TracksList(
      listId: 'topRecentListens',
      controller: _topRecentsScrollController,
      homepageItem: element,
      isLoading: _isLoading,
      icon: element.toMainIcon(),
      title: element.toText(),
      listy: const [],
      listWithListens: _topRecentListened,
      onTap: () {
        NamidaOnTaps.inst.onMostPlayedPlaylistTap(
          mptr: MostPlayedTimeRange.custom,
          dateCustom: _getDateRangeFromNow(currentTopRecentsDaysAgo),
        );
      },
      thirdWidget: daysChips,
    );
  }

  @override
  Widget buildLostMemoriesSliver(BuildContext context, HomePageItems element, String subtitle, Widget yearsChips) {
    return _TracksList(
      listId: 'lostMemories_$currentYearLostMemories',
      controller: _lostMemoriesScrollController,
      homepageItem: element,
      isLoading: _isLoading,
      icon: element.toMainIcon(),
      title: element.toText(),
      subtitle: subtitle,
      listy: const [],
      listWithListens: _sameTimeYearAgo,
      onTap: () {
        NamidaOnTaps.inst.onMostPlayedPlaylistTap(
          mptr: MostPlayedTimeRange.custom,
          dateCustom: currentYearLostMemoriesDateRange,
        );
      },
      thirdWidget: yearsChips,
    );
  }

  @override
  Widget buildOtherSectionSliver(BuildContext context, HomePageItems element) {
    switch (element) {
      case HomePageItems.recentlyAdded:
        return _TracksList(
          listId: 'recentlyAdded',
          queueSource: QueueSource.recentlyAdded,
          isLoading: _isLoading,
          homepageItem: element,
          icon: element.toMainIcon(),
          title: element.toText(),
          listy: _recentlyAdded,
          onTap: _navigateToRecentlyListened,
          topRightText: (track) {
            if (track == null) return null;
            final creationDate = track.track.dateAdded;
            if (creationDate > _lowestDateMSSEToDisplay) return TimeAgoController.dateMSSEFromNow(creationDate, long: false);
            return null;
          },
        );

      case HomePageItems.recentQueues:
        return SliverToBoxAdapter(
          child: _HorizontalList(
            isLoading: _isLoading,
            homepageItem: element,
            leading: StackedIcon(
              baseIcon: element.toMainIcon(),
              secondaryIcon: element.toIcon(),
            ),
            title: element.toText(),
            onTap: _navigateToRecentsPage,
            height: 150.0 + 12.0,
            thirdWidget: SizedBox(
              height: 32.0,
              width: context.width,
              child: SmoothSingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children:
                        [
                              QueueSourceEnum.playlist,
                              QueueSourceEnum.folder,
                              QueueSourceEnum.folderMusic,
                              QueueSourceEnum.folderVideos,
                              null,
                            ]
                            .map(
                              (sourceType) => Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2.0),
                                child: TapDetector(
                                  onTap: () {
                                    _updateCurrentRecentsSourceTypeAndSetState(sourceType);
                                  },
                                  child: _HomePageChip(
                                    text: sourceType?.toText() ?? lang.all,
                                    isSelected: currentRecentsSourceType == sourceType,
                                  ),
                                ),
                              ),
                            )
                            .toFixedList(),
                  ),
                ),
              ),
            ),
            itemCount: _recentsItemsList.length,
            itemExtent: 98.0 + 8.0,
            itemBuilder: (context, i) {
              final queue = _recentsItemsList[i];
              return QueueCard(
                queue: queue,
                hero: 'queue_${queue.date}',
                fullInfo: false,
                homepageItem: element,
                preferOpenOriginalSource: true,
                width: 106.0,
                height: 138.0,
              );
            },
          ),
        );

      case HomePageItems.recentlyAddedAlbums:
        final recentlyAddedAlbums = _recentlyAddedAlbumsDateAdded ?? const {};
        final keys = recentlyAddedAlbums.keys.toList();
        return _AlbumsList(
          isLoading: _isLoading,
          homepageItem: element,
          mainIcon: element.toMainIcon(),
          title: element.toText(),
          albums: _listOrShimmer(keys),
          extraInfo: (album) => _dateFromNowOf(recentlyAddedAlbums[album]),
        );

      case HomePageItems.recentAlbums:
        return _AlbumsList(
          isLoading: _isLoading,
          homepageItem: element,
          mainIcon: element.toMainIcon(),
          title: element.toText(),
          albums: _listOrShimmer(_recentAlbums),
          extraInfo: null,
        );

      case HomePageItems.topRecentAlbums:
        final keys = _topRecentAlbums.keys.toList();
        return _AlbumsList(
          isLoading: _isLoading,
          homepageItem: element,
          mainIcon: element.toMainIcon(),
          title: element.toText(),
          albums: _listOrShimmer(keys),
          extraInfo: (album) => "${_topRecentAlbums[album] ?? 0}",
        );

      case HomePageItems.forgottenAlbums:
        final forgottenAlbums = _forgottenAlbumsLastListen ?? const {};
        final keys = forgottenAlbums.keys.toList();
        return _AlbumsList(
          isLoading: _isLoading,
          homepageItem: element,
          mainIcon: element.toMainIcon(),
          title: element.toText(),
          albums: _listOrShimmer(keys),
          extraInfo: (album) => _dateFromNowOf(forgottenAlbums[album]),
        );

      case HomePageItems.recentArtists:
        return _ArtistsList(
          isLoading: _isLoading,
          homepageItem: element,
          mainIcon: element.toMainIcon(),
          title: element.toText(),
          artists: _listOrShimmer(_recentArtists),
          listens: null,
        );

      case HomePageItems.topRecentArtists:
        final keys = _topRecentArtists.keys.toList();
        return _ArtistsList(
          isLoading: _isLoading,
          homepageItem: element,
          mainIcon: element.toMainIcon(),
          title: element.toText(),
          artists: _listOrShimmer(keys),
          listens: (artist) => _topRecentArtists[artist] ?? 0,
        );

      case HomePageItems.pinned:
        return _PinnedItemsList(
          homepageItem: element,
        );

      case HomePageItems.mixes:
      case HomePageItems.recentListens:
      case HomePageItems.topRecentListens:
      case HomePageItems.lostMemories:
        return const SliverToBoxAdapter(child: SizedBox());
    }
  }
}

class _YoutubeHomePageState extends _HomePageStateBase<YoutubeID, String, YTHomePageLocal> {
  @override
  bool get isStatsTypeYT => true;

  @override
  LibraryTab get libraryTab => LibraryTab.ytHome;

  @override
  HistoryManager<YoutubeID, String> get historyManager => YoutubeHistoryController.inst;

  @override
  NamidaGeneratorBase<YoutubeID, String> get generator => NamidaYTGenerator.inst;

  static const _supportedItems = <HomePageItems>[
    HomePageItems.mixes,
    HomePageItems.recentListens,
    HomePageItems.topRecentListens,
    HomePageItems.lostMemories,
    HomePageItems.pinned,
  ];

  @override
  RxBaseCore<List<HomePageItems>> get homePageItemsRx => settings.youtube.ytHomePageItems;

  @override
  List<HomePageItems> get supportedHomePageItems => _supportedItems;

  @override
  int get minimumActiveHomePageItems => 2;

  @override
  void saveHomePageItems(List<HomePageItems> activeItems) {
    settings.youtube.ytHomePageItems.replace(activeItems);
  }

  @override
  List<String> getAllItemsInLibrary() => historyManager.topTracksMapListens.value.keysSortedByValue.toList();

  @override
  List<String>? getRecentlyAddedItems() => null;

  @override
  String? getCurrentPlayingItem() => Player.inst.currentVideo?.id;

  @override
  String? getItemTitle(String item) => YoutubeInfoController.utils.getVideoNameSync(item, checkFromStorage: false);

  @override
  int getItemDateAdded(String item) => historyManager.topTracksMapListens.value[item]?.firstOrNull ?? 0;

  @override
  bool isItemFavourite(String item) => YoutubePlaylistController.inst.favouritesPlaylist.isSubItemFavourite(item);

  // -- yt ratings are in a db, too slow to read for every item here
  @override
  int getItemRating(String item) => 0;

  @override
  List<String> getFavouritesSample(int count) => YoutubePlaylistController.inst.favouritesPlaylist.value.tracks.getRandomSample(count).map((e) => e.id).toList();

  static const _cardThumbHeight = 24.0 * 3.2;
  static const _cardThumbWidth = _cardThumbHeight * 16 / 9;
  static const _cardExtent = _cardThumbWidth + 4.0;
  static const _mixCardWidth = 240.0;

  static (String, YTWatch?) _listenEntryToYTVideoId(MapEntry<String, List<int>> e) => (e.key, null);

  Widget _buildDummyCard(BuildContext context) {
    return const NamidaInkWell(
      animationDurationMS: 200,
      margin: EdgeInsets.symmetric(horizontal: 2.0),
      width: _cardThumbWidth,
      bgColor: NColors.card,
    );
  }

  Widget _buildVideoCardsSliver({
    required HomePageItems element,
    required int itemCount,
    required Widget Function(BuildContext context, int index, VideoTileProperties properties) itemBuilder,
    void Function()? onTap,
    String? subtitle,
    Widget? thirdWidget,
    ScrollController? controller,
    bool extraHeight = false,
  }) {
    return SliverToBoxAdapter(
      child: VideoTilePropertiesProvider(
        configs: const VideoTilePropertiesConfigs(
          queueSource: QueueSourceYoutubeID.ytHomePageItem,
        ),
        builder: (properties) => _HorizontalList(
          homepageItem: element,
          isLoading: _isLoading,
          icon: element.toMainIcon(),
          title: element.toText(),
          subtitle: subtitle,
          thirdWidget: thirdWidget,
          controller: controller,
          onTap: onTap,
          height: 144.0 + (extraHeight ? 12.0 : 0.0),
          itemCount: _isLoading ? _shimmerList.length : itemCount,
          itemExtent: _cardExtent,
          itemBuilder: (context, index) {
            if (_isLoading) return _buildDummyCard(context);
            return itemBuilder(context, index, properties);
          },
        ),
      ),
    );
  }

  @override
  Widget buildMixesCard(BuildContext context, int index, MapEntry<String, List<String>>? entry) {
    return _YTMixesCard(
      key: entry == null ? const Key("") : Key("${entry.key}_${entry.value.firstOrNull}"),
      title: entry?.key ?? '',
      width: _mixCardWidth,
      index: index,
      videoIds: entry?.value ?? [],
    );
  }

  @override
  Widget buildRecentListensSliver(BuildContext context, HomePageItems element) {
    return _buildVideoCardsSliver(
      element: element,
      itemCount: _recentListened.length,
      onTap: YTUtils.onYoutubeHistoryPlaylistTap,
      extraHeight: true,
      itemBuilder: (context, index, properties) => YTHistoryVideoCard(
        properties: properties,
        minimalCard: true,
        videos: _recentListened,
        index: index,
        day: null,
        minimalCardWidth: _cardThumbWidth,
        thumbnailHeight: _cardThumbHeight,
      ),
    );
  }

  @override
  Widget buildTopRecentListensSliver(BuildContext context, HomePageItems element, Widget daysChips) {
    return _buildVideoCardsSliver(
      element: element,
      itemCount: _topRecentListened.length,
      controller: _topRecentsScrollController,
      thirdWidget: daysChips,
      onTap: () {
        YTUtils.onYoutubeMostPlayedPlaylistTap(
          mptr: MostPlayedTimeRange.custom,
          dateCustom: _getDateRangeFromNow(currentTopRecentsDaysAgo),
        );
      },
      itemBuilder: (context, index, properties) => YTHistoryVideoCardBase<MapEntry<String, List<int>>>(
        properties: properties,
        minimalCard: true,
        mainList: _topRecentListened,
        itemToYTVideoId: _listenEntryToYTVideoId,
        info: null,
        index: index,
        day: null,
        minimalCardWidth: _cardThumbWidth,
        thumbnailHeight: _cardThumbHeight,
        overrideListens: _topRecentListened[index].value,
      ),
    );
  }

  @override
  Widget buildLostMemoriesSliver(BuildContext context, HomePageItems element, String subtitle, Widget yearsChips) {
    return _buildVideoCardsSliver(
      element: element,
      itemCount: _sameTimeYearAgo.length,
      controller: _lostMemoriesScrollController,
      subtitle: subtitle,
      thirdWidget: yearsChips,
      onTap: () {
        YTUtils.onYoutubeMostPlayedPlaylistTap(
          mptr: MostPlayedTimeRange.custom,
          dateCustom: currentYearLostMemoriesDateRange,
        );
      },
      itemBuilder: (context, index, properties) => YTHistoryVideoCardBase<MapEntry<String, List<int>>>(
        properties: properties,
        minimalCard: true,
        mainList: _sameTimeYearAgo,
        itemToYTVideoId: _listenEntryToYTVideoId,
        info: null,
        index: index,
        day: null,
        minimalCardWidth: _cardThumbWidth,
        thumbnailHeight: _cardThumbHeight,
        overrideListens: _sameTimeYearAgo[index].value,
      ),
    );
  }

  @override
  Widget buildOtherSectionSliver(BuildContext context, HomePageItems element) {
    if (element == HomePageItems.pinned) {
      return _PinnedPlaylistsList(
        homepageItem: element,
        playlistsMap: YoutubePlaylistController.inst.playlistsMap,
        cardBuilder: (playlist, homepageItem) => _YTPlaylistCard(
          playlist: playlist,
          homepageItem: homepageItem,
        ),
      );
    }
    return const SliverToBoxAdapter(child: SizedBox());
  }
}

class _TracksList extends StatelessWidget {
  final String title;
  final HomePageItems homepageItem;
  final String? subtitle;
  final Widget? thirdWidget;
  final IconData icon;
  final List<Selectable?> listy;
  final List<MapEntry<Track, List<int>>?>? listWithListens;
  final void Function()? onTap;
  final Widget? leading;
  final String? Function(Selectable? track)? topRightText;
  final QueueSource queueSource;
  final String listId;
  final ScrollController? controller;
  final bool isLoading;

  const _TracksList({
    super.key,
    required this.title,
    required this.homepageItem,
    this.subtitle,
    this.thirdWidget,
    required this.icon,
    required this.listy,
    this.listWithListens,
    this.onTap,
    this.leading,
    this.topRightText,
    this.queueSource = QueueSource.homePageItem,
    required this.listId,
    this.controller,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    final finalListWithListens = listWithListens;

    if (finalListWithListens != null) {
      final queue = finalListWithListens.firstOrNull == null ? <Track>[] : finalListWithListens.map((e) => e!.key);
      return SliverToBoxAdapter(
        child: _HorizontalList(
          isLoading: isLoading,
          homepageItem: homepageItem,
          controller: controller,
          title: title,
          icon: icon,
          leading: leading,
          height: 150.0 + 12.0,
          itemCount: finalListWithListens.length,
          itemExtent: 98.0 + 8.0,
          onTap: onTap,
          subtitle: subtitle,
          thirdWidget: thirdWidget,
          itemBuilder: (context, index) {
            final twl = finalListWithListens[index];
            return _TrackCard(
              listId: listId,
              homepageItem: homepageItem,
              title: title,
              index: index,
              queue: queue,
              width: 98.0,
              track: twl?.key,
              listens: twl?.value,
              topRightText: topRightText == null ? null : topRightText!(twl?.key),
            );
          },
        ),
      );
    } else {
      final finalList = listy;
      final queue = listy.firstOrNull == null ? <Track>[] : finalList.cast<Selectable>();
      return SliverToBoxAdapter(
        child: _HorizontalList(
          isLoading: isLoading,
          homepageItem: homepageItem,
          title: title,
          icon: icon,
          leading: leading,
          height: 150.0 + 12.0,
          itemCount: finalList.length,
          itemExtent: 98.0 + 8.0,
          onTap: onTap,
          subtitle: subtitle,
          thirdWidget: thirdWidget,
          itemBuilder: (context, index) {
            final tr = finalList[index];
            return _TrackCard(
              listId: listId,
              homepageItem: homepageItem,
              title: title,
              index: index,
              queue: queue,
              width: 98.0,
              track: tr?.track,
              topRightText: topRightText == null ? null : topRightText!(tr),
            );
          },
        ),
      );
    }
  }
}

class _AlbumsList extends StatelessWidget {
  final bool isLoading;
  final String title;
  final IconData mainIcon;
  final List<AlbumIdentifierWrapper?> albums;
  final String? Function(AlbumIdentifierWrapper? album)? extraInfo;
  final HomePageItems homepageItem;

  const _AlbumsList({
    super.key,
    required this.isLoading,
    required this.title,
    required this.mainIcon,
    required this.albums,
    required this.extraInfo,
    required this.homepageItem,
  });

  @override
  Widget build(BuildContext context) {
    final itemCount = albums.length;
    return SliverToBoxAdapter(
      child: ObxO(
        rx: Indexer.inst.mainMapAlbums.rx,
        builder: (context, value) => _HorizontalList(
          isLoading: isLoading,
          homepageItem: homepageItem,
          title: title,
          leading: StackedIcon(
            baseIcon: mainIcon,
            secondaryIcon: Broken.music_dashboard,
          ),
          height: 150.0 + 12.0,
          itemCount: itemCount,
          itemExtent: 98.0 + 8.0,
          itemBuilder: (context, index) {
            final albumId = albums[index];
            return AlbumCard(
              key: ValueKey(albumId),
              dummyCard: isLoading,
              homepageItem: homepageItem,
              displayIcon: !isLoading,
              compact: true,
              identifier: albumId,
              album: albumId?.getAlbumTracks() ?? [],
              staggered: false,
              extraInfo: extraInfo?.call(albumId),
              forceExtraInfoAtTopRight: true,
              additionalHeroTag: "$title$index",
              width: 106.0,
              height: 138.0,
            );
          },
        ),
      ),
    );
  }
}

class _ArtistsList extends StatelessWidget {
  final bool isLoading;
  final String title;
  final IconData mainIcon;
  final List<String?> artists;
  final int Function(String? artist)? listens;
  final HomePageItems homepageItem;

  const _ArtistsList({
    super.key,
    required this.isLoading,
    required this.title,
    required this.mainIcon,
    required this.artists,
    required this.listens,
    required this.homepageItem,
  });

  @override
  Widget build(BuildContext context) {
    final itemCount = artists.length;
    return SliverToBoxAdapter(
      child: ObxO(
        rx: Indexer.inst.mainMapArtists.rx,
        builder: (context, value) => _HorizontalList(
          isLoading: isLoading,
          homepageItem: homepageItem,
          title: title,
          leading: StackedIcon(
            baseIcon: mainIcon,
            secondaryIcon: Broken.user,
          ),
          height: 124.0,
          itemCount: itemCount,
          itemExtent: 86.0,
          itemBuilder: (context, index) {
            final a = artists[index];
            return ArtistCard(
              homepageItem: homepageItem,
              displayIcon: !isLoading,
              name: a ?? '',
              artist: a?.getArtistTracks() ?? [],
              bottomCenterText: isLoading || listens == null ? null : "${listens!(a)}",
              additionalHeroTag: "$title$index",
              type: MediaType.artist,
              width: 86.0,
              height: 100.0,
            );
          },
        ),
      ),
    );
  }
}

class _PinnedPlaylistsList<T extends PlaylistItemWithDate, S> extends StatelessWidget {
  final HomePageItems homepageItem;
  final RxMap<String, GeneralPlaylist<T, S>> playlistsMap;
  final Widget Function(GeneralPlaylist<T, S> playlist, HomePageItems homepageItem) cardBuilder;

  const _PinnedPlaylistsList({
    required this.homepageItem,
    required this.playlistsMap,
    required this.cardBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: ObxO(
        rx: playlistsMap,
        builder: (context, playlistsMap) {
          final pinnedPlaylists = playlistsMap.values.where((e) => e.isPinned);
          final pinned = PinnedController.sortedByPinDate(pinnedPlaylists, (e) => e.pinnedDate!);
          return _HorizontalList(
            isLoading: false,
            homepageItem: homepageItem,
            title: homepageItem.toText(),
            leading: StackedIcon(
              baseIcon: homepageItem.toMainIcon(),
              secondaryIcon: homepageItem.toIcon(),
            ),
            height: 150.0 + 12.0,
            itemCount: pinned.length,
            itemExtent: 98.0 + 8.0,
            itemBuilder: (context, index) => cardBuilder(pinned[index], homepageItem),
          );
        },
      ),
    );
  }
}

class _PinnedItemsList extends StatelessWidget {
  final HomePageItems homepageItem;

  const _PinnedItemsList({
    required this.homepageItem,
  });

  void _onTypeTap(PinnedItemType? type) {
    settings.extra.homePinnedType.save(type);
  }

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Obx(
        (context) {
          final allItems = PinnedController.inst.getPinnedItemsR();
          final presentTypes = <PinnedItemType>{for (final item in allItems) item.type};
          final savedType = settings.extra.homePinnedType.valueR;
          final selectedType = presentTypes.contains(savedType) ? savedType : null;
          final items = selectedType == null ? allItems : allItems.where((e) => e.type == selectedType).toFixedList();
          final typesChips = presentTypes.length < 2
              ? null
              : _PinnedTypesChips(
                  types: PinnedItemType.values.where(presentTypes.contains).toFixedList(),
                  selectedType: selectedType,
                  onTap: _onTypeTap,
                );
          return _HorizontalList(
            isLoading: false,
            homepageItem: homepageItem,
            title: homepageItem.toText(),
            leading: StackedIcon(
              baseIcon: homepageItem.toMainIcon(),
              secondaryIcon: homepageItem.toIcon(),
            ),
            thirdWidget: typesChips,
            height: 150.0 + 12.0,
            itemCount: items.length,
            itemExtent: 98.0 + 8.0,
            itemBuilder: (context, index) => switch (items[index]) {
              PinnedItemPlaylist(:final playlist) => _LocalPlaylistCard(
                playlist: playlist,
                homepageItem: homepageItem,
              ),
              PinnedItemSmartPlaylist(:final smartPlaylistWrapper) => _SmartPlaylistCard(
                smartPlaylistWrapper: smartPlaylistWrapper,
                homepageItem: homepageItem,
              ),
            },
          );
        },
      ),
    );
  }
}

class _PinnedTypesChips extends StatelessWidget {
  final List<PinnedItemType> types;
  final PinnedItemType? selectedType;
  final void Function(PinnedItemType? type) onTap;

  const _PinnedTypesChips({
    required this.types,
    required this.selectedType,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32.0,
      width: context.width,
      child: SmoothSingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.only(top: 4.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.0),
                child: TapDetector(
                  onTap: () => onTap(null),
                  child: _HomePageChip(
                    text: lang.all,
                    isSelected: selectedType == null,
                  ),
                ),
              ),
              ...types.map(
                (type) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.0),
                  child: TapDetector(
                    onTap: () => onTap(type),
                    child: _HomePageChip(
                      text: type.toText(),
                      isSelected: selectedType == type,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmartPlaylistCard extends StatelessWidget {
  final SmartPlaylistWrapper smartPlaylistWrapper;
  final HomePageItems homepageItem;

  const _SmartPlaylistCard({
    required this.smartPlaylistWrapper,
    required this.homepageItem,
  });

  void _play() {
    final tracks = smartPlaylistWrapper.resolve();
    if (tracks.isEmpty) return;
    final name = smartPlaylistWrapper.value.name;
    final queueSource = QueueSource.smartPlaylist(name);
    Player.inst.playOrPause(0, tracks, queueSource, homePageItem: homepageItem);
  }

  @override
  Widget build(BuildContext context) {
    final smartPlaylist = smartPlaylistWrapper.value;
    final artworkFile = SmartPlaylistsController.inst.getArtworkFileForPlaylist(smartPlaylist);
    return _PlaylistCard(
      title: smartPlaylist.name,
      subtitle: lang.smartPlaylist,
      imageBuilder: (imageSize) => ArtworkWidget(
        key: ValueKey(artworkFile),
        track: null,
        thumbnailSize: imageSize,
        path: artworkFile.path,
        forceSquared: true,
        icon: Broken.magicpen,
      ),
      onTap: () => SmartPlaylistTracksPage(smartPlaylistWrapper: smartPlaylistWrapper).navigate(),
      onLongPress: () => NamidaDialogs.inst.showSmartPlaylistDialog(smartPlaylistWrapper),
      onPlayTap: _play,
      width: 106.0,
      height: 138.0,
    );
  }
}

class _LocalPlaylistCard extends StatelessWidget {
  final LocalPlaylist playlist;
  final HomePageItems homepageItem;

  const _LocalPlaylistCard({
    required this.playlist,
    required this.homepageItem,
  });

  @override
  Widget build(BuildContext context) {
    final name = playlist.name;
    final tracks = playlist.tracks;
    return _PlaylistCard(
      title: name.translatePlaylistName(),
      subtitle: [
        tracks.displayTrackKeyword,
        tracks.totalDurationFormatted,
      ].join(' • '),
      imageBuilder: (imageSize) => MultiArtworkContainer(
        heroTag: 'pinned_playlist_$name',
        enableHero: false,
        size: imageSize,
        margin: EdgeInsets.zero,
        tracks: tracks.toImageTracks(),
        artworkFile: PlaylistController.inst.getArtworkFileForPlaylist(name),
      ),
      onTap: () => NamidaOnTaps.inst.onNormalPlaylistTap(name),
      onLongPress: () => NamidaDialogs.inst.showPlaylistDialog(name),
      onPlayTap: tracks.isEmpty ? null : () => Player.inst.playOrPause(0, tracks, QueueSource.playlist(name), homePageItem: homepageItem),
      width: 106.0,
      height: 138.0,
    );
  }
}

class _YTPlaylistCard extends StatelessWidget {
  final YoutubePlaylist playlist;
  final HomePageItems homepageItem;

  const _YTPlaylistCard({
    required this.playlist,
    required this.homepageItem,
  });

  @override
  Widget build(BuildContext context) {
    final name = playlist.name;
    final tracks = playlist.tracks;
    final firstVideoId = tracks.firstOrNull?.id;
    final queueSource = QueueSourceYoutubeID.ytPlaylist(name);
    return NamidaPopupWrapper(
      openOnTap: false,
      childrenDefault: () => YTUtils.getPlaylistMenuItems(context: context, playlist: playlist, queueSource: queueSource),
      child: _PlaylistCard(
        title: name.translatePlaylistName(),
        subtitle: tracks.length.displayVideoKeyword,
        imageBuilder: (imageSize) => YoutubeThumbnail(
          key: Key("$firstVideoId"),
          type: ThumbnailType.playlist,
          width: imageSize,
          height: imageSize,
          forceSquared: true,
          isImportantInCache: true,
          videoId: firstVideoId,
          borderRadius: 10.0,
        ),
        onTap: () => YTNormalPlaylistSubpage(playlistName: name, queueSource: queueSource).navigate(),
        onLongPress: null,
        onPlayTap: tracks.isEmpty ? null : () => Player.inst.playOrPause(0, tracks, queueSource, homePageItem: homepageItem),
        width: 106.0,
        height: 138.0,
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget Function(double imageSize) imageBuilder;
  final void Function() onTap;
  final void Function()? onLongPress;
  final void Function()? onPlayTap;
  final double width;
  final double height;

  const _PlaylistCard({
    required this.title,
    required this.subtitle,
    required this.imageBuilder,
    required this.onTap,
    required this.onLongPress,
    required this.onPlayTap,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final onPlayTap = this.onPlayTap;
    final imageSize = (width - Dimensions.gridHorizontalPadding * 2).withMinimum(0.0);
    final remainingVerticalSpace = (height - imageSize).withMinimum(0.0);
    final itemImagePercentageMultiplier = imageSize * 0.015;
    double getFontSize(double m) => (remainingVerticalSpace * m * 0.9).withMaximum(15.0);
    final playIconBgOpacity = (imageSize / 200).clampDouble(0, 1);

    final Widget? playButtonWidget = onPlayTap == null
        ? null
        : Positioned(
            bottom: 2.0 + itemImagePercentageMultiplier,
            right: 2.0 + itemImagePercentageMultiplier,
            child: NBuilder(
              builder: (context, colors) {
                final playIconBgColor = colors.card.withOpacityExt(playIconBgOpacity);
                return NamidaInkWell(
                  decoration: BoxDecoration(
                    color: playIconBgColor,
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 6.0,
                        offset: const Offset(0.0, 2.0),
                        color: playIconBgColor.withOpacityExt(0.4),
                      ),
                    ],
                  ),
                  borderRadius: 8.0.withMaximum(imageSize * 0.07),
                  onTap: onPlayTap,
                  padding: EdgeInsets.all(2.5 + itemImagePercentageMultiplier),
                  child: Icon(
                    Broken.play,
                    size: 8.5 + 3.0 * itemImagePercentageMultiplier,
                  ),
                );
              },
            ),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Dimensions.gridHorizontalPadding),
      child: NDecoratedBox(
        decoration: (colors) => BoxDecoration(
          color: colors.card.withOpacityExt(0.9),
          borderRadius: BorderRadius.circular(12.0.multipliedRadius),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withOpacityExt(0.2),
              blurRadius: 12,
              offset: const Offset(0, 2.0),
            ),
          ],
        ),
        child: NamidaInkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          enableSecondaryTap: true,
          child: Column(
            children: [
              SizedBox.square(
                dimension: imageSize,
                child: Stack(
                  children: [
                    imageBuilder(imageSize),
                    ?playButtonWidget,
                  ],
                ),
              ),
              SizedBox(
                width: imageSize,
                height: remainingVerticalSpace,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: NText.medium.of(context).copyWith(fontSize: getFontSize(0.31)),
                        softWrap: false,
                        overflow: TextOverflow.fade,
                      ),
                      Text(
                        subtitle,
                        style: NText.small.of(context).copyWith(fontSize: getFontSize(0.26)),
                        softWrap: false,
                        overflow: TextOverflow.fade,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HorizontalList extends StatelessWidget {
  final HomePageItems homepageItem;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final double height;
  final int? itemCount;
  final double? itemExtent;
  final void Function()? onTap;
  final Widget? trailing;
  final Widget? thirdWidget;
  final Widget? leading;
  final NullableIndexedWidgetBuilder itemBuilder;
  final NColors? iconColor;
  final ScrollController? controller;
  final bool isLoading;

  const _HorizontalList({
    required this.homepageItem,
    required this.title,
    this.subtitle,
    this.icon,
    required this.itemCount,
    required this.itemExtent,
    required this.itemBuilder,
    this.height = 400,
    this.onTap,
    this.trailing,
    this.thirdWidget,
    this.leading,
    this.iconColor,
    this.controller,
    required this.isLoading,
  });

  Widget _buildListView(CAElasticRevealWrapper? wrap) {
    return SuperSmoothListView.builder(
      key: ValueKey(isLoading),
      controller: controller,
      itemExtent: itemExtent,
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 12.0),
      scrollDirection: Axis.horizontal,
      itemCount: itemCount,
      itemBuilder: wrap == null
          ? itemBuilder
          : (context, index) {
              final item = itemBuilder(context, index);
              return item == null ? null : wrap(index, item);
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        NamidaInkWell(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          onTap: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 16.0),
              leading ??
                  NIcon(
                    icon,
                    color: iconColor ?? NColors.defaultIcon(),
                  ),
              const SizedBox(width: 8.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NamidaText(
                      title,
                      style: NText.large,
                    ),
                    if (subtitle != null)
                      kEnableFancyAnimations && homepageItem == HomePageItems.lostMemories
                          ? CAKineticTypeText(
                              wordDuration: const Duration(milliseconds: 400),
                              staggerStep: const Duration(milliseconds: 100),
                              text: subtitle!,
                              style: NText.small.of(context),
                            )
                          : NamidaText(
                              subtitle!,
                              style: NText.small,
                            ),
                    ?thirdWidget,
                  ],
                ),
              ),
              if (onTap != null || trailing != null) ...[
                const SizedBox(width: 8.0),
                trailing ??
                    const Icon(
                      Broken.arrow_right_3,
                      size: 20.0,
                    ),
                const SizedBox(width: 12.0),
              ],
            ],
          ),
        ),
        SizedBox(
          height: height,
          width: context.width,
          child: itemCount == 0 && !isLoading
              ? Center(
                  child: SmoothSingleChildScrollView(
                    controller: controller,
                    padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 12.0),
                    scrollDirection: Axis.horizontal,
                    child: NamidaInkWell(
                      borderRadius: 10.0,
                      bgColor: const NColors(.card, opacity: 0.5),
                      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                      child: NamidaText(
                        switch (homepageItem) {
                          HomePageItems.mixes => '',
                          HomePageItems.recentListens || HomePageItems.topRecentListens => lang.noTracksInHistory,
                          HomePageItems.lostMemories => lang.noTracksFoundBetweenDates,
                          HomePageItems.recentlyAdded || HomePageItems.recentlyAddedAlbums || HomePageItems.recentQueues => lang.noTracksFound,
                          HomePageItems.recentAlbums || HomePageItems.recentArtists => "${lang.none}: ${lang.noTracksInHistory}",
                          HomePageItems.topRecentAlbums || HomePageItems.topRecentArtists => "${lang.none}: ${lang.noTracksInHistory}",
                          HomePageItems.forgottenAlbums || HomePageItems.pinned => lang.none,
                        },
                        style: NText.medium,
                        softWrap: false,
                      ),
                    ),
                  ),
                )
              : kEnableFancyAnimations && !isLoading
              ? CAElasticRevealScope(
                  builder: (context, wrap) => _buildListView(wrap),
                )
              : _buildListView(null),
        ),
      ],
    );
  }
}

class _MixesCard extends StatefulWidget {
  final String title;
  final double width;
  final double height;
  final Color? color;
  final int index;
  final List<Track> tracks;
  final bool dummyContainer;

  const _MixesCard({
    required super.key,
    required this.width,
    required this.height,
    required this.title,
    this.color,
    required this.index,
    required this.tracks,
    required this.dummyContainer,
  });

  @override
  State<_MixesCard> createState() => _MixesCardState();
}

class _MixesCardState extends State<_MixesCard> {
  Color? _cardColor;
  Track? _track;

  @override
  void initState() {
    super.initState();
    final track = _track ??= widget.tracks.trackOfImage;
    if (track != null) {
      _cardColor = CurrentColor.inst.getTrackColorsSync(track, networkArtworkInfo: null)?.color;
      if (_cardColor == null) {
        Future.delayed(const Duration(milliseconds: 500)).then((_) => _extractColor(track));
      }
    }
  }

  void onMixTap(Widget thumbnailWidget) {
    const contentColor = Color.fromRGBO(242, 242, 242, 0.7);
    const contentColorAlt = Color.fromRGBO(42, 42, 42, 0.8);
    NamidaNavigator.inst.navigateDialog(
      colorScheme: _cardColor,
      durationInMs: 250,
      dialogBuilder: (theme) => Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: Dimensions.inst.availableAppContentWidth,
          child: SafeArea(
            child: SmoothCustomScrollView(
              slivers: [
                const SliverPadding(padding: EdgeInsets.only(top: kToolbarHeight)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  sliver: SliverToBoxAdapter(
                    child: thumbnailWidget,
                  ),
                ),
                SliverToBoxAdapter(
                  child: NamidaInkWell(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(12.0.multipliedRadius),
                      ),
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 32.0).add(const EdgeInsets.only(top: 12.0)),
                    padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 8.0),
                    bgColor: NColors.fixed(Color.alphaBlend(_cardColor?.withOpacityExt(0.4) ?? Colors.transparent, const Color.fromRGBO(80, 80, 80, 0.4)).withOpacityExt(0.9)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Broken.audio_square,
                          size: 26.0,
                          color: contentColor,
                        ),
                        const SizedBox(width: 6.0),
                        Expanded(
                          child: NamidaText(
                            widget.title,
                            style: const NText(.large, size: .s15),
                            color: NColors.fixed(contentColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        NamidaInkWell(
                          onTap: () {
                            Player.inst.playOrPause(
                              0,
                              widget.tracks,
                              QueueSource.homePageItem,
                              homePageItem: HomePageItems.mixes,
                            );
                          },
                          borderRadius: 8.0,
                          padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
                          bgColor: NColors.fixed(contentColor.withOpacityExt(0.6)),
                          child: Row(
                            children: [
                              const Icon(
                                Broken.play_circle,
                                size: 20.0,
                                color: contentColorAlt,
                              ),
                              const SizedBox(width: 4.0),
                              NamidaText(
                                "${widget.tracks.length}",
                                style: const NText(.large, size: .s15),
                                color: NColors.fixed(contentColorAlt),
                              ),
                              const SizedBox(width: 2.0),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        NamidaInkWell(
                          onTap: () => showGeneralPopupDialog(
                            widget.tracks,
                            widget.title,
                            widget.tracks.length.displayTrackKeyword,
                            QueueSource.homePageItem,
                          ),
                          borderRadius: 8.0,
                          padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
                          bgColor: NColors.fixed(contentColor.withOpacityExt(0.6)),
                          child: const MoreIcon(
                            iconSize: 20.0,
                            iconColor: contentColorAlt,
                            padding: 0.0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18.0),
                  sliver: SliverFillRemaining(
                    fillOverscroll: true,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        borderRadius: BorderRadius.circular(18.0.multipliedRadius),
                      ),
                      child: TrackTilePropertiesProvider(
                        configs: const TrackTilePropertiesConfigs(
                          queueSource: QueueSource.homePageItem,
                        ),
                        builder: (properties) => SuperSmoothListView.builder(
                          itemExtent: Dimensions.inst.trackTileItemExtent,
                          itemCount: widget.tracks.length,
                          itemBuilder: (context, index) {
                            final tr = widget.tracks[index];
                            return Container(
                              margin: const EdgeInsets.symmetric(vertical: 2.0, horizontal: 4.0),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: theme.scaffoldBackgroundColor,
                                borderRadius: BorderRadius.circular(12.0.multipliedRadius),
                              ),
                              child: TrackTile(
                                properties: properties,
                                homePageItem: HomePageItems.mixes,
                                trackOrTwd: tr,
                                index: index,
                                tracks: widget.tracks,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _extractColor(Track track) {
    if (!mounted) return;
    if (_cardColor == null) {
      _CardPaletteExtractor.extract(track, isMounted: () => mounted).then((color) {
        if (color != null && mounted) setState(() => _cardColor = color);
      });
    }
  }

  Widget getStackedWidget({
    required double topPadding,
    required double horizontalPadding,
    double opacity = 1.0,
    double blur = 0.0,
  }) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding),
      child: NamidaBlur(
        blur: blur,
        fixArtifacts: true,
        child: NBuilder(
          selfAnimated: true,
          builder: (context, colors) => AnimatedSizedBox(
            duration: const Duration(milliseconds: 300),
            width: widget.width - horizontalPadding,
            height: double.infinity,
            decoration: BoxDecoration(
              color: _cardColor?.withOpacityExt(opacity),
              border: Border.all(color: colors.scaffold.withOpacityExt(opacity)),
              borderRadius: BorderRadius.circular(10.0.multipliedRadius),
            ),
          ),
        ),
      ),
    );
  }

  Widget artworkWidget({required bool displayShimmer, required bool fullscreen}) {
    const contentColor = Color.fromRGBO(242, 242, 242, 0.1);
    const contentColorAlt = Color.fromRGBO(242, 242, 242, 0.8);
    final tag = 'mix_thumbnail_${widget.title}${widget.index}';
    return NamidaHero(
      tag: tag,
      child: ArtworkWidget(
        key: Key(tag),
        track: _track,
        compressed: false,
        blur: 10,
        disableBlurBgSizeShrink: true,
        borderRadius: fullscreen ? 12.0 : 8.0,
        forceSquared: true,
        path: _track?.pathToImage,
        displayIcon: !displayShimmer,
        thumbnailSize: widget.width,
        width: fullscreen ? context.width : null,
        onTopWidgets: [
          if (fullscreen)
            Positioned(
              top: 12.0,
              left: 0.0,
              child: NamidaBgBlurClipped(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: contentColor,
                ),
                blur: 8.0,
                child: Padding(
                  padding: const EdgeInsets.all(2.0),
                  child: NamidaIconButton(
                    verticalPadding: 4.0,
                    horizontalPadding: 12.0,
                    icon: Broken.arrow_left_2,
                    iconColor: NColors.fixed(contentColorAlt),
                    onPressed: NamidaNavigator.inst.closeDialog,
                  ),
                ),
              ),
            ),
          if (!displayShimmer && !fullscreen)
            Positioned(
              bottom: 0,
              right: 0,
              child: NamidaInkWell(
                onTap: () {
                  Player.inst.playOrPause(
                    0,
                    widget.tracks,
                    QueueSource.homePageItem,
                    homePageItem: HomePageItems.mixes,
                  );
                },
                borderRadius: 8.0,
                margin: const EdgeInsets.all(6.0),
                padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
                bgColor: const NColors(.card, opacity: 0.94),
                child: Row(
                  children: [
                    const Icon(
                      Broken.play_circle,
                      size: 16.0,
                    ),
                    const SizedBox(width: 4.0),
                    NamidaText(
                      "${widget.tracks.length}",
                      style: const NText(.small, size: .s15),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayShimmer = _track == null;

    final thumbnailWidget = Stack(
      alignment: Alignment.topCenter,
      children: [
        getStackedWidget(
          topPadding: 0,
          horizontalPadding: 36.0,
          opacity: 0.39,
        ),
        getStackedWidget(
          topPadding: 2.5,
          horizontalPadding: 22.0,
          opacity: 0.71,
        ),
        getStackedWidget(
          topPadding: 6.0,
          horizontalPadding: 0.0,
          opacity: 0.71,
          blur: 2.0,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6.0).add(const EdgeInsets.all(1.0)),
          child: artworkWidget(fullscreen: false, displayShimmer: displayShimmer),
        ),
      ],
    );

    return NamidaInkWell(
      onTap: () => onMixTap(artworkWidget(fullscreen: true, displayShimmer: displayShimmer)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0),
        child: AnimatedSizedBox(
          width: widget.width,
          duration: const Duration(milliseconds: 300),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(child: thumbnailWidget),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4.0),
                    NamidaText(
                      widget.title,
                      style: NText.medium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    NamidaText(
                      widget.tracks.take(5).map((e) => e.title).join(', '),
                      style: const NText(.small, size: .s11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4.0),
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

class _YTMixesCard extends StatefulWidget {
  final String title;
  final double width;
  final int index;
  final List<String> videoIds;

  const _YTMixesCard({
    required super.key,
    required this.width,
    required this.title,
    required this.index,
    required this.videoIds,
  });

  @override
  State<_YTMixesCard> createState() => _YTMixesCardState();
}

class _YTMixesCardState extends State<_YTMixesCard> {
  static const _kHorizontalPadding = 4.0;

  Color? _cardColor;

  double get _contentWidth => widget.width - _kHorizontalPadding * 2;

  static (String, YTWatch?) _videoIdToYTVideoId(String id) => (id, null);

  void _onColorReady(NamidaColor? color) {
    if (color != null && mounted) setState(() => _cardColor = color.color);
  }

  void _playMix() {
    Player.inst.playOrPause(
      0,
      widget.videoIds.map((id) => YoutubeID(id: id, playlistID: null)),
      QueueSourceYoutubeID.ytHomePageItem,
      homePageItem: HomePageItems.mixes,
    );
  }

  void onMixTap(Widget thumbnailWidget) {
    const contentColor = Color.fromRGBO(242, 242, 242, 0.7);
    const contentColorAlt = Color.fromRGBO(42, 42, 42, 0.8);
    NamidaNavigator.inst.navigateDialog(
      colorScheme: _cardColor,
      durationInMs: 250,
      dialogBuilder: (theme) => Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: Dimensions.inst.availableAppContentWidth,
          child: SafeArea(
            child: SmoothCustomScrollView(
              slivers: [
                const SliverPadding(padding: EdgeInsets.only(top: kToolbarHeight)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  sliver: SliverToBoxAdapter(
                    child: thumbnailWidget,
                  ),
                ),
                SliverToBoxAdapter(
                  child: NamidaInkWell(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(12.0.multipliedRadius),
                      ),
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 32.0).add(const EdgeInsets.only(top: 12.0)),
                    padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 8.0),
                    bgColor: NColors.fixed(Color.alphaBlend(_cardColor?.withOpacityExt(0.4) ?? Colors.transparent, const Color.fromRGBO(80, 80, 80, 0.4)).withOpacityExt(0.9)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Broken.video_square,
                          size: 26.0,
                          color: contentColor,
                        ),
                        const SizedBox(width: 6.0),
                        Expanded(
                          child: NamidaText(
                            widget.title,
                            style: const NText(.large, size: .s15),
                            color: NColors.fixed(contentColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        NamidaInkWell(
                          onTap: _playMix,
                          borderRadius: 8.0,
                          padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
                          bgColor: NColors.fixed(contentColor.withOpacityExt(0.6)),
                          child: Row(
                            children: [
                              const Icon(
                                Broken.play_circle,
                                size: 20.0,
                                color: contentColorAlt,
                              ),
                              const SizedBox(width: 4.0),
                              NamidaText(
                                "${widget.videoIds.length}",
                                style: const NText(.large, size: .s15),
                                color: NColors.fixed(contentColorAlt),
                              ),
                              const SizedBox(width: 2.0),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18.0),
                  sliver: SliverFillRemaining(
                    fillOverscroll: true,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        borderRadius: BorderRadius.circular(18.0.multipliedRadius),
                      ),
                      child: VideoTilePropertiesProvider(
                        configs: const VideoTilePropertiesConfigs(
                          queueSource: QueueSourceYoutubeID.ytHomePageItem,
                        ),
                        builder: (properties) => SuperSmoothListView.builder(
                          itemExtent: Dimensions.youtubeCardItemExtent,
                          itemCount: widget.videoIds.length,
                          itemBuilder: (context, index) {
                            return YTHistoryVideoCardBase<String>(
                              mainList: widget.videoIds,
                              itemToYTVideoId: _videoIdToYTVideoId,
                              info: null,
                              day: null,
                              index: index,
                              properties: properties,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget getStackedWidget({
    required double topPadding,
    required double horizontalPadding,
    double opacity = 1.0,
    double blur = 0.0,
  }) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding),
      child: NamidaBlur(
        blur: blur,
        fixArtifacts: true,
        child: NBuilder(
          selfAnimated: true,
          builder: (context, colors) => AnimatedSizedBox(
            duration: const Duration(milliseconds: 300),
            width: _contentWidth - horizontalPadding,
            height: double.infinity,
            decoration: BoxDecoration(
              color: _cardColor?.withOpacityExt(opacity),
              border: Border.all(color: colors.scaffold.withOpacityExt(opacity)),
              borderRadius: BorderRadius.circular(10.0.multipliedRadius),
            ),
          ),
        ),
      ),
    );
  }

  Widget artworkWidget({required bool fullscreen}) {
    const contentColor = Color.fromRGBO(242, 242, 242, 0.1);
    const contentColorAlt = Color.fromRGBO(242, 242, 242, 0.8);
    final tag = 'ytmix_thumbnail_${widget.title}${widget.index}';
    final displayPlayCount = !fullscreen && widget.videoIds.isNotEmpty;
    final width = fullscreen ? context.width : _contentWidth - 2.0;
    return NamidaHero(
      tag: tag,
      child: YoutubeThumbnail(
        key: Key(tag),
        type: ThumbnailType.video,
        videoId: widget.videoIds.firstOrNull,
        width: width,
        height: width * 9 / 16,
        borderRadius: fullscreen ? 12.0 : 8.0,
        isImportantInCache: true,
        preferLowerRes: false,
        extractColor: true,
        onColorReady: _onColorReady,
        onTopWidgets: (color) => [
          if (fullscreen)
            Positioned(
              top: 12.0,
              left: 0.0,
              child: NamidaBgBlurClipped(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: contentColor,
                ),
                blur: 8.0,
                child: Padding(
                  padding: const EdgeInsets.all(2.0),
                  child: NamidaIconButton(
                    verticalPadding: 4.0,
                    horizontalPadding: 12.0,
                    icon: Broken.arrow_left_2,
                    iconColor: NColors.fixed(contentColorAlt),
                    onPressed: NamidaNavigator.inst.closeDialog,
                  ),
                ),
              ),
            ),
          if (displayPlayCount)
            Positioned(
              bottom: 0,
              right: 0,
              child: NamidaInkWell(
                onTap: _playMix,
                borderRadius: 8.0,
                margin: const EdgeInsets.all(6.0),
                padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
                bgColor: const NColors(.card, opacity: 0.94),
                child: Row(
                  children: [
                    const Icon(
                      Broken.play_circle,
                      size: 16.0,
                    ),
                    const SizedBox(width: 4.0),
                    NamidaText(
                      "${widget.videoIds.length}",
                      style: const NText(.small, size: .s15),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final thumbHeight = 6.0 + 2.0 + (_contentWidth - 2.0) * 9 / 16;
    final thumbnailWidget = SizedBox(
      width: _contentWidth,
      height: thumbHeight,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          getStackedWidget(
            topPadding: 0,
            horizontalPadding: 36.0,
            opacity: 0.39,
          ),
          getStackedWidget(
            topPadding: 2.5,
            horizontalPadding: 22.0,
            opacity: 0.71,
          ),
          getStackedWidget(
            topPadding: 6.0,
            horizontalPadding: 0.0,
            opacity: 0.71,
            blur: 2.0,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6.0).add(const EdgeInsets.all(1.0)),
            child: artworkWidget(fullscreen: false),
          ),
        ],
      ),
    );

    final videoNamesJoined = widget.videoIds.take(5).map((id) => YoutubeInfoController.utils.getVideoNameSync(id, checkFromStorage: false)).nonNulls.join(', ');

    return NamidaInkWell(
      onTap: () => onMixTap(artworkWidget(fullscreen: true)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _kHorizontalPadding),
        child: SizedBox(
          width: _contentWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              thumbnailWidget,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4.0),
                    NamidaText(
                      widget.title,
                      style: NText.medium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    NamidaText(
                      videoNamesJoined,
                      style: const NText(.small, size: .s11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4.0),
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

(String, int)? _enabledTrack;

class _TrackCard extends StatefulWidget {
  final HomePageItems homepageItem;
  final String title;
  final double width;
  final Track? track;
  final String listId;
  final Iterable<Selectable> queue;
  final int index;
  final Iterable<int>? listens;
  final String? topRightText;
  final QueueSource queueSource;

  const _TrackCard({
    required this.homepageItem,
    required this.title,
    required this.width,
    required this.track,
    required this.listId,
    required this.queue,
    required this.index,
    this.listens,
    this.topRightText,
    this.queueSource = QueueSource.homePageItem,
  });

  @override
  State<_TrackCard> createState() => _TrackCardState();
}

class _TrackCardState extends State<_TrackCard> with LoadingItemsDelayMixin {
  static const _kBgBlurSigma = 20.0;

  /// inverse of [BoxShadow.convertRadiusToSigma].
  static const _kBgBlurShadowRadius = (_kBgBlurSigma - 0.5) / 0.57735;

  Color? _cardColor;

  void _extractColor(Track track) async {
    if (!mounted) return;
    if (!await canStartLoadingItems()) return;

    if (_cardColor == null) {
      _CardPaletteExtractor.extract(track, isMounted: () => mounted).then((color) {
        if (color != null && mounted) setState(() => _cardColor = color);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final track = widget.track;
    if (track != null) {
      _cardColor = CurrentColor.inst.getTrackColorsSync(track, networkArtworkInfo: null)?.color;
      if (_cardColor == null) {
        Future.delayed(const Duration(milliseconds: 500)).then((_) => _extractColor(track));
      }
    }
  }

  Color _computeColor(NColorsData colors) {
    final baseColor = _cardColor ?? colors.scaffold;
    return Color.alphaBlend(baseColor.withOpacityExt(0.2), colors.card);
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final isBlurEnabled = settings.enableBlurEffect.value;
    final dummyContainer = track == null;
    if (dummyContainer) {
      return NamidaInkWell(
        animationDurationMS: 200,
        margin: const EdgeInsets.symmetric(horizontal: 4.0),
        width: widget.width,
        bgColor: NColors.custom(_computeColor),
      );
    }
    final isEnabledTrack = _enabledTrack == (widget.listId, widget.index);
    final cardContent = Stack(
      children: [
        Positioned.fill(
          child: BorderRadiusClip(
            borderRadius: BorderRadius.circular(10.0.multipliedRadius),
            child: NBuilder(
              selfAnimated: true,
              builder: (context, colors) {
                final color = _computeColor(colors);
                // -- a blurred solid box drawn as a shadow, no offscreen layer
                final bgDecoration = isBlurEnabled
                    ? BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: color,
                            blurRadius: _kBgBlurShadowRadius,
                          ),
                        ],
                      )
                    : BoxDecoration(
                        color: color,
                      );
                return AnimatedDecoration(
                  duration: const Duration(milliseconds: 400),
                  decoration: bgDecoration,
                );
              },
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ArtworkWidget(
              key: Key(track.path),
              track: track,
              blur: 3.0,
              forceSquared: true,
              path: track.pathToImage,
              thumbnailSize: widget.width,
              onTopWidgets: [
                if (widget.topRightText != null)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: NContainer(
                      padding: const EdgeInsets.symmetric(vertical: 2.0, horizontal: 4.0),
                      decoration: (colors) => BoxDecoration(
                        borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(6.0.multipliedRadius),
                          topRight: Radius.circular(6.0.multipliedRadius),
                        ),
                        color: colors.scaffold,
                      ),
                      child: NamidaText(
                        widget.topRightText!,
                        style: const NText(.small, size: .s10p5, weight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                if (widget.listens != null)
                  Positioned(
                    bottom: 2.0,
                    right: 2.0,
                    child: NBuilder(
                      builder: (context, colors) => CircleAvatar(
                        radius: 10.0,
                        backgroundColor: colors.card,
                        child: FittedBox(
                          child: NamidaText(
                            widget.listens!.length.formatDecimal(),
                            style: NText.small,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NamidaText(
                    track.title,
                    style: const NText(.small, size: .s12, weight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  NamidaText(
                    track.displayArtist(),
                    style: const NText(.small, size: .s11, weight: FontWeight.w400),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Spacer(),
          ],
        ),
      ],
    );
    return NBuilder(
      selfAnimated: true,
      builder: (context, colors) => NamidaInkWell(
        borderRadius: 10.0,
        onTap: () {
          if (mounted) setState(() => _enabledTrack = (widget.listId, widget.index));

          Player.inst.playOrPause(
            widget.index,
            widget.queue,
            widget.queueSource,
            homePageItem: widget.homepageItem,
          );
        },
        onLongPress: () => NamidaDialogs.inst.showTrackDialog(
          track,
          source: widget.queueSource,
          index: widget.index,
        ),
        decoration: BoxDecoration(
          border: isEnabledTrack
              ? Border.all(
                  color: _cardColor ?? _computeColor(colors),
                  width: 1.5,
                )
              : null,
        ),
        width: widget.width,
        margin: const EdgeInsets.symmetric(horizontal: 4.0),
        animationDurationMS: 400,
        child: cardContent,
      ),
    );
  }
}

class RecentlyAddedTracksPage extends StatelessWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.SUBPAGE_recentlyAddedTracks;

  final List<Selectable> tracksSorted;
  const RecentlyAddedTracksPage({super.key, required this.tracksSorted});

  @override
  Widget build(BuildContext context) {
    return BackgroundWrapper(
      child: NamidaTracksList(
        infoBox: null,
        header: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Row(
            children: [
              NIcon(
                Broken.back_square,
                color: NColors.defaultIcon(),
                size: 32.0,
              ),
              const SizedBox(width: 12.0),
              NamidaText(
                lang.recentlyAdded,
                style: const NText(.large, size: .s18),
              ),
            ],
          ),
        ),
        queueLength: tracksSorted.length,
        queueSource: QueueSource.recentlyAdded,
        queue: tracksSorted,
        thirdLineText: (track) {
          final creationDate = track.track.dateAdded;
          if (creationDate > _lowestDateMSSEToDisplay) {
            final ago = TimeAgoController.dateMSSEFromNow(creationDate, long: true);
            return "${creationDate.dateAndClockFormattedOriginal} (~$ago)";
          }
          return '';
        },
      ),
    );
  }
}

class _YourYearBanner extends StatelessWidget {
  final int year;
  final bool isYoutube;

  const _YourYearBanner({required this.year, required this.isYoutube});

  @override
  Widget build(BuildContext context) {
    final color = CurrentColor.inst.color;
    final bgColor = NColors.custom((colors) => Color.alphaBlend(color.withOpacityExt(0.14), colors.card));
    return Padding(
      padding: const EdgeInsets.fromLTRB(24.0, 0.0, 24.0, 12.0),
      child: NamidaInkWell(
        borderRadius: 14.0,
        bgColor: bgColor,
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        onTap: () => YourYearPage(year: year, isYoutube: isYoutube).navigate(),
        child: Row(
          children: [
            NIcon(
              Broken.magic_star,
              color: NColors.defaultIcon(),
            ),
            const SizedBox(width: 12.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  NamidaText(
                    lang.yourYear(year: year.toString()),
                    style: const NText(.medium, weight: FontWeight.w700),
                  ),
                  NamidaText(
                    lang.statsSubtitle,
                    style: const NText(.small, size: .s11p5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(
              Broken.arrow_right_3,
              size: 18.0,
            ),
          ],
        ),
      ),
    );
  }
}

// by claude
class _CardPaletteExtractor {
  static const _maxConcurrent = 2;
  static int _running = 0;
  static final _pending = ListQueue<void Function()>();

  static Future<Color?> extract(Track track, {required bool Function() isMounted}) {
    final completer = Completer<Color?>();
    void run() {
      if (!isMounted()) {
        completer.complete(null);
        return;
      }
      _running++;
      CurrentColor.inst.getTrackColors(track, networkArtworkInfo: null).then((value) => completer.complete(value.color), onError: completer.completeError).whenComplete(() {
        _running--;
        _startNext();
      });
    }

    if (_running < _maxConcurrent) {
      run();
    } else {
      _pending.add(run);
    }
    return completer.future;
  }

  static void _startNext() {
    while (_running < _maxConcurrent && _pending.isNotEmpty) {
      final callback = _pending.removeFirst();
      callback();
    }
  }
}

class _HomePageChip extends StatelessWidget {
  final String text;
  final bool isSelected;

  const _HomePageChip({
    required this.text,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.targetOf(context);
    final bgColor = isSelected ? CurrentColor.inst.currentColorScheme.withOpacityExt(0.63) : colors.card;
    return AnimatedDecoration(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8.0.multipliedRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
        child: NamidaText(
          text,
          style: const NText(.small, weight: FontWeight.w600),
          color: NColors.fixed(isSelected ? Colors.white.withOpacityExt(0.94) : null),
        ),
      ),
    );
  }
}

typedef _AlbumListens = ({AlbumIdentifierWrapper album, int listensCount, int lastListen});
