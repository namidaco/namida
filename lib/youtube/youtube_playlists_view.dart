import 'package:flutter/material.dart';

import 'package:history_manager/history_manager.dart';
import 'package:playlist_manager/module/playlist_id.dart';
import 'package:playlist_manager/playlist_manager.dart';
import 'package:youtipie/class/youtipie_feed/playlist_basic_info.dart';

import 'package:namida/base/tracks_search_wrapper.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/search_box_manager.dart';
import 'package:namida/controller/file_browser.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/time_ago_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/pages/subpages/playlist_tracks_subpage.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/expandable_box.dart';
import 'package:namida/ui/widgets/library/playlist_tags_chips_row.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_import_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';
import 'package:namida/youtube/pages/yt_playlist_subpage.dart';
import 'package:namida/youtube/widgets/yt_card.dart';
import 'package:namida/youtube/widgets/yt_history_video_card.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

class YoutubePlaylistsView extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.YOUTUBE_PLAYLISTS;

  final Iterable<String> idsToAdd;
  final bool isInsideAddSheet;
  final Rxn<String>? createdNameRx;
  final bool? minimalView;

  const YoutubePlaylistsView({
    super.key,
    this.idsToAdd = const <String>[],
    this.isInsideAddSheet = false,
    this.createdNameRx,
    this.minimalView,
  });

  @override
  State<YoutubePlaylistsView> createState() => _YoutubePlaylistsViewState();
}

class _YoutubePlaylistsViewState extends State<YoutubePlaylistsView> {
  Iterable<YoutubeID> getHistoryVideos(Map<int, List<YoutubeID>> map) {
    final videos = <String, YoutubeID>{};
    for (final trs in map.values) {
      for (var e in trs) {
        videos[e.id] ??= e;
      }
      if (videos.length >= 50) break;
    }
    videos.remove('');
    return videos.values;
  }

  List<YoutubeID> getFavouriteVideos(YoutubePlaylist playlist) {
    final videos = <YoutubeID>[];
    final all = playlist.tracks;
    for (int i = all.length - 1; i >= 0; i--) {
      videos.add(all[i]);
      if (videos.length >= 50) break;
    }

    return videos;
  }

  void _onAddToPlaylist({required YoutubePlaylist playlist, required bool allIdsExist, required bool allowAddingEverything}) {
    if (allIdsExist == true) {
      final indexes = <int>[];
      playlist.tracks.loopAdv((e, index) {
        if (widget.idsToAdd.contains(e.id)) {
          indexes.add(index);
        }
      });
      NamidaNavigator.inst.navigateDialog(
        dialog: CustomBlurryDialog(
          isWarning: true,
          normalTitleStyle: true,
          bodyText: "${lang.removeFromPlaylist} ${playlist.name.translatePlaylistName().addDQuotation()}?",
          actions: [
            const CancelButton(),
            NamidaButton(
              colorScheme: Colors.red,
              text: lang.remove.toUpperCase(),
              onTap: () {
                NamidaNavigator.inst.closeDialog();
                YoutubePlaylistController.inst.removeTracksFromPlaylist(playlist, indexes);
              },
            ),
          ],
        ),
      );
    } else {
      final duplicateActions = allowAddingEverything ? PlaylistAddDuplicateAction.valuesForAdd : PlaylistAddDuplicateAction.valuesForAddExcludingAddEverything;
      YoutubePlaylistController.inst.addTracksToPlaylist(playlist, widget.idsToAdd, duplicationActions: duplicateActions);
    }
  }

  final _searchBoxManager = SearchBoxManager();
  final _playlistsSliverKey = GlobalKey();
  ScrollController? _addSheetScrollController;
  List<String> _shownNames = const [];

  static const _playlistsItemExtent = Dimensions.youtubeCardItemExtent * 0.9;

  @override
  void initState() {
    super.initState();
    final createdNameRx = widget.createdNameRx;
    if (createdNameRx != null) {
      _addSheetScrollController = NamidaScrollController.create();
      createdNameRx.addListener(_scrollToCreated);
    }
  }

  @override
  void dispose() {
    super.dispose();
    _searchBoxManager.dispose();
    widget.createdNameRx?.removeListener(_scrollToCreated);
    _addSheetScrollController?.dispose();
  }

  void _scrollToCreated() async {
    final name = widget.createdNameRx?.value;
    if (name == null) return;
    await WidgetsBinding.instance.endOfFrame; // -- list rebuilds with it first
    final index = _shownNames.indexOf(name);
    if (index == -1) return;
    _addSheetScrollController?.animateToFixedExtentItem(_playlistsSliverKey.currentContext, index, _playlistsItemExtent);
  }

  bool _isReordering = false;

  void _toggleReordering() async {
    setState(() => _isReordering = !_isReordering);
    if (_isReordering) {
      await YoutubePlaylistController.inst.waitForPlaylistsLoad;
      YoutubePlaylistController.inst.ensureCustomOrderValid(removeNonExistent: true);

      if (settings.ytPlaylistSort.value != GroupSortType.custom || settings.ytPlaylistSortReversed.value) {
        // -- for consistent order while enabling/disabling
        settings.transaction(() {
          settings.ytPlaylistSort.save(GroupSortType.custom);
          settings.ytPlaylistSortReversed.save(false);
        });
        YoutubePlaylistController.inst.sortPlaylists();
      }
    }
  }

  void _closeDialog() => NamidaNavigator.inst.closeDialog();

  void _openPlaylist(YoutubePlaylist playlist) {
    YTNormalPlaylistSubpage(
      playlistName: playlist.name,
      queueSource: QueueSourceYoutubeID.ytPlaylist(playlist.name),
    ).navigate();
  }

  void _onPlaylistAddTap() {
    NamidaNavigator.inst.navigateDialog(
      dialogBuilder: (theme) => CustomBlurryDialog(
        theme: theme,
        normalTitleStyle: true,
        title: lang.choose,
        actions: const [
          CancelButton(addMargin: false),
        ],
        child: Column(
          children: [
            ObxO(
              rx: YoutubeImportController.inst.isImportingPlaylists,
              builder: (context, isImportingPlaylists) => CustomListTile(
                title: lang.import,
                icon: Broken.import_2,
                subtitle: 'Import takeout playlists. pick a single playlists directory, or a directory with multiple takeouts (folders/zips). duplicate playlists will be merged and video-sorted by date added',
                enabled: !isImportingPlaylists,
                trailing: NamidaIconButton(
                  tooltip: () => lang.open,
                  icon: Broken.export_1,
                  onPressed: () {
                    NamidaLinkUtils.openLink(AppSocial.YOUTUBE_TAKEOUT);
                  },
                ),
                onTap: () async {
                  NamidaNavigator.inst.closeDialog();

                  final dirPath = await NamidaFileBrowser.getDirectory(note: 'choose playlist directory from a google takeout');
                  if (dirPath == null) return;

                  final details = await YoutubeImportController.inst.importPlaylists(dirPath);
                  if (details == null) {
                    snackyy(
                      icon: Broken.forbidden,
                      message: "Operation Canceled",
                    );
                    return;
                  }
                  if (details.totalCount <= 0) {
                    snackyy(
                      icon: Broken.danger,
                      message: "Failed to import\nPlease choose a valid playlists directory taken from google takeout",
                      isError: true,
                    );
                    return;
                  }

                  final importedSucessText = lang.importedNPlaylistsSuccessfully(
                    number: details.countAfterMerging,
                    numberText: details.countAfterMerging.formatDecimal(),
                  );
                  final detailsText = 'Total Count: ${details.totalCount} | Merged Count: ${details.mergedCount} | Final Count: ${details.countAfterMerging}';
                  snackyy(
                    icon: Broken.copy_success,
                    message: '$importedSucessText\n$detailsText',
                    borderColor: Colors.green.withOpacityExt(0.8),
                  );
                },
              ),
            ),
            CustomListTile(
              icon: Broken.add_circle,
              title: lang.create,
              subtitle: lang.createNewPlaylist,
              onTap: () {
                _closeDialog();
                YTUtils.showCreateLocalYTPlaylistSheet();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final idsToAdd = widget.idsToAdd;
    final isMinimalView = widget.minimalView ?? idsToAdd.isNotEmpty;
    final disableSortOrEdit = widget.isInsideAddSheet;
    final disableMenu = widget.isInsideAddSheet;

    const playlistsItemExtent = _playlistsItemExtent;
    const playlistThumbnailHeight = playlistsItemExtent - Dimensions.tileBottomMargin - (Dimensions.youtubeCardItemVerticalPadding * 2);
    const playlistThumbnailWidth = playlistThumbnailHeight * 16 / 9;

    final searchBoxManager = _searchBoxManager;

    return NamidaScrollbarWithController(
      controller: _addSheetScrollController,
      libraryTab: widget.isInsideAddSheet ? null : LibraryTab.ytPlaylists,
      child: (sc) => SmoothCustomScrollView(
        controller: sc,
        slivers: [
          if (!isMinimalView) ...[
            const SliverPadding(padding: EdgeInsets.only(bottom: 12.0)),
            Obx(
              (context) {
                final history = YoutubeHistoryController.inst.historyMap.valueR;
                final length = YoutubeHistoryController.inst.totalHistoryItemsCount.valueR;
                final lengthDummy = length == -1;
                return _HorizontalSliverList(
                  queueSource: QueueSourceYoutubeID.ytHistoryFiltered,
                  title: lang.history,
                  icon: Broken.refresh,
                  onPageOpen: YTUtils.onYoutubeHistoryPlaylistTap,
                  onPlusTap: (lastItem) => YTUtils.onYoutubeHistoryPlaylistTap(initialListen: lastItem.dateAddedMS),
                  videos: getHistoryVideos(history),
                  playlistName: k_PLAYLIST_NAME_HISTORY,
                  playlistID: k_PLAYLIST_NAME_HISTORY,
                  displayTimeAgo: true,
                  totalVideosCountInMainList: lengthDummy ? 0 : length,
                  displayShimmer: lengthDummy,
                  playlistInfo: () => PlaylistBasicInfo(
                    id: '',
                    title: lang.history,
                    videosCountText: length.displayVideoKeyword,
                    videosCount: length,
                    thumbnails: [],
                  ),
                );
              },
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 8.0)),
            ObxO(
              rx: YoutubeHistoryController.inst.totalHistoryItemsCount,
              builder: (context, totalLength) => ObxO(
                rx: YoutubeHistoryController.inst.currentMostPlayedTimeRange,
                builder: (context, currentMostPlayedTimeRange) => ObxO(
                  rx: YoutubeHistoryController.inst.currentTopTracksMapListensReactive(currentMostPlayedTimeRange),
                  builder: (context, listensMap) {
                    final totalVideosCount = listensMap.length;
                    final videos = listensMap.keysSortedByValue
                        .where((e) => !e.isDummyVideoId)
                        .take(100)
                        .map(
                          (e) => YoutubeID(
                            id: e,
                            playlistID: const PlaylistID(id: k_PLAYLIST_NAME_MOST_PLAYED),
                          ),
                        )
                        .toFixedList();
                    return _HorizontalSliverList(
                      queueSource: QueueSourceYoutubeID.ytMostPlayed,
                      title: lang.mostPlayed,
                      icon: Broken.crown_1,
                      onPageOpen: YTUtils.onYoutubeMostPlayedPlaylistTap,
                      padding: const EdgeInsets.only(top: 8.0),
                      videos: videos,
                      subHeader: (scrollToStart) => YTMostPlayedVideosPage.getChipRow(context, onTimeRangeChanged: scrollToStart),
                      playlistName: '',
                      playlistID: k_PLAYLIST_NAME_MOST_PLAYED,
                      totalVideosCountInMainList: totalVideosCount,
                      displayShimmer: totalLength == -1,
                      listensMap: listensMap,
                      playlistInfo: () => PlaylistBasicInfo(
                        id: '',
                        title: lang.mostPlayed,
                        videosCountText: totalVideosCount.displayVideoKeyword,
                        videosCount: totalVideosCount,
                        thumbnails: [],
                      ),
                    );
                  },
                ),
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 8.0)),
            ObxOClass(
              rx: YoutubePlaylistController.inst.favouritesPlaylist,
              builder: (context, favs) {
                return ObxO(
                  rx: YoutubeHistoryController.inst.topTracksMapListens, // refresh cards after listens initialized
                  builder: (context, _) => _HorizontalSliverList(
                    queueSource: QueueSourceYoutubeID.ytFavourites,
                    title: lang.favourites,
                    icon: Broken.heart_circle,
                    onPageOpen: YTUtils.onYoutubeLikedPlaylistTap,
                    videos: getFavouriteVideos(favs.value),
                    playlistName: k_PLAYLIST_NAME_FAV,
                    playlistID: k_PLAYLIST_NAME_FAV,
                    displayTimeAgo: false,
                    totalVideosCountInMainList: favs.value.tracks.length,
                    playlistInfo: () => PlaylistBasicInfo(
                      id: '',
                      title: lang.favourites,
                      videosCountText: favs.value.tracks.length.displayVideoKeyword,
                      videosCount: favs.value.tracks.length,
                      thumbnails: [],
                    ),
                  ),
                );
              },
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 8.0)),
          ],
          const SliverPadding(padding: EdgeInsets.only(bottom: 12.0)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
              child: Row(
                children: [
                  Expanded(
                    child: Obx(
                      (context) => SearchPageTitleRow(
                        title: "${lang.playlists} - ${YoutubePlaylistController.inst.playlistsMap.length}",
                        icon: Broken.music_library_2,
                        trailing: const SizedBox(),
                        subtitleWidget: disableSortOrEdit
                            ? null
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  NamidaPopupWrapper(
                                    children: () => [
                                      Column(
                                        children: [
                                          ListTileWithCheckMark(
                                            activeRx: settings.ytPlaylistSortReversed,
                                            onTap: () => YoutubePlaylistController.inst.sortYTPlaylists(reverse: !settings.ytPlaylistSortReversed.value),
                                          ),
                                          ...GroupSortType.forYTPlaylists().map(
                                            (e) => ObxO(
                                              rx: settings.ytPlaylistSort,
                                              builder: (context, ytPlaylistSort) => SmallListTile(
                                                title: e.toText(),
                                                active: ytPlaylistSort == e,
                                                onTap: () => YoutubePlaylistController.inst.sortYTPlaylists(sortBy: e),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    child: ObxO(
                                      rx: settings.ytPlaylistSort,
                                      builder: (context, ytPlaylistSort) => NamidaText(
                                        ytPlaylistSort.toText(),
                                        style: NText.small,
                                        color: NColors.secondary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4.0),
                                  NamidaInkWell(
                                    onTap: () => YoutubePlaylistController.inst.sortYTPlaylists(reverse: !settings.ytPlaylistSortReversed.value),
                                    child: ObxO(
                                      rx: settings.ytPlaylistSortReversed,
                                      builder: (context, ytPlaylistSortReversed) => NIcon(
                                        ytPlaylistSortReversed ? Broken.arrow_up_3 : Broken.arrow_down_2,
                                        size: 16.0,
                                        color: NColors.secondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),

                  if (!disableSortOrEdit) ...[
                    NamidaInkWellButton(
                      icon: Broken.add_circle,
                      text: lang.add,
                      borderRadius: 8.0,
                      onTap: _onPlaylistAddTap,
                    ),
                    const SizedBox(width: 6.0),
                    NamidaTooltip(
                      message: () => _isReordering ? lang.disableReordering : lang.enableReordering,
                      child: NBuilder(
                        selfAnimated: true,
                        builder: (context, colors) => NamidaInkWellButton(
                          icon: Broken.edit_2,
                          text: '',
                          borderRadius: 8.0,
                          decoration: _isReordering
                              ? BoxDecoration(
                                  border: Border.all(
                                    color: colors.icon.withOpacityExt(0.4), // colors.primaryContainer.withOpacityExt(0.8)
                                  ),
                                )
                              : const BoxDecoration(),
                          onTap: _toggleReordering,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6.0),
                    NamidaInkWellButton(
                      icon: Broken.filter_search,
                      text: '',
                      borderRadius: 8.0,
                      onTap: searchBoxManager.toggleSearchBoxVisibility,
                    ),
                    const SizedBox(width: 4.0),
                  ],
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ObxO(
              rx: searchBoxManager.searchBoxVisible,
              builder: (context, searchBoxVisible) => AnimatedShow(
                show: searchBoxVisible,
                duration: const Duration(milliseconds: 250),
                child: ExcludeFocusTraversal(
                  excluding: !searchBoxVisible,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Row(
                      children: [
                        const SizedBox(width: 12.0),
                        Expanded(
                          child: SizedBox(
                            height: 42.0,
                            child: CustomTextField(
                              focusNode: searchBoxManager.searchFocusNode,
                              textFieldController: searchBoxManager.searchController,
                              textFieldHintText: lang.filterPlaylists,
                              onTextFieldValueChanged: searchBoxManager.updateSearchQuery,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        NamidaIconButton(
                          onPressed: searchBoxManager.onSearchCloseButtonPressed,
                          icon: Broken.close_circle,
                        ),
                        const SizedBox(width: 8.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 8.0)),
          if (!_isReordering)
            SliverToBoxAdapter(
              child: PlaylistTagsChipsRow(
                manager: YoutubePlaylistController.inst,
                padding: const EdgeInsets.only(bottom: 8.0),
              ),
            ),
          if (idsToAdd.isNotEmpty)
            SliverToBoxAdapter(
              child: ObxOClass(
                rx: YoutubePlaylistController.inst.favouritesPlaylist,
                builder: (context, favouritesPlaylist) {
                  bool? allIdsExist;
                  if (idsToAdd.isNotEmpty) {
                    allIdsExist = idsToAdd.every(favouritesPlaylist.isSubItemFavourite);
                  }

                  return YoutubeCard(
                    thumbnailType: ThumbnailType.playlist,
                    isImageImportantInCache: true,
                    extractColor: true,
                    thumbnailWidthPercentage: 0.75,
                    videoId: favouritesPlaylist.value.tracks.firstOrNull?.id,
                    thumbnailUrl: null,
                    shimmerEnabled: false,
                    title: favouritesPlaylist.value.name.translatePlaylistName(),
                    subtitle: favouritesPlaylist.value.creationDate.dateFormattedOriginal,
                    displaythirdLineText: true,
                    thirdLineText: TimeAgoController.dateMSSEFromNow(favouritesPlaylist.value.modifiedDate),
                    displayChannelThumbnail: false,
                    channelThumbnailUrl: '',
                    thumbnailHeight: playlistThumbnailHeight,
                    thumbnailWidth: playlistThumbnailWidth,
                    onTap: () {
                      _onAddToPlaylist(
                        playlist: favouritesPlaylist.value,
                        allIdsExist: allIdsExist == true,
                        allowAddingEverything: false,
                      );
                    },
                    smallBoxText: favouritesPlaylist.value.tracks.length.formatDecimal(),
                    smallBoxIcon: Broken.play_cricle,
                    checkmarkStatus: allIdsExist,
                    menuChildrenDefault: disableMenu
                        ? null
                        : () => YTUtils.getPlaylistMenuItems(context: context, playlist: favouritesPlaylist.value, queueSource: QueueSourceYoutubeID.ytFavourites),
                  );
                },
              ),
            ),
          if (idsToAdd.isNotEmpty)
            const SliverToBoxAdapter(
              child: NamidaContainerDivider(margin: EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0)),
            ),
          _isReordering
              ? ObxO(
                  rx: YoutubePlaylistController.inst.playlistsMap,
                  builder: (context, playlistsMap) => ObxO(
                    rx: YoutubePlaylistController.inst.getCustomIndicesOrderListRx(),
                    builder: (context, customIndicesOrderList) => NamidaSliverReorderableList(
                      itemExtent: playlistsItemExtent,
                      onReorder: (oldIndex, newIndex) async {
                        if (settings.ytPlaylistSort.value != GroupSortType.custom) {
                          settings.ytPlaylistSort.save(GroupSortType.custom);
                        }
                        YoutubePlaylistController.inst.onPlaylistReorder(oldIndex, newIndex);
                      },
                      itemCount: customIndicesOrderList!.length,
                      itemBuilder: (context, i) {
                        final name = customIndicesOrderList[i];
                        final playlist = playlistsMap[name]!;

                        final creationDateText = playlist.creationDate.dateFormattedOriginal;
                        return NamidaReordererableListener(
                          key: ValueKey(i),
                          durationMs: 100,
                          index: i,
                          child: InkWell(
                            onTap: () {},
                            child: Row(
                              children: [
                                const ThreeLineSmallContainers(
                                  enabled: true,
                                ),
                                Expanded(
                                  child: AbsorbPointer(
                                    child: YoutubeCard(
                                      thumbnailType: ThumbnailType.playlist,
                                      isImageImportantInCache: true,
                                      extractColor: true,
                                      thumbnailWidthPercentage: 0.75,
                                      videoId: playlist.tracks.firstOrNull?.id,
                                      thumbnailUrl: null,
                                      shimmerEnabled: false,
                                      title: playlist.name,
                                      subtitle: creationDateText,
                                      displaythirdLineText: true,
                                      thirdLineText: TimeAgoController.dateMSSEFromNow(playlist.modifiedDate),
                                      displayChannelThumbnail: false,
                                      channelThumbnailUrl: '',
                                      thumbnailHeight: playlistThumbnailHeight,
                                      thumbnailWidth: playlistThumbnailWidth,
                                      smallBoxText: playlist.tracks.length.formatDecimal(),
                                      smallBoxIcon: Broken.play_cricle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                )
              : ObxO(
                  rx: settings.ytPlaylistSort,
                  builder: (context, sort) {
                    final sortTextIsUseless =
                        sort == GroupSortType.title ||
                        sort == GroupSortType.numberOfTracks ||
                        sort == GroupSortType.duration ||
                        sort == GroupSortType.modifiedDate ||
                        sort == GroupSortType.creationDate;
                    final extraTextResolver = sortTextIsUseless ? null : YoutubePlaylistController.inst.getGroupSortExtraTextResolverPlaylist(sort);

                    late final existingStatus = <String, bool>{};
                    late final sortedIndices = <String, int>{};

                    return ObxPrefer(
                      enabled: sort.requiresHistory,
                      rx: YoutubeHistoryController.inst.topTracksMapListens,
                      builder: (context, _) => Obx(
                        (context) {
                          final playlistsMap = YoutubePlaylistController.inst.playlistsMap.valueR;

                          List<String> playlistsNames;
                          if (idsToAdd.isNotEmpty) {
                            // -- put playlists having the tracks at first
                            final playlistsNamesSorted = <String>[];
                            final shouldReSort = existingStatus.isEmpty; // sort only once, so that refresh won't make them jump around

                            for (final key in playlistsMap.keys) {
                              playlistsNamesSorted.add(key);
                              final playlist = playlistsMap[key]!;
                              final allTracksExist = idsToAdd.every((idToAdd) => playlist.tracks.firstWhereEff((e) => e.id == idToAdd) != null);
                              existingStatus[key] = allTracksExist;
                            }
                            playlistsNamesSorted.sortBy((key) => sortedIndices[key] ?? (existingStatus[key] == true ? -2 : -1));
                            if (shouldReSort) {
                              int index = 0;
                              for (final p in playlistsNamesSorted) {
                                sortedIndices[p] = index;
                                index++;
                              }
                            }
                            playlistsNames = playlistsNamesSorted;
                          } else {
                            playlistsNames = playlistsMap.keys.toList();
                          }

                          final searchQuery = searchBoxManager.searchQuery.valueR;
                          if (searchQuery.isNotEmpty) {
                            final playlistsTracks = playlistsNames.map((name) => playlistsMap[name]!.tracks).toFixedList();
                            final searchWeights = KeysSearchWrapper.createWeights(
                              playlistsTracks,
                              listensCount: (tracks) => tracks.getTotalListenCountOfUniqueVideos(),
                              tracksCount: (tracks) => tracks.length,
                            );
                            playlistsNames = searchBoxManager.filterPlaylistNames(playlistsNames, searchQuery, weights: searchWeights);
                          }

                          final tagsFilter = YoutubePlaylistController.inst.tagsFilter;
                          tagsFilter.revision.valueR;
                          playlistsNames = tagsFilter.apply(playlistsNames);
                          _shownNames = playlistsNames;

                          return SliverFixedExtentList.builder(
                            key: _playlistsSliverKey,
                            itemExtent: playlistsItemExtent,
                            itemCount: playlistsNames.length,
                            itemBuilder: (context, index) {
                              final name = playlistsNames[index];
                              final playlist = playlistsMap[name]!;
                              final allIdsExist = existingStatus[name];

                              final extraText = extraTextResolver?.call(playlist);

                              final creationDateText = playlist.creationDate.dateFormattedOriginal;
                              final subtitle = extraText != null && extraText.isNotEmpty
                                  ? [
                                      creationDateText,
                                      extraText,
                                    ].join(' • ')
                                  : creationDateText;
                              final modifiedDateText = TimeAgoController.dateMSSEFromNow(playlist.modifiedDate);
                              final tagsAndMoodsText = playlist.toTagsAndMoodsText();
                              final thirdLineText = tagsAndMoodsText.isEmpty ? modifiedDateText : '$modifiedDateText • $tagsAndMoodsText';

                              return NamidaPopupWrapper(
                                childrenDefault: disableMenu
                                    ? () => [
                                        NamidaPopupItem(
                                          icon: Broken.music_playlist,
                                          title: lang.goToPlaylist,
                                          onTap: () {
                                            context.safePop();
                                            _openPlaylist(playlist);
                                          },
                                        ),
                                      ]
                                    : () => YTUtils.getPlaylistMenuItems(context: context, playlist: playlist, queueSource: QueueSourceYoutubeID.ytPlaylist(playlist.name)),
                                openOnTap: false,
                                child: YoutubeCard(
                                  thumbnailType: ThumbnailType.playlist,
                                  isImageImportantInCache: true,
                                  extractColor: true,
                                  thumbnailWidthPercentage: 0.75,
                                  videoId: playlist.tracks.firstOrNull?.id,
                                  thumbnailUrl: null,
                                  shimmerEnabled: false,
                                  title: playlist.name,
                                  subtitle: subtitle,
                                  displaythirdLineText: true,
                                  thirdLineText: thirdLineText,
                                  displayChannelThumbnail: false,
                                  channelThumbnailUrl: '',
                                  thumbnailHeight: playlistThumbnailHeight,
                                  thumbnailWidth: playlistThumbnailWidth,
                                  onTap: () {
                                    if (idsToAdd.isNotEmpty) {
                                      _onAddToPlaylist(playlist: playlist, allIdsExist: allIdsExist == true, allowAddingEverything: true);
                                    } else {
                                      _openPlaylist(playlist);
                                    }
                                  },
                                  smallBoxText: playlist.tracks.length.formatDecimal(),
                                  smallBoxIcon: Broken.play_cricle,
                                  checkmarkStatus: allIdsExist,
                                  bottomRightWidgets: [
                                    PlaylistTagsColorDots(
                                      filter: YoutubePlaylistController.inst.tagsFilter,
                                      tags: playlist.tags,
                                    ),
                                    if (playlist.isPinned)
                                      const Icon(
                                        Broken.paperclip,
                                        size: 16.0,
                                      ),
                                  ],
                                  menuChildrenDefault: disableMenu
                                      ? null
                                      : () => YTUtils.getPlaylistMenuItems(context: context, playlist: playlist, queueSource: QueueSourceYoutubeID.ytPlaylist(playlist.name)),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
          if (!isMinimalView) kBottomPaddingWidgetSliver,
        ],
      ),
    );
  }
}

class _HorizontalSliverList extends StatefulWidget {
  final QueueSourceYoutubeID queueSource;
  final String title;
  final IconData icon;
  final void Function() onPageOpen;
  final void Function(YoutubeID lastItem)? onPlusTap;
  final Iterable<YoutubeID> videos;
  final String playlistName;
  final String playlistID;
  final PlaylistBasicInfo Function()? playlistInfo;
  final int totalVideosCountInMainList;
  final Widget Function(VoidCallback scrollToStart)? subHeader;
  final EdgeInsets padding;
  final bool displayTimeAgo;
  final bool displayShimmer;
  final ListensSortedMap<String>? listensMap;

  const _HorizontalSliverList({
    required this.queueSource,
    required this.title,
    required this.icon,
    required this.onPageOpen,
    this.onPlusTap,
    required this.videos,
    required this.playlistName,
    required this.playlistID,
    required this.playlistInfo,
    required this.totalVideosCountInMainList,
    this.subHeader,
    this.padding = const EdgeInsets.symmetric(vertical: 8.0),
    this.displayTimeAgo = false,
    this.displayShimmer = false,
    this.listensMap,
  });

  @override
  State<_HorizontalSliverList> createState() => _HorizontalSliverListState();
}

class _HorizontalSliverListState extends State<_HorizontalSliverList> {
  ScrollController? _scrollController;

  @override
  void initState() {
    super.initState();
    if (widget.subHeader != null) _scrollController = NamidaScrollController.create();
  }

  @override
  void dispose() {
    _scrollController?.dispose();
    super.dispose();
  }

  void _scrollToStart() {
    final sc = _scrollController;
    if (sc != null && sc.hasClients) sc.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final finalVideos = widget.videos is List<YoutubeID> ? widget.videos as List<YoutubeID> : widget.videos.toList();
    final remainingVideosCount = widget.totalVideosCountInMainList - finalVideos.length;

    const thumbHeight = 24.0 * 3.2;
    const thumbWidth = thumbHeight * 16 / 9;

    return VideoTilePropertiesProvider(
      configs: VideoTilePropertiesConfigs(
        queueSource: widget.queueSource,
        playlistName: widget.playlistName,
        playlistID: PlaylistID(id: widget.playlistID),
        displayTimeAgo: widget.displayTimeAgo,
        playlistInfo: widget.playlistInfo,
      ),
      builder: (properties) => SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NamidaInkWell(
              margin: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
              padding: widget.padding,
              onTap: widget.onPageOpen,
              child: Column(
                children: [
                  SearchPageTitleRow(
                    title: widget.title,
                    subtitle: widget.totalVideosCountInMainList.displayVideoKeyword,
                    icon: widget.icon,
                    trailing: const Icon(Broken.arrow_right_3),
                  ),
                  ?widget.subHeader?.call(_scrollToStart),
                ],
              ),
            ),
            SizedBox(
              height: widget.displayTimeAgo ? 132.0 : 124.0,
              child: widget.displayShimmer
                  ? ShimmerWrapper(
                      shimmerEnabled: true,
                      child: SuperSmoothListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 6.0),
                        scrollDirection: Axis.horizontal,
                        itemCount: 10,
                        itemBuilder: (context, index) {
                          return const NamidaInkWell(
                            animationDurationMS: 200,
                            margin: EdgeInsets.symmetric(horizontal: 4.0),
                            width: thumbWidth,
                            bgColor: NColors.card,
                          );
                        },
                      ),
                    )
                  : SuperSmoothListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.symmetric(horizontal: 6.0),
                      scrollDirection: Axis.horizontal,
                      itemCount: finalVideos.length + 1,
                      itemBuilder: (context, index) {
                        if (index == finalVideos.length + 1 - 1) {
                          return remainingVideosCount <= 0
                              ? const SizedBox()
                              : NamidaInkWell(
                                  onTap: widget.onPlusTap != null ? () => widget.onPlusTap!(finalVideos[finalVideos.length - 1]) : widget.onPageOpen,
                                  margin: const EdgeInsets.all(12.0),
                                  padding: const EdgeInsets.all(12.0),
                                  child: Center(
                                    child: NamidaText(
                                      "+${remainingVideosCount.formatDecimalShort()}",
                                      style: NText.medium,
                                    ),
                                  ),
                                );
                        }
                        return YTHistoryVideoCard(
                          properties: properties,
                          minimalCard: true,
                          videos: finalVideos,
                          index: index,
                          day: null,
                          minimalCardWidth: thumbWidth,
                          thumbnailHeight: thumbHeight,
                          overrideListens: widget.listensMap?[finalVideos[index].id] ?? [],
                          preferFetchNewInfo: true,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
