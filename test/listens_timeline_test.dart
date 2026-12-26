// by claude
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/ui/widgets/listens_timeline.dart';

void main() {
  int at(int year, int month, [int day = 1, int hour = 0]) => DateTime(year, month, day, hour).millisecondsSinceEpoch;

  test('listens are counted in their own month', () {
    final axis = ListensTimelineAxis.between(DateTime(2021), DateTime(2022, 12));
    final listens = [at(2020, 12, 31), at(2021, 1), at(2021, 1, 31, 23), at(2021, 2), at(2022, 12, 31, 23), at(2023, 1)];
    final counts = axis.countListens(listens);
    expect(axis.monthsCount, 24);
    expect(
      {
        for (int i = 0; i < counts.length; i++)
          if (counts[i] > 0) i: counts[i],
      },
      {0: 2, 1: 1, 23: 1},
    );
    expect(axis.newestListenOf(listens, 0), at(2021, 1, 31, 23));
    expect(axis.newestListenOf(listens, 23), at(2022, 12, 31, 23));
  });

  testWidgets('tapping goes to the nearest month that can be tapped', (tester) async {
    final axis = ListensTimelineAxis.between(DateTime(2021), DateTime(2022, 12));
    final listens = [at(2021, 1), at(2021, 6), at(2022, 1), at(2022, 12)];
    final tappedMonths = <int>[];

    Future<void> pumpTimeline(List<int>? highlightedMonths) {
      final theme = AppThemes.inst.getAppTheme(null, true);
      return tester.pumpWidget(
        MaterialApp(
          home: NTheme(
            data: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 480.0,
                child: ListensTimeline(
                  axis: axis,
                  listens: listens,
                  selectedMonth: 0,
                  highlightedMonths: highlightedMonths,
                  onMonthTap: tappedMonths.add,
                ),
              ),
            ),
          ),
        ),
      );
    }

    await pumpTimeline(null);
    for (final x in [2.0, 100.0, 125.0, 180.0, 262.0, 479.0]) {
      await tester.tapAt(Offset(x, 10.0));
    }
    expect(tappedMonths, [0, 5, 5, 12, 23]);

    tappedMonths.clear();
    await pumpTimeline([12]);
    await tester.tapAt(const Offset(110.0, 10.0));
    await tester.tapAt(const Offset(240.0, 10.0));
    expect(tappedMonths, [12]);
  });
}
