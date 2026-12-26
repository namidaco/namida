import 'package:flutter/material.dart';

import 'package:history_manager/history_manager.dart';

import 'package:namida/class/route.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/pages/memory_map_page.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/history_days_sliver.dart';

mixin HistoryDaysRebuilderMixin<T extends StatefulWidget, E extends ItemWithDate, S> on State<T> {
  HistoryManager<E, S> get historyManager;

  List<int> get historyDays => _historyDays;
  List<int> get historyYears => _historyYears;
  int? get currentActiveYear => _currentActiveYear;

  final daysSliverController = HistoryDaysSliverController();

  /// false while the shown rows don't follow the grouping (ex: a filter).
  bool get showsGroupedRows => true;

  Iterable<E> getHistoryTracks(Map<int, List<E>> history) sync* {
    final map = history;
    for (final trs in map.values) {
      yield* trs;
    }
  }

  int dayToMillis(int day) => HistoryManager.daysSince1970ToMilliseconds(day);

  var _historyDays = <int>[];
  var _historyYears = <int>[];
  int? _currentActiveYear;

  @override
  void initState() {
    _updateDays();
    historyManager.modifiedDays.addListener(_updateDaysAndRefresh);
    historyManager.addDayRowsReplacedListener(_keepTopRowInPlace);
    super.initState();
  }

  @override
  void dispose() {
    historyManager.modifiedDays.removeListener(_updateDaysAndRefresh);
    historyManager.removeDayRowsReplacedListener(_keepTopRowInPlace);
    super.dispose();
  }

  void _keepTopRowInPlace(HistoryDayRows<E> previousRows) {
    if (!showsGroupedRows) return;
    final history = historyManager.historyMap.value;
    final dayRows = historyManager.dayRows;
    final days = historyDays;
    daysSliverController.keepTopRowInPlace((dayIndex, rowIndex) {
      final day = days[dayIndex];
      final dayItems = history[day];
      if (dayItems == null) return rowIndex;
      final itemIndex = previousRows.itemIndexOf(day, dayItems, rowIndex);
      return dayRows.rowIndexOf(day, dayItems, itemIndex);
    });
  }

  void _updateDaysAndRefresh() {
    if (mounted) {
      setState(_updateDays);
    }
  }

  void _updateDays() {
    _historyDays = historyManager.historyMap.value.keys.toFixedList();
    _historyYears = historyManager.getHistoryYears();
  }

  ({DateTime anchorDate, DateTime landedDate})? _lastYearJump;

  void onYearTap(int year, double itemExtent, double dayHeaderExtent, {required bool addJumpPadding}) {
    setState(() => _currentActiveYear = year);

    final dayJumper = HistoryJumpToDayIcon(
      controller: historyManager,
      considerInfoBoxPadding: addJumpPadding,
      itemExtentAndDayHeaderExtent: () => (dayHeaderExtent: dayHeaderExtent, itemExtent: itemExtent),
    );
    final currentDate = dayJumper.getCurrentDateFromScrollPosition();
    if (currentDate == null) return;

    // -- reuse the first tap's date, landed days drift when that date has no listens
    final lastYearJump = _lastYearJump;
    final isAtLastYearJump = lastYearJump != null && lastYearJump.landedDate == currentDate;
    final anchorDate = isAtLastYearJump ? lastYearJump.anchorDate : currentDate;
    final newDate = anchorDate.copyWith(year: year);
    dayJumper.scrollToDate(newDate);

    final landedDate = dayJumper.getCurrentDateFromScrollPosition();
    _lastYearJump = landedDate == null ? null : (anchorDate: anchorDate, landedDate: landedDate);
  }

  double get yearsRowHeight => 32.0;

  Widget getYearsRowWidget(BuildContext context, void Function(int year) onYearTap, {required bool isYoutube, Widget? filterWidget}) {
    final yearsWidget = SmoothSingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
        child: Row(
          children: [
            ...historyYears.map(
              (e) {
                final isActive = currentActiveYear == e;
                final yearText = Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
                  child: NamidaText(
                    '$e',
                    style: const NText(.small, weight: FontWeight.w600),
                    color: NColors.fixed(isActive ? Colors.white.withOpacityExt(0.94) : null),
                  ),
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3.0),
                  child: TapDetector(
                    onTap: () => onYearTap(e),
                    child: NBuilder(
                      selfAnimated: true,
                      builder: (context, colors) => AnimatedDecoration(
                        duration: const Duration(milliseconds: 250),
                        decoration: BoxDecoration(
                          color: isActive ? CurrentColor.inst.currentColorScheme.withOpacityExt(0.63) : colors.card,
                          borderRadius: BorderRadius.circular(8.0.multipliedRadius),
                        ),
                        child: yearText,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
    return SizedBox(
      height: yearsRowHeight,
      width: context.width,
      child: NColoredBox(
        color: NColors.scaffold,
        child: Row(
          children: [
            Expanded(
              child: yearsWidget,
            ),
            ?filterWidget,
            NamidaIconButton(
              horizontalPadding: 6.0,
              icon: Broken.map,
              iconSize: 18.0,
              tooltip: () => lang.memoryMap,
              onPressed: () => MemoryMapPage(isYoutube: isYoutube).navigate(),
            ),
            const HistoryListensGroupingButton(),
            const SizedBox(width: 4.0),
          ],
        ),
      ),
    );
  }

  String? groupedListensText(HistoryDayRows<E> dayRows, int day, List<E> dayItems, int rowIndex) {
    final listensCount = dayRows.itemsCountOf(day, dayItems, rowIndex);
    return listensCount > 1 ? '×$listensCount' : null;
  }

  Widget? listenOrderWidget(ItemWithDate watch, S subitem, TextStyle? smallTextStyle, {double topRightRadius = 0.0}) {
    final listens = historyManager.topTracksMapListens.value[subitem];
    Widget? topRightWidget;
    if (listens != null) {
      final listensLength = listens.length;
      final watchMS = watch.dateAddedMS;
      if (listensLength > 1) {
        final firstListen = listens.firstOrNull;
        if (watchMS == firstListen) {
          topRightWidget = const Icon(
            Broken.cake,
            size: 12.0,
          );
        } else {
          final watchOrder = listens.indexOf(watchMS) + 1;
          topRightWidget = Text(
            '$watchOrder',
            style: smallTextStyle,
          );
        }
      }
    }

    if (topRightWidget != null) {
      topRightWidget = cornerBadge(topRightWidget, topRightRadius: topRightRadius);
    }
    return topRightWidget;
  }

  static Widget cornerBadge(Widget child, {required double topRightRadius}) {
    return NamidaBlurryContainer(
      borderRadius: BorderRadius.only(
        bottomLeft: Radius.circular(6.0.multipliedRadius),
        topRight: topRightRadius > 0 ? Radius.circular(topRightRadius.multipliedRadius) : Radius.zero,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
      child: child,
    );
  }
}
