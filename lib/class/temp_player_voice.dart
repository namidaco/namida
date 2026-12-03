import 'dart:async';

import 'package:basic_audio_handler/basic_audio_handler.dart';

import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/extensions.dart';

// by claude
class TempPlayerVoice {
  static const _curve = CrossFadeCurve.equalPower();
  static const _tick = Duration(milliseconds: 50);

  final player = Player.createTempPlayer();

  Timer? _fadeTimer;

  void fadeTo(double target, int durationMs, {void Function()? onDone}) {
    _fadeTimer?.cancel();
    final start = player.volume;
    final stopwatch = Stopwatch()..start();
    _fadeTimer = Timer.periodic(_tick, (timer) {
      final t = (stopwatch.elapsedMilliseconds / durationMs).clampDouble(0.0, 1.0);
      final volume =
          target >
              start //
          ? start + (target - start) * _curve.transform(t)
          : target + (start - target) * _curve.transform(1.0 - t);
      player.setVolume(volume);
      if (t >= 1.0) {
        timer.cancel();
        onDone?.call();
      }
    });
  }

  void release(int fadeOutMs) {
    if (player.playing) {
      fadeTo(0.0, fadeOutMs, onDone: _dispose);
    } else {
      releaseNow();
    }
  }

  void releaseNow() {
    _fadeTimer?.cancel();
    _dispose();
  }

  void _dispose() {
    player.pause().whenComplete(player.dispose);
  }
}
