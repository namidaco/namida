import 'package:flutter/material.dart';

import 'package:namida/controller/vibrator_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';

class SeekMagnet {
  final double threshold;
  final VoidCallback _onSnap;
  double? _leftmostX;
  bool _hasEscaped = false;

  SeekMagnet({bool isFullscreen = false}) : this.withThreshold(isDesktop || isFullscreen ? 0.01 : 0.05, VibratorController.veryhigh);

  SeekMagnet.withThreshold(this.threshold, this._onSnap);

  static const uiThreshold = 0.25;

  double uiIntensity(double percentage) => _hasEscaped ? 0.0 : ((uiThreshold - percentage) / uiThreshold).clampDouble(0.0, 1.0);

  void reset() {
    _leftmostX = null;
    _hasEscaped = false;
  }

  bool trySnapTap(double percentage) {
    if (percentage > threshold) return false;
    _onSnap();
    return true;
  }

  double dragPercentage(double x, double width) {
    final magnetWidth = threshold * width;
    final leftmostX = _leftmostX;
    if (x > magnetWidth) {
      if (leftmostX != null) {
        if (x > magnetWidth * 2) {
          reset();
        } else {
          _hasEscaped = true;
        }
      }
    } else if (!_hasEscaped) {
      if (leftmostX == null) {
        _leftmostX = x;
        _onSnap();
        return 0.0;
      }
      if (x < leftmostX) {
        _leftmostX = x;
        return 0.0;
      }
      final releaseDistance = (magnetWidth / 4).withMaximum(2.0);
      if (x - leftmostX < releaseDistance) return 0.0;
      _hasEscaped = true;
    }
    return (x / width).clampDouble(0.0, 1.0);
  }
}

class SeekMagnetGlow extends StatelessWidget {
  final double width;
  final double height;
  final double intensity;
  final Color color;

  const SeekMagnetGlow({
    super.key,
    required this.width,
    required this.height,
    required this.intensity,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12.0),
          boxShadow: [
            BoxShadow(
              blurRadius: intensity * 12.0,
              spreadRadius: intensity * 6.0,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}
