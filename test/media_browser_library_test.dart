// by claude
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/lang.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/folders_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/media_browser_library.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/translations/language.dart';

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('namida_media_browser_library_test');
    AppDirs.USER_DATA = '${dir.path}$sep';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await PlaylistController.inst.prepareDefaultPlaylistsFileAsync();
    await PlaylistController.inst.prepareAllPlaylists();
  });

  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  String pathOf(String folder, String name) => ['', 'storage', 'emulated', '0', 'Music', folder, '$name.mp3'].where((e) => e != '.').join(sep);

  void fillLibrary(List<TrackExtended> tracks) {
    final indexer = Indexer.inst;
    indexer.allTracksMappedByPath = {for (final e in tracks) e.path: e};
    final allTracks = tracks.map((e) => e.asTrack()).toList();
    indexer.tracksInfoList.value = allTracks;
    indexer.mainMapsGroup.fillAll(allTracks, (tr) => indexer.allTracksMappedByPath[tr.path]!, settings.albumIdentifiers.value);
    FoldersController.tracksAndVideos.onMapChanged(indexer.mainMapFoldersTracksAndVideos.value);
  }

  TrackExtended trackOf(String folder, String name, {String artist = 'Artist', String album = 'Album', String genre = 'Rock'}) {
    final path = pathOf(folder, name);
    return kDummyExtendedTrack.copyWith(
      path: path,
      title: name,
      originalArtist: artist,
      artistsList: [artist],
      originalAlbum: album,
      albumsList: [album],
      albumsIdentifiersWrappers: AlbumIdentifierWrapper.fromAlbums(
        albums: [album],
        albumArtist: '',
        year: '',
        mbAlbumId: '',
        mbAlbumArtistId: '',
      ),
      originalGenre: genre,
      genresList: [genre],
      generatePathHash: false,
    );
  }

  Future<List<MediaItem>> open(MediaItem item) => MediaBrowserLibrary.getChildren(item.id);

  Future<List<MediaItem>> openPath(List<String> titles) async {
    var items = MediaBrowserLibrary.getRootItems();
    for (final title in titles) {
      final item = items.firstWhere((e) => e.title == title, orElse: () => fail('no $title in ${items.map((e) => e.title)}'));
      expect(item.playable, isFalse);
      items = await open(item);
    }
    return items;
  }

  List<String> titlesOf(List<MediaItem> items) => items.map((e) => e.title).toList();

  /// every track reachable from [items], and checks no list is too big.
  Future<List<String>> walk(List<MediaItem> items) async {
    expect(items.length, lessThanOrEqualTo(MediaBrowserLibrary.maxItemsPerList));
    expect(items.map((e) => e.id).toSet().length, items.length);
    final paths = <String>[];
    for (final item in items) {
      if (item.playable == true) {
        final found = (await MediaBrowserLibrary.findTrack(item.id))!;
        final path = found.tracks[found.index].track.path;
        expect(path.endsWith('$sep${item.title}.mp3'), isTrue);
        paths.add(path);
      } else {
        paths.addAll(await walk(await open(item)));
      }
    }
    return paths;
  }

  Future<void> expectReachesAll(String page, List<TrackExtended> tracks) async {
    final rootItem = MediaBrowserLibrary.getRootItems().followedBy(await openPath(['Music'])).firstWhere((e) => e.title == page);
    final paths = await walk([rootItem]);
    expect(paths.length, tracks.length, reason: page);
    expect(paths.toSet(), tracks.map((e) => e.path).toSet(), reason: page);
  }

  test('root lists', () async {
    expect(titlesOf(MediaBrowserLibrary.getRootItems()), ['Folders', 'Playlists', 'Music']);
    expect(titlesOf(await openPath(['Music'])), ['Artists', 'Albums', 'Genres']);
  });

  test('small library: folders keep their hierarchy, tracks play from their own list', () async {
    final tracks = [
      trackOf('.', 'loose'),
      trackOf('Rock', 'r1', artist: 'Muse', album: 'Same'),
      trackOf('Rock', 'r2', artist: 'Queen', album: 'Same'),
      trackOf('Rock${sep}Live', 'l1', artist: 'Queen', album: 'Live', genre: 'Live'),
    ];
    fillLibrary(tracks);
    settings.enableFoldersHierarchy.save(true);
    settings.foldersSkipSingleSubfolder.save(false);

    expect(titlesOf(await openPath(['Folders'])), ['Internal Storage']);
    expect(titlesOf(await openPath(['Folders', 'Internal Storage', '0', 'Music'])), ['Rock', 'loose']);
    final rockItems = await openPath(['Folders', 'Internal Storage', '0', 'Music', 'Rock']);
    expect(titlesOf(rockItems), ['Live', 'r1', 'r2']);
    final found = (await MediaBrowserLibrary.findTrack(rockItems[2].id))!;
    expect(found.index, 1);
    expect(found.tracks.length, 2);
    // -- same source as opening the folder on the phone
    final controller = FoldersController.tracksAndVideos..stepIn(null);
    for (final name in ['emulated', '0', 'Music', 'Rock']) {
      controller.stepIn(controller.currentFolderslist.value.firstWhere((e) => e.folderNameRaw == name));
    }
    expect(found.source, controller.getQueueSource(controller.currentFolder.value!));
    expect(found.tracks, controller.currentFolderTracksList);
    controller.stepIn(null);

    settings.foldersSkipSingleSubfolder.save(true);
    expect(titlesOf(await openPath(['Folders', 'Internal Storage'])), ['Rock', 'loose']);
    settings.enableFoldersHierarchy.save(false);
    expect((await openPath(['Folders'])).length, 3);

    for (final page in ['Folders', 'Artists', 'Albums', 'Genres']) {
      await expectReachesAll(page, tracks);
    }
    settings.enableFoldersHierarchy.save(true);
    await expectReachesAll('Folders', tracks);
  });

  test('browsing follows phone folder settings without navigating the phone', () async {
    final tracks = [trackOf('Rock${sep}Live', 'a'), trackOf('Pop', 'b')];
    fillLibrary(tracks);
    final controller = FoldersController.tracksAndVideos;
    for (final hierarchy in [true, false]) {
      settings.enableFoldersHierarchy.save(hierarchy);
      for (final skip in [true, false]) {
        settings.foldersSkipSingleSubfolder.save(skip);
        controller.stepIn(null);
        final root = controller.peekInto(null);
        final first = root.subfolders.first;
        final opened = controller.peekInto(first);
        expect(controller.currentFolder.value, isNull);
        controller.stepIn(first);
        expect(controller.currentFolder.value, opened.folder);
        if (hierarchy) expect(controller.currentFolderslist.value, opened.subfolders);
        final before = controller.currentFolder.value;
        await expectReachesAll('Folders', tracks);
        expect(controller.currentFolder.value, same(before));
        expect(controller.stepOut(), isTrue);
        expect(controller.currentFolder.value, isNull);
        expect(controller.stepOut(), isFalse);
      }
    }
    settings.enableFoldersHierarchy.save(true);
    settings.foldersSkipSingleSubfolder.save(true);
  });

  test('changing artist or genre mode keeps already listed tracks playable', () async {
    final track = trackOf('A', 'a').copyWith(
      albumArtistsList: ['Band'],
      composersList: ['Writer'],
      stylesList: ['Style'],
      generatePathHash: false,
    );
    fillLibrary([track]);
    for (final (type, title, source) in [
      (MediaType.artist, 'Artist', QueueSource.artist(ArtistIdentifier('Artist'))),
      (MediaType.albumArtist, 'Band', QueueSource.albumArtist(ArtistIdentifier('Band'))),
      (MediaType.composer, 'Writer', QueueSource.composer(ArtistIdentifier('Writer'))),
      (MediaType.genre, 'Rock', QueueSource.genre('Rock')),
      (MediaType.style, 'Style', QueueSource.style('Style')),
    ]) {
      final isGenre = type == MediaType.genre || type == MediaType.style;
      final setting = isGenre ? settings.activeGenreType : settings.activeArtistType;
      setting.save(type);
      final items = await openPath(['Music', isGenre ? 'Genres' : 'Artists', title]);
      setting.save(isGenre ? MediaType.genre : MediaType.artist);
      final found = (await MediaBrowserLibrary.findTrack(items.single.id))!;
      expect(found.source, source);
      expect(found.tracks.single.track.path, track.path);
    }
  });

  test('big library: lists are split and still reach every track once', () async {
    final tracks = <TrackExtended>[
      // -- 450 folders, artists & albums, under several letters & symbols
      for (var i = 0; i < 450; i++)
        trackOf('${String.fromCharCode(65 + i % 26)}folder$i', 't$i', artist: '${String.fromCharCode(65 + i % 26)}artist$i', album: '${i % 7}album$i', genre: 'Genre ${i % 3}'),
      // -- 250 folders under one letter
      for (var i = 0; i < 250; i++) trackOf('Zz$i', 'z$i', artist: 'Zz$i', album: 'Zz$i', genre: 'Zz'),
      // -- one folder with many tracks & a subfolder
      for (var i = 0; i < 450; i++) trackOf('Huge', 'h$i', artist: 'Huge', album: 'Huge', genre: 'Huge'),
      trackOf('Huge${sep}Inside', 'inside', artist: 'Huge', album: 'Huge', genre: 'Huge'),
    ];
    fillLibrary(tracks);
    for (final isHierarchy in [true, false]) {
      settings.enableFoldersHierarchy.save(isHierarchy);
      await expectReachesAll('Folders', tracks);
    }
    settings.enableFoldersHierarchy.save(true);
    settings.foldersSkipSingleSubfolder.save(true);
    for (final page in ['Artists', 'Albums', 'Genres']) {
      await expectReachesAll(page, tracks);
    }

    final ranges = await openPath(['Folders', 'Internal Storage']);
    expect(ranges, hasLength(4));
    final firstPage = await open(ranges.first);
    expect(ranges.first.title, '${firstPage.first.title} - ${firstPage.last.title}');
    final huge = firstPage.firstWhere((item) => item.title == 'Huge');
    final mixed = await open(huge);
    expect(mixed, hasLength(3));
    final firstMixed = await open(mixed.first);
    expect(firstMixed.first.title, 'Inside');
    expect(firstMixed, hasLength(MediaBrowserLibrary.maxItemsPerList));
    final secondMixed = await open(mixed[1]);
    final found = (await MediaBrowserLibrary.findTrack(secondMixed.first.id))!;
    expect(found.index, MediaBrowserLibrary.maxItemsPerList - 1);
    expect(found.tracks, hasLength(450));
  });

  test('tracks are found after the library changed', () async {
    final tracks = [trackOf('A', 'a1'), trackOf('A', 'a2'), trackOf('A', 'a3')];
    fillLibrary(tracks);
    final items = await openPath(['Music', 'Artists', 'Artist']);
    fillLibrary(tracks.sublist(1));
    expect(await MediaBrowserLibrary.findTrack(items[0].id), isNull);
    final found = (await MediaBrowserLibrary.findTrack(items[2].id))!;
    expect(found.tracks[found.index].track.path, tracks[2].path);
  });

  LocalPlaylist playlistOf(String name, List<TrackExtended> tracks) => LocalPlaylist(
    name: name,
    tracks: tracks.map((e) => TrackWithDate(dateAdded: 1, track: e.asTrack(), source: TrackSource.local)).toList(),
    creationDate: 0,
    modifiedDate: 0,
    comment: '',
    moods: const [],
    isFav: false,
    sortsType: null,
    sortReverse: false,
  );

  test('playlists, with favourites first', () async {
    final tracks = [trackOf('A', 'a1'), trackOf('A', 'a2')];
    fillLibrary(tracks);
    PlaylistController.inst.playlistsMap.value['road trip'] = playlistOf('road trip', [tracks[1], tracks[0], tracks[1]]);
    expect(titlesOf(await openPath(['Playlists'])), ['road trip']);

    PlaylistController.inst.favouritesPlaylist.value = playlistOf(k_PLAYLIST_NAME_FAV, [tracks[0]]);
    expect(titlesOf(await openPath(['Playlists'])), ['Favourites', 'road trip']);

    final items = await openPath(['Playlists', 'road trip']);
    expect(titlesOf(items), ['a2', 'a1', 'a2']);
    final found = (await MediaBrowserLibrary.findTrack(items[2].id))!;
    expect(found.index, 2);
    expect(found.source, QueueSource.playlist('road trip'));
    final favouriteItems = await openPath(['Playlists', 'Favourites']);
    final foundFavourite = (await MediaBrowserLibrary.findTrack(favouriteItems[0].id))!;
    expect(foundFavourite.source, QueueSource.favourites);
  });

  test('range boundaries keep duplicate playlist indices and the full queue', () async {
    const limit = MediaBrowserLibrary.maxItemsPerList;
    final track = trackOf('A', 'a');
    fillLibrary([track]);
    final playlists = PlaylistController.inst.playlistsMap.value;
    for (final count in [limit - 1, limit, limit + 1, limit * limit, limit * limit + 1]) {
      final tracks = List.filled(count, track);
      playlists['large'] = playlistOf('large', tracks);
      var items = await openPath(['Playlists', 'large']);
      expect(items.first.playable, count <= limit);
      for (var depth = 0; depth < 2 && items.last.playable == false; depth++) {
        expect(items.length, lessThanOrEqualTo(limit));
        expect(titlesOf(items).toSet(), hasLength(items.length));
        items = await open(items.last);
      }
      expect(items.last.playable, isTrue);
      expect(items.length, lessThanOrEqualTo(limit));
      final found = (await MediaBrowserLibrary.findTrack(items.last.id))!;
      expect(found.index, count - 1);
      expect(found.tracks, hasLength(count));
    }
    playlists.remove('large');
  });

  test('handler lists the queue & the library, and only the queue lists follow queue changes', () async {
    fillLibrary([trackOf('A', 'a1')]);
    QueueController.inst.markLatestQueueRestored();
    final handler = NamidaAudioVideoHandler<Playable>();
    final rootItems = await handler.getChildren(AudioService.browsableRootId);
    expect(titlesOf(rootItems), ['Queue', 'Folders', 'Playlists', 'Music']);
    final musicItems = await handler.getChildren(rootItems.last.id);
    expect(titlesOf(musicItems), ['Artists', 'Albums', 'Genres']);

    final reloads = <String>[];
    for (final item in [rootItems[0], rootItems[1]]) {
      handler.subscribeToChildren(item.id).listen((_) => reloads.add(item.title));
    }
    await pumpEventQueue();
    expect(reloads, ['Queue', 'Folders']); // -- once when subscribing
    handler.notifyMediaBrowserChildrenChanged();
    await pumpEventQueue();
    expect(reloads, ['Queue', 'Folders', 'Queue']);

    settings.mediaBrowserQueue.save(false);
    for (final id in [AudioService.browsableRootId, AudioService.recentRootId, rootItems[0].id, rootItems[1].id]) {
      expect(await handler.getChildren(id), isEmpty, reason: id);
    }
    settings.mediaBrowserQueue.save(true);
  });

  test('ids that cant be read give nothing', () async {
    fillLibrary([trackOf('A', 'a1')]);
    for (final id in [
      'library:',
      'library:{',
      'library:[]',
      'library:{}',
      'library:{"page":"gone"}',
      'library:{"source":"gone","i":0,"path":"a"}',
      'library:{"page":"folders","start":-1,"size":200}',
      'library:{"page":"artists","start":0,"size":-1}',
      'library:{"page":"music","start":"bad"}',
      'library:{"page":"folders","i":0,"path":"a"}',
      'library:{"source":{"s":"artist","t":"Artist"},"i":-1,"path":"a"}',
      'library:{"source":{"s":"artist","t":"Artist"},"page":"music"}',
      'library:{"source":{"s":"artist","t":5}}',
    ]) {
      expect(await MediaBrowserLibrary.getChildren(id), isEmpty, reason: id);
      expect(await MediaBrowserLibrary.findTrack(id), isNull, reason: id);
    }
    expect(MediaBrowserLibrary.isLibraryId('queue'), isFalse);
    expect(MediaBrowserLibrary.isLibraryId(pathOf('A', 'a1')), isFalse);
  });
}
