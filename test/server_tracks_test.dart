// by claude
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opensubsonic_api/opensubsonic_api.dart';

import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/directory_index.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/music_web_server/music_web_server_base.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';

void main() {
  late Directory dir;
  late SplitArtistGenreConfigsWrapper splitConfig;
  const server = 'https://music.example.com/?namida_t=server';

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_server_tracks_test');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
    splitConfig = SplitArtistGenreConfigsWrapper(
      dbPath: '',
      artistsConfig: ArtistsSplitConfig(addFeatArtist: true, separators: const ['&', ',', ';', '//', ' ft. ', ' x '], separatorsBlacklist: const []),
      genresConfig: GenresSplitConfig(separators: const ['&', ',', ';', '//', ' x '], separatorsBlacklist: const []),
      albumConfig: AlbumsSplitConfig(separators: const [';'], separatorsBlacklist: const []),
      generalConfig: GeneralSplitConfig(),
    );
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  TrackExtended reload(TrackExtended trExt) {
    final json = jsonDecode(jsonEncode(trExt.toJsonWithoutPath())) as Map<String, dynamic>;
    return TrackExtended.fromJson(trExt.path, json, splitConfig: splitConfig);
  }

  Map<String, Object?> everythingOf(TrackExtended trExt) => {
    'path': trExt.path,
    'artists': trExt.artistsList,
    'albums': trExt.albumsList,
    'albumArtists': trExt.albumArtistsList,
    'genres': trExt.genresList,
    'styles': trExt.stylesList,
    'moods': trExt.moodList,
    'composers': trExt.composersList,
    'languages': trExt.languagesList,
    'tags': trExt.tagsList,
    'wrappers': trExt.albumsIdentifiersWrappers.map((e) => e.toMap()).toList(),
    'bpm': trExt.bpm,
    'chapters': trExt.chapters,
    'json': jsonDecode(jsonEncode(trExt.toJsonWithoutPath())),
  };

  test('the filename from a track url is the last segment of its server path', () {
    final serverUris = [
      Uri.parse('https://music.example.com?_libraryId=7e64e319657a9516ec78490da03edccb&namida_t=jellyfin&namida_u=user'),
      Uri.parse('http://192.168.1.5?_subdir=Music&_p=445&namida_t=smb&namida_u=us%26er'),
    ];
    const filenameOfServerPath = {
      'aad69833f0d24e91a1ca38bae0c117aa': 'aad69833f0d24e91a1ca38bae0c117aa',
      '/Music/Title [dQw4w9WgXcQ].m4a': 'Title [dQw4w9WgXcQ].m4a',
      '/Music/sub dir/Ünïcödé & co=1+2%3 #x?.opus': 'Ünïcödé & co=1+2%3 #x?.opus',
      '/Music/100%2F 100%5C.mp3': '100%2F 100%5C.mp3',
      r'\Music\a\b.mp3': 'b.mp3',
      'primary:Music/a.flac': 'a.flac',
      '/Music/': '',
    };
    for (final serverUri in serverUris) {
      for (final e in filenameOfServerPath.entries) {
        final serverPath = e.key;
        final uri = serverUri.replace(
          queryParameters: {
            ...serverUri.queryParameters,
            'd': serverPath,
          },
        );
        final url = uri.toString();
        expect(Uri.parse(url).queryParameters['d'], serverPath, reason: url);
        expect(MusicWebServer.baseUrlToFilename(url), e.value, reason: url);
      }
    }
    expect(MusicWebServer.baseUrlToFilename('https://music.example.com?namida_t=smb'), isNull);
  });

  group('plex', () {
    Map<String, dynamic> itemJson({Map<String, dynamic> extra = const {}, Map<String, dynamic> streamExtra = const {}}) => {
      'ratingKey': '18',
      'parentRatingKey': '2',
      'grandparentRatingKey': '1',
      'grandparentGuid': 'mbid://89ad4ac3-39f7-470e-963a-56509c546377',
      'type': 'track',
      'title': 'For Life feat. Sidney Blair (RØEM Remix)',
      'titleSort': 'For Life feat. Sidney Blair (R0EM Remix)',
      'grandparentTitle': 'Various Artists',
      'parentTitle': 'Syrex',
      'originalTitle': 'Medii, Sydney Blair, RØEM',
      'summary': '',
      'index': 16,
      'parentIndex': 1,
      'parentYear': 2023,
      'duration': 185504,
      'addedAt': 1736817830,
      'Media': [
        {
          'id': 16,
          'bitrate': 128,
          'audioChannels': 2,
          'audioCodec': 'aac',
          'container': 'mp4',
          'Part': [
            {
              'id': 16,
              'key': '/library/parts/16/1736817999/file.m4a',
              'file': r'E:\Music\[Youtube]\Title [(Astyles Music)].m4a',
              'size': 3057443,
              'container': 'mp4',
              'hasThumbnail': '1',
              'Stream': [
                {
                  'id': 18,
                  'streamType': 2,
                  'codec': 'aac',
                  'channels': 2,
                  'languageCode': 'eng',
                  'samplingRate': 44100,
                  ...streamExtra,
                },
              ],
            },
          ],
        },
      ],
      ...extra,
    };

    TrackExtended trackOf(Map<String, dynamic> json, {Map<String, dynamic>? album}) => debugPlexItemToTrack(json, albumJson: album, splitConfig: splitConfig, server: server);

    test('a listed track keeps its tags and its file info', () {
      final track = trackOf(
        itemJson(),
        album: {
          'ratingKey': '2',
          'title': 'Syrex',
          'studio': 'Magic Records',
          'year': 2023,
          'originallyAvailableAt': '2023-05-19',
          'Genre': [
            {'tag': 'Nightcore'},
            {'tag': 'Electronic'},
          ],
        },
      );
      expect(track.title, 'For Life feat. Sidney Blair (RØEM Remix)');
      expect(track.artistsList, containsAll(['Medii', 'Sydney Blair', 'RØEM']));
      expect(track.albumArtist, 'Various Artists');
      expect(track.originalAlbum, 'Syrex');
      expect(track.genresList, ['Nightcore', 'Electronic']);
      expect(track.label, 'Magic Records');
      expect(track.year, 2023);
      expect(track.yearText, '2023-05-19');
      expect(track.trackNo, 16);
      expect(track.discNo, 1);
      expect(track.durationMS, 185504);
      expect(track.size, 3057443);
      expect(track.bitrate, 128);
      expect(track.sampleRate, 44100);
      expect(track.channels, 'stereo');
      expect(track.format, 'mp4');
      expect(track.language, 'eng');
      expect(track.dateAdded, 1736817830000);
      expect(track.dateModified, 1736817999000);
      expect(track.serverFolder, 'E:/Music/[Youtube]');
      expect(track.sortInfo?.title, 'For Life feat. Sidney Blair (R0EM Remix)');
      expect(MusicWebServer.baseUrlToId(track.path), '15fa7128/18');
      expect(track.hashKey, '15fa7128_18');
      expect(track.youtubeLink, '');
      expect(everythingOf(reload(track)), everythingOf(track));
    });

    test('numbers sent as texts read the same', () {
      final track = trackOf(
        itemJson(
          extra: {'index': '7', 'duration': '1000', 'userRating': '8'},
          streamExtra: {'samplingRate': '96000', 'bitDepth': '24', 'gain': '-9.47', 'albumGain': '-12.10', 'peak': '0.977'},
        ),
      );
      expect(track.trackNo, 7);
      expect(track.durationMS, 1000);
      expect(track.rating, 0.8);
      expect(track.sampleRate, 96000);
      expect(track.bits, 24);
      expect(track.gainData?.trackGain, -9.47);
      expect(track.gainData?.albumGain, -12.10);
      expect(track.gainData?.trackPeak, 0.977);
    });

    test('an album with just a year has no day', () {
      final track = trackOf(itemJson(), album: {'ratingKey': '2', 'year': 2023, 'originallyAvailableAt': '2023-01-01'});
      expect(track.yearText, '2023');
      final otherYear = trackOf(itemJson(), album: {'ratingKey': '2', 'year': 2020, 'originallyAvailableAt': '2020-04-05'});
      expect(otherYear.yearText, '2023');
    });

    test('a track plex could not read takes its filename and album artist', () {
      final track = trackOf({
        'ratingKey': '130',
        'type': 'track',
        'title': '',
        'grandparentTitle': 'Various Artists',
        'addedAt': 1736818548,
        'Media': [
          {
            'Part': [
              {'key': '/library/parts/128/1736818548/file.m4a', 'file': '/music/Drenchill - Paradise.m4a'},
            ],
          },
        ],
      });
      expect(track.title, 'Drenchill - Paradise');
      expect(track.originalArtist, 'Various Artists');
      expect(track.serverFolder, 'music');
      expect(track.gainData, isNull);
      expect(track.sampleRate, 0);
    });

    test('raw lyrics stay as they are, online ones become lrc', () {
      expect(debugPlexLyricsToText('[00:01.00]hi\n'), '[00:01.00]hi\n');
      final synced = debugPlexLyricsToText(
        jsonEncode({
          'MediaContainer': {
            'Lyrics': [
              {
                'Line': [
                  {
                    'startOffset': 1320,
                    'Span': [
                      {'text': 'Hey this', 'startOffset': 1320},
                      {'text': ' your boy'},
                    ],
                  },
                  {'startOffset': 63490},
                ],
              },
            ],
          },
        }),
      );
      expect(synced, '[00:01.32]Hey this your boy\n[01:03.49]\n');
      expect(debugPlexLyricsToText('{"MediaContainer":{"size":0}}'), '');
    });

    group('requests', () {
      late HttpServer fakeServer;
      final requests = <Uri>[];
      final tokens = <String?>{};
      late void Function(HttpRequest request) onRequest;

      setUp(() async {
        requests.clear();
        tokens.clear();
        fakeServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        fakeServer.listen((request) {
          requests.add(request.uri);
          tokens.add(request.headers.value('X-Plex-Token'));
          onRequest(request);
          request.response.close();
        });
      });
      tearDown(() => fakeServer.close(force: true));

      void replyJson(HttpRequest request, Object data) {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(data));
      }

      MusicWebServer serverOf() {
        final dir = DirectoryIndexServer.withLibraryId('http://127.0.0.1:${fakeServer.port}/', '1', DirectoryIndexType.plex, 'user');
        return debugCreateServer(dir, 'TOKEN')!;
      }

      test('pages shorter than asked do not end the listing', () async {
        const total = 1000;
        onRequest = (request) {
          final query = request.uri.queryParameters;
          final start = int.parse(query['X-Plex-Container-Start']!);
          final size = int.parse(query['X-Plex-Container-Size']!);
          final keys = [for (int i = start; i < start + size && i < total; i++) i];
          // -- unreadable ones are dropped from the page
          final listed = keys.where((i) => i != 5 && i != 999);
          replyJson(request, {
            'MediaContainer': {
              'totalSize': total,
              'Metadata': [for (final i in listed) itemJson(extra: {'ratingKey': '$i'})],
            },
          });
        };
        final keys = await debugPlexItemKeys('http://127.0.0.1:${fakeServer.port}');
        expect(keys.length, total - 2);
        expect(keys.toSet().length, total - 2);
        expect(requests.length, 3);
      });

      test('a server that ignores the start is an error, not the same page again', () async {
        onRequest = (request) => replyJson(request, {
          'MediaContainer': {
            'totalSize': 1000,
            'Metadata': [for (int i = 0; i < 400; i++) itemJson(extra: {'ratingKey': '$i'})],
          },
        });
        await expectLater(debugPlexItemKeys('http://127.0.0.1:${fakeServer.port}'), throwsA(anything));
        expect(requests.length, 2);
      });

      test('a track that is in a playlist more than once is read fully', () async {
        const total = 1000;
        onRequest = (request) {
          final start = int.parse(request.uri.queryParameters['X-Plex-Container-Start']!);
          replyJson(request, {
            'MediaContainer': {
              'totalSize': total,
              'Metadata': [
                for (int i = start; i < start + 400 && i < total; i++) itemJson(extra: {'ratingKey': '18', 'playlistItemID': i}),
              ],
            },
          });
        };
        final keys = await debugPlexItemKeys('http://127.0.0.1:${fakeServer.port}');
        expect(keys.length, total);
      });

      test('playing asks for the file and keeps the token out of the url', () async {
        onRequest = (request) => replyJson(request, {
          'MediaContainer': {
            'Metadata': [itemJson()],
          },
        });
        final details = await serverOf().getStreamUrl('15fa7128/18');
        expect(requests.single.path, '/library/metadata/18');
        expect(tokens, {'TOKEN'});
        expect(details?.uri.toString(), 'http://127.0.0.1:${fakeServer.port}/library/parts/16/1736817999/file.m4a');
        expect(details?.headers, {'X-Plex-Token': 'TOKEN'});
      });

      test('the album cover is used when the track has none', () async {
        onRequest = (request) {
          if (request.uri.path == '/library/metadata/2/thumb/5') {
            request.response.add([1, 2, 3]);
            return;
          }
          replyJson(request, {
            'MediaContainer': {
              'Metadata': [
                itemJson(extra: {'parentThumb': '/library/metadata/2/thumb/5'}),
              ],
            },
          });
        };
        expect(await serverOf().getImage('15fa7128/18'), [1, 2, 3]);
        expect(await serverOf().getImage('/library/metadata/2/thumb/5'), [1, 2, 3]);
      });

      test('a rejected token or another kind of server is an error', () async {
        onRequest = (request) => request.response.statusCode = 401;
        final rejected = await serverOf().ping();
        expect(rejected?.code, 401);

        onRequest = (request) {
          request.response.headers.contentType = ContentType.html;
          request.response.write('<html></html>');
        };
        MusicWebServerError? signInError;
        final result = await PlexSignIn().signIn(
          'http://127.0.0.1:${fakeServer.port}',
          onError: (error) => signInError = error,
        );
        expect(result, isNull);
        expect(signInError, isNotNull);
      });

      test('only changed and smart playlists are fetched again', () async {
        onRequest = (request) {
          final path = request.uri.path;
          if (path == '/identity') {
            replyJson(request, {
              'MediaContainer': {'machineIdentifier': '15fa7128a1c5eb611aee'},
            });
          } else if (path == '/playlists') {
            replyJson(request, {
              'MediaContainer': {
                'totalSize': 3,
                'Metadata': [
                  {'ratingKey': '1', 'title': 'same', 'smart': false, 'updatedAt': 100, 'addedAt': 50},
                  {'ratingKey': '2', 'title': 'changed', 'smart': false, 'updatedAt': 200, 'composite': '/playlists/2/composite/200'},
                  {'ratingKey': '3', 'title': 'smart', 'smart': true, 'updatedAt': 100},
                ],
              },
            });
          } else {
            replyJson(request, {
              'MediaContainer': {
                'totalSize': 2,
                'Metadata': [
                  itemJson(),
                  {'ratingKey': '9', 'type': 'clip'},
                ],
              },
            });
          }
        };
        final playlists = await debugPlexPlaylists(
          serverOf(),
          splitConfig: splitConfig,
          knownChangedMS: (remoteId) => 100000,
        );
        expect(playlists?.map((e) => e.tracks?.length), [null, 1, 1]);
        expect(playlists?.map((e) => e.changedMS), [100000, 200000, null]);
        expect(playlists?[1].coverArtId, '/playlists/2/composite/200');
        expect(playlists?[1].tracks?.first.hashKey, '15fa7128_18');
      });
    });
  });

  group('jellyfin', () {
    TrackExtended trackOf(Map<String, dynamic> itemJson) => debugJellyfinItemToTrack(itemJson, splitConfig: splitConfig, server: server);

    test('the library id in the server url is never read as a youtube id', () {
      const libraryServer = 'https://music.example.com?_libraryId=7e64e319657a9516ec78490da03edccb&namida_t=jellyfin&namida_u=user';
      final track = debugJellyfinItemToTrack({'Id': 'aad69833f0d24e91a1ca38bae0c117aa', 'Name': 'Song', 'Type': 'Audio'}, splitConfig: splitConfig, server: libraryServer);
      expect(track.youtubeID, '');
      expect(MusicWebServer.baseUrlToFilename(track.path), 'aad69833f0d24e91a1ca38bae0c117aa');
    });

    test('a fully tagged item is the same after a reload, a title feat artist added once', () {
      final fresh = trackOf({
        'Id': 'jf1',
        'Name': 'Song (feat. C)',
        'Type': 'Audio',
        'Artists': ['A', 'B'],
        'AlbumArtist': 'Band',
        'Album': 'First; Second',
        'Genres': ['Rock', 'Pop'],
        'IndexNumber': 3,
        'ParentIndexNumber': 1,
        'ProductionYear': 2019,
        'RunTimeTicks': 1800000000,
        'Container': 'flac',
        'DateCreated': '2024-01-02T03:04:05.000Z',
        'UserData': {'Rating': 8},
        'MediaSources': [
          {'Size': 20000000, 'Bitrate': 900000},
        ],
      });
      expect(fresh.artistsList, ['A', 'B', 'C']);
      expect(fresh.albumsList, ['First', 'Second']);
      expect(fresh.genresList, ['Rock', 'Pop']);
      expect(fresh.hashKey, 'jf1');
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('album artists, composers, label, mbids, gain and stream info are mapped', () {
      final fresh = trackOf({
        'Id': 'jf3',
        'Name': 'California Love',
        'Type': 'Audio',
        'Artists': ['2Pac', 'Dr. Dre'],
        'AlbumArtist': '2Pac',
        'AlbumArtists': [
          {'Name': '2Pac', 'Id': 'a1'},
          {'Name': 'Outlawz', 'Id': 'a2'},
        ],
        'Album': 'All Eyez on Me',
        'ProductionYear': 1996,
        'PremiereDate': '1996-02-13T00:00:00.0000000Z',
        'Overview': 'remastered',
        'Tags': ['west coast', 'classic'],
        'Studios': [
          {'Name': 'Death Row'},
        ],
        'People': [
          {'Name': 'Roger Troutman', 'Type': 'Composer'},
          {'Name': 'Someone', 'Type': 'Producer'},
        ],
        'ProviderIds': {'MusicBrainzAlbum': 'mb-album', 'MusicBrainzAlbumArtist': 'mb-aa'},
        'NormalizationGain': -6.5,
        'MediaStreams': [
          {'Type': 'Audio', 'Codec': 'flac', 'SampleRate': 44100, 'BitDepth': 16, 'Channels': 2, 'Language': 'eng'},
        ],
        'MediaSources': [
          {'Size': 1, 'Bitrate': 1000000, 'Container': 'flac'},
        ],
      });
      expect(fresh.albumArtistsList, ['2Pac', 'Outlawz']);
      expect(fresh.albumArtist, '2Pac; Outlawz');
      expect(fresh.composersList, ['Roger Troutman']);
      expect(fresh.tagsList, ['west coast', 'classic']);
      expect(fresh.label, 'Death Row');
      expect(fresh.comment, 'remastered');
      expect(fresh.yearText, '1996-02-13');
      expect(fresh.year, 1996);
      expect(fresh.albumsIdentifiersWrappers.first.mbAlbumId, 'mb-album');
      expect(fresh.albumsIdentifiersWrappers.first.mbAlbumArtistId, 'mb-aa');
      expect(fresh.gainData?.trackGain, -6.5);
      expect(fresh.sampleRate, 44100);
      expect(fresh.bits, 16);
      expect(fresh.channels, 'stereo');
      expect(fresh.languagesList, isNotEmpty);
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('an item without tags is the same after a reload', () {
      final fresh = trackOf({'Id': 'jf2', 'Name': 'Bare'});
      expect(fresh.artistsList, [UnknownTags.ARTIST]);
      expect(fresh.genresList, [UnknownTags.GENRE]);
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('synced lyrics become lrc with their offset', () {
      final text = debugJellyfinLyricsToText({
        'Metadata': {'Offset': 1500000, 'IsSynced': true},
        'Lyrics': [
          {'Text': 'first', 'Start': 13200000},
          {'Text': 'second', 'Start': 34900000},
        ],
      });
      expect(text, '[offset:150]\n[00:01.32]first\n[00:03.49]second\n');
      final lrc = text.parseLRC();
      expect(lrc?.offset, 150);
      expect(lrc?.lyrics.map((e) => e.timestamp.inMilliseconds), [1320, 3490]);
    });

    test('plain lyrics stay plain, no lyrics is empty', () {
      final text = debugJellyfinLyricsToText({
        'Metadata': <String, dynamic>{},
        'Lyrics': [
          {'Text': 'first'},
          {'Text': 'second'},
        ],
      });
      expect(text, 'first\nsecond\n');
      expect(debugJellyfinLyricsToText({'Lyrics': <dynamic>[]}), '');
    });

    group('library fetch', () {
      late HttpServer fakeServer;
      final requestedPaths = <String>[];
      final authErrorCodes = <int?>[];
      late Future<void> Function(HttpRequest request, int startIndex) onItemsRequest;
      int loginStatus = 200;

      setUp(() async {
        requestedPaths.clear();
        authErrorCodes.clear();
        loginStatus = 200;
        fakeServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        fakeServer.listen((request) async {
          final path = request.uri.path;
          requestedPaths.add(path);
          if (path == '/Users/AuthenticateByName') {
            request.response.statusCode = loginStatus;
            request.response.headers.contentType = ContentType.json;
            request.response.write(
              jsonEncode({
                'AccessToken': 'TOKEN',
                'User': {'Id': 'user'},
              }),
            );
            await request.response.close();
            return;
          }
          final startIndex = int.parse(request.uri.queryParameters['StartIndex']!);
          await onItemsRequest(request, startIndex);
        });
      });
      tearDown(() => fakeServer.close(force: true));

      Future<void> replyIds(HttpRequest request, Iterable<String> ids, {int? total}) async {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'Items': [
              for (final id in ids) {'Id': id},
            ],
            'TotalRecordCount': ?total,
          }),
        );
        await request.response.close();
      }

      Future<void> replyItems(HttpRequest request, int startIndex) => replyIds(request, ['a', 'b', 'c'].skip(startIndex).take(2));

      Future<void> replyStatus(HttpRequest request, int statusCode) async {
        request.response.statusCode = statusCode;
        await request.response.close();
      }

      Future<void> dropConnection(HttpRequest request) async {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
      }

      Future<({List<String?> ids, Object? error})> fetchAll() async {
        final ids = <String?>[];
        final stream = debugJellyfinMediaIds(
          'http://127.0.0.1:${fakeServer.port}',
          removeLoginIfRejected: (statusCode) {
            if (statusCode == 401) authErrorCodes.add(statusCode);
          },
        );
        try {
          await stream.forEach(ids.add);
        } catch (e) {
          return (ids: ids, error: e);
        }
        return (ids: ids, error: null);
      }

      test('every page is read', () async {
        onItemsRequest = replyItems;
        final result = await fetchAll();
        expect(result.ids, ['a', 'b', 'c']);
        expect(result.error, isNull);
      });

      test('pages shorter than asked do not end the library', () async {
        onItemsRequest = (request, startIndex) => replyIds(request, ['a', 'b', 'c'].skip(startIndex).take(1));
        final result = await fetchAll();
        expect(result.ids, ['a', 'b', 'c']);
        expect(result.error, isNull);
      });

      test('with a total, the library is read to it and the total is asked once', () async {
        int totalAskedCount = 0;
        onItemsRequest = (request, startIndex) {
          final isTotalAsked = request.uri.queryParameters['EnableTotalRecordCount'] == 'true';
          if (isTotalAsked) totalAskedCount++;
          // -- a page can come shorter than asked
          final ids = ['a', 'b', 'c', 'd', 'e'].skip(startIndex).take(2).where((id) => id != 'b');
          return replyIds(request, ids, total: isTotalAsked ? 5 : null);
        };
        final result = await fetchAll();
        expect(result.ids, ['a', 'c', 'd', 'e']);
        expect(result.error, isNull);
        expect(requestedPaths.where((path) => path == '/Items').length, 3);
        expect(totalAskedCount, 1);
      });

      test('a server that ignores the start index is an error, not an endless fetch', () async {
        onItemsRequest = (request, _) => replyIds(request, ['a', 'b']);
        final result = await fetchAll();
        expect(result.ids, ['a', 'b']);
        expect(result.error, isNotNull);

        // -- a short page already had the whole library
        onItemsRequest = (request, _) => replyIds(request, ['a']);
        final small = await fetchAll();
        expect(small.ids, ['a']);
        expect(small.error, isNull);
      });

      test('a dropped connection is tried once more', () async {
        int drops = 0;
        onItemsRequest = (request, startIndex) {
          if (startIndex == 2 && drops++ == 0) return dropConnection(request);
          return replyItems(request, startIndex);
        };
        final result = await fetchAll();
        expect(result.ids, ['a', 'b', 'c']);
        expect(result.error, isNull);
      });

      test('a page that keeps failing is an error, not the end of the library', () async {
        final failures = <Future<void> Function(HttpRequest request)>[
          dropConnection,
          (request) => replyStatus(request, 404),
          (request) => replyStatus(request, 500),
          (request) => replyStatus(request, 503),
          (request) async {
            request.response.headers.contentType = ContentType.html;
            request.response.write('<html></html>');
            await request.response.close();
          },
        ];
        for (final failingStart in [0, 2]) {
          for (final fail in failures) {
            onItemsRequest = (request, startIndex) => startIndex == failingStart ? fail(request) : replyItems(request, startIndex);
            final result = await fetchAll();
            expect(result.error, isNotNull);
            expect(result.ids, failingStart == 0 ? isEmpty : ['a', 'b']);
          }
        }
        expect(authErrorCodes, isEmpty);
      });

      test('a rejected token is an error that removes the login', () async {
        onItemsRequest = (request, _) => replyStatus(request, 401);
        final result = await fetchAll();
        expect(result.error, isNotNull);
        expect(result.ids, isEmpty);
        expect(authErrorCodes, [401]);
      });

      test('a login that could not be done asks for nothing', () async {
        onItemsRequest = replyItems;
        loginStatus = 503;
        final unreachable = await fetchAll();
        expect(unreachable.error, isNotNull);
        expect(authErrorCodes, isEmpty);

        loginStatus = 401;
        final rejected = await fetchAll();
        expect(rejected.error, isNotNull);
        expect(authErrorCodes, [401]);

        expect(requestedPaths, isNot(contains('/Items')));
      });
    });
  });

  group('subsonic', () {
    TrackExtended trackOf(MediaModel media, {AlbumModel? album}) => debugSubsonicMediaToTrack(media, album: album, splitConfig: splitConfig, server: server);

    test('streams ask for the original file', () async {
      const dir = DirectoryIndexServer.raw('https://music.example.com', DirectoryIndexType.subsonic, 'user');
      final webServer = debugCreateServer(dir, 'password')!;
      final details = await webServer.getStreamUrl('so1');
      expect(details?.uri.path, '/rest/stream');
      expect(details?.uri.queryParameters, containsPair('format', 'raw'));
    });

    test('a fully tagged song is the same after a reload', () {
      final fresh = trackOf(
        MediaModel(
          id: 'so1',
          isDir: false,
          title: 'Song (feat. C)',
          album: 'Album',
          artist: 'A & B',
          genre: 'Rock; Pop',
          track: 2,
          year: 2001,
          size: 5000000,
          suffix: 'mp3',
          duration: const Duration(seconds: 200),
          bitRate: 320,
          userRating: 4,
          discNumber: 1,
          created: DateTime.utc(2024, 1, 2),
        ),
      );
      expect(fresh.artistsList, ['A', 'B', 'C']);
      expect(fresh.genresList, ['Rock', 'Pop']);
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('album artist falls back to the album artist of plain subsonic', () {
      const album = AlbumModel(id: 'al1', name: 'All Eyez on Me', artist: '2Pac', songCount: 1, duration: null);
      final fresh = trackOf(
        const MediaModel(id: 'so3', isDir: false, title: 'California Love', artist: '2Pac ft. Dr. Dre', album: 'All Eyez on Me'),
        album: album,
      );
      expect(fresh.albumArtist, '2Pac');
      expect(fresh.albumArtistsList, ['2Pac']);
      expect(fresh.artistsList, ['2Pac', 'Dr. Dre']);
    });

    test('opensubsonic fields win over plain subsonic ones', () {
      const album = AlbumModel(
        id: 'al2',
        name: 'Album',
        artist: 'Various Artists',
        songCount: 1,
        duration: null,
        musicBrainzId: 'mb-album',
        sortName: 'album, the',
        recordLabels: [
          RecordLabelModel(name: 'Label A'),
          RecordLabelModel(name: 'Label B'),
        ],
        releaseTypes: ['album', 'compilation'],
        originalReleaseDate: ItemDateModel(year: 2001, month: 5, day: 7),
      );
      final fresh = trackOf(
        const MediaModel(
          id: 'so4',
          isDir: false,
          title: 'Song',
          album: 'Album',
          artist: 'A & B',
          artists: [
            ArtistRefModel(id: '1', name: 'A & B'),
            ArtistRefModel(id: '2', name: 'C'),
          ],
          displayArtist: 'A & B feat. C',
          albumArtists: [
            ArtistRefModel(id: '3', name: 'AA'),
            ArtistRefModel(id: '4', name: 'BB'),
          ],
          displayAlbumArtist: 'AA & BB',
          genre: 'Rock',
          genres: [
            ItemGenreModel(name: 'Rock'),
            ItemGenreModel(name: 'Pop'),
          ],
          contributors: [
            ContributorModel(
              role: 'composer',
              artist: ArtistRefModel(id: '5', name: 'Comp 1'),
            ),
            ContributorModel(
              role: 'producer',
              artist: ArtistRefModel(id: '6', name: 'Prod'),
            ),
            ContributorModel(
              role: 'composer',
              artist: ArtistRefModel(id: '7', name: 'Comp 2'),
            ),
          ],
          moods: ['Happy', 'Energetic'],
          comment: 'a comment',
          bpm: 128,
          sortName: 'song, the',
          year: 2001,
          bitDepth: 24,
          samplingRate: 96000,
          channelCount: 1,
          replayGain: ReplayGainModel(trackGain: -3.5, albumGain: -4, trackPeak: 0.9),
          userRating: 5,
        ),
        album: album,
      );
      expect(fresh.artistsList, ['A & B', 'C']);
      expect(fresh.originalArtist, 'A & B; C');
      expect(fresh.albumArtistsList, ['AA', 'BB']);
      expect(fresh.genresList, ['Rock', 'Pop']);
      expect(fresh.composersList, ['Comp 1', 'Comp 2']);
      expect(fresh.moodList, ['Happy', 'Energetic']);
      expect(fresh.comment, 'a comment');
      expect(fresh.bpm, 128);
      expect(fresh.sortInfo?.title, 'song, the');
      expect(fresh.sortInfo?.album, 'album, the');
      expect(fresh.albumsIdentifiersWrappers.first.mbAlbumId, 'mb-album');
      expect(fresh.label, 'Label A; Label B');
      expect(fresh.releaseType, 'album; compilation');
      expect(fresh.yearText, '2001-05-07');
      expect(fresh.year, 2001);
      expect(fresh.bits, 24);
      expect(fresh.sampleRate, 96000);
      expect(fresh.channels, 'mono');
      expect(fresh.gainData?.trackGain, -3.5);
      expect(fresh.gainData?.albumGain, -4);
      expect(fresh.gainData?.trackPeak, 0.9);
      expect(fresh.rating, 1.0);
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('recording and album mbids and the first isrc become tag ids', () {
      const album = AlbumModel(id: 'al4', name: 'Album', songCount: 1, duration: null, musicBrainzId: 'mb-album');
      final fresh = trackOf(
        const MediaModel(id: 'so6', isDir: false, title: 'Song', musicBrainzId: 'mb-recording', isrc: ['', 'ISRC1', 'ISRC2']),
        album: album,
      );
      expect(fresh.extraTags, {'MUSICBRAINZ_TRACKID': 'mb-recording', 'MUSICBRAINZ_ALBUMID': 'mb-album', 'ISRC': 'ISRC1'});
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('empty ids from the server are not tag ids', () {
      const album = AlbumModel(id: 'al5', name: 'Album', songCount: 1, duration: null, musicBrainzId: '');
      final fresh = trackOf(
        const MediaModel(id: 'so7', isDir: false, title: 'Song', musicBrainzId: '', isrc: ['']),
        album: album,
      );
      expect(fresh.extraTags, isNull);
    });

    test('album date is ignored when it is not the song year', () {
      const album = AlbumModel(id: 'al3', name: 'Album', songCount: 1, duration: null, releaseDate: ItemDateModel(year: 2001, month: 5, day: 7));
      final fresh = trackOf(
        const MediaModel(id: 'so5', isDir: false, title: 'Song', year: 1999),
        album: album,
      );
      expect(fresh.yearText, '1999');
    });

    test('a song without artist and genre is the same after a reload', () {
      final fresh = trackOf(const MediaModel(id: 'so2', isDir: false, title: 'Bare'));
      expect(fresh.artistsList, [UnknownTags.ARTIST]);
      expect(fresh.genresList, [UnknownTags.GENRE]);
      expect(everythingOf(reload(fresh)), everythingOf(fresh));
    });

    test('main synced lyrics win over translations and plain ones, offset kept', () {
      final text = debugSubsonicLyricsToText({
        'structuredLyrics': [
          {
            'kind': 'translation',
            'lang': 'pt',
            'synced': true,
            'line': [
              {'start': 0, 'value': 'traduzido'},
            ],
          },
          {
            'lang': 'eng',
            'synced': false,
            'line': [
              {'value': 'plain'},
            ],
          },
          {
            'displayArtist': 'Joseph Reign',
            'lang': 'eng',
            'synced': true,
            'offset': -200,
            'line': [
              {'start': 1320, 'value': 'Hey this your boy'},
              {'start': 63490, 'value': 'I had to make a change'},
            ],
          },
        ],
      });
      expect(text, '[offset:-200]\n[00:01.32]Hey this your boy\n[01:03.49]I had to make a change\n');
      final lrc = text.parseLRC();
      expect(lrc?.offset, -200);
      expect(lrc?.lyrics.map((e) => e.timestamp.inMilliseconds), [1320, 63490]);
    });

    test('plain lyrics without start times or display names stay plain', () {
      final text = debugSubsonicLyricsToText({
        'structuredLyrics': [
          {
            'lang': 'xxx',
            'synced': false,
            'line': [
              {'value': 'first'},
              {'value': 'second'},
            ],
          },
        ],
      });
      expect(text, 'first\nsecond\n');
    });

    test('a song without lyrics is empty', () {
      expect(debugSubsonicLyricsToText({}), '');
      expect(debugSubsonicLyricsToText({'structuredLyrics': <dynamic>[]}), '');
    });
  });

  group('a refresh that fails keeps the tracks it could not see', () {
    Map<String, int> libraryOf(DirectoryIndexServer dir, List<String> ids) {
      final serverUri = Uri.parse(dir.toDbKey());
      final trackPaths = ids.map((id) => serverUri.replace(queryParameters: {...serverUri.queryParameters, 'd': id}).toString());
      return {for (final trackPath in trackPaths) trackPath: 1};
    }

    Future<({Set<String?> removedIds, Object? error})> refresh(DirectoryIndexServer dir, List<String> ids) async {
      final library = libraryOf(dir, ids);
      final webServer = debugCreateServer(dir, 'password')!;
      try {
        await webServer.fetchAllMusicAndProcess(
          library,
          (trExt) => library.remove(trExt.path),
          forceReIndex: false,
        );
      } catch (e) {
        return (removedIds: <String?>{}, error: e);
      } finally {
        webServer.dispose();
      }
      return (removedIds: library.keys.map(MusicWebServer.baseUrlToId).toSet(), error: null);
    }

    const folderTracks = [
      '/keep/a.mp3',
      '/keep/sub/b.mp3',
      '/keep it/c.mp3',
      '/gone/d.mp3',
      '/e.mp3',
    ];
    const removedWhenKeepFails = {'/keep it/c.mp3', '/gone/d.mp3', '/e.mp3'};

    group('webdav', () {
      late HttpServer fakeServer;
      late Future<bool> Function(HttpRequest request, String folder) failFolder;

      String responseXml(String folder) {
        final encoded = Uri.encodeFull(folder);
        return '<d:response><d:href>$encoded</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>'
            '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
      }

      setUp(() async {
        fakeServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        fakeServer.listen((request) async {
          await request.drain<void>();
          final folder = request.uri.path.endsWith('/') ? Uri.decodeFull(request.uri.path) : '${Uri.decodeFull(request.uri.path)}/';
          if (await failFolder(request, folder)) return;
          final folders = folder == '/' ? ['/', '/keep/', '/keep it/'] : [folder];
          request.response.statusCode = 207;
          request.response.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
          request.response.write('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">${folders.map(responseXml).join()}</d:multistatus>');
          await request.response.close();
        });
      });
      tearDown(() => fakeServer.close(force: true));

      DirectoryIndexServer dirOf() => DirectoryIndexServer.raw('http://127.0.0.1:${fakeServer.port}', DirectoryIndexType.webdav, 'user');

      Future<bool> Function(HttpRequest request, String folder) failWith(String failingFolder, Future<void> Function(HttpRequest request) fail) {
        return (request, folder) async {
          if (folder != failingFolder) return false;
          await fail(request);
          return true;
        };
      }

      final failures = <Future<void> Function(HttpRequest request)>[
        for (final statusCode in [403, 404, 500, 503])
          (request) {
            request.response.statusCode = statusCode;
            return request.response.close();
          },
        (request) async {
          request.response.write('<html></html>');
          await request.response.close();
        },
        (request) async {
          final socket = await request.response.detachSocket(writeHeaders: false);
          socket.destroy();
        },
      ];

      test('nothing fails', () async {
        failFolder = (_, _) async => false;
        final result = await refresh(dirOf(), folderTracks);
        expect(result.error, isNull);
        expect(result.removedIds, folderTracks.toSet());
      });

      test('a subfolder fails', () async {
        for (final fail in failures) {
          failFolder = failWith('/keep/', fail);
          final result = await refresh(dirOf(), folderTracks);
          expect(result.error, isNull);
          expect(result.removedIds, removedWhenKeepFails);
        }
      });

      test('the root fails', () async {
        for (final fail in failures) {
          failFolder = failWith('/', fail);
          final result = await refresh(dirOf(), folderTracks);
          expect(result.error, isNotNull);
        }
      });
    });

    test('a document tree folder that could not be listed', () {
      const folderOfId = {'a': 'Music', 'b': 'Music/sub', 'c': 'Music 2', 'd': 'Other/Music', 'root': null};
      final dir = DirectoryIndexServer.saf('content://com.app.documents/tree/root');
      final library = libraryOf(dir, folderOfId.keys.toList());
      final indexed = Indexer.inst.allTracksMappedByPath;
      for (final trackPath in library.keys) {
        final folder = folderOfId[MusicWebServer.baseUrlToId(trackPath)];
        final itemJson = {'Id': 'id', 'Name': 'Song', 'Path': folder == null ? '/song.mp3' : '/$folder/song.mp3'};
        indexed[trackPath] = debugJellyfinItemToTrack(itemJson, splitConfig: splitConfig, server: dir.toDbKey());
      }
      addTearDown(() => library.keys.forEach(indexed.remove));

      Set<String?> removedIdsWhenFails(String folder) {
        final remaining = {...library};
        debugMarkNamedFolderExists(remaining, folder);
        return remaining.keys.map(MusicWebServer.baseUrlToId).toSet();
      }

      expect(removedIdsWhenFails('Music'), {'c', 'd'});
      expect(removedIdsWhenFails('Music/sub'), {'a', 'c', 'd'});
      expect(removedIdsWhenFails('Other'), {'a', 'b', 'c'});
      expect(removedIdsWhenFails(''), isEmpty);
    });

    group('ftp', () {
      late _FakeFtpServer fakeServer;
      setUp(() async => fakeServer = await _FakeFtpServer.start());
      tearDown(() => fakeServer.close());

      DirectoryIndexServer dirOf() => DirectoryIndexServer.fromHost('127.0.0.1', null, null, DirectoryIndexType.ftp, 'user', '${fakeServer.port}');

      test('nothing fails', () async {
        final result = await refresh(dirOf(), folderTracks);
        expect(result.error, isNull);
        expect(result.removedIds, folderTracks.toSet());
      });

      test('a subfolder fails', () async {
        for (final failure in _FakeFtpFailure.values) {
          fakeServer.failures = {'/keep': failure};
          final result = await refresh(dirOf(), folderTracks);
          expect(result.error, isNull, reason: failure.name);
          expect(result.removedIds, removedWhenKeepFails, reason: failure.name);
        }
      });

      test('the root fails', () async {
        for (final failure in _FakeFtpFailure.values) {
          fakeServer.failures = {'/': failure};
          final result = await refresh(dirOf(), folderTracks);
          expect(result.error, isNotNull, reason: failure.name);
        }
      });
    });

    group('subsonic', () {
      late HttpServer fakeServer;
      late Map<String, Object?> Function(int offset) albumListReply;
      late Map<String, Object?> Function(String albumId) albumReply;

      Map<String, Object?> errorReply(int code) => {
        'status': 'failed',
        'error': {'code': code, 'message': 'reason'},
      };
      Map<String, Object?> albumJson(String id, List<String> songIds) => {
        'id': id,
        'name': id,
        'songCount': songIds.length,
        'duration': 10,
        'song': [
          for (final songId in songIds) {'id': songId, 'title': songId, 'isDir': false},
        ],
      };
      Map<String, Object?> listReplyOf(List<String> albumIds) => {
        'status': 'ok',
        'albumList': {
          'album': [for (final id in albumIds) albumJson(id, const [])],
        },
      };

      setUp(() async {
        albumListReply = (_) => listReplyOf(['one', 'two']);
        albumReply = (albumId) => {'status': 'ok', 'album': albumJson(albumId, ['$albumId-song'])};
        fakeServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        fakeServer.listen((request) async {
          final query = request.uri.queryParameters;
          final isList = request.uri.path.contains('getAlbumList');
          final reply = isList ? albumListReply(int.parse(query['offset']!)) : albumReply(query['id']!);
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'subsonic-response': {'version': '1.16.1', 'type': 'fake', 'serverVersion': '1', 'openSubsonic': true, ...reply},
            }),
          );
          await request.response.close();
        });
      });
      tearDown(() => fakeServer.close(force: true));

      DirectoryIndexServer dirOf() => DirectoryIndexServer.raw('http://127.0.0.1:${fakeServer.port}', DirectoryIndexType.subsonic, 'user');
      const songIds = ['one-song', 'two-song', 'gone-song'];

      test('nothing fails', () async {
        final result = await refresh(dirOf(), songIds);
        expect(result.error, isNull);
        expect(result.removedIds, {'gone-song'});
      });

      test('an album error keeps everything, a deleted album does not', () async {
        for (final code in [0, 10, 30, 60]) {
          albumReply = (albumId) => albumId == 'two' ? errorReply(code) : {'status': 'ok', 'album': albumJson(albumId, ['$albumId-song'])};
          final result = await refresh(dirOf(), songIds);
          expect(result.error, isNull);
          expect(result.removedIds, isEmpty, reason: '$code');
        }
        albumReply = (albumId) => albumId == 'two' ? errorReply(70) : {'status': 'ok', 'album': albumJson(albumId, ['$albumId-song'])};
        final result = await refresh(dirOf(), songIds);
        expect(result.removedIds, {'two-song', 'gone-song'});
      });

      test('an albums list error is an error, not found past the last page is the end', () async {
        for (final code in [0, 10, 30, 60]) {
          albumListReply = (_) => errorReply(code);
          final result = await refresh(dirOf(), songIds);
          expect(result.error, isNotNull, reason: '$code');
        }
        final firstPage = [for (int i = 0; i < 400; i++) 'album$i'];
        albumListReply = (offset) => offset == 0 ? listReplyOf(firstPage) : errorReply(70);
        final result = await refresh(dirOf(), ['album0-song', 'album399-song', 'gone-song']);
        expect(result.error, isNull);
        expect(result.removedIds, {'gone-song'});
      });

      test('a server with smaller pages than asked is read fully, one that ignores the offset is an error', () async {
        final albumIds = [for (int i = 0; i < 250; i++) 'album$i'];
        albumListReply = (offset) => listReplyOf(albumIds.skip(offset).take(100).toList());
        final capped = await refresh(dirOf(), ['album0-song', 'album249-song', 'gone-song']);
        expect(capped.error, isNull);
        expect(capped.removedIds, {'gone-song'});

        final fullPage = [for (int i = 0; i < 400; i++) 'album$i'];
        albumListReply = (_) => listReplyOf(fullPage);
        final ignored = await refresh(dirOf(), ['album0-song', 'gone-song']);
        expect(ignored.error, isNotNull);
      });
    });
  });
}

enum _FakeFtpFailure {
  noSuchFolder,
  transferAborted,
  serviceClosing,
  connectionDropped,
}

class _FakeFtpServer {
  static const _subfolders = {
    '/': ['keep', 'keep it'],
  };

  final ServerSocket _controlServer;
  Map<String, _FakeFtpFailure> failures = const {};

  _FakeFtpServer._(this._controlServer) {
    _controlServer.listen(_serve);
  }

  static Future<_FakeFtpServer> start() async {
    final controlServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeFtpServer._(controlServer);
  }

  int get port => _controlServer.port;

  Future<void> close() => _controlServer.close();

  Future<void> _serve(Socket control) async {
    void reply(String text) => control.write('$text\r\n');
    ServerSocket? dataServer;
    reply('220 ready');
    try {
      final lines = control.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        final command = line.splitFirst(' ');
        switch (command) {
          case 'USER':
            reply('331 password');
          case 'PASS':
            reply('230 logged in');
          case 'FEAT':
            reply('211-Features\r\n MLST\r\n UTF8\r\n211 End');
          case 'PASV':
            final server = dataServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
            final dataPort = server.port;
            reply('227 Entering Passive Mode (127,0,0,1,${dataPort ~/ 256},${dataPort % 256})');
          case 'MLSD':
            final server = dataServer!;
            final folder = line.substring('MLSD '.length);
            switch (failures[folder]) {
              case _FakeFtpFailure.noSuchFolder:
                reply('550 not found');
              case _FakeFtpFailure.serviceClosing:
                reply('421 closing');
              case _FakeFtpFailure.connectionDropped:
                control.destroy();
              case _FakeFtpFailure.transferAborted:
                reply('150 opening');
                final data = await server.first;
                await data.close();
                reply('426 aborted');
              case null:
                reply('150 opening');
                final data = await server.first;
                final names = _subfolders[folder] ?? const <String>[];
                for (final name in names) {
                  data.write('type=dir;modify=20200101000000; $name\r\n');
                }
                await data.flush();
                await data.close();
                reply('226 done');
            }
            await server.close();
          default:
            reply('200 ok');
        }
      }
    } catch (_) {
    } finally {
      await dataServer?.close();
      control.destroy();
    }
  }
}
