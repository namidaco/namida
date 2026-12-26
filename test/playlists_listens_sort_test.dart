// by claude
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:history_manager/history_manager.dart';

import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('namida_playlists_listens_sort_test');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  const listensCounts = {'a': 5, 'b': 8, 'c': 0};
  // -- `a` 3 times is 15 listens when repeated ones count, more than `b`
  const repeatedNames = ['a', 'a', 'c', 'a'];
  const singleNames = ['b', 'c'];

  void addListens<E>(ListensSortedMap<E> map, E Function(String name) keyOf) {
    for (final e in listensCounts.entries) {
      for (int i = 1; i <= e.value; i++) {
        map.addElement(keyOf(e.key), i);
      }
    }
  }

  test('local playlists', () async {
    Track trackOf(String name) => Track.explicit('/music/$name.mp3');
    List<TrackWithDate> tracksOf(List<String> names) => names
        .map(
          (e) => TrackWithDate(
            dateAdded: 1,
            track: trackOf(e),
            source: TrackSource.local,
          ),
        )
        .toList();

    LocalPlaylist playlistOf(String name, List<TrackWithDate> tracks) => LocalPlaylist(
      name: name,
      tracks: tracks,
      creationDate: 1,
      modifiedDate: 1,
      comment: '',
      moods: [],
      isFav: false,
      sortsType: null,
      sortReverse: false,
    );

    addListens(HistoryController.inst.topTracksMapListens.value, trackOf);
    expect(tracksOf(repeatedNames).getTotalListenCountOfUniqueTracks(), 5);
    expect(tracksOf(singleNames).getTotalListenCountOfUniqueTracks(), 8);
    expect(<TrackWithDate>[].getTotalListenCountOfUniqueTracks(), 0);

    await PlaylistController.inst.prepareAllPlaylists();
    final playlistsMap = PlaylistController.inst.playlistsMap.value;
    for (final otherCount in const [0, 20]) {
      playlistsMap.clear();
      for (int i = 0; i < otherCount; i++) {
        playlistsMap['empty$i'] = playlistOf('empty$i', []);
      }
      playlistsMap['repeated'] = playlistOf('repeated', tracksOf(repeatedNames));
      playlistsMap['single'] = playlistOf('single', tracksOf(singleNames));
      SearchSortController.inst.sortMedia(MediaType.playlist, groupSorting: SortChain.of([GroupSortType.playCount]), reverse: false);
      await pumpEventQueue();
      expect(playlistsMap.keys.take(2), ['single', 'repeated']);
    }
  });

  group('youtube playlists loaded from files', () {
    final playlists = YoutubePlaylistController.inst;
    final history = YoutubeHistoryController.inst;

    setUpAll(() {
      Directory(AppDirs.YT_PLAYLISTS).createSync(recursive: true);
      Directory(AppDirs.YT_HISTORY_PLAYLIST).createSync(recursive: true);
      // -- file names give the opposite of every expected order
      const videosOfPlaylists = {'1 least': 'c', '2 middle': 'a', '3 most': 'b'};
      for (final e in videosOfPlaylists.entries) {
        final playlist = YoutubePlaylist(
          name: e.key,
          tracks: [YoutubeID(id: e.value, playlistID: null)],
          creationDate: 1,
          modifiedDate: 1,
          comment: '',
          moods: [],
          isFav: false,
          sortsType: null,
          sortReverse: false,
        );
        final json = playlist.toJson(playlists.itemToJson, playlists.sortToJson);
        File('${AppDirs.YT_PLAYLISTS}${e.key}.json').writeAsStringSync(jsonEncode(json));
      }
      const listensCounts = {'c': 1, 'a': 2, 'b': 3};
      final day = DateTime(2026, 5, 5);
      final listens = [
        for (final e in listensCounts.entries)
          for (int i = 0; i < e.value; i++)
            YoutubeID(
              id: e.key,
              watchNull: YTWatch(dateMSNull: day.add(Duration(hours: e.value, minutes: i)).millisecondsSinceEpoch, isYTMusic: false),
              playlistID: null,
            ),
      ];
      final listensNewestFirst = listens.reversed.map((e) => e.toJson()).toList();
      File('${AppDirs.YT_HISTORY_PLAYLIST}${day.toDaysSince1970()}.json').writeAsStringSync(jsonEncode(listensNewestFirst));
    });

    Future<void> loadAndExpectSorted({required GroupSortType sort, required bool reverse, required bool isHistoryFirst}) async {
      settings.ytPlaylistSort.save(sort);
      settings.ytPlaylistSortReversed.save(reverse);
      if (isHistoryFirst) {
        await history.prepareHistoryFile();
        await playlists.prepareAllPlaylists();
      } else {
        await playlists.prepareAllPlaylists();
        await history.prepareHistoryFile();
      }
      await pumpEventQueue();
      expect(history.topTracksMapListens.value['b'], hasLength(3));
      expect(playlists.playlistsMap.value.keys, ['3 most', '2 middle', '1 least']);
    }

    // -- has to stay the first youtube test, the app loads playlists only once
    test('history first', () => loadAndExpectSorted(sort: GroupSortType.playCount, reverse: false, isHistoryFirst: true));

    // -- all of them expect the opposite of the files order
    const reverseOfSorts = {
      GroupSortType.playCount: false,
      GroupSortType.latestPlayed: false,
      GroupSortType.firstListen: true,
    };
    for (final e in reverseOfSorts.entries) {
      test('playlists first, ${e.key.name}', () async {
        history.topTracksMapListens.value = ListensSortedMap<String>();
        await loadAndExpectSorted(sort: e.key, reverse: e.value, isHistoryFirst: false);
      });
    }
  });

  test('youtube playlists', () async {
    List<YoutubeID> videosOf(List<String> names) => names.map((e) => YoutubeID(id: e, playlistID: null)).toList();

    YoutubeHistoryController.inst.topTracksMapListens.value = ListensSortedMap<String>();
    addListens(YoutubeHistoryController.inst.topTracksMapListens.value, (name) => name);
    expect(videosOf(repeatedNames).getTotalListenCountOfUniqueVideos(), 5);
    expect(videosOf(singleNames).getTotalListenCountOfUniqueVideos(), 8);

    final controller = YoutubePlaylistController.inst;
    await controller.prepareAllPlaylists();
    controller.playlistsMap.value = {};
    for (final e in {'repeated': repeatedNames, 'single': singleNames}.entries) {
      controller.playlistsMap.value[e.key] = YoutubePlaylist(
        name: e.key,
        tracks: videosOf(e.value),
        creationDate: 1,
        modifiedDate: 1,
        comment: '',
        moods: [],
        isFav: false,
        sortsType: null,
        sortReverse: false,
      );
    }
    controller.sortYTPlaylists(sortBy: GroupSortType.playCount, reverse: false);
    await pumpEventQueue();
    expect(controller.playlistsMap.value.keys, ['single', 'repeated']);
  });
}
