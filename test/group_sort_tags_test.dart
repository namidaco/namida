// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

void main() {
  final splitConfig = SplitArtistGenreConfigsWrapper(
    dbPath: '',
    artistsConfig: ArtistsSplitConfig(addFeatArtist: true, separators: const ['&', ';'], separatorsBlacklist: const []),
    genresConfig: GenresSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    albumConfig: AlbumsSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    generalConfig: GeneralSplitConfig(),
  );

  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_group_sort_tags');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  int pathCounter = 0;

  Track trackOf({String artist = '', String album = '', String albumArtist = '', String composer = '', FTagsSortInfo? sortInfo}) {
    pathCounter++;
    final trExt = TrackExtended.derive(
      splitConfig: splitConfig,
      mbAlbumId: '',
      mbAlbumArtistId: '',
      title: 'Title',
      originalArtist: artist,
      originalAlbum: album,
      albumArtist: albumArtist,
      originalGenre: '',
      originalStyle: '',
      originalMood: '',
      composer: composer,
      trackNo: 0,
      trackTo: 0,
      durationMS: 0,
      year: 0,
      yearText: '',
      size: 0,
      dateAdded: 0,
      dateModified: 0,
      path: '/group_sort_tags/$pathCounter.mp3',
      comment: '',
      description: '',
      synopsis: '',
      bitrate: 0,
      sampleRate: 0,
      bits: 0,
      isLossless: null,
      format: '',
      channels: '',
      discNo: 0,
      discTo: 0,
      discSubtitle: null,
      language: '',
      lyrics: '',
      label: '',
      releaseType: '',
      bpm: null,
      musicalKey: '',
      explicitStatus: null,
      rating: 0.0,
      originalTags: null,
      gainData: null,
      sortInfo: sortInfo,
      multiValues: null,
      hashKey: null,
      extraTags: null,
      chapters: null,
      isVideo: false,
      server: null,
      serverFolder: null,
      serverVideos: null,
      hasNoEmbeddedArtwork: false,
    );
    Indexer.inst.allTracksMappedByPath[trExt.path] = trExt;
    return trExt.asTrack();
  }

  group('group sort tag names the same artist as the name sort', () {
    test('a genre whose first track has no artist sort tag falls back to the name sort', () {
      final rock = [
        trackOf(artist: 'Adele'),
        trackOf(artist: 'Ben Folds', sortInfo: FTagsSortInfo.orNull(artist: 'Folds, Ben')),
      ];
      expect(rock.getArtistSortTag(), isNull);
    });

    test('a partly tagged album takes the tag from another track of the same artist', () {
      final album = [
        trackOf(artist: 'Ben Folds', album: 'Rockin'),
        trackOf(artist: 'Ben Folds', album: 'Rockin', sortInfo: FTagsSortInfo.orNull(artist: 'Folds, Ben')),
      ];
      expect(album.getArtistSortTag(), 'Folds, Ben');
    });

    test('a compilation takes the first track artist tag only', () {
      final compilation = [
        trackOf(artist: 'Ben Folds', album: 'Now', sortInfo: FTagsSortInfo.orNull(artist: 'Folds, Ben')),
        trackOf(artist: 'Adele', album: 'Now', sortInfo: FTagsSortInfo.orNull(artist: 'Adele')),
      ];
      expect(compilation.getArtistSortTag(), 'Folds, Ben');
    });

    test('album artist and composer read the first non-empty value', () {
      final tracks = [
        trackOf(),
        trackOf(albumArtist: 'Ben Folds', composer: 'Bach'),
        trackOf(albumArtist: 'Ben Folds', composer: 'Bach', sortInfo: FTagsSortInfo.orNull(albumArtist: 'Folds, Ben', composer: 'Bach, Johann Sebastian')),
        trackOf(albumArtist: 'Adele', composer: 'Mozart', sortInfo: FTagsSortInfo.orNull(albumArtist: 'Adele', composer: 'Mozart, Wolfgang Amadeus')),
      ];
      expect(tracks.getAlbumArtistSortTag(), 'Folds, Ben');
      expect(tracks.getComposerSortTag(), 'Bach, Johann Sebastian');

      final otherOnly = [
        trackOf(albumArtist: 'Ben Folds', composer: 'Bach'),
        trackOf(albumArtist: 'Adele', composer: 'Mozart', sortInfo: FTagsSortInfo.orNull(albumArtist: 'Adele', composer: 'Mozart, Wolfgang Amadeus')),
      ];
      expect(otherOnly.getAlbumArtistSortTag(), isNull);
      expect(otherOnly.getComposerSortTag(), isNull);
    });

    test('album sort tag comes from the first track album', () {
      final tracks = [
        trackOf(album: 'Yoru'),
        trackOf(album: 'Yoru', sortInfo: FTagsSortInfo.orNull(album: 'Yoru (sort)')),
        trackOf(album: 'Other', sortInfo: FTagsSortInfo.orNull(album: 'Other (sort)')),
      ];
      expect(tracks.getAlbumSortTag(), 'Yoru (sort)');
      expect(tracks.sublist(2).getAlbumSortTag(), 'Other (sort)');
    });

    test('a first track without the field never matches another track', () {
      final tracks = [
        trackOf(album: ''),
        trackOf(album: 'Yoru', sortInfo: FTagsSortInfo.orNull(album: 'Yoru (sort)')),
      ];
      expect(tracks.getAlbumSortTag(), isNull);
    });
  });

  group('artists pages own sort tag', () {
    String? labelOf(MediaType artistType, GroupSortType sort, String name, List<Track> tracks) {
      final artist = ArtistIdentifier(name);
      Indexer.inst.getArtistMapFor(artistType).value[artist] = tracks;
      settings.updateGroupSorting(artistType, SortChain.of([sort]));
      return SearchSortController.inst.getArtistsSortLabelResolver(artistType)?.call(artist);
    }

    test('comes only from tracks credited to that artist alone', () {
      final benFoldsTracks = [
        trackOf(artist: 'Adele & Ben Folds', sortInfo: FTagsSortInfo.orNull(artist: 'Adele & Folds, Ben')),
        trackOf(artist: 'Ben Folds', sortInfo: FTagsSortInfo.orNull(artist: 'Folds, Ben')),
      ];
      expect(labelOf(MediaType.artist, GroupSortType.artistSort, 'Ben Folds', benFoldsTracks), 'F');
      expect(labelOf(MediaType.artist, GroupSortType.artistSort, 'Ben Folds', benFoldsTracks.sublist(0, 1)), 'B');
    });

    test('album artist and composer pages read their own single credits', () {
      final tracks = [
        trackOf(albumArtist: 'Ben Folds', composer: 'Johann Bach', sortInfo: FTagsSortInfo.orNull(albumArtist: 'Folds, Ben', composer: 'Bach, Johann')),
      ];
      expect(labelOf(MediaType.albumArtist, GroupSortType.albumArtistSort, 'Ben Folds', tracks), 'F');
      expect(labelOf(MediaType.composer, GroupSortType.composerSort, 'Johann Bach', tracks), 'B');
    });
  });

  test('sort tag sorts show the normal names', () {
    final tracks = [
      trackOf(
        artist: 'Ben Folds',
        album: 'Rockin',
        albumArtist: 'Various',
        composer: 'Johann Bach',
        sortInfo: FTagsSortInfo.orNull(artist: 'Folds, Ben', album: 'Rockin (sort)', albumArtist: 'ZZZZZ Tribute', composer: 'Bach, Johann'),
      ),
    ];
    const shownNames = {
      GroupSortType.artistSort: 'Ben Folds',
      GroupSortType.albumSort: 'Rockin',
      GroupSortType.albumArtistSort: 'Various',
      GroupSortType.composerSort: 'Johann Bach',
    };
    for (final e in shownNames.entries) {
      final resolver = SearchSortController.inst.getGroupSortExtraTextResolver(e.key);
      expect(resolver?.call(tracks), e.value, reason: '${e.key}');
    }
  });

  group('sort lists', () {
    const sortTagOfNameSort = {
      GroupSortType.album: GroupSortType.albumSort,
      GroupSortType.albumArtist: GroupSortType.albumArtistSort,
      GroupSortType.artistsList: GroupSortType.artistSort,
      GroupSortType.composer: GroupSortType.composerSort,
    };
    final sortTags = sortTagOfNameSort.values.toSet();
    const shuffles = {GroupSortType.shuffle, GroupSortType.shuffleDaily};

    final lists = {
      'albums': GroupSortType.forAlbums(),
      'artists': GroupSortType.forArtists(MediaType.artist),
      'album artists': GroupSortType.forArtists(MediaType.albumArtist),
      'composers': GroupSortType.forArtists(MediaType.composer),
      'genres': GroupSortType.forGenres(MediaType.genre),
      'styles': GroupSortType.forGenres(MediaType.style),
      'languages': GroupSortType.forLanguages(),
    };

    test('every name sort has its sort tag', () {
      for (final e in lists.entries) {
        for (final nameSort in sortTagOfNameSort.keys) {
          if (e.value.contains(nameSort)) expect(e.value, contains(sortTagOfNameSort[nameSort]), reason: '${e.key} $nameSort');
        }
      }
    });

    test('sort tags sit at the bottom, before the shuffles', () {
      for (final e in lists.entries) {
        final withoutShuffles = e.value.where((s) => !shuffles.contains(s)).toList();
        final firstSortTagIndex = withoutShuffles.indexWhere(sortTags.contains);
        expect(withoutShuffles.sublist(firstSortTagIndex).every(sortTags.contains), isTrue, reason: e.key);
      }
    });
  });
}
