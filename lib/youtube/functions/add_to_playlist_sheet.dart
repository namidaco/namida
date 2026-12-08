import 'dart:async';

import 'package:flutter/material.dart';

import 'package:playlist_manager/core/enum.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:youtipie/class/cache_details.dart';
import 'package:youtipie/class/execute_details.dart';
import 'package:youtipie/class/playlist_for_video.dart';
import 'package:youtipie/class/result_wrapper/playlist_user_result.dart';
import 'package:youtipie/class/youtipie_feed/playlist_info_item_user.dart';
import 'package:youtipie/core/enum.dart';
import 'package:youtipie/youtipie.dart';

import 'package:namida/base/pull_to_refresh.dart';
import 'package:namida/class/route.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart' as pc;
import 'package:namida/youtube/functions/yt_playlist_utils.dart';
import 'package:namida/youtube/pages/yt_playlist_subpage.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/youtube_playlists_view.dart';
import 'package:namida/youtube/yt_utils.dart';

void showAddToPlaylistSheet({
  required Iterable<String> ids,
  required Map<String, String?> idsNamesLookup,
  String playlistNameToAdd = '',
}) async {
  final videoNamesSubtitle =
      await ids
          .take(3)
          .mapAsync((id) async => idsNamesLookup[id] ?? await YoutubeInfoController.utils.getVideoName(id) ?? id) //
          .join(', ') +
      (ids.length > 3 ? '... + ${ids.length - 3}' : '');

  final createdNameRx = Rxn<String>();
  await NamidaNavigator.inst.showSheet(
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    heightPercentage: 0.68,
    decoration: (context) => BoxDecoration(
      borderRadius: BorderRadius.circular(24.0.multipliedRadius),
      color: context.theme.scaffoldBackgroundColor,
    ),
    builder: (context, bottomPadding, maxWidth, maxHeight) {
      return Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24.0),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: NamidaText(
                lang.addToPlaylist,
                style: NText.large,
              ),
            ),
            const SizedBox(height: 6.0),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: playlistNameToAdd == ''
                  ? NamidaText(
                      videoNamesSubtitle,
                      style: NText.small,
                    )
                  : Text.rich(
                      TextSpan(
                        text: playlistNameToAdd,
                        style: NText.medium.of(context).copyWith(fontWeight: FontWeight.w600),
                        children: [
                          TextSpan(
                            text: " ($videoNamesSubtitle)",
                            style: NText.small.of(context),
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 6.0),
            Expanded(
              child: NamidaTabView(
                initialIndex: settings.extra.ytAddToPlaylistsTabIndex.value ?? settings.extra.getPreferredTabIndexIfLoggedInYT(),
                onIndexChanged: (index) {
                  settings.extra.ytAddToPlaylistsTabIndex.save(index);
                },
                tabs: [lang.local, lang.youtube],
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.max,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ObxO(
                        rx: settings.playlistAddTracksAtBeginningYT,
                        builder: (context, atBeginning) => CustomSwitchListTile(
                          icon: Broken.arrow_square_up,
                          title: lang.addTracksAtTheBeginning,
                          value: atBeginning,
                          onChanged: (val) => settings.playlistAddTracksAtBeginningYT.save(!val),
                        ),
                      ),
                      Expanded(
                        child: YoutubePlaylistsView(
                          idsToAdd: ids,
                          isInsideAddSheet: true,
                          createdNameRx: createdNameRx,
                        ),
                      ),
                      const SizedBox(height: 12.0),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const SizedBox(width: 18.0),
                          Expanded(
                            child: NamidaInkWell(
                              bgColor: NColors.fixed(NamidaNavigator.inheritedColorOf(context).withOpacityExt(0.16)),
                              height: 48.0,
                              borderRadius: 12.0,
                              onTap: () => YTUtils.showCreateLocalYTPlaylistSheet(
                                videoIds: ids,
                                onCreated: (playlistName) => createdNameRx.value = playlistName,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Broken.add),
                                  const SizedBox(width: 8.0),
                                  NamidaText(
                                    lang.create,
                                    style: NText.medium,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12.0),
                          Obx(
                            (context) {
                              const watchLater = 'Watch Later';
                              pc.YoutubePlaylistController.inst.playlistsMap.valueR;
                              final pl = pc.YoutubePlaylistController.inst.getPlaylist(watchLater);
                              final idExist = pl?.tracks.firstWhereEff((e) => e.id == ids.firstOrNull) != null;
                              return NamidaIconButton(
                                tooltip: () => watchLater,
                                icon: Broken.clock,
                                child: idExist
                                    ? const StackedIcon(
                                        baseIcon: Broken.clock,
                                        secondaryIcon: Broken.tick_circle,
                                      )
                                    : null,
                                onPressed: () {
                                  final pl = pc.YoutubePlaylistController.inst.getPlaylist(watchLater);
                                  if (pl == null) {
                                    pc.YoutubePlaylistController.inst.addNewPlaylist(watchLater, videoIds: ids);
                                  } else if (pl.tracks.firstWhereEff((e) => e.id == ids.firstOrNull) == null) {
                                    pc.YoutubePlaylistController.inst.addTracksToPlaylist(pl, ids);
                                  }
                                },
                              );
                            },
                          ),
                          const SizedBox(width: 18.0),
                        ],
                      ),
                    ],
                  ),
                  ids.isEmpty
                      ? const SizedBox()
                      : _PlaylistsForVideoPage(
                          videoIds: ids,
                          maxWidth: maxWidth,
                        ),
                ],
              ),
            ),
            const SizedBox(height: 18.0),
          ],
        ),
      );
    },
  );
  createdNameRx.close.executeAfterDelay();
}

class _PlaylistsForVideoPage extends StatefulWidget {
  final Iterable<String> videoIds;
  final double maxWidth;
  const _PlaylistsForVideoPage({required this.videoIds, required this.maxWidth});

  @override
  State<_PlaylistsForVideoPage> createState() => __PlaylistsForVideoPageState();
}

class __PlaylistsForVideoPageState extends State<_PlaylistsForVideoPage> {
  List<PlaylistForVideoItem>? _allPlaylists;
  List<PlaylistForVideoItem>? _createdPlaylists;
  late final _playlistsLookup = <String, PlaylistInfoItemUser>{};
  late final _newContainsVideo = <String, bool>{};

  late final isSingle = () {
    int count = 0;
    for (final _ in widget.videoIds) {
      count++;
      if (count > 1) return false;
    }
    return true;
  }();
  late final firstVideoId = widget.videoIds.first;
  late final videosList = () {
    final idsList = <String>[];
    final addedAlr = <String, bool>{};
    for (final id in widget.videoIds) {
      if (addedAlr[id] == true) {
        // -- added
      } else {
        idsList.add(id);
        addedAlr[id] = true;
      }
    }
    return idsList;
  }();

  Future<bool> _confirmRemoveVideos() async {
    bool confirmed = false;
    await NamidaNavigator.inst.navigateDialog(
      dialog: CustomBlurryDialog(
        isWarning: true,
        normalTitleStyle: true,
        bodyText: "${lang.removeFromPlaylist}?",
        actions: [
          const CancelButton(),
          NamidaButton(
            colorScheme: Colors.red,
            text: lang.remove.toUpperCase(),
            onTap: () async {
              confirmed = true;
              NamidaNavigator.inst.closeDialog();
            },
          ),
        ],
      ),
    );
    return confirmed;
  }

  Future<void> _onAddToPlaylistTap(PlaylistForVideoItem playlist, void Function() onStart, void Function() onEnd) async {
    onStart();
    final done = await YoutiPie.playlistAction.addRemoveVideosInPlaylist(
      videosToAdd: videosList,
      videosToRemove: null,
      playlistId: playlist.playlistId,
      mainList: YtUtilsPlaylist.activeUserPlaylistsList,
      onUserPlaylistUpdated: _onUserPlaylistUpdated,
    );
    onEnd();
    if (done) {
      if (mounted) {
        setState(() {
          _newContainsVideo[playlist.playlistId] = true;
        });
      }
    }
  }

  Future<void> _onRemoveFromPlaylistTap(PlaylistForVideoItem playlist, void Function() onStart, void Function() onEnd) async {
    onStart();
    final done = await YoutiPie.playlistAction.addRemoveVideosInPlaylist(
      videosToAdd: null,
      videosToRemove: videosList,
      playlistId: playlist.playlistId,
      mainList: YtUtilsPlaylist.activeUserPlaylistsList,
      onUserPlaylistUpdated: _onUserPlaylistUpdated,
    );
    onEnd();
    if (done) {
      if (mounted) {
        setState(() {
          _newContainsVideo[playlist.playlistId] = false;
        });
      }
    }
  }

  Future<void> _onPlaylistTap(PlaylistForVideoItem pl, void Function() onStart, void Function() onEnd) async {
    if (isSingle) {
      if ((_newContainsVideo[pl.playlistId] ?? pl.containsVideo) == true) {
        final confirmed = await _confirmRemoveVideos();
        if (confirmed) _onRemoveFromPlaylistTap(pl, onStart, onEnd);
      } else {
        _onAddToPlaylistTap(pl, onStart, onEnd);
      }
    } else {
      if (_newContainsVideo[pl.playlistId] == true) {
        // -- already added all videos
        final confirmed = await _confirmRemoveVideos();
        if (confirmed) _onRemoveFromPlaylistTap(pl, onStart, onEnd);
      } else {
        final action = await NamidaOnTaps.inst.showDuplicatedDialogAction([
          PlaylistAddDuplicateAction.addAllAndRemoveOldOnes,
          PlaylistAddDuplicateAction.justAddEverything,
        ], displayTitle: false);
        if (action == PlaylistAddDuplicateAction.justAddEverything) {
          await _onAddToPlaylistTap(pl, onStart, onEnd);
        } else if (action == PlaylistAddDuplicateAction.addAllAndRemoveOldOnes) {
          await _onRemoveFromPlaylistTap(pl, onStart, () {});
          await _onAddToPlaylistTap(pl, () {}, onEnd);
        }
      }
    }
  }

  Future<void> _fetchPlaylistsForVideo(String videoId) async {
    final res = await YoutiPie.userplaylist.getPlaylistsForVideo(
      videoId: videoId,
      insertActiveAtTop: true,
    );
    if (res != null && mounted) {
      setState(() => _allPlaylists = res);
    }
  }

  void _fillPlaylistsLookup(YoutiPieUserPlaylistsResult res) {
    for (final item in res.items) {
      _playlistsLookup[item.id] = item;
    }
  }

  Future<void> _refetchNormalPlaylistsResult() async {
    final res = await YoutiPie.userplaylist.getUserPlaylists(details: ExecuteDetails.forceRequest());
    if (res == null || res.items.isEmpty || !mounted) return;
    setState(() => _fillPlaylistsLookup(res));
  }

  void _onUserPlaylistUpdated(PlaylistInfoItemUser newInfo) => _playlistsLookup[newInfo.id] = newInfo;

  final _scrollController = NamidaScrollController.create();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    _fetchPlaylistsForVideo(firstVideoId);
    final cached = YoutiPie.cacheBuilder.forUserPlaylists().withMaxPeriod(allowedDuration: const Duration(hours: 12)).readSyncRaw();
    if (cached != null) _fillPlaylistsLookup(cached.$1);
    if (cached == null || !cached.$2) _refetchNormalPlaylistsResult();
    super.initState();
  }

  Widget? _itemBuilder(BuildContext context, PlaylistForVideoItem pl) {
    final title = pl.playlistTitle ?? '?';
    final subtitle = pl.privacy?.toText();
    final info = _playlistsLookup[pl.playlistId];
    final thumbnailUrl = info?.thumbnails.pick()?.url;
    bool showBorder = false;
    if (isSingle) {
      showBorder = (_newContainsVideo[pl.playlistId] ?? pl.containsVideo) == true;
    } else {
      showBorder = _newContainsVideo[pl.playlistId] == true;
    }
    return NamidaLoadingSwitcher(
      builder: (loadingController) {
        final tileChild = Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Row(
            children: [
              const SizedBox(width: 8.0),
              YoutubeThumbnail(
                key: Key('${pl.playlistId}_$thumbnailUrl'),
                borderRadius: 8.0,
                width: 64.0,
                height: 64.0 * 9 / 16,
                customUrl: thumbnailUrl,
                isImportantInCache: false,
                type: ThumbnailType.playlist,
                forceSquared: false,
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NamidaText(
                      title,
                      style: NText.medium,
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      NamidaText(
                        subtitle,
                        style: NText.small,
                      ),
                  ],
                ),
              ),
              if (info?.videosCount != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: NamidaText(
                    info!.videosCount!.formatDecimal(),
                    style: NText.small,
                  ),
                ),
              SizedBox(
                width: 22.0,
                height: 22.0,
                child: isSingle
                    ? Padding(
                        padding: const EdgeInsets.all(2.0),
                        child: NamidaCheckMark(
                          size: 18.0,
                          active: showBorder,
                          loading: loadingController.isLoading,
                        ),
                      )
                    : _newContainsVideo[pl.playlistId] == true
                    ? const Icon(
                        Broken.tick_circle,
                        size: 22.0,
                      )
                    : const Icon(
                        Broken.add_circle,
                        size: 22.0,
                      ),
              ),
              const SizedBox(width: 12.0),
            ],
          ),
        );
        return NamidaPopupWrapper(
          openOnTap: false,
          childrenDefault: () => [
            NamidaPopupItem(
              icon: Broken.music_playlist,
              title: lang.goToPlaylist,
              onTap: () {
                final userPlaylist = _playlistsLookup[pl.playlistId];
                context.safePop();
                YTHostedPlaylistSubpage.fromId(
                  playlistId: pl.playlistId,
                  userPlaylist: userPlaylist,
                ).navigate();
              },
            ),
          ],
          child: NBuilder(
            selfAnimated: true,
            builder: (context, colors) {
              late final borderSide = BorderSide(
                width: 2.0,
                color: colors.secondary.withOpacityExt(0.5),
              );
              return NamidaInkWell(
                animationDurationMS: 200,
                margin: const EdgeInsets.symmetric(vertical: 4.0),
                width: widget.maxWidth,
                bgColor: NColors.card,
                decoration: BoxDecoration(
                  border: showBorder
                      ? Border(
                          left: borderSide,
                          bottom: borderSide,
                        )
                      : null,
                ),
                onTap: loadingController.isLoading ? null : () => _onPlaylistTap(pl, loadingController.startLoading, loadingController.stopLoading),
                child: tileChild,
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final allPlaylists = _allPlaylists;
    final createdPlaylists = _createdPlaylists;

    return Column(
      children: [
        Expanded(
          child: NamidaScrollbarWithController(
            controller: _scrollController,
            child: (c) => PullToRefresh(
              controller: c,
              onRefresh: () => _fetchPlaylistsForVideo(firstVideoId),
              maxDistance: 64.0,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: SmoothCustomScrollView(
                  controller: c,
                  slivers: [
                    const SliverPadding(
                      padding: EdgeInsets.only(top: 12.0),
                    ),
                    if (createdPlaylists != null)
                      SuperSliverList.builder(
                        itemCount: createdPlaylists.length,
                        itemBuilder: (context, index) {
                          return _itemBuilder(context, createdPlaylists[index]);
                        },
                      ),
                    allPlaylists == null
                        ? SliverToBoxAdapter(
                            child: ShimmerWrapper(
                              transparent: false,
                              shimmerEnabled: true,
                              child: SuperSmoothListView.builder(
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: 10,
                                shrinkWrap: true,
                                itemBuilder: (context, index) {
                                  return const NamidaInkWell(
                                    animationDurationMS: 200,
                                    margin: EdgeInsets.symmetric(vertical: 4.0),
                                    height: 52.0,
                                    bgColor: NColors.card,
                                  );
                                },
                              ),
                            ),
                          )
                        : SuperSliverList.builder(
                            itemCount: allPlaylists.length,
                            itemBuilder: (context, index) {
                              return _itemBuilder(context, allPlaylists[index]);
                            },
                          ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12.0),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            const SizedBox(width: 18.0),
            Expanded(
              child: NamidaInkWell(
                bgColor: NColors.fixed(NamidaNavigator.inheritedColorOf(context).withOpacityExt(0.16)),
                height: 48.0,
                borderRadius: 12.0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Broken.add),
                    const SizedBox(width: 8.0),
                    NamidaText(
                      lang.create,
                      style: NText.medium,
                    ),
                  ],
                ),
                onTap: () async {
                  const addAsInitial = true;
                  YtUtilsPlaylist().promptCreatePlaylist(
                    onButtonConfirm: (playlistTitle, privacy) async {
                      privacy ??= PlaylistPrivacy.private;
                      final newPlaylistId = await YoutubeInfoController.userplaylist.createPlaylist(
                        mainList: YtUtilsPlaylist.activeUserPlaylistsList,
                        title: playlistTitle,
                        // ignore: dead_code
                        initialVideoIds: addAsInitial ? videosList : [],
                        privacy: privacy,
                      );
                      if (newPlaylistId != null) {
                        if (mounted) {
                          setState(() {
                            _createdPlaylists ??= [];
                            _createdPlaylists!.add(
                              PlaylistForVideoItem(
                                playlistId: newPlaylistId,
                                playlistTitle: playlistTitle,
                                privacy: privacy,
                                containsVideo: addAsInitial,
                              ),
                            );
                          });
                          _scrollController.animateToEff(0.0, duration: const Duration(milliseconds: 400), curve: Curves.easeInOutQuart);
                        }

                        return true;
                      }
                      return false;
                    },
                  );
                },
              ),
            ),
            const SizedBox(width: 18.0),
          ],
        ),
      ],
    );
  }
}
