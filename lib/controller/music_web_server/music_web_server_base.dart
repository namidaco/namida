// ignore_for_file: implementation_imports

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
// ignore: depend_on_referenced_packages
import 'package:dio/dio.dart';
import 'package:lrc/lrc.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:opensubsonic_api/opensubsonic_api.dart';
import 'package:path/path.dart' as p;
import 'package:smb_connect/smb_connect.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;
import 'package:webdav_client/webdav_client.dart' as webdav;

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/replay_gain_data.dart';
import 'package:namida/class/search_matcher.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/version_wrapper.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/directory_index.dart';
import 'package:namida/controller/ffmpeg_controller.dart';
import 'package:namida/controller/files_download_manager.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/lyrics_search_utils/lrc_search_utils_selectable.dart';
import 'package:namida/controller/music_web_server/server_auth_model.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/notification_controller.dart';
import 'package:namida/controller/platform/namida_storage/namida_storage.dart';
import 'package:namida/controller/platform/tags_extractor/tags_extractor.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/settings_search_controller.dart';
import 'package:namida/controller/tagger_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/settings/indexer_settings.dart';

part 'file_transfer_server.dart';
part 'ftp_client.dart';
part 'ftp_server.dart';
part 'jellyfin_api.dart';
part 'jellyfin_server.dart';
part 'local_range_proxy.dart';
part 'plex_api.dart';
part 'plex_server.dart';
part 'plex_sign_in.dart';
part 'saf_server.dart';
part 'server_cache_controller.dart';
part 'server_playback_reporter.dart';
part 'sftp_server.dart';
part 'smb_server.dart';
part 'subsonic_web_server.dart';
part 'webdav_server.dart';

abstract class MusicWebServer {
  final MusicWebServerAuthDetails authDetails;
  const MusicWebServer(this.authDetails);

  static MusicWebServer? getServerForDir(DirectoryIndex dir) {
    return _MusicWebServerAuthManager.getServerForDir(dir);
  }

  Future<MusicWebServerError?> ping();
  Future<Set<ServerShareWrapper>?> getAvailableShares() async => null;

  /// null when unknown before fetching, what it fetches is reused by the next [fetchAllMusicAndProcess].
  Future<int?> prepareTracksCount() async => null;
  Future<void> fetchAllMusicAndProcess(Map<String, int> serverTracksInLibrary, void Function(TrackExtended trExt) callback, {required bool forceReIndex});

  /// Supply [knownChangedMS] to allow skipping fetching playlist again if didn't change
  Future<List<WebServerPlaylist>?> fetchPlaylists({required int? Function(String remoteId) knownChangedMS}) async => null;
  FutureOr<WebStreamUriDetails?> getStreamUrl(String id, {void Function(File cachedFile)? onFetchedIfLocal});
  Future<Uint8List?> getImage(String id);

  /// for servers that can't give lyrics while indexing. '' when the track has none, null when unsupported or failed.
  Future<String?> _fetchLyricsOnPlay(String id) async => null;

  Future<void> _reportPlayback(String id, _PlaybackReport report, int positionMS, double speed) async {}
  Duration? get _playbackProgressInterval => null;
  Future<_ListensReportResult> _reportListens(List<_ServerListen> listens) async => _ListensReportResult.rejected;
  int get _listensBatchSize => 50;

  /// the original file, never transcoded.
  Future<_ServerFileSource?> _getOriginalFileSource(String id) async {
    final details = await getStreamUrl(id);
    return details == null ? null : _ServerFileSourceUrl(details);
  }

  void _removeLogin() {
    final dir = authDetails.dir;
    if (dir is DirectoryIndexServer) MusicWebServerAuthDetails.manager.deleteFromDb(dir);
  }

  void dispose();

  static FutureOr<WebStreamUriDetails?> baseUrlToActualUrl(
    String baseUrl, {
    Uri? uri,
    void Function(File cachedFile)? onFetchedIfLocal,
  }) {
    return _executeIfHasServer(
      baseUrl,
      (s, id) => s.getStreamUrl(id, onFetchedIfLocal: onFetchedIfLocal),
      (s, dir) {
        try {
          return WebStreamUriDetails.fromUri(Uri.file(baseUrl));
        } catch (_) {}
        if (s == null) {
          final availableServersTexts = <String>[];
          for (final e in _MusicWebServerAuthManager._cachedServers.entries) {
            availableServersTexts.add('${e.key}: ${e.value.runtimeType}');
          }
          final requiredServer = '$dir';
          throw Exception('No server found for this item: $baseUrl\n\nRequired Server:\n$requiredServer\n\nAvailable Servers:\n${availableServersTexts.join('\n')}');
        }
        return null;
      },
      uri: uri,
    );
  }

  static Future<Uint8List?>? baseUrlToImage(String baseUrl) {
    return _executeIfHasServer(
      baseUrl,
      (s, id) => s.getImage(id),
      (_, _) => null,
    );
  }

  static Future<String?>? baseUrlToLyrics(String baseUrl) {
    return _executeIfHasServer(
      baseUrl,
      (s, id) => s._fetchLyricsOnPlay(id),
      (_, _) => null,
    );
  }

  static DirectoryIndexType? baseUrlToType(String baseUrl) {
    final baseUri = Uri.parse(baseUrl);
    return DirectoryIndexType.values.getEnum(baseUri.queryParameters['namida_t']);
  }

  static String? baseUrlToId(String baseUrl) {
    final baseUri = Uri.parse(baseUrl);
    return baseUri.queryParameters['d'];
  }

  /// the last segment of the `d` path, or the whole id for servers with item ids.
  static String? baseUrlToFilename(String baseUrl) {
    final idParamIndex = baseUrl.lastIndexOf(_kIdParam);
    if (idParamIndex < 0) return null;
    final idStart = idParamIndex + _kIdParam.length;
    final nextParamIndex = baseUrl.indexOf('&', idStart);
    final idEnd = nextParamIndex < 0 ? baseUrl.length : nextParamIndex;
    final filenameStart = _encodedFilenameStart(baseUrl, idStart, idEnd);
    final filenameEncoded = baseUrl.substring(filenameStart, idEnd);
    return Uri.decodeQueryComponent(filenameEncoded);
  }

  static const _kIdParam = '&d=';

  /// after the last `/` or `\`, raw or percent encoded.
  static int _encodedFilenameStart(String url, int start, int end) {
    const slash = 0x2F;
    const backslash = 0x5C;
    const percent = 0x25;
    const two = 0x32;
    const five = 0x35;
    const lowerF = 0x66;
    const lowerC = 0x63;
    const lowerCaseBit = 0x20;
    for (int i = end - 1; i >= start; i--) {
      final c = url.codeUnitAt(i);
      if (c == slash || c == backslash) return i + 1;
      if (c == percent && i + 2 < end) {
        final firstHex = url.codeUnitAt(i + 1);
        final secondHexLower = url.codeUnitAt(i + 2) | lowerCaseBit;
        final isEncodedSlash = firstHex == two && secondHexLower == lowerF;
        final isEncodedBackslash = firstHex == five && secondHexLower == lowerC;
        if (isEncodedSlash || isEncodedBackslash) return i + 3;
      }
    }
    return start;
  }

  static T _executeIfHasServer<T>(String baseUrl, T Function(MusicWebServer s, String id) callback, T Function(MusicWebServer? s, DirectoryIndexServer dir) fallback, {Uri? uri}) {
    String? id;
    final dir = DirectoryIndexServer.parseFromEncodedUrlPath(
      baseUrl,
      uri: uri,
      parseIdCallback: (parsedId) => id = parsedId,
    );
    final server = dir.toWebServer();
    if (server != null && id != null) {
      return callback(server, id!);
    }
    return fallback(server, dir);
  }
}

/// the id goes in `d` instead of the path, the yt id matcher would catch it there.
String _serverTrackPath(Uri serverUriParsed, String id) {
  final uri = serverUriParsed.replace(
    queryParameters: {
      ...serverUriParsed.queryParameters,
      'd': id,
    },
  );
  return uri.toString();
}

final _remotePathSeparatorRegex = RegExp(r'[/\\]');

List<String> _splitRemotePath(String remotePath) => remotePath.split(_remotePathSeparatorRegex).where((s) => s.isNotEmpty).toFixedList();

/// [TrackExtended.serverFolder] of [remoteFilePath], relative to [baseSegments] when it's inside them.
String? _serverFolderOf(String remoteFilePath, {List<String> baseSegments = const []}) {
  final segments = _splitRemotePath(remoteFilePath);
  final dirEnd = segments.length - 1;
  final dirStart = _startsWithSegments(segments, baseSegments) ? baseSegments.length : 0;
  if (dirStart >= dirEnd) return null;
  return segments.getRange(dirStart, dirEnd).join('/');
}

String _channelsText(int? channels) => switch (channels) {
  null || 0 => '',
  1 => 'mono',
  2 => 'stereo',
  _ => channels.toString(),
};

List<String>? _namesOrNull(Iterable<String> names) => names.isEmpty ? null : names.toFixedList();

bool _startsWithSegments(List<String> segments, List<String> prefix) {
  if (prefix.length > segments.length) return false;
  for (int i = 0; i < prefix.length; i++) {
    if (segments[i] != prefix[i]) return false;
  }
  return true;
}

/// ios closes sockets while the app is in background.
Future<T> _retryOnceIfDisconnected<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on DioException catch (e) {
    if (e.response != null) rethrow;
    return request();
  }
}

/// reads a server list to the total of the first page, or to an empty page when the server sends no total.
/// with a total the offset moves by [pageSize] since pages can come shorter, without one it moves by the items received.
/// a page without a new id means the server ignores the offset. it throws then, callers treat a throw as not reaching the end.
/// without a total, a short page before it already had the whole list, so the list ends there.
Stream<T> _fetchAllPages<T>({
  required int pageSize,
  required Future<_ServerPage<T>> Function(int offset) fetchPage,
  required Object? Function(T item) idOf,
}) async* {
  int? total;
  final allIds = <Object>{};
  Set<Object> previousPageIds = const {};
  int previousPageLength = pageSize;
  int offset = 0;
  bool hasMore = true;
  while (hasMore) {
    final page = await fetchPage(offset);
    if (offset == 0) total = page.total;
    final items = page.items;
    // -- with a total the loop already ends, the previous page is enough to catch an ignored offset
    final pageIds = total == null ? allIds : <Object>{};
    bool hasNewId = false;
    for (final item in items) {
      final id = idOf(item);
      if (id != null && pageIds.add(id) && !previousPageIds.contains(id)) hasNewId = true;
    }
    if (items.isNotEmpty && !hasNewId) {
      final wasWholeListSent = total == null && previousPageLength < pageSize;
      if (wasWholeListSent) return;
      throw _ServerPagesException('page at offset $offset has no new items, the server ignores the offset');
    }
    for (final item in items) {
      yield item;
    }

    previousPageLength = items.length;
    if (total == null) {
      offset += items.length;
      hasMore = items.isNotEmpty;
    } else {
      offset += pageSize;
      hasMore = offset < total;
      previousPageIds = pageIds;
    }
  }
}

/// a temp copy that goes away once its reader is done.
Stream<List<int>> _readThenDelete(File file, int start, [int? end]) async* {
  try {
    yield* file.openRead(start, end);
  } finally {
    file.tryDeleting();
  }
}

extension _ServerEndpointUriExt on Uri {
  Uri buildEndpointUri(String endpointPath, Map<String, String> queryParameters) {
    final basePath = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    return replace(
      path: '$basePath$endpointPath',
      queryParameters: {
        ...this.queryParameters,
        ...queryParameters,
      },
    );
  }
}

@visibleForTesting
MusicWebServer? debugCreateServer(DirectoryIndexServer dir, String password) {
  final authDetails = MusicWebServerAuthDetails.create(
    dir: dir,
    password: password,
    share: null,
    subdir: null,
    legacyAuth: true,
  );
  return _MusicWebServerAuthManager._cachedServers[dir] = _MusicWebServerAuthManager._createServerOf(authDetails);
}

class BasicAuth {
  final String username;
  final String password;

  const BasicAuth({
    required this.username,
    required this.password,
  });
}

/// `http://host?_share=x&_subdir=y&_p=port`, the encoding of host based servers (smb, ftp, sftp).
class HostServerInfo {
  final String host;
  final String? share;
  final String? subdir;
  final String basePath;
  final int? port;

  const HostServerInfo({
    required this.host,
    required this.share,
    required this.subdir,
    required this.basePath,
    required this.port,
  });

  static String _normalizePathSegment(String? segment) {
    String normalized = (segment ?? '').trim();
    if (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    if (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  factory HostServerInfo.fromUrl(String url) {
    final uri = Uri.parse(url);
    final share = uri.queryParameters['_share'];
    final subdir = uri.queryParameters['_subdir'];
    final port = int.tryParse(uri.queryParameters['_p'] ?? '');

    final normalizedShare = _normalizePathSegment(share);
    final normalizedSubdir = _normalizePathSegment(subdir);

    final segments = [
      normalizedShare,
      normalizedSubdir,
    ].where((s) => s.isNotEmpty);

    final basePath = segments.isEmpty ? '/' : '/${segments.join('/')}';

    return HostServerInfo(
      host: uri.host,
      share: share,
      subdir: subdir,
      basePath: basePath,
      port: port,
    );
  }

  @override
  String toString() {
    return 'HostServerInfo(host: $host, share: $share, subdir: $subdir, basePath: $basePath, port: $port)';
  }
}

class _ServerDiffManager {
  final Uri serverUriParsed;
  final Map<String, int> existingLibraryMapSoonToBeRemoved;
  final void Function(TrackExtended trExt) onTrackUpdated;

  const _ServerDiffManager(
    this.serverUriParsed,
    this.existingLibraryMapSoonToBeRemoved,
    this.onTrackUpdated,
  );

  static const _millisecondsAllowance = 1000;

  bool checkCanSkipScanAndMarkExists(String serverPath, DateTime? remoteDateModified, {required String? serverFolder, required List<NamidaVideo>? serverVideos}) {
    final uri = serverUriParsed.replace(
      queryParameters: {
        ...serverUriParsed.queryParameters,
        'd': serverPath,
      },
    );
    final uriString = uri.toString();
    final canSkip = _checkCanSkipScan(uriString, remoteDateModified) && _canSkipForListingInfo(uriString, serverFolder, serverVideos);

    existingLibraryMapSoonToBeRemoved.remove(uriString); // mark exist

    return canSkip;
  }

  /// info that comes from the listing and not the file is filled without a rescan: [TrackExtended.serverFolder] for tracks indexed before it existed, and [TrackExtended.serverVideos].
  bool _canSkipForListingInfo(String fullPath, String? serverFolder, List<NamidaVideo>? serverVideos) {
    final trExt = Indexer.inst.allTracksMappedByPath[fullPath];
    if (trExt == null) return true;
    final storedServerFolder = trExt.serverFolder;
    final isSameServerFolder = storedServerFolder == serverFolder;
    if (!isSameServerFolder && (storedServerFolder != null || serverFolder == null)) return false;
    final isSameServerVideos = _isSameServerVideos(trExt.serverVideos, serverVideos);
    if (isSameServerFolder && isSameServerVideos) return true;
    final serverVideosOrNone = serverVideos ?? const <NamidaVideo>[];
    // -- same path keeps the artwork hash key
    final updatedTrExt = trExt.copyWith(path: fullPath, serverFolder: serverFolder, serverVideos: serverVideosOrNone, generatePathHash: false);
    onTrackUpdated(updatedTrExt);
    return true;
  }

  static bool _isSameServerVideos(List<NamidaVideo>? stored, List<NamidaVideo>? listed) {
    if (stored == null || listed == null) return stored == listed;
    if (stored.length != listed.length) return false;
    for (int i = 0; i < stored.length; i++) {
      final storedVideo = stored[i];
      final listedVideo = listed[i];
      if (storedVideo.path != listedVideo.path || storedVideo.sizeInBytes != listedVideo.sizeInBytes) return false;
    }
    return true;
  }

  /// a folder that couldn't be listed can't tell what was removed from it.
  void markFolderExists(String serverFolderPath) {
    final folderSegments = _splitRemotePath(serverFolderPath);
    existingLibraryMapSoonToBeRemoved.removeWhere((trackPath, _) {
      final serverPath = MusicWebServer.baseUrlToId(trackPath);
      return serverPath != null && _startsWithSegments(_splitRemotePath(serverPath), folderSegments);
    });
  }

  /// [markFolderExists] for servers whose ids aren't paths, by [TrackExtended.serverFolder]. the root is empty.
  void markNamedFolderExists(String serverFolder) {
    final folderSegments = _splitRemotePath(serverFolder);
    if (folderSegments.isEmpty) return existingLibraryMapSoonToBeRemoved.clear();
    existingLibraryMapSoonToBeRemoved.removeWhere((trackPath, _) {
      final trackFolder = Indexer.inst.allTracksMappedByPath[trackPath]?.serverFolder;
      // -- root or indexed before server folders, can't tell
      if (trackFolder == null) return true;
      return _startsWithSegments(_splitRemotePath(trackFolder), folderSegments);
    });
  }

  bool _checkCanSkipScan(String fullPath, DateTime? remoteDateModified) {
    final remoteModifiedMs = remoteDateModified?.millisecondsSinceEpoch;
    if (remoteModifiedMs != null && remoteModifiedMs >= 0) {
      final localModifiedMs = existingLibraryMapSoonToBeRemoved[fullPath];
      if (localModifiedMs != null) {
        if ((localModifiedMs - remoteModifiedMs).abs() <= _millisecondsAllowance) {
          // -- can skip rescanning this
          return true;
        }
      }
    }

    return false;
  }
}

@visibleForTesting
void debugMarkNamedFolderExists(Map<String, int> serverTracksInLibrary, String serverFolder) {
  final diffManager = _ServerDiffManager(Uri(), serverTracksInLibrary, (_) {});
  diffManager.markNamedFolderExists(serverFolder);
}

// by claude
/// one server folder's media files split into tracks and the videos named after them, see [SameNameVideosMatcher.matchFolder].
class _ServerFolderMedia<E> {
  final List<E> tracks;
  final Map<E, List<E>> _videosByTrack;

  const _ServerFolderMedia._(this.tracks, this._videosByTrack);

  /// a video named after no track is a track itself only when [includeVideos].
  factory _ServerFolderMedia.split(List<E> media, String Function(E entry) nameOf, {required bool includeVideos}) {
    final trackByVideo = SameNameVideosMatcher.matchFolder(media, nameOf, trackExtensions: NamidaFileExtensionsWrapper.audio);
    if (trackByVideo == null && includeVideos) return _ServerFolderMedia._(media, const {});

    final tracks = <E>[];
    final videosByTrack = <E, List<E>>{};
    for (final entry in media) {
      final track = trackByVideo?[entry];
      if (track != null) {
        videosByTrack.addForce(track, entry);
      } else if (includeVideos || !nameOf(entry).isVideo()) {
        tracks.add(entry);
      }
    }
    return _ServerFolderMedia._(tracks, videosByTrack);
  }

  List<NamidaVideo>? serverVideosOf(E track, NamidaVideo Function(E video) toServerVideo) {
    final videos = _videosByTrack[track];
    return videos?.map(toServerVideo).toFixedList();
  }

  static NamidaVideo buildServerVideo(Uri serverUriParsed, String id, {required int? size, required int? creationMS}) {
    return NamidaVideo(
      path: _serverTrackPath(serverUriParsed, id),
      height: 0,
      width: 0,
      sizeInBytes: size ?? 0,
      frameratePrecise: 0,
      creationTimeMS: creationMS ?? 0,
      durationMS: 0,
      bitrate: 0,
    );
  }
}

// by claude
class _ServerLyricsWriter {
  final _buffer = StringBuffer();

  _ServerLyricsWriter({required int? offsetMS}) {
    if (offsetMS != null && offsetMS != 0) _buffer.writeln('[offset:$offsetMS]');
  }

  void writeLine(int? startMS, String text) {
    if (startMS != null) {
      final timestamp = LrcLine.formatTimestamp(Duration(milliseconds: startMS));
      _buffer.write('[$timestamp]');
    }
    _buffer.writeln(text);
  }

  String toText() => _buffer.toString();
}

class MusicWebServerError {
  final int code;
  final String message;

  const MusicWebServerError({
    required this.code,
    required this.message,
  });
}

class _ServerPagesException implements Exception {
  final String message;

  const _ServerPagesException(this.message);

  @override
  String toString() => 'Server pages: $message';
}

class MediaUrlParseResult {
  final DirectoryIndexType type;
  final String username;
  final String? id;

  const MediaUrlParseResult({
    required this.type,
    required this.username,
    required this.id,
  });

  factory MediaUrlParseResult.parse(String url) {
    final uri = Uri.parse(url);
    return MediaUrlParseResult.parseFromUri(uri);
  }

  factory MediaUrlParseResult.parseFromUri(Uri uri) {
    final username = uri.queryParameters['namida_u'] ?? '';
    final type = DirectoryIndexType.values.getEnum(uri.queryParameters['namida_t']);
    final id = uri.queryParameters['d'];
    return MediaUrlParseResult(
      type: type ?? DirectoryIndexType.unknown,
      username: username,
      id: id,
    );
  }
}

class WebServerPlaylist {
  final String id;
  final String name;
  final String? comment;
  final int? createdMS;
  final int? changedMS;

  final String? coverArtId;

  /// null means the playlist didn't change, a workaround for when [changedMS] is unknown
  final Iterable<TrackExtended>? tracks;

  const WebServerPlaylist({
    required this.id,
    required this.name,
    this.comment,
    this.createdMS,
    this.changedMS,
    this.coverArtId,
    required this.tracks,
  });
}

class ServerShareWrapper {
  final String id;
  final String name;

  const ServerShareWrapper({
    required this.id,
    required this.name,
  });

  const ServerShareWrapper.simple(
    this.name,
  ) : id = name;

  factory ServerShareWrapper.fromJellyfinJson(Map<String, dynamic> json) => ServerShareWrapper(
    id: json['Id'] as String,
    name: json['Name'] as String? ?? '',
  );

  factory ServerShareWrapper.fromPlexJson(Map<String, dynamic> json) => ServerShareWrapper(
    id: json['key'] as String,
    name: json['title'] as String? ?? '',
  );

  static ServerShareWrapper? fromUrl(String url) {
    final uri = Uri.parse(url);
    final libraryId = uri.queryParameters['_libraryId'];
    if (libraryId == null) return null;

    return ServerShareWrapper(
      id: libraryId,
      name: libraryId,
    );
  }
}

class MusicWebServerAuthDetailsDemo {
  final DirectoryIndexType type;
  final String url;
  final String username;
  final String password;

  const MusicWebServerAuthDetailsDemo({
    required this.type,
    required this.url,
    required this.username,
    required this.password,
  });
}

class WebStreamUriDetails {
  final Uri uri;
  final Map<String, String>? headers;

  const WebStreamUriDetails({
    required this.uri,
    required this.headers,
  });

  static WebStreamUriDetails? fromUri(
    Uri? uri, {
    Map<String, String>? headers,
  }) {
    if (uri == null) return null;
    return WebStreamUriDetails(
      uri: uri,
      headers: headers,
    );
  }

  bool get allowStreamCaching => uri.isScheme('http') || uri.isScheme('https');
}

class MusicWebServerAuthDetails {
  static final manager = _MusicWebServerAuthManager();

  final DirectoryIndex dir;
  final ServerAuthModel auth;

  MusicWebServerAuthDetails.create({
    required this.dir,
    required String password,
    required String? share,
    required String? subdir,
    required bool legacyAuth,
  }) : auth = _createAuthModel(
         dir,
         password,
         share,
         subdir,
         legacyAuth,
       );

  MusicWebServerAuthDetails._({
    required this.dir,
    required this.auth,
  });

  static ServerAuthModel _createAuthModel(DirectoryIndex dir, String password, String? share, String? subdir, bool legacyAuth) {
    return ServerAuthModel.createModel(
      dir.username ?? '',
      password,
      share,
      subdir,
      legacyAuth,
      dir.type.check(DirectoryIndexTypeTag.legacyAuthEncode),
    );
  }

  factory MusicWebServerAuthDetails.fromMap(Map<String, dynamic> map) {
    final authMap = map['auth'];
    final token = authMap['t'] as String?;
    final username = authMap['u'] as String? ?? '';
    final password = authMap['p'] as String?;

    return MusicWebServerAuthDetails._(
      dir: DirectoryIndex.fromMap(map['dir']),
      auth: token != null
          ? ServerAuthModel.token(
              username,
              token,
              authMap['s'], // new salt would result in auth error [40]
            )
          : (password?.startsWith('enc:') ?? false)
          ? ServerAuthModel.encodedPassword(
              username,
              password!,
            )
          : ServerAuthModel.rawPassword(
              username,
              password ?? '',
            ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dir': dir.toMap(),
      'auth': auth.toUrlParams(),
    };
  }

  // ===========================

  Future<void> saveToDb(DirectoryIndexServer dir) => manager.saveToDb(dir, this);
}

class _MusicWebServerAuthManager {
  bool dirHasAuthInfoR(DirectoryIndexServer dir) => _authInfoRxMap[dir] != null;
  MusicWebServerAuthDetails? forDir(DirectoryIndexServer dir) => _authInfoRxMap.value[dir];
  RxBaseCore<bool> get hasMissingAuthRx => _hasMissingAuthRx;

  static final _hasMissingAuthRx = false.obs;
  static final _authInfoRxMap = <DirectoryIndexServer, MusicWebServerAuthDetails>{}.obs;
  static final _cachedServers = <DirectoryIndex, MusicWebServer?>{};
  late final _webServersDBManager = DBWrapper.open(
    AppDirs.LOGIN,
    'web_servers',
    config: const DBConfig(
      createIfNotExist: true,
      encryptionKey: 'servers',
    ),
  );

  static MusicWebServer? getServerForDir(DirectoryIndex dir) {
    if (_cachedServers.containsKey(dir)) {
      return _cachedServers[dir]; // even if null
    }
    return _cachedServers[dir] = _createServer(dir)?..ping();
  }

  static MusicWebServer? _createServer(DirectoryIndex dir) {
    final authDetails = _authInfoRxMap.value[dir];
    return authDetails == null ? null : _createServerOf(authDetails);
  }

  static MusicWebServer? _createServerOf(MusicWebServerAuthDetails authDetails) {
    return switch (authDetails.dir.type) {
      DirectoryIndexType.local || DirectoryIndexType.unknown => null,
      DirectoryIndexType.subsonic => _SubsonicWebServer.init(authDetails),
      DirectoryIndexType.jellyfin => _JellyfinServer.init(authDetails),
      DirectoryIndexType.plex => _PlexServer.init(authDetails),
      DirectoryIndexType.webdav => _WebDAVServer.init(authDetails),
      DirectoryIndexType.smb => _SMBServer.init(authDetails),
      DirectoryIndexType.ftp => _FTPServer.init(authDetails),
      DirectoryIndexType.sftp => _SFTPServer.init(authDetails),
      DirectoryIndexType.saf => _SAFServer.init(authDetails),
    };
  }

  Future<void> initialize(Iterable<DirectoryIndexServer> dirsActive) async {
    final res = await _webServersDBManager.loadEverythingKeyedResult();
    for (final d in dirsActive) {
      final key = d.toDbKey();
      final authMap = res[key];
      if (authMap != null) {
        try {
          final auth = MusicWebServerAuthDetails.fromMap(authMap);
          _authInfoRxMap.value[d] = auth;
        } catch (_) {
          _hasMissingAuthRx.value = true;
        }
      } else {
        _hasMissingAuthRx.value = true;
      }
    }
  }

  void _closeAndRemoveServer(DirectoryIndexServer dir) {
    _cachedServers[dir]?.dispose();
    _cachedServers.remove(dir);
  }

  Future<void> deleteFromDb(DirectoryIndexServer dir) async {
    _closeAndRemoveServer(dir);
    _authInfoRxMap.remove(dir);
    await _webServersDBManager.delete(dir.toDbKey());
    _reEvaluateHasMissingAuth();
  }

  Future<void> saveToDb(DirectoryIndexServer dir, MusicWebServerAuthDetails details) async {
    _authInfoRxMap[dir] = details;
    _closeAndRemoveServer(dir); // will be created when necessary
    await _webServersDBManager.put(dir.toDbKey(), details.toMap());
    _reEvaluateHasMissingAuth();
  }

  void _reEvaluateHasMissingAuth() {
    for (final d in settings.directoriesToScan.value) {
      if (d is DirectoryIndexServer) {
        if (_authInfoRxMap.value[d] == null) {
          _hasMissingAuthRx.value = true;
          return;
        }
      }
    }
    _hasMissingAuthRx.value = false;
  }

  void promptFillMissingAuthDialog() {
    final missingAuthDir = settings.directoriesToScan.value.whereType<DirectoryIndexServer>().where((d) => _authInfoRxMap.value[d] == null);
    final warningText = lang.someWebServersRequireAuthentication;

    NamidaNavigator.inst.navigateDialog(
      shouldBlockTapsOnOpen: true,
      dialogBuilder: (theme) => CustomBlurryDialog(
        isWarning: true,
        normalTitleStyle: true,
        actions: [
          const CancelButton(),
          NamidaButton(
            text: lang.update.toUpperCase(),
            onTap: () {
              NamidaNavigator.inst.closeDialog();
              SettingsSearchController.inst
                  .onResultTap(
                    settingPage: SettingSubpageEnum.indexer,
                    key: IndexerSettings.foldersToScan,
                    context: namida.context!,
                  )
                  .ignoreError();
            },
          ),
        ],
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12.0, left: 6.0, right: 6.0),
              child: NamidaText(
                warningText,
                style: NText.medium,
              ),
            ),
            ...missingAuthDir
                .map(
                  (e) => e.toWidget(
                    theme: theme,
                    stillExistsCallback: (d) => true,
                  ),
                )
                .addSeparators(
                  separator: const SizedBox(height: 8.0),
                ),
          ],
        ),
      ),
    );
  }
}

typedef _ServerPage<T> = ({List<T> items, int? total});
