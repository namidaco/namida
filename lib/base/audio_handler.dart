import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:basic_audio_handler/basic_audio_handler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:http_cache_stream/http_cache_stream.dart';
import 'package:just_audio/just_audio.dart';
import 'package:playlist_manager/module/playlist_id.dart';
import 'package:windows_taskbar/windows_taskbar.dart';
import 'package:youtipie/class/execute_details.dart';
import 'package:youtipie/class/streams/audio_stream.dart';
import 'package:youtipie/class/streams/hls_variant.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/streams/video_stream_info.dart';
import 'package:youtipie/class/streams/video_streams_result.dart';
import 'package:youtipie/core/enum.dart' show LikeStatus;

import 'package:namida/base/yt_video_like_manager.dart';
import 'package:namida/class/audio_cache_detail.dart';
import 'package:namida/class/custom_mpv_player.dart';
import 'package:namida/class/eggs_data.dart';
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/func_execute_limiter.dart';
import 'package:namida/class/progress_span.dart';
import 'package:namida/class/replay_gain_data.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/artwork_prefetcher.dart';
import 'package:namida/controller/audio_cache_controller.dart';
import 'package:namida/controller/audio_output_controller.dart';
import 'package:namida/controller/bookmarks_controller.dart';
import 'package:namida/controller/chapters_controller.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/home_widget_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/listen_time_controller.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/lyrics_integrations.dart';
import 'package:namida/controller/media_browser_library.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/music_web_server/music_web_server_base.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/now_playing_broadcaster.dart';
import 'package:namida/controller/platform/permission_manager/permission_manager.dart';
import 'package:namida/controller/platform/tray_manager/tray_manager.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/party/party_player_gate.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/rhythm_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/smtc_controller.dart';
import 'package:namida/controller/subtitles_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/controller/tray_controller.dart';
import 'package:namida/controller/vibrator_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/controller/wakelock_controller.dart';
import 'package:namida/controller/waveform_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/widgets/eggs/eggs.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/sponsorblock_controller.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';
import 'package:namida/youtube/controller/youtube_controller.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';

part 'audio_handler.notification_buttons.dart';

class NamidaAudioVideoHandler<Q extends Playable> extends BasicAudioHandler<Q> with _NotificationButtonsMixin<Q> {
  @override
  bool getLoudnessEnhancerEnabledTrackValue() => settings.player.replayGainType.value.isLoudnessEnhancerEnabled;
  @override
  bool getLoudnessEnhancerEnabledTrackValueR() => settings.player.replayGainType.valueR.isLoudnessEnhancerEnabled;

  QueueSourceBase<Enum> latestQueueSource = QueueSource.others(null);

  PartyPlayerGate? get partyGate => _partyGate;
  PartyPlayerGate? _partyGate;

  /// shown & changed instead of the user's own choice, null when nothing overrides it.
  /// playback follows [PartyPlayerGate.getPlaybackRepeatMode] meanwhile.
  final forcedRepeatMode = Rxn<PlayerRepeatMode>();

  set partyGate(PartyPlayerGate? gate) {
    _partyGate = gate;
    if (gate == null) forcedRepeatMode.value = null;
    refreshCrossfadeTransition();
  }

  /// what play/pause controls show, differs from [playWhenReady] only while a playback is forced.
  @override
  RxBaseCore<bool> get displayPlaying => _displayPlaying;
  final _displayPlaying = false.obs;

  @override
  bool? _forcedPlaying;

  /// shows a playback this device isn't rendering, the player itself stays as is.
  void showForcedPlayback({required bool isPlaying, required int positionMS}) {
    _forcedPlaying = isPlaying;
    currentPositionMS.value = positionMS;
    _displayPlaying.value = isPlaying;
    _refreshNotificationButtons();
  }

  void clearForcedPlayback() {
    _forcedPlaying = null;
    currentPositionMS.value = currentPlayer.position.inMilliseconds;
    _displayPlaying.value = playWhenReady.value;
    refreshNotification();
  }

  bool get _willPlayWhenReady => playWhenReady.value;

  RxBaseCore<Duration?> get currentItemDuration => _currentItemDuration;
  final _currentItemDuration = Rxn<Duration>();

  @override
  AudioLoadConfiguration? get defaultAndroidLoadConfig {
    return AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: const Duration(seconds: 5),
        maxBufferDuration: const Duration(minutes: 3),
        bufferForPlaybackAfterRebufferDuration: const Duration(seconds: 5),
        prioritizeTimeOverSizeThresholds: true,
      ),
    );
  }

  NamidaAudioVideoHandler() {
    AudioCacheController.inst.updateAudioCacheMap();
    _initNotificationButtons();
    playWhenReady.addListener(() {
      final ye = playWhenReady.value;
      CurrentColor.inst.switchColorPalettes(playWhenReady: ye);
      WakelockController.inst.updatePlayPauseStatus(ye);
      NowPlayingBroadcaster.inst.onPlayingChanged(ye, positionMS: currentPositionMS.value);
      _displayPlaying.value = _forcedPlaying ?? ye;
    });
    currentSpeed.addListener(() => NowPlayingBroadcaster.inst.onProgressChanged());
    _displayPlaying.addListener(() => _refreshPlatformStatusDependersIsPlaying(_displayPlaying.value));

    YtVideoLikeManager.current.currentVideoLikeStatus.addListener(() {
      if (displayFavouriteButtonAsLikeInNotification) _refreshNotificationFavouriteStatus();
    });
    settings.youtube.preferLikeButtonOverFavourite.addListener(_refreshNotificationFavouriteStatus);
    YoutubeAccountController.current.activeAccountChannel.addListener(_refreshNotificationFavouriteStatus);

    settings.player.repeatMode.addListener(_onRepeatModeChanged);
    forcedRepeatMode.addListener(_onRepeatModeChanged);
    // settings.player.shuffleReflectInQueue.addListener(resetGaplessPlaybackData);

    // bool wasShuffleReflectingInQueue = isShuffleReflectingInQueue;
    // void updateShuffleMode() {
    //   final isReflecting = isShuffleReflectingInQueue;
    //   setShuffleEnabled(playerRepeatMode == PlayerRepeatMode.shuffle && !isReflecting);
    //   if (isReflecting && !wasShuffleReflectingInQueue) shuffleAllItems();
    //   wasShuffleReflectingInQueue = isReflecting;
    // }

    // settings.player.repeatMode.addListener(updateShuffleMode);
    // settings.player.shuffleReflectInQueue.addListener(updateShuffleMode);
    // updateShuffleMode();

    void updateQueueShuffled() async {
      final wasShuffled = isQueueShuffled;
      await setQueueShuffled(settings.player.shuffleQueue.value);
      final shuffled = isQueueShuffled;
      if (wasShuffled != shuffled) MiniPlayerController.inst.queueFollower.animateToCurrentItem();
      refreshPlaybackStateModes();
      _refreshNotificationButtonsIfShown(NotificationButton.shuffle);
      SMTCController.instance?.updateShuffle(shuffled);
    }

    settings.player.shuffleQueue.addListener(updateQueueShuffled);
    updateQueueShuffled();

    final homeWidget = HomeWidgetController.instance;
    if (homeWidget != null) {
      settings.player.shuffleQueue.addListener(
        () => homeWidget.updateShuffle(settings.player.shuffleQueue.value),
      );
      // -- the widget shows these before anything is ever played.
      homeWidget.updateRepeatMode(displayRepeatMode, numberOfRepeats.value);
      homeWidget.updateShuffle(settings.player.shuffleQueue.value);
    }

    final smtc = SMTCController.instance;
    if (smtc != null) {
      const int staleTimelineValue = -1;
      int latestPositionSec = staleTimelineValue;
      int? latestDurationMS;
      void listener() {
        final positionMS = currentPositionMS.value;
        final durationMS = currentItemDuration.value?.inMilliseconds;
        // -- no point calling each position change, only refreshes on second basis.
        final positionSec = positionMS ~/ 1000;
        if (positionSec == latestPositionSec && durationMS == latestDurationMS) return;
        latestPositionSec = positionSec;
        latestDurationMS = durationMS;
        smtc.updateTimeline(positionMS, durationMS);
      }

      currentPositionMS.addListener(listener);
      currentItemDuration.addListener(listener);
    }

    if (Platform.isWindows) {
      WindowsTaskbar.setProgressMode(TaskbarProgressMode.noProgress).ignoreError();
      const int staleProgressValue = -1;
      int latestProgress = staleProgressValue;
      void taskbarListener() {
        final durationMS = currentItemDuration.value?.inMilliseconds;
        if (durationMS != null && durationMS > 0) {
          final positionMS = currentPositionMS.value;
          final progress = (positionMS / durationMS * 100).floor().clampInt(0, 100);
          if (progress != latestProgress) {
            latestProgress = progress;
            WindowsTaskbar.setProgress(progress, 100).ignoreError();
          }
        } else {
          if (latestProgress != staleProgressValue) {
            latestProgress = staleProgressValue;
            WindowsTaskbar.setProgressMode(TaskbarProgressMode.noProgress).ignoreError();
          }
        }
      }

      currentPositionMS.addListener(taskbarListener);
      currentItemDuration.addListener(taskbarListener);
    }

    _refreshWindowsTaskbar(_displayPlaying.value, null);
    _refreshTrayService(_displayPlaying.value, null);
  }

  final currentVideoStream = Rxn<VideoStream>();
  final currentAudioStream = Rxn<AudioStream>();
  // final currentVideoThumbnail = Rxn<File>();
  final currentCachedVideo = Rxn<NamidaVideo>();
  final currentCachedAudio = Rxn<AudioCacheDetails>();

  final _allowSwitchingVideoStreamIfCachedPlaying = false;

  final isFetchingInfo = false.obs;

  bool get _isAudioOnlyPlayback => settings.youtube.isAudioOnlyMode.value;

  bool get isCurrentAudioFromCache => _isCurrentAudioFromCache;
  bool _isCurrentAudioFromCache = false;

  VideoSourceOptions? _latestVideoOptions;
  Future<void> setAudioOnlyPlayback(bool audioOnly) async {
    settings.youtube.isAudioOnlyMode.save(audioOnly);
    if (audioOnly) {
      await super.setVideo(null);
    } else {
      if (_latestVideoOptions != null) await super.setVideo(_latestVideoOptions);
    }
    if (_willPlayWhenReady) onPlayRaw();
  }

  bool _canWriteTotalListenTime = true;

  @override
  Future<Map<String, int>> prepareTotalListenTime() async {
    final file = File(AppPaths.TOTAL_LISTEN_TIME);
    final tempFile = File('${file.path}${DEFileUtils.kAtomicTempSuffix}');
    final fromFile = await _readTotalListenTime(tempFile) ?? await _readTotalListenTime(file);
    if (fromFile == null) await _keepCorruptedTotalListenTimeAside(file);
    final totals = fromFile ?? <String, int>{};
    await _healTotalListenTimeFromDaily(totals);
    return totals;
  }

  Future<void> _keepCorruptedTotalListenTimeAside(File file) async {
    final hasData = await file.existsAndValid();
    if (!hasData) return;
    final nowMS = DateTime.now().millisecondsSinceEpoch;
    try {
      await file.rename('${file.path}.corrupted_$nowMS');
    } catch (_) {
      _canWriteTotalListenTime = false;
    }
  }

  Future<Map<String, int>?> _readTotalListenTime(File file) async {
    final map = await file.readAsJson();
    if (map is! Map<String, dynamic>) return null;
    return map.cast();
  }

  Future<void> _healTotalListenTimeFromDaily(Map<String, int> totals) async {
    final daily = await ListenTimeController.inst.loadAll();
    final dailySums = <String, int>{};
    for (final dayTotals in daily.values) {
      for (final e in dayTotals.entries) {
        final key = e.key;
        dailySums[key] = (dailySums[key] ?? 0) + e.value;
      }
    }
    for (final e in dailySums.entries) {
      final key = e.key;
      final dailySum = e.value;
      final current = totals[key] ?? 0;
      if (dailySum > current) totals[key] = dailySum;
    }
  }

  Future<void> _updateTrackLastPosition(Track track, int lastPositionMS, int? itemEndMS) async {
    int dur = itemEndMS ?? track.durationMS;
    if (dur <= 0) dur = currentItemDuration.value?.inMilliseconds ?? 0;

    if (dur > 0) {
      // -- save a starting position in case the remaining was less than 30 seconds.
      final remaining = dur - lastPositionMS;
      lastPositionMS = remaining <= 30000 ? 0 : lastPositionMS;
    }

    await Indexer.inst.updateTrackStats(track, lastPositionInMs: lastPositionMS);
  }

  Future<void> _updateYoutubeIDLastPosition(YoutubeID item, int lastPositionMS, int? itemEndMS) async {
    int? dur = itemEndMS ?? (await YoutubeInfoController.utils.getVideoDuration(item.id))?.inMilliseconds;

    if (dur == null || dur <= 0) dur = currentItemDuration.value?.inMilliseconds ?? 0;

    if (dur > 0) {
      // -- save a starting position in case the remaining was less than 30 seconds.
      final remaining = dur - lastPositionMS;
      lastPositionMS = remaining <= 30000 ? 0 : lastPositionMS;
    }

    await YoutubeController.inst.statsManager.updateStats(item, lastPositionInMs: lastPositionMS);
  }

  FutureOr<String?> _getItemAudioTrackId(Q item) async {
    return item.executeAsync(
      selectable: (finalItem) {
        final track = finalItem.track.toTrackExt();
        return track.statsRaw?.audioTrackId;
      },
      youtubeID: (finalItem) async {
        final stats = await YoutubeController.inst.statsManager.getStats(finalItem);
        return stats?.audioTrackId;
      },
    );
  }

  ({String key, Duration position})? _requestedStartPosition;

  /// [position] is used once, and only if [item] is the next item to start playing. any other item discards it.
  void requestStartPosition(Q item, Duration position) => _requestedStartPosition = (key: item.key, position: position);

  void discardRequestedStartPosition() => _requestedStartPosition = null;

  Duration? _takeRequestedStartPosition(Q item) {
    final requested = _requestedStartPosition;
    if (requested == null) return null;
    _requestedStartPosition = null;
    return requested.key == item.key ? requested.position : null;
  }

  /// the last position when restoring applies to [item], unless the start bookmark is further.
  FutureOr<Duration?> _getItemInitialPosition(Q item, Duration? itemDuration) async {
    final minValueInSetMinutes = settings.player.minTrackDurationToRestoreLastPosInMinutes.value;
    final canRestoreLastPos = minValueInSetMinutes >= 0;
    final canUseStartBookmark = canUseItemPlaybackRange;
    if (!canRestoreLastPos && !canUseStartBookmark) return null;

    final statsAndDurationMSFn = item.executeAsync<(PlayableItemStats?, int?)>(
      selectable: (finalItem) {
        final track = finalItem.track.toTrackExt();
        final duration = itemDuration?.inMilliseconds ?? track.durationMS;
        return (track.statsRaw, duration);
      },
      youtubeID: (finalItem) async {
        Duration? duration;
        if (canRestoreLastPos) duration = itemDuration ?? await YoutubeInfoController.utils.getVideoDuration(finalItem.id);
        final stats = await YoutubeController.inst.statsManager.getStats(finalItem);
        return (stats, duration?.inMilliseconds);
      },
    );

    final statsAndDurationMS = statsAndDurationMSFn is Future ? await statsAndDurationMSFn : statsAndDurationMSFn;
    final stats = statsAndDurationMS?.$1;
    if (stats == null) return null;

    int lastPosMS = 0;
    if (canRestoreLastPos) {
      final minValueInSetMS = minValueInSetMinutes * 60 * 1000;
      final seekValueInMS = settings.player.seekDurationInSeconds.value * 1000;
      final durationMS = statsAndDurationMS!.$2;
      final statsLastPosMS = stats.lastPositionInMs;
      // -- only seek if not at the start of track.
      if (durationMS != null && statsLastPosMS >= seekValueInMS) {
        if (durationMS >= minValueInSetMS) {
          lastPosMS = statsLastPosMS;
        }
      }
    }
    final startMS = canUseStartBookmark ? PlayableBookmark.findRolePositionMS(stats.bookmarks, PlayableBookmarkRole.start) : null;
    final positionMS = lastPosMS.withMinimum(startMS ?? 0);
    return positionMS > 0 ? positionMS.milliseconds : null;
  }

  // =================================================================================
  //

  //
  // =================================================================================
  // ================================ Player methods =================================
  // =================================================================================

  void refreshNotification([Q? item, YoutubeIDToMediaItemCallback? youtubeIdMediaItem]) {
    Q? exectuteOn = item ?? currentItem.value;
    Duration? knownDur;
    if (item != null) {
      exectuteOn = item;
    } else {
      exectuteOn = currentItem.value;
      knownDur = currentItemDuration.value;
    }
    exectuteOn?.execute(
      selectable: (finalItem) {
        _notificationUpdateItemSelectable(
          item: finalItem,
          isItemFavourite: finalItem.track.isFavourite,
          itemIndex: currentIndex.value,
          duration: knownDur,
        );
      },
      youtubeID: (finalItem) {
        _notificationUpdateItemYoutubeID(
          item: finalItem,
          itemIndex: currentIndex.value,
          youtubeIdMediaItem: youtubeIdMediaItem,
        );
      },
    );
  }

  bool _isYoutubeIDFavouriteOrLiked(YoutubeID item) {
    if (YtVideoLikeManager.preferLikeOverFavourite) {
      final likeManager = YtVideoLikeManager.current;
      return likeManager.currentVideoLikeStatus.value == LikeStatus.liked && likeManager.pageRx.value?.videoId == item.id;
    }
    return item.isFavourite;
  }

  int _notificationUpdateGeneration = 0;

  void _notificationUpdateItemSelectable({
    required Selectable item,
    required bool isItemFavourite,
    required int itemIndex,
    required Duration? duration,
  }) async {
    final generation = ++_notificationUpdateGeneration;
    final media = await item.toMediaItem(currentIndex.value, currentQueue.value.length, duration, isItemFavourite);
    if (generation != _notificationUpdateGeneration) return;
    final publishedMedia = LyricsIntegrations.prepareMediaItem(media);
    mediaItem.add(publishedMedia);
    playbackState.add(_transformEvent(PlaybackEvent(currentIndex: currentIndex.value), item, isItemFavourite, itemIndex));

    _refreshPlatformStatusDependers(media, _displayPlaying.value, isItemFavourite);
  }

  void _notificationUpdateItemYoutubeID({
    required YoutubeID item,
    required int itemIndex,
    required YoutubeIDToMediaItemCallback? youtubeIdMediaItem,
  }) async {
    youtubeIdMediaItem ??= (index, ql, isFavourite) {
      return item.toMediaItem(item.id, _ytNotificationVideoInfo, _ytNotificationVideoThumbnail, index, ql, currentItemDuration.value, isFavourite);
    };
    final index = currentIndex.value;
    final ql = currentQueue.value.length;
    final isItemFavourite = _isYoutubeIDFavouriteOrLiked(item);
    final generation = ++_notificationUpdateGeneration;
    final media = await youtubeIdMediaItem(index, ql, isItemFavourite);
    if (generation != _notificationUpdateGeneration) return;
    final publishedMedia = LyricsIntegrations.prepareMediaItem(media);
    mediaItem.add(publishedMedia);
    playbackState.add(_transformEvent(PlaybackEvent(currentIndex: index), item, isItemFavourite, itemIndex));
    _refreshPlatformStatusDependers(media, _displayPlaying.value, isItemFavourite);
  }

  void _onNotificationArtworkExtracted(Selectable item, String imagePath, FArtwork artwork) async {
    final bytes = artwork.bytes;
    final isCachedByIndexer = item.track.isNetwork && Indexer.inst.isNetworkArtworkCachingEnabled;
    final needsTempFile = artwork.file == null && bytes != null && !isCachedByIndexer && item == currentItem.value;
    if (needsTempFile) await _NotificationArtworkFile.write(imagePath, bytes);
    refreshNotification();
  }

  /// for extras arriving after [media] was published, ignored once another item took over.
  void republishMediaItem(MediaItem media) {
    if (mediaItem.value?.id != media.id) return;
    mediaItem.add(media);
  }

  void _refreshNotificationFavouriteStatus() {
    final item = currentItem.value;
    if (item is! YoutubeID) return;
    refreshNotification(item);
  }

  void _refreshPlatformStatusDependersIsPlaying(bool isPlaying) {
    SMTCController.instance?.onPlayPause(isPlaying);
    HomeWidgetController.instance?.updateIsPlaying(isPlaying);
    _refreshWindowsTaskbar(isPlaying, null);
    _refreshTrayService(isPlaying, null);
  }

  void _refreshPlatformStatusDependers(MediaItem media, bool isPlaying, bool isFavourite) {
    SMTCController.instance?.updateMetadata(media);
    NowPlayingBroadcaster.inst.onItemChanged(media, isPlaying: playWhenReady.value, positionMS: currentPositionMS.value);
    HomeWidgetController.instance?.updateAll(
      title: media.displayTitle ?? media.title,
      message: media.displaySubtitle ?? media.artist ?? media.album,
      imageFileUri: media.artUri,
      isPlaying: isPlaying,
      isFavourite: isFavourite,
      isFavouriteAsLike: displayFavouriteButtonAsLikeInNotification,
      repeatMode: displayRepeatMode,
      repeatCount: numberOfRepeats.value,
      shuffle: settings.player.shuffleQueue.value,
    );
    _refreshWindowsTaskbar(isPlaying, isFavourite);
    _refreshTrayService(isPlaying, isFavourite);
  }

  void _refreshWindowsTaskbar(bool isPlaying, bool? isFavourite) async {
    if (Platform.isWindows) {
      final trayIcons = TrayIcons.windows;
      ThumbnailToolbarAssetIcon getIco(String path) => ThumbnailToolbarAssetIcon(path);

      isFavourite ??= currentItem.value?.execute(selectable: (finalItem) => finalItem.track.isFavourite, youtubeID: _isYoutubeIDFavouriteOrLiked);
      final onFavOrUnfavPress = Player.inst.toggleFavouriteForCurrentItem;

      final isLike = displayFavouriteButtonAsLikeInNotification;

      final repeat = displayRepeatMode;
      final repeatText = repeat.buildText();
      final repeatIco = trayIcons.forRepeatMode(repeat);

      void onRepeatPress() {
        userCycleRepeatMode();
        _refreshWindowsTaskbar(_willPlayWhenReady, null);
      }

      try {
        String? title = mediaItem.value?.displayTitle ?? mediaItem.value?.title;
        if (title == null || title.isEmpty) {
          title = 'Namida';
        } else {
          title = '$title • Namida';
        }
        await Future.wait([
          WindowsTaskbar.setWindowTitle(title).ignoreError(),
          if (currentItem.value != null) // idk it just breaks if set after disposing
            WindowsTaskbar.setThumbnailToolbar(
              [
                if (isFavourite == true)
                  ThumbnailToolbarButton(
                    getIco(isLike ? trayIcons.liked : trayIcons.favorited),
                    isLike ? lang.liked : lang.removeFromFavourites,
                    onFavOrUnfavPress,
                  )
                else if (isFavourite == false)
                  ThumbnailToolbarButton(
                    getIco(isLike ? trayIcons.like : trayIcons.favorite),
                    isLike ? lang.like : lang.addToFavourites,
                    onFavOrUnfavPress,
                  ),
                ThumbnailToolbarButton(
                  getIco(repeatIco),
                  repeatText,
                  onRepeatPress,
                ),
                ThumbnailToolbarButton(
                  getIco(trayIcons.previous),
                  lang.previous,
                  Player.inst.previous,
                ),
                isPlaying
                    ? ThumbnailToolbarButton(
                        getIco(trayIcons.pause),
                        lang.pause,
                        Player.inst.pause,
                      )
                    : ThumbnailToolbarButton(
                        getIco(trayIcons.play),
                        lang.play,
                        Player.inst.play,
                      ),
                ThumbnailToolbarButton(
                  getIco(trayIcons.next),
                  lang.next,
                  Player.inst.next,
                ),
                ThumbnailToolbarButton(
                  getIco(trayIcons.stop),
                  lang.stop,
                  Player.inst.pauseAndHideSMTC,
                  mode: ThumbnailToolbarButtonMode.dismissionClick,
                ),
              ],
            ).ignoreError(),
        ]);
      } catch (_) {}
    }
  }

  void _refreshTrayService(bool isPlaying, bool? isFavourite) async {
    final tc = TrayController.instance;
    if (tc != null) {
      final trayIcons = TrayIcons.platform();

      isFavourite ??= currentItem.value?.execute(selectable: (finalItem) => finalItem.track.isFavourite, youtubeID: _isYoutubeIDFavouriteOrLiked);
      final isLike = displayFavouriteButtonAsLikeInNotification;

      String title = mediaItem.value?.displayTitle ?? mediaItem.value?.title ?? 'Chilling...';
      if (title.length > 48) {
        title = '${title.substring(0, 48)}...';
      }
      final menu = TrayMenu(
        items: [
          TrayMenuItem(
            key: TrayMenuKey.nowPlaying,
            icon: trayIcons?.icStatMusicnote,
            label: title,
            disabled: true,
          ),
          const TrayMenuItem.separator(),
          TrayMenuItem(
            key: TrayMenuKey.previous,
            icon: trayIcons?.previous,
            label: lang.previous,
          ),
          TrayMenuItem(
            key: TrayMenuKey.playPause,
            label: isPlaying ? lang.pause : lang.play,
            icon: isPlaying ? trayIcons?.pause : trayIcons?.play,
          ),
          TrayMenuItem(
            key: TrayMenuKey.next,
            icon: trayIcons?.next,
            label: lang.next,
          ),
          // -- always present, the linux tray can only update a menu that kept its shape
          TrayMenuItem(
            key: TrayMenuKey.favourite,
            icon: isFavourite == true ? (isLike ? trayIcons?.liked : trayIcons?.favorited) : (isLike ? trayIcons?.like : trayIcons?.favorite),
            label: isFavourite == true ? (isLike ? lang.liked : lang.removeFromFavourites) : (isLike ? lang.like : lang.addToFavourites),
            disabled: isFavourite == null,
          ),
          const TrayMenuItem.separator(),
          TrayMenuItem(
            key: TrayMenuKey.showWindow,
            icon: trayIcons?.showWindow,
            label: lang.open,
          ),
          TrayMenuItem(
            key: TrayMenuKey.miniLyricsWindow,
            icon: trayIcons?.icStatMusicnote,
            label: lang.miniLyricsWindow,
          ),
          const TrayMenuItem.separator(),
          TrayMenuItem(
            key: TrayMenuKey.exit,
            icon: trayIcons?.stop,
            label: lang.exit,
          ),
        ],
      );
      tc.update(menu, title);
    }
  }

  void refreshPlatformIcons() {
    _refreshWindowsTaskbar(_willPlayWhenReady, null);
    _refreshTrayService(_willPlayWhenReady, null);
  }

  // =================================================================================
  //

  //
  // ==============================================================================================
  // ==============================================================================================
  // ================================== QueueManager Overriden ====================================

  @override
  Object identifyBy(Q element) {
    return element.execute(
          selectable: (finalItem) => finalItem.track.path,
          youtubeID: (finalItem) => finalItem.id,
        ) ??
        '';
  }

  @override
  void onIndexChanged(int newIndex, Q newItem) {
    refreshNotification(newItem);
    ArtworkPrefetcher.inst.prefetchAround(newIndex);
    final gate = partyGate;
    if (gate == null) {
      settings.extra.lastPlayedIndex.save(newIndex);
    } else {
      gate.onLocalIndexChanged(newIndex);
    }
    newItem.execute(
      selectable: (finalItem) {
        CurrentColor.inst.updatePlayerColorFromTrack(finalItem, newIndex);
      },
      youtubeID: (finalItem) {
        CurrentColor.inst.updatePlayerColorFromYoutubeID(finalItem);
      },
    );
  }

  @override
  Future<void> onQueueChanged() async {
    await super.onQueueChanged();
    if (currentQueue.value.isEmpty) {
      CurrentColor.inst.resetCurrentPlayingTrack();
      // -- party clears etc dont snap the player back by themselves
      final miniplayer = MiniPlayerController.inst;
      miniplayer.snapToMini(haptic: miniplayer.isInQueue, instant: true);
      // await pause();
      await [
        onDispose(),
        if (partyGate == null) QueueController.inst.emptyLatestQueue(),
      ].execute();
    } else {
      refreshNotification(currentItem.value);
      // -- a party queue never replaces the user's persisted one
      if (partyGate == null) await QueueController.inst.updateLatestQueue(currentQueue.value, originalIndices: currentQueue.originalIndices, source: latestQueueSource);
    }
  }

  @override
  Future<void> onReorderItems(int currentIndex, Q itemDragged) async {
    super.onReorderItems(currentIndex, itemDragged);
    itemDragged.execute(
      selectable: (finalItem) => CurrentColor.inst.updatePlayerColorFromTrack(null, currentIndex, updateIndexOnly: true),
      youtubeID: (finalItem) {},
    );
  }

  bool canJoinCurrentQueue(Q? newItem) {
    if (settings.mixedQueue.value || partyGate?.forcesMixedQueue == true) return true;
    if (currentQueue.value.isEmpty) return true;

    // this is what keeps local & youtube separated. this shall be removed if mixed playback ever got supported.
    final current = currentItem.value;
    if (newItem is Selectable && current is! Selectable) return false;
    if (newItem is YoutubeID && current is! YoutubeID) return false;
    return true;
  }

  @override
  FutureOr<void> beforeQueueAddOrInsert(Iterable<Q> items) async {
    final newItem = items.firstOrNull;
    if (canJoinCurrentQueue(newItem)) return;

    final wasPlayWhenReady = playWhenReady.value;
    await clearQueue();
    await onDispose();
    setPlayWhenReady(wasPlayWhenReady);
  }

  @override
  FutureOr<void> clearQueue() async {
    videoPlayerInfo.value = null;
    VideoController.inst.dropVideoFrameHold();
    Lyrics.inst.resetLyrics();
    WaveformController.inst.resetWaveform();
    CurrentColor.inst.resetCurrentPlayingTrack();
    VideoController.inst.currentVideoConfig.resetAll();

    YoutubeInfoController.current.resetAll();

    currentPositionMS.value = 0;
    _currentItemDuration.value = null;

    currentVideoStream.value = null;
    currentAudioStream.value = null;
    currentCachedVideo.value = null;
    currentCachedAudio.value = null;
    _isCurrentAudioFromCache = false;
    isFetchingInfo.value = false;
    _nextSeekSetAudioCache = null;
    _nextSeekSetVideoCache = null;
    await super.clearQueue();
  }

  @override
  Future<void>? beforeSkippingToItem() {
    NamidaNavigator.inst.popAllMenus();
    return super.beforeSkippingToItem(); // saving last position & waiting for reorder/removing.
  }

  @override
  Future<void> assignNewQueue<Id>({
    required int playAtIndex,
    required Iterable<Q> queue,
    bool shuffle = false,
    bool shuffleKeepingItem = false,
    List<int>? shuffleOrder,
    List<int>? originalIndices,
    bool startPlaying = true,
    int? maximumItems,
    void Function()? onQueueEmpty,
    void Function()? onIndexAndQueueSame,
    void Function(List<Q> finalizedQueue, List<int>? originalIndices)? onQueueDifferent,
    void Function(Q currentItem)? onAssigningCurrentItem,
    bool Function(Q? currentItem, Q itemToPlay)? canRestructureQueueOnly,
    void Function(QueueSnapshot<Q>? previousQueue)? onRestructuringQueue,
    Id Function(Q currentItem)? duplicateRemover,
  }) async {
    await beforeQueueAddOrInsert(queue);
    final wasPlayWhenReady = playWhenReady.value;
    setPlayWhenReady(startPlaying);
    await super.assignNewQueue(
      playAtIndex: playAtIndex,
      queue: queue,
      maximumItems: maximumItems,
      shuffle: shuffle,
      shuffleKeepingItem: shuffleKeepingItem,
      shuffleOrder: shuffleOrder,
      originalIndices: originalIndices,
      onIndexAndQueueSame: () {
        // -- nothing new started, the current item keeps its play state
        setPlayWhenReady(wasPlayWhenReady);
        onIndexAndQueueSame?.call();
      },
      onQueueDifferent: onQueueDifferent,
      onQueueEmpty: onQueueEmpty,
      onAssigningCurrentItem: onAssigningCurrentItem,
      onRestructuringQueue: (previousQueue) {
        if (!startPlaying) setPlayWhenReady(wasPlayWhenReady);
        if (playWhenReady.value && !isPlaying.value) play();
        VibratorController.light();
        onRestructuringQueue?.call(previousQueue);
      },
      canRestructureQueueOnly:
          canRestructureQueueOnly ??
          (currentItem, itemToPlay) {
            if (itemToPlay is Selectable && currentItem is Selectable) {
              return itemToPlay.track.path == currentItem.track.path;
            } else if (itemToPlay is YoutubeID && currentItem is YoutubeID) {
              return itemToPlay.id == currentItem.id;
            }
            return false;
          },
      duplicateRemover: duplicateRemover,
    );
  }

  // ==============================================================================================
  //

  //
  // ==============================================================================================
  // ==============================================================================================
  // ================================== NamidaBasicAudioHandler Overriden ====================================

  @override
  InterruptionAction defaultOnInterruption(InterruptionType type) => settings.player.onInterrupted.value[type] ?? InterruptionAction.pause;

  @override
  FutureOr<int> itemToDurationInSeconds(Q item) async {
    return (await item.execute<Future<int?>>(
          selectable: (finalItem) async {
            final dur = finalItem.track.durationMS;
            if (dur > 0) {
              return dur ~/ 1000;
            } else {
              final ap = Player.createTempPlayer();
              try {
                final d = await ap.setSource(
                  ItemPrepareConfig(
                    await finalItem.toAudioSource(0, 1, null, cache: false),
                    index: 0,
                    initialPosition: null,
                    audioTrackId: null,
                    videoOptions: null,
                  ),
                );
                return d?.inSeconds ?? 0;
              } finally {
                ap.stop();
                ap.dispose();
              }
            }
          },
          youtubeID: (finalItem) async {
            final durSecCache = await YoutubeInfoController.utils.getVideoDurationSeconds(finalItem.id);
            return durSecCache;
          },
        )) ??
        0;
  }

  @override
  String? itemToTotalListenTimeKey(Q? item) {
    return item?.execute(
      selectable: (_) => LibraryCategory.localTracks,
      youtubeID: (_) => LibraryCategory.youtube,
    );
  }

  @override
  FutureOr<void> onItemMarkedListened(Q item, int listenedSeconds, double listenedPercentage) async {
    // -- screenshots play tracks, the seeded history must stay as is
    if (kScreenshotsMode) return;
    await item.execute(
      selectable: (finalItem) async {
        final newTrackWithDate = TrackWithDate(
          dateAdded: currentTimeMS,
          track: finalItem.track,
        );
        await HistoryController.inst.addTracksToHistory([newTrackWithDate]);
        if (finalItem.track.isNetwork) ServerListensReporter.inst.onListened(newTrackWithDate);
      },
      youtubeID: (finalItem) async {
        final dateAddedMS = DateTime.now().millisecondsSinceEpoch;
        final newListen = YoutubeID(
          id: finalItem.id,
          watchNull: YTWatch(dateMSNull: dateAddedMS, isYTMusic: false),
          playlistID: const PlaylistID(id: k_PLAYLIST_NAME_HISTORY),
        );
        await YoutubeHistoryController.inst.addTracksToHistory([newListen]);
      },
    );
  }

  final _fnLimiter = FunctionExecuteLimiter(
    considerRapid: const Duration(milliseconds: 500),
    executeAfter: const Duration(milliseconds: 300),
    considerRapidAfterNExecutions: 3,
  );
  bool? _pausedTemporarily;

  final isLoadingCurrentItem = false.obs;
  int _latestItemLoadId = 0;

  Future<void> _freePlayerTemporarily() async {
    // -- can cause issues, disabled currently.
    // return super.freePlayer();
  }

  @override
  FutureOr<ItemPrepareConfig<Q, UriSource>?> prepareItem(Q item, int index) async {
    return await item.executeAsync(
      selectable: (finalItem) async {
        if (_shouldSkipExplicit(finalItem)) return null;
        return _itemToPrepareConfigSelectable(item, finalItem, index, null);
      },
      youtubeID: (finalItem) async {
        return _itemToPrepareConfigYoutubeID(item, finalItem, index);
      },
    );
  }

  bool _shouldSkipExplicit(Selectable item) => settings.player.skipExplicitTracks.value && item.track.toTrackExt().explicitStatus == ExplicitStatus.explicit;

  /// pauses when there is nothing left to skip to, otherwise the previous item would keep playing under this one.
  Future<void> _skipExplicitItem(Q item, Function skipItem) async {
    String toMessage(int total) => '${lang.skippedExplicitTracks}: $total';
    snackyy(
      icon: TagField.explicit.toIcon(),
      message: toMessage(1),
      top: false,
      displayDuration: SnackDisplayDuration.mediumLow,
      animationDurationMS: 400,
      merge: SnackbarMerge(
        group: .explicitTracksSkipped,
        count: 1,
        toMessage: toMessage,
      ),
    );
    await skipItem();
    if (currentItem.value == item) await pause();
  }

  @override
  Future<void> onItemPlay(Q item, int index, Function skipItem, ItemPreparedPlayerInfo<Q>? preparedItemInfo) {
    final itemLoadId = ++_latestItemLoadId;
    isLoadingCurrentItem.value = true;
    final requestedStartPosition = _takeRequestedStartPosition(item);
    _currentItemDuration.value = null;
    cancelPlayErrorSkipTimer();
    if (!defaultGaplessEnabled) {
      // -- this was added to prevent multiple skips when spamming play/pause at the end of playback
      // -- but it's not needed for gapless, otherwise the state will stay stuck at this value
      currentState.value = null;
    }

    VideoController.inst.holdVideoFrameFor(item);

    // -- should be done here so that if info fetching takes time, crossfade out still works.
    // -- otherwise the previous item would keep playing indefinetly.
    beginEarlyCrossFadeOutIfRequired();
    RhythmController.inst.onItemPlaying();
    if (settings.enablePartyModeColorSwap.value) CurrentColor.inst.switchColorPalettes(item: item);
    final loading = _fnLimiter.executeFuture(
      () async {
        return await item.execute(
          selectable: (finalItem) async {
            final qs = finalItem.trackWithDate?.queueSource;
            if (qs != null && qs.tracksLatestPlayed) {
              QueueController.latestPlayedForSourceManager.update(qs, finalItem);
            }
            if (QueueSourceEnum.queuePage.supportResuming && QueueSourceBase.resumingEnabled) {
              QueueController.inst.updateLatestPlayedForCurrentQueue(finalItem, alreadyUpdatedSource: qs);
            }

            await onItemPlaySelectable(item, finalItem, index, skipItem, preparedItemInfo: preparedItemInfo, requestedStartPosition: requestedStartPosition);
          },
          youtubeID: (finalItem) async {
            final qs = finalItem.queueSource;
            if (qs != null && qs.tracksLatestPlayed) {
              QueueController.latestPlayedForSourceManager.update(qs, finalItem);
            }

            await onItemPlayYoutubeID(item, finalItem, index, skipItem, preparedItemInfo: preparedItemInfo, requestedStartPosition: requestedStartPosition);
            tryAddingMixPlaylist(finalItem.id);
          },
        );
      },
      onRapidDetected: () {
        if (playWhenReady.value) {
          _pausedTemporarily = true;
          pause();
        }
      },
      onReExecute: () {
        if (_pausedTemporarily == true) {
          _pausedTemporarily = null;
          play();
        }
      },
    );
    return loading.whenComplete(() {
      if (itemLoadId == _latestItemLoadId) isLoadingCurrentItem.value = false;
    });
  }

  Timer? _playErrorSkipTimer;
  final playErrorRemainingSecondsToSkip = 0.obs;
  void cancelPlayErrorSkipTimer() {
    _playErrorSkipTimer?.cancel();
    _playErrorSkipTimer = null;
    playErrorRemainingSecondsToSkip.value = 0;
  }

  void _startPlayErrorSkipCountdown(void Function() onCountdownEnd) {
    cancelPlayErrorSkipTimer();
    playErrorRemainingSecondsToSkip.value = 7;

    _playErrorSkipTimer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) {
        playErrorRemainingSecondsToSkip.value--;
        if (playErrorRemainingSecondsToSkip.value <= 0) {
          onCountdownEnd();
          timer.cancel();
        }
      },
    );
  }

  void _onTrackPlayError(Track tr, Object e, StackTrace st, Function skipItem) {
    onPauseRaw();
    _startPlayErrorSkipCountdown(() {
      NamidaNavigator.inst.closeDialog();
      skipItem();
    });
    NamidaDialogs.inst.showTrackDialog(
      tr,
      errorPlayingTrack: e,
      source: QueueSource.playerQueue,
    );
    logger.error('Error playing file', e: e, st: st);
  }

  ({int loadId, int positionMS})? _ytPlayErrorLastRetry;

  // -- mid-play errors are mostly expired urls or network drops, a reload usually fixes them
  Future<void> _onYoutubePlayError(YoutubeID item, Object e, StackTrace st) async {
    logger.error('Error playing video', e: e, st: st);
    final loadId = _latestItemLoadId;
    final positionMS = currentPositionMS.value;
    final lastRetry = _ytPlayErrorLastRetry;
    final canRetry = lastRetry == null || lastRetry.loadId != loadId || positionMS > lastRetry.positionMS;
    if (canRetry) {
      _ytPlayErrorLastRetry = (loadId: loadId, positionMS: positionMS);
      final didReload = await onItemPlayYoutubeIDSetAudio(
        mainStreams: YoutubeInfoController.current.currentYTStreams.value,
        stream: currentAudioStream.value,
        cachedFile: null,
        useCache: true,
        videoId: item.id,
      ).catchError((_) => false);
      if (didReload || loadId != _latestItemLoadId) return;
    }

    _pauseAndSkipYTAfterCountdown('$e');
  }

  void _pauseAndSkipYTAfterCountdown(String reason) {
    onPauseRaw();
    _startPlayErrorSkipCountdown(() {
      if (currentQueue.value.length > 1) skipToNext();
    });
    snackyy(
      title: 'Error playing video, skipping...',
      message: 'Reason: $reason',
      top: false,
      isError: true,
      displayDuration: SnackDisplayDuration.tutorial,
      button: SnackbarButton(
        text: lang.cancel,
        function: cancelPlayErrorSkipTimer,
      ),
    );
  }

  @override
  void onPlaybackError(Object e, StackTrace st) {
    // -- no skipping, every item would fail the same
    if (e is AudioOutputUnavailableException) {
      snackyy(
        title: lang.error,
        message: lang.outputDeviceUnavailable,
        top: false,
        isError: true,
      );
      return;
    }
    final item = currentItem.value;
    item?.execute(
      selectable: (finalItem) => _onTrackPlayError(finalItem.track, e, st, skipToNext),
      youtubeID: (finalItem) => _onYoutubePlayError(finalItem, e, st),
    );
  }

  Future<ItemPrepareConfigSelectable<Q, UriSource>> _itemToPrepareConfigSelectable(
    Q pi,
    Selectable item,
    int index,
    Duration? duration, {
    CurrentVideoConfig? configToUpdate,
  }) async {
    final isVideo = item is Video;
    final tr = item.track;
    duration ??= Duration(milliseconds: tr.durationMS);
    configToUpdate ??= CurrentVideoConfig();
    final initialVideo = await VideoController.inst.updateCurrentVideo(tr, returnEarly: true, configToUpdate: configToUpdate);
    final videoOptions = !settings.enableVideoPlayback.value
        ? null
        : initialVideo == null
        ? isVideo
              ? VideoSourceOptions(
                  source: await item.toAudioSource(currentIndex.value, currentQueue.value.length, duration),
                  loop: false,
                  videoOnly: true,
                )
              : null
        : VideoSourceOptions(
            source: await initialVideo.toVideoSource(),
            loop: VideoController.inst.canLoopVideo(initialVideo, duration.inMilliseconds),
            videoOnly: isVideo,
            durationMS: initialVideo.durationMS,
            startOffsetMS: VideoController.inst.getVideoStartOffsetMS(tr),
          );
    return ItemPrepareConfigSelectable(
      await tr.toAudioSource(currentIndex.value, currentQueue.value.length, duration),
      itemExists: await tr.exists(),
      item: pi,
      videoOptions: videoOptions,
      index: index,
      initialPosition: await _getItemInitialPosition(pi, duration),
      audioTrackId: await _getItemAudioTrackId(pi),
      videoUpdateConfig: configToUpdate,
    );
  }

  Future<void> onItemPlaySelectable(
    Q pi,
    Selectable item,
    int index,
    Function skipItem, {
    required ItemPreparedPlayerInfo<Q>? preparedItemInfo,
    required Duration? requestedStartPosition,
  }) async {
    if (_shouldSkipExplicit(item)) return _skipExplicitItem(pi, skipItem);
    final tr = item.track;
    videoPlayerInfo.value = null;
    Lyrics.inst.resetLyrics(hide: false);
    WaveformController.inst.resetWaveform();
    VideoController.inst.currentVideoConfig.resetAll();
    YoutubeInfoController.current.resetAll();

    if (tr.isPhysical) {
      WaveformController.inst.generateWaveform(
        path: tr.path,
        duration: Duration(milliseconds: tr.durationMS),
        stillPlaying: (path) {
          final current = currentItem.value;
          return current is Selectable && path == current.track.path;
        },
      );
    }
    Lyrics.inst.updateLyrics(pi).ignoreError();
    Subtitles.inst.onItemChange(pi).ignoreError();

    Duration? duration = tr.durationMS.milliseconds;
    bool checkInterrupted() {
      if (item != currentItem.value) {
        return true;
      } else {
        if (duration != null) _currentItemDuration.value = duration;
        return false;
      }
    }

    if (tr.path.startsWith('/namida_dummy/')) return;
    if (checkInterrupted()) return; // -- refresh duration

    // -- generating artwork in case it wasnt, to be displayed in notification
    final imagePath = tr.pathToImage;
    File(imagePath).exists().then((exists) {
      // -- we check if it exists to avoid refreshing notification redundently.
      // -- otherwise `getArtwork` already handles duplications.
      if (!exists && _NotificationArtworkFile.pathFor(imagePath) == null) {
        Indexer.inst
            .getArtwork(
              imagePath: imagePath,
              track: tr,
              compressed: false,
              checkFileFirst: false,
            )
            .then((artwork) => _onNotificationArtworkExtracted(item, imagePath, artwork));
      }
    });

    // -- hmm marking local tracks as yt-watched..?
    // final trackYoutubeId = tr.youtubeID;
    // if (trackYoutubeId.isNotEmpty) {
    //   YoutubeInfoController.history.markVideoWatched(videoId: trackYoutubeId, streamResult: null, errorOnMissingParam: false);
    // }

    ItemPrepareConfig<Q, UriSource>? preparedConfig = preparedItemInfo?.config;

    if (preparedConfig is ItemPrepareConfigSelectable<Q, UriSource>) {
      VideoController.inst.currentVideoConfig.updateFrom(preparedConfig.videoUpdateConfig);
    }
    Future<Duration?> setPls() async {
      bool itemReallyExists = preparedConfig?.itemExists == true ? true : tr.existsSync();
      if (!itemReallyExists) throw PathNotFoundException(tr.path, const OSError(), 'Track file not found or couldn\'t be accessed.');

      if (preparedConfig == null || preparedConfig!.item != item) {
        // -- creating new config
        preparedConfig = await _itemToPrepareConfigSelectable(pi, item, index, duration, configToUpdate: VideoController.inst.currentVideoConfig);
      } else {
        // -- using already prepared config
      }
      final config = preparedConfig!;
      final dur = await setSource(
        config.source,
        index: index,
        item: config.item,
        videoOptions: config.videoOptions,
        initialPosition: requestedStartPosition ?? config.initialPosition,
        audioTrackId: config.audioTrackId,
        initialPositionFallback: (duration) => _getItemInitialPosition(pi, duration),
        isVideoFile: true,
      );

      if (dur != null) Indexer.inst.updateTrackDuration(tr, dur);

      refreshNotification(currentItem.value);
      return dur;
    }

    try {
      duration = await setPls();
    } catch (e, st) {
      if (checkInterrupted()) return;
      // -- a load that failed could leave the player idle, position/duration can still be the previous item's
      final reallyError = currentState.value != ProcessingState.ready || !(duration != null && currentPositionMS.value > 0);
      if (reallyError) {
        printy(e, isError: true);
        // -- playing music from root folders still require `all_file_access`
        // -- this is a fix for not playing some external files reported by some users.
        final hadPermissionBefore = await PermissionManager.platform.hasManageExternalStoragePermission();
        if (checkInterrupted()) return;
        // -- the permission page cant open in background, the request would never return
        final canAskPermission = !hadPermissionBefore && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
        if (!canAskPermission) {
          _onTrackPlayError(tr, e, st, skipItem);
          return;
        }
        final hasPermission = await requestManageStoragePermission();
        if (checkInterrupted()) return;
        if (!hasPermission) {
          _onTrackPlayError(tr, e, st, skipItem);
          return;
        }
        try {
          duration = await setPls();
        } catch (e, st) {
          if (checkInterrupted()) return;
          _onTrackPlayError(tr, e, st, skipItem);
          return;
        }
      }
    }

    if (checkInterrupted()) return;

    final replayGainType = settings.player.replayGainType.value;
    if (replayGainType.isAnyEnabled) {
      await _applyReplayGainForSelectable(item, replayGainType);
    }

    if (preparedConfig?.videoOptions == null) VideoController.inst.updateCurrentVideo(tr, returnEarly: false);

    // -- to fix a bug where [headset buttons/android next gesture] sometimes don't get detected.
    if (playWhenReady.value) onPlayRaw(attemptFixVolume: false);

    startCounterToAListen(pi);
  }

  @override
  FutureOr<void> ensureReplayGainVolumeUpdated(Playable? item, {VideoStreamsResult? streamsResult}) {
    final replayGainType = settings.player.replayGainType.value;
    if (replayGainType.isAnyEnabled) {
      return item?.execute<FutureOr<void>>(
        selectable: (finalItem) => _applyReplayGainForSelectable(finalItem, replayGainType),
        youtubeID: (finalItem) async {
          final replayGainType = settings.player.replayGainType.value;
          if (replayGainType.isAnyEnabled) {
            streamsResult ??= await YoutubeInfoController.video.fetchVideoStreamsCache(finalItem.id);
            final loudnessDb = streamsResult?.loudnessDBData?.loudnessDb;
            await _applyReplayGain(loudnessDb == null ? null : -loudnessDb.toDouble(), replayGainType);
          }
        },
      );
    }
  }

  FutureOr<void> _applyReplayGainForSelectable(Selectable item, ReplayGainType replayGainType) {
    return _applyReplayGain(item.track.toTrackExt().gainData?.gainToUse, replayGainType);
  }

  FutureOr<void> _applyReplayGain(double? gain, ReplayGainType replayGainType) {
    if (replayGainType.isLoudnessEnhancerEnabled) {
      return loudnessEnhancerExtended?.setTargetGainTrack(gain ?? 0.0);
    } else if (replayGainType.isVolumeEnabled) {
      final vol = gain == null ? null : ReplayGainData.convertGainToVolume(gain: gain);
      replayGainLinearVolumeMultiplierRx.value = vol ?? ReplayGainData.kDefaultFallbackVolume; // save in memory only
      // -- the volume was already applied to the player using the previous item multiplier, refresh it.
      refreshVolumeForReplayGain();
    }
    return null;
  }

  @override
  Future<PlayerConfig?> getPlayerConfigForItem(Q? item, AVPlayer player) async {
    // -- a different speed or skipped silence would never stay in sync with the party
    if (partyGate != null) return getDefaultPlayerConfig(null).copyWith(speed: 1.0, skipSilence: false);
    final isPerTrackAudioConfigOverriden = settings.player.isPerTrackAudioConfigOverriden.value;
    if (isPerTrackAudioConfigOverriden) return null;

    final key = item?.key;
    if (key == null) return null;

    final overrides = await Player.audioConfigs.get(key);
    if (overrides == null) return null;
    final config = overrides.resolve(getDefaultPlayerConfig(item));
    return supportsSkipSilence(item) ? config : config.copyWith(skipSilence: false);
  }

  Future<void> onItemPlayYoutubeIDSetQuality({
    required VideoStreamsResult? mainStreams,
    required VideoStream? stream,
    required File? cachedFile,
    required bool useCache,
    required String videoId,
    required NamidaVideo? videoItem,
  }) async {
    _nextSeekSetAudioCache = null;
    _nextSeekSetVideoCache = null;
    _freePlayerTemporarily();

    final wasAudioOnly = _isAudioOnlyPlayback;
    if (wasAudioOnly) settings.youtube.isAudioOnlyMode.save(false);

    currentVideoStream.value = stream;
    currentCachedVideo.value = null;

    final liveStreams = mainStreams ?? YoutubeInfoController.current.currentYTStreams.value;
    final isLiveNow = liveStreams?.info?.isLiveNow == true;
    if (isLiveNow && liveStreams != null) {
      // -- a dash live source adapts its quality by itself
      final liveHlsManifestUrl = liveStreams.hlsManifestUrl;
      final isPlayingLiveDash = _getPlayableLiveDashUrl(liveStreams) != null;
      if (!isPlayingLiveDash && liveHlsManifestUrl != null && stream != null) {
        final hlsUri = await _resolveLiveHlsUri(liveHlsManifestUrl, stream.height);
        await setSource(
          AudioVideoSource.file(''),
          index: currentIndex.value,
          item: currentItem.value,
          videoOptions: VideoSourceOptions(source: HlsSource(hlsUri), loop: false, videoOnly: true),
          keepOldVideoSource: false,
        );
      }
      if (_willPlayWhenReady) onPlayRaw();
      return;
    }

    if (useCache && cachedFile != null && await cachedFile.exists()) {
      currentCachedVideo.value = videoItem;
      await setVideoSource(source: AudioVideoSource.file(cachedFile.path), isFile: true);
    } else if (stream != null) {
      bool checkInterrupted() {
        final curr = currentItem.value;
        return !(curr is YoutubeID && curr.id == videoId);
      }

      await onPauseRaw();
      isFetchingInfo.value = true;

      mainStreams ??= await YoutubeInfoController.video.fetchVideoStreams(videoId, forceRequest: false) ?? YoutubeInfoController.current.currentYTStreams.value;
      if (checkInterrupted()) return;

      final bool expired = mainStreams?.hasExpired() ?? true;

      Future<void> setVideoLockCache(VideoStream stream, Duration positionToRestore) async {
        final url = stream.buildUrl();
        if (url == null) throw Exception('null url');

        final cachedAudioPath = currentCachedAudio.value?.file.path;
        final curritem = currentItem.value;

        UriSource? activeAudioSource;
        if (cachedAudioPath != null) {
          activeAudioSource = AudioVideoSource.file(
            cachedAudioPath,
            // tag: curritem is YoutubeID
            //     ? curritem.toMediaItem(
            //         videoId,
            //         _ytNotificationVideoInfo,
            //         _ytNotificationVideoThumbnail,
            //         currentIndex.value,
            //         currentQueue.value.length,
            //         currentItemDuration.value,
            //       )
            //     : null,
          );
        } else {
          AudioStream? audioStream = currentAudioStream.value;
          if (audioStream == null) {
            final streamRes = mainStreams?.audioStreams;
            if (streamRes != null) audioStream = YoutubeController.getPreferredAudioStream(streamRes);
          }
          if (audioStream != null) {
            final url = audioStream.buildUrl();
            if (url != null) {
              activeAudioSource = _buildLockCachingAudioSource(
                url,
                stream: audioStream,
                videoId: videoId,
                streamsResult: mainStreams,
              );
            }
          }
        }
        final videoOptions = VideoSourceOptions(
          source: _buildLockCachingVideoSource(
            url,
            stream: stream,
            videoId: videoId,
            streamsResult: mainStreams,
          ),
          loop: false,
          videoOnly: false,
        );
        // -- setting completely new source is needed as a workaround to internal source error
        //    where settings LockCachingVideoSource only throws source_not_found exception.
        // -- its not likely for activeAudioSource to be null but just in case
        activeAudioSource != null
            ? await setSource(
                activeAudioSource,
                index: currentIndex.value,
                item: curritem,
                initialPosition: positionToRestore,
                videoOptions: videoOptions,
                keepOldVideoSource: false,
                cachedAudioPath: cachedAudioPath,
              )
            : await setVideoSource(
                source: videoOptions.source,
              ).then((value) => positionToRestore > Duration.zero ? seek(positionToRestore) : null);

        refreshNotification();
      }

      if (!YoutubeInfoController.video.jsPreparedIfRequired) {
        await YoutubeInfoController.video.ensureJSPlayerInitialized();
        if (checkInterrupted()) return;
      }

      final positionToRestore = currentPositionMS.value.milliseconds;

      try {
        if (expired) throw Exception('expired streams');
        await setVideoLockCache(stream, positionToRestore);
      } catch (e) {
        // ==== if the url got outdated.
        final newStreams = await YoutubeInfoController.video.fetchVideoStreams(videoId);

        if (checkInterrupted()) return;
        if (newStreams != null) YoutubeInfoController.current.currentYTStreams.value = newStreams;
        VideoStream? sameStream = YoutubeController.matchVideoStreamOrSimilar(newStreams?.videoStreams, stream);
        if (sameStream == null && newStreams != null) {
          sameStream = YoutubeController.getPreferredStreamQuality(newStreams.videoStreams, preferIncludeWebm: false);
        }

        if (sameStream != null) {
          try {
            await setVideoLockCache(sameStream, positionToRestore);
          } catch (_) {}
        }
      }
      if (checkInterrupted()) return;
      isFetchingInfo.value = false;
    } else if (wasAudioOnly) {
      await setAudioOnlyPlayback(false);
    }

    if (_willPlayWhenReady) onPlayRaw();
  }

  /// returns whether the new source got set.
  Future<bool> onItemPlayYoutubeIDSetAudio({
    required VideoStreamsResult? mainStreams,
    required AudioStream? stream,
    required File? cachedFile,
    required bool useCache,
    required String videoId,
  }) async {
    _nextSeekSetAudioCache = null;
    _nextSeekSetVideoCache = null;
    _freePlayerTemporarily();

    currentAudioStream.value = stream;

    final cachedAudio = await stream?.getCachedFile(videoId);

    bool didSetSource = false;
    if (useCache && cachedAudio != null && await cachedAudio.exists()) {
      final positionToRestore = currentPositionMS.value.milliseconds;
      await setSource(
        AudioVideoSource.file(cachedAudio.path),
        index: currentIndex.value,
        item: currentItem.value,
        keepOldVideoSource: true,
        initialPosition: positionToRestore,
        cachedAudioPath: cachedAudio.path,
      );
      refreshNotification();
      didSetSource = true;
    } else if (stream != null) {
      bool checkInterrupted() {
        final curr = currentItem.value;
        return !(curr is YoutubeID && curr.id == videoId);
      }

      await super.onPauseRaw();
      isFetchingInfo.value = true;

      mainStreams ??= await YoutubeInfoController.video.fetchVideoStreams(videoId, forceRequest: false) ?? YoutubeInfoController.current.currentYTStreams.value;
      if (checkInterrupted()) return false;

      final bool expired = mainStreams?.hasExpired() ?? true;

      Future<void> setAudioLockCache(AudioStream stream, Duration positionToRestore) async {
        final url = stream.buildUrl();
        if (url == null) throw Exception('null url');
        await setSource(
          _buildLockCachingAudioSource(
            url,
            stream: stream,
            videoId: videoId,
            streamsResult: mainStreams,
          ),
          index: currentIndex.value,
          initialPosition: positionToRestore,
          item: currentItem.value,
          keepOldVideoSource: true,
        );
        refreshNotification();
      }

      if (!YoutubeInfoController.video.jsPreparedIfRequired) {
        await YoutubeInfoController.video.ensureJSPlayerInitialized();
        if (checkInterrupted()) return false;
      }

      final positionToRestore = currentPositionMS.value.milliseconds;

      try {
        if (expired) throw Exception('expired streams');
        await setAudioLockCache(stream, positionToRestore);
        didSetSource = true;
      } catch (_) {
        // ==== if the url got outdated.
        final newStreams = await YoutubeInfoController.video.fetchVideoStreams(videoId);

        if (checkInterrupted()) return false;
        if (newStreams != null) YoutubeInfoController.current.currentYTStreams.value = newStreams;
        final sameStream = YoutubeController.matchAudioStreamOrSimilar(newStreams?.audioStreams, stream) ?? YoutubeController.getPreferredAudioStream(newStreams?.audioStreams);

        if (sameStream != null) {
          try {
            await setAudioLockCache(sameStream, positionToRestore);
            didSetSource = true;
          } catch (_) {}
        }
      }
      if (checkInterrupted()) return false;
      isFetchingInfo.value = false;
    }

    if (_willPlayWhenReady) onPlayRaw();
    return didSetSource;
  }

  _NextSeekCachedFileData? _nextSeekSetAudioCache;
  _NextSeekCachedFileData? _nextSeekSetVideoCache;

  Future<void> tryGenerateWaveform(YoutubeID? video) async {
    if (video != null && !settings.youtube.youtubeStyleMiniplayer.value) {
      final audioPath = currentCachedAudio.value?.file.path ?? _nextSeekSetAudioCache?.getFileIfPlaying(video.id)?.path;
      final dur = currentItemDuration.value;
      if (audioPath != null && dur != null) {
        return WaveformController.inst.generateWaveform(
          path: audioPath,
          duration: dur,
          stillPlaying: (path) => video == currentItem.value,
        );
      }
    }
  }

  /// Sets [_nextSeekSetVideoCache] to properly update video source on next seek and calls [_onAudioCacheAddPendingInfo] to add info.
  Future<void> _onVideoFirstCacheDone(String videoId, File videoCacheFile, VideoStream videoStream, VideoStreamInfo? videoInfo) async {
    final curr = currentItem.value;
    if (curr is YoutubeID && curr.id == videoId) {
      _nextSeekSetVideoCache = _NextSeekCachedFileData(videoId: videoId, cacheFile: videoCacheFile);
    }

    return _onVideoCacheAddPendingInfo(videoId, videoStream, videoInfo);
  }

  /// Adds video info of the recently cached video.
  /// Usually videos are added automatically on restart but this keeps things up-to-date.
  Future<void> _onVideoCacheAddPendingInfo(String videoId, VideoStream videoStream, VideoStreamInfo? videoInfo) async {
    final maybeCached = await videoStream.getCachedFile(videoId);
    if (maybeCached != null) {
      VideoController.inst.addYTVideoToCacheMap(
        videoId,
        NamidaVideo(
          path: maybeCached.path,
          ytID: videoId,
          height: videoStream.height,
          width: videoStream.width,
          sizeInBytes: videoStream.sizeInBytes,
          frameratePrecise: videoStream.fps.toDouble(),
          creationTimeMS: (videoInfo?.publishedAt.accurateDate ?? videoInfo?.publishDate.accurateDate)?.millisecondsSinceEpoch ?? 0,
          durationMS: videoStream.duration?.inMilliseconds ?? 0,
          bitrate: videoStream.bitrate,
        ),
      );
    }
  }

  /// Sets [_nextSeekSetAudioCache] to properly update audio source on next seek and calls [_onVideoCacheAddPendingInfo] to add info.
  Future<void> _onAudioFirstCacheDone(String videoId, File audioCacheFile, AudioStream audioStream, VideoStreamInfo? videoInfo) async {
    final curr = currentItem.value;
    if (curr is YoutubeID && curr.id == videoId) {
      _nextSeekSetAudioCache = _NextSeekCachedFileData(videoId: videoId, cacheFile: audioCacheFile);
    }
    return _onAudioCacheAddPendingInfo(videoId, audioCacheFile, audioStream, videoInfo);
  }

  /// Adds audio info of the recently cached audio.
  /// Usually audios are obtained when needed but this keeps things up-to-date.
  Future<void> _onAudioCacheAddPendingInfo(String videoId, File audioCacheFile, AudioStream audioStream, VideoStreamInfo? videoInfo) async {
    AudioCacheDetails? cachedAudioDetails;

    final curr = currentItem.value;
    if (curr is YoutubeID && curr.id == videoId) {
      cachedAudioDetails = currentCachedAudio.value;
      // -- generating waveform if needed & if still playing
      if (!settings.youtube.youtubeStyleMiniplayer.value) {
        final dur = audioStream.duration ?? videoInfo?.durSeconds?.seconds;
        if (dur != null) {
          WaveformController.inst.generateWaveform(
            path: audioCacheFile.path,
            duration: dur,
            stillPlaying: (path) {
              final curr = currentItem.value;
              return curr is YoutubeID && curr.id == videoId;
            },
          );
        }
      }
    }

    final prevAudioBitrate = audioStream.bitrate != 0 ? audioStream.bitrate : cachedAudioDetails?.bitrate;
    final prevAudioLangCode = audioStream.audioTrack?.langCode ?? cachedAudioDetails?.langaugeCode;
    final prevAudioLangName = audioStream.audioTrack?.displayName ?? cachedAudioDetails?.langaugeName;

    // -- Adding recently cached audio to cache map, to be displayed on cards.
    AudioCacheController.inst.removeFromCacheMap(videoId, audioCacheFile.path); // removing previous same entries
    AudioCacheController.inst.addToCacheMap(
      videoId,
      AudioCacheDetails(
        youtubeId: videoId,
        file: audioCacheFile,
        bitrate: prevAudioBitrate,
        langaugeCode: prevAudioLangCode,
        langaugeName: prevAudioLangName,
      ),
    );

    // -- Writing metadata too
    // -- x (currently disabled, no need as to avoid issues, and downloading will already write tags)
    // final meta = await YTUtils.getMetadataInitialMap(videoId, null, null, prevAudioStream, prevVideoInfo, null, null, null, null);
    // await YTUtils.writeAudioMetadata(
    //   videoId: videoId,
    //   audioFile: audioCacheFile,
    //   thumbnailFile: null,
    //   tagsMap: meta,
    // );
  }

  VideoStreamInfo? _ytNotificationVideoInfo;
  File? _ytNotificationVideoThumbnail;

  /// Shows error if [marked] failed & saved as pending.
  void _onVideoMarkWatchResultError(YTMarkVideoWatchedResult marked) {
    if (marked == YTMarkVideoWatchedResult.failedAddedAsPending) {
      snackyy(message: 'Failed to mark video as watched, will retry later.', top: false, isError: true);
    }
  }

  void _markWatchedIfStreamsValid(String videoId, VideoStreamsResult? streamsResult) {
    if (streamsResult != null && (streamsResult.audioStreams.isNotEmpty || streamsResult.mixedStreams.isNotEmpty)) {
      YoutubeInfoController.history.markVideoWatched(videoId: videoId, streamResult: streamsResult).then(_onVideoMarkWatchResultError);
    }
  }

  Future<_YTNetworkSourceResult?> _resolveYTNetworkSources({
    required YoutubeID item,
    required VideoStreamsResult? streamsResult,
    required AudioCacheDetails? cachedAudio,
    required NamidaVideo? cachedVideo,
    bool showErrors = true,
  }) async {
    final forceRequest = streamsResult == null || streamsResult.hasExpired();
    if (forceRequest) {
      streamsResult = await YoutubeInfoController.video.fetchVideoStreams(item.id).catchError((e) {
        if (showErrors) snackyy(message: 'Error getting streams: $e', top: false, isError: true);
        return null;
      });
    }

    if (streamsResult == null) return null;

    final audiostreams = streamsResult.audioStreams;
    final videoStreams = streamsResult.videoStreams;
    final mixedStreams = streamsResult.mixedStreams;

    UriSource? finalAudioSource;
    VideoSourceOptions? videoSourceOptions;
    AudioStream? audioStream;
    VideoStream? videoStream;
    bool isAudioFromCache = false;
    AudioVideoSource? finalVideoSource;

    final isLiveNow = streamsResult.info?.isLiveNow == true;

    bool useMixedStream = false;
    if (!isLiveNow && audiostreams.isEmpty) {
      if (mixedStreams.isEmpty) {
        if (showErrors) {
          final playabilty = streamsResult.playability;
          final extraReasons = [playabilty.reason, ...?playabilty.messages].whereType<String>();
          final extraReasonsText = extraReasons.isEmpty ? '' : ' | ${extraReasons.join(' | ')}';
          snackyy(
            title: lang.error,
            message: 'Empty audio streams. playabilty: `${playabilty.status.name}`$extraReasonsText',
            top: false,
            isError: true,
          );
        }
        return null;
      } else {
        useMixedStream = true;
      }
    }

    if (useMixedStream) {
      UriSource? finalMixedSource;
      final prefferedMixedStream = YoutubeController.getPreferredStreamQuality(mixedStreams, preferIncludeWebm: false);
      videoStream = prefferedMixedStream;
      if (prefferedMixedStream != null) {
        final mixedUri = prefferedMixedStream.buildUrl();
        if (mixedUri != null) {
          finalMixedSource = AudioVideoSource.uri(mixedUri); // -- this is not an hls nor dash
        }
      }
      if (finalMixedSource != null) {
        finalAudioSource = AudioVideoSource.file('');
        videoSourceOptions = VideoSourceOptions(source: finalMixedSource, loop: false, videoOnly: true);
      } else {
        if (showErrors) snackyy(title: lang.error, message: 'Failed to get mixed source', top: false, isError: true);
        return null;
      }
    } else if (isLiveNow) {
      UriSource? finalLiveSource;
      final hlsManifestUrl = streamsResult.hlsManifestUrl;
      final dashManifestUrl = _getPlayableLiveDashUrl(streamsResult);
      if (dashManifestUrl != null) {
        finalLiveSource = DashSource(Uri.parse(dashManifestUrl));
      } else if (hlsManifestUrl != null) {
        final preferredStream = YoutubeController.getPreferredStreamQuality(videoStreams, preferIncludeWebm: false);
        videoStream = preferredStream;
        final hlsUri = await _resolveLiveHlsUri(hlsManifestUrl, preferredStream?.height);
        finalLiveSource = HlsSource(hlsUri);
      }
      if (finalLiveSource == null) {
        // -- fallback for clients without manifests
        final prefferedMixedStream = YoutubeController.getPreferredStreamQuality(mixedStreams, preferIncludeWebm: false);
        videoStream = prefferedMixedStream;
        if (prefferedMixedStream != null) {
          final mixedUri = prefferedMixedStream.buildUrl();
          if (mixedUri != null) {
            finalLiveSource = AudioVideoSource.uri(mixedUri); // -- this is not an hls nor dash
          }
        }
      }
      if (finalLiveSource != null) {
        finalAudioSource = AudioVideoSource.file('');
        videoSourceOptions = VideoSourceOptions(source: finalLiveSource, loop: false, videoOnly: true);
      } else {
        if (showErrors) snackyy(title: lang.error, message: 'Failed to set hls or dash source for live stream', top: false, isError: true);
        return null;
      }
    } else {
      isAudioFromCache = cachedAudio != null;

      // -- setting audio
      final prefferedAudioStream = YoutubeController.getPreferredAudioStream(audiostreams);
      bool isAudioStreamRequiredBetterThanCachedSet = cachedAudio == null
          ? true
          : prefferedAudioStream == null
          ? false
          : _allowSwitchingVideoStreamIfCachedPlaying
          ? prefferedAudioStream.bitrate > (cachedAudio.bitrate ?? 0)
          : false;
      if (isAudioStreamRequiredBetterThanCachedSet) {
        audioStream = prefferedAudioStream;
        if (prefferedAudioStream != null) {
          final audioUri = prefferedAudioStream.buildUrl();
          if (audioUri != null) {
            finalAudioSource = _buildLockCachingAudioSource(
              audioUri,
              stream: prefferedAudioStream,
              videoId: item.id,
              streamsResult: streamsResult,
            );
          }
        }
      }

      // -- setting video
      if (!_isAudioOnlyPlayback &&
          videoStreams.isNotEmpty &&
          ConnectivityController.inst.dataSaverMode.canFetchNetworkVideoStreamShortContent(await YoutubeInfoController.utils.isShortContent(item.id))) {
        if (cachedVideo != null ? _allowSwitchingVideoStreamIfCachedPlaying : true) {
          final prefferedVideoStream = YoutubeController.getPreferredStreamQuality(videoStreams, preferIncludeWebm: false);
          bool isVideoStreamRequiredBetterThanCachedSet = cachedVideo == null
              ? true
              : prefferedVideoStream == null
              ? false
              : _allowSwitchingVideoStreamIfCachedPlaying
              ? prefferedVideoStream.width > cachedVideo.width
              : false;
          if (isVideoStreamRequiredBetterThanCachedSet) {
            videoStream = prefferedVideoStream;
            if (prefferedVideoStream != null) {
              final videoUri = prefferedVideoStream.buildUrl();
              if (videoUri != null) {
                finalVideoSource = _buildLockCachingVideoSource(
                  videoUri,
                  stream: prefferedVideoStream,
                  videoId: item.id,
                  streamsResult: streamsResult,
                );
              }
            }
          }
        }
      }

      if (finalAudioSource == null && finalVideoSource == null) {
        // -- a picked stream without source has no usable url, otherwise cache is already best quality
        if (audioStream != null && showErrors) snackyy(title: lang.error, message: 'Failed to get audio source', top: false, isError: true);
        return null;
      }

      finalAudioSource ??= cachedAudio != null ? AudioVideoSource.file(cachedAudio.file.path) : null;
      finalVideoSource ??= cachedVideo != null && !_isAudioOnlyPlayback ? AudioVideoSource.file(cachedVideo.path) : null;

      if (finalVideoSource != null) {
        videoSourceOptions = VideoSourceOptions(source: finalVideoSource, loop: false, videoOnly: false);
      }
    }

    if (finalAudioSource == null) {
      if (showErrors) snackyy(title: lang.error, message: 'Failed to get audio source', top: false, isError: true);
      return null;
    }

    return _YTNetworkSourceResult(
      finalAudioSource: finalAudioSource,
      videoSourceOptions: videoSourceOptions,
      audioStream: audioStream,
      videoStream: videoStream,
      streamsResult: streamsResult,
      updatedInfo: streamsResult.info,
      isAudioFromCache: isAudioFromCache,
    );
  }

  /// mpv's dash demuxer crashes on youtube live manifests. a client offering both has its hls refused after a few segments.
  String? _getPlayableLiveDashUrl(VideoStreamsResult streamsResult) {
    if (currentPlayer is CustomMPVPlayer) return null;
    return streamsResult.dashManifestUrl;
  }

  ({String masterUrl, HlsMasterPlaylist master})? _latestLiveHlsMaster;

  /// a local master with one quality, every quality's playlist lists the whole dvr window and players would load them all.
  Future<Uri> _resolveLiveHlsUri(String masterUrl, int? preferredHeight) async {
    final latest = _latestLiveHlsMaster;
    HlsMasterPlaylist? master = latest != null && latest.masterUrl == masterUrl ? latest.master : null;
    if (master == null) {
      master = await YoutubeInfoController.video.fetchHlsMasterPlaylist(masterUrl);
      if (master != null) _latestLiveHlsMaster = (masterUrl: masterUrl, master: master);
    }
    final variants = master?.variants;
    if (master == null || variants == null || variants.isEmpty) return Uri.parse(masterUrl);

    HlsVariant? largestFitting;
    HlsVariant smallest = variants.first;
    for (final variant in variants) {
      if (variant.height < smallest.height) smallest = variant;
      final fitsPreferred = preferredHeight == null || variant.height <= preferredHeight;
      if (!fitsPreferred) continue;
      final current = largestFitting;
      final isBetter = current == null || variant.height > current.height || (variant.height == current.height && variant.bandwidth > current.bandwidth);
      if (isBetter) largestFitting = variant;
    }
    final picked = largestFitting ?? smallest;
    final masterText = master.buildSingleVariantMaster(picked);
    // -- players read it once on open, so the next live item can overwrite it while this one plays
    final masterFile = File(FileParts.joinPath(Directory.systemTemp.path, 'namida_live_stream.m3u8'));
    try {
      await masterFile.writeAsString(masterText);
    } catch (_) {
      return Uri.parse(masterUrl);
    }
    return Uri.file(masterFile.path);
  }

  Future<_ItemPrepareConfigYoutubeID<Q, UriSource>?> _itemToPrepareConfigYoutubeID(
    Q pi,
    YoutubeID item,
    int index, {
    VideoStreamsResult? streamsResult,
  }) async {
    if (item.id.isDummyVideoId) return null;

    streamsResult ??= await YoutubeInfoController.video.fetchVideoStreamsCache(item.id);

    Duration? duration = streamsResult?.audioStreams.firstOrNull?.duration;
    VideoStreamInfo? ytNotificationVideoInfo = streamsResult?.info;
    File? ytNotificationVideoThumbnail = await item.getThumbnail(temp: false);

    final allCachedVideos = await VideoController.inst.getNVFromIDSorted(item.id);
    final cachedVideo = await allCachedVideos.firstWhereEffAsync((e) => File(e.path).exists());
    final cachedAudioRaw = await AudioCacheController.inst.getCachedAudioForId(item.id);

    AudioCacheDetails? cachedAudioDetails;
    if (cachedAudioRaw != null) {
      cachedAudioDetails = AudioCacheDetails(
        youtubeId: item.id,
        bitrate: cachedAudioRaw.bitrate,
        langaugeCode: cachedAudioRaw.langaugeCode,
        langaugeName: cachedAudioRaw.langaugeName,
        file: cachedAudioRaw.file,
      );
    }

    final canPlayAudioOnlyFromCache = _getCanPlayAudioOnlyFromCache();

    bool okaySetFromCache() => cachedAudioDetails != null && (canPlayAudioOnlyFromCache || cachedVideo != null);

    UriSource? finalAudioSource;
    VideoSourceOptions? videoSourceOptions;
    AudioStream? audioStream;
    VideoStream? videoStream;
    bool isAudioFromCache = false;
    bool isVideoFile = false;
    String? cachedAudioPath;
    Completer<_YTNetworkSourceResult?>? upgradeCompleter;

    bool buildCacheSource() {
      if (cachedAudioRaw != null && cachedVideo != null && !_isAudioOnlyPlayback) {
        finalAudioSource = AudioVideoSource.file(cachedAudioRaw.file.path);
        videoSourceOptions = VideoSourceOptions(source: AudioVideoSource.file(cachedVideo.path), loop: false, videoOnly: false);
        isAudioFromCache = true;
        isVideoFile = true;
        cachedAudioPath = cachedAudioRaw.file.path;
        return true;
      } else if (cachedAudioRaw != null && canPlayAudioOnlyFromCache) {
        finalAudioSource = AudioVideoSource.file(cachedAudioRaw.file.path);
        isAudioFromCache = true;
        isVideoFile = true;
        cachedAudioPath = cachedAudioRaw.file.path;
        return true;
      }
      return false;
    }

    Duration? initialPosition = await _getItemInitialPosition(pi, duration);

    _ItemPrepareConfigYoutubeID<Q, UriSource>? buildConfig({bool shouldReprepare = false}) => finalAudioSource == null
        ? null
        : _ItemPrepareConfigYoutubeID(
            finalAudioSource!,
            index: index,
            initialPosition: initialPosition,
            audioTrackId: null,
            videoOptions: videoSourceOptions,
            audioStream: audioStream,
            videoStream: videoStream,
            cachedAudio: cachedAudioDetails,
            cachedVideo: cachedVideo,
            allCachedVideos: allCachedVideos,
            isAudioFromCache: isAudioFromCache,
            streamsResult: streamsResult,
            ytNotificationVideoInfo: ytNotificationVideoInfo,
            ytNotificationVideoThumbnail: ytNotificationVideoThumbnail,
            resolvedDuration: duration,
            upgradeCompleter: upgradeCompleter,
            item: pi,
            isVideoFile: isVideoFile,
            cachedAudioPath: cachedAudioPath,
            shouldReprepare: shouldReprepare,
          );

    if (ConnectivityController.inst.hasConnection && okaySetFromCache()) {
      // -- play cache, and also fetch streams in background for potential upgrade
      buildCacheSource();
      upgradeCompleter = Completer<_YTNetworkSourceResult?>();
      _resolveYTNetworkSources(
        item: item,
        streamsResult: streamsResult,
        cachedAudio: cachedAudioDetails,
        cachedVideo: cachedVideo,
        showErrors: false, // already playing from cache
      ).then(upgradeCompleter.complete).catchError((_) => upgradeCompleter!.complete(null));
      return buildConfig();
    }

    if (ConnectivityController.inst.hasConnection) {
      // -- no cache available, wait for network fetch
      final resolved = await _resolveYTNetworkSources(
        item: item,
        streamsResult: streamsResult,
        cachedAudio: cachedAudioDetails,
        cachedVideo: cachedVideo,
        showErrors: true,
      );

      if (resolved == null) return buildConfig(shouldReprepare: true);
      finalAudioSource = resolved.finalAudioSource;
      videoSourceOptions = resolved.videoSourceOptions;
      audioStream = resolved.audioStream;
      videoStream = resolved.videoStream;
      isAudioFromCache = resolved.isAudioFromCache;
      streamsResult = resolved.streamsResult;
      if (resolved.updatedInfo != null) ytNotificationVideoInfo = resolved.updatedInfo;
      duration ??= resolved.streamsResult.audioStreams.firstOrNull?.duration;
      initialPosition = await _getItemInitialPosition(pi, duration) ?? initialPosition;
      return buildConfig();
    }

    // -- no connection. last option is cache
    if (!buildCacheSource()) return buildConfig(shouldReprepare: true);

    return buildConfig();
  }

  Future<void> tryAddingMixPlaylist(String videoId) async {
    if (!settings.youtube.autoStartRadio.value) return;

    if (currentQueue.length == 1) {
      bool checkInterrupted() {
        final currItem = currentItem.value;
        return currItem is! YoutubeID || currItem.id != videoId;
      }

      if (checkInterrupted()) return;

      final mixPlaylist = await YoutubeInfoController.playlist.getMixPlaylist(
        videoId: videoId,
        includeFirstVideo: false,
        userPersonalized: settings.youtube.personalizedMixPlaylists.value,
        details: ExecuteDetails.kForceRequest,
      );

      if (checkInterrupted()) return;

      final playlistId = mixPlaylist?.mixId;
      final playlistIdWrapper = playlistId == null ? null : PlaylistID(id: playlistId);
      final items = mixPlaylist?.items;
      if (items != null && items.isNotEmpty) {
        final itemsMapped = (items.firstOrNull?.id == videoId ? items.skip(1) : items).map(
          (e) => YoutubeID(id: e.id, playlistID: playlistIdWrapper) as Q,
        );
        addToQueue(itemsMapped);
      }
    }
  }

  /// Usually we would force it to true, but now we limit it to only if there is no connection.
  /// So that if audio only is cached, it better wait to fetch and set video, to avoid pausing ~1s after playing.
  bool _getCanPlayAudioOnlyFromCache() => _isAudioOnlyPlayback || !ConnectivityController.inst.hasConnection;

  Future<void> onItemPlayYoutubeID(
    Q pi,
    YoutubeID item,
    int index,
    Function skipItem, {
    required ItemPreparedPlayerInfo<Q>? preparedItemInfo,
    required Duration? requestedStartPosition,
    VideoStreamsResult? refetchedStreams,
  }) async {
    WaveformController.inst.resetWaveform();
    Lyrics.inst.resetLyrics(hide: false);
    VideoController.inst.currentVideoConfig.resetAll();
    YoutubeInfoController.current.resetAll();
    SponsorBlockController.inst.clearSegmentsIfVideoIsDifferent(item.id);

    currentVideoStream.value = null;
    currentAudioStream.value = null;
    currentCachedVideo.value = null;
    currentCachedAudio.value = null;
    _isCurrentAudioFromCache = false;
    isFetchingInfo.value = false;
    _nextSeekSetAudioCache = null;
    _nextSeekSetVideoCache = null;
    YoutubeInfoController.current.onVideoPageReset?.call();

    if (item.id.isDummyVideoId) {
      if (_willPlayWhenReady) skipItem();
      return;
    }

    Duration? duration;

    bool checkInterrupted({bool refreshNoti = true}) {
      final curr = currentItem.value;
      if (curr is YoutubeID && item.id == curr.id) {
        if (duration != null) {
          final refresh = _currentItemDuration.value == null && refreshNoti;
          _currentItemDuration.value = duration;
          if (refresh) {
            refreshNotification(pi, (index, ql, isFavourite) => item.toMediaItem(item.id, _ytNotificationVideoInfo, _ytNotificationVideoThumbnail, index, ql, duration, isFavourite));
          }
        }
        return false;
      } else {
        return true;
      }
    }

    void onInfoOrThumbObtained({VideoStreamInfo? info, File? thumbnail}) {
      if (checkInterrupted(refreshNoti: false)) return;
      if (info != null) _ytNotificationVideoInfo = info; // we assign cuz later some functions can depend on this
      if (thumbnail != null) _ytNotificationVideoThumbnail = thumbnail;
      refreshNotification(pi, (index, ql, isFavourite) => item.toMediaItem(item.id, _ytNotificationVideoInfo, _ytNotificationVideoThumbnail, index, ql, duration, isFavourite));
    }

    final hadCachedVideoPageCompleter = Completer<bool>()..complete(YoutubeInfoController.current.updateVideoPageCache(item.id));
    final hadCachedCommentsCompleter = Completer<bool>()..complete(YoutubeInfoController.current.updateCurrentCommentsCache(item.id));

    Future<void> updateImpInitialStuffFromConfig(_ItemPrepareConfigYoutubeID<Q, UriSource>? config) async {
      duration = config?.resolvedDuration;
      _ytNotificationVideoInfo = config?.ytNotificationVideoInfo;
      _ytNotificationVideoThumbnail = config?.ytNotificationVideoThumbnail;

      // -- we no longer check if any of these 2 is not null, cuz info like index & queue length needs to be updated asap
      onInfoOrThumbObtained(info: _ytNotificationVideoInfo, thumbnail: _ytNotificationVideoThumbnail);

      if (_ytNotificationVideoThumbnail == null) {
        // -- assign low res thumbnail temporarily until full res is fetched
        final tempThumb = await item.getThumbnail(temp: true);
        if (tempThumb != null) onInfoOrThumbObtained(thumbnail: tempThumb);

        ThumbnailManager.inst.getYoutubeThumbnailAndCache(id: item.id, type: ThumbnailType.video).then((thumbFile) async {
          thumbFile ??= await item.getThumbnail(temp: true);
          if (thumbFile != null) onInfoOrThumbObtained(thumbnail: thumbFile);
        });
      }
    }

    ItemPrepareConfig<Q, UriSource>? preparedConfig = preparedItemInfo?.config;

    if (preparedConfig is _ItemPrepareConfigYoutubeID<Q, UriSource>?) {
      updateImpInitialStuffFromConfig(preparedConfig);
    }

    final canPlayAudioOnlyFromCache = _getCanPlayAudioOnlyFromCache();

    if (preparedConfig is! _ItemPrepareConfigYoutubeID<Q, UriSource> ||
        preparedConfig.item != pi ||
        preparedConfig.shouldReprepare ||
        (preparedConfig.streamsResult?.hasExpired() == true)) {
      isFetchingInfo.value = true;
      preparedConfig = await _itemToPrepareConfigYoutubeID(pi, item, index, streamsResult: refetchedStreams);
      if (checkInterrupted()) return;
      updateImpInitialStuffFromConfig(preparedConfig);
    }

    final config = preparedConfig as _ItemPrepareConfigYoutubeID<Q, UriSource>?;

    if (config?.upgradeCompleter == null) isFetchingInfo.value = false;

    videoPlayerInfo.value = null;

    YoutubeInfoController.current.currentYTStreams.value = config?.streamsResult;
    YoutubeInfoController.current.currentCachedQualities.value = config?.allCachedVideos ?? [];
    currentAudioStream.value = config?.audioStream;
    currentVideoStream.value = config?.videoStream;
    currentCachedAudio.value = config?.cachedAudio;
    currentCachedVideo.value = config?.cachedVideo;
    _isCurrentAudioFromCache = config?.isAudioFromCache ?? false;

    // -- for displaying proper audio info. can also mark stream as selected but thats not too bad
    final cachedAudioBitrate = config?.cachedAudio?.bitrate;
    if (currentAudioStream.value == null && cachedAudioBitrate != null) {
      currentAudioStream.value = config?.streamsResult?.audioStreams.firstWhereEff((a) => a.bitrate == cachedAudioBitrate);
    }

    ensureReplayGainVolumeUpdated(item, streamsResult: config?.streamsResult);

    final bool okaySetFromCache = config?.cachedAudio != null && (canPlayAudioOnlyFromCache || config?.cachedVideo != null);

    bool generatedWaveform = false;
    void generateWaveform() {
      if (!generatedWaveform && !settings.youtube.youtubeStyleMiniplayer.value) {
        final audioDetails = config?.cachedAudio;
        final dur = config?.resolvedDuration;
        if (audioDetails != null && dur != null) {
          generatedWaveform = true;
          WaveformController.inst.generateWaveform(
            path: audioDetails.file.path,
            duration: dur,
            stillPlaying: (path) {
              final curr = currentItem.value;
              return curr is YoutubeID && curr.id == item.id;
            },
          );
        }
      }
    }

    Lyrics.inst.updateLyrics(pi).ignoreError();
    Subtitles.inst.onItemChange(pi).ignoreError();
    generateWaveform();

    Future<void> fetchFullVideoPage() async {
      final hadCachedVideoPage = await hadCachedVideoPageCompleter.future;
      final hadCachedComments = await hadCachedCommentsCompleter.future;

      if (checkInterrupted(refreshNoti: false)) return;
      final requestPage = !hadCachedVideoPage;
      final requestComments = settings.youtube.preferNewComments.value ? true : !hadCachedComments;
      await YoutubeInfoController.current.updateVideoPage(
        item.id,
        requestPage: requestPage,
        requestComments: requestComments,
      );
    }

    bool heyIhandledPlaying = false;
    Future<void> plsplsplsPlay({required bool wasPlayingFromCache}) async {
      playWhenReady.value ? onPlayRaw(attemptFixVolume: false) : onPauseRaw();
      heyIhandledPlaying = true;

      if (!wasPlayingFromCache) {
        startCounterToAListen(pi);
        if (settings.youtube.sponsorBlockSettings.value.enabled) {
          SponsorBlockController.inst.updateSegments(item.id);
        }
      }
    }

    if (checkInterrupted()) return;

    // if (!YoutubeInfoController.video.jsPreparedIfRequired) await YoutubeInfoController.video.ensureJSPlayerInitialized();
    // if (checkInterrupted()) return;

    try {
      if (config == null) {
        throw const _NoPreparedConfigException('Failed to fetch required item info');
      }

      duration = await setSource(
        config.source,
        item: pi,
        index: index,
        initialPosition: requestedStartPosition ?? config.initialPosition,
        initialPositionFallback: (duration) => _getItemInitialPosition(pi, duration),
        videoOptions: config.videoOptions,
        keepOldVideoSource: false,
        isVideoFile: config.isVideoFile,
        cachedAudioPath: config.cachedAudioPath,
      );
      if (checkInterrupted()) return;

      await plsplsplsPlay(wasPlayingFromCache: false);

      if (config.upgradeCompleter != null) {
        final upgrade = await config.upgradeCompleter!.future;
        isFetchingInfo.value = false;
        if (checkInterrupted()) return;

        if (upgrade != null) {
          onInfoOrThumbObtained(info: upgrade.updatedInfo);
          YoutubeInfoController.current.currentYTStreams.value = upgrade.streamsResult;
          currentAudioStream.value = upgrade.audioStream;
          currentVideoStream.value = upgrade.videoStream;
          _isCurrentAudioFromCache = upgrade.isAudioFromCache;
          ensureReplayGainVolumeUpdated(item, streamsResult: upgrade.streamsResult);

          // if (!YoutubeInfoController.video.jsPreparedIfRequired) await YoutubeInfoController.video.ensureJSPlayerInitialized();
          // if (checkInterrupted()) return;

          try {
            heyIhandledPlaying = false;
            duration = await setSource(
              upgrade.finalAudioSource,
              item: pi,
              index: index,
              initialPosition: currentPositionMS.value.milliseconds,
              initialPositionFallback: (duration) => _getItemInitialPosition(pi, duration),
              videoOptions: upgrade.videoSourceOptions,
              keepOldVideoSource: false,
              isVideoFile: false,
            );
            if (checkInterrupted()) return;
          } catch (e, st) {
            heyIhandledPlaying = true; // keep cache playback going since upgrade failed
            logger.error('Error upgrading YT stream, keeping cache playback', e: e, st: st);
          }
          _markWatchedIfStreamsValid(item.id, upgrade.streamsResult);
        } else {
          _markWatchedIfStreamsValid(item.id, config.streamsResult);
        }
        fetchFullVideoPage();
      } else {
        _markWatchedIfStreamsValid(item.id, config.streamsResult);
        if (ConnectivityController.inst.hasConnection) fetchFullVideoPage();
      }
    } catch (e, st) {
      isFetchingInfo.value = false;
      if (checkInterrupted()) return;
      if (!okaySetFromCache) {
        // -- the urls can stop working after they were fetched
        final canRetry = config != null && refetchedStreams == null;
        if (canRetry) {
          final newStreams = await YoutubeInfoController.video.fetchVideoStreams(item.id).catchError((_) => null);
          if (checkInterrupted()) return;
          if (newStreams != null) {
            return onItemPlayYoutubeID(
              pi,
              item,
              index,
              skipItem,
              preparedItemInfo: null,
              requestedStartPosition: requestedStartPosition ?? config.initialPosition,
              refetchedStreams: newStreams,
            );
          }
        }

        void onPlayError({required bool skipAfterCountdown}) {
          if (item == currentItem.value) {
            final hasConnection = ConnectivityController.inst.hasConnection;
            bool shouldLogError = true;
            String reasonMsg = '$e';
            if (e is _NoPreparedConfigException) {
              if (!hasConnection) {
                shouldLogError = false;
                reasonMsg = lang.noNetworkAvailableToFetchData;
              }
            }
            if (skipAfterCountdown) {
              _pauseAndSkipYTAfterCountdown(reasonMsg);
            } else {
              snackyy(
                title: 'Error playing video',
                message: 'Reason: $reasonMsg',
                top: false,
                isError: true,
              );
            }

            if (shouldLogError) {
              logger.error('Error playing video (hasConnection: $hasConnection)', e: e, st: st);
            }
          }
        }

        final playedFromCacheDetails = await _trySetYTVideoWithoutConnection(
          item: item,
          checkInterrupted: checkInterrupted,
          index: index,
          canPlayAudioOnly: true, // we are desperate here
          disableVideo: _isAudioOnlyPlayback,
          whatToAwait: null,
          // whatToAwait: playerStoppingSeikoo?.future,
          positionToRestore: requestedStartPosition ?? config?.initialPosition,
          initialPositionFallback: (duration) => _getItemInitialPosition(pi, duration),
        );
        _isCurrentAudioFromCache = playedFromCacheDetails.audio != null;
        duration ??= playedFromCacheDetails.duration;
        if (checkInterrupted()) return; // this also refreshes currentDuration
        currentCachedAudio.value = playedFromCacheDetails.audio;
        currentCachedVideo.value = playedFromCacheDetails.video;
        generateWaveform();
        if (playedFromCacheDetails.audio == null) {
          onPlayError(skipAfterCountdown: _willPlayWhenReady);
          return;
        }
        if (ConnectivityController.inst.hasConnection) fetchFullVideoPage();
      }
    }

    if (checkInterrupted()) return;
    if (!heyIhandledPlaying) {
      // -- possible after: cache-retry success, or upgrade setSource success
      await plsplsplsPlay(wasPlayingFromCache: config?.upgradeCompleter != null);
    }
  }

  Future<void> recheckCachedVideos(String videoId) async {
    final current = currentItem.value;
    if (current is! YoutubeID || current.id != videoId) return;

    final allCachedVideos = await VideoController.inst.getNVFromIDSorted(videoId);
    YoutubeInfoController.current.currentCachedQualities.value = allCachedVideos;

    final currCachedV = currentCachedVideo.value;
    if (currCachedV != null && videoId == currCachedV.ytID) {
      if (!allCachedVideos.contains(currCachedV)) {
        currentCachedVideo.value = null;
      }
    }
  }

  /// Returns Audio File and Video File.
  Future<({AudioCacheDetails? audio, NamidaVideo? video, Duration? duration})> _trySetYTVideoWithoutConnection({
    required YoutubeID item,
    required bool Function() checkInterrupted,
    required int index,
    required bool canPlayAudioOnly,
    required bool disableVideo,
    required Future<void>? whatToAwait,
    required Duration? positionToRestore,
    required FutureOr<Duration?> Function(Duration duration) initialPositionFallback,
  }) async {
    // ------ Getting Video ------
    final allCachedVideos = await VideoController.inst.getNVFromIDSorted(item.id);
    YoutubeInfoController.current.currentCachedQualities.value = allCachedVideos;

    final cachedVideo = await allCachedVideos.firstWhereEffAsync((e) => File(e.path).exists());

    // ------ Getting Audio ------
    final cachedAudio = await AudioCacheController.inst.getCachedAudioForId(item.id);

    const nullResult = (audio: null, video: null, duration: null);

    // ------ Playing ------
    if (cachedVideo != null && cachedAudio != null && !disableVideo) {
      // -- play audio & video
      await whatToAwait;
      try {
        if (checkInterrupted()) return nullResult;
        final dur = await setSource(
          AudioVideoSource.file(cachedAudio.file.path),
          item: item as Q?,
          index: index,
          initialPosition: positionToRestore,
          initialPositionFallback: initialPositionFallback,
          videoOptions: VideoSourceOptions(
            source: AudioVideoSource.file(cachedVideo.path),
            loop: false,
            videoOnly: false,
          ),
          isVideoFile: true,
          cachedAudioPath: cachedAudio.file.path,
        );
        if (checkInterrupted()) return nullResult;
        final audioDetails = AudioCacheDetails(
          youtubeId: item.id,
          bitrate: cachedAudio.bitrate,
          langaugeCode: cachedAudio.langaugeCode,
          langaugeName: cachedAudio.langaugeName,
          file: cachedAudio.file,
        );
        return (audio: audioDetails, video: cachedVideo, duration: dur);
      } catch (_) {
        // error in video is handled internally
        // while error in audio means the cached file is probably faulty.
        return (audio: null, video: cachedVideo, duration: null);
      }
    } else if (cachedAudio != null && canPlayAudioOnly) {
      // -- play audio only
      await whatToAwait;
      if (checkInterrupted()) return nullResult;
      final dur = await setSource(
        AudioVideoSource.file(cachedAudio.file.path),
        item: item as Q?,
        index: index,
        initialPosition: positionToRestore,
        initialPositionFallback: initialPositionFallback,
        cachedAudioPath: cachedAudio.file.path,
      );
      final audioDetails = AudioCacheDetails(
        youtubeId: item.id,
        bitrate: cachedAudio.bitrate,
        langaugeCode: cachedAudio.langaugeCode,
        langaugeName: cachedAudio.langaugeName,
        file: cachedAudio.file,
      );
      return (audio: audioDetails, video: null, duration: dur);
    } else if (cachedVideo != null && !disableVideo) {
      return (audio: null, video: cachedVideo, duration: null);
    }
    return nullResult;
  }

  @override
  bool _isItemFavourite(Q item) {
    final isFavourite = item.execute(selectable: (finalItem) => finalItem.track.isFavourite, youtubeID: _isYoutubeIDFavouriteOrLiked);
    return isFavourite ?? false;
  }

  @override
  void onFavouriteRatingRequested(Q item, bool favourite) {
    final isFavourite = _isItemFavourite(item);
    if (isFavourite != favourite) toggleItemFavourite(item);
  }

  @override
  void toggleItemFavourite(Q item) {
    item.execute(
      selectable: (finalItem) {
        final newStat = PlaylistController.inst.favouriteButtonOnPressed(finalItem.track, refreshNotification: false);
        _notificationUpdateItemSelectable(
          item: finalItem,
          itemIndex: currentIndex.value,
          isItemFavourite: newStat,
          duration: currentItemDuration.value,
        );
      },
      youtubeID: (finalItem) {
        if (YtVideoLikeManager.preferLikeOverFavourite) {
          YtVideoLikeManager.current.toggleLikeWithoutConfirmation(finalItem.id);
          return;
        }
        YoutubePlaylistController.inst.favouriteButtonOnPressed(finalItem.id, refreshNotification: false);
        _refreshNotificationFavouriteStatus();
      },
    );
  }

  @override
  void onRepeatModeChange(PlayerRepeatMode repeatMode) {
    userSetRepeatMode(repeatMode);
  }

  void _onRepeatModeChanged() {
    resetGaplessPlaybackData();
    refreshPlaybackStateModes();
    _refreshNotificationButtonsIfShown(NotificationButton.repeatMode);
    final repeatMode = displayRepeatMode;
    SMTCController.instance?.updateRepeatMode(repeatMode);
    HomeWidgetController.instance?.updateRepeatMode(repeatMode, numberOfRepeats.value);
  }

  @override
  void onShuffleModeChange(bool shuffled) {
    settings.player.shuffleQueue.save(shuffled);
  }

  var _totalListenTimeWriteLock = Future<void>.value();

  @override
  void onTotalListenTimeIncrease(Map<String, int> totalTimeInSeconds, String key) {
    final newSeconds = totalTimeInSeconds[key] ?? 0;
    ListenTimeController.inst.onSecond(key);

    // saves the file each 20 seconds.
    if (newSeconds % 20 == 0) {
      _totalListenTimeWriteLock = _totalListenTimeWriteLock.then((_) => _writeTotalListenTime(totalTimeInSeconds)).ignoreError();
      ListenTimeController.inst.flush();
    }
  }

  /// keeps the bigger total of each key between ours and [file]'s (ex: a backup), then raises them to the daily sums.
  Future<void> importTotalListenTimeFile(File file) async {
    final incoming = await _readTotalListenTime(file);
    if (incoming == null) return;
    final totals = totalListenedTimeInSec.value;
    for (final e in incoming.entries) {
      final key = e.key;
      final seconds = e.value;
      if (seconds > (totals[key] ?? 0)) totals[key] = seconds;
    }
    await _healTotalListenTimeFromDaily(totals);
    totalListenedTimeInSec.refresh();
    _totalListenTimeWriteLock = _totalListenTimeWriteLock.then((_) => _writeTotalListenTime(totals)).ignoreError();
    await _totalListenTimeWriteLock;
  }

  Future<void> _writeTotalListenTime(Map<String, int> totalTimeInSeconds) async {
    if (!_canWriteTotalListenTime) return;
    final path = AppPaths.TOTAL_LISTEN_TIME;
    await File(path).writeAsJsonAtomic(totalTimeInSeconds, flush: true);
  }

  @override
  Future<void> onItemLastPositionReport(Q? currentItem, int currentPositionMs) async {
    NowPlayingBroadcaster.inst.onProgressChanged();
    final itemEndMS = getCurrentItemEndMS();
    await currentItem?.execute(
      selectable: (finalItem) => _updateTrackLastPosition(finalItem.track, currentPositionMs, itemEndMS),
      youtubeID: (finalItem) => _updateYoutubeIDLastPosition(finalItem, currentPositionMs, itemEndMS),
    );
  }

  @override
  void onSleepTimerEnd() => EggHunt.collect(NamidaEgg.goodnight);

  @override
  void onPlaybackEventStream(PlaybackEvent event) {
    final item = currentItem.value;
    item?.execute(
      selectable: (finalItem) async {
        final isFav = finalItem.track.isFavourite;
        playbackState.add(_transformEvent(event, finalItem, isFav, currentIndex.value));
      },
      youtubeID: (finalItem) async {
        final isFav = _isYoutubeIDFavouriteOrLiked(finalItem);
        playbackState.add(_transformEvent(event, finalItem, isFav, currentIndex.value));
      },
    );
  }

  @override
  Future<void> onPlaybackCompleted() {
    VideoController.inst.videoControlsKey.currentState?.showControlsBriefly();
    VideoController.inst.videoControlsKeyFullScreen.currentState?.showControlsBriefly();
    partyGate?.onLocalItemCompleted();
    return super.onPlaybackCompleted();
  }

  static bool supportsSkipSilence(Playable? item) => item is! YoutubeID;

  @override
  Future<void> setSkipSilenceEnabled(bool enabled) async {
    if (enabled && !supportsSkipSilence(currentItem.value)) return; // -- disabling always goes through
    await super.setSkipSilenceEnabled(enabled);
  }

  @override
  PlayerConfig getDefaultPlayerConfig(Q? item) => PlayerConfig(
    skipSilence: settings.player.skipSilenceEnabled.value && supportsSkipSilence(item),
    loudnessEnhancerEnabled: settings.equalizer.loudnessEnhancerEnabled.value,
    loudnessEnhancer: settings.equalizer.loudnessEnhancer.value,
    equalizerEnabled: settings.equalizer.equalizerEnabled.value,
    equalizer: settings.equalizer.equalizer.value,
    preset: settings.equalizer.preset.value,
    speed: settings.player.speed.value,
    volume: settings.player.volume.value,
    pitch: settings.player.pitch.value,
  );

  PlayerConfig getDefaultPlayerConfigR(Q? item) => PlayerConfig(
    skipSilence: settings.player.skipSilenceEnabled.valueR && supportsSkipSilence(item),
    loudnessEnhancerEnabled: settings.equalizer.loudnessEnhancerEnabled.valueR,
    loudnessEnhancer: settings.equalizer.loudnessEnhancer.valueR,
    equalizerEnabled: settings.equalizer.equalizerEnabled.valueR,
    equalizer: settings.equalizer.equalizer.valueR,
    preset: settings.equalizer.preset.valueR,
    speed: settings.player.speed.valueR,
    volume: settings.player.volume.valueR,
    pitch: settings.player.pitch.valueR,
  );

  @override
  double get replayGainLinearVolumeMultiplierValue => replayGainLinearVolumeMultiplierRx.value;

  final replayGainLinearVolumeMultiplierRx = 1.0.obs;

  @override
  bool get enableCrossFade {
    final partyCrossfadeMS = _partyGate?.crossfadeMS ?? 0;
    final isEnabled = settings.player.enableCrossFade.value || partyCrossfadeMS > 0;
    return isEnabled && !AudioOutputController.inst.isForcedOff(AudioOutputForcedOff.crossfade);
  }

  @override
  bool get defaultGaplessEnabled {
    final gate = _partyGate;
    if (gate != null && gate.crossfadeMS > 0) return false;
    return settings.player.enableGaplessPlayback.value;
  }

  @override
  int get defaultCrossFadeMilliseconds => settings.player.crossFadeDurationMS.value;

  @override
  int get defaultCrossFadeTriggerStartOffsetSeconds {
    final gate = _partyGate;
    if (gate != null) return gate.crossfadeMS ~/ 1000;
    return settings.player.crossFadeAutoTriggerSeconds.value;
  }

  /// ignores the party's crossfade, it's what a host shares.
  int getOwnCrossfadeMS() {
    final player = settings.player;
    final isEnabled = player.enableCrossFade.value && !player.enableGaplessPlayback.value && !AudioOutputController.inst.isForcedOff(AudioOutputForcedOff.crossfade);
    if (!isEnabled) return 0;
    return player.crossFadeAutoTriggerSeconds.value * 1000;
  }

  late final _beatMatchedTransition = BeatMatchedCrossfadeTransition<Q>(
    timingOf: RhythmController.inst.timingOf,
    gridOf: RhythmController.inst.gridOf,
  );
  late final _flowShuffler = RhythmController.inst.createFlowShuffler<Q>();
  late final _defaultTransition = DefaultCrossfadeTransition<Q>();
  late final _smartTransition = SmartCrossfadeTransition<Q>(timingOf: RhythmController.inst.timingOf);

  @override
  QueueShuffler<Q> get queueShuffler => RhythmController.inst.isBeatMatching ? _flowShuffler : super.queueShuffler;

  void refreshCrossfadeTransition() {
    // -- moved starts and changed tempos would never stay in sync with the party
    final mode = _partyGate == null ? settings.player.crossfadeMode.value : CrossfadeMode.standard;
    final transition = switch (mode) {
      CrossfadeMode.standard => _defaultTransition,
      CrossfadeMode.smart => _smartTransition,
      CrossfadeMode.beatMatched => _beatMatchedTransition,
    };
    setCrossfadeTransition(transition);
    if (mode != CrossfadeMode.standard) RhythmController.inst.ensureLoaded();
  }

  bool get displayFavouriteButtonAsLikeInNotification => currentItem.value is YoutubeID && YtVideoLikeManager.preferLikeOverFavourite;

  @override
  bool get publishQueueToMediaBrowser => settings.mediaBrowserQueue.value;

  @override
  bool get defaultShouldStartPlayingOnNextPrev => settings.player.playOnNextPrev.value;

  @override
  bool get enableVolumeFadeOnPlayPause => settings.player.enableVolumeFadeOnPlayPause.value && !AudioOutputController.inst.isForcedOff(AudioOutputForcedOff.fadeOnPlayPause);

  @override
  bool get playerInfiniyQueueOnNextPrevious => settings.player.infiniyQueueOnNextPrevious.value;

  @override
  int get playerPauseFadeDurInMilli => settings.player.pauseFadeDurInMilli.value;

  @override
  int get playerPlayFadeDurInMilli => settings.player.playFadeDurInMilli.value;

  @override
  bool get playerPauseOnVolume0 => settings.player.pauseOnVolume0.value;

  @override
  PlayerRepeatMode get playerRepeatMode => _partyGate?.getPlaybackRepeatMode() ?? settings.player.repeatMode.value;

  @override
  PlayerRepeatMode get displayRepeatMode => forcedRepeatMode.value ?? settings.player.repeatMode.value;

  // @override
  // bool get shuffleReflectInQueue => settings.player.shuffleReflectInQueue.value;

  // bool get isShuffleReflectingInQueue => playerRepeatMode == PlayerRepeatMode.shuffle && shuffleReflectInQueue;

  @override
  bool get jumpToFirstItemAfterFinishingQueue => settings.player.jumpToFirstTrackAfterFinishingQueue.value;

  @override
  int get listenCounterMarkPlayedPercentage => settings.isTrackPlayedPercentageCount.value;

  @override
  int get listenCounterMarkPlayedSeconds => settings.isTrackPlayedSecondsCount.value;

  @override
  int getListenRestartPositionThresholdMS() => _getSeekDurationSeconds() * 1000;

  @override
  bool get canUseItemPlaybackRange => _partyGate == null;

  @override
  int get maximumSleepTimerMins => kMaximumSleepTimerMins;

  @override
  int get maximumSleepTimerItems => kMaximumSleepTimerTracks;

  @override
  InterruptionAction get onBecomingNoisyEventStream => InterruptionAction.pause;

  @override
  Duration get defaultInterruptionResumeThreshold => Duration(minutes: settings.player.interruptionResumeThresholdMin.value);

  @override
  Duration get defaultVolume0ResumeThreshold => Duration(minutes: settings.player.volume0ResumeThresholdMin.value);

  @override
  Duration get defaultConnectWiredResumeThresholdMin => Duration(minutes: settings.player.connectWiredResumeThresholdMin.value);

  @override
  Duration get defaultConnectWirelessResumeThresholdMin => Duration(minutes: settings.player.connectWirelessResumeThresholdMin.value);

  bool get previousButtonReplays => settings.previousButtonReplays.value;

  int _getSeekDurationSeconds() {
    if (settings.player.isSeekDurationPercentage.value) {
      final sFromP = (currentItemDuration.value?.inSeconds ?? 0) * (settings.player.seekDurationInPercentage.value / 100);
      return sFromP.toInt();
    }
    return settings.player.seekDurationInSeconds.value;
  }

  /// wether previous would only restart the current item, the ui shouldn't animate towards another one.
  bool get previousButtonWillReplay {
    if (!previousButtonReplays) return false;

    final secondsToReplay = _getSeekDurationSeconds();
    final itemStartMS = getCurrentItemStartMS() ?? 0;
    final playedSinceStartMS = currentPositionMS.value - itemStartMS;
    return secondsToReplay > 0 && playedSinceStartMS > secondsToReplay * 1000;
  }

  bool _hasPreviousItem() => currentIndex.value != 0 || playerInfiniyQueueOnNextPrevious || shufflePeekPreviousIndex() != null;

  /// null when the skip should leave the current item.
  int? _skipChapterTargetMS({required bool forward}) {
    if (!settings.skipButtonsJumpChapters.value) return null;
    return ChaptersController.inst.adjacentChapterStartMS(forward: forward);
  }

  bool skipWillStayInItem({required bool forward, required bool leaveItem}) {
    if (currentQueue.value.length == 1) return true;
    if (!forward && !_hasPreviousItem()) return true;
    if (leaveItem) return false;
    if (_skipChapterTargetMS(forward: forward) != null) return true;
    return !forward && previousButtonWillReplay;
  }

  // ------------------------------------------------------------

  Future<void> togglePlayPause() {
    if (playWhenReady.value) {
      return pause();
    } else {
      return play();
    }
  }

  // -- user entry points (ui, notification, headset..), the only ones a party can take over.
  // -- internal calls keep using the raw methods.

  Future<void> userPlay() {
    if (partyGate?.interceptPlay() == true) return Future.value();
    return play();
  }

  Future<void> userPause({int? pauseFadeMillis}) {
    if (partyGate?.interceptPause(isUserInitiated: true) == true) return Future.value();
    return pause(pauseFadeMillis: pauseFadeMillis);
  }

  Future<void> userTogglePlayPause() => _displayPlaying.value ? userPause() : userPlay();

  Future<void> userSeek(Duration position) {
    final liveWindow = currentLiveWindow.value;
    if (liveWindow != null && liveWindow.isAtEdge(position.inMilliseconds)) return userSeekToLiveEdge();
    if (partyGate?.interceptSeek(position) == true) return Future.value();
    return seek(position);
  }

  Future<void> userSeekToLiveEdge() {
    final edge = currentLiveWindow.value?.edge;
    if (edge != null && partyGate?.interceptSeek(edge) == true) return Future.value();
    return seekToLiveEdge();
  }

  @override
  Future<void> seekToLiveEdge() {
    final edge = currentLiveWindow.value?.edge;
    if (edge != null) {
      seekCount++;
      lastSeekPositionMS = edge.inMilliseconds;
      NowPlayingBroadcaster.inst.onSeek(lastSeekPositionMS);
    }
    return super.seekToLiveEdge();
  }

  Future<void> userSkipToNext({bool leaveItem = false}) {
    if (partyGate?.interceptSkip(offset: 1) == true) return Future.value();
    return skipToNext(leaveItem: leaveItem);
  }

  Future<void> userSkipToPrevious({bool leaveItem = false}) {
    if (partyGate?.interceptSkip(offset: -1) == true) return Future.value();
    return skipToPrevious(leaveItem: leaveItem);
  }

  Future<void> userSkipToQueueItem(int index) {
    if (index != currentIndex.value && partyGate?.interceptSkip(index: index) == true) return Future.value();
    return skipToQueueItem(index);
  }

  /// [times] is for [PlayerRepeatMode.forNtimes], the current [numberOfRepeats] is kept when null.
  void userSetRepeatMode(PlayerRepeatMode repeatMode, {int? times}) {
    final repeats = times ?? numberOfRepeats.value;
    if (partyGate?.interceptRepeatMode(repeatMode, repeats) == true) return;
    if (times != null) updateNumberOfRepeats(times);
    settings.player.repeatMode.save(repeatMode);
  }

  /// returns the requested mode.
  @override
  PlayerRepeatMode userCycleRepeatMode() {
    final repeatMode = displayRepeatMode.nextElement(PlayerRepeatMode.values);
    userSetRepeatMode(repeatMode);
    return repeatMode;
  }

  /// lets position listeners tell a seek apart from playback, without hooking into every seek path.
  int seekCount = 0;
  int lastSeekPositionMS = 0;

  @override
  Future<void> seek(Duration position) async {
    seekCount++;
    lastSeekPositionMS = position.inMilliseconds;
    NowPlayingBroadcaster.inst.onSeek(lastSeekPositionMS);
    Future<void> plsSeek() => super.seek(position);

    await currentItem.value?.execute(
      selectable: (finalItem) => plsSeek(),
      youtubeID: (finalItem) async {
        File? cachedAudioFile = _nextSeekSetAudioCache?.getFileIfPlaying(finalItem.id);
        File? cachedVideoFile = _nextSeekSetVideoCache?.getFileIfPlaying(finalItem.id);
        if (cachedAudioFile != null || cachedVideoFile != null) {
          await onPauseRaw();

          // <=======>
          if (cachedVideoFile != null && !await cachedVideoFile.exists()) {
            _nextSeekSetVideoCache = null;
            cachedVideoFile = null;
          }
          if (cachedAudioFile != null && !await cachedAudioFile.exists()) {
            _nextSeekSetAudioCache = null;
            cachedAudioFile = null;
          }

          // -- try putting cache version if it was cached
          if (cachedVideoFile != null && cachedAudioFile != null && !_isAudioOnlyPlayback) {
            // -- both need to be set
            _nextSeekSetAudioCache = null;
            _nextSeekSetVideoCache = null;

            await setSource(
              AudioVideoSource.file(cachedAudioFile.path),
              index: currentIndex.value,
              item: currentItem.value,
              keepOldVideoSource: false,
              initialPosition: position,
              cachedAudioPath: cachedAudioFile.path,
              videoOptions: VideoSourceOptions(
                source: AudioVideoSource.file(cachedVideoFile.path),
                videoOnly: false,
                loop: false,
              ),
            );

            _isCurrentAudioFromCache = true;
          } else if (cachedVideoFile != null && !_isAudioOnlyPlayback) {
            // -- only video needs to be set
            _nextSeekSetVideoCache = null;
            await setVideoSource(
              source: AudioVideoSource.file(cachedVideoFile.path),
              loopingAnimation: false,
            );
          } else if (cachedAudioFile != null) {
            // -- only audio needs to be set
            _nextSeekSetAudioCache = null;
            await setSource(
              AudioVideoSource.file(cachedAudioFile.path),
              index: currentIndex.value,
              item: currentItem.value,
              keepOldVideoSource: true,
              initialPosition: position,
              cachedAudioPath: cachedAudioFile.path,
            );

            _isCurrentAudioFromCache = true;
          }
          // <=======>

          await plsSeek();
          if (_willPlayWhenReady) onPlayRaw(attemptFixVolume: false);
        } else {
          await plsSeek();
        }
      },
    );
  }

  @override
  Future<void> skipToNext({bool? andPlay, bool isManualSkip = true, bool leaveItem = false}) async {
    final chapterTargetMS = isManualSkip && !leaveItem ? _skipChapterTargetMS(forward: true) : null;
    if (chapterTargetMS != null) {
      await seek(Duration(milliseconds: chapterTargetMS));
      return;
    }

    await super.skipToNext(andPlay: andPlay, isManualSkip: isManualSkip);
  }

  @override
  Future<void> skipToPrevious({bool isManualSkip = true, bool leaveItem = false}) async {
    final chapterTargetMS = isManualSkip && !leaveItem ? _skipChapterTargetMS(forward: false) : null;
    if (chapterTargetMS != null) {
      await seek(Duration(milliseconds: chapterTargetMS));
      return;
    }

    if (!leaveItem && previousButtonWillReplay) {
      await seekToItemStart();
      return;
    }

    await super.skipToPrevious(isManualSkip: isManualSkip);
  }

  @override
  Future<void> stop() {
    NowPlayingBroadcaster.inst.onPlayerStopped();
    return super.stop();
  }

  @override
  Future<void> onDispose() async {
    NowPlayingBroadcaster.inst.onPlayerDisposed();
    mediaItem.add(null);
    VideoController.inst.dropVideoFrameHold();
    await [
      super.onDispose(),
      if (Platform.isAndroid) AudioService.forceStop(),
    ].execute();
    SMTCController.instance?.onStop();
    _refreshWindowsTaskbar(false, null);
    _refreshTrayService(false, null);
  }

  Timer? _headsetButtonClickTimer;
  int _headsetClicksCount = 0;

  Timer _createHeadsetClicksTimer(void Function() callback) {
    return Timer(const Duration(milliseconds: 250), () {
      callback();

      // -- reset timer
      _headsetButtonClickTimer?.cancel();
      _headsetButtonClickTimer = null;
      _headsetClicksCount = 0;
    });
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    if (button == MediaButton.next) {
      userSkipToNext();
      return;
    } else if (button == MediaButton.previous) {
      userSkipToPrevious();
      return;
    }

    _headsetClicksCount++;

    _headsetButtonClickTimer?.cancel();

    if (_headsetClicksCount == 1) {
      _headsetButtonClickTimer = _createHeadsetClicksTimer(userTogglePlayPause);
    } else if (_headsetClicksCount == 2) {
      _headsetButtonClickTimer = _createHeadsetClicksTimer(userSkipToNext);
    } else if (_headsetClicksCount == 3) {
      _headsetButtonClickTimer = _createHeadsetClicksTimer(userSkipToPrevious);
    }
  }

  @override
  Future<void> fastForward() => Player.inst.seekSecondsForward();

  @override
  Future<void> rewind() => Player.inst.seekSecondsBackward();

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case HomeWidgetController.actionShuffle:
        // await shuffleNextItems();
        settings.player.shuffleQueue.save(!settings.player.shuffleQueue.value);
      case HomeWidgetController.actionCycleRepeat:
        userCycleRepeatMode();
      case HomeWidgetController.actionWidgetsEnabled:
        HomeWidgetController.instance?.setHasWidgets(true);
      case HomeWidgetController.actionWidgetsDisabled:
        HomeWidgetController.instance?.setHasWidgets(false);
      default:
        final isNotificationButton = await _onNotificationButtonPressed(name);
        if (!isNotificationButton) return super.customAction(name, extras);
    }
  }

  Future<Duration?> setSource(
    UriSource source, {
    required Q? item,
    required int index,
    Duration? initialPosition,
    String? audioTrackId,
    FutureOr<Duration?> Function(Duration duration)? initialPositionFallback,
    VideoSourceOptions? videoOptions,
    bool isVideoFile = false,
    String? cachedAudioPath,
    bool keepOldVideoSource = false,
  }) async {
    if (isVideoFile && videoOptions != null) {
      _setLastAccessedForSourceIfFileTry(videoOptions.source);
    }
    if (cachedAudioPath != null) {
      File(cachedAudioPath).setLastAccessedTry(DateTime.now());
    }
    if (!keepOldVideoSource) _latestVideoOptions = videoOptions;
    final duration = await setAudioSource(
      ItemPrepareConfig<Q, UriSource>(
        source,
        item: item,
        index: index,
        initialPosition: initialPosition,
        audioTrackId: audioTrackId,
        videoOptions: videoOptions,
        keepOldVideoSource: keepOldVideoSource,
      ),
    );
    if (initialPosition == null && initialPositionFallback != null && duration != null) {
      final p = await initialPositionFallback(duration);
      if (p != null && p > Duration.zero && p != initialPosition) seek(p);
    }
    return duration;
  }

  Future<void> _waitForQueueRestore() {
    return QueueController.inst.latestQueueRestored.timeout(const Duration(seconds: 20), onTimeout: () {});
  }

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    await _waitForQueueRestore();
    if (!publishQueueToMediaBrowser) return const [];
    if (MediaBrowserLibrary.isLibraryId(parentMediaId)) return MediaBrowserLibrary.getChildren(parentMediaId);
    final queueItems = await super.getChildren(parentMediaId, options);
    if (parentMediaId != AudioService.browsableRootId) return queueItems;
    return [
      ...queueItems.map((e) => e.copyWith(title: lang.queue)),
      ...MediaBrowserLibrary.getRootItems(),
    ];
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    await _waitForQueueRestore();
    return super.getMediaItem(mediaId);
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    await _waitForQueueRestore();
    if (!MediaBrowserLibrary.isLibraryId(mediaId)) return super.playFromMediaId(mediaId, extras);
    final found = await MediaBrowserLibrary.findTrack(mediaId);
    if (found == null) return;
    // -- the car can't show the replace dialog
    await Player.inst.playOrPause(found.index, found.tracks, found.source, canAskBeforeReplacing: false);
  }

  @override
  Future<MediaItem> itemToMediaItem(Q item) {
    return item.execute(
      selectable: (finalItem) {
        int durMS = finalItem.track.durationMS;
        return finalItem.toMediaItem(currentIndex.value, currentQueue.value.length, durMS > 0 ? durMS.milliseconds : currentItemDuration.value, null);
      },
      youtubeID: (finalItem) =>
          finalItem.toMediaItem(finalItem.id, _ytNotificationVideoInfo, _ytNotificationVideoThumbnail, currentIndex.value, currentQueue.value.length, currentItemDuration.value, null),
    )!;
  }

  @override
  String itemToMediaItemId(Q item) {
    return item.execute(
      selectable: (finalItem) => finalItem.toMediaItemId(),
      youtubeID: (finalItem) => finalItem.toMediaItemId(),
    )!;
  }

  // ------- video -------

  Future<void> setVideoSource({
    required AudioVideoSource source,
    bool loopingAnimation = false,
    int? sourceDurationMS,
    bool isFile = false,
    bool videoOnly = false,
    int? startOffsetMS,
  }) async {
    if (isFile) _setLastAccessedForSourceIfFileTry(source);
    final videoOptions = VideoSourceOptions(
      source: source,
      loop: loopingAnimation,
      videoOnly: videoOnly,
      durationMS: sourceDurationMS,
      startOffsetMS: startOffsetMS,
    );
    _latestVideoOptions = videoOptions;
    await super.setVideo(videoOptions);
  }

  Future<void> _setLastAccessedForSourceIfFileTry(AudioVideoSource source) async {
    if (source is UriSource && source.uri.isScheme('file')) {
      try {
        final file = File.fromUri(source.uri);
        await file.setLastAccessed(DateTime.now());
      } catch (_) {}
    }
  }

  // -- builders

  UriSource _buildAVSource(
    Uri uriDDL, {
    required int? size,
    required File cacheFile,
    required String videoId,
    required VideoStreamsResult? streamsResult,
    required void Function(File cachedFile) onFirstCacheDone,
  }) {
    // -- this part might not be used, live streams are built different early
    // final isLive = streamsResult != null && (streamsResult.info?.isLive == true || streamsResult.audioStreams.isEmpty && streamsResult.mixedStreams.isNotEmpty);
    // if (isLive) {
    //   if (streamsResult.hlsManifestUrl != null) {
    //     return HlsSource(Uri.parse(streamsResult.hlsManifestUrl!));
    //   } else if (streamsResult.dashManifestUrl != null) {
    //     return DashSource(Uri.parse(streamsResult.dashManifestUrl!));
    //   } else {
    //     return AudioVideoSource.file('');
    //   }
    // }
    return _buildCacheableAVSource(
      uriDDL,
      size: size,
      cacheFile: cacheFile,
      onFirstCacheDone: onFirstCacheDone,
      onFetched: (cachedFile) {},
    );
  }

  UriSource _buildLockCachingAudioSource(Uri uriDDL, {required AudioStream stream, required String videoId, required VideoStreamsResult? streamsResult}) {
    return _buildAVSource(
      uriDDL,
      size: stream.sizeInBytes,
      cacheFile: File(stream.cachePath(videoId)),
      videoId: videoId,
      streamsResult: streamsResult,
      onFirstCacheDone: (cachedFile) => _onAudioFirstCacheDone(videoId, cachedFile, stream, streamsResult?.info),
    );
  }

  UriSource _buildLockCachingVideoSource(Uri uriDDL, {required VideoStream stream, required String videoId, required VideoStreamsResult? streamsResult}) {
    return _buildAVSource(
      uriDDL,
      size: stream.sizeInBytes,
      cacheFile: File(stream.cachePath(videoId)),
      videoId: videoId,
      streamsResult: streamsResult,
      onFirstCacheDone: (cachedFile) => _onVideoFirstCacheDone(videoId, cachedFile, stream, streamsResult?.info),
    );
  }

  static AVPlayer createPlayer({
    bool disableVideo = false,
    required AudioPlayer Function() exoplayerCreator,
    required AudioPlayer Function() exoplayerSWCreator,
  }) {
    var pl = settings.player.internalPlayer.value;
    if (pl == InternalPlayerType.auto) {
      pl = InternalPlayerType.platformDefault;
    }
    return switch (pl) {
      InternalPlayerType.auto => CustomMPVPlayer(disableVideo: disableVideo), // shouldn't happen
      InternalPlayerType.exoplayer => CustomAudioPlayer(exoplayerCreator()),
      InternalPlayerType.exoplayer_sw => CustomAudioPlayer(exoplayerSWCreator()),
      InternalPlayerType.mpv => CustomMPVPlayer(disableVideo: disableVideo),
    };
  }

  @override
  AVPlayer createPlayerInstance() {
    final player = createPlayer(
      exoplayerCreator: () => _createAndroidPlayer(preferSWDecoders: false),
      exoplayerSWCreator: () => _createAndroidPlayer(preferSWDecoders: true),
    );
    final playerSettings = settings.player;
    player.setAudioOutput(
      playerSettings.audioOutputDevice.value,
      bitPerfect: playerSettings.bitPerfect.value,
      exclusive: playerSettings.exclusiveMode.value,
      mono: playerSettings.monoAudio.value,
    );
    return player;
  }

  AudioPlayer _createAndroidPlayer({required bool preferSWDecoders}) {
    return AudioPlayer(
      androidApplyAudioAttributes: false,
      handleInterruptions: false,
      handleAudioSessionActivation: true,
      audioLoadConfiguration: defaultAndroidLoadConfig,
      audioPipeline: AudioPipeline(
        androidAudioEffects: [
          ?equalizerExtended?.androidAudioEffect,
          ?loudnessEnhancerExtended?.androidAudioEffect,
        ],
      ),
      preferSWDecoders: preferSWDecoders,
    );
  }
}

// ----------------------- Extensions --------------------------
extension TrackToAudioSourceMediaItem on Selectable {
  FutureOr<UriSource> toAudioSource(int currentIndex, int queueLength, Duration? duration, {bool cache = true}) {
    if (track.isNetwork) {
      return _buildTrackNetworkAudioSource(tr: this.track);
    }
    return AudioVideoSource.file(
      track.path,
      // tag: toMediaItem(currentIndex, queueLength, duration),
    );
  }

  String toMediaItemId() => track.path;

  Future<Uri> getMediaArtworkUri() async {
    final tr = track.toTrackExt();
    final imagePath = tr.pathToImage;
    final hasArtwork = await File(imagePath).exists();
    return _artworkUri(tr, imagePath, hasArtwork);
  }

  static Uri _artworkUri(TrackExtended tr, String imagePath, bool hasArtwork) {
    if (hasArtwork) return _fileToContentUri(imagePath);
    final fallback = _NotificationArtworkFile.pathFor(imagePath) ?? Indexer.inst.getFallbackFolderArtworkPath(folder: tr.folder);
    return _fileToContentUri(fallback ?? AppPaths.NAMIDA_LOGO_LAYER);
  }

  Future<MediaItem> toMediaItem(int currentIndex, int queueLength, Duration? duration, bool? isFavourite) async {
    final tr = track.toTrackExt();
    final artist = tr.originalArtist == '' ? UnknownTags.ARTIST : tr.originalArtist;
    final imagePath = tr.pathToImage;
    final hasArtwork = await File(imagePath).exists();
    final extraTags = tr.extraTags;
    return MediaItem(
      id: this.toMediaItemId(),
      title: tr.title,
      displayTitle: tr.title,
      displaySubtitle: tr.hasUnknownAlbum ? artist : "$artist - ${tr.originalAlbum}",
      displayDescription: "${currentIndex + 1}/$queueLength",
      artist: artist,
      albumArtist: tr.hasUnknownAlbumArtist ? null : tr.albumArtist,
      album: tr.hasUnknownAlbum ? '' : tr.originalAlbum,
      genre: tr.hasUnknownGenre ? null : tr.originalGenre,
      duration: duration ?? Duration(milliseconds: tr.durationMS),
      artUri: _artworkUri(tr, imagePath, hasArtwork),
      rating: _heartRatingOf(isFavourite),
      extras: {
        NowPlayingExtras.path: tr.path,
        NowPlayingExtras.queueIndex: currentIndex,
        NowPlayingExtras.queueLength: queueLength,
        if (extraTags != null)
          for (final e in extraTags.entries) '${NowPlayingExtras.tagIdPrefix}${e.key}': e.value,
      },
    );
  }
}

extension NamidaVideoToVideoSource on NamidaVideo {
  FutureOr<UriSource> toVideoSource() {
    if (isNetwork) {
      return _buildServerItemSource(path, serverFileSize: sizeInBytes, onFetched: (_) {});
    }
    return AudioVideoSource.file(path);
  }
}

extension YoutubeIDToMediaItem on YoutubeID {
  String toMediaItemId() => id;

  Future<MediaItem> toMediaItem(String videoId, VideoStreamInfo? videoInfo, File? thumbnail, int currentIndex, int queueLength, Duration? duration, bool? isFavourite) async {
    final id = this.id.isNotEmpty ? this.id : videoInfo?.id ?? videoId;
    final videoTitle = videoInfo?.title ?? await YoutubeInfoController.utils.getVideoName(videoId);
    final videoChannelTitle = videoInfo?.channelName ?? await YoutubeInfoController.utils.getVideoChannelName(videoId);
    final topicArtist = videoChannelTitle == null ? null : YoutubeInfoController.utils.getTopicChannelArtist(videoChannelTitle);
    final artistAndTitle = topicArtist == null ? videoTitle?.splitArtistAndTitle() : null;
    final isLiveNow = videoInfo?.isLiveNow == true;
    final videoDuration = isLiveNow
        ? null
        : duration ?? videoInfo?.durSeconds?.seconds ?? await YoutubeInfoController.utils.getVideoDurationSeconds(videoId).then((value) => value?.seconds);

    final title = artistAndTitle?.$2?.keepFeatKeywordsOnly() ?? videoTitle ?? '';
    final artistName = topicArtist ?? artistAndTitle?.$1;

    final imagePath = thumbnail?.path;
    String? imagePathToUse = imagePath != null && await File(imagePath).exists() ? imagePath : null;
    if (imagePathToUse == null) {
      final cachedThumbnail = await ThumbnailManager.inst.getYoutubeThumbnailFromCache(id: id, isTemp: null, type: ThumbnailType.video);
      imagePathToUse = cachedThumbnail?.path;
    }

    return MediaItem(
      id: id,
      title: title,
      artist: artistName ?? videoChannelTitle ?? UnknownTags.ARTIST,
      album: '',
      genre: '',
      displayTitle: videoTitle,
      displaySubtitle: videoChannelTitle,
      displayDescription: "${currentIndex + 1}/$queueLength",
      extras: {
        NowPlayingExtras.videoId: id,
        NowPlayingExtras.queueIndex: currentIndex,
        NowPlayingExtras.queueLength: queueLength,
      },
      duration: isLiveNow ? null : videoDuration ?? Duration.zero,
      isLive: isLiveNow,
      artUri: _fileToContentUri(imagePathToUse ?? AppPaths.NAMIDA_LOGO_LAYER),
      rating: _heartRatingOf(isFavourite),
    );
  }
}

Rating? _heartRatingOf(bool? isFavourite) {
  if (isFavourite == null) return null;
  return Rating.newHeartRating(isFavourite);
}

Uri _fileToContentUri(String filePath) {
  if (Platform.isAndroid) {
    final artworkProviderAuthority = NamidaDeviceInfo.packageInfo?.packageName;
    if (artworkProviderAuthority != null) {
      try {
        return Uri(
          scheme: 'content',
          host: artworkProviderAuthority,
          queryParameters: {'path': filePath},
        );
      } catch (_) {
        // -- error in content uri means nothing more than android auto/etc not showing artworks
      }
    }
  }
  return Uri.file(filePath);
}

// by claude
class _NotificationArtworkFile {
  static String? _imagePath;
  static String? _filePath;

  static String? pathFor(String imagePath) => imagePath == _imagePath ? _filePath : null;

  static Future<void> write(String imagePath, List<int> bytes) async {
    final filePath = FileParts.joinPath(AppDirs.NOTIFICATION_ARTWORK_TEMP, imagePath.getFilename);
    try {
      final file = await File(filePath).create(recursive: true);
      await file.writeAsBytes(bytes);
    } catch (_) {
      return;
    }
    final previousFilePath = _filePath;
    _imagePath = imagePath;
    _filePath = filePath;
    if (previousFilePath != null && previousFilePath != filePath) File(previousFilePath).tryDeleting();
  }
}

extension PlayableExecuter on Playable {
  T? execute<T>({
    required T Function(Selectable finalItem) selectable,
    required T Function(YoutubeID finalItem) youtubeID,
  }) {
    final item = this;
    if (item is Selectable) {
      return selectable(item);
    } else if (item is YoutubeID) {
      return youtubeID(item);
    }
    return null;
  }

  FutureOr<T?> executeAsync<T>({
    required FutureOr<T?> Function(Selectable finalItem) selectable,
    required FutureOr<T?> Function(YoutubeID finalItem) youtubeID,
  }) {
    final item = this;
    if (item is Selectable) {
      return selectable(item);
    } else if (item is YoutubeID) {
      return youtubeID(item);
    }
    return null;
  }
}

typedef YoutubeIDToMediaItemCallback = Future<MediaItem> Function(int index, int queueLength, bool isFavourite);

/// Used to indicate that a file has been cached and should be set as a source.
class _NextSeekCachedFileData {
  final String videoId;
  final File? cacheFile;

  const _NextSeekCachedFileData({
    required this.videoId,
    required this.cacheFile,
  });

  File? getFileIfPlaying(String currentVideoId) {
    if (currentVideoId == videoId) return cacheFile;
    return null;
  }
}

UriSource _buildCacheableAVSource(
  Uri uriDDL, {
  required int? size,
  Map<String, String>? headers,
  required File cacheFile,
  required void Function(File cachedFile) onFirstCacheDone,
  required void Function(File cachedFile) onFetched,
}) {
  final cacheConfig = HttpCacheManager.instance.createStreamConfig();
  if (headers != null) cacheConfig.requestHeaders.addAll(headers);
  if (size != null && size > 0) {
    // -- usually required for yt new urls that enforces chunk streaming
    cacheConfig.requestHeaders['Range'] = 'bytes=0-${size - 1}';
  }
  cacheConfig.onCacheDone = (stream, file) {
    onFirstCacheDone(file);
  };
  final cacheStream = HttpCacheManager.instance.createStream(
    uriDDL,
    file: cacheFile,
    config: cacheConfig,
  );
  cacheStream.download().then(onFetched).ignoreError();
  final cacheUrl = cacheStream.cacheUrl;
  void disposeStream() => cacheStream.dispose(force: true);
  return AudioVideoSource.uri(
    cacheUrl,
    onDispose: disposeStream,
  );
}

Future<UriSource> _buildTrackNetworkAudioSource({required Track tr}) {
  bool stillPlaying(String path) {
    final current = Player.inst.currentItem.value;
    return current is Selectable && path == current.track.path;
  }

  void onFetched(File cachedFile) async {
    if (stillPlaying(tr.path)) {
      await WaveformController.inst.generateWaveform(
        path: cachedFile.path,
        duration: Duration(milliseconds: tr.durationMS),
        stillPlaying: (_) => stillPlaying(tr.path),
      );
    }
  }

  return _buildServerItemSource(tr.path, serverFileSize: tr.size, onFetched: onFetched);
}

Future<UriSource> _buildServerItemSource(String serverItemPath, {required int serverFileSize, required void Function(File cachedFile) onFetched}) async {
  final uri = Uri.parse(serverItemPath);
  final res = MediaUrlParseResult.parseFromUri(uri);
  final id = res.id;
  if (id == null || id.isEmpty) return AudioVideoSource.file('');

  final cacheFile = ServerCacheController.cacheFileFor(res.type, res.username, id);

  if (await cacheFile.exists()) {
    // -- kept files stay playable offline even if the server file changed since
    if (ServerCacheController.inst.isKept(serverItemPath) || await cacheFile.fileSize() == serverFileSize) {
      onFetched(cacheFile);
      return AudioVideoSource.file(cacheFile.path);
    } else {
      await cacheFile.tryDeleting();
    }
  }

  final uriDDLInfo = await MusicWebServer.baseUrlToActualUrl(
    serverItemPath,
    uri: uri,
    onFetchedIfLocal: onFetched,
  );

  if (uriDDLInfo == null) return AudioVideoSource.file('');

  if (!uriDDLInfo.allowStreamCaching) {
    return AudioVideoSource.uri(uriDDLInfo.uri, headers: uriDDLInfo.headers);
  }

  return _buildCacheableAVSource(
    uriDDLInfo.uri,
    size: null,
    headers: uriDDLInfo.headers,
    cacheFile: cacheFile,
    onFirstCacheDone: (cachedFile) {},
    onFetched: onFetched,
  );
}

class ItemPrepareConfigSelectable<Q, S extends UriSource> extends ItemPrepareConfig<Q, S> {
  final CurrentVideoConfig videoUpdateConfig;
  const ItemPrepareConfigSelectable(
    super.source, {
    required super.index,
    required super.initialPosition,
    required super.videoOptions,
    required super.audioTrackId,
    required this.videoUpdateConfig,
    super.item,
    super.itemExists,
    super.keepOldVideoSource = false,
  });
}

class _YTNetworkSourceResult {
  final UriSource finalAudioSource;
  final VideoSourceOptions? videoSourceOptions;
  final AudioStream? audioStream;
  final VideoStream? videoStream;
  final VideoStreamsResult streamsResult;
  final VideoStreamInfo? updatedInfo;
  final bool isAudioFromCache;

  const _YTNetworkSourceResult({
    required this.finalAudioSource,
    required this.videoSourceOptions,
    required this.audioStream,
    required this.videoStream,
    required this.streamsResult,
    required this.updatedInfo,
    required this.isAudioFromCache,
  });
}

class _ItemPrepareConfigYoutubeID<Q, S extends UriSource> extends ItemPrepareConfig<Q, S> {
  final AudioStream? audioStream;
  final VideoStream? videoStream;
  final AudioCacheDetails? cachedAudio;
  final NamidaVideo? cachedVideo;
  final List<NamidaVideo> allCachedVideos;
  final bool isAudioFromCache;
  final VideoStreamsResult? streamsResult;
  final VideoStreamInfo? ytNotificationVideoInfo;
  final File? ytNotificationVideoThumbnail;
  final Duration? resolvedDuration;

  /// used to upgrade streams when cached items are already assigned
  final Completer<_YTNetworkSourceResult?>? upgradeCompleter;
  final bool isVideoFile;
  final String? cachedAudioPath;
  final bool shouldReprepare;

  const _ItemPrepareConfigYoutubeID(
    super.source, {
    required super.index,
    required super.initialPosition,
    required super.videoOptions,
    required super.audioTrackId,
    required this.audioStream,
    required this.videoStream,
    required this.cachedAudio,
    required this.cachedVideo,
    required this.allCachedVideos,
    required this.isAudioFromCache,
    required this.streamsResult,
    required this.ytNotificationVideoInfo,
    required this.ytNotificationVideoThumbnail,
    required this.resolvedDuration,
    required this.upgradeCompleter,
    required this.isVideoFile,
    required this.cachedAudioPath,
    super.item,
    super.itemExists,
    super.keepOldVideoSource = false,
    required this.shouldReprepare,
  });
}

class _NoPreparedConfigException implements Exception {
  final String msg;
  const _NoPreparedConfigException(this.msg);

  @override
  String toString() => msg;
}
