// by claude
import 'dart:io';

import 'package:flutter/widgets.dart';

/// ios takes the gpu away once the app isn't active, a `toImageSync` made then is never drawn and shows pink.
/// cached images made while it's away are dropped through [whenRegained], so they get made again.
abstract final class GpuAccess {
  static final _canLoseGpu = Platform.isIOS;

  /// inactive counts as away too, hidden only reaches dart once ios already took the gpu.
  static bool get isAvailable => !_canLoseGpu || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static final _regainCallbacks = <VoidCallback>{};
  static AppLifecycleListener? _lifecycleListener;

  /// runs [callback] once, the next time the app is active.
  static void whenRegained(VoidCallback callback) {
    _regainCallbacks.add(callback);
    _lifecycleListener ??= AppLifecycleListener(onResume: _onRegained);
  }

  static void _onRegained() {
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    for (final callback in _regainCallbacks) {
      callback();
    }
    _regainCallbacks.clear();
  }
}
