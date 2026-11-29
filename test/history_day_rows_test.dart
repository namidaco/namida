// by claude
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:history_manager/history_manager.dart';

import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/history_days_sliver.dart';

const _itemExtent = 50.0;
const _headerExtent = 40.0;
const _topPadding = 6.0;
const _bottomPadding = 12.0;
const _headerExtentWithPadding = _headerExtent + _topPadding + _bottomPadding;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('namida_history_day_rows_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  int at(int day, int minute) => DateTime(2026, 3, day, 0, minute).millisecondsSinceEpoch;

  Future<_TestHistory> loadHistory(WidgetTester tester, List<_Listen> listens, {required bool isGrouped}) async {
    final history = _TestHistory(dir);
    history.groupSuccessiveItems.value = isGrouped;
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

  for (final isGrouped in [true, false]) {
    testWidgets('jumps land on the listen and the day, grouped: $isGrouped', (tester) async {
      final listens = randomListens();
      final history = await loadHistory(tester, listens, isGrouped: isGrouped);
      await tester.pumpWidget(app(history));
      await expectJumpsLand(tester, history, listens);
    });
  }

  testWidgets('switching the grouping updates an open page and its jumps', (tester) async {
    final listens = randomListens();
    final history = await loadHistory(tester, listens, isGrouped: false);
    await tester.pumpWidget(app(history));
    final ungroupedExtent = history.scrollController.position.maxScrollExtent;

    history.groupSuccessiveItems.value = true;
    await tester.pump();
    final groupedExtent = history.scrollController.position.maxScrollExtent;
    expect(groupedExtent, lessThan(ungroupedExtent));
    await expectJumpsLand(tester, history, listens);

    history.groupSuccessiveItems.value = false;
    await tester.pump();
    expect(history.scrollController.position.maxScrollExtent, ungroupedExtent);
    await expectJumpsLand(tester, history, listens);
  });
}

class _TestHistory with HistoryManager<_Listen, String> {
  final String _directoryPath;

  _TestHistory(Directory dir) : _directoryPath = '${dir.path}${Platform.pathSeparator}';

  @override
  final Rx<bool> groupSuccessiveItems = false.obs;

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
