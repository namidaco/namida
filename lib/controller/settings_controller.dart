import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:basic_audio_handler/basic_audio_handler.dart';
import 'package:flutter_scrollbar_modified/flutter_scrollbar_modified.dart';
import 'package:history_manager/history_manager.dart';
import 'package:path/path.dart' as p;
import 'package:youtipie/core/http.dart';

import 'package:namida/base/settings_file_writer.dart';
import 'package:namida/class/count_per_row.dart';
import 'package:namida/class/eggs_data.dart';
import 'package:namida/class/equalizer_device_link.dart';
import 'package:namida/class/lang.dart';
import 'package:namida/class/lyrics_style.dart';
import 'package:namida/class/named_presets.dart';
import 'package:namida/class/player_config_preset.dart';
import 'package:namida/class/queue_insertion.dart';
import 'package:namida/class/shortcut_data.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/controller/audio_output_controller.dart';
import 'package:namida/controller/directory_index.dart';
import 'package:namida/controller/file_browser.dart';
import 'package:namida/controller/platform/shortcuts_manager/shortcuts_manager.dart';
import 'package:namida/controller/romanizer/romanizer_engine.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/class/return_youtube_dislike.dart';
import 'package:namida/youtube/class/sponsorblock.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';

part 'settings.debug_keys.dart';
part 'settings.equalizer.dart';
part 'settings.extra.dart';
part 'settings.keys.dart';
part 'settings.player.dart';
part 'settings.shortcuts.dart';
part 'settings.party.dart';
part 'settings.sync.dart';
part 'settings.tutorial.dart';
part 'settings.youtube.dart';

final settings = _SettingsController._internal();

class _SettingsController extends _SettingsKeysWriter {
  _SettingsController._internal();

  Future<void> prepareAllSettings() async {
    await Future.wait([
      this.prepareSettingsFile(),
      this.equalizer.prepareSettingsFile(),
      this.player.prepareSettingsFile(),
      this.youtube.prepareSettingsFile(),
      this.extra.prepareSettingsFile(),
      this.sync.prepareSettingsFile(),
      this.party.prepareSettingsFile(),
      this.tutorial.prepareSettingsFile(),
      if (isDesktop) this.shortcuts.prepareSettingsFile(),
    ]);
    final legacyWindowBounds = _legacyWindowBounds;
    if (legacyWindowBounds != null) {
      _legacyWindowBounds = null;
      if (extra.windowBounds.userValue == null) extra.windowBounds.save(legacyWindowBounds);
    }
  }

  /// the main file stored the window bounds before `extra` existed, applied once both files loaded.
  Rect? _legacyWindowBounds;

  /// applies each settings file of an extracted backup, see [_SettingsKeysWriter.applyBackupJson].
  Future<void> applyBackupFiles(String Function(String filePath) backupPathOf) async {
    final writers = <_SettingsKeysWriter>[this, equalizer, player, youtube, extra, sync, party, tutorial, if (isDesktop) shortcuts];
    for (final writer in writers) {
      final backupFile = File(backupPathOf(writer.filePath));
      final json = await backupFile.readAsJson();
      if (json is Map<String, dynamic>) writer.applyBackupJson(json);
    }
  }

  SettingsFileWriter syncWriterOf(SyncDataItem item) => switch (item) {
    SyncDataItem.settingsGeneral => this,
    SyncDataItem.settingsPlayer => player,
    SyncDataItem.settingsYoutube => youtube,
    _ => throw ArgumentError.value(item, 'item', 'not a settings item'),
  };

  @override
  bool get syncable => true;

  /// scan and lyrics folders of both sides stay when a backup is applied.
  @override
  Object? _backupJsonFor(String name, Object? backupJson) {
    final isSingleFolder = name == defaultBackupLocation.name || name == defaultFolderStartupLocation.name || name == defaultFolderStartupLocationVideos.name;
    if (isSingleFolder) return _backupFolderFor(name, backupJson);
    if (name == lyricsFolders.name && backupJson is List) {
      // -- lyrics are saved in the first one
      final usableFolders = backupJson.whereType<String>().where(_SettingsKeysWriter._canFolderBeHere);
      return <Object?>{...usableFolders, ...lyricsFolders.value, ...backupJson}.toFixedList();
    }
    if (name != directoriesToScan.name || backupJson is! List) return backupJson;
    final backupDirs = backupJson.map(const _DirectoryIndexCodec().decode).toSet();
    return [
      ...backupJson,
      for (final dir in directoriesToScan.value)
        if (!backupDirs.contains(dir)) dir.toMap(),
    ];
  }

  final equalizer = _EqualizerSettings._internal();
  final player = _PlayerSettings._internal();
  final youtube = _YoutubeSettings._internal();
  final extra = _ExtraSettings._internal();
  final tutorial = _TutorialSettings._internal();
  final sync = _SyncSettings._internal();
  final party = _PartySettings._internal();
  final shortcuts = _ShortcutsSettings._internal();

  late final language = _keyObject<NamidaLanguage?>('language', null, NamidaLanguage.fromJson, (v) => v?.toJson(), sync: false);
  late final themeMode = _keyEnum('themeMode', ThemeMode.system, ThemeMode.values);
  late final pitchBlack = _key('pitchBlack', false);
  late final pitchBlackAdv = _key<int?>('pitchBlackAdv', null);
  late final autoColor = _key('autoColor', true, sync: false);
  late final animatedTheme = _key('animatedTheme', true, sync: false);
  late final staticColor = _key<int?>('staticColor_v2', null);
  late final staticColorDark = _key<int?>('staticColorDark_v2', null);
  late final libraryTabs = _keyEnumList(
    'libraryTabs',
    const [LibraryTab.home, LibraryTab.tracks, LibraryTab.artists, LibraryTab.playlists, LibraryTab.folders, LibraryTab.youtube],
    LibraryTab.values,
    item: const _LibraryTabGroupCodec(),
  );

  late final borderRadiusMultiplier = _key('borderRadiusMultiplier', isKuru ? 0.9 : 1.0);
  late final fontScaleFactor = _key('fontScaleFactor', 0.85);
  late final artworkCacheHeightMultiplier = _key('artworkCacheHeightMultiplier', isDesktop || isKuru ? 1.0 : 0.9, sync: false);
  late final trackThumbnailSizeinList = _key('trackThumbnailSizeinList', isKuru ? 90.0 : 70.0);
  late final trackListTileHeight = _key('trackListTileHeight', isKuru ? 60.0 : 70.0);
  late final albumThumbnailSizeinList = _key('albumThumbnailSizeinList', 90.0);
  late final albumListTileHeight = _key('albumListTileHeight', 90.0);

  late final useMediaStore = _key('useMediaStore_v2', false, sync: false);
  late final includeVideos = _key('includeVideos', true, sync: false);
  late final cacheArtworks = _key('cacheArtworks', true, sync: false);
  late final displayTrackNumberinAlbumPage = _key('displayTrackNumberinAlbumPage', true);
  late final albumCardTopRightDate = _key('albumCardTopRightDate', true);
  late final albumQuickPlayMode = _keyEnum('albumQuickPlayMode', QuickPlayMode.play, QuickPlayMode.values);
  late final forceSquaredTrackThumbnail = _key('forceSquaredTrackThumbnail', false);
  late final forceSquaredAlbumThumbnail = _key('forceSquaredAlbumThumbnail', false);
  late final useAlbumStaggeredGridView = _key('useAlbumStaggeredGridView', false);
  late final useSettingCollapsedTiles = _key('useSettingCollapsedTiles', true);
  late final mediaGridCounts = _keyMap<LibraryTab, CountPerRow?>(
    'mediaGridCounts',
    const {LibraryTab.albums: null, LibraryTab.artists: null, LibraryTab.genres: null, LibraryTab.playlists: CountPerRow(1)},
    key: LibraryTab.values.asCodec(),
    value: const _CountPerRowCodec(),
  );
  late final subpageInfoStyles = _keyMap<MediaType, SubpageInfoStyle>(
    'subpageInfoStyles',
    const {
      MediaType.album: SubpageInfoStyle.heroBanner,
      MediaType.genre: SubpageInfoStyle.blurBackdrop,
      MediaType.playlist: SubpageInfoStyle.banner,
    },
    key: MediaType.values.asCodec(),
    value: SubpageInfoStyle.values.asCodec(),
  );
  late final artworkCollageStyle = _keyEnum('artworkCollageStyle', ArtworkCollageStyle.grid, ArtworkCollageStyle.values);
  late final activeAlbumTypes = _keyMap<AlbumType, bool>(
    'activeAlbumTypes',
    const {AlbumType.single: true, AlbumType.normal: true},
    key: AlbumType.values.asCodec(),
  );

  /// true shows only albums with the type, false hides them.
  late final additionalReleaseTypesFilter = _keyMap<String, bool>('additionalReleaseTypesFilter', const {});
  late final activeTrSearch = _keyMap<TrackTypeSearch, bool>(
    'activeTrSearch',
    const {TrackTypeSearch.tr: true, TrackTypeSearch.v: true},
    key: TrackTypeSearch.values.asCodec(),
  );
  late final enableBlurEffect = _key('enableBlurEffect', isDesktop, sync: false);
  late final enableGlowEffect = _key('enableGlowEffect', isDesktop, sync: false);
  late final enableGlowBehindVideo = _key('enableGlowBehindVideo', false, sync: false);
  late final hourFormat12 = _key('hourFormat12', true);
  late final dateTimeFormat = _key('dateTimeFormat', isKuru ? '[dd.MM.yyyy] EEE' : 'MMM yyyy');
  late final trackArtistsSeparators = _keyList<String>('trackArtistsSeparators', const ['&', ',', ';', '//', ' ft. ', ' x ']);
  late final trackGenresSeparators = _keyList<String>('trackGenresSeparators', const ['&', ',', ';', '//', ' x ']);
  late final trackAlbumsSeparators = _keyList<String>('trackAlbumsSeparators', const ['\u00A0']);
  late final trackArtistsSeparatorsBlacklist = _keyList<String>('trackArtistsSeparatorsBlacklist', isKuru ? const ['T & Sugah', 'Miles & Miles'] : const []);
  late final trackGenresSeparatorsBlacklist = _keyList<String>('trackGenresSeparatorsBlacklist', const []);
  late final trackAlbumsSeparatorsBlacklist = _keyList<String>('trackAlbumsSeparatorsBlacklist', const []);
  late final extensionsBlacklist = _keyList<String>('extensionsBlacklist', const [], sync: false);
  late final fileBrowserSort = _keyEnum('fileBrowserSort', FileBrowserSortType.name, FileBrowserSortType.values);
  late final fileBrowserSortReversed = _key('fileBrowserSortReversed', false);
  late final tracksSortSearch = _keyEnum('tracksSortSearch', isKuru ? SortType.mostPlayed : SortType.title, SortType.values);
  late final tracksSortSearchReversed = _key('tracksSortSearchReversed', false);
  late final tracksSortSearchIsAuto = _key('tracksSortSearchIsAuto_v2', true);
  late final tracksSearchShowLessRelevant = _key('tracksSearchShowLessRelevant', false);
  static final _kDefaultGroupSorting = <MediaType, SortChain<GroupSortType>>{
    MediaType.album: SortChain.of(isKuru ? const [GroupSortType.numberOfTracks] : const [GroupSortType.album], reverse: isKuru),
    MediaType.artist: SortChain.of(isKuru ? const [GroupSortType.numberOfTracks] : const [GroupSortType.artistsList], reverse: isKuru),
    MediaType.genre: SortChain.of(const [GroupSortType.genresList]),
    MediaType.language: SortChain.of(const [GroupSortType.title]),
    MediaType.mood: SortChain.of(const [GroupSortType.title]),
    MediaType.tag: SortChain.of(const [GroupSortType.title]),
    MediaType.playlist: SortChain.of(const [GroupSortType.modifiedDate]),
  };

  /// artist and genre variants share one entry, read through [groupSortingOf].
  late final mediaGroupSorting = _keyMap<MediaType, SortChain<GroupSortType>>(
    'mediaGroupSorting',
    _kDefaultGroupSorting,
    key: MediaType.values.asCodec(),
    value: const _ObjectCodec(_groupSortingFromJson, _sortingToJson),
  );
  late final artistAlbumsSort = _key<GroupSortType?>('artistAlbumsSort', null, codec: GroupSortType.values.asCodec());
  late final artistAlbumsSortReversed = _key('artistAlbumsSortReversed', false);
  late final playlistsGroupByTags = _key('playlistsGroupByTags', false);
  late final playlistsCompactLayout = _key('playlistsCompactLayout', false);
  late final ytPlaylistSort = _keyEnum('ytPlaylistSort', GroupSortType.modifiedDate, GroupSortType.values);
  late final ytPlaylistSortReversed = _key('ytPlaylistSortReversed', true);
  late final indexMinDurationInSec = _key('indexMinDurationInSec', 5, sync: false);
  late final indexMinFileSizeInB = _key('indexMinFileSizeInB', 100 * 1024, sync: false);

  /// used while no preset is active, searching reads [trackSearchFilter].
  late final trackSearchFilterDefault = _keyList(
    'trackSearchFilter',
    isKuru
        ? const [TrackSearchFilter.filename, TrackSearchFilter.title, TrackSearchFilter.artist, TrackSearchFilter.album, TrackSearchFilter.comment, TrackSearchFilter.year]
        : const [TrackSearchFilter.filename, TrackSearchFilter.title, TrackSearchFilter.artist, TrackSearchFilter.album],
    item: TrackSearchFilter.values.asCodec(),
  );
  late final trackSearchFilterPresets = _keyObject(
    'trackSearchFilterPresets',
    const TrackSearchFilterPresets.empty(),
    NamedPresetsCodec.trackSearchFilter.decode,
    NamedPresetsCodec.trackSearchFilter.encode,
  );
  late final trackSearchListensBoost = _key('trackSearchListensBoost', 2);

  /// the active preset's filters, or [trackSearchFilterDefault].
  RxBaseCore<List<TrackSearchFilter>> get trackSearchFilter => _activeTrackSearchFilter.filters;

  late final _activeTrackSearchFilter = _ActiveTrackSearchFilter(trackSearchFilterDefault, trackSearchFilterPresets);
  late final playlistSearchFilter = _keyEnumList('playlistSearchFilter_v2', PlaylistSearchFilter.values, PlaylistSearchFilter.values);
  late final directoriesToScan = _keyList<DirectoryIndex>('directoriesToScan', const [], item: const _DirectoryIndexCodec(), sync: false);
  late final directoriesToExclude = _keyList<DirectoryIndex>('directoriesToExclude', const [], item: const _DirectoryIndexCodec(), sync: false);
  late final preventDuplicatedTracks = _key('preventDuplicatedTracks', false, sync: false);
  late final preventPlaylistDuplicatesOnPathUpdate = _key('preventPlaylistDuplicatesOnPathUpdate', false);
  late final respectNoMedia = _key('respectNoMedia', false, sync: false);
  late final defaultBackupLocation = _key<String?>('defaultBackupLocation_v2', null, sync: false);
  late final autoBackupIntervalDays = _key('autoBackupIntervalDays', isKuru ? 1 : 2);
  late final defaultFolderStartupLocation = _key<String?>('defaultFolderStartupLocation', kStoragePaths.firstOrNull, sync: false);
  late final defaultFolderStartupLocationVideos = _key<String?>('defaultFolderStartupLocationVideos', kStoragePaths.firstOrNull, sync: false);
  late final enableFoldersHierarchy = _key('enableFoldersHierarchy', true);
  late final enableFoldersHierarchyTracks = _key('enableFoldersHierarchyTracks', true);
  late final enableFoldersHierarchyVideos = _key('enableFoldersHierarchyVideos', true);
  late final foldersSkipSingleSubfolder = _key('foldersSkipSingleSubfolder', true);
  late final displayArtistBeforeTitle = _key('displayArtistBeforeTitle', true);
  late final heatmapListensView = _key('heatmapListensView', false);
  late final reverseListensView = _key('reverseListensView', true);
  late final backupItemslist = _keyEnumList('backupItemslist_v2', AppPathsBackupEnumCategories.everything, AppPathsBackupEnum.values);
  late final enableVideoPlayback = _key('enableVideoPlayback', true);
  late final enableLyrics = _key('enableLyrics', false);
  late final enableSimpleLyricsLine = _key('enableSimpleLyricsLine', false);
  late final enableSubtitles = _key('enableSubtitles', false);
  late final subtitlesLanguages = _keyList<String>('subtitlesLanguages', const []);
  late final lyricsSource = _keyEnum('lyricsSource', LyricsSource.auto, LyricsSource.values);
  late final lyricsSaveLocation = _keyEnum('lyricsSaveLocation', LyricsSaveLocation.cache, LyricsSaveLocation.values, sync: false);
  late final lyricsFolders = _keyList<String>('lyricsFolders', const [], sync: false);
  late final lyricsDeleteWithTrackIn = _keySet<LyricsSaveLocation>('lyricsDeleteWithTrackIn', const {}, item: LyricsSaveLocation.values.asCodec(), sync: false);
  late final videoPlaybackSource = _keyEnum('videoPlaybackSource', VideoPlaybackSource.auto, VideoPlaybackSource.values);
  late final youtubeVideoQualities = _keyList<String>('youtubeVideoQualities', const ['480p', '360p', '240p', '144p']);
  late final animatingThumbnailScaleMultiplier = _key('animatingThumbnailScaleMultiplier', 1.0);
  late final animatingThumbnailIntensity = _key('animatingThumbnailIntensity', 25);
  late final animatingThumbnailIntensityLyrics = _key('animatingThumbnailIntensityLyrics', 10);
  late final animatingThumbnailIntensityMinimized = _key('animatingThumbnailIntensityMinimized', 10);
  late final animatingThumbnailInversed = _key('animatingThumbnailInversed', false);
  late final enablePartyModeInMiniplayer = _key('enablePartyModeInMiniplayer', false);
  late final enablePartyModeColorSwap = _key('enablePartyModeColorSwap', true);
  late final enableMiniplayerParticles = _key('enableMiniplayerParticles', true);
  late final miniplayerVisualizers = _keySet<MiniplayerVisualizer>(
    'miniplayerVisualizers',
    const {
      MiniplayerVisualizer.beatRings,
      MiniplayerVisualizer.reactiveParticles,
    },
    item: MiniplayerVisualizer.values.asCodec(),
  );
  late final visualizerArtworkColors = _key('visualizerArtworkColors', false);
  late final effectsBackground = _keyEnum('effectsBackground', EffectTheme.auto, EffectTheme.values, sync: false);
  late final effectsOverlay = _keyEnum('effectsOverlay', EffectTheme.none, EffectTheme.values, sync: false);
  late final playerBackground = _keyEnum('playerBackground', PlayerBackground.none, PlayerBackground.values, sync: false);
  late final playerBackgroundImage = _key<String?>('playerBackgroundImage', null, sync: false);
  late final playerBackgroundBlur = _key('playerBackgroundBlur_v2', 4, sync: false);
  late final playerBackgroundDim = _key('playerBackgroundDim_v2', 5, sync: false);
  late final playerBackgroundVignette = _key('playerBackgroundVignette', true, sync: false);
  late final playerBackgroundAnimated = _key('playerBackgroundAnimated', true, sync: false);
  late final playerColorWhenExpanded = _key('playerColorWhenExpanded', true, sync: false);
  late final lyricsBackground = _keyEnum('lyricsBackground', LyricsBackground.ambientLights, LyricsBackground.values, sync: false);
  late final lyricsBackgroundAlways = _key('lyricsBackgroundAlways', true, sync: false);
  late final lyricsVisualizer = _keyEnum('lyricsVisualizer', LyricsVisualizer.none, LyricsVisualizer.values, sync: false);
  late final appWallpaper = _key<String?>('appWallpaper', null, sync: false);
  late final appWallpaperBlur = _key('appWallpaperBlur_v2', 4, sync: false);
  late final appWallpaperDim = _key('appWallpaperDim_v2', 5, sync: false);
  late final enableMiniplayerParallaxEffect = _key('enableMiniplayerParallaxEffect', true, sync: false);
  late final forceMiniplayerTrackColor = _key('forceMiniplayerTrackColor', false);
  late final isTrackPlayedSecondsCount = _key('isTrackPlayedSecondsCount', isKuru ? 25 : 40);
  late final isTrackPlayedPercentageCount = _key('isTrackPlayedPercentageCount', isKuru ? 25 : 40);
  late final waveformTotalBars = _key('waveformTotalBars', isDesktop ? 100 : 80, sync: false);
  late final videosMaxCacheInMB = _key('videosMaxCacheInMB', isDesktop ? 24 * 1024 : (isKuru ? -1 : 8 * 1024), sync: false);
  late final audiosMaxCacheInMB = _key('audiosMaxCacheInMB', isDesktop ? 12 * 1024 : (isKuru ? -1 : 4 * 1024), sync: false);
  late final serversMaxCacheInMB = _key('serversMaxCacheInMB', isDesktop ? 12 * 1024 : (isKuru ? -1 : 4 * 1024), sync: false);
  late final imagesMaxCacheInMB = _key('imagesMaxCacheInMB', isDesktop || isKuru ? 2 * 1024 : 8 * 32, sync: false);
  late final hideStatusBarInExpandedMiniplayer = _key('hideStatusBarInExpandedMiniplayer', false);
  static const _kDefaultNotificationButtons = [NotificationButton.previous, NotificationButton.playPause, NotificationButton.next, NotificationButton.stop];
  late final notificationButtons = _keyList('notificationButtons', _kDefaultNotificationButtons, item: NotificationButton.values.asCodec(), isUnique: true, isNonEmpty: true);
  late final notificationButtonsPlaylist = _key<String?>('notificationButtonsPlaylist', null);
  late final notificationButtonsYTPlaylist = _key<String?>('notificationButtonsYTPlaylist', null);
  late final nowPlayingSeekBackward = _key('nowPlayingSeekBackward', false);
  late final nowPlayingSeekForward = _key('nowPlayingSeekForward', false);
  late final enableSearchCleanup = _key('enableSearchCleanup', true);
  late final enableBottomNavBar = _key('enableBottomNavBar', true);
  late final displayAudioInfoMiniplayer = _key('displayAudioInfoMiniplayer', false);
  late final showUnknownFieldsInTrackInfoDialog = _key('showUnknownFieldsInTrackInfoDialog_v2', false);
  late final extractFeatArtistFromTitle = _key('extractFeatArtistFromTitle', true);
  late final groupArtworksByAlbum = _key('groupArtworksByAlbum', false, sync: false);
  late final uniqueArtworkHash = _key('uniqueArtworkHash', false, sync: false);
  late final enableM3USync = _key('enableM3USync', false, sync: false);
  late final enableM3USyncStartup = _key('enableM3USyncStartup', true, sync: false);
  late final importServerPlaylists = _key('importServerPlaylists', true, sync: false);
  late final reportPlaybackToServers = _key('reportPlaybackToServers', true, sync: false);
  late final embeddedLyricsPriority = _keyEnum('embeddedLyricsPriority', EmbeddedLyricsPriority.onlyWhenSynced, EmbeddedLyricsPriority.values);
  late final romanizeLyrics = _key('romanizeLyrics', false);
  late final romanizeSorting = _key('romanizeSorting', false);
  late final romanizationDisabledScripts = _keyList('romanizationDisabledScripts', const <RomanizationScript>[], item: RomanizationScript.values.asCodec(), isUnique: true);
  late final swipeableDrawer = _key('swipeableDrawer', true);
  late final dismissibleMiniplayer = _key('dismissibleMiniplayer', true);
  late final enableClipboardMonitoring = _key('enableClipboardMonitoring', false, sync: false);
  late final artworkGestureDoubleTapLRC = _key('artworkGestureDoubleTapLRC', true);
  late final previousButtonReplays = _key('previousButtonReplays', false);
  late final skipButtonsJumpChapters = _key('skipButtonsJumpChapters', false);
  late final refreshOnStartup = _key('refreshOnStartup', false, sync: false);
  late final alwaysExpandedSearchbar = _key('alwaysExpandedSearchbar', isKuru ? true : false);
  late final mixedQueue = _key('mixedQueue', false);
  late final askBeforeReplacingQueue = _key('askBeforeReplacingQueue', false);
  late final askBeforeAddingQueueDuplicates = _key('askBeforeAddingQueueDuplicates', false);
  late final onExternalFileOpen = _keyEnum('onExternalFileOpen', OnExternalFileOpenAction.replaceQueue, OnExternalFileOpenAction.values);
  late final bypassRefreshPrompt = _key('bypassRefreshPrompt_v2', false);
  late final desktopTitlebar = _key('desktopTitlebar', true, sync: false);
  late final desktopTitlebarType = _keyEnum('desktopTitlebarType', DesktopTitlebarIconsType.auto, DesktopTitlebarIconsType.values, sync: false);
  late final tagFieldsToEdit = _keyEnumList(
    'tagFieldsToEdit',
    isKuru
        ? const [TagField.trackNumber, TagField.year, TagField.title, TagField.artist, TagField.album, TagField.genre, TagField.comment, TagField.description, TagField.lyrics]
        : const [
            TagField.trackNumber, TagField.year, TagField.title, TagField.artist, TagField.album, TagField.genre, //
            TagField.albumArtist, TagField.composer, TagField.comment, TagField.description, TagField.lyrics, //
          ],
    TagField.values,
  );

  late final customEQPackage = _key<String?>('customEQPackage', null, sync: false);
  late final stretchLyricsDuration = _key('stretchLyricsDuration', true);

  /// [AudioOutputDevice.key] -> delay, see [AudioOutputController.visualDelayMS].
  late final visualDelaysMS = _keyMap<String, int>('visualDelayMS_v2', const {}, sync: false);

  late final lyricsEditorLatencyMS = _key('lyricsEditorLatencyMS', 0, sync: false);
  late final lyricsEditorFontScale = _key('lyricsEditorFontScale', 1.0, sync: false);
  late final timeCapsuleYears = _key('timeCapsuleYears', 0);

  late final playlistAddTracksAtBeginning = _key('playlistAddTracksAtBeginning', false);
  late final playlistAddTracksAtBeginningYT = _key('playlistAddTracksAtBeginningYT', false);

  late final wakelockMode = _keyEnum('wakelockMode', WakelockMode.expandedAndVideo, WakelockMode.values);

  late final localVideoMatchingType = _keyEnum('localVideoMatchingType', LocalVideoMatchingType.auto, LocalVideoMatchingType.values);
  late final localVideoMatchingCheckSameDir = _key('localVideoMatchingCheckSameDir', false);

  late final trackPlayMode = _keyEnum('trackPlayMode', isKuru ? TrackPlayMode.selectedTrack : TrackPlayMode.searchResults, TrackPlayMode.values);

  late final shuffleExcludeCount = _key('shuffleExcludeCount', 0);
  late final shuffleExcludeSort = _keyEnum('shuffleExcludeSort', SortType.latestPlayed, SortType.values);
  late final shuffleExcludeSortReverse = _key('shuffleExcludeSortReverse', false);

  late final mostPlayedTimeRange = _keyEnum('mostPlayedTimeRange', MostPlayedTimeRange.allTime, MostPlayedTimeRange.values);
  late final mostPlayedCustomDateRange = _keyObject('mostPlayedCustomDateRange_v2', DateRange.dummy(), DateRange.fromJson, (v) => v.toJson());
  late final mostPlayedCustomisStartOfDay = _key('mostPlayedCustomisStartOfDay', true);
  late final didRepairHistoryDays = _key('didRepairHistoryDays', false, sync: false);

  late final ytMostPlayedTimeRange = _keyEnum('ytMostPlayedTimeRange', MostPlayedTimeRange.allTime, MostPlayedTimeRange.values);
  late final ytMostPlayedCustomDateRange = _keyObject('ytMostPlayedCustomDateRange_v2', DateRange.dummy(), DateRange.fromJson, (v) => v.toJson());
  late final ytMostPlayedCustomisStartOfDay = _key('ytMostPlayedCustomisStartOfDay', true);
  late final ytDidRepairHistoryDays = _key('ytDidRepairHistoryDays', false, sync: false);

  late final onTrackSwipeLeft = _keyEnum('onTrackSwipeLeft', TrackExecuteActions.playafter, TrackExecuteActions.values);
  late final onTrackSwipeRight = _keyEnum('onTrackSwipeRight', TrackExecuteActions.openinfo, TrackExecuteActions.values);
  late final artworkTapAction = _keyEnum('artworkTapAction', TrackExecuteActions.none, TrackExecuteActions.values);
  late final artworkLongPressAction = _keyEnum('artworkLongPressAction', TrackExecuteActions.none, TrackExecuteActions.values);
  late final thumbnailTapAction = _keyEnum('thumbnailTapAction', TrackExecuteActions.none, TrackExecuteActions.values);
  late final thumbnailLongPressAction = _keyEnum('thumbnailLongPressAction', TrackExecuteActions.none, TrackExecuteActions.values);

  /// Track Items
  late final displayThirdRow = _key('displayThirdRow', true);
  late final displayThirdItemInEachRow = _key('displayThirdItemInEachRow', false);
  late final trackTileSeparator = _key('trackTileSeparator', '•');
  late final trackArtistsDisplaySeparator = _key('trackArtistsDisplaySeparator', '');
  late final displayFavouriteIconInListTile = _key('displayFavouriteIconInListTile', true);
  late final gradientTiles = _key('gradientTiles', true);
  late final preferredSearchType = _keyEnum('preferredSearchType', SearchType.auto, SearchType.values);
  late final resumeUIEnabled = _key('resumeUIEnabled', true);
  late final historyListensGrouping = _keyEnum('historyListensGrouping', HistoryItemsGrouping.none, HistoryItemsGrouping.values);
  late final ytStyleButtonSwitcher = _key('ytStyleButtonSwitcher', false);
  late final keepVideoFrameOnSwitch = _key('keepVideoFrameOnSwitch', false, sync: false);
  late final scrollbarThumbLabel = _key('scrollbarThumbLabel', false, sync: false);
  late final scrollbarTrackMode = _keyEnum('scrollbarTrackMode', ScrollbarTrackMode.dragAnywhere, ScrollbarTrackMode.values, sync: false);
  late final instantThumbGrab = _key('instantThumbGrab', false, sync: false);
  late final smoothScrolling = _key('smoothScrolling', true, sync: false);
  late final mediaWaveHaptic = _key('mediaWaveHaptic', false, sync: false);
  late final backgroundImages = _key('backgroundImages', false, sync: false);

  late final editTagsKeepFileDates = _key('editTagsKeepFileDates', true);
  late final downloadFilesWriteUploadDate = _key('downloadFilesWriteUploadDate', false);
  late final downloadFilesKeepCachedVersions = _key('downloadFilesKeepCachedVersions', isKuru ? false : true);
  late final downloadAddAudioToLocalLibrary = _key('downloadAddAudioToLocalLibrary', true);
  late final downloadAddToLocalPlaylist = _key('downloadAddToLocalPlaylist', false);
  late final downloadAudioOnly = _key('downloadAudioOnly', isKuru ? true : false);
  late final downloadOverrideOldFiles = _key('downloadOverrideOldFiles', false);
  late final pipContents = _keySet<PipContent>('pipContents', const {PipContent.video}, item: PipContent.values.asCodec(), sync: false);
  late final pickColorsFromDeviceWallpaper = _key('pickColorsFromDeviceWallpaper', false, sync: false);
  late final onNotificationTapAction = _keyEnum('onNotificationTapAction', NotificationTapAction.openApp, NotificationTapAction.values);
  late final performanceMode = _keyEnum('performanceMode', isDesktop ? PerformanceMode.goodLooking : PerformanceMode.balanced, PerformanceMode.values, sync: false);
  late final floatingActionButton = _keyEnum('floatingActionButton', FABType.search, FABType.values);
  late final vibrationType = _keyEnum('vibrationType', VibrationType.vibration, VibrationType.values);

  late final trackItem = _keyMap<TrackTilePosition, TrackTileItem>(
    'trackItem',
    const {
      TrackTilePosition.row1Item1: TrackTileItem.title,
      TrackTilePosition.row1Item2: TrackTileItem.none,
      TrackTilePosition.row1Item3: TrackTileItem.none,
      TrackTilePosition.row2Item1: TrackTileItem.artists,
      TrackTilePosition.row2Item2: TrackTileItem.none,
      TrackTilePosition.row2Item3: TrackTileItem.none,
      TrackTilePosition.row3Item1: TrackTileItem.album,
      TrackTilePosition.row3Item2: isKuru ? TrackTileItem.firstListenDate : TrackTileItem.year,
      TrackTilePosition.row3Item3: TrackTileItem.none,
      TrackTilePosition.rightItem1: TrackTileItem.duration,
      TrackTilePosition.rightItem2: TrackTileItem.none,
    },
    key: TrackTilePosition.values.asCodec(),
    value: TrackTileItem.values.asCodec(),
  );

  late final queueInsertion = _keyMap<QueueInsertionType, QueueInsertion>(
    'queueInsertion',
    const {
      QueueInsertionType.moreAlbum: QueueInsertion(numberOfTracks: 10, insertNext: false, shuffle: true),
      QueueInsertionType.moreArtist: QueueInsertion(numberOfTracks: 10, insertNext: false, shuffle: true),
      QueueInsertionType.moreFolder: QueueInsertion(numberOfTracks: 10, insertNext: false, shuffle: true),
      QueueInsertionType.random: QueueInsertion(numberOfTracks: 10, insertNext: false),
      QueueInsertionType.listenTimeRange: QueueInsertion(numberOfTracks: 0, insertNext: true),
      QueueInsertionType.mood: QueueInsertion(numberOfTracks: 20, insertNext: true, sorting: SortChain([SortEntry(SortType.mostPlayed)])),
      QueueInsertionType.rating: QueueInsertion(numberOfTracks: 20, insertNext: false, sorting: SortChain([SortEntry(SortType.rating)], reverse: true)),
      QueueInsertionType.sameReleaseDate: QueueInsertion(numberOfTracks: 30, insertNext: true, sorting: SortChain([SortEntry(SortType.mostPlayed)])),
      QueueInsertionType.algorithm: QueueInsertion(numberOfTracks: 20, insertNext: true),
      QueueInsertionType.algorithmDiscoverDate: QueueInsertion(numberOfTracks: 20, insertNext: true),
      QueueInsertionType.algorithmTimeRange: QueueInsertion(numberOfTracks: 20, insertNext: true),
      QueueInsertionType.similar: QueueInsertion(numberOfTracks: 20, insertNext: true, similarSources: SimilarTracksSource.values),
      QueueInsertionType.mix: QueueInsertion(numberOfTracks: 0, insertNext: true),
      QueueInsertionType.advancedPlay: QueueInsertion(numberOfTracks: 0, insertNext: false),
      QueueInsertionType.advancedShuffle: QueueInsertion(numberOfTracks: 0, insertNext: false, shuffle: true),
    },
    key: QueueInsertionType.values.asCodec(),
    value: _ObjectCodec(QueueInsertion.fromJson, (v) => v.toJson()),
  );

  late final homePageItems = _keyEnumList(
    'homePageItems',
    const [
      HomePageItems.mixes, HomePageItems.recentListens, HomePageItems.topRecentListens, HomePageItems.lostMemories, //
      HomePageItems.recentQueues, HomePageItems.recentlyAdded, HomePageItems.recentlyAddedAlbums, HomePageItems.recentAlbums, HomePageItems.recentArtists,
      HomePageItems.pinned,
    ],
    HomePageItems.values,
    item: const _EnumCodec(HomePageItems.values, fromName: HomePageItems.fromName),
  );

  late final activeArtistType = _keyEnum('activeArtistType', MediaType.artist, MediaType.values);

  late final activeGenreType = _keyEnum('activeGenreType', MediaType.genre, MediaType.values);

  late final activeSearchMediaTypes = _keyList(
    'activeSearchMediaTypes',
    isKuru ? const [MediaType.track, MediaType.album, MediaType.artist, MediaType.folderMusic, MediaType.folderVideo] : const [MediaType.track, MediaType.album, MediaType.artist],
    item: MediaType.values.asCodec(),
  );

  late final albumIdentifiers = _keyList(
    'albumIdentifiers',
    const [AlbumIdentifier.albumName, AlbumIdentifier.albumArtist],
    item: AlbumIdentifier.values.asCodec(),
  );

  static const _kDefaultTracksSorting = isKuru ? [SortType.firstListen, SortType.title] : [SortType.title, SortType.year, SortType.album];

  static final _kDefaultTrackSorting = <MediaType, SortChain<SortType>>{
    MediaType.track: SortChain.of(_kDefaultTracksSorting),
    MediaType.album: SortChain.of(const [SortType.discNo, SortType.trackNo, SortType.year, SortType.title]),
    MediaType.artist: SortChain.of(const [SortType.year, SortType.title]),
    MediaType.albumArtist: SortChain.of(const [SortType.year, SortType.title]),
    MediaType.composer: SortChain.of(const [SortType.year, SortType.title]),
    MediaType.genre: SortChain.of(const [SortType.year, SortType.title]),
    MediaType.style: SortChain.of(const [SortType.year, SortType.title]),
    MediaType.language: SortChain.of(const [SortType.year, SortType.title]),
    MediaType.mood: SortChain.of(const [SortType.title]),
    MediaType.tag: SortChain.of(const [SortType.title]),
    MediaType.rating: SortChain.of(const [SortType.title]),
    MediaType.folder: SortChain.of(const [SortType.filename]),
    MediaType.folderMusic: SortChain.of(const [SortType.filename]),
    MediaType.folderVideo: SortChain.of(const [SortType.filename]),
  };

  /// used while no preset is active, sorting reads [mediaItemsTrackSorting].
  late final mediaItemsTrackSortingDefault = _keyMap<MediaType, SortChain<SortType>>(
    'mediaItemsTrackSorting_v2',
    _kDefaultTrackSorting,
    key: MediaType.values.asCodec(),
    value: const _ObjectCodec(_trackSortingFromJson, _sortingToJson),
  );

  late final mediaItemsTrackSortingPresets = _keyMap<MediaType, TrackSortPresets>(
    'mediaItemsTrackSortingPresets_v2',
    const {},
    key: MediaType.values.asCodec(),
    value: _ObjectCodec(NamedPresetsCodec.trackSorting.decode, NamedPresetsCodec.trackSorting.encode),
  );

  /// [mediaItemsTrackSortingDefault] with each type's active preset applied.
  RxBaseCore<Map<MediaType, SortChain<SortType>>> get mediaItemsTrackSorting => _activeTrackSorting.sorting;

  late final _activeTrackSorting = _ActiveTrackSorting(mediaItemsTrackSortingDefault, mediaItemsTrackSortingPresets);

  static SortChain<SortType> _trackSortingFromJson(Map<String, dynamic> json) => SortChain.fromMap(json, SortType.values);

  /// groups always sort by something, an empty chain falls back to the default.
  static SortChain<GroupSortType>? _groupSortingFromJson(Map<String, dynamic> json) {
    final sorting = SortChain.fromMap(json, GroupSortType.values);
    return sorting.isEmpty ? null : sorting;
  }

  static Object? _sortingToJson(SortChain sorting) => sorting.toJson();

  late final imageSourceAlbum = _keyList('imageSourceAlbum', const [LibraryImageSource.lastfm, LibraryImageSource.local], item: LibraryImageSource.values.asCodec());
  late final imageSourceArtist = _keyList('imageSourceArtist', const [LibraryImageSource.lastfm, LibraryImageSource.local], item: LibraryImageSource.values.asCodec());

  late final ignoreCommonPrefixForTypes = _keyList('ignoreCommonPrefixForTypes', const <TrackSearchFilter>[], item: TrackSearchFilter.values.asCodec());
  late final commonPrefixes = _keyList<String>('commonPrefixes', const ['the ', 'a ', 'an ']);
  late final ignoreLeadingSymbols = _key('ignoreLeadingSymbols', true);

  late final miniLyrics = _keyObject('miniLyrics', MiniLyricsSettings.defaults, MiniLyricsSettings.fromJson, (v) => v.toJson(), sync: false);
  late final lyricsStyles = _keyMap<LyricsView, LyricsStyle>(
    'lyricsStyles',
    const {},
    key: LyricsView.values.asCodec(),
    value: _ObjectCodec(LyricsStyle.fromJson, (v) => v.toJson()),
  );

  LyricsStyle lyricsStyleR(LyricsView view) => view == LyricsView.mini ? miniLyrics.valueR.style : lyricsStyles.valueR[view] ?? const LyricsStyle();

  void saveLyricsStyle(LyricsView view, LyricsStyle style) {
    if (view == LyricsView.mini) {
      miniLyrics.save(miniLyrics.value.copyWith(style: style));
      return;
    }
    lyricsStyles.update((styles) {
      if (style.hasText || style.hasColors) {
        styles[view] = style;
      } else {
        styles.remove(view);
      }
    });
  }

  late final fontScaleLRC = _key('fontScaleLRC', 1.0);
  late final fontScaleLRCFull = _key<double?>('fontScaleLRCFull', null);
  late final fontScaleLRCWidescreen = _key('fontScaleLRCWidescreen', 1.6);

  static const _kDefaultLyricsEffects = [
    LyricsEffect.focalScale, LyricsEffect.depthBlur, LyricsEffect.springPop, LyricsEffect.interludeDots, LyricsEffect.seekGlide, //
    LyricsEffect.accentTint, LyricsEffect.glow, LyricsEffect.wordBump, LyricsEffect.shimmer, LyricsEffect.feather, //
  ];
  static const _kDefaultLyricsEffectsLine = [LyricsEffect.accentTint, LyricsEffect.glow, LyricsEffect.shimmer, LyricsEffect.feather];
  late final lyricsEffectsLine = _keyEnumList('lyricsEffectsLine', _kDefaultLyricsEffectsLine, LyricsEffect.karaokeEffects);
  late final lyricsEffectsNormal = _keyEnumList('lyricsEffectsNormal', _kDefaultLyricsEffects, LyricsEffect.values);
  late final lyricsEffectsExpanded = _keyEnumList('lyricsEffectsExpanded', _kDefaultLyricsEffects, LyricsEffect.values);

  late final canAskForBatteryOptimizations = _key('canAskForBatteryOptimizations', true, sync: false);

  /// queue & library published to media browser clients (android auto, wear).
  late final mediaBrowserQueue = _key('mediaBrowserQueue', true, sync: false);
  late final nowPlayingBroadcast = _key('nowPlayingBroadcast', false, sync: false);
  late final discordPresence = _key('discordPresence', false, sync: false);
  late final webhookUrl = _key('webhookUrl', '', sync: false);
  late final webhookEvents = _keySet<WebhookEvent>('webhookEvents', _kDefaultWebhookEvents, item: WebhookEvent.values.asCodec(), sync: false);
  late final lyricsIntegrations = _keySet<LyricsIntegration>('lyricsIntegrations', const {}, item: LyricsIntegration.values.asCodec(), sync: false);
  late final proxyUrl = _key('proxyUrl', '', sync: false);

  static const _kDefaultWebhookEvents = {WebhookEvent.trackChanged, WebhookEvent.play, WebhookEvent.pause, WebhookEvent.favouriteChanged};

  bool didSupportNamida = false;
  late final eggs = _keyObject<EggsData>('eggs', const EggsData(), EggsData.fromJson, (v) => v.toJson());

  @override
  void _migrateLegacy() {
    _migrateKey('selectedLanguage', 'language', (json) {
      if (_raw['language'] != null || json is! Map<String, dynamic>) return null;
      // -- apply previous language only if it wasn't english, since this was the default
      // -- cuz null just falls back to device language or english now
      try {
        return NamidaLanguage.fromJson(json).codeOnly == 'en' ? null : json;
      } catch (_) {
        return null;
      }
    });
    _migrateKey('staticColor', 'staticColor_v2', (json) => _raw['staticColor_v2'] == null && json != kMainColorLightOldValue ? json : null);
    _migrateKey('staticColorDark', 'staticColorDark_v2', (json) => _raw['staticColorDark_v2'] == null && json != kMainColorDarkOldValue ? json : null);
    // -- keys the old loader had already reset by only reading their `_v2` twin
    _dropKey('useMediaStore');
    _dropKey('tracksSortSearchIsAuto');
    _dropKey('showUnknownFieldsInTrackInfoDialog');
    _dropKey('defaultBackupLocation');
    _dropKey('backupItemslist');
    _legacyWindowBounds = const _RectCodec().decode(_dropKey('windowBounds'));
    _dropKey('advancedPlaySorts');
    _dropKey('advancedPlaySortReverse');
    _dropKey('advancedPlayMinimums');

    final tracksSort = _dropKey('tracksSort');
    if (tracksSort is String) {
      final Map sorting = _raw['mediaItemsTrackSorting'] ??= <String, dynamic>{
        MediaType.track.name: <dynamic>[for (final sort in _kDefaultTracksSorting) sort.name],
      };
      final List trackSorts = sorting[MediaType.track.name] ??= <dynamic>[];
      trackSorts.remove(tracksSort);
      trackSorts.insert(0, tracksSort);
    }
    final tracksSortReversed = _dropKey('tracksSortReversed');
    if (tracksSortReversed is bool) {
      final Map reverse = _raw['mediaItemsTrackSortingReverse'] ??= <String, dynamic>{};
      reverse[MediaType.track.name] = tracksSortReversed;
    }
  }

  @override
  void _migrateKeys() {
    _dropKey('visualDelayMS');
    _migrateKey('enablePip', 'pipContents', (json) => json == false ? const <String>[] : null);
    for (final name in const ['albumSort', 'artistSort', 'genreSort', 'playlistSort']) {
      final listName = '${name}s';
      _migrateKey(name, listName, (json) => json is String && _raw[listName] == null ? [json] : null);
    }

    // -- sorts and their reverse merged into one chain per media
    final legacyTrackSorts = _dropKey('mediaItemsTrackSorting');
    final legacyTrackSortsReverse = _dropKey('mediaItemsTrackSortingReverse');
    if (_raw['mediaItemsTrackSorting_v2'] == null) {
      final sortsMap = legacyTrackSorts is Map ? legacyTrackSorts : const {};
      final reverseMap = legacyTrackSortsReverse is Map ? legacyTrackSortsReverse : const {};
      final trackSorting = <String, dynamic>{};
      for (final mediaName in {...sortsMap.keys, ...reverseMap.keys}) {
        final media = MediaType.values.getEnum(mediaName);
        final sortingJson = _legacySortingJson(sortsMap[mediaName], reverseMap[mediaName], _kDefaultTrackSorting[media]);
        if (sortingJson != null) trackSorting[mediaName] = sortingJson;
      }
      if (trackSorting.isNotEmpty) _raw['mediaItemsTrackSorting_v2'] = trackSorting;
    }
    // -- same shape, old sort names load as non-reversed entries
    _migrateKey('mediaItemsTrackSortingPresets', 'mediaItemsTrackSortingPresets_v2', (json) => _raw['mediaItemsTrackSortingPresets_v2'] == null ? json : null);
    final groupSorting = <String, dynamic>{};
    for (final e in _kDefaultGroupSorting.entries) {
      final mediaName = e.key.name;
      final legacySorts = _dropKey('${mediaName}Sorts');
      final legacyReverse = _dropKey('${mediaName}SortReversed');
      if (legacySorts == null && legacyReverse == null) continue;
      final sortingJson = _legacySortingJson(legacySorts, legacyReverse, e.value);
      if (sortingJson != null) groupSorting[mediaName] = sortingJson;
    }
    if (groupSorting.isNotEmpty && _raw['mediaGroupSorting'] == null) _raw['mediaGroupSorting'] = groupSorting;

    _migratePlaylistModifiedDate(_raw['mediaGroupSorting']);
    if (_raw['ytPlaylistSort'] == GroupSortType.dateModified.name) _raw['ytPlaylistSort'] = GroupSortType.modifiedDate.name;

    final isFavouriteInNotification = _dropKey('displayFavouriteButtonInNotification') == true;
    final isStopInNotification = _dropKey('displayStopButtonInNotification') != false;
    final didCustomizeNotification = isFavouriteInNotification || !isStopInNotification;
    if (didCustomizeNotification && _raw['notificationButtons'] == null) {
      _raw['notificationButtons'] = <String>[
        if (isFavouriteInNotification) NotificationButton.favourite.name,
        ..._kDefaultNotificationButtons.where((button) => button != NotificationButton.stop || isStopInNotification).map((button) => button.name),
      ];
    }

    _migrateLegacyFolderSearch(_raw['activeSearchMediaTypes']);

    // -- scrollbar track toggles merged into one mode
    final legacyTapToScroll = _dropKey('tapToScroll');
    final legacyEnhancedDragToScroll = _dropKey('enhancedDragToScroll');
    if (_raw['scrollbarTrackMode'] == null) {
      final ScrollbarTrackMode? trackMode = legacyTapToScroll == true
          ? ScrollbarTrackMode.jumpToTouch
          : legacyEnhancedDragToScroll == false
          ? ScrollbarTrackMode.thumbOnly
          : null;
      if (trackMode != null) _raw['scrollbarTrackMode'] = trackMode.name;
    }
    _migrateKey('easyScrollbarGrab', 'instantThumbGrab', (json) => _raw['instantThumbGrab'] == null ? json : null);

    // -- `true` was the old default, only an explicit `false` is kept
    _migrateKey('prioritizeEmbeddedLyrics', 'embeddedLyricsPriority', (json) => json == false && _raw['embeddedLyricsPriority'] == null ? EmbeddedLyricsPriority.off.name : null);

    // -- custom ranges used to cover their first and last days whole
    final dateRangeCodec = _ObjectCodec<DateRange>(DateRange.fromJson, (v) => v.toJson());
    for (final name in const ['mostPlayedCustomDateRange', 'ytMostPlayedCustomDateRange']) {
      _migrateKey(name, '${name}_v2', (json) {
        final range = dateRangeCodec.decode(json);
        if (range == null || range == DateRange.dummy()) return null;
        final wholeDaysRange = DateRange.wholeDays(oldest: range.oldest, newest: range.newest);
        return wholeDaysRange.toJson();
      });
    }
  }

  /// [sorts] and [reverse] as their old separate keys stored them, a missing one is taken from [defaultSorting].
  static Map<String, dynamic>? _legacySortingJson(dynamic sorts, dynamic reverse, SortChain? defaultSorting) {
    List? sortsJson = sorts is List ? sorts : null;
    if (sortsJson == null && defaultSorting != null) sortsJson = SortEntry.listToJson(defaultSorting.entries);
    if (sortsJson == null) return null;
    final isReversed = reverse is bool ? reverse : defaultSorting?.reverse == true;
    return {
      'sorts': sortsJson,
      if (isReversed) 'reverse': isReversed,
    };
  }

  /// [MediaType.folder] used to search both music and video folders.
  static void _migrateLegacyFolderSearch(dynamic activeSearchMediaTypesJson) {
    if (activeSearchMediaTypesJson is! List) return;
    final folderIndex = activeSearchMediaTypesJson.indexOf(MediaType.folder.name);
    if (folderIndex == -1) return;
    activeSearchMediaTypesJson.removeAt(folderIndex);
    final splitFolderTypes = [MediaType.folderMusic.name, MediaType.folderVideo.name].where((name) => !activeSearchMediaTypesJson.contains(name)).toFixedList();
    activeSearchMediaTypesJson.insertAll(folderIndex, splitFolderTypes);
  }

  /// playlists defaulted to [GroupSortType.dateModified], which only albums and artists sort by.
  static void _migratePlaylistModifiedDate(dynamic groupSortingJson) {
    if (groupSortingJson is! Map) return;
    final playlistSortingJson = groupSortingJson[MediaType.playlist.name];
    if (playlistSortingJson is! Map) return;
    final sorts = playlistSortingJson['sorts'];
    if (sorts is! List) return;
    for (int i = 0; i < sorts.length; i++) {
      final entry = SortEntry.fromJson(sorts[i], GroupSortType.values);
      if (entry == null || entry.type != GroupSortType.dateModified) continue;
      final fixedEntry = SortEntry(GroupSortType.modifiedDate, reverse: entry.reverse);
      sorts[i] = fixedEntry.toJson();
    }
  }

  /// writes to the active preset, [toDefault] writes to the default chain and deselects the preset.
  void updateMediaItemsTrackSorting(MediaType media, SortChain<SortType> sorting, {bool toDefault = false}) {
    final presets = mediaItemsTrackSortingPresets.value[media];
    final hasActivePreset = presets?.activeIndex != null;
    if (presets != null && hasActivePreset && !toDefault) {
      if (presets.activePreset?.value == sorting) return;
      final newPresets = presets.withActiveValue(sorting);
      mediaItemsTrackSortingPresets.update((map) => map[media] = newPresets);
      return;
    }

    final didChange = sorting != mediaItemsTrackSortingDefault.value[media];
    final deselectedPresets = hasActivePreset ? presets?.withActive(null) : null;
    if (!didChange && deselectedPresets == null) return;

    // -- default first, it doesn't change the active sorting while a preset is still selected
    transaction(() {
      if (didChange) mediaItemsTrackSortingDefault.update((map) => map[media] = sorting);
      if (deselectedPresets != null) mediaItemsTrackSortingPresets.update((map) => map[media] = deselectedPresets);
    });
  }

  void selectTrackSortPreset(MediaType media, int? index) {
    final presets = mediaItemsTrackSortingPresets.value[media];
    if (presets == null || presets.activeIndex == index) return;
    final newPresets = presets.withActive(index);
    mediaItemsTrackSortingPresets.update((map) => map[media] = newPresets);
  }

  /// saves the active sorting of [media] as a new preset and selects it.
  void addTrackSortPreset(MediaType media, String name) {
    final sorting = mediaItemsTrackSorting.value[media] ?? const SortChain<SortType>([]);
    final preset = TrackSortPreset(name: name, value: sorting);
    importTrackSortPreset(media, preset);
  }

  /// adds [preset] to the presets of [media] and selects it.
  void importTrackSortPreset(MediaType media, TrackSortPreset preset) {
    final presets = mediaItemsTrackSortingPresets.value[media] ?? const TrackSortPresets.empty();
    if (!presets.canAdd) return;
    final newPresets = presets.withAdded(preset);
    mediaItemsTrackSortingPresets.update((map) => map[media] = newPresets);
  }

  /// presets of the other media types with a chain [media] doesn't have yet, each chain once. a null [media] gives the presets of every type.
  List<MapEntry<MediaType, TrackSortPreset>> importableTrackSortPresets(MediaType? media, {List<SortType>? allowedSorts}) {
    final presetsMap = mediaItemsTrackSortingPresets.value;
    final ownPresets = presetsMap[media]?.presets ?? const <TrackSortPreset>[];
    final seenChains = {for (final preset in ownPresets) preset.value};
    final importable = <MapEntry<MediaType, TrackSortPreset>>[];
    for (final e in presetsMap.entries) {
      final presetsMedia = e.key;
      if (presetsMedia == media) continue;
      for (final preset in e.value.presets) {
        final sorting = preset.value;
        if (allowedSorts != null && !sorting.types().every(allowedSorts.contains)) continue;
        if (seenChains.add(sorting)) importable.add(MapEntry(presetsMedia, preset));
      }
    }
    return importable;
  }

  void renameTrackSortPreset(MediaType media, int index, String name) {
    final presets = mediaItemsTrackSortingPresets.value[media];
    if (presets == null) return;
    final newPreset = presets.presets[index].copyWith(name: name);
    final newPresets = presets.withReplaced(index, newPreset);
    mediaItemsTrackSortingPresets.update((map) => map[media] = newPresets);
  }

  void removeTrackSortPreset(MediaType media, int index) {
    final presets = mediaItemsTrackSortingPresets.value[media];
    if (presets == null) return;
    final newPresets = presets.withRemoved(index);
    mediaItemsTrackSortingPresets.update((map) {
      if (newPresets.presets.isEmpty) {
        map.remove(media);
      } else {
        map[media] = newPresets;
      }
    });
  }

  /// writes to the active preset, or to [trackSearchFilterDefault] while none is active.
  void updateTrackSearchFilter(List<TrackSearchFilter> filters) {
    final presets = trackSearchFilterPresets.value;
    if (presets.activeIndex == null) {
      trackSearchFilterDefault.replace(filters);
      return;
    }
    final newPresets = presets.withActiveValue(filters);
    trackSearchFilterPresets.save(newPresets);
  }

  void selectTrackSearchFilterPreset(int? index) {
    final presets = trackSearchFilterPresets.value;
    if (presets.activeIndex == index) return;
    final newPresets = presets.withActive(index);
    trackSearchFilterPresets.save(newPresets);
  }

  /// saves the active filters as a new preset and selects it.
  void addTrackSearchFilterPreset(String name) {
    final presets = trackSearchFilterPresets.value;
    if (!presets.canAdd) return;
    final preset = TrackSearchFilterPreset(name: name, value: trackSearchFilter.value);
    final newPresets = presets.withAdded(preset);
    trackSearchFilterPresets.save(newPresets);
  }

  void renameTrackSearchFilterPreset(int index, String name) {
    final presets = trackSearchFilterPresets.value;
    final newPreset = presets.presets[index].copyWith(name: name);
    final newPresets = presets.withReplaced(index, newPreset);
    trackSearchFilterPresets.save(newPresets);
  }

  void removeTrackSearchFilterPreset(int index) {
    final presets = trackSearchFilterPresets.value;
    final newPresets = presets.withRemoved(index);
    trackSearchFilterPresets.save(newPresets);
  }

  void updateGroupSorting(MediaType media, SortChain<GroupSortType> sorting) {
    final sortingMedia = _groupSortingMediaOf(media);
    if (sortingMedia == null) return;
    if (sorting == mediaGroupSorting.value[sortingMedia]) return;
    mediaGroupSorting.update((map) => map[sortingMedia] = sorting);
  }

  bool hasGroupSorting(MediaType media) => _groupSortingMediaOf(media) != null;

  /// a media not sorted as a group gets [_kFallbackGroupSorting].
  SortChain<GroupSortType> groupSortingOf(MediaType media) => _groupSortingIn(mediaGroupSorting.value, media);

  SortChain<GroupSortType> groupSortingOfR(MediaType media) => _groupSortingIn(mediaGroupSorting.valueR, media);

  static final _kFallbackGroupSorting = SortChain.of(const [GroupSortType.title]);

  static SortChain<GroupSortType> _groupSortingIn(Map<MediaType, SortChain<GroupSortType>> map, MediaType media) {
    final sortingMedia = _groupSortingMediaOf(media);
    return map[sortingMedia] ?? _kFallbackGroupSorting;
  }

  static MediaType? _groupSortingMediaOf(MediaType media) => switch (media) {
    MediaType.album || MediaType.language || MediaType.playlist || MediaType.mood || MediaType.tag => media,
    MediaType.artist || MediaType.albumArtist || MediaType.composer => MediaType.artist,
    MediaType.genre || MediaType.style => MediaType.genre,
    MediaType.track || MediaType.folder || MediaType.folderMusic || MediaType.folderVideo || MediaType.rating => null,
  };

  void updateActiveTrSearch({required bool tracks, required bool videos}) {
    activeTrSearch.update(
      (map) {
        map[TrackTypeSearch.tr] = tracks;
        map[TrackTypeSearch.v] = videos;
      },
    );
  }

  @override
  Set<String> get sensitiveKeys => const {'webhookUrl'};

  @override
  String get filePath => AppPaths.SETTINGS;
}

/// stored tabs are collapsed to their group, so variants never produce duplicate tabs.
class _LibraryTabGroupCodec extends _SettingsCodec<LibraryTab> {
  const _LibraryTabGroupCodec();

  @override
  LibraryTab? decode(dynamic json) {
    final tab = json is String ? LibraryTab.values.getEnum(json) : null;
    return tab?.group;
  }

  @override
  Object? encode(LibraryTab value) => value.name;
}

class _CountPerRowCodec extends _SettingsCodec<CountPerRow?> {
  const _CountPerRowCodec();

  @override
  CountPerRow? decode(dynamic json) => CountPerRow.fromJsonValue(json);

  @override
  Object? encode(CountPerRow? value) => value?.rawValue;
}

class _DirectoryIndexCodec extends _SettingsCodec<DirectoryIndex> {
  const _DirectoryIndexCodec();

  @override
  DirectoryIndex? decode(dynamic json) {
    try {
      return DirectoryIndex.fromMap(json);
    } catch (_) {
      return null;
    }
  }

  @override
  Object? encode(DirectoryIndex value) => value.toMap();
}

// by claude
class _ActiveTrackSorting {
  final _SettingsMapKey<MediaType, SortChain<SortType>> _defaultSorting;
  final _SettingsMapKey<MediaType, TrackSortPresets> _presets;

  final sorting = Rx<Map<MediaType, SortChain<SortType>>>(const {});

  _ActiveTrackSorting(this._defaultSorting, this._presets) {
    _rebuild();
    _defaultSorting.addListener(_rebuild);
    _presets.addListener(_rebuild);
  }

  void _rebuild() {
    final newSorting = <MediaType, SortChain<SortType>>{..._defaultSorting.value};
    for (final e in _presets.value.entries) {
      final preset = e.value.activePreset;
      if (preset == null) continue;
      newSorting[e.key] = preset.value;
    }
    if (mapEquals(newSorting, sorting.value)) return;
    sorting.value = _ProtectedMap(newSorting);
  }
}

class _ActiveTrackSearchFilter {
  final _SettingsListKey<TrackSearchFilter> _defaultFilters;
  final SettingsKey<TrackSearchFilterPresets> _presets;

  final filters = Rx<List<TrackSearchFilter>>(const []);

  _ActiveTrackSearchFilter(this._defaultFilters, this._presets) {
    _rebuild();
    _defaultFilters.addListener(_rebuild);
    _presets.addListener(_rebuild);
  }

  void _rebuild() {
    final presetFilters = _presets.value.activePreset?.value;
    final newFilters = presetFilters ?? _defaultFilters.value;
    if (listEquals(newFilters, filters.value)) return;
    final protectedFilters = presetFilters == null ? newFilters : _ProtectedList(presetFilters);
    filters.value = protectedFilters;
  }
}

extension CountPerRowMapUtils on Map<LibraryTab, CountPerRow?> {
  CountPerRow get(LibraryTab tab) {
    final val = this[tab];
    if (val == null || val.rawValue < 1) return CountPerRow.autoForTab(tab);
    return val;
  }
}
