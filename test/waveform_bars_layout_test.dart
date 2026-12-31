// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/ui/widgets/waveform.dart';

void main() {
  const pixelRatios = [1.0, 1.25, 1.5, 2.0, 2.625, 2.75, 3.0, 3.5];
  const widthsPx = [300.0, 600.0, 988.0, 1048.0, 1320.0, 1408.0, 1900.0];

  List<int> leftsPxOf(WaveformBarsLayout layout, double pixelRatio) {
    return List.generate(
      layout.barsCount,
      (i) {
        final leftPx = layout.leftAt(i) * pixelRatio;
        expect(leftPx, closeTo(leftPx.roundToDouble(), 0.001));
        return leftPx.round();
      },
    );
  }

  void forEachLayout(void Function(WaveformBarsLayout layout, double widthPx, int sourceCount, double pixelRatio) check) {
    for (final pixelRatio in pixelRatios) {
      for (final widthPx in widthsPx) {
        for (int sourceCount = 40; sourceCount <= 400; sourceCount++) {
          final layout = WaveformBarsLayout(widthPx / pixelRatio, sourceCount, pixelRatio);
          check(layout, widthPx, sourceCount, pixelRatio);
        }
      }
    }
  }

  test('all gaps are equal unless the count would change more than 10%', () {
    int equalGapsLayouts = 0;
    int exactCountLayouts = 0;
    forEachLayout((layout, widthPx, sourceCount, pixelRatio) {
      final leftsPx = leftsPxOf(layout, pixelRatio);
      final pitchesPx = {for (int i = 1; i < leftsPx.length; i++) leftsPx[i] - leftsPx[i - 1]};
      if (pitchesPx.length == 1) {
        equalGapsLayouts++;
      } else {
        exactCountLayouts++;
        expect(layout.barsCount, sourceCount);
        expect(widthPx / sourceCount, lessThan(4.5), reason: 'width $widthPx count $sourceCount');
      }
      expect((layout.barsCount - sourceCount).abs(), lessThanOrEqualTo(sourceCount * 0.1));
    });
    expect(equalGapsLayouts, greaterThan(0));
    expect(exactCountLayouts, greaterThan(0));
  });

  test('bars stay inside the strip, centered, with whole pixel widths', () {
    forEachLayout((layout, widthPx, sourceCount, pixelRatio) {
      final barWidthPx = layout.barWidth * pixelRatio;
      expect(barWidthPx, closeTo(barWidthPx.roundToDouble(), 0.001));
      expect(barWidthPx, greaterThanOrEqualTo(0.999));
      final leftsPx = leftsPxOf(layout, pixelRatio);
      final rightEdgePx = leftsPx.last + barWidthPx.round();
      expect(leftsPx.first, greaterThanOrEqualTo(0));
      expect(rightEdgePx, lessThanOrEqualTo(widthPx));
      if (layout.barsCount != sourceCount) {
        final rightMarginPx = widthPx - rightEdgePx;
        expect((leftsPx.first - rightMarginPx).abs(), lessThanOrEqualTo(1.0));
      }
    });
  });

  test('every bar reads a valid value, in order from first to last', () {
    forEachLayout((layout, widthPx, sourceCount, pixelRatio) {
      final indices = List.generate(layout.barsCount, layout.sourceIndexAt);
      for (int i = 1; i < indices.length; i++) {
        final step = indices[i] - indices[i - 1];
        expect(step, inInclusiveRange(0, 2));
      }
      expect(indices.first, 0);
      expect(indices.last, sourceCount - 1);
    });
  });

  test('a count that already fits is drawn as is', () {
    final layout = WaveformBarsLayout(1000.0, 200, 1.0);
    expect(layout.barsCount, 200);
    expect(List.generate(200, layout.sourceIndexAt), List.generate(200, (i) => i));
  });

  test('issue 1441, 200 bars over 988px', () {
    final layout = WaveformBarsLayout(988.0 / 2.75, 200, 2.75);
    final leftsPx = leftsPxOf(layout, 2.75);
    final pitchesPx = {for (int i = 1; i < leftsPx.length; i++) leftsPx[i] - leftsPx[i - 1]};
    expect(pitchesPx, {5});
    expect((layout.barWidth * 2.75).round(), 3);
    expect(layout.barsCount, inInclusiveRange(196, 198));
  });

  test('each chapter marks the bar next to its start', () {
    const durationMS = 606000;
    const chapterStartsMS = [35000, 70000, 105000, 169000, 197000, 223000, 247000, 264000, 281000, 364000, 459000, 558000];
    forEachLayout((layout, widthPx, sourceCount, pixelRatio) {
      expect(layout.getChapterBars(const [], durationMS), isNull);
      final maxDistancePx = widthPx / layout.barsCount + 1.0;
      for (final startMS in chapterStartsMS) {
        final chapterBars = layout.getChapterBars([startMS], durationMS)!;
        final barIndex = chapterBars.indexOf(true);
        final centerPx = (layout.leftAt(barIndex) + layout.barWidth / 2) * pixelRatio;
        final startPx = startMS / durationMS * widthPx;
        expect(chapterBars.length, layout.barsCount);
        expect(chapterBars.lastIndexOf(true), barIndex);
        expect(centerPx, closeTo(startPx, maxDistancePx));
      }
    });
  });

  test('an empty waveform does not throw', () {
    final layout = WaveformBarsLayout(300.0, 0, 2.0);
    expect(layout.barsCount, 0);
  });
}
