// by claude
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

/// items placed in the month they were played the most, and again in the months they came back.
class MemoryMap {
  /// every month that has listens, oldest first. starts with the year of the first spot.
  final List<MemoryMonth> months;

  /// years of [months], oldest first.
  final List<int> years;
  final int maxMonthListens;

  const MemoryMap._(this.months, this.years, this.maxMonthListens);

  static const kMinListens = 5;
  static const kComebackGapMonths = 6;
  static const kComebackMinShare = 0.5;
  static const kMaxItemsPerMonth = 20;

  /// months with fewer items are filled up to this, with items that have at least [kQuietMonthMinListens].
  static const kQuietMonthItems = 10;
  static const kQuietMonthMinListens = 2;

  /// much faster to hand to an isolate than thousands of small lists.
  static MemoryListens packListens(List<List<int>> itemsListens) {
    final counts = Int32List(itemsListens.length);
    int total = 0;
    for (int i = 0; i < counts.length; i++) {
      final count = itemsListens[i].length;
      counts[i] = count;
      total += count;
    }
    final listens = Int64List(total);
    int offset = 0;
    for (int i = 0; i < counts.length; i++) {
      final end = offset + counts[i];
      listens.setRange(offset, end, itemsListens[i]);
      offset = end;
    }
    return (listens: listens, counts: counts);
  }

  /// needs the most played item first, and the listens of each item sorted from the oldest.
  static MemoryMap of(MemoryMapParams params) {
    final listens = params.packedListens.listens;
    final counts = params.packedListens.counts;
    final focusItemIndex = params.focusItemIndex;
    final firstMinListens = params.minListens.toDouble();
    if (listens.isEmpty) return const MemoryMap._([], [], 0);
    int oldestListen = listens[0];
    int newestListen = listens[0];
    for (final listen in listens) {
      if (listen < oldestListen) oldestListen = listen;
      if (listen > newestListen) newestListen = listen;
    }

    final firstMonth = _monthOf(oldestListen);
    final monthsCount = _monthOf(newestListen) - firstMonth + 1;
    final monthsStarts = Int64List(monthsCount + 1);
    for (int i = 0; i <= monthsCount; i++) {
      monthsStarts[i] = _dateOf(firstMonth + i).millisecondsSinceEpoch;
    }

    final monthsListens = Int32List(monthsCount);
    final monthsUniqueItems = Int32List(monthsCount);
    final monthsSpots = List<List<MemorySpot>?>.filled(monthsCount, null);
    final monthsQuietSpots = List<List<MemorySpot>?>.filled(monthsCount, null);

    // -- an import can save one listen for several matching items, only the most played one keeps it
    final takenListens = HashSet<int>();
    final playedMonths = <int>[];
    final playedMonthsListens = <int>[];
    final keptMonths = <int>[];
    int listenIndex = 0;
    for (int itemIndex = 0; itemIndex < counts.length; itemIndex++) {
      final isFocusItem = itemIndex == focusItemIndex;
      final itemEnd = listenIndex + counts[itemIndex];
      playedMonths.clear();
      playedMonthsListens.clear();
      keptMonths.clear();

      while (listenIndex < itemEnd) {
        final month = _periodIndexOf(monthsStarts, listens[listenIndex]);
        final monthEnd = monthsStarts[month + 1];
        final firstIndex = listenIndex;
        int ownListens = 0;
        do {
          if (takenListens.add(listens[listenIndex]) || isFocusItem) ownListens++;
          listenIndex++;
        } while (listenIndex < itemEnd && listens[listenIndex] < monthEnd);
        monthsListens[month] += listenIndex - firstIndex;
        monthsUniqueItems[month]++;
        playedMonths.add(month);
        playedMonthsListens.add(ownListens);
      }

      double minListens = isFocusItem ? 1.0 : firstMinListens;
      MemoryItem? memoryItem;
      for (int i = 0; i < playedMonths.length; i++) {
        final best = _bestMonthIndex(playedMonths, playedMonthsListens, keptMonths);
        if (best == -1) break;
        final bestListens = playedMonthsListens[best];
        if (bestListens < minListens) {
          final canFillQuietMonth = memoryItem == null && bestListens >= kQuietMonthMinListens;
          if (canFillQuietMonth) {
            final quietSpots = monthsQuietSpots[playedMonths[best]] ??= [];
            quietSpots.add(MemorySpot._(MemoryItem._(itemIndex), bestListens));
          }
          break;
        }
        if (memoryItem == null) {
          memoryItem = MemoryItem._(itemIndex);
          minListens = math.max(kMinListens.toDouble(), bestListens * kComebackMinShare);
        }
        final bestMonth = playedMonths[best];
        keptMonths.add(bestMonth);
        final monthSpots = monthsSpots[bestMonth] ??= [];
        monthSpots.add(MemorySpot._(memoryItem, bestListens));
      }
    }

    for (int i = 0; i < monthsCount; i++) {
      final quietSpots = monthsQuietSpots[i];
      if (quietSpots == null) continue;
      final monthSpots = monthsSpots[i] ??= [];
      final missingCount = kQuietMonthItems - monthSpots.length;
      if (missingCount <= 0) continue;
      quietSpots.sort(_compareSpots);
      monthSpots.addAll(quietSpots.take(missingCount));
    }

    final months = <MemoryMonth>[];
    final years = <int>[];
    int maxMonthListens = 0;
    final firstMonthWithSpots = monthsSpots.indexWhere((e) => e != null);
    if (firstMonthWithSpots == -1) return const MemoryMap._([], [], 0);
    // -- imports can have invalid old dates (1970), years before the first spot have nothing to show anyway
    final monthInYear = (firstMonth + firstMonthWithSpots) % 12;
    final firstShownMonth = math.max(0, firstMonthWithSpots - monthInYear);
    for (int i = firstShownMonth; i < monthsCount; i++) {
      final monthListens = monthsListens[i];
      if (monthListens == 0) continue;
      final date = _dateOf(firstMonth + i);
      final spots = monthsSpots[i] ?? <MemorySpot>[];
      spots.sort(_compareSpots);
      if (spots.length > kMaxItemsPerMonth) {
        final focusSpot = spots.skip(kMaxItemsPerMonth).where((e) => e.item.index == focusItemIndex).firstOrNull;
        spots.length = kMaxItemsPerMonth;
        if (focusSpot != null) spots.add(focusSpot);
      }
      final monthPosition = months.length;
      for (final spot in spots) {
        spot.item.visits.add((month: monthPosition, listens: spot.listens));
      }
      months.add(
        MemoryMonth._(
          date: date,
          listens: monthListens,
          uniqueItems: monthsUniqueItems[i],
          spots: spots,
        ),
      );
      if (years.lastOrNull != date.year) years.add(date.year);
      if (monthListens > maxMonthListens) maxMonthListens = monthListens;
    }
    return MemoryMap._(months, years, maxMonthListens);
  }

  /// same listens: the item with more total listens first.
  static int _compareSpots(MemorySpot a, MemorySpot b) {
    final compare = b.listens.compareTo(a.listens);
    return compare != 0 ? compare : a.item.index.compareTo(b.item.index);
  }

  static int _periodIndexOf(Int64List periodsStarts, int listen) {
    int low = 0;
    int high = periodsStarts.length - 2;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (periodsStarts[middle] <= listen) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// -1 when every month left is too close to a kept one.
  static int _bestMonthIndex(List<int> playedMonths, List<int> playedMonthsListens, List<int> keptMonths) {
    int best = -1;
    int bestListens = 0;
    for (int i = 0; i < playedMonths.length; i++) {
      final listens = playedMonthsListens[i];
      if (listens <= bestListens) continue;
      final month = playedMonths[i];
      if (keptMonths.any((kept) => (kept - month).abs() < kComebackGapMonths)) continue;
      best = i;
      bestListens = listens;
    }
    return best;
  }

  static int _monthOf(int millisecondsSinceEpoch) {
    final date = DateTime.fromMillisecondsSinceEpoch(millisecondsSinceEpoch);
    return date.year * 12 + date.month - 1;
  }

  static DateTime _dateOf(int month) => DateTime(month ~/ 12, month % 12 + 1);
}

class MemoryMonth {
  final DateTime date;
  final int listens;
  final int uniqueItems;

  /// most listens first, empty when nothing was played more than once.
  final List<MemorySpot> spots;

  const MemoryMonth._({required this.date, required this.listens, required this.uniqueItems, required this.spots});
}

class MemorySpot {
  final MemoryItem item;
  final int listens;

  const MemorySpot._(this.item, this.listens);
}

class MemoryItem {
  /// position in the listens the map was made of.
  final int index;

  /// oldest first, `month` is the position in [MemoryMap.months].
  final visits = <MemoryVisit>[];

  MemoryItem._(this.index);

  /// for an item that is in no month.
  MemoryItem.unplaced(this.index);

  bool get cameBack => visits.length > 1;
}

class MemoryWeek {
  final DateTime date;

  /// null when nothing was played more than once.
  final MemoryItem? topItem;
  final int listens;

  const MemoryWeek._({required this.date, required this.topItem, required this.listens});

  static List<MemoryWeek> computeAll(MemoryWeeksParams params) {
    final listens = params.packedListens.listens;
    final counts = params.packedListens.counts;
    final start = params.start;
    int newestListen = 0;
    for (final listen in listens) {
      if (listen > newestListen) newestListen = listen;
    }

    final weeksDates = <DateTime>[start];
    while (weeksDates.last.millisecondsSinceEpoch <= newestListen) {
      weeksDates.add(DateTime(start.year, start.month, start.day + weeksDates.length * 7));
    }
    final weeksStarts = Int64List.fromList(weeksDates.map((e) => e.millisecondsSinceEpoch).toList());
    final weeksCount = weeksDates.length - 1;
    final weeksListens = Int32List(weeksCount);
    final topItems = Int32List(weeksCount);
    final topItemsListens = Int32List(weeksCount);

    final takenListens = HashSet<int>();
    int listenIndex = 0;
    for (int itemIndex = 0; itemIndex < counts.length; itemIndex++) {
      final itemEnd = listenIndex + counts[itemIndex];
      while (listenIndex < itemEnd) {
        final listen = listens[listenIndex];
        if (listen < weeksStarts[0]) {
          listenIndex++;
          continue;
        }
        final week = MemoryMap._periodIndexOf(weeksStarts, listen);
        final weekEnd = weeksStarts[week + 1];
        int ownListens = 0;
        do {
          if (takenListens.add(listens[listenIndex])) ownListens++;
          weeksListens[week]++;
          listenIndex++;
        } while (listenIndex < itemEnd && listens[listenIndex] < weekEnd);
        if (ownListens > topItemsListens[week]) {
          topItemsListens[week] = ownListens;
          topItems[week] = itemIndex;
        }
      }
    }
    return List.generate(
      weeksCount,
      (i) => MemoryWeek._(
        date: weeksDates[i],
        topItem: topItemsListens[i] < MemoryMap.kQuietMonthMinListens ? null : MemoryItem._(topItems[i]),
        listens: weeksListens[i],
      ),
      growable: false,
    );
  }
}

/// circles of one month around a middle point, the biggest first.
class MemoryMonthLayout {
  /// x, y, radius of each circle, relative to the top left.
  final Float64List circles;
  final double height;

  const MemoryMonthLayout._(this.circles, this.height);

  static const kLabeledCount = 4;
  static const kLabelWidth = 88.0;
  static const _kSpacing = 6.0;
  static const _kMaxTries = 4000;

  static List<MemoryMonthLayout> packAll(MemoryLayoutParams params) {
    final monthsListens = params.monthsListens;
    return List.generate(
      monthsListens.length,
      (i) => _pack(monthsListens[i], params.width, centerOf(i, params.width), params.labelHeight),
      growable: false,
    );
  }

  /// months lean to alternating sides, so the path between them bends.
  static double centerOf(int position, double width) {
    final lean = switch (position % 4) {
      0 => -26.0,
      1 => 22.0,
      2 => -8.0,
      _ => 28.0,
    };
    return width / 2 + lean;
  }

  static MemoryMonthLayout _pack(List<int> listens, double width, double centerX, double labelHeight) {
    final count = listens.length;
    final circles = Float64List(count * 3);
    if (count == 0) return MemoryMonthLayout._(circles, 0.0);

    final halfWidths = Float64List(count);
    final halfHeights = Float64List(count);
    final centersY = Float64List(count);
    final maxListens = listens[0];
    final growth = 20.0 * math.min(1.0, 0.45 + maxListens / 60);
    double top = double.infinity;
    double bottom = double.negativeInfinity;
    for (int i = 0; i < count; i++) {
      final isLabeled = i < kLabeledCount;
      final minRadius = i == 0 ? 16.0 : 13.0;
      final radius = minRadius + growth * math.sqrt(listens[i] / maxListens);
      final boxWidth = isLabeled ? math.max(radius * 2, kLabelWidth) : radius * 2;
      final boxHeight = isLabeled ? radius * 2 + labelHeight : radius * 2;
      final halfWidth = (boxWidth + _kSpacing) / 2;
      final halfHeight = (boxHeight + _kSpacing) / 2;

      double x = centerX;
      double y = i == 0 ? 0.0 : bottom + halfHeight;
      for (int t = 0; t < _kMaxTries; t++) {
        final angle = t * 0.35;
        final distance = 4.2 * math.sqrt(t);
        final tryX = centerX + math.cos(angle) * distance * 1.15;
        if (tryX - halfWidth < 0 || tryX + halfWidth > width) continue;
        final tryY = math.sin(angle) * distance;
        if (_overlapsAny(circles, centersY, halfWidths, halfHeights, i, tryX, tryY, halfWidth, halfHeight)) continue;
        x = tryX;
        y = tryY;
        break;
      }

      halfWidths[i] = halfWidth;
      halfHeights[i] = halfHeight;
      centersY[i] = y;
      circles[i * 3] = x;
      circles[i * 3 + 1] = isLabeled ? y - labelHeight / 2 : y;
      circles[i * 3 + 2] = radius;
      top = math.min(top, y - halfHeight);
      bottom = math.max(bottom, y + halfHeight);
    }
    for (int i = 0; i < count; i++) {
      circles[i * 3 + 1] -= top;
    }
    return MemoryMonthLayout._(circles, bottom - top);
  }

  static bool _overlapsAny(
    Float64List circles,
    Float64List centersY,
    Float64List halfWidths,
    Float64List halfHeights,
    int placedCount,
    double x,
    double y,
    double halfWidth,
    double halfHeight,
  ) {
    for (int i = 0; i < placedCount; i++) {
      if ((circles[i * 3] - x).abs() < halfWidths[i] + halfWidth && (centersY[i] - y).abs() < halfHeights[i] + halfHeight) return true;
    }
    return false;
  }
}

/// listens of all items in a row, [counts] says how many belong to each one.
typedef MemoryListens = ({Int64List listens, Int32List counts});

/// the item at [focusItemIndex] is always placed in the month it was played the most, other ones need [minListens] in it.
typedef MemoryMapParams = ({MemoryListens packedListens, int? focusItemIndex, int minListens});
typedef MemoryWeeksParams = ({MemoryListens packedListens, DateTime start});
typedef MemoryVisit = ({int month, int listens});
typedef MemoryLayoutParams = ({List<List<int>> monthsListens, double width, double labelHeight});
