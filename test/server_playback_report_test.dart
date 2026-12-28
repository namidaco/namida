// by claude
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/controller/directory_index.dart';
import 'package:namida/controller/music_web_server/music_web_server_base.dart';

void main() {
  const kSynced = Duration(milliseconds: 1300);

  late HttpServer fakeServer;
  late List<Uri> requests;
  late List<({String endpoint, Map<String, dynamic> info})> jellyfinReports;
  late List<String> extensions;
  late _FakePlayer player;
  late ServerNowPlayingReporter reporter;
  late String Function(String id) pathOf;

  void useServer(DirectoryIndexType type) {
    final dir = DirectoryIndexServer.raw('http://127.0.0.1:${fakeServer.port}', type, 'user');
    debugCreateServer(dir, 'password');
    final serverUri = Uri.parse(dir.toDbKey());
    pathOf = (id) => serverUri.replace(queryParameters: {...serverUri.queryParameters, 'd': id}).toString();
  }

  setUp(() async {
    requests = [];
    jellyfinReports = [];
    extensions = ['songLyrics', 'playbackReport'];
    player = _FakePlayer();
    reporter = ServerNowPlayingReporter(() => player.state);
    fakeServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    fakeServer.listen((request) async {
      final body = await utf8.decodeStream(request);
      final endpoint = request.uri.path;
      requests.add(request.uri);
      if (endpoint.startsWith('/Sessions/Playing')) jellyfinReports.add((endpoint: endpoint, info: jsonDecode(body) as Map<String, dynamic>));
      final response = switch (endpoint) {
        '/Users/AuthenticateByName' => {
          'AccessToken': 'token',
          'User': {'Id': 'user_id'},
        },
        '/rest/getOpenSubsonicExtensions' => {
          'subsonic-response': {
            'status': 'ok',
            'openSubsonicExtensions': [
              for (final name in extensions)
                {
                  'name': name,
                  'versions': <int>[1],
                },
            ],
          },
        },
        _ => {
          'subsonic-response': {'status': 'ok'},
        },
      };
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(response));
      await request.response.close();
    });
  });
  tearDown(() async {
    reporter.end();
    await reporter.waitForReports();
    await fakeServer.close(force: true);
  });

  Iterable<Map<String, String>> reportsOf(String endpoint) => requests.where((e) => e.path == endpoint).map((e) => e.queryParameters);
  List<String> statesSent() => reportsOf('/rest/reportPlayback').map((e) => '${e['mediaId']} ${e['state']}').toList();
  int lastPositionMS() => int.parse(reportsOf('/rest/reportPlayback').last['positionMs']!);

  void playItem(String id, {int durationMS = 200000}) {
    player.seek(0);
    player.setPlaying(true);
    reporter.onItemChanged(pathOf(id), durationMS: durationMS);
  }

  group('subsonic with playbackReport', () {
    setUp(() => useServer(.subsonic));

    test('pause, seek, resume and stop carry the position', () async {
      playItem('a');
      await Future<void>.delayed(kSynced);
      expect(statesSent(), ['a playing']);
      expect(lastPositionMS(), closeTo(1000, 300));

      player.seek(90000);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent(), ['a playing', 'a playing']);
      expect(lastPositionMS(), closeTo(91000, 300));

      player.setPlaying(false);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent().last, 'a paused');
      final pausedPositionMS = lastPositionMS();
      expect(pausedPositionMS, closeTo(91300, 400));

      player.seek(30000);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent().last, 'a paused');
      expect(lastPositionMS(), 30000);

      player.setPlaying(true);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent().last, 'a playing');
      expect(lastPositionMS(), closeTo(31000, 300));

      reporter.stop();
      await reporter.waitForReports();
      expect(statesSent().last, 'a stopped');
      expect(lastPositionMS(), closeTo(31300, 400));

      expect(statesSent().length, 6);
      expect(reportsOf('/rest/reportPlayback').every((e) => e['ignoreScrobble'] == 'true' && e['mediaType'] == 'song'), isTrue);
      expect(reportsOf('/rest/scrobble'), isEmpty);
      expect(reportsOf('/rest/getOpenSubsonicExtensions').length, 1);
    });

    test('a song starting over and a speed change are sent, republishing is not', () async {
      playItem('a', durationMS: 60000);
      player.seek(58000);
      await Future<void>.delayed(kSynced);
      for (int i = 0; i < 5; i++) {
        reporter.onItemChanged(pathOf('a'), durationMS: 60000);
      }
      await Future<void>.delayed(kSynced);
      expect(statesSent(), ['a playing']);

      player.seek(0);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent(), ['a playing', 'a playing']);
      expect(lastPositionMS(), closeTo(1000, 300));

      player.setSpeed(2.0);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(reportsOf('/rest/reportPlayback').last['playbackRate'], '2.0');
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent().length, 3);
    });

    test('only what lasts is sent, in order', () async {
      // -- the play state changes before the new item is published
      reporter.onItemChanged(pathOf('restored'), durationMS: 200000);
      player.setPlaying(true);
      reporter.onItemChanged(pathOf('restored'), durationMS: 200000);
      playItem('a');
      await Future<void>.delayed(kSynced);
      playItem('skipped');
      playItem('b');
      player.setPlaying(false);
      reporter.scheduleSync();
      player.setPlaying(true);
      reporter.scheduleSync();
      await Future<void>.delayed(kSynced);
      expect(statesSent(), ['a playing', 'a stopped', 'b playing']);

      // -- closing the player
      player.setPlaying(false);
      reporter.scheduleSync();
      reporter.end();
      await Future<void>.delayed(kSynced);
      expect(statesSent(), ['a playing', 'a stopped', 'b playing', 'b stopped']);
    });

    test('local items send nothing', () async {
      player.setPlaying(true);
      reporter.onItemChanged('/storage/emulated/0/Music/a.mp3', durationMS: 200000);
      reporter.onItemChanged(null, durationMS: null);
      await Future<void>.delayed(kSynced);
      expect(requests.where((e) => e.path != '/rest/ping'), isEmpty);
    });
  });

  test('subsonic without playbackReport only gets the start and resume', () async {
    extensions = ['songLyrics'];
    useServer(.subsonic);
    playItem('a');
    await Future<void>.delayed(kSynced);
    player.seek(90000);
    reporter.scheduleSync();
    await Future<void>.delayed(kSynced);
    player.setPlaying(false);
    reporter.scheduleSync();
    await Future<void>.delayed(kSynced);
    player.setPlaying(true);
    reporter.scheduleSync();
    await Future<void>.delayed(kSynced);
    reporter.stop();
    await reporter.waitForReports();
    expect(reportsOf('/rest/scrobble').map((e) => '${e['id']} ${e['submission']}'), ['a false', 'a false']);
    expect(reportsOf('/rest/reportPlayback'), isEmpty);
    expect(reportsOf('/rest/getOpenSubsonicExtensions').length, 1);
  });

  test('jellyfin gets real positions and one start per play', () async {
    useServer(.jellyfin);
    playItem('a');
    await Future<void>.delayed(kSynced);
    player.seek(90000);
    reporter.scheduleSync();
    await Future<void>.delayed(kSynced);
    reporter.stop();
    await Future<void>.delayed(kSynced);
    reporter.scheduleSync();
    await Future<void>.delayed(kSynced);
    playItem('b');
    await Future<void>.delayed(kSynced);

    expect(jellyfinReports.map((e) => '${e.info['ItemId']} ${e.endpoint.split('/').last} ${e.info['EventName']}'), [
      'a Playing null',
      'a Progress TimeUpdate',
      'a Stopped null',
      'a Progress Unpause',
      'a Stopped null',
      'b Playing null',
    ]);
    final positionsMS = jellyfinReports.map((e) => (e.info['PositionTicks'] as int) ~/ 10000).toList();
    expect(positionsMS[1], closeTo(91000, 300));
    expect(positionsMS[2], closeTo(91300, 400));
    expect(positionsMS[4], greaterThan(93000));
  });
}

class _FakePlayer {
  bool _isPlaying = false;
  double _speed = 1.0;
  double _positionMS = 0;
  final _sinceChange = Stopwatch()..start();

  ServerPlayerState get state => (isPlaying: _isPlaying, positionMS: _currentPositionMS().round(), speed: _speed);

  double _currentPositionMS() => _isPlaying ? _positionMS + _sinceChange.elapsedMilliseconds * _speed : _positionMS;

  void seek(int positionMS) {
    _positionMS = positionMS.toDouble();
    _sinceChange.reset();
  }

  void setPlaying(bool isPlaying) {
    seek(_currentPositionMS().round());
    _isPlaying = isPlaying;
  }

  void setSpeed(double speed) {
    seek(_currentPositionMS().round());
    _speed = speed;
  }
}
