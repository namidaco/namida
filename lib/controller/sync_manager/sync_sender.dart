part of 'sync_manager.dart';

enum SyncDataItem {
  history(needsFingerprints: true, isHeavy: false),
  historyYt(needsFingerprints: false, isHeavy: false),
  playlists(needsFingerprints: true, isHeavy: false),
  playlistsYt(needsFingerprints: false, isHeavy: false),
  favourites(needsFingerprints: true, isHeavy: false),
  favouritesYt(needsFingerprints: false, isHeavy: false),
  stats(needsFingerprints: true, isHeavy: false),
  statsYt(needsFingerprints: false, isHeavy: false),
  latestPlayedForSource(needsFingerprints: true, isHeavy: false),
  audioConfigs(needsFingerprints: true, isHeavy: false),
  smartPlaylists(needsFingerprints: false, isHeavy: false),
  playlistsOrder(needsFingerprints: false, isHeavy: false),
  videosPriority(needsFingerprints: false, isHeavy: false),
  subscriptionsYt(needsFingerprints: false, isHeavy: false),
  queues(needsFingerprints: true, isHeavy: false),
  lyrics(needsFingerprints: false, isHeavy: true),
  videosCache(needsFingerprints: false, isHeavy: true),
  audiosCache(needsFingerprints: false, isHeavy: true),
  playlistsArtworks(needsFingerprints: false, isHeavy: true),
  smartPlaylistsArtworks(needsFingerprints: false, isHeavy: true),
  playlistsArtworksYt(needsFingerprints: false, isHeavy: true),
  artworksArtists(needsFingerprints: false, isHeavy: true),
  artworksAlbums(needsFingerprints: false, isHeavy: true),
  thumbnailsYt(needsFingerprints: false, isHeavy: true),
  thumbnailsChannelsYt(needsFingerprints: false, isHeavy: true),
  playerQueue(needsFingerprints: true, isHeavy: false, isPlaybackTakeover: true),
  playback(needsFingerprints: false, isHeavy: false, isPlaybackTakeover: true),
  settingsGeneral(needsFingerprints: false, isHeavy: false),
  settingsPlayer(needsFingerprints: false, isHeavy: false),
  settingsYoutube(needsFingerprints: false, isHeavy: false),
  ;

  /// wether local track paths get sent over, requiring our tracks db
  /// fingerprints to be sent beforehand so the receiver can translate them.
  final bool needsFingerprints;

  /// wether sending this item could be slow or affect performance
  /// (dir-based items loop all their files & can carry lots of data).
  final bool isHeavy;

  /// replaces what's playing instead of adding entries, so it has nothing to count.
  final bool isPlaybackTakeover;

  const SyncDataItem({
    required this.needsFingerprints,
    required this.isHeavy,
    this.isPlaybackTakeover = false,
  });

  /// default items to sync. file-based items (except queues) are excluded,
  /// they have no cache map so building their manifests loops all files.
  /// playerQueue & playback are excluded too, they take over live playback.
  /// settings and playlists order are excluded, devices usually want their own.
  static final Set<SyncDataItem> essentialsSet =
      {
          ...SyncDataItem.values,
        }
        ..remove(SyncDataItem.lyrics)
        ..remove(SyncDataItem.videosCache)
        ..remove(SyncDataItem.audiosCache)
        ..remove(SyncDataItem.playlistsArtworks)
        ..remove(SyncDataItem.smartPlaylistsArtworks)
        ..remove(SyncDataItem.playlistsArtworksYt)
        ..remove(SyncDataItem.artworksArtists)
        ..remove(SyncDataItem.artworksAlbums)
        ..remove(SyncDataItem.thumbnailsYt)
        ..remove(SyncDataItem.thumbnailsChannelsYt)
        ..remove(SyncDataItem.playerQueue)
        ..remove(SyncDataItem.playback)
        ..remove(SyncDataItem.settingsGeneral)
        ..remove(SyncDataItem.settingsPlayer)
        ..remove(SyncDataItem.settingsYoutube)
        ..remove(SyncDataItem.playlistsOrder);

  static final lookupMap = values.asNameMap();

  List<AppPathsBackupEnum> get backupPaths => switch (this) {
    SyncDataItem.history => const [AppPathsBackupEnum.HISTORY_PLAYLIST],
    SyncDataItem.historyYt => const [AppPathsBackupEnum.YT_HISTORY_PLAYLIST],
    SyncDataItem.playlists => const [AppPathsBackupEnum.PLAYLISTS],
    SyncDataItem.playlistsYt => const [AppPathsBackupEnum.YT_PLAYLISTS],
    SyncDataItem.favourites => const [AppPathsBackupEnum.FAVOURITES_PLAYLIST],
    SyncDataItem.favouritesYt => const [AppPathsBackupEnum.YT_LIKES_PLAYLIST],
    SyncDataItem.stats => const [AppPathsBackupEnum.TRACKS_STATS_DB_INFO],
    SyncDataItem.statsYt => const [AppPathsBackupEnum.VIDEO_ID_STATS_DB_INFO],
    SyncDataItem.latestPlayedForSource => const [AppPathsBackupEnum.LATEST_PLAYED_FOR_SOURCE],
    SyncDataItem.audioConfigs => const [AppPathsBackupEnum.AUDIO_CONFIGS],
    SyncDataItem.smartPlaylists => const [AppPathsBackupEnum.SMART_PLAYLISTS],
    SyncDataItem.videosPriority => const [AppPathsBackupEnum.CACHE_VIDEOS_PRIORITY],
    SyncDataItem.subscriptionsYt => const [AppPathsBackupEnum.YT_SUBSCRIPTIONS, AppPathsBackupEnum.YT_SUBSCRIPTIONS_GROUPS_ALL],
    SyncDataItem.queues => const [AppPathsBackupEnum.QUEUES],
    SyncDataItem.lyrics => const [AppPathsBackupEnum.LYRICS],
    SyncDataItem.videosCache => const [AppPathsBackupEnum.VIDEOS_CACHE, AppPathsBackupEnum.VIDEOS_CACHE_DB_INFO],
    SyncDataItem.audiosCache => const [AppPathsBackupEnum.AUDIOS_CACHE],
    SyncDataItem.playlistsArtworks => const [AppPathsBackupEnum.PLAYLISTS_ARTWORKS],
    SyncDataItem.smartPlaylistsArtworks => const [AppPathsBackupEnum.SMART_PLAYLISTS_ARTWORKS],
    SyncDataItem.playlistsArtworksYt => const [AppPathsBackupEnum.YT_PLAYLISTS_ARTWORKS],
    SyncDataItem.artworksArtists => const [AppPathsBackupEnum.ARTWORKS_ARTISTS],
    SyncDataItem.artworksAlbums => const [AppPathsBackupEnum.ARTWORKS_ALBUMS],
    SyncDataItem.thumbnailsYt => const [AppPathsBackupEnum.YT_THUMBNAILS],
    SyncDataItem.thumbnailsChannelsYt => const [AppPathsBackupEnum.YT_THUMBNAILS_CHANNELS],
    SyncDataItem.playerQueue => const [AppPathsBackupEnum.LATEST_QUEUE],
    SyncDataItem.playlistsOrder || SyncDataItem.playback => const [],
    SyncDataItem.settingsGeneral => const [AppPathsBackupEnum.SETTINGS],
    SyncDataItem.settingsPlayer => const [AppPathsBackupEnum.SETTINGS_PLAYER],
    SyncDataItem.settingsYoutube => const [AppPathsBackupEnum.SETTINGS_YOUTUBE],
  };
}

class SyncSender extends RxNotifier {
  static final inst = SyncSender._();
  SyncSender._();

  /// `{deviceId: Indexer.libraryRevision}` our fingerprints were last sent for.
  final _fingerprintsSentRevisions = <String, int>{};
  final _fingerprintsSendings = <String, Future<void>>{};
  final _sendingToDeviceIds = <String>{};

  bool isSendingTo(String deviceId) => _sendingToDeviceIds.contains(deviceId);
  bool get isSendingAny => _sendingToDeviceIds.isNotEmpty;

  void _refresh() => super.refresh();

  void onDeviceDisconnected(String deviceId) {
    _fingerprintsSentRevisions.remove(deviceId);
    SyncPathResolver.clearForDevice(deviceId);
    SyncActionsLog.inst.onDeviceDisconnected(deviceId);

    // -- releases anything still awaiting something from us
    SyncBatch.abortForDevice(deviceId);
    SyncDiscovery.clearProgressFor(deviceId);
    SyncIncomingSummary.inst.clearForDevice(deviceId);
  }

  /// sends local tracks db fingerprints once per connection and again after our library changed,
  /// so the receiver can translate our paths into theirs. see [SyncPathResolver].
  Future<void> ensureFingerprintsSent(String deviceId) {
    final sending = _fingerprintsSendings[deviceId];
    if (sending != null) return sending;
    final sentRevision = _fingerprintsSentRevisions[deviceId];
    if (sentRevision == Indexer.inst.libraryRevision) return Future.value();
    return resendFingerprints(deviceId);
  }

  Future<void> resendFingerprints(String deviceId) {
    final sending = _fingerprintsSendings[deviceId];
    if (sending != null) return sending;
    final newSending = _sendFingerprints(deviceId).whenComplete(() {
      // -- no arrow, it would return this same future and whenComplete would wait on itself forever
      _fingerprintsSendings.remove(deviceId);
    });
    _fingerprintsSendings[deviceId] = newSending;
    return newSending;
  }

  Future<void> _sendFingerprints(String deviceId) async {
    final revision = Indexer.inst.libraryRevision;
    final msg = await TracksDbFingerprintsMessage.createForCurrentDevice();
    await SyncDiscovery.sendMessage(msg, deviceId);
    _fingerprintsSentRevisions[deviceId] = revision;
  }

  Future<void> sendItemsToAllConnected(List<SyncDataItem> items, {required bool isManual}) async {
    final deviceIds = SyncDiscovery.getAllConnectedDeviceIdsSet();
    await Future.wait(deviceIds.map((deviceId) => sendItemsToDevice(items, deviceId, isManual: isManual)));
  }

  /// asks [deviceId] to send us [items], see [SyncItemsRequestMessage].
  Future<void> requestItemsFromDevice(List<SyncDataItem> items, String deviceId, {required bool isManual}) async {
    if (items.isEmpty) return;
    try {
      final msg = await SyncItemsRequestMessage.createForCurrentDevice(items, isManual: isManual);
      await SyncDiscovery.sendMessage(msg, deviceId);
    } catch (e, st) {
      final deviceName = settings.sync.deviceIdNames.value[deviceId] ?? deviceId;
      snackyy(message: '${lang.failed}: "$deviceName": $e', isError: true);
      logger.error('Error requesting items from "$deviceName"', e: e, st: st);
    }
  }

  /// both directions: requests [items] from the device first (so their sending
  /// overlaps ours), then sends our [items] to them.
  /// playback only goes from us to them, applying each other's would swap the devices.
  Future<void> syncWithDevice(List<SyncDataItem> items, String deviceId, {required bool isManual}) async {
    final itemsToRequest = items.where((e) => !e.isPlaybackTakeover).toFixedList();
    await requestItemsFromDevice(itemsToRequest, deviceId, isManual: isManual);
    await sendItemsToDevice(items, deviceId, isManual: isManual);
  }

  // ==================== auto sync ====================

  Timer? _autoSyncTimer;

  void setupAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
    final intervalMinutes = settings.sync.autoSyncIntervalMinutes.value;
    if (intervalMinutes <= 0) return;
    _autoSyncTimer = Timer.periodic(Duration(minutes: intervalMinutes), (_) => _autoSyncTick());
  }

  Future<void> _autoSyncTick() async {
    final deviceIds = SyncDiscovery.getAllConnectedDeviceIdsSet();
    if (deviceIds.isEmpty) return;
    final syncItems = settings.sync.syncItems.value;
    final items = SyncDataItem.values.where((e) => !e.isPlaybackTakeover && syncItems.contains(e)).toList();
    if (items.isEmpty) return;
    for (final deviceId in deviceIds) {
      if (isSendingTo(deviceId)) continue; // -- a manual send is already running
      await syncWithDevice(items, deviceId, isManual: false);
    }
  }

  /// [isManual] makes the receiver show a summary once done, see [SyncIncomingSummary].
  Future<void> sendItemsToDevice(List<SyncDataItem> items, String deviceId, {required bool isManual}) async {
    if (items.isEmpty) return;
    _sendingToDeviceIds.add(deviceId);
    _refresh();
    final batch = await SyncBatch.start(deviceId, items, isManual: isManual);
    final withPlaylistsOrder = batch.items.contains(SyncDataItem.playlistsOrder);
    try {
      for (final item in batch.items) {
        batch.markItemActive(item);
        final msg = await _buildMessageForItem(item, batch.refFor(item), withPlaylistsOrder: withPlaylistsOrder);
        if (msg != null) {
          await _sendItem(item, msg, deviceId);
          if (msg.type.isManifestRequest) continue;
        }
        batch.markItemDone(item); // -- nothing to send, or already sent
      }
      await batch.completion;
      if (batch.isAllDone) EggHunt.collect(NamidaEgg.twins);
    } catch (e, st) {
      batch.finish();
      final deviceName = settings.sync.deviceIdNames.value[deviceId] ?? deviceId;
      snackyy(message: '${lang.failed}: "$deviceName": $e', isError: true);
      logger.error('Error sending to "$deviceName"', e: e, st: st);
    } finally {
      _sendingToDeviceIds.remove(deviceId);
      _refresh();
    }
  }

  Future<BaseMessage?> _buildMessageForItem(SyncDataItem item, SyncBatchRef batchRef, {required bool withPlaylistsOrder}) async {
    return switch (item) {
      SyncDataItem.history => HistoryListensMessage(
        listens: SyncTrackListens.fromItems(HistoryController.inst.historyTracks),
        messageInfo: await SyncUtils.createMessageInfo(.add),
      ),
      SyncDataItem.historyYt => YTHistoryListensMessage(
        listens: SyncYTListens.fromItems(YoutubeHistoryController.inst.historyTracks),
        messageInfo: await SyncUtils.createMessageInfo(.add),
      ),
      SyncDataItem.playlists => RequestMessage(
        msgRequestType: .playlistsManifest,
        messageInfo: await SyncUtils.createMessageInfo(.manifest),
        batchRef: batchRef,
        withOrder: withPlaylistsOrder,
      ),
      SyncDataItem.playlistsYt => RequestMessage(
        msgRequestType: .ytPlaylistsManifest,
        messageInfo: await SyncUtils.createMessageInfo(.manifest),
        batchRef: batchRef,
        withOrder: withPlaylistsOrder,
      ),
      SyncDataItem.favourites => FavouritesMessage(
        tracks: SyncTrackListens.fromItems(PlaylistController.inst.favouritesPlaylist.value.tracks),
        messageInfo: await SyncUtils.createMessageInfo(.add),
      ),
      SyncDataItem.favouritesYt => YTLikesMessage(
        likes: SyncYTListens.fromItems(YoutubePlaylistController.inst.favouritesPlaylist.value.tracks),
        messageInfo: await SyncUtils.createMessageInfo(.add),
      ),
      SyncDataItem.stats => await TrackStatsMessage.createForCurrentDevice(),
      SyncDataItem.statsYt =>
        SyncUtils.kUseDbEntriesSync
            ? await DbManifestRequestMessage.create(AppPathsBackupEnum.VIDEO_ID_STATS_DB_INFO, batchRef)
            : await DbFileMessage.create(AppPathsBackupEnum.VIDEO_ID_STATS_DB_INFO),
      SyncDataItem.latestPlayedForSource => await LatestPlayedForSourceMessage.createForCurrentDevice(),
      SyncDataItem.audioConfigs => await AudioConfigsMessage.createForCurrentDevice(),
      SyncDataItem.smartPlaylists => await SmartPlaylistsMessage.createForCurrentDevice(withOrder: withPlaylistsOrder),
      SyncDataItem.playlistsOrder => null, // -- goes with the playlists messages
      SyncDataItem.videosPriority =>
        SyncUtils.kUseDbEntriesSync
            ? await DbManifestRequestMessage.create(AppPathsBackupEnum.CACHE_VIDEOS_PRIORITY, batchRef)
            : await DbFileMessage.create(AppPathsBackupEnum.CACHE_VIDEOS_PRIORITY),
      SyncDataItem.subscriptionsYt => await YTSubscriptionsMessage.createForCurrentDevice(),
      SyncDataItem.queues => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.QUEUES, batchRef),
      SyncDataItem.lyrics => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.LYRICS, batchRef),
      SyncDataItem.videosCache => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.VIDEOS_CACHE, batchRef),
      SyncDataItem.audiosCache => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.AUDIOS_CACHE, batchRef),
      SyncDataItem.playlistsArtworks => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.PLAYLISTS_ARTWORKS, batchRef),
      SyncDataItem.smartPlaylistsArtworks => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.SMART_PLAYLISTS_ARTWORKS, batchRef),
      SyncDataItem.playlistsArtworksYt => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.YT_PLAYLISTS_ARTWORKS, batchRef),
      SyncDataItem.artworksArtists => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.ARTWORKS_ARTISTS, batchRef),
      SyncDataItem.artworksAlbums => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.ARTWORKS_ALBUMS, batchRef),
      SyncDataItem.thumbnailsYt => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.YT_THUMBNAILS, batchRef),
      SyncDataItem.thumbnailsChannelsYt => await DirFilesManifestRequestMessage.create(AppPathsBackupEnum.YT_THUMBNAILS_CHANNELS, batchRef),
      SyncDataItem.playerQueue => await PlayerQueueMessage.createForCurrentDevice(),
      SyncDataItem.playback => await PlaybackStateMessage.createForCurrentDevice(),
      SyncDataItem.settingsGeneral || SyncDataItem.settingsPlayer || SyncDataItem.settingsYoutube => await SettingsMessage.createForCurrentDevice(item),
    };
  }

  Future<void> _sendItem(SyncDataItem item, BaseMessage? msg, String deviceId) async {
    if (msg == null) return; // -- nothing to send (ex: no latest queue)

    if (item.needsFingerprints) await ensureFingerprintsSent(deviceId);

    await SyncDiscovery.sendMessage(msg, deviceId);

    // -- companion messages
    if (item == SyncDataItem.subscriptionsYt) {
      final groupsMsg = await YTSubscriptionsGroupsMessage.createForCurrentDevice();
      await SyncDiscovery.sendMessage(groupsMsg, deviceId);
    }
  }
}
