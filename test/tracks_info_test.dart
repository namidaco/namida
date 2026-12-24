// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:super_sliver_list/super_sliver_list.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/tracks_info.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/dialogs/general_popup_dialog.dart';
import 'package:namida/ui/dialogs/tracks_info_dialog.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/stats_widgets.dart';

void main() {
  late Directory root;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_tracks_info_test');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    settings.autoColor.save(false);
    await Player.inst.initializePlayer();
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });
  setUp(() {
    Indexer.inst.allTracksMappedByPath.clear();
    Indexer.inst.trackStatsMap.value.clear();
    Indexer.inst.mainMapAlbums.value.clear();
    PlaylistController.inst.playlistsMap.value.clear();
  });

  Track addTrack(
    String name, {
    List<String> artists = const [],
    List<String> genres = const [],
    String album = '',
    int year = 0,
    int durationMS = 60000,
    int bitrate = 0,
    int bpm = 0,
    double rating = 0,
    int dateAdded = 0,
    String format = 'mp3',
    bool? isLossless = false,
    String description = '',
    String label = '',
    String lyrics = '',
    bool hasNoEmbeddedArtwork = false,
    int trackNo = 0,
    int trackTo = 0,
    int discNo = 0,
    int sampleRate = 0,
    int bits = 0,
    List<int> listens = const [],
  }) {
    final trExt = kDummyExtendedTrack.copyWith(
      path: '/music/$name.mp3',
      title: name,
      originalArtist: artists.isEmpty ? UnknownTags.ARTIST : artists.join(', '),
      artistsList: artists.isEmpty ? const [UnknownTags.ARTIST] : artists,
      originalGenre: genres.isEmpty ? UnknownTags.GENRE : genres.join(', '),
      genresList: genres.isEmpty ? const [UnknownTags.GENRE] : genres,
      originalAlbum: album.isEmpty ? UnknownTags.ALBUM : album,
      albumsList: [album],
      albumsIdentifiersWrappers: AlbumIdentifierWrapper.fromAlbums(albums: [album], albumArtist: '', year: '', mbAlbumId: '', mbAlbumArtistId: ''),
      year: year,
      durationMS: durationMS,
      size: 1000,
      bitrate: bitrate,
      bpm: bpm,
      rating: rating,
      dateAdded: dateAdded,
      format: format,
      isLossless: isLossless,
      description: description,
      label: label,
      lyrics: lyrics,
      hasNoEmbeddedArtwork: hasNoEmbeddedArtwork,
      trackNo: trackNo,
      trackTo: trackTo,
      discNo: discNo,
      sampleRate: sampleRate,
      bits: bits,
      generatePathHash: false,
    );
    final track = trExt.asTrack();
    Indexer.inst.allTracksMappedByPath[trExt.path] = trExt;
    for (final ms in listens) {
      HistoryController.inst.topTracksMapListens.value.addElement(track, ms);
    }
    return track;
  }

  Map<K, List<Track>> valuesOf<K>(TracksInfoGroup<K> group) => {for (final e in group.values) e.key: e.tracks};

  test('an empty list has no values', () async {
    final info = await TracksInfo.compute([]);
    expect(info.tracksCount, 0);
    expect(info.artists.values, isEmpty);
    expect(info.averageDurationMS, 0);
    expect(info.averageRating, 0);
    expect(info.listens.totalListens, 0);
    expect(info.listens.listensPerDay, isEmpty);
    expect(info.longestTrack, null);
  });

  test('a repeated track counts once, a track missing from the library is kept as missing', () async {
    final repeated = addTrack('dup_a', genres: ['Rock']);
    final other = addTrack('dup_b', genres: ['Rock']);
    final missing = Track.explicit('/music/dup_gone.mp3');
    final info = await TracksInfo.compute([repeated, other, repeated, missing, Track.explicit(repeated.path)]);
    expect(info.tracksCount, 3);
    expect(info.libraryTracksCount, 2);
    expect(info.duplicatedTracks, [repeated]);
    expect(info.tracksNotInLibrary, [missing]);
    expect(info.totalDurationMS, 120000);
    expect(info.totalSize, 2000);
    expect(valuesOf(info.genres), {
      'Rock': [repeated, other],
    });
    expect(info.genres.tracksWithout, isEmpty);
    expect(info.genres.isSharedByAll(info.libraryTracksCount), true);
  });

  test('several artists and genres per track, placeholders count as missing', () async {
    final a = addTrack('multi_a', artists: ['X', 'Y'], genres: ['Pop', 'Rock', 'Pop'], album: 'One');
    final b = addTrack('multi_b', artists: ['X'], genres: ['Rock'], album: 'One');
    final c = addTrack('multi_c');
    final info = await TracksInfo.compute([a, b, c]);
    expect(valuesOf(info.artists).map((key, value) => MapEntry(key.name, value)), {
      'X': [a, b],
      'Y': [a],
    });
    expect(info.artists.values.first.key.name, 'X');
    expect(valuesOf(info.genres), {
      'Rock': [a, b],
      'Pop': [a],
    });
    expect(info.albums.values.map((e) => (e.key.displayAlbumName, e.tracks.length)), [('One', 2)]);
    expect(info.artists.tracksWithout, [c]);
    expect(info.albums.tracksWithout, [c]);
    expect(info.genres.tracksWithout, [c]);
  });

  test('values of the same count keep the order of the list', () async {
    final tracks = List.generate(100, (i) => addTrack('order_$i', label: 'Label $i', genres: [i % 10 == 0 ? 'Common' : 'Genre $i']));
    final info = await TracksInfo.compute(tracks);
    expect(info.tags[TagField.recordLabel]!.values.map((e) => e.tracks.single), tracks);
    expect(info.genres.values.first.key, 'Common');
    expect(info.genres.values[1].key, 'Genre 1');
    expect(info.genres.values.last.key, 'Genre 99');
  });

  test('a shared tag next to different ones', () async {
    final a = addTrack('tag_a', description: 'same', label: 'L1');
    final b = addTrack('tag_b', description: 'same', label: 'L2');
    final c = addTrack('tag_c', description: 'same');
    final info = await TracksInfo.compute([a, b, c]);
    final description = info.tags[TagField.description]!;
    final label = info.tags[TagField.recordLabel]!;
    expect(description.isSharedByAll(3), true);
    expect(description.values.single.key, 'same');
    expect(label.isSharedByAll(3), false);
    expect(label.hasMultipleValues, true);
    expect(label.tracksWithout, [c]);
    expect(info.tags[TagField.comment]!.tracksWithout, hasLength(3));
  });

  test('years, decades, tempo ranges, averages and standouts', () async {
    final a = addTrack('num_a', year: 1994, bpm: 119, durationMS: 100000, bitrate: 320, rating: 0.8, dateAdded: 5);
    final b = addTrack('num_b', year: 20010520, bpm: 120, durationMS: 300000, bitrate: 1000, rating: 0.4, dateAdded: 9);
    final c = addTrack('num_c', year: 2001, bpm: 139, durationMS: 200000, dateAdded: 1);
    final d = addTrack('num_d', durationMS: 0);
    final e = addTrack('num_e', year: 1850, durationMS: 200000);
    final info = await TracksInfo.compute([a, b, c, d, e]);
    expect(valuesOf(info.years), {
      1850: [e],
      1994: [a],
      2001: [c, b],
    });
    expect(info.years.values.map((e) => e.key), [1850, 1994, 2001]);
    expect(info.decades.values.map((e) => (e.key, e.tracks.length)), [(1900, 1), (1990, 1), (2000, 2)]);
    expect(info.releaseDates.tracksWithout, [d]);
    expect(info.tempoRanges.values.map((e) => (e.key, e.tracks.length)), [(100, 1), (120, 2)]);
    expect(info.averageDurationMS, 200000);
    expect(info.averageBitrate, 660);
    expect(info.averageRating, 60);
    expect(info.longestTrack, b);
    expect(info.shortestTrack, a);
    expect(info.lastAddedTrack, b);
  });

  test('formats, lossless share, artwork and lyrics', () async {
    final a = addTrack('fmt_a', format: 'flac', isLossless: true, hasNoEmbeddedArtwork: true);
    final b = addTrack('fmt_b', format: 'FLAC', isLossless: true, lyrics: 'la');
    final c = addTrack('fmt_c', format: '', isLossless: null, lyrics: 'la');
    final d = addTrack('fmt_d', lyrics: 'la');
    final info = await TracksInfo.compute([a, b, c, d]);
    expect(valuesOf(info.formats), {
      'FLAC': [a, b],
      'MP3': [c, d],
    });
    expect(info.losslessTracks, [a, b]);
    expect(info.lossyTracks, [d]);
    expect(info.tracksWithoutEmbeddedArtwork, [a]);
    expect(info.tracksWithoutEmbeddedLyrics, [a]);
  });

  test('audio qualities, bit depth only counts for lossless', () async {
    final a = addTrack('q_a', format: 'flac', isLossless: true, sampleRate: 96000, bits: 24);
    final b = addTrack('q_b', format: 'flac', isLossless: true, sampleRate: 44100, bits: 16);
    final c = addTrack('q_c', format: 'opus', sampleRate: 48000, bits: 32);
    final d = addTrack('q_d', format: 'aac', sampleRate: 48000);
    final e = addTrack('q_e');
    final info = await TracksInfo.compute([a, b, c, d, e]);
    expect(valuesOf(info.audioQualities).map((key, value) => MapEntry(key.toText(), value)), {
      '24-bit / 96 kHz': [a],
      '16-bit / 44.1 kHz': [b],
      '48 kHz': [c, d],
    });
    expect(info.audioQualities.tracksWithout, [e]);
    expect(info.hiResTracks, [a]);
  });

  group('missing track numbers', () {
    int albumsCount = 0;

    /// discs: numbers and total of each.
    Map<int, List<int>>? findMissing(List<(Iterable<int> numbers, int total)> discs, {bool hasDiscNumbers = true}) {
      final name = 'missing_${albumsCount++}';
      final tracks = <Track>[];
      for (int i = 0; i < discs.length; i++) {
        final disc = discs[i];
        for (final number in disc.$1) {
          tracks.add(addTrack('${name}_${i}_$number', album: name, trackNo: number, trackTo: disc.$2, discNo: hasDiscNumbers ? i + 1 : 0));
        }
      }
      final album = AlbumIdentifierWrapper(album: name, albumArtist: '', year: '', mbAlbumId: '', mbAlbumArtistId: '');
      return AlbumMissingTracks.find(album, tracks)?.numbersByDisc;
    }

    Iterable<int> range(int first, int last, {List<int> except = const []}) => [
      for (int i = first; i <= last; i++)
        if (!except.contains(i)) i,
    ];

    test('numbers missing from a mostly complete disc', () {
      expect(findMissing([(range(1, 12), 12)]), null);
      expect(findMissing([(range(1, 12), 0)]), null);
      expect(
        findMissing([
          (range(1, 12, except: [4, 9]), 12),
        ]),
        {
          1: [4, 9],
        },
      );
      expect(
        findMissing([
          (range(1, 12, except: [4]), 0),
        ], hasDiscNumbers: false),
        {
          1: [4],
        },
      );
      expect(findMissing([(range(1, 10), 12)]), {
        1: [11, 12],
      });
      expect(findMissing([(range(1, 13), 12)]), null);
      expect(findMissing([(const [], 0)]), null);
      expect(
        findMissing([
          (const [0, 0], 12),
        ]),
        null,
      );
    });

    test('a few songs of an album, or a playlist index as track number', () {
      expect(
        findMissing([
          (const [3], 12),
        ]),
        null,
      );
      expect(findMissing([(range(1, 8), 12)]), null);
      expect(findMissing([(range(1, 9), 12)]), {
        1: [10, 11, 12],
      });
      expect(findMissing([(range(101, 112), 0)]), null);
      expect(findMissing([(range(1, 1097).where((e) => e % 5 != 0 && e % 7 != 0), 0)]), null);
      expect(
        findMissing([
          (const [20240101], 0),
        ]),
        null,
      );
    });

    test('several discs', () {
      expect(findMissing([(range(1, 10), 10), (range(1, 8), 8)]), null);
      expect(
        findMissing([
          (range(1, 10, except: [2]), 10),
          (range(1, 8, except: [8]), 8),
        ]),
        {
          1: [2],
          2: [8],
        },
      );
      // -- numbers that continue on the second disc, or the total of the whole album on both
      expect(findMissing([(range(1, 10), 0), (range(11, 20), 0)]), null);
      expect(findMissing([(range(1, 10), 20), (range(1, 10), 20)]), null);
    });

    test('a list with some tracks of a complete album has nothing missing', () async {
      final tracks = range(1, 8).map((e) => addTrack('lib_$e', album: 'Full', trackNo: e, trackTo: 8)).toList();
      final someTracks = tracks.sublist(0, 6);
      expect((await TracksInfo.compute(someTracks)).incompleteAlbums.single.key.numbersByDisc, {
        1: [7, 8],
      });
      Indexer.inst.mainMapAlbums.value[tracks.first.albumsIdentifiersModified.first] = tracks;
      expect((await TracksInfo.compute(someTracks)).incompleteAlbums, isEmpty);
    });
  });

  test('listens per day and hour add up to the total', () async {
    final a = addTrack('lis_a', listens: [for (int i = 0; i < 6; i++) DateTime(2026, 3, 27 + i, 6, 15).millisecondsSinceEpoch]);
    final b = addTrack('lis_b', listens: [DateTime(2026, 3, 27, 23, 59).millisecondsSinceEpoch, DateTime(2026, 3, 28, 0, 1).millisecondsSinceEpoch]);
    final c = addTrack('lis_c');
    final listens = (await TracksInfo.compute([b, a, c])).listens;
    expect(listens.totalListens, 8);
    expect(listens.totalSeconds, 8 * 60);
    expect(listens.playedTracks.map((e) => (e.key, e.count)), [(a, 6), (b, 2)]);
    expect(listens.neverPlayedTracks, [c]);
    expect(listens.firstDay, DateTime(2026, 3, 27).toDaysSince1970());
    expect(listens.listensPerDay, [2, 2, 1, 1, 1, 1]);
    expect(listens.hours[6], 6);
    expect(listens.hours[23], 1);
    expect(listens.hours[0], 1);
    expect(listens.firstListenMS, DateTime(2026, 3, 27, 6, 15).millisecondsSinceEpoch);
    expect(listens.lastListenMS, DateTime(2026, 4, 1, 6, 15).millisecondsSinceEpoch);
  });

  test('without listens nothing about them is known', () async {
    final played = addTrack('off_played', listens: [DateTime(2020).millisecondsSinceEpoch, DateTime(2020, 5).millisecondsSinceEpoch]);
    final info = await TracksInfo.compute([played, addTrack('off_other')], withListens: false);
    final listens = info.listens;
    expect(listens.totalListens, 0);
    expect(listens.playedTracks, isEmpty);
    expect(listens.neverPlayedTracks, isEmpty);
    expect(listens.forgottenTracks, isEmpty);
    expect(listens.listensPerDay, isEmpty);
    expect(info.tracksCount, 2);
  });

  test('the peak month and its listens', () async {
    int msOf(int month, int day) => DateTime(2024, month, day, 12).millisecondsSinceEpoch;
    final a = addTrack('peak_a', listens: [msOf(1, 1), msOf(3, 1), msOf(3, 31)]);
    final b = addTrack('peak_b', listens: [msOf(3, 9), msOf(5, 2), msOf(5, 3)]);
    final listens = (await TracksInfo.compute([a, b])).listens;
    expect(listens.peakMonth, (month: DateTime(2024, 3), listens: 3, firstListenDay: DateTime(2024, 3).toDaysSince1970()));
    expect(listens.collectListensOfMonth(DateTime(2024, 3)), [msOf(3, 1), msOf(3, 9), msOf(3, 31)]);

    final sameMonth = addTrack('peak_c', listens: [msOf(7, 1), msOf(7, 2)]);
    expect((await TracksInfo.compute([sameMonth])).listens.peakMonth, null);
  });

  test('forgotten tracks were played more than the others, but not lately', () async {
    final now = DateTime.now();
    List<int> listensDaysAgo(int daysAgo, int count) => [for (int i = count; i > 0; i--) now.subtract(Duration(days: daysAgo, hours: i)).millisecondsSinceEpoch];
    final loved = addTrack('forgot_loved', listens: listensDaysAgo(900, 9));
    final liked = addTrack('forgot_liked', listens: listensDaysAgo(400, 7));
    final rare = addTrack('forgot_rare', listens: listensDaysAgo(900, 1));
    final recent = addTrack('forgot_recent', listens: listensDaysAgo(10, 8));
    final returned = addTrack('forgot_returned', listens: [...listensDaysAgo(900, 8), ...listensDaysAgo(3, 1)]);
    final never = addTrack('forgot_never');
    final listens = (await TracksInfo.compute([rare, liked, recent, loved, returned, never])).listens;
    expect(listens.forgottenTracks.map((e) => (e.track, e.listens)), [(loved, 9), (liked, 7)]);
    expect((await TracksInfo.compute([rare, never])).listens.forgottenTracks, isEmpty);
  });

  test('tempo flow follows the order of the list, only when it has one', () async {
    final slow = addTrack('flow_slow', bpm: 80);
    final unknown = addTrack('flow_unknown');
    final fast = addTrack('flow_fast', bpm: 170);
    final mid = addTrack('flow_mid', bpm: 120);
    final other = addTrack('flow_other', bpm: 121);
    final tracks = [fast, unknown, slow, other, mid];
    final info = await TracksInfo.compute(tracks, hasOwnOrder: true);
    expect(info.tempoFlow.map((e) => (e.key, e.tracks.single)), [(170, fast), (80, slow), (121, other), (120, mid)]);
    expect((await TracksInfo.compute(tracks)).tempoFlow, isEmpty);
    expect((await TracksInfo.compute([fast, slow, mid], hasOwnOrder: true)).tempoFlow, isEmpty);

    final many = List.generate(100, (i) => addTrack('flow_$i', bpm: 100 + i));
    final manyFlow = (await TracksInfo.compute(many, hasOwnOrder: true)).tempoFlow;
    expect(manyFlow.length, lessThan(many.length));
    expect(manyFlow.expand((e) => e.tracks).toList(), many);
  });

  test('playlists sharing a good part of the tracks', () async {
    final tracks = List.generate(30, (i) => addTrack('share_$i'));
    void addPlaylist(String name, Iterable<Track> playlistTracks) {
      PlaylistController.inst.playlistsMap.value[name] = LocalPlaylist(
        name: name,
        tracks: playlistTracks.map((e) => TrackWithDate(dateAdded: 1, track: e, source: TrackSource.local)).toList(),
        creationDate: 1,
        modifiedDate: 1,
        comment: '',
        moods: const [],
        isFav: false,
        sortsType: null,
        sortReverse: false,
      );
    }

    addPlaylist('opened', tracks);
    addPlaylist('few', tracks.take(2));
    addPlaylist('repeated', [tracks[0], tracks[0], tracks[0], tracks[1]]);
    addPlaylist('some', [...tracks.skip(20), addTrack('share_outside')]);
    addPlaylist('most', tracks.skip(5));
    final info = await TracksInfo.compute(tracks, playlistName: 'opened');
    expect(info.sharingPlaylists.map((e) => (e.key, e.tracks.length)), [('most', 25), ('some', 10)]);
    expect((await TracksInfo.compute(tracks.sublist(0, 2))).sharingPlaylists.map((e) => e.key).toSet(), {'opened', 'few', 'repeated'});
  });

  test('favourites, ratings and moods set in the app', () async {
    final a = addTrack('user_a', rating: 0.2);
    final b = addTrack('user_b');
    PlaylistController.inst.favouritesPlaylist.onAddConverted([b]);
    addTearDown(() => PlaylistController.inst.favouritesPlaylist.onRemoveConverted([b]));
    final hashBefore = TracksInfo.computeUserStatsHash([a, b]);
    final stats = TrackStats(track: a, rating: 90, tags: const ['t'], moods: const ['m'], lastPositionInMs: 0, audioTrackId: null, bookmarks: null);
    Indexer.inst.trackStatsMap.value[a] = stats;
    final hashAfter = TracksInfo.computeUserStatsHash([a, b]);
    Indexer.inst.trackStatsMap.value[a] = TrackStats(
      track: a,
      rating: 90,
      tags: stats.tags,
      moods: stats.moods,
      lastPositionInMs: 5000,
      audioTrackId: null,
      bookmarks: null,
    );
    expect(hashAfter == hashBefore, false);
    expect(TracksInfo.computeUserStatsHash([a, b]), hashAfter);

    final info = await TracksInfo.compute([a, b]);
    expect(info.favourites, [b]);
    expect(info.ratings.values.single.key, 90);
    expect(valuesOf(info.tags[TagField.mood]!), {
      'm': [a],
    });
    expect(valuesOf(info.tags[TagField.tags]!), {
      't': [a],
    });
  });

  test('every library track is behind a value or counted without one', () async {
    final tracks = List.generate(
      700,
      (i) => addTrack(
        'sum_$i',
        artists: i % 5 == 0 ? const [] : ['A${i % 7}', if (i % 3 == 0) 'B${i % 4}'],
        genres: i % 4 == 0 ? const [] : ['G${i % 9}'],
        album: i % 6 == 0 ? '' : 'Album ${i % 11}',
        year: i % 8 == 0 ? 0 : 1960 + i % 60,
        bpm: i % 3 == 0 ? 0 : 60 + i % 120,
        rating: (i % 5) / 5,
        label: i % 2 == 0 ? '' : 'Label ${i % 13}',
      ),
    );
    final info = await TracksInfo.compute(tracks);
    final groups = [
      info.artists, info.albums, info.genres, info.formats, info.musicalKeys, info.releaseDates, info.bpms, info.ratings, ...info.tags.values, //
    ];
    for (final group in groups) {
      final behindValues = {for (final value in group.values) ...value.tracks};
      expect(behindValues.length + group.tracksWithout.length, tracks.length);
      expect(behindValues.intersection(group.tracksWithout.toSet()), isEmpty);
      for (final value in group.values) {
        expect(value.tracks.toSet().length, value.tracks.length);
      }
    }
    int countOf(TracksInfoGroup<int> group) => group.values.fold(0, (sum, e) => sum + e.tracks.length);
    expect(countOf(info.years), countOf(info.releaseDates));
    expect(countOf(info.decades), countOf(info.releaseDates));
    expect(countOf(info.tempoRanges), countOf(info.bpms));
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: Material(
            child: NamidaNavigatorWidget(
              navKey: NamidaNavigator.inst.navKey,
              onGenerateInitialRoutes: (_, _) => [MaterialPageRoute(builder: (_) => const SizedBox())],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the dialog has the numbers of the statistics card', (tester) async {
    final day = DateTime(2026, 2, 1, 9).millisecondsSinceEpoch;
    final a = addTrack('card_a', durationMS: 61500, listens: [day, day + 1000, day + 2000]);
    final b = addTrack('card_b', durationMS: 125900, listens: [day + Duration.millisecondsPerDay * 3]);
    final tracks = [a, b, a, addTrack('card_c')];
    await pumpApp(tester);

    final totalListens = find.text('4  ${lang.totalListens}', findRichText: true);
    final listenTime = find.text('≈ ${(61 * 3 + 125).secondsFormatted}  ${lang.totalListenTime}', findRichText: true);
    final played = find.text('2 / 3  ${lang.tracks}', findRichText: true);

    showTracksStatsCardDialog(tracks: tracks, title: 'queue', subtitle: '');
    await tester.pumpAndSettle();
    for (final finder in [totalListens, listenTime, played]) {
      expect(finder, findsOneWidget);
    }
    NamidaNavigator.inst.closeDialog();
    await tester.pumpAndSettle();
    expect(totalListens, findsNothing);

    showTracksInfoDialog(tracks: tracks, title: 'queue', playlistName: null, hasOwnOrder: false, artwork: const SizedBox(), colorScheme: Colors.blue);
    await tester.pumpAndSettle();
    for (final finder in [totalListens, listenTime, played]) {
      expect(finder, findsOneWidget);
    }
    NamidaNavigator.inst.closeDialog();
    await tester.pumpAndSettle();
  });

  testWidgets('every section shows, and values update after a tag edit', (tester) async {
    final a = addTrack(
      'ui_a',
      artists: ['X'],
      genres: ['Pop'],
      album: 'One',
      year: 1994,
      bpm: 90,
      format: 'flac',
      isLossless: true,
      description: 'about this album',
      dateAdded: 5,
      listens: [DateTime(2026, 5, 1, 9).millisecondsSinceEpoch, DateTime(2026, 5, 9, 9).millisecondsSinceEpoch],
    );
    final b = addTrack('ui_b', artists: ['Y'], genres: ['Rock'], album: 'Two', year: 2005, bpm: 130, durationMS: 90000, description: 'about this album', label: 'L1');
    await pumpApp(tester);
    showTracksInfoDialog(tracks: [a, b], title: 'some album', playlistName: null, hasOwnOrder: true, artwork: const SizedBox(), colorScheme: Colors.blue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), null);

    final scrollable = find.byType(Scrollable).last;
    Future<void> expectVisible(Finder finder) async {
      if (finder.evaluate().isEmpty) await tester.scrollUntilVisible(finder, 200, scrollable: scrollable);
      expect(finder, findsWidgets);
    }

    await expectVisible(find.text('some album'));
    await expectVisible(find.text('2  ${lang.artists}', findRichText: true));
    await expectVisible(find.text('1994 - 2005'));
    await expectVisible(find.text('about this album  ${lang.description}', findRichText: true));
    await expectVisible(find.text('L1  ${lang.recordLabel} • 1 / 2', findRichText: true));
    await expectVisible(find.text('90 - 130'));
    await expectVisible(find.text(lang.listeningClock));
    await expectVisible(find.text(lang.missing));
    await expectVisible(find.text('2  ${lang.embeddedLyrics}', findRichText: true));
    await expectVisible(find.text(lang.standouts));
    expect(tester.takeException(), null);

    Indexer.inst.allTracksMappedByPath[a.path] = a.toTrackExt().copyWith(lyrics: 'la la', generatePathHash: false);
    Indexer.inst.tracksInfoList.refresh();
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('1  ${lang.embeddedLyrics}', findRichText: true), findsOneWidget);

    NamidaNavigator.inst.closeDialog();
    await tester.pumpAndSettle();
  });

  testWidgets('the values list shows the track of a single one, and long lists can be searched', (tester) async {
    double topOf(String text) => tester.getTopLeft(find.descendant(of: find.byType(SuperListView), matching: find.text(text))).dy;

    Future<void> openArtists(List<Track> tracks, int artistsCount) async {
      showTracksInfoDialog(tracks: tracks, title: 'list', playlistName: null, hasOwnOrder: false, artwork: const SizedBox(), colorScheme: Colors.blue);
      await tester.pumpAndSettle();
      await tester.tap(find.text('$artistsCount  ${lang.artists}', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('${lang.artists} ($artistsCount)'), findsOneWidget);
    }

    Future<void> closeAll() async {
      NamidaNavigator.inst.closeAllDialogs();
      await tester.pumpAndSettle();
    }

    final shortList = [
      addTrack('list_one', artists: ['Solo'], hasNoEmbeddedArtwork: true),
      addTrack('list_two', artists: ['Duo'], hasNoEmbeddedArtwork: true),
      addTrack('list_three', artists: ['Duo'], hasNoEmbeddedArtwork: true),
      addTrack('list_four', hasNoEmbeddedArtwork: true),
      addTrack('list_five', hasNoEmbeddedArtwork: true),
    ];
    await pumpApp(tester);
    await openArtists(shortList, 2);
    Finder inList(String text) => find.descendant(of: find.byType(SuperListView), matching: find.text(text));
    expect(inList('list_one'), findsOneWidget);
    expect(inList('Solo'), findsOneWidget);
    expect(inList('Duo'), findsOneWidget);
    expect(inList('<${lang.emptyValue}>'), findsOneWidget);
    expect(inList(2.displayTrackKeyword), findsNWidgets(2));
    expect(topOf('Solo'), lessThan(topOf('list_one')));
    await closeAll();

    final labeled = [
      addTrack('label_one', artists: ['Solo'], label: 'First label', hasNoEmbeddedArtwork: true),
      addTrack('label_two', artists: ['Solo'], label: 'Second label', hasNoEmbeddedArtwork: true),
    ];
    showTracksInfoDialog(tracks: labeled, title: 'list', playlistName: null, hasOwnOrder: false, artwork: const SizedBox(), colorScheme: Colors.blue);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2  ${lang.recordLabel}', findRichText: true));
    await tester.pumpAndSettle();
    expect(topOf('label_one'), lessThan(topOf('First label')));
    await closeAll();

    final longList = List.generate(30, (i) => addTrack('long_$i', artists: ['Beyoncé $i'], hasNoEmbeddedArtwork: true));
    await openArtists([...longList, shortList.last], 30);
    final field = find.byType(CustomTagTextField);
    final list = find.byType(SuperListView);
    Future<void> toggleSearch({required bool isOpen}) async {
      await tester.tap(find.byIcon(isOpen ? Broken.close_circle : Broken.search_normal));
      await tester.pumpAndSettle();
    }

    final closedListRect = tester.getRect(list);
    expect(field, findsNothing);
    await toggleSearch(isOpen: false);
    expect(tester.getRect(list), closedListRect);
    expect(find.text('${lang.artists} (30)'), findsNothing);
    expect(tester.testTextInput.hasAnyClients, true);
    final listHeight = tester.getSize(find.byType(NonShrinkingHeight)).height;
    await tester.enterText(field, 'beyonce 17');
    await tester.pumpAndSettle();
    expect(inList('long_17'), findsOneWidget);
    expect(tester.getSize(find.byType(NonShrinkingHeight)).height, listHeight);
    expect(inList('<${lang.emptyValue}>'), findsNothing);
    await tester.enterText(field, 'zzzzzz');
    await tester.pumpAndSettle();
    expect(find.text(lang.noResults), findsOneWidget);
    await toggleSearch(isOpen: true);
    expect(inList('long_0'), findsOneWidget);
    expect(tester.getRect(list), closedListRect);
    expect(find.text('${lang.artists} (30)'), findsOneWidget);
    await closeAll();
    expect(tester.takeException(), null);
  });

  testWidgets('searching two long texts shows the part with the found word', (tester) async {
    final filler = List.filled(40, 'plain words').join(' ');
    final a = addTrack('alpha', description: '$filler then a saxophone solo\nand more $filler', hasNoEmbeddedArtwork: true);
    final b = addTrack('omega', description: '$filler only drums here', hasNoEmbeddedArtwork: true);
    await pumpApp(tester);
    showTracksInfoDialog(tracks: [a, b], title: 'list', playlistName: null, hasOwnOrder: false, artwork: const SizedBox(), colorScheme: Colors.blue);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2  ${lang.description}', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('…'), findsNothing);

    await tester.tap(find.byIcon(Broken.search_normal));
    await tester.pumpAndSettle();
    Finder inList(Finder matching) => find.descendant(of: find.byType(SuperListView), matching: matching);
    await tester.enterText(find.byType(CustomTagTextField), 'SAXOPHONE');
    await tester.pumpAndSettle();
    expect(inList(find.text('alpha')), findsOneWidget);
    expect(inList(find.text('omega')), findsNothing);
    final shownText = tester.widget<Text>(inList(find.textContaining('saxophone'))).data!;
    expect(shownText.startsWith('…words then a saxophone solo and more'), true);
    expect(shownText.indexOf('saxophone'), lessThan(20));
    expect(shownText.contains('\n'), false);

    // -- in the first words already, and track titles are searched too
    await tester.enterText(find.byType(CustomTagTextField), 'plain');
    await tester.pumpAndSettle();
    expect(inList(find.textContaining('…')), findsNothing);
    await tester.enterText(find.byType(CustomTagTextField), 'omega');
    await tester.pumpAndSettle();
    expect(inList(find.text('omega')), findsOneWidget);
    expect(inList(find.text('alpha')), findsNothing);

    NamidaNavigator.inst.closeAllDialogs();
    await tester.pumpAndSettle();
    expect(tester.takeException(), null);
  });

  testWidgets('chips skip what the title says, and a long shared text gets a card', (tester) async {
    const longText = 'Recorded in one long night, see https://example.com for the rest';
    final a = addTrack('chip_a', artists: ['X'], album: 'One', format: 'aac', sampleRate: 44100, genres: ['Pop'], description: longText);
    final b = addTrack('chip_b', artists: ['X'], album: 'One', format: 'aac', sampleRate: 44100, description: longText);
    final c = addTrack('chip_c', artists: ['X'], album: 'One', format: 'aac', sampleRate: 44100, description: longText);
    final splitConfig = SplitArtistGenreConfigsWrapper.settings();
    for (final (track, status) in [(a, ExplicitStatus.explicit), (b, ExplicitStatus.clean)]) {
      final json = {...track.toTrackExt().toJsonWithoutPath(), 'explicit': status.name};
      Indexer.inst.allTracksMappedByPath[track.path] = TrackExtended.fromJson(track.path, json, splitConfig: splitConfig);
    }
    await pumpApp(tester);
    showTracksInfoDialog(tracks: [a, b, c], title: 'One', playlistName: null, hasOwnOrder: true, artwork: const SizedBox(), colorScheme: Colors.blue);
    await tester.pumpAndSettle();

    Finder chip(String value, String label) => find.text('$value  $label', findRichText: true);
    expect(chip('X', lang.artist), findsOneWidget);
    expect(chip('One', lang.album), findsNothing);
    expect(chip('Pop', '${lang.genre} • 1 / 3'), findsOneWidget);
    expect(chip('AAC • 44.1 kHz', lang.format), findsOneWidget);
    expect(chip('1', lang.explicit), findsOneWidget);
    expect(chip('1', lang.clean), findsOneWidget);
    expect(find.text(lang.description), findsOneWidget);
    expect(find.textContaining('one long night', findRichText: true), findsWidgets);

    NamidaNavigator.inst.closeDialog();
    await tester.pumpAndSettle();
    expect(tester.takeException(), null);
  });

  testWidgets('the top of the popup opens the info, and its values open only their tracks', (tester) async {
    final a = addTrack('pop_a', artists: ['X'], genres: ['Rock'], format: 'flac', isLossless: true, hasNoEmbeddedArtwork: true);
    final b = addTrack('pop_b', artists: ['Y'], genres: ['Rock'], hasNoEmbeddedArtwork: true);
    final c = addTrack('pop_c', artists: ['Y'], genres: ['Pop'], hasNoEmbeddedArtwork: true);
    await pumpApp(tester);

    showGeneralPopupDialog([a, b, c], 'some queue', '', QueueSource.others(null), extractColor: false, forceSquared: true);
    await tester.pumpAndSettle();
    expect(find.text(lang.stats), findsOneWidget);
    expect(find.text(lang.tracksInfo), findsNothing);
    await tester.tap(find.text('some queue'));
    await tester.pumpAndSettle();
    expect(find.text(lang.tracksInfo), findsOneWidget);

    await tester.tap(find.text('2  ${lang.genres}', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rock').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('${2.displayTrackKeyword} - '), findsOneWidget);
    NamidaNavigator.inst.closeDialog(2);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('MP3'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('MP3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('${2.displayTrackKeyword} - '), findsOneWidget);

    NamidaNavigator.inst.closeAllDialogs();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1)); // -- popups close their rx values later
    expect(tester.takeException(), null);
  });
}
