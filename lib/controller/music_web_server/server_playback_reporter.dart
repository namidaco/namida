// by claude
part of 'music_web_server_base.dart';

/// keeps the server of the playing item informed: now playing displays, and the play state jellyfin counts plays from.
/// any change only schedules a sync, which compares the player with what the server was last told and reports the difference.
/// requests go out one after another, so a quick skip can't reach the server before the start it ends.
class ServerNowPlayingReporter {
  static const _kSyncDelay = Duration(seconds: 1);
  static const _kRequestTimeout = Duration(seconds: 15);
  static const _kExitTimeout = Duration(seconds: 1);

  final ServerPlayerState Function() _getPlayerState;

  ServerNowPlayingReporter(this._getPlayerState);

  _NowPlayingSession? _session;
  Timer? _syncTimer;
  Timer? _progressTimer;
  Future<void> _lastReport = Future.value();

  void onItemChanged(String? path, {required int? durationMS}) {
    if (_session?.path != path) {
      end();
      if (path != null) _session = _NowPlayingSession.tryCreate(path, durationMS);
    }
    scheduleSync();
  }

  void scheduleSync() {
    if (_session == null) return;
    _syncTimer ??= Timer(_kSyncDelay, _sync);
  }

  /// the item stays, playing it again is not another play.
  void stop() {
    _cancelTimers();
    final session = _session;
    if (session == null || !session.isShown) return;
    final positionMS = session.estimatePositionMS(currentTimeMS);
    _report(session, _PlaybackReport.stopped, positionMS, session.speed);
  }

  void end() {
    stop();
    _session = null;
  }

  Future<void> waitForReports() => _lastReport.timeout(_kExitTimeout, onTimeout: () {});

  void _cancelTimers() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  void _sync({bool isProgressDue = false}) {
    _syncTimer?.cancel();
    _syncTimer = null;
    final session = _session;
    if (session == null) return;
    final player = _getPlayerState();
    final changeReport = session.computeChangeReport(player, currentTimeMS);
    if (changeReport == null && !isProgressDue) return;
    final report = changeReport ?? _PlaybackReport.progress;
    _report(session, report, player.positionMS, player.speed);
    _progressTimer?.cancel();
    _progressTimer = null;
    final interval = session.server._playbackProgressInterval;
    if (report.isPlaying && interval != null) {
      _progressTimer = Timer(interval, () => _sync(isProgressDue: true));
    }
  }

  void _report(_NowPlayingSession session, _PlaybackReport report, int positionMS, double speed) {
    session.setReported(report, positionMS, speed, currentTimeMS);
    _lastReport = _lastReport.then((_) => _sendNow(session, report, positionMS, speed));
  }

  Future<void> _sendNow(_NowPlayingSession session, _PlaybackReport report, int positionMS, double speed) async {
    try {
      await session.server._reportPlayback(session.id, report, positionMS, speed).timeout(_kRequestTimeout);
    } catch (_) {
      // -- best effort, the next report replaces a missed one
    }
  }
}

/// play counts for servers with [DirectoryIndexTypeTag.reportsListens]. history is the source, a listen that failed to
/// send is only remembered by its date until the server takes it, so the happy path writes nothing.
class ServerListensReporter {
  static final inst = ServerListensReporter._();
  ServerListensReporter._();

  static const _kMaxPendingPerServer = 2000;
  static const _kRequestTimeout = Duration(seconds: 30);

  late final _pendingFuture = _readPendingFile();
  bool _isFileWithPending = false;
  bool _isFlushing = false;
  bool _shouldFlushAgain = false;
  bool _isWaitingForConnection = false;

  Future<void> onListened(TrackWithDate twd) async {
    if (!settings.reportPlaybackToServers.value) return;
    final dir = DirectoryIndexServer.parseFromEncodedUrlPath(twd.track.path);
    if (!dir.type.check(DirectoryIndexTypeTag.reportsListens)) return;
    final serverKey = dir.toDbKey();
    final pending = await _pendingFuture;
    final dates = pending[serverKey] ??= <int>[];
    dates.add(twd.dateAdded);
    final excess = dates.length - _kMaxPendingPerServer;
    if (excess > 0) dates.removeRange(0, excess);
    await _flushAll();
  }

  Future<void> _flushAll() async {
    if (_isFlushing) {
      _shouldFlushAgain = true;
      return;
    }
    _isFlushing = true;
    try {
      final pending = await _pendingFuture;
      do {
        _shouldFlushAgain = false;
        final serverKeys = pending.keys.toFixedList(); // -- listens can add servers while sending
        for (final serverKey in serverKeys) {
          await _flushServer(serverKey, pending);
        }
        await _savePending(pending);
      } while (_shouldFlushAgain);
    } finally {
      _isFlushing = false;
    }
  }

  Future<void> _flushServer(String serverKey, Map<String, List<int>> pending) async {
    final dir = DirectoryIndexServer.parseFromEncodedUrlPath(serverKey);
    final server = dir.toWebServer();
    if (server == null) {
      // -- kept while the server is still configured, it's only missing auth.
      if (!settings.directoriesToScan.value.contains(dir)) pending.remove(serverKey);
      return;
    }
    while (true) {
      final dates = pending[serverKey];
      if (dates == null || dates.isEmpty) return;
      final batchDates = dates.take(server._listensBatchSize).toSet();
      final listens = _listensFromHistory(batchDates);
      if (listens.isNotEmpty) {
        final result = await server._reportListens(listens).timeout(_kRequestTimeout, onTimeout: () => _ListensReportResult.retryLater);
        if (result == _ListensReportResult.retryLater) {
          _retryOnConnectionRestored();
          return;
        }
      }
      dates.removeWhere(batchDates.contains);
    }
  }

  /// listens removed from history since are dropped.
  List<_ServerListen> _listensFromHistory(Set<int> dates) {
    final history = HistoryController.inst.historyMap.value;
    final listens = <_ServerListen>[];
    for (final dateMS in dates) {
      final day = dateMS.toDaysSince1970();
      final dayTracks = history[day];
      if (dayTracks == null) continue;
      final twd = dayTracks.firstWhereEff((e) => e.dateAdded == dateMS && e.track.isNetwork);
      if (twd == null) continue;
      final id = MusicWebServer.baseUrlToId(twd.track.path);
      if (id == null) continue;
      listens.add((id: id, dateMS: dateMS));
    }
    return listens;
  }

  void _retryOnConnectionRestored() {
    if (_isWaitingForConnection) return;
    _isWaitingForConnection = true;
    ConnectivityController.inst.registerOnConnectionRestored(_onConnectionRestored);
  }

  void _onConnectionRestored() {
    _isWaitingForConnection = false;
    if (settings.reportPlaybackToServers.value) _flushAll();
  }

  Future<Map<String, List<int>>> _readPendingFile() async {
    final pending = <String, List<int>>{};
    final json = await File(AppPaths.SERVERS_PENDING_LISTENS).readAsJson();
    if (json is Map) {
      for (final e in json.entries) {
        try {
          final dates = e.value as List;
          pending[e.key as String] = dates.cast<int>().toList();
        } catch (_) {}
      }
    }
    _isFileWithPending = pending.isNotEmpty;
    return pending;
  }

  Future<void> _savePending(Map<String, List<int>> pending) async {
    pending.removeWhere((_, dates) => dates.isEmpty);
    final hasPending = pending.isNotEmpty;
    if (!hasPending && !_isFileWithPending) return;
    final file = File(AppPaths.SERVERS_PENDING_LISTENS);
    if (hasPending) {
      await file.writeAsJsonAtomic(pending);
    } else {
      await file.tryDeleting();
    }
    _isFileWithPending = hasPending;
  }
}

class _NowPlayingSession {
  final MusicWebServer server;
  final String id;
  final String path;
  final int? durationMS;

  _NowPlayingSession._(this.server, this.id, this.path, this.durationMS);

  static _NowPlayingSession? tryCreate(String path, int? durationMS) {
    if (!path.startsWith('http')) return null;
    String? id;
    final dir = DirectoryIndexServer.parseFromEncodedUrlPath(path, parseIdCallback: (parsedId) => id = parsedId);
    if (!dir.type.check(DirectoryIndexTypeTag.reportsPlayback)) return null;
    final server = dir.toWebServer();
    final itemId = id;
    if (server == null || itemId == null) return null;
    return _NowPlayingSession._(server, itemId, path, durationMS);
  }

  static const _kMaxDriftMS = 2000;

  _PlaybackReport? _lastReport;
  int _positionMS = 0;
  int _positionAtMS = 0;
  double speed = 1.0;

  bool get _isPlaying => _lastReport?.isPlaying ?? false;
  bool get isShown => _lastReport != null && _lastReport != _PlaybackReport.stopped;

  void setReported(_PlaybackReport report, int positionMS, double speed, int nowMS) {
    _lastReport = report;
    _positionMS = positionMS;
    _positionAtMS = nowMS;
    this.speed = speed;
  }

  /// null when the server already shows what [player] is doing.
  _PlaybackReport? computeChangeReport(ServerPlayerState player, int nowMS) {
    final wasPlaying = _isPlaying;
    if (player.isPlaying != wasPlaying) {
      if (!player.isPlaying) return _PlaybackReport.paused;
      return _lastReport == null ? _PlaybackReport.started : _PlaybackReport.resumed;
    }
    if (!isShown) return null;
    final driftMS = (player.positionMS - estimatePositionMS(nowMS)).abs();
    final didSpeedChange = wasPlaying && player.speed != speed;
    if (driftMS <= _kMaxDriftMS && !didSpeedChange) return null;
    return wasPlaying ? _PlaybackReport.progress : _PlaybackReport.paused;
  }

  /// where the server thinks the player is.
  int estimatePositionMS(int nowMS) {
    final elapsedMS = _isPlaying ? (nowMS - _positionAtMS) * speed : 0;
    final positionMS = _positionMS + elapsedMS.round();
    final durationMS = this.durationMS;
    if (durationMS == null || durationMS <= 0) return positionMS;
    return positionMS.withMaximum(durationMS);
  }
}

enum _PlaybackReport {
  started(isPlaying: true),
  resumed(isPlaying: true),
  paused(isPlaying: false),
  progress(isPlaying: true),
  stopped(isPlaying: false),
  ;

  final bool isPlaying;
  const _PlaybackReport({required this.isPlaying});
}

enum _ListensReportResult {
  sent,
  rejected,
  retryLater,
  ;

  static const _kTemporaryStatusCodes = {401, 403, 408, 429};

  /// no response, server errors and auth problems can pass later, anything else would fail the same way again.
  static _ListensReportResult fromStatusCode(int? statusCode) {
    if (statusCode == null || statusCode >= 500) return retryLater;
    return _kTemporaryStatusCodes.contains(statusCode) ? retryLater : rejected;
  }
}

typedef _ServerListen = ({String id, int dateMS});

typedef ServerPlayerState = ({bool isPlaying, int positionMS, double speed});
