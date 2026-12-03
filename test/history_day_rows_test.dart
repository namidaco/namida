// by claude
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:history_manager/history_manager.dart';

import 'package:namida/base/history_days_rebuilder.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/history_days_sliver.dart';

const _itemExtent = 50.0;
const _headerExtent = 40.0;
const _topPadding = 6.0;
const _bottomPadding = 12.0;
const _headerExtentWithPadding = _headerExtent + _topPadding + _bottomPadding;
const _leadingExtent = 300.0;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('namida_history_day_rows_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  int at(int day, int minute) => DateTime(2026, 3, day, 0, minute).millisecondsSinceEpoch;

  Future<_TestHistory> loadHistory(WidgetTester tester, List<_Listen> listens, {required HistoryItemsGrouping grouping}) async {
    final history = _TestHistory(dir);
    history.itemsGrouping.value = grouping;
    await tester.runAsync(() async {
      await history.prepareHistoryFile();
      await history.addTracksToHistory(listens);
    });
    return history;
  }

  Widget app(_TestHistory history) {
    final days = history.historyDays.toList();
    return Directionality(
      textDirection: TextDirection.ltr,
      child: CustomScrollView(
        controller: history.scrollController,
        slivers: [
          ObxO(
            rx: history.historyMap,
            builder: (context, historyMap) {
              final dayRows = history.dayRows;
              return HistoryDaysSliver(
                daysCount: days.length,
                dayItemsCount: (dayIndex) {
                  final day = days[dayIndex];
                  return dayRows.countOf(day, historyMap[day]!);
                },
                itemExtent: _itemExtent,
                headerExtent: _headerExtent,
                itemsTopPadding: _topPadding,
                itemsBottomPadding: _bottomPadding,
                headerBuilder: (context, dayIndex) => const SizedBox(),
                itemBuilder: (context, dayIndex, itemIndex) => Text(
                  '${days[dayIndex]} $itemIndex',
                ),
              );
            },
          ),
          const SliverToBoxAdapter(
            child: SizedBox(
              height: 2000.0,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> expectJumpsLand(WidgetTester tester, _TestHistory history, List<_Listen> listens) async {
    for (final listen in listens) {
      final scrollInfo = history.getListenScrollPosition(listenMS: listen.dateAddedMS);
      final offset = scrollInfo.toScrollOffset(_itemExtent, _headerExtentWithPadding);
      final isBeforeStart = offset < 0.0;
      history.scrollController.jumpTo(isBeforeStart ? 0.0 : offset);
      await tester.pump();

      final day = listen.dateAddedMS.toDaysSince1970();
      expect(scrollInfo.dayToHighLight, day);
      final row = find.text('$day ${scrollInfo.indexOfSmallList}');
      final expectedY = 2 * _itemExtent - _bottomPadding + (isBeforeStart ? offset : 0.0);
      expect(tester.getTopLeft(row).dy, expectedY, reason: '${listen.id} ${listen.dateAddedMS}');

      final dayItems = history.historyMap.value[day]!;
      final shownIndex = history.dayRows.itemIndexOf(day, dayItems, scrollInfo.indexOfSmallList);
      expect(dayItems[shownIndex].id, listen.id);
    }

    final days = history.historyDays.toList();
    for (int i = 0; i < days.length; i++) {
      final newerDays = days.take(i).toList();
      history.scrollController.jumpTo(history.daysToSectionExtent(newerDays) + 1.0);
      await tester.pump();
      expect(history.currentScrollPositionToDay(_itemExtent, _headerExtentWithPadding), days[i]);
      expect(tester.getTopLeft(find.text('${days[i]} 0')).dy, _headerExtent + _topPadding - 1.0);
    }
  }

  List<_Listen> randomListens() {
    final random = Random(3);
    final listens = <_Listen>[];
    for (int day = 1; day <= 12; day++) {
      final count = 1 + random.nextInt(40);
      for (int i = 0; i < count; i++) {
        listens.add(_Listen('${random.nextInt(3)}', at(day, i)));
      }
    }
    return listens;
  }

  for (final grouping in HistoryItemsGrouping.values) {
    testWidgets('jumps land on the listen and the day, $grouping', (tester) async {
      final listens = randomListens();
      final history = await loadHistory(tester, listens, grouping: grouping);
      await tester.pumpWidget(app(history));
      await expectJumpsLand(tester, history, listens);
    });
  }

  testWidgets('switching the grouping updates an open page and its jumps', (tester) async {
    final listens = randomListens();
    final history = await loadHistory(tester, listens, grouping: HistoryItemsGrouping.none);
    await tester.pumpWidget(app(history));
    final ungroupedExtent = history.scrollController.position.maxScrollExtent;

    history.itemsGrouping.value = HistoryItemsGrouping.successive;
    await tester.pump();
    final successiveExtent = history.scrollController.position.maxScrollExtent;
    expect(successiveExtent, lessThan(ungroupedExtent));
    await expectJumpsLand(tester, history, listens);

    history.itemsGrouping.value = HistoryItemsGrouping.sameDay;
    await tester.pump();
    expect(history.scrollController.position.maxScrollExtent, lessThan(successiveExtent));
    await expectJumpsLand(tester, history, listens);

    history.itemsGrouping.value = HistoryItemsGrouping.none;
    await tester.pump();
    expect(history.scrollController.position.maxScrollExtent, ungroupedExtent);
    await expectJumpsLand(tester, history, listens);
  });

  ({int day, int itemIndex, double dy})? rowAtTop(WidgetTester tester) {
    ({int day, int itemIndex, double dy})? firstRowBelow;
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final rowText = text.data!;
      final dy = tester.getTopLeft(find.text(rowText)).dy;
      final rowParts = rowText.split(' ');
      final row = (day: int.parse(rowParts[0]), itemIndex: int.parse(rowParts[1]), dy: dy);
      if (dy <= 0.0 && dy + _itemExtent > 0.0) return row;
      final isFirstBelow = dy > 0.0 && (firstRowBelow == null || dy < firstRowBelow.dy);
      if (isFirstBelow) firstRowBelow = row;
    }
    return firstRowBelow;
  }

  testWidgets('switching the grouping keeps the row at the top in place', (tester) async {
    final listens = randomListens();
    final history = await loadHistory(tester, listens, grouping: HistoryItemsGrouping.none);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: _TestPage(history),
      ),
    );
    final position = history.scrollController.position;
    final random = Random(5);
    int checkedRows = 0;
    for (int step = 0; step < 80; step++) {
      final offset = random.nextDouble() * (position.maxScrollExtent - 1500.0);
      history.scrollController.jumpTo(offset);
      await tester.pump();
      final topRow = rowAtTop(tester)!;

      final nextGroupingIndex = (history.itemsGrouping.value.index + 1 + random.nextInt(2)) % HistoryItemsGrouping.values.length;
      final grouping = HistoryItemsGrouping.values[nextGroupingIndex];
      history.itemsGrouping.value = grouping;
      await tester.pump();

      final reason = 'step $step, $grouping, offset $offset';
      if (offset <= _leadingExtent) {
        expect(position.pixels, offset, reason: reason);
        continue;
      }
      final day = topRow.day;
      final dayItems = history.historyMap.value[day]!;
      final dayRows = history.dayRows;
      final newRowIndex = dayRows.rowIndexOf(day, dayItems, topRow.itemIndex);
      final shownItemIndex = dayRows.itemIndexOf(day, dayItems, newRowIndex);
      expect(tester.getTopLeft(find.text('$day $shownItemIndex')).dy, moreOrLessEquals(topRow.dy), reason: reason);
      checkedRows++;
    }
    expect(checkedRows, greaterThan(40));
  });
}

class _TestHistory with HistoryManager<_Listen, String> {
  final String _directoryPath;

  _TestHistory(Directory dir) : _directoryPath = '${dir.path}${Platform.pathSeparator}';

  @override
  final Rx<HistoryItemsGrouping> itemsGrouping = HistoryItemsGrouping.none.obs;

  @override
  // ignore: non_constant_identifier_names
  String get HISTORY_DIRECTORY => _directoryPath;

  @override
  final currentMostPlayedTimeRange = MostPlayedTimeRange.allTime.obs;

  @override
  final mostPlayedCustomDateRange = DateRange.dummy().obs;

  @override
  final mostPlayedCustomIsStartOfDay = true.obs;

  @override
  String mainItemToSubItem(_Listen item) => item.id;

  @override
  Map<String, dynamic> itemToJson(_Listen item) => {'id': item.id, 'date': item.dateAddedMS};

  @override
  double daysToSectionExtent(List<int> days) {
    return days.fold(0.0, (total, day) => total + dayToSectionExtent(day, _itemExtent, _headerExtentWithPadding));
  }

  @override
  bool didRepairHistoryDays = true;

  @override
  void onHistoryDaysRepaired() => didRepairHistoryDays = true;

  @override
  Future<HistoryPrepareInfo<_Listen, String>> prepareAllHistoryFilesFunction(String directoryPath, {bool repairDays = false}) async {
    return HistoryPrepareInfo(
      historyMap: SplayTreeMap<int, List<_Listen>>((date1, date2) => date2.compareTo(date1)),
      topItems: ListensSortedMap<String>(),
      totalItemsCount: 0,
    );
  }
}

class _Listen with ItemWithDate {
  final String id;
  @override
  final int dateAddedMS;
  @override
  TrackSource? get sourceNull => null;

  const _Listen(this.id, this.dateAddedMS);

  @override
  bool operator ==(Object other) => other is _Listen && id == other.id && dateAddedMS == other.dateAddedMS;

  @override
  int get hashCode => Object.hash(id, dateAddedMS);
}

class _TestPage extends StatefulWidget {
  final _TestHistory history;

  const _TestPage(this.history);

  @override
  State<_TestPage> createState() => _TestPageState();
}

class _TestPageState extends State<_TestPage> with HistoryDaysRebuilderMixin<_TestPage, _Listen, String> {
  @override
  HistoryManager<_Listen, String> get historyManager => widget.history;

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    return CustomScrollView(
      controller: history.scrollController,
      slivers: [
        const SliverToBoxAdapter(
          child: SizedBox(
            height: _leadingExtent,
          ),
        ),
        ObxO(
          rx: history.historyMap,
          builder: (context, historyMap) {
            final dayRows = history.dayRows;
            final days = historyDays;
            return HistoryDaysSliver(
              controller: daysSliverController,
              daysCount: days.length,
              dayItemsCount: (dayIndex) {
                final day = days[dayIndex];
                return dayRows.countOf(day, historyMap[day]!);
              },
              itemExtent: _itemExtent,
              headerExtent: _headerExtent,
              itemsTopPadding: _topPadding,
              itemsBottomPadding: _bottomPadding,
              headerBuilder: (context, dayIndex) => const SizedBox(),
              itemBuilder: (context, dayIndex, rowIndex) {
                final day = days[dayIndex];
                final itemIndex = dayRows.itemIndexOf(day, historyMap[day]!, rowIndex);
                return Text('$day $itemIndex');
              },
            );
          },
        ),
        const SliverToBoxAdapter(
          child: SizedBox(
            height: 2000.0,
          ),
        ),
      ],
    );
  }
}
