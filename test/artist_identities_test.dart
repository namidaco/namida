// by claude
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/artist_identities.dart';
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/library_group.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const albumIdentifiers = [AlbumIdentifier.albumName];
  final splitConfig = SplitArtistGenreConfigsWrapper(
    dbPath: '',
    artistsConfig: ArtistsSplitConfig(addFeatArtist: true, separators: const [',', ';', ' ft. '], separatorsBlacklist: const []),
    genresConfig: GenresSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    albumConfig: AlbumsSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    generalConfig: GeneralSplitConfig(),
  );

  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_artist_identities');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
  });
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {} // -- the tracks db can still hold the folder
  });

  TrackExtended trackOf(
    Object id,
    String artist, {
    String? artistId,
    String? artists,
    String albumArtist = '',
    String? albumArtistId,
    String? albumArtists,
    String title = 'Title',
  }) {
    final json = {
      'title': title,
      'originalArtist': artist,
      'originalAlbum': 'Album',
      'albumArtist': albumArtist,
      'extraTags': {
        TagLibField.MUSICBRAINZ_ARTISTID: ?artistId,
        TagLibField.MUSICBRAINZ_ALBUMARTISTID: ?albumArtistId,
        TagLibField.artists: ?artists,
        TagLibField.albumArtists: ?albumArtists,
      },
    };
    return TrackExtended.fromJson('/music/$id.mp3', json, splitConfig: splitConfig);
  }

  LibraryGroup<Track> groupOf(List<TrackExtended> tracks) {
    final tracksByPath = {for (final track in tracks) track.path: track};
    final allTracks = tracks.map((track) => track.asTrack()).toList();
    return LibraryGroup<Track>()..fillAll(allTracks, (track) => tracksByPath[track.path]!, albumIdentifiers);
  }

  /// every artist as `name (id)` with the file names of its tracks.
  Map<String, List<String>> describe(Map<ArtistIdentifier, List<Track>> map) {
    return map.map((artist, tracks) => MapEntry('$artist', tracks.map((track) => track.filenameWOExt).toList()..sort()));
  }

  group('grouping', () {
    test('different names with one id are one artist, named by its most used name', () {
      final group = groupOf([
        trackOf(1, 'Romaji', artistId: 'c'),
        trackOf(2, 'Kanji', artistId: 'c'),
        trackOf(3, 'Kanji', artistId: 'c'),
      ]);
      expect(describe(group.mainMapArtists.value), {
        'Kanji (c)': ['1', '2', '3'],
      });
      expect(group.mainMapArtists.value.keys.single.aliases, ['Romaji']);
    });

    test('names credited equally often are picked alphabetically, whatever the tracks order', () {
      const credits = ['Mika', 'Beni', 'Aki', 'Beni', 'Aki', 'BENI'];
      final tracks = [for (final (i, name) in credits.indexed) trackOf(i, name, artistId: 'c')];
      for (final orderedTracks in [tracks, tracks.reversed.toList()]) {
        final artist = groupOf(orderedTracks).mainMapArtists.value.keys.single;
        expect(artist.name, 'Aki');
        expect(artist.aliases, ['BENI', 'Beni', 'Mika']);
      }
    });

    test('one name with several ids is several artists, tracks without an id stay on their own', () {
      final group = groupOf([
        trackOf(1, 'Nico', artistId: 'a'),
        trackOf(2, 'NICO', artistId: 'b'),
        trackOf(3, 'Nico'),
      ]);
      expect(describe(group.mainMapArtists.value), {
        'Nico (a)': ['1'],
        'NICO (b)': ['2'],
        'Nico': ['3'],
      });
      expect(group.mainMapArtists.value.keys.map((artist) => artist.isNameShared), [true, true, false]);
    });

    test('tracks without an id join the only artist with their name', () {
      final group = groupOf([
        trackOf(1, 'Radiohead', artistId: 'r'),
        trackOf(2, 'radiohead'),
        trackOf(3, 'Other'),
      ]);
      expect(describe(group.mainMapArtists.value), {
        'Radiohead (r)': ['1', '2'],
        'Other': ['3'],
      });
    });

    test('a track with a wrong id moves alone, the artists stay separate', () {
      final group = groupOf([
        trackOf(1, 'Foo', artistId: 'f'),
        trackOf(2, 'Foo', artistId: 'f'),
        trackOf(3, 'Baz', artistId: 'f'),
        trackOf(4, 'Baz'),
        trackOf(5, 'Baz'),
      ]);
      expect(describe(group.mainMapArtists.value), {
        'Foo (f)': ['1', '2', '3'],
        'Baz': ['4', '5'],
      });
    });

    test('artists and album artists share their ids', () {
      final group = groupOf([
        trackOf(1, 'Nico', artistId: 'a', albumArtist: 'Nico', albumArtistId: 'b'),
        trackOf(2, 'Someone', albumArtist: 'Nico', albumArtistId: 'a'),
      ]);
      expect(describe(group.mainMapArtists.value), {
        'Nico (a)': ['1'],
        'Someone': ['2'],
      });
      expect(describe(group.mainMapAlbumArtists.value), {
        'Nico (b)': ['1'],
        'Nico (a)': ['2'],
      });
    });

    test('the id of the artist is used for the same named album artist, and the other way around', () {
      final group = groupOf([
        trackOf(1, 'Nico', artistId: 'a', albumArtist: 'nico'),
        trackOf(2, 'Nico', albumArtist: 'Nico', albumArtistId: 'b'),
        trackOf(3, 'Nico', albumArtist: 'Nico'),
      ]);
      const artists = {
        'Nico (a)': ['1'],
        'Nico (b)': ['2'],
        'Nico': ['3'],
      };
      expect(describe(group.mainMapArtists.value), artists);
      expect(describe(group.mainMapAlbumArtists.value), artists);
    });

    test('the text of a split credit is not a name of the artist', () {
      final group = groupOf([
        trackOf(1, 'Bill Evans', artistId: 'be'),
        for (final id in [2, 3, 4]) trackOf(id, 'Herbie Mann, The Bill Evans Trio', artistId: 'be'),
      ]);
      expect(describe(group.mainMapArtists.value), {
        'Bill Evans (be)': ['1', '2', '3', '4'],
        'Herbie Mann': ['2', '3', '4'],
      });
      expect(group.mainMapArtists.value.keys.first.aliases, ['The Bill Evans Trio']);
    });

    test('without ids the maps are the same as by name', () {
      final group = groupOf([trackOf(1, 'A, b'), trackOf(2, 'a'), trackOf(3, 'B')]);
      expect(describe(group.mainMapArtists.value), {
        'A': ['1', '2'],
        'b': ['1', '3'],
      });
    });
  });

  group('pairing names with ids', () {
    const cases = {
      'one artist with one id': (artist: 'A', artists: null, ids: '1', expected: ['A (1)']),
      'a featured artist from the title gets no id': (artist: 'A', artists: null, ids: '1', expected: ['A (1)', 'Guest']),
      'an artist text split by the user': (artist: 'A, B', artists: null, ids: '1', expected: ['A', 'B']),
      'several ids without the artists tag': (artist: 'A, B', artists: null, ids: '1; 2', expected: ['A', 'B']),
      'several ids with several values in the main tag only': (artist: 'A; B', artists: null, ids: '1; 2', expected: ['A', 'B']),
      'the artists tag in another order': (artist: 'A, B', artists: 'B; A', ids: '2; 1', expected: ['A (1)', 'B (2)']),
      'the artists tag in another case': (artist: 'A, B', artists: 'a;b', ids: '1;2', expected: ['a (1)', 'b (2)']),
      'fewer ids than names': (artist: 'A, B', artists: 'A; B', ids: '1', expected: ['A', 'B']),
      'more ids than names': (artist: 'A', artists: 'A', ids: '1; 2', expected: ['A']),
      'a name missing from the artists tag': (artist: 'A, C', artists: 'A; B', ids: '1; 2', expected: ['A (1)', 'C']),
      'both names with one id': (artist: 'A, B', artists: 'A; B', ids: '1; 1', expected: ['A (1)']),
      'no artist': (artist: UnknownTags.ARTIST, artists: null, ids: '1', expected: [UnknownTags.ARTIST]),
    };
    for (final e in cases.entries) {
      final (:artist, :artists, :ids, :expected) = e.value;
      final title = expected.contains('Guest') ? 'Song (feat. Guest)' : 'Song';
      test(e.key, () {
        final track = trackOf(1, artist, artists: artists, artistId: ids, title: title);
        final identities = ArtistIdentities.of([track]);
        expect(identities.artistsOf(track).map((artist) => '$artist'), expected);

        if (artist == UnknownTags.ARTIST) return;
        final albumTrack = trackOf(1, 'Someone', albumArtist: artist, albumArtists: artists, albumArtistId: ids);
        final albumIdentities = ArtistIdentities.of([albumTrack]);
        final expectedAlbumArtists = expected.where((artist) => artist != 'Guest');
        expect(albumIdentities.albumArtistsOf(albumTrack).map((artist) => '$artist'), expectedAlbumArtists);
      });
    }
  });

  group('ids in split credits', () {
    const cases = {
      'a longer name': (artist: 'Herbie Mann, The Bill Evans Trio', artists: null, ids: 'be', expected: ['Herbie Mann', 'Bill Evans (be)']),
      'a longer name first': (artist: 'Bill Evans Trio with Lee Konitz, Warne Marsh', artists: null, ids: 'be', expected: ['Bill Evans (be)', 'Warne Marsh']),
      'a longer name next to paired ones': (
        artist: 'Bill Evans Trio with Lee Konitz, Warne Marsh',
        artists: 'Bill Evans; Lee Konitz; Warne Marsh',
        ids: 'be; lk; wm',
        expected: ['Bill Evans (be)', 'Warne Marsh (wm)'],
      ),
      'the exact name wins over a longer one': (artist: 'Anna, Ann', artists: null, ids: 'ann', expected: ['Anna', 'Ann (ann)']),
      'the main name wins over an alias': (artist: 'Annie, Ann', artists: null, ids: 'ann', expected: ['Annie', 'Ann (ann)']),
      'a name shared by two artists': (artist: 'Ann, Nico', artists: null, ids: 'ann; n2', expected: ['Ann (ann)', 'Nico (n2)']),
      'ids in another order': (artist: 'Nico, Ann', artists: null, ids: 'ann; n1', expected: ['Nico (n1)', 'Ann (ann)']),
      'a joined text that was not split': (artist: 'Bill Evans feat. Ann', artists: 'Bill Evans; Ann', ids: 'be; ann', expected: ['Bill Evans feat. Ann']),
      'no name of the id': (artist: 'Someone, Other', artists: null, ids: 'be', expected: ['Someone', 'Other']),
      'an id that is never alone': (artist: 'Someone, Other', artists: null, ids: 'x', expected: ['Someone', 'Other']),
      'a longer name without the id': (artist: 'Herbie Mann, The Bill Evans Trio', artists: null, ids: null, expected: ['Herbie Mann', 'The Bill Evans Trio']),
    };
    final aloneTracks = [
      trackOf(2, 'Bill Evans', artistId: 'be'),
      trackOf(3, 'Ann', artistId: 'ann'),
      trackOf(4, 'Annie', artistId: 'ann'),
      trackOf(5, 'Nico', artistId: 'n1'),
      trackOf(6, 'Nico', artistId: 'n2'),
    ];
    for (final e in cases.entries) {
      final (:artist, :artists, :ids, :expected) = e.value;
      test(e.key, () {
        final track = trackOf(1, artist, artists: artists, artistId: ids);
        final identities = ArtistIdentities.of([track, ...aloneTracks]);
        expect(identities.artistsOf(track).map((artist) => '$artist'), expected);

        final albumTrack = trackOf(1, 'Someone else', albumArtist: artist, albumArtists: artists, albumArtistId: ids);
        final albumIdentities = ArtistIdentities.of([albumTrack, ...aloneTracks]);
        expect(albumIdentities.albumArtistsOf(albumTrack).map((artist) => '$artist'), expected);
      });
    }
  });

  test('a featured artist added to the title changes the credits', () {
    final track = trackOf(1, 'Asu', artistId: '1');
    final edited = trackOf(1, 'Asu', artistId: '1', title: 'Song (feat. Nico)');
    expect(ArtistIdentities.didCreditsChange(track, edited), true);
  });

  test('random edits, additions and removals end up like a fresh library', () {
    final random = math.Random(7);
    const names = ['Nico', 'NICO', 'Asu', 'Kanji', 'Asu, Nico', 'Other', 'The Nico Trio, Other', 'Asu Band, Nico'];
    const ids = [null, null, '1', '2', '3', '1; 2'];
    E pick<E>(List<E> items) => items[random.nextInt(items.length)];
    TrackExtended randomTrack(int id) {
      final artistId = pick(ids);
      return trackOf(
        id,
        pick(names),
        artistId: artistId,
        artists: artistId == '1; 2' ? 'Asu; Nico' : null,
        albumArtist: pick(['', 'Nico', 'Kanji']),
        albumArtistId: pick([null, '1', '2']),
        title: pick(['One', 'Two', 'One (feat. Kanji Band)']),
      );
    }

    int regroupsCount = 0;
    for (int round = 0; round < 150; round++) {
      final tracks = {for (int id = 0; id < 12; id++) id: randomTrack(id)};
      final group = groupOf(tracks.values.toList());
      for (int step = 0; step < 6; step++) {
        final editedIds = {random.nextInt(14), random.nextInt(14)};
        final changes = <TrackExtended, TrackExtended?>{};
        bool didCreditsChange = false;
        for (final id in editedIds) {
          final oldTrack = tracks[id];
          final newTrack = randomTrack(id);
          changes[newTrack] = oldTrack;
          tracks[id] = newTrack;
          didCreditsChange = didCreditsChange || (oldTrack == null ? ArtistIdentities.hasArtistIds(newTrack) : ArtistIdentities.didCreditsChange(oldTrack, newTrack));
        }
        final groupChanges = group.updateTracksSync(changes, albumIdentifiers);
        final identitiesBefore = group.artistIdentities;
        final tracksByPath = {for (final track in tracks.values) track.path: track};
        final allTracks = tracks.values.map((track) => track.asTrack()).toList();
        if (didCreditsChange) group.updateArtistIdentities(allTracks, (track) => tracksByPath[track.path]!, groupChanges);
        if (!identical(group.artistIdentities, identitiesBefore)) regroupsCount++;

        final fresh = groupOf(tracks.values.toList());
        expect(group.artistIdentities.isSameAs(fresh.artistIdentities), true, reason: 'round $round step $step');
        for (final (map, freshMap) in [(group.mainMapArtists, fresh.mainMapArtists), (group.mainMapAlbumArtists, fresh.mainMapAlbumArtists)]) {
          expect(map.value.length, freshMap.value.length, reason: 'round $round step $step');
          for (final e in freshMap.value.entries) {
            expect(map.value[e.key], unorderedEquals(e.value), reason: 'round $round step $step ${e.key}');
            final artist = map.value.keys.firstWhere((artist) => artist.libraryKey == e.key.libraryKey);
            final hasSameNames = artist.mbId == null || artist.hasSameNamesAs(e.key);
            expect(hasSameNames, true, reason: 'round $round step $step names of ${e.key}');
          }
        }
      }
    }
    expect(regroupsCount, greaterThan(100));
  });

  group('in the library', () {
    final indexer = Indexer.inst;

    void fillLibrary(List<TrackExtended> tracks) {
      indexer.allTracksMappedByPath = {for (final track in tracks) track.path: track};
      indexer.tracksInfoList.value = tracks.map((track) => track.asTrack()).toList();
      indexer.mainMapsGroup.fillAll(indexer.tracksInfoList.value, (track) => track.toTrackExt(), settings.albumIdentifiers.value);
      SearchSortController.inst.sortMedia(MediaType.artist);
    }

    Iterable<String> listedArtists() => SearchSortController.inst.artistSearchList.value.map((artist) => '$artist');

    test('editing ids in the files splits, merges and renames the listed artists', () async {
      fillLibrary([]);
      String pathOf(int id) => '${dir.path}${Platform.pathSeparator}$id.mp3';
      void write(int id, String artist, String artistId) {
        final tags = FTags.edit(
          path: '',
          artwork: FArtwork(),
          artist: artist,
          extraTags: {TagLibField.MUSICBRAINZ_ARTISTID: artistId},
        );
        expect(TagLibRes.writeSync(pathOf(id), newPropertiesMap: tags.toTagLibMap(), ratingPercentage: null, artwork: null, chapters: null), isNull);
      }

      Future<void> edit(int id, String artist, String artistId) async {
        write(id, artist, artistId);
        final track = PhysicalMedia.fromTrack(Track.explicit(pathOf(id)));
        await indexer.reindexTracks(tracks: [track], onProgress: (_) {}, onFinish: (_) {});
      }

      for (final (id, artist, artistId) in const [(1, 'Nico', 'a'), (2, 'Nico', 'a'), (3, 'Asu', '')]) {
        File('test/fixtures/audio/rating.mp3').copySync(pathOf(id));
        write(id, artist, artistId);
      }
      await indexer.convertPathsToTracksAndAddToLists([pathOf(1), pathOf(2), pathOf(3)]);
      expect(listedArtists(), ['Asu', 'Nico (a)']);

      await edit(2, 'Nico', 'b');
      expect(listedArtists(), ['Asu', 'Nico (a)', 'Nico (b)']);
      expect(describe(indexer.mainMapArtists.value)['Nico (b)'], ['2']);

      await edit(3, 'Asu', 'b');
      expect(listedArtists(), ['Asu (b)', 'Nico (a)']);
      expect(describe(indexer.mainMapArtists.value)['Asu (b)'], ['2', '3']);

      await edit(2, 'Nico', '');
      expect(listedArtists(), ['Asu (b)', 'Nico (a)']);
      expect(describe(indexer.mainMapArtists.value)['Nico (a)'], ['1', '2']);
    });

    test('removing the last track of an id joins the rest again', () async {
      final first = trackOf(1, 'Nico', artistId: 'a');
      final second = trackOf(2, 'Nico', artistId: 'b');
      final untagged = trackOf(3, 'Nico');
      fillLibrary([first, second, untagged]);
      expect(listedArtists(), unorderedEquals(['Nico (a)', 'Nico (b)', 'Nico']));

      await indexer.removeTracksFromLibrary([second.asTrack()], isFromDelete: false);
      expect(listedArtists(), ['Nico (a)']);
      expect(describe(indexer.mainMapArtists.value), {
        'Nico (a)': ['1', '3'],
      });
    });

    test('artists are found by any of their names', () async {
      await HistoryController.inst.prepareHistoryFile();
      fillLibrary([
        trackOf(1, 'Romaji', artistId: 'c'),
        trackOf(2, 'Kanji', artistId: 'c'),
        trackOf(3, 'Kanji', artistId: 'c'),
        trackOf(4, 'Other'),
      ]);
      final searchController = SearchSortController.inst;
      final artistTempList = searchController.artistSearchTemp;
      Future<List<String>> waitForResults() async {
        for (int i = 0; i < 300 && artistTempList.value.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return artistTempList.value.map((artist) => '$artist').toList();
      }

      settings.activeSearchMediaTypes.replace([MediaType.track, MediaType.artist]);
      await searchController.prepareResources(); // -- like opening the search bar
      searchController.searchAll('romaji');
      expect(await waitForResults(), ['Kanji (c)']);
      for (int i = 0; i < 300 && searchController.trackSearchTemp.value.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(searchController.trackSearchTemp.value, isNotEmpty);
      expect(searchController.isTempSectionWeakR(MediaType.artist), false);

      artistTempList.value = [];
      await searchController.refreshPortsIfNecessary(); // -- like after a library change
      expect(await waitForResults(), ['Kanji (c)']);
    });
  });

  group('images', () {
    setUp(() => settings.imageSourceArtist.replace([LibraryImageSource.cache]));

    File save(ArtistIdentifier artist, List<int> bytes) {
      final file = NetworkArtworkInfo.artist(artist).toArtworkLocation();
      file.createSync(recursive: true);
      return file..writeAsBytesSync(bytes);
    }

    List<int>? shown(ArtistIdentifier artist) => NetworkArtworkInfo.artist(artist).toArtworkIfExistsAndValidAndEnabled()?.readAsBytesSync();

    test('separated artists keep the old image until one gets its own', () {
      save(ArtistIdentifier('Nico'), [1]);
      final first = ArtistIdentifier('Nico', mbId: 'a', isNameShared: true);
      final second = ArtistIdentifier('Nico', mbId: 'b', isNameShared: true);
      expect([shown(first), shown(second)], [[1], [1]]);

      save(first, [2]);
      expect([shown(first), shown(second), shown(ArtistIdentifier('Nico'))], [[2], [1], [1]]);
    });

    test('a merged artist shows the image saved for another of its names', () {
      save(ArtistIdentifier('Asu'), [3]);
      final merged = ArtistIdentifier('Akari', mbId: 'c', aliases: ['Asu']);
      expect(shown(merged), [3]);

      save(merged, [4]);
      expect(shown(merged), [4]);
    });

    test('removing the image of a merged artist hides the one of its other name', () async {
      save(ArtistIdentifier('Old'), [5]);
      final merged = ArtistIdentifier('New', mbId: 'd', aliases: ['Old']);
      await NetworkArtworkInfo.artist(merged).toManager().setArtworkFile(null, null);
      expect(shown(merged), isNull);
      expect(shown(ArtistIdentifier('Old')), [5]);
    });
  });
}
