part of '../sync_manager.dart';

class HistoryListensMessage extends BaseMessage {
  final SyncTrackListens listens;

  const HistoryListensMessage({
    required this.listens,
    required super.messageInfo,
  }) : super(MessageType.historyListens);

  factory HistoryListensMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return HistoryListensMessage(
      listens: SyncTrackListens.fromMap(map),
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => listens.toMap();

  @override
  String toRawInfo() => 'HistoryListens(${listens.length} listens)';

  @override
  FutureOr<int> executeOnReceived() {
    final resolved = listens.resolveItems(messageInfo.senderDeviceId, .history);
    if (SyncUtils.kAllowModification) {
      return HistoryController.inst.addTracksToHistoryImportPreventDuplicates(resolved);
    } else {
      snackyy(message: 'Importing ${resolved.length} listen | ${resolved.take(10).map((e) => e.track).toFixedList()}');
      return 0;
    }
  }
}

/// Fingerprints of the sender's tracks database. The receiver uses them to
/// translate paths into its own local paths. See [SyncPathResolver].
class TracksDbFingerprintsMessage extends BaseMessage {
  final List<dynamic> entries;

  const TracksDbFingerprintsMessage({
    required this.entries,
    required super.messageInfo,
  }) : super(MessageType.tracksDbFingerprints);

  static Future<TracksDbFingerprintsMessage> createForCurrentDevice() async {
    return TracksDbFingerprintsMessage(
      entries: await SyncPathResolver.buildLocalEntries(),
      messageInfo: await SyncUtils.createMessageInfo(.manifest),
    );
  }

  factory TracksDbFingerprintsMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return TracksDbFingerprintsMessage(
      entries: map['e'] as List,
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'e': entries,
  };

  @override
  String toRawInfo() => 'TracksDbFingerprints(${entries.length} tracks)';

  @override
  FutureOr<int> executeOnReceived() {
    SyncPathResolver.buildForDevice(messageInfo.senderDeviceId, entries);
    return 0;
  }
}

class PlayerQueueMessage extends BaseMessage {
  final Iterable<dynamic> items;
  final int queueModifiedTime;
  final int currentIndex;

  const PlayerQueueMessage({
    required this.items,
    required this.queueModifiedTime,
    required this.currentIndex,
    required super.messageInfo,
  }) : super(MessageType.playerQueue);

  static Future<PlayerQueueMessage?> createForCurrentDevice() async {
    final payload = QueueController.inst.buildPlayerQueueSyncPayload();
    if (payload == null) return null;
    return PlayerQueueMessage(
      items: payload.$1,
      queueModifiedTime: payload.$2,
      currentIndex: payload.$3,
      messageInfo: await SyncUtils.createMessageInfo(.add),
    );
  }

  factory PlayerQueueMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return PlayerQueueMessage(
      items: map['items'] as List,
      queueModifiedTime: map['qmt'] as int? ?? 0,
      currentIndex: map['i'] as int? ?? 0,
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'items': items.toFixedList(),
    'qmt': queueModifiedTime,
    'i': currentIndex,
  };

  @override
  String toRawInfo() => 'PlayerQueue(${items.length} items @$currentIndex)';

  @override
  FutureOr<int> executeOnReceived() async {
    if (!SyncUtils.kAllowModification) {
      snackyy(message: 'Importing player queue of ${items.length} items');
      return 0;
    }
    if (Player.inst.partyGate != null) return 0;
    final senderDeviceId = messageInfo.senderDeviceId;
    final didImport = await QueueController.inst.importPlayerQueue(items, queueModifiedTime, currentIndex, senderDeviceId);
    // -- a playback state may have arrived earlier & requested this queue, apply it now
    final pendingPlayback = PlaybackStateMessage._pendingByDevice.remove(senderDeviceId);
    if (pendingPlayback != null && pendingPlayback.queueModifiedTime == queueModifiedTime) {
      await pendingPlayback._apply();
    }
    return didImport ? 1 : 0;
  }
}

class PlaybackStateMessage extends BaseMessage {
  final int queueModifiedTime;
  final int queueIndex;
  final int positionMS;
  final int? durationMS;
  final bool isPlaying;

  const PlaybackStateMessage({
    required this.queueModifiedTime,
    required this.queueIndex,
    required this.positionMS,
    required this.durationMS,
    required this.isPlaying,
    required super.messageInfo,
  }) : super(MessageType.playback);

  /// received playback states waiting for their matching player queue to be imported first.
  static final _pendingByDevice = <String, PlaybackStateMessage>{};

  static const _kMinSeekDifferenceMS = 1000;

  static Future<PlaybackStateMessage?> createForCurrentDevice() async {
    if (Player.inst.currentQueue.value.isEmpty) return null;
    return PlaybackStateMessage(
      queueModifiedTime: QueueController.inst.playerQueueModifiedTime,
      queueIndex: Player.inst.currentIndex.value,
      positionMS: Player.inst.nowPlayingPosition.value,
      durationMS: Player.inst.currentItemDuration.value?.inMilliseconds,
      isPlaying: Player.inst.playWhenReady.value,
      messageInfo: await SyncUtils.createMessageInfo(.add),
    );
  }

  factory PlaybackStateMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return PlaybackStateMessage(
      queueModifiedTime: map['qmt'] as int? ?? 0,
      queueIndex: map['i'] as int? ?? 0,
      positionMS: map['pos'] as int? ?? 0,
      durationMS: map['dur'] as int?,
      isPlaying: map['pl'] as bool? ?? false,
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'qmt': queueModifiedTime,
    'i': queueIndex,
    'pos': positionMS,
    'dur': ?durationMS,
    'pl': isPlaying,
  };

  @override
  String toRawInfo() => 'PlaybackState(@$queueIndex, ${positionMS}ms, playing: $isPlaying)';

  /// counts as a change even while waiting for the queue, it gets applied once the queue arrives.
  @override
  FutureOr<int> executeOnReceived() async {
    if (!SyncUtils.kAllowModification) {
      snackyy(message: 'Importing playback state @$queueIndex (${positionMS}ms, playing: $isPlaying)');
      return 0;
    }
    if (Player.inst.partyGate != null) return 0;
    if (QueueController.inst.playerQueueModifiedTime != queueModifiedTime) {
      // -- our queue is not the sender's queue, request theirs first
      // -- & re-apply this state after it gets imported.
      final senderDeviceId = messageInfo.senderDeviceId;
      _pendingByDevice[senderDeviceId] = this;
      final msg = RequestMessage(
        msgRequestType: .playerQueue,
        messageInfo: await SyncUtils.createMessageInfo(.manifest),
        batchRef: null,
      );
      await SyncDiscovery.sendMessage(msg, senderDeviceId);
      return 1;
    }
    await _apply();
    return 1;
  }

  Future<void> _apply() async {
    final player = Player.inst;
    if (queueIndex >= 0 && queueIndex < player.currentQueue.value.length && player.currentIndex.value != queueIndex) {
      await player.skipToQueueItem(queueIndex, startPlaying: isPlaying);
    }
    final positionDiff = (player.nowPlayingPosition.value - positionMS).abs();
    if (positionDiff >= _kMinSeekDifferenceMS) {
      await player.seek(Duration(milliseconds: positionMS));
    }
    if (isPlaying != player.playWhenReady.value) {
      isPlaying ? await player.play() : await player.pause();
    }
  }
}

class TrackStatsMessage extends BaseMessage {
  final Iterable<TrackStats> stats;

  const TrackStatsMessage({
    required this.stats,
    required super.messageInfo,
  }) : super(MessageType.trackStats);

  static Future<TrackStatsMessage> createForCurrentDevice() async {
    return TrackStatsMessage(
      stats: Indexer.inst.trackStatsMap.value.values,
      messageInfo: await SyncUtils.createMessageInfo(.add),
    );
  }

  static TrackStats? _tryParse(dynamic map) {
    try {
      return TrackStats.fromJson((map as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  factory TrackStatsMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return TrackStatsMessage(
      stats: (map['e'] as List).map(_tryParse).nonNulls,
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'e': stats.map((e) => e.toJson()).toFixedList(),
  };

  @override
  String toRawInfo() => 'TrackStats(${stats.length} entries)';

  @override
  FutureOr<int> executeOnReceived() {
    if (SyncUtils.kAllowModification) {
      return Indexer.inst.importTrackStats(stats, messageInfo.senderDeviceId);
    } else {
      snackyy(message: 'Importing ${stats.length} track stats');
      return 0;
    }
  }
}

class FavouritesMessage extends BaseMessage {
  final SyncTrackListens tracks;

  const FavouritesMessage({
    required this.tracks,
    required super.messageInfo,
  }) : super(MessageType.favourites);

  factory FavouritesMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return FavouritesMessage(
      tracks: SyncTrackListens.fromMap(map),
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => tracks.toMap();

  @override
  String toRawInfo() => 'Favourites(${tracks.length} tracks)';

  @override
  FutureOr<int> executeOnReceived() async {
    final resolved = tracks.resolveItems(messageInfo.senderDeviceId, .favourites);
    if (SyncUtils.kAllowModification) {
      return PlaylistController.inst.importTracksToPlaylist(
        PlaylistController.inst.favouritesPlaylist.value,
        resolved,
      );
    } else {
      snackyy(message: 'Importing ${resolved.length} favourites | ${resolved.take(10).map((e) => e.track).toFixedList()}');
      return 0;
    }
  }
}

class LatestPlayedForSourceMessage extends BaseMessage {
  final Iterable<MapEntry<String, Map<String, dynamic>>> entries;

  const LatestPlayedForSourceMessage({
    required this.entries,
    required super.messageInfo,
  }) : super(MessageType.latestPlayedForSource);

  static Future<LatestPlayedForSourceMessage> createForCurrentDevice() async {
    return LatestPlayedForSourceMessage(
      entries: QueueController.latestPlayedForSourceManager.buildSyncEntries(),
      messageInfo: await SyncUtils.createMessageInfo(.add),
    );
  }

  static MapEntry<String, Map<String, dynamic>>? _tryParse(dynamic pair) {
    try {
      final list = pair as List;
      return MapEntry(list[0] as String, (list[1] as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  factory LatestPlayedForSourceMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return LatestPlayedForSourceMessage(
      entries: (map['e'] as List).map(_tryParse).nonNulls,
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'e': entries.map((e) => [e.key, e.value]).toFixedList(),
  };

  @override
  String toRawInfo() => 'LatestPlayedForSource(${entries.length} entries)';

  @override
  FutureOr<int> executeOnReceived() {
    if (SyncUtils.kAllowModification) {
      return QueueController.latestPlayedForSourceManager.import(entries, messageInfo.senderDeviceId);
    } else {
      snackyy(message: 'Importing ${entries.length} latest played entries');
      return 0;
    }
  }
}

class AudioConfigsMessage extends BaseMessage {
  final Iterable<MapEntry<String, PlayerConfigOverrides>> configs;

  const AudioConfigsMessage({
    required this.configs,
    required super.messageInfo,
  }) : super(MessageType.audioConfigs);

  static Future<AudioConfigsMessage> createForCurrentDevice() async {
    return AudioConfigsMessage(
      configs: Player.audioConfigs.buildSyncEntries(),
      messageInfo: await SyncUtils.createMessageInfo(.add),
    );
  }

  static MapEntry<String, PlayerConfigOverrides>? _tryParse(dynamic pair) {
    try {
      final list = pair as List;
      return MapEntry(list[0] as String, PlayerConfigOverrides.fromMap((list[1] as Map).cast<String, dynamic>()));
    } catch (_) {
      return null;
    }
  }

  factory AudioConfigsMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return AudioConfigsMessage(
      configs: (map['e'] as List).map(_tryParse).nonNulls,
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'e': configs.map((e) => [e.key, e.value.toMap()]).toFixedList(),
  };

  @override
  String toRawInfo() => 'AudioConfigs(${configs.length} entries)';

  @override
  FutureOr<int> executeOnReceived() {
    if (SyncUtils.kAllowModification) {
      return Player.audioConfigs.import(configs, messageInfo.senderDeviceId);
    } else {
      snackyy(message: 'Importing ${configs.length} audio configs');
      return 0;
    }
  }
}

class SmartPlaylistsMessage extends BaseMessage {
  final List<SmartPlaylist> playlists;
  final Map<String, dynamic>? order;

  const SmartPlaylistsMessage({
    required this.playlists,
    required this.order,
    required super.messageInfo,
  }) : super(MessageType.smartPlaylists);

  static Future<SmartPlaylistsMessage> createForCurrentDevice({required bool withOrder}) async {
    return SmartPlaylistsMessage(
      playlists: SmartPlaylistsController.inst.buildSyncEntries(),
      order: withOrder ? SmartPlaylistsController.inst.buildSyncOrder() : null,
      messageInfo: await SyncUtils.createMessageInfo(.add),
    );
  }

  static SmartPlaylist? _tryParse(dynamic map) {
    try {
      return SmartPlaylist.fromMap((map as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  factory SmartPlaylistsMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return SmartPlaylistsMessage(
      playlists: (map['e'] as List).map(_tryParse).nonNulls.toFixedList(),
      order: (map['o'] as Map?)?.cast<String, dynamic>(),
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'e': playlists.map((e) => e.toMap()).toFixedList(),
    'o': ?order,
  };

  @override
  String toRawInfo() => 'SmartPlaylists(${playlists.length} playlists)';

  @override
  FutureOr<int> executeOnReceived() {
    if (SyncUtils.kAllowModification) {
      final orderToImport = settings.sync.isPlaylistsOrderSelected ? order : null;
      return SmartPlaylistsController.inst.import(playlists, order: orderToImport);
    } else {
      snackyy(message: 'Importing ${playlists.length} smart playlists | ${playlists.map((e) => e.key).toFixedList()}');
      return 0;
    }
  }
}

/// only keys the sender changed, see `_SettingsKeysWriter.syncDelta`.
class SettingsMessage extends BaseMessage {
  final SyncDataItem item;
  final Map<String, dynamic> delta;

  const SettingsMessage({
    required this.item,
    required this.delta,
    required super.messageInfo,
  }) : super(MessageType.settings);

  static Future<SettingsMessage?> createForCurrentDevice(SyncDataItem item) async {
    final delta = settings.syncWriterOf(item).syncDelta(0);
    if (delta == null) return null;
    return SettingsMessage(
      item: item,
      delta: delta,
      messageInfo: await SyncUtils.createMessageInfo(.edit),
    );
  }

  factory SettingsMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    final item = SyncDataItem.lookupMap[map['i']];
    if (item == null) throw FormatException('unknown settings item ${map['i']}');
    return SettingsMessage(
      item: item,
      delta: (map['d'] as Map).cast<String, dynamic>(),
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'i': item.name,
    'd': delta,
  };

  @override
  String toRawInfo() => 'Settings(${item.name}, ${(delta['m'] as Map).length} keys)';

  @override
  FutureOr<int> executeOnReceived() {
    if (SyncUtils.kAllowModification) {
      return settings.syncWriterOf(item).applySyncDelta(delta);
    } else {
      snackyy(message: 'Importing ${(delta['m'] as Map).length} ${item.name} keys');
      return 0;
    }
  }
}

class PlaylistsMessage extends BaseMessage {
  final Iterable<LocalPlaylist> playlists;
  final PlaylistsSyncExtras extras;

  const PlaylistsMessage({
    required this.playlists,
    required this.extras,
    required super.messageInfo,
  }) : super(MessageType.playlists);

  factory PlaylistsMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return PlaylistsMessage(
      playlists: (map['playlists'] as List).map((e) => LocalPlaylist.fromJson(e, TrackWithDate.fromJson, SortType.sortListFromJsonList)),
      extras: PlaylistsSyncExtras.fromMap(map),
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => {
    'playlists': playlists.map((e) => e.toJson((item) => item.toJson(), SortType.sortsToJson)).toFixedList(),
    ...extras.toMap(),
  };

  @override
  FutureOr<int> executeOnReceived() async {
    final senderDeviceId = messageInfo.senderDeviceId;
    final resolved = playlists.map(
      (pl) => pl.copyWithConvertedTracks((twd) => SyncPathResolver.resolveTrackWithDate(senderDeviceId, twd, .playlists)),
    );
    if (SyncUtils.kAllowModification) {
      final controller = PlaylistController.inst;
      return extras.importInto(controller, resolved, controller.importSyncedPlaylists);
    } else {
      snackyy(message: 'Importing ${resolved.length} playlists | ${resolved.map((e) => e.name).toFixedList()}');
      return 0;
    }
  }
}

class PlaylistsManifestResponseMessage extends BaseMessage {
  final List<PlaylistManifest> available;
  final int? orderModifiedDate;
  final SyncBatchRef? batchRef;

  const PlaylistsManifestResponseMessage({
    required super.messageInfo,
    required this.available,
    required this.orderModifiedDate,
    required this.batchRef,
  }) : super(MessageType.playlistsManifestResponse);

  factory PlaylistsManifestResponseMessage.fromMap(Map<String, dynamic> map, BaseMessageInfo messageInfo) {
    return PlaylistsManifestResponseMessage(
      available: PlaylistManifest.fromMapAsList(map),
      orderModifiedDate: PlaylistsManifestResponseMessageUtils.orderModifiedDateFromMap(map),
      batchRef: SyncBatchRef.fromMap(map['br']),
      messageInfo: messageInfo,
    );
  }

  @override
  Map<String, dynamic> _encodeToMap() => PlaylistsManifestResponseMessageUtils.encodeToMap(available, orderModifiedDate, batchRef);

  @override
  FutureOr<int> executeOnReceived() async {
    await PlaylistsManifestResponseMessageUtils.sendRequiredPlaylists(
      messageInfo: messageInfo,
      available: available,
      otherOrderModifiedDate: orderModifiedDate,
      playlistsManager: PlaylistController.inst,
      tracksArePaths: true,
      batchRef: batchRef,
      createPlaylistsMessage: (playlistsToSend, extras, createdMessageInfo) => PlaylistsMessage(
        playlists: playlistsToSend,
        extras: extras,
        messageInfo: createdMessageInfo,
      ),
    );
    return 0;
  }
}
