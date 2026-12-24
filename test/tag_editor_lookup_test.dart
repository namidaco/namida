// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/text_suggestions_provider.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('last.fm page of the typed tags', () {
    String? urlOf({String? albumArtist, String? artist, String? album, String? title}) => NetworkArtworkInfo.ofTagTexts(
      albumArtist: albumArtist,
      artist: artist,
      album: album,
      title: title,
    )?.toLastfmUrl();

    test('album artist goes first, the artist is used without it', () {
      expect(urlOf(albumArtist: 'Metallica', artist: 'Guest', album: 'Master of Puppets', title: 'Orion'), 'https://www.last.fm/music/Metallica/Master%20of%20Puppets/+images');
      expect(urlOf(albumArtist: '', artist: 'Metallica', album: 'Master of Puppets', title: 'Orion'), 'https://www.last.fm/music/Metallica/Master%20of%20Puppets/+images');
    });

    test('only the first of several artists', () {
      final separator = ' ${settings.trackArtistsSeparators.value.first} ';
      expect(urlOf(artist: 'Fairuz${separator}Ziad', album: 'Kifak Inta'), 'https://www.last.fm/music/Fairuz/Kifak%20Inta/+images');
    });

    test('the title takes the place of a missing album, with the track artist', () {
      for (final album in [null, '', UnknownTags.ALBUM]) {
        expect(urlOf(albumArtist: 'Various Artists', artist: 'Burial', album: album, title: 'Archangel'), 'https://www.last.fm/music/Burial/Archangel/+images');
      }
    });

    test('nothing to look for', () {
      expect(urlOf(artist: '', album: 'AM', title: 'x'), isNull);
      expect(urlOf(artist: UnknownTags.ARTIST, albumArtist: UnknownTags.ALBUMARTIST, album: 'AM'), isNull);
      expect(urlOf(artist: 'Burial', album: '', title: ''), isNull);
    });
  });

  group('genre suggestions of the edited tracks', () {
    TrackExtended build(String name, {required String artist, required String album, required List<String> genres}) => kDummyExtendedTrack.copyWith(
      path: '/music/$name.mp3',
      title: name,
      originalArtist: artist,
      artistsList: [artist],
      originalAlbum: album,
      albumsList: [album],
      albumsIdentifiersWrappers: AlbumIdentifierWrapper.fromAlbums(
        albums: [album],
        albumArtist: artist,
        year: '',
        mbAlbumId: '',
        mbAlbumArtistId: '',
      ),
      genresList: genres,
      generatePathHash: false,
    );

    final edited = build('edited', artist: 'Mili', album: 'Miracle Milk', genres: [UnknownTags.GENRE]);
    final unknown = build('unknown', artist: UnknownTags.ARTIST, album: UnknownTags.ALBUM, genres: [UnknownTags.GENRE]);

    setUpAll(() {
      final library = [
        edited,
        unknown,
        for (int i = 0; i < 9; i++) build('pop$i', artist: 'Other', album: 'Other Album', genres: ['Pop']),
        for (int i = 0; i < 9; i++) build('lost$i', artist: UnknownTags.ARTIST, album: UnknownTags.ALBUM, genres: ['Noise']),
        for (int i = 0; i < 3; i++) build('art$i', artist: 'Mili', album: 'Mag Mell', genres: ['Art Pop']),
        build('milk1', artist: 'Mili', album: 'Miracle Milk', genres: ['Classical Crossover', 'Electronic']),
        build('milk2', artist: 'Mili', album: 'Miracle Milk', genres: ['Electronic']),
      ];
      for (final trExt in library) {
        final track = trExt.asTrack();
        Indexer.inst.allTracksMappedByPath[trExt.path] = trExt;
        for (final album in trExt.albumsIdentifiersModified) {
          (Indexer.inst.mainMapAlbums.value[album] ??= []).add(track);
        }
        for (final artist in trExt.getArtists()) {
          (Indexer.inst.mainMapArtists.value[artist] ??= []).add(track);
        }
        for (final genre in trExt.genresList) {
          (Indexer.inst.mainMapGenres.value[genre] ??= []).add(track);
        }
      }
    });

    List<String> suggestionsFor(List<TrackExtended>? editedTracks, {String query = '', bool isTyped = false}) {
      final values = TextSuggestionsProvider(editedTracks: editedTracks).valuesFor(TextSuggestionsSource.genre);
      final indices = TextSuggestionsMatcher.filter(values: values, query: query, filterItemValues: isTyped);
      return indices.map(values.valueAt).toList();
    }

    test('album genres, then artist genres, then the library, each once', () {
      expect(suggestionsFor([edited]), ['Electronic', 'Classical Crossover', 'Art Pop', 'Noise', 'Pop']);
    });

    test('still first while typing', () {
      expect(suggestionsFor([edited], query: 'po', isTyped: true), ['Pop', 'Art Pop']);
      expect(suggestionsFor([edited], query: 'e', isTyped: true).first, 'Electronic');
    });

    test('unknown artist and album add nothing', () {
      expect(suggestionsFor([unknown]), suggestionsFor(null));
    });

    test('several tracks', () {
      expect(suggestionsFor([edited, unknown]), suggestionsFor([edited]));
    });

    test('other fields are left as they were', () {
      final withTracks = TextSuggestionsProvider(editedTracks: [edited]).valuesFor(TextSuggestionsSource.artist);
      expect(withTracks.values, TextSuggestionsProvider().valuesFor(TextSuggestionsSource.artist).values);
      expect(TextSuggestionsProvider(editedTracks: [edited]).canSuggest(TextSuggestionsSource.title), isFalse);
    });
  });
}
