part of 'namida_channel.dart';

/// The new flutter update, calls AppLifecycleState.inactive whenever the app
/// loses focus, like swiping notification center, not ideal for what we need.
/// so we use a method channel whenever `onUserLeaveHint`, etc is called from FlutterActivity
class _NamidaChannelAndroid extends NamidaChannel {
  late final MethodChannel _channel;

  @override
  bool get canOpenFileInExplorer => false;
  @override
  Future<void>? openFileInExplorer(String filePath, {bool isDirectory = false}) => null;

  _NamidaChannelAndroid._init() {
    _channel = const MethodChannel('namida');

    _initLiseners();
  }

  bool _hasActivity = true;
  Future<void> Function()? _onActivityAttached;

  @override
  bool get hasActivity => _hasActivity;

  @override
  Future<void> whenActivityAttached(Future<void> Function() fn) async {
    _hasActivity = await _channel.invokeMethod<bool>('hasActivity') ?? true;
    if (_hasActivity) return fn();
    _onActivityAttached = fn;
  }

  @override
  bool get supportsAppIcons => true;
  @override
  Future<String?> _getEnabledAppIconKey() {
    return _channel.invokeMethod<String>('getEnabledAppIcon');
  }

  @override
  Future<void> _changeAppIcon(NamidaAppIcons type) async {
    await _channel.invokeMethod('changeAppIcon', {'key': type.name});
  }

  @override
  Future<void> setPipState({required int? width, required int? height, required bool isPlaying, required Rect? sourceRect}) async {
    final sourceRectLTRB = sourceRect == null ? null : [sourceRect.left.toInt(), sourceRect.top.toInt(), sourceRect.right.toInt(), sourceRect.bottom.toInt()];
    await _channel.invokeMethod('setPipState', {'width': width, 'height': height, 'isPlaying': isPlaying, 'sourceRect': sourceRectLTRB});
  }

  @override
  Future<void> showToast({
    required String message,
    required SnackDisplayDuration duration,
  }) async {
    final seconds = (duration.milliseconds / 1000).ceil();
    _channel.invokeMethod(
      'showToast',
      {
        "text": message,
        "seconds": seconds,
      },
    );
  }

  @override
  Future<Color?> getSystemAccentColor() => NamidaChannel._getSystemAccentColorFromChannel(_channel);

  @override
  Future<NetworkProxy?> getSystemProxy() async {
    final map = await _channel.invokeMapMethod<Object?, Object?>('getSystemProxy');
    return NetworkProxy.fromPlatformMap(map);
  }

  Future<void> Function()? _onSystemProxyChanged;

  @override
  void listenSystemProxyChanges(Future<void> Function() onChanged) {
    _onSystemProxyChanged = onChanged;
    _channel.invokeMethod('listenSystemProxy');
  }

  void Function()? _onLibraryRefreshRequested;

  @override
  void listenLibraryRefreshRequests(void Function() onRequested) {
    _onLibraryRefreshRequested = onRequested;
    _channel.invokeMethod('listenLibraryRefreshRequests');
  }

  @override
  Future<void> setAppProxy(NetworkProxy? proxy) async {
    final args = proxy?.toPlatformMap();
    await _channel.invokeMethod('setAppProxy', args);
  }

  @override
  Future<void> _setMulticastLockNative(bool enabled) async {
    await _channel.invokeMethod('setMulticastLock', {'enabled': enabled});
  }

  @override
  Future<void> sendBroadcast(String action, Map<String, Object?> extras) async {
    await _channel.invokeMethod('sendBroadcast', {'action': action, 'extras': extras});
  }

  @override
  Future<bool> sendSuperLyric({required String? title, required String? artist, required String? album, required String? text, required int startMS, required int endMS}) async {
    final sent = await _channel.invokeMethod<bool>('sendSuperLyric', {
      'title': title,
      'artist': artist,
      'album': album,
      'text': text,
      'startMS': startMS,
      'endMS': endMS,
    });
    return sent ?? false;
  }

  @override
  Future<void> releaseSuperLyric() async {
    await _channel.invokeMethod('releaseSuperLyric');
  }

  @override
  Future<void> setUsbDacHandlerEnabled(bool enabled) async {
    await _channel.invokeMethod('setUsbDacHandlerEnabled', {'enabled': enabled});
  }

  @override
  Future<void> logPreviousAbnormalExits() async {
    final reports = await _channel.invokeListMethod<Map>('consumeExitReports');
    if (reports == null) return;
    for (final report in reports) {
      final time = DateTime.fromMillisecondsSinceEpoch(report['timestamp'] as int);
      logger.error('previous session ended abnormally at $time', e: report['details']);
    }
  }

  @override
  Future<int> getPlatformSdk() async {
    final version = await _channel.invokeMethod<int>('sdk');
    return version!; // if null, the thrown exception is catched and retried eitherways.
  }

  @override
  Future<bool> consumeTrustedMediaCommand() async {
    try {
      final res = await _channel.invokeMethod<bool?>('consumeTrustedMediaCommand');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setMonoAudio(bool? enabled) async {
    final res = await _channel.invokeMethod<bool?>('setMonoAudio', {'enabled': enabled});
    return res ?? false;
  }

  @override
  Future<bool> setMusicAs({required String path, required List<SetMusicAsAction> types}) async {
    final t = <int>[];
    for (var e in types) {
      final n = _setMusicAsActionConverter[e];
      if (n != null) t.add(n);
    }
    final res = await _channel.invokeMethod<bool?>('setMusicAs', {'path': path, 'types': t});
    return res ?? false;
  }

  @override
  Future<bool> openSystemEqualizer(int? sessionId, {String? package}) async {
    final res = await _channel.invokeMethod<bool?>('openEqualizer', {
      'sessionId': sessionId,
      'package': package,
    });
    return res ?? false;
  }

  @override
  Future<bool> shareFiles(List<String> paths) async {
    final res = await _channel.invokeMethod<bool?>('shareFiles', {'paths': paths});
    return res ?? false;
  }

  @override
  Future<void> scanMediaFilesTry(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _channel.invokeMethod('scanMediaFiles', {'paths': paths});
    } catch (_) {}
  }

  @override
  Future<bool> openHomeWidgetSettings() async {
    final res = await _channel.invokeMethod<bool?>('openHomeWidgetSettings');
    return res ?? false;
  }

  @override
  Future<bool> openNamidaSync(String backupFolder, String musicFoldersJoined) async {
    try {
      final res = await _channel.invokeMethod(
        'openNamidaSync',
        {
          'backupPath': backupFolder,
          'musicFolders': musicFoldersJoined,
        },
      );
      return res ?? false;
    } on PlatformException catch (_) {
      // -- package doesn't exist
      return false;
    }
  }

  void _initLiseners() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onPipModeChanged':
          isInPip.value = call.arguments as bool;

        case 'onSystemProxyChanged':
          _onSystemProxyChanged?.call();

        case 'onLibraryRefreshRequested':
          _onLibraryRefreshRequested?.call();

        case 'onActivityAttached':
          _hasActivity = true;
          final onActivityAttached = _onActivityAttached;
          _onActivityAttached = null;
          onActivityAttached?.call();

        case 'onResume':
          for (final fn in _onResume) {
            fn();
          }

        case 'onUserLeaveHint':
          for (final fn in _onSuspending) {
            fn();
          }
        case 'onDestroy':
          for (final fn in _onDestroy) {
            fn();
          }
      }
    });
  }

  late final _setMusicAsActionConverter = {
    SetMusicAsAction.alarm: 4,
    SetMusicAsAction.notification: 2,
    SetMusicAsAction.ringtone: 1,
  };
}
