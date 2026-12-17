import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:youtipie/class/channels/channel_info.dart';
import 'package:youtipie/class/stream_info_item/stream_info_item.dart';
import 'package:youtipie/class/stream_info_item/stream_info_item_short.dart';
import 'package:youtipie/class/streams/stream_segments.dart';
import 'package:youtipie/class/videos/video_info.dart';
import 'package:youtipie/class/youtipie_feed/playlist_info_item.dart';
import 'package:youtipie/core/enum.dart';
import 'package:youtipie/core/url_utils.dart';
import 'package:youtipie/youtipie.dart';

import 'package:namida/base/yt_video_like_manager.dart';
import 'package:namida/class/route.dart';
import 'package:namida/controller/chapters_controller.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/time_ago_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/ui_scale.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/lyrics_lrc_parsed_view.dart';
import 'package:namida/packages/mp.dart';
import 'package:namida/packages/scroll_physics_modified.dart';
import 'package:namida/packages/three_arched_circle.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/mascots/mascots.dart';
import 'package:namida/ui/widgets/queue_added_pill.dart';
import 'package:namida/ui/widgets/seekbar_chapters.dart';
import 'package:namida/ui/widgets/settings/extra_settings.dart';
import 'package:namida/youtube/class/download_task_base.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/class/youtube_item_download_config.dart';
import 'package:namida/youtube/controller/sponsorblock_controller.dart';
import 'package:namida/youtube/controller/youtube_controller.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/yt_miniplayer_ui_controller.dart';
import 'package:namida/youtube/functions/add_to_playlist_sheet.dart';
import 'package:namida/youtube/functions/download_sheet.dart';
import 'package:namida/youtube/functions/video_listens_dialog.dart';
import 'package:namida/youtube/pages/yt_channel_subpage.dart';
import 'package:namida/youtube/seek_ready_widget.dart';
import 'package:namida/youtube/widgets/yt_action_button.dart';
import 'package:namida/youtube/widgets/yt_comment_card.dart';
import 'package:namida/youtube/widgets/yt_description_widget.dart';
import 'package:namida/youtube/widgets/yt_history_video_card.dart';
import 'package:namida/youtube/widgets/yt_playlist_card.dart';
import 'package:namida/youtube/widgets/yt_queue_chip.dart';
import 'package:namida/youtube/widgets/yt_shimmer.dart';
import 'package:namida/youtube/widgets/yt_subscribe_buttons.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/widgets/yt_video_card.dart';
import 'package:namida/youtube/yt_miniplayer_comments_subpage.dart';
import 'package:namida/youtube/yt_utils.dart';

part 'yt_miniplayer_chapters.dart';

const _space2ForThumbnail = 90.0;
const _extraPaddingForYTMiniplayer = 12.0;
const kYoutubeMiniplayerHeight = _extraPaddingForYTMiniplayer + _space2ForThumbnail * 9 / 16;

class YoutubeMiniPlayer extends StatefulWidget {
  const YoutubeMiniPlayer({super.key});

  @override
  State<YoutubeMiniPlayer> createState() => YoutubeMiniPlayerState();
}

class YoutubeMiniPlayerState extends State<YoutubeMiniPlayer> {
  final _numberOfRepeats = 1.obs;
  final _isQueueFullyExpanded = false.obs;

  final _canScrollQueue = true.obs;

  NamidaYTMiniplayerState? get _mpState => MiniPlayerController.inst.ytMiniplayerKey.currentState;

  final _velocity = VelocityTracker.withKind(PointerDeviceKind.touch);

  void _updateCanScrollQueue(bool can) {
    _canScrollQueue.value = can;
  }

  void _onDismiss() {
    MiniPlayerController.inst.snapToMini(haptic: false);
    Player.inst.clearQueue();
  }

  final _scrollController = NamidaScrollController.create();

  void resetGlowUnderVideo() => _shouldShowGlowUnderVideo.value = false;

  final _shouldShowGlowUnderVideo = false.obs;
  final _isTitleExpanded = false.obs;
  final _canDimMiniplayer = false.obs;
  Timer? _dimTimer;
  final _mouseActivityClock = Stopwatch()..start();
  int? _lastMouseActivityMs;

  void cancelDimTimer() {
    _dimTimer?.cancel();
    _dimTimer = null;
    final bool defaultKeepActive = settings.youtube.ytMiniplayerDimAfterSeconds.value == 0;
    if (!defaultKeepActive) _canDimMiniplayer.value = false;
  }

  void startDimTimer({Brightness? brightness}) {
    _dimTimer?.cancel();
    _dimTimer = null;
    final int dimAfterSeconds = settings.youtube.ytMiniplayerDimAfterSeconds.value;
    final bool canDimInCurrentTheme = settings.youtube.enableDimInLightMode.value || (brightness ?? namida.context?.brightness) == Brightness.dark;
    final bool isDimEnabled = dimAfterSeconds >= 0 && canDimInCurrentTheme && settings.youtube.ytMiniplayerDimOpacity.value > 0;
    final bool isAlwaysDim = dimAfterSeconds == 0;
    _canDimMiniplayer.value = isDimEnabled && isAlwaysDim;
    if (!isDimEnabled || isAlwaysDim) return;
    final dimAfterMs = dimAfterSeconds * 1000;
    _scheduleDim(dimAfterMs, dimAfterMs);
  }

  void _scheduleDim(int delayMs, int dimAfterMs) {
    _dimTimer = Timer(Duration(milliseconds: delayMs), () {
      final lastMouseActivityMs = _lastMouseActivityMs;
      if (lastMouseActivityMs != null) {
        final mouseIdleMs = _mouseActivityClock.elapsedMilliseconds - lastMouseActivityMs;
        final remainingMs = dimAfterMs - mouseIdleMs;
        if (remainingMs > 0) return _scheduleDim(remainingMs, dimAfterMs);
      }
      _canDimMiniplayer.value = true;
    });
  }

  void _onMouseActivity(PointerEvent _) {
    _lastMouseActivityMs = _mouseActivityClock.elapsedMilliseconds;
    if (_canDimMiniplayer.value) startDimTimer();
  }

  void _onVideoPageReset() {
    try {
      _scrollController.jumpTo(0);
    } catch (_) {}
    resetGlowUnderVideo();
    startDimTimer();
    // _expansibleController.collapse();
  }

  final _expansibleController = ExpansibleController();

  void openDescription() {
    _expansibleController.expand();
  }

  final _videoLikeManager = YtVideoLikeManager.current;

  @override
  void initState() {
    super.initState();
    startDimTimer();
    _scrollController.addListener(() {
      final pixels = _scrollController.positions.lastOrNull?.pixels;
      final hasScrolledEnough = pixels != null && pixels > 40;
      _shouldShowGlowUnderVideo.value = hasScrolledEnough;
    });
    YoutubeInfoController.current.onVideoPageReset = _onVideoPageReset;
  }

  @override
  void dispose() {
    YoutubeInfoController.current.onVideoPageReset = null;
    _scrollController.dispose();
    _numberOfRepeats.close();
    _isTitleExpanded.close();
    _shouldShowGlowUnderVideo.close();
    _isQueueFullyExpanded.close();
    _canScrollQueue.close();
    _expansibleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const miniplayerHeight = kYoutubeMiniplayerHeight;

    final seekReadyWidget = SeekReadyWidget(key: SeekReadyWidget.normalKey);

    final maxWidth = Dimensions.inst.miniplayerMaxWidth;

    final innerScale = Dimensions.inst.miniplayerIsWideScreen ? _resolveInnerScale(maxWidth) : 1.0;
    final innerMaxWidth = maxWidth / innerScale;

    final mainTheme = context.theme;

    final miniplayerBGColor = Color.alphaBlend(mainTheme.secondaryHeaderColor.withOpacityExt(0.25), mainTheme.scaffoldBackgroundColor);

    final miniplayerDimWidget = IgnorePointer(
      key: const Key('dimmie'),
      child: ObxO(
        rx: _canDimMiniplayer,
        builder: (context, canDimMiniplayer) => CustomAnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          reverseDuration: const Duration(milliseconds: 200),
          child: canDimMiniplayer
              ? ObxO(
                  rx: settings.youtube.ytMiniplayerDimOpacity,
                  builder: (context, dimOpacity) => ConstrainedBox(
                    constraints: const BoxConstraints.expand(),
                    child: ColoredBox(
                      color: Colors.black.withOpacityExt(dimOpacity),
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
    final ytMiniplayerQueueChip = YTMiniplayerQueueChip(
      key: NamidaNavigator.inst.ytQueueSheetKey,
      onExpandedStateChange: (isFullyExpanded) {
        _isQueueFullyExpanded.value = isFullyExpanded;
      },
      // -- we can no longer apply it on top sadly, lrc view can be in middle and it shouldn't be dimmed
      overlay: miniplayerDimWidget,
    );

    bool canEndRightDrag() {
      if (NamidaNavigator.inst.isInYTCommentsSubpage || NamidaNavigator.inst.isInYTCommentRepliesSubpage) return false;
      return _scrollController.hasClients && _scrollController.position.pixels <= 0;
    }

    final rightDragAbsorberWidget = Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        height: context.height / innerScale,
        width: (innerMaxWidth * 0.25).withMaximum(324.0),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (NamidaNavigator.inst.isInYTCommentsSubpage || NamidaNavigator.inst.isInYTCommentRepliesSubpage) return;
            _mpState?.setDragExternally(true);
            _mpState?.saveDragHeightStart();
            _velocity.addPosition(event.timeStamp, event.localPosition);
          },
          onPointerMove: (event) {
            if (NamidaNavigator.inst.isInYTCommentsSubpage || NamidaNavigator.inst.isInYTCommentRepliesSubpage) return;
            if (!_canScrollQueue.value) {
              _mpState?.onVerticalDragUpdate(event.localDelta.dy);
              _velocity.addPosition(event.timeStamp, event.localPosition);
            }
          },
          onPointerCancel: (event) {
            if (canEndRightDrag()) _mpState?.onVerticalDragCancel();
            WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
              _mpState?.setDragExternally(false);
            });
          },
          onPointerUp: (event) {
            if (canEndRightDrag()) _mpState?.onVerticalDragEnd(_velocity.getVelocity().pixelsPerSecond.dy);
            // thats because the internal GestureDetector executes drag end after Listener's onPointerUp
            WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
              _mpState?.setDragExternally(false);
            });
          },
        ),
      ),
    );

    return SafeArea(
      top: false,
      child: DefaultTextStyle(
        style: NText.medium.of(context),
        child: ObxO(
          rx: Player.inst.currentItem,
          builder: (context, currentItem) {
            if (currentItem is! YoutubeID) return const SizedBox();

            final currentId = currentItem.id;
            final currentIdTask = DownloadTaskVideoId(videoId: currentId);
            final keys = _YTMiniplayerKeys(currentId);
            final defaultIconColor = NColors.defaultIcon(mainColor: CurrentColor.inst.miniplayerColor);

            final infoBody = _YTMiniplayerInfoBody(
              currentId: currentId,
              currentIdTask: currentIdTask,
              keys: keys,
              canScrollQueue: _canScrollQueue,
              scrollController: _scrollController,
              maxWidth: innerMaxWidth,
              mainTheme: mainTheme,
              isTitleExpanded: _isTitleExpanded,
              numberOfRepeats: _numberOfRepeats,
              expansibleController: _expansibleController,
              videoLikeManager: _videoLikeManager,
              defaultIconColor: defaultIconColor,
              shouldShowGlowUnderVideo: _shouldShowGlowUnderVideo,
            );

            // ====  MiniPlayer Body, contains title, description, comments, ..etc. ====
            final miniplayerBody = NamidaUiScaleBox(
              scale: innerScale,
              child: Obx(
                (context) {
                  final showLyrics = settings.enableLyrics.valueR && (Lyrics.inst.currentLyricsLRC.valueR != null || Lyrics.inst.currentLyricsText.valueR.text.isNotEmpty);
                  return Stack(
                    alignment: Alignment.bottomCenter, // bottom alignment is for touch absorber
                    children: [
                      // opacity: (percentage * 4 - 3).withMinimum(0),
                      CustomAnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: showLyrics
                            ? LongPressDetector(
                                key: const ValueKey('lyrics_on'),
                                onLongPress: () => Lyrics.inst.lrcViewKey.currentState?.enterFullScreen(),
                                child: LyricsLRCParsedView(
                                  key: Lyrics.inst.lrcViewKey,
                                  videoOrImage: const SizedBox(),
                                  canHoldToCopyLine: false,
                                  allowOverflow: false,
                                  blurColorMaskOpacity: 0.75,
                                  useSafeArea: false,
                                  isFullScreenView: true,
                                  fadesWithMiniplayer: true,
                                  canShowToggleFullscreenButton: false,
                                  verticalPadding: 64.0,
                                  bottomPadding: const SizedBox(height: kYTQueueSheetMinHeight),
                                  onCloseFullscreenButtonTap: () => Lyrics.inst.setLyricsViewEnabled(false),
                                ),
                              )
                            : KeyedSubtree(
                                key: const ValueKey('lyrics_off'),
                                child: Stack(
                                  children: [
                                    ObxO(
                                      rx: _isQueueFullyExpanded,
                                      builder: (context, isQueueFullyExpanded) => Visibility(
                                        maintainState: true,
                                        visible: !isQueueFullyExpanded,
                                        child: Listener(
                                          key: keys.bodyListener,
                                          onPointerMove: (event) {
                                            if (event.delta.dy > 0) {
                                              if (_scrollController.hasClients) {
                                                if (_scrollController.position.pixels <= 0) {
                                                  _updateCanScrollQueue(false);
                                                }
                                              }
                                            } else {
                                              if (_mpState == null || _mpState?.controller.value == 1) _updateCanScrollQueue(true);
                                            }
                                          },
                                          onPointerDown: (_) {
                                            cancelDimTimer();
                                            _updateCanScrollQueue(true);
                                          },
                                          onPointerUp: (_) {
                                            startDimTimer();
                                            _updateCanScrollQueue(true);
                                          },
                                          child: NamidaNavigatorWidget(
                                            navKey: NamidaNavigator.inst.ytMiniplayerCommentsPageKey,
                                            allowPop: false,
                                            restorationScopeId: currentId,
                                            pages: [
                                              MaterialPage(
                                                maintainState: true,
                                                child: infoBody,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: miniplayerDimWidget, // -- dimming
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      rightDragAbsorberWidget,
                    ],
                  );
                },
              ),
            );

            // -- follows the visible bottom edge, while the body stays laid out at full height.
            final queueChipLayer = NamidaUiScaleBox(
              scale: innerScale,
              child: ytMiniplayerQueueChip,
            );

            final titleChild = _YTCollapsedTitle(
              key: keys.titleChild,
              maxWidth: maxWidth,
            );

            final playPauseButtonChild = ObxO(
              rx: Player.inst.displayPlaying,
              builder: (context, playWhenReady) => Obx(
                (context) {
                  final isLoading = Player.inst.shouldShowLoadingIndicatorR;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      if (isLoading)
                        IgnorePointer(
                          child: NBuilder(
                            builder: (context, colors) => ThreeArchedCircle(
                              key: keys.buttonLoading,
                              color: defaultIconColor.resolve(colors).withOpacityExt(0.3),
                              size: 36.0,
                            ),
                          ),
                        ),
                      QueueAddedPill(
                        spot: QueueAddedPillSpot.ytPlayButton,
                        child: NamidaIconButton(
                          verticalPadding: 4.0,
                          horizontalPadding: 4.0,
                          onPressed: Player.inst.togglePlayPause,
                          icon: null,
                          child: CustomAnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: playWhenReady
                                ? NIcon(
                                    Broken.pause,
                                    color: defaultIconColor,
                                    key: const Key('pause'),
                                  )
                                : NIcon(
                                    Broken.play,
                                    color: defaultIconColor,
                                    key: const Key('play'),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
            final nextButton = NamidaIconButton(
              verticalPadding: 4.0,
              horizontalPadding: 4.0,
              icon: Broken.next,
              iconColor: defaultIconColor,
              onPressed: () {
                Player.inst.next();
              },
            );

            final videoWidget = NamidaVideoWidget(
              key: const ValueKey('nvw'),
              isLocal: false,
              disableControlsUnderPercentage: 0.5,
              onMinimizeTap: Dimensions.inst.miniplayerIsWideScreen ? null : () => MiniPlayerController.inst.ytMiniplayerKey.currentState?.animateToState(false),
              swipeUpToFullscreen: true,
            );

            return ObxO(
              rx: settings.enableBottomNavBar,
              builder: (context, enableBottomNavBar) => ObxO(
                rx: settings.dismissibleMiniplayer,
                builder: (context, dismissibleMiniplayer) => NamidaYTMiniplayer(
                  key: MiniPlayerController.inst.ytMiniplayerKey,
                  enforceExpanded: Dimensions.inst.miniplayerIsWideScreen,
                  duration: const Duration(milliseconds: 1000),
                  curve: Curves.easeOutExpo,
                  bottomMargin: 8.0 + (enableBottomNavBar ? kBottomNavigationBarHeight : 0.0) - 1.0, // -1 is just a clip ensurer.
                  minHeight: miniplayerHeight,
                  maxHeight: context.height,
                  bgColor: miniplayerBGColor,
                  displayBottomBGLayer: !enableBottomNavBar,
                  onDismiss: dismissibleMiniplayer ? _onDismiss : null,
                  onDismissing: (dismissPercentage) {
                    if (Player.inst.isPlaying.value) {
                      final maxVolume = Player.inst.userPlayerVolumeForItem;
                      Player.inst.setTemporaryVolume((dismissPercentage * maxVolume).clampDouble(0.0, maxVolume));
                    }
                  },
                  onHeightChange: (percentage) {
                    MiniPlayerController.inst.animateMiniplayer(percentage);
                  },
                  onExpandedStateChange: (isExpanded) {
                    MiniPlayerController.inst.setImmersiveMode(null);
                    HeatMapListener.onMiniplayerExpandedStateChange(isExpanded);
                  },
                  onAlternativePercentageExecute: () {
                    VideoController.inst.toggleFullScreenVideoView(
                      isLocal: false,
                      setOrientations: false,
                    );
                  },
                  builder: (percentage, reverseOpacityAnimation, expandedHeight) {
                    final geometry = _YTMiniplayerGeometry(percentage, maxWidth: maxWidth);
                    final bodyHeight = (expandedHeight - geometry.computeExpandedHeaderHeight()).withMinimum(0.0);

                    final headerRow = Row(
                      children: [
                        ListenableConstrainedBox(
                          constraints: geometry.spacingConstraints,
                        ),
                        ListenablePadding(
                          padding: geometry.thumbnailMargin,
                          child: ListenableConstrainedBox(
                            constraints: geometry.thumbnailConstraints,
                            child: ValueConditionBuilder(
                              listenable: percentage,
                              condition: _isCollapsed,
                              builder: (context, isCollapsed, child) => ClipRRect(
                                clipper: _RoundedRectClipper(geometry.thumbnailRadius),
                                // -- anti-aliased rrect clipping over the video texture is only worth it at rest.
                                clipBehavior: isCollapsed ? Clip.antiAlias : Clip.hardEdge,
                                child: child,
                              ),
                              child: ColoredBox(
                                color: Colors.black,
                                child: videoWidget,
                              ),
                            ),
                          ),
                        ),
                        FadeIgnoreTransition(
                          completelyKillWhenPossible: true,
                          opacity: reverseOpacityAnimation,
                          child: Row(
                            children: [
                              ListenableConstrainedBox(
                                constraints: geometry.spacingConstraints,
                              ),
                              ListenableConstrainedBox(
                                constraints: geometry.titleConstraints,
                                child: titleChild,
                              ),
                              ListenableConstrainedBox(
                                key: keys.titleButton2,
                                constraints: geometry.buttonConstraints,
                                child: playPauseButtonChild,
                              ),
                              ListenableConstrainedBox(
                                key: keys.titleButton3,
                                constraints: geometry.buttonConstraints,
                                child: nextButton,
                              ),
                              ListenableConstrainedBox(
                                constraints: geometry.spacingConstraints,
                              ),
                            ],
                          ),
                        ),
                      ],
                    );

                    return _MouseActivityListener(
                      onMouseActivity: _onMouseActivity,
                      child: Stack(
                        children: [
                          CustomMultiChildLayout(
                            delegate: _YTMiniplayerLayoutDelegate(bodyHeight: bodyHeight),
                            children: [
                              LayoutId(
                                id: _YTMiniplayerSlot.header,
                                child: headerRow,
                              ),
                              // -- kept mounted while collapsed: rebuilding the navigator, list & shimmers on the
                              // -- first drag frame was a guaranteed jank, and the comments subpage survives too.
                              LayoutId(
                                id: _YTMiniplayerSlot.body,
                                child: ValueConditionBuilder(
                                  listenable: percentage,
                                  condition: _isCollapsed,
                                  builder: (context, isCollapsed, child) => Visibility(
                                    maintainState: true,
                                    visible: !isCollapsed,
                                    child: child!,
                                  ),
                                  child: MediaQuery.removePadding(
                                    context: context,
                                    removeTop: true,
                                    child: miniplayerBody,
                                  ),
                                ),
                              ),
                              LayoutId(
                                id: _YTMiniplayerSlot.queueChip,
                                child: ValueConditionBuilder(
                                  listenable: percentage,
                                  condition: _isCollapsed,
                                  builder: (context, isCollapsed, child) => Visibility(
                                    maintainState: true,
                                    visible: !isCollapsed,
                                    child: child!,
                                  ),
                                  child: MediaQuery.removePadding(
                                    context: context,
                                    removeTop: true,
                                    child: queueChipLayer,
                                  ),
                                ),
                              ),
                              LayoutId(
                                id: _YTMiniplayerSlot.bodyCover,
                                child: IgnorePointer(
                                  child: FadeTransition(
                                    opacity: geometry.bodyCoverOpacity,
                                    child: ColoredBox(
                                      color: miniplayerBGColor.withOpacityExt(1.0),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Positioned(
                            top: 0.0,
                            left: 0.0,
                            right: 0.0,
                            child: ListenableTranslate(
                              offset: geometry.seekBarOffset,
                              child: seekReadyWidget,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  static bool _isCollapsed(double p) => p <= 0;
}

/// Per frame sizes of the player's header, as listenables for render objects so dragging it never rebuilds.
class _YTMiniplayerGeometry {
  final Animation<double> percentage;
  final double maxWidth;

  _YTMiniplayerGeometry(this.percentage, {required this.maxWidth});

  static const _spacing = 8.0;
  static const _buttonsSpace = 38.0 * 2;

  static double _expansionOf(double p) => (p * 2.8).clampDouble(0.0, 1.0);

  double _computeThumbnailWidth(double expansion) {
    final spacing = _spacing * (1 - expansion);
    return (_space2ForThumbnail + maxWidth * expansion).clampDouble(_space2ForThumbnail, maxWidth - spacing * 2);
  }

  /// the title row is gone by then, so it's only the thumbnail.
  double computeExpandedHeaderHeight() => _computeThumbnailWidth(1.0) * 9 / 16;

  late final spacingConstraints = percentage.drive(
    Animatable.fromCallback((p) => BoxConstraints.tightFor(width: _spacing * (1 - _expansionOf(p)))),
  );
  late final thumbnailMargin = percentage.drive(
    Animatable.fromCallback((p) => EdgeInsets.symmetric(vertical: 4.0 * (1 - _expansionOf(p)))),
  );
  late final thumbnailConstraints = percentage.drive(
    Animatable.fromCallback((p) {
      final width = _computeThumbnailWidth(_expansionOf(p));
      return BoxConstraints.tight(Size(width, width * 9 / 16));
    }),
  );
  late final thumbnailRadius = percentage.drive(
    Animatable.fromCallback((p) => (8.0 * (1 - _expansionOf(p))).multipliedRadius),
  );
  late final titleConstraints = percentage.drive(
    Animatable.fromCallback((p) {
      final expansion = _expansionOf(p);
      final inverse = 1 - expansion;
      final width = maxWidth - _computeThumbnailWidth(expansion) - _spacing * inverse * 3 - _buttonsSpace * inverse;
      return BoxConstraints.tightFor(width: width.clampDouble(0, maxWidth));
    }),
  );
  late final buttonConstraints = percentage.drive(
    Animatable.fromCallback((p) => BoxConstraints.tightFor(width: _buttonsSpace / 2 * (1 - _expansionOf(p)), height: kYoutubeMiniplayerHeight)),
  );
  late final seekBarOffset = percentage.drive(
    Animatable.fromCallback((p) {
      final expansion = _expansionOf(p);
      final inverse = 1 - expansion;
      final thumbnailHeight = _computeThumbnailWidth(expansion) * 9 / 16;
      final top =
          thumbnailHeight -
          (_extraPaddingForYTMiniplayer / 2 * inverse) -
          SeekReadyDimensions.barHeight +
          (SeekReadyDimensions.barHeight * (0.5 * inverse)) +
          (SeekReadyDimensions.progressBarHeight / 2);
      return Offset(0.0, top);
    }),
  );
  late final bodyCoverOpacity = percentage.drive(
    Animatable.fromCallback((p) => 1 - (p * 1.5 - 0.5).clampDouble(0.0, 1.0)),
  );
}

class _RoundedRectClipper extends CustomClipper<RRect> {
  final Animation<double> radius;

  _RoundedRectClipper(this.radius) : super(reclip: radius);

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius.value));

  @override
  bool shouldReclip(_RoundedRectClipper oldClipper) => oldClipper.radius != radius;
}

/// Lays the body out once at its full height below the header, so resizing the player only moves it.
/// Whatever has to follow the visible bottom edge gets the visible part instead.
class _YTMiniplayerLayoutDelegate extends MultiChildLayoutDelegate {
  final double bodyHeight;

  _YTMiniplayerLayoutDelegate({required this.bodyHeight});

  @override
  void performLayout(Size size) {
    final width = size.width;
    final headerSize = layoutChild(_YTMiniplayerSlot.header, BoxConstraints(maxWidth: width));
    final bodyOffset = Offset(0.0, headerSize.height);

    layoutChild(_YTMiniplayerSlot.body, BoxConstraints.tightFor(width: width, height: bodyHeight));
    positionChild(_YTMiniplayerSlot.body, bodyOffset);

    final visibleBodyHeight = (size.height - headerSize.height).withMinimum(0.0);
    final visibleBodyConstraints = BoxConstraints.tightFor(width: width, height: visibleBodyHeight);
    layoutChild(_YTMiniplayerSlot.queueChip, visibleBodyConstraints);
    positionChild(_YTMiniplayerSlot.queueChip, bodyOffset);
    layoutChild(_YTMiniplayerSlot.bodyCover, visibleBodyConstraints);
    positionChild(_YTMiniplayerSlot.bodyCover, bodyOffset);
  }

  @override
  bool shouldRelayout(_YTMiniplayerLayoutDelegate oldDelegate) => oldDelegate.bodyHeight != bodyHeight;
}

enum _YTMiniplayerSlot {
  header,
  body,
  queueChip,
  bodyCover,
}

class _YTMiniplayerKeys {
  final Key titleChild;
  final Key buttonLoading;
  final Key titleButton2;
  final Key titleButton3;
  final Key bodyListener;
  final Key bodyLazyLoadList;
  final Key bodyStack;
  final Key title;
  final Key buttons;
  final Key channel;
  final Key topCommentsHighlight;
  final Key feedShimmer;
  final Key feedlistShimmer;
  final Key feedlist;
  final Key commentsHeader;
  final Key commentsShimmer;
  final Key comments;

  _YTMiniplayerKeys(String id)
    : titleChild = Key("${id}_title_button1_child"),
      buttonLoading = Key("${id}_button_loading_child"),
      titleButton2 = Key("${id}_title_button2_child"),
      titleButton3 = Key("${id}_title_button3_child"),
      bodyListener = Key("${id}_body_listener"),
      bodyLazyLoadList = Key("${id}_body_lazy_load_list"),
      bodyStack = Key("${id}_body_stack"),
      title = Key("${id}_title"),
      buttons = Key("${id}_buttons"),
      channel = Key("${id}_channel"),
      topCommentsHighlight = Key("${id}_top_comments_highlight"),
      feedShimmer = Key("${id}_feed_shimmer"),
      feedlistShimmer = Key("${id}_feedlist_shimmer"),
      feedlist = Key("${id}_feedlist"),
      commentsHeader = Key("${id}_comments_header"),
      commentsShimmer = Key("${id}_comments_shimmer"),
      comments = Key("${id}_comments");
}

class _YTCollapsedTitle extends StatelessWidget {
  final double maxWidth;

  const _YTCollapsedTitle({
    super.key,
    required this.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    return ObxO(
      rx: YoutubeInfoController.current.currentVideoPage,
      builder: (context, page) => ObxO(
        rx: YoutubeInfoController.current.currentYTStreams,
        builder: (context, streams) => ObxO(
          rx: YoutubeInfoController.current.currentStreamInfo,
          builder: (context, streamInfo) {
            final videoInfoStream = streams?.info ?? streamInfo;
            final videoTitle = page?.videoInfo?.title ?? videoInfoStream?.title;
            final channelName = page?.channelInfo?.title ?? videoInfoStream?.channelName;
            final shimmerEnabledDummyContainer = page == null;
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NamidaDummyContainer(
                  borderRadius: 4.0,
                  height: 16.0,
                  shimmerEnabled: shimmerEnabledDummyContainer && videoTitle == null,
                  width: maxWidth - 24.0,
                  child: NamidaText(
                    videoTitle ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const NText(.medium, size: .s13p5, weight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 4.0),
                NamidaDummyContainer(
                  borderRadius: 4.0,
                  height: 10.0,
                  shimmerEnabled: shimmerEnabledDummyContainer && channelName == null,
                  width: maxWidth - 24.0 * 2,
                  child: NamidaText(
                    channelName ?? '',
                    style: const NText(.small, size: .s13, weight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _YTMiniplayerInfoBody extends StatelessWidget {
  final String currentId;
  final DownloadTaskVideoId currentIdTask;
  final _YTMiniplayerKeys keys;
  final Rx<bool> canScrollQueue;
  final ScrollController scrollController;
  final double maxWidth;
  final ThemeData mainTheme;
  final Rx<bool> isTitleExpanded;
  final Rx<int> numberOfRepeats;
  final ExpansibleController expansibleController;
  final YtVideoLikeManager videoLikeManager;
  final NColors defaultIconColor;
  final Rx<bool> shouldShowGlowUnderVideo;

  const _YTMiniplayerInfoBody({
    required this.currentId,
    required this.currentIdTask,
    required this.keys,
    required this.canScrollQueue,
    required this.scrollController,
    required this.maxWidth,
    required this.mainTheme,
    required this.isTitleExpanded,
    required this.numberOfRepeats,
    required this.expansibleController,
    required this.videoLikeManager,
    required this.defaultIconColor,
    required this.shouldShowGlowUnderVideo,
  });

  @override
  Widget build(BuildContext context) {
    const relatedThumbnailHeight = Dimensions.youtubeThumbnailHeight;
    const relatedThumbnailWidth = Dimensions.youtubeThumbnailWidth;
    const relatedThumbnailItemExtent = relatedThumbnailHeight + 8.0 * 2;

    const dummyVideoCard = YoutubeVideoCardDummy(
      shimmerEnabled: true, // this actually just to display dummy boxes
      thumbnailHeight: relatedThumbnailHeight,
      thumbnailWidth: relatedThumbnailWidth,
      displaythirdLineText: false,
    );

    return ObxO(
      rx: settings.youtube.topComments,
      builder: (context, ytTopComments) => ObxO(
        rx: YoutubeController.inst.downloadedFilesMap,
        builder: (context, _) {
          final downloadedFileExists = YoutubeController.inst.doesIDHasFileDownloaded(currentIdTask) != null;
          return ObxO(
            rx: YoutubeInfoController.current.currentYTStreams,
            builder: (context, streams) => ObxO(
              rx: YoutubeInfoController.current.currentStreamInfo,
              builder: (context, streamInfo) => ObxO(
                rx: YoutubeInfoController.current.isLoadingVideoPage,
                builder: (context, isLoadingVideoPage) => ObxO(
                  rx: YoutubeInfoController.current.currentVideoPage,
                  builder: (context, page) {
                    final shimmerEnabledDummyContainer = page == null;
                    final shimmerEnabled = isLoadingVideoPage && page == null;
                    final videoInfo = page?.videoInfo;
                    final videoInfoStream = streams?.info ?? streamInfo;
                    final channel = page?.channelInfo;

                    String? uploadDate;
                    String? uploadDateAgo;

                    DateTime? parsedDate =
                        videoInfoStream?.publishedAt.date ??
                        videoInfoStream?.publishDate.date ??
                        videoInfo?.publishedAt.accurateDate; // videoInfo?.publishedAt.date aint no way near accurate
                    bool accurateDate = true;
                    if (parsedDate == null) {
                      parsedDate = videoInfo?.publishedAt.date;
                      accurateDate = false;
                    }
                    if (parsedDate != null) {
                      if (accurateDate) uploadDate = parsedDate.dateFormattedOriginal;
                      uploadDateAgo = TimeAgoController.dateFromNow(parsedDate);
                    } else {
                      // uploadDateAgo = videoInfo?.publishedFromText; // warcrime
                    }
                    final videoTitle = videoInfo?.title ?? videoInfoStream?.title;
                    final channelName = channel?.title ?? videoInfoStream?.channelName;

                    final channelThumbnail = channel?.thumbnails.pick()?.url;
                    final channelIsVerified = channel?.isVerified ?? false;
                    final channelSubs = channel?.subscribersCount;
                    String? channelID = channel?.id ?? videoInfoStream?.channelId;
                    if (channelID == null || channelID.isEmpty) channelID = YoutubeInfoController.utils.getVideoChannelIDSync(currentId, checkFromStorage: false);

                    final videoViewCount = videoInfo?.viewsCount ?? videoInfoStream?.viewsCount;

                    final description = videoInfo?.description;
                    final descriptionWidget = description == null
                        ? null
                        : Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18.0),
                            child: YoutubeDescriptionWidget(
                              videoId: currentId,
                              content: description,
                            ),
                          );

                    final segments = page?.streamSegments;
                    final videoDurationSeconds = videoInfoStream?.durSeconds;
                    final segmentsRow = segments != null && segments.isNotEmpty
                        ? _StreamSegmentsRow(
                            key: ValueKey(currentId),
                            videoId: currentId,
                            segments: segments,
                            videoDurationMS: videoDurationSeconds == null ? null : videoDurationSeconds * 1000,
                          )
                        : null;
                    final epansionTileChildren = descriptionWidget != null || segmentsRow != null
                        ? [
                            const SizedBox(height: 12.0),
                            ?segmentsRow,
                            if (segmentsRow != null && descriptionWidget != null) const SizedBox(height: 12.0),
                            ?descriptionWidget,
                            const SizedBox(height: 12.0),
                          ]
                        : null;

                    return _YTPlayerInnerPage(
                      canScrollQueue: canScrollQueue,
                      currentId: currentId,
                      keys: keys,
                      scrollController: scrollController,
                      shimmerEnabled: shimmerEnabled,
                      shimmerEnabledDummyContainer: shimmerEnabledDummyContainer,
                      ytTopComments: ytTopComments,
                      videoTitle: videoTitle,
                      mainTheme: mainTheme,
                      isTitleExpanded: isTitleExpanded,
                      numberOfRepeats: numberOfRepeats,
                      uploadDate: uploadDate,
                      uploadDateAgo: uploadDateAgo,
                      maxWidth: maxWidth,
                      videoViewCount: videoViewCount,
                      expansibleController: expansibleController,
                      epansionTileChildren: epansionTileChildren,
                      videoLikeManager: videoLikeManager,
                      videoInfo: videoInfo,
                      currentIdTask: currentIdTask,
                      downloadedFileExists: downloadedFileExists,
                      channelName: channelName,
                      channelThumbnail: channelThumbnail,
                      channelSubs: channelSubs,
                      channel: channel,
                      channelID: channelID,
                      channelIsVerified: channelIsVerified,
                      defaultIconColor: defaultIconColor,
                      dummyVideoCard: dummyVideoCard,
                      relatedThumbnailItemExtent: relatedThumbnailItemExtent,
                      relatedThumbnailHeight: relatedThumbnailHeight,
                      relatedThumbnailWidth: relatedThumbnailWidth,
                      shouldShowGlowUnderVideo: shouldShowGlowUnderVideo,
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _YTPlayerInnerPage extends StatelessWidget {
  final Rx<bool> canScrollQueue;
  final String currentId;
  final _YTMiniplayerKeys keys;
  final ScrollController _scrollController;
  final bool shimmerEnabled;
  final bool shimmerEnabledDummyContainer;
  final bool ytTopComments;
  final String? videoTitle;
  final ThemeData mainTheme;
  final Rx<bool> _isTitleExpanded;
  final Rx<int> _numberOfRepeats;
  final String? uploadDate;
  final String? uploadDateAgo;
  final double maxWidth;
  final int? videoViewCount;
  final ExpansibleController? expansibleController;
  final List<Widget>? epansionTileChildren;
  final YtVideoLikeManager _videoLikeManager;
  final YoutiPieVideoInfo? videoInfo;
  final DownloadTaskVideoId currentIdTask;
  final bool downloadedFileExists;
  final String? channelName;
  final String? channelThumbnail;
  final int? channelSubs;
  final YoutiPieChannelInfo? channel;
  final String? channelID;
  final bool channelIsVerified;
  final NColors defaultIconColor;
  final YoutubeVideoCardDummy dummyVideoCard;
  final double relatedThumbnailItemExtent;
  final double relatedThumbnailHeight;
  final double relatedThumbnailWidth;
  final Rx<bool> _shouldShowGlowUnderVideo;

  const _YTPlayerInnerPage({
    required this.canScrollQueue,
    required this.currentId,
    required this.keys,
    required this._scrollController,
    required this.shimmerEnabled,
    required this.videoTitle,
    required this.mainTheme,
    required this._isTitleExpanded,
    required this._numberOfRepeats,
    required this.uploadDate,
    required this.uploadDateAgo,
    required this.maxWidth,
    required this.shimmerEnabledDummyContainer,
    required this.videoViewCount,
    required this.expansibleController,
    required this.epansionTileChildren,
    required this._videoLikeManager,
    required this.videoInfo,
    required this.currentIdTask,
    required this.downloadedFileExists,
    required this.channelName,
    required this.channelThumbnail,
    required this.channelSubs,
    required this.channel,
    required this.channelID,
    required this.channelIsVerified,
    required this.defaultIconColor,
    required this.dummyVideoCard,
    required this.relatedThumbnailItemExtent,
    required this.ytTopComments,
    required this.relatedThumbnailHeight,
    required this.relatedThumbnailWidth,
    required this._shouldShowGlowUnderVideo,
  });

  Future<bool> _onLikeTap({
    required bool isLiked,
    required NamidaLoadingController loadingController,
  }) {
    return _videoLikeManager.onLikeClicked(
      YTVideoLikeParamters(
        isActive: isLiked,
        action: isLiked ? LikeAction.removeLike : LikeAction.addLike,
        onStart: loadingController.startLoading,
        onEnd: loadingController.stopLoading,
      ),
    );
  }

  Future<bool> _onDislikeTap({
    required bool isDisLiked,
    required NamidaLoadingController loadingController,
  }) {
    return _videoLikeManager.onDisLikeClicked(
      YTVideoLikeParamters(
        isActive: isDisLiked,
        action: isDisLiked ? LikeAction.removeDislike : LikeAction.addDislike,
        onStart: loadingController.startLoading,
        onEnd: loadingController.stopLoading,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final videoViewCount = this.videoViewCount;
    final channelSubs = this.channelSubs;
    final channelID = this.channelID;
    late final videoFeather = _VideoFeather(
      key: const Key('actual_glow'),
      height: 48.0,
      color: mainTheme.scaffoldBackgroundColor,
    );
    final body = VideoTilePropertiesProvider(
      configs: const VideoTilePropertiesConfigs(
        queueSource: QueueSourceYoutubeID.ytRelatedVideos,
        showMoreIcon: true,
      ),
      builder: (properties) => LazyLoadListView(
        key: keys.bodyLazyLoadList,
        onReachingEnd: ytTopComments
            ? () => YoutubeInfoController.current.updateCurrentRelatedVideos(currentId)
            : () => YoutubeInfoController.current.updateCurrentComments(currentId),
        extend: 400,
        scrollController: _scrollController,
        listview: (controller) {
          final slivers = <Widget>[
            // --START-- title & subtitle
            SliverToBoxAdapter(
              key: keys.title,
              child: ShimmerWrapper(
                shimmerDurationMS: 550,
                shimmerDelayMS: 250,
                shimmerEnabled: shimmerEnabled && videoTitle == null,
                child: _VideoTitleExpansionTile(
                  controller: expansibleController,
                  // key: Key(currentId),
                  onExpansionChanged: (value) => _isTitleExpanded.value = value,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ObxO(
                        rx: YoutubeHistoryController.inst.topTracksMapListens,
                        builder: (context, topTracksMapListens) {
                          final videoListens = topTracksMapListens[currentId] ?? [];
                          if (videoListens.isEmpty) return const SizedBox();
                          return NamidaInkWell(
                            borderRadius: 6.0,
                            bgColor: NColors.fixed(CurrentColor.inst.miniplayerColor.withOpacityExt(0.7)),
                            onTap: () {
                              showVideoListensDialog(currentId);
                            },
                            padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
                            child: NamidaText(
                              videoListens.length.formatDecimal(),
                              style: NText.small,
                              color: NColors.fixed(Colors.white.withOpacityExt(0.6)),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8.0),
                      NamidaPopupWrapper(
                        onPop: () {
                          _numberOfRepeats.value = 1;
                        },
                        childrenDefault: () => YTUtils.getVideoCardMenuItemsForCurrentlyPlaying(
                          queueSource: QueueSourceYoutubeID.ytPlayerQueue,
                          numberOfRepeats: _numberOfRepeats,
                          videoId: currentId,
                          videoTitle: videoTitle,
                          channelID: null,
                          displayGoToChannel: false,
                          displayCopyUrl: false,
                        ),
                        child: const Icon(
                          Broken.arrow_down_2,
                          size: 20.0,
                        ),
                      ),
                    ],
                  ),
                  title: ObxO(
                    rx: _isTitleExpanded,
                    builder: (context, isTitleExpanded) {
                      // String? dateToShow;
                      // if (isTitleExpanded) {
                      //   dateToShow = uploadDate ?? uploadDateAgo;
                      // } else {
                      //   dateToShow = uploadDateAgo ?? uploadDate;
                      // }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          NamidaDummyContainer(
                            width: maxWidth * 0.8,
                            height: 24.0,
                            borderRadius: 6.0,
                            shimmerEnabled: shimmerEnabledDummyContainer && videoTitle == null,
                            child: NamidaText(
                              videoTitle ?? '',
                              maxLines: isTitleExpanded ? 6 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: NText.large,
                            ),
                          ),
                          const SizedBox(height: 6.0),
                          NamidaDummyContainer(
                            width: maxWidth * 0.4,
                            height: 12.0,
                            shimmerEnabled: shimmerEnabledDummyContainer && videoViewCount == null && uploadDateAgo == null && uploadDate == null,
                            child: IgnorePointer(
                              child: Row(
                                mainAxisSize: .min,
                                children:
                                    [
                                          if (videoViewCount != null) (videoViewCount.formatDecimalShort(), Broken.eye),
                                          if (uploadDate != null) (uploadDate!, Broken.calendar), // keep date first cuz width more stable
                                          if (uploadDateAgo != null) (uploadDateAgo!, Broken.clock),
                                        ]
                                        .map(
                                          (info) => Flexible(
                                            child: FittedBox(
                                              fit: .scaleDown,
                                              child: NamidaInkWell(
                                                borderRadius: 6.0,
                                                bgColor: const NColors(.card, opacity: 0.5),
                                                padding: const EdgeInsetsGeometry.symmetric(horizontal: 6.0, vertical: 4.0),
                                                onTap: null,
                                                child: Row(
                                                  mainAxisSize: .min,
                                                  children: [
                                                    NIcon(
                                                      info.$2,
                                                      size: 12.0,
                                                      color: NColors.textSmall,
                                                    ),
                                                    const SizedBox(width: 4.0),
                                                    NamidaText(
                                                      info.$1,
                                                      style: const NText(.small, size: .s12, weight: FontWeight.w500),
                                                      softWrap: false,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        )
                                        .addSeparators(separator: const SizedBox(width: 4.0))
                                        .toFixedList(),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  children: epansionTileChildren ?? const <Widget>[],
                ),
              ),
            ),

            // --END-- title & subtitle

            // --START-- buttons
            SliverToBoxAdapter(
              key: keys.buttons,
              child: ShimmerWrapper(
                shimmerDurationMS: 550,
                shimmerDelayMS: 250,
                shimmerEnabled: shimmerEnabled,
                child: SizedBox(
                  width: maxWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Flexible(
                        flex: 1,
                        fit: FlexFit.tight,
                        child: SizedBox(),
                      ),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.tight, // -- imp
                        child: NamidaLoadingControllerProvider(
                          builder: (likeLoadingController) => ObxO(
                            rx: _videoLikeManager.currentVideoLikeStatus,
                            builder: (context, currentLikeStatus) {
                              final isUserLiked = currentLikeStatus == LikeStatus.liked;
                              final videoLikeCount = (isUserLiked ? 1 : 0) + (videoInfo?.engagement?.likesCount ?? 0);
                              return ObxO(
                                rx: _isTitleExpanded,
                                builder: (context, isTitleExpanded) => SmallYTActionButton(
                                  title: shimmerEnabled
                                      ? null
                                      : videoLikeCount < 1
                                      ? lang.like
                                      : videoLikeCount.formatDecimalShort(isTitleExpanded),
                                  icon: Broken.like_1,
                                  smallIconWidget: NamidaLoadingSwitcher(
                                    controller: likeLoadingController,
                                    builder: (likeLoadingController) => NBuilder(
                                      builder: (context, colors) => NamidaRawLikeButton(
                                        isLiked: isUserLiked,
                                        likedIcon: Broken.like_filled,
                                        normalIcon: Broken.like_1,
                                        disabledColor: colors.icon,
                                        size: 24.0,
                                        removeConfirmationAction: null, // manually managed
                                        onTap: (isLiked) => _onLikeTap(
                                          isLiked: isLiked,
                                          loadingController: likeLoadingController,
                                        ),
                                      ),
                                    ),
                                  ),
                                  onPressed: () => _onLikeTap(
                                    isLiked: isUserLiked,
                                    loadingController: likeLoadingController,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 2.0),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.tight,
                        child: NamidaLoadingControllerProvider(
                          builder: (dislikeLoadingController) => ObxO(
                            rx: YoutubeInfoController.current.currentDislikeCount,
                            builder: (context, videoDislikeCount) => ObxO(
                              rx: _videoLikeManager.currentVideoLikeStatus,
                              builder: (context, currentLikeStatus) {
                                final isUserDisLiked = currentLikeStatus == LikeStatus.disliked;
                                return ObxO(
                                  rx: _isTitleExpanded,
                                  builder: (context, isTitleExpanded) => SmallYTActionButton(
                                    title: (videoDislikeCount ?? 0) < 1 ? lang.dislike : videoDislikeCount?.formatDecimalShort(isTitleExpanded) ?? '?',
                                    icon: Broken.dislike,
                                    smallIconWidget: NamidaLoadingSwitcher(
                                      controller: dislikeLoadingController,
                                      builder: (dislikeLoadingController) => NBuilder(
                                        builder: (context, colors) => NamidaRawLikeButton(
                                          isLiked: isUserDisLiked,
                                          likedIcon: Broken.dislike_filled,
                                          normalIcon: Broken.dislike,
                                          disabledColor: colors.icon,
                                          size: 24.0,
                                          removeConfirmationAction: null, // manually managed
                                          onTap: (isDisLiked) => _onDislikeTap(
                                            isDisLiked: isDisLiked,
                                            loadingController: dislikeLoadingController,
                                          ),
                                        ),
                                      ),
                                    ),
                                    onPressed: () => _onDislikeTap(
                                      isDisLiked: isUserDisLiked,
                                      loadingController: dislikeLoadingController,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2.0),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.tight,
                        child: SmallYTActionButton(
                          title: lang.share,
                          icon: Broken.share,
                          onPressed: () {
                            final url = videoInfo?.buildUrl() ?? YTUrlUtils.buildVideoUrl(currentId);
                            NamidaUtils.shareUri(url);
                          },
                        ),
                      ),
                      const SizedBox(width: 2.0),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.tight,
                        child: SmallYTActionButton(
                          title: lang.refresh,
                          icon: Broken.refresh,
                          onPressed: () async {
                            await YoutubeInfoController.current.updateVideoPage(
                              currentId,
                              requestPage: true,
                              requestComments: true,
                            );
                            if (settings.youtube.sponsorBlockSettings.value.enabled) {
                              await SponsorBlockController.inst.updateSegments(
                                currentId,
                                forceRequest: true,
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 2.0),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.tight,
                        child: Obx(
                          (context) {
                            final audioProgress = YoutubeController.inst.downloadsAudioProgressMap[currentIdTask]?.values.firstOrNull;
                            final audioPercText = audioProgress?.percentageText(prefix: lang.audio);
                            final videoProgress = YoutubeController.inst.downloadsVideoProgressMap[currentIdTask]?.values.firstOrNull;
                            final videoPercText = videoProgress?.percentageText(prefix: lang.video);

                            final isDownloading = YoutubeController.inst.isDownloading[currentIdTask]?.values.any((element) => element) == true;

                            final wasDownloading = videoProgress != null || audioProgress != null;
                            final icon = (wasDownloading && !isDownloading)
                                ? Broken.play_circle
                                : wasDownloading
                                ? Broken.pause_circle
                                : downloadedFileExists
                                ? Broken.tick_circle
                                : Broken.import;
                            return SmallYTActionButton(
                              titleWidget: videoPercText == null && audioPercText == null && isDownloading ? const LoadingIndicator() : null,
                              title: videoPercText ?? audioPercText ?? lang.download,
                              icon: icon,
                              // iconWidget: kEnableFancyAnimations
                              //     ? CAMorphCheckIcon(
                              //         icon: icon,
                              //         isSuccess: icon == Broken.tick_circle,
                              //         identity: currentId,
                              //       )
                              //     : null,
                              onLongPress: () async => await showDownloadVideoBottomSheet(
                                videoId: currentId,
                                originalIndex: null,
                                totalLength: null,
                                playlistId: null,
                                streamInfoItem: null,
                              ),
                              onPressed: () async {
                                if (isDownloading) {
                                  YoutubeController.inst.pauseDownloadTask(
                                    itemsConfig: [],
                                    videosIds: [currentIdTask],
                                    groupName: const DownloadTaskGroupName.defaulty(),
                                  );
                                } else if (wasDownloading) {
                                  YoutubeController.inst.resumeDownloadTaskForIDs(
                                    videosIds: [currentIdTask],
                                    groupName: const DownloadTaskGroupName.defaulty(),
                                  );
                                } else {
                                  await showDownloadVideoBottomSheet(
                                    videoId: currentId,
                                    originalIndex: null,
                                    totalLength: null,
                                    playlistId: null,
                                    streamInfoItem: null,
                                  );
                                }
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 2.0),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.tight,
                        child: SmallYTActionButton(
                          title: lang.save,
                          icon: Broken.music_playlist,
                          onPressed: () => showAddToPlaylistSheet(
                            ids: [currentId],
                            idsNamesLookup: {
                              currentId: videoTitle ?? '',
                            },
                          ),
                        ),
                      ),
                      const Flexible(
                        flex: 1,
                        fit: FlexFit.tight,
                        child: SizedBox(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(top: 24.0)),
            // --END- buttons

            // --START- channel
            SliverToBoxAdapter(
              key: keys.channel,
              child: ShimmerWrapper(
                shimmerDurationMS: 550,
                shimmerDelayMS: 250,
                shimmerEnabled: shimmerEnabled && (channelName == null || channelThumbnail == null || channelSubs == null),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () async {
                      final channelInfo = channel ?? YoutubeInfoController.current.currentVideoPage.value?.channelInfo;
                      String? chid = channel?.id ?? YoutubeInfoController.current.currentVideoPage.value?.channelInfo?.id;
                      if (chid == null || chid.isEmpty) {
                        chid = await YoutubeInfoController.utils.getVideoChannelID(currentId);
                      }
                      if (chid != null) {
                        YTChannelSubpage(channelID: chid, channel: channelInfo).navigate();
                      }
                    },
                    child: LayoutWidthProvider(
                      builder: (context, maxWidth) {
                        final partThumbMaxWidth = maxWidth * 0.15;
                        final partTextMaxWidth = maxWidth * 0.62 - (partThumbMaxWidth / 2);
                        final partButtonMaxWidth = maxWidth * 0.38 - (partThumbMaxWidth / 2);

                        final channelThumbSize = 42.0.withMaximum(partThumbMaxWidth);
                        return Row(
                          children: [
                            const SizedBox(width: 16.0),
                            NamidaDummyContainer(
                              width: channelThumbSize,
                              height: channelThumbSize,
                              borderRadius: 100.0,
                              shimmerEnabled: channelThumbnail == null && (channelID == null || channelID.isEmpty),
                              child: YoutubeThumbnail(
                                type: ThumbnailType.channel,
                                key: Key("${channelThumbnail}_$channelID"),
                                isImportantInCache: true,
                                customUrl: channelThumbnail,
                                width: channelThumbSize,
                                height: channelThumbSize,
                                isCircle: true,
                              ),
                            ),
                            const SizedBox(width: 8.0),
                            Expanded(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: partTextMaxWidth),
                                child: FittedBox(
                                  alignment: Alignment.centerLeft,
                                  fit: BoxFit.scaleDown,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          NamidaDummyContainer(
                                            width: 114.0,
                                            height: 12.0,
                                            borderRadius: 4.0,
                                            shimmerEnabled: channelName == null,
                                            child: NamidaText(
                                              channelName ?? '',
                                              style: const NText(.medium, size: .s13p5),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.start,
                                            ),
                                          ),
                                          if (channelIsVerified) ...[
                                            const SizedBox(width: 4.0),
                                            const Icon(
                                              Broken.shield_tick,
                                              size: 12.0,
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2.0),
                                      NamidaDummyContainer(
                                        width: 92.0,
                                        height: 10.0,
                                        borderRadius: 4.0,
                                        shimmerEnabled: channelSubs == null,
                                        child: ObxO(
                                          rx: _isTitleExpanded,
                                          builder: (context, isTitleExpanded) => NamidaText(
                                            channelSubs == null ? '? ${lang.subscribers}' : channelSubs.displaySubscribersKeywordShort,
                                            style: const NText(.small, size: .s12),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12.0),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: partButtonMaxWidth),
                              child: FittedBox(
                                alignment: Alignment.centerRight,
                                fit: BoxFit.scaleDown,
                                child: YTSubscribeButton(
                                  channelID: channelID,
                                  mainChannelInfo: YoutubeInfoController.current.currentChannelPage,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12.0),
                            const SizedBox(width: 6.0),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(top: 4.0)),
            // --END-- channel

            // --SRART-- top comments
            const SliverPadding(padding: EdgeInsets.only(top: 4.0)),

            if (ytTopComments)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: ObxO(
                    rx: YoutubeInfoController.current.currentComments,
                    builder: (context, comments) => ShimmerWrapper(
                      shimmerEnabled: shimmerEnabled && (comments == null || comments.isEmpty),
                      child: NamidaInkWell(
                        key: keys.topCommentsHighlight,
                        bgColor: NColors.custom((c) => Color.alphaBlend(c.scaffold.withOpacityExt(0.4), c.card)),
                        margin: const EdgeInsets.symmetric(horizontal: 18.0),
                        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                        onTap: () {
                          NamidaNavigator.inst.isInYTCommentsSubpage = true;
                          NamidaNavigator.inst.ytMiniplayerCommentsPageKey.currentState?.pushPage(
                            const YTMiniplayerCommentsSubpage(),
                            params: const NamPackPushPageParams(
                              maintainState: true, // vip to maintain scroll offset
                            ),
                          );
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.start,
                              children: [
                                const Icon(
                                  Broken.document,
                                  size: 16.0,
                                ),
                                const SizedBox(width: 8.0),
                                Expanded(
                                  child: NamidaText(
                                    [
                                      lang.comments,
                                      if (comments?.commentsCount != null) comments!.commentsCount!.formatDecimalShort(),
                                    ].join(' • '),
                                    style: NText.small,
                                    textAlign: TextAlign.start,
                                  ),
                                ),
                                ObxO(
                                  rx: YoutubeInfoController.current.isCurrentCommentsFromCache,
                                  builder: (context, commFromCache) {
                                    commFromCache ??= false;
                                    return NamidaIconButton(
                                      horizontalPadding: 0.0,
                                      tooltip: commFromCache ? () => lang.cache : null,
                                      icon: Broken.refresh,
                                      iconSize: 22.0,
                                      onPressed: () async => await YoutubeInfoController.current.updateCurrentComments(
                                        currentId,
                                        newSortType: YoutubeMiniplayerUiController.inst.currentCommentSort.value,
                                        initial: true,
                                      ),
                                      child: commFromCache
                                          ? StackedIcon(
                                              baseIcon: Broken.refresh,
                                              secondaryIcon: Broken.global,
                                              iconSize: 20.0,
                                              secondaryIconSize: 12.0,
                                              baseIconColor: defaultIconColor,
                                              secondaryIconColor: defaultIconColor,
                                            )
                                          : NIcon(
                                              Broken.refresh,
                                              color: defaultIconColor,
                                              size: 20.0,
                                            ),
                                    );
                                  },
                                ),
                              ],
                            ),
                            const NamidaContainerDivider(margin: EdgeInsets.symmetric(vertical: 4.0)),
                            ObxO(
                              rx: YoutubeInfoController.current.isLoadingInitialComments,
                              builder: (context, loading) => ShimmerWrapper(
                                shimmerEnabled: loading,
                                child: YTCommentCardCompact(comment: loading ? null : comments?.items.firstOrNull),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            const SliverPadding(padding: EdgeInsets.only(top: 8.0)),

            ObxO(
              rx: YoutubeInfoController.current.currentRelatedVideos,
              builder: (context, currentRelatedVideos) =>
                  currentRelatedVideos ==
                      null // we display dummy boxes but shimmer would be disabled
                  ? SliverToBoxAdapter(
                      key: keys.feedShimmer,
                      child: ShimmerWrapper(
                        transparent: false,
                        shimmerEnabled: shimmerEnabled,
                        child: SuperSmoothListView.builder(
                          padding: EdgeInsets.zero,
                          key: keys.feedlistShimmer,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: 15,
                          shrinkWrap: true,
                          itemBuilder: (_, _) => dummyVideoCard,
                        ),
                      ),
                    )
                  : ObxO(
                      rx: settings.youtube.ytVisibleShorts,
                      builder: (context, visibleShorts) {
                        final isShortsVisible = visibleShorts[YTVisibleShortPlaces.relatedVideos] ?? true;
                        return ObxO(
                          rx: settings.youtube.ytVisibleMixes,
                          builder: (context, visibleMixes) {
                            final isMixesVisible = visibleMixes[YTVisibleMixesPlaces.relatedVideos] ?? true;
                            return SliverVariedExtentList.builder(
                              key: keys.feedlist,
                              itemExtentBuilder: (index, dimensions) {
                                if (isShortsVisible) {
                                  if (currentRelatedVideos.shortsSection.relatedItemsShortsData[index] != null) {
                                    return 64.0 * 3;
                                  } else if (currentRelatedVideos.shortsSection.shortsIndicesLookup[index] == true) {
                                    return 0;
                                  }
                                }

                                final item = currentRelatedVideos.items[index];
                                if (!isShortsVisible && item.isShortContent) return 0;
                                if (!isMixesVisible && item.isMixPlaylist) return 0;
                                return relatedThumbnailItemExtent;
                              },
                              itemCount: currentRelatedVideos.items.length,
                              itemBuilder: (context, index) {
                                final shortsData = currentRelatedVideos.shortsSection;

                                final shortSection = shortsData.relatedItemsShortsData[index];
                                if (shortSection != null) {
                                  if (isShortsVisible == false) return const SizedBox();
                                  const height = 64.0 * 3;
                                  const width = height * (9 / 16 * 1.2);
                                  const hPadding = 4.0;
                                  return SizedBox(
                                    height: height,
                                    child: SuperSmoothListView.builder(
                                      padding: const EdgeInsets.symmetric(vertical: 24.0 / 6, horizontal: 4.0),
                                      scrollDirection: Axis.horizontal,
                                      itemExtent: width + hPadding * 2,
                                      itemCount: shortSection.length,
                                      itemBuilder: (context, index) {
                                        final shortIndex = shortSection[index];
                                        final short = shortsData.getAsShort(currentRelatedVideos.items[shortIndex]);
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: hPadding),
                                          child: YoutubeShortVideoTallCard(
                                            queueSource: QueueSourceYoutubeID.ytRelatedVideos,
                                            index: index,
                                            short: short,
                                            thumbnailWidth: width,
                                            thumbnailHeight: height,
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                }
                                if (shortsData.shortsIndicesLookup[index] == true) {
                                  return const SizedBox.shrink();
                                }

                                final item = currentRelatedVideos.items[index];
                                if (!isShortsVisible && item.isShortContent) return const SizedBox.shrink();
                                if (!isMixesVisible && item.isMixPlaylist) return const SizedBox.shrink();

                                return switch (item.runtimeType) {
                                  const (StreamInfoItem) => YoutubeVideoCard(
                                    properties: properties,
                                    key: Key((item as StreamInfoItem).id),
                                    thumbnailHeight: relatedThumbnailHeight,
                                    thumbnailWidth: relatedThumbnailWidth,
                                    isImageImportantInCache: false,
                                    video: item,
                                    playlistID: null,
                                  ),
                                  const (StreamInfoItemShort) => YoutubeShortVideoCard(
                                    queueSource: QueueSourceYoutubeID.ytRelatedVideos,
                                    key: Key("${(item as StreamInfoItemShort?)?.id}"),
                                    thumbnailHeight: relatedThumbnailHeight,
                                    thumbnailWidth: relatedThumbnailWidth,
                                    short: item as StreamInfoItemShort,
                                    playlistID: null,
                                  ),
                                  const (PlaylistInfoItem) => YoutubePlaylistCard(
                                    queueSource: QueueSourceYoutubeID.ytRelatedVideos,
                                    key: Key((item as PlaylistInfoItem).id),
                                    thumbnailHeight: relatedThumbnailHeight,
                                    thumbnailWidth: relatedThumbnailWidth,
                                    playlist: item,
                                    subtitle: item.subtitle,
                                    playOnTap: true,
                                    firstVideoID: item.initialVideos.firstOrNull?.id,
                                    isMixPlaylist: item.isMix,
                                  ),
                                  _ => dummyVideoCard,
                                };
                              },
                            );
                          },
                        );
                      },
                    ),
            ),

            if (!ytTopComments) _RelatedVideosLoadMoreButton(videoId: currentId),

            const SliverPadding(padding: EdgeInsets.only(top: 12.0)),

            // --START-- Comments
            if (!ytTopComments)
              SliverToBoxAdapter(
                key: keys.commentsHeader,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8.0),
                  child: YoutubeCommentsHeader(
                    displayBackButton: false,
                  ),
                ),
              ),
            if (!ytTopComments)
              ObxO(
                rx: YoutubeInfoController.current.isLoadingInitialComments,
                builder: (context, loadingInitial) => loadingInitial
                    ? SliverToBoxAdapter(
                        key: keys.commentsShimmer,
                        child: ShimmerWrapper(
                          transparent: false,
                          shimmerEnabled: true,
                          child: SuperSmoothListView.builder(
                            padding: EdgeInsets.zero,
                            // key: Key(currentId),
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: 10,
                            shrinkWrap: true,
                            itemBuilder: (context, index) {
                              return const YTCommentCard(
                                margin: EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
                                comment: null,
                                mainList: null,
                                videoId: null,
                              );
                            },
                          ),
                        ),
                      )
                    : ObxO(
                        rx: YoutubeInfoController.current.currentComments,
                        builder: (context, comments) => comments == null
                            ? const SliverToBoxAdapter()
                            : SuperSliverList.builder(
                                key: keys.comments,
                                itemCount: comments.length,
                                itemBuilder: (context, i) {
                                  final comment = comments[i];
                                  return YTCommentCard(
                                    key: Key("${comment == null}_${comment?.commentId}"),
                                    margin: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
                                    comment: comment,
                                    mainList: () => comments,
                                    videoId: currentId,
                                  );
                                },
                              ),
                      ),
              ),
            if (!ytTopComments)
              ObxO(
                rx: YoutubeInfoController.current.isLoadingMoreComments,
                builder: (context, loadingMoreComments) => loadingMoreComments
                    ? const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(12.0),
                          child: Center(
                            child: LoadingIndicator(),
                          ),
                        ),
                      )
                    : const SliverToBoxAdapter(),
              ),

            const SliverPadding(padding: EdgeInsets.only(bottom: kYTQueueSheetMinHeight)),
          ];
          return Stack(
            key: keys.bodyStack,
            children: [
              const Positioned.fill(
                child: NamidaMascotBackground.youtubePlayer(),
              ),
              // -- swapping physics mid-gesture is what hands the drag over to the sheet, the slivers
              // -- themselves are reused as-is.
              ObxO(
                rx: canScrollQueue,
                builder: (context, canScrollQueue) => SmoothCustomScrollView(
                  // key: PageStorageKey(currentId), // duplicate errors
                  physics: canScrollQueue ? const ClampingScrollPhysicsModified() : const NeverScrollableScrollPhysics(),
                  controller: controller,
                  slivers: slivers,
                ),
              ),
              ObxO(
                rx: _shouldShowGlowUnderVideo,
                builder: (context, shouldShowGlowUnderVideo) => CustomAnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: shouldShowGlowUnderVideo ? videoFeather : const SizedBox(key: Key('empty_glow')),
                ),
              ),
            ],
          );
        },
      ),
    );
    return ObxO(
      rx: canScrollQueue,
      builder: (context, canScrollQueue) => IgnorePointer(
        ignoring: !canScrollQueue,
        child: body,
      ),
    );
  }
}

class _RelatedVideosLoadMoreButton extends StatelessWidget {
  final String videoId;

  const _RelatedVideosLoadMoreButton({required this.videoId});

  @override
  Widget build(BuildContext context) {
    return ObxO(
      rx: YoutubeInfoController.current.currentRelatedVideos,
      builder: (context, relatedVideos) {
        if (relatedVideos == null || !relatedVideos.canFetchNext) return const SliverToBoxAdapter();
        return SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 8.0),
            child: ObxO(
              rx: YoutubeInfoController.current.isLoadingMoreRelatedVideos,
              builder: (context, isLoading) => NamidaInkWellButton(
                icon: Broken.arrow_down_2,
                text: lang.showMore,
                enabled: !isLoading,
                showLoadingWhenDisabled: isLoading,
                centered: true,
                onTap: () => YoutubeInfoController.current.updateCurrentRelatedVideos(videoId),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// by claude
class _VideoFeather extends StatelessWidget {
  final Color color;
  final double height;

  const _VideoFeather({
    super.key,
    required this.color,
    this.height = 28.0,
  });

  static const _alphas = <double>[1.0, 0.99144, 0.94208, 0.83692, 0.68256, 0.5, 0.31744, 0.16308, 0.05792, 0.00856, 0.0];
  static const _stops = <double>[0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0];

  static final _decorations = <Color, BoxDecoration>{};

  static BoxDecoration _decorationFor(Color color) {
    return _decorations[color] ??= BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [for (final a in _alphas) color.withValues(alpha: a)],
        stops: _stops,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: _decorationFor(color),
        child: SizedBox(
          height: height,
          width: double.infinity,
        ),
      ),
    );
  }
}

class _MouseActivityListener extends StatelessWidget {
  final void Function(PointerEvent event) onMouseActivity;
  final Widget child;

  const _MouseActivityListener({
    required this.onMouseActivity,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.brightness == Brightness.dark;
    return Obx(
      (context) {
        final hasDimTimer = settings.youtube.ytMiniplayerDimAfterSeconds.valueR > 0 && settings.youtube.ytMiniplayerDimOpacity.valueR > 0;
        final canDimInCurrentTheme = isDark || settings.youtube.enableDimInLightMode.valueR;
        final onMouseActivity = hasDimTimer && canDimInCurrentTheme ? this.onMouseActivity : null;
        return Listener(
          onPointerHover: onMouseActivity,
          onPointerSignal: onMouseActivity,
          onPointerPanZoomUpdate: onMouseActivity,
          child: child,
        );
      },
    );
  }
}

class _VideoTitleExpansionTile extends StatelessWidget {
  final ExpansibleController? controller;
  final void Function(bool value) onExpansionChanged;
  final Widget trailing;
  final Widget title;
  final List<Widget> children;

  const _VideoTitleExpansionTile({
    required this.controller,
    required this.onExpansionChanged,
    required this.trailing,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    final expandedColor = Color.alphaBlend(CurrentColor.inst.miniplayerColor.withOpacityExt(0.16), colors.onSurface);
    return ExpansionTile(
      controller: controller,
      backgroundColor: Colors.transparent,
      collapsedShape: const Border(),
      shape: const Border(),
      initiallyExpanded: false,
      maintainState: false,
      expandedAlignment: Alignment.centerLeft,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      tilePadding: const EdgeInsets.symmetric(vertical: 6.0, horizontal: 14.0),
      textColor: expandedColor,
      collapsedTextColor: colors.onSurface,
      iconColor: expandedColor,
      collapsedIconColor: colors.onSurface,
      childrenPadding: EdgeInsets.zero,
      onExpansionChanged: onExpansionChanged,
      trailing: trailing,
      title: title,
      children: children,
    );
  }
}

/// Linear rather than the app wide sqrt ramp: this player has no size builders at all,
/// so it needs the full compensation, and the embedded lyrics view's fixed chrome only
/// fits the docked panel once the virtual box is this tall.
double _resolveInnerScale(double width) {
  const reference = 400.0;
  if (width <= 0 || width >= reference) return 1.0;
  return (width / reference).clampDouble(0.7, 1.0);
}
