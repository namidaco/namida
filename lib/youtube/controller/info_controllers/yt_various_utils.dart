part of '../youtube_info_controller.dart';

class _YoutubeInfoUtils {
  _YoutubeInfoUtils._();

  final tempVideoInfosFromStreams = _StreamInfoMapsHolder();

  /// Used for easily displaying title & channel inside history directly without needing to fetch or rely on cache.
  /// This comes mainly after a youtube history import
  var tempBackupVideoInfo = <String, YoutubeVideoHistory>{}; // {id: YoutubeVideoHistory()}

  final _tempInfoTitle = <String, String?>{};
  final _tempInfoDescription = <String, String?>{};
  final _tempInfoChannelTitle = <String, String?>{};
  final _tempInfoChannelID = <String, String?>{};
  final _tempInfoVideoReleaseDate = <String, DateTime?>{};
  final _tempInfoVideoDurationSeconds = <String, int?>{};
  final _tempInfoViewsCount = <String, int?>{};

  Future<void> fillBackupInfoMap() async {
    tempBackupVideoInfo = await _parseBackupHistoryInfoIsolate.thready(AppDirs.YT_STATS);
  }

  static Map<String, YoutubeVideoHistory> _parseBackupHistoryInfoIsolate(String dirPath) {
    final map = <String, YoutubeVideoHistory>{};
    final files = Directory(dirPath).listFilesWithoutAtomicTempsSync();
    for (final f in files) {
      try {
        final response = f.readAsJsonSync(ensureExists: false);
        if (response is List) {
          for (var r in response) {
            final yvh = YoutubeVideoHistory.fromJson(r);
            map[yvh.id] = yvh;
          }
        }
      } catch (_) {}
    }
    map.remove('');
    return map;
  }

  /// Not kept in memory, hold it only while needed.
  Future<YTSavedVideosInfo> readSavedVideosInfo(List<String> videoIds) {
    final params = (databasesDir: AppDirs.YOUTIPIE_CACHE, accountId: YoutiPie.activeAccountDetails.value?.id, videoIds: videoIds);
    return _readSavedVideosInfoIsolate.thready(params);
  }

  static YTSavedVideosInfo _readSavedVideosInfoIsolate(({String databasesDir, String? accountId, List<String> videoIds}) params) {
    final accountId = params.accountId;
    List<String> remainingIds = params.videoIds;
    final channelNames = <String, String>{};
    final durationsSeconds = <String, int>{};

    void fillFromDb(YoutiPieSection section, List<String> jsonPaths, String? accountId) {
      try {
        CacheDetailsBase(section, null, () => accountId).readAllExtractedSync(
          remainingIds,
          jsonPaths,
          (videoId, values) {
            final channelName = values[0];
            final durationSeconds = values[1];
            if (channelName is String && channelName.isNotEmpty) channelNames[videoId] ??= channelName;
            if (durationSeconds is int && durationSeconds > 0) durationsSeconds[videoId] ??= durationSeconds;
          },
        );
      } catch (_) {
        // -- not every section has a db
      }
      remainingIds = remainingIds.where((id) => channelNames[id] == null || durationsSeconds[id] == null).toFixedList();
    }

    void fillFromSection(YoutiPieSection section, {required String channelNamePath, required String durationPath}) {
      final jsonPaths = [channelNamePath, durationPath];
      if (accountId != null && accountId.isNotEmpty) fillFromDb(section, jsonPaths, accountId);
      fillFromDb(section, jsonPaths, null);
    }

    YoutiPie.cacheManagerSync.init(params.databasesDir);
    fillFromSection(YoutiPieSection.streamInfoItem, channelNamePath: r'$.channel.title', durationPath: r'$.durSeconds');
    fillFromSection(YoutiPieSection.videoStreams, channelNamePath: r'$.info.channelName', durationPath: r'$.info.durSeconds');
    fillFromSection(YoutiPieSection.missingInfo, channelNamePath: r'$.channelName', durationPath: r'$.durSeconds');
    YoutiPie.cacheManagerSync.closeAll();

    return YTSavedVideosInfo(channelNames, durationsSeconds);
  }

  Future<VideoStreamInfo> buildOrUseVideoStreamInfo(String videoId, VideoStreamsResult? streams) async {
    VideoStreamInfo? streamInfo = streams?.info;
    final streamInfoCache = await YoutubeInfoController.utils.buildVideoStreamInfoFromCache(videoId);
    if (streamInfo == null) {
      streamInfo = streamInfoCache;
    } else {
      streamInfo = VideoStreamInfo.merge(
        videoId,
        streamInfoCache,
        streamInfo,
      );
    }
    return streamInfo;
  }

  Future<VideoStreamInfo> buildVideoStreamInfoFromCache(String videoId) async {
    final info = await (
      getVideoName(videoId),
      getVideoDurationSeconds(videoId),
      getVideoChannelName(videoId),
      getVideoChannelID(videoId),
      getVideoDescription(videoId),
    ).wait;
    return VideoStreamInfo(
      id: videoId,
      title: info.$1 ?? '',
      durSeconds: info.$2,
      keywords: [],
      channelName: info.$3,
      channelId: info.$4,
      description: info.$5,
      thumbnails: [],
      viewsCount: tempVideoInfosFromStreams[videoId]?.viewsCount,
      isPrivate: null,
      isUnlisted: null,
      isLiveNow: null,
      isLiveContent: null,
      category: null,
      publishDate: tempVideoInfosFromStreams[videoId]?.publishedAt ?? const PublishTime.unknown(),
      uploadDate: tempVideoInfosFromStreams[videoId]?.publishedAt ?? const PublishTime.unknown(),
    );
  }

  // ==== sync methods ====

  /// bumped once a lazily resolved name/channel becomes available in memory.
  final lazyInfoRefresh = 0.obs;
  final _lazyResolvings = <String, Future<void>>{};
  final _lazyResolvedMissingIds = <String>{};

  /// memory only, resolves from storage in the background and bumps [lazyInfoRefresh] when found.
  String? getVideoNameSyncLazy(String videoId) {
    final name = getVideoNameSync(videoId, checkFromStorage: false);
    if (name == null) _resolveInfoLazy(videoId);
    return name;
  }

  String? getVideoChannelNameSyncLazy(String videoId) {
    final name = getVideoChannelNameSync(videoId, checkFromStorage: false);
    if (name == null) _resolveInfoLazy(videoId);
    return name;
  }

  void _resolveInfoLazy(String videoId) {
    if (_lazyResolvedMissingIds.contains(videoId) || _lazyResolvings.containsKey(videoId)) return;
    _lazyResolvings[videoId] = (getVideoName(videoId), getVideoChannelName(videoId)).wait
        .then(
          (res) {
            if (res.$1 != null || res.$2 != null) {
              lazyInfoRefresh.value++;
            } else {
              _lazyResolvedMissingIds.add(videoId);
            }
          },
          onError: (_) {
            _lazyResolvedMissingIds.add(videoId);
          },
        )
        .whenComplete(() {
          _lazyResolvings.remove(videoId);
        });
  }

  /// a name asked for before it was known would stay missing otherwise.
  void onVideoInfoFetched(String videoId, VideoStreamInfo info) async {
    await _lazyResolvings[videoId];
    final wasMissing = _lazyResolvedMissingIds.remove(videoId);
    if (!wasMissing) return;
    _tempInfoTitle[videoId] ??= info.title.nullifyTitle();
    _tempInfoChannelTitle[videoId] ??= info.channelName?.nullifyEmpty();
    lazyInfoRefresh.value++;
  }

  StreamInfoItem? getStreamInfoSync(String videoId) {
    if (tempVideoInfosFromStreams.containsKey(videoId)) return tempVideoInfosFromStreams[videoId];
    return tempVideoInfosFromStreams[videoId] = YoutiPie.cacheBuilder.forStreamInfoItem(videoId: videoId).readSync();
  }

  VideoStreamsResult? _getVideoStreamResultSync(String videoId) {
    return YoutubeInfoController.video.fetchVideoStreamsCacheSync(videoId);
  }

  YoutiPieVideoPageResult? _getVideoPageResultSync(String videoId) {
    return YoutubeInfoController.video.fetchVideoPageCacheSync(videoId);
  }

  MissingVideoInfo? _getMissingInfoSync(String videoId) {
    return YoutubeInfoController.missingInfo.fetchMissingInfoCacheSync(videoId);
  }

  String? getVideoNameSync(String videoId, {void Function()? onMissingInfo, bool checkFromStorage = true /* am sorry every follow me */}) {
    String? title =
        _tempInfoTitle[videoId]?.nullifyTitle() ??
        tempVideoInfosFromStreams[videoId]?.title.nullifyTitle(onMissingInfo) ??
        tempBackupVideoInfo[videoId]?.title.nullifyTitle(onMissingInfo);
    if (title != null || checkFromStorage == false) return title;

    title = _tempInfoTitle[videoId] ??=
        getStreamInfoSync(videoId)?.title.nullifyTitle(onMissingInfo) ??
        _getVideoStreamResultSync(videoId)?.info?.title.nullifyTitle(onMissingInfo) ?? //
        _getVideoPageResultSync(videoId)?.videoInfo?.title.nullifyTitle(onMissingInfo);

    if (title == null) {
      title = _getMissingInfoSync(videoId)?.title?.nullifyTitle();
      if (title != null) onMissingInfo?.call();
    }

    return title;
  }

  String? getVideoChannelNameSync(String videoId, {bool checkFromStorage = true}) {
    String? name = _tempInfoChannelTitle[videoId] ?? tempVideoInfosFromStreams[videoId]?.channelName?.nullifyEmpty() ?? tempBackupVideoInfo[videoId]?.channel.nullifyEmpty();
    if (name != null || checkFromStorage == false) return name;
    return _tempInfoChannelTitle[videoId] ??=
        getStreamInfoSync(videoId)?.channelName?.nullifyEmpty() ??
        _getVideoStreamResultSync(videoId)?.info?.channelName?.nullifyEmpty() ?? //
        _getVideoPageResultSync(videoId)?.channelInfo?.title?.nullifyEmpty() ?? //
        _getMissingInfoSync(videoId)?.channelName?.nullifyEmpty();
  }

  String? getVideoChannelIDSync(String videoId, {bool checkFromStorage = true}) {
    String? chId =
        _tempInfoChannelID[videoId] ?? tempVideoInfosFromStreams[videoId]?.channelId?.nullifyEmpty() ?? tempBackupVideoInfo[videoId]?.channelUrl.nullifyEmpty()?.splitLast('/');
    if (chId != null || checkFromStorage == false) return chId;
    return _tempInfoChannelID[videoId] ??=
        getStreamInfoSync(videoId)?.channelId?.nullifyEmpty() ??
        _getVideoStreamResultSync(videoId)?.info?.channelId?.nullifyEmpty() ?? //
        _getVideoPageResultSync(videoId)?.channelInfo?.id.nullifyEmpty() ?? //
        _getMissingInfoSync(videoId)?.channelId?.nullifyEmpty();
  }

  List<YoutiPieThumbnail>? getVideoChannelThumbnailsSync(String videoId, {bool checkFromStorage = true}) {
    var thumbnails = tempVideoInfosFromStreams[videoId]?.channel?.thumbnails;
    if ((thumbnails != null && thumbnails.isNotEmpty) || checkFromStorage == false) return thumbnails;
    return getStreamInfoSync(videoId)?.channel?.thumbnails ?? _getVideoPageResultSync(videoId)?.channelInfo?.thumbnails;
  }

  /// Doesn't check from storage. u must call [getVideoReleaseDate] first to ensure that this returns data.
  DateTime? getVideoReleaseDateSyncTemp(String videoId) {
    // -- we check for streams result first cuz others are approximation.
    return _tempInfoVideoReleaseDate[videoId] ??= tempVideoInfosFromStreams[videoId]?.publishedAt.accurateDate;
  }

  /// Doesn't check from storage. u must call [getVideoDurationSeconds] first to ensure that this returns data.
  int? getVideoDurationSecondsSyncTemp(String videoId) {
    return _tempInfoVideoDurationSeconds[videoId] ??= tempVideoInfosFromStreams[videoId]?.durSeconds;
  }

  // ==== async methods ====

  Future<StreamInfoItem?> getStreamInfo(String videoId) async {
    if (tempVideoInfosFromStreams.containsKey(videoId)) return tempVideoInfosFromStreams[videoId];
    return tempVideoInfosFromStreams[videoId] = await YoutiPie.cacheBuilder.forStreamInfoItem(videoId: videoId).read();
  }

  Future<VideoStreamsResult?> _getVideoStreamResult(String videoId) {
    return YoutubeInfoController.video.fetchVideoStreamsCache(videoId);
  }

  Future<YoutiPieVideoPageResult?> _getVideoPageResult(String videoId) {
    return YoutubeInfoController.video.fetchVideoPageCache(videoId);
  }

  Future<MissingVideoInfo?> _getMissingInfo(String videoId) {
    return YoutubeInfoController.missingInfo.fetchMissingInfoCache(videoId);
  }

  Future<String?> getVideoName(String videoId, {void Function()? onMissingInfo, bool checkFromStorage = true /* am sorry every follow me */}) async {
    final valInMap = _tempInfoTitle[videoId];
    if (valInMap != null && valInMap.isNotEmpty) return valInMap;
    String? title = tempVideoInfosFromStreams[videoId]?.title.nullifyTitle(onMissingInfo) ?? tempBackupVideoInfo[videoId]?.title.nullifyTitle(onMissingInfo);
    if (title != null || checkFromStorage == false) return title;

    title = _tempInfoTitle[videoId] ??=
        (await getStreamInfo(videoId))?.title.nullifyTitle(onMissingInfo) ??
        (await _getVideoStreamResult(videoId))?.info?.title.nullifyTitle(onMissingInfo) ?? //
        (await _getVideoPageResult(videoId))?.videoInfo?.title.nullifyTitle(onMissingInfo);

    if (title == null) {
      title = (await _getMissingInfo(videoId))?.title?.nullifyTitle();
      _tempInfoTitle[videoId] = title;
      if (title != null) onMissingInfo?.call();
    }

    return title;
  }

  Future<String?> getVideoDescription(String videoId) async {
    return _tempInfoDescription[videoId] ??=
        (await _getVideoPageResult(videoId))?.videoInfo?.description?.rawText?.nullifyEmpty() ??
        (await _getVideoStreamResult(videoId))?.info?.description?.nullifyEmpty() ??
        tempVideoInfosFromStreams[videoId]?.availableDescription?.nullifyEmpty() ??
        (await getStreamInfo(videoId))?.availableDescription?.nullifyEmpty() ?? //
        (await _getMissingInfo(videoId))?.description?.nullifyEmpty();
  }

  Future<String?> getVideoChannelName(String videoId, {bool checkFromStorage = true}) async {
    String? name = tempVideoInfosFromStreams[videoId]?.channelName?.nullifyEmpty() ?? tempBackupVideoInfo[videoId]?.channel.nullifyEmpty();
    if (name != null || checkFromStorage == false) return name;
    return _tempInfoChannelTitle[videoId] ??=
        (await getStreamInfo(videoId))?.channelName?.nullifyEmpty() ??
        (await _getVideoStreamResult(videoId))?.info?.channelName?.nullifyEmpty() ?? //
        (await _getVideoPageResult(videoId))?.channelInfo?.title?.nullifyEmpty() ?? //
        (await _getMissingInfo(videoId))?.channelName?.nullifyEmpty();
  }

  static const _kTopicChannelSuffix = ' - Topic';

  bool isTopicChannel(String channelName) => channelName.endsWith(_kTopicChannelSuffix);

  String? getTopicChannelArtist(String channelName) {
    if (!channelName.endsWith(_kTopicChannelSuffix)) return null;
    return channelName.substring(0, channelName.length - _kTopicChannelSuffix.length);
  }

  /// a square cover saved to [tempFilePath]: the yt music one for `- Topic` channels, or cropped from a thumbnail holding
  /// a square cover between solid bars. the cached video thumbnail otherwise.
  Future<({File file, bool isTemp})?> getVideoThumbnailOrSquareCover(String videoId, {required String tempFilePath, required bool allowVideoFrame}) async {
    try {
      final channelName = await getVideoChannelName(videoId);
      if (channelName != null && isTopicChannel(channelName)) {
        final thumbFile = await YoutubeInfoController.video.fetchMusicVideoThumbnailToFile(videoId, tempFilePath);
        if (thumbFile != null) return (file: thumbFile, isTemp: true);
      }
    } catch (_) {}
    final thumbnailFile = await ThumbnailManager.inst.getYoutubeThumbnailAndCache(
      id: videoId,
      isImportantInCache: true,
      allowVideoFrame: allowVideoFrame,
      type: ThumbnailType.video,
    );
    if (thumbnailFile == null) return null;
    try {
      final squareCoverRows = await ThumbnailSquareCover.findSquareCoverRowsInFile(thumbnailFile);
      if (squareCoverRows != null) {
        final didCrop = await NamidaFFMPEG.inst.cropImageCenterSquare(
          imagePath: thumbnailFile.path,
          outputPath: tempFilePath,
          topFraction: squareCoverRows.top,
          bottomFraction: squareCoverRows.bottom,
        );
        if (didCrop) return (file: File(tempFilePath), isTemp: true);
      }
    } catch (_) {}
    return (file: thumbnailFile, isTemp: false);
  }

  Future<String?> getVideoChannelID(String videoId) async {
    return _tempInfoChannelID[videoId] ??=
        tempVideoInfosFromStreams[videoId]?.channelId?.nullifyEmpty() ??
        (await getStreamInfo(videoId))?.channelId?.nullifyEmpty() ??
        (await _getVideoStreamResult(videoId))?.info?.channelId?.nullifyEmpty() ?? //
        (await _getVideoPageResult(videoId))?.channelInfo?.id.nullifyEmpty() ?? //
        (await _getMissingInfo(videoId))?.channelId?.nullifyEmpty();
  }

  Future<DateTime?> getVideoReleaseDate(String videoId) async {
    // -- we check for streams result first cuz others are approximation.
    return _tempInfoVideoReleaseDate[videoId] ??=
        (await _getVideoStreamResult(videoId))?.info?.publishedAt.accurateDate ??
        tempVideoInfosFromStreams[videoId]?.publishedAt.accurateDate ??
        (await getStreamInfo(videoId))?.publishedAt.accurateDate ?? //
        (await _getVideoPageResult(videoId))?.videoInfo?.publishedAt.accurateDate ?? //
        (await _getMissingInfo(videoId))?.date.accurateDate;
  }

  Future<Duration?> getVideoDuration(String videoId) async {
    final seconds = await getVideoDurationSeconds(videoId);
    return seconds == null ? null : Duration(seconds: seconds);
  }

  Future<int?> getVideoDurationSeconds(String videoId) async {
    final cached = tempVideoInfosFromStreams[videoId]?.durSeconds;
    if (cached != null) return cached;
    return _tempInfoVideoDurationSeconds[videoId] ??=
        (await getStreamInfo(videoId))?.durSeconds ?? //
        (await _getVideoStreamResult(videoId))?.info?.durSeconds ?? //
        (await _getMissingInfo(videoId))?.durSeconds;
  }

  Future<int?> getVideoViewsCount(String videoId) async {
    final cached = tempVideoInfosFromStreams[videoId]?.viewsCount;
    if (cached != null) return cached;
    return _tempInfoViewsCount[videoId] ??=
        (await getStreamInfo(videoId))?.viewsCount ?? //
        (await _getVideoStreamResult(videoId))?.info?.viewsCount ?? //
        (await _getVideoPageResult(videoId))?.videoInfo?.viewsCount;
  }

  Future<List<YoutiPieThumbnail>?> getVideoChannelThumbnails(String videoId) async {
    var thumbnails = tempVideoInfosFromStreams[videoId]?.channel?.thumbnails;
    if (thumbnails != null && thumbnails.isNotEmpty) return thumbnails;
    thumbnails = (await getStreamInfo(videoId))?.channel?.thumbnails;
    if (thumbnails != null && thumbnails.isNotEmpty) return thumbnails;
    return (await _getVideoPageResult(videoId))?.channelInfo?.thumbnails;
  }

  final _channelThumbnailsStorageReads = <String, Future<List<YoutiPieThumbnail>?>>{};

  List<YoutiPieThumbnail>? getChannelThumbnailsSync(String channelId) {
    return YoutubeInfoController.memoryCache.channelThumbnails.get(channelId);
  }

  Future<List<YoutiPieThumbnail>?> getChannelThumbnails(String channelId) async {
    final thumbnails = getChannelThumbnailsSync(channelId);
    if (thumbnails != null) return thumbnails;
    return _channelThumbnailsStorageReads[channelId] ??= YoutubeInfoController.channel.fetchChannelInfoCache(channelId).then((page) => page?.thumbnails);
  }

  FutureOr<bool?> isShortContent(String videoId) {
    final cached = tempVideoInfosFromStreams[videoId]?.isActuallyShortContent;
    if (cached != null) return cached;
    return getStreamInfo(videoId).then((value) => value?.isActuallyShortContent);
  }
}

extension _StringChecker on String {
  String? nullifyTitle([void Function()? onMissingInfo]) {
    if (isEmpty) return null;
    if (isYTTitleFaulty()) {
      onMissingInfo?.call();
      return null;
    }

    return this;
  }
}

class YTSavedVideosInfo {
  final Map<String, String> channelNames;
  final Map<String, int> durationsSeconds;

  const YTSavedVideosInfo(this.channelNames, this.durationsSeconds);
}

/// just a fancier way to fetch values from both internal library map and local map
class _StreamInfoMapsHolder {
  Map<String, StreamInfoItem> get _tempVideoInfosFromStreams => YoutubeInfoController.memoryCache.streamInfoItem.temp;
  final _local = <String, StreamInfoItem?>{};

  bool containsKey(Object? key) => _local.containsKey(key) || _tempVideoInfosFromStreams.containsKey(key);

  StreamInfoItem? operator [](String key) {
    return _local[key] ?? _tempVideoInfosFromStreams[key];
  }

  void operator []=(String key, StreamInfoItem? value) {
    if (value == null && _local[key] != null) return;
    _local[key] = value; // set even if value is null, to let them know key exist but has no value
  }
}
