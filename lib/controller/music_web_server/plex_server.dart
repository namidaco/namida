// by claude
part of 'music_web_server_base.dart';

class _PlexServer extends MusicWebServer {
  static const _kMusicSectionType = 'artist';
  static const _kAlbumsType = 9;
  static const _kTracksType = 10;
  static const _kLibraryIdentifier = 'com.plexapp.plugins.library';

  static const _tracksQuery = {
    'type': _kTracksType,
    'includeOptionalElements': 'Stream',
  };

  final _PlexApi _api;
  final String _baseUrl;
  final String? _libraryId;
  final Map<String, String> _authHeaders;

  _PlexServer._(
    super.authDetails,
    this._api,
    this._baseUrl,
    this._libraryId,
    this._authHeaders,
  );

  factory _PlexServer.init(MusicWebServerAuthDetails authDetails) {
    final source = authDetails.dir.sourceRaw;
    final uriClean = DirectoryIndexServer.parseWithoutLibraryIdAndClean(source);
    final baseUrl = uriClean.endsWith('/') ? uriClean.substring(0, uriClean.length - 1) : uriClean;
    final libraryId = Uri.parse(source).queryParameters['_libraryId'];
    final token = authDetails.auth.toBasicAuthModel().password;
    return _PlexServer._(
      authDetails,
      _PlexApi(baseUrl, token: token),
      baseUrl,
      libraryId,
      {_PlexApi.kTokenHeader: token},
    );
  }

  @override
  void dispose() => _api.dispose();

  static Future<String?> _fetchMachineId(_PlexApi api) async {
    final identity = await api.getContainer('/identity');
    return identity['machineIdentifier'] as String?;
  }

  static MusicWebServerError _toServerError(DioException e) {
    final message = e.response?.statusMessage ?? e.message ?? e.error?.toString() ?? 'Unknown error';
    return MusicWebServerError(
      code: e.response?.statusCode ?? -1,
      message: message,
    );
  }

  static const _kServerIdLength = 8;
  Future<String>? _serverIdFuture;

  /// item keys are small numbers that repeat on every server, artworks and cached files need them unique.
  Future<String> _getServerId() => _serverIdFuture ??= _fetchServerId();

  Future<String> _fetchServerId() async {
    try {
      final machineId = await _fetchMachineId(_api);
      return machineId!.substring(0, _kServerIdLength);
    } catch (_) {
      _serverIdFuture = null;
      rethrow;
    }
  }

  static String _itemIdOf(String serverId, _PlexItem item) => '$serverId/${item.ratingKey}';

  static String _ratingKeyOf(String id) => id.substring(id.lastIndexOf('/') + 1);

  /// the dir loses its auth when the server rejects the token, so it's asked for again.
  bool _checkAuthError(DioException e) {
    final isAuthError = e.response?.statusCode == 401;
    final dir = authDetails.dir;
    if (isAuthError && dir is DirectoryIndexServer) MusicWebServerAuthDetails.manager.deleteFromDb(dir);
    return isAuthError;
  }

  @override
  Future<MusicWebServerError?> ping() async {
    try {
      await _api.getContainer('/library/sections');
      return null;
    } on DioException catch (e) {
      return _toServerError(e);
    }
  }

  Future<Iterable<Map<String, dynamic>>> _fetchMusicSections() async {
    final container = await _api.getContainer('/library/sections');
    final sections = container['Directory'] as List<dynamic>? ?? const [];
    return sections.cast<Map<String, dynamic>>().where((e) => e['type'] == _kMusicSectionType);
  }

  Future<List<String>> _fetchIndexedSectionsIds() async {
    final libraryId = _libraryId;
    if (libraryId != null) return [libraryId];
    final sections = await _fetchMusicSections();
    return sections.map((e) => e['key'] as String).toFixedList();
  }

  @override
  Future<Set<ServerShareWrapper>?> getAvailableShares() async {
    final sections = await _fetchMusicSections();
    return sections.map(ServerShareWrapper.fromPlexJson).toSet();
  }

  static String _sectionPath(String sectionId) => '/library/sections/$sectionId/all';

  @override
  Future<int?> prepareTracksCount() async {
    final sectionsIds = await _fetchIndexedSectionsIds();
    final countsFutures = sectionsIds.map((id) => _api.getTotalSize(_sectionPath(id), queryParameters: {'type': _kTracksType}));
    final counts = await Future.wait(countsFutures);
    return counts.nonNulls.fold<int>(0, (total, count) => total + count);
  }

  @override
  Future<void> fetchAllMusicAndProcess(Map<String, int> serverTracksInLibrary, void Function(TrackExtended trExt) callback, {required bool forceReIndex}) async {
    final server = authDetails.dir.toDbKey();
    final serverUriParsed = Uri.parse(server);
    final splitConfig = SplitArtistGenreConfigsWrapper.settings();
    // -- a refresh keeps lyrics fetched before
    final indexedTracks = forceReIndex ? null : Indexer.inst.allTracksMappedByPath;

    try {
      final serverId = await _getServerId();
      final sectionsIds = await _fetchIndexedSectionsIds();
      for (final sectionId in sectionsIds) {
        final sectionPath = _sectionPath(sectionId);
        final albumsByKey = await _fetchAlbumsByKey(sectionPath);
        final tracks = _api.getAllItems(sectionPath, queryParameters: _tracksQuery);
        await for (final item in tracks) {
          final id = _itemIdOf(serverId, item);
          final path = _serverTrackPath(serverUriParsed, id);
          final trExt = _itemToTrackExtended(
            item,
            album: albumsByKey[item.parentRatingKey],
            id: id,
            path: path,
            lyrics: indexedTracks?[path]?.lyrics ?? '',
            splitConfig: splitConfig,
            server: server,
          );
          callback(trExt);
        }
      }
    } on DioException catch (e) {
      if (!_checkAuthError(e)) rethrow;
    }
  }

  /// genres, label and release date are only on albums.
  Future<Map<String, _PlexItem>> _fetchAlbumsByKey(String sectionPath) async {
    final albumsByKey = <String, _PlexItem>{};
    final albums = _api.getAllItems(sectionPath, queryParameters: {'type': _kAlbumsType});
    await for (final album in albums) {
      final albumKey = album.ratingKey;
      if (albumKey != null) albumsByKey[albumKey] = album;
    }
    return albumsByKey;
  }

  @override
  Future<List<WebServerPlaylist>?> fetchPlaylists({required int? Function(String remoteId) knownChangedMS}) {
    final splitConfig = SplitArtistGenreConfigsWrapper.settings();
    return _fetchPlaylists(splitConfig, knownChangedMS: knownChangedMS);
  }

  Future<List<WebServerPlaylist>?> _fetchPlaylists(
    SplitArtistGenreConfigsWrapper splitConfig, {
    required int? Function(String remoteId) knownChangedMS,
  }) async {
    final server = authDetails.dir.toDbKey();
    final serverUriParsed = Uri.parse(server);

    final playlists = <WebServerPlaylist>[];
    try {
      final serverId = await _getServerId();
      final playlistsItems = _api.getAllItems('/playlists', queryParameters: {'playlistType': 'audio'});
      await for (final playlistItem in playlistsItems) {
        final playlistKey = playlistItem.ratingKey;
        if (playlistKey == null) continue;

        final addedAt = playlistItem.addedAt;
        final updatedAt = playlistItem.updatedAt;
        // -- tracks of smart ones change on their own
        final changedMS = playlistItem.isSmart || updatedAt == null ? null : updatedAt * 1000;
        final isUnchanged = changedMS != null && changedMS == knownChangedMS(playlistKey);
        final items = isUnchanged ? null : await _fetchPlaylistItems(playlistKey);
        final tracks = items?.map(
          (item) {
            final id = _itemIdOf(serverId, item);
            return _itemToTrackExtended(
              item,
              album: null,
              id: id,
              path: _serverTrackPath(serverUriParsed, id),
              lyrics: '',
              splitConfig: splitConfig,
              server: server,
            );
          },
        );
        playlists.add(
          WebServerPlaylist(
            id: playlistKey,
            name: playlistItem.title ?? '',
            comment: playlistItem.summary,
            createdMS: addedAt == null ? null : addedAt * 1000,
            changedMS: changedMS,
            coverArtId: playlistItem.composite,
            tracks: tracks,
          ),
        );
      }
    } on DioException catch (e) {
      _checkAuthError(e);
      return null;
    }
    return playlists;
  }

  Future<List<_PlexItem>?> _fetchPlaylistItems(String playlistKey) async {
    try {
      final items = _api.getAllItems('/playlists/$playlistKey/items');
      return await items.where((item) => item.type == _PlexItem.kTypeTrack).toList();
    } on DioException catch (_) {
      return null;
    }
  }

  @override
  Future<WebStreamUriDetails?> getStreamUrl(String id, {void Function(File cachedFile)? onFetchedIfLocal}) async {
    final ratingKey = _ratingKeyOf(id);
    final item = await _api.getItem(ratingKey);
    return _streamDetailsOf(item);
  }

  /// auth goes in the headers, the stream cache saves the url.
  WebStreamUriDetails? _streamDetailsOf(_PlexItem? item) {
    final partKey = item?.part?.key;
    if (partKey == null) return null;
    final uri = Uri.parse('$_baseUrl$partKey');
    return WebStreamUriDetails.fromUri(uri, headers: _authHeaders);
  }

  @override
  Future<Uint8List?> getImage(String id) async {
    try {
      final isImagePath = id.startsWith('/');
      if (isImagePath) return await _fetchImage(id);

      final ratingKey = _ratingKeyOf(id);
      final item = await _api.getItem(ratingKey);
      final imagePath = item?.thumb ?? item?.parentThumb;
      if (imagePath != null) return await _fetchImage(imagePath);
      return await _extractEmbeddedImage(item);
    } on DioException catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _fetchImage(String imagePath) => _api.get<Uint8List>(imagePath, responseType: ResponseType.bytes);

  /// plex knows about the file's artwork but doesn't serve it for albums it couldn't match.
  Future<Uint8List?> _extractEmbeddedImage(_PlexItem? item) async {
    if (item?.part?.hasThumbnail != true) return null;
    final streamDetails = _streamDetailsOf(item);
    if (streamDetails == null) return null;
    final artwork = await NamidaTaggerController.inst.extractArtwork(
      trackPath: streamDetails.uri.toString(),
      isVideo: false,
      httpHeaders: _authHeaders,
    );
    return artwork?.bytes;
  }

  @override
  Future<String?> _fetchLyricsOnPlay(String id) async {
    try {
      final ratingKey = _ratingKeyOf(id);
      final item = await _api.getItem(ratingKey);
      final streams = item?.part?.streams;
      if (streams == null) return null;
      final lyricsStreams = streams.where((s) => s.type == _PlexStream.kTypeLyrics);
      final lyricsStream = lyricsStreams.firstWhereEff((s) => s.isTimed) ?? lyricsStreams.firstOrNull;
      final lyricsPath = lyricsStream?.key;
      if (lyricsPath == null) return '';
      final content = await _api.get<String>(lyricsPath, responseType: ResponseType.plain);
      return content == null ? null : _lyricsContentToText(content);
    } catch (_) {
      return null;
    }
  }

  /// the raw file for local lyrics, json for online ones.
  static String _lyricsContentToText(String content) {
    if (!content.startsWith('{')) return content;
    final data = jsonDecode(content) as Map<String, dynamic>;
    final container = data['MediaContainer'] as Map<String, dynamic>?;
    final lyricsList = container?['Lyrics'] as List<dynamic>?;
    final lyrics = lyricsList?.firstOrNull as Map<String, dynamic>?;
    final lines = lyrics?['Line'] as List<dynamic>? ?? const [];
    final writer = _ServerLyricsWriter(offsetMS: null);
    for (final e in lines) {
      final line = e as Map<String, dynamic>;
      final spans = line['Span'] as List<dynamic>? ?? const [];
      final text = spans.map((span) => (span as Map<String, dynamic>)['text'] as String? ?? '').join();
      final startMS = _PlexItem._intOf(line['startOffset']);
      writer.writeLine(startMS, text);
    }
    return writer.toText();
  }

  /// plex takes one play per request, a bigger batch could count some twice when it fails midway.
  @override
  int get _listensBatchSize => 1;

  /// plex doesn't take the listen's date.
  @override
  Future<_ListensReportResult> _reportListens(List<_ServerListen> listens) async {
    try {
      for (final listen in listens) {
        await _api.put(
          '/:/scrobble',
          queryParameters: {
            'identifier': _kLibraryIdentifier,
            'key': _ratingKeyOf(listen.id),
          },
        );
      }
      return _ListensReportResult.sent;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      return _ListensReportResult.fromStatusCode(statusCode);
    }
  }

  /// [album] is null for playlist tracks.
  static TrackExtended _itemToTrackExtended(
    _PlexItem item, {
    required _PlexItem? album,
    required String id,
    required String path,
    required String lyrics,
    required SplitArtistGenreConfigsWrapper splitConfig,
    required String server,
  }) {
    final part = item.part;
    final remotePath = part?.file;
    final serverFolder = remotePath == null ? null : _serverFolderOf(remotePath);
    final filename = remotePath == null ? null : _splitRemotePath(remotePath).lastOrNull;
    final title = item.title?.nullifyEmpty() ?? filename?.getFilenameWOExt ?? '';

    final albumArtist = item.grandparentTitle ?? '';
    final originalArtist = item.originalTitle ?? albumArtist;
    final genres = item.genres.isEmpty ? album?.genres ?? const [] : item.genres;
    final styles = item.styles.isEmpty ? album?.styles ?? const [] : item.styles;
    final moods = item.moods.isEmpty ? album?.moods ?? const [] : item.moods;
    final multiValues = FTagsMultiValues.orNull(
      genres: FTagsMultiValues.valuesOrNull(genres),
      styles: FTagsMultiValues.valuesOrNull(styles),
      moods: FTagsMultiValues.valuesOrNull(moods),
    );

    final year = item.year ?? album?.year ?? 0;
    final yearFallbackText = year == 0 ? '' : year.toString();
    final yearText = _releaseDateTextOf(album, year) ?? yearFallbackText;

    final audioStream = part?.findStream(_PlexStream.kTypeAudio);
    final gainData = ReplayGainData.orNull(
      trackGain: audioStream?.gain,
      albumGain: audioStream?.albumGain,
      trackPeak: audioStream?.peak,
      albumPeak: audioStream?.albumPeak,
    );
    final sortInfo = FTagsSortInfo.orNull(
      title: item.titleSort,
      album: album?.titleSort,
    );
    final addedAtMS = (item.addedAt ?? 0) * 1000;
    final rating = (item.userRating ?? 0) / 10.0;

    return TrackExtended.derive(
      splitConfig: splitConfig,
      mbAlbumId: '',
      mbAlbumArtistId: item.musicBrainzAlbumArtistId() ?? '',
      title: title,
      originalArtist: originalArtist,
      originalAlbum: item.parentTitle ?? '',
      albumArtist: albumArtist,
      originalGenre: genres.join(FTagsMultiValues.kJoiner),
      originalStyle: styles.join(FTagsMultiValues.kJoiner),
      originalMood: moods.join(FTagsMultiValues.kJoiner),
      composer: '',
      trackNo: item.index ?? 0,
      trackTo: 0,
      durationMS: item.durationMS ?? 0,
      chapters: null,
      year: year,
      yearText: yearText,
      size: part?.size ?? 0,
      dateAdded: addedAtMS,
      dateModified: part?.modifiedMS() ?? addedAtMS,
      path: path,
      comment: item.summary ?? '',
      description: '',
      synopsis: '',
      bitrate: item.bitrate ?? 0,
      sampleRate: audioStream?.samplingRate ?? 0,
      bits: audioStream?.bitDepth ?? 0,
      isLossless: null,
      format: item.container ?? part?.container ?? '',
      channels: _channelsText(item.audioChannels),
      discNo: item.parentIndex ?? 0,
      discTo: 0,
      discSubtitle: null,
      language: audioStream?.languageCode ?? '',
      lyrics: lyrics,
      label: album?.studio ?? '',
      releaseType: '',
      bpm: null,
      musicalKey: '',
      explicitStatus: null,
      rating: rating,
      originalTags: null,
      gainData: gainData,
      sortInfo: sortInfo,
      multiValues: multiValues,
      extraTags: null,
      hashKey: id.replaceAll('/', '_'),
      isVideo: false,
      server: server,
      serverFolder: serverFolder,
      serverVideos: null,
      hasNoEmbeddedArtwork: false,
    );
  }

  static const _kYearOnlyDateSuffix = '-01-01';

  /// the album's release date, only when it's the track's year. plex writes albums with just a year as its first day.
  static String? _releaseDateTextOf(_PlexItem? album, int year) {
    final date = album?.originallyAvailableAt;
    if (date == null || date.endsWith(_kYearOnlyDateSuffix)) return null;
    return date.startsWith('$year-') ? date : null;
  }
}

@visibleForTesting
TrackExtended debugPlexItemToTrack(
  Map<String, dynamic> itemJson, {
  Map<String, dynamic>? albumJson,
  required SplitArtistGenreConfigsWrapper splitConfig,
  required String server,
}) {
  final item = _PlexItem.fromJson(itemJson);
  final serverUriParsed = Uri.parse(server);
  final id = _PlexServer._itemIdOf('15fa7128', item);
  return _PlexServer._itemToTrackExtended(
    item,
    album: albumJson == null ? null : _PlexItem.fromJson(albumJson),
    id: id,
    path: _serverTrackPath(serverUriParsed, id),
    lyrics: '',
    splitConfig: splitConfig,
    server: server,
  );
}

@visibleForTesting
Future<List<String?>> debugPlexItemKeys(String baseUrl) {
  final items = _PlexApi(baseUrl).getAllItems(_PlexServer._sectionPath('1'), queryParameters: _PlexServer._tracksQuery);
  return items.map((item) => item.ratingKey).toList();
}

@visibleForTesting
Future<List<WebServerPlaylist>?> debugPlexPlaylists(
  MusicWebServer server, {
  required SplitArtistGenreConfigsWrapper splitConfig,
  required int? Function(String remoteId) knownChangedMS,
}) {
  final plexServer = server as _PlexServer;
  return plexServer._fetchPlaylists(splitConfig, knownChangedMS: knownChangedMS);
}

@visibleForTesting
String debugPlexLyricsToText(String content) => _PlexServer._lyricsContentToText(content);
