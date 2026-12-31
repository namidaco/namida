part of '../youtube_info_controller.dart';

class _YoutubeHistoryLinker {
  final String? Function() activeAccId;
  _YoutubeHistoryLinker(this.activeAccId);

  late String _dbDirectory;
  void init(String directory) {
    _dbDirectory = directory;
    _ensureDBOpened();
  }

  void onAccountChanged() => _ensureDBOpened();

  void _retryOnConnectionRestored() {
    ConnectivityController.inst.registerOnConnectionRestored(_onConnectionRestored);
  }

  void _onConnectionRestored() {
    if (_hasPendingRequests) executePendingRequests();
  }

  String? _dbOpenedAccId;
  void _ensureDBOpened() {
    final accId = activeAccId();
    if (accId == _dbOpenedAccId) return; // if both null, means no db will be opened, meaning db operations will not execute.. keikaku dori

    _dbOpenedAccId = accId;
    _pendingRequestsDBIdle?.close();
    _pendingRequestsDBIdle = null;
    _pendingRequestsCompleter?.completeIfWasnt();
    _pendingRequestsCompleter = null;
    if (accId == null) return;
    final db = DBWrapper.open(_dbDirectory, 'pending_history_$accId');
    _pendingRequestsDBIdle = db;
    db.claimFreeSpaceAndCheckpoint().ignore(); // -- can be closed before this finishes
    _hasPendingRequests = true;
    executePendingRequests();
  }

  DBWrapperAsync? _pendingRequestsDBIdle;
  DBWrapperAsync? get _pendingRequestsDB {
    _ensureDBOpened();
    return _pendingRequestsDBIdle;
  }

  bool get _hasConnection => ConnectivityController.inst.hasConnection;

  bool _hasPendingRequests = true;

  Completer<void>? _pendingRequestsCompleter;

  int _addedPendingCount = 0;

  void _addPendingRequest(YTWatchReport report) {
    final db = _pendingRequestsDB;
    if (db == null || report.accountId != _dbOpenedAccId) return;

    _hasPendingRequests = true;
    // -- the start and the played parts can be added in the same millisecond
    final key = "${report.videoId}_${DateTime.now().millisecondsSinceEpoch}_${_addedPendingCount++}";
    unawaited(db.put(key, report.toJson()));
    _retryOnConnectionRestored();
  }

  Future<List<String>>? getPendingRequests() {
    return _pendingRequestsDB?.loadAllKeysResult();
  }

  void executePendingRequests() async {
    final db = _pendingRequestsDB;
    final accountId = _dbOpenedAccId;
    if (db == null || accountId == null) return;
    if (!_hasConnection) {
      _retryOnConnectionRestored();
      return;
    }
    if (!settings.youtube.markVideoWatched.value) return;

    if (_pendingRequestsCompleter != null) {
      // -- already executing
      return;
    }

    final completer = _pendingRequestsCompleter = Completer<void>();
    bool didAccountChange() => _pendingRequestsCompleter != completer;
    _hasPendingRequests = false; // -- more can be added while executing

    final queue = Queue(parallel: 1);

    bool hadError = false;

    int itemsAddedToQueue = 0;

    var pendingRequests = const <String, Map<String, dynamic>>{};
    try {
      pendingRequests = await db.loadEverythingKeyedResult();
    } catch (_) {
      hadError = true;
    }

    for (final e in pendingRequests.entries) {
      if (didAccountChange()) break;
      if (!_hasConnection) {
        hadError = true;
        break;
      }

      itemsAddedToQueue++;

      queue.add(
        () async {
          if (hadError || didAccountChange()) return;
          if (!_hasConnection) {
            hadError = true;
            return;
          }

          final key = e.key;
          final value = e.value;
          final report = YTWatchReport.fromJson(accountId, key, value);
          final added = await _requestWatchReport(report, forceRequest: true);
          if (didAccountChange()) return; // -- db is closed
          if (added || _hasConnection) {
            // had connection but didnt mark. idc
            unawaited(db.delete(key));
          } else {
            hadError = true; // no connection, will not proceed anymore
          }
        },
      );
    }

    if (itemsAddedToQueue > 0) await queue.onComplete;

    if (didAccountChange()) return;

    if (hadError) {
      _hasPendingRequests = true;
      _retryOnConnectionRestored();
    }

    completer.completeIfWasnt();
    _pendingRequestsCompleter = null;
  }

  late final watchReporter = YoutubeWatchReporter(
    getAccountId: _getReportingAccountId,
    getStatsUrls: _getCurrentStatsUrls,
    hasConnection: () => _hasConnection,
    send: _sendWatchReport,
  );

  String? _getReportingAccountId() => settings.youtube.markVideoWatched.value ? _dbOpenedAccId : null;

  static YTStatsUrls? _getCurrentStatsUrls() {
    final streams = YoutubeInfoController.current.currentYTStreams.value;
    if (streams == null) return null;
    if (streams.audioStreams.isEmpty && streams.mixedStreams.isEmpty) return null;
    return (playbackUrl: streams.statsPlaybackUrl, watchtimeUrl: streams.statsWatchtimeUrl);
  }

  Future<void> _sendWatchReport(YTWatchReport report) async {
    if (_hasPendingRequests) {
      executePendingRequests();
    }

    if (_pendingRequestsCompleter != null) {
      await _pendingRequestsCompleter!.future;
    }

    // -- switched to another account or turned off since
    if (report.accountId != _getReportingAccountId()) return;

    final canRequest = _hasConnection && !_hasPendingRequests;
    final didSend = canRequest && await _requestWatchReport(report, forceRequest: false);
    if (didSend) return;

    _addPendingRequest(report);
    if (canRequest && report.segments == null) {
      snackyy(message: 'Failed to mark video as watched, will retry later.', top: false, isError: true);
    }
  }

  Future<bool> _requestWatchReport(YTWatchReport report, {required bool forceRequest}) async {
    try {
      String? statsUrl = report.statsUrl;
      final segments = report.segments;
      if (segments != null) {
        if (statsUrl == null) return false;
        return await YoutiPie.history.addWatchTime(
          statsWatchtimeUrl: statsUrl,
          playbackId: report.playbackId,
          positionMS: report.positionMS,
          segments: segments,
        );
      }

      if (statsUrl == null) {
        final streamsRes = await YoutubeInfoController.video.fetchVideoStreams(report.videoId, forceRequest: forceRequest);
        statsUrl = streamsRes?.statsPlaybackUrl;
        if (statsUrl == null || report.accountId != _dbOpenedAccId) return false;
      }
      return await YoutiPie.history.addVideoToHistory(
        statsPlaybackUrl: statsUrl,
        playbackId: report.playbackId,
        positionMS: report.positionMS,
      );
    } catch (_) {
      return false;
    }
  }

  Future<YoutiPieHistoryResult?> fetchHistory({ExecuteDetails? details}) {
    return YoutiPie.history.fetchHistory(details: details);
  }
}
