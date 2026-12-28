import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:just_audio/just_audio.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:namida_waveform/namida_waveform.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/streams/video_streams_result.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/media_info.dart';
import 'package:namida/class/search_matcher.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/audio_cache_controller.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/ffmpeg_controller.dart';
import 'package:namida/controller/files_download_manager.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dirs_file_filter.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/video_widget.dart';
import 'package:namida/youtube/controller/youtube_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';

part 'video_controller.offset.dart';
part 'video_controller.priority.dart';

class NamidaVideoWidget extends StatefulWidget {
  final bool enableControls;
  final double? disableControlsUnderPercentage;
  final VoidCallback? onMinimizeTap;
  final bool fullscreen;
  final bool isPip;
  final bool zoomInToFullscreen;
  final bool swipeUpToFullscreen;
  final bool isLocal;

  const NamidaVideoWidget({
    super.key,
    this.enableControls = true,
    this.disableControlsUnderPercentage,
    this.onMinimizeTap,
    this.fullscreen = false,
    this.isPip = false,
    this.zoomInToFullscreen = true,
    this.swipeUpToFullscreen = false,
    required this.isLocal,
  });

  @override
  State<NamidaVideoWidget> createState() => _NamidaVideoWidgetState();
}

class _NamidaVideoWidgetState extends State<NamidaVideoWidget> {
  void _verifyAndEnterFullScreen() {
    if (NamidaNavigator.inst.isInFullScreen) {
      _cancelZoom();
      return;
    }

    if (VideoController.inst.videoZoomAdditionalScale.value > 1.1) {
      VideoController.inst.toggleFullScreenVideoView(isLocal: widget.isLocal);
    }
    // else if (videoZoomAdditionalScale.value < 0.7) {
    //   NamidaNavigator.inst.exitFullScreen();
    // }

    _cancelZoom();
  }

  void _cancelZoom() {
    VideoController.inst.videoZoomAdditionalScale.value = 0.0;
    _startedZoomSession = null;
    _zoomStartSuccessCount = 0;
  }

  bool? _startedZoomSession;
  int _zoomStartSuccessCount = 0;

  @override
  Widget build(BuildContext context) {
    final showControls = widget.isPip
        ? false
        : widget.fullscreen
        ? true
        : widget.enableControls;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: !widget.swipeUpToFullscreen
          ? null
          : (details) {
              final drag = details.localDelta.dy;

              if (_startedZoomSession == false) return;
              if (_startedZoomSession == null) {
                if (_zoomStartSuccessCount < 0) {
                  _startedZoomSession = false;
                } else if (_zoomStartSuccessCount < 3) {
                  final success = details.localDelta.dy <= 1.0 && details.localDelta.dx.abs() <= 1.0;
                  _zoomStartSuccessCount += (success ? 1 : -1);
                } else {
                  _startedZoomSession = true;
                }
                return;
              }

              if (VideoController.inst.videoZoomAdditionalScale.value >= 0) {
                VideoController.inst.videoZoomAdditionalScale.value -= drag * 0.02;
              }
            },
      onPointerUp: !widget.swipeUpToFullscreen ? null : (details) => _verifyAndEnterFullScreen(),
      onPointerCancel: !widget.swipeUpToFullscreen ? null : (event) => _cancelZoom(),
      child: NamidaVideoControls(
        key: !showControls
            ? null
            : widget.fullscreen
            ? VideoController.inst.videoControlsKeyFullScreen
            : VideoController.inst.videoControlsKey,
        isLocal: widget.isLocal,
        onMinimizeTap: widget.onMinimizeTap,
        showControls: showControls,
        disableControlsUnderPercentage: widget.disableControlsUnderPercentage,
        isFullScreen: widget.fullscreen,
      ),
    );
  }
}

class VideoController {
  static VideoController get inst => _instance;
  static final VideoController _instance = VideoController._internal();
  VideoController._internal();

  final videoZoomAdditionalScale = 0.0.obs;

  void updateShouldShowControls(double animationValue) {
    final ytmini = videoControlsKey.currentState;
    if (ytmini == null) return;
    final isExpanded = animationValue >= 0.95;
    if (isExpanded) {
      // YoutubeMiniplayerUiController.inst.startDimTimer(); // bad experience honestly
    } else {
      // YoutubeMiniplayerUiController.inst.cancelDimTimer();
      ytmini.setControlsVisibily(false);
    }
  }

  Future<void> toggleFullScreenVideoView({
    required bool isLocal,
    bool? setOrientations,
  }) async {
    final aspect = Player.inst.videoPlayerInfo.value?.aspectRatio;
    Widget videoControls = NamidaVideoControls(
      key: VideoController.inst.videoControlsKeyFullScreen,
      isLocal: isLocal,
      onMinimizeTap: NamidaNavigator.inst.exitFullScreen,
      showControls: true,
      isFullScreen: true,
    );

    await NamidaNavigator.inst.toggleFullScreen(
      videoControls,
      setOrientations: setOrientations ?? (aspect == null ? true : aspect > 1),
    );
  }

  // final videosCountExtractingProgress = 0.obs;
  // final videosCountExtractingTotal = 0.obs;
  // late final videosExtractingProgress = ProgressPercentage(videosCountExtractingProgress, videosCountExtractingTotal);

  final currentBrigthnessDim = 1.0.obs;

  final videoControlsKey = GlobalKey<NamidaVideoControlsState>();
  final videoControlsKeyFullScreen = GlobalKey<NamidaVideoControlsState>();

  int get localVideosTotalCount => _allVideoPaths.length;

  /// `current/total` while extracting, `?` while listing paths, otherwise how many were found.
  String getLocalVideosCountTextR() {
    final current = localVideoExtractCurrent.valueR;
    final total = localVideoExtractTotal.valueR;
    if (total != 0) return '${current ?? total}/$total';
    if (current != null) return '?';
    return localVideosTotalCount.formatDecimal();
  }

  final localVideoExtractCurrent = Rxn<int>();
  final localVideoExtractTotal = 0.obs;

  final currentVideoConfig = CurrentVideoConfig();
  Rxn<NamidaVideo> get currentVideo => currentVideoConfig.currentVideo;

  /// `path`: `NamidaVideo`
  var _videoPathsInfoMap = <String, NamidaVideo>{};

  var _allVideoPaths = <String>{};

  /// `id`: `<NamidaVideo>[]`
  var _videoCacheIDMap = <String, List<NamidaVideo>>{};

  final videosPriorityManager = VideosPriorityManager();

  FilePathMatcher? _videoFilesSearchMatcher;

  late final _videoCacheIDMapDB = DBWrapper.openFromInfo(
    fileInfo: AppPaths.VIDEOS_CACHE_DB_INFO,
    config: const DBConfig(createIfNotExist: true),
  );
  late final _videoLocalMapDB = DBWrapper.openFromInfo(
    fileInfo: AppPaths.VIDEOS_LOCAL_DB_INFO,
    config: const DBConfig(createIfNotExist: true),
  );

  Iterable<NamidaVideo> get videosInCache sync* {
    for (final vids in _videoCacheIDMap.values) {
      yield* vids;
    }
  }

  void addYTVideoToCacheMap(String id, NamidaVideo nv) {
    if (id.isEmpty) return;
    _videoCacheIDMap[id]?.removeWhere((element) => element.path == nv.path && (element.isMissingInfo || nv.isMissingInfo));
    _videoCacheIDMap.addNoDuplicatesForce(id, nv);
    // well, no matter what happens, sometimes the info coming has extra info
    _videoCacheIDMap[id]?.removeDuplicates((element) => "${element.height}_${element.resolution}_${element.path}");
    _saveCachedVideos(id);
  }

  Map<String, Map<String, dynamic>> buildCacheVideosSyncInfoByFilename() {
    final result = <String, Map<String, dynamic>>{};
    for (final videos in _videoCacheIDMap.values) {
      for (final v in videos) {
        result[v.path.getFilename] = v.toJson();
      }
    }
    return result;
  }

  void importSyncedCacheVideoInfo(String fileName, Map<String, dynamic> info) {
    info['path'] = FileParts.joinPath(AppDirs.VIDEOS_CACHE, fileName);
    final nv = NamidaVideo.fromJson(info);
    final id = nv.ytID;
    if (id == null || id.isEmpty) return;
    addYTVideoToCacheMap(id, nv);
  }

  NamidaVideo addLocalVideoFileInfoToCacheMap(String path, MediaInfo info, FileStat fileStats, {String? ytID}) {
    final nv = _getNVFromFFMPEGMap(
      mediaInfo: info,
      ytID: ytID,
      path: path,
      stats: fileStats,
    );
    _videoPathsInfoMap[path] = nv;
    unawaited(_videoLocalMapDB.put(path, nv.toJson()));
    return nv;
  }

  bool doesVideoExistsInCache(String youtubeId) {
    if (youtubeId.isEmpty) return false;
    return _videoCacheIDMap[youtubeId]?.isNotEmpty ?? false;
  }

  bool hasNVCachedFromID(String youtubeId) {
    return _videoCacheIDMap[youtubeId]?.isNotEmpty ?? false;
  }

  Future<List<NamidaVideo>> getNVFromID(String youtubeId) async {
    if (youtubeId.isEmpty) return [];
    return await _videoCacheIDMap[youtubeId]?.whereAsync((element) => File(element.path).exists()).toList() ?? [];
  }

  Future<List<NamidaVideo>> getNVFromIDSorted(String youtubeId) async {
    if (youtubeId.isEmpty) return [];
    await _extractMissingInfo(youtubeId);
    final videos = await _videoCacheIDMap[youtubeId]?.whereAsync((element) => File(element.path).exists()).toList() ?? [];
    videos.sortByReverseAlt(
      (e) {
        if (e.resolution != 0) return e.resolution;
        if (e.height != 0) return e.height;
        return 0;
      },
      (e) => e.frameratePrecise,
    );
    return videos;
  }

  Future<void> _extractMissingInfo(String id) async {
    final videos = _videoCacheIDMap[id];
    if (videos == null || !videos.any((e) => e.isMissingInfo)) return;

    await videos.where((e) => e.isMissingInfo).toFixedList().loopConcurrent((video) async {
      final stats = await File(video.path).stat();
      final nv = await _extractNVFromCacheVideo(stats: stats, id: id, path: video.path);
      final index = videos.indexOf(video);
      if (index >= 0) videos[index] = nv;
    });
    unawaited(_saveCachedVideos(id));
  }

  Future<List<NamidaVideo>> getCurrentVideosInCache() async {
    final all = <NamidaVideo>[];
    for (final vl in _videoCacheIDMap.values) {
      all.addAll(vl);
    }
    if (all.isEmpty) return all;
    final paths = all.map((v) => v.path).toFixedList();
    final existing = await Isolate.run(() {
      final existing = <String>{};
      for (final path in paths) {
        if (File(path).existsSync()) existing.add(path);
      }
      return existing;
    });
    return all.where((v) => existing.contains(v.path)).toList();
  }

  void removeNVFromCacheMap(String youtubeId, String path) {
    _videoCacheIDMap[youtubeId]?.removeWhere((element) => element.path == path);
    _saveCachedVideos(youtubeId);
  }

  Future<void> deleteAllVideosForVideoId(String youtubeId) async {
    final videos = _videoCacheIDMap[youtubeId];
    _videoCacheIDMap.remove(youtubeId);
    _saveCachedVideos(youtubeId);
    if (videos != null) await Future.wait(videos.map((item) => File(item.path).tryDeleting()));
  }

  void clearCachedVideosMap() {
    _videoCacheIDMap.clear();
    _videoCacheIDMapDB.deleteEverything();
  }

  /// What video widgets paint. Follows the player, except that `keepVideoFrameOnSwitch` keeps the
  /// previous frame across a switch, the texture is never torn down between items so it is still there.
  RxBaseCore<VideoInfoData?> get displayedVideoInfo => _displayedVideoInfo;
  final _displayedVideoInfo = Rxn<VideoInfoData>();

  /// a local video that didn't render by then isn't worth a stale frame anymore.
  static const _kVideoFrameHoldTimeout = Duration(seconds: 2);

  Timer? _videoFrameHoldTimer;

  void onVideoInfoChanged(VideoInfoData? info) {
    if (info != null && info.isInitialized) {
      _videoFrameHoldTimer?.cancel();
      _videoFrameHoldTimer = null;
      _displayedVideoInfo.value = info;
    } else if (_videoFrameHoldTimer == null) {
      _displayedVideoInfo.value = null;
    }
  }

  void holdVideoFrameFor(Playable item) {
    if (!settings.keepVideoFrameOnSwitch.value) return;
    if (_displayedVideoInfo.value?.isInitialized != true || !_hasReadyVideoFor(item)) return dropVideoFrameHold();
    _videoFrameHoldTimer?.cancel();
    _videoFrameHoldTimer = Timer(_kVideoFrameHoldTimeout, dropVideoFrameHold);
  }

  void dropVideoFrameHold() {
    _videoFrameHoldTimer?.cancel();
    _videoFrameHoldTimer = null;
    onVideoInfoChanged(Player.inst.videoPlayerInfo.value);
  }

  /// wether [item] can start rendering without fetching anything, holding over a fetch would stall.
  bool _hasReadyVideoFor(Playable item) {
    if (!settings.enableVideoPlayback.value) return false;
    return item.execute(
          selectable: (finalItem) {
            final track = finalItem.track;
            if (track is Video) return track.isPhysical;
            final source = settings.videoPlaybackSource.value;
            if (source != VideoPlaybackSource.local && hasNVCachedFromID(track.youtubeID)) return true;
            if (source != VideoPlaybackSource.youtube) {
              for (final path in _getPossibleVideosPathsFromAudioFile(track.path)) {
                if (_videoPathsInfoMap[path] != null) return true;
              }
            }
            return false;
          },
          youtubeID: (finalItem) => !settings.youtube.isAudioOnlyMode.value && hasNVCachedFromID(finalItem.id),
        ) ??
        false;
  }

  Future<NamidaVideo?> updateCurrentVideo(Track? track, {bool returnEarly = false, CurrentVideoConfig? configToUpdate}) async {
    configToUpdate ??= this.currentVideoConfig;

    configToUpdate.resetAll();
    if (track == null || track == kDummyTrack) return null;
    if (!returnEarly && !_allVideosLoadedCompleter.isCompleted) {
      await _cacheVideosLoadedCompleter.future;
      if (!_hasReadyVideoFor(track)) await _allVideosLoadedCompleter.future;
      if (!_canExecuteForCurrentTrackOnly(track)) return null;
    }
    if (!settings.enableVideoPlayback.value) return null;
    if (track is Video) {
      configToUpdate.isNoVideosAvailable.value = false;
      if (track.isPhysical) {
        NamidaVideo? nv = _videoPathsInfoMap[track.path];
        if (nv == null) {
          final stats = await File(track.path).stat();
          nv = NamidaVideo(
            path: track.path,
            height: 0,
            width: 0,
            sizeInBytes: stats.size,
            frameratePrecise: 0,
            creationTimeMS: stats.creationDate.millisecondsSinceEpoch,
            durationMS: 0,
            bitrate: 0,
          );
        }

        configToUpdate.currentVideo.value = nv;
        configToUpdate.currentPossibleLocalVideos.value = [nv];
        await playVideoCurrent(video: nv, track: track);
        return nv;
      } else {
        // -- the config carries it, the player can still be on another item
        if (returnEarly) return null;
        // -- also re set it if network
        await Player.inst.setVideo(
          source: await track.toAudioSource(0, 0, null),
          isFile: false,
          videoOnly: true,
        );
        return null;
      }
    }

    final trackYTID = track.youtubeID;
    if (await videosPriorityManager.getVideoPriority(trackYTID) == CacheVideoPriority.GETOUT) {
      configToUpdate.isNoVideosAvailable.value = true;
      configToUpdate.videoBlockedByType.value = VideoFetchBlockedBy.cachePriority;
      return null;
    }

    final possibleVideos = await _getPossibleVideosFromTrack(track);
    configToUpdate.currentPossibleLocalVideos.value = possibleVideos;

    if (possibleVideos.isEmpty && trackYTID == '') configToUpdate.isNoVideosAvailable.value = true;

    final vpsInSettings = settings.videoPlaybackSource.value;
    switch (vpsInSettings) {
      case VideoPlaybackSource.local:
        possibleVideos.retainWhere((element) => element.ytID == null); // leave all videos that doesnt have youtube id, i.e: local
        break;
      case VideoPlaybackSource.youtube:
        possibleVideos.retainWhere((element) => element.ytID != null); // leave all videos having youtube id
        break;
      default:
        null; // VideoPlaybackSource.auto
    }

    NamidaVideo? erabaretaVideo;
    if (possibleVideos.isNotEmpty) {
      final trackFilenameWOExt = track.path.getFilenameWOExt;
      final localPaths = possibleVideos.where((e) => e.ytID == null).map((e) => e.path);
      final sureLocalPaths = FilePathMatcher.getSureTrackVideos(videoPaths: localPaths, trackFilenameWOExt: trackFilenameWOExt, trackYTID: trackYTID);
      int getPickPriority(NamidaVideo video) {
        if (video.isNetwork || sureLocalPaths.contains(video.path)) return 2;
        if (video.ytID != null) return 1;
        return 0;
      }

      possibleVideos.sortByReverseAlts(
        [
          getPickPriority,
          (e) {
            if (e.resolution != 0) return e.resolution;
            if (e.height != 0) return e.height;
            return 0;
          },
          (e) => e.frameratePrecise,
        ],
      );
      erabaretaVideo = await possibleVideos.firstWhereEffAsync((element) => element.isNetwork ? true : File(element.path).exists());
    }

    configToUpdate.currentVideo.value = erabaretaVideo;

    if (returnEarly) return erabaretaVideo;

    if (erabaretaVideo == null && trackYTID.isNotEmpty) {
      if (vpsInSettings == VideoPlaybackSource.local) {
        configToUpdate.videoBlockedByType.value = VideoFetchBlockedBy.playbackSource;
      } else if (!ConnectivityController.inst.hasConnection) {
        configToUpdate.videoBlockedByType.value = VideoFetchBlockedBy.noNetwork;
      } else if (!ConnectivityController.inst.dataSaverMode.canFetchNetworkVideoStream) {
        configToUpdate.videoBlockedByType.value = VideoFetchBlockedBy.dataSaver;
      } else {
        final downloadedVideo = await getVideoFromYoutubeAndUpdate(trackYTID);
        erabaretaVideo = downloadedVideo;
      }
    }

    if (erabaretaVideo != null) {
      await playVideoCurrent(video: erabaretaVideo, track: track);
    }
    // saving video thumbnail
    final id = erabaretaVideo?.ytID;
    if (id != null) {
      ThumbnailManager.inst.getYoutubeThumbnailAndCache(id: id, type: ThumbnailType.video, allowVideoFrame: false);
    }

    return erabaretaVideo;
  }

  Future<void> playVideoCurrent({
    required NamidaVideo? video,
    (String, String)? cacheIdAndPath,
    required Track track,
  }) async {
    assert(video != null || cacheIdAndPath != null);
    if (!_canExecuteForCurrentTrackOnly(track)) return;

    final v = cacheIdAndPath != null ? _videoCacheIDMap[cacheIdAndPath.$1]?.firstWhereEff((e) => e.path == cacheIdAndPath.$2) : video;
    if (v != null) {
      currentVideo.value = v;
      final source = await v.toVideoSource();
      if (!_canExecuteForCurrentTrackOnly(track)) return;
      await Player.inst.setVideo(
        source: source,
        loopingAnimation: canLoopVideo(v, track.durationMS),
        sourceDurationMS: v.durationMS,
        isFile: !v.isNetwork,
        videoOnly: track is Video,
        startOffsetMS: getVideoStartOffsetMS(track),
      );
    }
  }

  final _playerFilledVideoPaths = <String>{};

  void fillCurrentVideoInfoFromPlayer(VideoInfoData info) {
    if (info.width <= 0 || info.height <= 0) return;
    final nv = currentVideo.value;
    if (nv == null || nv.ytID != null) return;
    if (nv.width > 0 && nv.height > 0 && !_playerFilledVideoPaths.contains(nv.path)) return;
    if (nv.width == info.width && nv.height == info.height) return;

    final track = Player.inst.currentTrack?.track;
    if (track == null) return;
    if (track is Video ? track.path != nv.path : nv.width > 0) return;

    final updated = NamidaVideo(
      path: nv.path,
      ytID: nv.ytID,
      nameInCache: nv.nameInCache,
      height: info.height,
      width: info.width,
      sizeInBytes: nv.sizeInBytes,
      frameratePrecise: info.frameRate > 0 ? info.frameRate : nv.frameratePrecise,
      creationTimeMS: nv.creationTimeMS,
      durationMS: nv.durationMS > 0 ? nv.durationMS : track.durationMS,
      bitrate: info.bitrate > 0 ? info.bitrate : nv.bitrate,
    );
    _playerFilledVideoPaths.add(nv.path);
    _videoPathsInfoMap[nv.path] = updated;
    unawaited(_videoLocalMapDB.put(nv.path, updated.toJson()));
    currentVideo.value = updated;
    final possible = currentVideoConfig.currentPossibleLocalVideos.value;
    final index = possible.indexWhere((e) => e.path == nv.path);
    if (index >= 0) {
      possible[index] = updated;
      currentVideoConfig.currentPossibleLocalVideos.refresh();
    }
  }

  /// loop only if video duration is less than [p] of audio.
  bool canLoopVideo(NamidaVideo video, int trackDurationMS, {double p = 0.6}) {
    if (video.durationMS <= 0 || trackDurationMS <= 0) return false;
    return video.durationMS < trackDurationMS * p;
  }

  /// youtube's own `t` param in the track's link, the point of the video where the audio starts.
  int? getVideoStartOffsetMS(Track track) {
    if (track is Video) return null;
    return NamidaLinkUtils.extractYoutubeStartMS(track.youtubeLink);
  }

  /// where [track] starts inside the audio of [videoId], negative when the track has extra audio before it.
  /// null when no confident match was found.
  Future<int?> detectVideoStartOffsetMS({required Track track, required String videoId}) {
    return _VideoOffsetDetector.detect(trackPath: track.path, videoId: videoId);
  }

  void _ensureVideoPlaybackEnabled() {
    if (!settings.enableVideoPlayback.value) settings.enableVideoPlayback.save(true);
  }

  Future<void> setVideoQualityFromLocal({required Track track, required NamidaVideo video}) async {
    cancelCurrentVideoDownload();
    _ensureVideoPlaybackEnabled();
    await playVideoCurrent(video: video, track: track);
  }

  void cancelCurrentVideoDownload() {
    if (currentVideoConfig.currentDownloadingStream.value == null) return;
    _downloadSessionId++;
    _resetVideoDownloadState();
    YoutubeController.inst.stopLatestSingleDownload();
  }

  bool isStreamCurrentlySelectedR(VideoStream stream, File? cacheFile) {
    final current = currentVideo.valueR;
    if (current == null) return false;
    if (cacheFile != null) return current.path == cacheFile.path;
    return current.height == stream.height && current.bitrate == stream.bitrate;
  }

  Future<void> setVideoQualityFromStream({
    required Track track,
    required String? videoId,
    required VideoStream stream,
    required File? cacheFile,
    required VideoStreamsResult? mainStreams,
  }) async {
    final downloadingStream = currentVideoConfig.currentDownloadingStream.value;
    if (downloadingStream != null) {
      cancelCurrentVideoDownload();
      if (YoutubeController.isSameVideoStream(downloadingStream, stream)) return;
    }

    _ensureVideoPlaybackEnabled();

    final id = videoId ?? '';
    if (cacheFile != null) {
      var video = _videoCacheIDMap[id]?.firstWhereEff((e) => e.path == cacheFile.path);
      if (video == null || video.isMissingInfo) {
        video = _buildNVFromStream(id: id, stream: stream, path: cacheFile.path);
        addYTVideoToCacheMap(id, video);
      }
      return playVideoCurrent(video: video, track: track);
    }

    final downloadedVideo = await getVideoFromYoutubeAndUpdate(id, stream: stream, mainStreams: mainStreams);
    if (downloadedVideo != null) await playVideoCurrent(video: downloadedVideo, track: track);
  }

  NamidaVideo _buildNVFromStream({required String id, required VideoStream stream, required String path}) {
    return NamidaVideo(
      path: path,
      ytID: id,
      nameInCache: path.getFilenameWOExt,
      height: stream.height,
      width: stream.width,
      sizeInBytes: stream.sizeInBytes,
      frameratePrecise: stream.fps.toDouble(),
      creationTimeMS: 0,
      durationMS: stream.duration?.inMilliseconds ?? 0,
      bitrate: stream.bitrate,
    );
  }

  Future<void> toggleVideoPlayback() async {
    final isEnabled = !settings.enableVideoPlayback.value;
    settings.enableVideoPlayback.save(isEnabled);
    await onVideoPlaybackToggled(isEnabled);
  }

  Future<void> onVideoPlaybackToggled(bool isEnabled) async {
    // only modify if not playing yt/local video, since [enableVideoPlayback] is
    // limited to local music.
    if (Player.inst.currentItem.value is! Selectable) return;

    if (!isEnabled) {
      // should close/hide
      currentVideo.value = null;
      YoutubeController.inst.dispose();
      await Player.inst.disposeVideo();
    } else {
      await updateCurrentVideo(Player.inst.currentTrack?.track);
    }
  }

  Timer? _downloadTimer;
  int _downloadSessionId = 0;
  NamidaVideo? _videoBeforeDownloading;
  void _downloadTimerCancel() {
    _downloadTimer?.cancel();
    _downloadTimer = null;
  }

  void _resetVideoDownloadState() {
    _downloadTimerCancel();
    currentVideoConfig.currentDownloadedBytes.value = null;
    currentVideoConfig.currentDownloadingStream.value = null;
    if (currentVideo.value?.path == '') currentVideo.value = _videoBeforeDownloading;
    _videoBeforeDownloading = null;
  }

  bool _canExecuteForCurrentTrackOnly(Track? initialTrack) {
    if (initialTrack == null) return false;
    final current = Player.inst.currentTrack;
    if (current == null) return false;
    return initialTrack.path == current.track.path;
  }

  Future<void> fetchYTQualitiesForCurrent(Track track) async {
    if (currentVideoConfig.isLoadingCurrentYTStreams.value) return; // if different track, the value would be reset already
    currentVideoConfig.isLoadingCurrentYTStreams.value = true;
    final streamsResult = await YoutubeInfoController.video.fetchVideoStreams(track.youtubeID, forceRequest: false);
    if (_canExecuteForCurrentTrackOnly(track)) {
      currentVideoConfig.currentYTStreams.value = streamsResult;
      currentVideoConfig.isLoadingCurrentYTStreams.value = false;
    }
  }

  Future<NamidaVideo?> getVideoFromYoutubeAndUpdate(
    String? id, {
    VideoStreamsResult? mainStreams,
    VideoStream? stream,
  }) async {
    final tr = Player.inst.currentTrack?.track;
    if (tr == null) return null;
    final dv = await fetchVideoFromYoutube(id, stream: stream, mainStreams: mainStreams, canContinue: () => settings.enableVideoPlayback.value);
    if (dv == null || !settings.enableVideoPlayback.value) return null;
    if (_canExecuteForCurrentTrackOnly(tr)) {
      currentVideo.value = dv;
      currentVideoConfig.currentYTStreams.refresh();
      currentVideoConfig.currentPossibleLocalVideos.addNoDuplicates(dv);
      currentVideoConfig.currentPossibleLocalVideos.sortByReverseAlt(
        (e) {
          if (e.resolution != 0) return e.resolution;
          if (e.height != 0) return e.height;
          return 0;
        },
        (e) => e.frameratePrecise,
      );
    }
    return dv;
  }

  Future<NamidaVideo?> fetchVideoFromYoutube(
    String? id, {
    VideoStreamsResult? mainStreams,
    VideoStream? stream,
    required bool Function() canContinue,
  }) async {
    _downloadTimerCancel();
    if (id == null || id == '') return null;
    currentVideoConfig.currentDownloadedBytes.value = null;
    currentVideoConfig.currentDownloadingStream.value = stream;

    final initialTrack = Player.inst.currentTrack?.track;
    final sessionId = ++_downloadSessionId;
    bool isSessionCurrent() => sessionId == _downloadSessionId;

    final videoBefore = currentVideo.value;
    if (videoBefore?.path != '') _videoBeforeDownloading = videoBefore;

    void onDownloadEnd() {
      if (!isSessionCurrent()) return;
      if (_canExecuteForCurrentTrackOnly(initialTrack)) {
        _resetVideoDownloadState();
      } else {
        _downloadTimerCancel();
      }
    }

    int downloaded = 0;
    void updateCurrentBytes() {
      if (!isSessionCurrent()) return;
      if (!_canExecuteForCurrentTrackOnly(initialTrack)) return;

      if (downloaded > 0) currentVideoConfig.currentDownloadedBytes.value = downloaded;
      printy('Video Download: ${currentVideoConfig.currentDownloadedBytes.value?.fileSizeFormatted}');
    }

    _downloadTimer = Timer.periodic(const Duration(seconds: 1), (_) => updateCurrentBytes());

    VideoStream? streamToUse = stream;
    if (stream == null || (mainStreams?.hasExpired() ?? true)) {
      // expired null or true
      mainStreams = await YoutubeInfoController.video.fetchVideoStreams(id);
      if (mainStreams != null) {
        final newStreamToUse = mainStreams.videoStreams.firstWhereEff((e) => e.itag == stream?.itag) ?? YoutubeController.getPreferredStreamQuality(mainStreams.videoStreams);
        streamToUse = newStreamToUse;
      }
    }

    if (streamToUse == null || !canContinue() || !isSessionCurrent()) {
      onDownloadEnd();
      return null;
    }

    final downloadedVideo = await YoutubeController.inst.downloadYoutubeVideo(
      canStartDownloading: () => settings.enableVideoPlayback.value && isSessionCurrent(),
      id: id,
      stream: streamToUse,
      creationDate: mainStreams?.info?.uploadDate.date ?? mainStreams?.info?.publishDate.date,
      onAvailableQualities: (availableStreams) {},
      onChoosingQuality: (choosenStream) {
        if (isSessionCurrent() && _canExecuteForCurrentTrackOnly(initialTrack)) {
          currentVideoConfig.currentDownloadingStream.value = choosenStream;
          currentVideo.value = NamidaVideo(
            path: '',
            ytID: id,
            height: choosenStream.height,
            width: choosenStream.width,
            sizeInBytes: choosenStream.sizeInBytes,
            frameratePrecise: choosenStream.fps.toDouble(),
            creationTimeMS: 0,
            durationMS: choosenStream.duration?.inMilliseconds ?? 0,
            bitrate: choosenStream.bitrate,
          );
        }
      },
      onInitialFileSize: (initialFileSize) {
        downloaded = initialFileSize;
        updateCurrentBytes();
      },
      downloadingStream: (downloadedBytesLength) {
        downloaded += downloadedBytesLength;
      },
    );

    updateCurrentBytes();

    if (downloadedVideo != null) {
      final ytId = downloadedVideo.ytID;
      if (ytId != null && ytId.isNotEmpty) {
        _videoCacheIDMap.addNoDuplicatesForce(ytId, downloadedVideo);
        _saveCachedVideos(ytId);
      }
    }
    onDownloadEnd();
    return isSessionCurrent() ? downloadedVideo : null;
  }

  Set<String> _getPossibleVideosPathsFromAudioFile(String path) {
    final trExt = Track.explicit(path).toTrackExt();

    final valInSett = settings.localVideoMatchingType.value;
    final shouldCheckSameDir = settings.localVideoMatchingCheckSameDir.value;

    final onlyInDirectory = shouldCheckSameDir ? path.getDirectoryPath : null;
    final filenameWOExt = path.getFilenameWOExt;
    final firstArtist = trExt.artistsList.firstOrNull;
    final firstGenre = trExt.genresList.firstOrNull;

    final videoSearchMatcher = _videoFilesSearchMatcher ??= FilePathMatcher.init(_allVideoPaths);

    return videoSearchMatcher.matchTrackVideos(
      filenameWOExt: filenameWOExt,
      title: trExt.title,
      artist: firstArtist,
      genre: firstGenre,
      ytID: trExt.youtubeID,
      matchingType: valInSett,
      onlyInDirectory: onlyInDirectory,
    );
  }

  Future<List<NamidaVideo>> _getPossibleVideosFromTrack(Track track) async {
    final link = track.youtubeLink;
    final id = link.getYoutubeID;

    final possibleCached = await getNVFromIDSorted(id);
    final local = _getPossibleVideosPathsFromAudioFile(track.path);
    Future<NamidaVideo?> resolveLocal(String l) async {
      final infoInMap = _videoPathsInfoMap[l];
      if (infoInMap == null || !infoInMap.hasSaneFramerate) {
        try {
          final v = await NamidaFFMPEG.inst.ffmpegExtractMetadata(l);
          if (v != null) {
            final thumbnailKey = Video.explicit(l).cacheKeyForImage(AppDirs.THUMBNAILS);
            ThumbnailManager.inst.extractVideoThumbnailAndSave(
              videoPath: l,
              isLocal: true,
              idOrFileNameWithExt: thumbnailKey,
              forceExtract: true,
            );
            final newVidInfo = addLocalVideoFileInfoToCacheMap(l, v, await File(l).stat());
            _videoPathsInfoMap[l] = newVidInfo;
          }
        } catch (e) {
          printy(e, isError: true);
          return null;
        }
      }
      return _videoPathsInfoMap[l];
    }

    final possibleLocal = local.isEmpty ? const <NamidaVideo?>[] : await Future.wait(local.map(resolveLocal));
    final serverVideos = track.isNetwork ? _getServerVideos(track) : null;
    return [...possibleCached, ...possibleLocal.nonNulls, ...?serverVideos];
  }

  Iterable<NamidaVideo>? _getServerVideos(Track track) {
    final serverVideos = track.toTrackExt().serverVideos;
    return serverVideos?.map((v) {
      final playerFilledInfo = _videoPathsInfoMap[v.path];
      return playerFilledInfo != null && playerFilledInfo.sizeInBytes == v.sizeInBytes ? playerFilledInfo : v;
    });
  }

  final _cacheVideosLoadedCompleter = Completer<void>();
  final _allVideosLoadedCompleter = Completer<void>();

  Future<void> initialize() async {
    await [
      fetchAndCheckCacheVideos().whenComplete(_cacheVideosLoadedCompleter.completeIfWasnt),
      _fetchAndCheckLocalVideos(), // this will get paths only and disables extracting whole local videos on startup
    ].executeAllAndSilentReportErrors();

    // -- the player applies the video of the startup item itself
    if (!_allVideosLoadedCompleter.isCompleted) return _allVideosLoadedCompleter.complete();

    if (Player.inst.videoPlayerInfo.value?.isInitialized != true) await updateCurrentVideo(Player.inst.currentTrack?.track);
  }

  Future<void> rescanLocalVideosPaths({bool strictNoMedia = true}) async {
    localVideoExtractCurrent.value = 0;
    final videos = await _fetchVideoPathsFromStorage(strictNoMedia: strictNoMedia);
    _allVideoPaths = videos;
    _videoFilesSearchMatcher = null;
    localVideoExtractCurrent.value = null;
  }

  Future<void> _fetchAndCheckLocalVideos() async {
    await rescanLocalVideosPaths();

    final localVideos = await _VideoControllerIsolateFunctions._readLocalVideosDb.thready((oldJsonFilePath: AppPaths.VIDEOS_LOCAL_OLD, dbFileInfo: _videoLocalMapDB.fileInfo));

    _videoPathsInfoMap = localVideos;
    printy('videos local: ${localVideos.length}');
  }

  /// merges the cache videos db of an extracted backup, its videos files are expected in [AppDirs.VIDEOS_CACHE] already.
  /// both video dbs are reloaded after.
  Future<void> importBackupCacheDb(File? cacheVideosDb) async {
    if (cacheVideosDb != null) {
      final params = (incoming: cacheVideosDb, dbInfo: _videoCacheIDMapDB.fileInfo, cacheDirPath: AppDirs.VIDEOS_CACHE);
      await _VideoControllerIsolateFunctions._mergeBackupCacheDb.thready(params);
    }
    await initialize();
  }

  Future<void> _saveCachedVideos(String id) {
    final videos = _videoCacheIDMap[id];
    if (videos == null || videos.isEmpty) {
      return _videoCacheIDMapDB.delete(id);
    }
    final map = <String, Map<String, dynamic>>{};
    int index = 0;
    for (final item in videos) {
      map['$index'] = item.toJson();
      index++;
    }
    return _videoCacheIDMapDB.put(id, map);
  }

  /// - Checks videos in cache & makes sure everything exists and valid, new videos get their info in [getNVFromIDSorted].
  /// - Detects: `deleted`, `needs-to-be-updated` & `new` files
  @visibleForTesting
  Future<void> fetchAndCheckCacheVideos() async {
    final params = _VideoControllerIsolateRequest(
      oldJsonFilePath: AppPaths.VIDEOS_CACHE_OLD,
      dbFileInfo: _videoCacheIDMapDB.fileInfo,
      cacheDirPath: AppDirs.VIDEOS_CACHE,
    );
    final res = await _VideoControllerIsolateFunctions._fetchAndCheckCachedVideosMainIsolate.thready(params);

    final validMap = res.validMap;
    final shouldBeReExtracted = res.newIdsMap;
    final removedIdsCount = res.removedCount;

    _videoCacheIDMap = validMap;

    printy('videos details => cached: ${_videoCacheIDMap.length} | new/updated: ${shouldBeReExtracted.length} | removed: $removedIdsCount');

    // videosCountExtractingProgress.value = 0;
    // videosCountExtractingTotal.value = shouldBeReExtracted.values.fold(0, (previousValue, element) => previousValue + element.length);

    for (final newEntry in shouldBeReExtracted.entries) {
      final newId = newEntry.key;
      for (final statAndPath in newEntry.value) {
        // videosCountExtractingProgress.value++;
        final nv = _getNVFromFFMPEGMap(
          stats: statAndPath.$1,
          ytID: newId,
          path: statAndPath.$2,
        );
        _videoCacheIDMap.addForce(newId, nv);
      }
    }

    // videosCountExtractingProgress.value = 0;
    // videosCountExtractingTotal.value = 0;
  }

  /// - Loops the currently existing files
  /// - Detects: `new files`.
  /// - DOES NOT handle: `deleted` & `needs-to-be-updated` files.
  /// - Returns a map with **new videos only**.
  /// - **New**: excludes files ending with `.part`
  // Future<Map<String, List<NamidaVideo>>> _checkForNewVideosInCache(Map<String, List<int>> idsMap) async {
  //   final newIds = await _VideoControllerIsolateFunctions._checkForNewVideosInCacheIsolate.thready({
  //     'dirPath': AppDirs.VIDEOS_CACHE,
  //     'idsMap': idsMap,
  //   });

  //   final newIdsMap = <String, List<NamidaVideo>>{};

  //   for (final newId in newIds.entries) {
  //     for (final statAndPath in newId.value) {
  //       final nv = await _extractNVFromCacheVideo(
  //         stats: statAndPath.$1,
  //         id: newId.key,
  //         path: statAndPath.$2,
  //       );
  //       newIdsMap.addForce(newId.key, nv);
  //     }
  //   }

  //   return newIdsMap;
  // }

  Future<NamidaVideo> _extractNVFromCacheVideo({
    required FileStat stats,
    required String id,
    required String path,
  }) async {
    final info = await NamidaFFMPEG.inst.ffmpegExtractMetadata(path);
    return _getNVFromFFMPEGMap(
      mediaInfo: info,
      stats: stats,
      ytID: id,
      path: path,
    );
  }

  double? _parseFramerate(String? field) {
    final parts = field?.split('/');
    if (parts == null || parts.length != 2) return null;
    final frp1 = int.tryParse(parts.first);
    final frp2 = int.tryParse(parts.last) ?? 1000;
    if (frp1 == null || frp2 <= 0) return null;
    final framerate = frp1 / frp2;
    return framerate > 0 && framerate <= NamidaVideoUtils.maxSaneFramerate ? framerate : null;
  }

  NamidaVideo _getNVFromFFMPEGMap({required String path, MediaInfo? mediaInfo, required FileStat stats, String? ytID}) {
    final videoStream = mediaInfo?.getVideoStream();

    final frameratePrecise = _parseFramerate(videoStream?.avgFrameRate) ?? _parseFramerate(videoStream?.rFrameRate);

    return NamidaVideo(
      path: path,
      ytID: ytID,
      nameInCache: ytID != null ? path.getFilename : null,
      height: videoStream?.height ?? 0,
      width: videoStream?.width ?? 0,
      sizeInBytes: stats.size,
      creationTimeMS: stats.creationDate.millisecondsSinceEpoch,
      frameratePrecise: frameratePrecise ?? 0.0,
      durationMS: videoStream?.duration?.inMilliseconds ?? mediaInfo?.format?.duration?.inMilliseconds ?? 0,
      bitrate: int.tryParse(videoStream?.bitRate ?? mediaInfo?.format?.bitRate ?? '') ?? 0,
    );
  }

  Future<Set<String>> _fetchVideoPathsFromStorage({bool strictNoMedia = true}) async {
    final dirsFilterer = DirsFileFilter(
      extensions: NamidaFileExtensionsWrapper.video,
      blacklistExtensions: settings.extensionsBlacklist.value,
      strictNoMedia: strictNoMedia,
    );
    final result = await dirsFilterer.filter();

    final allVideoPaths = result.allPaths;
    // final excludedByNoMedia = result.excludedByNoMedia;
    return allVideoPaths;
  }
}

extension _GlobalPaintBounds on BuildContext {
  // ignore: unused_element
  Rect? get globalPaintBounds {
    final renderObject = findRenderObject();
    final translation = renderObject?.getTransformTo(null).getTranslation();
    if (translation != null && renderObject?.paintBounds != null) {
      final offset = Offset(translation.x, translation.y);
      return renderObject!.paintBounds.shift(offset);
    } else {
      return null;
    }
  }
}

class _VideoControllerIsolateFunctions {
  const _VideoControllerIsolateFunctions();

  /// the backup's video info wins for the same file, paths are moved onto [cacheDirPath] of this device.
  static void _mergeBackupCacheDb(({File incoming, DbWrapperFileInfo dbInfo, String cacheDirPath}) params) {
    const dbConfig = DBConfig(createIfNotExist: true, autoDisposeTimerDuration: null);
    final cacheDirPath = params.cacheDirPath;
    final incomingDb = DBWrapper.openFromFileSync(params.incoming, config: dbConfig);
    final localDb = DBWrapper.openFromInfoSync(fileInfo: params.dbInfo, config: dbConfig);
    final toWrite = <MapEntry<String, Map<String, dynamic>?>>[];
    incomingDb.loadEverythingKeyed(
      (id, value) {
        final localVideos = localDb.get(id);
        final merged = <String, dynamic>{...?localVideos};
        final indexKeyByPath = <String, String>{};
        for (final e in merged.entries) {
          final localJson = e.value;
          final localPath = localJson is Map ? localJson['path'] : null;
          if (localPath is String) indexKeyByPath[localPath] = e.key;
        }
        bool didChange = false;
        for (final videoJson in value.values) {
          if (videoJson is! Map<String, dynamic>) continue;
          final path = videoJson['path'];
          if (path is! String) continue;
          final pathInCache = FileParts.joinPath(cacheDirPath, path.getFilename);
          if (!File(pathInCache).existsSync()) continue;
          videoJson['path'] = pathInCache;
          final indexKey = indexKeyByPath[pathInCache] ??= '${merged.length}';
          merged[indexKey] = videoJson;
          didChange = true;
        }
        if (didChange) toWrite.add(MapEntry(id, merged));
      },
    );
    localDb.putAll(DBWriteList(toWrite));
    incomingDb.close();
    localDb.close();
  }

  static Future<Map<String, NamidaVideo>> _readLocalVideosDb(({String oldJsonFilePath, DbWrapperFileInfo dbFileInfo}) params) async {
    final oldJsonFilePath = params.oldJsonFilePath;
    final dbFileInfo = params.dbFileInfo;
    final oldJsonFile = File(oldJsonFilePath);
    final db = await DBWrapper.openFromInfoSyncTry(
      fileInfo: dbFileInfo,
      config: const DBConfig(
        createIfNotExist: true,
        autoDisposeTimerDuration: null,
        resetIfCorrupted: true,
      ),
    );

    // -- migrating old json file
    if (oldJsonFile.existsSync()) {
      try {
        final localVideosInfoFile = oldJsonFile.readAsJsonSync() as List?;
        if (localVideosInfoFile != null) {
          for (final map in localVideosInfoFile) {
            final path = map['path'] as String?;
            if (path != null) db?.put(path, map);
          }
        }
        oldJsonFile.deleteSync();
      } catch (_) {}
    }

    final localVids = <String, NamidaVideo>{};
    db?.loadEverything(
      (e) {
        final nv = NamidaVideo.fromJson(e);
        localVids[nv.path] = nv;
      },
    );
    db?.close();
    return localVids;
  }

  static Future<_VideoControllerIsolateResult> _fetchAndCheckCachedVideosMainIsolate(_VideoControllerIsolateRequest params) async {
    final oldJsonFile = File(params.oldJsonFilePath);
    final dbFileInfo = params.dbFileInfo;
    final db = await DBWrapper.openFromInfoSyncTry(
      fileInfo: dbFileInfo,
      config: const DBConfig(
        createIfNotExist: true,
        autoDisposeTimerDuration: null,
        resetIfCorrupted: true,
      ),
    );

    // -- migrating old json file
    if (oldJsonFile.existsSync()) {
      try {
        final cacheVideosInfoFile = oldJsonFile.readAsJsonSync() as List?;
        if (cacheVideosInfoFile != null) {
          final videosInMap = <String, Map<String, Map<String, dynamic>>>{};
          for (final map in cacheVideosInfoFile) {
            final youtubeId = map['ytID'] as String?;
            if (youtubeId != null) {
              videosInMap[youtubeId] ??= {};
              final indexString = '${videosInMap[youtubeId]!.length}';
              videosInMap[youtubeId]![indexString] = map;
            }
          }
          for (final e in videosInMap.entries) {
            db?.put(e.key, e.value);
          }
        }
        oldJsonFile.deleteSync();
      } catch (_) {}
    }

    final validMap = <String, List<NamidaVideo>>{};
    final newIdsMap = <String, List<(FileStat, String)>>{};
    final shouldBeRemovedIds = <String>{};

    db?.loadEverythingKeyed(
      (id, value) {
        for (final videoJson in value.values) {
          final v = NamidaVideo.fromJson(videoJson);
          final file = File(v.path);
          // --- File Exists, will be added either instantly, or by fetching new metadata.
          if (file.existsSync()) {
            final stats = file.statSync();
            // -- Video Exists, and already updated.
            if (v.sizeInBytes == stats.size && v.hasSaneFramerate) {
              validMap.addForce(id, v);
            }
            // -- Video exists but needs to be updated.
            else {
              newIdsMap.addForce(id, (stats, v.path));
            }
          } else {
            // -- File doesnt exist, ie. has been removed
            shouldBeRemovedIds.add(id);
          }
        }
      },
    );

    final shouldBeRemovedIdsList = shouldBeRemovedIds.toList();
    if (shouldBeRemovedIdsList.isNotEmpty) db?.deleteBulk(shouldBeRemovedIdsList);

    db?.close();

    final newFiles = _checkForNewVideosInCacheIsolate(params.cacheDirPath, validMap);
    newIdsMap.addAll(newFiles);

    return _VideoControllerIsolateResult(
      validMap: validMap,
      newIdsMap: newIdsMap,
      removedCount: shouldBeRemovedIdsList.length,
    );
  }

  static Map<String, List<(FileStat, String)>> _checkForNewVideosInCacheIsolate(String dirPath, Map<String, List<NamidaVideo>> idsMap) {
    final dir = Directory(dirPath);
    final newIdsMap = <String, List<(FileStat, String)>>{};

    final dirFiles = dir.listSyncSafe();
    for (final df in dirFiles) {
      if (df is File) {
        final filename = df.path.getFilename;
        if (filename.endsWith('.part')) continue; // first thing first
        if (filename.endsWith('.mime')) continue; // second thing second
        if (filename.endsWith('.metadata')) continue; // second thing second

        try {
          final id = filename.substring(0, 11);
          final videosInMap = idsMap[id];
          final stats = df.statSync();
          final sizeInBytes = stats.size;
          if (videosInMap != null) {
            // if file exists in map and is valid
            if (videosInMap.firstWhereEff((element) => element.sizeInBytes == sizeInBytes) != null) {
              continue; // skipping since the map will contain only new entries
            }
          }
          // -- hmmm looks like a new video, needs extraction
          newIdsMap.addForce(id, (stats, df.path));
        } catch (e) {
          continue;
        }
      }
    }
    return newIdsMap;
  }
}

class CurrentVideoConfig {
  final currentVideo = Rxn<NamidaVideo>();
  final currentPossibleLocalVideos = <NamidaVideo>[].obs;
  final currentYTStreams = Rxn<VideoStreamsResult>();
  final isLoadingCurrentYTStreams = false.obs;
  final currentDownloadedBytes = Rxn<int>();

  final currentDownloadingStream = Rxn<VideoStream>();

  /// Indicates that [updateCurrentVideo] didn't find any matching video.
  final isNoVideosAvailable = false.obs;
  final videoBlockedByType = Rxn<VideoFetchBlockedBy>();

  void updateFrom(CurrentVideoConfig other) {
    currentVideo.value = other.currentVideo.value;
    currentPossibleLocalVideos.value = other.currentPossibleLocalVideos.value;
    currentYTStreams.value = other.currentYTStreams.value;
    isLoadingCurrentYTStreams.value = other.isLoadingCurrentYTStreams.value;
    currentDownloadedBytes.value = other.currentDownloadedBytes.value;
    currentDownloadingStream.value = other.currentDownloadingStream.value;
    isNoVideosAvailable.value = other.isNoVideosAvailable.value;
    videoBlockedByType.value = other.videoBlockedByType.value;
  }

  void resetAll() {
    currentVideo.value = null;
    currentPossibleLocalVideos.clear();
    currentYTStreams.value = null;
    isLoadingCurrentYTStreams.value = false;
    currentDownloadedBytes.value = null;
    currentDownloadingStream.value = null;
    isNoVideosAvailable.value = false;
    videoBlockedByType.value = null;
  }
}

enum VideoFetchBlockedBy {
  cachePriority,
  noNetwork,
  dataSaver,
  playbackSource,
}

class _VideoControllerIsolateRequest {
  final String oldJsonFilePath;
  final DbWrapperFileInfo dbFileInfo;
  final String cacheDirPath;

  const _VideoControllerIsolateRequest({
    required this.oldJsonFilePath,
    required this.dbFileInfo,
    required this.cacheDirPath,
  });
}

class _VideoControllerIsolateResult {
  final Map<String, List<NamidaVideo>> validMap;
  final Map<String, List<(FileStat, String)>> newIdsMap;
  final int removedCount;

  const _VideoControllerIsolateResult({
    required this.validMap,
    required this.newIdsMap,
    required this.removedCount,
  });
}
