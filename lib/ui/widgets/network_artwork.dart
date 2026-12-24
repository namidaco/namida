// ignore_for_file: unused_element_parameter

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:queue/queue.dart';
import 'package:rhttp/rhttp.dart';

import 'package:namida/base/loading_items_delay.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/http_response_wrapper.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/network_proxy_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/smart_playlists/smart_playlists_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/artwork_source_menu.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/youtube/class/download_task_base.dart';

class CustomArtworkManager {
  final File Function() getArtworkFile;
  final Future<void> Function(File? file, Uint8List? bytes) setArtworkFile;
  final NetworkArtworkInfo? networkArtworkInfo;
  final String Function() getSearchQuery;

  const CustomArtworkManager({
    required this.getArtworkFile,
    required this.setArtworkFile,
    required this.networkArtworkInfo,
    required this.getSearchQuery,
  });

  static CustomArtworkManager playlist(String playlistName) {
    return CustomArtworkManager(
      getArtworkFile: () => PlaylistController.inst.getArtworkFileForPlaylist(playlistName),
      setArtworkFile: (file, bytes) => PlaylistController.inst.setArtworkForPlaylist(playlistName, artworkFile: file, artworkBytes: bytes),
      networkArtworkInfo: null,
      getSearchQuery: () => playlistName,
    );
  }

  static CustomArtworkManager smartPlaylist(SmartPlaylistWrapper smartPlaylistWrapper) {
    return CustomArtworkManager(
      getArtworkFile: () => SmartPlaylistsController.inst.getArtworkFileForPlaylist(smartPlaylistWrapper.value),
      setArtworkFile: (file, bytes) => SmartPlaylistsController.inst.setArtworkForPlaylist(smartPlaylistWrapper.value, artworkFile: file, artworkBytes: bytes),
      networkArtworkInfo: null,
      getSearchQuery: () => smartPlaylistWrapper.value.name,
    );
  }

  /// passing both [artworkFile] and [artworkBytes] with `null` will delete any previously set artwork.
  static Future<void> _setCustomArtwork(
    File destinationFile, {
    required File? artworkFile,
    required Uint8List? artworkBytes,
    void Function()? onSuccess,
  }) async {
    if (artworkFile != null) {
      await destinationFile.create(recursive: true);
      await artworkFile.copy(destinationFile.path);
    } else if (artworkBytes != null) {
      await destinationFile.create(recursive: true);
      await destinationFile.writeAsBytes(artworkBytes);
    } else {
      await destinationFile.deleteIfExists();
    }
    ArtworkWidget.refreshImageFiles([destinationFile.path]);
    onSuccess?.call();
  }
}

class NetworkArtwork extends StatefulWidget {
  final NetworkArtworkInfo info;
  final double thumbnailSize;
  final String? fallbackPath;
  final Track? fallbackTrack;
  final double? height;
  final double? width;
  final double borderRadius;
  final bool isCircle;
  final EdgeInsetsGeometry? margin;
  final List<Widget>? onTopWidgets;
  final bool displayFallbackIcon;
  final double blur;
  final bool compressed;
  final bool staggered;
  final double? iconSize;
  final List<BoxShadow>? boxShadow;
  final bool forceSquared;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final int fadeMilliSeconds;
  final bool disableBlurBgSizeShrink;
  final bool displayIcon;

  const NetworkArtwork._({
    required super.key,
    required this.info,
    required this.thumbnailSize,
    required this.fallbackPath,
    required this.fallbackTrack,
    this.height,
    this.width,
    this.margin,
    this.boxShadow,
    this.alignment = Alignment.center,
    this.borderRadius = 12.0,
    this.isCircle = false,
    this.onTopWidgets,
    this.blur = 5.0,
    this.compressed = true,
    this.staggered = false,
    this.iconSize,
    this.forceSquared = true,
    this.fit = BoxFit.cover,
    this.fadeMilliSeconds = 200,
    this.disableBlurBgSizeShrink = false,
    this.displayIcon = true,
  }) : displayFallbackIcon = true;

  static Widget orLocal({
    required Key key,
    required double thumbnailSize,
    required NetworkArtworkInfo? info,
    int fadeMilliSeconds = 200,
    String? path,
    Track? track,
    List<Widget>? onTopWidgets,
    double borderRadius = 8.0,
    double blur = 5.0,
    double? iconSize,
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
    bool displayIcon = true,
    bool forceSquared = true,
    bool compressed = true,
    bool staggered = false,
    bool disableBlurBgSizeShrink = false,
    bool isCircle = false,
  }) {
    if (info != null) {
      final isSavedImageAllowed = info.isSavedImageAllowed();
      if (isSavedImageAllowed) {
        return NetworkArtwork._(
          key: key,
          info: info,
          thumbnailSize: thumbnailSize,
          fallbackPath: path,
          fallbackTrack: track,
          onTopWidgets: onTopWidgets,
          fadeMilliSeconds: fadeMilliSeconds,
          borderRadius: borderRadius,
          blur: blur,
          iconSize: iconSize,
          width: width,
          height: height,
          fit: fit,
          displayIcon: displayIcon,
          forceSquared: forceSquared,
          compressed: compressed,
          staggered: staggered,
          disableBlurBgSizeShrink: disableBlurBgSizeShrink,
          isCircle: isCircle,
        );
      }
    }
    return ArtworkWidget(
      key: key,
      thumbnailSize: thumbnailSize,
      path: path,
      track: track,
      onTopWidgets: onTopWidgets ?? const <Widget>[],
      fadeMilliSeconds: fadeMilliSeconds,
      borderRadius: borderRadius,
      blur: blur,
      iconSize: iconSize,
      width: width,
      height: height,
      fit: fit,
      displayIcon: displayIcon,
      forceSquared: forceSquared,
      compressed: compressed,
      staggered: staggered,
      disableBlurBgSizeShrink: disableBlurBgSizeShrink,
      isCircle: isCircle,
    );
  }

  @override
  State<NetworkArtwork> createState() => _NetworkArtworkState();
}

class _NetworkArtworkState extends State<NetworkArtwork> with LoadingItemsDelayMixin {
  String? imagePath = ArtworkWidget.kImagePathInitialValue;

  static final _requests = <NetworkArtworkInfo, _NetworkArtworkRequest>{};

  static final _queue = Queue(parallel: 12);

  static const _pageTimeout = Duration(seconds: 12);
  static const _imageTimeout = Duration(seconds: 30);

  _NetworkArtworkRequest? _joinedRequest;
  static const _defaultHeaders = HttpHeaders.map({HttpHeaderName.userAgent: 'namida'});

  static final _lastfmBotCheckRegex = RegExp('<title>Client Challenge</title>');
  static bool _isLastfmBlocked = false;

  static final _mountedStates = <_NetworkArtworkState>{};

  /// called after a custom artwork is set/replaced/deleted.
  static void refreshForInfo(NetworkArtworkInfo info) {
    for (final state in _mountedStates) {
      if (state.widget.info == info) {
        state._artworkVersion++;
        state._getThumbnail();
      }
    }
  }

  int _artworkVersion = 0;

  @override
  void initState() {
    super.initState();
    _mountedStates.add(this);
    _getThumbnail();
  }

  @override
  void dispose() {
    _mountedStates.remove(this);
    _leaveRequest();
    super.dispose();
  }

  void _leaveRequest() {
    final request = _joinedRequest;
    if (request == null) return;
    _joinedRequest = null;
    request.requesters--;
    if (request.requesters <= 0 && !request.completer.isCompleted) request.cancel();
  }

  String? _getFallbackArtworkPathExisting() {
    final path = widget.fallbackPath;
    if (path != null && File(path).existsSync()) return path;
    final track = widget.fallbackTrack;
    if (track == null) return null;
    return Indexer.inst.getFallbackFolderArtworkPath(folder: track.folder);
  }

  /// returns `null` on transient failures (should retry later), and empty string when no image exists.
  static Future<String?> _fetchNetworkArtworkUrlLastFm(NetworkArtworkInfo info, CancelToken cancelToken) async {
    if (_isLastfmBlocked) return null;
    if (!ConnectivityController.inst.hasConnection) return null;

    final url = info.toLastfmUrl();
    if (url == null) return null;

    final proxySettings = NetworkProxyController.inst.rhttpSettings;
    HttpTextResponse response;
    try {
      response = await NamidaHttp.get(
        url,
        settings: proxySettings,
        headers: _defaultHeaders,
        cancelToken: cancelToken,
      ).timeout(_pageTimeout);
    } catch (_) {
      return null;
    }

    // -- return empty to write empty bytes
    if (response.statusCode == 404) return '';

    // -- return null to try again later. server issue, rate limit, etc..
    if (response.statusCode < 200 || response.statusCode >= 300) return null;

    final body = response.body;
    RegExpMatch? match;
    for (final regexToUse in NetworkArtworkInfo._lastfmImageAllRegexesList) {
      match = regexToUse.firstMatch(body);
      if (match != null && match.groupCount >= 1) {
        final imageUrl = match.group(1);
        return imageUrl;
      }
    }

    if (_lastfmBotCheckRegex.hasMatch(body)) {
      _isLastfmBlocked = true;
      return null;
    }

    // -- no images found, still write empty bytes
    return '';
  }

  static Future<String?> _fetchNetworkArtwork(NetworkArtworkInfo info, _NetworkArtworkRequest request) async {
    if (request.cancelled) return null;

    final url = await _fetchNetworkArtworkUrlLastFm(info, request.cancelToken);
    if (url == null) return null;

    Uint8List newBytes;

    final isDummyOrStarImage = url.isEmpty || url.endsWith('2a96cbd8b46e442fc41c2b86b821562f.jpg') || url.endsWith('c6f59c1e5e7240a4c0d427abd71f3dbb.jpg');
    if (isDummyOrStarImage) {
      newBytes = Uint8List.fromList([]); // write empty bytes
    } else {
      try {
        final proxySettings = NetworkProxyController.inst.rhttpSettings;
        final body = await NamidaHttp.getBytes(
          url,
          settings: proxySettings,
          headers: _defaultHeaders,
          cancelToken: request.cancelToken,
        ).timeout(_imageTimeout);
        newBytes = body.body;
      } catch (_) {
        return null;
      }
      if (newBytes.isEmpty) return null;
    }

    final cachedFilePath = info.toArtworkLocation();
    await cachedFilePath.writeAsBytes(newBytes); // its better to use file itself as bytes can cause issues especially with gifs
    return newBytes.isEmpty ? null : cachedFilePath.path;
  }

  Future<String?> _requestNetworkArtwork() async {
    final info = widget.info;
    var request = _requests[info];
    final joinedExisting = request != null;
    if (request == null) {
      final newRequest = request = _requests[info] = _NetworkArtworkRequest();
      _queue.add(() => _fetchNetworkArtwork(info, newRequest)).ignoreError().then((path) {
        _requests.remove(info);
        newRequest.completer.completeIfWasnt(path);
      });
    }
    request.requesters++;
    _joinedRequest = request;
    final path = await request.completer.future;
    _leaveRequest();

    // -- the request we joined got cancelled by its owner before we could keep it alive, start our own.
    if (path == null && joinedExisting && request.cancelled && mounted) return _requestNetworkArtwork();
    return path;
  }

  Future<void> _getThumbnail() async {
    _leaveRequest();
    final version = _artworkVersion;
    bool isLatest() => mounted && _artworkVersion == version;

    final cachedFile = widget.info.toArtworkIfExists();
    imagePath = cachedFile?.path;
    imagePath ??= ArtworkWidget.kImagePathInitialValue;

    if (cachedFile != null && cachedFile.fileSizeSync() == 0) {
      // -- manually set empty file, skip network fetch.
      imagePath = ArtworkWidget.kImagePathInitialValue;
    } else {
      final isMissing = imagePath == null || imagePath == ArtworkWidget.kImagePathInitialValue;
      if (isMissing && !_isLastfmBlocked && widget.info.isNetworkAllowed()) {
        await Future.delayed(Duration.zero);
        if (!await canStartLoadingItems(delayMS: 800)) return;
        if (!isLatest()) return;

        final path = await _requestNetworkArtwork();
        if (!isLatest()) return;
        imagePath = path ?? ArtworkWidget.kImagePathInitialValue;
      }
    }

    if (!isLatest()) return;

    if (imagePath == null || imagePath == ArtworkWidget.kImagePathInitialValue) {
      final isLocalAllowed = widget.info.settingsKey.value.contains(LibraryImageSource.local);
      final fallbackPath = isLocalAllowed ? _getFallbackArtworkPathExisting() : null;
      if (fallbackPath != null) {
        imagePath = fallbackPath;
      } else {
        if (widget.displayFallbackIcon) imagePath = null; // -- only set to null if fallback icon is enabled
      }
    }

    refreshState();
  }

  Key get thumbKey => Key("${widget.info.name}$imagePath$_artworkVersion");

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: widget.margin ?? EdgeInsets.zero,
      child: NBuilder(
        builder: (context, colors) => ArtworkWidget(
          key: thumbKey,
          isCircle: widget.isCircle,
          bgcolor: colors.card.withOpacityExt(0.24),
          compressed: widget.compressed,
          blur: widget.blur,
          disableBlurBgSizeShrink: widget.disableBlurBgSizeShrink,
          borderRadius: widget.isCircle ? 0.0 : widget.borderRadius,
          fadeMilliSeconds: widget.fadeMilliSeconds,
          path: imagePath,
          track: widget.fallbackTrack,
          height: widget.height,
          width: widget.width,
          thumbnailSize: widget.thumbnailSize,
          boxShadow: widget.boxShadow,
          icon: widget.info.icon ?? Broken.musicnote,
          iconSize: widget.iconSize ?? widget.thumbnailSize * 0.3,
          forceSquared: widget.forceSquared,
          staggered: widget.staggered,
          staggeredCacheKey: widget.info,
          // cacheHeight: (widget.height?.round() ?? widget.width.round()) ~/ 1.2,
          onTopWidgets: widget.onTopWidgets,

          displayIcon: widget.displayIcon,
          fit: widget.fit,
          alignment: widget.alignment,
          extractInternally: false,
        ),
      ),
    );
  }
}

final class _NetworkArtworkInfoAlbum extends NetworkArtworkInfo {
  final String? artist;
  _NetworkArtworkInfoAlbum(String name, this.artist, {super.fileIdentifier}) : super._(name, Broken.music_library_2);

  @override
  RxBaseCore<List<LibraryImageSource>> get settingsKey => settings.imageSourceAlbum;

  @override
  void _updateSources(void Function(List<LibraryImageSource> sources) fn) => settings.imageSourceAlbum.update(fn);

  @override
  String get _paletteKeyPrefix => 'album_';

  @override
  void _rebuildLibraryTiles() => Indexer.inst.mainMapAlbums.refresh();

  @override
  File toArtworkLocation() => NetworkArtworkInfo._getCustomArtworkLocation(AppDirs.ARTWORKS_ALBUMS, fileIdentifier ?? name);

  @override
  String? toLastfmUrl() {
    final artist = this.artist;
    if (artist == null || artist.isEmpty) return null;
    final encodedArtist = Uri.encodeComponent(artist);
    final encodedAlbum = Uri.encodeComponent(name);
    final url = '${NetworkArtworkInfo._baseLastfmUrl}/$encodedArtist/$encodedAlbum/+images';
    return url;
  }

  @override
  String toSearchQuery() => ArtworkSourceMenu.buildSearchQuery(artist: artist, album: name, title: null, fallback: name);

  @override
  int get hashCode => Object.hash(name, artist, fileIdentifier);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _NetworkArtworkInfoAlbum) return false;
    return name == other.name && artist == other.artist && fileIdentifier == other.fileIdentifier;
  }
}

final class _NetworkArtworkInfoArtist extends NetworkArtworkInfo {
  final ArtistIdentifier artist;
  _NetworkArtworkInfoArtist(this.artist) : super._(artist.name, Broken.user);

  @override
  RxBaseCore<List<LibraryImageSource>> get settingsKey => settings.imageSourceArtist;

  @override
  void _updateSources(void Function(List<LibraryImageSource> sources) fn) => settings.imageSourceArtist.update(fn);

  @override
  String get _paletteKeyPrefix => 'artist_';

  @override
  void _rebuildLibraryTiles() {
    Indexer.inst.mainMapArtists.refresh();
    Indexer.inst.mainMapAlbumArtists.refresh();
    Indexer.inst.mainMapComposer.refresh();
  }

  @override
  File toArtworkLocation() {
    final fileName = artist.isNameShared ? artist.mbId ?? name : name;
    return _locationOf(fileName);
  }

  /// artists split or merged by their ids keep the image they had under another name.
  @override
  File _toSavedArtworkLocation() {
    final location = toArtworkLocation();
    final aliases = artist.aliases;
    final hasOtherLocations = artist.isNameShared || aliases.isNotEmpty;
    if (!hasOtherLocations || location.existsSync()) return location;
    if (artist.isNameShared) {
      final sharedNameLocation = _locationOf(name);
      if (sharedNameLocation.existsSync()) return sharedNameLocation;
    }
    for (final alias in aliases) {
      final aliasLocation = _locationOf(alias);
      if (aliasLocation.existsSync()) return aliasLocation;
    }
    return location;
  }

  static File _locationOf(String fileName) => NetworkArtworkInfo._getCustomArtworkLocation(AppDirs.ARTWORKS_ARTISTS, fileName);

  @override
  String? toLastfmUrl() {
    final encodedArtist = Uri.encodeComponent(name);
    final url = '${NetworkArtworkInfo._baseLastfmUrl}/$encodedArtist/+images';
    return url;
  }

  @override
  String toSearchQuery() => name;

  @override
  int get hashCode => artist.hashCode;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _NetworkArtworkInfoArtist) return false;
    return artist == other.artist;
  }
}

sealed class NetworkArtworkInfo {
  final String name;
  final String? fileIdentifier; // defaults to [name]
  final IconData? icon;
  const NetworkArtworkInfo._(this.name, this.icon, {this.fileIdentifier});

  factory NetworkArtworkInfo.albumAutoArtist(AlbumIdentifierWrapper identifier) {
    final tracks = identifier.getAlbumTracks();
    final album = identifier.displayAlbumName;
    final artist = tracks.firstOrNull?.artistsList.firstOrNull;
    return _NetworkArtworkInfoAlbum(album, artist, fileIdentifier: identifier.resolved());
  }
  factory NetworkArtworkInfo.artist(ArtistIdentifier artist) = _NetworkArtworkInfoArtist;

  /// the title takes the place of a missing album, null when there is no name or no artist to look for.
  static NetworkArtworkInfo? ofTagTexts({
    required String? albumArtist,
    required String? artist,
    required String? album,
    required String? title,
  }) {
    final knownAlbum = album == UnknownTags.ALBUM ? null : album?.nullifyEmpty();
    final name = knownAlbum ?? title?.nullifyEmpty();
    if (name == null) return null;
    final splitConfig = ArtistsSplitConfig.settings();
    final mainAlbumArtist = knownAlbum == null ? null : splitConfig.splitText(albumArtist, fallback: null).firstOrNull;
    final mainArtist = mainAlbumArtist ?? splitConfig.splitText(artist, fallback: null).firstOrNull;
    if (mainArtist == null || mainArtist == UnknownTags.ARTIST) return null;
    return _NetworkArtworkInfoAlbum(name, mainArtist);
  }

  static const _baseLastfmUrl = 'https://www.last.fm/music';
  static final _lastfmImageAllRegexesList = [_lastfmAnyImageRegexWithGif, _lastfmSingleHighQualityImageRegex, _lastfmAnyImageRegex];
  static final _lastfmSingleHighQualityImageRegex = RegExp(r'<meta\s+property="og:image"\s+content="([^"]+)"'); // the best image quality, usually only 1
  static final _lastfmAnyImageRegex = RegExp(r'src\="(https:\/\/[^"]*?lastfm[^"]*?fastly[^"]*?avatar[^"]*?\/([a-f0-9]+))"'); // any avatar image
  static final _lastfmAnyImageRegexWithGif = RegExp('${_lastfmAnyImageRegex.pattern}(?=[^>]*?alt="gif")');

  String? toLastfmUrl();

  String toSearchQuery();

  RxBaseCore<List<LibraryImageSource>> get settingsKey;

  void _updateSources(void Function(List<LibraryImageSource> sources) fn);

  void _rebuildLibraryTiles();

  String get _paletteKeyPrefix;

  /// prefixed by artwork type, otherwise palettes of tracks/albums/artists sharing a name
  /// would all resolve to the same file inside [AppDirs.PALETTES].
  String toPaletteKey() => '$_paletteKeyPrefix${toArtworkLocation().path.getFilenameWOExt}';

  /// where a new image gets saved.
  File toArtworkLocation();
  File _toSavedArtworkLocation() => toArtworkLocation();
  File? toArtworkIfExists() {
    final file = _toSavedArtworkLocation();
    return file.existsSync() ? file : null;
  }

  bool isNetworkAllowed() => settingsKey.value.any((element) => element.isNetwork);
  bool isSavedImageAllowed() => settingsKey.value.any((element) => element.showsSavedImage);

  File? toArtworkIfExistsAndValidAndEnabled() {
    if (!isSavedImageAllowed()) return null;
    // -- `fileSizeSync` already returns null for a missing file, so this is one stat instead of two.
    final file = _toSavedArtworkLocation();
    final size = file.fileSizeSync() ?? 0;
    return size > 0 ? file : null;
  }

  void _enableCacheSource() {
    if (settingsKey.value.contains(LibraryImageSource.cache)) return;
    final wasSavedImageAllowed = isSavedImageAllowed();
    _updateSources((sources) => sources.add(LibraryImageSource.cache));
    if (!wasSavedImageAllowed) _rebuildLibraryTiles();
  }

  CustomArtworkManager toManager() {
    return CustomArtworkManager(
      getArtworkFile: () => toArtworkLocation(),
      setArtworkFile: (file, bytes) async {
        final destination = toArtworkLocation();
        final didSetArtwork = file != null || bytes != null;
        final shownPath = toArtworkIfExists()?.path;
        final isOtherNameImageShown = shownPath != null && shownPath != destination.path;
        // -- an empty file hides the image instead of deleting it from the other name
        final newBytes = !didSetArtwork && isOtherNameImageShown ? Uint8List(0) : bytes;
        await CustomArtworkManager._setCustomArtwork(
          destination,
          artworkFile: file,
          artworkBytes: newBytes,
        );
        if (didSetArtwork) _enableCacheSource();
        await CurrentColor.inst.deletePaletteForImage(destination.path, paletteKey: toPaletteKey());
        _NetworkArtworkState.refreshForInfo(this);
      },
      networkArtworkInfo: this,
      getSearchQuery: toSearchQuery,
    );
  }

  Future<List<String>?> fetchLastfmImagesUrls(CancelToken cancelToken) async {
    if (!ConnectivityController.inst.hasConnection) return null;
    final url = toLastfmUrl();
    if (url == null) return null;

    const defaultHeaders = HttpHeaders.map({HttpHeaderName.userAgent: 'namida'});
    final proxySettings = NetworkProxyController.inst.rhttpSettings;
    HttpTextResponse response;
    try {
      response = await NamidaHttp.get(
        url,
        settings: proxySettings,
        headers: defaultHeaders,
        cancelToken: cancelToken,
      );
    } on RhttpCancelException catch (_) {
      return null;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) return []; // -- failed to load last.fm page, return empty to write empty bytes

    final body = response.body;
    final regexToUse = NetworkArtworkInfo._lastfmAnyImageRegex;
    final matches = regexToUse.allMatches(body);
    final urls = <String>[];
    for (final m in matches) {
      if (m.groupCount >= 1) {
        final imageUrl = m.group(1);
        if (imageUrl != null) urls.add(imageUrl);
      }
    }
    return urls;
  }

  /// returns file location, even if it doesn't exist
  static File _getCustomArtworkLocation(String dir, String name) => FileParts.join(dir, '${DownloadTaskFilename.cleanupFilename(name, parentDirPath: dir)}.png');
}

class _NetworkArtworkRequest {
  final completer = Completer<String?>();
  final cancelToken = CancelToken();
  int requesters = 0;
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    cancelToken.cancel();
  }
}
