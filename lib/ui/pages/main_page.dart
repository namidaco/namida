import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PaintingContextCallback;
import 'package:flutter/services.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/jump_highlight.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/clipboard_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/selected_tracks_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/settings_search_controller.dart';
import 'package:namida/controller/window_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main_page_wrapper.dart';
import 'package:namida/packages/searchbar_animation.dart';
import 'package:namida/ui/dialogs/queue_insertion_dialogs.dart';
import 'package:namida/ui/pages/albums_page.dart';
import 'package:namida/ui/pages/artists_page.dart';
import 'package:namida/ui/pages/search_page.dart';
import 'package:namida/ui/pages/settings_page.dart';
import 'package:namida/ui/pages/settings_search_page.dart';
import 'package:namida/ui/pages/subpages/album_tracks_subpage.dart';
import 'package:namida/ui/pages/tracks_page.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/eggs/eggs.dart';
import 'package:namida/ui/widgets/history_listens_navigation.dart';
import 'package:namida/ui/widgets/library_tab_variant_chip.dart';
import 'package:namida/ui/widgets/server_cache_widgets.dart';
import 'package:namida/ui/widgets/settings/customization_settings.dart';
import 'package:namida/ui/widgets/settings/theme_settings.dart';
import 'package:namida/ui/widgets/settings_search_bar.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_local_search_controller.dart';
import 'package:namida/youtube/yt_utils.dart';

class MainPage extends StatelessWidget {
  /// lerping rebuilds every theme dependent on each frame of the animation.
  static const _kLerpThemeData = false;

  final Animation<double> animation;
  final bool isMiniplayerAlwaysVisible;

  const MainPage({
    super.key,
    required this.animation,
    this.isMiniplayerAlwaysVisible = false,
  });

  double _getReactiveBottomFabOffset(BuildContext context) {
    final bottomNavHeight = settings.enableBottomNavBar.valueR && !Dimensions.inst.showNavigationAtSide
        ? kBottomNavigationBarHeight + MediaQuery.viewPaddingOf(context).bottom
        : 0.0;
    final fabBottomOffset = MediaQuery.viewInsetsOf(context).bottom - bottomNavHeight + 8.0;
    final bottom = fabBottomOffset.withMinimum(isMiniplayerAlwaysVisible ? 12.0 : Dimensions.inst.globalBottomPaddingEffectiveR);
    return bottom;
  }

  @override
  Widget build(BuildContext context) {
    final showNavigationAtSide = Dimensions.inst.showNavigationAtSide;
    final main = RepaintBoundary(
      child: NamidaPopScope(
        onWillPop: () async {
          await NamidaNavigator.inst.popPage(canReopen: true);
          return false;
        },
        child: NamidaNavigatorWidget(
          navKey: NamidaNavigator.inst.navKey,
          restorationScopeId: 'namida',
          observers: [NamidaNavigator.inst.heroController],
          onGenerateInitialRoutes: (_, _) {
            NamidaNavigator.inst.onFirstLoad();
            return [MaterialPageRoute(builder: (_) => const SizedBox())];
          },
        ),
      ),
    );

    Widget mainChild = Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: PreferredSize(
        preferredSize: const Size(0, kToolbarHeight),
        child: _CustomAppBar(
          animation: animation,
          isMiniplayerAlwaysVisible: isMiniplayerAlwaysVisible,
        ),
      ),
      body: SafeArea(
        left: !showNavigationAtSide,
        bottom: false,
        child: DefaultTextStyle(
          style: const TextStyle(
            fontFamilyFallback: AppThemes.fontFamilyFallback,
          ),
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              isMiniplayerAlwaysVisible
                  ? main
                  : ObxO(
                      rx: settings.enableMiniplayerParallaxEffect,
                      builder: (context, enableParallax) => _MiniplayerParallaxPage(
                        animation: animation,
                        enabled: enableParallax,
                        child: main,
                      ),
                    ),

              /// Search Box
              Positioned.fill(
                child: Obx(
                  (context) => CustomAnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: ScrollSearchController.inst.isGlobalSearchMenuShown.valueR ? SearchPage.main() : null,
                  ),
                ),
              ),

              // -- Settings Search Box
              Positioned.fill(
                child: ObxO(
                  rx: SettingsSearchController.inst.canShowSearch,
                  builder: (context, canShowSearch) => CustomAnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    child: canShowSearch ? const SettingsSearchPage() : null,
                  ),
                ),
              ),

              Builder(
                builder: (context) {
                  return Obx(
                    (context) {
                      final currentRoute = NamidaNavigator.inst.currentRouteR;
                      if (currentRoute == null) return const SizedBox();

                      final mainFABHidden = Dimensions.inst.shouldHideFABR;
                      final right = (mainFABHidden ? 0.0 : kFABSize + 12.0) + 8.0;
                      final bottom = _getReactiveBottomFabOffset(context);
                      bool shouldHide;
                      bool shouldPlay = false;

                      final currentQueueSource = currentRoute.toQueueSource();
                      if (!currentQueueSource.supportResuming) {
                        shouldHide = true;
                      } else {
                        shouldHide = ScrollSearchController.inst.isGlobalSearchMenuShown.valueR;
                        if (!shouldHide) {
                          final item = QueueController.latestPlayedForSourceManager.map.valueR[currentQueueSource];
                          if (item == null) {
                            shouldHide = true;
                          } else if (Player.inst.currentItem.valueR != item) {
                            shouldPlay = true;
                          }
                        }
                      }

                      if (!shouldHide) {
                        // -- only update shouldPlay when fab is showing
                        // -- to prevent switching buttons while hiding
                        MainPageFABResumeButton._latestShouldPlay = shouldPlay;
                      }

                      final listensNavigationButtons = switch (currentRoute.route) {
                        RouteType.SUBPAGE_historyTracks => HistoryListensNavigationButtons(
                          key: const ValueKey(RouteType.SUBPAGE_historyTracks),
                          navigationRx: NamidaOnTaps.historyListensNavigation,
                          onListenTap: (listen, listens) => NamidaOnTaps.inst.onHistoryPlaylistTap(initialListen: listen, listensToNavigate: listens),
                        ),
                        RouteType.YOUTUBE_HISTORY_SUBPAGE => HistoryListensNavigationButtons(
                          key: const ValueKey(RouteType.YOUTUBE_HISTORY_SUBPAGE),
                          navigationRx: YTUtils.historyListensNavigation,
                          onListenTap: (listen, listens) => YTUtils.onYoutubeHistoryPlaylistTap(initialListen: listen, listensToNavigate: listens),
                        ),
                        _ => null,
                      };

                      return AnimatedPositioned(
                        key: const Key('fab_resume_active'),
                        left: listensNavigationButtons == null ? null : 8.0,
                        right: right,
                        bottom: bottom,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.fastEaseInToSlowEaseOut,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (listensNavigationButtons != null)
                              Flexible(
                                child: listensNavigationButtons,
                              ),
                            AnimatedShow(
                              isHorizontal: true,
                              show: !shouldHide,
                              duration: const Duration(milliseconds: 400),
                              child: MainPageFABResumeButton._latestShouldPlay
                                  ? MainPageFABResumeButton(
                                      key: const ValueKey('shouldPlay_true'),
                                      shouldPlay: true,
                                      getInfo: () => (currentRoute: currentRoute, currentQueueSource: currentQueueSource),
                                    )
                                  : MainPageFABResumeButton(
                                      key: const ValueKey('shouldPlay_false'),
                                      shouldPlay: false,
                                      getInfo: () => (currentRoute: currentRoute, currentQueueSource: currentQueueSource),
                                    ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
              Builder(
                builder: (context) {
                  return Obx(
                    (context) {
                      final shouldHide = Dimensions.inst.shouldHideFABR;
                      final bottom = _getReactiveBottomFabOffset(context);
                      return AnimatedPositioned(
                        right: 12.0,
                        bottom: bottom,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.fastEaseInToSlowEaseOut,
                        child: AnimatedShow(
                          isHorizontal: true,
                          show: !shouldHide,
                          duration: const Duration(milliseconds: 400),
                          child: const _MainPageFABButton(),
                        ),
                      );
                    },
                  );
                },
              ),

              /// Bottom Glow/Shadow
              if (!isMiniplayerAlwaysVisible)
                Obx(
                  (context) {
                    final currentItem = Player.inst.currentItem.valueR;
                    return CustomAnimatedSwitcher(
                      duration: const Duration(milliseconds: 600),
                      child: currentItem is Selectable || (currentItem is YoutubeID && !settings.youtube.youtubeStyleMiniplayer.valueR)
                          ? SizedBox(
                              key: const Key('actualglow'),
                              height: 28.0,
                              width: context.width,
                              child: Transform(
                                transform: Matrix4.translationValues(0, 8.0, 0),
                                child: NBuilder(
                                  selfAnimated: true,
                                  builder: (context, colors) => AnimatedDecoration(
                                    duration: const Duration(milliseconds: kThemeAnimationDurationMS),
                                    decoration: BoxDecoration(
                                      boxShadow: [
                                        BoxShadow(
                                          color: colors.scaffold,
                                          spreadRadius: 4.0,
                                          blurRadius: 8.0,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox(key: Key('emptyglow')),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: showNavigationAtSide ? null : _CustomNavBar(animation: animation),
    );

    mainChild = Row(
      children: [
        if (showNavigationAtSide) const _CustomRailBar(),
        Expanded(
          child: mainChild,
        ),
      ],
    );

    if (_kLerpThemeData) {
      final theme = context.theme;
      return ObxO(
        rx: settings.animatedTheme,
        builder: (context, animatedTheme) {
          if (!animatedTheme) {
            return Builder(
              builder: (context) => Theme(
                data: theme,
                child: mainChild,
              ),
            );
          }

          final animatedThemeWidget = Builder(
            builder: (context) => _AnimatedTheme(
              key: _animatedThemeGlobalKey,
              duration: const Duration(milliseconds: kThemeAnimationDurationMS),
              data: theme,
              child: mainChild,
            ),
          );
          final animatedThemeState = _animatedThemeGlobalKey.currentState;
          animatedThemeState?.setAnimated(animation.value < 1);

          if (isMiniplayerAlwaysVisible) return animatedThemeWidget;

          return AnimatedBuilder(
            animation: animation,
            builder: (context, _) {
              final mainPlayerVisible = animation.value < 1;
              animatedThemeState?.setAnimated(mainPlayerVisible);
              return Visibility(
                maintainState: true,
                visible: mainPlayerVisible,
                child: animatedThemeWidget,
              );
            },
          );
        },
      );
    }

    final themedMainChild = NThemeFrozenWhileHidden(
      child: mainChild,
    );

    if (isMiniplayerAlwaysVisible) return themedMainChild;

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final mainPlayerVisible = animation.value < 1;
        return Visibility(
          maintainState: true,
          visible: mainPlayerVisible,
          child: themedMainChild,
        );
      },
    );
  }
}

class _MainPageFABButton extends StatefulWidget {
  const _MainPageFABButton();

  @override
  State<_MainPageFABButton> createState() => __MainPageFABButtonState();
}

class __MainPageFABButtonState extends State<_MainPageFABButton> {
  @override
  void initState() {
    super.initState();
    ScrollSearchController.inst.searchTextEditingController.addListener(_onControllerValueChangedListener);
    ScrollSearchController.inst.latestSubmittedYTSearch.addListener(_onControllerValueChangedListener);
    _onControllerValueChangedListener();
  }

  @override
  void dispose() {
    ScrollSearchController.inst.searchTextEditingController.removeListener(_onControllerValueChangedListener);
    ScrollSearchController.inst.latestSubmittedYTSearch.removeListener(_onControllerValueChangedListener);
    super.dispose();
  }

  bool _shouldShowSubmitSearch = false;

  void _onControllerValueChangedListener() {
    final val = ScrollSearchController.inst.searchTextEditingController.text;
    final latestSubmitted = ScrollSearchController.inst.latestSubmittedYTSearch.value;

    final newShouldShowSubmitSearch = val != latestSubmitted && val.isNotEmpty;
    if (_shouldShowSubmitSearch != newShouldShowSubmitSearch) {
      setState(() => _shouldShowSubmitSearch = newShouldShowSubmitSearch);
    }
  }

  double _dragValue = 0;
  static const _dragThreshold = 0.2;

  void _onDragUpwards() {
    ScrollSearchController.inst.focusKeyboard();
  }

  void _onDragDownwards() {
    ScrollSearchController.inst.unfocusKeyboard();
  }

  void _onTap() {
    final fab = settings.floatingActionButton.value;
    final isMenuOpened = ScrollSearchController.inst.isGlobalSearchMenuShown.value;
    if (fab == FABType.search || isMenuOpened) {
      if (_shouldShowSubmitSearch && ScrollSearchController.inst.currentSearchType.value == SearchType.youtube) {
        ScrollSearchController.inst.searchBarWidget.submit(ScrollSearchController.inst.searchTextEditingController.text);
        return;
      }
      if (isMenuOpened) {
        SearchSortController.inst.disposeResources();
        ScrollSearchController.inst.hideSearchMenu();
        ScrollSearchController.inst.resetSearch();
        ClipboardController.inst.updateTextInControllerEmpty(true);
      } else {
        SearchSortController.inst.prepareResources();
        ScrollSearchController.inst.showSearchMenu();
        ScrollSearchController.inst.searchBarKey.currentState?.openCloseSearchBar(forceOpen: true);
      }
    } else {
      final quickPlayMode = fab.quickPlayMode;
      if (quickPlayMode == null) return;
      final (tracks, source, _) = SelectedTracksController.inst.getCurrentActiveTracksList();
      if (tracks == null || tracks.isEmpty || source == null) return;
      quickPlayMode.execute(tracks, source);
    }
  }

  void _onLongPress() {
    final quickPlayMode = settings.floatingActionButton.value.quickPlayMode;
    if (quickPlayMode == null) return;
    final (tracks, source, _) = SelectedTracksController.inst.getCurrentActiveTracksList();
    if (tracks == null || tracks.isEmpty || source == null) return;
    switch (quickPlayMode) {
      case QuickPlayMode.shuffle:
        showAdvancedShuffleDialog(() => tracks, source);
      case QuickPlayMode.play || QuickPlayMode.playNext || QuickPlayMode.playLast:
        showAdvancedPlayDialog(() => tracks, source);
    }
  }

  String _tooltip() => ScrollSearchController.inst.isGlobalSearchMenuShown.value ? lang.clear : settings.floatingActionButton.value.toText();

  void _onSettingsTap() => NamidaSettingSearchBar.toggle();

  String _settingsTooltip() => SettingsSearchController.inst.canShowSearch.value ? lang.clear : '${lang.search}: ${lang.settings}';

  @override
  Widget build(BuildContext context) {
    final searchProgressWidget = IgnorePointer(
      child: NBuilder(
        builder: (context, colors) {
          return CircularProgressIndicator(
            strokeWidth: 2.0,
            strokeCap: StrokeCap.round,
            color: colors.onSecondaryContainer.withOpacityExt(0.4),
          );
        },
      ),
    );
    return Obx(
      (context) {
        final isSettingsFab = Dimensions.inst.shouldShowSettingsFABR;
        if (!isSettingsFab && ScrollSearchController.inst.isGlobalSearchMenuShown.valueR) {
          return VerticalDragDetector(
            dragStartBehavior: DragStartBehavior.down,
            onUpdate: (details) {
              _dragValue += details.delta.dy * 0.02;
            },
            onEnd: (details) {
              if (_dragValue < -_dragThreshold) {
                _onDragUpwards();
              } else if (_dragValue > _dragThreshold) {
                _onDragDownwards();
              }
              _dragValue = 0;
            },
            onCancel: () => _dragValue = 0,
            child: ObxO(
              rx: SearchSortController.inst.runningSearchesTempCount,
              builder: (context, runningSearchesCount) => Stack(
                alignment: Alignment.center,
                children: [
                  ObxO(
                    rx: ScrollSearchController.inst.currentSearchType,
                    builder: (context, currentSearchType) => NamidaFABButton(
                      tooltip: _tooltip,
                      icon: _shouldShowSubmitSearch && currentSearchType == SearchType.youtube ? Broken.search_normal : Broken.shield_slash,
                      onTap: _onTap,
                    ),
                  ),
                  if (runningSearchesCount > 0) searchProgressWidget,
                ],
              ),
            ),
          );
        }

        if (isSettingsFab) {
          final isSettingsSearchActive = SettingsSearchController.inst.canShowSearch.valueR;
          return NamidaFABButton(
            tooltip: _settingsTooltip,
            onTap: _onSettingsTap,
            icon: isSettingsSearchActive ? Broken.shield_slash : Broken.shield_search,
            text: isSettingsSearchActive ? null : lang.search,
            animateText: true,
          );
        }

        final fab = settings.floatingActionButton.valueR;
        return NamidaFABButton(
          tooltip: _tooltip,
          onTap: _onTap,
          onLongPress: fab.isPlayback ? _onLongPress : null,
          icon: fab.toIcon(),
          animateText: true,
        );
      },
    );
  }
}

class MainPageFABResumeButton extends StatelessWidget {
  final bool shouldPlay;
  final ({NamidaRoute currentRoute, QueueSourceBase currentQueueSource}) Function() getInfo;

  const MainPageFABResumeButton({
    super.key,
    required this.shouldPlay,
    required this.getInfo,
  });

  static bool _latestShouldPlay = false;

  static void jumpToTrackInCurrentRoute(Selectable item, {bool fallbackToOpenTracksPage = true}) {
    if (_jumpToTrack(item, false)) return;
    if (fallbackToOpenTracksPage) _jumpToTrack(item, true);
  }

  static void jumpToTrackInTracksPage(Selectable item) {
    _jumpToTrack(item, true);
  }

  static LibraryTab _tracksTabForItem(Selectable item) {
    final tab = LibraryTab.tracks.activeVariant();
    final isVideo = item.track is Video;
    final isVideoFilter = tab.isVideoFilter;
    if (isVideoFilter == null || isVideoFilter == isVideo) return tab;
    return isVideo ? LibraryTab.tracksVideos : LibraryTab.tracksMusic;
  }

  static bool _jumpToTrack(Selectable item, bool openTracksPage) {
    RouteType? routeType;
    List<Selectable<Object>>? tracks;
    LibraryTab? tracksTab;
    if (openTracksPage) {
      tracksTab = _tracksTabForItem(item);
      SearchSortController.inst.setActiveTracksTab(tracksTab);
      routeType = TracksPage.routeOfTab(tracksTab);
      tracks = SearchSortController.inst.trackSearchList.value;
    } else {
      final currentRoute = NamidaNavigator.inst.currentRoute;
      routeType = currentRoute?.route;
      tracks = currentRoute?.tracksListInside();
    }

    if (routeType == null) return false;
    if (tracks == null || tracks.isEmpty) return false;

    var index = tracks.indexWhere((e) => e == item);
    if (index < 0) index = tracks.indexWhere((e) => e.track == item.track);
    if (index < 0) return false;

    NamidaNavigator.inst.hideStuff();

    final targetItem = tracks[index];
    final headersExtentComputer = _headersExtentComputerOf(index, tracks, routeType);
    void jumpFn() {
      JumpHighlight.showBriefly(targetItem, index, inQueue: false);
      MainPageFABResumeButton.jumpToItem(
        index,
        Dimensions.inst.trackTileItemExtent,
        routeType!,
        headersExtentComputer: headersExtentComputer,
      );
    }

    if (openTracksPage) {
      ScrollSearchController.inst.animatePageController(tracksTab!, jumpToTopIfSamePage: false);
      // -- waiting for the route transition
      Future.delayed(const Duration(milliseconds: 500), jumpFn);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => jumpFn());
    }
    return true;
  }

  static T? _resumeFABResolver<T>(
    NamidaRoute currentRoute,
    QueueSourceBase currentQueueSource, {
    required T Function(int index, List<Playable> items, NamidaRoute currentRoute, double Function(BuildContext listContext)? headersExtentComputer) callback,
  }) {
    final latestItemPlayable = QueueController.latestPlayedForSourceManager.map.value[currentQueueSource];
    return latestItemPlayable?.execute(
      selectable: (latestItem) {
        final tracks = currentRoute.tracksListInside();
        var index = tracks.indexWhere((e) => e == latestItem);
        if (index < 0) index = tracks.indexWhere((e) => e.track == latestItem.track);
        if (index < 0) index = 0;
        final headersExtentComputer = _headersExtentComputerOf(index, tracks, currentRoute.route);
        return callback(index, tracks, currentRoute, headersExtentComputer);
      },
      youtubeID: (latestItem) {
        final videos = currentRoute.videosListInside();
        var index = videos.indexWhere((e) => e == latestItem);
        if (index < 0) index = videos.indexWhere((e) => e.id == latestItem.id);
        if (index < 0) index = 0;
        return callback(index, videos, currentRoute, null);
      },
    );
  }

  static double Function(BuildContext listContext)? _headersExtentComputerOf(int index, List<Selectable> tracks, RouteType routeType) {
    if (routeType != RouteType.SUBPAGE_albumTracks) return null;
    final firstSort = settings.mediaItemsTrackSorting.value[MediaType.album]?.firstType;
    final sections = AlbumTracksSections.ofAlbumTracks(tracks, firstSort: firstSort);
    if (sections == null) return null;
    return (listContext) => sections.computeHeadersExtentBefore(index, listContext);
  }

  /// [position] of the target list when known, the visible one is searched otherwise.
  static void jumpToItem(int index, double itemExtent, RouteType routeType, {ScrollPosition? position, double Function(BuildContext listContext)? headersExtentComputer}) async {
    try {
      final topOffset = Dimensions.inst.showSubpageInfoAtSide
          ? 0.0
          : switch (routeType) {
              RouteType.PAGE_allTracks => 0.0,
              RouteType.PAGE_allTracks_music => 0.0,
              RouteType.PAGE_allTracks_videos => 0.0,
              RouteType.PAGE_folders => 0.0,
              RouteType.PAGE_folders_music => 0.0,
              RouteType.PAGE_folders_videos => 0.0,
              _ => 224.0, // most pages have top info container
            };

      position ??= await NamidaScrollController.findVisiblePositionAfterSettle(
        withinAncestor: NamidaNavigator.inst.navKey.currentContext?.findRenderObject(),
      );
      if (position == null) return;

      double headersExtent = 0.0;
      if (headersExtentComputer != null) {
        final listContext = position.context.notificationContext ?? position.context.storageContext;
        if (listContext.mounted) headersExtent = headersExtentComputer(listContext);
      }
      var offset = topOffset + headersExtent + ((index - 2) * itemExtent);

      final maxOffset = position.maxScrollExtent;
      if (offset > maxOffset) {
        offset = maxOffset + 32.0;
      }
      await position.animateToEff(
        offset,
        duration: const Duration(milliseconds: 400),
        curve: Curves.fastLinearToSlowEaseIn,
      );
    } catch (_) {}
  }

  static void _resumeFABJumpToItem(int index, List<Playable> items, NamidaRoute currentRoute, double Function(BuildContext listContext)? headersExtentComputer) {
    final itemExtent = items.firstOrNull is YoutubeID ? Dimensions.youtubeCardItemExtent : Dimensions.inst.trackTileItemExtent;
    return jumpToItem(index, itemExtent, currentRoute.route, headersExtentComputer: headersExtentComputer);
  }

  void _onTap() {
    final info = getInfo();
    _resumeFABResolver(
      info.currentRoute,
      info.currentQueueSource,
      callback: (index, items, currentRoute, headersExtentComputer) {
        _resumeFABJumpToItem(index, items, currentRoute, headersExtentComputer);
        if (shouldPlay) {
          Player.inst.playOrPause(
            index,
            items,
            info.currentQueueSource,
            gentlePlay: false,
          );
        }
      },
    );
  }

  void _onLongPress() {
    final info = getInfo();
    _resumeFABResolver(
      info.currentRoute,
      info.currentQueueSource,
      callback: _resumeFABJumpToItem,
    );
  }

  @override
  Widget build(BuildContext context) {
    return NamidaTooltip(
      message: () => lang.resume,
      child: shouldPlay
          ? NamidaFABButton(
              tooltip: null,
              icon: Broken.play_circle,
              text: lang.resume,
              onTap: _onTap,
              onLongPress: _onLongPress,
            )
          : NamidaFABButton(
              tooltip: () => lang.jump,
              icon: Broken.cd,
              text: null,
              onTap: _onTap,
              onLongPress: _onLongPress,
            ),
    );
  }
}

class NamidaSearchBar extends StatelessWidget {
  final GlobalKey<SearchBarAnimationState> searchBarKey;
  const NamidaSearchBar({super.key, required this.searchBarKey});

  void submit(String val) {
    _onSubmitted(val);
  }

  void _onSubmitted(String val) {
    final didOpen = NamidaLinkUtils.tryOpeningPlaylistOrVideo(val);
    if (didOpen) {
      ScrollSearchController.inst.searchTextEditingController.clear();
      return;
    }

    if (ScrollSearchController.inst.currentSearchType.value == SearchType.youtube) {
      ScrollSearchController.inst.latestSubmittedYTSearch.value = val;
      ScrollSearchController.inst.ytSearchKey.currentState?.fetchSearch(customText: val);
    }
    ScrollSearchController.inst.saveCurrentSearchAsRecent();
  }

  @override
  Widget build(BuildContext context) {
    final searchBoxWidth = context.width / 1.2;
    final hintTextStyle = NText.small.of(context);
    final enteredTextStyle = NText.medium.of(context);
    final buttonWidgetSmall = Obx(
      (context) {
        final clipboard = ClipboardController.inst.clipboardText.valueR;
        final alreadyPasted = clipboard == ClipboardController.inst.lastCopyUsed.valueR;
        final empty = ClipboardController.inst.textInControllerEmpty.valueR;

        return AnimatedShow(
          isHorizontal: true,
          show: clipboard.isNotEmpty && (empty || !alreadyPasted),
          duration: const Duration(milliseconds: 200),
          child: NamidaIconButton(
            horizontalPadding: 2.0,
            verticalPadding: 8.0,
            icon: Broken.clipboard_tick,
            iconSize: 20.0,
            onPressed: () {
              ClipboardController.inst.setLastPasted(ClipboardController.inst.clipboardText.value);
              final c = ScrollSearchController.inst.searchTextEditingController;
              c.text = "${c.text} $clipboard";
              c.selection = TextSelection.fromPosition(TextPosition(offset: c.text.length));
              _onSubmitted(clipboard);
              ClipboardController.inst.updateTextInControllerEmpty(false);
            },
          ),
        );
      },
    );
    final trailingWidget = NamidaIconButton(
      padding: const EdgeInsets.all(8.0 + 2.0),
      icon: Broken.eraser,
      iconSize: 18.0,
      iconColor: NColors.defaultIcon(),
      onPressed: ScrollSearchController.inst.resetSearch,
    );
    return NBuilder(
      builder: (context, colors) {
        final searchBoxColour = context.isDarkMode ? colors.card.withOpacityExt(0.78) : Color.alphaBlend(colors.card.withOpacityExt(0.78), colors.onSurface.withOpacityExt(0.16));
        return SearchBarAnimation(
          key: searchBarKey,
          initiallyAlwaysExpanded: settings.alwaysExpandedSearchbar.value,
          isOpenWhileAlwaysExpanded: ScrollSearchController.inst.isGlobalSearchMenuShown,
          isSearchBoxOnRightSide: true,
          textAlignToRight: false,
          durationInMilliSeconds: 300,
          enableKeyboardFocus: true,
          isOriginalAnimation: false,
          textEditingController: ScrollSearchController.inst.searchTextEditingController,
          hintText: /*  ScrollSearchController.inst.currentSearchType.value == SearchType.youtube ? lang.searchYoutube : */ lang.search,
          searchBoxWidth: searchBoxWidth,
          buttonColour: Colors.transparent,
          enableBoxShadow: false,
          buttonShadowColour: Colors.transparent,
          hintTextStyle: (height) => hintTextStyle.copyWith(
            fontSize: 17.0,
            height: height * 1.1,
          ),
          searchBoxColour: searchBoxColour,
          enteredTextStyle: enteredTextStyle,
          cursorColour: colors.onSurface,
          buttonBorderColour: Colors.black45,
          cursorRadius: const Radius.circular(12.0),
          buttonWidget: const NamidaIconButton(
            icon: Broken.search_normal,
          ),
          secondaryButtonWidget: const NamidaIconButton(
            icon: Broken.search_status_1,
          ),
          buttonWidgetSmallPadding: 24.0 + 8.0,
          buttonWidgetSmall: buttonWidgetSmall,
          trailingWidget: trailingWidget,
          onTap: () {
            ScrollSearchController.inst.searchBarKey.currentState?.openCloseSearchBar(forceOpen: true);
            ScrollSearchController.inst.showSearchMenu();
          },
          onPressButton: (isOpen) {
            ScrollSearchController.inst.showSearchMenu(isOpen);
            if (isOpen) {
              SearchSortController.inst.prepareResources();
              ClipboardController.inst.setClipboardMonitoringStatus(settings.enableClipboardMonitoring.value);
            } else {
              ScrollSearchController.inst.resetSearch();
              ClipboardController.inst.updateTextInControllerEmpty(true);
              SearchSortController.inst.disposeResources();
              YTLocalSearchController.inst.cleanResources();
              ClipboardController.inst.setClipboardMonitoringStatus(false);
            }
          },
          onFieldSubmitted: _onSubmitted,
          onChanged: (value) {
            if (ScrollSearchController.inst.currentSearchType.value == SearchType.localTracks) {
              ClipboardController.inst.updateTextInControllerEmpty(value == '');
              SearchSortController.inst.searchAll(value);
            }
          },
          // -- unfocusing produces weird bug while swiping for drawer
          // -- leaving it will leave the pointer while entering miniplayer
          // -- bruh
          // onTapOutside: (event) => FocusScope.of(context).unfocus(),
        );
      },
    );
  }
}

class AlbumSearchResultsPage extends StatelessWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.SEARCH_albumResults;

  const AlbumSearchResultsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AlbumsPage(
      albumIdentifiers: SearchSortController.inst.albumSearchTemp,
      countPerRow: settings.mediaGridCounts.value.get(LibraryTab.albums),
    );
  }
}

class AlbumCustomResultsPage extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.SEARCH_albumCustomResults;

  @override
  String get name => title;

  @override
  List<AlbumIdentifierWrapper> get routeData => albumIdentifiers;

  final String title;
  final List<AlbumIdentifierWrapper> albumIdentifiers;
  const AlbumCustomResultsPage({super.key, required this.title, required this.albumIdentifiers});

  @override
  State<AlbumCustomResultsPage> createState() => _AlbumCustomResultsPageState();
}

class _AlbumCustomResultsPageState extends State<AlbumCustomResultsPage> {
  final _albumIdentifiersRx = RxList<AlbumIdentifierWrapper>(const []);

  @override
  void initState() {
    _albumIdentifiersRx.value = widget.albumIdentifiers;
    super.initState();
  }

  @override
  void dispose() {
    _albumIdentifiersRx.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlbumsPage(
      albumIdentifiers: _albumIdentifiersRx,
      countPerRow: settings.mediaGridCounts.value.get(LibraryTab.albums),
    );
  }
}

class ArtistSearchResultsPage extends StatelessWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.SEARCH_artistResults;

  @override
  RxList<ArtistIdentifier> get routeData => artists;

  final RxList<ArtistIdentifier> artists;
  final MediaType type;
  const ArtistSearchResultsPage({super.key, required this.artists, required this.type});

  @override
  Widget build(BuildContext context) {
    return ArtistsPage(
      enableHero: false,
      artists: artists,
      countPerRow: settings.mediaGridCounts.value.get(LibraryTab.artists),
      customType: type,
    );
  }
}

class _CustomAppBar extends StatelessWidget {
  final Animation<double> animation;
  final bool isMiniplayerAlwaysVisible;

  const _CustomAppBar({
    required this.animation,
    required this.isMiniplayerAlwaysVisible,
  });

  SystemUiOverlayStyle _systemOverlayStyleForBrightness(Brightness brightness, [Color? backgroundColor]) {
    final SystemUiOverlayStyle style = brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
    // For backward compatibility, create an overlay style without system navigation bar settings.
    return SystemUiOverlayStyle(
      statusBarColor: backgroundColor,
      statusBarBrightness: style.statusBarBrightness,
      statusBarIconBrightness: style.statusBarIconBrightness,
      systemStatusBarContrastEnforced: style.systemStatusBarContrastEnforced,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appbar = Obx(
      (context) {
        final currentWidgetStack = NamidaNavigator.inst.currentWidgetStack.valueR;
        final isInnerPage = currentWidgetStack.length > 1;
        final title = ScrollSearchController.inst.isGlobalSearchMenuShown.valueR
            ? ScrollSearchController.inst.searchBarWidget
            : NamidaNavigator.inst.currentRouteR?.toTitle(context);
        final actions = NamidaNavigator.inst.currentRouteR?.toActions(isInnerPage: isInnerPage);
        return Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints.tightFor(width: kToolbarHeight),
              child: isInnerPage
                  ? NamidaAppBarIcon(
                      icon: Broken.arrow_left_2,
                      onPressed: () => NamidaNavigator.inst.popPage(fromMainPage: true, canReopen: true),
                    )
                  : NamidaAppBarIcon(
                      icon: Broken.menu_1,
                      onPressed: NamidaNavigator.inst.toggleDrawer,
                    ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: title ?? const SizedBox(),
              ),
            ),
            const DateEggAppBarIcon(),
            const DownloadsAppBarIcon(),
            ...?actions,
          ],
        );
      },
    );
    final showNavigationAtSide = Dimensions.inst.showNavigationAtSide;
    final appBarContent = SafeArea(
      left: !showNavigationAtSide,
      bottom: false,
      child: isMiniplayerAlwaysVisible
          ? SizedBox(
              height: kToolbarHeight,
              child: appbar,
            )
          : Obx(
              (context) {
                return !settings.enableMiniplayerParallaxEffect.valueR
                    ? SizedBox(
                        height: kToolbarHeight,
                        child: appbar,
                      )
                    : AnimatedBuilder(
                        animation: animation,
                        builder: (context, _) {
                          return SizedBox(
                            height: kToolbarHeight * (1 - animation.value * 0.3),
                            child: appbar,
                          );
                        },
                      );
              },
            ),
    );
    return NBuilder(
      builder: (context, colors) {
        final appBarTheme = AppBarTheme.of(context);
        final theme = context.theme;
        final colorscheme = theme.colorScheme;
        final appBarBackgroundColor = appBarTheme.backgroundColor;
        final backgroundColor = appBarBackgroundColor ?? colorscheme.surface;
        final materialColor = appBarBackgroundColor ?? colors.surface;
        final surfaceTintColor = appBarTheme.surfaceTintColor ?? colorscheme.surfaceTint;
        final overlayStyle = _systemOverlayStyleForBrightness(ThemeData.estimateBrightnessForColor(backgroundColor), theme.useMaterial3 ? const Color(0x00000000) : null);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlayStyle,
          child: Material(
            shadowColor: Colors.transparent,
            type: MaterialType.canvas,
            color: materialColor,
            surfaceTintColor: surfaceTintColor,
            child: appBarContent,
          ),
        );
      },
    );
  }
}

class _CustomNavBar extends StatelessWidget {
  final Animation<double> animation;
  const _CustomNavBar({required this.animation});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final bottomNavBar = NavigationBarTheme(
      data: NavigationBarThemeData(
        backgroundColor: theme.navigationBarTheme.backgroundColor,
        indicatorColor: Color.alphaBlend(theme.colorScheme.primary.withOpacityExt(0.08), theme.colorScheme.secondaryContainer),
      ),
      child: ObxO(
        rx: settings.libraryTabs,
        builder: (context, libraryTabs) => ObxO(
          rx: settings.extra.selectedLibraryTab,
          builder: (context, selectedLibraryTab) {
            final navTabs = libraryTabs.toNavTabs();
            final selectedIndex = selectedLibraryTab.toInt().toIf(0, -1);
            return NavigationBar(
              animationDuration: const Duration(seconds: 1),
              elevation: 22,
              labelBehavior: navTabs.length >= 8 ? NavigationDestinationLabelBehavior.alwaysHide : NavigationDestinationLabelBehavior.onlyShowSelected,
              height: kBottomNavBarHeight,
              selectedIndex: selectedIndex,
              onDestinationSelected: (destinationIndex) {
                final tab = navTabs[destinationIndex];
                ScrollSearchController.inst.animatePageController(tab);
              },
              destinations: [
                ...navTabs.mapIndexed(
                  (e, i) => _NavBarDestination(
                    tab: e,
                    isSelected: selectedIndex == i,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    return Obx(
      (context) => !settings.enableBottomNavBar.valueR
          ? const SizedBox()
          : AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                return Transform.translate(
                  offset: Offset(0, (kBottomNavigationBarHeight * animation.value).withMinimum(0)),
                  child: bottomNavBar,
                );
              },
            ),
    );
  }
}

class _NavBarDestination extends StatelessWidget {
  final LibraryTab tab;
  final bool isSelected;

  const _NavBarDestination({
    required this.tab,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    return ObxO(
      rx: settings.includeVideos,
      builder: (context, includeVideos) {
        final variants = tab.availableVariants(includeVideos);
        final hasMenu = variants.isNotEmpty || tab.hasSectionsMenu;
        final destination = DefaultTextStyle(
          softWrap: false,
          overflow: TextOverflow.fade,
          style: const TextStyle(
            fontSize: 13.0,
          ),
          child: NavigationDestination(
            icon: Icon(
              tab.toIcon(),
              color: isSelected ? AppThemes.selectedNavigationIconColor : null,
            ),
            label: tab.toShortText(),
            tooltip: hasMenu ? '' : null,
          ),
        );
        if (!hasMenu) return destination;
        return LibraryTabVariantsPopup(
          tab: tab,
          variants: variants,
          openOnTap: false,
          child: destination,
        );
      },
    );
  }
}

class _RailTabItem extends StatelessWidget {
  final LibraryTab tab;
  final bool isSelected;
  final double iconSize;
  final double iconPadding;

  const _RailTabItem({
    required this.tab,
    required this.isSelected,
    required this.iconSize,
    required this.iconPadding,
  });

  @override
  Widget build(BuildContext context) {
    final button = NamidaIconButton(
      tooltip: () => tab.toText(),
      padding: EdgeInsets.all(iconPadding),
      icon: tab.toIcon(),
      iconColor: NColors.fixed(isSelected ? AppThemes.selectedNavigationIconColor : null),
      iconSize: iconSize,
      onPressed: () {
        ScrollSearchController.inst.animatePageController(tab);
      },
    );
    return ObxO(
      rx: settings.includeVideos,
      builder: (context, includeVideos) {
        final variants = tab.availableVariants(includeVideos);
        final hasMenu = variants.isNotEmpty || tab.hasSectionsMenu;
        final itemChild = !hasMenu
            ? button
            : Stack(
                children: [
                  button,
                  Positioned(
                    right: 0.0,
                    bottom: 0.0,
                    child: LibraryTabVariantsPopup(
                      tab: tab,
                      variants: variants,
                      openOnTap: true,
                      child: Padding(
                        padding: const EdgeInsets.all(3.0),
                        child: Icon(
                          Broken.arrow_right_3,
                          size: iconSize * 0.4,
                          color: isSelected ? AppThemes.selectedNavigationIconColor : null,
                        ),
                      ),
                    ),
                  ),
                ],
              );
        final item = NBuilder(
          selfAnimated: true,
          builder: (context, colors) => AnimatedDecoration(
            duration: const Duration(milliseconds: 400),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular((isSelected ? 16.0 : 24.0).multipliedRadius),
              color: isSelected ? colors.secondaryContainer : null,
            ),
            child: itemChild,
          ),
        );
        if (!hasMenu) return item;
        return LibraryTabVariantsPopup(
          tab: tab,
          variants: variants,
          openOnTap: false,
          child: item,
        );
      },
    );
  }
}

class _CustomRailBar extends StatelessWidget {
  const _CustomRailBar();

  @override
  Widget build(BuildContext context) {
    final maxHeight = context.height;

    const hMargin = 4.0;
    const itemWidth = 42.0;
    const iconSize = itemWidth * 0.6;
    const iconPadding = itemWidth * 0.2;
    const maxWidth = itemWidth + hMargin * 2;

    const bottomActionSizeMultiplier = 0.75;
    const itemWidthBottomAction = itemWidth * bottomActionSizeMultiplier;
    const iconSizeBottomAction = iconSize * bottomActionSizeMultiplier;
    const iconPaddingBottomAction = iconPadding * bottomActionSizeMultiplier;

    final showCustomizationIcon = maxHeight > 550;
    final showLogo = WindowController.instance?.usingCustomWindowTitleBar != true;

    final railContent = SafeArea(
      child: SizedBox(
        width: maxWidth,
        height: maxHeight,
        child: ObxO(
          rx: settings.libraryTabs,
          builder: (context, libraryTabs) => ObxO(
            rx: settings.extra.selectedLibraryTab,
            builder: (context, selectedLibraryTab) => Column(
              mainAxisSize: MainAxisSize.max,
              children: [
                Expanded(
                  child: FittedBox(
                    alignment: Alignment.topCenter,
                    fit: BoxFit.fitWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: hMargin),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.start,
                        children: [
                          if (showLogo) const SizedBox(height: 6.0) else const SizedBox(height: 4.0),
                          if (showLogo)
                            const NamidaLogoContainer(
                              displayText: false,
                              lighterShadow: true,
                              width: maxWidth - iconPadding,
                              height: maxWidth - iconPadding,
                              iconSize: iconSize * 1.5,
                              margin: EdgeInsets.zero,
                              padding: EdgeInsets.zero,
                            ),
                          const NamidaContainerDivider(
                            margin: EdgeInsets.only(top: 6.0),
                            width: itemWidth - 4.0,
                          ),
                          ...libraryTabs
                              .toNavTabs()
                              .map(
                                (e) => _RailTabItem(
                                  tab: e,
                                  isSelected: selectedLibraryTab.group == e.group,
                                  iconSize: iconSize,
                                  iconPadding: iconPadding,
                                ),
                              )
                              .addSeparators(separator: const SizedBox(height: 6.0)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12.0),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight * 0.25),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FittedBox(
                      alignment: Alignment.bottomCenter,
                      fit: BoxFit.fitWidth,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: hMargin),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 6.0),
                            ObxO(
                              rx: settings.themeMode,
                              builder: (context, themeMode) => IconButton(
                                visualDensity: VisualDensity.compact,
                                style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                padding: const EdgeInsets.all(iconPaddingBottomAction),
                                iconSize: iconSizeBottomAction,
                                icon: Icon(
                                  themeMode.toIcon(),
                                  size: iconSizeBottomAction,
                                ),
                                onPressed: () {
                                  final nextMode = themeMode.nextElement(ThemeMode.values);
                                  ToggleThemeModeContainer.onThemeChangeTap(nextMode);
                                },
                              ),
                            ),
                            const NamidaContainerDivider(
                              margin: EdgeInsets.symmetric(vertical: 4.0),
                              width: itemWidth - 4.0,
                            ),
                            NamidaTooltip(
                              message: () => lang.sleepTimer,
                              child: NamidaDrawerListTile(
                                margin: EdgeInsets.zero,
                                padding: const EdgeInsets.all(iconPaddingBottomAction),
                                enabled: false,
                                isCentered: true,
                                iconSize: iconSizeBottomAction,
                                title: '',
                                width: itemWidthBottomAction,
                                icon: Broken.timer_1,
                                onTap: () {
                                  NamidaDrawer.openSleepTimerDialog(context);
                                },
                              ),
                            ),
                            const SizedBox(height: 6.0),
                            if (showCustomizationIcon) ...[
                              NamidaTooltip(
                                message: () => lang.customizations,
                                child: NamidaDrawerListTile(
                                  margin: EdgeInsets.zero,
                                  padding: const EdgeInsets.all(iconPaddingBottomAction),
                                  enabled: false,
                                  isCentered: true,
                                  iconSize: iconSizeBottomAction,
                                  title: '',
                                  width: itemWidthBottomAction,
                                  icon: Broken.brush_1,
                                  onTap: () {
                                    SettingsSubPage(
                                      title: () => lang.customizations,
                                      child: const CustomizationSettings(),
                                    ).navigate();
                                  },
                                ),
                              ),
                              const SizedBox(height: 6.0),
                            ],
                            NamidaTooltip(
                              message: () => lang.settings,
                              child: NamidaDrawerListTile(
                                margin: EdgeInsets.zero,
                                padding: const EdgeInsets.all(iconPaddingBottomAction),
                                enabled: false,
                                isCentered: true,
                                iconSize: iconSizeBottomAction,
                                title: '',
                                width: itemWidthBottomAction,
                                icon: Broken.setting,
                                onTap: () {
                                  const SettingsPage().navigate();
                                },
                              ),
                            ),
                            const SizedBox(height: 6.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final child = NBuilder(
      builder: (context, colors) {
        final railThemeBackgroundColor = context.theme.navigationRailTheme.backgroundColor;
        final railBackgroundColor = railThemeBackgroundColor ?? colors.surface;
        final bgColor = Color.alphaBlend(
          railBackgroundColor.withOpacityExt(.5),
          colors.surfaceContainer,
        );
        return Material(
          color: bgColor,
          child: railContent,
        );
      },
    );
    final drawerState = NamidaNavigator.inst.innerDrawerKey.currentState;
    if (drawerState == null) return child;

    double getDrawerPercentage() {
      final fastValue = ((1 - drawerState.drawerPercentage) * 1.5 - 0.5).clampDouble(0.0, 1.0);
      return fastValue;
    }

    return FadeTransition(
      opacity: Animation.fromValueListenable(
        drawerState.animationView,
        transformer: (_) => getDrawerPercentage(),
      ),
      child: AnimatedBuilder(
        animation: drawerState.animationView,
        builder: (context, _) {
          return Align(
            widthFactor: getDrawerPercentage(),
            child: child,
          );
        },
      ),
    );
  }
}

final _animatedThemeGlobalKey = GlobalKey<_AnimatedThemeState>();

class _AnimatedTheme extends ImplicitlyAnimatedWidget {
  const _AnimatedTheme({
    required super.key,
    required this.data,
    required this.child,
    required super.duration,
  });

  final ThemeData data;
  final Widget child;

  @override
  AnimatedWidgetBaseState<_AnimatedTheme> createState() => _AnimatedThemeState();
}

class _AnimatedThemeState extends AnimatedWidgetBaseState<_AnimatedTheme> {
  ThemeDataTween? _data;
  bool _animated = true;
  bool _themeDidChange = true;

  void setAnimated(bool animated) {
    if (animated != _animated) {
      refreshState(() {
        _themeDidChange = false;
        _animated = animated;
      });
    }
  }

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    if (!_animated) {
      // -- theme changes while not animated (ie. player expanded) must still be tracked,
      // -- otherwise the next update animates from the stale theme (flashes the old one).
      _data
        ?..begin = widget.data
        ..end = widget.data;
      return;
    }
    _themeDidChange = true;
    _data = visitor(_data, widget.data, (dynamic value) => ThemeDataTween(begin: value as ThemeData))! as ThemeDataTween;
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: !_animated || !_themeDidChange ? widget.data : _data?.evaluate(animation) ?? widget.data,
      child: widget.child,
    );
  }
}

// by claude
class _MiniplayerParallaxPage extends StatefulWidget {
  final Animation<double> animation;
  final bool enabled;
  final Widget child;

  const _MiniplayerParallaxPage({
    required this.animation,
    required this.enabled,
    required this.child,
  });

  @override
  State<_MiniplayerParallaxPage> createState() => _MiniplayerParallaxPageState();
}

class _MiniplayerParallaxPageState extends State<_MiniplayerParallaxPage> {
  final _snapshotController = SnapshotController();
  late final _painter = _MiniplayerParallaxPainter(widget.animation, widget.enabled);
  late bool _isVisible = widget.animation.value < 1.0;

  @override
  void initState() {
    super.initState();
    widget.animation.addListener(_onAnimationChanged);
    _onAnimationChanged();
  }

  @override
  void didUpdateWidget(covariant _MiniplayerParallaxPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _painter.setEnabled(widget.enabled);
      _onAnimationChanged();
    }
  }

  @override
  void dispose() {
    widget.animation.removeListener(_onAnimationChanged);
    _snapshotController.dispose();
    _painter.dispose();
    super.dispose();
  }

  void _onAnimationChanged() {
    final isVisible = widget.animation.value < 1.0;
    _snapshotController.allowSnapshotting = isVisible && _painter.isScaling();
    if (isVisible != _isVisible) setState(() => _isVisible = isVisible);
  }

  @override
  Widget build(BuildContext context) {
    return Visibility(
      maintainState: true,
      visible: _isVisible,
      child: RepaintBoundary(
        child: SnapshotWidget(
          controller: _snapshotController,
          painter: _painter,
          mode: SnapshotMode.permissive,
          autoresize: true,
          child: widget.child,
        ),
      ),
    );
  }
}

// by claude
class _MiniplayerParallaxPainter extends SnapshotPainter {
  static const _kScalePerUnit = 0.05;
  static const _kRestThreshold = 0.005;

  final Animation<double> animation;
  bool _isEnabled;
  final _paint = Paint()..filterQuality = FilterQuality.low;

  _MiniplayerParallaxPainter(this.animation, this._isEnabled) {
    animation.addListener(_onAnimationTick);
  }

  void _onAnimationTick() {
    if (_isEnabled) notifyListeners();
  }

  void setEnabled(bool isEnabled) {
    if (_isEnabled == isEnabled) return;
    _isEnabled = isEnabled;
    notifyListeners();
  }

  bool isScaling() => _isEnabled && animation.value.abs() >= _kRestThreshold;

  double _computeScale() => 1.0 - animation.value * _kScalePerUnit;

  @override
  void paint(PaintingContext context, Offset offset, Size size, PaintingContextCallback painter) {
    if (!isScaling()) {
      painter(context, offset);
      return;
    }
    final scale = _computeScale();
    final center = size.center(Offset.zero);
    final transform = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0)
      ..translateByDouble(-center.dx, -center.dy, 0.0, 1.0);
    context.pushTransform(true, offset, transform, painter);
  }

  @override
  void paintSnapshot(PaintingContext context, Offset offset, Size size, ui.Image image, Size sourceSize, double pixelRatio) {
    final scale = _computeScale();
    final scaledSize = size * scale;
    final bounds = offset & size;
    final src = Offset.zero & sourceSize;
    final dst = Alignment.center.inscribe(scaledSize, bounds);
    context.canvas.drawImageRect(image, src, dst, _paint);
  }

  @override
  bool shouldRepaint(covariant _MiniplayerParallaxPainter oldPainter) => oldPainter.animation != animation || oldPainter._isEnabled != _isEnabled;

  @override
  void dispose() {
    animation.removeListener(_onAnimationTick);
    super.dispose();
  }
}
