// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/split_config.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/namida_converter_ext.dart';

void main() {
  final splitConfig = SplitArtistGenreConfigsWrapper(
    dbPath: '',
    artistsConfig: ArtistsSplitConfig(addFeatArtist: true, separators: const [',', ';'], separatorsBlacklist: const []),
    genresConfig: GenresSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    albumConfig: AlbumsSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    generalConfig: GeneralSplitConfig(),
  );

  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_artist_albums');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  setUp(() {
    settings.albumIdentifiers.replace([AlbumIdentifier.albumName]);
    settings.activeAlbumTypes.update((types) => types.clear());
    settings.additionalReleaseTypesFilter.update((types) => types.clear());
  });

  int id = 0;
  TrackExtended trackOf(
    String artist, {
    String albumArtist = '',
    String releaseType = '',
    int trackNo = 0,
    String album = 'Album',
    String? artistId,
    String? albumArtistId,
  }) {
    final json = {
      'originalArtist': artist,
      'originalAlbum': album,
      'albumArtist': albumArtist,
      'releaseType': releaseType,
      'trackNo': trackNo,
      'extraTags': {
        TagLibField.MUSICBRAINZ_ARTISTID: ?artistId,
        TagLibField.MUSICBRAINZ_ALBUMARTISTID: ?albumArtistId,
      },
    };
    return TrackExtended.fromJson('/music/${id++}.mp3', json, splitConfig: splitConfig);
  }

  List<Track> fillLibrary(List<TrackExtended> tracks) {
    Indexer.inst.allTracksMappedByPath = {for (final track in tracks) track.path: track};
    final allTracks = tracks.map((track) => track.asTrack()).toList();
    Indexer.inst.mainMapsGroup.fillAll(allTracks, (track) => track.toTrackExt(), settings.albumIdentifiers.value);
    return allTracks;
  }

  group('album artist of', () {
    final cases = <String, ({String artist, List<TrackExtended> tracks, bool expected})>{
      'an album artist with other credited artists': (artist: 'Dean', tracks: [trackOf('Alias', albumArtist: 'Dean'), trackOf('Other', albumArtist: 'Dean')], expected: true),
      'a guest on an album of someone else': (artist: 'Guest', tracks: [trackOf('Guest', albumArtist: 'Dean'), trackOf('Dean', albumArtist: 'Dean')], expected: false),
      'a guest on all tracks of someone else': (artist: 'Guest', tracks: [trackOf('Guest', albumArtist: 'Dean')], expected: false),
      'a shorter name of the album artist': (artist: 'Snoop Dogg', tracks: [trackOf('Snoop Dogg', albumArtist: 'Snoop Doggy Dogg')], expected: true),
      'the album artist in another case': (artist: 'dean', tracks: [trackOf('dean', albumArtist: 'DEAN')], expected: true),
      'one of the split album artists': (artist: 'Dean', tracks: [trackOf('Dean', albumArtist: 'Other, Dean')], expected: true),
      'one name of an unsplit album artist': (artist: 'Dean', tracks: [trackOf('Dean', albumArtist: 'Other & Dean')], expected: true),
      'a name with symbols in an unsplit album artist': (artist: 'P!nk (A+B)', tracks: [trackOf('P!nk (A+B)', albumArtist: 'P!nk (A+B) - Other')], expected: true),
      'a non latin name in an unsplit album artist': (artist: '明透', tracks: [trackOf('明透', albumArtist: '明透 & ASU')], expected: true),
      'the artist of all tracks without an album artist': (artist: 'Dean', tracks: [trackOf('Dean'), trackOf('Dean, Guest')], expected: true),
      'the artist of some tracks without an album artist': (artist: 'Dean', tracks: [trackOf('Dean'), trackOf('Guest')], expected: false),
      'an album artist on some of the tracks': (artist: 'Dean', tracks: [trackOf('Dean'), trackOf('Other', albumArtist: 'Dean')], expected: true),
      'the artist of all tracks when some have another album artist': (artist: 'Dean', tracks: [trackOf('Dean'), trackOf('Dean', albumArtist: 'Other')], expected: false),
    };
    for (final e in cases.entries) {
      final (:artist, :tracks, :expected) = e.value;
      test(e.key, () {
        final albumTracks = fillLibrary(tracks);
        expect(ArtistIdentifier(artist).isAlbumArtistOf(albumTracks), expected);
      });
    }

    test('an artist with the same name and another id', () {
      final albumTracks = fillLibrary([trackOf('Nico', artistId: 'a', albumArtist: 'Nico', albumArtistId: 'b')]);
      expect(ArtistIdentifier('Nico', mbId: 'a').isAlbumArtistOf(albumTracks), false);
      expect(ArtistIdentifier('Nico', mbId: 'b').isAlbumArtistOf(albumTracks), true);
    });

    test('an artist credited by another of its names', () {
      final albumTracks = fillLibrary([trackOf('Kanji', artistId: 'a', albumArtist: 'Romaji', albumArtistId: 'a')]);
      final artist = albumTracks.single.toTrackExt().getArtists().single;
      expect(artist.isAlbumArtistOf(albumTracks), true);
    });
  });

  group('release types', () {
    AlbumType typeOf(List<String> releaseTypes, {int trackNo = 0}) {
      final albumTracks = fillLibrary(releaseTypes.map((releaseType) => trackOf('A', releaseType: releaseType, trackNo: trackNo)).toList());
      final type = AlbumsFromMaps.albumTypeOfTracks(albumTracks);
      final reversedType = AlbumsFromMaps.albumTypeOfTracks(albumTracks.reversed.toList());
      expect(reversedType, type, reason: '$releaseTypes reversed');
      return type;
    }

    test('are read the same whatever the tracks are sorted by', () {
      expect(typeOf(['']), AlbumType.single);
      expect(typeOf([''], trackNo: 3), AlbumType.normal);
      expect(typeOf(['', '']), AlbumType.normal);
      expect(typeOf(['Single']), AlbumType.single);
      expect(typeOf(['EP', 'EP']), AlbumType.ep);
      expect(typeOf(['', 'ep; live']), AlbumType.ep);
      expect(typeOf(['live; single']), AlbumType.single);
      expect(typeOf(['compilation']), AlbumType.normal);
      expect(typeOf(['album', 'single']), AlbumType.normal);
      expect(typeOf(['single', 'ep', 'live']), AlbumType.ep);
    });

    test('filter the albums', () {
      const releaseTypes = {
        'studio album': 'album',
        'live album': 'Album; Live',
        'live compilation': 'album;live;compilation',
        'studio ep': 'ep',
        'live ep': 'ep; live',
        'live only': 'live',
        'untagged': '',
      };
      fillLibrary([
        for (final e in releaseTypes.entries) ...[
          trackOf('A', album: e.key, releaseType: e.value),
          trackOf('A', album: e.key, releaseType: e.value),
        ],
      ]);
      expect(SearchSortController.getAdditionalReleaseTypes(), ['compilation', 'live']);

      List<String> shown({Map<AlbumType, bool> types = const {}, Map<String, bool> additional = const {}}) {
        settings.activeAlbumTypes.update(
          (activeTypes) => activeTypes
            ..clear()
            ..addAll(types),
        );
        settings.additionalReleaseTypesFilter.update(
          (activeTypes) => activeTypes
            ..clear()
            ..addAll(additional),
        );
        final test = SearchSortController.createAlbumFilterTest();
        final albums = Indexer.inst.mainMapAlbums.value.entries;
        return albums.where((e) => test == null || test(e.value)).map((e) => e.key.album).toList();
      }

      expect(shown(), releaseTypes.keys);
      expect(shown(additional: {'live': true}), ['live album', 'live compilation', 'live ep', 'live only']);
      expect(shown(additional: {'live': false}), ['studio album', 'studio ep', 'untagged']);
      expect(shown(additional: {'live': true, 'compilation': false}), ['live album', 'live ep', 'live only']);
      expect(shown(additional: {'live': true, 'compilation': true}), ['live album', 'live compilation', 'live ep', 'live only']);
      expect(shown(types: {AlbumType.normal: false}, additional: {'live': true}), ['live ep']);
      expect(shown(types: {AlbumType.normal: false, AlbumType.single: false}), ['studio ep', 'live ep']);
      expect(shown(types: {AlbumType.normal: true, AlbumType.ep: true, AlbumType.single: true}), releaseTypes.keys);

      shown(additional: {'removed type': false});
      expect(SearchSortController.getAdditionalReleaseTypes(), ['compilation', 'live', 'removed type']);
    });
  });
}
