// by claude
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/base/generator_base.dart';

void main() {
  /// local clock times on different days, so each one is a separate listen.
  List<int> listensAt(List<(int hour, int minute)> times, {int year = 2026, int month = 3}) {
    return [
      for (int i = 0; i < times.length; i++) DateTime(year, month, 1 + i, times[i].$1, times[i].$2).millisecondsSinceEpoch,
    ];
  }

  List<String> pick(Map<String, List<int>> listensMap, DateTime now, {int count = 100, int seed = 1}) {
    final entries = listensMap.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    return NamidaGeneratorBase.getItemsAroundTimeOfDay(entries, now, count: count, random: math.Random(seed));
  }

  final morning = DateTime(2026, 11, 5, 8, 30);

  test('picks tracks played around the current hour only', () {
    final listensMap = {
      'morning': listensAt([(8, 0), (8, 40), (9, 10), (7, 50)]),
      'night': listensAt([(23, 0), (22, 30), (0, 15), (23, 45)]),
      'afternoon': listensAt([(15, 0), (16, 0), (14, 30)]),
    };
    expect(pick(listensMap, morning), ['morning']);
    expect(pick(listensMap, DateTime(2026, 11, 5, 23, 0)), ['night']);
    expect(pick(listensMap, DateTime(2026, 11, 5, 15, 30)), ['afternoon']);
  });

  test('the window wraps around midnight', () {
    final listensMap = {
      'lateNight': listensAt([(23, 30), (23, 50), (0, 10), (23, 40)]),
    };
    expect(pick(listensMap, DateTime(2026, 11, 5, 0, 45)), ['lateNight']);
    expect(pick(listensMap, DateTime(2026, 11, 5, 22, 0)), ['lateNight']);
    expect(pick(listensMap, DateTime(2026, 11, 5, 3, 0)), isEmpty);
  });

  test('window edges are two hours each side', () {
    final listensMap = {
      'atEdge': listensAt([(10, 30), (10, 30), (10, 30)]),
      'pastEdge': listensAt([(10, 31), (10, 31), (10, 31)]),
    };
    expect(pick(listensMap, morning), ['atEdge']);
  });

  test('few listens or a small share in the window are skipped', () {
    final listensMap = {
      'twoListens': listensAt([(8, 0), (8, 30)]),
      'oneInWindow': listensAt([(8, 0), (15, 0), (20, 0)]),
      'spreadOut': listensAt([(8, 0), (8, 10), (13, 0), (15, 0), (18, 0), (20, 0), (22, 0)]),
      'thirdInWindow': listensAt([(8, 0), (8, 10), (13, 0), (15, 0), (18, 0), (20, 0)]),
    };
    expect(pick(listensMap, morning), ['thirdInWindow']);
  });

  test('clock time is read per day, across summer and winter time', () {
    final listensMap = {
      'winterAndSummer': [
        ...listensAt([(10, 0), (10, 0)], month: 1),
        ...listensAt([(10, 0), (10, 0)], month: 7),
      ],
    };
    expect(pick(listensMap, DateTime(2026, 11, 5, 8, 0)), ['winterAndSummer']);
    expect(pick(listensMap, DateTime(2026, 11, 5, 12, 0)), ['winterAndSummer']);
    expect(pick(listensMap, DateTime(2026, 11, 5, 7, 59)), isEmpty);
  });

  test('count limits the result, no repeats, stronger habits come first more often', () {
    final listensMap = {
      for (int i = 0; i < 10; i++) 'weak$i': listensAt([(8, 0), (8, 0), (15, 0), (16, 0)]),
      'strong': listensAt(List.filled(20, (8, 15))),
    };
    int strongFirstCount = 0;
    for (int seed = 0; seed < 50; seed++) {
      final result = pick(listensMap, morning, count: 5, seed: seed);
      expect(result.length, 5);
      expect(result.toSet().length, 5);
      if (result.first == 'strong') strongFirstCount++;
    }
    // -- 1 in 11 if it was even, ~2 in 3 with its weight
    expect(strongFirstCount, greaterThan(20));
  });

  test('result can be edited, home removes invalid items from it', () {
    final listensMap = {
      'a': listensAt([(8, 0), (8, 10), (8, 20)]),
      'b': listensAt([(8, 30), (8, 40), (8, 50)]),
    };
    final result = pick(listensMap, morning);
    result.removeWhere((e) => e == 'a');
    expect(result, ['b']);
  });

  test('empty history gives nothing', () {
    expect(pick({}, morning), isEmpty);
  });

  group('past years', () {
    List<String> pickPastYears(Map<String, List<int>> listensMap, DateTime now, {int count = 100}) {
      final entries = listensMap.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
      return NamidaGeneratorBase.getItemsAroundTimeOfPastYears(entries, now, count: count);
    }

    int at(int year, int month, int day, int hour, [int minute = 0]) => DateTime(year, month, day, hour, minute).millisecondsSinceEpoch;

    List<int> dailyAt(int year, int month, int firstDay, int hour, {required int days}) => [
      for (int i = 0; i < days; i++) at(year, month, firstDay + i, hour, i),
    ];

    /// enough songs close to the date, so further days aren't needed.
    Map<String, List<int>> fillers(int count) => {
      for (int i = 0; i < count; i++) 'filler$i': [for (int day = 18; day < 22; day++) at(2023, 12, day, 14, i)],
    };

    final christmas = DateTime(2026, 12, 25, 14);

    test('same date and hour, any past year', () {
      final result = pickPastYears({
        ...fillers(25),
        'lastYear': dailyAt(2025, 12, 23, 14, days: 4),
        'years': [at(2019, 12, 12, 15), at(2021, 12, 30, 13), at(2023, 12, 25, 12)],
        'afterNewYear': dailyAt(2022, 1, 5, 14, days: 4),
        'otherHour': dailyAt(2024, 12, 20, 20, days: 6),
        'otherMonth': dailyAt(2025, 6, 20, 14, days: 6),
        'onlyThisYear': dailyAt(2026, 12, 20, 14, days: 5),
      }, christmas).toSet();
      expect(result.where((e) => !e.startsWith('filler')), unorderedEquals(['lastYear', 'years', 'afterNewYear']));
      expect(result.length, 28);
    });

    test('songs played on one day only are skipped', () {
      final listensMap = {
        'oneDay': [at(2024, 12, 25, 13), at(2024, 12, 25, 14), at(2024, 12, 25, 15), at(2024, 12, 25, 16)],
        'twoDays': [at(2023, 12, 25, 13), at(2023, 12, 26, 14), at(2023, 12, 26, 15), at(2023, 12, 26, 16)],
      };
      expect(pickPastYears(listensMap, christmas), ['twoDays']);
    });

    test('songs played as much in the rest of the year are skipped', () {
      final listensMap = {
        'allYear': [
          for (int month = 1; month <= 12; month++) ...dailyAt(2024, month, 10, 14, days: 15),
        ],
        'december': dailyAt(2024, 12, 15, 14, days: 5),
      };
      expect(pickPastYears(listensMap, christmas), ['december']);
    });

    test('best ones first, always in the same order', () {
      final listensMap = {
        'fewDays': dailyAt(2024, 12, 20, 14, days: 3),
        'mostlyOtherHours': [at(2022, 12, 15, 14), ...dailyAt(2022, 12, 16, 20, days: 7)],
        'manyDays': dailyAt(2024, 12, 15, 14, days: 8),
        'manyDaysButAllYear': [...dailyAt(2023, 6, 1, 14, days: 25), ...dailyAt(2023, 12, 15, 14, days: 8)],
      };
      final expected = ['manyDays', 'mostlyOtherHours', 'fewDays', 'manyDaysButAllYear'];
      expect(pickPastYears(listensMap, christmas), expected);
      expect(pickPastYears(listensMap, christmas), expected);
      expect(pickPastYears(listensMap, christmas, count: 2), expected.take(2));
    });

    test('further days are used only when there are few songs', () {
      final further = {
        'further': dailyAt(2025, 11, 29, 14, days: 4),
        'tooFar': dailyAt(2025, 11, 15, 14, days: 4),
      };
      expect(pickPastYears({...fillers(24), ...further}, christmas), contains('further'));
      expect(pickPastYears({...fillers(24), ...further}, christmas), isNot(contains('tooFar')));
      expect(pickPastYears({...fillers(25), ...further}, christmas), isNot(contains('further')));
    });

    test('a listen shared by several files counts for the most played one', () {
      final sharedListens = dailyAt(2024, 12, 20, 14, days: 5);
      final listensMap = {
        'copy': sharedListens,
        'original': [at(2020, 1, 1, 1), ...sharedListens],
      };
      expect(pickPastYears(listensMap, christmas), ['original']);
    });

    test('listens saved before 1970 are skipped', () {
      final listensMap = {
        'broken': dailyAt(1969, 12, 20, 14, days: 6),
        'partlyBroken': [at(1969, 12, 20, 14), ...dailyAt(2024, 12, 20, 14, days: 5)],
      };
      expect(pickPastYears(listensMap, christmas), ['partlyBroken']);
    });

    test('works around new year, midnight and feb 29', () {
      final listensMap = {
        'newYearNights': [at(2023, 12, 31, 23), at(2025, 1, 1, 0, 30), at(2025, 1, 3, 1)],
        'oneNight': [at(2023, 12, 31, 23), at(2023, 12, 31, 23, 50), at(2024, 1, 1, 0, 30)],
        'leapDay': [at(2023, 3, 1, 9), at(2024, 2, 29, 9), at(2025, 2, 28, 9)],
      };
      expect(pickPastYears(listensMap, DateTime(2027, 1, 1, 0, 10)), ['newYearNights']);
      expect(pickPastYears(listensMap, DateTime(2028, 2, 29, 9)), ['leapDay']);
      expect(pickPastYears(listensMap, DateTime(2028, 7, 1, 9)), isEmpty);
    });
  });
}
