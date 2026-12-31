// by claude
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:nampack/reactive/reactive.dart';
import 'package:youtipie/class/account_identity.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/streams/video_streams_result.dart';
import 'package:youtipie/class/videos/video_playability.dart';
import 'package:youtipie/class/youtipie_feed/user_channel_info.dart';
import 'package:youtipie/youtipie.dart' hide logger;

import 'package:namida/controller/connectivity.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

void main() {
  const urls = (playbackUrl: 'playback', watchtimeUrl: 'watchtime');

  late List<YTWatchReport> reports;
  late String? accountId;
  late YTStatsUrls? currentUrls;
  late bool hasConnection;
  late Future<void> Function(YTWatchReport report) send;
  late YoutubeWatchReporter reporter;
  late int positionMS;
  late int seekCount;

  setUp(() {
    reports = [];
    accountId = 'account';
    currentUrls = urls;
    hasConnection = true;
    send = (report) async => reports.add(report);
    reporter = YoutubeWatchReporter(
      getAccountId: () => accountId,
      getStatsUrls: () => currentUrls,
      hasConnection: () => hasConnection,
      send: (report) => send(report),
    );
    positionMS = 0;
    seekCount = 0;
  });

  void startItem(String videoId) {
    reporter.onItemChanged();
    positionMS = 0;
    reporter.onItemStarted(videoId);
  }

  void playSeconds(int seconds) {
    for (int i = 0; i < seconds; i++) {
      positionMS += 1000;
      reporter.onSecondPlayed(positionMS, seekCount);
    }
  }

  void seek(int toMS) {
    seekCount++;
    positionMS = toMS;
  }

  Future<List<String>> sent() async {
    await pumpEventQueue();
    return reports.map((e) {
      final segments = e.segments;
      if (segments == null) return '${e.videoId} start';
      return '${e.videoId} ${segments.map((s) => '${s.startMS ~/ 1000}-${s.endMS ~/ 1000}').join(',')}';
    }).toList();
  }

  test('skipped or never played', () async {
    startItem('loaded');
    reporter.reportPlayedParts();
    startItem('skipped');
    playSeconds(1);
    startItem('next');
    expect(await sent(), isEmpty);
  });

  test('second ticks without a started item', () async {
    startItem('a');
    reporter.onItemChanged();
    playSeconds(50);
    expect(await sent(), isEmpty);
  });

  test('start then parts', () async {
    startItem('a');
    playSeconds(2);
    expect(await sent(), ['a start']);
    playSeconds(38);
    expect(await sent(), ['a start', 'a 1-40']);
    playSeconds(5);
    startItem('b');
    expect(await sent(), ['a start', 'a 1-40', 'a 40-45']);
    expect(reports.map((e) => e.playbackId).toSet().length, 1);
    expect(reports.map((e) => e.statsUrl), ['playback', 'watchtime', 'watchtime']);
  });

  test('pause and resume', () async {
    startItem('a');
    playSeconds(5);
    reporter.reportPlayedParts();
    reporter.reportPlayedParts();
    playSeconds(3);
    reporter.reportPlayedParts();
    expect(await sent(), ['a start', 'a 1-5', 'a 5-8']);
  });

  test('seeks and repeating leave out what was not played', () async {
    startItem('a');
    playSeconds(5);
    seek(100000);
    playSeconds(3);
    seek(20000);
    playSeconds(4);
    positionMS = 0;
    playSeconds(3);
    reporter.onItemChanged();
    expect(await sent(), ['a start', 'a 1-5,101-103,21-24,1-3']);
  });

  test('seek while paused', () async {
    startItem('a');
    playSeconds(5);
    reporter.reportPlayedParts();
    seek(300000);
    playSeconds(3);
    reporter.onItemChanged();
    expect(await sent(), ['a start', 'a 1-5', 'a 301-303']);
  });

  test('source set again in the same play', () async {
    startItem('a');
    playSeconds(3);
    reporter.onItemStarted('a');
    playSeconds(3);
    reporter.onItemChanged();
    expect(await sent(), ['a start', 'a 1-6']);
  });

  test('same video in a row', () async {
    startItem('a');
    playSeconds(3);
    startItem('a');
    playSeconds(3);
    expect(await sent(), ['a start', 'a 1-3', 'a start']);
    expect(reports.first.playbackId, isNot(reports.last.playbackId));
  });

  test('streams known later', () async {
    currentUrls = null;
    startItem('a');
    playSeconds(10);
    expect(await sent(), isEmpty);
    currentUrls = urls;
    playSeconds(1);
    reporter.onItemChanged();
    expect(await sent(), ['a start', 'a 1-11']);
  });

  test('signed out or turned off', () async {
    accountId = null;
    startItem('a');
    playSeconds(100);
    reporter.onItemChanged();
    expect(await sent(), isEmpty);
  });

  test('no watch time url', () async {
    currentUrls = (playbackUrl: 'playback', watchtimeUrl: null);
    startItem('a');
    playSeconds(50);
    reporter.onItemChanged();
    expect(await sent(), ['a start']);
  });

  test('live', () async {
    reporter.onItemStarted('live');
    for (int i = 0; i < 100; i++) {
      reporter.onSecondPlayed(null, 0);
    }
    reporter.onItemChanged();
    expect(await sent(), ['live start']);
  });

  test('offline', () async {
    hasConnection = false;
    startItem('a');
    playSeconds(200);
    expect(await sent(), ['a start']);
    reporter.reportPlayedParts();
    expect(await sent(), ['a start', 'a 1-200']);
  });

  test('one after another, also after an error', () async {
    final startCompleter = Completer<void>();
    send = (report) async {
      if (report.segments == null && report.videoId == 'a') await startCompleter.future;
      reports.add(report);
    };
    startItem('a');
    playSeconds(5);
    startItem('b');
    playSeconds(2);
    expect(await sent(), isEmpty);
    startCompleter.completeError(StateError('failed'));
    expect(await sent(), ['a 1-5', 'b start']);
    await reporter.waitForReports();
  });

  test('exit does not wait for a stuck report', () async {
    send = (_) => Completer<void>().future;
    startItem('a');
    playSeconds(2);
    final stopwatch = Stopwatch()..start();
    await reporter.waitForReports();
    expect(stopwatch.elapsedMilliseconds, lessThan(3000));
  });

  group('pending json', () {
    YTWatchReport reload(YTWatchReport report) {
      final json = jsonDecode(jsonEncode(report.toJson())) as Map<String, dynamic>;
      return YTWatchReport.fromJson('account', '${report.videoId}_123', json);
    }

    test('start and parts', () async {
      startItem('a');
      playSeconds(5);
      seek(60000);
      playSeconds(3);
      reporter.onItemChanged();
      await sent();
      for (final report in reports) {
        final reloaded = reload(report);
        expect(reloaded.playbackId, report.playbackId);
        expect(reloaded.statsUrl, report.statsUrl);
        expect(reloaded.positionMS, report.positionMS);
        expect(reloaded.segments, report.segments);
      }
    });

    test('older versions', () {
      final report = YTWatchReport.fromJson('account', 'jNQXAC9IVRw_1700000000000', {'statsPlaybackUrl': 'playback', 'statsWatchtimeUrl': 'watchtime'});
      expect(report.videoId, 'jNQXAC9IVRw');
      expect(report.statsUrl, 'playback');
      expect(report.segments, isNull);
      expect(report.playbackId.length, 16);
    });
  });

  group('pending db', () {
    const videoId = 'jNQXAC9IVRw';
    final history = YoutubeInfoController.history;
    late Directory dir;

    void setAccount(String id) {
      final account = UserChannelInfo(
        identity: const AccountIdentity.legacy(),
        id: id,
        handler: '',
        title: id,
        thumbnails: const [],
      );
      (YoutiPie.activeAccountDetails as Rxn<UserChannelInfo?>).value = account;
      history.onAccountChanged();
    }

    Future<List<String>> pendingOf(String accountId) async {
      await history.watchReporter.waitForReports();
      final pending = await DBWrapper.open(dir.path, 'pending_history_$accountId').loadEverythingKeyedResult();
      return pending.values.map((e) => e['segments'] == null ? 'start' : '${e['segments']}').toList();
    }

    void playSeconds(int seconds) {
      for (int i = 1; i <= seconds; i++) {
        history.watchReporter.onSecondPlayed(i * 1000, 0);
      }
    }

    setUpAll(() {
      dir = Directory.systemTemp.createTempSync('namida_watch_reporter_test');
      history.init(dir.path);
      YoutubeInfoController.current.currentYTStreams.value = _createStreams(videoId);
    });
    tearDownAll(() => NamicoDBWrapper.suspend(() => dir.delete(recursive: true)));

    test('offline reports in the same millisecond', () async {
      setAccount('A');
      history.watchReporter.onItemStarted(videoId);
      playSeconds(5);
      history.watchReporter.reportPlayedParts();
      playSeconds(3);
      history.watchReporter.onItemChanged();
      expect(await pendingOf('A'), ['start', '[[1000, 5000]]', '[[1000, 3000]]']);
    });

    test('account switched while playing', () async {
      setAccount('B');
      history.watchReporter.onItemStarted(videoId);
      playSeconds(5);
      expect(await pendingOf('B'), ['start']);
      setAccount('C');
      history.watchReporter.onItemChanged();
      expect(await pendingOf('C'), isEmpty);
      expect(await pendingOf('B'), ['start']);
    });

    test('failed reports are tried once more then dropped', () async {
      const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
      final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => ['wifi']);
      await ConnectivityController.inst.initialize();
      int attempts = 0;
      YoutiPie.checkHasConnection = () {
        attempts++;
        throw StateError('failed');
      };

      setAccount('D');
      history.watchReporter.onItemStarted(videoId);
      playSeconds(5);
      expect(await pendingOf('D'), ['start']);
      expect(attempts, 1);
      history.watchReporter.onItemChanged();
      expect(await pendingOf('D'), ['[[1000, 5000]]']);
      expect(attempts, 3);
    });
  });
}

VideoStreamsResult _createStreams(String videoId) {
  return VideoStreamsResult(
    videoId: videoId,
    client: null,
    didChangeClientInternally: false,
    info: null,
    overlay: null,
    mixedStreams: [_FakeStream()],
    videoStreams: const [],
    audioStreams: const [],
    audioStreamsOrganizedByLanguage: null,
    hlsManifestUrl: null,
    dashManifestUrl: null,
    serverAbrStreamingUrl: null,
    loudnessDBData: null,
    expiresAt: null,
    statsPlaybackUrl: 'playback',
    statsWatchtimeUrl: 'watchtime',
    playability: _FakePlayability(),
    endscreens: const [],
    captions: const [],
  );
}

class _FakeStream extends Fake implements VideoStream {}

class _FakePlayability extends Fake implements VideoPlayabilty {}
