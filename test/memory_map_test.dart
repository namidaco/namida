// by claude
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/memory_map.dart';

void main() {
  int listensOffset = 0;

  List<int> listensAt(Map<(int, int), int> monthsListens) {
    final offset = listensOffset++;
    return [
      for (final e in monthsListens.entries)
        for (int i = 0; i < e.value; i++) DateTime(e.key.$1, e.key.$2, 1 + i % 28, 12, i ~/ 28).millisecondsSinceEpoch + offset,
    ]..sort();
  }

  MemoryMap mapOfListens(List<List<int>> itemsListens, {int? focusItemIndex, int minListens = MemoryMap.kMinListens}) {
    return MemoryMap.of((packedListens: MemoryMap.packListens(itemsListens), focusItemIndex: focusItemIndex, minListens: minListens));
  }

  MemoryMap mapOf(List<Map<(int, int), int>> items, {int? focusItemIndex, int minListens = MemoryMap.kMinListens}) {
    return mapOfListens(items.map(listensAt).toList(), focusItemIndex: focusItemIndex, minListens: minListens);
  }

  Map<int, List<(int, int, int)>> visitsOf(MemoryMap map) {
    final visits = <int, List<(int, int, int)>>{};
    for (final month in map.months) {
      for (final spot in month.spots) {
        visits[spot.item.index] = [
          for (final visit in spot.item.visits) (map.months[visit.month].date.year, map.months[visit.month].date.month, visit.listens),
        ];
      }
    }
    return visits;
  }

  test('no listens, no months', () {
    expect(mapOfListens(const []).months, isEmpty);
    expect(mapOfListens(const [[]]).months, isEmpty);
  });

  test('an item sits in the month it was played the most', () {
    final map = mapOf([
      {(2022, 3): 6, (2022, 4): 30, (2022, 5): 20},
      {(2022, 3): 1, (2024, 1): 1},
    ]);
    expect(visitsOf(map), {
      0: [(2022, 4, 30)],
    });
    expect(map.months.map((e) => (e.date.year, e.date.month, e.listens, e.uniqueItems)), [(2022, 3, 7, 2), (2022, 4, 30, 1), (2022, 5, 20, 1), (2024, 1, 1, 1)]);
    expect(map.years, [2022, 2024]);
    expect(map.maxMonthListens, 30);
  });

  test('coming back needs six months in between and half of the peak', () {
    final map = mapOf([
      {(2020, 1): 20, (2021, 6): 40, (2021, 11): 39, (2023, 2): 20},
      {(2020, 1): 19, (2021, 6): 40},
      {(2020, 1): 5, (2021, 6): 6, (2022, 6): 4},
      {(2021, 12): 10, (2022, 6): 10},
      {(2021, 12): 10, (2022, 5): 10},
    ]);
    expect(visitsOf(map), {
      0: [(2020, 1, 20), (2021, 6, 40), (2023, 2, 20)],
      1: [(2021, 6, 40)],
      2: [(2020, 1, 5), (2021, 6, 6)],
      3: [(2021, 12, 10), (2022, 6, 10)],
      4: [(2021, 12, 10)],
    });
  });

  test('listens on the edges stay in their own month', () {
    final map = mapOfListens([
      [
        for (int i = 5; i > 0; i--) DateTime(2024, 3).millisecondsSinceEpoch - i,
        for (int i = 0; i < 7; i++) DateTime(2024, 3).millisecondsSinceEpoch + i,
      ],
    ]);
    expect(map.months.map((e) => (e.date.month, e.listens)), [(2, 5), (3, 7)]);
    expect(map.months.last.spots.single.listens, 7);
  });

  test('starts with the year of the first spot', () {
    final map = mapOf([
      {(2021, 3): 5, (2020, 2): 1},
      {(1970, 1): 1, (2018, 5): 1, (2021, 1): 1, (2023, 7): 1},
    ]);
    expect(map.years, [2021, 2023]);
    expect(map.months.map((e) => (e.date.year, e.date.month, e.listens)), [(2021, 1, 1), (2021, 3, 5), (2023, 7, 1)]);
    expect(visitsOf(map), {
      0: [(2021, 3, 5)],
    });
    expect(
      mapOf([
        {(2021, 3): 1},
      ]).months,
      isEmpty,
    );
  });

  test('quiet months are filled with their next most played items', () {
    final map = mapOf([
      {(2022, 3): 30, (2022, 4): 3},
      {(2022, 3): 2, (2022, 4): 4, (2023, 4): 4},
      for (int i = 0; i < 12; i++) {(2022, 3): i < 3 ? 3 : 2},
      {(2022, 3): 1},
    ]);
    final [march, april, nextYear] = map.months;
    expect(march.spots.map((e) => (e.item.index, e.listens)), [(0, 30), (2, 3), (3, 3), (4, 3), (5, 2), (6, 2), (7, 2), (8, 2), (9, 2), (10, 2)]);
    expect(april.spots.map((e) => (e.item.index, e.listens)), [(1, 4)]);
    expect(nextYear.spots, isEmpty);
    expect(visitsOf(map)[1], [(2022, 4, 4)]);
  });

  test('months with enough items stay as they are', () {
    final map = mapOf([
      for (int i = 0; i < MemoryMap.kQuietMonthItems; i++) {(2022, 3): 5},
      {(2022, 3): 4},
    ]);
    expect(map.months.single.spots.map((e) => e.listens), everyElement(5));
    expect(map.months.single.spots.length, MemoryMap.kQuietMonthItems);
  });

  test('listens before 1970 are not lost', () {
    final map = mapOfListens([
      [for (int i = 6; i > 0; i--) DateTime(1969, 12, 5).millisecondsSinceEpoch - i],
    ]);
    expect(map.months.single.listens, 6);
  });

  test('a listen saved for several items belongs to the most played one', () {
    final own = listensAt({(2022, 3): 12});
    final shared = listensAt({(2022, 8): 9});
    final map = mapOfListens([
      [...own, ...shared],
      shared,
    ]);
    expect(visitsOf(map), {
      0: [(2022, 3, 12)],
    });
    expect(map.months.last.listens, 18);
    expect(map.months.last.uniqueItems, 2);
  });

  test('a busy month keeps its most played ones, visits only lead to shown spots', () {
    final map = mapOf([
      for (int i = 0; i < 40; i++) {(2022, 3): 100 - i},
      {(2022, 3): 12, (2023, 3): 10},
    ]);
    final busyMonth = map.months.first;
    expect(busyMonth.uniqueItems, 41);
    expect(busyMonth.spots.length, MemoryMap.kMaxItemsPerMonth);
    expect(busyMonth.spots.first.item.index, 0);
    expect(visitsOf(map)[40], [(2023, 3, 10)]);
  });

  test('focused item with few listens', () {
    final items = [
      {(2022, 3): 30, (2022, 9): 2},
      {(2022, 9): 2, (2023, 6): 1, (2024, 6): 1},
    ];
    expect(visitsOf(mapOf(items, focusItemIndex: 1)), {
      0: [(2022, 3, 30)],
      1: [(2022, 9, 2)],
    });
    expect(
      visitsOf(
        mapOf([
          {(2021, 3): 1},
        ], focusItemIndex: 0),
      ),
      {
        0: [(2021, 3, 1)],
      },
    );
  });

  test('focused item in a full month', () {
    final items = [
      for (int i = 0; i < 40; i++) {(2022, 3): 100 - i},
    ];
    final spots = mapOf(items, focusItemIndex: 35).months.single.spots;
    expect(spots.map((e) => e.item.index), [for (int i = 0; i < MemoryMap.kMaxItemsPerMonth; i++) i, 35]);
    expect(spots.last.item.visits, [(month: 0, listens: 65)]);
    final shownSpots = mapOf(items, focusItemIndex: 5).months.single.spots;
    expect(shownSpots.length, MemoryMap.kMaxItemsPerMonth);
  });

  test('focused item whose listens belong to another one', () {
    final shared = listensAt({(2022, 8): 9});
    expect(visitsOf(mapOfListens([shared, shared], focusItemIndex: 1)), {
      0: [(2022, 8, 9)],
      1: [(2022, 8, 9)],
    });
  });

  test('single listens', () {
    final map = mapOf([
      {(2022, 3): 6, (2023, 5): 3},
      for (int i = 0; i < 12; i++) {(2022, 3): 1},
    ], minListens: 1);
    expect(map.months.map((e) => e.spots.length), [13, 0]);
  });

  test('weeks count every listen, and show their most played item', () {
    final itemsListens = [
      listensAt({(2022, 3): 28, (2022, 4): 3}),
      [for (int i = 0; i < 6; i++) DateTime(2022, 3, 9, 20, i).millisecondsSinceEpoch],
      listensAt({(2021, 1): 4}),
    ];
    final weeks = MemoryWeek.computeAll((packedListens: MemoryMap.packListens(itemsListens), start: DateTime(2022, 3)));
    expect(weeks.map((e) => (e.date.month, e.date.day)), [(3, 1), (3, 8), (3, 15), (3, 22), (3, 29)]);
    expect(weeks.map((e) => e.listens), [7, 13, 7, 7, 3]);
    expect(weeks.map((e) => e.topItem?.index), [0, 0, 0, 0, 0]);
    final withoutFirst = MemoryWeek.computeAll((packedListens: MemoryMap.packListens(itemsListens.sublist(1)), start: DateTime(2022, 3)));
    expect(withoutFirst.map((e) => (e.topItem?.index, e.listens)), [(null, 0), (0, 6)]);
  });

  test('circles never overlap or leave the width', () {
    final random = math.Random(4);
    for (final width in [280.0, 320.0, 390.0, 560.0]) {
      for (final labelHeight in [28.0, 56.0]) {
        final monthsListens = List.generate(60, (i) {
          final maxListens = 5 + random.nextInt(200);
          return List.generate(1 + i % MemoryMap.kMaxItemsPerMonth, (_) => 5 + random.nextInt(maxListens))..sort((a, b) => b.compareTo(a));
        });
        final layouts = MemoryMonthLayout.packAll((monthsListens: monthsListens, width: width, labelHeight: labelHeight));
        for (final layout in layouts) {
          final circles = layout.circles;
          final count = circles.length ~/ 3;
          for (int i = 0; i < count; i++) {
            final x = circles[i * 3];
            final y = circles[i * 3 + 1];
            final radius = circles[i * 3 + 2];
            expect(x - radius, greaterThanOrEqualTo(0.0));
            expect(x + radius, lessThanOrEqualTo(width));
            expect(y - radius, greaterThanOrEqualTo(0.0));
            expect(y + radius, lessThanOrEqualTo(layout.height));
            for (int k = 0; k < i; k++) {
              final dx = x - circles[k * 3];
              final dy = y - circles[k * 3 + 1];
              expect(math.sqrt(dx * dx + dy * dy), greaterThan(radius + circles[k * 3 + 2]));
            }
          }
        }
      }
    }
  });
}
