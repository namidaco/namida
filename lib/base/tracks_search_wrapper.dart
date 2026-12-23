import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data' show Int32List, Uint32List;

import 'package:history_manager/history_manager.dart';
import 'package:lrc/lrc.dart';
import 'package:nampack/extensions/extensions.dart';

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/fuzzy_matcher.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/lyrics_search_utils/lrc_search_utils_base.dart';
import 'package:namida/controller/lyrics_search_utils/lrc_search_utils_selectable.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

part 'keys_search_wrapper.dart';

// deep performance optimizations by claude, wrote some scary masking and bits shifting thingys
class TracksSearchWrapper {
  final bool cleanup;
  final List<_CustomTrackExtended> _tracksExtended;
  final String Function(String) textCleanedForSearch;
  final String Function(String)? textCleanedMinorForSearch;

  const TracksSearchWrapper._(
    this.cleanup,
    this._tracksExtended,
    this.textCleanedForSearch,
    this.textCleanedMinorForSearch,
  );

  static TracksSearchParams generateParams(
    SendPort sendPort,
    Iterable<Track> tracks,
    ListensSortedMap<Track> topTracksMapListens, {
    required List<TrackSearchFilter> filters,
  }) {
    final addDescription = filters.contains(TrackSearchFilter.description);
    final addLyrics = filters.contains(TrackSearchFilter.lyrics);
    final addMoods = filters.contains(TrackSearchFilter.moods);
    final addTags = filters.contains(TrackSearchFilter.tags);
    final addLanguages = filters.contains(TrackSearchFilter.language);
    final addFolder = filters.contains(TrackSearchFilter.folder);
    final lyricsLocations = addLyrics ? LyricsLocations.fromSettings() : null;
    return (
      tracks: tracks.map(
        (tr) {
          final e = tr.toTrackExt();
          return (
            title: e.title,
            artist: e.originalArtist,
            album: e.originalAlbum,
            albumArtist: e.albumArtist,
            genre: e.originalGenre,
            style: e.originalStyle,
            composer: e.composer,
            multiValues: e.multiValues,
            sortInfo: e.sortInfo,
            year: e.year,
            comment: e.comment,
            description: addDescription ? e.description : null,
            lyrics: addLyrics ? e.lyrics : null,
            moods: addMoods ? e.effectiveMoods : null,
            tags: addTags ? e.effectiveTags : null,
            languages: addLanguages ? e.languagesList : null,
            networkFolderName: addFolder && e.isNetwork ? e.folderName : null,
            path: e.path,
            isVideo: e.isVideo,
            listensCount: topTracksMapListens[tr]?.length,
          );
        },
      ).toFixedList(),
      splitConfig: SplitArtistGenreConfigsWrapper.settings(),
      filters: filters,
      cleanup: settings.enableSearchCleanup.value,
      lyricsCacheDirectory: AppDirs.LYRICS,
      lyricsLocations: lyricsLocations,
      listensBoost: settings.trackSearchListensBoost.value,
      sendPort: sendPort,
    );
  }

  factory TracksSearchWrapper.init(TracksSearchParams params) {
    final tracks = params.tracks;
    final splitConfig = params.splitConfig;
    final tsf = params.filters;
    final cleanup = params.cleanup;
    final lyricsCacheDirectory = params.lyricsCacheDirectory;
    final lyricsLocations = params.lyricsLocations;
    final listensBoost = params.listensBoost;

    var stitle = tsf.contains(TrackSearchFilter.title);
    final sfilename = tsf.contains(TrackSearchFilter.filename);
    final sfolder = tsf.contains(TrackSearchFilter.folder);
    final salbum = tsf.contains(TrackSearchFilter.album);
    final salbumartist = tsf.contains(TrackSearchFilter.albumartist);
    final sartist = tsf.contains(TrackSearchFilter.artist);
    final sgenre = tsf.contains(TrackSearchFilter.genre);
    final sstyle = tsf.contains(TrackSearchFilter.style);
    final scomposer = tsf.contains(TrackSearchFilter.composer);
    final scomment = tsf.contains(TrackSearchFilter.comment);
    final sdescription = tsf.contains(TrackSearchFilter.description);
    final syear = tsf.contains(TrackSearchFilter.year);
    final smoods = tsf.contains(TrackSearchFilter.moods);
    final stags = tsf.contains(TrackSearchFilter.tags);
    final slanguages = tsf.contains(TrackSearchFilter.language);
    final slyrics = tsf.contains(TrackSearchFilter.lyrics);

    if (tsf.isEmpty) stitle = true;

    // -- already matched as artists, keeping them would score the title higher than tracks by these artists
    final removeArtistsFromTitle = stitle && sartist;
    final removeFeatArtistsFromTitle = removeArtistsFromTitle && splitConfig.artistsConfig.addFeatArtist;

    final textCleanedForSearch = _functionOfCleanup(cleanup);
    final textCleanedMinorForSearch = cleanup ? _functionOfCleanup(false) : null;

    _Property? splitThis(String? property, bool split, {bool tryCutBeforeBrackets = false, _Property? namesToRemove}) {
      if (!split || property == null) return null;
      return _splitTextCleanedAndCleanedMinor(
        property,
        textCleanedForSearch,
        textCleanedMinorForSearch,
        tryCutBeforeBrackets: tryCutBeforeBrackets,
        namesToRemove: namesToRemove,
      );
    }

    final sortPropertiesCache = <String, _Property>{};
    final sortTitlePropertiesCache = <String, _Property>{};

    // -- never split by separators, sort names are mostly `Last, First`
    _Property? sortPropertyOf(_Property? mainProperty, String? sortText, {bool isTitle = false}) {
      if (mainProperty == null || sortText == null || sortText.isEmpty) return null;
      final cache = isTitle ? sortTitlePropertiesCache : sortPropertiesCache;
      final sortProperty = cache[sortText] ??= _splitTextCleanedAndCleanedMinor(sortText, textCleanedForSearch, textCleanedMinorForSearch, tryCutBeforeBrackets: isTitle);
      return _sortPropertyOrNull(sortProperty, mainProperty);
    }

    final tracksExtended = <_CustomTrackExtended>[];
    int index = -1;
    for (final trMap in tracks) {
      index++;
      final path = trMap.path;
      final title = trMap.title;
      final isVideo = trMap.isVideo;
      final year = trMap.year;
      final track = Track.decide(path, isVideo);
      final folderName = sfolder ? trMap.networkFolderName ?? track.folderName : null;
      // -- lowercase only, a full cleanup is slower and over-matches long texts
      final description = sdescription ? trMap.description?.toLowerCase() : null;

      final listensCount = trMap.listensCount;
      final listensMultiplier = _listensMultiplierOf(listensCount, listensBoost);

      final splitArtist = sartist
          ? _mapListCleanedAndCleanedMinor(
              Indexer.splitArtist(
                title: title,
                originalArtist: trMap.artist,
                tagged: trMap.multiValues?.artists,
                config: splitConfig.artistsConfig,
              ),
              textCleanedForSearch,
              textCleanedMinorForSearch,
            )
          : null;
      final titleForSearch = removeFeatArtistsFromTitle ? Indexer.removeFeatArtistsFromTitle(title) : title;
      final titleNamesToRemove = removeArtistsFromTitle ? splitArtist : null;
      final splitTitle = splitThis(titleForSearch, stitle, tryCutBeforeBrackets: true, namesToRemove: titleNamesToRemove);
      final splitAlbum = salbum
          ? _mapListCleanedAndCleanedMinor(
              Indexer.splitAlbum(
                trMap.album,
                tagged: trMap.multiValues?.albums,
                config: splitConfig.albumConfig,
              ),
              textCleanedForSearch,
              textCleanedMinorForSearch,
            )
          : null;
      final splitAlbumArtist = splitThis(trMap.albumArtist, salbumartist);
      final splitComposer = scomposer
          ? _mapListCleanedAndCleanedMinor(
              Indexer.splitComposer(
                trMap.composer,
                tagged: trMap.multiValues?.composers,
                config: splitConfig.artistsConfig,
              ),
              textCleanedForSearch,
              textCleanedMinorForSearch,
            )
          : null;

      final sortInfo = trMap.sortInfo;
      final sortProperties = sortInfo == null
          ? null
          : _SortProperties.orNull(
              title: sortPropertyOf(splitTitle, sortInfo.title, isTitle: true),
              artist: sortPropertyOf(splitArtist, sortInfo.artist),
              album: sortPropertyOf(splitAlbum, sortInfo.album),
              albumArtist: sortPropertyOf(splitAlbumArtist, sortInfo.albumArtist),
              composer: sortPropertyOf(splitComposer, sortInfo.composer),
            );

      tracksExtended.add(
        _CustomTrackExtended(
          ogIndex: index,
          track: track,
          splitTitle: splitTitle,
          splitFilename: splitThis(path.getFilename, sfilename),
          splitFolder: splitThis(folderName, sfolder),
          splitAlbum: splitAlbum,
          splitAlbumArtist: splitAlbumArtist,
          splitArtist: splitArtist,
          splitGenre: sgenre
              ? _mapListCleanedAndCleanedMinor(
                  Indexer.splitGenre(
                    trMap.genre,
                    tagged: trMap.multiValues?.genres,
                    config: splitConfig.genresConfig,
                  ),
                  textCleanedForSearch,
                  textCleanedMinorForSearch,
                )
              : null,
          splitStyle: sstyle
              ? _mapListCleanedAndCleanedMinor(
                  Indexer.splitStyle(
                    trMap.style,
                    tagged: trMap.multiValues?.styles,
                    config: splitConfig.genresConfig,
                  ),
                  textCleanedForSearch,
                  textCleanedMinorForSearch,
                )
              : null,
          splitComposer: splitComposer,
          sortProperties: sortProperties,
          splitComment: splitThis(trMap.comment, scomment),
          description: _PropertySimple.orNull(description),
          splitMoods: smoods
              ? _mapListCleanedAndCleanedMinorOrNull(
                  trMap.moods,
                  textCleanedForSearch,
                  textCleanedMinorForSearch,
                )
              : null,
          splitTags: stags
              ? _mapListCleanedAndCleanedMinorOrNull(
                  trMap.tags,
                  textCleanedForSearch,
                  textCleanedMinorForSearch,
                )
              : null,
          splitLanguages: slanguages
              ? _mapListCleanedAndCleanedMinorOrNull(
                  trMap.languages,
                  textCleanedForSearch,
                  textCleanedMinorForSearch,
                )
              : null,
          year: !syear || year == null || year == 0
              ? null
              : _PropertySimple.orNull(
                  _splitTextCleanedAndCleanedMinor(
                    year.toString(),
                    textCleanedForSearch,
                    textCleanedMinorForSearch,
                  ).cleaned.text,
                ),
          lyrics: !slyrics || lyricsLocations == null
              ? null
              : _fillAllAvailableLyrics(
                  track,
                  trMap.lyrics ?? '',
                  lyricsCacheDirectory,
                  lyricsLocations,
                ),
          listensCount: listensCount,
          listensMultiplier: listensMultiplier,
        ),
      );
    }

    // -- sort here once instead of sorting each inner list after matching
    tracksExtended.sortByReverse((e) => e.listensCount ?? 0);

    return TracksSearchWrapper._(
      cleanup,
      tracksExtended,
      textCleanedForSearch,
      textCleanedMinorForSearch,
    );
  }

  /// own listens only, so other items never change it. each doubling of listens adds [listensBoost] / 8.
  static int _listensMultiplierOf(int? listensCount, int listensBoost) {
    if (listensCount == null || listensCount <= 0 || listensBoost <= 0) return _kListensMultiplierBase;
    final doublings = math.log(listensCount + 1) / math.ln2;
    final boost = (doublings * listensBoost * _kListensBoostPerDoubling).round();
    return _kListensMultiplierBase + boost;
  }

  static const _kListensMultiplierBase = 32;
  static const _kListensBoostPerDoubling = _kListensMultiplierBase ~/ 8;
  static const _kRelevantScoreDivisor = 3;

  static int relevantMinScoreOf(int bestScore) => bestScore ~/ _kRelevantScoreDivisor;

  static _PropertySimple? _fillAllAvailableLyrics(Track track, String embedded, String lyricsCacheDirectory, LyricsLocations lyricsLocations) {
    final lyricsBuffer = StringBuffer();

    final lrcUtils = LrcSearchUtilsSelectableIsolate(
      mainLyricsCacheDirectory: lyricsCacheDirectory,
      locations: lyricsLocations,
      kDummyExtendedTrack,
      track,
    );

    String? lrcContent;
    final syncedInCache = lrcUtils.cachedLRCFile;
    if (syncedInCache.existsAndValidSync()) {
      lrcContent = syncedInCache.readLrcStringSync();
      if (LrcSearchUtils.isIgnoreMarker(lrcContent)) return null;
    } else if (embedded.isNotEmpty) {
      lrcContent = embedded;
    }
    if (lrcContent == null) {
      final deviceFiles = lrcUtils.firstDeviceFilesSync();
      lrcContent = deviceFiles.lrc?.readLrcStringSync();
      if (lrcContent == null) {
        final textInCache = lrcUtils.cachedTxtFile;
        if (textInCache.existsAndValidSync()) {
          lrcContent = textInCache.readLrcStringSync();
        }
      }
      lrcContent ??= deviceFiles.txt?.readLrcStringSync();
    }
    if (lrcContent != null) {
      final lrc = lrcContent.parseLRC();
      if (lrc != null && lrc.lyrics.isNotEmpty) {
        for (final line in lrc.lyrics) {
          lyricsBuffer.writeln(line.readableText);
        }
      } else {
        final split = const LineSplitter().convert(lrcContent);
        for (final line in split) {
          lyricsBuffer.writeln(line);
        }
      }
    }
    final lyricsText = lyricsBuffer.toString().toLowerCase();
    return _PropertySimple.orNull(lyricsText);
  }

  static _Property _splitTextCleanedAndCleanedMinor(
    String text,
    String Function(String) textCleanedForSearch,
    String Function(String)? textCleanedMinorForSearch, {
    bool tryCutBeforeBrackets = false,
    _Property? namesToRemove,
  }) {
    final joinedCleanedFull = textCleanedForSearch(text);
    final joinedCleanedMinorFull = textCleanedMinorForSearch?.call(text);

    final namesCleaned = namesToRemove?.cleaned;
    final namesCleanedMinor = namesToRemove?.cleanedMinor;
    final isMinorSame = joinedCleanedMinorFull == joinedCleanedFull && identical(namesCleanedMinor, namesCleaned);
    final joinedCleanedWithoutNames = namesCleaned == null ? null : _withoutNames(joinedCleanedFull, namesCleaned);
    final joinedCleanedMinorWithoutNames = isMinorSame
        ? joinedCleanedWithoutNames
        : joinedCleanedMinorFull == null || namesCleanedMinor == null
        ? null
        : _withoutNames(joinedCleanedMinorFull, namesCleanedMinor);
    final joinedCleaned = joinedCleanedWithoutNames ?? joinedCleanedFull;
    final joinedCleanedMinor = joinedCleanedMinorWithoutNames ?? joinedCleanedMinorFull;

    final cleaned = _MatchText.splitJoined(joinedCleaned);
    final cleanedMinor = joinedCleanedMinor == null
        ? null
        : isMinorSame || joinedCleanedMinor == joinedCleaned
        ? cleaned // -- cleanup changed nothing, share the same instance
        : _MatchText.splitJoined(joinedCleanedMinor);

    String? joinedCutCleaned;
    String? joinedCutCleanedMinor;
    if (tryCutBeforeBrackets) {
      final cutAtIndex = _indexOfFirstBracketPart(text);
      if (cutAtIndex != null) {
        // -- the index counts parts of the full text, so names are removed after cutting
        joinedCutCleaned = joinedCleanedWithoutNames == null ? cleaned.parts.take(cutAtIndex).join(' ') : _cutWithoutNames(joinedCleanedFull, cutAtIndex, namesCleaned!);
        joinedCutCleanedMinor = isMinorSame
            ? joinedCutCleaned
            : joinedCleanedMinorWithoutNames == null
            ? cleanedMinor?.parts.take(cutAtIndex).join(' ')
            : _cutWithoutNames(joinedCleanedMinorFull!, cutAtIndex, namesCleanedMinor!);
      }
    }

    return _Property._(
      cleaned: cleaned,
      cleanedMinor: cleanedMinor,
      joinedCutCleaned: joinedCutCleaned,
      joinedCutCleanedMinor: joinedCutCleanedMinor,
    );
  }

  /// index of the first part starting with a bracket, ignoring the first (0-1) chars.
  static int? _indexOfFirstBracketPart(String text) {
    int index = 0;
    int charOffset = 0;
    for (final item in text.split(' ')) {
      if (charOffset > 1 && (item.startsWith('(') || item.startsWith('['))) return index;
      index++;
      charOffset += item.length;
    }
    return null;
  }

  static String _cutWithoutNames(String joinedFull, int partsCount, _MatchText names) {
    final cut = joinedFull.split(' ').where((e) => e.isNotEmpty).take(partsCount).join(' ');
    return _withoutNames(cut, names) ?? cut;
  }

  /// [text] without any of [names] standing as whole words, null when none was found.
  /// a name is kept when removing it would leave nothing (ex: a self-titled track).
  static String? _withoutNames(String text, _MatchText names) {
    final items = names.items;
    if (items == null) return _withoutName(text, names.text);
    String? result;
    for (final name in items) {
      final current = result ?? text;
      final withoutName = _withoutName(current, name);
      if (withoutName != null) result = withoutName;
    }
    return result;
  }

  static String? _withoutName(String text, String name) {
    if (name.isEmpty) return null;
    int index = text.indexOf(name);
    if (index == -1) return null;
    String? result;
    while (index != -1) {
      final current = result ?? text;
      final end = index + name.length;
      if (_isWordEdge(current, index - 1) && _isWordEdge(current, end)) {
        final removed = _removeRangeWithAdjacentSpace(current, index, end);
        if (!_hasWordChar(removed)) break;
        result = removed;
        index = removed.indexOf(name);
      } else {
        index = current.indexOf(name, index + 1);
      }
    }
    return result?.trim();
  }

  static String _removeRangeWithAdjacentSpace(String text, int start, int end) {
    if (end < text.length && text.codeUnitAt(end) == 0x20) return text.replaceRange(start, end + 1, '');
    if (start > 0 && text.codeUnitAt(start - 1) == 0x20) return text.replaceRange(start - 1, end, '');
    return text.replaceRange(start, end, '');
  }

  static bool _isWordEdge(String text, int index) => index < 0 || index >= text.length || !_isWordChar(text.codeUnitAt(index));

  /// ascii letters & digits, anything non-ascii counts as a letter.
  static bool _isWordChar(int c) => (c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c >= 0x80;

  static bool _hasWordChar(String text) {
    for (int i = 0; i < text.length; i++) {
      if (_isWordChar(text.codeUnitAt(i))) return true;
    }
    return false;
  }

  /// null when [sortProperty] holds nothing new over [mainProperty], ex: `Beatles, The` for `The Beatles`.
  static _Property? _sortPropertyOrNull(_Property sortProperty, _Property mainProperty) {
    final sortCleaned = sortProperty.cleaned;
    if (sortCleaned.length == 0 || sortCleaned.hasSamePartsAs(mainProperty.cleaned)) return null;
    return sortProperty;
  }

  static _Property? _mapListCleanedAndCleanedMinorOrNull(
    List<String>? splitted,
    String Function(String) textCleanedForSearch,
    String Function(String)? textCleanedMinorForSearch,
  ) {
    if (splitted == null) return null;
    return _mapListCleanedAndCleanedMinor(splitted, textCleanedForSearch, textCleanedMinorForSearch);
  }

  static _Property _mapListCleanedAndCleanedMinor(
    List<String> splitted,
    String Function(String) textCleanedForSearch,
    String Function(String)? textCleanedMinorForSearch,
  ) {
    final cleanedParts = <String>[];
    final cleanedMinorParts = textCleanedMinorForSearch == null ? null : <String>[];
    bool identicalToMinor = true;

    for (final item in splitted) {
      final cleaned = textCleanedForSearch(item);
      if (cleaned.isNotEmpty) cleanedParts.add(cleaned);

      if (cleanedMinorParts != null) {
        final cleanedMinor = textCleanedMinorForSearch!(item);
        if (cleanedMinor.isNotEmpty) cleanedMinorParts.add(cleanedMinor);
        if (identicalToMinor && cleanedMinor != cleaned) identicalToMinor = false;
      }
    }

    final cleaned = _MatchText.splitJoined(cleanedParts.join(' '), items: cleanedParts.length > 1 ? cleanedParts : null);
    final cleanedMinor = cleanedMinorParts == null
        ? null
        : identicalToMinor
        ? cleaned
        : _MatchText.splitJoined(cleanedMinorParts.join(' '), items: cleanedMinorParts.length > 1 ? cleanedMinorParts : null);

    return _Property._(
      cleaned: cleaned,
      cleanedMinor: cleanedMinor,
      joinedCutCleaned: null,
      joinedCutCleanedMinor: null,
    );
  }

  List<Track> filter(String text, {bool? isVideo}) {
    final result = <Track>[];
    void onMatch(_CustomTrackExtended trExt) => result.add(trExt.track);
    _filter(text, onMatch, onMatch, isVideo: isVideo);
    return result;
  }

  ({List<Track> relevant, List<Track> lessRelevant, int bestScore}) filterSplitByRelevance(String text, {bool? isVideo}) {
    final relevant = <Track>[];
    final lessRelevant = <Track>[];
    final bestScore = _filter(text, (trExt) => relevant.add(trExt.track), (trExt) => lessRelevant.add(trExt.track), isVideo: isVideo);
    return (relevant: relevant, lessRelevant: lessRelevant, bestScore: bestScore);
  }

  List<int> filterIndicesAsList(String text) {
    final result = <int>[];
    void onMatch(_CustomTrackExtended trExt) => result.add(trExt.ogIndex);
    _filter(text, onMatch, onMatch);
    return result;
  }

  List<int> filterRelevantIndicesAsList(String text) {
    final result = <int>[];
    void onRelevantMatch(_CustomTrackExtended trExt) => result.add(trExt.ogIndex);
    void onLessRelevantMatch(_CustomTrackExtended trExt) {}
    _filter(text, onRelevantMatch, onLessRelevantMatch);
    return result;
  }

  Set<int> filterIndicesAsSet(String text) {
    final result = <int>{};
    void onMatch(_CustomTrackExtended trExt) => result.add(trExt.ogIndex);
    _filter(text, onMatch, onMatch);
    return result;
  }

  /// rank of each track by its index, 1 is the best match and 0 is no match.
  /// less relevant tracks rank after all relevant ones, like [filterSplitByRelevance].
  ({Int32List ranks, int matchesCount}) filterRanks(String text) {
    final ranks = Int32List(_tracksExtended.length);
    final lessRelevant = <_CustomTrackExtended>[];
    int matchesCount = 0;
    void onRelevantMatch(_CustomTrackExtended trExt) => ranks[trExt.ogIndex] = ++matchesCount;
    _filter(text, onRelevantMatch, lessRelevant.add);
    for (final trExt in lessRelevant) {
      ranks[trExt.ogIndex] = ++matchesCount;
    }
    return (ranks: ranks, matchesCount: matchesCount);
  }

  int _filter(
    String text,
    void Function(_CustomTrackExtended trExt) onRelevantMatch,
    void Function(_CustomTrackExtended trExt) onLessRelevantMatch, {
    bool? isVideo,
  }) {
    final queryProperty = _splitTextCleanedAndCleanedMinor(text.trimAll(), textCleanedForSearch, textCleanedMinorForSearch);

    final calculator = _ScoreCalculator(
      matcher: const _StringMatcher(),
      query: queryProperty.cleaned,
      queryMinor: queryProperty.cleanedMinor,
    );

    final scored = <int, List<_CustomTrackExtended>>{};
    int bestScore = 0;

    for (final trExt in _tracksExtended) {
      if (isVideo != null && (trExt.track is Video) != isVideo) continue;
      final score = calculator.calculate(trExt);
      // -- score must be > 0, otherwise would always show results with high listen counts
      if (score > 0) {
        if (score > bestScore) bestScore = score;
        final scoreKey = score * trExt.listensMultiplier;
        (scored[scoreKey] ??= []).add(trExt);
      }
    }

    final relevantMinScore = relevantMinScoreOf(bestScore);
    final sortedKeys = scored.keys.toFixedList()..sort((a, b) => b.compareTo(a));
    for (final scoreKey in sortedKeys) {
      final innerList = scored[scoreKey]!;
      for (final e in innerList) {
        final score = scoreKey ~/ e.listensMultiplier;
        if (score >= relevantMinScore) {
          onRelevantMatch(e);
        } else {
          onLessRelevantMatch(e);
        }
      }
    }
    return bestScore;
  }

  static String Function(String text) _functionOfCleanup(bool enableSearchCleanup) {
    return (String textToClean) => enableSearchCleanup ? textToClean.cleanUpForComparison : textToClean.toLowerCase();
  }
}

class _CustomTrackExtended {
  final int ogIndex;
  final Track track;
  final _Property? splitTitle;
  final _Property? splitFilename;
  final _Property? splitFolder;
  final _Property? splitAlbum;
  final _Property? splitAlbumArtist;
  final _Property? splitArtist;
  final _Property? splitGenre;
  final _Property? splitStyle;
  final _Property? splitComposer;
  final _SortProperties? sortProperties;
  final _Property? splitComment;
  final _PropertySimple? description;
  final _Property? splitMoods;
  final _Property? splitTags;
  final _Property? splitLanguages;
  final _PropertySimple? year;
  final _PropertySimple? lyrics;
  final int? listensCount;
  final int listensMultiplier;

  const _CustomTrackExtended({
    required this.ogIndex,
    required this.track,
    required this.splitTitle,
    required this.splitFilename,
    required this.splitFolder,
    required this.splitAlbum,
    required this.splitAlbumArtist,
    required this.splitArtist,
    required this.splitGenre,
    required this.splitStyle,
    required this.splitComposer,
    required this.sortProperties,
    required this.splitComment,
    required this.description,
    required this.splitMoods,
    required this.splitTags,
    required this.splitLanguages,
    required this.year,
    required this.lyrics,
    required this.listensCount,
    required this.listensMultiplier,
  });
}

/// A text alongside everything needed to match against it, precomputed once.
///
/// [mask] & [partsMasks] are character-presence bitsets, they allow rejecting
/// impossible substring matches without touching the strings themselves.
///
/// by claude
class _MatchText {
  final String text;
  final int length;
  final int mask;
  final List<String> parts;
  final Uint32List partsLengths;
  final Uint32List partsMasks;

  /// each value of a multi-value property (ex: artists), null otherwise.
  final List<String>? items;

  _MatchText(this.text, this.parts, this.items) : length = text.length, mask = charsMaskOf(text), partsLengths = Uint32List(parts.length), partsMasks = Uint32List(parts.length) {
    for (int i = 0; i < parts.length; i++) {
      final part = parts[i];
      partsLengths[i] = part.length;
      partsMasks[i] = charsMaskOf(part);
    }
  }

  factory _MatchText.splitJoined(String joined, {List<String>? items}) {
    final parts = <String>[];
    for (final part in joined.split(' ')) {
      if (part.isNotEmpty) parts.add(part);
    }
    return _MatchText(joined, parts, items);
  }

  /// same words in any order, ex: `beatles the` and `the beatles`.
  bool hasSamePartsAs(_MatchText other) {
    if (text == other.text) return true;
    final otherParts = other.parts;
    if (mask != other.mask || parts.length != otherParts.length) return false;
    final sortedParts = parts.toFixedList()..sort();
    final otherSortedParts = otherParts.toFixedList()..sort();
    for (int i = 0; i < sortedParts.length; i++) {
      if (sortedParts[i] != otherSortedParts[i]) return false;
    }
    return true;
  }

  bool matchesExactly(String query) {
    if (text == query) return true;
    final items = this.items;
    if (items != null) {
      for (final item in items) {
        if (item == query) return true;
      }
    }
    return false;
  }

  static int charsMaskOf(String text) {
    int mask = 0;
    for (int i = 0; i < text.length; i++) {
      mask |= 1 << (text.codeUnitAt(i) & 31);
    }
    return mask;
  }
}

class _Property {
  final _MatchText cleaned;

  /// null when cleanup is disabled, and identical to [cleaned] when cleanup changed nothing.
  final _MatchText? cleanedMinor;
  final String? joinedCutCleaned;
  final String? joinedCutCleanedMinor;

  const _Property._({
    required this.cleaned,
    required this.cleanedMinor,
    required this.joinedCutCleaned,
    required this.joinedCutCleanedMinor,
  });
}

class _SortProperties {
  final _Property? title, artist, album, albumArtist, composer;

  const _SortProperties._({
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.composer,
  });

  static _SortProperties? orNull({
    required _Property? title,
    required _Property? artist,
    required _Property? album,
    required _Property? albumArtist,
    required _Property? composer,
  }) {
    if (title == null && artist == null && album == null && albumArtist == null && composer == null) return null;
    return _SortProperties._(
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      composer: composer,
    );
  }
}

class _PropertySimple {
  final String joined;

  const _PropertySimple._({
    required this.joined,
  });

  static _PropertySimple? orNull(String? joined) {
    if (joined == null || joined.isEmpty) return null;
    return _PropertySimple._(joined: joined);
  }
}

class _ScoreCalculator {
  final _StringMatcher matcher;
  final _MatchText query;
  final _MatchText? queryMinor;

  /// cleanup changed nothing in the query, so a property that also wasn't
  /// changed by cleanup would be matched against the exact same text twice.
  final bool _queryMinorIsSame;

  _ScoreCalculator({
    required this.matcher,
    required this.query,
    required this.queryMinor,
  }) : _queryMinorIsSame = queryMinor == null || identical(queryMinor, query);

  late final FuzzyMatcher _queryFuzzy = FuzzyMatcher(query.text);
  late final FuzzyMatcher? _queryMinorFuzzy = queryMinor == null ? null : FuzzyMatcher(queryMinor!.text);

  int score = 0;

  void scorePropertySimple(_PropertySimple? propertyString, {int multiplier = 1}) {
    if (propertyString == null) return;

    if (propertyString.joined.contains(query.text)) {
      score += 20 * multiplier;
    }
  }

  /// whether any score was added.
  bool scoreProperty(_Property? property, {int multiplier = 1, int? exactMultiplier, bool allowFuzzy = false, bool preferPrefix = false}) {
    if (property == null) return false;

    final cleaned = property.cleaned;
    if (cleaned.length == 0) return false;
    if (query.length == 0) return false;

    final cleanedMinor = property.cleanedMinor;
    // -- null when both sides are untouched by cleanup, matching them would repeat the exact same comparisons.
    final queryMinorToMatch = _queryMinorIsSame && identical(cleanedMinor, cleaned) ? null : queryMinor;
    final queryMinorText = queryMinorToMatch?.text;

    // -- exact match, or of any single value in multi-value properties
    // -- ex: `"still here"` == `"still here"`, `"lil texas"` in `["dimitri k", "lil texas"]`
    final exactMatchMultiplier = exactMultiplier ?? multiplier;
    if (cleaned.matchesExactly(query.text)) {
      score += 400 * exactMatchMultiplier;
      return true;
    } else if (cleanedMinor != null && queryMinorText != null && cleanedMinor.matchesExactly(queryMinorText)) {
      score += 400 * exactMatchMultiplier;
      return true;
    }

    // -- same as exact match, but without the brackets possibly in title
    // -- ex: `"still here"` == `"still here"(feat. amy)`
    // -- worth noting that _simpleRatioForSplits picks the best match ratio not combined average,
    // -- so this might not be always useful, but it shines when exact matches score better than
    // -- the ones with brackets, putting it further down instead of first.
    // -- (ex: "without" makes their score similar, but "without me" gives 'false?' advantage)
    final joinedCutCleaned = property.joinedCutCleaned;
    final joinedCutCleanedMinor = property.joinedCutCleanedMinor;
    if (joinedCutCleaned != null && joinedCutCleaned == query.text) {
      score += 400 * multiplier;
      return true;
    } else if (joinedCutCleanedMinor != null && joinedCutCleanedMinor == queryMinorText) {
      score += 400 * multiplier;
      return true;
    }

    // -- names are mostly filtered by typing their start, the start length relative to the name shouldn't matter
    if (preferPrefix) {
      final startsWithQuery = cleaned.text.startsWith(query.text) || (cleanedMinor != null && queryMinorText != null && cleanedMinor.text.startsWith(queryMinorText));
      if (startsWithQuery) {
        score += 200 * multiplier;
        return true;
      }
    }

    final matchingPercentageCleaned = matcher.compareMatchingPercentage(query, cleaned, fuzzy: allowFuzzy ? _queryFuzzy : null);
    if (matchingPercentageCleaned > 0) {
      score += (matchingPercentageCleaned * 200).round() * multiplier;
      return true;
    }

    if (cleanedMinor == null || queryMinorToMatch == null) return false;

    final matchingPercentageCleanedMinor = matcher.compareMatchingPercentage(queryMinorToMatch, cleanedMinor, fuzzy: allowFuzzy ? _queryMinorFuzzy : null);
    final addedScore = (matchingPercentageCleanedMinor * 300).round() * multiplier;
    score += addedScore;
    return addedScore > 0;
  }

  int calculate(_CustomTrackExtended trExt) {
    score = 0;

    // -- sort tags only when their own field missed, so they never add up over it
    final sort = trExt.sortProperties;

    // -- no early exit on a high score, it would rank below weaker matches that kept adding up (ex: filename repeating the title)
    final didScoreTitle = scoreProperty(trExt.splitTitle, multiplier: 6, allowFuzzy: true);
    if (!didScoreTitle && sort != null) scoreProperty(sort.title, multiplier: 6, allowFuzzy: true);
    final didScoreArtist = scoreProperty(trExt.splitArtist, multiplier: 2, exactMultiplier: 6, allowFuzzy: true);
    if (!didScoreArtist && sort != null) scoreProperty(sort.artist, multiplier: 2, exactMultiplier: 6, allowFuzzy: true);
    final didScoreAlbum = scoreProperty(trExt.splitAlbum, multiplier: 2, allowFuzzy: true);
    if (!didScoreAlbum && sort != null) scoreProperty(sort.album, multiplier: 2, allowFuzzy: true);
    scoreProperty(trExt.splitFilename, multiplier: 1, allowFuzzy: true);
    // -- prevent scoring more if already found in main properties
    // -- for example very useful to prevent lyrics in description from producing more score
    if (score > 0) return score;
    scoreProperty(trExt.splitFolder);
    final didScoreAlbumArtist = scoreProperty(trExt.splitAlbumArtist);
    if (!didScoreAlbumArtist && sort != null) scoreProperty(sort.albumArtist);
    scoreProperty(trExt.splitGenre);
    scoreProperty(trExt.splitStyle);
    final didScoreComposer = scoreProperty(trExt.splitComposer);
    if (!didScoreComposer && sort != null) scoreProperty(sort.composer);
    scoreProperty(trExt.splitComment);
    scorePropertySimple(trExt.description);
    scoreProperty(trExt.splitMoods);
    scoreProperty(trExt.splitTags);
    scoreProperty(trExt.splitLanguages);
    scorePropertySimple(trExt.year);
    scorePropertySimple(trExt.lyrics);

    return score;
  }

  int calculateKey(_SearchKey key) {
    score = 0;

    final didScoreTitle = scoreProperty(key.title, multiplier: 6, allowFuzzy: true, preferPrefix: true);
    if (!didScoreTitle) scoreProperty(key.titleSort, multiplier: 6, allowFuzzy: true, preferPrefix: true);
    final titleAliases = key.titleAliases;
    if (titleAliases != null) {
      int bestNameScore = score;
      for (final titleAlias in titleAliases) {
        score = 0;
        scoreProperty(titleAlias, multiplier: 6, allowFuzzy: true, preferPrefix: true);
        if (score > bestNameScore) bestNameScore = score;
      }
      score = bestNameScore;
    }
    final didScoreSubtitle = scoreProperty(
      key.subtitle,
      multiplier: 2,
      exactMultiplier: 6,
      allowFuzzy: true,
      preferPrefix: true,
    );
    if (!didScoreSubtitle) {
      scoreProperty(
        key.subtitleSort,
        multiplier: 2,
        exactMultiplier: 6,
        allowFuzzy: true,
        preferPrefix: true,
      );
    }
    if (score > 0) return score;
    final extras = key.extras;
    if (extras != null) {
      for (final extra in extras) {
        scoreProperty(extra);
      }
    }

    return score;
  }
}

class _StringMatcher {
  const _StringMatcher();

  /// Does NOT check if [query] == [property]. this must be done manually before calling this function.
  double compareMatchingPercentage(
    _MatchText query,
    _MatchText property, {
    FuzzyMatcher? fuzzy,
  }) {
    double finalRatio = 0.0;

    if (_maxSimpleRatio(query.length, property.length, 0.7, 1.0) > _kMinEffectiveRatio && _canContain(query.length, query.mask, property.length, property.mask)) {
      finalRatio = _simpleRatio(query.text, query.length, property.text, property.length, 0.7, 1.0);
    }

    if (finalRatio < 0.7) {
      final ratioForSplits = _simpleRatioForSplits(query, property, _requiredRatio(finalRatio));
      if (ratioForSplits > finalRatio) finalRatio = ratioForSplits;
    }

    if (fuzzy != null && finalRatio < _kMaxLevenshtienRatio) {
      final requiredRatio = _requiredRatio(finalRatio);
      // -- distance is at least the length difference, so the ratio can never exceed min/max length
      if (_maxSimpleRatio(query.length, property.length, _kMaxLevenshtienRatio, _kMaxLevenshtienRatio) > requiredRatio) {
        final maxLen = query.length > property.length ? query.length : property.length;
        final maxDistance = (maxLen * (1 - requiredRatio / _kMaxLevenshtienRatio)).floor();
        final distance = fuzzy.distanceTo(property.text, property.length, maxDistance);
        if (distance <= maxDistance) {
          final levenshteinRatio = (1 - distance / maxLen) * _kMaxLevenshtienRatio;
          if (levenshteinRatio > finalRatio) finalRatio = levenshteinRatio;
        }
      }
    }

    return finalRatio.roundDecimals(_kRoundDecimals);
  }

  /// anything below this rounds down to zero, so it doesn't affect the score
  static double _requiredRatio(double finalRatio) => finalRatio > _kMinEffectiveRatio ? finalRatio : _kMinEffectiveRatio;

  /// highest ratio [_simpleRatio] could possibly return for these lengths
  static double _maxSimpleRatio(int queryLength, int propertyLength, double queryMultiplier, double propertyMultiplier) {
    if (propertyLength < queryLength) {
      if (queryLength == 0) return 0.0;
      return (propertyLength / queryLength) * queryMultiplier;
    }
    if (propertyLength == 0) return 0.0;
    return (queryLength / propertyLength) * propertyMultiplier;
  }

  /// whether the shorter text can be contained in the longer one, judging by their characters only.
  static bool _canContain(int queryLength, int queryMask, int propertyLength, int propertyMask) {
    return propertyLength < queryLength ? propertyMask & ~queryMask == 0 : queryMask & ~propertyMask == 0;
  }

  double _simpleRatioForSplits(_MatchText query, _MatchText property, double requiredRatio) {
    final querySplitsLength = query.parts.length;
    final propertySplitsLength = property.parts.length;
    if (querySplitsLength == 0) return 0.0;

    // -- ex: query="where go", property: "go"
    // -- so decrease score to allow tracks with "where do we go" to appear
    final queryMorePartsMultiplier = querySplitsLength > propertySplitsLength ? 0.5 : 1.0;
    // -- the average ratio is scaled again by the fraction of matched query parts,
    // -- ex: query="lil texas", property "lil xan" falls far behind one having both parts.
    final requiredScaledRatio = requiredRatio * querySplitsLength * querySplitsLength / queryMorePartsMultiplier;

    final queryLengths = query.partsLengths;
    final queryMasks = query.partsMasks;
    final propertyLengths = property.partsLengths;
    final propertyMasks = property.partsMasks;

    double combinedRatio = 0.0;
    int matchedParts = 0;
    for (int qi = 0; qi < querySplitsLength; qi++) {
      final remainingParts = querySplitsLength - qi;
      // -- even perfect matches for all the remaining parts wouldn't reach the required ratio
      if ((combinedRatio + remainingParts) * (matchedParts + remainingParts) <= requiredScaledRatio) return 0.0;

      final qLength = queryLengths[qi];
      final qMask = queryMasks[qi];

      // -- max ratio has great advantage over combining all ratios
      // -- yes it will no longer favour shorter matches, but would
      // -- allow better sorting using other factors (ex: listens count)
      double maxRatioForQPart = 0.0;
      for (int pi = 0; pi < propertySplitsLength; pi++) {
        final pLength = propertyLengths[pi];
        // -- a part under half the query part only matches by chance, ex: `a` in `take`
        if (pLength * 2 < qLength) continue;
        if (_maxSimpleRatio(qLength, pLength, 0.4, 1.0) <= maxRatioForQPart) continue;
        if (!_canContain(qLength, qMask, pLength, propertyMasks[pi])) continue;
        final qpRatio = _simpleRatio(query.parts[qi], qLength, property.parts[pi], pLength, 0.4, 1.0);
        if (qpRatio > maxRatioForQPart) maxRatioForQPart = qpRatio;
        if (maxRatioForQPart >= 1.0) break;
      }
      if (maxRatioForQPart > 0) {
        combinedRatio += maxRatioForQPart;
        matchedParts++;
      }
    }

    return combinedRatio * matchedParts * queryMorePartsMultiplier / (querySplitsLength * querySplitsLength);
  }

  double _simpleRatio(
    String query,
    int queryLength,
    String property,
    int propertyLength,
    double queryMultiplier,
    double propertyMultiplier,
  ) {
    if (propertyLength < queryLength) {
      final matchIndex = query.indexOf(property);
      if (matchIndex >= 0) {
        final offsetMultiplier = 1 - (matchIndex / queryLength);
        return (propertyLength / queryLength) * offsetMultiplier * queryMultiplier;
      }
    } else {
      final matchIndex = property.indexOf(query);
      if (matchIndex >= 0) {
        final offsetMultiplier = 1 - (matchIndex / propertyLength);
        return (queryLength / propertyLength) * offsetMultiplier * propertyMultiplier;
      }
    }
    return 0.0;
  }

  static const int _kRoundDecimals = 1;
  static const double _kMaxLevenshtienRatio = 0.2;

  /// lowest ratio that survives [_kRoundDecimals] rounding, minus an epsilon so it stays inclusive.
  static const double _kMinEffectiveRatio = 0.05 - 1e-9;
}

typedef TracksSearchTrackParams = ({
  String title,
  String artist,
  String album,
  String albumArtist,
  String genre,
  String style,
  String composer,
  FTagsMultiValues? multiValues,
  FTagsSortInfo? sortInfo,
  int? year,
  String? comment,
  String? description,
  String? lyrics,
  List<String>? moods,
  List<String>? tags,
  List<String>? languages,
  String? networkFolderName,
  String path,
  bool isVideo,
  int? listensCount,
});

typedef TracksSearchParams = ({
  List<TracksSearchTrackParams> tracks,
  SplitArtistGenreConfigsWrapper splitConfig,
  List<TrackSearchFilter> filters,
  bool cleanup,
  String lyricsCacheDirectory,
  LyricsLocations? lyricsLocations,
  int listensBoost,
  SendPort sendPort,
});
