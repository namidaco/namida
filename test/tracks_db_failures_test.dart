// by claude
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/translations/language.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  const tracksCount = 500;
  const dbConfig = DBConfig(createIfNotExist: true, autoDisposeTimerDuration: null);

  setUpAll(() async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('namida'), (_) async => null);
    dir = Directory.systemTemp.createTempSync('namida_tracks_db_failures_test');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await PlaylistController.inst.prepareAllPlaylists(); // -- sorting waits for them
  });
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {} // -- the tracks db can still hold the folder
  });

  File createTracksDb() {
    final dbInfo = AppPaths.TRACKS_DB_INFO;
    if (dbInfo.file.existsSync()) {
      final oldDb = DBWrapper.openFromInfoSync(fileInfo: dbInfo, config: dbConfig);
      oldDb.deleteEverything();
      oldDb.close();
    }
    final db = DBWrapper.openFromInfoSync(fileInfo: dbInfo, config: dbConfig);
    final entries = List.generate(tracksCount, (i) => MapEntry('/music/track $i.mp3', {'title': 'track $i', 'comment': 'z' * 300}));
    db.putAll(DBWriteList(entries));
    db.close();
    return dbInfo.file;
  }

  /// also waits for the re-index or refresh that the load starts.
  Future<int> loadTracksCount() async {
    final indexer = Indexer.inst;
    await indexer.prepareTracksFile();
    final loadedCount = indexer.tracksInfoList.value.length;
    final maxWait = Stopwatch()..start();
    while (indexer.isIndexing.value && maxWait.elapsed < const Duration(seconds: 10)) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    expect(indexer.isIndexing.value, false);
    return loadedCount;
  }

  void renameColumn(File file, String from, String to) {
    final sql = sqlite3.open(file.path);
    sql.execute('ALTER TABLE tracks RENAME COLUMN $from TO $to');
    sql.close();
  }

  int countRows(File file, String column) {
    final sql = sqlite3.open(file.path);
    final count = sql.select('SELECT count($column) FROM tracks').rows.single.single as int;
    sql.close();
    return count;
  }

  // -- first, later ones leave the indexer's own connection open
  test('a corrupted db is replaced by a working one', () async {
    final file = createTracksDb();
    final raf = file.openSync(mode: FileMode.append);
    raf.setPositionSync(100);
    raf.writeFromSync(List.filled(3900, 0xAB));
    raf.closeSync();
    expect(await loadTracksCount(), 0);
    expect(countRows(file, 'key'), 0);
  });

  test('a good db loads', () async {
    final file = createTracksDb();
    expect(await loadTracksCount(), tracksCount);
    expect(countRows(file, 'key'), tracksCount);
  });

  test('an error that is not corruption keeps the saved tracks, they load once it is gone', () async {
    final file = createTracksDb();
    renameColumn(file, 'value', 'other');
    expect(await loadTracksCount(), 0);
    expect(countRows(file, 'other'), tracksCount);

    renameColumn(file, 'other', 'value');
    expect(await loadTracksCount(), tracksCount);
    expect(countRows(file, 'key'), tracksCount);
  });

  test('tracks.json of old versions moves to the db, but stays when the db fails to load', () async {
    final file = createTracksDb();
    final oldJsonFile = File(AppPaths.TRACKS_OLD);
    oldJsonFile.writeAsStringSync(
      jsonEncode([
        {'path': '/music/old.mp3', 'title': 'old'},
      ]),
    );

    renameColumn(file, 'value', 'other');
    expect(await loadTracksCount(), 0);
    expect(oldJsonFile.existsSync(), true);

    renameColumn(file, 'other', 'value');
    expect(await loadTracksCount(), tracksCount + 1);
    expect(oldJsonFile.existsSync(), false);
    expect(countRows(file, 'key'), tracksCount + 1);
  });
}
