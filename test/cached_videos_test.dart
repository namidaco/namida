// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/class/video.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/core/constants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  final sep = Platform.pathSeparator;
  const id = 'abcdefghi_1';
  const dbConfig = DBConfig(createIfNotExist: true, autoDisposeTimerDuration: null);

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_cached_videos_test');
    AppDirs.USER_DATA = '${dir.path}$sep';
    settings.enableVideoPlayback.save(false);
  });
  setUp(() => Directory(AppDirs.VIDEOS_CACHE).createSync(recursive: true));
  tearDown(() => Directory(AppDirs.VIDEOS_CACHE).deleteSync(recursive: true));
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {} // -- the videos dbs can still hold the folder
  });

  /// a real video if [size] is set, that needs ffmpeg in the PATH.
  String addCacheFile(String name, {String? size, int fps = 25}) {
    final path = '${AppDirs.VIDEOS_CACHE}$name';
    if (size == null) {
      File(path).writeAsBytesSync(List.filled(500, 1));
    } else {
      final res = Process.runSync('ffmpeg', ['-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=$size:rate=$fps', '-pix_fmt', 'yuv420p', path]);
      expect(res.exitCode, 0, reason: res.stderr.toString());
    }
    return path;
  }

  Map<String, Map<String, dynamic>> readDb() {
    final db = DBWrapper.openFromInfoSync(fileInfo: AppPaths.VIDEOS_CACHE_DB_INFO, config: dbConfig);
    final rows = db.loadEverythingKeyedResult();
    db.close();
    return rows;
  }

  test('new files are known at once, their full info comes when requested and gets saved', () async {
    final hdPath = addCacheFile('${id}_720p60.mp4', size: '1280x536', fps: 60);
    final sdPath = addCacheFile('${id}_480p.mp4', size: '854x480');
    addCacheFile('${id}_1080p.mp4.part');
    final brokenPath = addCacheFile('bbbbbbbbbbb_360p.mp4');

    final controller = VideoController.inst;
    await controller.fetchAndCheckCacheVideos();
    expect(controller.hasNVCachedFromID(id), true);
    final listedVideos = await controller.getNVFromID(id);
    expect(listedVideos.map((e) => (e.path, e.toQualityText(), e.isMissingInfo)).toSet(), {(hdPath, '720p60', true), (sdPath, '480p', true)});
    expect(readDb(), isEmpty);

    final results = await Future.wait([controller.getNVFromIDSorted(id), controller.getNVFromIDSorted(id)]);
    for (final videos in results) {
      expect(videos.map((e) => (e.path, e.width, e.height, e.framerate)), [(hdPath, 1280, 536, 60), (sdPath, 854, 480, 25)]);
      expect(videos.every((e) => !e.isMissingInfo && e.durationMS == 2000 && e.bitrate > 0), true);
      expect(videos.first.toQualityText(), '536p • 60fps');
    }

    final brokenVideos = await controller.getNVFromIDSorted('bbbbbbbbbbb');
    expect(brokenVideos.map((e) => (e.path, e.toQualityText(), e.isMissingInfo)), [(brokenPath, '360p', true)]);

    await Future.delayed(const Duration(milliseconds: 500));
    final saved = readDb();
    expect(saved.keys.toSet(), {id, 'bbbbbbbbbbb'});
    expect(saved[id]!.values.map((e) => e['path']).toSet(), {hdPath, sdPath});

    await controller.fetchAndCheckCacheVideos();
    final reloadedVideos = await controller.getNVFromID(id);
    expect(reloadedVideos.length, 2);
    expect(reloadedVideos.any((e) => e.isMissingInfo), false);
  });

  test('info synced for a listed file replaces it instead of adding it twice', () async {
    final path = addCacheFile('${id}_720p.mp4');
    final controller = VideoController.inst;
    await controller.fetchAndCheckCacheVideos();
    final listedInfo = controller.buildCacheVideosSyncInfoByFilename().values.single;
    controller.importSyncedCacheVideoInfo('${id}_720p.mp4', {...listedInfo, 'width': 1280, 'height': 720});
    final videos = await controller.getNVFromID(id);
    expect(videos.map((e) => (e.path, e.resolution)), [(path, 720)]);

    controller.importSyncedCacheVideoInfo('${id}_720p.mp4', listedInfo);
    final resentVideos = await controller.getNVFromID(id);
    expect(resentVideos.map((e) => (e.path, e.isMissingInfo)), [(path, true)]);
  });

  test('video frame is reused, but not extracted without a 404', () async {
    Directory(AppDirs.YT_THUMBNAILS).createSync(recursive: true);
    addCacheFile('${id}_720p.mp4', size: '1280x720');
    final controller = VideoController.inst;
    await controller.fetchAndCheckCacheVideos();
    await controller.getNVFromIDSorted(id);

    final manager = ThumbnailManager.inst;
    final frameFile = File('${AppDirs.YT_THUMBNAILS}EXT_$id.png');
    expect(await manager.getCachedVideoFrame(id), null);
    await Future.delayed(const Duration(milliseconds: 300));
    expect(frameFile.existsSync(), false);

    frameFile.writeAsBytesSync([1]);
    expect((await manager.getCachedVideoFrame(id))?.path, frameFile.path);
  });
}
