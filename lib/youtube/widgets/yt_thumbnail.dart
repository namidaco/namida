import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:namida/base/loading_items_delay.dart';
import 'package:namida/class/color_m.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

enum ThumbnailType {
  video(Broken.video),
  playlist(Broken.music_library_2),
  channel(Broken.user),
  comment(Broken.document),
  other(null)
  ;

  final IconData? icon;
  const ThumbnailType(this.icon);
}

class YoutubeThumbnail extends StatefulWidget {
  final String? videoId;
  final String? customUrl;
  final String? urlSymLinkId;
  final double? height;
  final double width;
  final double borderRadius;
  final bool isCircle;
  final EdgeInsetsGeometry? margin;
  final void Function()? onImageFetchStart;
  final void Function(File? imageFile)? onImageReady;
  final void Function(NamidaColor? color)? onColorReady;
  final List<Widget> Function(NamidaColor? color)? onTopWidgets;
  final String? smallBoxText;
  final IconData? smallBoxIcon;
  final bool displayFallbackIcon;
  final bool extractColor;
  final double blur;
  final ValueListenable<double>? glowOpacity;
  final bool compressed;
  final bool isImportantInCache;
  final bool preferLowerRes;
  final ThumbnailType type;
  final double? iconSize;
  final List<BoxShadow>? boxShadow;
  final bool forceSquared;
  final bool? fetchMissingIfRequired;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final int fadeMilliSeconds;
  final bool disableBlurBgSizeShrink;
  final bool allowFloating;

  const YoutubeThumbnail({
    required super.key,
    this.videoId,
    this.customUrl,
    this.urlSymLinkId,
    this.height,
    required this.width,
    this.borderRadius = 12.0,
    this.isCircle = false,
    this.margin,
    this.onImageFetchStart,
    this.onImageReady,
    this.onColorReady,
    this.onTopWidgets,
    this.smallBoxText,
    this.smallBoxIcon,
    this.displayFallbackIcon = true,
    this.extractColor = false,
    this.blur = 5.0,
    this.glowOpacity,
    this.compressed = true,
    required this.isImportantInCache,
    this.preferLowerRes = true,
    required this.type,
    this.iconSize,
    this.boxShadow,
    this.forceSquared = true,
    this.fetchMissingIfRequired,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fadeMilliSeconds = 200,
    this.disableBlurBgSizeShrink = false,
    this.allowFloating = false,
  });

  @override
  State<YoutubeThumbnail> createState() => _YoutubeThumbnailState();
}

class _YoutubeThumbnailState extends State<YoutubeThumbnail> with LoadingItemsDelayMixin {
  static const _maxRetries = 3;

  String? imagePath = ArtworkWidget.kImagePathInitialValue;
  NamidaColor? imageColors;
  Color? smallBoxDynamicColor;

  Timer? _retryTimer;
  int _retryCount = 0;
  bool _waitingForConnection = false;

  bool? requestedThumbnailTemp;
  bool? requestedThumbnailNonTemp;

  @override
  void initState() {
    super.initState();
    if (!_applyCachedSync(notify: false)) _fetchThumbnail();
  }

  String? get _normalizedVideoId {
    final videoId = widget.videoId;
    return videoId == null || videoId.isEmpty ? null : videoId;
  }

  /// a cached thumbnail has to be known before the first frame, otherwise the fallback icon shows.
  bool _applyCachedSync({required bool notify}) {
    final cached = _cachedFileSync();
    if (cached == null) return false;
    if (notify) {
      refreshState(() => imagePath = cached.path);
    } else {
      imagePath = cached.path;
    }
    widget.onImageReady?.call(cached);
    _extractColors();
    return true;
  }

  File? _cachedFileSync() {
    final manager = ThumbnailManager.inst;
    final videoId = _normalizedVideoId;
    final file = manager.getYoutubeThumbnailFromCacheSync(
      id: videoId,
      customUrl: widget.customUrl,
      isTemp: false,
      type: widget.type,
    );
    if (file != null) return file;
    if (!widget.isImportantInCache || widget.preferLowerRes) {
      return manager.getYoutubeThumbnailFromCacheSync(
        id: videoId,
        customUrl: widget.customUrl,
        isTemp: true,
        type: widget.type,
      );
    }
    return null;
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _unregisterConnectionListener();
    if (widget.videoId?.isNotEmpty == true) {
      if (requestedThumbnailTemp == true) ThumbnailManager.inst.closeThumbnailClients(widget.videoId!, true);
      if (requestedThumbnailNonTemp == true) ThumbnailManager.inst.closeThumbnailClients(widget.videoId!, false);
    }
    if (widget.customUrl != null) {
      if (requestedThumbnailTemp == true) ThumbnailManager.inst.closeThumbnailClients(widget.customUrl!, true);
      if (requestedThumbnailNonTemp == true) ThumbnailManager.inst.closeThumbnailClients(widget.customUrl!, false);
    }
    super.dispose();
  }

  Future<void> _fetchThumbnail() async {
    final videoId = _normalizedVideoId;

    File? res;
    widget.onImageFetchStart?.call();

    await Future.delayed(Duration.zero);
    if (!await canStartLoadingItems()) return;
    if (videoId != null) {
      // -- for video:
      // --- isImportantInCache -> fetch to file
      // --- !isImportantInCache -> fetch lowres temp file only
      if (widget.isImportantInCache && !widget.preferLowerRes) {
        requestedThumbnailNonTemp = true;
        res = await ThumbnailManager.inst.getYoutubeThumbnailAndCache(
          id: videoId,
          isImportantInCache: true,
          allowVideoFrame: false, // -- after the archive
          type: widget.type,
        );
      } else {
        res = await ThumbnailManager.inst.getLowResYoutubeVideoThumbnail(videoId);
      }
    } else {
      // for channels/playlists -> default
      widget.isImportantInCache ? requestedThumbnailNonTemp = true : requestedThumbnailTemp = true;
      res = await ThumbnailManager.inst.getYoutubeThumbnailAndCache(
        customUrl: widget.customUrl,
        symlinkId: widget.urlSymLinkId,
        isImportantInCache: widget.isImportantInCache,
        type: widget.type,
      );
    }

    if (res == null && widget.fetchMissingIfRequired == true && videoId != null && ThumbnailManager.inst.isThumbnailNotFound(videoId)) {
      res = await YoutubeInfoController.missingInfo.fetchMissingThumbnail(videoId);
    }

    if (res == null && mounted) {
      if (videoId != null) res = await ThumbnailManager.inst.getCachedVideoFrame(videoId);
      if (mounted) _scheduleRetry(videoId);
    }

    widget.onImageReady?.call(res);

    String? newPath = res?.path;
    newPath ??= ArtworkWidget.kImagePathInitialValue;
    if (imagePath != newPath) {
      refreshState(() => imagePath = newPath);
    }

    await _extractColors();

    if (imagePath == ArtworkWidget.kImagePathInitialValue && widget.displayFallbackIcon) {
      if (mounted) setState(() => imagePath = null);
    }
  }

  Future<void> _extractColors() async {
    if (imageColors != null || !widget.extractColor) return;
    final imagePath = this.imagePath;
    if (imagePath == null || imagePath == ArtworkWidget.kImagePathInitialValue) return;
    final c = await CurrentColor.inst.extractPaletteFromImage(
      imagePath,
      paletteSaveDirectory: Directory(AppDirs.YT_PALETTES),
    );
    imageColors = c ?? NamidaColor.single(playerStaticColor);
    widget.onColorReady?.call(c);
    if (mounted) setState(() => smallBoxDynamicColor = c?.color);
  }

  void _scheduleRetry(String? videoId) {
    if (_retryCount >= _maxRetries) return;
    if (videoId != null && ThumbnailManager.inst.isThumbnailNotFound(videoId)) return;
    if (ConnectivityController.inst.hasConnection) {
      _retryTimer = Timer(Duration(seconds: 2 << _retryCount), _retry);
    } else if (!_waitingForConnection) {
      _waitingForConnection = true;
      ConnectivityController.inst.registerOnConnectionRestored(_onConnectionRestored);
    }
  }

  void _onConnectionRestored() {
    // -- deferred, the controller is iterating its listeners
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration.zero, _retry);
  }

  void _retry() {
    _retryTimer = null;
    _unregisterConnectionListener();
    if (!mounted) return;
    _retryCount++;
    imagePath ??= ArtworkWidget.kImagePathInitialValue;
    if (!_applyCachedSync(notify: true)) _fetchThumbnail();
  }

  void _unregisterConnectionListener() {
    if (!_waitingForConnection) return;
    _waitingForConnection = false;
    ConnectivityController.inst.removeOnConnectionRestored(_onConnectionRestored);
  }

  Key get thumbKey => Key("$smallBoxDynamicColor${widget.videoId}${widget.customUrl}${widget.urlSymLinkId}$imagePath${widget.smallBoxText}");

  @override
  Widget build(BuildContext context) {
    // -- otherwise can appear cropped
    // -- the image needs to be already squared or has wider width, otherwise will appear contained
    // -- that's why this check is done only for yt avatar thumbnails since they are usually squared
    final fit = widget.isCircle ? BoxFit.fitHeight : widget.fit;
    return Padding(
      padding: widget.margin ?? EdgeInsets.zero,
      child: ArtworkWidget(
        key: thumbKey,
        isCircle: widget.isCircle,
        bgcolor: context.theme.cardColor.withOpacityExt(0.24),
        compressed: widget.compressed,
        blur: widget.blur,
        glowOpacity: widget.glowOpacity,
        disableBlurBgSizeShrink: widget.disableBlurBgSizeShrink,
        borderRadius: widget.isCircle ? 0.0 : widget.borderRadius,
        fadeMilliSeconds: widget.fadeMilliSeconds,
        path: imagePath,
        height: widget.height,
        width: widget.width,
        thumbnailSize: widget.width,
        boxShadow: widget.boxShadow,
        icon: widget.type.icon ?? Broken.musicnote,
        iconSize: widget.iconSize ?? widget.width * 0.3,
        forceSquared: widget.forceSquared,
        // cacheHeight: (widget.height?.round() ?? widget.width.round()) ~/ 1.2,
        onTopWidgets: [
          ...?widget.onTopWidgets?.call(imageColors),
          if (widget.smallBoxText != null || widget.smallBoxIcon != null)
            Positioned(
              bottom: 0.0,
              right: 0.0,
              child: YtThumbnailOverlayBox(
                text: widget.smallBoxText,
                icon: widget.smallBoxIcon,
              ),
            ),
        ],
        displayIcon: true,
        fit: fit,
        alignment: widget.alignment,
        extractInternally: false,
        allowFloating: widget.allowFloating,
      ),
    );
  }
}

class YtThumbnailOverlayBox extends StatelessWidget {
  final String? text;
  final IconData? icon;

  const YtThumbnailOverlayBox({
    super.key,
    required this.text,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(2.0),
      child: NamidaBgBlurClipped(
        blur: 2.0,
        enabled: settings.enableBlurEffect.value,
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5.0.multipliedRadius),
          color: Colors.black.withOpacityExt(0.3),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3.0, vertical: 1.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null)
                Icon(
                  icon,
                  size: 13.0,
                  color: Colors.white.withOpacityExt(0.8),
                ),
              if (text != null && icon != null) const SizedBox(width: 2.0),
              if (text != null)
                NamidaText(
                  text!,
                  style: const NText(.small, weight: FontWeight.w600),
                  color: NColors.fixed(Colors.white.withOpacityExt(0.8)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
