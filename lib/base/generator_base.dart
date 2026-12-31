import 'dart:math' as math;
import 'dart:typed_data';

import 'package:history_manager/history_manager.dart';

import 'package:namida/class/past_time_zone_offsets.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';

abstract class NamidaGeneratorBase<T extends ItemWithDate, E> {
  final HistoryManager<T, E> historyController;
  const NamidaGeneratorBase(this.historyController);

  /// Generated items listened to in a time range.
  List<T> generateItemsFromHistoryDates(DateTime? oldestDate, DateTime? newestDate, {bool sortByListensInRangeIfRequired = true}) {
    final items = historyController.generateTracksFromHistoryDates(oldestDate, newestDate, removeDuplicates: false);

    final shouldDefaultSort = sortByListensInRangeIfRequired && QueueInsertionType.listenTimeRange.toQueueInsertion().isUnsorted;
    if (shouldDefaultSort) {
      final listensCountInThisRange = <E, int>{};
      for (var item in items) {
        listensCountInThisRange.update(historyController.mainItemToSubItem(item), (value) => value + 1, ifAbsent: () => 1);
      }
      items.removeDuplicates(historyController.mainItemToSubItem);
      items.sortByReverse((item) => listensCountInThisRange[historyController.mainItemToSubItem(item)] ?? 0);
      return items;
    } else {
      items.removeDuplicates(historyController.mainItemToSubItem);
    }
    return items;
  }

  static const _kDefaultMaxRandomItems = 500;

  static Iterable<R> getRandomItems<R>(List<R> list, {R? exclude, int? min, int? max, math.Random? random}) {
    final itemslist = list;
    final itemslistLength = itemslist.length;

    if (itemslistLength <= 2) return [];

    /// ignore min and max if the value is more than the list.
    if (max != null && max > itemslist.length) {
      max = null;
      min = null;
    }
    max ??= (itemslistLength ~/ 8).withMaximum(_kDefaultMaxRandomItems);
    min ??= max * 2 ~/ 3;

    // number of resulting tracks.
    final range = max - min;
    random ??= math.Random();
    int randomNumber = range > 0 ? min + random.nextInt(range) : min;
    if (randomNumber <= 0) randomNumber = list.length;

    final randomList = list.getRandomSample(randomNumber, random);
    if (exclude != null) randomList.remove(exclude);
    return randomList;
  }

  static const _kTimeOfDayWindowMinutes = 120;
  static const _kTimeOfDayMinListens = 3;
  static const _kTimeOfDayMinListensInWindow = 2;
  static const _kTimeOfDayMinShare = 1 / 3;

  /// items mostly listened to around the clock time of [now], in a weighted random order.
  static List<E> getItemsAroundTimeOfDay<E>(Iterable<MapEntry<E, List<int>>> listensEntriesSortedByCount, DateTime now, {required int count, math.Random? random}) {
    random ??= math.Random();

    final nowMinuteOfDay = now.hour * 60 + now.minute;
    final isMinuteInWindow = Uint8List(Duration.minutesPerDay);
    for (int i = -_kTimeOfDayWindowMinutes; i <= _kTimeOfDayWindowMinutes; i++) {
      final minuteOfDay = (nowMinuteOfDay + i) % Duration.minutesPerDay;
      isMinuteInWindow[minuteOfDay] = 1;
    }

    final timeZoneOffsets = PastTimeZoneOffsets.getShared();
    final picks = <_WeightedPick<E>>[];
    for (final e in listensEntriesSortedByCount) {
      final listens = e.value;
      final listensCount = listens.length;
      if (listensCount < _kTimeOfDayMinListens) break;

      int listensInWindow = 0;
      for (final listenMSSE in listens) {
        final offsetMS = timeZoneOffsets.offsetMSOf(listenMSSE);
        final localMSOfDay = (listenMSSE + offsetMS) % Duration.millisecondsPerDay;
        final minuteOfDay = localMSOfDay ~/ Duration.millisecondsPerMinute;
        listensInWindow += isMinuteInWindow[minuteOfDay];
      }

      if (listensInWindow < _kTimeOfDayMinListensInWindow) continue;
      final share = listensInWindow / listensCount;
      if (share < _kTimeOfDayMinShare) continue;
      final weight = listensInWindow * share;
      final randomValue = random.nextDouble();
      final priority = math.pow(randomValue, 1 / weight).toDouble();
      picks.add((item: e.key, priority: priority));
    }

    picks.sortByReverse((e) => e.priority);
    // -- growable, home removes invalid items from it
    return picks.take(count).map((e) => e.item).toList();
  }

  static const _kPastYearsNearDays = 15;
  static const _kPastYearsFarDays = 30;
  static const _kPastYearsMinItems = 25;
  static const _kPastYearsMinDays = 2;
  static const _kPastYearsOtherHourWeight = 0.35;

  static const _kDayInWindow = 2;
  static const _kDayNearWindow = 1;

  /// the most days a listen can move by its timezone and the shift of the days start.
  static const _kMaxShiftDays = 2;

  /// a few listens that all happened around that time don't say much yet.
  static const _kPastYearsShareExtraListens = 5;

  /// items listened to in past years around the date and clock time of [now] more than in the rest of the year, best ones first.
  static List<E> getItemsAroundTimeOfPastYears<E>(Iterable<MapEntry<E, List<int>>> listensEntriesSortedByCount, DateTime now, {required int count}) {
    final nearItems = _scoreItemsAroundTimeOfPastYears(listensEntriesSortedByCount, now, windowDays: _kPastYearsNearDays);
    final hasEnoughItems = nearItems.length >= _kPastYearsMinItems;
    final items = hasEnoughItems ? nearItems : _scoreItemsAroundTimeOfPastYears(listensEntriesSortedByCount, now, windowDays: _kPastYearsFarDays);
    items.sortByReverse((e) => e.priority);
    // -- growable, home removes invalid items from it
    return items.take(count).map((e) => e.item).toList();
  }

  static List<_WeightedPick<E>> _scoreItemsAroundTimeOfPastYears<E>(Iterable<MapEntry<E, List<int>>> listensEntriesSortedByCount, DateTime now, {required int windowDays}) {
    const halfDayMS = Duration.millisecondsPerDay ~/ 2;
    const timeWindowMS = _kTimeOfDayWindowMinutes * Duration.millisecondsPerMinute;
    // -- days start 12 hours away from the clock time, so one night isn't split at midnight
    final dayShiftMS = halfDayMS - now.hour * Duration.millisecondsPerHour - now.minute * Duration.millisecondsPerMinute;
    final daysWindows = _computePastYearsDaysAround(now, windowDays);
    final usualShare = (windowDays * 2 + 1) / 365;
    final timeZoneOffsets = PastTimeZoneOffsets.getShared();
    // -- imports can add one listen to several files of the same song, only the most played one gets it
    final takenListens = <int>{};
    final scoredItems = <_WeightedPick<E>>[];
    for (final e in listensEntriesSortedByCount) {
      final listens = e.value;
      final listensCount = listens.length;
      if (listensCount < _kTimeOfDayMinListens) break;

      int listensInWindow = 0;
      int daysCount = 0;
      int daysAtTimeCount = 0;
      int lastDay = -1;
      int lastDayAtTime = -1;
      for (final listenMSSE in listens) {
        final utcDay = listenMSSE ~/ Duration.millisecondsPerDay;
        if (utcDay >= daysWindows.length) break;
        if (utcDay < 0) continue; // -- old imports saved unknown dates before 1970
        if (daysWindows[utcDay] == 0) continue;
        final shiftedMS = listenMSSE + timeZoneOffsets.offsetMSOf(listenMSSE) + dayShiftMS;
        final day = shiftedMS ~/ Duration.millisecondsPerDay;
        if (daysWindows[day] != _kDayInWindow || !takenListens.add(listenMSSE)) continue;
        listensInWindow++;
        if (day != lastDay) {
          lastDay = day;
          daysCount++;
        }
        final distanceFromTimeMS = (shiftedMS % Duration.millisecondsPerDay - halfDayMS).abs();
        if (distanceFromTimeMS <= timeWindowMS && day != lastDayAtTime) {
          lastDayAtTime = day;
          daysAtTimeCount++;
        }
      }

      if (daysAtTimeCount == 0 || daysCount < _kPastYearsMinDays) continue;
      final share = listensInWindow / (listensCount + _kPastYearsShareExtraListens);
      if (share <= usualShare) continue;
      final daysAtOtherTimesCount = daysCount - daysAtTimeCount;
      final weightedDays = daysAtTimeCount + daysAtOtherTimesCount * _kPastYearsOtherHourWeight;
      final score = weightedDays * (share - usualShare);
      scoredItems.add((item: e.key, priority: score));
    }
    return scoredItems;
  }

  /// [_kDayInWindow] for the days since 1970 close to the date of [now] in every past year, and [_kDayNearWindow] right around them.
  static Uint8List _computePastYearsDaysAround(DateTime now, int windowDays) {
    int dayInYear(int year) => DateTime.utc(year, now.month, now.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

    final lastYear = now.year - 1;
    final daysWindows = Uint8List(dayInYear(lastYear) + windowDays + _kMaxShiftDays * 2 + 1);
    for (int year = lastYear; year > 1970; year--) {
      final centerDay = dayInYear(year);
      final firstDay = centerDay - windowDays;
      final endDay = centerDay + windowDays + 1;
      daysWindows.fillRange(firstDay - _kMaxShiftDays, endDay + _kMaxShiftDays, _kDayNearWindow);
      daysWindows.fillRange(firstDay, endDay, _kDayInWindow);
    }
    return daysWindows;
  }

  Iterable<E> generateRecommendedSimilarDiscoverDateFor(E item, E Function(T current) itemToSub) {
    const qit = QueueInsertionType.algorithmDiscoverDate;
    final q = qit.toQueueInsertion();
    final listensSampleCount = q.sample ?? 2;
    final firstListens = historyController.topTracksMapListens.value[item]?.take(listensSampleCount);
    if (firstListens == null) return [];
    final daysCount = q.sampleDays ?? qit.recommendedSampleDaysCount ?? 18;
    return _getDaysTracksByListens(
      item,
      firstListens,
      itemToSub,
      daysCount: daysCount,
      filterTracks: (tracks) => tracks.where(
        (element) {
          final totalListens = historyController.topTracksMapListens.value[itemToSub(element)] ?? [];
          return totalListens.take(listensSampleCount).contains(element.dateAddedMS); // only allow tracks with first few listens
        },
      ),
      sorter: (track, localListensCount) => historyController.topTracksMapListens.value[track]?.length ?? localListensCount, // prefer sort by total listens
    );
  }

  Iterable<E> generateRecommendedSimilarTimeRangeFor(E item, E Function(T current) itemToSub) {
    const qit = QueueInsertionType.algorithmTimeRange;
    final listens = historyController.topTracksMapListens.value[item];
    final q = qit.toQueueInsertion();
    final daysCount = q.sampleDays ?? qit.recommendedSampleDaysCount ?? 7;
    return _getDaysTracksByListens(
      item,
      listens,
      itemToSub,
      daysCount: daysCount,
    );
  }

  Iterable<E> _getDaysTracksByListens(
    E item,
    Iterable<int>? listens,
    E Function(T current) itemToSub, {
    required int daysCount,
    Iterable<T> Function(Iterable<T> tracks)? filterTracks,
    Comparable<dynamic> Function(E item, int localListensCount)? sorter,
  }) {
    if (listens == null || listens.isEmpty) return [];

    final daysToInclude = <int>{};
    void addFewDays({required int day, required int count}) {
      daysToInclude.add(day);
      for (int i = 1; i <= count; i++) {
        daysToInclude.add(day - i);
        daysToInclude.add(day + i);
      }
    }

    for (final l in listens) {
      final day = l.toDaysSince1970();
      addFewDays(day: day, count: daysCount);
    }

    final numberOfListensMap = _TracksWithNumberOfListensMap<E>();
    for (final d in daysToInclude) {
      Iterable<T>? tracks = historyController.historyMap.value[d];
      if (tracks == null) continue;
      if (filterTracks != null) tracks = filterTracks(tracks);
      for (final t in tracks) {
        numberOfListensMap.addListen(itemToSub(t));
      }
    }

    return numberOfListensMap.finalize(item, sorter: sorter);
  }

  Iterable<E> generateRecommendedItemsFor(E item, E Function(T current) itemToSub, {int? sampleCount}) {
    final numberOfListensMap = _collectRecommendedListens(item, itemToSub, sampleCount: sampleCount);
    return numberOfListensMap.finalize(item);
  }

  /// [item] itself excluded.
  Map<E, int> getRecommendedListensFor(E item, E Function(T current) itemToSub) {
    final numberOfListensMap = _collectRecommendedListens(item, itemToSub).numberOfListensMap;
    numberOfListensMap.remove(item);
    return numberOfListensMap;
  }

  _TracksWithNumberOfListensMap<E> _collectRecommendedListens(E item, E Function(T current) itemToSub, {int? sampleCount}) {
    final numberOfListensMap = _TracksWithNumberOfListensMap<E>();
    final historytracks = historyController.historyTracks.toFixedList();
    if (historytracks.isEmpty) return numberOfListensMap;

    if (sampleCount == null) {
      final q = QueueInsertionType.algorithm.toQueueInsertion();
      sampleCount = q.sample ?? 10;
    }

    final max = historytracks.length;
    int clamped(int range) => range.clampInt(0, max);

    Iterable<T>? tempHeatTracks;

    for (int i = 0; i <= historytracks.length - 1;) {
      final t = historytracks[i];
      final subItem = itemToSub(t);

      if (subItem == item) {
        final heatTracks = historytracks.getRange(clamped(i - sampleCount), clamped(i + sampleCount));
        if (numberOfListensMap.isEmpty) {
          // -- first occurence, we want to skip the first listen if it's too recent
          final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(t.dateAddedMS));
          if (diff < const Duration(hours: 2)) {
            tempHeatTracks = heatTracks;
            i++;
            continue;
          }
        }
        for (final e in heatTracks) {
          numberOfListensMap.addListen(itemToSub(e));
        }
        // skip sampleCount since we already took 10 tracks.
        i += sampleCount;
      } else {
        i++;
      }
    }

    // -- yes we skip first listen if too recent, but if this results in nothing then nah go back
    if (numberOfListensMap.isEmpty && tempHeatTracks != null) {
      for (final e in tempHeatTracks) {
        numberOfListensMap.addListen(itemToSub(e));
      }
    }

    return numberOfListensMap;
  }
}

class _TracksWithNumberOfListensMap<E> {
  final numberOfListensMap = <E, int>{};

  bool get isEmpty => numberOfListensMap.isEmpty;

  void addListen(E e) {
    numberOfListensMap.update(e, (value) => value + 1, ifAbsent: () => 1);
  }

  List<E> finalize(E originalItem, {Comparable<dynamic> Function(E item, int localListensCount)? sorter}) {
    numberOfListensMap.remove(originalItem);

    final effectiveSorter = sorter != null ? (e) => sorter(e, numberOfListensMap[e] ?? 0) : (e) => numberOfListensMap[e] ?? 0;
    final sortedByValueMap = numberOfListensMap.keys.toList();
    sortedByValueMap.sortByReverse(effectiveSorter);
    return sortedByValueMap;
  }
}

typedef _WeightedPick<E> = ({E item, double priority});
