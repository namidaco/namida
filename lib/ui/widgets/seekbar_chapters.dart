// by claude
import 'package:flutter/material.dart';

import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/ntheme.dart';

class ChapterProgressBar extends StatelessWidget {
  final (int, int) rangeMS;

  const ChapterProgressBar({
    super.key,
    required this.rangeMS,
  });

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ChapterProgressPainter(
          startMS: rangeMS.$1,
          endMS: rangeMS.$2,
          trackColor: colors.onSecondaryContainer.withOpacityExt(0.15),
          fillColor: colors.primary,
        ),
      ),
    );
  }
}

class _ChapterProgressPainter extends CustomPainter {
  final int startMS;
  final int endMS;
  final Color trackColor;
  final Color fillColor;
  final Paint _trackPaint;
  final Paint _fillPaint;

  _ChapterProgressPainter({
    required this.startMS,
    required this.endMS,
    required this.trackColor,
    required this.fillColor,
  }) : _trackPaint = Paint()..color = trackColor,
       _fillPaint = Paint()..color = fillColor,
       super(repaint: Player.inst.nowPlayingPosition);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromLTRBR(0.0, 0.0, size.width, size.height, radius), _trackPaint);
    final fraction = ((Player.inst.nowPlayingPosition.value - startMS) / (endMS - startMS)).clampDouble(0.0, 1.0);
    if (fraction > 0.0) canvas.drawRRect(RRect.fromLTRBR(0.0, 0.0, size.width * fraction, size.height, radius), _fillPaint);
  }

  @override
  bool shouldRepaint(_ChapterProgressPainter oldDelegate) {
    return oldDelegate.startMS != startMS || oldDelegate.endMS != endMS || oldDelegate.trackColor != trackColor || oldDelegate.fillColor != fillColor;
  }
}
