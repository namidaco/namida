import 'package:history_manager/history_manager.dart';

import 'package:namida/class/history_stats.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/listen_time_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

// by claude
class StatsController {
  static StatsController get inst => _instance;
  static final StatsController _instance = StatsController._internal();
  StatsController._internal();

  static const localListenTimeKeys = [LibraryCategory.localTracks, LibraryCategory.localVideos];
  static const youtubeListenTimeKeys = [LibraryCategory.youtube];

  static const _localResolver = _TrackStatsResolver();
  _YoutubeStatsResolver _youtubeResolver = _YoutubeStatsResolver();

  final _localCache = _SnapshotCache<Track>();
  final _youtubeCache = _SnapshotCache<String>();
  final _localPrevCache = _SnapshotCache<Track>();
  final _youtubePrevCache = _SnapshotCache<String>();

  /// stats pages stack, the latest registered belongs to the top route.
  final _shareAllActions = <Future<void> Function()>[];

  void registerShareAll(Future<void> Function() action) => _shareAllActions.add(action);

  void unregisterShareAll(Future<void> Function() action) => _shareAllActions.remove(action);

  void shareAll() => _shareAllActions.lastOrNull?.call();

  void clearCache() {
    _localCache.clear();
    _youtubeCache.clear();
    _localPrevCache.clear();
    _youtubePrevCache.clear();
    _youtubeResolver = _YoutubeStatsResolver();
  }

  Future<HistoryStatsSnapshot<Track>> local(DateRange range, {int? monthlyTopYear}) {
    return _compute(
      history: HistoryController.inst,
      resolver: _localResolver,
      cache: _localCache,
      keys: localListenTimeKeys,
      range: range,
      monthlyTopYear: monthlyTopYear,
    );
  }

  Future<HistoryStatsSnapshot<Track>> localPrevious(DateRange range) {
    return _compute(
      history: HistoryController.inst,
      resolver: _localResolver,
      cache: _localPrevCache,
      keys: localListenTimeKeys,
      range: range,
      monthlyTopYear: null,
    );
  }

  Future<HistoryStatsSnapshot<String>> youtubePrevious(DateRange range) {
    return _compute(
      history: YoutubeHistoryController.inst,
      resolver: _youtubeResolver,
      cache: _youtubePrevCache,
      keys: youtubeListenTimeKeys,
      range: range,
      monthlyTopYear: null,
    );
  }

  Future<HistoryStatsSnapshot<String>> youtube(DateRange range, {int? monthlyTopYear}) {
    return _compute(
      history: YoutubeHistoryController.inst,
      resolver: _youtubeResolver,
      cache: _youtubeCache,
      keys: youtubeListenTimeKeys,
      range: range,
      monthlyTopYear: monthlyTopYear,
    );
  }

  Future<HistoryStatsSnapshot<E>> _compute<T extends ItemWithDate, E>({
    required HistoryManager<T, E> history,
    required HistoryStatsResolver<E> resolver,
    required _SnapshotCache<E> cache,
    required List<String> keys,
    required DateRange range,
    required int? monthlyTopYear,
  }) {
    final firstDay = range.oldest.toDaysSince1970();
    final lastDay = range.newest.toDaysSince1970();
    final version = history.totalHistoryItemsCount.value;
    final cached = cache.get(firstDay, lastDay, monthlyTopYear, version);
    if (cached != null) return cached;

    Future<HistoryStatsSnapshot<E>> computeSnapshot() async {
      await history.waitForHistoryAndMostPlayedLoad;
      await resolver.prepare(firstDay, lastDay);
      final daily = await ListenTimeController.inst.loadAll();
      return HistoryStatsSnapshot.compute(
        history: history,
        resolver: resolver,
        firstDay: firstDay,
        lastDay: lastDay,
        dailyListenTime: daily,
        listenTimeKeys: keys,
        monthlyTopYear: monthlyTopYear,
      );
    }

    final snapshot = computeSnapshot();
    cache.set(firstDay, lastDay, monthlyTopYear, version, snapshot);
    return snapshot;
  }

  static DateRange yearRange(int year) => DateRange(
    oldest: DateTime(year),
    newest: DateTime(year, 12, 31, 23, 59, 59),
  );

  /// the year before [year], only up to the same day when [year] is still running.
  static DateRange previousYearRange(int year, {DateTime? now}) {
    now ??= DateTime.now();
    final previousYear = year - 1;
    if (year != now.year) return yearRange(previousYear);
    return DateRange(
      oldest: DateTime(previousYear),
      newest: DateTime(previousYear, now.month, now.day, 23, 59, 59),
    );
  }

  /// as many days right before [range], the ones of [range] that didn't come yet don't count.
  static DateRange previousRange(DateRange range, {DateTime? now}) {
    now ??= DateTime.now();
    final oldest = range.oldest;
    final newest = range.newest.isAfter(now) ? now : range.newest;
    final daysCount = newest.toDaysSince1970() - oldest.toDaysSince1970() + 1;
    final oldestDay = DateTime(oldest.year, oldest.month, oldest.day);
    return DateRange(
      oldest: DateTime(oldest.year, oldest.month, oldest.day - daysCount),
      newest: oldestDay.subtract(const Duration(milliseconds: 1)),
    );
  }

  /// december & january.
  static int? yearInReviewToShow() {
    if (kScreenshotsMode) return null;
    final now = DateTime.now();
    if (now.month == 12) return now.year;
    if (now.month == 1) return now.year - 1;
    return null;
  }
}

class _SnapshotCache<E> {
  final _entries = <(int, int, int?), ({int version, Future<HistoryStatsSnapshot<E>> snapshot})>{};

  Future<HistoryStatsSnapshot<E>>? get(int firstDay, int lastDay, int? monthlyTopYear, int version) {
    final entry = _entries[(firstDay, lastDay, monthlyTopYear)];
    if (entry == null || entry.version != version) return null;
    return entry.snapshot;
  }

  void clear() => _entries.clear();

  void set(int firstDay, int lastDay, int? monthlyTopYear, int version, Future<HistoryStatsSnapshot<E>> snapshot) {
    _entries[(firstDay, lastDay, monthlyTopYear)] = (version: version, snapshot: snapshot);
  }
}

class _TrackStatsResolver extends HistoryStatsResolver<Track> {
  const _TrackStatsResolver();

  @override
  int durationSeconds(Track item) => (item.toTrackExtOrNull()?.durationMS ?? 0) ~/ 1000;

  @override
  List<ArtistIdentifier> artists(Track item) => item.toTrackExtOrNull()?.getKnownArtists() ?? const [];

  @override
  List<String> genres(Track item) {
    final ext = item.toTrackExtOrNull();
    return ext == null || ext.hasUnknownGenre ? const [] : ext.genresList;
  }

  @override
  String? album(Track item) {
    final ext = item.toTrackExtOrNull();
    return ext == null || ext.hasUnknownAlbum ? null : ext.originalAlbum;
  }

  @override
  List<Object> categoryKeys(Track item, MediaType type) {
    final ext = item.toTrackExtOrNull();
    if (ext == null) return const [];
    return switch (type) {
      MediaType.artist => ext.getKnownArtists(),
      MediaType.albumArtist => ext.getAlbumArtists(),
      MediaType.composer => ext.hasUnknownComposer ? const [] : ext.composersList,
      MediaType.album => ext.hasUnknownAlbum ? const [] : [ext.originalAlbum],
      MediaType.genre => ext.hasUnknownGenre ? const [] : ext.genresList,
      MediaType.style => ext.stylesList,
      MediaType.language => ext.languagesList,
      MediaType.mood => ext.moodList,
      MediaType.tag => ext.tagsList,
      _ => const [],
    };
  }

  @override
  String categoryName(Object categoryKey) => categoryKey is ArtistIdentifier ? categoryKey.name : categoryKey as String;

  @override
  int releaseYear(Track item) {
    final year = TrackExtUtils.releaseYearOf(item.toTrackExtOrNull()?.year ?? 0);
    // -- anything older than 1900 (or malformed) is grouped under the 1900s.
    return year > 0 && year < 1900 ? 1900 : year;
  }

  @override
  int bitrate(Track item) => item.toTrackExtOrNull()?.bitrate ?? 0;

  @override
  bool? isLossless(Track item) => item.toTrackExtOrNull()?.isLossless;

  @override
  List<Object> albumKeys(Track item) {
    final ext = item.toTrackExtOrNull();
    return ext == null || ext.hasUnknownAlbum ? const [] : ext.albumsIdentifiersModified;
  }

  @override
  int albumTracksCount(Object albumKey) => Indexer.inst.mainMapAlbums.value[albumKey as AlbumIdentifierWrapper]?.length ?? 0;

  @override
  String albumName(Object albumKey) => (albumKey as AlbumIdentifierWrapper).displayAlbumName;
}

class _YoutubeStatsResolver extends HistoryStatsResolver<String> {
  final _savedChannelNames = <String, String>{};
  final _savedDurationsSeconds = <String, int>{};
  final _readIds = <String>{};

  /// new channels need the channels of the whole history, durations are only needed for these days.
  @override
  Future<void> prepare(int firstDay, int lastDay) async {
    final utils = YoutubeInfoController.utils;
    final rangeStartMS = HistoryManager.daysSince1970ToMilliseconds(firstDay);
    final rangeEndMS = HistoryManager.daysSince1970ToMilliseconds(lastDay + 1);
    // -- listens added while yielding would break iterating the live map
    final videosListens = YoutubeHistoryController.inst.topTracksMapListens.value.entriesSortedByValue.toFixedList();
    final idsToRead = <String>[];

    final slice = Stopwatch()..start();
    for (int i = 0; i < videosListens.length; i++) {
      final shouldCheckSlice = (i & HistoryStatsSnapshot.kSliceCheckItemsMask) == 0;
      if (shouldCheckSlice && slice.elapsedMilliseconds >= HistoryStatsSnapshot.kSliceBudgetMS) await HistoryStatsSnapshot.yieldFrame(slice);
      final id = videosListens[i].key;
      final listens = videosListens[i].value;
      if (listens.isEmpty) continue;
      final isInRange = listens.last >= rangeStartMS && listens.first < rangeEndMS;
      final isMissingInfo = utils.getVideoChannelNameSync(id, checkFromStorage: false) == null || (isInRange && utils.getVideoDurationSecondsSyncTemp(id) == null);
      if (isMissingInfo && !_readIds.contains(id)) idsToRead.add(id);
    }
    if (idsToRead.isEmpty) return;

    final savedInfo = await utils.readSavedVideosInfo(idsToRead);
    _savedChannelNames.addAll(savedInfo.channelNames);
    _savedDurationsSeconds.addAll(savedInfo.durationsSeconds);
    _readIds.addAll(idsToRead);
  }

  @override
  bool isValid(String item) => !item.isDummyVideoId;

  @override
  int durationSeconds(String item) => YoutubeInfoController.utils.getVideoDurationSecondsSyncTemp(item) ?? _savedDurationsSeconds[item] ?? 0;

  @override
  List<ArtistIdentifier> artists(String item) {
    final name = YoutubeInfoController.utils.getVideoChannelNameSync(item, checkFromStorage: false) ?? _savedChannelNames[item];
    return name == null ? const [] : [ArtistIdentifier(name)];
  }

  @override
  List<String> genres(String item) => const [];

  @override
  String? album(String item) => null;
}
