// by claude
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:history_manager/history_manager.dart';

import 'package:namida/class/history_stats.dart';
import 'package:namida/class/listener_type.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/tracks_info.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

typedef _Listen = (Track track, DateTime date, TrackSource source);

void main() {
  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_stats_page_test');
    AppDirs.USER_DATA = dir.path;
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  void setHistory(List<_Listen> listens) {
    listens.sort((a, b) => a.$2.compareTo(b.$2));
    final historyMap = SplayTreeMap<int, List<TrackWithDate>>((date1, date2) => date2.compareTo(date1));
    final tracksListens = ListensSortedMap<Track>();
    for (final (track, date, source) in listens) {
      final ms = date.millisecondsSinceEpoch;
      final dayListens = historyMap[ms.toDaysSince1970()] ??= [];
      dayListens.insert(0, TrackWithDate(dateAdded: ms, track: track, source: source));
      tracksListens.addElement(track, ms);
    }
    HistoryController.inst.historyMap.value = historyMap;
    HistoryController.inst.topTracksMapListens.value = tracksListens;
  }

  Future<HistoryStatsSnapshot<Track>> snapshotOf(DateTime oldest, DateTime newest, {HistoryStatsResolver<Track> resolver = const _TestResolver()}) {
    return HistoryStatsSnapshot.compute(
      history: HistoryController.inst,
      resolver: resolver,
      firstDay: oldest.toDaysSince1970(),
      lastDay: newest.toDaysSince1970(),
      dailyListenTime: const {},
      listenTimeKeys: const [],
    );
  }

  List<_Listen> listensOf(Track track, DateTime first, int count, {Duration every = const Duration(minutes: 5), TrackSource source = TrackSource.local}) => [
    for (int i = 0; i < count; i++) (track, first.add(every * i), source),
  ];

  Track trackOf(String name) => Track.explicit('/music/$name.mp3');

  group('compared period', () {
    test('a running year is compared with the same days of the year before', () {
      final now = DateTime(2026, 12, 24, 10);
      final running = StatsController.previousYearRange(2026, now: now);
      expect(running.oldest, DateTime(2025));
      expect(running.newest.toDaysSince1970(), DateTime(2025, 12, 24).toDaysSince1970());

      final finished = StatsController.previousYearRange(2025, now: now);
      expect(finished.oldest, DateTime(2024));
      expect(finished.newest.toDaysSince1970(), DateTime(2024, 12, 31).toDaysSince1970());

      final leapDay = StatsController.previousYearRange(2028, now: DateTime(2028, 2, 29));
      expect(leapDay.newest.toDaysSince1970(), DateTime(2027, 3).toDaysSince1970());
    });

    test('days that did not come yet do not count', () {
      final december = DateRange(oldest: DateTime(2026, 12), newest: DateTime(2027).subtract(const Duration(milliseconds: 1)));
      final running = StatsController.previousRange(december, now: DateTime(2026, 12, 11));
      expect(running.oldest, DateTime(2026, 11, 20));
      expect(running.newest.toDaysSince1970(), DateTime(2026, 11, 30).toDaysSince1970());

      final finished = StatsController.previousRange(december, now: DateTime(2027, 3));
      expect(finished.oldest, DateTime(2026, 10, 31));

      final sameDay = DateRange(oldest: DateTime(2026, 5, 10, 15), newest: DateTime(2026, 5, 10, 18));
      final dayBefore = StatsController.previousRange(sameDay, now: DateTime(2026, 6));
      expect(dayBefore.oldest, DateTime(2026, 5, 9));
      expect(dayBefore.newest.toDaysSince1970(), DateTime(2026, 5, 9).toDaysSince1970());
    });
  });

  test('ranks count every item, and the same listens share a rank', () async {
    final a = trackOf('a');
    final b = trackOf('b');
    final c = trackOf('c');
    final d = trackOf('d');
    setHistory([
      ...listensOf(a, DateTime(2026, 1, 1, 9), 5),
      ...listensOf(b, DateTime(2026, 1, 2, 9), 3),
      ...listensOf(c, DateTime(2026, 1, 3, 9), 3),
      ...listensOf(d, DateTime(2026, 1, 4, 9), 1),
    ]);
    final snapshot = await snapshotOf(DateTime(2026), DateTime(2026, 1, 31));
    expect([a, b, c, d, trackOf('other')].map(snapshot.rankOfItem), [1, 2, 2, 4, null]);
    expect(snapshot.computeMostPlayedListens(itemsPercentage: 10), 5);
    expect(snapshot.computeMostPlayedListens(itemsPercentage: 50), 8);
  });

  test('tracks behind a chart value match its listens', () async {
    final rock = trackOf('Rock_1994_128');
    final pop = trackOf('Pop_1999_320');
    final both = trackOf('Rock,Pop_2005_256');
    // -- 2026-03-01 is a sunday, listens outside the range never count
    setHistory([
      ...listensOf(rock, DateTime(2026, 3, 1, 6), 2),
      ...listensOf(pop, DateTime(2026, 3, 1, 6, 30), 3),
      ...listensOf(both, DateTime(2026, 3, 2, 23), 4, source: TrackSource.lastfm),
      ...listensOf(rock, DateTime(2026, 2, 1, 6), 9),
      ...listensOf(rock, DateTime(2026, 4, 5, 6), 9),
    ]);
    final snapshot = await snapshotOf(DateTime(2026, 3), DateTime(2026, 3, 31));
    final allListens = HistoryController.inst.topTracksMapListens.value;

    expect(snapshot.hours[6], 5);
    expect(snapshot.collectItemsListenedAt(allListens, hour: 6), [pop, rock]);
    expect(snapshot.collectItemsListenedAt(allListens, hour: 7), isEmpty);
    expect(snapshot.weekdays[0], 5);
    expect(snapshot.collectItemsListenedAt(allListens, weekday: 0), [pop, rock]);
    expect(snapshot.collectItemsListenedAt(allListens, weekday: 1), [both]);

    expect(snapshot.collectItemsOfSource(HistoryController.inst, TrackSource.lastfm), [both]);
    expect(snapshot.collectItemsOfSource(HistoryController.inst, TrackSource.local), [pop, rock]);

    expect(snapshot.collectItemsOfCategory(MediaType.genre, 'Rock'), [both, rock]);
    expect(snapshot.collectItemsOfCategory(MediaType.genre, 'Pop'), [both, pop]);
    expect(snapshot.collectItemsOutsideCategories(MediaType.genre, {'Pop'}), [both, rock]);

    final genres = snapshot.groupItems((track) => snapshot.resolver.genres(track));
    expect(genres.map((e) => (e.key, e.listens)), [('Pop', 7), ('Rock', 6)]);
    expect(genres.map((e) => e.items), [
      [both, pop],
      [both, rock],
    ]);

    expect(HistoryStatsSnapshot.peakMonthOf(snapshot.listensPerDay, snapshot.firstDay), null);
    final wholeSnapshot = await snapshotOf(DateTime(2026), DateTime(2026, 12, 31));
    expect(
      HistoryStatsSnapshot.peakMonthOf(wholeSnapshot.listensPerDay, wholeSnapshot.firstDay),
      (month: DateTime(2026, 2), listens: 9, firstListenDay: DateTime(2026, 2).toDaysSince1970()),
    );

    expect(snapshot.decades.map((e) => (e.key, e.count)), [(1990, 5), (2000, 4)]);
    expect(snapshot.collectItems((track) => snapshot.resolver.releaseYear(track) ~/ 10 * 10 == 1990), [pop, rock]);
    expect(snapshot.bitrateBuckets, [0, 2, 4, 3]);
    expect(snapshot.collectItems((track) => HistoryStatsSnapshot.bitrateBucketOf(snapshot.resolver.bitrate(track)) == 1), [rock]);
  });

  group('listener type', () {
    final previousYear = DateTime(2025);
    final year = DateTime(2026);

    Future<({ListenerType type, int percentage})?> typeOf(List<_Listen> listens, {List<_Listen> older = const []}) async {
      setHistory([...listens, ...older]);
      final snapshot = await snapshotOf(year, DateTime(2026, 12, 31));
      final previous = await snapshotOf(previousYear, DateTime(2025, 12, 31));
      return ListenerType.of(snapshot, previous: previous);
    }

    /// evenly over [tracksCount] tracks, one a day.
    List<_Listen> evenListens(DateTime first, int count, {int tracksCount = 50, int firstTrack = 0}) => [
      for (int i = 0; i < count; i++) (trackOf('t${firstTrack + i % tracksCount}'), first.add(Duration(days: i % 300, minutes: i)), TrackSource.local),
    ];

    final noon = DateTime(2026, 1, 2, 12);
    final olderNoon = DateTime(2025, 1, 2, 12);

    test('too few listens have none', () async {
      expect(await typeOf(evenListens(noon, 60)), null);
    });

    test('an even listener is an all-rounder', () async {
      final older = evenListens(olderNoon, 200);
      expect(await typeOf(evenListens(noon, 200), older: older), (type: ListenerType.allRounder, percentage: 0));
    });

    test('new artists make an explorer, but not in the first year', () async {
      final listens = evenListens(noon, 200, firstTrack: 20);
      final older = evenListens(olderNoon, 200);
      expect(await typeOf(listens, older: older), (type: ListenerType.explorer, percentage: 40));
      expect((await typeOf(listens))?.type, ListenerType.allRounder);
    });

    test('hours and repeated tracks', () async {
      final older = evenListens(olderNoon, 200);
      final night = await typeOf(evenListens(DateTime(2026, 1, 2, 1), 100) + evenListens(noon, 100), older: older);
      expect(night, (type: ListenerType.nightOwl, percentage: 50));
      final morning = await typeOf(evenListens(DateTime(2026, 1, 2, 5), 100) + evenListens(noon, 100), older: older);
      expect(morning, (type: ListenerType.earlyBird, percentage: 50));
      final loyal = await typeOf(evenListens(noon, 100) + listensOf(trackOf('t1'), noon, 300, every: const Duration(days: 1)), older: older);
      expect(loyal?.type, ListenerType.loyal);
    });
  });

  test('forgotten tracks of the whole history skip the ones not in the library', () {
    final loved = trackOf('loved');
    final deleted = trackOf('deleted');
    final recent = trackOf('recent');
    final lastWeek = DateTime.now().subtract(const Duration(days: 7));
    setHistory([
      ...listensOf(loved, DateTime(2020), 8),
      ...listensOf(deleted, DateTime(2020), 9),
      ...listensOf(recent, lastWeek, 4),
    ]);
    for (final track in [loved, recent]) {
      Indexer.inst.allTracksMappedByPath[track.path] = kDummyExtendedTrack.copyWith(path: track.path, generatePathHash: false);
    }
    expect(ForgottenTracksCollector.ofWholeHistory().map((e) => (e.track, e.listens)), [(loved, 8)]);
  });
}

/// reads everything from the file name: `Genre,Genre_year_bitrate`, or a name that is its own artist.
class _TestResolver extends HistoryStatsResolver<Track> {
  const _TestResolver();

  static List<String> _partsOf(Track item) => item.path.getFilenameWOExt.split('_');

  @override
  int durationSeconds(Track item) => 180;

  @override
  List<ArtistIdentifier> artists(Track item) => [ArtistIdentifier(_partsOf(item).first)];

  @override
  List<String> genres(Track item) => _partsOf(item).first.split(',');

  @override
  List<Object> categoryKeys(Track item, MediaType type) => genres(item);

  @override
  String categoryName(Object categoryKey) => categoryKey as String;

  @override
  String? album(Track item) => null;

  @override
  int releaseYear(Track item) => int.tryParse(_partsOf(item).elementAtOrNull(1) ?? '') ?? 0;

  @override
  int bitrate(Track item) => int.tryParse(_partsOf(item).elementAtOrNull(2) ?? '') ?? 0;
}
