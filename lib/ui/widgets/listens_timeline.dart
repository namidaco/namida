// by claude
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:namida/core/extensions.dart';
import 'package:namida/core/ntheme.dart';

/// a bar per month, sized by its listens.
class ListensTimeline extends StatelessWidget {
  final ListensTimelineAxis axis;

  /// sorted, oldest first.
  final List<int> listens;

  /// position in [axis].
  final int selectedMonth;

  /// the ones that can be tapped, all months with listens when null.
  final List<int>? highlightedMonths;
  final void Function(int month) onMonthTap;

  const ListensTimeline({
    super.key,
    required this.axis,
    required this.listens,
    required this.selectedMonth,
    this.highlightedMonths,
    required this.onMonthTap,
  });

  static const _kBarsHeight = 28.0;
  static const _kLabelsBaseHeight = 16.0;
  static const _kYearLabelBaseWidth = 34.0;
  static const _kMaxTapDistance = 28.0;

  int? _nearestMonthTo(double x, double monthExtent, Int32List counts) {
    int? nearestMonth;
    double nearestDistance = _kMaxTapDistance;
    for (int i = 0; i < counts.length; i++) {
      if (counts[i] == 0 || highlightedMonths?.contains(i) == false) continue;
      final distance = ((i + 0.5) * monthExtent - x).abs();
      if (distance >= nearestDistance) continue;
      nearestDistance = distance;
      nearestMonth = i;
    }
    return nearestMonth;
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final labelsHeight = textScaler.scale(_kLabelsBaseHeight);
    final yearLabelWidth = textScaler.scale(_kYearLabelBaseWidth);
    final counts = axis.countListens(listens);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final monthExtent = width / axis.monthsCount;
        final yearsPerLabel = (yearLabelWidth / (monthExtent * 12)).ceil();
        final yearLabels = <Widget>[];
        for (int year = axis.firstYear; ; year += yearsPerLabel) {
          final left = math.max(0.0, axis.indexOfYear(year) * monthExtent);
          if (left + yearLabelWidth > width) break;
          yearLabels.add(
            Positioned(
              left: left,
              bottom: 0.0,
              child: NamidaText(
                '$year',
                style: const NText(.small, size: .s10),
              ),
            ),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            final month = _nearestMonthTo(details.localPosition.dx, monthExtent, counts);
            if (month != null) onMonthTap(month);
          },
          child: SizedBox(
            width: width,
            height: _kBarsHeight + labelsHeight,
            child: Stack(
              children: [
                Positioned(
                  left: 0.0,
                  right: 0.0,
                  top: 0.0,
                  height: _kBarsHeight,
                  child: NBuilder(
                    builder: (context, colors) => CustomPaint(
                      painter: _ListensTimelinePainter(
                        counts: counts,
                        highlightedMonths: highlightedMonths,
                        selectedMonth: selectedMonth,
                        lineColor: colors.onSurface.withOpacityExt(0.16),
                        barColor: colors.onSurface.withOpacityExt(0.3),
                        highlightedColor: colors.secondary.withOpacityExt(0.6),
                        selectedColor: colors.secondary,
                      ),
                    ),
                  ),
                ),
                ...yearLabels,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ListensTimelinePainter extends CustomPainter {
  final Int32List counts;
  final List<int>? highlightedMonths;
  final int selectedMonth;
  final Color lineColor;
  final Color barColor;
  final Color highlightedColor;
  final Color selectedColor;

  const _ListensTimelinePainter({
    required this.counts,
    required this.highlightedMonths,
    required this.selectedMonth,
    required this.lineColor,
    required this.barColor,
    required this.highlightedColor,
    required this.selectedColor,
  });

  static const _kMinBarHeight = 3.0;
  static const _kMaxBarWidth = 6.0;
  static const _kMinHighlightedBarWidth = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final monthExtent = size.width / counts.length;
    final barWidth = (monthExtent * 0.7).clamp(1.0, _kMaxBarWidth);
    final wideBarWidth = math.max(barWidth, _kMinHighlightedBarWidth);
    final bottom = size.height - 1.0;
    int maxCount = 1;
    for (final count in counts) {
      if (count > maxCount) maxCount = count;
    }

    final paint = Paint()..color = lineColor;
    canvas.drawRect(Rect.fromLTRB(0.0, bottom, size.width, size.height), paint);

    void drawBar(int month, double width) {
      final height = _kMinBarHeight + (bottom - _kMinBarHeight) * math.sqrt(counts[month] / maxCount);
      final centerX = (month + 0.5) * monthExtent;
      final barRect = Rect.fromLTWH(centerX - width / 2, bottom - height, width, height);
      final topRadius = Radius.circular(width / 2);
      canvas.drawRRect(RRect.fromRectAndCorners(barRect, topLeft: topRadius, topRight: topRadius), paint);
    }

    final highlightedMonths = this.highlightedMonths;
    paint.color = highlightedMonths == null ? highlightedColor : barColor;
    for (int i = 0; i < counts.length; i++) {
      if (counts[i] > 0) drawBar(i, barWidth);
    }
    if (highlightedMonths != null) {
      paint.color = highlightedColor;
      for (final month in highlightedMonths) {
        if (month != selectedMonth) drawBar(month, wideBarWidth);
      }
    }
    paint.color = selectedColor;
    drawBar(selectedMonth, wideBarWidth);
  }

  @override
  bool shouldRepaint(covariant _ListensTimelinePainter oldDelegate) {
    return oldDelegate.counts != counts ||
        oldDelegate.selectedMonth != selectedMonth ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.barColor != barColor ||
        oldDelegate.highlightedColor != highlightedColor ||
        oldDelegate.selectedColor != selectedColor;
  }
}

/// calendar months between two dates.
class ListensTimelineAxis {
  final int _firstMonth;
  final Int64List _monthsStarts;

  const ListensTimelineAxis._(this._firstMonth, this._monthsStarts);

  factory ListensTimelineAxis.between(DateTime firstDate, DateTime lastDate) {
    final monthsCount = _monthOf(lastDate) - _monthOf(firstDate) + 1;
    final monthsStarts = Int64List(monthsCount + 1);
    for (int i = 0; i <= monthsCount; i++) {
      monthsStarts[i] = DateTime(firstDate.year, firstDate.month + i).millisecondsSinceEpoch;
    }
    return ListensTimelineAxis._(_monthOf(firstDate), monthsStarts);
  }

  static int _monthOf(DateTime date) => date.year * 12 + date.month - 1;

  int get monthsCount => _monthsStarts.length - 1;
  int get firstYear => _firstMonth ~/ 12;

  int indexOf(DateTime date) => _monthOf(date) - _firstMonth;

  /// negative when the year started before the first month.
  int indexOfYear(int year) => year * 12 - _firstMonth;

  /// [listens] sorted, oldest first.
  Int32List countListens(List<int> listens) {
    final counts = Int32List(monthsCount);
    int month = 0;
    for (final listen in listens) {
      if (listen < _monthsStarts[0]) continue;
      while (month < monthsCount && _monthsStarts[month + 1] <= listen) {
        month++;
      }
      if (month == monthsCount) break;
      counts[month]++;
    }
    return counts;
  }

  /// [listens] sorted, oldest first.
  int newestListenOf(List<int> listens, int month) => listens.lastWhere((listen) => listen < _monthsStarts[month + 1]);
}
