// ignore_for_file: constant_identifier_names

import 'dart:convert';
import 'dart:io';

import 'package:modern_titlebar_buttons/modern_titlebar_buttons.dart' as mtb;

import 'package:namida/class/queue.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/platform/base.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';

export 'package:basic_audio_handler/basic_audio_handler.dart' show PlayerRepeatMode, InterruptionType, InterruptionAction;
export 'package:history_manager/history_manager.dart' show TrackSource;

enum SortType {
  title,
  album,
  albumArtist,
  year,
  artistsList,
  genresList,
  stylesList,
  dateAdded,
  dateModified,
  bitrate,
  composer,
  trackNo,
  discNo,
  filename,
  path,
  duration,
  sampleRate,
  bitDepth,
  bpm,
  size,
  rating,
  favourite,
  shuffle,
  shuffleDaily,
  mostPlayed,
  latestPlayed,
  firstListen,
  titleSort,
  albumSort,
  albumArtistSort,
  artistSort,
  composerSort,
  ;

  bool get requiresHistory => this == SortType.mostPlayed || this == SortType.latestPlayed || this == SortType.firstListen;

  static List<SortType> forTracks() => [
    SortType.title,
    SortType.album,
    SortType.artistsList,
    SortType.albumArtist,
    SortType.composer,
    SortType.genresList,
    SortType.stylesList,
    SortType.year,
    SortType.dateAdded,
    SortType.dateModified,
    SortType.bitrate,
    SortType.trackNo,
    SortType.discNo,
    SortType.filename,
    SortType.path,
    SortType.duration,
    SortType.sampleRate,
    SortType.bitDepth,
    SortType.bpm,
    SortType.size,
    SortType.rating,
    SortType.favourite,
    SortType.latestPlayed,
    SortType.mostPlayed,
    SortType.firstListen,
    SortType.titleSort,
    SortType.albumSort,
    SortType.albumArtistSort,
    SortType.artistSort,
    SortType.composerSort,
    SortType.shuffle,
    SortType.shuffleDaily,
  ];

  static List<SortEntry<SortType>> sortListFromJsonList(dynamic value) => SortEntry.listFromJson(value, SortType.values);

  static dynamic sortsToJson(List<SortEntry<SortType>> items) => SortEntry.listToJson(items);
}

enum GroupSortType {
  title,
  album,
  albumArtist(isArtistLevel: true),
  year,
  artistsList(isArtistLevel: true),
  genresList,
  stylesList,
  dateAdded,
  dateModified,
  composer,
  label,
  releaseType,
  bpm,
  duration,
  numberOfTracks,
  playCount,
  latestPlayed,
  lastPlayed,
  firstListen,
  albumsCount,
  creationDate,
  modifiedDate,
  albumSort,
  albumArtistSort(isArtistLevel: true),
  artistSort(isArtistLevel: true),
  composerSort,
  shuffle,
  shuffleDaily,
  custom,
  ;

  final bool isArtistLevel;

  const GroupSortType({this.isArtistLevel = false});

  bool get requiresHistory => this == GroupSortType.playCount || this == GroupSortType.latestPlayed || this == GroupSortType.firstListen;

  static List<GroupSortType> forAlbums() => [
    GroupSortType.album,
    GroupSortType.albumArtist,
    GroupSortType.year,
    GroupSortType.duration,
    GroupSortType.numberOfTracks,
    GroupSortType.lastPlayed,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.dateAdded,
    GroupSortType.dateModified,
    GroupSortType.artistsList,
    GroupSortType.composer,
    GroupSortType.genresList,
    GroupSortType.stylesList,
    GroupSortType.label,
    GroupSortType.releaseType,
    GroupSortType.bpm,
    GroupSortType.albumSort,
    GroupSortType.albumArtistSort,
    GroupSortType.artistSort,
    GroupSortType.composerSort,
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
  ];

  static GroupSortType artistsNameOf(MediaType artistType) => switch (artistType) {
    MediaType.albumArtist => GroupSortType.albumArtist,
    MediaType.composer => GroupSortType.composer,
    _ => GroupSortType.artistsList,
  };

  static GroupSortType artistsNameSortTagOf(MediaType artistType) => switch (artistType) {
    MediaType.albumArtist => GroupSortType.albumArtistSort,
    MediaType.composer => GroupSortType.composerSort,
    _ => GroupSortType.artistSort,
  };

  static List<GroupSortType> forArtists(MediaType artistType) => [
    artistsNameOf(artistType),
    GroupSortType.duration,
    GroupSortType.numberOfTracks,
    GroupSortType.albumsCount,
    GroupSortType.lastPlayed,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.genresList,
    GroupSortType.stylesList,
    GroupSortType.album,
    GroupSortType.year,
    GroupSortType.dateAdded,
    GroupSortType.dateModified,
    GroupSortType.bpm,
    GroupSortType.albumSort,
    artistsNameSortTagOf(artistType),
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
  ];

  /// the name sort of the genres page, which shows genres or styles.
  static GroupSortType genresNameOf(MediaType genreType) => genreType == MediaType.style ? GroupSortType.stylesList : GroupSortType.genresList;

  static List<GroupSortType> forGenres(MediaType genreType) => [
    genresNameOf(genreType),
    GroupSortType.duration,
    GroupSortType.numberOfTracks,
    GroupSortType.lastPlayed,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.year,
    GroupSortType.artistsList,
    GroupSortType.album,
    GroupSortType.albumArtist,
    GroupSortType.dateAdded,
    GroupSortType.dateModified,
    GroupSortType.composer,
    GroupSortType.bpm,
    GroupSortType.albumSort,
    GroupSortType.albumArtistSort,
    GroupSortType.artistSort,
    GroupSortType.composerSort,
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
  ];

  static List<GroupSortType> forMoodsTags() => [
    GroupSortType.title,
    GroupSortType.numberOfTracks,
    GroupSortType.duration,
    GroupSortType.lastPlayed,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.year,
    GroupSortType.dateAdded,
    GroupSortType.dateModified,
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
  ];

  static List<GroupSortType> forLanguages() => [
    GroupSortType.title,
    GroupSortType.duration,
    GroupSortType.numberOfTracks,
    GroupSortType.lastPlayed,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.year,
    GroupSortType.artistsList,
    GroupSortType.album,
    GroupSortType.albumArtist,
    GroupSortType.dateAdded,
    GroupSortType.dateModified,
    GroupSortType.composer,
    GroupSortType.bpm,
    GroupSortType.albumSort,
    GroupSortType.albumArtistSort,
    GroupSortType.artistSort,
    GroupSortType.composerSort,
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
  ];

  static List<GroupSortType> forPlaylists() => [
    GroupSortType.title,
    GroupSortType.creationDate,
    GroupSortType.modifiedDate,
    GroupSortType.duration,
    GroupSortType.numberOfTracks,
    GroupSortType.lastPlayed,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.bpm,
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
    GroupSortType.custom,
  ];

  static Iterable<GroupSortType> forYTPlaylists() => [
    GroupSortType.title,
    GroupSortType.creationDate,
    GroupSortType.modifiedDate,
    GroupSortType.numberOfTracks,
    GroupSortType.playCount,
    GroupSortType.firstListen,
    GroupSortType.latestPlayed,
    GroupSortType.lastPlayed,
    GroupSortType.shuffle,
    GroupSortType.shuffleDaily,
    GroupSortType.custom,
  ];
}

enum TrackTilePosition {
  row1Item1,
  row1Item2,
  row1Item3,
  row2Item1,
  row2Item2,
  row2Item3,
  row3Item1,
  row3Item2,
  row3Item3,
  rightItem1,
  rightItem2,
  rightItem3,
}

enum TrackTileItem {
  none,
  title,
  album,
  artists,
  albumArtist,
  genres,
  styles,
  languages,
  composer,
  trackNumber,
  discNumber,
  duration,
  year,
  size,
  dateAdded,
  dateModified,
  dateModifiedDate,
  dateModifiedClock,
  path,
  folder,
  fileName,
  fileNameWOExt,
  extension,
  comment,
  bitrate,
  sampleRate,
  bitDepth,
  lossless,
  bpm,
  format,
  channels,
  rating,
  tags,
  moods,
  listenCount,
  latestListenDate,
  firstListenDate,
  titleSort,
  albumSort,
  artistSort,
  albumArtistSort,
  composerSort,
}

enum TrackSearchFilter {
  filename,
  folder,
  title,
  album,
  artist,
  albumartist,
  genre,
  style,
  language,
  composer,
  comment,
  description(canAffectPerformance: true),
  year,
  moods,
  tags,
  lyrics(canAffectPerformance: true),
  ;

  final bool canAffectPerformance;

  const TrackSearchFilter({this.canAffectPerformance = false});
}

enum PlaylistSearchFilter {
  name,
  creationDate,
  modifiedDate,
  moods,
  tags,
  comment,
}

enum LibraryTab {
  home,
  albums,
  tracks,
  tracksMusic,
  tracksVideos,
  artists,
  genres,
  playlists,
  smartPlaylists,
  folders,
  foldersMusic,
  foldersVideos,
  search,
  youtube(hasSectionsMenu: true),
  ytHome(isInDrawerOnlyWhenActive: true),
  ytMusic(isInDrawerOnlyWhenActive: true),
  ytNotifications(isInDrawerOnlyWhenActive: true),
  ytChannels(isInDrawerOnlyWhenActive: true),
  ytPlaylists(isInDrawerOnlyWhenActive: true),
  ytDownloads(isInDrawerOnlyWhenActive: true),
  queues,
  currentQueue,
  favourites,
  history,
  mostPlayed,
  moods,
  tags,
  rating,
  languages,
  stats,
  party;

  final bool isInDrawerOnlyWhenActive;
  final bool hasSectionsMenu;

  const LibraryTab({this.isInDrawerOnlyWhenActive = false, this.hasSectionsMenu = false});

  LibraryTab get group => switch (this) {
    LibraryTab.tracksMusic || LibraryTab.tracksVideos => LibraryTab.tracks,
    LibraryTab.foldersMusic || LibraryTab.foldersVideos => LibraryTab.folders,
    _ => this,
  };

  bool get isGroupHead => group == this;

  List<LibraryTab> get groupVariants => switch (group) {
    LibraryTab.tracks => const [LibraryTab.tracks, LibraryTab.tracksMusic, LibraryTab.tracksVideos],
    LibraryTab.folders => const [LibraryTab.folders, LibraryTab.foldersMusic, LibraryTab.foldersVideos],
    _ => const [],
  };

  bool? get isVideoFilter => switch (this) {
    LibraryTab.tracksMusic || LibraryTab.foldersMusic => false,
    LibraryTab.tracksVideos || LibraryTab.foldersVideos => true,
    _ => null,
  };
}

enum TrackPlayMode {
  selectedTrack(gentlePlay: true),
  searchResults(shouldBeIndex0: false),
  trackAlbum,
  trackArtist,
  trackGenre,
  trackStyle,
  ;

  final bool shouldBeIndex0;
  final bool gentlePlay;
  const TrackPlayMode({this.shouldBeIndex0 = true, this.gentlePlay = false});
}

enum QueueSourceEnum {
  allTracksAll(false, supportResuming: true),
  allTracks(false, supportResuming: true),
  album(false, supportResuming: true, lastPlayedSortMedia: MediaType.album),
  artist(false, supportResuming: true, lastPlayedSortMedia: MediaType.artist),
  albumArtist(false, supportResuming: true, lastPlayedSortMedia: MediaType.albumArtist),
  composer(false, supportResuming: true, lastPlayedSortMedia: MediaType.composer),
  genre(false, supportResuming: true, lastPlayedSortMedia: MediaType.genre),
  style(false, supportResuming: true, lastPlayedSortMedia: MediaType.style),
  language(false, supportResuming: true, lastPlayedSortMedia: MediaType.language),
  playlist(true, supportResuming: true, lastPlayedSortMedia: MediaType.playlist),
  folder(false),
  folderMusic(false),
  folderVideos(false),
  search(false),
  queuePage(true, supportResuming: true),
  playerQueue(true),
  mostPlayed(false),
  history(true),
  favourites(false, supportResuming: true),
  selectedTracks(false),
  externalFile(false),
  homePageItem(false),
  recentlyAdded(false),
  smartPlaylist(false),
  moods(false),
  tags(false),
  rating(false),
  playlistTags(false, supportResuming: true),

  others(true),
  ;

  final bool canHaveDuplicates;
  final bool supportResuming;
  final MediaType? lastPlayedSortMedia;
  const QueueSourceEnum(this.canHaveDuplicates, {this.supportResuming = false, this.lastPlayedSortMedia});

  bool get hasLastPlayedSort => lastPlayedSortMedia != null;
}

enum QueueSourceYoutubeIDEnum {
  // -- must have different name from QueueSourceEnum
  // -- so that name matching works properly (workaround but sheshh)

  ytChannel(true),
  ytPlaylist(true, supportResuming: true, hasLastPlayedSort: true),
  ytSearch(false),
  ytPlayerQueue(true),
  ytMostPlayed(false),
  ytHistory(true),
  ytHistoryFiltered(false),
  ytFavourites(false, supportResuming: true),
  ytExternalLink(true),
  ytHomeFeed(false),
  ytHomePageItem(false),
  ytHashtag(false),
  ytMusic(false),
  ytNotificationsHosted(false),
  ytRelatedVideos(false),
  ytHistoryFilteredHosted(false),
  ytSearchHosted(false),
  ytChannelHosted(false),
  ytHistoryHosted(true),
  ytPlaylistHosted(true),

  ytDownloadTask(false),
  ytVideoEndCard(false),
  ytVideoDescription(false),
  ;

  final bool canHaveDuplicates;
  final bool supportResuming;
  final bool hasLastPlayedSort;
  const QueueSourceYoutubeIDEnum(this.canHaveDuplicates, {this.supportResuming = false, this.hasLastPlayedSort = false});
}

sealed class QueueSourceBase<E extends Enum> {
  final E s;
  bool get canHaveDuplicates;
  bool get supportResuming;

  /// sources with a last played sort keep tracking even when [resumingEnabled] is off.
  bool get tracksLatestPlayed;
  String toText();

  /// disabling it hides the resume fab, the highlighted item & stops tracking the latest played per source,
  /// except for sources that have a last played sort.
  static bool get resumingEnabled => settings.resumeUIEnabled.value;

  final String? title;
  const QueueSourceBase._(this.s, {required this.title});

  dynamic toJson();
  String toDbKey() => jsonEncode(toJson());
}

class QueueSource extends QueueSourceBase<QueueSourceEnum> {
  @override
  bool get canHaveDuplicates => s.canHaveDuplicates;
  @override
  bool get supportResuming => s.supportResuming && QueueSourceBase.resumingEnabled;
  @override
  bool get tracksLatestPlayed => s.supportResuming && (s.hasLastPlayedSort || QueueSourceBase.resumingEnabled);
  @override
  String toText() => s.toText();

  final AlbumIdentifierWrapper? albumIdentifier;
  final ArtistIdentifier? artistIdentifier;

  const QueueSource._(super.s, {super.title, this.albumIdentifier, this.artistIdentifier}) : super._();

  static const allTracksAll = QueueSource._(QueueSourceEnum.allTracksAll);
  static const allTracks = QueueSource._(QueueSourceEnum.allTracks);
  static QueueSource album(AlbumIdentifierWrapper? identifier, String? name) =>
      QueueSource._(QueueSourceEnum.album, title: identifier?.displayAlbumName ?? name, albumIdentifier: identifier);
  static QueueSource Function(ArtistIdentifier artist) artistFor(MediaType type) => switch (type) {
    MediaType.albumArtist => albumArtist,
    MediaType.composer => composer,
    _ => artist,
  };
  static QueueSource Function(String name) genreFor(MediaType type) => switch (type) {
    MediaType.style => style,
    MediaType.language => language,
    _ => genre,
  };
  static QueueSource artist(ArtistIdentifier? artist) => QueueSource._(QueueSourceEnum.artist, title: artist?.name, artistIdentifier: artist);
  static QueueSource albumArtist(ArtistIdentifier? artist) => QueueSource._(QueueSourceEnum.albumArtist, title: artist?.name, artistIdentifier: artist);
  static QueueSource composer(ArtistIdentifier? artist) => QueueSource._(QueueSourceEnum.composer, title: artist?.name, artistIdentifier: artist);
  static QueueSource genre(String? name) => QueueSource._(QueueSourceEnum.genre, title: name);
  static QueueSource style(String? name) => QueueSource._(QueueSourceEnum.style, title: name);
  static QueueSource language(String? name) => QueueSource._(QueueSourceEnum.language, title: name);
  static QueueSource playlist(String? name) => QueueSource._(QueueSourceEnum.playlist, title: name);
  static QueueSource folder(String? name) => QueueSource._(QueueSourceEnum.folder, title: name);
  static QueueSource folderMusic(String? name) => QueueSource._(QueueSourceEnum.folderMusic, title: name);
  static QueueSource folderVideos(String? name) => QueueSource._(QueueSourceEnum.folderVideos, title: name);
  static const search = QueueSource._(QueueSourceEnum.search, title: null);
  static QueueSource queuePage(Queue? queue) => queuePageByName(queue?.getKey());
  static QueueSource queuePageByName(String? name) => QueueSource._(QueueSourceEnum.queuePage, title: name);
  static const playerQueue = QueueSource._(QueueSourceEnum.playerQueue);
  static const mostPlayed = QueueSource._(QueueSourceEnum.mostPlayed);
  static const history = QueueSource._(QueueSourceEnum.history);
  static const favourites = QueueSource._(QueueSourceEnum.favourites);
  static const selectedTracks = QueueSource._(QueueSourceEnum.selectedTracks);
  static const externalFile = QueueSource._(QueueSourceEnum.externalFile);
  static const homePageItem = QueueSource._(QueueSourceEnum.homePageItem);
  static const recentlyAdded = QueueSource._(QueueSourceEnum.recentlyAdded);
  static QueueSource smartPlaylist(String? key) => QueueSource._(QueueSourceEnum.smartPlaylist, title: key);
  static QueueSource moods(String? name) => QueueSource._(QueueSourceEnum.moods, title: name);
  static QueueSource tags(String? name) => QueueSource._(QueueSourceEnum.tags, title: name);
  static QueueSource rating(String? name) => QueueSource._(QueueSourceEnum.rating, title: name);
  static QueueSource playlistTags(String? name) => QueueSource._(QueueSourceEnum.playlistTags, title: name);

  static QueueSource others(String? name) => QueueSource._(QueueSourceEnum.others, title: name);

  static QueueSource? fromJson(dynamic value) {
    String? sourceString;
    String? title;
    AlbumIdentifierWrapper? albumIdentifier;
    String? artistMbId;
    if (value is Map) {
      sourceString = value['s'];
      title = value['t'];
      artistMbId = value['mbId'];
      final albumIdentifierMap = value['a'];
      if (albumIdentifierMap is Map) albumIdentifier = AlbumIdentifierWrapper.fromMap(albumIdentifierMap.cast());
    } else if (value is String) {
      sourceString = value;
    }

    if (sourceString != null) {
      final v = QueueSourceEnum.values.getEnum(sourceString);
      if (v != null) {
        final isArtist = v == QueueSourceEnum.artist || v == QueueSourceEnum.albumArtist || v == QueueSourceEnum.composer;
        final artistIdentifier = isArtist && title != null ? ArtistIdentifier(title, mbId: artistMbId) : null;
        return QueueSource._(v, title: title, albumIdentifier: albumIdentifier, artistIdentifier: artistIdentifier);
      }
    }

    return null;
  }

  @override
  dynamic toJson() {
    final albumIdentifier = this.albumIdentifier;
    if (title == null && albumIdentifier == null) {
      return s.name;
    }
    return {
      't': title,
      's': s.name,
      if (albumIdentifier != null) 'a': albumIdentifier.toMap(),
      'mbId': ?artistIdentifier?.mbId,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! QueueSource || other.s != s || other.albumIdentifier != albumIdentifier) return false;
    // -- the name of an artist with an id can change
    return artistIdentifier == null ? other.title == title : other.artistIdentifier == artistIdentifier;
  }

  @override
  int get hashCode => s.hashCode ^ (artistIdentifier ?? title).hashCode ^ albumIdentifier.hashCode;

  @override
  String toString() => 'QueueSource(s: $s, title: $title, albumIdentifier: $albumIdentifier)';
}

class QueueSourceYoutubeID extends QueueSourceBase<QueueSourceYoutubeIDEnum> {
  @override
  bool get canHaveDuplicates => s.canHaveDuplicates;
  @override
  bool get supportResuming => s.supportResuming && QueueSourceBase.resumingEnabled;
  @override
  bool get tracksLatestPlayed => s.supportResuming && (s.hasLastPlayedSort || QueueSourceBase.resumingEnabled);
  @override
  String toText() => s.toText();

  const QueueSourceYoutubeID._(super.s, {super.title}) : super._();

  static QueueSourceYoutubeID ytChannel(String? name) => QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytChannel, title: name);
  static QueueSourceYoutubeID ytPlaylist(String? name) => QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytPlaylist, title: name);
  static const ytSearch = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytSearch);
  static const ytPlayerQueue = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytPlayerQueue);
  static const ytMostPlayed = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytMostPlayed);
  static const ytHistory = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHistory);
  static const ytHistoryFiltered = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHistoryFiltered);
  static const ytFavourites = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytFavourites);
  static const ytExternalLink = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytExternalLink);
  static const ytHomeFeed = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHomeFeed);
  static const ytHomePageItem = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHomePageItem);
  static QueueSourceYoutubeID ytHashtag(String? hashtag) => QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHashtag, title: hashtag);
  static QueueSourceYoutubeID ytMusic(String? shelfTitle) => QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytMusic, title: shelfTitle);
  static const ytNotificationsHosted = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytNotificationsHosted);
  static const ytRelatedVideos = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytRelatedVideos);
  static const ytHistoryFilteredHosted = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHistoryFilteredHosted);
  static const ytSearchHosted = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytSearchHosted);
  static const ytChannelHosted = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytChannelHosted);
  static const ytHistoryHosted = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytHistoryHosted);
  static const ytPlaylistHosted = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytPlaylistHosted);

  static const ytDownloadTask = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytDownloadTask);
  static const ytVideoEndCard = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytVideoEndCard);
  static const ytVideoDescription = QueueSourceYoutubeID._(QueueSourceYoutubeIDEnum.ytVideoDescription);

  static QueueSourceYoutubeID? fromJson(dynamic value) {
    String? sourceString;
    String? title;
    if (value is Map) {
      sourceString = value['s'];
      title = value['t'];
    } else if (value is String) {
      sourceString = value;
    }

    if (sourceString != null) {
      final v = QueueSourceYoutubeIDEnum.values.getEnum(sourceString);
      if (v != null) {
        return QueueSourceYoutubeID._(v, title: title);
      }
    }

    return null;
  }

  @override
  dynamic toJson() {
    if (title == null) {
      return s.name;
    }
    return {
      't': title,
      's': s.name,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is QueueSourceYoutubeID && other.s == s && other.title == title;
  }

  @override
  int get hashCode => s.hashCode ^ title.hashCode;

  @override
  String toString() => 'QueueSourceYoutubeID(s: $s, title: $title)';
}

enum TagField {
  title(TagFieldMultiEdit.always),
  artist(TagFieldMultiEdit.always),
  album(TagFieldMultiEdit.always),
  albumArtist(TagFieldMultiEdit.always),
  composer(TagFieldMultiEdit.always),
  genre(TagFieldMultiEdit.always),
  style(TagFieldMultiEdit.always),
  mood(TagFieldMultiEdit.hidden), // -- edited by TrackStatsEditSections
  year(TagFieldMultiEdit.always, isNumeric: true),
  trackNumber(TagFieldMultiEdit.hidden, isNumeric: true),
  discNumber(TagFieldMultiEdit.always, isNumeric: true),
  comment(TagFieldMultiEdit.always),
  description(TagFieldMultiEdit.always),
  synopsis(TagFieldMultiEdit.always),
  lyrics(TagFieldMultiEdit.hidden),
  language(TagFieldMultiEdit.whenHasValues),
  remixer(TagFieldMultiEdit.whenHasValues),
  trackTotal(TagFieldMultiEdit.always, isNumeric: true),
  discTotal(TagFieldMultiEdit.always, isNumeric: true),
  discSubtitle(TagFieldMultiEdit.always),
  lyricist(TagFieldMultiEdit.whenHasValues),
  recordLabel(TagFieldMultiEdit.whenHasValues),
  releaseType(TagFieldMultiEdit.whenHasValues),
  mbArtistId(TagFieldMultiEdit.whenHasValues),
  mbAlbumArtistId(TagFieldMultiEdit.whenHasValues),
  country(TagFieldMultiEdit.whenHasValues),
  bpm(TagFieldMultiEdit.whenHasValues, isNumeric: true),
  musicalKey(TagFieldMultiEdit.whenHasValues),
  rating(TagFieldMultiEdit.hidden, isNumeric: true), // -- edited by TrackStatsEditSections
  tags(TagFieldMultiEdit.hidden), // -- edited by TrackStatsEditSections
  explicit(TagFieldMultiEdit.whenHasValues, isNumeric: true),

  titleSort(TagFieldMultiEdit.whenHasValues),
  albumSort(TagFieldMultiEdit.whenHasValues),
  albumArtistSort(TagFieldMultiEdit.whenHasValues),
  artistSort(TagFieldMultiEdit.whenHasValues),
  composerSort(TagFieldMultiEdit.whenHasValues),
  ;

  final TagFieldMultiEdit multiEdit;
  final bool isNumeric;

  const TagField(this.multiEdit, {this.isNumeric = false});
}

enum TagFieldMultiEdit {
  always,
  whenHasValues,
  hidden,
}

/// the `ITUNESADVISORY` tag, `rtng` atom in mp4.
enum ExplicitStatus {
  explicit,
  clean,
  ;

  bool isExplicit() => switch (this) {
    ExplicitStatus.explicit => true,
    ExplicitStatus.clean => false,
  };

  /// `4` is an old explicit value some taggers still write.
  static ExplicitStatus? fromTagValue(String? value) => switch (value?.trim()) {
    '1' || '4' => ExplicitStatus.explicit,
    '2' => ExplicitStatus.clean,
    _ => null,
  };

  /// OpenSubsonic `explicitStatus`.
  static ExplicitStatus? fromOpenSubsonic(String? value) => switch (value) {
    'explicit' => ExplicitStatus.explicit,
    'clean' => ExplicitStatus.clean,
    _ => null,
  };

  String toTagValue() => switch (this) {
    ExplicitStatus.explicit => '1',
    ExplicitStatus.clean => '2',
  };
}

enum WakelockMode {
  none,
  expanded,
  expandedAndVideo,
}

enum CrossfadeMode {
  standard,
  smart,
  beatMatched,
}

enum RouteType {
  // ----- Pages -----
  PAGE_Home,
  PAGE_allTracks,
  PAGE_allTracks_music,
  PAGE_allTracks_videos,
  PAGE_albums,
  PAGE_artists,
  PAGE_genres,
  PAGE_playlists,
  PAGE_folders,
  PAGE_folders_music,
  PAGE_folders_videos,
  PAGE_queue,
  PAGE_currentQueue,
  PAGE_widePlayer,
  PAGE_smartPlaylists,
  PAGE_discover,
  PAGE_artistsMap(isDrawerEdgeSwipeOnly: true),
  PAGE_memoryMap,
  PAGE_moods,
  PAGE_tags,
  PAGE_languages,
  PAGE_rating,
  PAGE_stats,
  PAGE_yourYear,
  PAGE_about(isOpenableFromSettings: true),
  PAGE_Sync(isOpenableFromSettings: true, isSettingsSubpage: true),
  PAGE_party(isOpenableFromSettings: true),

  // ----- Subpages -----
  SUBPAGE_recentlyAddedTracks,
  SUBPAGE_smartPlaylistTracks,
  SUBPAGE_moodsTracks,
  SUBPAGE_tagsTracks,
  SUBPAGE_ratingTracks,
  SUBPAGE_albumTracks,
  SUBPAGE_artistTracks,
  SUBPAGE_albumArtistTracks,
  SUBPAGE_composerTracks,
  SUBPAGE_genreTracks,
  SUBPAGE_styleTracks,
  SUBPAGE_languageTracks,
  SUBPAGE_playlistTracks,
  SUBPAGE_favPlaylistTracks,
  SUBPAGE_historyTracks,
  SUBPAGE_mostPlayedTracks,
  SUBPAGE_queueTracks,
  SUBPAGE_INDEXER_UPDATE_MISSING_TRACKS(isOpenableFromSettings: true),
  SUBPAGE_INDEXER_DUPLICATE_TRACKS(isOpenableFromSettings: true),
  SUBPAGE_INDEXER_FILTERED_TRACKS(isOpenableFromSettings: true),
  SUBPAGE_INDEXER_NOMEDIA_FOLDERS(isOpenableFromSettings: true),

  // ----- Subpages -----
  SETTINGS_page(isOpenableFromSettings: true),
  SETTINGS_subpage(isOpenableFromSettings: true, isSettingsSubpage: true),

  // ----- Search Results -----
  SEARCH_albumResults,
  SEARCH_artistResults,
  SEARCH_albumCustomResults,

  // ----- Youtube -----
  YOUTUBE_HOME_LOCAL,
  YOUTUBE_HOME,
  YOUTUBE_HOME_SECTION,
  YOUTUBE_PLAYLISTS,
  YOUTUBE_PLAYLIST_SUBPAGE,
  YOUTUBE_PLAYLIST_DOWNLOAD_SUBPAGE,
  YOUTUBE_PLAYLIST_SUBPAGE_HOSTED,
  YOUTUBE_LIKED_SUBPAGE,
  YOUTUBE_HISTORY_SUBPAGE,
  YOUTUBE_MOST_PLAYED_SUBPAGE,
  YOUTUBE_CHANNEL_SUBPAGE,
  YOUTUBE_HASHTAG_SUBPAGE,
  YOUTUBE_MUSIC_BROWSE_SUBPAGE,
  YOUTUBE_USER_CHANNELS_PAGE_HOSTED,

  YOUTUBE_USER_MANAGE_ACCOUNT_SUBPAGE(isOpenableFromSettings: true),
  YOUTUBE_USER_MANAGE_SUBSCRIPTION_SUBPAGE(isOpenableFromSettings: true),

  YOUTUBE_HISTORY_HOSTED_SUBPAGE,
  YOUTUBE_NOTIFICATION_COMMENTS_SUBPAGE,
  YOUTUBE_COMMENT_REPLIES_SUBPAGE,

  /// others
  UNKNOWN,
  ;

  final bool isDrawerEdgeSwipeOnly;
  final bool isOpenableFromSettings;
  final bool isSettingsSubpage;
  const RouteType({this.isDrawerEdgeSwipeOnly = false, this.isOpenableFromSettings = false, this.isSettingsSubpage = false});
}

/// Used for search and sort.
enum MediaType {
  track,
  album,
  artist,
  albumArtist,
  composer,
  genre,
  style,
  language,
  playlist,
  mood,
  tag,
  rating,

  /// not used
  folder,
  folderMusic,
  folderVideo,
}

enum VideoPlaybackSource {
  auto,
  local,
  youtube,
}

enum LyricsSource {
  auto,
  local,
  internet,
}

enum EmbeddedLyricsPriority {
  off,
  onlyWhenSynced,
  always,
}

enum LyricsSaveLocation {
  cache,
  trackFolder,
  customFolder,
}

enum LyricsProvider {
  lrclib,
  kugou,
}

enum LyricsView {
  simpleLine(isListView: false),
  normal(isListView: true),
  expanded(isListView: true),
  mini(isListView: false),
  ;

  final bool isListView;

  const LyricsView({required this.isListView});
}

enum MiniLyricsLayout {
  current,
  currentAndNext,
  alternating,
  scrolling,
  ;
}

enum LyricsEffect {
  /// lines scale down continuously the further they are from the current line, following the scroll.
  focalScale(isListOnly: true),

  /// far lines get blurred like a depth of field. costs a gpu blur per far line, first to disable on jank.
  depthBlur(isListOnly: true),

  /// the line that just became current pops in with a small overshoot.
  springPop(isListOnly: true),

  /// instrumental gaps show three dots filling up until the next line, instead of an empty pill.
  interludeDots(isListOnly: true),

  /// far jumps (seeks) scroll slower with an emphasized curve, adjacent lines keep the quick glide.
  seekGlide(isListOnly: true),

  /// lines without word timing are revealed by a short sweep instead of showing at once.
  lineReveal,

  /// sung words are tinted towards the artwork color. free.
  accentTint,

  /// soft artwork colored halo behind sung words. a glyph blur rasterized once per line, drawn every frame.
  glow,

  /// the word being sung grows slightly as the sweep crosses it. paints the line twice per frame. word-synced only.
  wordBump,

  /// highlight band travelling over long held words (>=1s), or a line held after its last word. an extra layer per frame while it runs. word-synced only.
  shimmer,

  /// a soft sweep edge instead of a hard one. an offscreen layer every frame of the sweep.
  feather,

  /// lines without word timing sweep over most of their duration instead of a short reveal. repaints every frame like word-synced lines.
  untimedLineSweep,
  ;

  final bool isListOnly;
  const LyricsEffect({this.isListOnly = false});

  static final karaokeEffects = values.where((effect) => !effect.isListOnly).toFixedList();
}

enum QueueAddFeedback {
  pillOrSnackbar(showsPill: true, showsSnackbar: true),
  pillOnly(showsPill: true, showsSnackbar: false),
  none(showsPill: false, showsSnackbar: false),
  ;

  final bool showsPill;
  final bool showsSnackbar;

  const QueueAddFeedback({required this.showsPill, required this.showsSnackbar});
}

enum QueueInsertionType {
  moreAlbum,
  moreArtist,
  moreFolder,
  random,
  listenTimeRange,
  mood,
  rating,
  sameReleaseDate,
  algorithm,
  algorithmDiscoverDate,
  algorithmTimeRange,
  similar,
  mix,
  advancedPlay,
  advancedShuffle,
  ;

  int? get recommendedSampleCount => switch (this) {
    QueueInsertionType.algorithm => 10,
    QueueInsertionType.algorithmDiscoverDate => 2,
    QueueInsertionType.algorithmTimeRange => null,
    _ => null,
  };

  int? get recommendedSampleDaysCount => switch (this) {
    QueueInsertionType.algorithm => null,
    QueueInsertionType.algorithmDiscoverDate => 28,
    QueueInsertionType.algorithmTimeRange => 7,
    _ => null,
  };
}

/// [weight] per shared value, scaled by closeness for [year], [bpm], [key] and [history].
enum SimilarTracksSource {
  genre(weight: 3.0),
  style(weight: 3.0),
  mood(weight: 2.0),
  tag(weight: 2.0),
  artist(weight: 2.0),
  albumArtist(weight: 1.0),
  composer(weight: 1.5),
  year(weight: 1.5),
  language(weight: 1.0),
  bpm(weight: 1.5, isRhythm: true),
  key(weight: 1.0, isRhythm: true),
  history(weight: 3.0),
  ;

  final double weight;
  final bool isRhythm;
  const SimilarTracksSource({required this.weight, this.isRhythm = false});
}

enum LocalVideoMatchingType {
  auto,
  filename,
  titleAndArtist,
  youtubeID,
}

enum MemoryMapView {
  months,
  weeks,
  groups,
}

enum HomePageItems {
  mixes,
  recentListens,
  topRecentListens,
  lostMemories,
  recentQueues,
  recentlyAdded,
  recentlyAddedAlbums,
  recentAlbums,
  recentArtists,
  topRecentAlbums,
  topRecentArtists,
  forgottenAlbums,
  pinned,
  ;

  static const _legacyNames = {'pinnedPlaylists': pinned};

  /// names saved before a value was renamed are read too.
  static HomePageItems? fromName(String name) => values.getEnum(name) ?? _legacyNames[name];
}

enum PinnedItemType {
  playlist,
  smartPlaylist,
}

enum MixesItems {
  topRecents,
  supremacy,
  favourites,
  randomPicks,
}

enum NotificationTapAction {
  openApp,
  openMiniplayer,
  openQueue,
}

enum NotificationButton {
  previous(isTransport: true),
  playPause(isTransport: true),
  next(isTransport: true),
  favourite,
  stop,
  shuffle,
  repeatMode,
  seekBackward,
  seekForward,
  previousChapter,
  nextChapter,
  sleepTimer,
  stopAfterCurrent,
  addToPlaylist,
  bookmark,
  ;

  final bool isTransport;
  const NotificationButton({this.isTransport = false});

  static final transportButtons = values.where((button) => button.isTransport).toFixedList();

  static List<NotificationButton> getNowPlayingButtons({required bool isSeekBackward, required bool isSeekForward}) {
    final previousButton = isSeekBackward ? seekBackward : previous;
    final nextButton = isSeekForward ? seekForward : next;
    return [previousButton, playPause, nextButton];
  }
}

enum ShuffleButtonMode {
  toggle,
  next(rightEdges: 2),
  all(leftEdges: 1, rightEdges: 1),
  ;

  final int leftEdges;
  final int rightEdges;
  const ShuffleButtonMode({this.leftEdges = 0, this.rightEdges = 0});

  bool get hasEdges => leftEdges > 0 || rightEdges > 0;
}

enum SearchType {
  localTracks,
  youtube,
  auto, // must be at the end, indices are used
}

enum AlbumIdentifier {
  albumName,
  year,
  albumArtist,
  mbAlbumId,
  mbAlbumArtistId,
}

enum OnYoutubeLinkOpenAction {
  showDownload,
  play,
  playNext,
  playAfter,
  playLast,
  addToPlaylist,
  alwaysAsk,
}

enum OnExternalFileOpenAction {
  replaceQueue,
  keepQueue,
  playNext,
  playLast,
  alwaysAsk,
  showMenu,
}

enum PerformanceMode {
  highPerformance,
  balanced,
  goodLooking,
  custom,
}

enum MiniplayerVisualizer {
  bars,
  mirroredBars,
  waves,
  edgeLights,
  glow,
  outline,
  beatRings,
  reactiveParticles,
}

enum PlayerBackground {
  none,
  artwork,
  image,
  meshGradient(ambient: AmbientBackdrop.meshGradient),
  ambientLights(ambient: AmbientBackdrop.ambientLights),
  bokeh(ambient: AmbientBackdrop.bokeh),
  ;

  final AmbientBackdrop? ambient;

  const PlayerBackground({this.ambient});
}

enum LyricsBackground {
  artwork,
  ambientLights(ambient: AmbientBackdrop.ambientLights),
  bokeh(ambient: AmbientBackdrop.bokeh),
  ;

  final AmbientBackdrop? ambient;

  const LyricsBackground({this.ambient});
}

enum LyricsVisualizer {
  none,
  bars(style: MiniplayerVisualizer.bars),
  mirroredBars(style: MiniplayerVisualizer.mirroredBars),
  waves(style: MiniplayerVisualizer.waves),
  ;

  final MiniplayerVisualizer? style;

  const LyricsVisualizer({this.style});
}

enum AmbientBackdrop {
  meshGradient,
  ambientLights,
  bokeh,
}

enum EffectTheme {
  auto,
  none,
  particles,
  halloween,
  christmas,
  ramadan,
  sakura,
  rain,
  fireflies,
  starfield,
  galaxy,
  aurora,
  fireworks,
  deepOcean,
}

enum KillAppMode {
  always,
  ifNotPlaying,
  never,
  ;

  bool resolveShouldKill() => this == KillAppMode.always || (this == KillAppMode.ifNotPlaying && !Player.inst.playWhenReady.value);
}

enum SettingSubpageEnum {
  theme,
  indexer,
  playback,
  customization,
  youtube,
  extra,
  backupRestore,
  advanced,
}

enum FABType {
  none,
  play(quickPlayMode: QuickPlayMode.play),
  shuffle(quickPlayMode: QuickPlayMode.shuffle),
  playNext(quickPlayMode: QuickPlayMode.playNext),
  playLast(quickPlayMode: QuickPlayMode.playLast),
  search,
  ;

  final QuickPlayMode? quickPlayMode;

  bool get isPlayback => quickPlayMode != null;

  const FABType({this.quickPlayMode});
}

enum QuickPlayMode {
  play,
  shuffle,
  playNext,
  // playAfter, // icon looks goofy in ui
  playLast,
}

enum YTHomeSource {
  local,
  youtube(requiresAccount: true),
  youtubeMusic,
  ;

  final bool requiresAccount;

  const YTHomeSource({this.requiresAccount = false});
}

enum YTHomePages {
  home([YTHomeSource.local, YTHomeSource.youtube], libraryTab: LibraryTab.ytHome),
  music([YTHomeSource.youtubeMusic], libraryTab: LibraryTab.ytMusic, showsSource: false),
  notifications([YTHomeSource.youtube], libraryTab: LibraryTab.ytNotifications),
  channels([YTHomeSource.local, YTHomeSource.youtube], libraryTab: LibraryTab.ytChannels),
  playlists([YTHomeSource.local, YTHomeSource.youtube], libraryTab: LibraryTab.ytPlaylists),
  downloads([YTHomeSource.local], libraryTab: LibraryTab.ytDownloads, showsSource: false),
  ;

  final List<YTHomeSource> sources;
  final LibraryTab libraryTab;
  final bool showsSource;

  const YTHomePages(this.sources, {required this.libraryTab, this.showsSource = true});

  bool get hasSourceChoice => sources.length > 1;
}

enum SetMusicAsAction {
  ringtone,
  notification,
  alarm,
}

enum YTSeekActionMode {
  none,
  minimizedMiniplayer,
  expandedMiniplayer,
  all,
}

enum YTHorizontalDragMode {
  never,
  expandedMiniplayer,
  fullscreen,
  always,
  ;

  bool resolve({required bool fullscreen, required bool miniplayerExpanded}) => switch (this) {
    YTHorizontalDragMode.never => false,
    YTHorizontalDragMode.expandedMiniplayer => !fullscreen && miniplayerExpanded,
    YTHorizontalDragMode.fullscreen => fullscreen,
    YTHorizontalDragMode.always => true,
  };
}

enum YTVisibleShortPlaces {
  homeFeed,
  search,
  history,
  relatedVideos,
}

enum YTVisibleMixesPlaces {
  homeFeed,
  search,
  relatedVideos,
}

enum TrackExecuteActions {
  none,
  play(isPlayerAction: true),
  playOptions(isPlayerAction: true),
  playnext(isPlayerAction: true),
  playlast(isPlayerAction: true),
  playafter(isPlayerAction: true),
  addtoplaylist,
  addBookmark(isPlayingItemOnly: true),
  stopAfterCurrent(isPlayingItemOnly: true),
  openinfo,

  openArtwork,
  editArtwork,
  saveArtwork,
  flipArtwork(isPlayingItemOnly: true),
  editTags,
  setRating,
  setRatingAdv,
  openListens,
  focus,
  goToTrack,
  goToAlbum,
  goToArtist,
  goToFolder,
  copyTitle,
  copyArtist,
  copyArtistAndTitle,
  copyYTLink,
  searchYTSimilar,
  delete,
  ;

  final bool isPlayerAction;
  final bool isPlayingItemOnly;
  const TrackExecuteActions({this.isPlayerAction = false, this.isPlayingItemOnly = false});

  static final playerActions = values.where((action) => action.isPlayerAction).toFixedList();
  static final playingItemOnlyActions = values.where((action) => action.isPlayingItemOnly).toFixedList();
}

enum CacheVideoPriority {
  VIP,
  high,
  normal,
  low,
  GETOUT,
}

enum YTSortType {
  title,
  channelTitle,
  duration,
  date,
  dateAdded,
  shuffle,
  mostPlayed,
  latestPlayed,
  firstListen,
  ;

  static List<SortEntry<YTSortType>> sortListFromJsonList(dynamic value) => SortEntry.listFromJson(value, YTSortType.values);

  static dynamic sortsToJson(List<SortEntry<YTSortType>> items) => SortEntry.listToJson(items);
}

enum DownloadNotifications {
  disableAll,
  showAll,
  showFailedOnly,
}

enum DataSaverMode {
  off,
  medium,
  extreme,
  ;

  bool get canFetchNetworkVideoStream => this == DataSaverMode.off;
  bool canFetchNetworkVideoStreamShortContent(bool? isShortContent) {
    if (isShortContent == true) {
      return this == DataSaverMode.off || this == DataSaverMode.medium;
    }
    return this == DataSaverMode.off;
  }
}

enum InternalPlayerType {
  auto,
  exoplayer,
  exoplayer_sw,
  mpv,
  ;

  InternalPlayerType ensureResolved() {
    var instance = this;
    if (instance == InternalPlayerType.auto) {
      instance = InternalPlayerType.platformDefault;
    }
    return instance;
  }

  bool get shouldInitializeMPV => ensureResolved() == InternalPlayerType.mpv;

  static List<InternalPlayerType> getAvailableForCurrentPlatform() {
    final nativePlayers = NamidaPlatformBuilder.initValue(
      android: const [InternalPlayerType.exoplayer, InternalPlayerType.exoplayer_sw],
      ios: const [InternalPlayerType.mpv],
      windows: const [InternalPlayerType.mpv],
      macos: const [InternalPlayerType.mpv],
      linux: const [InternalPlayerType.mpv],
    );
    return [
      InternalPlayerType.auto,
      ...nativePlayers,
    ];
  }

  static final InternalPlayerType platformDefault = InternalPlayerType._getForPlatform();

  factory InternalPlayerType._getForPlatform() {
    return NamidaPlatformBuilder.initValue(
      android: InternalPlayerType.exoplayer,
      ios: InternalPlayerType.mpv,
      windows: InternalPlayerType.mpv,
      macos: InternalPlayerType.mpv,
      linux: InternalPlayerType.mpv,
    );
  }

  String getInfoForAndroid() {
    return switch (this) {
      InternalPlayerType.auto => InternalPlayerType.platformDefault.name,
      InternalPlayerType.exoplayer =>
        "HW Decoder. Good with most formats, can fallback to sw decoder if it can't play something, but sometimes won't. Always Recommended Unless you have playback issues.",
      InternalPlayerType.exoplayer_sw => "SW Decoder. Can play almost all formats like mpv, only issue is high cpu/battery usage due to it being a software decoder.",
      InternalPlayerType.mpv =>
        """HW Decoder. Can play almost all formats like ffmpeg, but with normal cpu/battery. It's used mainly for pc version so it lacks some features for android like: 
skip silence, looping animations, gapless, equalizer & equalizer presets, loudness enhancer,
quick settings tile, picture in picture
""",
    };
  }
}

enum VibrationType {
  none,
  vibration,
  haptic_feedback,
}

enum ReplayGainType {
  off(false),
  platform_default(false),
  loudness_enhancer(true),
  volume(true),
  ;

  final bool _isValidMode;
  const ReplayGainType(this._isValidMode);

  /// mpv's own volume goes past 100%, only android has a separate loudness effect.
  static ReplayGainType getPlatformDefault() => Platform.isAndroid ? loudness_enhancer : volume;

  bool get isLoudnessEnhancerEnabled => this == loudness_enhancer || (this == platform_default && getPlatformDefault() == loudness_enhancer);
  bool get isVolumeEnabled => this == volume || (this == platform_default && getPlatformDefault() == volume);

  bool get isAnyEnabled => this != off;

  static List<ReplayGainType> get valuesForPlatform {
    var newList = List<ReplayGainType>.from(ReplayGainType.values);
    if (!NamidaFeaturesVisibility.loudnessEnhancerAvailable) newList.remove(ReplayGainType.loudness_enhancer);
    if (newList.where((element) => element._isValidMode).length <= 1) {
      newList.remove(ReplayGainType.platform_default);
    }
    return newList;
  }
}

enum SubpageInfoStyle {
  compact,
  banner,
  heroBanner,
  overlay,
  blurBackdrop,
}

enum ArtworkCollageStyle {
  grid(4),
  denseGrid(16),
  mosaic(6),
  fanStack(5),
  flow(7),
  stack(4),
  collage(3),
  ;

  final int maxImages;
  const ArtworkCollageStyle(this.maxImages);
}

enum LibraryImageSource {
  local(isNetwork: false, showsSavedImage: false),
  cache(isNetwork: false, showsSavedImage: true),
  lastfm(isNetwork: true, showsSavedImage: true),
  ;

  final bool isNetwork;
  final bool showsSavedImage;
  const LibraryImageSource({required this.isNetwork, required this.showsSavedImage});
}

enum AlbumType {
  single,
  ep,
  normal,
}

enum TrackTypeSearch {
  tr,
  v,
}

enum DesktopTitlebarIconsType {
  none,
  auto,
  adwaita,
  arc,
  breeze,
  elementary,
  flatRemix,
  materia,
  nordic,
  osxArc,
  pop,
  unity,
  vimix,
  yaru,
  ;

  mtb.ThemeType? toThemeType() {
    return switch (this) {
      DesktopTitlebarIconsType.none => null,
      DesktopTitlebarIconsType.auto => mtb.ThemeType.auto,
      DesktopTitlebarIconsType.adwaita => mtb.ThemeType.adwaita,
      DesktopTitlebarIconsType.arc => mtb.ThemeType.arc,
      DesktopTitlebarIconsType.breeze => mtb.ThemeType.breeze,
      DesktopTitlebarIconsType.elementary => mtb.ThemeType.elementary,
      DesktopTitlebarIconsType.flatRemix => mtb.ThemeType.flatRemix,
      DesktopTitlebarIconsType.materia => mtb.ThemeType.materia,
      DesktopTitlebarIconsType.nordic => mtb.ThemeType.nordic,
      DesktopTitlebarIconsType.osxArc => mtb.ThemeType.osxArc,
      DesktopTitlebarIconsType.pop => mtb.ThemeType.pop,
      DesktopTitlebarIconsType.unity => mtb.ThemeType.unity,
      DesktopTitlebarIconsType.vimix => mtb.ThemeType.vimix,
      DesktopTitlebarIconsType.yaru => mtb.ThemeType.yaru,
    };
  }
}

enum WebhookEvent {
  trackChanged,
  play,
  pause,
  favouriteChanged,
}

enum DiscordPresenceStatus {
  idle,
  connecting,
  connected,
  unreachable,
}

enum PipContent {
  video,
  lyrics,
  artwork,
}

enum LyricsIntegration {
  lyricInfo(availability: NamidaFeaturesAvailablity.android),
  superLyric(availability: NamidaFeaturesAvailablity.android, sendsPerLine: true),
  flymeTicker(availability: NamidaFeaturesAvailablity.android, sendsPerLine: true),
  menuBar(availability: NamidaFeaturesAvailablity.macos, sendsPerLine: true),
  liveActivity(availability: NamidaFeaturesAvailablity.ios16_2and_plus, sendsPerLine: true),
  mpris(availability: NamidaFeaturesAvailablity.linux),
  ;

  final NamidaFeaturesAvailablity availability;
  final bool sendsPerLine;
  const LyricsIntegration({required this.availability, this.sendsPerLine = false});

  bool isAvailable() => availability.resolve();

  static final valuesForPlatform = values.where((e) => e.isAvailable()).toFixedList();
}

enum SoundEffectType {
  bassEnhancer,
  reverb,
  virtualSurround,
  autoPan,
  instrumental(defaultIntensity: 0.8),
  compressor,
  crossfeed,
  echo,
  tubeWarmth,
  chorus,
  ;

  final double defaultIntensity;
  const SoundEffectType({this.defaultIntensity = 0.5});
}
