import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:history_manager/history_manager.dart';
import 'package:intl/intl.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:playlist_manager/playlist_manager.dart';

import 'package:namida/base/tracks_search_wrapper.dart';
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/folder.dart';
import 'package:namida/class/library_group.dart';
import 'package:namida/class/library_item_map.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/romanizer/romanizer.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_ports_provider.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/sort_key.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';

class SearchSortController extends SearchPortsProvider {
  static SearchSortController get inst => _instance;
  static final SearchSortController _instance = SearchSortController._internal();
  SearchSortController._internal();

  final _lastSearchText = ''.obs;
  RxBaseCore<String> get lastSearchTextRx => _lastSearchText;
  String get lastSearchText => _lastSearchText.value;
  set lastSearchText(String text) => _lastSearchText.value = text;

  bool get isSearching =>
      trackSearchTemp.isNotEmpty ||
      albumSearchTemp.isNotEmpty ||
      artistSearchTemp.isNotEmpty ||
      albumArtistSearchTemp.isNotEmpty ||
      composerSearchTemp.isNotEmpty ||
      genreSearchTemp.isNotEmpty ||
      styleSearchTemp.isNotEmpty ||
      languageSearchTemp.isNotEmpty ||
      playlistSearchTemp.isNotEmpty ||
      folderTracksSearchTemp.isNotEmpty ||
      folderVideosSearchTemp.isNotEmpty ||
      moodSearchTemp.isNotEmpty ||
      tagSearchTemp.isNotEmpty;

  final trackSearchList = <Track>[].obs;
  final albumSearchList = <AlbumIdentifierWrapper>[].obs;
  final playlistSearchList = <String>[].obs;
  final artistSearchList = <ArtistIdentifier>[].obs;
  RxList<String> get genreSearchList => _searchMap[MediaType.genre]!;
  RxList<String> get languageSearchList => _searchMap[MediaType.language]!;

  final _searchMap = <MediaType, RxList<String>>{
    MediaType.genre: <String>[].obs,
    MediaType.language: <String>[].obs,
  };

  // -- Temporary lists, used for global search --
  final _searchMapTemp = <MediaType, RxList<String>>{
    MediaType.genre: <String>[].obs,
    MediaType.style: <String>[].obs,
    MediaType.language: <String>[].obs,
    MediaType.folderMusic: <String>[].obs,
    MediaType.folderVideo: <String>[].obs,
    MediaType.tag: <String>[].obs,
    MediaType.mood: <String>[].obs,
  };

  final trackSearchTemp = <Track>[].obs;
  final trackSearchTempLessRelevant = <Track>[].obs;
  final albumSearchTemp = <AlbumIdentifierWrapper>[].obs;
  final playlistSearchTemp = <String>[].obs;
  final artistSearchTemp = <ArtistIdentifier>[].obs;
  final albumArtistSearchTemp = <ArtistIdentifier>[].obs;
  final composerSearchTemp = <ArtistIdentifier>[].obs;
  RxList<String> get genreSearchTemp => _searchMapTemp[MediaType.genre]!;
  RxList<String> get styleSearchTemp => _searchMapTemp[MediaType.style]!;
  RxList<String> get languageSearchTemp => _searchMapTemp[MediaType.language]!;
  RxList<String> get folderTracksSearchTemp => _searchMapTemp[MediaType.folderMusic]!;
  RxList<String> get folderVideosSearchTemp => _searchMapTemp[MediaType.folderVideo]!;
  RxList<String> get moodSearchTemp => _searchMapTemp[MediaType.mood]!;
  RxList<String> get tagSearchTemp => _searchMapTemp[MediaType.tag]!;

  RxBaseCore<List<Object>> getTempResultsRx(MediaType type) => switch (type) {
    MediaType.track => trackSearchTemp,
    MediaType.album => albumSearchTemp,
    MediaType.playlist => playlistSearchTemp,
    MediaType.artist || MediaType.albumArtist || MediaType.composer => _artistsTempListOf(type),
    _ => _searchMapTemp[type]!,
  };

  RxList<ArtistIdentifier> _artistsTempListOf(MediaType type) => switch (type) {
    MediaType.albumArtist => albumArtistSearchTemp,
    MediaType.composer => composerSearchTemp,
    _ => artistSearchTemp,
  };

  /// temp results lists start with their relevant matches, the rest show only when the section is expanded.
  final _tempRelevantCounts = <MediaType, int>{};
  final _tempBestScores = <MediaType, int>{};
  final _tempSectionsWeak = <MediaType, Rx<bool>>{for (final type in MediaType.values) type: false.obs};
  final _expandedTempSections = <MediaType>{}.obs;

  int tempRelevantCountOf(MediaType type) => _tempRelevantCounts[type] ?? 0;

  /// even its best match is less relevant than the best match of all sections.
  bool isTempSectionWeakR(MediaType type) => _tempSectionsWeak[type]!.valueR;

  bool isTempSectionExpandedR(MediaType type) => _expandedTempSections.valueR.contains(type);

  void toggleTempSectionExpanded(MediaType type) {
    final sections = _expandedTempSections.value;
    if (!sections.remove(type)) sections.add(type);
    _expandedTempSections.refresh();
  }

  void _setTempRelevance(MediaType type, int relevantCount, int bestScore) {
    _tempRelevantCounts[type] = relevantCount;
    _setTempBestScore(type, bestScore);
  }

  void _setTempBestScore(MediaType type, int bestScore) {
    _tempBestScores[type] = bestScore;
    _refreshTempSectionsWeak();
  }

  void _removeTempRelevance(MediaType type) {
    _tempRelevantCounts.remove(type);
    if (_tempBestScores.remove(type) != null) _refreshTempSectionsWeak();
  }

  void _refreshTempSectionsWeak() {
    final bestScore = _tempBestScores.values.fold(0, math.max);
    final relevantMinScore = TracksSearchWrapper.relevantMinScoreOf(bestScore);
    for (final e in _tempSectionsWeak.entries) {
      final sectionBestScore = _tempBestScores[e.key] ?? 0;
      e.value.value = sectionBestScore < relevantMinScore;
    }
  }

  static (List<T>, int) _whereKeepingRelevance<T>(List<T> results, int relevantCount, bool Function(T item) test) {
    final filtered = <T>[];
    int filteredRelevantCount = 0;
    for (int i = 0; i < results.length; i++) {
      final item = results[i];
      if (test(item)) {
        filtered.add(item);
        if (i < relevantCount) filteredRelevantCount++;
      }
    }
    return (filtered, filteredRelevantCount);
  }

  RxList<Track> get _tracksInfoList => Indexer.inst.tracksInfoList;

  LibraryTab _activeTracksTab = LibraryTab.tracks;
  LibraryTab _trackSearchListTab = LibraryTab.tracks;

  void setActiveTracksTab(LibraryTab tab) {
    _activeTracksTab = tab;
    if (_trackSearchListTab != tab) refreshTrackSearchList();
  }

  void refreshTrackSearchList() => searchTracks(_activeTracksTab.textSearchController?.text ?? '');

  void onTrackIndexed(Track tr) {
    final isVideo = _trackSearchListTab.isVideoFilter;
    if (isVideo == null || (tr is Video) == isVideo) trackSearchList.value.add(tr); // -- refreshed by the indexer
  }

  RxMap<String, LocalPlaylist> get playlistsMap => PlaylistController.inst.playlistsMap;

  Map get runningTempSearches => _runningTempSearches;

  final _runningTempSearches = <MediaType, String>{};
  bool _preparingResources = false;

  final runningSearchesTempCount = 0.obs;

  void _refreshRunningSearchesCount() {
    runningSearchesTempCount.value = _runningTempSearches.length + (_preparingResources ? 1 : 0);
  }

  void _onTempSearchStarted(MediaType type, String text) {
    _runningTempSearches[type] = text;
    _refreshRunningSearchesCount();
  }

  /// byll [text] means search nuked (not finished)
  void _onTempSearchEnded(MediaType type, String? text) {
    if (text != null && _runningTempSearches[type] != text) return;
    if (_runningTempSearches.remove(type) != null) _refreshRunningSearchesCount();
  }

  @override
  Future<void> closePorts(MediaType type) {
    _onTempSearchEnded(type, null);
    return super.closePorts(type);
  }

  void searchAll(String text) {
    lastSearchText = text;
    if (text.isEmpty && _expandedTempSections.value.isNotEmpty) {
      _expandedTempSections.value.clear();
      _expandedTempSections.refresh();
    }
    final enabledSearches = settings.activeSearchMediaTypes;

    searchTracks(text, temp: true);

    for (final es in enabledSearches.value) {
      if (es == MediaType.track) {
        // -- we always search
      } else if (es == MediaType.album) {
        _searchAlbums(text, temp: true);
      } else if (es == MediaType.playlist) {
        _searchPlaylists(text, temp: true);
      } else if (es == MediaType.artist || es == MediaType.albumArtist || es == MediaType.composer) {
        _searchArtists(type: es, text: text, temp: true);
      } else {
        _searchMediaType(type: es, text: text, temp: true);
      }
    }
  }

  void setTracksSearchTemp(List<Track> tracks) {
    _removeTempRelevance(MediaType.track);
    trackSearchTemp.value = _filterTracksKind(tracks, _activeTrSearchIsVideo);
    trackSearchTempLessRelevant.clear();
    sortTracksSearch();
  }

  void toggleLessRelevantTracksSearch() {
    final shouldShow = !settings.tracksSearchShowLessRelevant.value;
    settings.tracksSearchShowLessRelevant.save(shouldShow);
    final lessRelevant = trackSearchTempLessRelevant.value;
    if (shouldShow) {
      trackSearchTemp.value.addAll(lessRelevant);
    } else {
      final lessRelevantSet = lessRelevant.toSet();
      trackSearchTemp.value.removeWhere(lessRelevantSet.contains);
    }
    final needsSorting = shouldShow && !settings.tracksSortSearchIsAuto.value;
    if (needsSorting) {
      sortTracksSearch();
    } else {
      trackSearchTemp.refresh();
    }
  }

  bool? get _activeTrSearchIsVideo {
    final activeTypes = settings.activeTrSearch.value;
    final tracksActive = activeTypes[TrackTypeSearch.tr] ?? true;
    final videosActive = activeTypes[TrackTypeSearch.v] ?? true;
    if (tracksActive && videosActive) return null;
    return videosActive;
  }

  static List<Track> _filterTracksKind(List<Track> tracks, bool? isVideo) {
    if (isVideo == null) return tracks;
    if (isVideo) return <Track>[...tracks.whereType<Video>()];
    return tracks.where((e) => e is! Video).toList();
  }

  static bool Function(String folder)? _nonEmptyFolderTestOf(MediaType type) {
    return switch (type) {
      MediaType.folderMusic => (f) => Folder.explicit(f).tracksDedicated().isNotEmpty,
      MediaType.folderVideo => (f) => VideoFolder.explicit(f).tracksDedicated().isNotEmpty,
      _ => null,
    };
  }

  void toggleSearchMediaType(MediaType type) async {
    if (settings.activeSearchMediaTypes.value.contains(type)) {
      settings.activeSearchMediaTypes.update((list) => list.remove(type));
      _clearTempResults(type);
      await disposeMediaResources(type);
    } else {
      settings.activeSearchMediaTypes.update((list) => list.addNoDuplicates(type));
      await prepareResources();
      searchAll(ScrollSearchController.inst.searchTextEditingController.text);
    }
  }

  void toggleSearchTrackType(TrackTypeSearch type) {
    final activeTypes = settings.activeTrSearch.value;
    final isTracks = type == TrackTypeSearch.tr;
    final tracksActive = activeTypes[TrackTypeSearch.tr] ?? true;
    final videosActive = activeTypes[TrackTypeSearch.v] ?? true;
    var tracks = isTracks ? !tracksActive : tracksActive;
    var videos = isTracks ? videosActive : !videosActive;
    if (!tracks && !videos) {
      // -- at least one should be active, switch to the other
      tracks = !isTracks;
      videos = isTracks;
    }
    settings.updateActiveTrSearch(tracks: tracks, videos: videos);
    searchAll(ScrollSearchController.inst.searchTextEditingController.text);
  }

  void _clearTempResults(MediaType type) {
    switch (type) {
      case MediaType.track:
        trackSearchTemp.clear();
        trackSearchTempLessRelevant.clear();
      case MediaType.album:
        albumSearchTemp.clear();
      case MediaType.playlist:
        playlistSearchTemp.clear();
      case MediaType.artist || MediaType.albumArtist || MediaType.composer:
        _artistsTempListOf(type).clear();
      default:
        _searchMapTemp[type]?.clear();
    }
    _removeTempRelevance(type);
  }

  Future<void> disposeMediaResources(MediaType? media) async {
    if (media == null) return;
    return closePorts(media);
  }

  /// the track ports serve one search at a time, presets apply to the global search only.
  Future<void> onTrackSearchFilterChanged() async {
    await disposeMediaResources(MediaType.track);
    if (!ScrollSearchController.inst.isGlobalSearchMenuShown.value) {
      _researchTracksTabIfFiltering();
      return;
    }
    _isTracksTabSearchStale = true;
    final text = ScrollSearchController.inst.searchTextEditingController.text;
    if (text.isEmpty) {
      await _prepareTracksPorts();
    } else {
      searchTracks(text, temp: true);
    }
  }

  bool _isTracksTabSearchStale = false;

  void _researchTracksTabIfFiltering() {
    final tracksTabText = _activeTracksTab.textSearchController?.text;
    if (tracksTabText != null && tracksTabText.isNotEmpty) searchTracks(tracksTabText);
  }

  void searchMedia(String text, MediaType? media) {
    switch (media) {
      case MediaType.track:
        searchTracks(text);
        break;
      case MediaType.album:
        _searchAlbums(text);
        break;
      case MediaType.artist:
      case MediaType.albumArtist:
      case MediaType.composer:
        _searchArtists(type: settings.activeArtistType.value, text: text);
      case MediaType.genre:
      case MediaType.style:
        _searchMediaType(type: settings.activeGenreType.value, text: text);
        break;
      case MediaType.language:
        _searchMediaType(type: MediaType.language, text: text);
        break;
      case MediaType.playlist:
        _searchPlaylists(text);
        break;

      default:
        null;
    }
  }

  String Function(String text) get sortKeyNormalizer {
    if (settings.romanizeSorting.value) return (text) => SortKey.of(Romanizer.inst.romanizeForSorting(text));
    return SortKey.of;
  }

  SortKeyPrefixIgnorer createSortKeyPrefixIgnorer(String Function(String text) normalize) {
    return SortKeyPrefixIgnorer(settings.commonPrefixes.value, ignoreSymbols: settings.ignoreLeadingSymbols.value, normalize: normalize);
  }

  Comparable Function(MapEntry<String, List<Track>>)? _getMediaSortingComparable(GroupSortType type, {GroupSortType? overrideKey, TrackSearchFilter? filter}) {
    final ignoreCommonPrefix = settings.ignoreCommonPrefixForTypes.value;
    final normalize = sortKeyNormalizer;
    SortKeyPrefixIgnorer? prefixIgnorer;

    String Function(MapEntry<String, List<Track>> e) encapsulateSortCanIgnorePrefix(TrackSearchFilter filter, String Function(MapEntry<String, List<Track>> e) comparable) {
      if (ignoreCommonPrefix.contains(filter)) {
        final ignorer = prefixIgnorer ??= createSortKeyPrefixIgnorer(normalize);
        return (e) => ignorer.ignorePrefixes(comparable(e));
      } else {
        return comparable;
      }
    }

    if (type == overrideKey && filter != null) {
      return encapsulateSortCanIgnorePrefix(filter, (e) => normalize(e.key));
    }

    Comparable Function(MapEntry<String, List<Track>> e)? sortTagOrNameSort(GroupSortType nameSort, String? Function(List<Track> tracks) groupSortTagOf) {
      final nameSortKey = _getMediaSortingComparable(nameSort, overrideKey: overrideKey, filter: filter);
      if (nameSortKey == null) return null;
      final sortTagOf = _pageNameSortTagResolverOf(type, pageNameSort: overrideKey) ?? (name, tracks) => groupSortTagOf(tracks);
      return (e) {
        final sortTag = sortTagOf(e.key, e.value);
        final sortTagKey = sortTag == null ? null : normalize(sortTag).nullifyEmpty();
        return sortTagKey ?? nameSortKey(e);
      };
    }

    return switch (type) {
      GroupSortType.album => encapsulateSortCanIgnorePrefix(TrackSearchFilter.album, (e) => normalize(e.value.first.albumsList.join())),
      GroupSortType.albumArtist => encapsulateSortCanIgnorePrefix(TrackSearchFilter.albumartist, (e) => normalize(e.value.albumArtist)),
      GroupSortType.year => (e) => e.value.yearOldestPreferyyyyMMdd(),
      GroupSortType.artistsList => encapsulateSortCanIgnorePrefix(TrackSearchFilter.artist, (e) => normalize(e.value.first.artistsList.join())),
      GroupSortType.genresList => encapsulateSortCanIgnorePrefix(TrackSearchFilter.genre, (e) => normalize(e.value.first.genresList.join())),
      GroupSortType.stylesList => encapsulateSortCanIgnorePrefix(TrackSearchFilter.style, (e) => normalize(e.value.first.stylesList.join())),
      GroupSortType.composer => encapsulateSortCanIgnorePrefix(TrackSearchFilter.composer, (e) => normalize(e.value.composer)),
      GroupSortType.label => (e) => normalize(e.value.recordLabel),
      GroupSortType.releaseType => (e) => e.value.releaseType.toLowerCase(),
      GroupSortType.bpm => (e) => e.value.getAverageBpm(),
      GroupSortType.dateAdded => (e) => e.value.getDateAddedEffective() ?? 0,
      GroupSortType.dateModified => (e) => e.value.getDateModifiedEffective() ?? 0,
      GroupSortType.duration => (e) => e.value.totalDurationInMS,
      GroupSortType.numberOfTracks => (e) => -e.value.length,
      GroupSortType.playCount => (e) => -e.value.getTotalListenCount(),
      GroupSortType.firstListen => (e) => e.value.getFirstListen() ?? DateTime(99999).millisecondsSinceEpoch,
      GroupSortType.latestPlayed => (e) => -(e.value.getLatestListen() ?? 0),
      GroupSortType.albumSort => sortTagOrNameSort(GroupSortType.album, (tracks) => tracks.getAlbumSortTag()),
      GroupSortType.albumArtistSort => sortTagOrNameSort(GroupSortType.albumArtist, (tracks) => tracks.getAlbumArtistSortTag()),
      GroupSortType.artistSort => sortTagOrNameSort(GroupSortType.artistsList, (tracks) => tracks.getArtistSortTag()),
      GroupSortType.composerSort => sortTagOrNameSort(GroupSortType.composer, (tracks) => tracks.getComposerSortTag()),
      GroupSortType.shuffleDaily => createDailyShuffleComparable<MapEntry<String, List<Track>>>((e) => e.key),
      _ => null,
    };
  }

  static TrackSearchFilter _genreSearchFilterOf(MediaType genreType) => genreType == MediaType.style ? TrackSearchFilter.style : TrackSearchFilter.genre;

  static QueueSource Function(String name) _moodsTagsQueueSourceOf(MediaType type) => type == MediaType.tag ? QueueSource.tags : QueueSource.moods;

  static Comparable Function(MapEntry<K, List<Track>>) _createLastPlayedComparable<K>(QueueSource Function(K key) sourceOf) {
    final latestPlayedForSource = QueueController.latestPlayedForSourceManager;
    return (e) => -(latestPlayedForSource.latestPlayedTime(sourceOf(e.key)) ?? 0);
  }

  Comparable Function(MapEntry<ArtistIdentifier, List<Track>>)? _getArtistsSortingComparable(MediaType artistType, GroupSortType sortBy) {
    if (sortBy == GroupSortType.lastPlayed) return _createLastPlayedComparable(QueueSource.artistFor(artistType));
    if (sortBy == GroupSortType.albumsCount) return (e) => -e.value.toUniqueAlbums().length;
    final fn = _getArtistsNamesSortingComparable(artistType, sortBy);
    if (fn == null) return null;
    return (e) => fn(MapEntry(e.key.name, e.value));
  }

  Comparable Function(MapEntry<String, List<Track>>)? _getArtistsNamesSortingComparable(MediaType artistType, GroupSortType sortBy) {
    if (artistType == MediaType.albumArtist && sortBy == GroupSortType.albumArtist) {
      return _getMediaSortingComparable(sortBy, overrideKey: GroupSortType.albumArtist, filter: TrackSearchFilter.albumartist);
    }
    if (artistType == MediaType.composer && sortBy == GroupSortType.composer) {
      return _getMediaSortingComparable(sortBy, overrideKey: GroupSortType.composer, filter: TrackSearchFilter.composer);
    }
    return _getMediaSortingComparable(sortBy, overrideKey: GroupSortType.artistsList, filter: TrackSearchFilter.artist);
  }

  Comparable Function(MapEntry<String, List<Track>>)? _getGenresSortingComparable(MediaType genreType, GroupSortType sortBy) {
    if (sortBy == GroupSortType.lastPlayed) return _createLastPlayedComparable(QueueSource.genreFor(genreType));
    final nameSort = GroupSortType.genresNameOf(genreType);
    final filter = _genreSearchFilterOf(genreType);
    return _getMediaSortingComparable(sortBy, overrideKey: nameSort, filter: filter);
  }

  Comparable Function(MapEntry<String, List<Track>>)? _getLanguagesSortingComparable(GroupSortType sortBy) {
    if (sortBy == GroupSortType.lastPlayed) return _createLastPlayedComparable(QueueSource.language);
    return _getMediaSortingComparable(sortBy, overrideKey: GroupSortType.title, filter: TrackSearchFilter.language);
  }

  Comparable Function(MapEntry<String, List<Track>>)? _getMoodsTagsSortingComparable(MediaType type, GroupSortType sortBy) {
    if (sortBy == GroupSortType.lastPlayed) return _createLastPlayedComparable(_moodsTagsQueueSourceOf(type));
    final filter = type == MediaType.tag ? TrackSearchFilter.tags : TrackSearchFilter.moods;
    return _getMediaSortingComparable(sortBy, overrideKey: GroupSortType.title, filter: filter);
  }

  Comparable Function(Track e) getTracksSortingComparables(SortType type) {
    final ignoreCommonPrefix = settings.ignoreCommonPrefixForTypes.value;
    final normalize = sortKeyNormalizer;
    String? normalizeOrNull(String? text) => text == null || text.isEmpty ? null : normalize(text);
    SortKeyPrefixIgnorer? prefixIgnorer;
    String Function(Track e) encapsulateSortCanIgnorePrefix(TrackSearchFilter filter, String Function(Track e) comparable) {
      if (ignoreCommonPrefix.contains(filter)) {
        final ignorer = prefixIgnorer ??= createSortKeyPrefixIgnorer(normalize);
        return (e) => ignorer.ignorePrefixes(comparable(e));
      } else {
        return comparable;
      }
    }

    String Function(Track e) sortInfoOrFallback(String? Function(Track e) sortInfoValue, TrackSearchFilter fallbackFilter, String Function(Track e) fallback) {
      final fallbackKey = encapsulateSortCanIgnorePrefix(fallbackFilter, fallback);
      return (e) => normalizeOrNull(sortInfoValue(e)) ?? fallbackKey(e);
    }

    return switch (type) {
      SortType.title => encapsulateSortCanIgnorePrefix(TrackSearchFilter.title, (e) => normalize(e.title)),
      SortType.album => encapsulateSortCanIgnorePrefix(TrackSearchFilter.album, (e) => normalize(e.albumsList.join())),
      SortType.albumArtist => encapsulateSortCanIgnorePrefix(TrackSearchFilter.albumartist, (e) => normalize(e.albumArtist)),
      SortType.year => (e) => e.yearPreferyyyyMMdd,
      SortType.artistsList => encapsulateSortCanIgnorePrefix(TrackSearchFilter.artist, (e) => normalize(e.artistsList.join())),
      SortType.genresList => encapsulateSortCanIgnorePrefix(TrackSearchFilter.genre, (e) => normalize(e.genresList.join())),
      SortType.stylesList => encapsulateSortCanIgnorePrefix(TrackSearchFilter.style, (e) => normalize(e.stylesList.join())),
      SortType.dateAdded => (e) => e.dateAdded,
      SortType.dateModified => (e) => e.dateModified,
      SortType.bitrate => (e) => e.bitrate,
      SortType.composer => encapsulateSortCanIgnorePrefix(TrackSearchFilter.composer, (e) => normalize(e.composer)),
      SortType.trackNo => (e) => e.trackNo,
      SortType.discNo => (e) => e.discNo,
      SortType.filename => encapsulateSortCanIgnorePrefix(TrackSearchFilter.filename, (e) => normalize(e.filename)),
      SortType.path => (e) => e.path,
      SortType.duration => (e) => e.durationMS,
      SortType.sampleRate => (e) => e.sampleRate,
      SortType.bitDepth => (e) => e.bits,
      SortType.bpm => (e) => e.bpm ?? 0,
      SortType.size => (e) => e.size,
      SortType.rating => (e) => e.effectiveRating,
      SortType.favourite => _createFavouriteComparable(),
      SortType.mostPlayed => (e) => -(HistoryController.inst.topTracksMapListens.value[e]?.length ?? 0),
      SortType.latestPlayed => (e) => -(HistoryController.inst.topTracksMapListens.value[e]?.lastOrNull ?? 0),
      SortType.firstListen => (e) => HistoryController.inst.topTracksMapListens.value[e]?.firstOrNull ?? DateTime(99999).millisecondsSinceEpoch,
      SortType.titleSort => sortInfoOrFallback((e) => e.sortInfo?.title, TrackSearchFilter.title, (e) => normalize(e.title)),
      SortType.albumSort => sortInfoOrFallback((e) => e.sortInfo?.album, TrackSearchFilter.album, (e) => normalize(e.albumsList.join())),
      SortType.albumArtistSort => sortInfoOrFallback((e) => e.sortInfo?.albumArtist, TrackSearchFilter.albumartist, (e) => normalize(e.albumArtist)),
      SortType.artistSort => sortInfoOrFallback((e) => e.sortInfo?.artist, TrackSearchFilter.artist, (e) => normalize(e.artistsList.join())),
      SortType.composerSort => sortInfoOrFallback((e) => e.sortInfo?.composer, TrackSearchFilter.composer, (e) => normalize(e.composer)),
      SortType.shuffle => _createShuffleComparable(),
      SortType.shuffleDaily => createDailyShuffleComparable<Track>((e) => e.path),
    };
  }

  /// each track keeps the same key for the whole sort, otherwise the comparator is
  /// non-transitive and `List.sort` has no defined behaviour.
  static Comparable Function(Track e) _createShuffleComparable() {
    final random = math.Random();
    final assigned = <Track, double>{};
    return (e) => assigned[e] ??= random.nextDouble();
  }

  static Comparable Function(Track e) _createFavouriteComparable() {
    final favouritesPlaylist = PlaylistController.inst.favouritesPlaylist;
    return (e) => favouritesPlaylist.isSubItemFavourite(e) ? 0 : 1;
  }

  /// same order for the whole day regardless of the list order, since each key depends only on the track and the date.
  static Comparable Function(T e) createDailyShuffleComparable<T>(String Function(T e) keyOf) {
    final now = DateTime.now();
    final daySeed = now.year * 10000 + now.month * 100 + now.day;
    return (e) => _seededTextHash(keyOf(e), daySeed);
  }

  /// FNV-1a followed by murmur3's finalizer, `String.hashCode` isn't guaranteed to be stable across runs.
  static int _seededTextHash(String text, int seed) {
    const mask32 = 0xFFFFFFFF;
    int hash = 0x811c9dc5 ^ seed;
    final length = text.length;
    for (int i = 0; i < length; i++) {
      hash = ((hash ^ text.codeUnitAt(i)) * 0x01000193) & mask32;
    }
    hash ^= hash >> 16;
    hash = (hash * 0x85ebca6b) & mask32;
    hash ^= hash >> 13;
    hash = (hash * 0xc2b2ae35) & mask32;
    hash ^= hash >> 16;
    return hash;
  }

  static final _kFallbackTracksSorting = SortChain.of(const [SortType.title]);

  SortChainComparables<Track> getMediaTracksSortingComparables(MediaType media) {
    final sorting = settings.mediaItemsTrackSorting.value[media] ?? _kFallbackTracksSorting;
    return getTracksChainComparables(sorting, media: media);
  }

  /// [media] is where [sorting] applies, for media specific tie breakers.
  SortChainComparables<Track> getTracksChainComparables(SortChain<SortType> sorting, {MediaType? media}) {
    // -- auto add .trackNo after .discNo for albums if it was the only one there
    final isAlbumDiscOnly = media == .album && sorting.entries.length == 1 && sorting.firstType == .discNo;
    final fallbacks = isAlbumDiscOnly ? const [SortType.trackNo] : const <SortType>[];
    return SortChainComparables.of(sorting, getTracksSortingComparables, fallbacks: fallbacks);
  }

  String? Function(List<Track> tracks)? getGroupSortExtraTextResolver(GroupSortType sort, {GeneralPlaylist? playlist}) => switch (sort) {
    GroupSortType.album => (tracks) => tracks.originalAlbum,
    GroupSortType.artistsList => (tracks) => tracks.originalArtist,
    GroupSortType.composer => (tracks) => tracks.composer,
    GroupSortType.albumArtist => (tracks) => tracks.albumArtist,
    GroupSortType.label => (tracks) => tracks.firstOrNull?.label,
    GroupSortType.releaseType => (tracks) => tracks.releaseType,
    GroupSortType.bpm => (tracks) => tracks.getAverageBpmFormatted(),
    GroupSortType.genresList => (tracks) => tracks.originalGenre,
    GroupSortType.stylesList => (tracks) => tracks.originalStyle,
    GroupSortType.numberOfTracks => (tracks) => tracks.length.toString(),
    GroupSortType.duration => (tracks) => tracks.totalDurationFormatted,
    GroupSortType.albumsCount => (tracks) => tracks.toUniqueAlbums().length.toString(),
    GroupSortType.year => (tracks) => tracks.yearOldest.yearFormatted,
    GroupSortType.dateAdded => (tracks) => tracks.getDateAddedEffective()?.dateFormatted,
    GroupSortType.dateModified => (tracks) => tracks.getDateModifiedEffective()?.dateFormatted,
    GroupSortType.playCount => (tracks) => tracks.getTotalListenCount().toString(),
    GroupSortType.firstListen => (tracks) => tracks.getFirstListen()?.dateFormattedOriginal ?? '',
    GroupSortType.latestPlayed => (tracks) => tracks.getLatestListen()?.dateFormattedOriginal ?? '',
    GroupSortType.albumSort => (tracks) => tracks.getAlbumSortTag(),
    GroupSortType.albumArtistSort => (tracks) => tracks.getAlbumArtistSortTag(),
    GroupSortType.artistSort => (tracks) => tracks.getArtistSortTag(),
    GroupSortType.composerSort => (tracks) => tracks.getComposerSortTag(),

    // -- playlists
    GroupSortType.title => (tracks) => playlist?.name ?? '',
    GroupSortType.creationDate => (tracks) => playlist?.creationDate.dateFormatted ?? '',
    GroupSortType.modifiedDate => (tracks) => playlist?.modifiedDate.dateFormatted ?? '',
    GroupSortType.lastPlayed =>
      (tracks) => playlist == null ? '' : QueueController.latestPlayedForSourceManager.latestPlayedTime(QueueSource.playlist(playlist.name))?.dateFormattedOriginal ?? '',
    // ----
    GroupSortType.shuffle => null,
    GroupSortType.shuffleDaily => null,
    GroupSortType.custom => null,
  };

  String? Function(AlbumIdentifierWrapper album, List<Track> tracks)? getAlbumsExtraTextResolver(GroupSortType sort) {
    if (sort == GroupSortType.lastPlayed) {
      final latestPlayedForSource = QueueController.latestPlayedForSourceManager;
      return (album, tracks) => latestPlayedForSource.latestPlayedTime(QueueSource.album(album, null))?.dateFormattedOriginal;
    }
    return _wrapTracksExtraTextResolver(sort);
  }

  String? Function(ArtistIdentifier artist, List<Track> tracks)? getArtistsExtraTextResolver(MediaType artistType, GroupSortType sort) {
    if (sort == GroupSortType.lastPlayed) return _createLastPlayedExtraTextResolver(QueueSource.artistFor(artistType));
    final pageNameSortTagOf = _pageNameSortTagResolverOf(sort, pageNameSort: GroupSortType.artistsNameOf(artistType));
    if (pageNameSortTagOf != null) return (artist, tracks) => pageNameSortTagOf(artist.name, tracks);
    return _wrapTracksExtraTextResolver(sort);
  }

  /// the page's own name sort tag comes only from tracks credited to that name alone, like [_groupsSortTagsOf].
  static String? Function(String name, List<Track> tracks)? _pageNameSortTagResolverOf(GroupSortType sort, {required GroupSortType? pageNameSort}) {
    if (sort == GroupSortType.artistSort && pageNameSort == GroupSortType.artistsList) {
      return (name, tracks) => tracks.getSortTagOfValue(_singleArtistOf, (sortInfo) => sortInfo.artist, value: name);
    }
    if (sort == GroupSortType.albumArtistSort && pageNameSort == GroupSortType.albumArtist) {
      return (name, tracks) => tracks.getSortTagOfValue(_singleAlbumArtistOf, (sortInfo) => sortInfo.albumArtist, value: name);
    }
    if (sort == GroupSortType.composerSort && pageNameSort == GroupSortType.composer) {
      return (name, tracks) => tracks.getSortTagOfValue(_singleComposerOf, (sortInfo) => sortInfo.composer, value: name);
    }
    return null;
  }

  String? Function(String genre, List<Track> tracks)? getGenresExtraTextResolver(MediaType genreType, GroupSortType sort) {
    if (sort == GroupSortType.lastPlayed) return _createLastPlayedExtraTextResolver(QueueSource.genreFor(genreType));
    return _wrapTracksExtraTextResolver(sort);
  }

  String? Function(String language, List<Track> tracks)? getLanguagesExtraTextResolver(GroupSortType sort) {
    if (sort == GroupSortType.lastPlayed) return _createLastPlayedExtraTextResolver(QueueSource.language);
    return _wrapTracksExtraTextResolver(sort);
  }

  String? Function(String name, List<Track> tracks)? getMoodsTagsExtraTextResolver(MediaType type, GroupSortType sort) {
    if (sort == GroupSortType.lastPlayed) return _createLastPlayedExtraTextResolver(_moodsTagsQueueSourceOf(type));
    return _wrapTracksExtraTextResolver(sort);
  }

  String? Function(K key, List<Track> tracks)? _wrapTracksExtraTextResolver<K>(GroupSortType sort) {
    final tracksResolver = getGroupSortExtraTextResolver(sort);
    if (tracksResolver == null) return null;
    return (key, tracks) => tracksResolver(tracks);
  }

  static String? Function(K key, List<Track> tracks) _createLastPlayedExtraTextResolver<K>(QueueSource Function(K key) sourceOf) {
    final latestPlayedForSource = QueueController.latestPlayedForSourceManager;
    return (key, tracks) => latestPlayedForSource.latestPlayedTime(sourceOf(key))?.dateFormattedOriginal;
  }

  String? Function(LocalPlaylist playlist)? getGroupSortExtraTextResolverPlaylist(GroupSortType sort) => switch (sort) {
    GroupSortType.album => (p) => p.tracks.firstOrNull?.track.originalAlbum,
    GroupSortType.artistsList => (p) => p.tracks.firstOrNull?.track.originalArtist,
    GroupSortType.composer => (p) => p.tracks.firstOrNull?.track.composer,
    GroupSortType.albumArtist => (p) => p.tracks.firstOrNull?.track.albumArtist,
    GroupSortType.label => (p) => p.tracks.firstOrNull?.track.label,
    GroupSortType.releaseType => (p) => p.tracks.firstOrNull?.track.releaseType,
    GroupSortType.bpm => (p) => p.tracks.getAverageBpmFormatted(),
    GroupSortType.genresList => (p) => p.tracks.firstOrNull?.track.originalGenre,
    GroupSortType.stylesList => (p) => p.tracks.firstOrNull?.track.originalStyle,
    GroupSortType.numberOfTracks => (p) => p.tracks.length.toString(),
    GroupSortType.duration => (p) => p.tracks.totalDurationFormatted,
    GroupSortType.albumsCount => (p) => p.tracks.toTracks().toUniqueAlbums().length.toString(),
    GroupSortType.year => (p) => p.tracks.firstOrNull?.track.year.yearFormatted,
    GroupSortType.dateAdded => (p) => p.tracks.getDateAddedEffective()?.dateFormatted,
    GroupSortType.dateModified => (p) => p.tracks.getDateModifiedEffective()?.dateFormatted,
    GroupSortType.playCount => (p) => p.tracks.getTotalListenCountOfUniqueTracks().toString(),
    GroupSortType.firstListen => (p) => p.tracks.getFirstListen()?.dateFormattedOriginal,
    GroupSortType.latestPlayed => (p) => p.tracks.getLatestListen()?.dateFormattedOriginal,

    // -- playlists
    GroupSortType.title => (playlist) => playlist.name,
    GroupSortType.creationDate => (playlist) => playlist.creationDate.dateFormatted,
    GroupSortType.modifiedDate => (playlist) => playlist.modifiedDate.dateFormatted,
    GroupSortType.lastPlayed => (playlist) => QueueController.latestPlayedForSourceManager.latestPlayedTime(QueueSource.playlist(playlist.name))?.dateFormattedOriginal,
    // ----
    GroupSortType.albumSort => null,
    GroupSortType.albumArtistSort => null,
    GroupSortType.artistSort => null,
    GroupSortType.composerSort => null,
    GroupSortType.shuffle => null,
    GroupSortType.shuffleDaily => null,
    GroupSortType.custom => null,
  };

  String? Function(Track tr)? getTracksSortLabelResolver(SortType sort) {
    late final sortKey = getTracksSortingComparables(sort);
    late final topTracksMapListens = HistoryController.inst.topTracksMapListens.value;
    return switch (sort) {
      SortType.title ||
      SortType.album ||
      SortType.albumArtist ||
      SortType.artistsList ||
      SortType.genresList ||
      SortType.stylesList ||
      SortType.composer ||
      SortType.filename ||
      SortType.titleSort ||
      SortType.albumSort ||
      SortType.albumArtistSort ||
      SortType.artistSort ||
      SortType.composerSort => _createSortKeyLabelResolver(sortKey),
      SortType.year => (tr) => tr.year.yearFormatted,
      SortType.dateAdded => (tr) => tr.dateAdded.dateFormatted,
      SortType.dateModified => (tr) => tr.dateModified.dateFormatted,
      SortType.bitrate => (tr) => '${tr.bitrate} kb/s',
      SortType.trackNo => (tr) => tr.trackNo.toString(),
      SortType.discNo => (tr) => tr.discNo.toString(),
      SortType.path => (tr) => tr.folderName,
      SortType.duration => (tr) => tr.durationMS.milliSecondsLabel,
      SortType.sampleRate => (tr) => '${tr.sampleRate}Hz',
      SortType.bitDepth => (tr) => '${tr.bits} bit',
      SortType.bpm => (tr) => '${tr.bpm ?? 0} BPM',
      SortType.size => (tr) => tr.size.fileSizeFormatted,
      SortType.rating => (tr) => '${tr.effectiveRating}%',
      SortType.mostPlayed => (tr) => topTracksMapListens[tr]?.length.formatDecimal() ?? '0',
      SortType.latestPlayed => (tr) => topTracksMapListens[tr]?.lastOrNull?.dateFormatted,
      SortType.firstListen => (tr) => topTracksMapListens[tr]?.firstOrNull?.dateFormatted,
      SortType.favourite || SortType.shuffle || SortType.shuffleDaily => null,
    };
  }

  String? Function(AlbumIdentifierWrapper album)? getAlbumsSortLabelResolver() {
    final sort = settings.groupSortingOf(MediaType.album).entries.first.type;
    return _buildGroupSortLabelResolver(
      sort,
      sortKey: _getMediaSortingComparable(sort, overrideKey: GroupSortType.album, filter: TrackSearchFilter.album),
      extraTextOf: getAlbumsExtraTextResolver(sort),
      tracksOf: (album) => album.getAlbumTracks(),
      nameOf: (album) => album.displayAlbumName,
    );
  }

  String? Function(ArtistIdentifier artist)? getArtistsSortLabelResolver(MediaType artistType) {
    final sort = settings.groupSortingOf(artistType).entries.first.type;
    return _buildGroupSortLabelResolver(
      sort,
      sortKey: _getArtistsNamesSortingComparable(artistType, sort),
      extraTextOf: getArtistsExtraTextResolver(artistType, sort),
      tracksOf: (artist) => artist.getArtistTracksFor(artistType),
      nameOf: (artist) => artist.name,
    );
  }

  String? Function(String genre)? getGenresSortLabelResolver(MediaType genreType) {
    final sort = settings.groupSortingOf(genreType).entries.first.type;
    return _buildGroupSortLabelResolver(
      sort,
      sortKey: _getGenresSortingComparable(genreType, sort),
      extraTextOf: getGenresExtraTextResolver(genreType, sort),
      tracksOf: (genre) => genre.getGenresTracksFor(genreType),
      nameOf: (genre) => genre,
    );
  }

  String? Function(String language)? getLanguagesSortLabelResolver() {
    final sort = settings.groupSortingOf(MediaType.language).entries.first.type;
    return _buildGroupSortLabelResolver(
      sort,
      sortKey: _getLanguagesSortingComparable(sort),
      extraTextOf: getLanguagesExtraTextResolver(sort),
      tracksOf: (language) => language.getLanguagesTracks(),
      nameOf: (language) => language,
    );
  }

  String? Function(String playlistName)? getPlaylistsSortLabelResolver() {
    final sort = settings.groupSortingOf(MediaType.playlist).entries.first.type;
    if (sort == GroupSortType.title) {
      final normalize = sortKeyNormalizer;
      return (playlistName) {
        final translatedName = playlistName.translatePlaylistName();
        final sortKey = normalize(translatedName);
        return _sortKeyToSectionLabel(sortKey);
      };
    }
    final extraTextResolver = getGroupSortExtraTextResolverPlaylist(sort);
    if (extraTextResolver == null) return null;
    final playlists = playlistsMap.value;
    return (playlistName) {
      final playlist = playlists[playlistName];
      if (playlist == null) return null;
      return extraTextResolver(playlist);
    };
  }

  static String? Function(K key)? _buildGroupSortLabelResolver<K>(
    GroupSortType sort, {
    required Comparable Function(MapEntry<String, List<Track>>)? sortKey,
    required String? Function(K key, List<Track> tracks)? extraTextOf,
    required List<Track> Function(K key) tracksOf,
    required String Function(K key) nameOf,
  }) {
    if (sortKey != null && _isGroupSortTextual(sort)) {
      final labelOf = _createSortKeyLabelResolver(sortKey);
      return (key) {
        final tracks = tracksOf(key);
        final name = nameOf(key);
        return labelOf(MapEntry(name, tracks));
      };
    }
    if (extraTextOf == null) return null;
    return (key) {
      final tracks = tracksOf(key);
      return extraTextOf(key, tracks);
    };
  }

  static bool _isGroupSortTextual(GroupSortType sort) => switch (sort) {
    GroupSortType.title ||
    GroupSortType.album ||
    GroupSortType.albumArtist ||
    GroupSortType.artistsList ||
    GroupSortType.genresList ||
    GroupSortType.stylesList ||
    GroupSortType.composer ||
    GroupSortType.label ||
    GroupSortType.releaseType ||
    GroupSortType.albumSort ||
    GroupSortType.albumArtistSort ||
    GroupSortType.artistSort ||
    GroupSortType.composerSort => true,
    GroupSortType.year ||
    GroupSortType.dateAdded ||
    GroupSortType.dateModified ||
    GroupSortType.bpm ||
    GroupSortType.duration ||
    GroupSortType.numberOfTracks ||
    GroupSortType.playCount ||
    GroupSortType.latestPlayed ||
    GroupSortType.lastPlayed ||
    GroupSortType.firstListen ||
    GroupSortType.albumsCount ||
    GroupSortType.creationDate ||
    GroupSortType.modifiedDate ||
    GroupSortType.shuffle ||
    GroupSortType.shuffleDaily ||
    GroupSortType.custom => false,
  };

  static String? Function(T item) _createSortKeyLabelResolver<T>(Comparable Function(T item) sortKey) {
    return (item) {
      final key = sortKey(item);
      return _sortKeyToSectionLabel(key);
    };
  }

  static const _kOtherSectionLabel = '#';
  static const _kAsciiEnd = 0x80;
  static const _kLowerA = 0x61;
  static const _kLowerZ = 0x7A;
  static const _kLowerCaseBit = 0x20;

  static String? _sortKeyToSectionLabel(Comparable key) {
    if (key is! String) return null;
    if (key.isEmpty) return _kOtherSectionLabel;
    final firstCodeUnit = key.codeUnitAt(0);
    if (firstCodeUnit < _kAsciiEnd) {
      final lowerCodeUnit = firstCodeUnit | _kLowerCaseBit;
      final isLetter = lowerCodeUnit >= _kLowerA && lowerCodeUnit <= _kLowerZ;
      if (!isLetter) return _kOtherSectionLabel;
      final upperCodeUnit = lowerCodeUnit - _kLowerCaseBit;
      return String.fromCharCode(upperCodeUnit);
    }
    final firstRune = key.runes.first;
    final firstCharacter = String.fromCharCode(firstRune);
    return firstCharacter.toUpperCase();
  }

  bool? _preparedResources;
  Future<void> prepareResources() async {
    if (_preparedResources == true) return;
    _preparedResources = true;
    // -- built for the tracks tab with the default fields
    final trackPortsFilters = _trackPortsFilters;
    if (trackPortsFilters != null && settings.trackSearchFilter.value.didChangeFrom(trackPortsFilters)) await closePorts(MediaType.track);
    final enabledSearchesList = settings.activeSearchMediaTypes;
    final enabledSearches = <MediaType, bool>{};
    for (var f in enabledSearchesList.value) {
      enabledSearches[f] = true;
    }

    _preparingResources = true;
    _refreshRunningSearchesCount();

    Future prepareOrDispose(MediaType type, Future<SendPort?> Function() prepareFn) {
      if (enabledSearches[type] ?? false) {
        return prepareFn();
      } else {
        return closePorts(type);
      }
    }

    try {
      await Future.wait(MediaType.values.map((e) => prepareOrDispose(e, mediaTypeToPrepareFn(e))));
    } finally {
      _preparingResources = false;
      _refreshRunningSearchesCount();
    }
  }

  Future<void> disposeResources() async {
    _preparedResources = false;
    _preparingResources = false;
    _runningTempSearches.clear();
    _refreshRunningSearchesCount();
    await super.disposeAll().ignoreError();
    if (_isTracksTabSearchStale) {
      _isTracksTabSearchStale = false;
      _researchTracksTabIfFiltering();
    }
  }

  @override
  Future<SendPort?> Function() mediaTypeToPrepareFn(MediaType type) {
    return switch (type) {
      MediaType.artist || MediaType.albumArtist || MediaType.composer => () => _prepareArtistsPorts(type),
      MediaType.genre ||
      MediaType.style ||
      MediaType.language ||
      MediaType.folder ||
      MediaType.folderMusic ||
      MediaType.folderVideo ||
      MediaType.mood ||
      MediaType.tag => () => _prepareMediaPorts(type),
      MediaType.rating => () => Future.value(null),
      MediaType.track => _prepareTracksPorts,
      MediaType.album => _prepareAlbumsPorts,
      MediaType.playlist => _preparePlaylistPorts,
    };
  }

  Future<SendPort?> _prepareTracksPorts() async {
    return await super.preparePorts(
      type: MediaType.track,
      onResult: (result) {
        final r = result as (List<Track>, List<Track>, int, bool, String, bool?);
        final isTemp = r.$4;
        final fetchedQuery = r.$5;
        if (isTemp) {
          _onTempSearchEnded(MediaType.track, fetchedQuery);
          if (fetchedQuery == lastSearchText) {
            final relevant = r.$1;
            final lessRelevant = r.$2;
            _setTempBestScore(MediaType.track, r.$3);
            if (settings.tracksSearchShowLessRelevant.value) relevant.addAll(lessRelevant);
            trackSearchTemp.value = relevant;
            trackSearchTempLessRelevant.value = lessRelevant;
            sortTracksSearch();
          }
        } else {
          final tab = _activeTracksTab;
          if (fetchedQuery == tab.textSearchController?.text && r.$6 == tab.isVideoFilter) {
            trackSearchList.value = r.$1;
            _trackSearchListTab = tab;
          }
        }
      },
      isolateFunction: (itemsSendPort) async {
        await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
        final topTracksMapListens = HistoryController.inst.topTracksMapListens.value;
        final filters = _preparedResources == true ? settings.trackSearchFilter.value : settings.trackSearchFilterDefault.value;
        _trackPortsFilters = filters;
        final params = generateTrackSearchIsolateParams(itemsSendPort, topTracksMapListens, filters: filters);
        await Isolate.spawn(searchTracksIsolate, params);
      },
    );
  }

  List<TrackSearchFilter>? _trackPortsFilters;

  TracksSearchParams generateTrackSearchIsolateParams(SendPort sendPort, ListensSortedMap<Track> topTracksMapListens, {required List<TrackSearchFilter> filters}) {
    return TracksSearchWrapper.generateParams(sendPort, _tracksInfoList.value, topTracksMapListens, filters: filters);
  }

  Future<SendPort?> _preparePlaylistPorts() async {
    return await super.preparePorts(
      type: MediaType.playlist,
      onResult: (result) {
        final r = result as (List<String>, int, int, bool, String);
        final isTemp = r.$4;
        final fetchedQuery = r.$5;
        if (isTemp) {
          _onTempSearchEnded(MediaType.playlist, fetchedQuery);
          if (fetchedQuery == lastSearchText) {
            _setTempRelevance(MediaType.playlist, r.$2, r.$3);
            playlistSearchTemp.value = r.$1;
          }
        } else {
          if (fetchedQuery == LibraryTab.playlists.textSearchController?.text) _setPlaylistSearchList(r.$1);
        }
      },
      isolateFunction: (itemsSendPort) async {
        await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
        final playlists = playlistsMap.value.values.toFixedList();
        final playlistsTracks = playlists.map((e) => e.tracks).toFixedList();
        final weights = KeysSearchWrapper.createWeights(
          playlistsTracks,
          listensCount: (tracks) => tracks.getTotalListenCountOfUniqueTracks(),
          tracksCount: (tracks) => tracks.length,
        );
        final params = (
          playlists: playlists.map((e) => e.toJson((item) => item.toJson(), PlaylistController.inst.sortToJson, includeTracks: false)).toFixedList(),
          translations: (
            autoGenerated: lang.autoGenerated,
            favourites: lang.favourites,
            history: lang.history,
            mostPlayed: lang.mostPlayed,
          ),
          filters: settings.playlistSearchFilter.value,
          weights: weights,
          cleanup: _shouldCleanup,
          sendPort: itemsSendPort,
        );

        await Isolate.spawn(_searchPlaylistsIsolate, params);
      },
    );
  }

  Future<SendPort?> _prepareAlbumsPorts() async {
    return await super.preparePorts(
      type: MediaType.album,
      onResult: (result) {
        final r = result as (List<AlbumIdentifierWrapper>, int, int, bool, String);
        final isTemp = r.$4;
        final fetchedQuery = r.$5;
        if (isTemp) {
          _onTempSearchEnded(MediaType.album, fetchedQuery);
          if (fetchedQuery == lastSearchText) {
            final albumFilterTest = createAlbumFilterTest();
            final (results, relevantCount) = albumFilterTest == null
                ? (r.$1, r.$2)
                : _whereKeepingRelevance(r.$1, r.$2, (album) => albumFilterTest(album.getAlbumTracks()));
            _setTempRelevance(MediaType.album, relevantCount, r.$3);
            albumSearchTemp.value = results;
          }
        } else {
          if (fetchedQuery == LibraryTab.albums.textSearchController?.text) {
            albumsOfOnlyShownTypeTotal = _computeAlbumsOfOnlyShownTypeTotal();
            albumSearchList.value = _modifyAlbumKeys(r.$1);
          }
        }
      },
      isolateFunction: (itemsSendPort) async {
        await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
        final albumsMap = Indexer.inst.mainMapAlbums.value;
        final albumsTracks = albumsMap.values.toFixedList();
        final weights = _keysSearchWeightsOf(albumsTracks);
        final albumSorts = _groupsSortTagsOf(_singleAlbumOf, (sortInfo) => sortInfo.album);
        final albumArtistSorts = _groupsSortTagsOf(_singleAlbumOf, (sortInfo) => sortInfo.albumArtist);
        final params = (
          keys: albumsMap.keys.toFixedList(),
          albumSorts: albumSorts,
          albumArtistSorts: albumArtistSorts,
          weights: weights,
          cleanup: _shouldCleanup,
          sendPort: itemsSendPort,
        );
        await Isolate.spawn(_searchAlbumsIsolate, params);
      },
    );
  }

  Future<SendPort?> _prepareMediaPorts(MediaType type) async {
    return await super.preparePorts(
      type: type,
      onResult: (result) {
        final r = result as (List<String>, int, int, bool, String);
        final isTemp = r.$4;
        final fetchedQuery = r.$5;

        if (isTemp) {
          _onTempSearchEnded(type, fetchedQuery);
          if (fetchedQuery == lastSearchText) {
            final nonEmptyFolderTest = _nonEmptyFolderTestOf(type);
            final (results, relevantCount) = nonEmptyFolderTest == null ? (r.$1, r.$2) : _whereKeepingRelevance(r.$1, r.$2, nonEmptyFolderTest);
            _setTempRelevance(type, relevantCount, r.$3);
            _searchMapTemp[type]?.value = results;
            // sortMedia(type);
          }
        } else {
          final typeNomalize = type == MediaType.style ? MediaType.genre : type;
          if (fetchedQuery == typeNomalize.toLibraryTab().textSearchController?.text) _searchMap[typeNomalize]?.value = r.$1;
        }
      },
      isolateFunction: (itemsSendPort) async {
        await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
        final entries = _getMediaEntries(type).toFixedList();
        final entriesTracks = entries.map((e) => e.value).toFixedList();
        final weights = _keysSearchWeightsOf(entriesTracks);
        final params = (
          keys: entries.map((e) => e.key).toFixedList(),
          weights: weights,
          cleanup: _shouldCleanup,
          keyIsPath: type == MediaType.folderMusic || type == MediaType.folderVideo || type == MediaType.folder,
          sendPort: itemsSendPort,
        );

        await Isolate.spawn(_generalSearchIsolate, params);
      },
    );
  }

  Future<SendPort?> _prepareArtistsPorts(MediaType type) async {
    return await super.preparePorts(
      type: type,
      onResult: (result) {
        final (artists, relevantCount, bestScore, isTemp, fetchedQuery) = result as (List<ArtistIdentifier>, int, int, bool, String);
        if (isTemp) {
          _onTempSearchEnded(type, fetchedQuery);
          if (fetchedQuery == lastSearchText) {
            _setTempRelevance(type, relevantCount, bestScore);
            _artistsTempListOf(type).value = artists;
          }
        } else {
          if (fetchedQuery == LibraryTab.artists.textSearchController?.text) artistSearchList.value = artists;
        }
      },
      isolateFunction: (itemsSendPort) async {
        await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
        final artistsMap = Indexer.inst.getArtistMapFor(type).value;
        final artistsTracks = artistsMap.values.toFixedList();
        final params = (
          artists: artistsMap.keys.toFixedList(),
          sortTags: _artistsSortTagsOf(type),
          weights: _keysSearchWeightsOf(artistsTracks),
          cleanup: _shouldCleanup,
          sendPort: itemsSendPort,
        );
        await Isolate.spawn(_searchArtistsIsolate, params);
      },
    );
  }

  Iterable<MapEntry<String, List<Track>>> _getMediaEntries(MediaType type) {
    return switch (type) {
      MediaType.genre => Indexer.inst.mainMapGenres.value.entries,
      MediaType.style => Indexer.inst.mainMapStyles.value.entries,
      MediaType.language => Indexer.inst.mainMapLanguages.value.entries,
      MediaType.folder => Indexer.inst.mainMapFoldersTracksAndVideos.toPathsEntries(),
      MediaType.folderMusic => Indexer.inst.mainMapFoldersTracks.toPathsEntries(),
      MediaType.folderVideo => Indexer.inst.mainMapFoldersVideos.toPathsEntries(),
      MediaType.mood => Indexer.inst.getTracksGroupedByMoods(sort: false).entries,
      MediaType.tag => Indexer.inst.getTracksGroupedByTags(sort: false).entries,
      MediaType.artist || MediaType.albumArtist || MediaType.composer => const [],
      MediaType.rating || MediaType.track || MediaType.album || MediaType.playlist => const [],
    };
  }

  static KeysSearchWeights _keysSearchWeightsOf(List<List<Selectable>> groups) {
    return KeysSearchWrapper.createWeights(groups, listensCount: (tracks) => tracks.getTotalListenCount(), tracksCount: (tracks) => tracks.length);
  }

  static Map<String, String> _artistsSortTagsOf(MediaType artistType) => switch (artistType) {
    MediaType.albumArtist => _groupsSortTagsOf(_singleAlbumArtistOf, (sortInfo) => sortInfo.albumArtist),
    MediaType.composer => _groupsSortTagsOf(_singleComposerOf, (sortInfo) => sortInfo.composer),
    _ => _groupsSortTagsOf(_singleArtistOf, (sortInfo) => sortInfo.artist),
  };

  /// sort tag of each group, taken only from tracks that belong to one group, since a tag like `Choko & Someone` can't be split per name.
  static Map<K, String> _groupsSortTagsOf<K>(K? Function(TrackExtended trExt) singleKeyOf, String? Function(FTagsSortInfo sortInfo) sortTagOf) {
    final sortTags = <K, String>{};
    for (final trExt in Indexer.inst.allTracksMappedByPath.values) {
      final sortInfo = trExt.sortInfo;
      if (sortInfo == null) continue;
      final sortTag = sortTagOf(sortInfo);
      if (sortTag == null || sortTag.isEmpty) continue;
      final key = singleKeyOf(trExt);
      if (key != null) sortTags[key] ??= sortTag;
    }
    return sortTags;
  }

  static String? _singleArtistOf(TrackExtended trExt) => trExt.artistsList.length == 1 ? trExt.artistsList[0] : null;
  static String? _singleAlbumArtistOf(TrackExtended trExt) => trExt.albumArtistsList.length == 1 ? trExt.albumArtistsList[0] : null;
  static String? _singleComposerOf(TrackExtended trExt) => trExt.composersList.length == 1 ? trExt.composersList[0] : null;
  static AlbumIdentifierWrapper? _singleAlbumOf(TrackExtended trExt) => trExt.albumsIdentifiersWrappers.length == 1 ? trExt.albumsIdentifiersWrappers[0].modifiedOnly() : null;

  void searchTracks(String text, {bool temp = false}) {
    if (text == '') {
      if (temp) {
        _clearTempResults(MediaType.track);
        _onTempSearchEnded(MediaType.track, null);
      } else {
        final tab = _activeTracksTab;
        tab.textSearchController?.clear();
        final isVideo = tab.isVideoFilter;
        if (isVideo == null) {
          trackSearchList.assignAll(_tracksInfoList.value);
        } else {
          trackSearchList.value = _filterTracksKind(_tracksInfoList.value, isVideo);
        }
        _trackSearchListTab = tab;
      }
      return;
    }
    if (temp) _onTempSearchStarted(MediaType.track, text);
    final isVideo = temp ? _activeTrSearchIsVideo : _activeTracksTab.isVideoFilter;
    final sendPortFuture = _prepareTracksPorts();
    sendRequest(MediaType.track, sendPortFuture, (text: text, temp: temp, isVideo: isVideo));
  }

  static void searchTracksIsolate(TracksSearchParams params) {
    final sendPort = params.sendPort;

    final receivePort = ReceivePort();
    sendPort.send(receivePort.sendPort);

    final searchWrapper = TracksSearchWrapper.init(params);

    StreamSubscription? streamSub;
    streamSub = receivePort.listen((p) {
      if (p == PortsProviderMessages.disposed) {
        receivePort.close();
        streamSub?.cancel();
        return;
      }
      p as SearchRequest;
      final text = p.text;
      final temp = p.temp;
      final isVideo = p.isVideo;

      if (temp) {
        final result = searchWrapper.filterSplitByRelevance(text, isVideo: isVideo);
        sendPort.send((result.relevant, result.lessRelevant, result.bestScore, temp, text, isVideo));
      } else {
        final result = searchWrapper.filter(text, isVideo: isVideo);
        sendPort.send((result, const <Track>[], 0, temp, text, isVideo));
      }
    });

    sendPort.send(PortsProviderMessages.prepared);
  }

  /// null when nothing is filtered out.
  static bool Function(List<Track> albumTracks)? createAlbumFilterTest() {
    final activeAlbumTypes = settings.activeAlbumTypes.value;
    final additionalReleaseTypesFilter = settings.additionalReleaseTypesFilter.value;
    if (additionalReleaseTypesFilter.isEmpty && !activeAlbumTypes.containsValue(false)) return null;
    final hasRequiredTypes = additionalReleaseTypesFilter.containsValue(true);
    return (albumTracks) {
      final releaseTypes = AlbumsFromMaps.releaseTypesOfTracks(albumTracks);
      final albumType = AlbumsFromMaps.albumTypeOf(albumTracks, releaseTypes);
      if (activeAlbumTypes[albumType] == false) return false;
      if (releaseTypes.any((type) => additionalReleaseTypesFilter[type] == false)) return false;
      return !hasRequiredTypes || releaseTypes.any((type) => additionalReleaseTypesFilter[type] == true);
    };
  }

  /// types in the library other than [AlbumType], ex: `live`. filtered ones are always listed so they can be turned off.
  static List<String> getAdditionalReleaseTypes() {
    final releaseTypes = settings.additionalReleaseTypesFilter.value.keys.toSet();
    final splitTexts = <String>{''};
    for (final trExt in Indexer.inst.allTracksMappedByPath.values) {
      final releaseType = trExt.releaseType;
      if (!splitTexts.add(releaseType)) continue;
      for (final type in AlbumsFromMaps.splitReleaseType(releaseType)) {
        if (AlbumsFromMaps.albumTypeOfReleaseType(type) == null) releaseTypes.add(type);
      }
    }
    return releaseTypes.toFixedList()..sort();
  }

  static AlbumType? onlyShownAlbumTypeOf(Map<AlbumType, bool> activeAlbumTypes) {
    AlbumType? onlyShownAlbumType;
    for (final albumType in AlbumType.values) {
      if (activeAlbumTypes[albumType] == false) continue;
      if (onlyShownAlbumType != null) return null;
      onlyShownAlbumType = albumType;
    }
    return onlyShownAlbumType;
  }

  // -- null when not searching
  int? albumsOfOnlyShownTypeTotal;

  static int? _computeAlbumsOfOnlyShownTypeTotal() {
    final onlyShownAlbumType = onlyShownAlbumTypeOf(settings.activeAlbumTypes.value);
    if (onlyShownAlbumType == null) return null;
    final albumFilterTest = createAlbumFilterTest();
    final albums = Indexer.inst.mainMapAlbums.value.values;
    return albumFilterTest == null ? albums.length : albums.where(albumFilterTest).length;
  }

  List<AlbumIdentifierWrapper> _modifyAlbumKeys(Iterable<AlbumIdentifierWrapper> original) {
    final albumFilterTest = createAlbumFilterTest();
    if (albumFilterTest == null) return original.toList();
    return original.where((album) => albumFilterTest(album.getAlbumTracks())).toList();
  }

  void _searchAlbums(String text, {bool temp = false}) {
    if (text == '') {
      if (temp) {
        _clearTempResults(MediaType.album);
        _onTempSearchEnded(MediaType.album, null);
      } else {
        LibraryTab.albums.textSearchController?.clear();
        albumsOfOnlyShownTypeTotal = null;
        albumSearchList.value = _modifyAlbumKeys(Indexer.inst.mainMapAlbums.value.keys);
      }
      return;
    }

    if (temp) _onTempSearchStarted(MediaType.album, text);
    final sendPortFuture = _prepareAlbumsPorts();
    sendRequest(MediaType.album, sendPortFuture, (text: text, temp: temp, isVideo: null));
  }

  void _searchMediaType({required MediaType type, required String text, bool temp = false}) {
    if (text == '') {
      if (temp) {
        _clearTempResults(type);
        _onTempSearchEnded(type, null);
      } else {
        final typeNomalize = type == MediaType.style ? MediaType.genre : type;
        typeNomalize.toLibraryTab().textSearchController?.clear();
        _searchMap[typeNomalize]?.value = _getMediaEntries(type).map((e) => e.key).toList();
      }
      return;
    }

    if (temp) _onTempSearchStarted(type, text);
    final sendPortFuture = _prepareMediaPorts(type);
    sendRequest(type, sendPortFuture, (text: text, temp: temp, isVideo: null));
  }

  void _searchArtists({required MediaType type, required String text, bool temp = false}) {
    if (text == '') {
      if (temp) {
        _clearTempResults(type);
        _onTempSearchEnded(type, null);
      } else {
        LibraryTab.artists.textSearchController?.clear();
        artistSearchList.value = Indexer.inst.getArtistMapFor(type).value.keys.toList();
      }
      return;
    }

    if (temp) _onTempSearchStarted(type, text);
    final sendPortFuture = _prepareArtistsPorts(type);
    sendRequest(type, sendPortFuture, (text: text, temp: temp, isVideo: null));
  }

  void _searchPlaylists(String text, {bool temp = false}) {
    if (text == '') {
      if (temp) {
        _clearTempResults(MediaType.playlist);
        _onTempSearchEnded(MediaType.playlist, null);
      } else {
        LibraryTab.playlists.textSearchController?.clear();
        final allPlaylists = playlistsMap.keys.toList();
        _setPlaylistSearchList(allPlaylists);
      }
      return;
    }

    if (temp) _onTempSearchStarted(MediaType.playlist, text);
    final sendPortFuture = _preparePlaylistPorts();
    sendRequest(MediaType.playlist, sendPortFuture, (text: text, temp: temp, isVideo: null));
  }

  var _playlistSearchListUnfiltered = <String>[];

  void _setPlaylistSearchList(List<String> playlists) {
    _playlistSearchListUnfiltered = playlists;
    final tagsFilter = PlaylistController.inst.tagsFilter;
    playlistSearchList.value = tagsFilter.apply(playlists);
  }

  void refreshPlaylistsTagsFilter() => _setPlaylistSearchList(_playlistSearchListUnfiltered);

  static void _searchPlaylistsIsolate(_SearchPlaylistsParams params) {
    final playlistsMap = params.playlists;
    final translations = params.translations;
    final psf = params.filters;
    final cleanup = params.cleanup;
    final sendPort = params.sendPort;

    final receivePort = ReceivePort();
    sendPort.send(receivePort.sendPort);

    String translatePlName(String n) {
      return n
          .replaceFirst(k_PLAYLIST_NAME_AUTO_GENERATED, translations.autoGenerated)
          .replaceFirst(k_PLAYLIST_NAME_FAV, translations.favourites)
          .replaceFirst(k_PLAYLIST_NAME_HISTORY, translations.history)
          .replaceFirst(k_PLAYLIST_NAME_MOST_PLAYED, translations.mostPlayed);
    }

    final formatDate = DateFormat('yyyyMMdd');

    final sTitle = psf.contains(PlaylistSearchFilter.name);
    final sCreationDate = psf.contains(PlaylistSearchFilter.creationDate);
    final sModifiedDate = psf.contains(PlaylistSearchFilter.modifiedDate);
    final sComment = psf.contains(PlaylistSearchFilter.comment);
    final sMoods = psf.contains(PlaylistSearchFilter.moods);
    final sTags = psf.contains(PlaylistSearchFilter.tags);

    final playlists = playlistsMap.map((plMap) => LocalPlaylist.fromJson(plMap, TrackWithDate.fromJson, SortType.sortListFromJsonList)).toFixedList();
    final searchWrapper = KeysSearchWrapper.init(
      playlists,
      title: (pl) => sTitle ? translatePlName(pl.name) : null,
      extras: (pl) => [
        if (sCreationDate) formatDate.format(DateTime.fromMillisecondsSinceEpoch(pl.creationDate)),
        if (sModifiedDate) formatDate.format(DateTime.fromMillisecondsSinceEpoch(pl.modifiedDate)),
        if (sComment) pl.comment,
        if (sMoods) ...pl.moods,
        if (sTags) ...pl.tags,
      ],
      weights: params.weights,
      cleanup: cleanup,
    );

    StreamSubscription? streamSub;
    streamSub = receivePort.listen((p) {
      if (p == PortsProviderMessages.disposed) {
        receivePort.close();
        streamSub?.cancel();
        return;
      }
      p as SearchRequest;
      final text = p.text;
      if (p.temp) {
        final r = searchWrapper.filterRelevantFirst(text);
        final names = r.results.map((pl) => pl.name).toList();
        sendPort.send((names, r.relevantCount, r.bestScore, true, text));
      } else {
        final results = searchWrapper.filter(text).map((pl) => pl.name).toList();
        sendPort.send((results, results.length, 0, false, text));
      }
    });

    sendPort.send(PortsProviderMessages.prepared);
  }

  Future<void> sortAll() async {
    await Future.delayed(Duration.zero, _sortTracks);
    await Future.delayed(Duration.zero, _sortAlbums);
    await Future.delayed(Duration.zero, () => _sortArtistsCurrent(artistType: settings.activeArtistType.value));
    await Future.delayed(Duration.zero, () => _sortGenresCurrent(genreType: settings.activeGenreType.value));
    await Future.delayed(Duration.zero, _sortLanguages);
    await Future.delayed(Duration.zero, _sortPlaylists);
  }

  /// [reverse] applies on top of [groupSorting], or of the saved sorting when it's null.
  void sortMedia(MediaType media, {SortType? sortBy, SortChain<GroupSortType>? groupSorting, bool? reverse, bool forceSingleSorting = false}) {
    switch (media) {
      case MediaType.track:
        _sortTracks(sortBy: sortBy, reverse: reverse, forceSingleSorting: forceSingleSorting);
        break;
      case MediaType.album:
        _sortAlbums(sorting: groupSorting, reverse: reverse);
        break;
      case MediaType.artist:
      case MediaType.albumArtist:
      case MediaType.composer:
        _sortArtistsCurrent(artistType: settings.activeArtistType.value, sorting: groupSorting, reverse: reverse);
        break;
      case MediaType.genre:
      case MediaType.style:
        _sortGenresCurrent(genreType: settings.activeGenreType.value, sorting: groupSorting, reverse: reverse);
        break;
      case MediaType.language:
        _sortLanguages(sorting: groupSorting, reverse: reverse);
        break;
      case MediaType.playlist:
        _sortPlaylists(sorting: groupSorting, reverse: reverse);
        break;
      case MediaType.mood:
      case MediaType.tag:
        _saveMoodsTagsSorting(media, sorting: groupSorting, reverse: reverse);
        break;
      case MediaType.folder:
      case MediaType.folderMusic:
      case MediaType.folderVideo:
        _sortSubListsTracks(media, sortBy: sortBy, reverse: reverse, forceSingleSorting: forceSingleSorting);
        break;

      default:
        null;
    }
    SearchSortController.inst.refreshPortsIfNecessary();
  }

  void _sortSubListsTracks(MediaType media, {SortType? sortBy, bool? reverse, bool forceSingleSorting = false}) {
    final currentSorting = settings.mediaItemsTrackSorting.value[media] ?? const SortChain<SortType>([]);
    final effectiveReverse = reverse ?? currentSorting.reverse;
    final List<SortEntry<SortType>> entries;
    if (forceSingleSorting) {
      final entry = sortBy == null ? currentSorting.entries.firstOrNull : SortEntry(sortBy);
      entries = [?entry];
    } else {
      entries = sortBy == null || currentSorting.hasType(sortBy) ? currentSorting.entries : [SortEntry(sortBy), ...currentSorting.entries];
    }
    final sorting = SortChain(entries, reverse: effectiveReverse);
    settings.updateMediaItemsTrackSorting(media, sorting, toDefault: forceSingleSorting);
    Indexer.inst.sortMediaTracksSubLists([media]);
  }

  SortChain<GroupSortType> _effectiveGroupSorting(MediaType media, SortChain<GroupSortType>? sorting, bool? reverse) {
    final baseSorting = sorting ?? settings.groupSortingOf(media);
    return reverse == null ? baseSorting : baseSorting.copyWith(reverse: reverse);
  }

  /// Sorts Tracks and Saves automatically to settings
  void _sortTracks({SortType? sortBy, bool? reverse, bool forceSingleSorting = false}) {
    final currentSorting = settings.mediaItemsTrackSorting.value[MediaType.track] ?? const SortChain<SortType>([]);
    final effectiveReverse = reverse ?? currentSorting.reverse;

    if (forceSingleSorting) {
      final entry = sortBy == null ? currentSorting.entries.firstOrNull : SortEntry(sortBy);
      final sorting = SortChain([?entry], reverse: effectiveReverse);
      settings.updateMediaItemsTrackSorting(MediaType.track, sorting, toDefault: true);

      _sortTracksRaw(
        entry: entry,
        reverse: effectiveReverse,
        list: _tracksInfoList.value,
        onDone: (sortType, isReverse) {
          refreshTrackSearchList();
        },
      );
    } else {
      final entries = sortBy == null || currentSorting.hasType(sortBy) ? currentSorting.entries : [SortEntry(sortBy), ...currentSorting.entries];
      final sorting = SortChain(entries, reverse: effectiveReverse);
      settings.updateMediaItemsTrackSorting(MediaType.track, sorting);
      Indexer.inst.sortMediaTracksSubLists([MediaType.track]);
    }

    _tracksInfoList.refresh();
  }

  void sortTracksSearch({SortType? sortBy, bool? reverse}) {
    final isAuto = settings.tracksSortSearchIsAuto.value;
    if (isAuto) {
      // -- already sorted by most relevant
      return;
    }

    sortBy ??= settings.tracksSortSearch.value;
    reverse ??= settings.tracksSortSearchReversed.value;

    _sortTracksRaw(
      entry: SortEntry(sortBy),
      reverse: reverse,
      list: trackSearchTemp.value,
      onDone: (sortType, isReverse) {
        if (!isAuto) {
          if (sortBy != settings.tracksSortSearch.value || reverse != settings.tracksSortSearchReversed.value) {
            settings.transaction(() {
              settings.tracksSortSearch.save(sortType);
              settings.tracksSortSearchReversed.save(isReverse);
            });
          }
        }
        trackSearchTemp.refresh();
      },
    );
  }

  void _sortTracksRaw({
    required SortEntry<SortType>? entry,
    required bool reverse,
    required List<Track> list,
    required void Function(SortType? sortType, bool isReverse) onDone,
  }) {
    final sortBy = entry?.type;
    if (sortBy == SortType.shuffle) {
      list.shuffle();
    } else if (entry != null) {
      final comparable = getTracksSortingComparables(entry.type);
      final sameMediaComparables = _getSameMediaTracksSortingComparables(entry.type);
      if (sameMediaComparables == null) {
        list.sortByPrecomputed(comparable, reverse: reverse != entry.reverse);
      } else {
        final comparables = sameMediaComparables.withLeading(comparable, isLeadingReversed: entry.reverse, reverse: reverse);
        list.sortByChain(comparables);
      }
    }
    onDone(sortBy, reverse);
  }

  SortChainComparables<Track>? _getSameMediaTracksSortingComparables(SortType sort) {
    final media = switch (sort) {
      SortType.album => MediaType.album,
      SortType.albumArtist => MediaType.albumArtist,
      SortType.artistsList => MediaType.artist,
      SortType.genresList => MediaType.genre,
      SortType.stylesList => MediaType.style,
      SortType.title ||
      SortType.year ||
      SortType.dateAdded ||
      SortType.dateModified ||
      SortType.bitrate ||
      SortType.composer ||
      SortType.trackNo ||
      SortType.discNo ||
      SortType.filename ||
      SortType.path ||
      SortType.duration ||
      SortType.sampleRate ||
      SortType.bitDepth ||
      SortType.bpm ||
      SortType.size ||
      SortType.rating ||
      SortType.favourite ||
      SortType.shuffle ||
      SortType.shuffleDaily ||
      SortType.mostPlayed ||
      SortType.latestPlayed ||
      SortType.firstListen ||
      SortType.titleSort ||
      SortType.albumSort ||
      SortType.albumArtistSort ||
      SortType.artistSort ||
      SortType.composerSort => null,
    };
    return media == null ? null : getMediaTracksSortingComparables(media);
  }

  /// Sorts Albums and Saves automatically to settings
  void _sortAlbums({SortChain<GroupSortType>? sorting, bool? reverse}) {
    final effectiveSorting = _effectiveGroupSorting(MediaType.album, sorting, reverse);

    final finalMap = Indexer.inst.mainMapAlbums;
    final albumsList = finalMap.value.entries.toFixedList();

    sortAlbumsListRaw(albumsList, effectiveSorting);

    finalMap.value.assignAllEntries(albumsList);
    finalMap.refresh();

    settings.updateGroupSorting(MediaType.album, effectiveSorting);

    _searchAlbums(LibraryTab.albums.textSearchController?.text ?? '');
  }

  void sortAlbumsListRaw(List<MapEntry<AlbumIdentifierWrapper, List<Track>>> albumsList, SortChain<GroupSortType> sorting) {
    if (sorting.firstType == GroupSortType.shuffle) {
      albumsList.shuffle();
    } else {
      albumsList.sortByChain(_getAlbumsComparables(sorting));
    }
  }

  SortChainComparables<MapEntry<AlbumIdentifierWrapper, List<Track>>> _getAlbumsComparables(SortChain<GroupSortType> sorting) {
    String Function(MapEntry<AlbumIdentifierWrapper, List<Track>> e) encapsulateSortCanIgnorePrefix(
      TrackSearchFilter filter,
      String Function(String text) normalize,
      String Function(MapEntry<AlbumIdentifierWrapper, List<Track>> e) comparable,
    ) {
      final ignoreCommonPrefix = settings.ignoreCommonPrefixForTypes.value;
      if (ignoreCommonPrefix.contains(filter)) {
        final ignorer = createSortKeyPrefixIgnorer(normalize);
        return (e) => ignorer.ignorePrefixes(comparable(e));
      } else {
        return comparable;
      }
    }

    Comparable<dynamic> Function(MapEntry<AlbumIdentifierWrapper, List<Track>>)? comparableOf(GroupSortType s) {
      if (s == GroupSortType.album) {
        final normalize = sortKeyNormalizer;
        final mainFn = encapsulateSortCanIgnorePrefix(TrackSearchFilter.album, normalize, (e) => normalize(e.key.displayAlbumName));
        return (e) => mainFn(e);
      } else if (s == GroupSortType.lastPlayed) {
        final latestPlayedForSource = QueueController.latestPlayedForSourceManager;
        return (e) => -(latestPlayedForSource.latestPlayedTime(QueueSource.album(e.key, null)) ?? 0);
      } else {
        final fn = _getMediaSortingComparable(s, overrideKey: GroupSortType.album, filter: TrackSearchFilter.album);
        if (fn == null) return null;
        return (e) => fn(MapEntry(e.key.displayAlbumName, e.value));
      }
    }

    return SortChainComparables.of(
      sorting,
      comparableOf,
      fallbacks: const [GroupSortType.album, GroupSortType.year, GroupSortType.dateModified],
    );
  }

  /// Sorts Artists and Saves automatically to settings
  void _sortArtistsCurrent({required MediaType artistType, SortChain<GroupSortType>? sorting, bool? reverse}) {
    final baseSorting = _effectiveGroupSorting(artistType, sorting, reverse);
    final effectiveSorting = withArtistsNameSort(artistType, baseSorting);

    final finalMap = Indexer.inst.getArtistMapFor(artistType);
    final artistsList = finalMap.value.entries.toFixedList();

    if (effectiveSorting.firstType == GroupSortType.shuffle) {
      artistsList.shuffle();
    } else {
      artistsList.sortByChain(_getArtistsComparables(artistType, effectiveSorting));
    }

    finalMap.value.assignAllEntries(artistsList);
    finalMap.refresh();

    settings.updateGroupSorting(artistType, effectiveSorting);

    _searchArtists(type: artistType, text: LibraryTab.artists.textSearchController?.text ?? '');
  }

  /// artists, album artists and composers share one sorting, its name and name sort tag entries follow [artistType].
  @visibleForTesting
  static SortChain<GroupSortType> withArtistsNameSort(MediaType artistType, SortChain<GroupSortType> sorting) {
    final nameSort = GroupSortType.artistsNameOf(artistType);
    final nameSortTag = GroupSortType.artistsNameSortTagOf(artistType);

    GroupSortType typeSortOf(GroupSortType type) {
      if (type == GroupSortType.artistsList || type == GroupSortType.albumArtist || type == GroupSortType.composer) return nameSort;
      if (type == GroupSortType.artistSort || type == GroupSortType.albumArtistSort || type == GroupSortType.composerSort) return nameSortTag;
      return type;
    }

    if (sorting.entries.every((e) => typeSortOf(e.type) == e.type)) return sorting;
    final entries = sorting.entries.map((e) {
      final type = typeSortOf(e.type);
      return type == e.type ? e : SortEntry(type, reverse: e.reverse);
    }).toFixedList();
    return sorting.copyWith(entries: entries);
  }

  SortChainComparables<MapEntry<ArtistIdentifier, List<Track>>> _getArtistsComparables(MediaType artistType, SortChain<GroupSortType> sorting) {
    final nameSort = GroupSortType.artistsNameOf(artistType);
    return SortChainComparables.of(
      sorting,
      (sort) => _getArtistsSortingComparable(artistType, sort),
      fallbacks: [nameSort, GroupSortType.year, GroupSortType.dateModified],
    );
  }

  /// Sorts Genres and Saves automatically to settings
  void _sortGenresCurrent({required MediaType genreType, SortChain<GroupSortType>? sorting, bool? reverse}) {
    final baseSorting = _effectiveGroupSorting(genreType, sorting, reverse);
    final effectiveSorting = withGenresNameSort(genreType, baseSorting);

    final finalMap = Indexer.inst.getGenreMapFor(genreType);
    final genresList = finalMap.value.entries.toFixedList();

    if (effectiveSorting.firstType == GroupSortType.shuffle) {
      genresList.shuffle();
    } else {
      genresList.sortByChain(_getGenresComparables(genreType, effectiveSorting));
    }

    finalMap.value.assignAllEntries(genresList);
    finalMap.refresh();

    settings.updateGroupSorting(genreType, effectiveSorting);
    _searchMediaType(type: genreType, text: LibraryTab.genres.textSearchController?.text ?? '');
  }

  /// genres and styles share one sorting, its name entry follows [genreType].
  @visibleForTesting
  static SortChain<GroupSortType> withGenresNameSort(MediaType genreType, SortChain<GroupSortType> sorting) {
    final nameSort = GroupSortType.genresNameOf(genreType);
    final otherNameSort = nameSort == GroupSortType.stylesList ? GroupSortType.genresList : GroupSortType.stylesList;
    if (!sorting.hasType(otherNameSort)) return sorting;
    final entries = sorting.entries.map((e) => e.type == otherNameSort ? SortEntry(nameSort, reverse: e.reverse) : e).toFixedList();
    return sorting.copyWith(entries: entries);
  }

  SortChainComparables<MapEntry<String, List<Track>>> _getGenresComparables(MediaType genreType, SortChain<GroupSortType> sorting) {
    final nameSort = GroupSortType.genresNameOf(genreType);
    return SortChainComparables.of(
      sorting,
      (sort) => _getGenresSortingComparable(genreType, sort),
      fallbacks: [nameSort, GroupSortType.year, GroupSortType.dateModified],
    );
  }

  /// Sorts Languages and Saves automatically to settings
  void _sortLanguages({SortChain<GroupSortType>? sorting, bool? reverse}) {
    final effectiveSorting = _effectiveGroupSorting(MediaType.language, sorting, reverse);

    final finalMap = Indexer.inst.mainMapLanguages;
    final languagesList = finalMap.value.entries.toFixedList();

    if (effectiveSorting.firstType == GroupSortType.shuffle) {
      languagesList.shuffle();
    } else {
      languagesList.sortByChain(_getLanguagesComparables(effectiveSorting));
    }

    finalMap.value.assignAllEntries(languagesList);
    finalMap.refresh();

    settings.updateGroupSorting(MediaType.language, effectiveSorting);
    _searchMediaType(type: MediaType.language, text: LibraryTab.languages.textSearchController?.text ?? '');
  }

  SortChainComparables<MapEntry<String, List<Track>>> _getLanguagesComparables(SortChain<GroupSortType> sorting) {
    return SortChainComparables.of(
      sorting,
      _getLanguagesSortingComparable,
      fallbacks: const [GroupSortType.title, GroupSortType.year, GroupSortType.dateModified],
    );
  }

  /// above this, sorting the whole list again is cheaper than inserting each group.
  static const _kMaxGroupsToInsert = 32;

  /// inserts the few groups [changes] touched in place instead of sorting each list again, the caller refreshes the maps.
  void sortChangedGroups(LibraryGroupChanges changes) {
    _sortChangedGroups(
      media: MediaType.album,
      changes: changes,
      finalMap: Indexer.inst.mainMapAlbums,
      comparablesOf: _getAlbumsComparables,
      sortAll: _sortAlbums,
    );
    final artistType = settings.activeArtistType.value;
    _sortChangedGroups(
      media: artistType,
      changes: changes,
      finalMap: Indexer.inst.getArtistMapFor(artistType),
      comparablesOf: (sorting) => _getArtistsComparables(artistType, sorting),
      sortAll: () => _sortArtistsCurrent(artistType: artistType),
    );
    final genreType = settings.activeGenreType.value;
    _sortChangedGroups(
      media: genreType,
      changes: changes,
      finalMap: Indexer.inst.getGenreMapFor(genreType),
      comparablesOf: (sorting) => _getGenresComparables(genreType, sorting),
      sortAll: () => _sortGenresCurrent(genreType: genreType),
    );
    _sortChangedGroups(
      media: MediaType.language,
      changes: changes,
      finalMap: Indexer.inst.mainMapLanguages,
      comparablesOf: _getLanguagesComparables,
      sortAll: _sortLanguages,
    );
  }

  /// a shuffled list keeps new groups at its end.
  void _sortChangedGroups<K>({
    required MediaType media,
    required LibraryGroupChanges changes,
    required LibraryItemMapRaw<K> finalMap,
    required SortChainComparables<MapEntry<K, List<Track>>> Function(SortChain<GroupSortType> sorting) comparablesOf,
    required void Function() sortAll,
  }) {
    final keys = changes.modifiedKeysOf(media);
    if (keys == null) return;
    if (keys.length > _kMaxGroupsToInsert) {
      sortAll();
      return;
    }

    final sorting = settings.groupSortingOf(media);
    if (sorting.firstType != GroupSortType.shuffle) {
      final map = finalMap.value;
      // -- by list, the case insensitive maps can store a key in another case
      final changedLists = Set<List<Track>>.identity();
      for (final key in keys) {
        final list = map[key];
        if (list != null) changedLists.add(list);
      }
      final allEntries = map.entries.toFixedList();
      final sortedEntries = <MapEntry<K, List<Track>>>[];
      final changedEntries = <MapEntry<K, List<Track>>>[];
      for (final e in allEntries) {
        final entries = changedLists.contains(e.value) ? changedEntries : sortedEntries;
        entries.add(e);
      }
      final comparables = comparablesOf(sorting);
      for (final e in changedEntries) {
        sortedEntries.insertByChain(e, comparables);
      }

      // -- the map rebuild is the slow part
      bool didMove = false;
      for (int i = 0; i < allEntries.length; i++) {
        if (!identical(allEntries[i], sortedEntries[i])) {
          didMove = true;
          break;
        }
      }
      if (didMove) map.assignAllEntries(sortedEntries);
    }

    final searchText = media.toLibraryTab().textSearchController?.text ?? '';
    searchMedia(searchText, media);
  }

  void _saveMoodsTagsSorting(MediaType type, {SortChain<GroupSortType>? sorting, bool? reverse}) {
    final effectiveSorting = _effectiveGroupSorting(type, sorting, reverse);
    settings.updateGroupSorting(type, effectiveSorting);
  }

  void sortMoodsTagsEntries(MediaType type, List<MapEntry<String, List<Track>>> entries) {
    final sorting = settings.groupSortingOf(type);
    if (sorting.firstType == GroupSortType.shuffle) return entries.shuffle();

    final comparables = SortChainComparables.of(
      sorting,
      (sort) => _getMoodsTagsSortingComparable(type, sort),
      fallbacks: const [GroupSortType.title],
    );
    entries.sortByChain(comparables);
  }

  /// Sorts Playlists and Saves automatically to settings
  void _sortPlaylists({SortChain<GroupSortType>? sorting, bool? reverse}) async {
    // -- mainly to avoid resetting custom sort since it wouldn't be loaded yet
    await PlaylistController.inst.waitForPlaylistsLoad;

    var effectiveSorting = _effectiveGroupSorting(MediaType.playlist, sorting, reverse);

    final customIndicesOrder = PlaylistController.inst.customIndicesOrderRx.value;
    if (effectiveSorting.firstType == GroupSortType.custom && customIndicesOrder == null) {
      effectiveSorting = effectiveSorting.withSingle(GroupSortType.title);
    }

    final playlistList = playlistsMap.entries.toFixedList();

    switch (effectiveSorting.firstType) {
      case GroupSortType.shuffle:
        playlistList.shuffle();
      case GroupSortType.custom:
        final indices = <String, int>{};
        int index = 0;
        for (final item in customIndicesOrder!) {
          indices[item] = index;
          index++;
        }
        final fallbackIndex = playlistList.length - 1;
        playlistList.sortByPrecomputed((p) => indices[p.key] ?? fallbackIndex, reverse: effectiveSorting.reverse);
      default:
        final comparables = SortChainComparables.of(effectiveSorting, _getPlaylistSortingComparable);
        playlistList.sortByChain(comparables);
    }

    playlistList.movePinnedFirst();

    playlistsMap.value.assignAllEntries(playlistList);
    playlistsMap.refresh();

    settings.updateGroupSorting(MediaType.playlist, effectiveSorting);

    _searchPlaylists(LibraryTab.playlists.textSearchController?.text ?? '');
  }

  Comparable Function(MapEntry<String, LocalPlaylist> p)? _getPlaylistSortingComparable(GroupSortType sort) {
    switch (sort) {
      case GroupSortType.title:
        final normalize = sortKeyNormalizer;
        return (p) => normalize(p.key.translatePlaylistName());
      case GroupSortType.creationDate:
        return (p) => p.value.creationDate;
      case GroupSortType.modifiedDate:
        return (p) => p.value.modifiedDate;
      case GroupSortType.duration:
        return (p) => p.value.tracks.totalDurationInMS;
      case GroupSortType.numberOfTracks:
        return (p) => -p.value.tracks.length;
      case GroupSortType.playCount:
        final listensCounts = <String, int>{};
        return (p) => -(listensCounts[p.key] ??= p.value.tracks.getTotalListenCountOfUniqueTracks());
      case GroupSortType.firstListen:
        return (p) => p.value.tracks.getFirstListen() ?? DateTime(99999).millisecondsSinceEpoch;
      case GroupSortType.latestPlayed:
        return (p) => -(p.value.tracks.getLatestListen() ?? 0);
      case GroupSortType.lastPlayed:
        return (p) => -(QueueController.latestPlayedForSourceManager.latestPlayedTime(QueueSource.playlist(p.key)) ?? 0);
      case GroupSortType.bpm:
        return (p) => p.value.tracks.getAverageBpm();
      case GroupSortType.shuffleDaily:
        return createDailyShuffleComparable<MapEntry<String, LocalPlaylist>>((p) => p.key);
      case GroupSortType.album ||
          GroupSortType.albumArtist ||
          GroupSortType.year ||
          GroupSortType.artistsList ||
          GroupSortType.genresList ||
          GroupSortType.stylesList ||
          GroupSortType.dateAdded ||
          GroupSortType.dateModified ||
          GroupSortType.composer ||
          GroupSortType.label ||
          GroupSortType.releaseType ||
          GroupSortType.albumsCount ||
          GroupSortType.albumSort ||
          GroupSortType.albumArtistSort ||
          GroupSortType.artistSort ||
          GroupSortType.composerSort ||
          GroupSortType.shuffle ||
          GroupSortType.custom:
        return null;
    }
  }

  static void _searchAlbumsIsolate(
    ({
      List<AlbumIdentifierWrapper> keys,
      Map<AlbumIdentifierWrapper, String> albumSorts,
      Map<AlbumIdentifierWrapper, String> albumArtistSorts,
      KeysSearchWeights weights,
      bool cleanup,
      SendPort sendPort,
    })
    parameters,
  ) {
    final sendPort = parameters.sendPort;
    final albumSorts = parameters.albumSorts;
    final albumArtistSorts = parameters.albumArtistSorts;

    final receivePort = ReceivePort();
    sendPort.send(receivePort.sendPort);

    final searchWrapper = KeysSearchWrapper.init(
      parameters.keys,
      title: (key) => key.displayAlbumName,
      subtitle: (key) => key.albumArtist,
      titleSort: (key) => albumSorts[key],
      subtitleSort: (key) => albumArtistSorts[key],
      weights: parameters.weights,
      cleanup: parameters.cleanup,
    );

    _answerKeysSearches(searchWrapper, receivePort, sendPort);
  }

  static void _searchArtistsIsolate(({List<ArtistIdentifier> artists, Map<String, String> sortTags, KeysSearchWeights weights, bool cleanup, SendPort sendPort}) parameters) {
    final sendPort = parameters.sendPort;
    final sortTags = parameters.sortTags;

    final receivePort = ReceivePort();
    sendPort.send(receivePort.sendPort);

    final searchWrapper = KeysSearchWrapper.init(
      parameters.artists,
      title: (artist) => artist.name,
      titleSort: (artist) => sortTags[artist.name],
      titleAliases: (artist) => artist.aliases,
      weights: parameters.weights,
      cleanup: parameters.cleanup,
    );
    _answerKeysSearches(searchWrapper, receivePort, sendPort);
  }

  static void _generalSearchIsolate(({List<String> keys, KeysSearchWeights weights, bool cleanup, bool keyIsPath, SendPort sendPort}) parameters) {
    final keyIsPath = parameters.keyIsPath;
    final sendPort = parameters.sendPort;

    final receivePort = ReceivePort();
    sendPort.send(receivePort.sendPort);

    final searchWrapper = KeysSearchWrapper.init(
      parameters.keys,
      title: (key) => keyIsPath ? Folder.explicit(key).folderNameRaw : key,
      weights: parameters.weights,
      cleanup: parameters.cleanup,
    );

    _answerKeysSearches(searchWrapper, receivePort, sendPort);
  }

  static void _answerKeysSearches<K>(KeysSearchWrapper<K> searchWrapper, ReceivePort receivePort, SendPort sendPort) {
    StreamSubscription? streamSub;
    streamSub = receivePort.listen((p) {
      if (p == PortsProviderMessages.disposed) {
        receivePort.close();
        streamSub?.cancel();
        return;
      }
      p as SearchRequest;
      final text = p.text;
      if (p.temp) {
        final r = searchWrapper.filterRelevantFirst(text);
        sendPort.send((r.results, r.relevantCount, r.bestScore, true, text));
      } else {
        final results = searchWrapper.filter(text);
        sendPort.send((results, results.length, 0, false, text));
      }
    });

    sendPort.send(PortsProviderMessages.prepared);
  }

  KeysSearchWrapper<MapEntry<String, List<Track>>> createMoodsTagsSearchWrapper(List<MapEntry<String, List<Track>>> entries) {
    final entriesTracks = entries.map((e) => e.value).toFixedList();
    final weights = _keysSearchWeightsOf(entriesTracks);
    return KeysSearchWrapper.init(entries, title: (e) => e.key, weights: weights, cleanup: _shouldCleanup);
  }

  bool get _shouldCleanup => settings.enableSearchCleanup.value;
}

extension _FolderMapExt<T extends Track> on RxMap<Folder, List<T>> {
  Iterable<MapEntry<String, List<Track>>> toPathsEntries() {
    return value.entries.map((e) => MapEntry(e.key.path, e.value));
  }
}

typedef _SearchPlaylistsParams = ({
  List<Map<String, dynamic>> playlists,
  ({String autoGenerated, String favourites, String history, String mostPlayed}) translations,
  List<PlaylistSearchFilter> filters,
  KeysSearchWeights weights,
  bool cleanup,
  SendPort sendPort,
});
