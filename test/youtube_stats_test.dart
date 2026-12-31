// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:history_manager/history_manager.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/class/video.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('namida_youtube_stats_test');
    AppDirs.USER_DATA = '${dir.path}$sep';
    Directory(AppDirs.YOUTIPIE_CACHE).createSync(recursive: true);
    Directory(AppDirs.YT_STATS).createSync(recursive: true);
    Directory(AppDirs.YT_HISTORY_PLAYLIST).createSync(recursive: true);

    void addListen(String id, DateTime date) {
      final watch = YoutubeID(
        id: id,
        watchNull: YTWatch(dateMSNull: date.millisecondsSinceEpoch, isYTMusic: false),
        playlistID: null,
      );
      File('${AppDirs.YT_HISTORY_PLAYLIST}${date.toDaysSince1970()}.json').writeAsJsonSync([watch.toJson()]);
    }

    addListen('importedVid', DateTime(2024, 5, 1, 12));
    addListen('importedVid', DateTime(2025, 5, 1, 12));
    addListen('unsavedVide', DateTime(2025, 5, 2, 12));
    addListen('olderImport', DateTime(2025, 5, 3, 12));
    addListen('importedVid', DateTime(2026, 5, 1, 12));
    addListen('sameChannel', DateTime(2026, 5, 2, 12));
    addListen('feedOnlyVid', DateTime(2026, 5, 3, 12));
    addListen('playedVideo', DateTime(2026, 5, 4, 12));
    addListen('missingVide', DateTime(2026, 5, 5, 12));

    YoutubeVideoHistory importedVideo(String id) => YoutubeVideoHistory(
      id: id,
      title: id,
      channel: 'Old Channel',
      channelUrl: '',
      watches: const [],
    );
    File('${AppDirs.YT_STATS}a.json').writeAsJsonSync([importedVideo('importedVid').toJson(), importedVideo('olderImport').toJson()]);
    await YoutubeInfoController.utils.fillBackupInfoMap();
    await YoutubeHistoryController.inst.prepareHistoryFile();
  });
  setUp(StatsController.inst.clearCache);
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {} // -- the listen time db is still open
  });

  void writeRows(String dbName, Map<String, Map<String, dynamic>> rows) {
    final dbInfo = DbWrapperFileInfo(directory: AppDirs.YOUTIPIE_CACHE, dbName: dbName);
    final db = DBWrapper.openFromInfoSync(
      fileInfo: dbInfo,
      config: const DBConfig(createIfNotExist: true, autoDisposeTimerDuration: null),
    );
    for (final e in rows.entries) {
      db.put(e.key, e.value);
    }
    db.close();
  }

  test('new channels are unknown while no new video has a saved channel, imported ones do not count', () async {
    final stats = await StatsController.inst.youtube(StatsController.yearRange(2026));
    expect(stats.newItems, 4);
    expect(stats.uniqueArtists, 1);
    expect(stats.newArtists, null);
    expect(stats.newArtistsTop, isEmpty);
  });

  test('channels and durations come from every saved source, the first one that has them wins', () async {
    writeRows('streamInfoItem', {
      'sameChannel': {
        'channel': {'title': 'Old Channel'},
        'durSeconds': 100,
      },
      'feedOnlyVid': {
        'channel': {'title': 'Feed Channel'},
        'durSeconds': null,
      },
      'playedVideo': {
        'channel': {'title': ''},
        'durSeconds': 0,
      },
      'olderImport': {
        'channel': {'title': 'Old Channel'},
        'durSeconds': 500,
      },
      'neverPlayed': {
        'channel': {'title': 'Feed Channel'},
        'durSeconds': 600,
      },
    });
    writeRows('videoStreams', {
      'feedOnlyVid': {
        'info': {'channelName': 'Another Name', 'durSeconds': 200},
      },
      'playedVideo': {
        'info': {'channelName': 'Played Channel', 'durSeconds': 300},
      },
      'dummyVideoo': {'info': null},
    });
    // -- `missingInfo` has no db

    final saved = await YoutubeInfoController.utils.readSavedVideosInfo(['sameChannel', 'feedOnlyVid', 'playedVideo', 'dummyVideoo', 'missingVide']);
    expect(saved.channelNames, {'sameChannel': 'Old Channel', 'feedOnlyVid': 'Feed Channel', 'playedVideo': 'Played Channel'});
    expect(saved.durationsSeconds, {'sameChannel': 100, 'feedOnlyVid': 200, 'playedVideo': 300});

    writeRows('missingInfo', {
      'missingVide': {'videoId': 'missingVide', 'channelName': 'Missing Channel', 'durSeconds': 400},
    });
    final stats = await StatsController.inst.youtube(StatsController.yearRange(2026));
    expect(stats.newItems, 4);
    expect(stats.newArtists, 3);
    expect(stats.newArtistsTop.map((e) => e.key.name), unorderedEquals(['Feed Channel', 'Played Channel', 'Missing Channel']));
    expect(stats.uniqueArtists, 4);
    // -- the imported video has no duration, it takes the average of the others
    expect(stats.listenSeconds, 100 + 200 + 300 + 400 + 250);

    // -- its channel is known without reading, so only this range asks for its duration
    final olderDay = DateTime(2025, 5, 3, 12);
    final older = await StatsController.inst.youtubePrevious(DateRange(oldest: olderDay, newest: olderDay));
    expect(older.listenSeconds, 500);
  });

  test('asking again while still computing waits for the same stats', () async {
    final range = StatsController.yearRange(2026);
    final results = await Future.wait([StatsController.inst.youtube(range), StatsController.inst.youtube(range)]);
    expect(identical(results.first, results.last), true);
  });

  test('a range without new videos has zero new channels', () async {
    final day = DateTime(2025, 5, 1, 12);
    final stats = await StatsController.inst.youtube(DateRange(oldest: day, newest: day));
    expect(stats.uniqueItems, 1);
    expect(stats.newItems, 0);
    expect(stats.newArtists, 0);
  });
}
