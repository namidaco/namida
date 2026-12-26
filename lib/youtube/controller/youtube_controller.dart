// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:intl/intl.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:youtipie/class/stream_info_item/stream_info_item.dart';
import 'package:youtipie/class/streams/audio_stream.dart';
import 'package:youtipie/class/streams/stream_base.dart';
import 'package:youtipie/class/streams/stream_segments.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/streams/video_stream_info.dart';
import 'package:youtipie/class/streams/video_streams_result.dart';
import 'package:youtipie/class/videos/video_playability.dart';
import 'package:youtipie/class/videos/video_result.dart';
import 'package:youtipie/class/youtipie_description/youtipie_description.dart';
import 'package:youtipie/class/youtipie_feed/playlist_basic_info.dart';
import 'package:youtipie/core/enum.dart';
import 'package:youtipie/core/url_utils.dart';
import 'package:youtipie/youtipie.dart' hide ExecuteDelayedMinUtils, logger;

import 'package:namida/class/audio_cache_detail.dart';
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/media_chapter.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/audio_cache_controller.dart';
import 'package:namida/controller/chapters_controller.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/files_download_manager.dart';
import 'package:namida/controller/ffmpeg_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/notification_controller.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/tagger_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/class/download_progress.dart';
import 'package:namida/youtube/class/download_task_base.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/class/youtube_id_stats.dart';
import 'package:namida/youtube/class/youtube_item_download_config.dart';
import 'package:namida/youtube/class/yt_art_track_info.dart';
import 'package:namida/youtube/controller/parallel_downloads_controller.dart';
import 'package:namida/youtube/controller/sponsorblock_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_ongoing_finished_downloads.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

part 'youtube_id_stats_manager.dart';
part 'yt_downloaded_files_validator.dart';
part 'yt_filename_rebuilder.dart';

class _YTNotificationDataHolder {
  late final _speedMapVideo = <DownloadTaskFilename, int>{};
  late final _speedMapAudio = <DownloadTaskFilename, int>{};

  late final _titlesLookupTemp = <DownloadTaskVideoId, String?>{};
  late final _imagesLookupTemp = <DownloadTaskVideoId, File?>{};

  late final _finishedNames = <String>[];
  late final _failedNames = <String>[];

  int get doneCount => _finishedNames.length + _failedNames.length;

  void addFinished(DownloadTaskFilename filename) => _finishedNames.add(filename.filename.getFilenameWOExt);

  void addFailed(DownloadTaskFilename filename) => _failedNames.add(filename.filename.getFilenameWOExt);

  FutureOr<String?> titleCallback(DownloadTaskVideoId videoId) {
    final valInMap = _titlesLookupTemp[videoId];
    if (valInMap != null) return valInMap;
    return YoutubeInfoController.utils
        .getVideoName(videoId.videoId)
        .then(
          (value) => _titlesLookupTemp[videoId] = value,
        );
  }

  FutureOr<File?> imageCallback(DownloadTaskVideoId videoId) {
    final valInMap = _imagesLookupTemp[videoId];
    if (valInMap != null) return valInMap;
    return ThumbnailManager.inst
        .getYoutubeThumbnailFromCache(id: videoId.videoId, type: ThumbnailType.video)
        .then(
          (value) => _imagesLookupTemp[videoId] = value,
        );
  }
}

class YoutubeController {
  static YoutubeController get inst => _instance;
  static final YoutubeController _instance = YoutubeController._internal();
  YoutubeController._internal();

  final statsManager = _YoutubeIDStatsManager();

  final isLoadingDownloadTasks = false.obs;

  final downloadsVideoProgressMap = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>>{}.obs;

  final downloadsAudioProgressMap = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>>{}.obs;

  final currentSpeedsInByte = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, int>>{}.obs;

  final isDownloading = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, bool>>{}.obs;

  final isFetchingData = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, bool>>{}.obs;

  final _downloadClientsMap = <DownloadTaskGroupName, Map<DownloadTaskFilename, File>>{};

  /// {groupName: {filename: YoutubeItemDownloadConfig}}
  final youtubeDownloadTasksMap = <DownloadTaskGroupName, Map<DownloadTaskFilename, YoutubeItemDownloadConfig>>{}.obs;

  /// Mirrors [youtubeDownloadTasksMap] but keyed by video id, to allow O(1) lookups by id.
  ///
  /// a single video can have more than one task, ex. downloaded into 2 groups, or twice in the
  /// same group with different qualities/filenames. so each id keeps all of its tasks, practically always one.
  ///
  /// {videoId: [(groupName, YoutubeItemDownloadConfig)]}
  final _downloadTasksIdsMap = <DownloadTaskVideoId, List<(DownloadTaskGroupName, YoutubeItemDownloadConfig)>>{};

  /// {groupName: {filename: bool}}
  /// - `true` -> is in queue, will be downloaded when reached.
  /// - `false` -> is paused. will be skipped when reached.
  /// - `null` -> not specified.
  final youtubeDownloadTasksInQueueMap = <DownloadTaskGroupName, Map<DownloadTaskFilename, bool?>>{}.obs;

  /// {groupName: dateMS}
  ///
  /// used to sort group names by latest edited.
  var latestEditedGroupDownloadTask = <DownloadTaskGroupName, int>{};

  /// Used to keep track of existing downloaded files, more performant than real-time checking.
  ///
  /// {groupName: {filename: File}}
  final downloadedFilesMap = <DownloadTaskGroupName, Map<DownloadTaskFilename, File?>>{}.obs;

  final _downloadedFilesValidator = _DownloadedFilesValidator();
  AppLifecycleListener? _appLifecycleListener;

  /// true when downloaded files were found missing from storage.
  Future<bool> validateDownloadedFiles(DownloadTaskGroupName groupName) => _downloadedFilesValidator.validateGroup(groupName);

  Future<void> validateAllDownloadedFiles() => _downloadedFilesValidator.validateAll();

  /// one per batch, a batch ends once the downloads queue is empty.
  var _notificationData = _YTNotificationDataHolder();
  late final _downloadTasksMainDBManager = DBWrapperMain(AppDirs.YT_DOWNLOAD_TASKS);

  Future<void> renameConfigFilename({
    required YoutubeItemDownloadConfig config,
    required String newFilename,
    required DownloadTaskGroupName groupName,
  }) async {
    final oldFilename = config.filename.filename;

    // ignore: invalid_use_of_protected_member
    config.rename(newFilename);
    await _saveDownloadTaskConfig(groupName, config);

    final directoryPath = _getGroupDirectoryPath(groupName);
    final oldPath = FileParts.joinPath(directoryPath, oldFilename);
    final newPath = FileParts.joinPath(directoryPath, newFilename);
    try {
      await File(oldPath).rename(newPath);
      NamidaChannel.inst.scanMediaFilesTry([oldPath, newPath]);
    } catch (_) {}
  }

  /// skipped if the task was canceled/replaced meanwhile, to not bring it back.
  Future<void> _saveDownloadTaskConfig(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) async {
    final downloadTasksGroupDB = await _downloadTasksMainDBManager.getDB(groupName.groupName);
    if (!identical(youtubeDownloadTasksMap.value[groupName]?[config.filename], config)) return;
    await downloadTasksGroupDB.put(config.filename.key, config.toJson());
  }

  static String _getGroupDirectoryPath(DownloadTaskGroupName groupName) => FileParts.joinPath(AppDirs.YOUTUBE_DOWNLOADS, groupName.groupName);

  static String getDownloadsDirectoryPrefix() {
    final downloadsDirPath = AppDirs.YOUTUBE_DOWNLOADS;
    return downloadsDirPath.endsWith(Platform.pathSeparator) ? downloadsDirPath : '$downloadsDirPath${Platform.pathSeparator}';
  }

  static String _getTempDirectoryPath(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) =>
      config.cacheOnly ? AppDirs.VIDEOS_CACHE_TEMP : _getGroupDirectoryPath(groupName);

  static String? getCacheTaskFilePath(YoutubeItemDownloadConfig config) =>
      _getCacheTaskFilePath(config, audiosCacheDir: AppDirs.AUDIOS_CACHE, videosCacheDir: AppDirs.VIDEOS_CACHE);

  static String? _getCacheTaskFilePath(YoutubeItemDownloadConfig config, {required String audiosCacheDir, required String videosCacheDir}) {
    final videoId = config.id.videoId;
    final audioStream = config.audioStream;
    if (audioStream != null) return FileParts.joinPath(audiosCacheDir, audioStream.cacheKey(videoId));
    final videoStream = config.videoStream;
    if (videoStream != null) return FileParts.joinPath(videosCacheDir, videoStream.cacheKey(videoId));
    return null;
  }

  /// webm only accepts opus/vorbis audio, while mp4 accepts everything youtube serves.
  static String? getOutputContainer(VideoStream? videoStream, AudioStream? audioStream) {
    final videoContainer = videoStream?.codecInfo.container;
    final audioContainer = audioStream?.codecInfo.container;
    if (videoContainer == null) return audioContainer;
    if (audioContainer == null || audioContainer == videoContainer) return videoContainer;
    return 'mp4';
  }

  static String outputFilename(String filename, String extension, String directory) {
    if (!filename.endsWith('.$extension')) {
      filename = '${removeMediaContainerExtension(filename)}.$extension';
    }
    return DownloadTaskFilename.cleanupFilename(filename, parentDirPath: directory);
  }

  static String removeMediaContainerExtension(String filename) {
    final dotIndex = filename.lastIndexOf('.');
    if (dotIndex <= 0) return filename;
    return switch (filename.substring(dotIndex + 1).toLowerCase()) {
      'mp4' || 'webm' || 'm4a' || '3gp' || 'mp3' => filename.substring(0, dotIndex),
      _ => filename,
    };
  }

  // by claude
  static AudioStream? matchAudioStreamOrSimilar(List<AudioStream>? streams, AudioStream? target, {String? prefferedItag}) {
    if (streams == null || streams.isEmpty) return null;

    final targetItag = prefferedItag == null ? target?.itag : int.tryParse(prefferedItag) ?? target?.itag;
    final targetTrack = target?.audioTrack;
    final targetTrackId = targetTrack?.id;
    final targetLangCode = targetTrack?.langCode;

    if (targetTrackId == null && targetLangCode == null) {
      // -- single track target, the video may have got dubs since, sharing its itag
      if (targetItag == null) return null;
      AudioStream? sameItagAny;
      for (final e in streams) {
        if (e.itag != targetItag) continue;
        final track = e.audioTrack;
        if (track == null || track.isDefault == true) return e;
        sameItagAny ??= e;
      }
      return sameItagAny;
    }

    final targetContainer = target?.codecInfo.container;
    final targetBitrate = target?.bitrate ?? 0;

    AudioStream? sameTrackClosestBitrate;
    int? sameTrackClosestBitrateDiff;
    AudioStream? sameTrackAny;
    AudioStream? sameLangAny;

    for (final e in streams) {
      final track = e.audioTrack;
      if (targetTrackId != null && track?.id == targetTrackId) {
        if (targetItag != null && e.itag == targetItag) return e; // -- exact match
        sameTrackAny ??= e;
        if (e.codecInfo.container == targetContainer) {
          final diff = (e.bitrate - targetBitrate).abs();
          if (sameTrackClosestBitrateDiff == null || diff < sameTrackClosestBitrateDiff) {
            sameTrackClosestBitrateDiff = diff;
            sameTrackClosestBitrate = e;
          }
        }
      } else if (targetLangCode != null && track?.langCode == targetLangCode) {
        sameLangAny ??= e;
      }
    }

    return sameTrackClosestBitrate ?? sameTrackAny ?? sameLangAny;
  }

  // by claude
  static VideoStream? matchVideoStreamOrSimilar(List<VideoStream>? streams, VideoStream? target, {String? prefferedItag}) {
    if (streams == null || streams.isEmpty) return null;

    final targetItag = prefferedItag == null ? target?.itag : int.tryParse(prefferedItag) ?? target?.itag;
    if (targetItag != null) {
      final exact = streams.firstWhereEff((e) => e.itag == targetItag);
      if (exact != null) return exact;
    }
    if (target == null) return null;

    final targetHeight = target.height;
    final targetFps = target.fps;
    final targetContainer = target.codecInfo.container;
    final targetCodec = target.codecInfo.codecCleaned();

    VideoStream? sameQualitySameCodec;
    VideoStream? sameQualitySameContainer;
    VideoStream? sameQualityAny;
    VideoStream? closestQuality;
    int? closestQualityDiff;

    for (final e in streams) {
      if (e.height == targetHeight) {
        if (e.fps == targetFps) {
          if (e.codecInfo.codecCleaned() == targetCodec) return e; // -- same quality & codec
          sameQualitySameCodec ??= e;
        }
        if (e.codecInfo.container == targetContainer) sameQualitySameContainer ??= e;
        sameQualityAny ??= e;
      } else {
        // -- lower qualities are preferred over higher ones
        final diff = e.height < targetHeight ? targetHeight - e.height : (e.height - targetHeight) * 2;
        if (closestQualityDiff == null || diff < closestQualityDiff) {
          closestQualityDiff = diff;
          closestQuality = e;
        }
      }
    }

    return sameQualitySameCodec ?? sameQualitySameContainer ?? sameQualityAny ?? closestQuality;
  }

  static bool isSameVideoStream(VideoStream? a, VideoStream? b) {
    if (a == null || b == null) return false;
    if (identical(a, b) || a.itag == b.itag) return true;
    return a.height == b.height && a.fps == b.fps && a.codecInfo.codecCleaned() == b.codecInfo.codecCleaned();
  }

  static void removeDuplicateCachedQualities(List<NamidaVideo> cachedVideos, Iterable<VideoStream>? streams, String? videoId) {
    if (cachedVideos.isEmpty || streams == null) return;
    final id = videoId != null && videoId.isNotEmpty ? videoId : null;

    bool isSameVideo(VideoStream ytq, NamidaVideo cq) {
      if (id != null && ytq.cachePath(id) == cq.path) return true;
      if (ytq.sizeInBytes > 0 && ytq.sizeInBytes == cq.sizeInBytes) return true;
      return cq.height > 0 && ytq.height == cq.height && ytq.bitrate == cq.bitrate;
    }

    cachedVideos.removeWhere((cq) => streams.any((ytq) => isSameVideo(ytq, cq)));
  }

  static AudioStream? getPreferredAudioStream(List<AudioStream>? audiostreams) {
    if (audiostreams == null) return null;
    final preferOpusFormat = settings.youtube.preferOpusFormat.value;

    AudioStream? firstWhereEffIterable(Iterable<AudioStream> streams, bool Function(AudioStream s) test) {
      for (final s in streams) {
        if (test(s)) return s;
      }
      return null;
    }

    Iterable<AudioStream> filtered;
    if (preferOpusFormat) {
      filtered = audiostreams.where((e) => e.isWebm);
    } else {
      filtered = audiostreams.where((e) => !e.isWebm);
    }
    return firstWhereEffIterable(filtered, (e) => e.audioTrack?.isDefault == true) ?? //
        firstWhereEffIterable(filtered, (e) => e.audioTrack?.langCode == 'en') ??
        filtered.firstOrNull ??
        audiostreams.firstOrNull;
  }

  static VideoStream? getPreferredStreamQuality(List<VideoStream> streams, {List<String> qualities = const [], bool preferIncludeWebm = false}) {
    if (streams.isEmpty) return null;
    final allowExperimentalCodecs = settings.youtube.allowExperimentalCodecs.value;

    final preferredQualities = (qualities.isNotEmpty ? qualities : settings.youtubeVideoQualities.value);
    VideoStream? plsLoop(bool webm, bool experimentalCodecs) {
      for (final q in streams) {
        if (!webm && q.isWebm) continue;
        if (!experimentalCodecs && q.codecInfo.isExperimentalCodec()) continue;
        if (preferredQualities.any((e) => e.settingLabeltoVideoLabel() == q.qualityLabel.splitFirst('p'))) {
          return q;
        }
      }
      return null;
    }

    VideoStream? plsLoopMain(bool webm) {
      if (allowExperimentalCodecs) {
        return plsLoop(webm, true);
      } else {
        return plsLoop(webm, false) ?? plsLoop(webm, true);
      }
    }

    if (preferIncludeWebm) {
      return plsLoopMain(true) ?? streams.last;
    } else {
      return plsLoopMain(false) ?? plsLoopMain(true) ?? streams.last;
    }
  }

  void _onRawDownloadResult({
    required DownloadTaskVideoId videoId,
    required DownloadTaskFilename filename,
    required File? downloadedFile,
    required bool isPaused,
    required bool isStopped,
  }) {
    if (downloadedFile != null) {
      _notificationData.addFinished(filename);
      // -- remove progress only if succeeded.
      _clearDownloadProgress(videoId, filename);
    } else if (!isStopped) {
      _notificationData.addFailed(filename);
    } else if (!isPaused) {
      _clearDownloadProgress(videoId, filename);
    }
  }

  void _clearDownloadProgress(DownloadTaskVideoId videoId, DownloadTaskFilename filename) {
    downloadsVideoProgressMap.value[videoId]?.remove(filename);
    downloadsAudioProgressMap.value[videoId]?.remove(filename);
  }

  Timer? _downloadNotificationTimer;
  DateTime? _downloadNotificationStartTime;
  int _activeRawDownloadsCount = 0;

  /// ios 26 keeps downloads running after leaving the app with a system progress ui, a task that stops reporting is ended.
  static final _reportsBackgroundWorkProgress = Platform.isIOS;

  void _startNotificationTimer() {
    if (_downloadNotificationTimer != null) return;
    NotificationManager.instance.ensureCanNotify();
    _downloadNotificationStartTime = DateTime.now();
    _scheduleNotificationTick();
  }

  /// rescheduled after each tick instead of periodic, so a slow tick never overlaps the next one.
  void _scheduleNotificationTick() {
    _downloadNotificationTimer = Timer(const Duration(seconds: 1), _onNotificationTick);
  }

  Future<void> _onNotificationTick() async {
    try {
      await _updateDownloadsProgress();
    } finally {
      if (YoutubeParallelDownloadsHandler.inst.tasksCount.value > 0) {
        _scheduleNotificationTick();
      } else {
        _downloadNotificationTimer = null;
        _downloadNotificationStartTime = null;
        final notificationData = _notificationData;
        _notificationData = _YTNotificationDataHolder();
        NotificationManager.instance.doneDownloadingYoutubeNotification(
          finishedNames: notificationData._finishedNames,
          failedNames: notificationData._failedNames,
        );
      }
    }
  }

  Future<void> _updateDownloadsProgress() async {
    final notificationData = _notificationData;
    int progress = 0;
    int totalProgress = 0;
    int speedInBytes = 0;
    double runningItemsFraction = 0.0;
    DownloadTaskVideoId? firstVideoId;

    for (final entry in isDownloading.value.entries) {
      final videoId = entry.key;
      final audioProgressMap = downloadsAudioProgressMap.value[videoId]?.value;
      final videoProgressMap = downloadsVideoProgressMap.value[videoId]?.value;
      for (final filename in entry.value.value.keys) {
        final audioProgress = audioProgressMap?[filename];
        final progressInfo = audioProgress ?? videoProgressMap?[filename];
        if (progressInfo == null) continue;

        final p = progressInfo.progress;
        final total = progressInfo.totalProgress;
        progress += p;
        totalProgress += total;

        final fraction = p / total;
        if (!fraction.isFinite) continue;
        runningItemsFraction += fraction.withMaximum(1.0);
        firstVideoId ??= videoId;
        if (fraction >= 1) continue;

        final speedMap = audioProgress != null ? notificationData._speedMapAudio : notificationData._speedMapVideo;
        final previousProgress = speedMap[filename];
        speedMap[filename] = p;
        final speedB = previousProgress == null ? 0 : (p - previousProgress).withMinimum(0);
        speedInBytes += speedB;

        final speedsMap = currentSpeedsInByte.value[videoId];
        if (speedsMap == null) {
          currentSpeedsInByte.value[videoId] = <DownloadTaskFilename, int>{filename: speedB}.obs;
          currentSpeedsInByte.refresh();
        } else {
          speedsMap[filename] = speedB;
        }
      }
    }

    if (_reportsBackgroundWorkProgress) {
      NamidaChannel.inst.updateBackgroundWorkProgress(
        progress: progress,
        totalProgress: totalProgress,
        itemsCount: _activeRawDownloadsCount,
      );
    }

    if (firstVideoId == null || !NotificationManager.instance.postsDownloadProgress) return;

    final title = await notificationData.titleCallback(firstVideoId);
    final image = await notificationData.imageCallback(firstVideoId);
    final doneCount = notificationData.doneCount;
    final itemsCount = doneCount + YoutubeParallelDownloadsHandler.inst.tasksCount.value;
    final effectiveTitle = title ?? firstVideoId.videoId;
    final displayTime = _downloadNotificationStartTime ?? DateTime.now();
    NotificationManager.instance.downloadYoutubeNotification(
      title: effectiveTitle,
      imagePath: image?.path,
      doneCount: doneCount,
      itemsCount: itemsCount,
      runningItemsFraction: runningItemsFraction,
      bytes: progress,
      totalBytes: totalProgress,
      speedInBytes: speedInBytes,
      displayTime: displayTime,
    );
  }

  void _onRawDownloadStarted(DownloadTaskVideoId id, DownloadTaskFilename filename) {
    final map = isDownloading.value[id];
    if (map == null) {
      isDownloading.value[id] = <DownloadTaskFilename, bool>{filename: true}.obs;
      isDownloading.refresh();
    } else {
      map[filename] = true;
    }
    _activeRawDownloadsCount++;
  }

  void _onRawDownloadEnded(DownloadTaskVideoId id, DownloadTaskFilename filename) {
    _activeRawDownloadsCount--;
    final map = isDownloading.value[id];
    if (map == null) return;
    map.remove(filename);
    if (map.value.isEmpty) isDownloading.value.remove(id);
  }

  RxMap<DownloadTaskFilename, DownloadProgress> _getOrCreateProgressMap(RxMap<DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>> map, DownloadTaskVideoId id) {
    var progressMap = map.value[id];
    if (progressMap == null) {
      progressMap = map.value[id] = <DownloadTaskFilename, DownloadProgress>{}.obs;
      map.refresh();
    }
    return progressMap;
  }

  // -- things here are not refreshed. should be called in startup only.
  Future<void> loadDownloadTasksInfoFileAsync() async {
    isLoadingDownloadTasks.value = true;
    final params = _DownloadTasksLoadParams(
      tasksDatabasesPath: AppDirs.YT_DOWNLOAD_TASKS,
      downloadLocation: AppDirs.YOUTUBE_DOWNLOADS,
      audiosCacheDir: AppDirs.AUDIOS_CACHE,
      videosCacheDir: AppDirs.VIDEOS_CACHE,
      cacheTempDir: AppDirs.VIDEOS_CACHE_TEMP,
    );
    final res = await _IsolateFunctions.loadDownloadTasksInfoFileSync.thready(params);
    // -- assign loaded data and update it with any modified data if any.
    youtubeDownloadTasksMap.value = res.youtubeDownloadTasksMap.._addAllEntries(youtubeDownloadTasksMap.value);
    downloadedFilesMap.value = res.downloadedFilesMap.._addAllEntries(downloadedFilesMap.value);
    downloadsVideoProgressMap.value = res.downloadsVideoProgressMap.._addAllEntries(downloadsVideoProgressMap.value);
    downloadsAudioProgressMap.value = res.downloadsAudioProgressMap.._addAllEntries(downloadsAudioProgressMap.value);
    latestEditedGroupDownloadTask = res.latestEditedGroupDownloadTask..addAll(latestEditedGroupDownloadTask);
    _rebuildTasksIdsIndex();
    _downloadedFilesValidator.seed(res.groupsDirModifiedMS);
    _appLifecycleListener ??= AppLifecycleListener(onResume: validateAllDownloadedFiles);
    isLoadingDownloadTasks.value = false;
  }

  void _rebuildTasksIdsIndex() {
    _downloadTasksIdsMap.clear();
    for (final entry in youtubeDownloadTasksMap.value.entries) {
      final groupName = entry.key;
      for (final config in entry.value.values) {
        (_downloadTasksIdsMap[config.id] ??= []).add((groupName, config));
      }
    }
  }

  void _indexAddTask(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) {
    final tasks = _downloadTasksIdsMap[config.id] ??= [];
    final filenameKey = config.filename.key;
    for (int i = 0; i < tasks.length; i++) {
      if (tasks[i].$2.filename.key == filenameKey) {
        tasks[i] = (groupName, config);
        return;
      }
    }
    tasks.add((groupName, config));
  }

  void _indexRemoveTask(YoutubeItemDownloadConfig config) {
    final tasks = _downloadTasksIdsMap[config.id];
    if (tasks == null) return;
    final filenameKey = config.filename.key;
    for (int i = 0; i < tasks.length; i++) {
      if (tasks[i].$2.filename.key == filenameKey) {
        tasks.removeAt(i);
        break;
      }
    }
    if (tasks.isEmpty) _downloadTasksIdsMap.remove(config.id);
  }

  File? doesIDHasFileDownloaded(DownloadTaskVideoId id) {
    final tasks = _downloadTasksIdsMap[id];
    if (tasks != null) {
      for (int i = 0; i < tasks.length; i++) {
        final task = tasks[i];
        if (task.$2.cacheOnly) continue;
        final file = downloadedFilesMap.value[task.$1]?[task.$2.filename];
        if (file != null) return file;
      }
    }
    return _getLibraryFileInsideDownloads(id.videoId);
  }

  Set<String> getDownloadedVideoIdsInGroup(Iterable<String> videoIds, DownloadTaskGroupName groupName) {
    final groupDirPath = _getGroupDirectoryPath(groupName);
    final groupDirPathClean = groupDirPath.endsWith(Platform.pathSeparator) ? groupDirPath.substring(0, groupDirPath.length - 1) : groupDirPath;
    final downloadedIds = <String>{};
    for (final videoId in videoIds) {
      final id = DownloadTaskVideoId(videoId: videoId);
      final isDownloaded = _getTaskFileInGroup(id, groupName) != null || _hasLibraryTrackInDirectory(videoId, groupDirPathClean);
      if (isDownloaded) downloadedIds.add(videoId);
    }
    return downloadedIds;
  }

  File? _getTaskFileInGroup(DownloadTaskVideoId id, DownloadTaskGroupName groupName) {
    final tasks = _downloadTasksIdsMap[id];
    if (tasks == null) return null;
    for (int i = 0; i < tasks.length; i++) {
      final task = tasks[i];
      if (task.$1 == groupName && !task.$2.cacheOnly) {
        final file = downloadedFilesMap.value[groupName]?[task.$2.filename];
        if (file != null) return file;
      }
    }
    return null;
  }

  // -- files whose download tasks were removed are only known by the library
  File? _getLibraryFileInsideDownloads(String videoId) {
    final tracks = Indexer.inst.allTracksMappedByYTID[videoId];
    if (tracks == null) return null;
    final downloadsDirPrefix = getDownloadsDirectoryPrefix();
    for (final tr in tracks) {
      if (tr.path.startsWith(downloadsDirPrefix)) return File(tr.path);
    }
    return null;
  }

  bool _hasLibraryTrackInDirectory(String videoId, String dirPath) {
    final tracks = Indexer.inst.allTracksMappedByYTID[videoId];
    if (tracks == null) return false;
    for (final tr in tracks) {
      if (tr.path.getDirectoryPath == dirPath) return true;
    }
    return false;
  }

  void _matchIDsForItemConfig({
    required List<DownloadTaskVideoId> videosIds,
    required void Function(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) onMatch,
  }) {
    for (final id in videosIds) {
      final tasks = _downloadTasksIdsMap[id];
      if (tasks == null) continue;
      // -- copied, [onMatch] can modify the list.
      for (final task in tasks.toList()) {
        onMatch(task.$1, task.$2);
      }
    }
  }

  void resumeDownloadTaskForIDs({
    required DownloadTaskGroupName groupName,
    List<DownloadTaskVideoId> videosIds = const [],
  }) {
    _matchIDsForItemConfig(
      videosIds: videosIds,
      onMatch: (groupName, config) {
        downloadYoutubeVideos(
          useCachedVersionsIfAvailable: true,
          itemsConfig: [config],
          groupName: groupName,
        );
      },
    );
  }

  Future<void> resumeDownloadTasks({
    required DownloadTaskGroupName groupName,
    List<YoutubeItemDownloadConfig> itemsConfig = const [],
    bool skipExistingFiles = true,
  }) async {
    final finalItems = itemsConfig.isNotEmpty ? itemsConfig : youtubeDownloadTasksMap.value[groupName]?.values.toList() ?? [];
    if (skipExistingFiles) {
      finalItems.removeWhere((element) => YoutubeController.inst.downloadedFilesMap[groupName]?[element.filename] != null);
    }
    if (finalItems.isNotEmpty) {
      await downloadYoutubeVideos(
        useCachedVersionsIfAvailable: true,
        itemsConfig: finalItems,
        groupName: groupName,
      );
    }
  }

  final _pendingAutoResumeTasks = <DownloadTaskGroupName, Map<DownloadTaskFilename, YoutubeItemDownloadConfig>>{};
  bool _autoResumeListenerRegistered = false;

  /// schedules a task to be resumed once the connection is back.
  /// only done when there is no connection at all, since shorter hiccups
  /// are already retried internally by [_YTDownloadManager].
  void _registerAutoResumeOnConnectionRestored(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) {
    if (ConnectivityController.inst.hasConnection) return;

    (_pendingAutoResumeTasks[groupName] ??= {})[config.filename] = config;

    if (_autoResumeListenerRegistered) return;
    _autoResumeListenerRegistered = true;
    ConnectivityController.inst.registerOnConnectionRestored(_onConnectionRestoredResumeTasks);
  }

  void _onConnectionRestoredResumeTasks() {
    _autoResumeListenerRegistered = false; // the callback is fired only once

    if (_pendingAutoResumeTasks.isEmpty) return;
    final tasks = Map<DownloadTaskGroupName, Map<DownloadTaskFilename, YoutubeItemDownloadConfig>>.from(_pendingAutoResumeTasks);
    _pendingAutoResumeTasks.clear();

    for (final entry in tasks.entries) {
      final groupName = entry.key;
      final configs = <YoutubeItemDownloadConfig>[];
      for (final config in entry.value.values) {
        if (!_isTaskStopped(groupName, config)) configs.add(config);
      }
      if (configs.isNotEmpty) {
        resumeDownloadTasks(
          groupName: groupName,
          itemsConfig: configs,
        );
      }
    }
  }

  void _cancelAutoResume(DownloadTaskGroupName groupName, DownloadTaskFilename filename) {
    final group = _pendingAutoResumeTasks[groupName];
    if (group == null) return;
    group.remove(filename);
    if (group.isEmpty) _pendingAutoResumeTasks.remove(groupName);
  }

  /// paused, canceled or replaced by a newer config (restarted).
  bool _isTaskStopped(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) {
    return !identical(youtubeDownloadTasksMap.value[groupName]?[config.filename], config) || youtubeDownloadTasksInQueueMap.value[groupName]?[config.filename] == false;
  }

  void pauseDownloadTask({
    required List<YoutubeItemDownloadConfig> itemsConfig,
    required DownloadTaskGroupName groupName,
    List<DownloadTaskVideoId> videosIds = const [],
    bool allInGroupName = false,
  }) {
    youtubeDownloadTasksInQueueMap[groupName] ??= {};
    void onMatch(DownloadTaskGroupName groupName, YoutubeItemDownloadConfig config) {
      youtubeDownloadTasksInQueueMap[groupName]![config.filename] = false;
      _cancelAutoResume(groupName, config.filename);
      _downloadManager.stopDownload(file: _downloadClientsMap[groupName]?[config.filename]);
      _downloadClientsMap[groupName]?.remove(config.filename);
      _breakRetrievingInfoRequest(config);
    }

    if (allInGroupName) {
      final groupClients = _downloadClientsMap[groupName];
      if (groupClients != null) {
        _downloadManager.stopDownloads(files: groupClients.values.toList());
        _downloadClientsMap.remove(groupName);
      }
      final groupConfigs = youtubeDownloadTasksMap.value[groupName];
      if (groupConfigs != null) {
        for (final c in groupConfigs.values) {
          onMatch(groupName, c);
        }
      }
    } else if (videosIds.isNotEmpty) {
      _matchIDsForItemConfig(
        videosIds: videosIds,
        onMatch: onMatch,
      );
    } else {
      for (var c in itemsConfig) {
        onMatch(groupName, c);
      }
    }
    youtubeDownloadTasksInQueueMap.refresh();
  }

  void _breakRetrievingInfoRequest(YoutubeItemDownloadConfig c) {
    _completersVAI.remove(c)?.completeErrorIfWasnt(const DownloadCanceledException());
  }

  Future<void> cancelDownloadTask({
    required List<YoutubeItemDownloadConfig> itemsConfig,
    required DownloadTaskGroupName groupName,
    bool allInGroupName = false,
    bool keepInList = false,
    required bool delete,
  }) async {
    await _updateDownloadTask(
      itemsConfig: itemsConfig,
      groupName: groupName,
      remove: true,
      delete: delete,
      keepInListIfRemoved: keepInList,
      allInGroupName: allInGroupName,
    );
  }

  /// partial files live in the group folder, so they are only reused when [newGroupName] is the same.
  Future<void> restartDownloadTask({
    required DownloadTaskGroupName groupName,
    required YoutubeItemDownloadConfig oldConfig,
    required DownloadTaskGroupName newGroupName,
    required YoutubeItemDownloadConfig newConfig,
    required bool replaceExisting,
    Future<void> Function(File? downloadedFile)? onOldFileDeleted,
    Future<void> Function(File? deletedFile)? onFileDownloaded,
  }) async {
    await cancelDownloadTask(
      itemsConfig: [oldConfig],
      groupName: groupName,
      keepInList: newGroupName == groupName,
      delete: replaceExisting && oldConfig.cacheOnly,
    );
    await downloadYoutubeVideos(
      useCachedVersionsIfAvailable: true,
      itemsConfig: [newConfig],
      groupName: newGroupName,
      replaceExisting: replaceExisting,
      onOldFileDeleted: onOldFileDeleted,
      onFileDownloaded: onFileDownloaded,
    );
  }

  Future<void> _updateDownloadTask({
    required List<YoutubeItemDownloadConfig> itemsConfig,
    required DownloadTaskGroupName groupName,
    bool remove = false,
    bool delete = false,
    bool keepInListIfRemoved = false,
    bool allInGroupName = false,
  }) async {
    final downloadTasksGroupDB = await _downloadTasksMainDBManager.getDB(
      groupName.groupName,
      config: const DBConfig(createIfNotExist: true),
    );

    youtubeDownloadTasksMap.value[groupName] ??= {};
    youtubeDownloadTasksInQueueMap[groupName] ??= {};
    if (remove) {
      final itemsToCancel = allInGroupName
          ? youtubeDownloadTasksMap.value[groupName]!.values.toFixedList()
          : List<YoutubeItemDownloadConfig>.from(itemsConfig); // copy bcz we can remove if from original list
      final deletedOutputPaths = <String>[];
      final outputDeletions = <Future<Object?>>[];
      for (final c in itemsToCancel) {
        _downloadManager.stopDownload(file: _downloadClientsMap[groupName]?[c.filename]);
        _downloadClientsMap[groupName]?.remove(c.filename);
        _breakRetrievingInfoRequest(c);
        _clearDownloadProgress(c.id, c.filename); // -- a canceled task would otherwise keep showing its last progress
        downloadTasksGroupDB.delete(c.filename.key);
        if (!keepInListIfRemoved) {
          youtubeDownloadTasksMap.value[groupName]?.remove(c.filename);
          youtubeDownloadTasksInQueueMap[groupName]?.remove(c.filename);
          _indexRemoveTask(c);
        }
        final isDone = downloadedFilesMap.value[groupName]?[c.filename] != null;
        if (delete) {
          if (c.cacheOnly) {
            // -- the cache may have existed before the task, only a finished task owns it
            if (isDone) _deleteCacheTaskFiles(c);
          } else {
            final outputFilePath = FileParts.joinPath(_getGroupDirectoryPath(groupName), c.filename.filename);
            outputDeletions.add(File(outputFilePath).tryDeleting());
            deletedOutputPaths.add(outputFilePath);
            if (c.splitByChapters == true) {
              final chaptersDirectoryPath = _getChaptersDirectoryPath(outputFilePath);
              outputDeletions.add(Directory(chaptersDirectoryPath).delete(recursive: true).ignoreError());
              deletedOutputPaths.add(chaptersDirectoryPath);
            }
          }
        }
        if (isDone) {
          downloadedFilesMap[groupName]?[c.filename] = null;
        } else if (!keepInListIfRemoved) {
          _deleteTempFiles(_getTempDirectoryPath(groupName, c), c);
        }
      }
      if (outputDeletions.isNotEmpty) Future.wait(outputDeletions).then((_) => NamidaChannel.inst.scanMediaFilesTry(deletedOutputPaths));
      if (keepInListIfRemoved) {
        YTOnGoingFinishedDownloads.inst.onTasksStatusChanged(groupName, itemsToCancel);
      } else {
        YTOnGoingFinishedDownloads.inst.onTasksRemoved(groupName, itemsToCancel);
      }
      // downloadTasksGroupDB.claimFreeSpaceAndCheckpoint();

      // -- remove groups if emptied.
      if (youtubeDownloadTasksMap.value[groupName]?.isEmpty == true) {
        youtubeDownloadTasksMap.value.remove(groupName);
        downloadTasksGroupDB.deleteEverything();
        // await downloadTasksGroupDB.fileInfo.file.delete(); // db.deleteEverything() leaves leftovers.
      }
    } else {
      await downloadTasksGroupDB.putAllIterable(
        itemsConfig,
        (c) {
          final groupTasks = youtubeDownloadTasksMap.value[groupName]!;
          final previousConfig = groupTasks[c.filename];
          if (previousConfig != null && !identical(previousConfig, c)) {
            // -- replaced (restarted with edits), partial files are kept if the same streams are still used
            final directoryPath = _getTempDirectoryPath(groupName, c);
            _deleteTempFileIfStreamChanged(directoryPath, _kTempVideoPrefix, c.filename, previousConfig.videoStream, c.videoStream);
            _deleteTempFileIfStreamChanged(directoryPath, _kTempAudioPrefix, c.filename, previousConfig.audioStream, c.audioStream);
          }
          groupTasks[c.filename] = c;
          youtubeDownloadTasksInQueueMap[groupName]![c.filename] = true; // hehe
          _indexAddTask(groupName, c);
          final key = c.filename.key;
          return MapEntry(key, c.toJson());
        },
      );
      YTOnGoingFinishedDownloads.inst.onTasksStatusChanged(groupName, itemsConfig);
    }

    youtubeDownloadTasksMap.refresh();
    downloadedFilesMap.refresh();

    latestEditedGroupDownloadTask[groupName] = DateTime.now().millisecondsSinceEpoch;
  }

  final _completersVAI = <YoutubeItemDownloadConfig, Completer<VideoStreamsResult?>>{};

  Future<void> downloadYoutubeVideos({
    required List<YoutubeItemDownloadConfig> itemsConfig,
    DownloadTaskGroupName groupName = const DownloadTaskGroupName.defaulty(),
    bool replaceExisting = false,
    required bool useCachedVersionsIfAvailable,
    List<String> preferredQualities = const [],
    Future<void> Function(File? downloadedFile)? onOldFileDeleted,
    Future<void> Function(File? deletedFile)? onFileDownloaded,
    PlaylistBasicInfo? playlistInfo,
  }) async {
    await _updateDownloadTask(groupName: groupName, itemsConfig: itemsConfig);

    Future<void> downloady(YoutubeItemDownloadConfig config) async {
      _cancelAutoResume(groupName, config.filename); // it's being started, no longer pending

      final addAudioToLocalLibrary = config.addAudioToLocalLibrary ?? settings.downloadAddAudioToLocalLibrary.value;
      final autoExtractTitleAndArtist = config.autoExtractTitleAndArtist ?? settings.youtube.autoExtractVideoTagsFromInfo.value;
      final keepCachedVersionsIfDownloaded = config.keepCachedVersionsIfDownloaded ?? settings.downloadFilesKeepCachedVersions.value;
      final downloadFilesWriteUploadDate = config.downloadFilesWriteUploadDate ?? settings.downloadFilesWriteUploadDate.value;
      final deleteOldFile = replaceExisting || (config.deleteOldFile ?? settings.downloadOverrideOldFiles.value);
      final removeSponsorSegments = config.removeSponsorSegments ?? settings.youtube.sponsorBlockSettings.value.removeSegmentsFromDownloads;
      final chapter = config.chapter;
      final splitByChapters = chapter == null && (config.splitByChapters ?? settings.youtube.splitDownloadsByChapters.value);

      final videoID = config.id;

      final completer = _completersVAI[config] = Completer<VideoStreamsResult?>();
      // pls dont try to refactor this
      YoutubeInfoController.video.fetchVideoStreams(videoID.videoId, forceRequest: true).catchError((_) => null).then((value) => _completersVAI[config]?.completeIfWasnt(value));

      if (isFetchingData.value[videoID] == null) {
        isFetchingData.value[videoID] = <DownloadTaskFilename, bool>{}.obs;
        isFetchingData.refresh();
      }
      isFetchingData.value[videoID]![config.filename] = true;

      VideoStreamsResult? streams;

      try {
        if (!YoutubeInfoController.video.jsPreparedIfRequired) await YoutubeInfoController.video.ensureJSPlayerInitialized();

        streams = await completer.future;
        _completersVAI.remove(config);
        if (streams == null) throw Exception('null streams result');

        final previousVideoStream = config.videoStream;
        final previousAudioStream = config.audioStream;

        // -- video
        if (config.fetchMissingVideo == true) {
          final videos = streams.videoStreams;

          // -- refresh the current video stream (vip to avoid outdated links after restarts/etc)
          config.videoStream = matchVideoStreamOrSimilar(videos, config.videoStream, prefferedItag: config.prefferedVideoQualityID);

          // `config.videoStream?.buildUrl()?.host.isNotEmpty != true` means if null || empty || fkedup then assign
          if (config.videoStream == null || config.videoStream?.buildUrl()?.host.isNotEmpty != true) {
            final webm = config.filename.filename.endsWith('.webm') || config.filename.filename.endsWith('.WEBM');
            config.videoStream = getPreferredStreamQuality(videos, qualities: preferredQualities, preferIncludeWebm: webm);
          }
        }

        if (config.fetchMissingAudio == true) {
          // -- audio
          final audios = streams.audioStreams;

          // -- refresh the current audio stream (vip to avoid outdated links after restarts/etc)
          config.audioStream = matchAudioStreamOrSimilar(audios, config.audioStream, prefferedItag: config.prefferedAudioQualityID);

          if (config.audioStream == null || config.audioStream?.buildUrl()?.host.isNotEmpty != true) {
            config.audioStream = getPreferredAudioStream(audios) ?? audios.firstOrNull;
          }
        }

        final directoryPath = _getTempDirectoryPath(groupName, config);
        _deleteTempFileIfStreamChanged(directoryPath, _kTempVideoPrefix, config.filename, previousVideoStream, config.videoStream);
        _deleteTempFileIfStreamChanged(directoryPath, _kTempAudioPrefix, config.filename, previousAudioStream, config.audioStream);

        if (config.fetchMissingVideo == true && config.videoStream == null && config.audioStream != null) {
          // -- otherwise an audio-only file is silently downloaded while video was requested
          snackyy(
            title: lang.warning,
            message: 'No video streams available for "${config.filename.filename}", downloading audio only',
            top: false,
          );
        }

        // -- meta info
        if (!config.cacheOnly && (config.ffmpegTags.isEmpty || config.ffmpegTags.values.any((element) => element != null && filenameBuilder.paramRegex.hasMatch(element)))) {
          final info = streams.info;
          final meta = await YTUtils.getMetadataInitialMap(
            videoID.videoId,
            config.streamInfoItem,
            config.videoStream,
            config.audioStream,
            streams,
            playlistInfo ?? config.playlistInfo,
            playlistInfo?.id ?? config.playlistId,
            config.originalIndex,
            config.totalLength,
            autoExtract: autoExtractTitleAndArtist,
            initialBuilding: config.ffmpegTags,
          );
          config.ffmpegTags.addAll(meta);
          config.fileDate = info?.publishDate.date ?? info?.uploadDate.date;
        }
      } catch (e) {
        _completersVAI.remove(config);
        isFetchingData.value[videoID]?[config.filename] = false;
        if (e is DownloadCanceledException) {
          // -- resumed again while the canceled request was still awaited
          if (!_isTaskStopped(groupName, config)) return downloady(config);
          return;
        }
        printy(e, isError: true);
        snackyy(title: lang.error, message: e.toString(), isError: true);
        _notificationData.addFailed(config.filename);
        _registerAutoResumeOnConnectionRestored(groupName, config);
        return;
      }

      isFetchingData.value[videoID]?[config.filename] = false;

      // -- paused/canceled while building metadata, nothing was there to stop it
      if (_isTaskStopped(groupName, config)) return;

      _saveDownloadTaskConfig(groupName, config); // to save refreshed streams & tags
      youtubeDownloadTasksMap.refresh();

      if (config.cacheOnly) {
        final cachedFile = await _cacheYoutubeVideoRaw(groupName: groupName, config: config, streams: streams);
        if (cachedFile == null && !_isTaskStopped(groupName, config)) _registerAutoResumeOnConnectionRestored(groupName, config);
        return _onTaskFinished(groupName, config, cachedFile, onFileDownloaded);
      }

      final pageResult = await YoutubeInfoController.video.fetchVideoPage(videoID.videoId).catchError((_) => null);
      Completer<File?>? thumbnailCompleter;
      bool isTempThumbnail = false;
      Future<File?> getEffectiveThumbnail() async {
        if (thumbnailCompleter != null) return thumbnailCompleter!.future;
        thumbnailCompleter = Completer<File?>();

        final videoId = videoID.videoId;
        final tempDirectoryPath = Directory.systemTemp.path;
        final tempFilePath = FileParts.joinPath(tempDirectoryPath, '${videoId}_${config.filename.key}.png');
        final thumbnail = await YoutubeInfoController.utils.getVideoThumbnailOrSquareCover(videoId, tempFilePath: tempFilePath, allowVideoFrame: false);
        final thumbnailFile = thumbnail?.file;
        isTempThumbnail = thumbnail?.isTemp ?? false;

        thumbnailCompleter!.complete(thumbnailFile);

        return thumbnailFile;
      }

      FTags? cachedTags;
      List<File>? chapterFiles;
      // -- split & trimmed outputs are one chapter each
      final embeddedChapters = splitByChapters || chapter != null ? null : ChaptersController.fromStreamSegments(pageResult?.streamSegments);

      final downloadedFile = await _downloadYoutubeVideoRaw(
        groupName: groupName,
        id: videoID,
        config: config,
        useCachedVersionsIfAvailable: useCachedVersionsIfAvailable,
        streams: streams,
        pageResult: pageResult,
        videoStream: config.videoStream,
        audioStream: config.audioStream,
        deleteOldFile: deleteOldFile,
        splitByChapters: splitByChapters,
        onOldFileDeleted: onOldFileDeleted,
        keepCachedVersionsIfDownloaded: keepCachedVersionsIfDownloaded,
        onAudioFileReady: (audioFile) async {
          final path = audioFile.path;
          final thumbnailFile = await getEffectiveThumbnail();
          final newTags = cachedTags ??= config.buildTagsValues(path: path, thumbnailFile: thumbnailFile, chapters: embeddedChapters);
          await NamidaTaggerController.inst.writeTagsRaw(
            path: path,
            newTags: newTags,
          );
        },
        onVideoFileReady: (videoFile) async {
          final path = videoFile.path;
          final thumbnailFile = await getEffectiveThumbnail();
          final newTags = cachedTags ??= config.buildTagsValues(path: path, thumbnailFile: thumbnailFile, chapters: embeddedChapters);
          await NamidaTaggerController.inst.writeTagsRaw(
            path: path,
            newTags: newTags,
          );
        },
        onOutputFileReady: removeSponsorSegments || splitByChapters || chapter != null
            ? (outputFile) async {
                final sponsorRanges = removeSponsorSegments
                    ? await SponsorBlockController.inst.getDownloadRemovalRangesMS(videoID.videoId, categoriesNamesOverride: config.sponsorSegmentsCategories)
                    : null;
                final cutStartPaddingMS = config.videoStream != null ? _kVideoCutPaddingMS : 0;

                if (chapter != null) {
                  await _trimFileToChapter(
                    outputFile: outputFile,
                    chapter: chapter,
                    sponsorRangesMS: sponsorRanges,
                    config: config,
                    thumbnailFile: await getEffectiveThumbnail(),
                    cutStartPaddingMS: cutStartPaddingMS,
                  );
                  return null;
                }

                final chapters = splitByChapters ? pageResult?.streamSegments : null;
                if (chapters != null && chapters.length > 1) {
                  final parts = await _splitFileByChapters(
                    outputFile: outputFile,
                    deleteOldFile: deleteOldFile,
                    chapters: chapters,
                    sponsorRangesMS: sponsorRanges,
                    config: config,
                    thumbnailFile: await getEffectiveThumbnail(),
                    cutStartPaddingMS: cutStartPaddingMS,
                  );
                  if (parts != null && parts.isNotEmpty) {
                    chapterFiles = parts;
                    return parts.first;
                  }
                }

                if (sponsorRanges == null) return null;

                final path = outputFile.path;
                final didRemove = await NamidaFFMPEG.inst.removeSegments(
                  path: path,
                  sortedCutRangesMS: sponsorRanges,
                  cutStartPaddingMS: cutStartPaddingMS,
                );
                if (!didRemove) return null;

                // -- cutting drops the cover art & can drop tags depending on the container
                final thumbnailFile = await getEffectiveThumbnail();
                final chaptersAfterCuts = embeddedChapters == null ? null : _chaptersAfterCuts(embeddedChapters, sponsorRanges);
                final newTags = config.buildTagsValues(path: path, thumbnailFile: thumbnailFile, chapters: chaptersAfterCuts);
                await NamidaTaggerController.inst.writeTagsRaw(
                  path: path,
                  newTags: newTags,
                );
                return null;
              }
            : null,
      );

      if (isTempThumbnail) {
        if (thumbnailCompleter != null && thumbnailCompleter!.isCompleted) {
          final thumbnailFile = await thumbnailCompleter!.future;
          thumbnailFile?.tryDeleting();
        }
      }

      final outputFiles = downloadedFile == null ? null : (chapterFiles ?? [downloadedFile]);

      if (downloadFilesWriteUploadDate && outputFiles != null) {
        final d = config.fileDate;
        if (d != null) {
          for (final file in outputFiles) {
            try {
              await file.setLastAccessed(d);
              await file.setLastModified(d);
            } catch (_) {}
          }
        }
      }

      if (outputFiles != null) {
        final outputPaths = outputFiles.map((e) => e.path).toFixedList();
        NamidaChannel.inst.scanMediaFilesTry(outputPaths);

        final addToLocalLibrary = addAudioToLocalLibrary && config.canAddToLocalLibrary(includeVideos: settings.includeVideos.value);
        if (addToLocalLibrary && await Indexer.inst.isPathInLibraryFolders(outputPaths.first)) {
          final tracksFutures = outputPaths.map(Indexer.inst.convertPathToTracksAndAddToListsSingle).toFixedList();
          final localPlaylistName = config.localPlaylistName;
          if (localPlaylistName != null) _addDownloadedTracksToLocalPlaylist(localPlaylistName, groupName, config.originalIndex, tracksFutures);
        }
      } else if (!_isTaskStopped(groupName, config)) {
        _registerAutoResumeOnConnectionRestored(groupName, config);
      }

      await _onTaskFinished(groupName, config, downloadedFile, onFileDownloaded);
    }

    bool shouldSkip(YoutubeItemDownloadConfig config) {
      final skip = _isTaskStopped(groupName, config);
      if (skip && kDebugMode) printy('Download Skipped for "${config.filename.filename}" bcz: paused, canceled or restarted');
      return skip;
    }

    // -- asked here, the user's action, ios only grants the continued work for one. the queue lets go once it's empty
    if (itemsConfig.isNotEmpty) {
      NamidaChannel.inst.setKeepRunningInBackground(true);
      _startNotificationTimer();
    }
    await Future.wait(
      itemsConfig.map(
        (config) => YoutubeParallelDownloadsHandler.inst.add(
          config: config,
          shouldSkip: shouldSkip,
          download: downloady,
        ),
      ),
    );
  }

  Future<void> _onTaskFinished(
    DownloadTaskGroupName groupName,
    YoutubeItemDownloadConfig config,
    File? downloadedFile,
    Future<void> Function(File? downloadedFile)? onFileDownloaded,
  ) async {
    final dfmg = downloadedFilesMap.value[groupName] ??= {};
    dfmg[config.filename] = downloadedFile;
    downloadedFilesMap.refresh();
    final dtqmg = youtubeDownloadTasksInQueueMap.value[groupName] ??= {};
    dtqmg[config.filename] = null;
    youtubeDownloadTasksInQueueMap.refresh();
    YTOnGoingFinishedDownloads.inst.onTasksStatusChanged(groupName, [config]);
    await onFileDownloaded?.call(downloadedFile);
  }

  /// an existing cache task in the same group is resumed instead of creating a duplicate.
  Future<void> cacheYoutubeVideos({
    required DownloadTaskGroupName groupName,
    required Iterable<String> videoIds,
    required Map<String, StreamInfoItem> infoLookup,
    required bool audioOnly,
    required List<String> preferredQualities,
  }) {
    final itemsConfig = <YoutubeItemDownloadConfig>[];
    for (final videoId in videoIds) {
      final id = DownloadTaskVideoId(videoId: videoId);
      final existingTask = _downloadTasksIdsMap[id]?.firstWhereEff((e) => e.$1 == groupName && e.$2.cacheOnly);
      if (existingTask != null) {
        itemsConfig.add(existingTask.$2);
        continue;
      }
      final info = infoLookup[videoId];
      itemsConfig.add(
        YoutubeItemDownloadConfig.cache(
          id: id,
          groupName: groupName,
          title: info?.title ?? YoutubeInfoController.utils.getVideoNameSync(videoId) ?? videoId,
          streamInfoItem: info,
          audioOnly: audioOnly,
        ),
      );
    }
    return downloadYoutubeVideos(
      groupName: groupName,
      itemsConfig: itemsConfig,
      useCachedVersionsIfAvailable: true,
      preferredQualities: preferredQualities,
    );
  }

  static const _kTempVideoPrefix = '.tempv_';
  static const _kTempAudioPrefix = '.tempa_';

  /// serializes parallel downloads adding to the same playlist.
  Future<void> _localPlaylistAddChain = Future.value();

  /// keeps the source playlist order, whichever download finishes first.
  void _addDownloadedTracksToLocalPlaylist(String playlistName, DownloadTaskGroupName groupName, int? originalIndex, List<Future<Track?>> tracksFutures) {
    _localPlaylistAddChain = _localPlaylistAddChain
        .then((_) async {
          final tracksToAdd = (await Future.wait(tracksFutures)).whereType<Track>().toSet();
          final playlist = PlaylistController.inst.getPlaylist(playlistName);
          if (playlist == null) {
            if (tracksToAdd.isNotEmpty) await PlaylistController.inst.addNewPlaylist(playlistName, tracks: tracksToAdd.toList());
            return;
          }

          Map<String, int>? originalIndexByPath;
          if (originalIndex != null) {
            final groupFiles = downloadedFilesMap.value[groupName];
            final groupConfigs = youtubeDownloadTasksMap.value[groupName];
            if (groupFiles != null && groupConfigs != null) {
              originalIndexByPath = <String, int>{};
              for (final c in groupConfigs.values) {
                final index = c.originalIndex;
                final file = groupFiles[c.filename];
                if (index != null && file != null) originalIndexByPath[file.path] = index;
              }
            }
          }

          final existing = playlist.tracks;
          int? insertIndex;
          for (int i = 0; i < existing.length; i++) {
            final track = existing[i].track;
            tracksToAdd.remove(track);
            if (insertIndex == null && originalIndexByPath != null) {
              final index = originalIndexByPath[track.path];
              if (index != null && index > originalIndex!) insertIndex = i;
            }
          }
          if (tracksToAdd.isEmpty) return;

          int dateAdded = currentTimeMS;
          await PlaylistController.inst.insertTracksInPlaylist(
            playlist,
            tracksToAdd.map((e) => TrackWithDate(dateAdded: dateAdded++, track: e)).toList(),
            insertIndex ?? existing.length,
          );
        })
        .catchError((Object e, StackTrace st) {
          logger.error('YoutubeController._addDownloadedTracksToLocalPlaylist', e: e, st: st);
        });
  }

  /// keyed by the task & stream size, so a different stream never resumes into another's partial file.
  static String _getTempDownloadPath(String directoryPath, String prefix, DownloadTaskFilename filename, StreamBase stream) {
    return FileParts.joinPath(directoryPath, '$prefix${filename.key}_${stream.sizeInBytes}.${stream.codecInfo.container}');
  }

  /// temp files used to be named after the filename.
  static String _getLegacyTempDownloadPath(String directoryPath, String prefix, String filename, StreamBase stream) {
    final container = stream.codecInfo.container;
    final name = '$prefix$filename';
    return FileParts.joinPath(directoryPath, name.endsWith(container) ? name : '$name.$container');
  }

  void _deleteCacheTaskFiles(YoutubeItemDownloadConfig config) {
    final videoId = config.id.videoId;
    final videoStream = config.videoStream;
    if (videoStream != null) File(videoStream.cachePath(videoId)).tryDeleting();
    final audioStream = config.audioStream;
    if (audioStream != null) {
      final audioPath = audioStream.cachePath(videoId);
      File(audioPath).tryDeleting();
      AudioCacheController.inst.removeFromCacheMap(videoId, audioPath);
    }
  }

  void _deleteTempFiles(String directoryPath, YoutubeItemDownloadConfig config) {
    final videoStream = config.videoStream;
    if (videoStream != null) FilesDownloadManager.deleteDownloadFiles(File(_getTempDownloadPath(directoryPath, _kTempVideoPrefix, config.filename, videoStream)));
    final audioStream = config.audioStream;
    if (audioStream != null) FilesDownloadManager.deleteDownloadFiles(File(_getTempDownloadPath(directoryPath, _kTempAudioPrefix, config.filename, audioStream)));
  }

  void _deleteTempFileIfStreamChanged(String directoryPath, String prefix, DownloadTaskFilename filename, StreamBase? oldStream, StreamBase? newStream) {
    if (oldStream == null) return;
    if (newStream != null && oldStream.sizeInBytes == newStream.sizeInBytes && oldStream.codecInfo.container == newStream.codecInfo.container) return;
    FilesDownloadManager.deleteDownloadFiles(File(_getTempDownloadPath(directoryPath, prefix, filename, oldStream)));
  }

  static const _kMinimumChapterDurationMS = 1000;

  /// video cuts land on keyframes, so the packets right before one can go unplayed & the cut feels early.
  static const _kVideoCutPaddingMS = 200;

  /// the folder holding the per chapter parts of a download, derived from the output file so it can be found again on a rescan.
  static String _getChaptersDirectoryPath(String outputFilePath) {
    final dotIndex = outputFilePath.lastIndexOf('.');
    return dotIndex > 0 ? outputFilePath.substring(0, dotIndex) : '$outputFilePath chapters';
  }

  static File? _findFirstChapterFileSync(String outputFilePath) {
    File? first;
    try {
      final entities = Directory(_getChaptersDirectoryPath(outputFilePath)).listSync();
      for (final entity in entities) {
        if (entity is File && (first == null || entity.path.compareTo(first.path) < 0)) first = entity;
      }
    } catch (_) {}
    return first;
  }

  static List<(int, int, String)> _buildChapterRanges(List<StreamSegment> chapters, int totalDurationMS) {
    final ranges = <(int, int, String)>[];
    for (final chapter in chapters) {
      final startSeconds = chapter.startSeconds;
      if (startSeconds == null) continue;
      final startMS = startSeconds * 1000;
      final previousIndex = ranges.length - 1;
      if (previousIndex >= 0) {
        final previous = ranges[previousIndex];
        if (startMS - previous.$1 < _kMinimumChapterDurationMS) continue;
        ranges[previousIndex] = (previous.$1, startMS, previous.$3);
      }
      ranges.add((startMS, totalDurationMS, chapter.title));
    }
    final lastIndex = ranges.length - 1;
    if (lastIndex >= 0 && ranges[lastIndex].$2 - ranges[lastIndex].$1 < _kMinimumChapterDurationMS) {
      ranges.removeLast();
      // -- the dropped tail belongs to the chapter before it rather than to nothing
      if (lastIndex > 0) {
        final newLast = ranges[lastIndex - 1];
        ranges[lastIndex - 1] = (newLast.$1, totalDurationMS, newLast.$3);
      }
    }
    return ranges;
  }

  /// sponsor ranges translated into a chapter's own timeline, clipped to it. empty when the chapter is untouched.
  static List<(int, int)> _cutRangesWithinChapter(List<(int, int)>? sortedCutRangesMS, int chapterStartMS, int chapterEndMS) {
    if (sortedCutRangesMS == null) return const [];
    final ranges = <(int, int)>[];
    for (final cut in sortedCutRangesMS) {
      if (cut.$2 <= chapterStartMS) continue;
      if (cut.$1 >= chapterEndMS) break;
      final startMS = cut.$1.withMinimum(chapterStartMS) - chapterStartMS;
      final endMS = cut.$2.withMaximum(chapterEndMS) - chapterStartMS;
      if (endMS > startMS) ranges.add((startMS, endMS));
    }
    return ranges;
  }

  /// shifts each chapter back by what was cut before it, one starting inside a cut moves to where the cut was.
  static List<MediaChapter>? _chaptersAfterCuts(List<MediaChapter> chapters, List<(int, int)> sortedCutRangesMS) {
    final shifted = <MediaChapter>[];
    for (final chapter in chapters) {
      final startMS = chapter.startMS;
      int removedMS = 0;
      for (final cut in sortedCutRangesMS) {
        if (cut.$1 >= startMS) break;
        removedMS += cut.$2.withMaximum(startMS) - cut.$1;
      }
      final newStartMS = startMS - removedMS;
      // -- the previous chapter was cut entirely
      if (shifted.isNotEmpty && shifted.last.startMS >= newStartMS) shifted.removeLast();
      shifted.add(MediaChapter(startMS: newStartMS, title: chapter.title));
    }
    return shifted.length < 2 ? null : shifted;
  }

  /// Splits [outputFile] into one file per youtube chapter inside [_getChaptersDirectoryPath], removing
  /// [sponsorRangesMS] from each part afterwards so the chapter bounds stay exact.
  ///
  /// Returns the produced parts & deletes [outputFile], or `null` when nothing was split.
  Future<List<File>?> _splitFileByChapters({
    required File outputFile,
    required bool deleteOldFile,
    required List<StreamSegment> chapters,
    required List<(int, int)>? sponsorRangesMS,
    required YoutubeItemDownloadConfig config,
    required File? thumbnailFile,
    required int cutStartPaddingMS,
  }) async {
    final path = outputFile.path;
    final totalDuration = await NamidaFFMPEG.inst.getMediaDuration(path);
    if (totalDuration == null) return null;

    final ranges = _buildChapterRanges(chapters, totalDuration.inMilliseconds);
    if (ranges.length < 2) return null;

    String ext = '';
    try {
      ext = path.getExtension;
    } catch (_) {}

    final partsDirPath = _getChaptersDirectoryPath(path);
    final partsDir = Directory(partsDirPath);
    final albumTitle = config.ffmpegTags[FFMPEGTagField.title.tagKey] ?? '';
    final trackTotal = ranges.length.toString();
    final numberPadding = trackTotal.length;
    final parts = <File>[];
    bool didSplitAll = true;

    if (!deleteOldFile && await partsDir.exists()) return null;
    try {
      // A previous split may have used different chapter names.
      if (deleteOldFile) await partsDir.delete(recursive: true).ignoreError();
      await partsDir.create(recursive: true);

      for (int i = 0; i < ranges.length; i++) {
        final range = ranges[i];
        final number = (i + 1).toString().padLeft(numberPadding, '0');
        final partName = DownloadTaskFilename.cleanupFilename('$number. ${range.$3}.$ext', parentDirPath: partsDirPath);
        final partPath = FileParts.joinPath(partsDirPath, partName);

        final didExtract = await NamidaFFMPEG.inst.extractRange(
          path: path,
          startMS: range.$1,
          endMS: range.$2,
          outputPath: partPath,
        );
        if (!didExtract) {
          didSplitAll = false;
          break;
        }

        final cutRanges = _cutRangesWithinChapter(sponsorRangesMS, range.$1, range.$2);
        if (cutRanges.isNotEmpty) {
          await NamidaFFMPEG.inst.removeSegments(
            path: partPath,
            sortedCutRangesMS: cutRanges,
            cutStartPaddingMS: cutStartPaddingMS,
          );
        }

        await NamidaTaggerController.inst.writeTagsRaw(
          path: partPath,
          newTags: config.buildTagsValues(
            path: partPath,
            thumbnailFile: thumbnailFile,
            chapterOverrides: (title: range.$3, album: albumTitle, trackNumber: '${i + 1}', trackTotal: trackTotal),
          ),
        );
        parts.add(File(partPath));
      }
    } catch (_) {
      didSplitAll = false;
    }

    if (!didSplitAll) {
      partsDir.delete(recursive: true).ignoreError();
      return null;
    }

    await outputFile.tryDeleting();
    NamidaChannel.inst.scanMediaFilesTry([outputFile.path]);
    return parts;
  }

  /// trims before removing [sponsorRangesMS], same as a [_splitFileByChapters] part, so the chapter bounds stay exact.
  Future<void> _trimFileToChapter({
    required File outputFile,
    required YoutubeDownloadChapter chapter,
    required List<(int, int)>? sponsorRangesMS,
    required YoutubeItemDownloadConfig config,
    required File? thumbnailFile,
    required int cutStartPaddingMS,
  }) async {
    final path = outputFile.path;
    final endMS = chapter.endMS ?? (await NamidaFFMPEG.inst.getMediaDuration(path))?.inMilliseconds;
    if (endMS == null || endMS <= chapter.startMS) return;

    String ext = '';
    try {
      ext = path.getExtension;
    } catch (_) {}

    final tempFile = FileParts.join(path.getDirectoryPath, '.tempchapter_${path.hashCode}.$ext');
    final didExtract = await NamidaFFMPEG.inst.extractRange(
      path: path,
      startMS: chapter.startMS,
      endMS: endMS,
      outputPath: tempFile.path,
    );
    if (!didExtract || await tempFile.move(path) == null) {
      await tempFile.tryDeleting();
      return;
    }

    final cutRanges = _cutRangesWithinChapter(sponsorRangesMS, chapter.startMS, endMS);
    if (cutRanges.isNotEmpty) {
      await NamidaFFMPEG.inst.removeSegments(
        path: path,
        sortedCutRangesMS: cutRanges,
        cutStartPaddingMS: cutStartPaddingMS,
      );
    }

    await NamidaTaggerController.inst.writeTagsRaw(
      path: path,
      newTags: config.buildTagsValues(
        path: path,
        thumbnailFile: thumbnailFile,
        chapterOverrides: (
          title: chapter.title,
          album: config.ffmpegTags[FFMPEGTagField.title.tagKey] ?? '',
          trackNumber: '${chapter.number}',
          trackTotal: '${chapter.total}',
        ),
      ),
    );
  }

  /// lowercased since android & windows storages are case insensitive.
  static String _getActiveOutputKey(DownloadTaskGroupName groupName, String filename) => '${groupName.groupName}/${filename.toLowerCase()}';

  /// outputs of the currently downloading tasks, to prevent parallel tasks writing to the same file.
  final _activeOutputFilenames = <String>{};

  static final filenameBuilder = _YtFilenameRebuilder();

  Future<File?> _cacheYoutubeVideoRaw({
    required DownloadTaskGroupName groupName,
    required YoutubeItemDownloadConfig config,
    required VideoStreamsResult streams,
  }) async {
    final id = config.id;
    final videoId = id.videoId;
    final filename = config.filename;
    File? cachedFile;
    _onRawDownloadStarted(id, filename);
    try {
      final videoStream = config.videoStream;
      if (videoStream != null) {
        cachedFile = await _downloadStreamToCache(groupName, config, videoStream, _kTempVideoPrefix, videoStream.cachePath(videoId), downloadsVideoProgressMap);
        final info = streams.info;
        VideoController.inst.addYTVideoToCacheMap(
          videoId,
          NamidaVideo(
            path: cachedFile.path,
            ytID: videoId,
            height: videoStream.height,
            width: videoStream.width,
            sizeInBytes: videoStream.sizeInBytes,
            frameratePrecise: videoStream.fps.toDouble(),
            creationTimeMS: (info?.publishedAt.accurateDate ?? info?.publishDate.accurateDate)?.millisecondsSinceEpoch ?? 0,
            durationMS: videoStream.duration?.inMilliseconds ?? 0,
            bitrate: videoStream.bitrate,
          ),
        );
      }
      final audioStream = config.audioStream;
      if (audioStream != null) {
        downloadsVideoProgressMap.value[id]?.remove(filename); // remove video progress so that audio progress is shown
        cachedFile = await _downloadStreamToCache(groupName, config, audioStream, _kTempAudioPrefix, audioStream.cachePath(videoId), downloadsAudioProgressMap);
        AudioCacheController.inst.removeFromCacheMap(videoId, cachedFile.path);
        AudioCacheController.inst.addToCacheMap(
          videoId,
          AudioCacheDetails(
            youtubeId: videoId,
            bitrate: audioStream.bitrate,
            langaugeCode: audioStream.audioTrack?.langCode,
            langaugeName: audioStream.audioTrack?.displayName,
            file: cachedFile,
          ),
        );
      }
    } on DownloadCanceledException catch (_) {
      cachedFile = null;
    } catch (e, st) {
      cachedFile = null;
      snackyy(title: 'Error Caching', message: e.toString(), isError: true);
      logger.error('YoutubeController._cacheYoutubeVideoRaw', e: e, st: st);
    }

    _onRawDownloadEnded(id, filename);
    _onRawDownloadResult(
      videoId: id,
      filename: filename,
      downloadedFile: cachedFile,
      isPaused: youtubeDownloadTasksInQueueMap.value[groupName]?[filename] == false,
      isStopped: _isTaskStopped(groupName, config),
    );
    return cachedFile;
  }

  Future<File> _downloadStreamToCache(
    DownloadTaskGroupName groupName,
    YoutubeItemDownloadConfig config,
    StreamBase stream,
    String tempPrefix,
    String cachePath,
    RxMap<DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>> progressMaps,
  ) async {
    final cacheFile = File(cachePath);
    if (await cacheFile.exists()) return cacheFile;

    final filename = config.filename;
    final progressMap = _getOrCreateProgressMap(progressMaps, config.id);
    final totalSize = stream.sizeInBytes;
    int bytesLength = 0;
    final tempFile = await _checkFileAndDownload(
      groupName: groupName,
      url: stream.buildUrl(),
      targetSize: totalSize,
      config: config,
      destinationFilePath: _getTempDownloadPath(_getTempDirectoryPath(groupName, config), tempPrefix, filename, stream),
      onInitialFileSize: (initialFileSize) => bytesLength = initialFileSize,
      downloadingStream: (downloadedBytesLength) {
        bytesLength += downloadedBytesLength;
        progressMap[filename] = DownloadProgress(progress: bytesLength, totalProgress: totalSize);
      },
    );
    final size = await tempFile.fileSize();
    if (size == null || size < totalSize) {
      throw _DownloadErrorDescriptionsWrapper.createOrAdd(null, _DownloadErrorDescription.nonQualifiedFileSize(size, totalSize));
    }
    return tempFile.rename(cachePath);
  }

  Future<File?> _downloadYoutubeVideoRaw({
    required DownloadTaskVideoId id,
    required DownloadTaskGroupName groupName,
    required YoutubeItemDownloadConfig config,
    required bool useCachedVersionsIfAvailable,
    required VideoStreamsResult? streams,
    required YoutiPieVideoPageResult? pageResult,
    required VideoStream? videoStream,
    required AudioStream? audioStream,
    required bool keepCachedVersionsIfDownloaded,
    required bool splitByChapters,
    required bool deleteOldFile,
    required Future<void> Function(File videoFile) onVideoFileReady,
    required Future<void> Function(File audioFile) onAudioFileReady,
    required Future<void> Function(File? deletedFile)? onOldFileDeleted,
    required Future<File?> Function(File outputFile)? onOutputFileReady,
  }) async {
    if (id.videoId.isEmpty) return null;

    VideoStreamInfo? streamInfo = streams?.info;
    try {
      streamInfo = await YoutubeInfoController.utils.buildOrUseVideoStreamInfo(config.id.videoId, streams);
      pageResult ??= await YoutubeInfoController.video.fetchVideoPage(config.id.videoId);
      streams ??= await YoutubeInfoController.video.fetchVideoStreams(config.id.videoId);
    } catch (_) {}

    var playlistInfo = config.playlistInfo;
    final playlistId = config.playlistId;

    if (playlistInfo == null && playlistId != null && playlistId.isNotEmpty) {
      try {
        final pl = await YoutubeInfoController.playlist.fetchPlaylist(playlistId: playlistId);
        playlistInfo = pl?.info;
      } catch (_) {}
    }

    final filenameWrapper = config.filename;
    final fileExtension = getOutputContainer(videoStream, audioStream) ?? 'm4a';
    final directoryPath = _getGroupDirectoryPath(groupName);
    String finalFilenameTemp = filenameWrapper.filename;
    bool requiresRenaming = false;
    String? reservedOutputKey;
    bool didStartDownloading = false;

    File? df;
    try {
      if (finalFilenameTemp.isEmpty || finalFilenameTemp == fileExtension || finalFilenameTemp == '.$fileExtension') {
        finalFilenameTemp = settings.youtube.defaultFilenameBuilder;
        requiresRenaming = true;
      }

      final finalFilenameTempRebuilt = filenameBuilder.rebuildFilenameWithDecodedParams(
        finalFilenameTemp,
        id.videoId,
        streamInfo,
        pageResult,
        config.streamInfoItem,
        playlistInfo,
        videoStream,
        audioStream,
        config.originalIndex,
        config.totalLength,
      );
      if (finalFilenameTempRebuilt != null && finalFilenameTempRebuilt.isNotEmpty) {
        finalFilenameTemp = finalFilenameTempRebuilt;
        requiresRenaming = true;
      }

      await Directory(directoryPath).create(recursive: true);
      final filenameCleanTemp = outputFilename(finalFilenameTemp, fileExtension, directoryPath);
      if (filenameCleanTemp != finalFilenameTemp) {
        finalFilenameTemp = filenameCleanTemp;
        requiresRenaming = true;
      }

      final unsuffixedFilename = finalFilenameTemp;
      String outputKey = _getActiveOutputKey(groupName, finalFilenameTemp);
      for (int i = 1; !_activeOutputFilenames.add(outputKey); i++) {
        finalFilenameTemp = DownloadTaskFilename.withNumberSuffix(unsuffixedFilename, i, parentDirPath: directoryPath);
        outputKey = _getActiveOutputKey(groupName, finalFilenameTemp);
        requiresRenaming = true;
      }
      reservedOutputKey = outputKey;

      if (requiresRenaming) {
        // ignore: invalid_use_of_protected_member
        config.rename(finalFilenameTemp);
        await _saveDownloadTaskConfig(groupName, config);
      }

      File? videoFile;
      File? audioFile;

      bool isVideoFileCached = false;
      bool isAudioFileCached = false;

      _DownloadErrorDescriptionsWrapper? downloadErrorDescription;

      _onRawDownloadStarted(id, filenameWrapper);
      didStartDownloading = true;

      if (streams != null && streams.playability.status != VideoPlayabiltyStatus.ok) {
        final missingStreams = config.fetchMissingVideo != false && config.fetchMissingAudio == false
            ? streams.videoStreams.isEmpty && streams.mixedStreams.isEmpty
            : streams.audioStreams.isEmpty && streams.mixedStreams.isEmpty;
        if (missingStreams) {
          final info = {
            'info': streamInfo?.toMap(),
            'page': pageResult?.toMap(),
            'streams': streams.toMap()..remove('info'),
          };
          final infoFile = FileParts.join(directoryPath, "${filenameWrapper.filename}.json");
          await infoFile.writeAsJsonAtomic(info);

          useCachedVersionsIfAvailable = true;
          if (config.wantsAudio) {
            final audioExisting = await AudioCacheController.inst.getCachedAudioForId(config.id.videoId);

            if (audioExisting != null) {
              audioFile = audioExisting.file;
              isAudioFileCached = true;
            }
          }
          if (config.wantsVideo(audioOnlyDefault: false)) {
            final allCachedVideos = await VideoController.inst.getNVFromIDSorted(config.id.videoId);
            final videoExisting = await allCachedVideos.firstWhereEffAsync((e) => File(e.path).exists());
            if (videoExisting != null) {
              videoFile = File(videoExisting.path);
              isVideoFileCached = true;
            }

            VideoController.inst.videosPriorityManager.setVideoPriority(config.id.videoId, CacheVideoPriority.VIP);
          }

          downloadErrorDescription = _DownloadErrorDescriptionsWrapper.createOrAdd(
            downloadErrorDescription,
            _DownloadErrorDescription.videoIsNotAvailable(
              playabilty: streams.playability,
              videoId: streams.videoId,
              videoTitle: streams.info?.title ?? pageResult?.videoInfo?.title ?? '?',
              infoFile: infoFile,
              cachedAudio: audioFile,
              cachedVideo: videoFile,
            ),
          );
        }
      }

      final file = FileParts.join(directoryPath, finalFilenameTemp);
      final fileAlreadyDownloaded = await file.exists();
      if (!deleteOldFile && !fileAlreadyDownloaded && splitByChapters) {
        final partsPath = _getChaptersDirectoryPath(file.path);
        if (await Directory(partsPath).exists()) {
          df = await _findFirstChapterFileSync.thready(file.path);
        }
      }

      if (fileAlreadyDownloaded) {
        if (deleteOldFile) {
          try {
            await file.delete();
            onOldFileDeleted?.call(file);
          } catch (_) {}
        } else {
          df = file;
        }
      }

      if (df == null) {
        // -- only download if file wasnt downloaded before

        Future<bool> fileSizeQualified({
          required File file,
          required int targetSize,
          int allowanceBytes = 1024,
        }) async {
          final fileSize = await file.fileSize();
          return fileSize != null && fileSize >= targetSize - allowanceBytes; // it can be bigger cuz metadata and artwork may be added later
        }

        // -- a requested stream that failed must not end up as a (partial) final file
        bool streamFailed = false;

        if (!YoutubeInfoController.video.jsPreparedIfRequired) await YoutubeInfoController.video.ensureJSPlayerInitialized();

        // --------- Downloading Choosen Video.
        if (videoStream != null) {
          final filecache = await videoStream.getCachedFile(id.videoId);
          if (useCachedVersionsIfAvailable && filecache != null && await fileSizeQualified(file: filecache, targetSize: videoStream.sizeInBytes)) {
            videoFile = filecache;
            isVideoFileCached = true;
          } else {
            final progressMap = _getOrCreateProgressMap(downloadsVideoProgressMap, id);
            final totalSize = videoStream.sizeInBytes;
            int bytesLength = 0;
            videoFile = await _checkFileAndDownload(
              groupName: groupName,
              url: videoStream.buildUrl(),
              targetSize: totalSize,
              config: config,
              destinationFilePath: _getTempDownloadPath(directoryPath, _kTempVideoPrefix, filenameWrapper, videoStream),
              onInitialFileSize: (initialFileSize) => bytesLength = initialFileSize,
              downloadingStream: (downloadedBytesLength) {
                bytesLength += downloadedBytesLength;
                progressMap[filenameWrapper] = DownloadProgress(
                  progress: bytesLength,
                  totalProgress: totalSize,
                );
              },
            );
          }

          final qualified = await fileSizeQualified(file: videoFile, targetSize: videoStream.sizeInBytes);
          if (qualified) {
            await onVideoFileReady(videoFile);

            // if we should keep as a cache, we copy the downloaded file to cache dir
            // -- [!isVideoFileCached] is very important, otherwise it will copy to itself (0 bytes result).
            if (isVideoFileCached == false && keepCachedVersionsIfDownloaded) {
              await videoFile.copy(videoStream.cachePath(id.videoId));
            }
          } else {
            downloadErrorDescription = _DownloadErrorDescriptionsWrapper.createOrAdd(
              downloadErrorDescription,
              _DownloadErrorDescription.nonQualifiedFileSize(
                await videoFile.fileSize(),
                videoStream.sizeInBytes,
              ),
            );
            streamFailed = true;
          }
        }
        // -----------------------------------

        // --------- Downloading Choosen Audio.
        if (!streamFailed && audioStream != null) {
          downloadsVideoProgressMap.value[id]?.remove(filenameWrapper); // remove video progress so that audio progress is shown

          final filecache = await audioStream.getCachedFile(id.videoId);
          if (useCachedVersionsIfAvailable && filecache != null && await fileSizeQualified(file: filecache, targetSize: audioStream.sizeInBytes)) {
            audioFile = filecache;
            isAudioFileCached = true;
          } else {
            final progressMap = _getOrCreateProgressMap(downloadsAudioProgressMap, id);
            final totalSize = audioStream.sizeInBytes;
            int bytesLength = 0;
            audioFile = await _checkFileAndDownload(
              groupName: groupName,
              url: audioStream.buildUrl(),
              targetSize: totalSize,
              config: config,
              destinationFilePath: _getTempDownloadPath(directoryPath, _kTempAudioPrefix, filenameWrapper, audioStream),
              onInitialFileSize: (initialFileSize) => bytesLength = initialFileSize,
              downloadingStream: (downloadedBytesLength) {
                bytesLength += downloadedBytesLength;
                progressMap[filenameWrapper] = DownloadProgress(
                  progress: bytesLength,
                  totalProgress: totalSize,
                );
              },
            );
          }
          final qualified = await fileSizeQualified(file: audioFile, targetSize: audioStream.sizeInBytes);

          if (qualified) {
            await onAudioFileReady(audioFile);

            // if we should keep as a cache, we copy the downloaded file to cache dir
            // -- [!isAudioFileCached] is very important, otherwise it will copy to itself (0 bytes result).
            if (isAudioFileCached == false && keepCachedVersionsIfDownloaded) {
              await audioFile.copy(audioStream.cachePath(id.videoId));
            }
          } else {
            downloadErrorDescription = _DownloadErrorDescriptionsWrapper.createOrAdd(
              downloadErrorDescription,
              _DownloadErrorDescription.nonQualifiedFileSize(
                await audioFile.fileSize(),
                audioStream.sizeInBytes,
              ),
            );
            streamFailed = true;
          }
        }
        // -----------------------------------

        if (!streamFailed) {
          final output = FileParts.joinPath(directoryPath, filenameWrapper.filename);
          if (videoFile != null && audioFile != null) {
            final didMerge = await NamidaFFMPEG.inst.mergeAudioAndVideo(
              videoPath: videoFile.path,
              audioPath: audioFile.path,
              outputPath: output,
            );
            if (didMerge) {
              df = File(output);
              if (!isVideoFileCached) videoFile.delete().ignoreError();
              if (!isAudioFileCached) audioFile.delete().ignoreError();
            } else {
              File(output).delete().ignoreError(); // -- a failed merge can leave an empty/partial output
              downloadErrorDescription = _DownloadErrorDescriptionsWrapper.createOrAdd(
                downloadErrorDescription,
                _DownloadErrorDescription.mergeError(
                  videoPath: videoFile.path,
                  audioPath: audioFile.path,
                  outputPath: output,
                ),
              );
            }
          } else {
            // -- renaming files, or copying if cached
            final sourceFile = videoFile ?? audioFile;
            Object? outputError;
            if (sourceFile != null) {
              final isCachedVersion = videoFile != null ? isVideoFileCached : isAudioFileCached;
              try {
                df = isCachedVersion ? await sourceFile.copy(output) : await sourceFile.move(output, onError: (e) => outputError = e);
              } catch (e) {
                outputError = e;
              }
            }
            if (df == null) {
              downloadErrorDescription = _DownloadErrorDescriptionsWrapper.createOrAdd(
                downloadErrorDescription,
                _DownloadErrorDescription.fileDoesNotExistAfterRenameOrCopy(
                  vfile: videoFile,
                  vpath: output,
                  visCachedVersion: isVideoFileCached,
                  afile: audioFile,
                  apath: output,
                  aisCachedVersion: isAudioFileCached,
                  error: outputError,
                ),
              );
            }
          }
        }

        if (df != null && onOutputFileReady != null) df = await onOutputFileReady(df) ?? df;

        // -- [df] can still be valid here, ex: video is unavailable but cached files were used.
        if (downloadErrorDescription != null && downloadErrorDescription.exceptions.isNotEmpty) {
          throw downloadErrorDescription;
        }
      }
    } on DownloadCanceledException catch (_) {
    } catch (e, st) {
      printy('Error Downloading YT Video: $e', isError: true);
      final snackbar = getDownloadErrorSnackbar(e, directoryPath);
      snackyy(
        title: 'Error Downloading',
        message: snackbar.message,
        isError: true,
        merge: snackbar.merge,
      );
      logger.error('YoutubeController.downloadYoutubeVideoRaw: Error Downloading', e: e, st: st);
    }

    if (reservedOutputKey != null) _activeOutputFilenames.remove(reservedOutputKey);
    if (didStartDownloading) _onRawDownloadEnded(id, filenameWrapper);

    _onRawDownloadResult(
      videoId: id,
      filename: filenameWrapper,
      downloadedFile: df,
      isPaused: youtubeDownloadTasksInQueueMap.value[groupName]?[filenameWrapper] == false,
      isStopped: _isTaskStopped(groupName, config),
    );
    return df;
  }

  /// the file returned may not be complete if the client was closed.
  Future<File> _checkFileAndDownload({
    required Uri? url,
    required int targetSize,
    required DownloadTaskGroupName groupName,
    required YoutubeItemDownloadConfig config,
    required String destinationFilePath,
    required void Function(int initialFileSize) onInitialFileSize,
    required void Function(int downloadedBytesLength) downloadingStream,
  }) async {
    // -- stopped while preparing/writing tags etc, where there was no download client to stop.
    if (_isTaskStopped(groupName, config)) throw const DownloadCanceledException();

    final filename = config.filename;

    final file = File(destinationFilePath); // -- created by the download isolate if needed
    final fileStat = await file.stat();
    final initialFileSizeOnDisk = fileStat.type == FileSystemEntityType.notFound ? 0 : fileStat.size; // used as a range bytes for download request
    onInitialFileSize(initialFileSizeOnDisk);
    // only download if the download is incomplete, useful sometimes when file 'moving' fails.
    Object? downloadException;
    if (initialFileSizeOnDisk < targetSize) {
      (_downloadClientsMap[groupName] ??= {})[filename] = file;
      downloadException = await _downloadManager.download(
        url: url,
        file: file,
        totalBytes: targetSize,
        threads: settings.youtube.downloadThreadsCount.value,
        downloadingStream: downloadingStream,
      );
    }
    _downloadClientsMap[groupName]?.remove(filename);
    if (downloadException != null) {
      throw downloadException;
    }
    return file;
  }

  final _downloadManager = FilesDownloadManager.inst;

  /// a failed stream download as shown to the user, stream urls carry the user's ip.
  static String toStreamDownloadErrorText(Object error) {
    return switch (error) {
      DownloadRequestException(statusCode: 403, :final userText) => '$userText: YouTube refused the stream, try again later',
      DownloadRequestException(:final userText) => userText,
      _ => error.toString(),
    };
  }

  @visibleForTesting
  static ({String message, SnackbarMerge? merge}) getDownloadErrorSnackbar(Object error, String directoryPath) {
    final message = toStreamDownloadErrorText(error);
    final cause = switch (error) {
      _DownloadErrorDescriptionsWrapper(exceptions: [final exception]) => exception.error,
      _ => error,
    };
    final sharedCause = switch (cause) {
      FileSystemException(:final osError?) => '$osError\n$directoryPath',
      DownloadRequestException() => message,
      _ => null,
    };
    if (sharedCause == null) return (message: message, merge: null);
    final merge = SnackbarMerge(
      group: .downloadsFailed,
      id: sharedCause,
      count: 1,
      toMessage: (total) => '${lang.failed}: $total\n$sharedCause',
    );
    return (message: message, merge: merge);
  }

  File? _latestSingleDownloadingFile;
  Future<NamidaVideo?> downloadYoutubeVideo({
    required String id,
    required VideoStream stream,
    required DateTime? creationDate,
    required void Function(List<VideoStream> availableStreams) onAvailableQualities,
    required void Function(VideoStream choosenStream) onChoosingQuality,
    required void Function(int downloadedBytesLength) downloadingStream,
    required void Function(int initialFileSize) onInitialFileSize,
    required bool Function() canStartDownloading,
  }) async {
    if (id == '') return null;
    NamidaVideo? dv;
    try {
      // --------- Getting Video to Download.
      VideoStream erabaretaStream = stream;

      onChoosingQuality(erabaretaStream);
      // ------------------------------------

      // --------- Downloading Choosen Video.
      String getVPath(bool isTemp) {
        return isTemp ? erabaretaStream.cachePathTemp(id) : erabaretaStream.cachePath(id);
      }

      final erabaretaStreamSizeInBytes = erabaretaStream.sizeInBytes;

      final file = await File(getVPath(true)).create(); // retrieving the temp file (or creating a new one).
      int initialFileSizeOnDisk = 0;
      try {
        initialFileSizeOnDisk = await file.length(); // fetching current size to be used as a range bytes for download request
      } catch (_) {}
      onInitialFileSize(initialFileSizeOnDisk);

      bool downloaded = false;
      final newFilePath = getVPath(false);
      if (initialFileSizeOnDisk >= erabaretaStreamSizeInBytes) {
        try {
          final movedFile = await file.move(
            newFilePath,
            goodBytesIfCopied: (newFileLength) async => (await file.length()) > newFileLength - 1024,
          );
          downloaded = movedFile != null;
        } catch (_) {}
      } else {
        // only download if the download is incomplete, useful sometimes when file 'moving' fails.
        if (!canStartDownloading()) return null;

        _downloadManager.stopDownload(file: _latestSingleDownloadingFile); // disposing old download process
        _latestSingleDownloadingFile = file;

        if (!YoutubeInfoController.video.jsPreparedIfRequired) await YoutubeInfoController.video.ensureJSPlayerInitialized();

        final downloadException = await _downloadManager.download(
          url: erabaretaStream.buildUrl(),
          file: file,
          totalBytes: erabaretaStreamSizeInBytes,
          threads: settings.youtube.downloadThreadsCount.value,
          downloadingStream: downloadingStream,
          moveTo: newFilePath,
          moveToRequiredBytes: erabaretaStreamSizeInBytes,
        );
        downloaded = downloadException == null;

        if (downloadException != null) {
          throw downloadException;
        }
      }

      if (downloaded) {
        dv = NamidaVideo(
          path: newFilePath,
          ytID: id,
          nameInCache: newFilePath.getFilenameWOExt,
          height: erabaretaStream.height,
          width: erabaretaStream.width,
          sizeInBytes: erabaretaStreamSizeInBytes,
          frameratePrecise: erabaretaStream.fps.toDouble(),
          creationTimeMS: creationDate?.millisecondsSinceEpoch ?? 0,
          durationMS: erabaretaStream.duration?.inMilliseconds ?? 0,
          bitrate: erabaretaStream.bitrate,
        );
      }
    } on DownloadCanceledException catch (_) {
    } catch (e, st) {
      printy('Error Downloading YT Video: $e', isError: true);
      snackyy(title: 'Error Downloading', message: toStreamDownloadErrorText(e), isError: true);
      logger.error('YoutubeController.downloadYoutubeVideo: Error Downloading', e: e, st: st);
    }

    return dv;
  }

  void stopLatestSingleDownload() {
    _downloadManager.stopDownload(file: _latestSingleDownloadingFile);
  }

  void dispose({bool closeCurrentDownloadClient = true, bool closeAllClients = false}) {
    if (closeCurrentDownloadClient) {
      stopLatestSingleDownload();
    }

    if (closeAllClients) {
      for (final c in _downloadClientsMap.values) {
        for (final file in c.values) {
          _downloadManager.stopDownload(file: file);
        }
      }
    }
  }
}

class _IsolateFunctions {
  static Future<_DownloadTaskInitWrapper> loadDownloadTasksInfoFileSync(_DownloadTasksLoadParams params) async {
    late final downloadTasksMainDBManager = DBWrapperMainSync(params.tasksDatabasesPath);

    final youtubeDownloadTasksMap = <DownloadTaskGroupName, Map<DownloadTaskFilename, YoutubeItemDownloadConfig>>{};
    final downloadedFilesMap = <DownloadTaskGroupName, Map<DownloadTaskFilename, File?>>{};
    final downloadsVideoProgressMap = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>>{};
    final downloadsAudioProgressMap = <DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>>{};
    final latestEditedGroupDownloadTask = <DownloadTaskGroupName, int>{};
    final groupsDirModifiedMS = <DownloadTaskGroupName, int>{};

    final allFiles = Directory(params.tasksDatabasesPath).listSyncSafe();
    final oldJsonFiles = <File>[];
    final newDBFiles = <File>[];
    for (var item in allFiles) {
      if (item is File) item.path.endsWith('.json') ? oldJsonFiles.add(item) : newDBFiles.add(item);
    }

    /// also migrates legacy temp files to the new naming.
    int? getTempFileSize(String directoryPath, String prefix, DownloadTaskFilename filename, StreamBase stream) {
      final path = YoutubeController._getTempDownloadPath(directoryPath, prefix, filename, stream);
      final stat = File(path).statSync();
      if (stat.type != FileSystemEntityType.notFound) return stat.size + FilesDownloadManager.chunksSizeSync(path);

      final legacyFile = File(YoutubeController._getLegacyTempDownloadPath(directoryPath, prefix, filename.filename, stream));
      final legacyStat = legacyFile.statSync();
      if (legacyStat.type == FileSystemEntityType.notFound) return null;
      try {
        legacyFile.renameSync(path);
        return legacyStat.size;
      } catch (_) {
        return null;
      }
    }

    DownloadTaskGroupName fileToGroupName(File file) {
      final filenameWOExt = file.path.getFilenameWOExt;
      return filenameWOExt.startsWith('.') ? const DownloadTaskGroupName.defaulty() : DownloadTaskGroupName(groupName: filenameWOExt);
    }

    // -- migrating old .json files to .db
    for (final file in oldJsonFiles) {
      final group = fileToGroupName(file);

      try {
        final res = file.readAsJsonSync(ensureExists: false) as Map<String, dynamic>?;
        if (res != null) {
          final downloadTasksGroupDB = await downloadTasksMainDBManager.getDB(
            group.groupName,
            config: const DBConfig(createIfNotExist: true, autoDisposeTimerDuration: null),
          );
          for (final r in res.entries) {
            downloadTasksGroupDB.put(r.key, r.value);
          }
          final downloadTasksGroupDBFile = downloadTasksGroupDB.fileInfo.file;
          final dbWasJustCreated = newDBFiles.firstWhereEff((f) => f.path == downloadTasksGroupDBFile.path) == null;
          if (dbWasJustCreated) newDBFiles.add(downloadTasksGroupDBFile);
          try {
            final originalFileDates = file.statSync();
            downloadTasksGroupDBFile.setLastModifiedSync(originalFileDates.modified);
            downloadTasksGroupDBFile.setLastAccessedSync(originalFileDates.accessed);
          } catch (_) {}
        }
      } catch (_) {}

      try {
        file.deleteSync();
      } catch (_) {}
    }

    bool hadEmptyGroups = false;
    final dbsThatHadError = <DownloadTaskGroupName, bool>{};

    for (final dbFile in newDBFiles) {
      final group = fileToGroupName(dbFile);

      if (youtubeDownloadTasksMap[group] == null) {
        final fileModified = dbFile.statSync().modified;
        youtubeDownloadTasksMap[group] = {};
        downloadedFilesMap[group] = {};
        // -- taken before the files are checked, a later change makes the folder newer than this
        final groupDirStat = FileStat.statSync(FileParts.joinPath(params.downloadLocation, group.groupName));
        groupsDirModifiedMS[group] = _DownloadedFilesValidator.getModifiedMSToStore(groupDirStat);
        if (fileModified != DateTime(1970)) {
          latestEditedGroupDownloadTask[group] ??= fileModified.millisecondsSinceEpoch;
        }
      }

      try {
        final downloadTasksGroupDB = await downloadTasksMainDBManager.getDB(group.groupName, config: const DBConfig(autoDisposeTimerDuration: null));
        downloadTasksGroupDB.loadEverything((itemMap) {
          final ytitem = YoutubeItemDownloadConfig.fromJson(itemMap);
          final String saveDirPath;
          File? existingFile;
          if (ytitem.cacheOnly) {
            saveDirPath = params.cacheTempDir;
            final cachePath = YoutubeController._getCacheTaskFilePath(ytitem, audiosCacheDir: params.audiosCacheDir, videosCacheDir: params.videosCacheDir);
            final cacheFile = cachePath == null ? null : File(cachePath);
            if (cacheFile != null && cacheFile.existsSync()) existingFile = cacheFile;
          } else {
            saveDirPath = FileParts.joinPath(params.downloadLocation, group.groupName);
            final file = FileParts.join(saveDirPath, ytitem.filename.filename);
            existingFile = file.existsSync() ? file : null;
            // -- a split download leaves no merged file behind, its chapters folder is what marks it as done
            if (existingFile == null && ytitem.splitByChapters == true) existingFile = YoutubeController._findFirstChapterFileSync(file.path);
          }
          final fileExists = existingFile != null;
          final itemFileName = ytitem.filename;
          youtubeDownloadTasksMap[group]![itemFileName] = ytitem;
          downloadedFilesMap[group]![itemFileName] = existingFile;
          if (!fileExists) {
            final audioStream = ytitem.audioStream;
            final audioSize = audioStream == null ? null : getTempFileSize(saveDirPath, YoutubeController._kTempAudioPrefix, itemFileName, audioStream);
            if (audioSize != null) {
              (downloadsAudioProgressMap[ytitem.id] ??= <DownloadTaskFilename, DownloadProgress>{}.obs).value[itemFileName] = DownloadProgress(
                progress: audioSize,
                totalProgress: audioStream!.sizeInBytes,
              );
            }
            final videoStream = ytitem.videoStream;
            final videoSize = videoStream == null ? null : getTempFileSize(saveDirPath, YoutubeController._kTempVideoPrefix, itemFileName, videoStream);
            if (videoSize != null) {
              (downloadsVideoProgressMap[ytitem.id] ??= <DownloadTaskFilename, DownloadProgress>{}.obs).value[itemFileName] = DownloadProgress(
                progress: videoSize,
                totalProgress: videoStream!.sizeInBytes,
              );
            }
          }
        });
      } catch (_) {
        dbsThatHadError[group] = true;
      }
      if (!hadEmptyGroups && (youtubeDownloadTasksMap[group]?.isEmpty ?? true)) {
        hadEmptyGroups = true;
      }
    }

    // we loop again to give a chance for duplicated groups, if any.
    if (hadEmptyGroups) {
      for (var dbFile in newDBFiles) {
        final group = fileToGroupName(dbFile);
        if (dbsThatHadError[group] != true && (youtubeDownloadTasksMap[group]?.isEmpty ?? true)) {
          // db is empty, delete it. we don't delete immediately at runtime bcz it might be accessed again after deleting and many bad things would happen.
          youtubeDownloadTasksMap.remove(group);
          downloadedFilesMap.remove(group);
          latestEditedGroupDownloadTask.remove(group);
          groupsDirModifiedMS.remove(group);
          try {
            dbFile.deleteSync();
          } catch (_) {}
        }
      }
    }

    downloadTasksMainDBManager.closeAll();

    return _DownloadTaskInitWrapper(
      youtubeDownloadTasksMap: youtubeDownloadTasksMap,
      downloadedFilesMap: downloadedFilesMap,
      downloadsVideoProgressMap: downloadsVideoProgressMap,
      downloadsAudioProgressMap: downloadsAudioProgressMap,
      latestEditedGroupDownloadTask: latestEditedGroupDownloadTask,
      groupsDirModifiedMS: groupsDirModifiedMS,
    );
  }
}

class _DownloadTaskInitWrapper {
  final Map<DownloadTaskGroupName, Map<DownloadTaskFilename, YoutubeItemDownloadConfig>> youtubeDownloadTasksMap;
  final Map<DownloadTaskGroupName, Map<DownloadTaskFilename, File?>> downloadedFilesMap;
  final Map<DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>> downloadsVideoProgressMap;
  final Map<DownloadTaskVideoId, RxMap<DownloadTaskFilename, DownloadProgress>> downloadsAudioProgressMap;
  final Map<DownloadTaskGroupName, int> latestEditedGroupDownloadTask;
  final Map<DownloadTaskGroupName, int> groupsDirModifiedMS;

  const _DownloadTaskInitWrapper({
    required this.youtubeDownloadTasksMap,
    required this.downloadedFilesMap,
    required this.downloadsVideoProgressMap,
    required this.downloadsAudioProgressMap,
    required this.latestEditedGroupDownloadTask,
    required this.groupsDirModifiedMS,
  });
}

class _DownloadTasksLoadParams {
  final String tasksDatabasesPath;
  final String downloadLocation;
  final String audiosCacheDir;
  final String videosCacheDir;
  final String cacheTempDir;

  const _DownloadTasksLoadParams({
    required this.tasksDatabasesPath,
    required this.downloadLocation,
    required this.audiosCacheDir,
    required this.videosCacheDir,
    required this.cacheTempDir,
  });
}

extension _MapUtils<MK, K, V> on Map<MK, Map<K, V>> {
  void _addAllEntries(Map<MK, Map<K, V>> other) {
    final mainMap = this;
    for (final entry in other.entries) {
      for (final e in entry.value.entries) {
        mainMap[entry.key] ??= <K, V>{};
        mainMap[entry.key]![e.key] = e.value;
      }
    }
  }
}

extension _RxMapUtils<MK, K, V> on Map<MK, RxMap<K, V>> {
  void _addAllEntries(Map<MK, RxMap<K, V>> other) {
    final mainMap = this;
    for (final entry in other.entries) {
      for (final e in entry.value.entries) {
        mainMap[entry.key] ??= <K, V>{}.obs;
        mainMap[entry.key]![e.key] = e.value;
      }
    }
  }
}

class _DownloadErrorDescriptionsWrapper implements Exception {
  _DownloadErrorDescriptionsWrapper._();

  final exceptions = <_DownloadErrorDescription>[];

  void add(_DownloadErrorDescription error) {
    exceptions.add(error);
  }

  static _DownloadErrorDescriptionsWrapper createOrAdd(_DownloadErrorDescriptionsWrapper? original, _DownloadErrorDescription error) {
    original ??= _DownloadErrorDescriptionsWrapper._();
    if (error.type == _DownloadErrorType.file_does_not_exist_after_rename_or_copy || error.type == _DownloadErrorType.non_qualified_file_size) {
      if (original.exceptions.any((element) => element.type == _DownloadErrorType.video_is_not_available)) {
        return original; // dont add these errors if video not available
      }
    }
    original.add(error);
    return original;
  }

  @override
  String toString() {
    return exceptions.map((e) => e.toString()).join('\n\n');
  }
}

class _DownloadErrorDescription implements Exception {
  final _DownloadErrorType type;
  final String message;
  final Object? error;
  const _DownloadErrorDescription._(this.type, this.message, {this.error});

  factory _DownloadErrorDescription.nonQualifiedFileSize(int? size, int requiredSize) {
    final msg = 'size: $size | requiredSize $requiredSize | diff ${requiredSize - (size ?? 0)}';
    return _DownloadErrorDescription._(
      _DownloadErrorType.non_qualified_file_size,
      msg,
    );
  }

  factory _DownloadErrorDescription.mergeError({required String videoPath, required String audioPath, required String outputPath}) {
    final msg = 'videoPath: $videoPath | audioPath: $audioPath | outputPath: $outputPath';
    return _DownloadErrorDescription._(
      _DownloadErrorType.merge_error,
      msg,
    );
  }

  factory _DownloadErrorDescription.videoIsNotAvailable({
    required String videoId,
    required String videoTitle,
    required VideoPlayabilty playabilty,
    required File infoFile,
    required File? cachedAudio,
    required File? cachedVideo,
  }) {
    final extraReasons = [playabilty.reason, ...?playabilty.messages].whereType<String>();
    final extraReasonsText = extraReasons.isEmpty ? '' : ' | ${extraReasons.join(' | ')}';
    String msg = 'playability: ${playabilty.status.name}$extraReasonsText\n$videoId - $videoTitle\nvideo info is saved to ${infoFile.path}';
    if (cachedAudio != null) msg = '$msg\ncached audio was found and will be used instead';
    if (cachedVideo != null) msg = '$msg\ncached video was found and will be used instead';
    return _DownloadErrorDescription._(
      _DownloadErrorType.video_is_not_available,
      msg,
    );
  }

  factory _DownloadErrorDescription.fileDoesNotExistAfterRenameOrCopy({
    required File? vfile,
    required String vpath,
    required bool visCachedVersion,
    required File? afile,
    required String apath,
    required bool aisCachedVersion,
    required Object? error,
  }) {
    final vmsg = 'vfile: $vfile | vpath $vpath | visCachedVersion $visCachedVersion';
    final amsg = 'afile: $afile | apath $apath | aisCachedVersion $aisCachedVersion';
    String msg = '$vmsg\n$amsg';
    if (error != null) msg = '$msg\nerror: $error';
    return _DownloadErrorDescription._(
      _DownloadErrorType.file_does_not_exist_after_rename_or_copy,
      msg,
      error: error,
    );
  }

  @override
  String toString() => 'type: ${type.name}\nmessage: $message';
}

enum _DownloadErrorType {
  video_is_not_available,
  non_qualified_file_size,
  merge_error,
  file_does_not_exist_after_rename_or_copy,
}
