// by claude
part of '../youtube_info_controller.dart';

/// tells youtube what was really played, like its own player does: the start once per play, then the played parts.
/// reports go out one after another, so the played parts can't reach youtube before their start.
class YoutubeWatchReporter {
  /// the first tick can come just after the item starts, the second one means a full second was played.
  static const _kTicksBeforeStart = 2;
  static const _kTicksBetweenReports = 40;
  static const _kExitTimeout = Duration(seconds: 1);

  /// null when nothing should be reported.
  final String? Function() getAccountId;

  /// null until the current streams are known.
  final YTStatsUrls? Function() getStatsUrls;
  final bool Function() hasConnection;
  final Future<void> Function(YTWatchReport report) send;

  YoutubeWatchReporter({
    required this.getAccountId,
    required this.getStatsUrls,
    required this.hasConnection,
    required this.send,
  });

  _WatchSession? _session;
  Future<void> _lastReport = Future.value();

  /// the source of an item can be set more than once in the same play.
  void onItemStarted(String videoId) => _session ??= _WatchSession(videoId);

  void onItemChanged() {
    reportPlayedParts();
    _session = null;
  }

  /// called each second while playing, [positionMS] is null for live videos.
  void onSecondPlayed(int? positionMS, int seekCount) {
    final session = _session;
    if (session == null) return;
    session.addTick(positionMS, seekCount);
    if (session.didReportStart) {
      if (session.unreportedTicks >= _kTicksBetweenReports && hasConnection()) reportPlayedParts();
    } else if (session.unreportedTicks >= _kTicksBeforeStart) {
      _reportStart(session);
    }
  }

  void _reportStart(_WatchSession session) {
    final accountId = getAccountId();
    if (accountId == null) return;
    final urls = getStatsUrls();
    if (urls == null) return;
    session.accountId = accountId;
    session.watchtimeUrl = urls.watchtimeUrl;
    _report(session.createReport(accountId, urls.playbackUrl, null));
  }

  void reportPlayedParts() {
    final session = _session;
    final accountId = session?.accountId;
    final watchtimeUrl = session?.watchtimeUrl;
    if (session == null || accountId == null || watchtimeUrl == null) return;
    final segments = session.takeSegments();
    if (segments.isEmpty) return;
    _report(session.createReport(accountId, watchtimeUrl, segments));
  }

  void _report(YTWatchReport report) {
    _lastReport = _lastReport.then((_) => send(report)).catchError(logger.report);
  }

  Future<void> waitForReports() => _lastReport.timeout(_kExitTimeout, onTimeout: () {});
}

class _WatchSession {
  final String videoId;
  final playbackId = YoutiPie.history.createPlaybackId();

  _WatchSession(this.videoId);

  /// the account that got the start, the played parts belong to it.
  String? accountId;
  String? watchtimeUrl;
  bool get didReportStart => accountId != null;

  int unreportedTicks = 0;

  var _segments = <YoutiPieWatchSegment>[];
  int _startMS = 0;
  int _endMS = 0;
  int? _seekCount;

  void addTick(int? positionMS, int seekCount) {
    unreportedTicks++;
    if (positionMS == null) return;
    // -- repeating can go back without a seek
    if (seekCount != _seekCount || positionMS < _endMS) {
      _closeSegment();
      _startMS = positionMS;
      _seekCount = seekCount;
    }
    _endMS = positionMS;
  }

  void _closeSegment() {
    if (_endMS > _startMS) _segments.add((startMS: _startMS, endMS: _endMS));
    _startMS = _endMS;
  }

  List<YoutiPieWatchSegment> takeSegments() {
    _closeSegment();
    final segments = _segments;
    _segments = [];
    unreportedTicks = 0;
    return segments;
  }

  YTWatchReport createReport(String accountId, String? statsUrl, List<YoutiPieWatchSegment>? segments) {
    return YTWatchReport(
      accountId: accountId,
      videoId: videoId,
      playbackId: playbackId,
      statsUrl: statsUrl,
      positionMS: _endMS,
      segments: segments,
    );
  }
}

class YTWatchReport {
  final String accountId;
  final String videoId;
  final String playbackId;
  final String? statsUrl;
  final int positionMS;

  /// null for the start of a play.
  final List<YoutiPieWatchSegment>? segments;

  const YTWatchReport({
    required this.accountId,
    required this.videoId,
    required this.playbackId,
    required this.statsUrl,
    required this.positionMS,
    required this.segments,
  });

  /// pending videos saved by older versions only have the video id and the urls, they count as a start.
  factory YTWatchReport.fromJson(String accountId, String key, Map<String, dynamic> json) {
    final segments = json['segments'] as List?;
    return YTWatchReport(
      accountId: accountId,
      videoId: json['videoId'] as String? ?? key.substring(0, 11),
      playbackId: json['playbackId'] as String? ?? YoutiPie.history.createPlaybackId(),
      statsUrl: json[_getStatsUrlKey(segments)] as String?,
      positionMS: json['positionMS'] as int? ?? 0,
      segments: segments?.map((e) => (startMS: e[0] as int, endMS: e[1] as int)).toFixedList(),
    );
  }

  static String _getStatsUrlKey(List? segments) => segments == null ? 'statsPlaybackUrl' : 'statsWatchtimeUrl';

  Map<String, dynamic> toJson() => {
    'videoId': videoId,
    'playbackId': playbackId,
    _getStatsUrlKey(segments): statsUrl,
    'positionMS': positionMS,
    'segments': ?segments?.map((e) => [e.startMS, e.endMS]).toFixedList(),
  };
}

typedef YTStatsUrls = ({String? playbackUrl, String? watchtimeUrl});
