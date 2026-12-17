import 'package:dart_extensions/dart_extensions.dart';

import 'package:namida/core/constants.dart';

class FileMatcher {
  final Set<String> allAudioFiles;
  FileMatcher.init({bool buildIndex = true, required this.allAudioFiles}) {
    if (buildIndex) _fillData();
  }

  final _allFilesByName = <String, List<String>>{};
  final _allFilesByNameWOExt = <String, List<String>>{};
  final _allFilesByCleanedToken = <String, List<String>>{};
  final _allFilesByTitleToken = <String, List<String>>{};
  final _allFilesByArtistToken = <String, List<String>>{};

  void _fillData() {
    for (final path in allAudioFiles) {
      final filename = path.getFilename;
      final filenameWOExt = path.getFilenameWOExt;

      _allFilesByName.addForce(filename, path);
      _allFilesByNameWOExt.addForce(filenameWOExt, path);

      final cleaned = filename.cleanUpForComparison;
      for (final token in cleaned.split(' ')) {
        if (token.isNotEmpty) _allFilesByCleanedToken.addForce(token, path);
      }

      final l = FileMatcher.getTitleAndArtistFromFilename(filename);
      final title = l.$1;
      final artist = l.$2;
      for (final token in title.split(' ')) {
        if (token.isNotEmpty) _allFilesByTitleToken.addForce(token, path);
      }
      for (final token in artist.split(' ')) {
        if (token.isNotEmpty) _allFilesByArtistToken.addForce(token, path);
      }
    }
  }

  String? getSuggestion(String path) {
    final all = _getAllSuggestionsInternal(path, singleOnly: true);
    return all.firstOrNull;
  }

  Iterable<String> getAllSuggestions(String path) {
    return _getAllSuggestionsInternal(path, singleOnly: false);
  }

  Iterable<String> _getAllSuggestionsInternal(
    String filePathToMatch, {
    bool singleOnly = false,
  }) {
    int? latestPriority;
    bool requiresSorting = false;
    final matches = <(String, int)>[];

    void addMatch(String filePath, int priority) {
      matches.add((filePath, priority));
      if (!requiresSorting) {
        if (latestPriority == null) {
          latestPriority = priority;
        } else if (priority != latestPriority) {
          requiresSorting = true;
        }
      }
    }

    final filenameToMatch = filePathToMatch.getFilename;
    final filenameWOExtToMatch = filePathToMatch.getFilenameWOExt;

    // -- filename
    if (_allFilesByName.isNotEmpty) {
      final matches = _allFilesByName[filenameToMatch] ?? [];
      for (final e in matches) {
        if (singleOnly) return [e];
        addMatch(e, 0);
      }
    }

    // -- filename without ext
    if (_allFilesByNameWOExt.isNotEmpty) {
      final matches = _allFilesByNameWOExt[filenameWOExtToMatch] ?? [];
      for (final e in matches) {
        if (singleOnly) return [e];
        addMatch(e, 1);
      }
    }

    final filenameToMatchCleaned = filenameToMatch.cleanUpForComparison;
    final l = FileMatcher.getTitleAndArtistFromFilename(filenameToMatch);
    final trackTitle = l.$1;
    final trackArtist = l.$2;

    if (_allFilesByCleanedToken.isNotEmpty) {
      final queryTokens = filenameToMatchCleaned.split(' ').where((t) => t.isNotEmpty);
      if (queryTokens.isNotEmpty) {
        final sets = queryTokens.map((t) => _allFilesByCleanedToken[t]?.toSet() ?? <String>{});
        final matches = sets.reduce((a, b) => a.intersection(b));
        for (final path in matches) {
          if (singleOnly) return [path];
          addMatch(path, 2);
        }
      }
    }

    // -- title + artist
    if (_allFilesByTitleToken.isNotEmpty && _allFilesByArtistToken.isNotEmpty) {
      final titleFragment = trackTitle.splitFirst('(');
      final titleTokens = titleFragment.split(' ').where((t) => t.isNotEmpty).toSet();
      final artistTokens = trackArtist.split(' ').where((t) => t.isNotEmpty).toSet();

      if (titleTokens.isNotEmpty && artistTokens.isNotEmpty) {
        final titleMatches = titleTokens.map((t) => _allFilesByTitleToken[t]?.toSet() ?? <String>{}).reduce((a, b) => a.intersection(b));
        final artistMatches = artistTokens.map((t) => _allFilesByArtistToken[t]?.toSet() ?? <String>{}).reduce((a, b) => a.intersection(b));
        for (final path in titleMatches.intersection(artistMatches)) {
          if (singleOnly) return [path];
          addMatch(path, 3);
        }
      }
    }

    // -- fallback, if index was not built
    if (_allFilesByName.isEmpty && _allFilesByNameWOExt.isEmpty && _allFilesByCleanedToken.isEmpty && _allFilesByTitleToken.isEmpty) {
      for (final path in allAudioFiles) {
        final fileSystemFilename = path.getFilename;
        if (filenameToMatch == fileSystemFilename) {
          if (singleOnly) return [path];
          addMatch(path, 0);
          continue;
        }
        final fileSystemFilenameWOExt = path.getFilenameWOExt;
        if (filenameWOExtToMatch == fileSystemFilenameWOExt) {
          if (singleOnly) return [path];
          addMatch(path, 1);
          continue;
        }
        final fileSystemFilenameCleaned = fileSystemFilename.cleanUpForComparison;
        if (fileSystemFilenameCleaned.contains(filenameToMatchCleaned)) {
          addMatch(path, 2);
          continue;
        }
        if (fileSystemFilenameCleaned.contains(trackTitle.splitFirst('(')) && fileSystemFilenameCleaned.contains(trackArtist)) {
          addMatch(path, 3);
        }
      }
    }

    if (requiresSorting) matches.sortBy((e) => e.$2);
    return matches.map((e) => e.$1);
  }

  void dispose() {
    _allFilesByName.clear();
    _allFilesByNameWOExt.clear();
    _allFilesByCleanedToken.clear();
    _allFilesByTitleToken.clear();
    _allFilesByArtistToken.clear();
  }

  /// (title, artist)
  static (String, String) getTitleAndArtistFromFilename(String filename) {
    final filenameWOEx = filename.replaceAll('_', ' ');
    List<String> titleAndArtist;

    /// preferring to split by [' - '], since there are artists that has '-' in their name.
    titleAndArtist = _splitOutsideBrackets(filenameWOEx, ' - ') ?? _splitOutsideBrackets(filenameWOEx, '-') ?? filenameWOEx.split(' - ');
    if (titleAndArtist.length == 1) {
      titleAndArtist = filenameWOEx.split('-');
    }

    /// in case splitting produced 2 entries or more, it means its high likely to be [artist - title]
    /// otherwise [title] will be the [filename] and [artist] will be [Unknown]
    final title = titleAndArtist.length >= 2 ? titleAndArtist[1].trimAll() : filenameWOEx;
    final artist = titleAndArtist.length >= 2 ? titleAndArtist[0].trimAll() : UnknownTags.ARTIST;

    final cleanedUpTitle = _cleanUpFilenameTitle(title);
    final cleanedUpArtist = _cleanUpFilenameArtist(artist);

    return (cleanedUpTitle.isEmpty ? filenameWOEx.trimAll() : cleanedUpTitle, cleanedUpArtist.isEmpty ? UnknownTags.ARTIST : cleanedUpArtist);
  }

  static String _cleanUpFilenameTitle(String title) => _stripParenGroups(_stripBracketGroups(title, isTitle: true));

  static String _cleanUpFilenameArtist(String artist) => _stripParenGroups(_stripBracketGroups(artist, isTitle: false));

  /// `A - B 『C - D』` => `[A, B 『C - D』]`, null when [separator] is only inside brackets or missing.
  static List<String>? _splitOutsideBrackets(String text, String separator) {
    if (!text.contains(separator)) return null;
    List<String>? parts;
    int partStart = 0;
    int i = 0;
    while (i < text.length) {
      final dash = _nextDash(text, i, asciiOnly: true);
      if (dash < 0) break;
      i = dash + 1;
      final start = separator.length == 1 ? dash : dash - 1;
      if (start < partStart || !text.startsWith(separator, start)) continue;
      (parts ??= []).add(text.substring(partStart, start));
      partStart = start + separator.length;
      i = partStart;
    }
    if (parts == null) return null;
    parts.add(text.substring(partStart));
    return parts;
  }

  static bool _isDash(int code) => code == 0x2D || code == 0x2013 || code == 0x2014;

  static int _nextDash(String text, int start, {required bool asciiOnly}) {
    int depth = 0;
    for (int i = start; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (depth == 0 && (asciiOnly ? code == 0x2D : _isDash(code))) return i;
      final change = _bracketsDepthChange[code];
      if (change != null && (depth > 0 || change > 0)) depth += change;
    }
    return -1;
  }

  static final _bracketsDepthChange = <int, int>{
    for (final c in '([{（［｛「『【〔〈《〖〘'.codeUnits) c: 1,
    for (final c in ')]}）］｝」』】〕〉》〗〙'.codeUnits) c: -1,
  };

  static final _irregularWhitespace = RegExp(r'  |[^\S ]');
  static final _bracketGroupRegex = RegExp(r'\[[^\]]*\]');
  static final _parenGroupRegex = RegExp(r'\([^)]*\)');

  /// groups that carry actual identity of the track, ex: `(feat. X)`, `(Slowed Remix)`.
  static final _meaningfulParenGroupRegex = RegExp(
    r'\b(?:feat|ft|featuring|remix|rmx|remixed|mix|bootleg|mashup|cover|edit|flip|vip|acoustic|instrumental|version|sped|slowed|nightcore|reverb)\b',
    caseSensitive: false,
  );

  /// `[Group] Title [1080p]` => `Title`, keeps the middle when the name starts with a tag.
  static String _stripBracketGroups(String text, {required bool isTitle}) {
    if (!text.contains('[')) return _irregularWhitespace.hasMatch(text) ? text.trimAll() : text.trim();
    final stripped = text.replaceAll(_bracketGroupRegex, ' ').trimAll();
    if (stripped.isNotEmpty) return stripped;
    return isTitle ? text.splitFirst('[').trimAll() : text.splitLast(']').trimAll();
  }

  /// `Title (Official Video) (Remix)` => `Title (Remix)`.
  static String _stripParenGroups(String text) {
    if (!text.contains('(')) return text;
    final stripped = text.replaceAllMapped(_parenGroupRegex, (m) {
      final group = m[0]!;
      return _meaningfulParenGroupRegex.hasMatch(group) ? group : ' ';
    }).trimAll();
    return stripped.isEmpty ? text.trimAll() : stripped;
  }
}

// by claude
/// `artist - title` parts of a filename for a track missing one of these tags, a known tag decides which part is the missing one.
class FilenameParts {
  final String _text;
  final int _start;
  final List<int> _dashes;

  const FilenameParts._(this._text, this._start, this._dashes);

  /// A dash needs a space on either side. Keep Spider-Man and -- whole.
  factory FilenameParts.parse(String filenameWOExt) {
    final text = filenameWOExt.replaceAll('_', ' ').trim();
    if (text.isEmpty) return FilenameParts._(filenameWOExt, 0, const []);
    List<int>? dashes;
    int start = 0;
    int partStart = 0;
    int i = 0;
    while (i < text.length) {
      final dash = FileMatcher._nextDash(text, i, asciiOnly: false);
      if (dash < 0 || dash == text.length - 1) break;
      i = dash + 1;
      if (dash <= partStart) continue;
      final previous = text.codeUnitAt(dash - 1);
      final next = text.codeUnitAt(i);
      if (previous != 0x20 && next != 0x20) continue;
      if (FileMatcher._isDash(previous) || FileMatcher._isDash(next)) continue;
      int end = dash;
      while (end > partStart && text.codeUnitAt(end - 1) == 0x20) {
        end--;
      }
      if (end == partStart) continue;
      if (partStart == 0 && end <= 4 && _trackNumberRegex.hasMatch(text.substring(0, end))) {
        start = i;
      } else {
        (dashes ??= []).add(dash);
      }
      partStart = i;
    }
    return FilenameParts._(text, start, dashes ?? const []);
  }

  String _range(int start, int end) {
    final from = start == 0 ? _start : _dashes[start - 1] + 1;
    final to = end > _dashes.length ? _text.length : _dashes[end - 1];
    return _text.substring(from, to).trim();
  }

  String titleFor({required List<String>? artists}) {
    final count = _dashes.length + 1;
    int start = 0;
    int end = count;
    if (count > 1) {
      if (artists == null || _hasArtist(_range(0, 1), artists)) {
        start++;
      } else if (_hasArtist(_range(count - 1, count), artists)) {
        end--;
      }
    }
    final title = _range(start, end);
    final cleaned = _cleanUpTitle(title);
    return cleaned.isEmpty ? title : cleaned;
  }

  /// the first part, or the last one when [title] is the part before it.
  String artistFor({required String? title}) {
    if (_dashes.isEmpty) return UnknownTags.ARTIST;
    final isTitleFirst = title != null && _isTitleBeforeLastPart(title);
    final last = _dashes.length;
    final artistPart = isTitleFirst ? _range(last, last + 1) : _range(0, 1);
    final artist = FileMatcher._cleanUpFilenameArtist(artistPart);
    return artist.isEmpty ? UnknownTags.ARTIST : artist;
  }

  /// (title, artist) for the tag editor. an empty one is filled with the other as the known tag, both are guessed when both or none are empty.
  (String, String) guessTitleAndArtist({
    required String title,
    required String artist,
    required List<String> Function(String artist) splitArtist,
  }) {
    final isTitleEmpty = title.isEmpty;
    if (isTitleEmpty == artist.isEmpty) {
      final guessedTitle = titleFor(artists: null);
      final guessedArtist = artistFor(title: null);
      return (guessedTitle, guessedArtist);
    }
    if (isTitleEmpty) {
      final artists = splitArtist(artist);
      final guessedTitle = titleFor(artists: artists);
      return (guessedTitle, artist);
    }
    final guessedArtist = artistFor(title: title);
    return (title, guessedArtist);
  }

  /// Shortest runs first. The suggestions provider stops when the result limit is reached.
  Iterable<String> toSuggestions() sync* {
    final count = _dashes.length + 1;
    final needsCleanup = _text.contains('[') || _text.contains('(') || FileMatcher._irregularWhitespace.hasMatch(_text);
    for (int length = 1; length <= count; length++) {
      for (int start = 0; start + length <= count; start++) {
        final raw = _range(start, start + length);
        if (needsCleanup || _hasEdgeDash(raw)) {
          final cleaned = _cleanUpTitle(raw);
          if (cleaned.isNotEmpty && cleaned != raw) yield cleaned;
        }
        yield raw;
      }
    }
  }

  bool _isTitleBeforeLastPart(String title) {
    final count = _dashes.length + 1;
    final titleWords = _words(title);
    final afterFirstText = _range(1, count);
    final afterFirstWords = _titleWords(afterFirstText);
    if (afterFirstWords.startsWith(titleWords) || titleWords.startsWith(afterFirstWords)) return false;
    final beforeLastText = _range(0, count - 1);
    final beforeLastWords = _titleWords(beforeLastText);
    return beforeLastWords.startsWith(titleWords);
  }

  static bool _hasArtist(String part, List<String> artists) {
    if (artists.contains(part)) return true;
    final original = FileMatcher._cleanUpFilenameArtist(part);
    if (_matchesArtist(original, artists)) return true;
    final cleaned = original.replaceFirst(_creditPrefix, '');
    if (cleaned != original && _matchesArtist(cleaned, artists)) return true;
    final feature = _featuredArtist.firstMatch(cleaned);
    if (feature != null && _matchesArtist(cleaned.substring(0, feature.start), artists)) return true;
    if (!_collaboration.hasMatch(cleaned)) return false;
    for (final credit in cleaned.split(_collaboration)) {
      if (_matchesArtist(credit, artists)) return true;
    }
    return false;
  }

  static bool _matchesArtist(String credit, List<String> artists) {
    final words = _words(credit);
    if (words.length <= 2) return false; // only the padding spaces
    for (final artist in artists) {
      if (_words(artist) == words) return true;
    }
    return false;
  }

  static bool _hasEdgeDash(String text) => text.isNotEmpty && (FileMatcher._isDash(text.codeUnitAt(0)) || FileMatcher._isDash(text.codeUnitAt(text.length - 1)));

  static String _cleanUpTitle(String title) {
    final cleaned = FileMatcher._cleanUpFilenameTitle(title);
    return _hasEdgeDash(cleaned) ? cleaned.replaceAll(_edgeDashesRegex, '') : cleaned;
  }

  static String _titleWords(String title) => _words(FileMatcher._cleanUpFilenameTitle(title));

  /// Pad both ends so prefix comparisons match whole words.
  static String _words(String text) => ' ${text.normalizeAccents.toLowerCase().replaceAll(_nonWordCharsRegex, ' ').trim()} ';

  static final _creditPrefix = RegExp(r'^(?:【[^】]+】|「[^」]+」|『[^』]+』)\s*~?\s*');
  static final _featuredArtist = RegExp(r'(?:\s+|\()(?:feat(?:uring)?|ft)(?:\.\s*|\s+)', caseSensitive: false);
  static final _collaboration = RegExp(_featuredArtist.pattern + r'|[,;&/、+]|\s+(?:vs|x|and|with)\.?\s+', caseSensitive: false);
  static final _trackNumberRegex = RegExp(r'^(?:\d-)?\d{1,2}$');
  static final _edgeDashesRegex = RegExp(r'^(?:[-–—]\s+)+|(?:\s+[-–—])+$');
  static final _nonWordCharsRegex = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
}
