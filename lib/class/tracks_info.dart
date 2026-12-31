// by claude
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

// ignore: depend_on_referenced_packages
import 'package:collection/collection.dart' show mergeSort;

import 'package:namida/class/history_stats.dart';
import 'package:namida/class/past_time_zone_offsets.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/rhythm_controller.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

/// a repeated track counts once.
class TracksInfo {
  final int tracksCount;
  final List<Track> duplicatedTracks;
  final List<Track> tracksNotInLibrary;
  final List<Track> favourites;
  final List<Track> losslessTracks;
  final List<Track> hiResTracks;
  final List<Track> lossyTracks;
  final List<Track> tracksWithoutEmbeddedArtwork;
  final List<Track> tracksWithoutEmbeddedLyrics;

  final int totalDurationMS;
  final int totalSize;

  /// averages skip the tracks without a value, 0 when none has it.
  final int averageDurationMS;
  final int averageBitrate;
  final int averageRating;

  final TracksInfoGroup<ArtistIdentifier> artists;
  final TracksInfoGroup<AlbumIdentifierWrapper> albums;
  final TracksInfoGroup<String> genres;
  final TracksInfoGroup<String> formats;
  final TracksInfoGroup<TracksAudioQuality> audioQualities;
  final TracksInfoGroup<String> musicalKeys;

  /// year or yyyyMMdd, as tagged.
  final TracksInfoGroup<int> releaseDates;
  final TracksInfoGroup<int> years;
  final TracksInfoGroup<int> decades;
  final TracksInfoGroup<int> bpms;

  /// keyed by the start of the range, see [tempoRangeSize].
  final TracksInfoGroup<int> tempoRanges;
  final TracksInfoGroup<int> ratings;

  /// average bpm of neighbouring tracks in the order of the list, empty when the list has no order of its own.
  final List<TracksInfoValue<int>> tempoFlow;

  /// other playlists sharing a good part of the tracks, the most shared first.
  final List<TracksInfoValue<String>> sharingPlaylists;

  /// the fields without a group of their own.
  final Map<TagField, TracksInfoGroup<String>> tags;

  /// checked against every track of the album in the library, not only the ones of this list.
  final List<TracksInfoValue<AlbumMissingTracks>> incompleteAlbums;

  final TracksListensInfo listens;

  final Track? longestTrack;
  final Track? shortestTrack;
  final Track? lastAddedTrack;

  const TracksInfo._({
    required this.tracksCount,
    required this.duplicatedTracks,
    required this.tracksNotInLibrary,
    required this.favourites,
    required this.losslessTracks,
    required this.hiResTracks,
    required this.lossyTracks,
    required this.tracksWithoutEmbeddedArtwork,
    required this.tracksWithoutEmbeddedLyrics,
    required this.totalDurationMS,
    required this.totalSize,
    required this.averageDurationMS,
    required this.averageBitrate,
    required this.averageRating,
    required this.artists,
    required this.albums,
    required this.genres,
    required this.formats,
    required this.audioQualities,
    required this.musicalKeys,
    required this.releaseDates,
    required this.years,
    required this.decades,
    required this.bpms,
    required this.tempoRanges,
    required this.ratings,
    required this.tempoFlow,
    required this.sharingPlaylists,
    required this.tags,
    required this.incompleteAlbums,
    required this.listens,
    required this.longestTrack,
    required this.shortestTrack,
    required this.lastAddedTrack,
  });

  static const tempoRangeSize = 20;

  static const _kMinTempoFlowTracks = 4;
  static const _kMaxTempoFlowBars = 48;

  /// a playlist needs this many of the tracks, and one of every [_kSharingPlaylistMaxTracksPerShared].
  static const _kSharingPlaylistMinTracks = 2;
  static const _kSharingPlaylistMaxTracksPerShared = 10;

  static const _kTextFields = [
    TagField.albumArtist, TagField.discNumber, TagField.discSubtitle, //
    TagField.releaseType, TagField.recordLabel, TagField.explicit,
    TagField.comment, TagField.description, TagField.synopsis,
  ];

  int get libraryTracksCount => tracksCount - tracksNotInLibrary.length;

  /// [playlistName] is the playlist the tracks are from, if any.
  static Future<TracksInfo> compute(List<Track> tracks, {String? playlistName, bool hasOwnOrder = false, bool withListens = true}) async {
    final slice = Stopwatch()..start();
    final uniqueTracks = <Track>{};
    final duplicatedTracks = <Track>{};
    for (final track in tracks) {
      if (!uniqueTracks.add(track)) duplicatedTracks.add(track);
    }

    final listensMap = HistoryController.inst.topTracksMapListens.value;
    final favouritesPlaylist = PlaylistController.inst.favouritesPlaylist;
    final tracksNotInLibrary = <Track>[];
    final favourites = <Track>[];
    final losslessTracks = <Track>[];
    final hiResTracks = <Track>[];
    final lossyTracks = <Track>[];
    final tracksWithoutEmbeddedArtwork = <Track>[];
    final tracksWithoutEmbeddedLyrics = <Track>[];

    final artists = _GroupCollector<ArtistIdentifier>();
    final albums = _GroupCollector<AlbumIdentifierWrapper>();
    final genres = _GroupCollector<String>();
    final formats = _GroupCollector<String>();
    final audioQualities = _GroupCollector<TracksAudioQuality>();
    final musicalKeys = _GroupCollector<String>();
    final releaseDates = _GroupCollector<int>();
    final bpms = _GroupCollector<int>();
    final ratings = _GroupCollector<int>();
    final tempoTracks = <Track>[];
    final tempos = <int>[];
    final composers = _GroupCollector<String>();
    final languages = _GroupCollector<String>();
    final styles = _GroupCollector<String>();
    final moods = _GroupCollector<String>();
    final userTags = _GroupCollector<String>();
    final textFields = List.generate(_kTextFields.length, (_) => _GroupCollector<String>(), growable: false);
    final listens = _ListensCollector();

    int totalDurationMS = 0;
    int totalSize = 0;
    int bitratesSum = 0;
    int bitratesCount = 0;
    int ratingsSum = 0;
    int ratingsCount = 0;
    int durationsCount = 0;
    Track? longestTrack;
    Track? shortestTrack;
    Track? lastAddedTrack;
    int longestMS = 0;
    int shortestMS = 0;
    int lastAddedMS = 0;

    int trackIndex = 0;
    for (final track in uniqueTracks) {
      final shouldCheckSlice = (trackIndex & HistoryStatsSnapshot.kSliceCheckItemsMask) == 0;
      trackIndex++;
      if (shouldCheckSlice && slice.elapsedMilliseconds >= HistoryStatsSnapshot.kSliceBudgetMS) await HistoryStatsSnapshot.yieldFrame(slice);

      if (favouritesPlaylist.isSubItemFavourite(track)) favourites.add(track);

      final trExt = track.toTrackExtOrNull();
      final durationMS = trExt?.durationMS ?? 0;
      if (withListens) listens.add(track, listensMap[track], durationMS, isInLibrary: trExt != null);
      if (trExt == null) {
        tracksNotInLibrary.add(track);
        continue;
      }

      totalSize += trExt.size;
      if (durationMS > 0) {
        totalDurationMS += durationMS;
        durationsCount++;
        if (durationMS > longestMS) {
          longestMS = durationMS;
          longestTrack = track;
        }
        if (shortestMS == 0 || durationMS < shortestMS) {
          shortestMS = durationMS;
          shortestTrack = track;
        }
      }
      if (trExt.dateAdded > lastAddedMS) {
        lastAddedMS = trExt.dateAdded;
        lastAddedTrack = track;
      }
      if (trExt.bitrate > 0) {
        bitratesSum += trExt.bitrate;
        bitratesCount++;
      }
      final rating = trExt.effectiveRating;
      if (rating > 0) {
        ratingsSum += rating;
        ratingsCount++;
      }
      ratings.add(track, rating == 0 ? null : rating);

      final isLossless = trExt.isLossless;
      if (isLossless == true) {
        losslessTracks.add(track);
        if (trExt.isHiRes) hiResTracks.add(track);
      }
      if (isLossless == false) lossyTracks.add(track);
      audioQualities.add(track, TracksAudioQuality.of(trExt));
      if (trExt.hasNoEmbeddedArtwork) tracksWithoutEmbeddedArtwork.add(track);
      if (trExt.lyrics.isEmpty) tracksWithoutEmbeddedLyrics.add(track);

      artists.addAll(track, trExt.getKnownArtists());
      albums.addAll(track, trExt.hasUnknownAlbum ? const [] : trExt.albumsIdentifiersModified);
      genres.addAll(track, trExt.hasUnknownGenre ? const [] : trExt.genresList);
      composers.addAll(track, trExt.hasUnknownComposer ? const [] : trExt.composersList);
      styles.addAll(track, trExt.hasUnknownStyle ? const [] : trExt.stylesList);
      languages.addAll(track, trExt.languagesList);
      userTags.addAll(track, trExt.effectiveTags);
      final trackMoods = trExt.effectiveMoods;
      moods.addAll(track, TrackExtUtils.hasUnknownMoods(trackMoods) ? const [] : trackMoods);

      formats.add(track, trExt.formatText);
      releaseDates.add(track, trExt.year == 0 ? null : trExt.year);

      int bpm = trExt.bpm ?? 0;
      String musicalKey = trExt.musicalKey;
      if (bpm == 0 || musicalKey.isEmpty) {
        final analysis = RhythmController.inst.analysisOf(track);
        if (analysis != null) {
          if (bpm == 0) bpm = analysis.bpm;
          if (musicalKey.isEmpty) musicalKey = analysis.key;
        }
      }
      bpms.add(track, bpm == 0 ? null : bpm);
      if (hasOwnOrder && bpm > 0) {
        tempoTracks.add(track);
        tempos.add(bpm);
      }
      musicalKeys.add(track, musicalKey.isEmpty ? null : musicalKey);

      for (int i = 0; i < _kTextFields.length; i++) {
        final value = _kTextFields[i].libraryValueOf(trExt);
        textFields[i].add(track, value == null || value.isEmpty ? null : value);
      }
    }

    final albumsGroup = albums.build();
    final libraryAlbums = Indexer.inst.mainMapAlbums.value;
    final incompleteAlbums = <TracksInfoValue<AlbumMissingTracks>>[];
    for (final value in albumsGroup.values) {
      if (slice.elapsedMilliseconds >= HistoryStatsSnapshot.kSliceBudgetMS) await HistoryStatsSnapshot.yieldFrame(slice);
      final album = value.key;
      final albumTracks = libraryAlbums[album] ?? value.tracks;
      final missingTracks = AlbumMissingTracks.find(album, albumTracks);
      if (missingTracks != null) incompleteAlbums.add(TracksInfoValue(missingTracks, value.tracks));
    }

    final sharingPlaylists = <TracksInfoValue<String>>[];
    final minSharedTracks = math.max(_kSharingPlaylistMinTracks, uniqueTracks.length / _kSharingPlaylistMaxTracksPerShared);
    for (final playlist in PlaylistController.inst.playlistsMap.value.values.toFixedList()) {
      if (playlist.name == playlistName) continue;
      if (slice.elapsedMilliseconds >= HistoryStatsSnapshot.kSliceBudgetMS) await HistoryStatsSnapshot.yieldFrame(slice);
      final sharedTracks = <Track>{};
      for (final trackWithDate in playlist.tracks) {
        final track = trackWithDate.track;
        if (uniqueTracks.contains(track)) sharedTracks.add(track);
      }
      if (sharedTracks.length >= minSharedTracks) sharingPlaylists.add(TracksInfoValue(playlist.name, sharedTracks.toFixedList()));
    }
    sharingPlaylists.sort((a, b) => b.tracks.length.compareTo(a.tracks.length));

    final releaseDatesGroup = releaseDates.build(Comparable.compare);
    final yearsGroup = releaseDatesGroup._regroup(TrackExtUtils.releaseYearOf);
    final decadesGroup = yearsGroup._regroup((year) => (year < 1900 ? 1900 : year) ~/ 10 * 10);
    final bpmsGroup = bpms.build(Comparable.compare);

    return TracksInfo._(
      tracksCount: uniqueTracks.length,
      duplicatedTracks: duplicatedTracks.toFixedList(),
      tracksNotInLibrary: tracksNotInLibrary,
      favourites: favourites,
      losslessTracks: losslessTracks,
      hiResTracks: hiResTracks,
      lossyTracks: lossyTracks,
      tracksWithoutEmbeddedArtwork: tracksWithoutEmbeddedArtwork,
      tracksWithoutEmbeddedLyrics: tracksWithoutEmbeddedLyrics,
      totalDurationMS: totalDurationMS,
      totalSize: totalSize,
      averageDurationMS: durationsCount == 0 ? 0 : totalDurationMS ~/ durationsCount,
      averageBitrate: bitratesCount == 0 ? 0 : bitratesSum ~/ bitratesCount,
      averageRating: ratingsCount == 0 ? 0 : (ratingsSum / ratingsCount).round(),
      artists: artists.build(),
      albums: albumsGroup,
      genres: genres.build(),
      formats: formats.build(),
      audioQualities: audioQualities.build(),
      musicalKeys: musicalKeys.build(),
      releaseDates: releaseDatesGroup,
      years: yearsGroup,
      decades: decadesGroup,
      bpms: bpmsGroup,
      tempoRanges: bpmsGroup._regroup((bpm) => bpm ~/ tempoRangeSize * tempoRangeSize),
      ratings: ratings.build(Comparable.compare),
      tempoFlow: bpmsGroup.hasMultipleValues ? _createTempoFlow(tempoTracks, tempos) : const [],
      sharingPlaylists: sharingPlaylists,
      tags: {
        TagField.composer: composers.build(),
        TagField.language: languages.build(),
        TagField.style: styles.build(),
        TagField.mood: moods.build(),
        TagField.tags: userTags.build(),
        for (int i = 0; i < _kTextFields.length; i++) _kTextFields[i]: textFields[i].build(),
      },
      incompleteAlbums: incompleteAlbums,
      listens: listens.build(),
      longestTrack: longestTrack,
      shortestTrack: shortestTrack,
      lastAddedTrack: lastAddedTrack,
    );
  }

  static List<TracksInfoValue<int>> _createTempoFlow(List<Track> tracks, List<int> tempos) {
    if (tracks.length < _kMinTempoFlowTracks) return const [];
    final barsCount = tracks.length.withMaximum(_kMaxTempoFlowBars);
    return List.generate(
      barsCount,
      (i) {
        final start = i * tracks.length ~/ barsCount;
        final end = (i + 1) * tracks.length ~/ barsCount;
        int temposSum = 0;
        for (int t = start; t < end; t++) {
          temposSum += tempos[t];
        }
        return TracksInfoValue(temposSum ~/ (end - start), tracks.sublist(start, end));
      },
      growable: false,
    );
  }

  /// changes with the ratings, moods and tags set in the app, not with the last played positions saved beside them.
  static int computeUserStatsHash(List<Track> tracks) {
    final statsMap = Indexer.inst.trackStatsMap.value;
    int hash = 0;
    for (final track in tracks) {
      final stats = statsMap[track];
      if (stats != null) hash = Object.hash(hash, stats.rating, stats.moods, stats.tags);
    }
    return hash;
  }
}

class TracksListensInfo {
  final int totalListens;
  final int totalSeconds;

  /// 0 without listens.
  final int firstListenMS;
  final int lastListenMS;

  /// most listened first.
  final List<StatsRankEntry<Track>> playedTracks;
  final List<Track> neverPlayedTracks;

  /// index 0 == [firstDay].
  final Int32List listensPerDay;
  final int firstDay;
  final Int32List hours;

  final StatsPeakMonth? peakMonth;

  final List<ForgottenTrack> forgottenTracks;

  const TracksListensInfo._({
    required this.totalListens,
    required this.totalSeconds,
    required this.firstListenMS,
    required this.lastListenMS,
    required this.playedTracks,
    required this.neverPlayedTracks,
    required this.listensPerDay,
    required this.firstDay,
    required this.hours,
    required this.peakMonth,
    required this.forgottenTracks,
  });

  /// oldest first.
  List<TrackListen> collectListens() {
    final listensMap = HistoryController.inst.topTracksMapListens.value;
    final allListens = <TrackListen>[];
    for (final played in playedTracks) {
      final track = played.key;
      final listens = listensMap[track];
      if (listens == null) continue;
      for (final ms in listens) {
        allListens.add((ms: ms, track: track));
      }
    }
    return allListens..sort((a, b) => a.ms.compareTo(b.ms));
  }

  /// oldest first.
  List<int> collectListensOfMonth(DateTime month) {
    final startMS = month.millisecondsSinceEpoch;
    final endMS = DateTime(month.year, month.month + 1).millisecondsSinceEpoch;
    final listensMap = HistoryController.inst.topTracksMapListens.value;
    final monthListens = <int>[];
    for (final played in playedTracks) {
      final listens = listensMap[played.key];
      if (listens == null) continue;
      for (final ms in listens) {
        if (ms >= startMS && ms < endMS) monthListens.add(ms);
      }
    }
    return monthListens..sort();
  }
}

class AlbumMissingTracks {
  final AlbumIdentifierWrapper album;
  final Map<int, List<int>> numbersByDisc;

  const AlbumMissingTracks._(this.album, this.numbersByDisc);

  /// a disc missing more than one of every 4 is single tracks or a playlist index, not a disc with lost tracks.
  static const _kMinTracksPerMissing = 4;

  static AlbumMissingTracks? find(AlbumIdentifierWrapper album, List<Track> albumTracks) {
    final numbersByDisc = SplayTreeMap<int, Set<int>>();
    final countByDisc = <int, int>{};
    for (final track in albumTracks) {
      final trExt = track.toTrackExtOrNull();
      if (trExt == null || trExt.trackNo <= 0) continue;
      final disc = trExt.discNo.withMinimum(1);
      final highestNumber = math.max(trExt.trackNo, trExt.trackTo);
      (numbersByDisc[disc] ??= {}).add(trExt.trackNo);
      countByDisc[disc] = math.max(countByDisc[disc] ?? 0, highestNumber);
    }

    final missingByDisc = <int, List<int>>{};
    for (final entry in numbersByDisc.entries) {
      final disc = entry.key;
      final numbers = entry.value;
      final count = countByDisc[disc]!;
      final missingCount = count - numbers.length;
      if (missingCount == 0 || missingCount * _kMinTracksPerMissing > count) continue;
      missingByDisc[disc] = [
        for (int number = 1; number <= count; number++)
          if (!numbers.contains(number)) number,
      ];
    }
    return missingByDisc.isEmpty ? null : AlbumMissingTracks._(album, missingByDisc);
  }
}

class TracksInfoGroup<K> {
  final List<TracksInfoValue<K>> values;
  final List<Track> tracksWithout;

  const TracksInfoGroup(this.values, this.tracksWithout);

  bool get hasMultipleValues => values.length > 1;

  bool isSharedByAll(int tracksCount) => values.every((e) => e.tracks.length == tracksCount);

  /// a key of 0 is dropped.
  TracksInfoGroup<int> _regroup(int Function(K key) toKey) {
    final collector = _GroupCollector<int>();
    for (final value in values) {
      final key = toKey(value.key);
      if (key != 0) collector.addTracks(key, value.tracks);
    }
    return collector.build(Comparable.compare);
  }
}

class TracksInfoValue<K> {
  final K key;
  final List<Track> tracks;

  const TracksInfoValue(this.key, this.tracks);
}

class _GroupCollector<K> {
  final _tracksByKey = <K, List<Track>>{};
  final _tracksWithout = <Track>[];

  void add(Track track, K? key) {
    if (key == null) {
      _tracksWithout.add(track);
      return;
    }
    final tracks = _tracksByKey[key] ??= [];
    final hasKeyTwice = tracks.isNotEmpty && identical(tracks.last, track);
    if (!hasKeyTwice) tracks.add(track);
  }

  void addAll(Track track, List<K> keys) {
    if (keys.isEmpty) {
      _tracksWithout.add(track);
      return;
    }
    for (final key in keys) {
      add(track, key);
    }
  }

  void addTracks(K key, List<Track> tracks) => (_tracksByKey[key] ??= []).addAll(tracks);

  /// most tracks first without [compareKeys], then in the order of the list.
  TracksInfoGroup<K> build([int Function(K a, K b)? compareKeys]) {
    final values = _tracksByKey.entries.map((e) => TracksInfoValue(e.key, e.value)).toFixedList();
    if (compareKeys == null) {
      mergeSort(values, compare: (a, b) => b.tracks.length.compareTo(a.tracks.length));
    } else {
      values.sort((a, b) => compareKeys(a.key, b.key));
    }
    return TracksInfoGroup(values, _tracksWithout);
  }
}

/// picks the tracks played more than the others but not lately.
class ForgottenTracksCollector {
  static const _kMinListens = 3;
  static const _kForgottenAfterDays = 365;

  final _oldTracks = <ForgottenTrack>[];
  final _oldBeforeMS = DateTime.now().subtract(const Duration(days: _kForgottenAfterDays)).millisecondsSinceEpoch;
  int _playedTracksCount = 0;
  int _totalListens = 0;

  /// [listens] oldest first, not empty.
  void add(Track track, List<int> listens) {
    _playedTracksCount++;
    _totalListens += listens.length;
    final lastListenMS = listens.last;
    if (lastListenMS < _oldBeforeMS) _oldTracks.add((track: track, listens: listens.length, lastListenMS: lastListenMS));
  }

  /// most listened first.
  List<ForgottenTrack> build() {
    if (_oldTracks.isEmpty) return const [];
    final minListens = math.max(_kMinListens, _totalListens / _playedTracksCount);
    final forgottenTracks = _oldTracks.where((e) => e.listens >= minListens).toFixedList();
    forgottenTracks.sort((a, b) => b.listens.compareTo(a.listens));
    return forgottenTracks;
  }

  static List<ForgottenTrack> ofWholeHistory() {
    final collector = ForgottenTracksCollector();
    for (final entry in HistoryController.inst.topTracksMapListens.value.entriesSortedByValue) {
      final track = entry.key;
      final isInLibrary = track.toTrackExtOrNull() != null;
      if (isInLibrary) collector.add(track, entry.value);
    }
    return collector.build();
  }
}

class _ListensCollector {
  final _timeZoneOffsets = PastTimeZoneOffsets(DateTime.now().millisecondsSinceEpoch);
  final _playedTracks = <StatsRankEntry<Track>>[];
  final _neverPlayedTracks = <Track>[];
  final _listensByDay = <int, int>{};
  final _hours = Int32List(24);
  final _forgottenTracks = ForgottenTracksCollector();
  int _totalListens = 0;
  int _totalSeconds = 0;
  int _firstListenMS = 0;
  int _lastListenMS = 0;

  /// [listens] oldest first.
  void add(Track track, List<int>? listens, int durationMS, {required bool isInLibrary}) {
    if (listens == null || listens.isEmpty) {
      _neverPlayedTracks.add(track);
      return;
    }
    final firstListenMS = listens.first;
    final lastListenMS = listens.last;
    if (_firstListenMS == 0 || firstListenMS < _firstListenMS) _firstListenMS = firstListenMS;
    if (lastListenMS > _lastListenMS) _lastListenMS = lastListenMS;
    if (isInLibrary) _forgottenTracks.add(track, listens);
    _playedTracks.add(StatsRankEntry(track, listens.length));
    _totalListens += listens.length;
    _totalSeconds += durationMS ~/ 1000 * listens.length;
    for (final ms in listens) {
      final localMS = ms + _timeZoneOffsets.offsetMSOf(ms);
      final day = localMS ~/ Duration.millisecondsPerDay;
      _listensByDay[day] = (_listensByDay[day] ?? 0) + 1;
      _hours[(localMS ~/ Duration.millisecondsPerHour) % 24]++;
    }
  }

  TracksListensInfo build() {
    _playedTracks.sort((a, b) => b.count.compareTo(a.count));

    int? firstDay;
    int lastDay = 0;
    for (final day in _listensByDay.keys) {
      if (firstDay == null || day < firstDay) firstDay = day;
      if (day > lastDay) lastDay = day;
    }
    final listensPerDay = Int32List(firstDay == null ? 0 : lastDay - firstDay + 1);
    if (firstDay != null) {
      for (final entry in _listensByDay.entries) {
        listensPerDay[entry.key - firstDay] = entry.value;
      }
    }

    return TracksListensInfo._(
      totalListens: _totalListens,
      totalSeconds: _totalSeconds,
      firstListenMS: _firstListenMS,
      lastListenMS: _lastListenMS,
      playedTracks: _playedTracks,
      neverPlayedTracks: _neverPlayedTracks,
      listensPerDay: listensPerDay,
      firstDay: firstDay ?? 0,
      hours: _hours,
      peakMonth: HistoryStatsSnapshot.peakMonthOf(listensPerDay, firstDay ?? 0),
      forgottenTracks: _forgottenTracks.build(),
    );
  }
}

extension type const TracksAudioQuality._(({int bits, int sampleRate}) _quality) {
  /// null when unknown.
  static TracksAudioQuality? of(TrackExtended trExt) {
    final sampleRate = trExt.sampleRate;
    if (sampleRate == 0) return null;
    // -- lossy formats have no bit depth of their own, only the decoder's
    final bits = trExt.isLossless == true ? trExt.bits : 0;
    return TracksAudioQuality._((bits: bits, sampleRate: sampleRate));
  }

  static TracksAudioQuality? ofTrack(Track track) {
    final trExt = track.toTrackExtOrNull();
    return trExt == null ? null : of(trExt);
  }

  bool get isHiRes => _quality.bits >= TrackExtUtils.kHiResMinBits;

  String toText() {
    final sampleRate = _quality.sampleRate;
    final kiloHertzText = sampleRate % 1000 == 0 ? '${sampleRate ~/ 1000}' : '${sampleRate / 1000}';
    return _quality.bits == 0 ? '$kiloHertzText kHz' : '${_quality.bits}-bit / $kiloHertzText kHz';
  }
}

typedef TrackListen = ({int ms, Track track});
typedef ForgottenTrack = ({Track track, int listens, int lastListenMS});
