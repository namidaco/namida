// by claude
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/search_matcher.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/json_to_history_parser.dart';
import 'package:namida/controller/platform/zip_manager/zip_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_import_controller.dart';

void main() {
  late Directory dir;
  final ports = <ReceivePort>[];
  final splitConfig = ArtistsSplitConfig(
    addFeatArtist: false,
    separators: const ['&', ',', ';', '//', ' ft. ', ' x '],
    separatorsBlacklist: const [],
  );
  const listenCountRule = (minListenSeconds: 40, minListenPercentage: 40, seekSeconds: 5, seekPercentage: 2, isSeekPercentage: false);
  final splittersConfigs = SplitArtistGenreConfigsWrapper(
    dbPath: '',
    artistsConfig: splitConfig,
    genresConfig: GenresSplitConfig(separators: const ['&', ',', ';', '//', ' x '], separatorsBlacklist: const []),
    albumConfig: AlbumsSplitConfig(separators: const ['\u00A0'], separatorsBlacklist: const []),
    generalConfig: GeneralSplitConfig(),
  );

  setUpAll(() => dir = Directory.systemTemp.createTempSync('namida_history_import_test'));
  tearDownAll(() => dir.deleteSync(recursive: true));
  tearDown(() {
    for (final port in ports) {
      port.close();
    }
    ports.clear();
  });

  SendPort newPort() {
    final port = ReceivePort();
    ports.add(port);
    return port.sendPort;
  }

  int filesCount = 0;
  File writeFile(String extension, String content) {
    final file = File('${dir.path}${Platform.pathSeparator}${filesCount++}.$extension');
    file.writeAsStringSync(content);
    return file;
  }

  String trackPath(String filename) => '${dir.path}${Platform.pathSeparator}$filename';

  _YTTrack ytTrack(String title, String artist, {String album = '', String comment = '', String? filename}) {
    final path = trackPath(filename ?? '$artist - $title.m4a');
    return (title: title, artist: artist, album: album, path: path, comment: comment, isVideo: false);
  }

  Future<_YTTrack> indexedUntaggedTrack(String filename) async {
    final noTags = FTags.edit(path: '', artwork: FArtwork());
    final untaggedInfo = FAudioModel(tags: noTags, hasError: true);
    final trExt = await Indexer.convertTagToTrack(
      trackPath: trackPath(filename),
      stats: const FileStatsAdv(creationDateMS: 0, modifiedMS: 0, size: 0),
      trackInfo: untaggedInfo,
      didExtractArtwork: false,
      tryExtractingFromFilename: true,
      onMinDurTrigger: () => null,
      onMinSizeTrigger: () => null,
      onError: (err) => throw StateError(err),
      splittersConfigs: splittersConfigs,
    );
    return (title: trExt!.title, artist: trExt.originalArtist, album: trExt.originalAlbum, path: trExt.path, comment: trExt.comment, isVideo: trExt.isVideo);
  }

  parseYT(
    List<File> files,
    List<_YTTrack> tracks, {
    List<({String id, int dateMS})> likedVideos = const [],
    bool isMatchingTypeLink = false,
    bool isMatchingTypeTitleAndArtist = true,
    bool matchAll = false,
    SplayTreeMap<int, List<TrackWithDate>>? localHistory,
    SplayTreeMap<int, List<YoutubeID>>? ytHistory,
  }) {
    return JsonToHistoryParser.debugParseYTHistory((
      tracks: tracks,
      files: files,
      likedVideos: likedVideos,
      isMatchingTypeLink: isMatchingTypeLink,
      isMatchingTypeTitleAndArtist: isMatchingTypeTitleAndArtist,
      matchYT: true,
      matchYTMusic: true,
      oldestDay: null,
      newestDay: null,
      matchAll: matchAll,
      artistsSplitConfig: splitConfig,
      portProgressParsed: newPort(),
      portProgressMatched: newPort(),
      portLoadingProgress: newPort(),
      localHistory: localHistory ?? SplayTreeMap(),
      ytHistory: ytHistory ?? SplayTreeMap(),
    ));
  }

  Map<String, Object> jsonWatch(String id, String title, String channel, String time, {String header = 'YouTube', bool isAd = false}) {
    return {
      'header': header,
      'title': 'Watched $title',
      'titleUrl': 'https://www.youtube.com/watch?v=$id',
      'subtitles': [
        {'name': channel, 'url': 'https://www.youtube.com/channel/UC$id'},
      ],
      if (isAd)
        'details': [
          {'name': 'From Google Ads'},
        ],
      'time': time,
      'products': [header],
      'activityControls': ['YouTube watch history'],
    };
  }

  Map<String, Object> removedJsonWatch(String time, {bool isAd = false}) {
    return {
      'header': 'YouTube',
      'title': 'Watched a video that has been removed',
      if (isAd)
        'details': [
          {'name': 'From Google Ads'},
        ],
      'time': time,
      'products': ['YouTube'],
      'activityControls': ['YouTube watch history'],
    };
  }

  File takeoutJson(List<Map<String, Object>> entries) => writeFile('json', jsonEncode(entries));

  String htmlEntry(String body, {String header = 'YouTube', bool isAd = false}) {
    final adDetails = isAd ? '<b>Details:</b><br>&emsp;From Google Ads<br>' : '';
    return '<div class="outer-cell mdl-cell mdl-cell--12-col mdl-shadow--2dp"><div class="mdl-grid">'
        '<div class="header-cell mdl-cell mdl-cell--12-col"><p class="mdl-typography--title">$header<br></p></div>'
        '<div class="content-cell mdl-cell mdl-cell--6-col mdl-typography--body-1">$body</div>'
        '<div class="content-cell mdl-cell mdl-cell--6-col mdl-typography--body-1 mdl-typography--text-right"></div>'
        '<div class="content-cell mdl-cell mdl-cell--12-col mdl-typography--caption"><b>Products:</b><br>&emsp;$header<br>$adDetails'
        '<b>Why is this here?</b><br>&emsp;This activity was saved to your Google Account because the following settings were on:&nbsp;YouTube watch history.'
        '&nbsp;You can control these settings &nbsp;<a href="https://myaccount.google.com/activitycontrols">here</a>.</div>'
        '</div></div>';
  }

  String watchedBody(String id, String title, String channel, String date) {
    return 'Watched&nbsp;<a href="https://www.youtube.com/watch?v=$id">$title</a><br><a href="https://www.youtube.com/channel/UC$id">$channel</a><br>$date';
  }

  File takeoutHtml(List<String> entries) {
    return writeFile(
      'html',
      '<html><head><meta http-equiv="Content-Type" content="text/html; charset=UTF-8"><title>History</title></head>'
          '<body><div class="mdl-grid">${entries.join()}</div></body></html>',
    );
  }

  int utcMS(int year, int month, int day, int hour, int minute, [int second = 0]) => DateTime.utc(year, month, day, hour, minute, second).millisecondsSinceEpoch;

  group('takeout html', () {
    test('an entry gives the id, the unescaped title, the channel and the instant', () async {
      final file = takeoutHtml([
        htmlEntry(watchedBody('dQw4w9WgXcQ', 'Rick &amp; Roll &#39;87', 'Rick Astley', 'Feb 4, 2022, 4:20:56 PM EET')),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      final video = res!.affectedIds!['dQw4w9WgXcQ']!;
      expect(video.title, "Rick & Roll '87");
      expect(video.channel, 'Rick Astley');
      expect(video.channelUrl, 'https://www.youtube.com/channel/UCdQw4w9WgXcQ');
      expect(video.watches, [YTWatch(dateMSNull: utcMS(2022, 2, 4, 14, 20, 56), isYTMusic: false)]);
      expect(res.addedYTHistoryCount, 1);
    });

    test('the narrow no-break space before PM is read as a character or as an entity', () async {
      final file = takeoutHtml([
        htmlEntry(watchedBody('aaaaaaaaaaa', 'A', 'C', 'Feb 4, 2022, 4:20:56\u202fPM EET')),
        htmlEntry(watchedBody('bbbbbbbbbbb', 'B', 'C', 'Feb 4, 2022, 4:20:56&#8239;PM EET')),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      final expectedMS = utcMS(2022, 2, 4, 14, 20, 56);
      expect(res!.affectedIds!['aaaaaaaaaaa']!.watches.single.dateMS, expectedMS);
      expect(res.affectedIds!['bbbbbbbbbbb']!.watches.single.dateMS, expectedMS);
    });

    test('12 AM is midnight and 12 PM is noon', () async {
      final file = takeoutHtml([
        htmlEntry(watchedBody('aaaaaaaaaaa', 'A', 'C', 'Feb 4, 2022, 12:05:00 AM UTC')),
        htmlEntry(watchedBody('bbbbbbbbbbb', 'B', 'C', 'Feb 4, 2022, 12:30:00 PM UTC')),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      expect(res!.affectedIds!['aaaaaaaaaaa']!.watches.single.dateMS, utcMS(2022, 2, 4, 0, 5));
      expect(res.affectedIds!['bbbbbbbbbbb']!.watches.single.dateMS, utcMS(2022, 2, 4, 12, 30));
    });

    test('day-first 24h dates apply their GMT offset', () async {
      final file = takeoutHtml([
        htmlEntry(watchedBody('aaaaaaaaaaa', 'A', 'C', '4 Feb 2022, 16:20:56 GMT+05:30')),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      expect(res!.affectedIds!['aaaaaaaaaaa']!.watches.single.dateMS, utcMS(2022, 2, 4, 10, 50, 56));
    });

    test('the YouTube Music header marks the watch as youtube music', () async {
      final file = takeoutHtml([
        htmlEntry(watchedBody('aaaaaaaaaaa', 'A', 'C', 'Feb 4, 2022, 4:20:56 PM EET'), header: 'YouTube Music'),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      final ytid = res!.ytHistory.values.single.single;
      expect(ytid.watch.isYTMusic, true);
      expect(ytid.sourceNull, TrackSource.youtubeMusic);
    });

    test('ads are skipped, the watches around them are kept', () async {
      final file = takeoutHtml([
        htmlEntry(watchedBody('aaaaaaaaaaa', 'A', 'C', 'Feb 4, 2022, 4:20:56 PM EET')),
        htmlEntry(watchedBody('bbbbbbbbbbb', 'Ad', 'Brand', 'Feb 4, 2022, 4:21:56 PM EET'), isAd: true),
        htmlEntry(watchedBody('ccccccccccc', 'B', 'C', 'Feb 4, 2022, 4:25:56 PM EET')),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      expect(res!.affectedIds!.keys, unorderedEquals(['aaaaaaaaaaa', 'ccccccccccc']));
      expect(res.hasUnreadableHtml, false);
    });

    test('a body that goes on with line breaks or tags after the date still gives the watch', () async {
      final file = takeoutHtml([
        htmlEntry('${watchedBody('aaaaaaaaaaa', 'A', 'C', 'Feb 4, 2022, 4:20:56 PM EET')}<br>'),
        htmlEntry('${watchedBody('bbbbbbbbbbb', 'B', 'C', 'Feb 4, 2022, 4:20:56 PM EET')}<br>\n</span><br>'),
        htmlEntry(watchedBody('ccccccccccc', 'C', 'C', '<span>Feb 4, 2022, 4:20:56 PM EET</span>\n')),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      final expectedMS = utcMS(2022, 2, 4, 14, 20, 56);
      final first = res!.affectedIds!['aaaaaaaaaaa']!;
      expect(first.channel, 'C');
      expect(first.watches.single.dateMS, expectedMS);
      expect(res.affectedIds!['bbbbbbbbbbb']!.watches.single.dateMS, expectedMS);
      expect(res.affectedIds!['ccccccccccc']!.watches.single.dateMS, expectedMS);
    });

    test('removed videos without a channel line are still imported', () async {
      const url = 'https://www.youtube.com/watch?v=aaaaaaaaaaa';
      final file = takeoutHtml([
        htmlEntry('Watched&nbsp;<a href="$url">$url</a><br>Feb 4, 2022, 4:20:56 PM EET'),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      final video = res!.affectedIds!['aaaaaaaaaaa']!;
      expect(video.title, url);
      expect(video.channel, '');
      expect(video.watches.single.dateMS, utcMS(2022, 2, 4, 14, 20, 56));
    });

    test('an entry without a link is a removed video, kept under the null id without the Watched prefix, ads still skipped', () async {
      final file = takeoutHtml([
        htmlEntry('Watched a video that has been removed<br>Feb 4, 2022, 4:20:56 PM EET'),
        htmlEntry('Watched&nbsp;a video that has been removed<br>Feb 5, 2022, 4:20:56 PM EET'),
        htmlEntry('Watched a video that has been removed<br>Feb 6, 2022, 4:20:56 PM EET', isAd: true),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      expect(res!.affectedIds!.keys, ['null']);
      final removed = res.affectedIds!['null']!;
      expect(removed.title, 'a video that has been removed');
      expect(removed.channel, '');
      expect(removed.watches.map((e) => e.dateMS), [utcMS(2022, 2, 4, 14, 20, 56), utcMS(2022, 2, 5, 14, 20, 56)]);
      expect(res.addedYTHistoryCount, 2);
    });

    test('a file whose entries all fail to parse is reported, one with any parsable entry or no entries is not', () async {
      String localizedBody(String id, String date) =>
          '<a href="https://www.youtube.com/watch?v=$id">T</a> angesehen<br><a href="https://www.youtube.com/channel/UC$id">C</a><br>$date';
      final localized = takeoutHtml([
        htmlEntry(localizedBody('aaaaaaaaaaa', '04.02.2022, 16:20:56 MEZ')),
        htmlEntry(localizedBody('bbbbbbbbbbb', '4 févr. 2022, 16:20:56 UTC+1')),
      ]);
      final english = takeoutHtml([htmlEntry(watchedBody('ccccccccccc', 'A', 'C', 'Feb 4, 2022, 4:20:56 PM EET'))]);
      final mixed = takeoutHtml([
        htmlEntry(localizedBody('ddddddddddd', '04.02.2022, 16:20:56 MEZ')),
        htmlEntry(watchedBody('eeeeeeeeeee', 'A', 'C', 'Feb 4, 2022, 4:20:56 PM EET')),
      ]);
      final empty = takeoutHtml([]);

      final localizedRes = await parseYT([english, localized], [], isMatchingTypeTitleAndArtist: false);
      expect(localizedRes!.hasUnreadableHtml, true);
      expect(localizedRes.affectedIds!.keys, ['ccccccccccc']);

      final readableRes = await parseYT([english, mixed, empty], [], isMatchingTypeTitleAndArtist: false);
      expect(readableRes!.hasUnreadableHtml, false);
      expect(readableRes.affectedIds!.keys, ['ccccccccccc', 'eeeeeeeeeee']);
    });
  });

  group('takeout json', () {
    test('ads are skipped', () async {
      final file = takeoutJson([
        jsonWatch('aaaaaaaaaaa', 'A', 'C', '2022-02-04T14:20:56.789Z'),
        jsonWatch('bbbbbbbbbbb', 'Ad', 'Brand', '2022-02-04T14:21:56.789Z', isAd: true),
      ]);
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      expect(res!.affectedIds!.keys, ['aaaaaaaaaaa']);
    });

    test('entries drop the Watched prefix, keep the ytm header and go under the null id without a url', () async {
      final file = writeFile('json', r'''
[{
  "header": "YouTube",
  "title": "Watched Rick Astley - Never Gonna Give You Up (Official Music Video)",
  "titleUrl": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
  "subtitles": [{
    "name": "Rick Astley",
    "url": "https://www.youtube.com/channel/UCuAXFkgsw1L7xaCfnd5JJOw"
  }],
  "time": "2022-02-04T14:20:56.789Z",
  "products": ["YouTube"],
  "activityControls": ["YouTube watch history"]
},{
  "header": "YouTube Music",
  "title": "Watched Never Gonna Give You Up",
  "titleUrl": "https://music.youtube.com/watch?v=lYBUbBu4W08",
  "subtitles": [{
    "name": "Rick Astley - Topic",
    "url": "https://www.youtube.com/channel/UCbl3J5Jt2whcDRaGyTrB5DA"
  }],
  "time": "2022-02-05T09:00:00.123Z",
  "products": ["YouTube"],
  "activityControls": ["YouTube watch history"]
},{
  "header": "YouTube",
  "title": "Watched a video that has been removed",
  "time": "2022-02-06T09:00:00.123Z",
  "products": ["YouTube"],
  "activityControls": ["YouTube watch history"]
}]
''');
      final res = await parseYT([file], [], isMatchingTypeTitleAndArtist: false);

      expect(res!.affectedIds!.keys, ['dQw4w9WgXcQ', 'lYBUbBu4W08', 'null']);
      final video = res.affectedIds!['dQw4w9WgXcQ']!;
      expect(video.title, 'Rick Astley - Never Gonna Give You Up (Official Music Video)');
      expect(video.channel, 'Rick Astley');
      expect(video.watches, [YTWatch(dateMSNull: utcMS(2022, 2, 4, 14, 20, 56) + 789, isYTMusic: false)]);
      expect(res.affectedIds!['lYBUbBu4W08']!.watches.single.isYTMusic, true);
      final removed = res.affectedIds!['null']!;
      expect(removed.title, 'a video that has been removed');
      expect(removed.channel, '');
      expect(removed.watches, [YTWatch(dateMSNull: utcMS(2022, 2, 6, 9, 0) + 123, isYTMusic: false)]);
      expect(res.ytHistory.values.expand((e) => e).map((e) => e.id), unorderedEquals(['dQw4w9WgXcQ', 'lYBUbBu4W08', 'null']));
    });

    test('removed videos go to youtube history once, match against what an earlier import stored, and never become local listens', () async {
      final json = takeoutJson([
        removedJsonWatch('2022-02-06T09:00:00.123Z'),
        removedJsonWatch('2022-02-06T09:30:00.123Z', isAd: true),
      ]);
      final html = takeoutHtml([htmlEntry('Watched a video that has been removed<br>Feb 6, 2022, 11:00:00 AM EET')]);
      final untagged = await indexedUntaggedTrack('Removed.m4a');

      final first = await parseYT([json, html], [untagged]);
      expect(first!.ytHistory.values.single.map((e) => e.id), ['null']);
      expect(first.affectedIds!['null']!.watches.map((e) => e.dateMS), [utcMS(2022, 2, 6, 9, 0) + 123]);
      expect(first.addedLocalHistoryCount, 0);
      expect(first.missingEntriesSorted, isEmpty);

      final second = await parseYT([json], [untagged], ytHistory: first.ytHistory);
      expect(second!.addedYTHistoryCount, 0);
    });

    test('the same watch from json and html takeouts is one listen, and importing again adds nothing', () async {
      final json = takeoutJson([jsonWatch('dQw4w9WgXcQ', 'Never Gonna Give You Up', 'Rick Astley', '2022-02-04T14:20:56.789Z')]);
      final html = takeoutHtml([htmlEntry(watchedBody('dQw4w9WgXcQ', 'Never Gonna Give You Up', 'Rick Astley', 'Feb 4, 2022, 4:20:56 PM EET'))]);
      final tracks = [ytTrack('Never Gonna Give You Up', 'Rick Astley')];

      final first = await parseYT([json, html], tracks);
      expect(first!.addedYTHistoryCount, 1);
      expect(first.addedLocalHistoryCount, 1);
      expect(first.affectedIds!['dQw4w9WgXcQ']!.watches.length, 1);

      final second = await parseYT([json, html], tracks, localHistory: first.localHistory, ytHistory: first.ytHistory);
      expect(second!.addedYTHistoryCount, 0);
      expect(second.addedLocalHistoryCount, 0);
    });
  });

  group('takeout matching by title and artist', () {
    Future<List<String>> listenedPaths(String title, String channel, List<_YTTrack> tracks, {bool matchAll = false}) async {
      final file = takeoutJson([jsonWatch('dQw4w9WgXcQ', title, channel, '2022-02-04T14:20:56.789Z')]);
      final res = await parseYT([file], tracks, matchAll: matchAll);
      return res!.localHistory.values.expand((e) => e).map((e) => e.track.path).toList();
    }

    Future<int> listensOf(String title, String channel, List<_YTTrack> tracks, {bool matchAll = false}) async {
      final paths = await listenedPaths(title, channel, tracks, matchAll: matchAll);
      return paths.length;
    }

    test('a library title inside the video title is not a listen without the artist', () async {
      final home = ytTrack('Home', 'Michael Buble');
      expect(await listensOf('How to cook rice at home', 'Chef X', [home]), 0);
      expect(await listensOf('How to cook rice at home', 'Chef X', [home, ytTrack('Something', 'Chef X')]), 0);
    });

    test('the artist can be in the title or the channel, or the album in the channel', () async {
      final tracks = [
        ytTrack('Song A', 'Artist One'),
        ytTrack('Song B', 'Artist Two'),
        ytTrack('Song C', 'Someone', album: 'Nightcore Land'),
      ];
      expect(await listensOf('Artist One - Song A', 'Random Uploads', tracks), 1);
      expect(await listensOf('Song B (Official Video)', 'Artist Two', tracks), 1);
      expect(await listensOf('Nightcore - Song C', 'Nightcore Land', tracks), 1);
    });

    test('a track without artist and album tags matches by its title alone, a tagged one still needs its artist', () async {
      final untagged = await indexedUntaggedTrack('Lonely Melody.m4a');
      expect((untagged.title, untagged.artist, untagged.album), ('Lonely Melody', UnknownTags.ARTIST, UnknownTags.ALBUM));
      expect(await listensOf('Lonely Melody (Official Audio)', 'Some Channel', [untagged]), 1);
      final tagged = ytTrack('Lonely Melody', 'Real Artist');
      expect(await listensOf('Lonely Melody (Official Audio)', 'Some Channel', [tagged]), 0);
    });

    test('the most specific matching title wins, whatever the library order', () async {
      final base = ytTrack('Shape of You', 'Ed Sheeran');
      final acoustic = ytTrack('Shape of You (Acoustic)', 'Ed Sheeran');
      final original = ytTrack('Love Story', 'Taylor Swift');
      final taylorsVersion = ytTrack("Love Story (Taylor's Version)", 'Taylor Swift');
      final libraryOrders = [
        [base, acoustic, original, taylorsVersion],
        [acoustic, base, taylorsVersion, original],
      ];
      for (final tracks in libraryOrders) {
        expect(await listenedPaths('Ed Sheeran - Shape of You (Acoustic)', 'Ed Sheeran', tracks), [acoustic.path]);
        expect(await listenedPaths("Taylor Swift - Love Story (Taylor's Version)", 'Taylor Swift', tracks), [taylorsVersion.path]);
        expect(await listenedPaths('Ed Sheeran - Shape of You', 'Ed Sheeran', tracks), [base.path]);
      }
    });

    test('tags glued to the title still match', () async {
      expect(await listensOf('Artist - Song[MV]', 'Label', [ytTrack('Song', 'Artist')]), 1);
    });

    test('cjk titles match without spaces, but not from scattered characters', () async {
      final tracks = [ytTrack('夜に駆ける', 'YOASOBI'), ytTrack('群青', 'YOASOBI')];
      expect(await listensOf('YOASOBI「夜に駆ける」 Official Music Video', 'Ayase / YOASOBI', tracks), 1);
      expect(await listensOf('YOASOBI夜に駆ける', 'Random Uploads', tracks), 1);
      expect(await listensOf('YOASOBI「青春の群像」', 'YOASOBI', tracks), 0);
    });

    test('matchAll adds every matching track, otherwise only the first', () async {
      final tracks = [ytTrack('Song', 'Artist'), ytTrack('Song', 'Artist', filename: 'copy.m4a')];
      expect(await listenedPaths('Artist - Song', 'Label', tracks), [tracks[0].path]);
      expect(await listensOf('Artist - Song', 'Label', tracks, matchAll: true), 2);
    });

    test('matchAll skips less specific titles held by the video title', () async {
      final original = ytTrack('Shelter', 'Porter Robinson');
      final remix = ytTrack('Shelter (Stessie Remix)', 'Porter Robinson');
      final remixCopy = ytTrack('Shelter (Stessie Remix)', 'Porter Robinson', filename: 'copy.m4a');
      final paths = await listenedPaths('Porter Robinson - Shelter (Stessie Remix)', 'Label', [original, remix, remixCopy], matchAll: true);
      expect(paths.toSet(), {remix.path, remixCopy.path});
    });

    test('missing watches of a video are one entry with every watch date', () async {
      final file = takeoutJson([
        jsonWatch('dQw4w9WgXcQ', 'Unknown Song', 'Channel', '2022-02-04T14:20:56.789Z'),
        jsonWatch('dQw4w9WgXcQ', 'Unknown Song', 'Channel', '2022-02-05T14:20:56.789Z'),
      ]);
      final res = await parseYT([file], [ytTrack('Song', 'Artist')]);
      final missing = res!.missingEntriesSorted.entries.single;
      expect(missing.key.youtubeID, 'dQw4w9WgXcQ');
      expect(missing.value.toSet(), {utcMS(2022, 2, 4, 14, 20, 56) + 789, utcMS(2022, 2, 5, 14, 20, 56) + 789});
    });
  });

  test('link matching reads the id from the comment, a v= filename or an id in brackets ending the filename, never a bare id filename', () async {
    final tracks = [
      ytTrack('A', 'X', comment: 'https://youtu.be/dQw4w9WgXcQ'),
      ytTrack('B', 'Y', filename: 'B v=lYBUbBu4W08.m4a'),
      ytTrack('C', 'Z', filename: 'Z - C [9bZkp7q19f0].m4a'),
      ytTrack('D', 'Z', filename: 'Z - D [Demo-Take-3].m4a'),
      ytTrack('E', 'Z', filename: 'kJQP7kiw5Fk.webm'),
      ytTrack('F', 'Z', filename: 'Demo-Take-3.m4a'),
    ];
    final file = takeoutJson([
      jsonWatch('dQw4w9WgXcQ', 'Something else', 'Channel', '2022-02-04T14:20:56.789Z'),
      jsonWatch('lYBUbBu4W08', 'Another thing', 'Channel', '2022-02-04T15:20:56.789Z'),
      jsonWatch('9bZkp7q19f0', 'Third thing', 'Channel', '2022-02-04T16:20:56.789Z'),
      jsonWatch('Demo-Take-3', 'Not an id', 'Channel', '2022-02-04T17:20:56.789Z'),
      jsonWatch('kJQP7kiw5Fk', 'Fifth thing', 'Channel', '2022-02-04T18:20:56.789Z'),
    ]);
    final res = await parseYT([file], tracks, isMatchingTypeLink: true, isMatchingTypeTitleAndArtist: false);

    final listenedPaths = res!.localHistory.values.expand((e) => e).map((e) => e.track.path).toSet();
    expect(listenedPaths, {tracks[0].path, tracks[1].path, tracks[2].path});
  });

  _Track track(String title, String artist, {List<String>? taggedArtists, String? mbid}) => (
    title: title,
    artist: artist,
    taggedArtists: taggedArtists,
    mbid: mbid,
    path: trackPath('$artist - $title.mp3'),
    isVideo: false,
  );

  group('lastfm csv', () {
    addLastFm(List<String> lines, List<_Track> tracks, {SplayTreeMap<int, List<TrackWithDate>>? localHistory, bool matchAll = false, int? onlyDay}) {
      final file = writeFile('csv', lines.join('\n'));
      return JsonToHistoryParser.debugAddLastFmSource((
        tracks: tracks,
        oldestDay: onlyDay,
        newestDay: onlyDay,
        files: [file],
        favouriteFiles: const [],
        lookupFiles: const [],
        addHistory: true,
        matchAll: matchAll,
        artistsSplitConfig: splitConfig,
        listenCountRule: listenCountRule,
        portProgressParsed: newPort(),
        portProgressMatched: newPort(),
        portLoadingProgress: newPort(),
        localHistory: localHistory ?? SplayTreeMap(),
      ));
    }

    test('artist, title and the utc date come from the line, importing again adds nothing', () async {
      final tr = track('Never Gonna Give You Up', 'Rick Astley');
      const lines = ['Rick Astley,Whenever You Need Somebody,Never Gonna Give You Up,05 Oct 2026 12:34'];
      final res = await addLastFm(lines, [tr]);

      final twd = res!.localHistory.values.single.single;
      expect(twd.track.path, tr.path);
      expect(twd.dateAdded, utcMS(2026, 10, 5, 12, 34));
      expect(twd.source, TrackSource.lastfm);

      final second = await addLastFm(lines, [tr], localHistory: res.localHistory);
      expect(second!.addedHistoryCount, 0);
    });

    test('quoted fields keep their commas and doubled quotes', () async {
      final tr = track('EARFQUAKE', 'Tyler, The Creator');
      const lines = [
        '"Tyler, The Creator",IGOR,EARFQUAKE,05 Oct 2026 12:34',
        '"Say ""Hi""",Some Album,"Song, Pt. 2",05 Oct 2026 12:40',
      ];
      final res = await addLastFm(lines, [tr]);

      expect(res!.localHistory.values.single.single.track.path, tr.path);
      final missing = res.missingEntriesSorted.entries.single;
      expect(missing.key.artistOrChannel, 'Say "Hi"');
      expect(missing.key.title, 'Song, Pt. 2');
      expect(missing.value, [utcMS(2026, 10, 5, 12, 40)]);
    });

    test('dates are read with and without a comma, loosely written ones too', () async {
      final res = await addLastFm([
        '\uFEFFArtist,Album,Comma,"05 Oct 2026, 12:34"',
        'Artist,Album,Plain,05 Oct 2026 12:35',
        'Artist,Album,Short day,"5 Oct 2026, 12:36"',
        'Artist,Album,Short day plain,5 Oct 2026 12:37',
        'Artist,Album,Lowercase,05 oct 2026 12:38',
      ], []);

      final missing = res!.missingEntriesSorted;
      expect(missing.keys.map((e) => e.artistOrChannel).toSet(), {'Artist'});
      expect(
        {for (final e in missing.entries) e.key.title: e.value.single},
        {
          'Comma': utcMS(2026, 10, 5, 12, 34),
          'Plain': utcMS(2026, 10, 5, 12, 35),
          'Short day': utcMS(2026, 10, 5, 12, 36),
          'Short day plain': utcMS(2026, 10, 5, 12, 37),
          'Lowercase': utcMS(2026, 10, 5, 12, 38),
        },
      );
    });

    test('every month reads the same with and without a comma', () async {
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      for (int i = 0; i < months.length; i++) {
        final res = await addLastFm([
          'Artist,Album,Comma,"28 ${months[i]} 2024, 00:05"',
          'Artist,Album,Plain,28 ${months[i]} 2024 00:05',
        ], []);
        final date = utcMS(2024, i + 1, 28, 0, 5);
        expect(res!.missingEntriesSorted.values, [
          [date],
          [date],
        ]);
      }
    });

    test('history is unreadable only when no line could be read', () async {
      final tr = track('Song', 'Artist');
      const readable = 'Artist,Album,Song,05 Oct 2026 12:34';
      const unreadable = 'Artist,Album,Song,2026-10-05';

      final unreadableRes = await addLastFm([unreadable, unreadable], [tr]);
      expect(unreadableRes!.isHistoryUnreadable, true);

      final matchedRes = await addLastFm([unreadable, readable], [tr]);
      expect(matchedRes!.isHistoryUnreadable, false);

      final missingRes = await addLastFm([readable], []);
      expect(missingRes!.isHistoryUnreadable, false);

      final importedAgainRes = await addLastFm([unreadable, readable], [tr], localHistory: matchedRes.localHistory);
      expect(importedAgainRes!.addedHistoryCount, 0);
      expect(importedAgainRes.isHistoryUnreadable, false);

      final laterDay = utcMS(2026, 11, 1, 0, 0).toDaysSince1970();
      final outOfRangeRes = await addLastFm([readable], [tr], onlyDay: laterDay);
      expect(outOfRangeRes!.addedHistoryCount, 0);
      expect(outOfRangeRes.isHistoryUnreadable, false);
    });

    test('an unparsable date takes the previous one minus 30 seconds', () async {
      final res = await addLastFm([
        'Artist,Album,First,05 Oct 2026 12:34',
        'Artist,Album,Second,not a date',
      ], []);

      final datesByTitle = {for (final e in res!.missingEntriesSorted.entries) e.key.title: e.value};
      expect(datesByTitle, {
        'First': [utcMS(2026, 10, 5, 12, 34)],
        'Second': [utcMS(2026, 10, 5, 12, 34) - 30000],
      });
    });

    test('lines before any parsable date are skipped instead of landing at the epoch', () async {
      final res = await addLastFm([
        'artist,album,track,date',
        'Artist,Album,First,05 Oct 2026 12:34',
      ], []);

      expect(res!.missingEntriesSorted.keys.map((e) => e.title), ['First']);
    });

    test('a decorated title falls back to the library title, the same title by another artist does not', () async {
      final tr = track('Song', 'Artist');
      const lines = [
        'Artist,Album,Song (Remastered 2011),05 Oct 2026 12:34',
        'Somebody Else,Album,Song,05 Oct 2026 12:40',
      ];
      final res = await addLastFm(lines, [tr]);

      expect(res!.localHistory.values.single.single.dateAdded, utcMS(2026, 10, 5, 12, 34));
      expect(res.missingEntriesSorted.keys.single.artistOrChannel, 'Somebody Else');
    });

    test('a decorated title falls back to the most specific library title it holds, whatever the library order', () async {
      final love = track('Love', 'Taylor Swift');
      final loveStory = track('Love Story', 'Taylor Swift');
      const lines = ["Taylor Swift,Fearless (Taylor's Version),Love Story (Taylor's Version),05 Oct 2026 12:34"];
      for (final tracks in [
        [love, loveStory],
        [loveStory, love],
      ]) {
        final res = await addLastFm(lines, tracks);
        expect(res!.localHistory.values.single.single.track.path, loveStory.path);
      }
    });

    test('each value of a multi valued artist tag matches whole', () async {
      final tr = track('Song', 'Metrik; Camo & Crooked', taggedArtists: ['Metrik', 'Camo & Crooked']);
      final res = await addLastFm(['Camo & Crooked,Album,Song,05 Oct 2026 12:34'], [tr]);
      expect(res!.localHistory.values.single.single.track.path, tr.path);
    });

    test('a whole library title goes before other versions of the same base title, matchAll keeps only the equal ones', () async {
      final original = track('Shelter', 'Porter Robinson; Madeon');
      final remix = track('Shelter (Stessie Remix)', 'Porter Robinson; Madeon; Stessie');
      final otherRemix = track('Shelter (Other Remix)', 'Porter Robinson; Madeon; Other');
      const lines = [
        'Porter Robinson & Madeon,Album,Shelter,05 Oct 2026 12:34',
        'Porter Robinson & Madeon,Album,Shelter (Stessie Remix),05 Oct 2026 12:40',
      ];
      for (final matchAll in [false, true]) {
        for (final tracks in [
          [original, remix, otherRemix],
          [otherRemix, remix, original],
        ]) {
          final res = await addLastFm(lines, tracks, matchAll: matchAll);
          final paths = res!.localHistory.values.expand((e) => e).map((e) => e.track.path);
          expect(paths, [original.path, remix.path]);
        }
      }
    });

    test('any of the library artists matches, sources order collab artists differently', () async {
      final tr = track('Trinite (Nasko Remix)', 'Skybreak; Sharks; Paper Skies; Nasko');
      final res = await addLastFm(['"Sharks, Paper Skies & Nasko",Album,Trinite (Nasko Remix),05 Oct 2026 12:34'], [tr]);
      expect(res!.localHistory.values.single.single.track.path, tr.path);
    });

    test('missing listens of the same track are one entry with every date, the most listened first', () async {
      final res = await addLastFm([
        'Artist,Album,Other,05 Oct 2026 12:30',
        'Artist,Album,Missing,05 Oct 2026 12:34',
        'Artist,Album,Missing,05 Oct 2026 12:40',
      ], []);
      final datesByTitle = {for (final e in res!.missingEntriesSorted.entries) e.key.title: e.value};
      expect(datesByTitle, {
        'Missing': [utcMS(2026, 10, 5, 12, 34), utcMS(2026, 10, 5, 12, 40)],
        'Other': [utcMS(2026, 10, 5, 12, 30)],
      });
      expect(datesByTitle.keys.first, 'Missing');
    });
  });

  group('spotify json', () {
    addSpotify(List<File> files, List<_Track> tracks, {List<File> favouriteFiles = const [], bool addHistory = true}) {
      return JsonToHistoryParser.debugAddSpotifySource((
        tracks: tracks,
        oldestDay: null,
        newestDay: null,
        files: files,
        favouriteFiles: favouriteFiles,
        lookupFiles: const [],
        addHistory: addHistory,
        matchAll: false,
        artistsSplitConfig: splitConfig,
        listenCountRule: listenCountRule,
        portProgressParsed: newPort(),
        portProgressMatched: newPort(),
        portLoadingProgress: newPort(),
        localHistory: SplayTreeMap(),
      ));
    }

    test('account data entries give artist, title and the utc end time, unplayed ones are skipped', () async {
      final tr = track('Never Gonna Give You Up', 'Rick Astley');
      final file = writeFile('json', r'''
[
  {"endTime": "2023-01-15 14:32", "artistName": "Rick Astley", "trackName": "Never Gonna Give You Up", "msPlayed": 213000},
  {"endTime": "2023-01-15 14:40", "artistName": "Rick Astley", "trackName": "Never Gonna Give You Up", "msPlayed": 0},
  {"endTime": "2023-01-15 15:00", "artistName": "Somebody", "trackName": "Unknown Song", "msPlayed": 1000}
]
''');
      final res = await addSpotify([file], [tr]);

      final twd = res!.localHistory.values.single.single;
      expect(twd.track.path, tr.path);
      expect(twd.dateAdded, utcMS(2023, 1, 15, 14, 32));
      expect(twd.source, TrackSource.spotify);
      final missing = res.missingEntriesSorted.entries.single;
      expect(missing.key.title, 'Unknown Song');
      expect(missing.value, [utcMS(2023, 1, 15, 15, 0)]);
    });

    test('extended entries still import next to account data ones', () async {
      final tr = track('Never Gonna Give You Up', 'Rick Astley');
      final basic = writeFile('json', '[{"endTime": "2023-01-15 14:32", "artistName": "Rick Astley", "trackName": "Never Gonna Give You Up", "msPlayed": 213000}]');
      final extended = writeFile(
        'json',
        '[{"ts": "2023-01-16T10:00:00Z", "master_metadata_track_name": "Never Gonna Give You Up", "master_metadata_album_artist_name": "Rick Astley", "ms_played": 213000}]',
      );
      final res = await addSpotify([basic, extended], [tr]);

      final dates = res!.localHistory.values.expand((e) => e).map((e) => e.dateAdded);
      expect(dates, [utcMS(2023, 1, 15, 14, 32), utcMS(2023, 1, 16, 10, 0)]);
    });

    test('podcast history files are skipped, music and extended ones are kept, the library goes to favourites', () async {
      const names = [
        'StreamingHistory_music_0.json', 'StreamingHistory0.json', 'StreamingHistory_podcast_0.json', //
        'Streaming_History_Audio_2019-2020_0.json', 'endsong_0.json', 'Userdata.json', 'YourLibrary.json',
      ];
      final files = names.map((e) => File(trackPath(e))).toList();
      final filtered = await JsonToHistoryParser.debugFilterFiles(files, TrackSource.spotify);
      expect(filtered.history.map((e) => e.path), [files[0].path, files[1].path, files[3].path, files[4].path]);
      expect(filtered.favourites.map((e) => e.path), [files[6].path]);
    });

    test('library tracks become favourites dated at import time in file order, without touching history', () async {
      final first = track('Never Gonna Give You Up', 'Rick Astley');
      final second = track('Take On Me', 'a-ha');
      final library = writeFile('json', r'''
{
  "tracks": [
    {"artist": "Rick Astley", "album": "Whenever You Need Somebody", "track": "Never Gonna Give You Up", "uri": "spotify:track:4PTG3Z6ehGkBFwjybzWkR8"},
    {"artist": "Somebody", "album": "Album", "track": "Unknown Song", "uri": "spotify:track:0000000000000000000000"},
    {"artist": "a-ha", "album": "Hunting High and Low", "track": "Take On Me", "uri": "spotify:track:2WfaOiMkCvy7F5fcp2zZ8L"}
  ],
  "albums": [{"artist": "a-ha", "album": "Hunting High and Low", "uri": "spotify:album:1ER3B6zev5JEAaqhnyyfbf"}]
}
''');
      final before = DateTime.now().millisecondsSinceEpoch;
      final res = await addSpotify([], [first, second], favouriteFiles: [library], addHistory: false);
      final after = DateTime.now().millisecondsSinceEpoch;

      expect(res!.favourites.map((e) => e.track.path), [first.path, second.path]);
      expect(res.favourites.map((e) => e.source).toSet(), {TrackSource.spotify});
      final dates = res.favourites.map((e) => e.dateAdded).toSet();
      expect(dates.length, 1);
      expect(dates.single, inInclusiveRange(before, after));
      expect(res.localHistory, isEmpty);
      final missing = res.missingEntriesSorted.keys.single;
      expect((missing.title, missing.isFavourite), ('Unknown Song', true));
    });
  });

  group('listenbrainz export', () {
    addListenBrainz(
      List<File> files,
      List<_Track> tracks, {
      List<File> favouriteFiles = const [],
      bool addHistory = true,
      int? oldestDay,
      int? newestDay,
      SplayTreeMap<int, List<TrackWithDate>>? localHistory,
      SendPort? portProgressMatched,
    }) {
      return JsonToHistoryParser.debugAddListenBrainzSource((
        tracks: tracks,
        oldestDay: oldestDay,
        newestDay: newestDay,
        files: files,
        favouriteFiles: favouriteFiles,
        lookupFiles: const [],
        addHistory: addHistory,
        matchAll: false,
        artistsSplitConfig: splitConfig,
        listenCountRule: listenCountRule,
        portProgressParsed: newPort(),
        portProgressMatched: portProgressMatched ?? newPort(),
        portLoadingProgress: newPort(),
        localHistory: localHistory ?? SplayTreeMap(),
      ));
    }

    String listenLine(String artist, String title, num listenedAt, {String? msid, String? submittedMbid, String? mappedMbid}) {
      return jsonEncode({
        'inserted_at': 1700000000,
        'listened_at': listenedAt,
        'recording_msid': msid,
        'track_metadata': {
          'artist_name': artist,
          'track_name': title,
          'additional_info': {'recording_mbid': ?submittedMbid},
          'mbid_mapping': mappedMbid == null ? null : {'recording_mbid': mappedMbid, 'recording_name': title},
        },
      });
    }

    String feedbackLine(int score, int created, {String? msid, String? mbid}) {
      return jsonEncode({'recording_msid': msid, 'recording_mbid': mbid, 'score': score, 'created': created});
    }

    test('matched counts every match in range, also ones already imported, the added count only new ones', () async {
      final tr = track('Song', 'Artist');
      final listens = writeFile(
        'jsonl',
        [
          listenLine('Artist', 'Song', 1700000000, msid: 'msid-1'),
          listenLine('Artist', 'Song', 1700000100, msid: 'msid-1'),
          listenLine('Somebody', 'Unknown', 1700000200),
        ].join('\n'),
      );
      final feedback = writeFile('jsonl', feedbackLine(1, 1700001000, msid: 'msid-1'));

      Future<(int?, Map<String, int>)> importOnce(SplayTreeMap<int, List<TrackWithDate>> localHistory) async {
        final matchedPort = ReceivePort();
        final matched = <String, int>{};
        matchedPort.listen((message) {
          final (target, count) = message as (Enum, int);
          matched[target.name] = (matched[target.name] ?? 0) + count;
        });
        final res = await addListenBrainz([listens], [tr], favouriteFiles: [feedback], localHistory: localHistory, portProgressMatched: matchedPort.sendPort);
        await Future.delayed(Duration.zero);
        matchedPort.close();
        return (res?.addedHistoryCount, matched);
      }

      final localHistory = SplayTreeMap<int, List<TrackWithDate>>();
      final first = await importOnce(localHistory);
      expect(first.$1, 2);
      expect(first.$2, {'history': 2, 'favourites': 1});
      final second = await importOnce(localHistory);
      expect(second.$1, 0);
      expect(second.$2, {'history': 2, 'favourites': 1});
    });

    test('float listen dates of newer exports are read', () async {
      final tr = track('Song', 'Artist');
      final listens = writeFile('jsonl', listenLine('Artist', 'Song', 1700000000.5));
      final res = await addListenBrainz([listens], [tr]);

      expect(res!.localHistory.values.single.single.dateAdded, 1700000000500);
    });

    test('a recording mbid matches the tagged track before titles do', () async {
      final tagged = track('Renamed Locally', 'Someone Else', mbid: 'mbid-1');
      final byTitle = track('Song', 'Artist');
      final listens = writeFile('jsonl', listenLine('Artist', 'Song', 1700000000, mappedMbid: 'mbid-1'));
      final res = await addListenBrainz([listens], [byTitle, tagged]);

      expect(res!.localHistory.values.single.single.track.path, tagged.path);
    });

    test('loves are resolved through the listens of the same export, hated ones are skipped', () async {
      final bySubmitted = track('First', 'Artist');
      final byMsid = track('Second', 'Artist');
      final byTag = track('Third', 'Artist', mbid: 'mbid-tagged');
      final listens = writeFile(
        'jsonl',
        [
          listenLine('Artist', 'First', 1700000000, msid: 'msid-1', submittedMbid: 'mbid-1'),
          listenLine('Artist', 'Second', 1700000100, msid: 'msid-2'),
        ].join('\n'),
      );
      final feedback = writeFile(
        'jsonl',
        [
          feedbackLine(1, 1700001000, mbid: 'mbid-1'),
          feedbackLine(1, 1700002000, msid: 'msid-2'),
          feedbackLine(1, 1700003000, mbid: 'mbid-tagged'),
          feedbackLine(-1, 1700004000, msid: 'msid-1'),
          feedbackLine(1, 1700005000, mbid: 'mbid-unknown'),
        ].join('\n'),
      );
      final res = await addListenBrainz([listens], [bySubmitted, byMsid, byTag], favouriteFiles: [feedback], addHistory: false);

      expect(res!.favourites.map((e) => (e.track.path, e.dateAdded)), [
        (bySubmitted.path, 1700001000000),
        (byMsid.path, 1700002000000),
        (byTag.path, 1700003000000),
      ]);
      expect(res.localHistory, isEmpty);
      expect(res.addedHistoryCount, 0);
      final missing = res.missingEntriesSorted.keys.single;
      expect((missing.title, missing.isFavourite), ('mbid-unknown', true));
    });

    test('the date range filters loves too', () async {
      final tr = track('Song', 'Artist');
      final listens = writeFile('jsonl', listenLine('Artist', 'Song', 1700000000, msid: 'msid-1'));
      final feedback = writeFile('jsonl', feedbackLine(1, 1700000000, msid: 'msid-1'));
      final day = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000).toDaysSince1970();

      final outside = await addListenBrainz([listens], [tr], favouriteFiles: [feedback], oldestDay: day + 1, newestDay: day + 2);
      expect(outside!.favourites, isEmpty);
      final inside = await addListenBrainz([listens], [tr], favouriteFiles: [feedback], oldestDay: day, newestDay: day);
      expect(inside!.favourites.single.track.path, tr.path);
    });

    test('feedback goes to favourites, pinned recordings are skipped', () async {
      const names = ['1.jsonl', '12.jsonl', 'feedback.jsonl', 'pinned_recording.jsonl', 'user.json'];
      final files = names.map((e) => File(trackPath(e))).toList();
      final filtered = await JsonToHistoryParser.debugFilterFiles(files, TrackSource.listenbrainz);
      expect(filtered.history.map((e) => e.path), [files[0].path, files[1].path]);
      expect(filtered.favourites.map((e) => e.path), [files[2].path]);
    });
  });

  group('apple music export', () {
    const playActivityHeader = [
      'Album Name', 'Evaluation Variant', 'Song Name', 'Event Type', 'End Reason Type', 'Event Start Timestamp', 'Event End Timestamp', //
      'Play Duration Milliseconds', 'Media Duration In Milliseconds', 'Start Position In Milliseconds', 'End Position In Milliseconds',
    ];

    String csvField(String value) => value.contains(RegExp('[",\n]')) ? '"${value.replaceAll('"', '""')}"' : value;

    // -- bom & crlf like the real export
    File writeCsv(List<String> header, Iterable<List<String>> rows) {
      final lines = [header, ...rows].map((e) => e.map(csvField).join(','));
      return writeFile('csv', '﻿${lines.join('\r\n')}\r\n');
    }

    // -- whole seconds are written without millis, both forms show up in exports
    String iso(int ms) {
      final text = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
      return ms % 1000 == 0 ? text.replaceFirst('.000', '') : text;
    }

    List<String> playRow(
      String title,
      String album,
      int startMS, {
      required int from,
      required int to,
      required int durationMS,
      String reason = 'PLAYBACK_MANUALLY_PAUSED',
      String eventType = 'PLAY_END',
    }) {
      final playedMS = to - from;
      final endMS = startMS + playedMS.abs();
      return [album, '[{"areaId":"x"},\n{"bucket":-2}]', title, eventType, reason, iso(startMS), iso(endMS), '$playedMS', '$durationMS', '$from', '$to'];
    }

    File writeLibrary(List<Map<String, Object>> tracks) => writeFile('json', jsonEncode(tracks));

    Map<String, Object> libraryTrack(String title, String artist, String album, int durationMS) => {
      'Title': title,
      'Artist': artist,
      'Album': album,
      'Track Duration': durationMS,
    };

    addAppleMusic(List<File> files, List<_Track> tracks, {List<File> favouriteFiles = const [], List<File> lookupFiles = const [], bool addHistory = true}) {
      return JsonToHistoryParser.debugAddAppleMusicSource((
        tracks: tracks,
        oldestDay: null,
        newestDay: null,
        files: files,
        favouriteFiles: favouriteFiles,
        lookupFiles: lookupFiles,
        addHistory: addHistory,
        matchAll: false,
        artistsSplitConfig: splitConfig,
        listenCountRule: listenCountRule,
        portProgressParsed: newPort(),
        portProgressMatched: newPort(),
        portLoadingProgress: newPort(),
        localHistory: SplayTreeMap(),
      ));
    }

    test('paused and resumed rows are one listen dated when it reached the listen time, scrub jumps and lyrics are not listened time', () async {
      final tr = track('Song, Pt. 2', 'Artist');
      final library = writeLibrary([libraryTrack('Song, Pt. 2', 'Artist', 'Album', 200000)]);
      final startMS = utcMS(2024, 9, 3, 22, 0) + 250;
      final file = writeCsv(playActivityHeader, [
        playRow('Song, Pt. 2', 'Album', startMS, from: 0, to: 0, durationMS: 200000, eventType: 'PLAY_START', reason: ''),
        playRow('Song, Pt. 2', 'Album', startMS, from: 0, to: 60000, durationMS: 200000, eventType: 'LYRIC_DISPLAY'),
        playRow('Song, Pt. 2', 'Album', startMS, from: 0, to: 30000, durationMS: 200000),
        playRow('Song, Pt. 2', 'Album', startMS + 50000, from: 30000, to: 150000, durationMS: 200000, reason: 'SCRUB_END'),
        playRow('Song, Pt. 2', 'Album', startMS + 60000, from: 150000, to: 170000, durationMS: 200000, reason: 'NATURAL_END_OF_TRACK'),
      ]);
      final res = await addAppleMusic([file], [tr], lookupFiles: [library]);

      final twd = res!.localHistory.values.single.single;
      expect(twd.track.path, tr.path);
      expect(twd.source, TrackSource.appleMusic);
      // -- 30s before the pause, 10s more after it
      expect(twd.dateAdded, startMS + 60000 + 10000);
    });

    test('a natural end or going back to the start after a counted listen starts another one, a small seek back does not', () async {
      final tr = track('Song', 'Artist');
      final library = writeLibrary([libraryTrack('Song', 'Artist', 'Album', 200000)]);
      final hourMS = utcMS(2024, 9, 3, 10, 0);
      List<String> row(int minute, int from, int to, [String reason = 'PLAYBACK_MANUALLY_PAUSED']) {
        return playRow(
          'Song',
          'Album',
          hourMS + minute * 60000,
          from: from,
          to: to,
          durationMS: 200000,
          reason: reason,
        );
      }

      final rows = [
        row(0, 0, 50000),
        row(1, 40000, 60000),
        row(2, 0, 200000, 'NATURAL_END_OF_TRACK'),
        row(6, 0, 45000),
        row(7, 0, 20000),
        playRow('Other', 'Album', hourMS + 20 * 60000, from: 0, to: 10000, durationMS: 200000),
      ];
      final file = writeCsv(playActivityHeader, rows.reversed);
      final res = await addAppleMusic([file], [tr], lookupFiles: [library]);

      final dates = res!.localHistory.values.expand((e) => e).map((e) => e.dateAdded);
      expect(dates, [hourMS + 40000, hourMS + 2 * 60000 + 40000, hourMS + 6 * 60000 + 40000]);
      expect(res.missingEntriesSorted, isEmpty);
    });

    test('the artist comes from the library by album then closest duration, then from the tracks played that day', () async {
      final soffizlly = track('Zero', 'Soffizlly');
      final fatRat = track('Fire', 'TheFatRat');
      final zeroCode = track('Fire', 'ZerøCode');
      final shirobon = track('Undertale - Spider Dance', 'Shirobon');
      final library = writeLibrary([
        libraryTrack('Zero', 'Teminite', 'Zero - Single', 180000),
        libraryTrack('Zero', 'Soffizlly', 'Zero - Single', 196458),
        libraryTrack('Fire', 'TheFatRat', 'Fire - Album', 200000),
      ]);
      final daily = writeCsv(
        ['Country', 'Track Description', 'Date Played', 'Hours'],
        [
          ['United States', 'Someone - Fire', '20240901', '10'],
          ['United States', 'ZerøCode - Fire', '20240903', '10'],
          ['United States', 'Shirobon - Undertale - Spider Dance', '20240802', '3'],
        ],
      );
      final hourMS = utcMS(2024, 9, 3, 10, 0);
      List<String> fullPlay(String title, String album, int minute, int durationMS) {
        return playRow(
          title,
          album,
          hourMS + minute * 60000,
          from: 0,
          to: durationMS,
          durationMS: durationMS,
          reason: 'NATURAL_END_OF_TRACK',
        );
      }

      final file = writeCsv(playActivityHeader, [
        fullPlay('Zero', 'Zero - Single', 0, 196000),
        fullPlay('Fire', 'Fire - Single', 10, 201000),
        fullPlay('Fire', 'Another Album', 20, 150000),
        fullPlay('Undertale - Spider Dance', 'Single', 30, 150000),
        fullPlay('Unknown', 'Album', 40, 150000),
      ]);
      final res = await addAppleMusic([file], [soffizlly, fatRat, zeroCode, shirobon], lookupFiles: [library, daily]);

      final paths = res!.localHistory.values.expand((e) => e).map((e) => e.track.path);
      expect(paths, [soffizlly.path, fatRat.path, zeroCode.path, shirobon.path]);
      final missing = res.missingEntriesSorted.keys.single;
      expect((missing.artistOrChannel, missing.title), ('', 'Unknown'));
    });

    test('a song name without its version takes the library title of the same album and recording', () async {
      final original = track('Snowblind', 'Au5; Tasha Baxter');
      final remix = track('Snowblind (KERO Remix)', 'Au5; Tasha Baxter; KERO');
      final postMalone = track('Sunflower', 'Post Malone; Swae Lee');
      final vanatice = track('Sunflower', 'Vanatice');
      const spiderVerse = 'Spider-Man: Into the Spider-Verse (Soundtrack)';
      final library = writeLibrary([
        libraryTrack('Snowblind', 'Au5 & Tasha Baxter', 'Snowblind Legacy', 347826),
        libraryTrack('Snowblind (KERO Remix)', 'Au5, Tasha Baxter & KERO', 'Snowblind Legacy', 226667),
        libraryTrack('Sunflower (Spider-Man: Into the Spider-Verse)', 'Post Malone & Swae Lee', spiderVerse, 158040),
        libraryTrack('Sunflower', 'Vanatice', 'Sunflower - Single', 192000),
      ]);
      final daily = writeCsv(
        ['Country', 'Track Description', 'Date Played', 'Hours'],
        [
          ['United States', 'Vanatice - Sunflower', '20240903', '10'],
        ],
      );
      final hourMS = utcMS(2024, 9, 3, 10, 0);
      List<String> fullPlay(String title, String album, int minute, int durationMS) {
        return playRow(
          title,
          album,
          hourMS + minute * 60000,
          from: 0,
          to: durationMS,
          durationMS: durationMS,
          reason: 'NATURAL_END_OF_TRACK',
        );
      }

      final file = writeCsv(playActivityHeader, [
        fullPlay('Snowblind', 'Snowblind Legacy', 0, 226666),
        fullPlay('Snowblind', 'Snowblind Legacy', 10, 347826),
        fullPlay('Sunflower', spiderVerse, 20, 159339),
        fullPlay('Sunflower', 'Sunflower - Single', 30, 192000),
      ]);
      final res = await addAppleMusic([file], [original, remix, postMalone, vanatice], lookupFiles: [library, daily]);

      final paths = res!.localHistory.values.expand((e) => e).map((e) => e.track.path);
      expect(paths, [remix.path, original.path, postMalone.path, vanatice.path]);
    });

    test('without the library, the version played that day is taken only when it is the only one', () async {
      final original = track('Jumpscare', 'Soffizlly');
      final vip = track('Jumpscare (VIP)', 'Soffizlly');
      final daily = writeCsv(
        ['Country', 'Track Description', 'Date Played', 'Hours'],
        [
          ['United States', 'Soffizlly - Jumpscare (VIP)', '20240903', '10'],
          ['United States', 'Soffizlly - Jumpscare (VIP)', '20240904', '10'],
          ['United States', 'Soffizlly - Jumpscare (Remix)', '20240904', '11'],
        ],
      );
      List<String> fullPlay(int day) {
        return playRow(
          'Jumpscare',
          'Jumpscare (The Remixes)',
          utcMS(2024, 9, day, 10, 0),
          from: 0,
          to: 146889,
          durationMS: 146889,
          reason: 'NATURAL_END_OF_TRACK',
        );
      }

      final file = writeCsv(playActivityHeader, [fullPlay(3), fullPlay(4)]);
      final res = await addAppleMusic([file], [original, vip], lookupFiles: [daily]);

      expect(res!.localHistory.values.single.single.track.path, vip.path);
      final missing = res.missingEntriesSorted.keys.single;
      expect((missing.artistOrChannel, missing.title), ('', 'Jumpscare'));
    });

    test('library favourites keep their date, undated ones and older loves take the import time', () async {
      final dated = track('First', 'Artist');
      final undated = track('Second', 'Artist');
      final loved = track('Third', 'Artist');
      final library = writeLibrary([
        {...libraryTrack('First', 'Artist', 'Album', 100000), 'Favorite Status - Track': true, 'Favorite Date - Track': '2022-11-21T05:44:37Z'},
        {...libraryTrack('Second', 'Artist', 'Album', 100000), 'Favorite Status - Track': true},
        {...libraryTrack('Third', 'Artist', 'Album', 100000), 'Track Like Rating': 'liked'},
        {...libraryTrack('Fourth', 'Artist', 'Album', 100000), 'Track Like Rating': 'none'},
      ]);
      final before = DateTime.now().millisecondsSinceEpoch;
      final res = await addAppleMusic([], [dated, undated, loved, track('Fourth', 'Artist')], favouriteFiles: [library], lookupFiles: [library], addHistory: false);
      final after = DateTime.now().millisecondsSinceEpoch;

      final favourites = res!.favourites;
      expect(favourites.map((e) => e.track.path), [dated.path, undated.path, loved.path]);
      expect(favourites.map((e) => e.source).toSet(), {TrackSource.appleMusic});
      expect(favourites.first.dateAdded, utcMS(2022, 11, 21, 5, 44, 37));
      expect(favourites.skip(1).map((e) => e.dateAdded), everyElement(inInclusiveRange(before, after)));
      expect(res.localHistory, isEmpty);
    });

    test('play activity goes to history, the library to favourites, the library and daily tracks help finding artists', () async {
      const names = [
        'Apple Music Play Activity.csv', 'Apple Music Play Activity Trimmed.csv', 'Apple Music - Play History Daily Tracks.csv', //
        'Apple Music Library Tracks.json', 'Apple Music Library Albums.json', 'Apple Music - Favorites.csv',
      ];
      final files = names.map((e) => File(trackPath(e))).toList();
      final filtered = await JsonToHistoryParser.debugFilterFiles(files, TrackSource.appleMusic);
      expect(filtered.history.map((e) => e.path), [files[0].path, files[1].path]);
      expect(filtered.favourites.map((e) => e.path), [files[3].path]);
      expect(filtered.lookups.map((e) => e.path), [files[2].path, files[3].path]);
    });

    test('zips inside zips are extracted, also when two of them share a name', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final zipManager = ZipManager.platform();
      String join(List<String> parts) => parts.join(Platform.pathSeparator);
      void writeAt(String path) => File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      Future<File> zipDirectory(String sourcePath, String zipPath) async {
        final source = Directory(sourcePath);
        final files = source.listSync(recursive: true).whereType<File>().toList();
        final zipFile = File(zipPath);
        await zipManager.createZip(sourceDir: source, files: files, zipFile: zipFile);
        return zipFile;
      }

      final root = join([dir.path, 'nested_zips']);
      writeAt(join([root, 'library', 'Apple Music Library Tracks.json']));
      writeAt(join([root, 'inner1', 'Apple Music Activity', 'Apple Music Play Activity.csv']));
      await zipDirectory(join([root, 'library']), join([root, 'inner1', 'Apple Music Activity', 'Apple Music Library Tracks.json.zip']));
      writeAt(join([root, 'inner2', 'Apple Music Activity', 'Apple Music - Play History Daily Tracks.csv']));
      Directory(join([root, 'part1'])).createSync();
      Directory(join([root, 'part2'])).createSync();
      await zipDirectory(join([root, 'inner1']), join([root, 'part1', 'Apple_Media_Services.zip']));
      await zipDirectory(join([root, 'inner2']), join([root, 'part2', 'Apple_Media_Services.zip']));
      final part1 = await zipDirectory(join([root, 'part1']), join([root, 'Part 1 of 2.zip']));
      final part2 = await zipDirectory(join([root, 'part2']), join([root, 'Part 2 of 2.zip']));

      final filtered = await JsonToHistoryParser.debugFilterFiles([part1, part2], TrackSource.appleMusic);
      expect(filtered.history.map((e) => e.path.getFilename), ['Apple Music Play Activity.csv']);
      expect(filtered.favourites.map((e) => e.path.getFilename), ['Apple Music Library Tracks.json']);
      expect(filtered.lookups.map((e) => e.path.getFilename).toSet(), {'Apple Music Library Tracks.json', 'Apple Music - Play History Daily Tracks.csv'});
      expect(filtered.lookups.length, 2);
    });
  });

  group('youtube likes', () {
    test('likes match by link even when history link matching is off, history stays on its own matching', () async {
      final linked = ytTrack('A', 'X', comment: 'https://youtu.be/dQw4w9WgXcQ');
      final file = takeoutJson([jsonWatch('dQw4w9WgXcQ', 'Something else', 'Channel', '2022-02-04T14:20:56.789Z')]);
      final likedDateMS = utcMS(2022, 3, 1, 10, 0);
      final res = await parseYT(
        [file],
        [linked],
        likedVideos: [(id: 'dQw4w9WgXcQ', dateMS: likedDateMS), (id: 'kJQP7kiw5Fk', dateMS: likedDateMS)],
        isMatchingTypeLink: false,
      );

      expect(res!.favourites.map((e) => (e.track.path, e.dateAdded, e.source)), [(linked.path, likedDateMS, TrackSource.youtube)]);
      expect(res.addedLocalHistoryCount, 0);
    });

    test('csv files in takeout playlists folders are collected as playlists directories', () async {
      final playlistsDir = Directory('${dir.path}${Platform.pathSeparator}Takeout${Platform.pathSeparator}playlists')..createSync(recursive: true);
      final likes = File('${playlistsDir.path}${Platform.pathSeparator}Liked videos-videos.csv')..writeAsStringSync('');
      final other = File('${dir.path}${Platform.pathSeparator}subscriptions.csv')..writeAsStringSync('');
      final history = File('${dir.path}${Platform.pathSeparator}watch-history.json')..writeAsStringSync('[]');
      final filtered = await JsonToHistoryParser.debugFilterFiles([likes, other, history], TrackSource.youtube);

      expect(filtered.playlistsDirectories, {playlistsDir.path});
      expect(filtered.history.map((e) => e.path), [history.path]);
      expect(filtered.subscriptions.map((e) => e.path), [other.path]);
    });

    test('the likes playlist is kept out of the takeout playlists, by its id or its name', () async {
      String takeoutDir(String name) {
        final playlistsDir = Directory('${dir.path}${Platform.pathSeparator}$name${Platform.pathSeparator}playlists')..createSync(recursive: true);
        return playlistsDir.path;
      }

      void writeCsv(String dirPath, String filename, List<String> lines) {
        File('$dirPath${Platform.pathSeparator}$filename').writeAsStringSync(lines.join('\n'));
      }

      final byId = takeoutDir('takeout_by_id');
      writeCsv(byId, 'playlists.csv', [
        'Playlist ID,Add new videos to top,Playlist Title (Original),Playlist Title (Original Language),Playlist Create Timestamp,Playlist Update Timestamp,Playlist Video Order,Playlist Visibility',
        'LL,False,Videos que me gustan,,2020-01-01T00:00:00+00:00,2022-01-01T00:00:00+00:00,Manual,Private',
      ]);
      writeCsv(byId, 'Videos que me gustan-videos.csv', ['Video ID,Playlist Video Creation Timestamp', 'dQw4w9WgXcQ,2022-02-04T14:20:56+00:00']);
      writeCsv(byId, 'Mix-videos.csv', ['Video ID,Playlist Video Creation Timestamp', 'kJQP7kiw5Fk,2022-02-05T14:20:56+00:00']);

      final byName = takeoutDir('takeout_by_name');
      writeCsv(byName, 'Liked videos-videos.csv', ['Video ID,Playlist Video Creation Timestamp', 'lYBUbBu4W08,2022-02-06T14:20:56+00:00']);

      final details = await YoutubeImportController.scanPlaylistsDirectories([byId, byName]);
      expect(details.likedVideos.map((e) => e.id), unorderedEquals(['dQw4w9WgXcQ', 'lYBUbBu4W08']));
      expect(details.likedVideos.firstWhere((e) => e.id == 'dQw4w9WgXcQ').dateAddedMS, utcMS(2022, 2, 4, 14, 20, 56));
      expect(details.countAfterMerging, 1);
    });
  });

  test('the reverse matcher keeps every item held whole by the haystack that has the most tokens', () {
    final matcher = ReverseSearchMatcher<String>()
      ..addItem('never gonna', 'Never Gonna')
      ..addItem('give you up', 'Give You Up!')
      ..addItem('gonna give you', 'Gonna Give You')
      ..addItem('let you down', 'Let You Down');

    final haystackTokens = SearchMatcher.tokenizeHaystack('Rick Astley - Never Gonna Give You Up');
    expect(matcher.matchMostSpecificAll(haystackTokens, (_) => true).toSet(), {'give you up', 'gonna give you'});
    expect(matcher.matchMostSpecificAll(haystackTokens, (e) => e != 'give you up'), ['gonna give you']);
  });

  group('youtube stats buckets', () {
    late String statsDirPath;
    setUpAll(() {
      statsDirPath = '${dir.path}${Platform.pathSeparator}stats';
      Directory(statsDirPath).createSync();
    });

    String bucketPath(String name) => '$statsDirPath${Platform.pathSeparator}$name.json';

    void updateStats(Map<String, YoutubeVideoHistory> affectedIds) {
      JsonToHistoryParser.debugUpdateYoutubeStatsDirectory((affectedIds: affectedIds, dirPath: statsDirPath, progressPort: newPort()));
    }

    YoutubeVideoHistory video(String id, List<int> watchesMS) {
      final watches = watchesMS.map((e) => YTWatch(dateMSNull: e, isYTMusic: false)).toList();
      return YoutubeVideoHistory(id: id, title: 'title $id', channel: 'channel', channelUrl: '', watches: watches);
    }

    test('affected videos are merged into their bucket and the rest is kept', () {
      final b1 = video('b1', [1000]);
      final b2 = video('b2', [2000]);
      final b2Again = video('b2', [2000, 3000]);
      final b3 = video('b3', [4000]);
      updateStats({b1.id: b1, b2.id: b2});
      updateStats({b2Again.id: b2Again, b3.id: b3});

      final stored = jsonDecode(File(bucketPath('b')).readAsStringSync()) as List;
      final watchesById = {for (final e in stored) e['id']: (e['watches'] as List).map((w) => w['date']).toList()};
      expect(watchesById, {
        'b1': [1000],
        'b2': [2000, 3000],
        'b3': [4000],
      });
      expect(File('${bucketPath('b')}.tmp').existsSync(), isFalse);
    });

    test('a bucket whose new content cannot be written keeps its old content', () {
      final c1 = video('c1', [1000]);
      updateStats({c1.id: c1});
      final bucket = File(bucketPath('c'));
      final storedBefore = bucket.readAsStringSync();
      Directory('${bucket.path}.tmp').createSync();

      final c2 = video('c2', [2000]);
      updateStats({c2.id: c2});

      expect(bucket.readAsStringSync(), storedBefore);
    });

    test('removed videos are merged into the bucket of the null id like any other id', () async {
      final firstFile = takeoutJson([removedJsonWatch('2022-02-06T09:00:00.123Z')]);
      final secondFile = takeoutJson([removedJsonWatch('2022-02-07T09:00:00.123Z')]);
      final first = await parseYT([firstFile], [], isMatchingTypeTitleAndArtist: false);
      final second = await parseYT([secondFile], [], isMatchingTypeTitleAndArtist: false);
      final other = video('n1', [1000]);
      updateStats(first!.affectedIds!);
      updateStats({...second!.affectedIds!, other.id: other});

      final stored = jsonDecode(File(bucketPath('n')).readAsStringSync()) as List;
      final watchesById = {for (final e in stored) e['id']: (e['watches'] as List).map((w) => w['date']).toList()};
      expect(watchesById, {
        'null': [utcMS(2022, 2, 6, 9, 0) + 123, utcMS(2022, 2, 7, 9, 0) + 123],
        'n1': [1000],
      });
      expect(stored.firstWhere((e) => e['id'] == 'null')['title'], 'a video that has been removed');
    });

    test('a bucket that cannot be read is left untouched', () {
      const truncated = '[{"id":"a1","title":"title a1","watches":[{"date":1000}]},{"id":"a2"';
      final file = File(bucketPath('a'))..writeAsStringSync(truncated);

      final a3 = video('a3', [5000]);
      updateStats({a3.id: a3});

      expect(file.readAsStringSync(), truncated);
    });
  });
}

typedef _YTTrack = ({String title, String artist, String album, String path, String comment, bool isVideo});

typedef _Track = ({String title, String artist, List<String>? taggedArtists, String? mbid, String path, bool isVideo});
