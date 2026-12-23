import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/progress_span.dart';
import 'package:namida/ui/widgets/seek_magnet.dart';

void main() {
  for (final threshold in [0.01, 0.05]) {
    for (final width in [320.0, 400.0, 1200.0]) {
      test('seek magnet at $threshold on a $width wide bar', () {
        int snaps = 0;
        final magnet = SeekMagnet.withThreshold(threshold, () => snaps++);
        final edge = threshold * width;
        double drag(double x) => magnet.dragPercentage(x, width);

        expect(magnet.trySnapTap(threshold), isTrue);
        expect(magnet.trySnapTap(threshold + 0.001), isFalse);
        expect(snaps, 1);
        expect(drag(width / 2), 0.5);
        expect(drag(edge), 0.0);
        expect(drag(0.0), 0.0);
        expect(drag(0.5), 0.0);
        expect(magnet.uiIntensity(0.0), 1.0);
        expect(snaps, 2);

        final precise = drag(2.0);
        expect(precise, 2.0 / width);
        expect(magnet.uiIntensity(precise), 0.0);
        expect(drag(1.0), 1.0 / width);
        expect(snaps, 2);

        final resetEdge = edge * 2;
        expect(drag(resetEdge), resetEdge / width);
        expect(drag(1.0), 1.0 / width);
        expect(magnet.uiIntensity(0.0), 0.0);
        expect(snaps, 2);

        drag(resetEdge + 1.0);
        expect(drag(edge), 0.0);
        expect(snaps, 3);
        drag(edge + 1.0);
        expect(drag(1.0), 1.0 / width);
        expect(snaps, 3);
        expect(drag(width + 1.0), 1.0);
        expect(drag(-5.0), 0.0);
        expect(drag(1.0), 1.0 / width);
        magnet.reset();
        expect(drag(1.0), 0.0);
        expect(snaps, 5);
      });
    }
  }

  test('reversing near the start reaches the preview position on short tracks and long mixes', () {
    final magnet = SeekMagnet.withThreshold(0.05, () {});
    for (final durationMS in [15000, 240000, 3600000, 7200000]) {
      final span = ProgressSpan.item(durationMS);
      magnet.reset();
      final entering = magnet.dragPercentage(18.0, 400.0);
      final movingLeft = magnet.dragPercentage(8.0, 400.0);
      final movingRight = magnet.dragPercentage(10.0, 400.0);
      expect(span.positionAt(entering), 0);
      expect(span.positionAt(movingLeft), 0);
      expect(span.positionAt(movingRight), durationMS ~/ 40);
    }
  });
}
