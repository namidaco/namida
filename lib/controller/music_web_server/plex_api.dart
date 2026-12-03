// by claude
part of 'music_web_server_base.dart';

class _PlexApi {
  static const _kProduct = 'Namida';
  static const _kPageSize = 400;

  static const kTokenHeader = 'X-Plex-Token';
  static const _kClientIdHeader = 'X-Plex-Client-Identifier';

  final Dio dio;

  _PlexApi(String baseUrl, {String? token})
    : dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
          headers: {
            Headers.acceptHeader: Headers.jsonContentType,
            kTokenHeader: ?token,
          },
        ),
      );

  static Future<String>? _clientIdFuture;
  static Future<String> getClientId() => _clientIdFuture ??= _computeClientId();

  /// plex.tv only gets a hash of the device id.
  static Future<String> _computeClientId() async {
    final deviceId = await NamidaDeviceInfo.fetchDeviceId() ?? '';
    final bytes = utf8.encode('$_kProduct-${deviceId.trim()}');
    final digest = sha1.convert(bytes);
    return digest.toString();
  }

  Future<void> _ensureClientHeaders() async {
    final headers = dio.options.headers;
    if (headers.containsKey(_kClientIdHeader)) return;
    headers[_kClientIdHeader] = await getClientId();
    headers['X-Plex-Product'] = _kProduct;
    headers['X-Plex-Version'] = VersionWrapper.current?.name ?? '1.0.0';
    headers['X-Plex-Platform'] = Platform.operatingSystem;
    headers['X-Plex-Device-Name'] = _kProduct;
  }

  Future<T?> get<T>(String path, {Map<String, dynamic>? queryParameters, ResponseType? responseType}) async {
    await _ensureClientHeaders();
    final res = await dio.get<T>(
      path,
      queryParameters: queryParameters,
      options: Options(responseType: responseType),
    );
    return res.data;
  }

  Future<T?> post<T>(String path, {Map<String, dynamic>? queryParameters}) async {
    await _ensureClientHeaders();
    final res = await dio.post<T>(path, queryParameters: queryParameters);
    return res.data;
  }

  Future<void> put(String path, {Map<String, dynamic>? queryParameters}) async {
    await _ensureClientHeaders();
    await dio.put<void>(path, queryParameters: queryParameters);
  }

  Future<Map<String, dynamic>> getContainer(String path, {Map<String, dynamic>? queryParameters}) async {
    final data = await get<Map<String, dynamic>>(path, queryParameters: queryParameters);
    return data?['MediaContainer'] as Map<String, dynamic>? ?? const {};
  }

  Future<int?> getTotalSize(String path, {Map<String, dynamic>? queryParameters}) async {
    final container = await getContainer(
      path,
      queryParameters: {
        ...?queryParameters,
        'X-Plex-Container-Start': 0,
        'X-Plex-Container-Size': 0,
      },
    );
    return _PlexItem._intOf(container['totalSize']);
  }

  /// a page can be shorter than asked before the last one, the server drops tracks whose file it couldn't read.
  Stream<_PlexItem> getAllItems(String path, {Map<String, dynamic>? queryParameters}) {
    return _fetchAllPages(
      pageSize: _kPageSize,
      fetchPage: (offset) => _getPage(path, offset, queryParameters),
      idOf: (item) => item.playlistItemId ?? item.ratingKey,
    );
  }

  Future<_ServerPage<_PlexItem>> _getPage(String path, int offset, Map<String, dynamic>? queryParameters) async {
    final pageQuery = {
      ...?queryParameters,
      'X-Plex-Container-Start': offset,
      'X-Plex-Container-Size': _kPageSize,
    };
    final container = await _retryOnceIfDisconnected(() => getContainer(path, queryParameters: pageQuery));
    final itemsJson = container['Metadata'] as List<dynamic>? ?? const [];
    final items = itemsJson.map((e) => _PlexItem.fromJson(e as Map<String, dynamic>)).toFixedList();
    final totalSize = _PlexItem._intOf(container['totalSize']);
    return (items: items, total: totalSize);
  }

  Future<_PlexItem?> getItem(String ratingKey) async {
    final container = await getContainer('/library/metadata/$ratingKey');
    final items = container['Metadata'] as List<dynamic>?;
    final itemJson = items?.firstOrNull as Map<String, dynamic>?;
    return itemJson == null ? null : _PlexItem.fromJson(itemJson);
  }

  void dispose() => dio.close(force: true);
}

class _PlexStream {
  static const kTypeAudio = 2;
  static const kTypeLyrics = 4;

  final int? type;
  final String? key;
  final bool isTimed;
  final String? languageCode;
  final int? samplingRate;
  final int? bitDepth;
  final double? gain;
  final double? albumGain;
  final double? peak;
  final double? albumPeak;

  const _PlexStream({
    this.type,
    this.key,
    this.isTimed = false,
    this.languageCode,
    this.samplingRate,
    this.bitDepth,
    this.gain,
    this.albumGain,
    this.peak,
    this.albumPeak,
  });

  factory _PlexStream.fromJson(Map<String, dynamic> j) {
    final timed = j['timed'];
    return _PlexStream(
      type: _PlexItem._intOf(j['streamType']),
      key: j['key'] as String?,
      isTimed: timed == true || timed == 1 || timed == '1' || j['format'] == 'lrc',
      languageCode: j['languageCode'] as String?,
      samplingRate: _PlexItem._intOf(j['samplingRate']),
      bitDepth: _PlexItem._intOf(j['bitDepth']),
      gain: _PlexItem._doubleOf(j['gain']),
      albumGain: _PlexItem._doubleOf(j['albumGain']),
      peak: _PlexItem._doubleOf(j['peak']),
      albumPeak: _PlexItem._doubleOf(j['albumPeak']),
    );
  }
}

class _PlexPart {
  final String? key;
  final String? file;
  final int? size;
  final String? container;
  final bool hasThumbnail;
  final List<_PlexStream> streams;

  const _PlexPart({
    this.key,
    this.file,
    this.size,
    this.container,
    this.hasThumbnail = false,
    this.streams = const [],
  });

  factory _PlexPart.fromJson(Map<String, dynamic> j) => _PlexPart(
    key: j['key'] as String?,
    file: j['file'] as String?,
    size: _PlexItem._intOf(j['size']),
    container: j['container'] as String?,
    hasThumbnail: _PlexItem._intOf(j['hasThumbnail']) == 1,
    streams: (j['Stream'] as List<dynamic>?)?.map((e) => _PlexStream.fromJson(e as Map<String, dynamic>)).toFixedList() ?? const [],
  );

  _PlexStream? findStream(int type) => streams.firstWhereEff((s) => s.type == type);

  /// the file's modified date, `/library/parts/{id}/{modified}/file.ext`.
  int? modifiedMS() {
    final segments = key?.split('/');
    if (segments == null || segments.length < 5) return null;
    final modifiedSeconds = int.tryParse(segments[4]);
    return modifiedSeconds == null ? null : modifiedSeconds * 1000;
  }
}

/// a track, an album or a playlist.
class _PlexItem {
  static const kTypeTrack = 'track';
  static const _kMusicBrainzGuidPrefix = 'mbid://';

  final String? ratingKey;
  final int? playlistItemId; // -- a track can be in a playlist more than once
  final String? type;
  final String? title;
  final String? titleSort;
  final String? originalTitle; // track artist
  final String? parentRatingKey; // album
  final String? parentTitle;
  final String? grandparentTitle; // album artist
  final String? grandparentGuid;
  final String? summary;
  final String? studio;
  final String? originallyAvailableAt;
  final String? thumb;
  final String? parentThumb;
  final String? composite;
  final int? index; // track number
  final int? parentIndex; // disc number
  final int? year;
  final int? durationMS;
  final int? addedAt; // seconds
  final int? updatedAt; // seconds
  final double? userRating; // out of 10
  final bool isSmart;
  final List<String> genres;
  final List<String> styles;
  final List<String> moods;
  final int? bitrate;
  final int? audioChannels;
  final String? container;
  final _PlexPart? part;

  const _PlexItem({
    this.ratingKey,
    this.playlistItemId,
    this.type,
    this.title,
    this.titleSort,
    this.originalTitle,
    this.parentRatingKey,
    this.parentTitle,
    this.grandparentTitle,
    this.grandparentGuid,
    this.summary,
    this.studio,
    this.originallyAvailableAt,
    this.thumb,
    this.parentThumb,
    this.composite,
    this.index,
    this.parentIndex,
    this.year,
    this.durationMS,
    this.addedAt,
    this.updatedAt,
    this.userRating,
    this.isSmart = false,
    this.genres = const [],
    this.styles = const [],
    this.moods = const [],
    this.bitrate,
    this.audioChannels,
    this.container,
    this.part,
  });

  factory _PlexItem.fromJson(Map<String, dynamic> j) {
    final mediaList = j['Media'] as List<dynamic>?;
    final media = mediaList?.firstOrNull as Map<String, dynamic>?;
    final partsList = media?['Part'] as List<dynamic>?;
    final partJson = partsList?.firstOrNull as Map<String, dynamic>?;
    return _PlexItem(
      ratingKey: j['ratingKey'] as String?,
      playlistItemId: _intOf(j['playlistItemID']),
      type: j['type'] as String?,
      title: j['title'] as String?,
      titleSort: j['titleSort'] as String?,
      originalTitle: j['originalTitle'] as String?,
      parentRatingKey: j['parentRatingKey'] as String?,
      parentTitle: j['parentTitle'] as String?,
      grandparentTitle: j['grandparentTitle'] as String?,
      grandparentGuid: j['grandparentGuid'] as String?,
      summary: j['summary'] as String?,
      studio: j['studio'] as String?,
      originallyAvailableAt: j['originallyAvailableAt'] as String?,
      thumb: j['thumb'] as String?,
      parentThumb: j['parentThumb'] as String?,
      composite: j['composite'] as String?,
      index: _intOf(j['index']),
      parentIndex: _intOf(j['parentIndex']),
      year: _intOf(j['year'] ?? j['parentYear']),
      durationMS: _intOf(j['duration']),
      addedAt: _intOf(j['addedAt']),
      updatedAt: _intOf(j['updatedAt']),
      userRating: _doubleOf(j['userRating']),
      isSmart: j['smart'] == true,
      genres: _tagsOf(j, 'Genre'),
      styles: _tagsOf(j, 'Style'),
      moods: _tagsOf(j, 'Mood'),
      bitrate: _intOf(media?['bitrate']),
      audioChannels: _intOf(media?['audioChannels']),
      container: media?['container'] as String?,
      part: partJson == null ? null : _PlexPart.fromJson(partJson),
    );
  }

  String? musicBrainzAlbumArtistId() {
    final guid = grandparentGuid;
    if (guid == null || !guid.startsWith(_kMusicBrainzGuidPrefix)) return null;
    return guid.substring(_kMusicBrainzGuidPrefix.length);
  }

  static List<String> _tagsOf(Map<String, dynamic> j, String key) {
    final tags = j[key] as List<dynamic>?;
    if (tags == null) return const [];
    return tags.map((e) => (e as Map<String, dynamic>)['tag'] as String?).nonNulls.toFixedList();
  }

  /// the same field comes as a number or a text depending on the endpoint.
  static int? _intOf(Object? value) => switch (value) {
    int() => value,
    num() => value.toInt(),
    String() => int.tryParse(value),
    bool() => value ? 1 : 0,
    _ => null,
  };

  static double? _doubleOf(Object? value) => switch (value) {
    num() => value.toDouble(),
    String() => double.tryParse(value),
    _ => null,
  };
}
