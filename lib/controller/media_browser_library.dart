import 'dart:convert';

import 'package:audio_service/audio_service.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/folder.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/folders_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/translations/language.dart';

/// library lists for media browser clients (android auto, wear), built only when a client asks.
///
/// by claude
class MediaBrowserLibrary {
  static const maxItemsPerList = 200;
  static const _kIdPrefix = 'library:';

  static bool isLibraryId(String mediaId) => mediaId.startsWith(_kIdPrefix);

  /// android auto shows up to 4 tabs, the queue is one of them.
  static List<MediaItem> getRootItems() {
    return const [_LibraryPage.folders, _LibraryPage.playlists, _LibraryPage.music].map(_pageToItem).toFixedList();
  }

  static Future<List<MediaItem>> getChildren(String mediaId) async {
    final id = _decode(mediaId);
    if (id == null) return const [];
    final list = switch (id) {
      {'start': final int start, 'size': final int size} when id.length == 3 && start >= 0 && size > 0 => _BrowserList(id, start, size),
      _ when id.length == 1 => _BrowserList(id, 0, null),
      _ => null,
    };
    if (list == null) return const [];
    if (id['source'] != null) {
      final source = await _sourceOf(id);
      if (source == null) return const [];
      if (source.s == QueueSourceEnum.folder) {
        final path = source.title;
        if (path == null) return const [];
        final folder = Folder.explicit(path);
        return list.folders(folder);
      }
      final tracks = source.getLibraryTracks();
      return list.tracks(source, tracks);
    }

    final name = id['page'];
    if (name is! String) return const [];
    final page = _LibraryPage.values.getEnum(name);
    switch (page) {
      case _LibraryPage.folders:
        return list.folders(null);
      case _LibraryPage.playlists:
        await _waitForPlaylists();
        return list.playlists();
      case _LibraryPage.music:
        return const [_LibraryPage.artists, _LibraryPage.albums, _LibraryPage.genres].map(_pageToItem).toFixedList();
      case _LibraryPage.artists:
        final type = settings.activeArtistType.value;
        final artists = Indexer.inst.getArtistMapFor(type).value;
        return list.groups(artists, QueueSource.artistFor(type));
      case _LibraryPage.albums:
        final albums = Indexer.inst.mainMapAlbums.value;
        return list.groups(albums, (album) => QueueSource.album(album, null));
      case _LibraryPage.genres:
        final type = settings.activeGenreType.value;
        final genres = Indexer.inst.getGenreMapFor(type).value;
        return list.groups(genres, QueueSource.genreFor(type));
      case null:
        return const [];
    }
  }

  static Future<({int index, List<Selectable> tracks, QueueSource source})?> findTrack(String mediaId) async {
    final id = _decode(mediaId);
    if (id case {'i': final int index, 'path': final String path}) {
      if (index < 0 || id.length != 3) return null;
      final source = await _sourceOf(id);
      if (source == null) return null;
      final tracks = source.getLibraryTracks();
      // -- the library can change after the list was sent
      final isSameTrack = index < tracks.length && tracks[index].track.path == path;
      final currentIndex = isSameTrack ? index : tracks.indexWhere((e) => e.track.path == path);
      if (currentIndex < 0) return null;
      return (index: currentIndex, tracks: tracks, source: source);
    }
    return null;
  }

  static Future<void> _waitForPlaylists() {
    return Future.wait([
      PlaylistController.inst.waitForFavouritePlaylistLoad,
      PlaylistController.inst.waitForPlaylistsLoad,
    ]).timeout(const Duration(seconds: 20), onTimeout: () => const []);
  }

  static MediaItem _pageToItem(_LibraryPage page) {
    final id = _encode({'page': page.name});
    final title = page.toText();
    return MediaItem(id: id, title: title, displayTitle: title, playable: false);
  }

  static String _encode(Map<String, dynamic> data) => '$_kIdPrefix${jsonEncode(data)}';

  static Map<String, dynamic>? _decode(String mediaId) {
    if (!isLibraryId(mediaId)) return null;
    try {
      final json = mediaId.substring(_kIdPrefix.length);
      final data = jsonDecode(json);
      if (data is Map<String, dynamic>) return data;
    } catch (_) {}
    return null;
  }

  static Future<QueueSource?> _sourceOf(Map<String, dynamic> id) async {
    final QueueSource? source;
    try {
      source = QueueSource.fromJson(id['source']);
    } catch (_) {
      return null;
    }
    if (source == null) return null;
    if (source.s == QueueSourceEnum.playlist || source.s == QueueSourceEnum.favourites) await _waitForPlaylists();
    return source;
  }
}

class _BrowserList {
  final Map<String, dynamic> id;
  final int start;
  final int? size;
  const _BrowserList(this.id, this.start, this.size);

  Future<List<MediaItem>> groups<K>(Map<K, List<Track>> groups, QueueSource Function(K key) sourceOf) {
    final names = groups.keys.toFixedList();
    QueueSource sourceAt(int index) => sourceOf(names[index]);
    return _items(names.length, (i) => sourceAt(i).title!, (i) {
      final source = sourceAt(i);
      final tracks = groups[names[i]]!;
      final artist = source.s == QueueSourceEnum.album ? tracks.albumArtist : null;
      return _groupToItem(source, source.title!, tracks, artist: artist);
    });
  }

  Future<List<MediaItem>> playlists() async {
    final controller = PlaylistController.inst;
    final playlists = controller.playlistsMap.value;
    final names = playlists.keys.toFixedList();
    final favourites = controller.favouritesPlaylist.value.tracks;
    final showFavourites = favourites.isNotEmpty && size == null;
    String titleAt(int index) => names[index].translatePlaylistName();
    final items = await _items(names.length, titleAt, (index) {
      final playlist = playlists[names[index]]!;
      final source = playlist.toQueueSource();
      final title = titleAt(index);
      return _groupToItem(source, title, playlist.tracks);
    }, reserved: showFavourites ? 1 : 0);
    if (!showFavourites) return items;
    final favouriteItem = await _groupToItem(QueueSource.favourites, lang.favourites, favourites);
    return [favouriteItem, ...items];
  }

  Future<List<MediaItem>> folders(Folder? folder) {
    final controller = FoldersController.tracksAndVideos;
    final opened = controller.peekInto(folder);
    final subfolders = opened.subfolders;
    final current = opened.folder;
    final tracks = controller.folderToTracks(current) ?? const <Track>[];
    final isHierarchy = settings.enableFoldersHierarchy.value;
    final source = current == null ? null : controller.getQueueSource(current);

    String titleAt(int index) {
      if (index >= subfolders.length) return tracks[index - subfolders.length].title;
      final folder = subfolders[index];
      final networkTitleParts = folder.folderNameTryFormatNetworkAsParts();
      if (networkTitleParts != null) return networkTitleParts.join(' | ');
      if (!isHierarchy) return folder.folderNameAvoidingConflicts();
      final name = folder.folderNameRaw;
      return current == null ? Folder.formatStorageName(name) : name;
    }

    return _items(subfolders.length + tracks.length, titleAt, (index) {
      if (index >= subfolders.length) return _trackToItem(source!, tracks, index - subfolders.length);
      final folder = subfolders[index];
      final children = controller.getNodeTracks(folder, recursive: isHierarchy);
      final childSource = controller.getQueueSource(folder);
      final title = titleAt(index);
      return _groupToItem(childSource, title, children);
    });
  }

  Future<List<MediaItem>> tracks(QueueSource source, List<Selectable> tracks) {
    return _items(tracks.length, (i) => tracks[i].track.title, (i) => _trackToItem(source, tracks, i));
  }

  Future<List<MediaItem>> _items(int length, String Function(int) titleAt, Future<MediaItem> Function(int) itemAt, {int reserved = 0}) async {
    const limit = MediaBrowserLibrary.maxItemsPerList;
    if (start >= length) return const [];
    final remaining = length - start;
    final count = size?.withMaximum(remaining) ?? remaining;
    final end = start + count;
    final available = limit - reserved;
    if (count <= available) return Future.wait([for (var i = start; i < end; i++) itemAt(i)]);

    var span = limit;
    while (span * available < count) {
      span *= limit;
    }
    final items = <MediaItem>[];
    for (var i = start; i < end; i += span) {
      final last = (i + span).withMaximum(end) - 1;
      final rangeId = MediaBrowserLibrary._encode({...id, 'start': i, 'size': span});
      final firstTitle = titleAt(i);
      final lastTitle = i == last ? null : titleAt(last);
      final title = switch (lastTitle) {
        null => firstTitle,
        _ when lastTitle == firstTitle => '$firstTitle (${i + 1} - ${last + 1})',
        _ => '$firstTitle - $lastTitle',
      };
      items.add(MediaItem(id: rangeId, title: title, displayTitle: title, playable: false));
    }
    return items;
  }

  static Future<MediaItem> _trackToItem(QueueSource source, List<Selectable> tracks, int index) async {
    final track = tracks[index];
    final id = MediaBrowserLibrary._encode({'source': source.toJson(), 'i': index, 'path': track.track.path});
    final item = await track.toMediaItem(index, tracks.length, null, null);
    return item.copyWith(id: id, extras: null);
  }

  static Future<MediaItem> _groupToItem(QueueSource source, String title, List<Selectable> tracks, {String? artist}) async {
    final id = MediaBrowserLibrary._encode({'source': source.toJson()});
    final artUri = await tracks.firstOrNull?.getMediaArtworkUri();
    return MediaItem(
      id: id,
      title: title,
      displayTitle: title,
      displaySubtitle: [artist, tracks.displayTrackKeyword].joinText(separator: ' - '),
      artUri: artUri,
      playable: false,
    );
  }
}

enum _LibraryPage {
  folders,
  playlists,
  music,
  artists,
  albums,
  genres,
  ;

  String toText() => switch (this) {
    _LibraryPage.folders => lang.folders,
    _LibraryPage.playlists => lang.playlists,
    _LibraryPage.music => lang.music,
    _LibraryPage.artists => lang.artists,
    _LibraryPage.albums => lang.albums,
    _LibraryPage.genres => lang.genres,
  };
}
