// by claude
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:history_manager/history_manager.dart';

import 'package:namida/class/queue_insertion.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/generators_controller.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/lyrics_search_utils/lrc_search_utils_selectable.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

void main() {
  late Directory dir;
  final tracks = <String, Track>{};
  late final List<Track> libraryTracks;

  final splitConfig = SplitArtistGenreConfigsWrapper(
    dbPath: '',
    artistsConfig: ArtistsSplitConfig(addFeatArtist: true, separators: const [';'], separatorsBlacklist: const []),
    genresConfig: GenresSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    albumConfig: AlbumsSplitConfig(separators: const [';'], separatorsBlacklist: const []),
    generalConfig: GeneralSplitConfig(),
  );

  const untagged = {
    'title': 'T',
    'originalArtist': UnknownTags.ARTIST,
    'originalAlbum': UnknownTags.ALBUM,
    'originalGenre': UnknownTags.GENRE,
    'composer': UnknownTags.COMPOSER,
  };
  const tagged = {
    'title': 'T',
    'originalArtist': 'Artist',
    'originalAlbum': 'Album',
    'albumArtist': 'Album Artist',
    'originalGenre': 'Genre',
    'originalStyle': 'Style',
    'composer': 'Composer',
  };

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_unknown_tags_test');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';

    void add(String name, Map<String, dynamic> json) {
      final path = '${dir.path}${Platform.pathSeparator}$name.mp3';
      final track = Track.explicit(path);
      tracks[name] = track;
      Indexer.inst.allTracksMappedByPath[path] = TrackExtended.fromJson(path, json, splitConfig: splitConfig);
    }

    for (int i = 0; i < 6; i++) {
      add('untagged$i', untagged);
      add('tagged$i', tagged);
      add('albumless$i', {...untagged, 'originalGenre': 'Shared'});
    }
    add('feat', {...untagged, 'title': 'T (feat. Artist)'});
    final allTracks = tracks.values.toList();
    add('albumOnly', {...untagged, 'originalAlbum': 'Album'});
    add('artistOnly', {...untagged, 'originalArtist': 'Artist'});
    add('artists', {...tagged, 'originalArtist': 'A;B'});
    libraryTracks = allTracks;
    Indexer.inst.tracksInfoList.value = allTracks;
    Indexer.inst.mainMapsGroup.fillAll(allTracks, (tr) => tr.toTrackExt(), settings.albumIdentifiers.value);
  });
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {} // -- the listen time db is still open
  });

  group('similar tracks', () {
    Future<List<Track>> similarTo(String name, List<SimilarTracksSource> sources) {
      final insertion = QueueInsertion(numberOfTracks: 0, insertNext: true, similarSources: sources);
      return NamidaGenerator.inst.generateSimilarTracks(tracks[name]!, insertion);
    }

    const sources = <SimilarTracksSource>[.genre, .style, .artist, .albumArtist, .composer];
    for (final source in sources) {
      test('${source.name} of an untagged track matches nothing, a tagged one still does', () async {
        expect(await similarTo('untagged0', [source]), isEmpty);
        final similar = await similarTo('tagged0', [source]);
        final names = similar.map((tr) => tr.path.getFilenameWOExt);
        expect(names.where((e) => e.startsWith('tagged')), hasLength(3));
        expect(names.where((e) => !e.startsWith('tagged')), source == .artist ? ['feat'] : isEmpty);
      });
    }

    test('an artist found only in the title is still a match', () async {
      final similar = await similarTo('feat', [.artist]);
      expect(similar, hasLength(3));
      expect(similar.every((tr) => tr.path.getFilename.startsWith('tagged')), isTrue);
    });

    test('tracks without an album are not limited as one album', () async {
      final similar = await similarTo('albumless0', [.genre]);
      expect(similar, hasLength(5));
    });
  });

  test('stats leave the placeholders out', () async {
    final day = DateTime(2020, 1, 1, 12);
    final dayMS = day.millisecondsSinceEpoch;
    final listens = <TrackWithDate>[];
    for (final tr in libraryTracks) {
      listens.add(TrackWithDate(dateAdded: dayMS + listens.length * 60000, track: tr, source: TrackSource.local));
    }
    await HistoryController.inst.prepareHistoryFile();
    final historyMap = SplayTreeMap<int, List<TrackWithDate>>((date1, date2) => date2.compareTo(date1));
    historyMap[dayMS.toDaysSince1970()] = listens;
    HistoryController.inst.historyMap.value = historyMap;

    final stats = await StatsController.inst.local(DateRange(oldest: day, newest: day));
    expect(stats.totalListens, libraryTracks.length);
    expect(stats.topArtists.map((e) => (e.key.name, e.count)), [('Artist', 7)]);
    expect(stats.topAlbums.map((e) => e.key), ['Album']);
    expect(stats.topGenres.map((e) => e.key), unorderedEquals(['Genre', 'Shared']));
    expect(stats.uniqueArtists, 1);
    expect(stats.completedAlbums.map((e) => e.name), ['Album']);
    for (final (type, name) in const [(MediaType.composer, 'Composer'), (MediaType.albumArtist, 'Album Artist'), (MediaType.style, 'Style')]) {
      expect(stats.rankCategory(type).top.map((e) => e.key), [name], reason: type.name);
    }
  });

  group('lyrics search', () {
    LrcSearchUtilsSelectable utilsOf(String name) => LrcSearchUtilsSelectable(tracks[name]!.toTrackExt(), tracks[name]!);

    List<(String, String, bool)> queriesOf(String name) => utilsOf(name).searchDetailsQueries().map((e) => (e.artist, e.album, e.isTitleOnly)).toList();

    test('unknown values and repeated queries are never searched for', () {
      expect(queriesOf('untagged0'), [('', '', true)]);
      expect(queriesOf('feat'), [('', '', true)]);
      expect(queriesOf('albumOnly'), [('', '', true), ('', 'Album', true)]);
      expect(queriesOf('artistOnly'), [('Artist', '', false)]);
      expect(queriesOf('tagged0'), [('Artist', '', false), ('Artist', 'Album', false)]);
      expect(queriesOf('artists'), [('A;B', '', false), ('A;B', 'Album', false), ('A', '', false), ('A', 'Album', false)]);
    });

    test('google queries', () {
      expect(utilsOf('untagged0').searchQueriesGoogle(), ['T lyrics', 'T song lyrics']);
      expect(utilsOf('tagged0').searchQueriesGoogle(), ['T by Artist lyrics', 'T by Artist song lyrics']);
    });

    test('an unknown artist is left out of the manual search text', () {
      expect(utilsOf('untagged0').initialSearchTextHint, 'T');
      expect(utilsOf('tagged0').initialSearchTextHint, 'Artist - T');
    });
  });
}
