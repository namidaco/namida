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

  void _addPendingRequest({required String videoId, required VideoStreamsResult? streamResult}) {
    _hasPendingRequests = true;
    final db = _pendingRequestsDB;
    if (db == null) return;

    final vId = streamResult?.videoId ?? videoId;
    final key = "${vId}_${DateTime.now().millisecondsSinceEpoch}";
    final map = {
      'videoId': vId,
      'statsPlaybackUrl': streamResult?.statsPlaybackUrl,
      'statsWatchtimeUrl': streamResult?.statsWatchtimeUrl,
    };
    unawaited(db.put(key, map));
    _retryOnConnectionRestored();
  }

  Future<List<String>>? getPendingRequests() {
    return _pendingRequestsDB?.loadAllKeysResult();
  }

  void executePendingRequests() async {
    final db = _pendingRequestsDB;
    if (db == null) return;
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
          bool added = false;
          try {
            String? statsPlaybackUrl = value['statsPlaybackUrl'];
            String? statsWatchtimeUrl = value['statsWatchtimeUrl'];
            if (statsPlaybackUrl == null && _hasConnection) {
              final videoId = value['videoId'] ?? key.substring(0, 11);
              final streamsRes = await YoutubeInfoController.video.fetchVideoStreams(videoId, forceRequest: true);
              statsPlaybackUrl = streamsRes?.statsPlaybackUrl;
              statsWatchtimeUrl ??= streamsRes?.statsWatchtimeUrl;
            }
            if (statsPlaybackUrl != null && !didAccountChange()) {
              // -- we check beforehand to supress internal error
              final res = await YoutiPie.history.addVideoToHistory(
                statsPlaybackUrl: statsPlaybackUrl,
                statsWatchtimeUrl: statsWatchtimeUrl,
              );
              added = res.$1;
            }
          } catch (_) {}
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
      _retryOnConnectionRestored();
    } else {
      _hasPendingRequests = false;
    }

    completer.completeIfWasnt();
    _pendingRequestsCompleter = null;
  }

  Future<YTMarkVideoWatchedResult> markVideoWatched({required String videoId, required VideoStreamsResult? streamResult, bool errorOnMissingParam = true}) async {
    if (_dbOpenedAccId == null) return YTMarkVideoWatchedResult.noAccount; // no acc signed in
    if (!settings.youtube.markVideoWatched.value) return YTMarkVideoWatchedResult.userDenied;

    if (_hasPendingRequests) {
      executePendingRequests();
    }

    if (_pendingRequestsCompleter != null) {
      await _pendingRequestsCompleter!.future;
    }

    bool added = false;
    bool didRequest = false;

    if (_hasConnection && !_hasPendingRequests) {
      String? statsPlaybackUrl = streamResult?.statsPlaybackUrl;
      String? statsWatchtimeUrl = streamResult?.statsWatchtimeUrl;
      if (statsPlaybackUrl == null) {
        final streamsRes = await YoutubeInfoController.video.fetchVideoStreams(videoId, forceRequest: false);
        statsPlaybackUrl = streamsRes?.statsPlaybackUrl;
        statsWatchtimeUrl ??= streamsRes?.statsWatchtimeUrl;
      }
      if (statsPlaybackUrl != null || errorOnMissingParam) {
        didRequest = true;
        final res = await YoutiPie.history.addVideoToHistory(
          statsPlaybackUrl: statsPlaybackUrl,
          statsWatchtimeUrl: statsWatchtimeUrl,
        );
        added = res.$1;
      }
    }
    if (added) {
      return YTMarkVideoWatchedResult.marked;
    } else {
      // -- the handling of executing pending requests is different.
      // -- even if `added` is false due to missing params/etc, it will
      // -- properly get removed while executing pending.
      _addPendingRequest(videoId: videoId, streamResult: streamResult);
      return didRequest ? YTMarkVideoWatchedResult.failedAddedAsPending : YTMarkVideoWatchedResult.addedAsPending;
    }
  }

  Future<YoutiPieHistoryResult?> fetchHistory({ExecuteDetails? details}) {
    return YoutiPie.history.fetchHistory(details: details);
  }
}

enum YTMarkVideoWatchedResult {
  noAccount,
  userDenied,
  marked,
  addedAsPending,
  failedAddedAsPending,
}
