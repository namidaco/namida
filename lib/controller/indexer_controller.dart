import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import 'package:audio_service/audio_service.dart';
import 'package:intl/intl.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:on_audio_query/on_audio_query.dart';

import 'package:namida/class/artist_identities.dart';
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/folder.dart';
import 'package:namida/class/library_group.dart';
import 'package:namida/class/library_item_map.dart';
import 'package:namida/class/progress_percentage.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/directory_index.dart';
import 'package:namida/controller/edit_delete_controller.dart';
import 'package:namida/controller/folders_controller.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/music_web_server/music_web_server_base.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/platform/tags_extractor/tags_extractor.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/settings_search_controller.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/controller/tagger_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dirs_file_filter.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/library/track_tile.dart';
import 'package:namida/ui/widgets/settings/indexer_settings.dart';

part 'indexer_artwork_extract_strategies.dart';
part 'indexer_duplicate_files.dart';
part 'indexer_favourites_sorting.dart';
part 'indexer_filtered_files.dart';

class Indexer<T extends Track> {
  static Indexer get inst => _instance;
  static final Indexer _instance = Indexer._internal();
  Indexer._internal();

  bool get _defaultUseMediaStore => NamidaFeaturesVisibility.onAudioQueryAvailable && settings.useMediaStore.value;
  bool get _includeVideosAsTracks => settings.includeVideos.value;
  bool get _isArtworkCachingEnabled => settings.cacheArtworks.value;
  bool get isNetworkArtworkCachingEnabled => true;

  Future<void> _clearTracksDBAndReOpen() async {
    await _tracksDBManager.deleteEverything();
  }

  late final _tracksDBManager = DBWrapper.openFromInfo(
    fileInfo: AppPaths.TRACKS_DB_INFO,
    config: const DBConfig(
      createIfNotExist: true,
      batchWritesDelay: Duration(milliseconds: 200),
    ),
  );
  late final _externalTracksDBManager = DBWrapper.openFromInfo(
    fileInfo: AppPaths.TRACKS_EXTERNAL_DB_INFO,
    config: const DBConfig(
      createIfNotExist: true,
    ),
  );
  late final _trackStatsDBManager = DBWrapper.openFromInfo(
    fileInfo: AppPaths.TRACKS_STATS_DB_INFO,
    config: const DBConfig(
      createIfNotExist: true,
      // -- somehow the only db having issues with being closed in the important times
      autoDisposeTimerDuration: null,
    ),
  );

  final isIndexing = false.obs;

  late final indexingProgress = ProgressPercentage(_indexingDoneCount, _indexingTotalCount);
  final _indexingDoneCount = 0.obs;
  final _indexingTotalCount = 0.obs;

  final allAudioFiles = <String>{}.obs;
  final networkTracksCount = 0.obs;
  final filteredForSizeDurationTracks = 0.obs;
  final duplicatedTracksLength = 0.obs;
  final tracksExcludedByNoMedia = 0.obs;

  final artworksInStorage = 0.obs;
  // final colorPalettesInStorage = 0.obs;

  final artworksSizeInStorage = 0.obs;

  final mainMapsGroup = LibraryGroup<T>();
  LibraryItemMapRaw<AlbumIdentifierWrapper> get mainMapAlbums => mainMapsGroup.mainMapAlbums;
  LibraryArtistsMap get mainMapArtists => mainMapsGroup.mainMapArtists;
  LibraryArtistsMap get mainMapAlbumArtists => mainMapsGroup.mainMapAlbumArtists;
  LibraryArtistsMap get mainMapComposer => mainMapsGroup.mainMapComposer;
  LibraryItemMap get mainMapGenres => mainMapsGroup.mainMapGenres;
  LibraryItemMap get mainMapStyles => mainMapsGroup.mainMapStyles;
  LibraryItemMap get mainMapLanguages => mainMapsGroup.mainMapLanguages;
  RxMap<Folder, List<T>> get mainMapFoldersTracksAndVideos => mainMapsGroup.mainMapFoldersTracksAndVideos;
  RxMap<Folder, List<T>> get mainMapFoldersTracks => mainMapsGroup.mainMapFoldersTracks;
  RxMap<VideoFolder, List<Video>> get mainMapFoldersVideos => mainMapsGroup.mainMapFoldersVideos;

  LibraryArtistsMap getArtistMapFor(MediaType type) {
    return switch (type) {
      MediaType.artist => Indexer.inst.mainMapArtists,
      MediaType.albumArtist => Indexer.inst.mainMapAlbumArtists,
      MediaType.composer => Indexer.inst.mainMapComposer,
      _ => Indexer.inst.mainMapArtists,
    };
  }

  LibraryItemMap getGenreMapFor(MediaType type) {
    return switch (type) {
      MediaType.genre => Indexer.inst.mainMapGenres,
      MediaType.style => Indexer.inst.mainMapStyles,
      MediaType.language => Indexer.inst.mainMapLanguages,
      _ => Indexer.inst.mainMapGenres,
    };
  }

  final tracksInfoList = <T>[].obs;

  /// tracks map used for lookup
  var allTracksMappedByPath = <String, TrackExtended>{};

  /// goes up when [allTracksMappedByPath] gets tracks added, removed or re-tagged, lyrics edits excluded.
  int libraryRevision = 0;

  var externalTracksMappedByPath = <String, TrackExtended>{};
  final trackStatsMap = <Track, TrackStats>{}.obs;

  Map<Folder, String>? _allFolderCovers; // {directoryPath, imagePath}
  var allTracksMappedByYTID = <String, List<T>>{};

  late final _audioQuery = OnAudioQuery();

  List<T> recentlyAddedTracksSorted() {
    final alltracks = tracksInfoList.value.toList();
    alltracks.sortByAltsPrecomputed(
      [
        (tr) => tr.toTrackExt().dateAdded,
        (tr) => tr.toTrackExt().dateModified,
      ],
      reverse: true,
    );
    return alltracks;
  }

  bool get didListFolderCovers => _allFolderCovers != null;

  String? getFallbackFolderArtworkPath({required Folder folder}) {
    return this._allFolderCovers?[folder]; // folder hash already resolves extra/removed path separator
  }

  bool imageObtainedBefore(String imagePath) => _pendingArtworksCompressed[imagePath] != null || _pendingArtworksFullRes[imagePath] != null;

  /// {imagePath: (TrackExtended, id)};
  final _backupMediaStoreIDS = <String, (Track, int)>{};
  static const _kArtworksBytesMapMaxEntries = 60;
  final artworksBytesMap = <String, Uint8List?>{};
  final artworksFilesMap = <String, File?>{};

  void _putArtworkBytes(String key, Uint8List? bytes) {
    final map = artworksBytesMap;
    if (map.length >= _kArtworksBytesMapMaxEntries) map.remove(map.keys.first);
    map[key] = bytes;
  }

  final _pendingArtworksCompressed = <String, Completer<void>>{};
  final _pendingArtworksFullRes = <String, Completer<void>>{};

  Future<FArtwork> getArtwork({
    required String? imagePath,
    Track? track,
    bool checkFileFirst = true,
    required bool compressed,
    int? size,
  }) async {
    if (imagePath == null && track == null) return FArtwork.dummy();

    // -- custom artwork paths must never get the track art written into them
    if (track != null && imagePath != null && imagePath != track.pathToImage) track = null;

    final strategy = _getArtworkStrategy(
      imagePath: imagePath,
      track: track,
    );

    return await strategy.getArtwork(
      imagePath: imagePath,
      track: track,
      checkFileFirst: checkFileFirst,
      size: size,
      compressed: compressed,
    );
  }

  _ArtworkExtractStrategy _getArtworkStrategy({
    required String? imagePath,
    required Track? track,
  }) {
    // -- network tracks
    if (track != null && track.isNetwork) {
      return _NetworkBasedArtworkExtractStrategy(this);
    }

    // -- media store available
    if (_defaultUseMediaStore && imagePath != null) {
      return _MediaStoreArtworkExtractStrategy(this);
    }

    // -- file based
    return _FileBasedArtworkExtractStrategy(this);
  }

  Future<void> prepareTracksFile({bool startupBoost = false}) async {
    if (startupBoost) {
      final completer = Completer<void>();
      unawaited(_prepareTracksFile(completer));
      return await completer.future;
    } else {
      return await _prepareTracksFile();
    }
  }

  Future<void> _prepareTracksFile([Completer<void>? completer]) async {
    _fetchMediaStoreTracks(); // to fill ids map
    if (settings.preventDuplicatedTracks.value) unawaited(_duplicates.load());

    final tracksDBPath = AppPaths.TRACKS_DB_INFO.file.path;
    if (await File(tracksDBPath).exists() || await File(AppPaths.TRACKS_OLD).existsAndValid()) {
      isIndexing.value = true;
      // -- only block load if the track file exists..
      final didLoad = await _readTrackData(completer);
      await sortMediaTracksAndSubListsAfterHistoryPrepared();
      await _sortAll();
      isIndexing.value = false;

      if (!didLoad) return; // -- a re-index would clear the db

      if (tracksInfoList.value.isEmpty) {
        refreshLibraryAndCheckForDiff(forceReIndex: true);
      } else if (settings.refreshOnStartup.value) {
        this.refreshLibraryAndCheckForDiff(allowDeletion: false, showFinishedSnackbar: false, reorganizeIfUnchanged: false);
      } else {
        // main reason is to refresh fallback cover
        this.getAudioFiles();
      }
    } else {
      // -- otherwise it get into normally and start indexing.
      await File(tracksDBPath).create();
      completer?.completeIfWasnt();
      refreshLibraryAndCheckForDiff(forceReIndex: true, useMediaStore: _defaultUseMediaStore);
    }

    // -- only after the library loaded, an empty one would get a full re-index
    NamidaChannel.inst.listenLibraryRefreshRequests(_onLibraryRefreshRequested);
  }

  bool _isLibraryRefreshRequestQueued = false;

  void _onLibraryRefreshRequested() {
    if (isIndexing.value) {
      _isLibraryRefreshRequestQueued = true;
      return;
    }
    _refreshAfterOutsideChanges();
  }

  /// the listing only imports new m3u files, known ones are re-read here.
  Future<void> _refreshAfterOutsideChanges() async {
    await refreshLibraryAndCheckForDiff(allowDeletion: false, showFinishedSnackbar: false, reorganizeIfUnchanged: false);
    await PlaylistController.inst.waitForM3UPlaylistsLoad;
    await PlaylistController.inst.prepareM3UPlaylists();
  }

  void rebuildTracksAfterSplitConfigChanges() => _rederiveAllTracks();

  void rebuildTracksAfterExtractFeatArtistChanges() => _rederiveAllTracks();

  Future<void> _rederiveAllTracks() async {
    final splitConfig = _createSplitConfig();
    allTracksMappedByPath.updateAll((_, trExt) => trExt.rederive(splitConfig));
    libraryRevision++;
    externalTracksMappedByPath.updateAll((_, trExt) => trExt.rederive(splitConfig));
    await _afterIndexing();
    tracksInfoList.refresh();
    SearchSortController.inst.refreshPortsIfNecessary();
  }

  void resortAllAfterSortKeysChange() async {
    SearchSortController.inst.disposeMediaResources(MediaType.track);
    await _afterIndexing();
    tracksInfoList.refresh();
  }

  Future<void> refreshLibraryAndCheckForDiff({
    DirsFileFilterResult? currentFiles,
    bool forceReIndex = false,
    bool? useMediaStore,
    bool allowDeletion = true,
    bool showFinishedSnackbar = true,
    bool reorganizeIfUnchanged = true,
  }) async {
    if (isIndexing.value) {
      snackyy(title: lang.note, message: lang.anotherProcessIsRunning);
      return;
    }

    _indexingDoneCount.value = 0;
    _indexingTotalCount.value = 0;
    isIndexing.value = true;
    useMediaStore ??= _defaultUseMediaStore;

    IndexerFilesDiff? differenceStats;

    try {
      final tracksCountBefore = tracksInfoList.value.length;
      final tracksAddOrUpdateCountBefore = _tracksAddOrUpdateCount;
      if (forceReIndex || tracksInfoList.isEmpty) {
        await _fetchAllSongsAndWriteToFile(
          filesDiff: null,
          forceReIndex: true,
          useMediaStore: useMediaStore,
        );
      } else {
        currentFiles ??= await getAudioFilesForRefresh();
        final difference = await getPathsDifference(currentFiles);
        differenceStats = allowDeletion ? difference : difference.withoutDeletedPaths();

        await _fetchAllSongsAndWriteToFile(
          filesDiff: differenceStats,
          forceReIndex: false,
          useMediaStore: useMediaStore,
        );
      }

      final didChange = _tracksAddOrUpdateCount != tracksAddOrUpdateCountBefore || tracksInfoList.value.length != tracksCountBefore;
      if (didChange || reorganizeIfUnchanged) await _afterIndexing();
      await _tracksDBManager.checkpoint().ignoreError();
    } finally {
      isIndexing.value = false;
      if (_isLibraryRefreshRequestQueued) {
        _isLibraryRefreshRequestQueued = false;
        _refreshAfterOutsideChanges();
      }
    }

    final isEmpty = tracksInfoList.value.isEmpty;
    if (showFinishedSnackbar || isEmpty) {
      if (isEmpty) {
        snackyy(
          title: lang.done,
          message: lang.noTracksFound,
          button: SnackbarButton(
            text: lang.addFolder,
            function: () {
              SettingsSearchController.inst
                  .onResultTap(
                    settingPage: SettingSubpageEnum.indexer,
                    key: IndexerSettings.addFolder,
                    context: namida.context!,
                  )
                  .ignoreError();
              const IndexerSettings().promptAddFolderType();
            },
          ),
        );
      } else {
        final msgParts = [lang.finishedUpdatingLibrary];
        if (differenceStats != null) {
          int newFilesLength = 0;
          int deletedFilesLength = 0;
          // -- only show actual stats since filtering can apply to new paths
          // -- eg: there could be 10 new files, but were filtered so it's false to say 10 new files were added

          for (final n in differenceStats.newPaths) {
            if (allTracksMappedByPath.containsKey(n)) {
              newFilesLength++;
            }
          }
          for (final n in differenceStats.deletedPaths) {
            if (!allTracksMappedByPath.containsKey(n)) {
              deletedFilesLength++;
            }
          }
          final modifiedFilesLength = differenceStats.modifiedPaths.length;

          if (newFilesLength == 0 && deletedFilesLength == 0 && modifiedFilesLength == 0) {
            msgParts.add('${lang.local}: ${lang.noChangesFound}');
          } else {
            msgParts.add('${lang.newLabel}: ${newFilesLength.displayFilesKeyword}');
            msgParts.add('${lang.changed}: ${modifiedFilesLength.displayFilesKeyword}');
            msgParts.add('${lang.deleted}/${lang.filtered}: ${deletedFilesLength.displayFilesKeyword}');
          }
          void addIfNonZero(String text, int value) {
            if (value > 0) {
              msgParts.add('$text: $value');
            }
          }

          addIfNonZero(lang.duplicatedTracks, this.duplicatedTracksLength.value);
          addIfNonZero(lang.tracksExcludedByNomedia, this.tracksExcludedByNoMedia.value);
          addIfNonZero(lang.filteredBySizeAndDuration, this.filteredForSizeDurationTracks.value);
        }
        snackyy(title: lang.done, message: msgParts.join('\n'), displayDuration: SnackDisplayDuration.veryLong);
      }
    }
  }

  /// Adds all tracks inside [tracksInfoList] to their respective album, artist, etc..
  /// & sorts all media.
  Future<void> _afterIndexing() async {
    final mediaSorters = {for (final e in MediaType.values) e: SearchSortController.inst.getMediaTracksSortingComparables(e)};
    this.mainMapsGroup.fillAll(tracksInfoList.value, (tr) => tr.toTrackExt(), settings.albumIdentifiers.value);
    QueueController.latestPlayedForSourceManager.migrateSources();
    this.mainMapsGroup.sortAllSync(mediaSorters, tracksInfoList.value);
    this.mainMapsGroup.refreshAll();
    FoldersController.tracksAndVideos.onMapChanged(mainMapFoldersTracksAndVideos.value);
    FoldersController.tracks.onMapChanged(mainMapFoldersTracks.value);
    FoldersController.videos.onMapChanged(mainMapFoldersVideos.value);
    _refreshMediaTracksSubListsAfterSort(mediaSorters.keys);

    await _sortAll();
  }

  Future<void> sortMediaTracksSubLists(List<MediaType> medias) async {
    final sorters = {for (final e in medias) e: SearchSortController.inst.getMediaTracksSortingComparables(e)};
    this.mainMapsGroup.sortAllSync(sorters, tracksInfoList.value);
    _refreshMediaTracksSubListsAfterSort(sorters.keys); // -- vip vro
    this.mainMapsGroup.refreshAll(); // to refresh sublists as well
  }

  void _refreshMediaTracksSubListsAfterSort(Iterable<MediaType> sortedMedias) {
    for (final e in sortedMedias) {
      final fn = switch (e) {
        MediaType.track => SearchSortController.inst.refreshTrackSearchList,
        MediaType.album ||
        MediaType.artist ||
        MediaType.albumArtist ||
        MediaType.composer ||
        MediaType.genre ||
        MediaType.style ||
        MediaType.language => () => SearchSortController.inst.searchMedia(e.toLibraryTab().textSearchController?.text ?? '', e),
        MediaType.folder => FoldersController.tracksAndVideos.refreshAfterSorting,
        MediaType.folderMusic => FoldersController.tracks.refreshAfterSorting,
        MediaType.folderVideo => FoldersController.videos.refreshAfterSorting,
        _ => null,
      };
      fn?.call();
    }
  }

  List<MediaType> _getMediaTypeSortThatDependOnHistory() {
    final requiredToSort = <MediaType>[];
    for (final e in settings.mediaItemsTrackSorting.value.entries) {
      for (final sort in e.value.types()) {
        if (sort.requiresHistory) {
          requiredToSort.add(e.key);
          break;
        }
      }
    }
    return requiredToSort;
  }

  late final _favouritesSorting = _FavouritesSorting<T>(this);

  /// null [tracks] means the favourites were replaced as a whole.
  void onFavouritesChanged(Iterable<T>? tracks) => _favouritesSorting.onChanged(tracks);

  /// [track] keeps its position in lists sorted by favourites until the current page changes.
  void deferFavouriteSorting(T track) => _favouritesSorting.defer(track);

  /// re-sorts media subtracks that depend on history.
  Future<void> sortMediaTracksAndSubListsAfterHistoryPrepared() async {
    if (HistoryController.inst.isHistoryLoaded && this.mainMapsGroup.didFill) {
      final requiredToSort = _getMediaTypeSortThatDependOnHistory();
      await sortMediaTracksSubLists(requiredToSort);

      for (final e in MediaType.values) {
        final sortRequiresHistory = switch (e) {
          MediaType.track => settings.mediaItemsTrackSorting.value[MediaType.track]?.firstType?.requiresHistory ?? false,
          MediaType.album ||
          MediaType.artist ||
          MediaType.albumArtist ||
          MediaType.composer ||
          MediaType.genre ||
          MediaType.style ||
          MediaType.language ||
          MediaType.playlist => settings.groupSortingOf(e).types().any((sort) => sort.requiresHistory),
          MediaType.folder => settings.mediaItemsTrackSorting.value[MediaType.folder]?.firstType?.requiresHistory ?? false,
          MediaType.folderMusic => settings.mediaItemsTrackSorting.value[MediaType.folderMusic]?.firstType?.requiresHistory ?? false,
          MediaType.folderVideo => settings.mediaItemsTrackSorting.value[MediaType.folderVideo]?.firstType?.requiresHistory ?? false,
          MediaType.mood => false,
          MediaType.tag => false,
          MediaType.rating => false,
        };
        if (sortRequiresHistory) SearchSortController.inst.sortMedia(e);
      }
    }
  }

  Future<void> _sortAll() => SearchSortController.inst.sortAll();

  /// Removes Specific tracks from their corresponding media, useful when updating track metadata or reindexing a track.
  void _removeThisTrackFromAlbumGenreArtistEtc(Track tr) {
    final trExt = tr.toTrackExt();
    void removeAndDeleteEmpty<K>(Map<K, List<Track>> map, K key) {
      final list = map[key];
      if (list != null) {
        list.remove(tr);
        if (list.isEmpty) {
          map.remove(key);
        }
      }
    }

    for (var identifier in trExt.albumsIdentifiersModified) {
      removeAndDeleteEmpty(mainMapAlbums.value, identifier);
    }
    final artistIdentities = mainMapsGroup.artistIdentities;
    for (var name in trExt.artistsList) {
      removeAndDeleteEmpty(mainMapArtists.value, artistIdentities.artistOf(trExt, name));
    }
    for (var name in trExt.albumArtistsList) {
      removeAndDeleteEmpty(mainMapAlbumArtists.value, artistIdentities.albumArtistOf(trExt, name));
    }
    for (var name in trExt.composersList) {
      removeAndDeleteEmpty(mainMapComposer.value, ArtistIdentifier(name));
    }
    for (var genre in trExt.genresList) {
      removeAndDeleteEmpty(mainMapGenres.value, genre);
    }
    for (var style in trExt.stylesList) {
      removeAndDeleteEmpty(mainMapStyles.value, style);
    }
    for (var language in trExt.languagesList) {
      removeAndDeleteEmpty(mainMapLanguages.value, language);
    }

    tr is Video ? removeAndDeleteEmpty(mainMapFoldersVideos.value, tr.folder) : removeAndDeleteEmpty(mainMapFoldersTracks.value, tr.folder);
    removeAndDeleteEmpty(mainMapFoldersTracksAndVideos.value, tr.folder);
  }

  void _addTheseTracksToAlbumGenreArtistEtc(Map<TrackExtended, TrackExtended?> tracksMap) {
    final changes = mainMapsGroup.updateTracksSync(tracksMap, settings.albumIdentifiers.value);
    final didArtistCreditsChange = tracksMap.entries.any((e) {
      final oldTrack = e.value;
      return oldTrack == null ? ArtistIdentities.hasArtistIds(e.key) : ArtistIdentities.didCreditsChange(oldTrack, e.key);
    });
    if (didArtistCreditsChange) _updateArtistIdentities(changes);
    _onGroupsChanged(changes);
  }

  LibraryGroupChanges _updateArtistIdentities([LibraryGroupChanges? previousChanges]) {
    final changes = mainMapsGroup.updateArtistIdentities(tracksInfoList.value, (tr) => tr.toTrackExt(), previousChanges);
    QueueController.latestPlayedForSourceManager.migrateArtistSources();
    return changes;
  }

  void _onGroupsChanged(LibraryGroupChanges changes) {
    final changedMedias = changes.changedMedias;
    final mediaSorters = {for (final e in changedMedias) e: SearchSortController.inst.getMediaTracksSortingComparables(e)};
    mainMapsGroup.sortChangedSync(changes, mediaSorters);
    SearchSortController.inst.sortChangedGroups(changes); // main list sorting
    mainMapsGroup.refreshMedias(changedMedias);

    if (changedMedias.contains(MediaType.folder)) FoldersController.tracksAndVideos.refreshAfterSorting();
    if (changedMedias.contains(MediaType.folderMusic)) FoldersController.tracks.refreshAfterSorting();
    if (changedMedias.contains(MediaType.folderVideo)) FoldersController.videos.refreshAfterSorting();

    if (changes.hasNewKeys(MediaType.folder)) FoldersController.tracksAndVideos.onMapChanged(mainMapFoldersTracksAndVideos.value);
    if (changes.hasNewKeys(MediaType.folderMusic)) FoldersController.tracks.onMapChanged(mainMapFoldersTracks.value);
    if (changes.hasNewKeys(MediaType.folderVideo)) FoldersController.videos.onMapChanged(mainMapFoldersVideos.value);
  }

  static Future<TrackExtended?> convertServerTagToTrack({
    required String path,
    required String server,
    required FileStatsAdv stats,
    required FAudioModel trackInfo,
    required bool tryExtractingFromFilename,
    int minDur = 0,
    int minSize = 0,
    required TrackExtended? Function() onMinDurTrigger,
    required TrackExtended? Function() onMinSizeTrigger,
    required TrackExtended? Function(String err) onError,
    SplitArtistGenreConfigsWrapper? splittersConfigs,
  }) {
    return Indexer.convertTagToTrack(
      trackPath: path,
      server: server,
      stats: stats,
      trackInfo: trackInfo,
      didExtractArtwork: false,
      tryExtractingFromFilename: tryExtractingFromFilename,
      minDur: minDur,
      minSize: minSize,
      onMinDurTrigger: onMinDurTrigger,
      onMinSizeTrigger: onMinSizeTrigger,
      onError: onError,
      splittersConfigs: splittersConfigs,
    );
  }

  static Future<TrackExtended?> convertTagToTrack({
    required String trackPath,
    String? server,
    FileStatsAdv? stats,
    required FAudioModel trackInfo,
    required bool didExtractArtwork,
    required bool tryExtractingFromFilename,
    int minDur = 0,
    int minSize = 0,
    required TrackExtended? Function() onMinDurTrigger,
    required TrackExtended? Function() onMinSizeTrigger,
    required TrackExtended? Function(String err) onError,
    SplitArtistGenreConfigsWrapper? splittersConfigs,
  }) async {
    // -- most methods dont throw, except for timeout
    try {
      // -- returns null early depending on size [byte] or duration [seconds]
      FileStatsAdv? fileStat;
      try {
        fileStat = stats ?? FileStatsAdv.fromFileStat(await File(trackPath).stat());
        final size = fileStat.size;
        if (minSize > 0 && size != null && size < minSize) {
          return onMinSizeTrigger();
        }
      } catch (_) {}

      if (trackInfo.hasError && !tryExtractingFromFilename) return null;

      final info = trackInfo.hasError ? null : trackInfo;
      final durationInMS = info?.durationMS ?? 0;
      if (minDur != 0 && durationInMS != 0 && durationInMS < minDur * 1000) {
        return onMinDurTrigger();
      }

      final isVideo = trackPath.isVideo();
      final hasNoEmbeddedArtwork = didExtractArtwork && !isVideo && info != null && !info.tags.artwork.hasArtwork;
      final dateAdded = fileStat?.creationDateMS ?? fileStat?.modifiedMS ?? 0;

      final initialTrack = TrackExtended(
        title: UnknownTags.TITLE,
        originalArtist: UnknownTags.ARTIST,
        artistsList: const [],
        originalAlbum: UnknownTags.ALBUM,
        albumsList: const [],
        albumArtist: UnknownTags.ALBUMARTIST,
        albumArtistsList: const [],
        originalGenre: UnknownTags.GENRE,
        genresList: const [],
        originalStyle: UnknownTags.STYLE,
        stylesList: const [],
        composer: UnknownTags.COMPOSER,
        composersList: const [],
        originalMood: UnknownTags.MOOD,
        moodList: const [],
        trackNo: 0,
        trackTo: 0,
        durationMS: durationInMS,
        chapters: null,
        year: 0,
        yearText: '',
        size: fileStat?.size ?? 0,
        dateAdded: dateAdded,
        dateModified: fileStat?.modifiedMS ?? 0,
        path: trackPath,
        comment: '',
        description: '',
        synopsis: '',
        bitrate: info?.bitRate ?? 0,
        sampleRate: info?.sampleRate ?? 0,
        bits: info?.bits ?? 0,
        isLossless: info?.isLossless,
        format: info?.format ?? '',
        channels: info?.channels ?? '',
        discNo: 0,
        discTo: 0,
        discSubtitle: null,
        language: '',
        languagesList: const [],
        lyrics: '',
        label: '',
        releaseType: '',
        bpm: 0,
        musicalKey: '',
        explicitStatus: null,
        rating: 0.0,
        originalTags: null,
        tagsList: const [],
        gainData: null,
        sortInfo: null,
        multiValues: null,
        extraTags: null,
        albumsIdentifiersWrappers: const [],
        isVideo: isVideo,
        hashKey: null,
        server: server,
        serverFolder: null,
        serverVideos: null,
        hasNoEmbeddedArtwork: hasNoEmbeddedArtwork,
      );

      final tags = info?.tags ?? _emptyTags;
      final splitConfig = splittersConfigs ?? _createSplitConfig();
      return initialTrack.copyWithTag(
        tag: tags,
        splittersConfigs: splitConfig,
        generatePathHash: TagsExtractor.defaultUniqueArtworkHash,
      );
    } catch (e) {
      return onError(e.toString());
    }
  }

  static final _emptyTags = FTags.edit(path: '', artwork: FArtwork.dummy());

  @visibleForTesting
  static bool isIndexedTrackFiltered({required int sizeInB, required int durationMS, required int minSize, required int minDurMS}) {
    final isTooSmall = sizeInB != 0 && sizeInB < minSize;
    final isTooShort = durationMS != 0 && durationMS < minDurMS;
    return isTooSmall || isTooShort;
  }

  Future<TrackExtended?> getTrackInfo({
    required String trackPath,
    int minDur = 0,
    int minSize = 0,
    required TrackExtended? Function() onMinDurTrigger,
    required TrackExtended? Function() onMinSizeTrigger,
    bool tryExtractingFromFilename = true,
    required bool isNetwork,
    String? networkId,
  }) async {
    final res = await NamidaTaggerController.inst.extractMetadata(
      trackPath: trackPath,
      extractArtwork: false,
      overrideArtwork: false,
      isVideo: trackPath.isVideo(),
      isNetwork: isNetwork,
      networkId: networkId,
    );
    if (res.hasError) return null;
    return convertTagToTrack(
      trackPath: trackPath,
      trackInfo: res,
      didExtractArtwork: false,
      tryExtractingFromFilename: tryExtractingFromFilename,
      minDur: minDur,
      minSize: minSize,
      onMinDurTrigger: onMinDurTrigger,
      onMinSizeTrigger: onMinSizeTrigger,
      onError: (_) => null,
    );
  }

  int _tracksAddOrUpdateCount = 0;

  TrackExtended _addTrackToLists(TrackExtended trackExtPre, FArtwork? artwork) {
    _tracksAddOrUpdateCount++;
    final oldTrackExt = allTracksMappedByPath[trackExtPre.path];
    final trackExt = oldTrackExt == null ? trackExtPre : _keepOlderDateAdded(trackExtPre, oldTrackExt);
    final tr = trackExt.asTrack() as T;
    allTracksMappedByPath[tr.path] = trackExt;
    libraryRevision++;
    unawaited(_tracksDBManager.put(tr.path, trackExt.toJsonWithoutPath()));
    _updateYTIDMap(tr, oldTrackExt, trackExt);

    if (oldTrackExt == null) {
      tracksInfoList.value.add(tr);
      if (tr.isNetwork) networkTracksCount.value++;
      SearchSortController.inst.onTrackIndexed(tr);
      _scheduleTracksListsRefresh();
      final wasExternal = externalTracksMappedByPath.remove(tr.path) != null;
      if (wasExternal) unawaited(_externalTracksDBManager.delete(tr.path));
    }

    _countCachedArtwork(artwork);
    return trackExt;
  }

  static TrackExtended _keepOlderDateAdded(TrackExtended trackExt, TrackExtended previousTrackExt) {
    final minimumMS = FileStatsUtils.minimumFileDateMS;
    final previousDateAdded = previousTrackExt.dateAdded;
    if (previousDateAdded <= minimumMS) return trackExt;
    final dateAdded = trackExt.dateAdded;
    if (dateAdded > minimumMS && dateAdded <= previousDateAdded) return trackExt;
    return trackExt.copyWith(dateAdded: previousDateAdded, generatePathHash: TagsExtractor.defaultUniqueArtworkHash);
  }

  void _updateYTIDMap(T tr, TrackExtended? oldTrackExt, TrackExtended newTrackExt) {
    if (oldTrackExt != null && oldTrackExt.hasSameYoutubeLinkSources(newTrackExt)) return;
    final newYoutubeID = newTrackExt.youtubeID;
    if (oldTrackExt != null) {
      final oldYoutubeID = oldTrackExt.youtubeID;
      if (oldYoutubeID == newYoutubeID) return;
      _removeFromYTIDMap(oldYoutubeID, tr);
    }
    _addToYTIDMap(allTracksMappedByYTID, newYoutubeID, tr);
  }

  void _removeFromYTIDMap(String youtubeID, Track tr) {
    final tracks = allTracksMappedByYTID[youtubeID];
    if (tracks == null) return;
    tracks.remove(tr);
    if (tracks.isEmpty) allTracksMappedByYTID.remove(youtubeID);
  }

  // -- tracks without a link are skipped, they would all pile up in one huge list
  static void _addToYTIDMap<E extends Track>(Map<String, List<E>> map, String youtubeID, E tr) {
    if (youtubeID.isEmpty) return;
    map.addForce(youtubeID, tr);
  }

  void _addExternalTrack(TrackExtended trackExt, FArtwork? artwork) {
    final path = trackExt.path;
    if (allTracksMappedByPath.containsKey(path)) return;
    externalTracksMappedByPath[path] = trackExt;
    unawaited(_externalTracksDBManager.put(path, trackExt.toJsonWithoutPath()));
    _countCachedArtwork(artwork);
  }

  void _countCachedArtwork(FArtwork? artwork) {
    if (artwork != null && artwork.file != null) {
      artworksInStorage.value++;
      if (artwork.size != null) artworksSizeInStorage.value += artwork.size!;
    }
  }

  Timer? _tracksListsRefreshTimer;

  // -- each refresh rebuilds every visible tracks list, so rapid adds (indexing) share one
  void _scheduleTracksListsRefresh() {
    _tracksListsRefreshTimer ??= Timer(
      const Duration(milliseconds: 300),
      () {
        _tracksListsRefreshTimer = null;
        tracksInfoList.refresh();
        SearchSortController.inst.trackSearchList.refresh();
      },
    );
  }

  /// Removes track entries from related lists, this doesNOT delete tracks from system or remove stats entries
  Future<void> removeTracksFromLibrary(Iterable<Selectable> tracksToRemove, {required bool isFromDelete}) async {
    if (tracksToRemove.isEmpty) return;
    IOSink? recentlyDeletedFileWrite;
    if (isFromDelete) {
      final recentlyDeletedFile = File("${AppDirs.RECENTLY_DELETED}${DateFormat('yyyy_MM_dd HH_mm_ss').format(DateTime.now())} - (${tracksToRemove.length}).txt");
      recentlyDeletedFileWrite = recentlyDeletedFile.openWrite(mode: FileMode.writeOnlyAppend);
    }
    final tracksToRemoveCopy = tracksToRemove.toFixedList();
    int networkTracksRemoved = 0;
    final physicalPathsToScan = <String>[];
    bool hadArtistIds = false;
    for (final trS in tracksToRemoveCopy) {
      final tr = trS.track;
      hadArtistIds = hadArtistIds || ArtistIdentities.hasArtistIds(tr.toTrackExt());
      recentlyDeletedFileWrite?.writeln(tr.path);
      _removeThisTrackFromAlbumGenreArtistEtc(tr);
      _removeFromYTIDMap(tr.youtubeID, tr);
      final didRemove = tracksInfoList.value.remove(tr);
      if (didRemove && tr.isNetwork) networkTracksRemoved++;
      SearchSortController.inst.trackSearchList.value.remove(tr);
      SearchSortController.inst.trackSearchTemp.value.remove(tr);
      SearchSortController.inst.trackSearchTempLessRelevant.value.remove(tr);
      allTracksMappedByPath.remove(tr.path);
      unawaited(_tracksDBManager.delete(tr.path));
      TrackTileManager.rebuildTrackInfo(tr);
      if (tr.isPhysical) physicalPathsToScan.add(tr.path);
    }
    libraryRevision++;
    if (hadArtistIds) _onGroupsChanged(_updateArtistIdentities());
    NamidaChannel.inst.scanMediaFilesTry(physicalPathsToScan);
    if (isFromDelete) _onFilesDeleted(physicalPathsToScan);

    this.networkTracksCount.value -= networkTracksRemoved;
    this.tracksInfoList.refresh();
    this.mainMapsGroup.refreshAll();
    SearchSortController.inst.trackSearchList.refresh();
    SearchSortController.inst.trackSearchTemp.refresh();
    SearchSortController.inst.trackSearchTempLessRelevant.refresh();
    FoldersController.tracksAndVideos.currentFolder.refresh();
    FoldersController.tracks.currentFolder.refresh();
    FoldersController.videos.currentFolder.refresh();
    recentlyDeletedFileWrite?.flush().then((_) => recentlyDeletedFileWrite?.close());

    SearchSortController.inst.refreshPortsIfNecessary();
  }

  Future<void> reindexTracks({
    required List<PhysicalMedia> tracks,
    bool updateArtwork = false,
    required void Function(bool didExtract) onProgress,
    required void Function(int tracksLength) onFinish,
    bool tryExtractingFromFilename = true,
  }) async {
    final tracksReal = <Track>[];
    final tracksRealPaths = <String>[];
    final tracksMissing = <Track>[];
    final finalNewOldTracks = <TrackExtended, TrackExtended?>{};
    final tracksExistence = await tracks.mapConcurrent((s) async {
      try {
        return await s.track.exists();
      } catch (_) {
        return false;
      }
    });
    for (int i = 0; i < tracks.length; i++) {
      final tr = tracks[i].track;
      if (tracksExistence[i]) {
        tracksReal.add(tr);
        tracksRealPaths.add(tr.path);
      } else {
        tracksMissing.add(tr);
      }
      TrackTileManager.rebuildTrackInfo(tr);
    }

    for (var _ in tracksMissing) {
      onProgress(false);
    }

    final keyWrapper = ExtractingPathKey.create();
    final stream = await NamidaTaggerController.inst.extractMetadataAsStream(
      paths: tracksRealPaths,
      keyWrapper: keyWrapper,
      extractArtwork: updateArtwork,
      overrideArtwork: updateArtwork,
      isNetwork: false,
    );
    final splitConfigs = _createSplitConfig();
    final extracted = <(TrackExtended, FArtwork)>[];
    await for (final item in stream) {
      if (item.hasError) {
        onProgress(false);
        continue;
      }
      final trext = await convertTagToTrack(
        trackPath: item.tags.path,
        trackInfo: item,
        didExtractArtwork: updateArtwork,
        tryExtractingFromFilename: tryExtractingFromFilename,
        onMinDurTrigger: () => null,
        onMinSizeTrigger: () => null,
        onError: (_) => null,
        splittersConfigs: splitConfigs,
      );
      if (trext != null) extracted.add((trext, item.tags.artwork));
      onProgress(true);
    }
    // -- after the last await, so a track listed meanwhile by a library refresh updates as an edit
    for (final (trext, artwork) in extracted) {
      final oldTr = allTracksMappedByPath[trext.path];
      // _removeThisTrackFromAlbumGenreArtistEtc(tr);
      final storedTrext = _addTrackToLists(trext, artwork);
      finalNewOldTracks[storedTrext] = oldTr;
    }

    if (updateArtwork) {
      final imagePaths = extracted.map((e) => e.$1.pathToImage).toFixedList();
      Indexer.refreshArtworkFiles(imagePaths);
    }

    _addTheseTracksToAlbumGenreArtistEtc(finalNewOldTracks);
    Player.inst.refreshNotification();
    _sortAndRefreshTracks();
    onFinish(finalNewOldTracks.length);

    SearchSortController.inst.refreshPortsIfNecessary();
  }

  Future<void> updateTrackMetadata({
    required Map<T, TrackExtended> tracksMap,
    bool artworkWasEdited = true,
  }) async {
    final newTracks = <T>[];

    if (artworkWasEdited) {
      final imagePaths = tracksMap.keys.map((e) => e.pathToImage).toFixedList();
      Indexer.refreshArtworkFiles(imagePaths);
    }

    final finalNewOldTracks = <TrackExtended, TrackExtended?>{};

    final currentTrack = Player.inst.currentTrack?.track;
    Track? linkChangedCurrentTrack;
    final tracksToReExtractColors = <String, Track>{};

    for (final e in tracksMap.entries) {
      final ot = e.key;
      final nt = e.value.asTrack() as T;
      newTracks.add(nt);
      if (ot == currentTrack && ot.youtubeLink != e.value.youtubeLink) linkChangedCurrentTrack = currentTrack;
      if (externalTracksMappedByPath.containsKey(ot.path)) {
        _addExternalTrack(e.value, null);
      } else {
        final oldTrackExt = ot.toTrackExtOrNull();
        finalNewOldTracks[e.value] = oldTrackExt;
        allTracksMappedByPath[ot.path] = e.value;
        libraryRevision++;
        unawaited(_tracksDBManager.put(ot.path, e.value.toJsonWithoutPath()));
        _updateYTIDMap(ot, oldTrackExt, e.value);
      }
      TrackTileManager.rebuildTrackInfo(ot);

      if (artworkWasEdited) tracksToReExtractColors[ot.pathToImage] = ot;
    }
    // artwork extraction is not our business
    if (tracksToReExtractColors.isNotEmpty) CurrentColor.inst.setTrackColorPalettes(tracksToReExtractColors.values, networkArtworkInfo: null, newNC: null);
    _addTheseTracksToAlbumGenreArtistEtc(finalNewOldTracks);
    _sortAndRefreshTracks();
    tracksInfoList.refresh();

    if (linkChangedCurrentTrack != null) VideoController.inst.updateCurrentVideo(linkChangedCurrentTrack);

    SearchSortController.inst.refreshPortsIfNecessary();
    final globalSearchText = ScrollSearchController.inst.searchTextEditingController.text;
    if (globalSearchText.isNotEmpty) SearchSortController.inst.searchAll(globalSearchText);
  }

  Future<bool> isPathInLibraryFolders(String path) async {
    if (DirsFileFilter.findLocalRootPath(path, settings.directoriesToExclude.value) != null) return false;
    if (_defaultUseMediaStore) return true;
    final rootPath = DirsFileFilter.findLocalRootPath(path, settings.directoriesToScan.value);
    if (rootPath == null) return false;
    if (!settings.respectNoMedia.value) return true;
    final hasNoMedia = await DirsFileFilter.hasNoMediaUpToRoot(path, rootPath);
    return !hasNoMedia;
  }

  Future<T?> convertPathToTracksAndAddToListsSingle(String trackPath) async {
    final infoInLib = allTracksMappedByPath[trackPath];
    if (infoInLib != null) {
      return infoInLib.asTrack() as T;
    }

    final splitConfig = _createSplitConfig();
    final shouldExtractArtwork = _isArtworkCachingEnabled;

    Future<TrackExtended?> extractFunction(FAudioModel item) => convertTagToTrack(
      trackPath: item.tags.path,
      trackInfo: item,
      didExtractArtwork: shouldExtractArtwork,
      tryExtractingFromFilename: true,
      onMinDurTrigger: () => null,
      onMinSizeTrigger: () => null,
      onError: (_) => null,
      splittersConfigs: splitConfig,
    );

    final model = await NamidaTaggerController.inst.extractMetadata(
      trackPath: trackPath,
      extractArtwork: shouldExtractArtwork,
      isVideo: trackPath.isVideo(),
      isNetwork: false,
    );
    final trext = await extractFunction(model);
    if (trext != null) {
      final addedMeanwhile = allTracksMappedByPath[trext.path];
      final storedTrext = _addTrackToLists(trext, model.tags.artwork);
      _addTheseTracksToAlbumGenreArtistEtc({storedTrext: addedMeanwhile});
      // _sortAndRefreshTracks();
      SearchSortController.inst.refreshPortsIfNecessary();
      return trext.asTrack() as T;
    }

    return null;
  }

  Future<List<T>> convertPathsToTracksAndAddToLists(Iterable<String> tracksPathPre, {Map<String, String>? oldPathByNewPath}) async {
    final finalNewOldTracks = <TrackExtended, TrackExtended?>{};
    final finalTracks = await _convertPathsToTracks(
      tracksPathPre,
      (trextPre, artwork) {
        final oldPath = oldPathByNewPath?[trextPre.path];
        final movedFromTrackExt = oldPath == null ? null : allTracksMappedByPath[oldPath];
        final trext = movedFromTrackExt == null ? trextPre : _keepOlderDateAdded(trextPre, movedFromTrackExt);
        final oldTrext = allTracksMappedByPath[trext.path];
        final storedTrext = _addTrackToLists(trext, artwork);
        finalNewOldTracks[storedTrext] = oldTrext;
      },
    );

    _addTheseTracksToAlbumGenreArtistEtc(finalNewOldTracks);
    _sortAndRefreshTracks();

    SearchSortController.inst.refreshPortsIfNecessary();

    return finalTracks;
  }

  Future<List<T>> convertPathsToExternalTracks(Iterable<String> tracksPathPre) {
    return _convertPathsToTracks(tracksPathPre, _addExternalTrack);
  }

  Future<List<T>> _convertPathsToTracks(Iterable<String> tracksPathPre, void Function(TrackExtended trext, FArtwork? artwork) onExtracted) async {
    final finalTracks = <T>[];
    final tracksToExtract = <String>[];

    final orderLookup = <String, int>{};
    void onPath(String path) {
      if (orderLookup.containsKey(path)) return;
      orderLookup[path] = orderLookup.length;
      final infoInLib = allTracksMappedByPath[path];
      if (infoInLib != null) {
        finalTracks.add(infoInLib.asTrack() as T);
      } else {
        tracksToExtract.add(path);
      }
    }

    final resolvedPaths = await tracksPathPre.mapConcurrent(
      (path) async {
        final isDir = await Directory(path).exists().ignoreError() ?? false;
        if (!isDir) return <String>[path];
        final files = await Directory(path).listAllIsolate(recursive: true).ignoreError() ?? [];
        return files.whereType<File>().map((f) => f.path).where(NamidaFileExtensionsWrapper.audioAndVideo.isPathValid).toFixedList();
      },
      concurrency: 4, // -- each directory listing spawns an isolate
    );
    for (final paths in resolvedPaths) {
      for (final path in paths) {
        onPath(path);
      }
    }

    if (tracksToExtract.isNotEmpty) {
      final splitConfig = _createSplitConfig();
      final shouldExtractArtwork = _isArtworkCachingEnabled;

      Future<TrackExtended?> extractFunction(FAudioModel item) => convertTagToTrack(
        trackPath: item.tags.path,
        trackInfo: item,
        didExtractArtwork: shouldExtractArtwork,
        tryExtractingFromFilename: true,
        onMinDurTrigger: () => null,
        onMinSizeTrigger: () => null,
        onError: (_) => null,
        splittersConfigs: splitConfig,
      );

      final keyWrapper = ExtractingPathKey.create();
      final stream = await NamidaTaggerController.inst.extractMetadataAsStream(
        paths: tracksToExtract,
        extractArtwork: shouldExtractArtwork,
        keyWrapper: keyWrapper,
        isNetwork: false,
      );
      final extracted = <(TrackExtended, FArtwork)>[];
      await for (final item in stream) {
        final p = item.tags.path;
        final obj = Track.orVideo(p);
        finalTracks.add(obj as T);
        final trext = await extractFunction(item);
        if (trext != null) extracted.add((trext, item.tags.artwork));
      }
      // -- after the last await, so a path added meanwhile by another call or the library load updates as an edit
      for (final (trext, artwork) in extracted) {
        onExtracted(trext, artwork);
      }
    }

    finalTracks.sortBy((e) => orderLookup[e.path] ?? 0);

    return finalTracks;
  }

  void _sortAndRefreshTracks() {
    Player.inst.refreshRxVariables();
    Player.inst.refreshNotification();
    SearchSortController.inst.searchAll(ScrollSearchController.inst.searchTextEditingController.text);
    SearchSortController.inst.sortMedia(MediaType.track);
    this.mainMapsGroup.refreshAll();
  }

  Future<void> _clearLists() async {
    artworksInStorage.value = 0;
    artworksSizeInStorage.value = 0;
    tracksInfoList.clear();
    networkTracksCount.value = 0;
    allTracksMappedByPath.clear();
    libraryRevision++;
    allTracksMappedByYTID.clear();
    await _clearTracksDBAndReOpen();

    SearchSortController.inst.sortMedia(MediaType.track);
    SearchSortController.inst.refreshPortsIfNecessary();
  }

  void _resetCounters() {
    filteredForSizeDurationTracks.value = 0;
    tracksExcludedByNoMedia.value = 0;
  }

  late final _filteredFiles = _SkippedFilesMemory(AppPaths.TRACKS_FILTERED, _FilteredFile.fromJson);
  late final _duplicates = _IndexerDuplicates<T>(this);

  /// {folder that has the .nomedia: files excluded by it}, from the latest listing.
  Map<String, List<String>> get excludedByNoMedia => _excludedByNoMedia;
  Map<String, List<String>> _excludedByNoMedia = const {};

  Future<List<FilteredTrackFile>> getFilteredFiles() async {
    await _filteredFiles.ensureLoaded();
    final files = _filteredFiles.entries.map((e) => (path: e.key, size: e.value.size, durationMS: e.value.durationMS)).toFixedList();
    files.sortBy((e) => e.path);
    return files;
  }

  void _onFilesDeleted(List<String> paths) {
    _duplicates.onDeleted(paths);
    if (_filteredFiles.isEmpty) return;
    final removedFilteredCount = _filteredFiles.removeAll(paths);
    if (removedFilteredCount == 0) return;
    filteredForSizeDurationTracks.value -= removedFilteredCount;
    unawaited(_filteredFiles.saveIfChanged());
  }

  Future<void> onPreventDuplicatedTracksChanged(bool isEnabled) => _duplicates.onToggled(isEnabled);

  List<DuplicateTracksGroup> getDuplicateGroups() => _duplicates.getGroups();

  Future<void> useDuplicateCopy(String copyPath) => _duplicates.useCopy(copyPath);

  /// Removes deleted paths of [filesDiff], fetches its new paths and re-fetches the modified ones.
  ///
  /// [bypassAllChecks] will bypass `duration`, `size` & similar filenames checks.
  ///
  /// Setting [forceReIndex] to `true` will require u to call [_afterIndexing],
  /// otherwise use [_addTheseTracksToAlbumGenreArtistEtc] with changed tracks only.
  Future<void> _fetchAllSongsAndWriteToFile({
    required IndexerFilesDiff? filesDiff,
    required bool forceReIndex,
    required bool useMediaStore,
  }) async {
    _resetCounters();
    final serversFetchQueue = _startServersTracksCountFetch();
    final duplicateFiles = _duplicates.files;
    final isPreventingDuplicates = settings.preventDuplicatedTracks.value;
    await _filteredFiles.ensureLoaded();
    if (isPreventingDuplicates) await duplicateFiles.ensureLoaded();

    if (forceReIndex) {
      await _clearLists();
      _filteredFiles.clear();
      duplicateFiles.clear();
      if (!useMediaStore) {
        final currentFiles = await _listAudioFiles(withStats: true);
        filesDiff = await getPathsDifference(currentFiles);
      }
    }

    final stillFilteredPaths = filesDiff?.filteredPaths ?? const <String>{};
    _filteredFiles.retainOnly(stillFilteredPaths);
    filteredForSizeDurationTracks.value += stillFilteredPaths.length;

    final stillDuplicatePaths = filesDiff?.duplicatePaths ?? const <String>{};
    duplicateFiles.retainOnly(stillDuplicatePaths);

    final audioFiles = filesDiff?.newPaths ?? const <String>{};
    final modifiedFiles = filesDiff?.modifiedPaths ?? const <String>{};
    final deletedPaths = filesDiff?.deletedPaths ?? const <String>{};
    final filesStats = filesDiff?.stats;

    printy("Audio Files New: ${audioFiles.length}");
    printy("Audio Files Modified: ${modifiedFiles.length}");
    printy("Audio Files Deleted: ${deletedPaths.length}");

    if (deletedPaths.isNotEmpty) {
      tracksInfoList.removeWhere((tr) {
        final remove = deletedPaths.contains(tr.path);
        if (remove) {
          _removeFromYTIDMap(tr.youtubeID, tr);
          allTracksMappedByPath.remove(tr.path);
          unawaited(_tracksDBManager.delete(tr.path));
        }
        return remove;
      });
      libraryRevision++;
    }

    final minDur = settings.indexMinDurationInSec.value; // Seconds
    final minSize = settings.indexMinFileSizeInB.value; // bytes

    // -- built on first use, before this refresh adds anything
    _DuplicatesResolver? duplicatesResolver;
    bool isDuplicate(TrackExtended trext) {
      if (!isPreventingDuplicates) return false;
      final resolver = duplicatesResolver ??= _DuplicatesResolver.ofLibrary(allTracksMappedByPath.values);
      return !resolver.shouldAdd(trext);
    }

    if (useMediaStore) {
      final trs = await _fetchMediaStoreTracks();
      tracksInfoList.clear();
      networkTracksCount.value = 0;
      allTracksMappedByPath.clear();
      libraryRevision++;
      _clearTracksDBAndReOpen();
      allTracksMappedByYTID.clear();
      for (var e in trs) {
        if (isDuplicate(e)) continue;
        _addTrackToLists(e, null);
      }
    } else {
      // NamidaTaggerController.inst.currentPathsBeingExtracted.clear();
      final filesToExtractCount = audioFiles.length + modifiedFiles.length;
      _indexingTotalCount.value += filesToExtractCount;
      final keyWrapper = ExtractingPathKey.create();

      // -- the extractor reads on its own pool of native threads
      Future<void> extractAll(List<String> paths, {required bool isModified}) async {
        if (paths.isEmpty) return;

        final splittersConfigs = _createSplitConfig();
        final shouldExtractArtwork = _isArtworkCachingEnabled;
        Future<TrackExtended?> extractFunction(FAudioModel item) {
          final path = item.tags.path;
          final fileStats = filesStats?[path];

          TrackExtended? onFiltered() {
            filteredForSizeDurationTracks.value++;
            final size = fileStats?.size;
            final modifiedMS = fileStats?.modifiedMS;
            if (isModified || size == null || modifiedMS == null) return null;
            final durationMS = item.hasError ? 0 : item.durationMS ?? 0;
            final filteredFile = _FilteredFile(size: size, modifiedMS: modifiedMS, durationMS: durationMS);
            _filteredFiles.add(path, filteredFile);
            return null;
          }

          return convertTagToTrack(
            trackPath: path,
            stats: fileStats,
            trackInfo: item,
            didExtractArtwork: shouldExtractArtwork,
            tryExtractingFromFilename: true,
            minDur: minDur,
            minSize: minSize,
            onMinDurTrigger: onFiltered,
            onMinSizeTrigger: onFiltered,
            onError: (_) => null,
            splittersConfigs: splittersConfigs,
          );
        }

        final stream = await NamidaTaggerController.inst.extractMetadataAsStream(
          paths: paths,
          keyWrapper: keyWrapper,
          extractArtwork: shouldExtractArtwork,
          overrideArtwork: isModified,
          isNetwork: false,
        );

        await for (final item in stream) {
          final trext = await extractFunction(item);
          _indexingDoneCount.value++;
          if (trext == null) continue;
          if (!isModified && isDuplicate(trext)) continue;
          _addTrackToLists(trext, item.tags.artwork);
        }
      }

      final newAudios = audioFiles.toList();
      await extractAll(newAudios, isModified: false);
      if (modifiedFiles.isNotEmpty) {
        final modifiedAudios = modifiedFiles.toList();
        await extractAll(modifiedAudios, isModified: true);
        final modifiedImagePaths = modifiedAudios.map((path) => Track.orVideo(path).pathToImage).toFixedList();
        Indexer.refreshArtworkFiles(modifiedImagePaths);
      }

      // -- after modified files, so kept tracks are checked with their new tags
      final orphanDuplicatePaths = _duplicates.popOrphans();
      _indexingTotalCount.value += orphanDuplicatePaths.length;
      await extractAll(orphanDuplicatePaths, isModified: false);
    }

    final networkTrackMapsToRemove = await _addServerTracksIfAvailable(serversFetchQueue, forceReIndex: forceReIndex).toList();

    /// doing some checks to remove unqualified tracks.
    /// removes tracks after changing `duration` or `size`.
    final replacedDuplicatePaths = duplicatesResolver?.replacedPaths;
    int networkTracksRemoved = 0;
    final minDurMS = minDur * 1000;
    tracksInfoList.removeWhere((tr) {
      final isFiltered = isIndexedTrackFiltered(
        sizeInB: tr.size,
        durationMS: tr.durationMS,
        minSize: minSize,
        minDurMS: minDurMS,
      );
      final isReplacedDuplicate = replacedDuplicatePaths?.contains(tr.path) == true;
      final remove = isFiltered || isReplacedDuplicate || networkTrackMapsToRemove.any((map) => map.containsKey(tr.path));
      if (remove) {
        if (tr.isNetwork) {
          networkTracksRemoved++;
        } else if (isFiltered) {
          filteredForSizeDurationTracks.value++;
          if (!useMediaStore) {
            final trExt = tr.toTrackExt();
            final filteredFile = _FilteredFile(size: trExt.size, modifiedMS: trExt.dateModified, durationMS: trExt.durationMS);
            _filteredFiles.add(tr.path, filteredFile);
          }
        }
        _removeFromYTIDMap(tr.youtubeID, tr);
        allTracksMappedByPath.remove(tr.path);
        unawaited(_tracksDBManager.delete(tr.path));
      }
      return remove;
    });
    libraryRevision++;

    networkTracksCount.value -= networkTracksRemoved;

    printy("FINAL: ${tracksInfoList.length}");

    _sortAndRefreshTracks();
    Indexer.createDefaultNamidaArtworkIfRequired();
    TrackTileManager.onTrackItemPropChange();
    SearchSortController.inst.refreshPortsIfNecessary();

    await _filteredFiles.saveIfChanged();
    await _duplicates.onRefreshed(duplicatesResolver);
  }

  List<_ServerTracksFetchInfo> _startServersTracksCountFetch() {
    final serversFetchQueue = <_ServerTracksFetchInfo>[];
    for (final dir in settings.directoriesToScan.value) {
      if (dir is! DirectoryIndexServer) continue;
      final server = dir.toWebServer();
      if (server == null) continue;
      final tracksCountFuture = _fetchServerTracksCount(server);
      final fetchInfo = _ServerTracksFetchInfo(
        dir: dir,
        server: server,
        tracksCount: tracksCountFuture,
      );
      serversFetchQueue.add(fetchInfo);
    }
    return serversFetchQueue;
  }

  Future<int> _fetchServerTracksCount(MusicWebServer server) async {
    int? tracksCount;
    try {
      tracksCount = await server.prepareTracksCount();
    } catch (_) {}
    if (tracksCount == null) return 0;
    _indexingTotalCount.value += tracksCount;
    return tracksCount;
  }

  /// Streams Maps of tracks that should be deleted, cuz they no longer exist on the server
  Stream<Map<String, int>> _addServerTracksIfAvailable(List<_ServerTracksFetchInfo> serversFetchQueue, {required bool forceReIndex}) async* {
    bool didRefreshSearchList = false;

    final tracksByServer = _getTracksGroupedByServer();
    // -- a server without a login keeps its tracks until its folder is removed
    final configuredServers = settings.directoriesToScan.value.whereType<DirectoryIndexServer>().map((dir) => dir.toDbKey()).toSet();
    final importServerPlaylists = settings.importServerPlaylists.value;
    final playlistsImportQueue = <_RemotePlaylistImportInfo>[];

    for (final fetchInfo in serversFetchQueue) {
      final server = fetchInfo.server;
      final dbKey = fetchInfo.dir.toDbKey();

      if (!didRefreshSearchList) {
        didRefreshSearchList = true;
        _refreshMediaTracksSubListsAfterSort([MediaType.track]);
      }

      final serverTracksInLibrary = tracksByServer[dbKey] ??= <String, int>{};

      final tracksCount = await fetchInfo.tracksCount;
      int tracksCounted = 0;

      bool didFetchAll = true;
      try {
        await server.fetchAllMusicAndProcess(
          serverTracksInLibrary,
          (trExt) {
            _addTrackToLists(trExt, null);
            serverTracksInLibrary.remove(trExt.path); // still exists
            if (tracksCounted < tracksCount) {
              tracksCounted++;
              _indexingDoneCount.value++;
            }
          },
          forceReIndex: forceReIndex,
        );
      } catch (e, st) {
        didFetchAll = false;
        logger.error('failed to fetch server tracks: $dbKey', e: e, st: st);
      }

      final tracksUncounted = tracksCount - tracksCounted;
      _indexingDoneCount.value += tracksUncounted;

      // -- unseen tracks & imported playlists stay as they are, a partial fetch can't tell what was removed
      if (!didFetchAll) continue;

      if (importServerPlaylists) {
        final dbKeyCleaned = DirectoryIndexServer.parseWithoutLibraryIdAndCleanTry(dbKey);
        playlistsImportQueue.add(
          _RemotePlaylistImportInfo(
            server: server,
            dbKey: dbKey,
            serverKey: dbKeyCleaned ?? dbKey,
          ),
        );
      }

      // -- now without the tracks that was seen again on server
      yield serverTracksInLibrary;
    }

    // -- remove tracks from servers that no longer exist
    for (final entry in tracksByServer.entries) {
      if (!configuredServers.contains(entry.key)) {
        yield entry.value;
      }
    }

    // -- import playlists after all music is fetched
    _processServerPlaylistsImportQueue(
      playlistsImportQueue: playlistsImportQueue,
      configuredServers: configuredServers,
      tracksByServer: tracksByServer,
    ).whenComplete(
      () {
        // -- remove imported playlists of servers that no longer exist (or all if disabled)
        final configuredServersIdentities = importServerPlaylists ? configuredServers.map(DirectoryIndexServer.parseWithoutLibraryIdAndCleanTry).toSet() : null;
        PlaylistController.inst.removeServerPlaylists(
          keepTest: configuredServersIdentities?.contains,
        );
      },
    );
  }

  // -- same logic of what's in _addServerTracksIfAvailable,
  // -- but there its a lil more performant (reuses some values & has tracksByServer)
  Future<void> refreshServerPlaylists({String? forThisServerKey}) async {
    if (!settings.importServerPlaylists.value) return;

    final playlistsImportQueue = <_RemotePlaylistImportInfo>[];
    final configuredServers = <String>{};
    for (final dir in settings.directoriesToScan.value) {
      if (dir is DirectoryIndexServer) {
        final dbKey = dir.toDbKey();
        final serverKey = DirectoryIndexServer.parseWithoutLibraryIdAndCleanTry(dbKey);
        if (forThisServerKey != null && serverKey != forThisServerKey) continue;
        final server = dir.toWebServer();
        if (server != null) {
          configuredServers.add(dbKey);
          playlistsImportQueue.add(
            _RemotePlaylistImportInfo(
              server: server,
              dbKey: dbKey,
              serverKey: serverKey ?? dbKey,
            ),
          );
        }
      }
    }
    return _processServerPlaylistsImportQueue(
      playlistsImportQueue: playlistsImportQueue,
      configuredServers: configuredServers,
      tracksByServer: const {},
    );
  }

  var _serverPlaylistsImportLock = Future<void>.value();

  Future<void> _processServerPlaylistsImportQueue({
    required List<_RemotePlaylistImportInfo> playlistsImportQueue,
    required Set<String> configuredServers,
    required Map<String, Map<String, int>> tracksByServer,
  }) async {
    if (playlistsImportQueue.isEmpty) return;

    Future<void> execute() async {
      Map<String, Map<String, String>>? mediaIdsToPathsPerServer;
      if (playlistsImportQueue.any((item) => item.dbKey != item.serverKey)) {
        mediaIdsToPathsPerServer = _getServerTracksPathsGroupedByMediaId(configuredServers);
      }
      // -- to prevent fetching from same server with different library id
      final processedServers = <String>{};
      for (final item in playlistsImportQueue) {
        final serverKey = item.serverKey;
        if (!processedServers.contains(serverKey)) {
          final success = await _importServerPlaylists(
            item.server,
            serverKey,
            mediaIdsToPaths: mediaIdsToPathsPerServer?[serverKey],
            tracksByServer: tracksByServer,
          );
          if (success) processedServers.add(serverKey);
        }
      }
    }

    final future = _serverPlaylistsImportLock.then((_) => execute());
    _serverPlaylistsImportLock = future.catchError((_) {});
    return future;
  }

  Future<bool> _importServerPlaylists(
    MusicWebServer server,
    String serverKey, {
    required Map<String, String>? mediaIdsToPaths,
    required Map<String, Map<String, int>> tracksByServer,
  }) async {
    await PlaylistController.inst.waitForPlaylistsLoad;
    final knownModifiedDates = PlaylistController.inst.getServerPlaylistsModifiedDates(serverKey);
    final serverPlaylists = await server.fetchPlaylists(
      knownChangedMS: (remoteId) => knownModifiedDates[remoteId],
    );
    if (serverPlaylists == null) return false;

    Track resolveTrack(TrackExtended trExt) {
      // -- prefer already indexed track, cuz this one coming from playlist request, might be missing anything idk
      final existingPath = mediaIdsToPaths?[trExt.hashKey];
      if (existingPath != null && existingPath != trExt.path) {
        final existingTrExt = allTracksMappedByPath[existingPath];
        if (existingTrExt != null) return existingTrExt.asTrack();
      }
      return trExt.asTrack();
    }

    for (final spl in serverPlaylists) {
      final plTracks = spl.tracks;
      if (plTracks != null) {
        for (final trExt in plTracks) {
          final path = resolveTrack(trExt).path;
          if (path == trExt.path && !allTracksMappedByPath.containsKey(path)) {
            _addTrackToLists(trExt, null);
          }
          // -- remove from tracksByServer means keep in library, see _addServerTracksIfAvailable it returns paths to remove
          final trackServer = allTracksMappedByPath[path]?.server ?? trExt.server;
          if (trackServer != null) tracksByServer[trackServer]?.remove(path);
        }
      }
    }

    await PlaylistController.inst.updateServerPlaylists(
      serverKey,
      serverPlaylists,
      server: server,
      resolveTrack: resolveTrack,
    );

    return true;
  }

  Map<String, Map<String, String>> _getServerTracksPathsGroupedByMediaId(Set<String> configuredServers) {
    final map = <String, Map<String, String>>{};
    final identityKeysCache = <String, String?>{};
    for (final trExt in allTracksMappedByPath.values) {
      final server = trExt.server;
      final mediaId = trExt.hashKey;
      if (server != null && server.isNotEmpty && mediaId != null && mediaId.isNotEmpty && configuredServers.contains(server)) {
        final identityKey = identityKeysCache[server] ??= DirectoryIndexServer.parseWithoutLibraryIdAndCleanTry(server);
        if (identityKey != null) {
          (map[identityKey] ??= <String, String>{})[mediaId] = trExt.path;
        }
      }
    }
    return map;
  }

  Map<String, Map<String, int>> _getTracksGroupedByServer() {
    final map = <String, Map<String, int>>{};
    for (final trExt in allTracksMappedByPath.values) {
      final server = trExt.server;
      if (server != null && server.isNotEmpty) {
        (map[server] ??= <String, int>{})[trExt.path] = trExt.dateModified;
      }
    }
    return map;
  }

  Future<void> updateTrackDuration(Track track, Duration dur) async {
    final durInMS = dur.inMilliseconds;
    if (durInMS > 0 && track.durationMS != durInMS) {
      final trx = allTracksMappedByPath[track.path];
      if (trx != null) {
        final newTrExt = trx.copyWith(durationMS: durInMS, generatePathHash: TagsExtractor.defaultUniqueArtworkHash);
        allTracksMappedByPath[track.path] = newTrExt;
        libraryRevision++;
        unawaited(_tracksDBManager.put(track.path, newTrExt.toJsonWithoutPath()));
        tracksInfoList.refresh();
        SearchSortController.inst.trackSearchList.refresh();
        SearchSortController.inst.trackSearchTemp.refresh();
      }
      TrackTileManager.rebuildTrackInfo(track);
    }
  }

  void updateTrackLyrics(Track track, String lyrics) {
    final path = track.path;
    final trx = allTracksMappedByPath[path];
    if (trx == null) return;
    final newTrExt = trx.copyWith(lyrics: lyrics, generatePathHash: false);
    allTracksMappedByPath[path] = newTrExt;
    unawaited(_tracksDBManager.put(path, newTrExt.toJsonWithoutPath()));
  }

  static List<String> splitByCommaList(String listText) {
    final moodsFinalLookup = <String, bool>{};
    final moodsFinal = <String>[];
    final moodsPre = listText.split(',');
    for (final m in moodsPre) {
      final cleaned = m.trimAll();
      if (cleaned.isEmpty) continue;
      if (moodsFinalLookup[cleaned] == null) {
        moodsFinalLookup[cleaned] = true;
        moodsFinal.add(cleaned);
      }
    }
    return moodsFinal;
  }

  /// Returns new [TrackStats].
  Future<TrackStats> updateTrackStats(
    Track track, {
    String? ratingString,
    String? tagsString,
    String? moodsString,
    int? lastPositionInMs,
    List<PlayableBookmark>? bookmarks,
  }) async {
    if (ratingString != null || tagsString != null || moodsString != null) {
      TrackTileManager.rebuildTrackInfo(track);
    }

    final statsRaw = track.statsRaw;

    // fallbacks should not access tags rating/moods/tags (effectiveRating etc), otherwise they would stick and reindexing won't solve it
    final rating = ratingString != null
        ? ratingString.isEmpty
              ? null
              : int.tryParse(ratingString) ?? statsRaw?.rating
        : statsRaw?.rating;
    final tags = tagsString != null ? splitByCommaList(tagsString) : statsRaw?.tags;
    final moods = moodsString != null ? splitByCommaList(moodsString) : statsRaw?.moods;
    lastPositionInMs ??= track.lastPlayedPositionInMs ?? 0;
    bookmarks ??= statsRaw?.bookmarks;
    final newStats = TrackStats(
      track: track,
      rating: rating?.clampInt(0, 100) ?? 0,
      tags: tags,
      moods: moods,
      lastPositionInMs: lastPositionInMs,
      audioTrackId: statsRaw?.audioTrackId,
      bookmarks: bookmarks,
      modifiedDate: currentTimeMS,
    );
    trackStatsMap[track] = newStats;
    unawaited(_trackStatsDBManager.put(track.path, newStats.toJsonWithoutTrack()));
    return newStats;
  }

  Future<void> updateTrackAudioTrackId(
    Track track, {
    required String? audioTrackId,
  }) async {
    final stats = track.statsRaw;
    final newStats = TrackStats(
      track: track,
      rating: stats?.rating ?? 0,
      tags: stats?.tags,
      moods: stats?.moods,
      lastPositionInMs: stats?.lastPositionInMs ?? 0,
      audioTrackId: audioTrackId,
      bookmarks: stats?.bookmarks,
      modifiedDate: currentTimeMS,
    );
    trackStatsMap[track] = newStats;
    unawaited(_trackStatsDBManager.put(track.path, newStats.toJsonWithoutTrack()));
  }

  /// [incomingWins] skips the newest wins check, ex: restoring a backup.
  Future<int> importTrackStats(Iterable<TrackStats> incomingStats, String senderDeviceId, {bool incomingWins = false}) async {
    final dbEntries = <MapEntry<String, Map<String, dynamic>>>[];
    for (final incoming in incomingStats) {
      final resolvedTrack = SyncPathResolver.resolveTrackByPath(senderDeviceId, incoming.track.path, .stats);
      final effective = resolvedTrack == null ? incoming : incoming.copyWithTrack(resolvedTrack);
      final track = effective.track;
      final local = trackStatsMap.value[track];
      if (!incomingWins && local != null && local.modifiedDate >= effective.modifiedDate) continue;
      final json = effective.toJsonWithoutTrack();
      if (json == null) continue;
      trackStatsMap.value[track] = effective;
      if (track is Video) json['v'] = true;
      dbEntries.add(MapEntry(track.path, json));
    }
    if (dbEntries.isEmpty) return 0;
    trackStatsMap.refresh();
    await _trackStatsDBManager.putAll(dbEntries, (e) => e);
    return dbEntries.length;
  }

  /// stats of another stats db (ex: an extracted backup), [oldJsonFilePath] is its pre-db json if any.
  static Future<Map<Track, TrackStats>> readTrackStatsDb(DbWrapperFileInfo dbInfo, String oldJsonFilePath) {
    return _IndexerIsolateExecuter._readTrackStatsDataSync.thready((dbInfo: dbInfo, oldJsonFilePath: oldJsonFilePath));
  }

  /// newer stats already under a new path are kept.
  Future<void> moveStatsPath(Map<Track, Track> oldNewTrack) async {
    final statsMap = trackStatsMap.value;
    final dbEntries = <MapEntry<String, Map<String, dynamic>>>[];
    for (final oldNew in oldNewTrack.entries) {
      final oldStats = statsMap[oldNew.key];
      if (oldStats == null) continue;
      final newTrack = oldNew.value;
      final existing = statsMap[newTrack];
      if (existing != null && existing.modifiedDate >= oldStats.modifiedDate) continue;
      final moved = oldStats.copyWithTrack(newTrack);
      final json = moved.toJsonWithoutTrack();
      if (json == null) continue;
      // -- old path stays, not so important ig, preserve just in case
      statsMap[newTrack] = moved;
      if (newTrack is Video) json['v'] = true;
      dbEntries.add(MapEntry(newTrack.path, json));
    }
    if (dbEntries.isEmpty) return;
    trackStatsMap.refresh();
    await _trackStatsDBManager.putAll(dbEntries, (e) => e);
  }

  Future<void> moveStatsDirectory(
    String normalizedOldDir,
    String normalizedNewDir, {
    Iterable<String>? forThesePathsOnly,
    bool ensureNewFileExists = false,
  }) async {
    final pathsOnlySet = forThesePathsOnly?.toSet();
    final existenceCache = <String, bool>{};
    final toUpdate = <Track, Track>{};

    for (final track in trackStatsMap.value.keys.toFixedList()) {
      final normalizedPath = replaceFunctionNormalizePath(track.path);
      final shouldUpdate = replaceFunctionForUpdatedPaths(
        track.path,
        normalizedOldDir,
        normalizedNewDir,
        pathsOnlySet,
        ensureNewFileExists,
        existenceCache,
      );
      if (shouldUpdate) {
        final newPath = replaceFunctionGetNewPath(normalizedPath, normalizedOldDir, normalizedNewDir);
        toUpdate[track] = Track.fromTypeParameter(track.runtimeType, newPath);
      }
    }

    if (toUpdate.isEmpty) return;

    for (final entry in toUpdate.entries) {
      final stats = trackStatsMap.value.remove(entry.key);
      if (stats != null) trackStatsMap.value[entry.value] = stats;
    }
    trackStatsMap.refresh();

    for (final oldNew in toUpdate.entries) {
      final oldValueDB = await _trackStatsDBManager.get(oldNew.key.path);
      await _trackStatsDBManager.put(oldNew.value.path, oldValueDB);
      // await _trackStatsDBManager.delete(oldNew.key.path); // not so important ig, preserve just in case
    }
  }

  Map<String, int> getLibraryMoodsCounts() {
    final counts = <String, int>{};
    _loopLibraryMoods((name, tr) => counts[name] = (counts[name] ?? 0) + 1);
    return counts;
  }

  Map<String, int> getLibraryTagsCounts() {
    final counts = <String, int>{};
    _loopLibraryTags((name, tr) => counts[name] = (counts[name] ?? 0) + 1);
    return counts;
  }

  List<Track>? getTracksForMood(String? name) {
    if (name == null) return null;
    final trs = <Track>[];
    _loopLibraryMoods((currentName, tr) {
      if (currentName == name) {
        trs.add(tr);
      }
    });
    return trs;
  }

  List<Track>? getTracksForTag(String? name) {
    if (name == null) return null;
    final trs = <Track>[];
    _loopLibraryTags((currentName, tr) {
      if (currentName == name) {
        trs.add(tr);
      }
    });
    return trs;
  }

  List<Track>? getTracksForRating(String? name) {
    if (name == null) return null;
    final trs = <Track>[];
    _loopLibraryRatings((currentName, tr) {
      if (currentName == name) {
        trs.add(tr);
      }
    });
    return trs;
  }

  Map<String, List<Track>> getTracksGroupedByMoods({bool sort = true}) {
    final allAvailableMap = <String, List<Track>>{};
    _loopLibraryMoods((mood, tr) => allAvailableMap.addForce(mood, tr));
    if (sort) allAvailableMap.sortByReverse((e) => e.value.length);
    return allAvailableMap;
  }

  void _loopLibraryMoods(void Function(String name, Track tr) callback) {
    final tempSet = <(Track, String)>{};

    // -- from stats map
    for (final e in Indexer.inst.trackStatsMap.value.entries) {
      final tr = e.key;
      if (tr.hasInfoInLibrary()) {
        final moods = e.value.moods;
        if (moods != null) {
          for (var mood in moods) {
            if (tempSet.add((tr, mood))) {
              callback(mood, tr);
            }
          }
        }
      }
    }

    // -- from track embedded tag
    for (var tr in allTracksInLibrary) {
      for (var mood in tr.moodList) {
        if (tempSet.add((tr, mood))) {
          callback(mood, tr);
        }
      }
    }
  }

  Map<String, List<Track>> getTracksGroupedByTags({bool sort = true}) {
    final allAvailableMap = <String, List<Track>>{};
    _loopLibraryTags((tag, tr) => allAvailableMap.addForce(tag, tr));
    if (sort) allAvailableMap.sortByReverse((e) => e.value.length);
    return allAvailableMap;
  }

  void _loopLibraryTags(void Function(String name, Track tr) callback) {
    final tempSet = <(Track, String)>{};

    // -- from stats map
    for (final e in Indexer.inst.trackStatsMap.value.entries) {
      final tr = e.key;
      if (tr.hasInfoInLibrary()) {
        final tags = e.value.tags;
        if (tags != null) {
          for (var tag in tags) {
            if (tempSet.add((tr, tag))) {
              callback(tag, tr);
            }
          }
        }
      }
    }

    // -- from track embedded tag
    for (var tr in allTracksInLibrary) {
      for (var tag in tr.tagsList) {
        if (tempSet.add((tr, tag))) {
          callback(tag, tr);
        }
      }
    }
  }

  Map<String, List<Track>> getTracksGroupedByRatings({bool sort = true}) {
    final allAvailableMap = <String, List<Track>>{};
    _loopLibraryRatings((rating, tr) => allAvailableMap.addForce(rating, tr));
    if (sort) allAvailableMap.sortByReverse((e) => int.tryParse(e.key) ?? 0);
    return allAvailableMap;
  }

  void _loopLibraryRatings(void Function(String name, Track tr) callback) {
    for (var tr in allTracksInLibrary) {
      callback(tr.effectiveRating.toString(), tr);
    }
  }

  Future<bool> _readTrackData([Completer<void>? completer]) async {
    tracksInfoList.clear(); // clearing for cases which refreshing library is required (like after changing separators)
    networkTracksCount.value = 0;
    bool didLoad = false;

    final mediaSorters = <MediaType, SortChainComparables<Track>>{};

    for (final e in MediaType.values) {
      mediaSorters[e] = SearchSortController.inst.getMediaTracksSortingComparables(e);
    }

    await [
      _IndexerIsolateExecuter._readTrackStatsDataSync.thready((dbInfo: AppPaths.TRACKS_STATS_DB_INFO, oldJsonFilePath: AppPaths.TRACKS_STATS_OLD)).then(
        (res) {
          trackStatsMap.value = res;
        },
      ),
      _IndexerIsolateExecuter._readTracksDataSync
          .thready((
            dbInfo: AppPaths.TRACKS_DB_INFO,
            externalDbInfo: AppPaths.TRACKS_EXTERNAL_DB_INFO,
            oldJsonFilePath: AppPaths.TRACKS_OLD,
            splitConfig: _createSplitConfig(),
          ))
          .then(
            (value) async {
              final loadError = value.loadError;
              didLoad = loadError == null;
              if (loadError != null) {
                logger.error('Error reading the tracks db', e: loadError);
                snackyy(title: lang.error, message: loadError, isError: true);
              }

              allTracksMappedByPath = value.allTracksMappedByPath;
              libraryRevision++;
              externalTracksMappedByPath = value.externalTracksMappedByPath;
              allTracksMappedByYTID = value.allTracksMappedByYTID as Map<String, List<T>>;
              tracksInfoList.value = value.tracksInfoList as List<T>;
              networkTracksCount.value = value.networkTracksCount;

              mainMapsGroup.fillAll(
                tracksInfoList.value,
                (tr) =>
                    allTracksMappedByPath[tr.path] ??
                    kDummyExtendedTrack.copyWith(
                      title: tr.path.getFilenameWOExt,
                      path: tr.path,
                      generatePathHash: TagsExtractor.defaultUniqueArtworkHash,
                    ),
                settings.albumIdentifiers.value,
                artistIdentities: value.artistIdentities,
              );
              QueueController.latestPlayedForSourceManager.migrateSources();

              mainMapsGroup.sortAllSync(
                mediaSorters,
                tracksInfoList.value,
              );

              FoldersController.tracksAndVideos.onMapChanged(mainMapFoldersTracksAndVideos.value);
              FoldersController.tracksAndVideos.onFirstLoad();

              FoldersController.tracks.onMapChanged(mainMapFoldersTracks.value);
              FoldersController.tracks.onFirstLoad();
              FoldersController.videos.onMapChanged(mainMapFoldersVideos.value);
              FoldersController.videos.onFirstLoad();

              completer?.completeIfWasnt();

              SearchSortController.inst.refreshPortsIfNecessary(); // -- vip to refresh filtering
            },
          ),
    ].executeAllAndSilentReportErrors();

    printy("All Tracks Length From File: ${tracksInfoList.length}");
    return didLoad;
  }

  /// Same as [_readTrackData] but sorting happens on the spawned isolate, means everything needs to be copied instead of just tracks
  // Future<void> _readTrackDataWithOffloadSorting([Completer<void>? completer]) async {
  //   tracksInfoList.clear(); // clearing for cases which refreshing library is required (like after changing separators)

  //   final mediaSorters = <MediaType, List<Comparable<dynamic> Function(Track)>>{};
  //   final mediaSortersNOTSafeInIsolate = _getMediaTypeSortThatDependOnHistory();
  //   final mediaSortersReverse = settings.mediaItemsTrackSortingReverse.value;

  //   for (final e in MediaType.values) {
  //     if (!mediaSortersNOTSafeInIsolate.contains(e)) {
  //       mediaSorters[e] = SearchSortController.inst.getMediaTracksSortingComparables(e);
  //     }
  //   }

  //   final tracksRecievePort = ReceivePort();

  //   Future<void> handleRecieveTracks() async {
  //     try {
  //       final value = await tracksRecievePort.first;
  //       value as _TracksLoadResult;
  //       allTracksMappedByPath = value.allTracksMappedByPath;
  //       allTracksMappedByYTID = value.allTracksMappedByYTID as Map<String, List<T>>;
  //       tracksInfoList.value = value.tracksInfoList as List<T>;
  //       this.sortMediaTracksSubLists([MediaType.track]);
  //       completer?.completeIfWasnt();
  //     } catch (e, st) {
  //       completer?.completeErrorIfWasnt(e, st);
  //     } finally {
  //       tracksRecievePort.close();
  //     }
  //   }

  //   await [
  //     _IndexerIsolateExecuter._readTrackStatsDataSync.thready([AppPaths.TRACKS_STATS_DB_INFO, AppPaths.TRACKS_STATS_OLD]).then(
  //       (res) {
  //         trackStatsMap.value = res;
  //       },
  //     ),
  //     _IndexerIsolateExecuter._readTracksDataSync
  //         .thready([
  //           AppPaths.TRACKS_DB_INFO,
  //           AppPaths.TRACKS_OLD,
  //           _createSplitConfig(),
  //           mediaSorters,
  //           mediaSortersReverse,
  //           settings.albumIdentifiers.value,
  //           TagsExtractor.defaultUniqueArtworkHash,
  //           tracksRecievePort.sendPort,
  //         ])
  //         .then(
  //           (libraryGroup) async {
  //             mainMapsGroup.updateFrom(libraryGroup);

  //             FoldersController.tracksAndVideos.onMapChanged(mainMapFoldersTracksAndVideos.value);
  //             FoldersController.tracksAndVideos.onFirstLoad();

  //             FoldersController.tracks.onMapChanged(mainMapFoldersTracks.value);
  //             FoldersController.tracks.onFirstLoad();
  //             FoldersController.videos.onMapChanged(mainMapFoldersVideos.value);
  //             FoldersController.videos.onFirstLoad();

  //             _refreshMediaTracksSubListsAfterSort(mediaSorters.keys);

  //             SearchSortController.inst.refreshPortsIfNecessary(); // -- vip to refresh filtering
  //           },
  //         ),
  //     handleRecieveTracks(),
  //   ].executeAllAndSilentReportErrors();

  //   printy("All Tracks Length From File: ${tracksInfoList.length}");
  // }

  static final _featArtistRegex = RegExp(r'\(ft\. |\[ft\. |\(feat\. |\[feat\. ', caseSensitive: false);
  static final _closingBracketRegex = RegExp(r'\)|\]');

  static List<String> splitArtist({
    required String? title,
    required String? originalArtist,
    List<String>? tagged,
    required ArtistsSplitConfig config,
  }) {
    final featArtists = title != null && config.addFeatArtist ? _extractFeatArtists(title) : null;
    if (tagged != null) {
      if (featArtists == null) return tagged;
      final artists = [...tagged];
      config.addSplitTextTo(artists, featArtists);
      return artists;
    }
    final artists = originalArtist == UnknownTags.ARTIST ? [UnknownTags.ARTIST] : config.splitText(originalArtist, fallback: UnknownTags.ARTIST);
    if (featArtists != null) config.addSplitTextTo(artists, featArtists);
    return artists;
  }

  static String? _extractFeatArtists(String title) {
    final match = _featArtistRegex.firstMatch(title);
    if (match == null) return null;
    final start = match.end;
    final closingIndex = title.indexOf(_closingBracketRegex, start);
    final nextFeatIndex = title.indexOf(_featArtistRegex, start);
    final isNextFeatFirst = nextFeatIndex != -1 && (closingIndex == -1 || nextFeatIndex < closingIndex);
    final end = isNextFeatFirst ? nextFeatIndex : closingIndex;
    return end == -1 ? title.substring(start) : title.substring(start, end);
  }

  static String removeFeatArtistsFromTitle(String title) {
    final match = _featArtistRegex.firstMatch(title);
    if (match == null) return title;
    final closingIndex = title.indexOf(_closingBracketRegex, match.end);
    var start = match.start;
    var end = closingIndex == -1 ? title.length : closingIndex + 1;
    if (start > 0 && title.codeUnitAt(start - 1) == 0x20) {
      start--;
    } else if (end < title.length && title.codeUnitAt(end) == 0x20) {
      end++;
    }
    return title.replaceRange(start, end, '');
  }

  static List<String> splitComposer(
    String? originalComposer, {
    List<String>? tagged,
    required ArtistsSplitConfig config,
  }) {
    if (tagged != null) return tagged;
    if (originalComposer == UnknownTags.COMPOSER) return [UnknownTags.COMPOSER];
    return config.splitText(
      originalComposer,
      fallback: UnknownTags.COMPOSER,
    );
  }

  static List<String> splitAlbumArtist(
    String? originalAlbumArtist, {
    List<String>? tagged,
    required ArtistsSplitConfig config,
  }) {
    if (tagged != null) return tagged;
    return config.splitText(
      originalAlbumArtist,
      fallback: UnknownTags.ALBUMARTIST,
    );
  }

  static List<String> splitGenre(
    String? originalGenre, {
    List<String>? tagged,
    required GenresSplitConfig config,
  }) {
    if (tagged != null) return tagged;
    if (originalGenre == UnknownTags.GENRE) return [UnknownTags.GENRE];
    return config.splitText(
      originalGenre,
      fallback: UnknownTags.GENRE,
    );
  }

  static List<String> splitStyle(
    String? originalStyle, {
    List<String>? tagged,
    required GenresSplitConfig config,
  }) {
    if (tagged != null) return tagged;
    return config.splitText(
      originalStyle,
      fallback: UnknownTags.STYLE,
    );
  }

  static List<String> splitGeneral(
    String? originalText, {
    List<String>? tagged,
    required GeneralSplitConfig config,
  }) {
    if (tagged != null) return tagged;
    return config.splitText(
      originalText,
      fallback: null,
    );
  }

  static List<String> splitAlbum(
    String? originalText, {
    List<String>? tagged,
    required AlbumsSplitConfig config,
  }) {
    if (tagged != null) return tagged;
    if (originalText == UnknownTags.ALBUM) return [UnknownTags.ALBUM];
    return config.splitText(
      originalText,
      fallback: null,
    );
  }

  Set<String> _getPhysicalMediasPaths() {
    final paths = <String>{};
    final tracks = tracksInfoList.value;
    for (int i = 0; i < tracks.length; i++) {
      final tr = tracks[i];
      if (tr.isPhysical) paths.add(tr.path);
    }
    return paths;
  }

  Future<IndexerFilesDiff> getPathsDifference(DirsFileFilterResult currentFiles) async {
    final filteredFiles = _filteredFiles;
    final duplicateFiles = _duplicates.files;
    final isPreventingDuplicates = settings.preventDuplicatedTracks.value;
    await filteredFiles.ensureLoaded();
    if (isPreventingDuplicates) await duplicateFiles.ensureLoaded();

    final newPaths = <String>{};
    final modifiedPaths = <String>{};
    final deletedPaths = _getPhysicalMediasPaths();
    final filteredPaths = <String>{};
    final duplicatePaths = <String>{};
    final newAndModifiedStats = <String, FileStatsAdv>{};

    final allTracksMappedByPath = this.allTracksMappedByPath;
    final stats = currentFiles.stats;
    final minSize = settings.indexMinFileSizeInB.value;
    final minDurMS = settings.indexMinDurationInSec.value * 1000;
    int index = -1;
    for (final path in currentFiles.allPaths) {
      index++;
      final isInLibrary = deletedPaths.remove(path);
      if (isInLibrary) {
        if (stats == null || !stats.isKnownAt(index)) continue;
        final trExt = allTracksMappedByPath[path];
        if (trExt == null) continue;
        // -- seconds, windows tracks indexed before had no milliseconds
        final isSameDate = trExt.dateModified ~/ 1000 == stats.modifiedMSAt(index) ~/ 1000;
        if (isSameDate && trExt.size == stats.sizeAt(index)) continue;
        modifiedPaths.add(path);
      } else {
        if (stats != null) {
          final filteredFile = filteredFiles.getUnchanged(path, stats, index);
          final isStillFiltered = filteredFile != null && filteredFile.isFiltered(minSize: minSize, minDurMS: minDurMS);
          if (isStillFiltered) {
            filteredPaths.add(path);
            continue;
          }
          final isStillDuplicate = isPreventingDuplicates && duplicateFiles.getUnchanged(path, stats, index) != null;
          if (isStillDuplicate) {
            duplicatePaths.add(path);
            continue;
          }
        }
        newPaths.add(path);
      }
      final fileStats = stats?.toStatsAt(index);
      if (fileStats != null) newAndModifiedStats[path] = fileStats;
    }

    return IndexerFilesDiff(
      newPaths: newPaths,
      modifiedPaths: modifiedPaths,
      deletedPaths: deletedPaths,
      filteredPaths: filteredPaths,
      duplicatePaths: duplicatePaths,
      stats: newAndModifiedStats,
    );
  }

  /// [strictNoMedia] forces all subdirectories to follow the same result of the parent.
  ///
  /// ex: if (.nomedia) was found in [/storage/0/Music/],
  /// then subdirectories [/storage/0/Music/folder1/], [/storage/0/Music/folder2/] & [/storage/0/Music/folder2/subfolder/] will be excluded too.
  Future<Set<String>> getAudioFiles({bool strictNoMedia = true}) async {
    final result = await _listAudioFiles(strictNoMedia: strictNoMedia, withStats: false);
    return result.allPaths;
  }

  /// stats are left out with media store, it re-fetches everything anyway.
  Future<DirsFileFilterResult> getAudioFilesForRefresh() {
    return _listAudioFiles(withStats: !_defaultUseMediaStore);
  }

  Future<DirsFileFilterResult> _listAudioFiles({bool strictNoMedia = true, required bool withStats}) async {
    tracksExcludedByNoMedia.value = 0;

    final includeVideos = _includeVideosAsTracks;
    final extensions = includeVideos ? NamidaFileExtensionsWrapper.audioAndVideo : NamidaFileExtensionsWrapper.audio;
    final m3uExtensions = settings.enableM3USyncStartup.value ? NamidaFileExtensionsWrapper.m3u : null;
    final dirsFilterer = DirsFileFilter(
      extensions: extensions,
      imageExtensions: NamidaFileExtensionsWrapper.image,
      m3uExtensions: m3uExtensions,
      blacklistExtensions: settings.extensionsBlacklist.value,
      strictNoMedia: strictNoMedia,
      withStats: withStats,
      skipSameNameVideos: includeVideos,
    );
    final result = await dirsFilterer.filter();
    if (m3uExtensions != null) unawaited(PlaylistController.inst.importListedM3UFiles(result.m3uPaths));

    final allPaths = result.allPaths;

    allAudioFiles.value = allPaths;
    final excludedByNoMedia = result.excludedByNoMedia;
    _excludedByNoMedia = excludedByNoMedia;
    tracksExcludedByNoMedia.value += excludedByNoMedia.values.fold(0, (count, files) => count + files.length);
    final isFirstFolderCoversListing = _allFolderCovers == null;
    _allFolderCovers = result.folderCovers;
    if (isFirstFolderCoversListing) Player.inst.refreshNotification();

    printy("Paths Found: ${allPaths.length}");
    return result;
  }

  Future<List<TrackExtended>> _fetchMediaStoreTracks() async {
    if (!_defaultUseMediaStore) return [];
    final allMusic = await _audioQuery.querySongs();
    // -- folders selected will be ignored when [_defaultUseMediaStore] is enabled.
    final excludedDirs = settings.directoriesToExclude.value;
    if (excludedDirs.isNotEmpty) allMusic.removeWhere((song) => DirsFileFilter.findLocalRootPath(song.data, excludedDirs) != null);
    final tracks = <TrackExtended>[];

    final splitConfig = SplitArtistGenreConfigsWrapper.settings();

    for (final e in allMusic) {
      final map = e.getMap;
      final albumArtist = map['album_artist'] as String?;
      final mood = map['mood'];
      final tag = map['tag'] ?? map['tags'];
      final bitrate = map['bitrate'] as int?;
      final disc = map['disc_number'] as int?;
      final discTo = map['disc_total'] as int?;
      final trackTo = map['track_total'] as int?;
      final yearString = map['year'] as String?;
      final path = e.data;
      final dateAddedMS = (e.dateAdded ?? 0) * 1000;
      final dateModifiedMS = (e.dateModified ?? 0) * 1000;
      final trext = TrackExtended.derive(
        splitConfig: splitConfig,
        mbAlbumId: '',
        mbAlbumArtistId: '',
        title: e.title,
        originalArtist: e.artist ?? UnknownTags.ARTIST,
        originalAlbum: e.album ?? UnknownTags.ALBUM,
        albumArtist: albumArtist ?? UnknownTags.ALBUMARTIST,
        originalGenre: e.genre ?? UnknownTags.GENRE,
        originalStyle: UnknownTags.STYLE,
        originalMood: mood ?? '',
        composer: e.composer ?? '',
        trackNo: e.track ?? 0,
        trackTo: trackTo ?? 0,
        durationMS: e.duration ?? 0, // `e.duration` => milliseconds
        chapters: null,
        year: TrackExtended.enforceYearFormat(yearString) ?? 0,
        yearText: yearString ?? '',
        size: e.size,
        dateAdded: dateAddedMS,
        dateModified: dateModifiedMS,
        path: path,
        comment: '',
        description: '',
        synopsis: '',
        bitrate: bitrate == null ? 0 : bitrate ~/ 1000,
        sampleRate: 0,
        bits: 0,
        isLossless: null,
        format: '',
        channels: '',
        discNo: disc ?? 0,
        discTo: discTo ?? 0,
        discSubtitle: null,
        language: '',
        lyrics: '',
        label: '',
        releaseType: '',
        bpm: 0,
        musicalKey: '',
        explicitStatus: null,
        rating: 0.0,
        originalTags: tag,
        gainData: null,
        sortInfo: null,
        multiValues: null,
        extraTags: null,
        isVideo: e.data.isVideo(),
        hashKey: TrackExtended.generateHashKeyIfEnabled(null, path, null),
        server: null,
        serverFolder: null,
        serverVideos: null,
        hasNoEmbeddedArtwork: false,
      );
      tracks.add(trext);
      _backupMediaStoreIDS[trext.pathToImage] = (trext.asTrack(), e.id);
    }
    return tracks;
  }

  void updateImageSizesInStorage({required int removedCount, required int removedSize}) {
    artworksInStorage.value -= removedCount;
    artworksSizeInStorage.value -= removedSize;
  }

  Future<void> calculateAllImageSizesInStorage() async {
    final stats = await _caclulateDirectoryInfoIsolate.thready((dirPath: AppDirs.ARTWORKS, token: RootIsolateToken.instance));
    artworksInStorage.value = stats.$1;
    artworksSizeInStorage.value = stats.$2;
  }

  static (int, int) _caclulateDirectoryInfoIsolate(({String dirPath, RootIsolateToken? token}) p) {
    final dirPath = p.dirPath;
    final token = p.token;
    if (token != null) BackgroundIsolateBinaryMessenger.ensureInitialized(token);

    int totalCount = 0;
    int totalSize = 0;

    void calDirRecursive(Directory dir) {
      final files = dir.listSyncSafe();
      for (var f in files) {
        if (f is File) {
          try {
            totalSize += (f).lengthSync();
            totalCount++;
          } catch (_) {}
        } else {
          try {
            calDirRecursive(f as Directory);
          } catch (_) {}
        }
      }
    }

    calDirRecursive(Directory(dirPath));

    return (totalCount, totalSize);
  }

  // static int _caclulateDirectoryCountIsolate(String dirPath) {
  //   int totalCount = 0;

  // void calDirRecursive(Directory dir) {
  //   final files = dir.listSyncSafe();
  //   for (var f in files) {
  //     if (f is File) {
  //       totalCount++;
  //     } else {
  //       try {
  //         calDirRecursive(f as Directory);
  //       } catch (_) {}
  //     }
  //   }
  // }

  //   calDirRecursive(Directory(dirPath));

  //   return totalCount;
  // }

  // Future<void> updateColorPalettesSizeInStorage({String? newPalettePath}) async {
  //   if (newPalettePath != null) {
  //     colorPalettesInStorage.value++;
  //     return;
  //   }
  //   final count = await _caclulateDirectoryCountIsolate.thready(AppDirs.PALETTES);
  //   colorPalettesInStorage.value = count;
  // }

  Future<void> clearImageCache() async {
    await Directory(AppDirs.ARTWORKS).delete(recursive: true);
    await Directory(AppDirs.ARTWORKS).create();
    artworksBytesMap.clear();
    ArtworkWidget.refreshAllImageFiles();
    if (Platform.isAndroid) AudioService.evictArtworkCache();
    Indexer.createDefaultNamidaArtworkIfRequired();
    calculateAllImageSizesInStorage();
  }

  static Future<String> createDefaultNamidaArtworkIfRequired() async {
    if (!await File(AppPaths.NAMIDA_LOGO_LAYER).exists()) {
      final byteData = await rootBundle.load(NamidaChannel.defaultLayerIconForPlatform);
      final file = await File(AppPaths.NAMIDA_LOGO_LAYER).create(recursive: true);
      await file.writeAsBytes(byteData.buffer.asUint8List());
    }
    return AppPaths.NAMIDA_LOGO_LAYER;
  }

  static SplitArtistGenreConfigsWrapper _createSplitConfig() {
    return SplitArtistGenreConfigsWrapper.settings();
  }

  /// call after artwork files were written or deleted, every place showing them reloads.
  static void refreshArtworkFiles(List<String> imagePaths) {
    final indexer = Indexer.inst;
    for (final imagePath in imagePaths) {
      indexer.artworksBytesMap.remove(imagePath);
      indexer.artworksFilesMap.remove(imagePath);
    }
    ArtworkWidget.refreshImageFiles(imagePaths);
    if (Platform.isAndroid) AudioService.evictArtworkCache();
  }
}

class _IndexerIsolateExecuter {
  /// reading stats db containing track rating etc.
  static Future<Map<Track, TrackStats>> _readTrackStatsDataSync(({DbWrapperFileInfo dbInfo, String oldJsonFilePath}) params) async {
    final statsDbInfo = params.dbInfo;
    final oldJsonFilePath = params.oldJsonFilePath;

    final statsDBManager = await DBWrapper.openFromInfoSyncTry(
      fileInfo: statsDbInfo,
      config: const DBConfig(
        createIfNotExist: true,
        autoDisposeTimerDuration: null, // we close manually
      ),
    );

    final trackStatsMap = <Track, TrackStats>{};

    try {
      statsDBManager?.loadEverythingKeyed(
        (key, value) {
          final track = Track.fromJson(key, isVideo: value['v'] == true);
          final stats = TrackStats.fromJsonWithoutTrack(track, value);
          trackStatsMap[stats.track] = stats;
        },
      );

      // -- migrating tracks stats json to db
      final statsJsonFile = File(oldJsonFilePath);
      if (statsJsonFile.existsSync()) {
        final list = statsJsonFile.readAsJsonSync() as List?;
        if (list != null) {
          for (final item in list) {
            try {
              final trst = TrackStats.fromJson(item);
              if (trackStatsMap[trst.track] == null) {
                final jsonDetails = trst.toJsonWithoutTrack();
                if (jsonDetails != null) {
                  trackStatsMap[trst.track] = trst;
                  statsDBManager?.put(trst.track.path, trst.toJsonWithoutTrack());
                }
              }
            } catch (_) {}
          }
        }
        statsJsonFile.deleteSync();
      }
    } catch (_) {}
    statsDBManager?.close();
    return trackStatsMap;
  }

  /// Reading actual tracks db.
  static Future<_TracksLoadResult> _readTracksDataSync(
    ({DbWrapperFileInfo dbInfo, DbWrapperFileInfo externalDbInfo, String oldJsonFilePath, SplitArtistGenreConfigsWrapper splitConfig}) params,
  ) async {
    final tracksDbInfo = params.dbInfo;
    final externalDbInfo = params.externalDbInfo;
    final oldJsonFilePath = params.oldJsonFilePath;
    final splitconfig = params.splitConfig;
    // --------- enable only if sorting will be done here ---------
    // final mediaItemsTrackSorters = paramsList[3] as Map<MediaType, List<Comparable<dynamic> Function(Track)>>;
    // final mediaItemsTrackSortingReverse = paramsList[4] as Map<MediaType, bool>;
    // final albumIdentifiers = paramsList[5] as List<AlbumIdentifier>;
    // final generatePathHash = paramsList[6] as bool? ?? false;
    // final tracksInitPort = paramsList[7] as SendPort;
    // ------------------

    Object? loadError;
    bool didLoad = false;
    final tracksDBManager = await DBWrapper.openFromInfoSyncTry(
      fileInfo: tracksDbInfo,
      config: const DBConfig(
        createIfNotExist: true,
        autoDisposeTimerDuration: null, // we close manually
        resetIfCorrupted: true,
      ),
      onFailed: (sqlException) => loadError = sqlException,
    );
    final allTracksMappedByPath = <String, TrackExtended>{};
    final tracksInfoList = <Track>[];
    var allTracksMappedByYTID = <String, List<Track>>{};
    int networkTracksCount = 0;

    try {
      tracksDBManager!.loadEverythingKeyed(
        (path, item) {
          try {
            final trExt = TrackExtended.fromJson(
              path,
              item,
              splitConfig: splitconfig,
            );
            final track = trExt.asTrack();
            allTracksMappedByPath[track.path] = trExt;
            tracksInfoList.add(track);
            if (track.isNetwork) networkTracksCount++;
            Indexer._addToYTIDMap(allTracksMappedByYTID, trExt.youtubeID, track);
          } catch (_) {}
        },
      );
      didLoad = true;

      // -- migrating tracks json to db
      final tracksJsonFile = File(oldJsonFilePath);
      if (tracksJsonFile.existsSync()) {
        final list = tracksJsonFile.readAsJsonSync() as List?;
        if (list != null) {
          for (final item in list) {
            try {
              final trExt = TrackExtended.fromJson(
                item['path'] ?? '',
                item,
                splitConfig: splitconfig,
              );
              final track = trExt.asTrack();
              allTracksMappedByPath[track.path] = trExt;
              tracksInfoList.add(track);
              if (track.isNetwork) networkTracksCount++;
              Indexer._addToYTIDMap(allTracksMappedByYTID, trExt.youtubeID, track);
              tracksDBManager.put(track.path, trExt.toJsonWithoutPath());
            } catch (_) {}
          }
        }
        tracksJsonFile.deleteSync();
      }
    } catch (e) {
      if (!didLoad) loadError ??= e;
    }

    tracksDBManager?.close();

    final externalTracksMappedByPath = await _readExternalTracksDataSync(externalDbInfo, splitconfig);

    return _TracksLoadResult(
      tracksInfoList: tracksInfoList,
      artistIdentities: ArtistIdentities.of(allTracksMappedByPath.values),
      allTracksMappedByPath: allTracksMappedByPath,
      externalTracksMappedByPath: externalTracksMappedByPath,
      allTracksMappedByYTID: allTracksMappedByYTID,
      networkTracksCount: networkTracksCount,
      loadError: loadError?.toString(),
    );

    // --------- enable only if sorting will be done here ---------
    // tracksInitPort.send(
    //   _TracksLoadResult(
    //     tracksInfoList: tracksInfoList,
    //     allTracksMappedByPath: allTracksMappedByPath,
    //     allTracksMappedByYTID: allTracksMappedByYTID,
    //   ),
    // );

    // // -- so that sorting works, the Indexer here is local to this isolate only
    // Indexer.inst.allTracksMappedByPath = allTracksMappedByPath;
    // Indexer.inst.tracksInfoList.value = tracksInfoList;
    // Indexer.inst.allTracksMappedByYTID = allTracksMappedByYTID;

    // final libraryGroup = LibraryGroup();
    // libraryGroup.fillAll(
    //   tracksInfoList,
    //   (tr) =>
    //       allTracksMappedByPath[tr.path] ??
    //       kDummyExtendedTrack.copyWith(
    //         title: tr.path.getFilenameWOExt,
    //         path: tr.path,
    //         generatePathHash: generatePathHash,
    //       ),
    //   albumIdentifiers,
    // );

    // libraryGroup.sortAllSync(
    //   mediaItemsTrackSorters,
    //   mediaItemsTrackSortingReverse,
    //   tracksInfoList,
    // );

    // return libraryGroup;
    // ------------------
  }

  static Future<Map<String, TrackExtended>> _readExternalTracksDataSync(DbWrapperFileInfo dbInfo, SplitArtistGenreConfigsWrapper splitConfig) async {
    final externalTracksMappedByPath = <String, TrackExtended>{};
    if (!dbInfo.file.existsSync()) return externalTracksMappedByPath;

    final dbManager = await DBWrapper.openFromInfoSyncTry(
      fileInfo: dbInfo,
      config: const DBConfig(
        autoDisposeTimerDuration: null,
      ),
    );
    try {
      dbManager?.loadEverythingKeyed(
        (path, item) {
          try {
            externalTracksMappedByPath[path] = TrackExtended.fromJson(
              path,
              item,
              splitConfig: splitConfig,
            );
          } catch (_) {}
        },
      );
    } catch (_) {}
    dbManager?.close();

    return externalTracksMappedByPath;
  }
}

class _TracksLoadResult {
  final List<Track> tracksInfoList;
  final ArtistIdentities artistIdentities;
  final Map<String, TrackExtended> allTracksMappedByPath;
  final Map<String, TrackExtended> externalTracksMappedByPath;
  final Map<String, List<Track>> allTracksMappedByYTID;
  final int networkTracksCount;
  final String? loadError;

  const _TracksLoadResult({
    required this.tracksInfoList,
    required this.artistIdentities,
    required this.allTracksMappedByPath,
    required this.externalTracksMappedByPath,
    required this.allTracksMappedByYTID,
    required this.networkTracksCount,
    required this.loadError,
  });
}

class IndexerFilesDiff {
  final Set<String> newPaths;
  final Set<String> modifiedPaths;
  final Set<String> deletedPaths;

  /// unchanged files still filtered by size or duration, left out of [newPaths].
  final Set<String> filteredPaths;

  /// unchanged copies of library tracks, left out of [newPaths].
  final Set<String> duplicatePaths;

  /// of new and modified files.
  final Map<String, FileStatsAdv> stats;

  const IndexerFilesDiff({
    required this.newPaths,
    required this.modifiedPaths,
    required this.deletedPaths,
    required this.filteredPaths,
    required this.duplicatePaths,
    required this.stats,
  });

  IndexerFilesDiff withoutDeletedPaths() {
    return IndexerFilesDiff(
      newPaths: newPaths,
      modifiedPaths: modifiedPaths,
      deletedPaths: const {},
      filteredPaths: filteredPaths,
      duplicatePaths: duplicatePaths,
      stats: stats,
    );
  }
}

class FileStatsAdv {
  final int? creationDateMS;
  final int? modifiedMS;
  final int? size;

  const FileStatsAdv({
    required this.creationDateMS,
    required this.modifiedMS,
    required this.size,
  });

  factory FileStatsAdv.fromFileStat(FileStat stat) {
    return FileStatsAdv(
      creationDateMS: stat.creationDate.millisecondsSinceEpoch,
      modifiedMS: stat.modified.millisecondsSinceEpoch,
      size: stat.size,
    );
  }
}

class _ServerTracksFetchInfo {
  final DirectoryIndexServer dir;
  final MusicWebServer server;

  /// 0 when unknown.
  final Future<int> tracksCount;

  const _ServerTracksFetchInfo({
    required this.dir,
    required this.server,
    required this.tracksCount,
  });
}

class _RemotePlaylistImportInfo {
  final MusicWebServer server;
  final String dbKey;
  final String serverKey;

  const _RemotePlaylistImportInfo({
    required this.server,
    required this.dbKey,
    required this.serverKey,
  });
}
