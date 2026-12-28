import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_scrollbar_modified/flutter_scrollbar_modified.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:path/path.dart' as p;
import 'package:playlist_manager/playlist_manager.dart';

import 'package:namida/base/pull_to_refresh.dart';
import 'package:namida/class/count_per_row.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/file_browser.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/smart_playlists/smart_playlists_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/create_smart_playlist_dialog.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/dialogs/track_stats_dialog.dart';
import 'package:namida/ui/pages/queues_page.dart';
import 'package:namida/ui/pages/smart_playlists_page.dart';
import 'package:namida/ui/pages/subpages/playlist_tracks_subpage.dart';
import 'package:namida/ui/pages/subpages/smart_playlist_tracks_subpage.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/expandable_box.dart';
import 'package:namida/ui/widgets/library/multi_artwork_card.dart';
import 'package:namida/ui/widgets/library/playlist_tags_chips_row.dart';
import 'package:namida/ui/widgets/library/playlist_tile.dart';
import 'package:namida/ui/widgets/sliver_cross_axis_extent_builder.dart';
import 'package:namida/ui/widgets/sort_by_button.dart';

/// By Default, sending tracks to add (i.e: addToPlaylistDialog) will:
/// 1. Hide Default Playlists.
/// 2. Hide Grid Widget.
/// 3. Disable bottom padding.
/// 4. Disable Scroll Controller.
class PlaylistsPage extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.PAGE_playlists;

  final List<Track>? tracksToAdd;
  final Rxn<String>? createdNameRx;
  final CountPerRow countPerRow;
  final bool animateTiles;
  final bool enableHero;

  const PlaylistsPage({
    super.key,
    this.tracksToAdd,
    this.createdNameRx,
    required this.countPerRow,
    this.animateTiles = true,
    required this.enableHero,
  });

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> with TickerProviderStateMixin, PullToRefreshMixin {
  bool get _shouldAnimate => widget.animateTiles && LibraryTab.playlists.shouldAnimateTiles;

  void _closeDialog() => NamidaNavigator.inst.closeDialog();

  Future<void> _importPlaylists({required bool keepSynced, required bool pickFolder}) async {
    Set<String> playlistsFilesPath;
    final tagsForPaths = <String, List<String>>{};
    if (pickFolder) {
      final dirs = await NamidaFileBrowser.pickDirectories(note: "${lang.import} (${lang.folders})");
      playlistsFilesPath = {};
      final allSubfiles = await dirs.mapConcurrent((d) => d.listAllIsolate(recursive: true), concurrency: 4);
      for (int i = 0; i < dirs.length; i++) {
        final dirPath = dirs[i].path;
        final dirName = dirPath.getFilename;
        for (var f in allSubfiles[i]) {
          if (f is File) {
            var path = f.path;
            if (NamidaFileExtensionsWrapper.m3u.isPathValid(path)) {
              playlistsFilesPath.add(path);
              final relativeDirPath = p.relative(path.getDirectoryPath, from: dirPath);
              final folderTag = relativeDirPath == '.' ? dirName : p.join(dirName, relativeDirPath);
              final folderTagPath = folderTag.replaceAll(p.separator, PlaylistTagsFilter.separator);
              tagsForPaths[path] = [folderTagPath];
            }
          }
        }
      }
    } else {
      final playlistsFiles = await NamidaFileBrowser.pickFiles(note: lang.import, allowedExtensions: NamidaFileExtensionsWrapper.m3u);
      playlistsFilesPath = playlistsFiles.map((f) => f.path).toSet();
    }
    if (playlistsFilesPath.isNotEmpty) {
      final importedCount = await PlaylistController.inst.prepareM3UPlaylists(forPaths: playlistsFilesPath, addAsM3U: keepSynced, tagsForPaths: tagsForPaths);
      PlaylistController.inst.sortPlaylists();
      String countText;
      bool hadError;
      if (importedCount != null) {
        if (importedCount < playlistsFilesPath.length) {
          hadError = true;
          countText = '${importedCount.formatDecimal()}/${playlistsFilesPath.length.formatDecimal()}';
        } else {
          hadError = false;
          countText = importedCount.formatDecimal();
        }
        snackyy(
          message: lang.importedNPlaylistsSuccessfully(number: importedCount, numberText: countText),
          borderColor: (hadError ? Colors.orange : Colors.green).withOpacityExt(0.6),
        );
      } else {
        snackyy(
          message: lang.error,
          isError: true,
        );
      }
    }
  }

  void _onAddPlaylistsTap() {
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
            CustomListTile(
              icon: Broken.shuffle,
              title: lang.random,
              subtitle: lang.generateRandomPlaylist,
              onTap: () {
                _closeDialog();
                final numbers = PlaylistController.inst.generateRandomPlaylist();
                if (numbers == 0) {
                  snackyy(title: lang.error, message: lang.noEnoughTracks);
                }
              },
            ),
            CustomListTile(
              icon: Broken.import_1,
              title: lang.import,
              subtitle: lang.playlistsImportM3uNative,
              trailing: NamidaIconButton(
                tooltip: () => lang.folder,
                icon: Broken.folder_2,
                onPressed: () {
                  _closeDialog();
                  _importPlaylists(keepSynced: false, pickFolder: true);
                },
              ),
              onTap: () async {
                _closeDialog();
                _importPlaylists(keepSynced: false, pickFolder: false);
              },
            ),
            CustomListTile(
              icon: Broken.add_circle,
              title: lang.create,
              subtitle: lang.createNewPlaylist,
              onTap: () {
                _closeDialog();
                const CreatePlaylistButton().promptCreate();
              },
            ),
            CustomListTile(
              icon: Broken.magicpen,
              title: lang.create,
              subtitle: lang.createNewSmartPlaylist,
              onTap: () {
                _closeDialog();
                NamidaNavigator.inst.navigateDialog(
                  dialog: const CreateSmartPlaylistDialog(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _onPlaylistButtonConfigTap() {
    NamidaNavigator.inst.navigateDialog(
      dialogBuilder: (theme) => CustomBlurryDialog(
        theme: theme,
        normalTitleStyle: true,
        title: lang.configure,
        actions: const [
          CancelButton(addMargin: false),
        ],
        child: Column(
          children: [
            ObxO(
              rx: settings.enableM3USyncStartup,
              builder: (context, m3usyncstartup) => CustomSwitchListTile(
                leading: const StackedIcon(
                  baseIcon: Broken.music_library_2,
                  secondaryIcon: Broken.refresh_square_2,
                  secondaryIconSize: 12.0,
                ),
                title: lang.playlistsImportM3uSyncedAutoImport,
                subtitle: lang.playlistsImportM3uSynced,
                onChanged: (isTrue) => settings.enableM3USyncStartup.save(!isTrue),
                value: m3usyncstartup,
              ),
            ),
            ObxO(
              rx: settings.importServerPlaylists,
              builder: (context, importServerPlaylists) => CustomSwitchListTile(
                leading: const StackedIcon(
                  baseIcon: Broken.cloud,
                  secondaryIcon: Broken.refresh_square_2,
                  secondaryIconSize: 12.0,
                ),
                title: lang.playlistsImportServerAutoImport,
                subtitle: lang.playlistsImportServer,
                onChanged: (isTrue) => settings.importServerPlaylists.save(!isTrue),
                value: importServerPlaylists,
              ),
            ),
            ObxO(
              rx: settings.playlistsCompactLayout,
              builder: (context, isCompact) => CustomSwitchListTile(
                icon: Broken.element_3,
                title: lang.compactLayout,
                onChanged: (isTrue) => settings.playlistsCompactLayout.save(!isTrue),
                value: isCompact,
              ),
            ),
          ],
        ),
      ),
    );
  }

  late final _addingOrder = _AddingOrder({...?widget.tracksToAdd});

  void _onAddToPlaylist({required LocalPlaylist playlist, required bool allTracksExist, required bool allowAddingEverything}) {
    final sorting = settings.groupSortingOf(MediaType.playlist);
    _addingOrder.freeze(sorting);
    if (allTracksExist == true) {
      final indexes = <int>[];
      playlist.tracks.loopAdv((e, index) {
        if (widget.tracksToAdd!.contains(e.track)) {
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
                PlaylistController.inst.removeTracksFromPlaylist(playlist, indexes);
              },
            ),
          ],
        ),
      );
    } else {
      final duplicateActions = allowAddingEverything ? PlaylistAddDuplicateAction.valuesForAdd : PlaylistAddDuplicateAction.valuesForAddExcludingAddEverything;
      PlaylistController.inst.addTracksToPlaylist(
        playlist,
        widget.tracksToAdd!,
        duplicationActions: duplicateActions,
      );
    }
  }

  bool _isReordering = false;

  void _toggleReordering() async {
    setState(() => _isReordering = !_isReordering);
    if (_isReordering) {
      await PlaylistController.inst.waitForPlaylistsLoad;
      PlaylistController.inst.ensureCustomOrderValid(removeNonExistent: true);
      final sorting = settings.groupSortingOf(MediaType.playlist);
      if (sorting.firstType != GroupSortType.custom || sorting.reverse) {
        // -- for consistent order while enabling/disabling
        final customSorting = SortChain.of(const [GroupSortType.custom]);
        settings.updateGroupSorting(MediaType.playlist, customSorting);
        PlaylistController.inst.sortPlaylists();
      }
    }
  }

  final _selection = _PlaylistsSelection();
  final _isSelecting = false.obs;
  final _selectionFocusNode = FocusNode(skipTraversal: true);
  final _collapsedSections = <PlaylistTagKey>{}.obs;
  final _playlistsSliverKey = GlobalKey();
  ScrollController? _dialogScrollController;

  void _onLayoutChange() => setState(() {});

  @override
  void initState() {
    super.initState();
    settings.playlistsCompactLayout.addListener(_onLayoutChange);
    final createdNameRx = widget.createdNameRx;
    if (createdNameRx != null) {
      _dialogScrollController = NamidaScrollController.create();
      createdNameRx.addListener(_scrollToCreated);
    }
  }

  @override
  void dispose() {
    settings.playlistsCompactLayout.removeListener(_onLayoutChange);
    _selection.dispose();
    _isSelecting.close();
    _selectionFocusNode.dispose();
    _collapsedSections.close();
    widget.createdNameRx?.removeListener(_scrollToCreated);
    _dialogScrollController?.dispose();
    super.dispose();
  }

  void _scrollToCreated() async {
    final name = widget.createdNameRx?.value;
    if (name == null) return;
    await WidgetsBinding.instance.endOfFrame; // -- list rebuilds with it first
    final index = _addingOrder._shownNames.indexOf(name);
    if (index == -1) return;
    _dialogScrollController?.animateToFixedExtentItem(_playlistsSliverKey.currentContext, index, Dimensions.playlistTileItemExtent);
  }

  void _startSelecting() {
    _selection.reset();
    _isSelecting.value = true;
    FocusScope.of(context).autofocus(_selectionFocusNode);
  }

  void _toggleSelecting() {
    if (_isSelecting.value) {
      _isSelecting.value = false;
    } else {
      _startSelecting();
    }
  }

  void _toggleSectionSelection(List<String> names) {
    if (!_isSelecting.value) _startSelecting();
    _selection.toggleNames(names);
  }

  void _toggleSectionCollapsed(PlaylistTagKey key) {
    final collapsedSections = _collapsedSections.value;
    final wasCollapsed = collapsedSections.remove(key);
    if (!wasCollapsed) collapsedSections.add(key);
    _collapsedSections.refresh();
  }

  void _playFiltered({required bool shuffle}) {
    final names = SearchSortController.inst.playlistSearchList.value;
    final tracks = PlaylistController.inst.getUniqueTracksOf(names);
    if (tracks.isEmpty) return;
    final filterText = PlaylistController.inst.tagsFilter.selection.toText();
    Player.inst.playOrPause(0, tracks, QueueSource.playlistTags(filterText), shuffle: shuffle);
  }

  List<NamidaPopupItem> _buildTagsMenuItems() {
    final isGrouped = settings.playlistsGroupByTags.value;
    return [
      NamidaPopupItem(
        icon: Broken.hierarchy_2,
        title: lang.groupByTags,
        selected: isGrouped,
        onTap: () => settings.playlistsGroupByTags.save(!isGrouped),
      ),
      if (settings.playlistsCompactLayout.value) ...[
        NamidaPopupItem(
          icon: Broken.task_square,
          title: lang.selectPlaylists,
          selected: _isSelecting.value,
          onTap: _toggleSelecting,
        ),
        NamidaPopupItem(
          icon: Broken.edit_2,
          title: lang.enableReordering,
          onTap: _toggleReordering,
        ),
      ],
    ];
  }

  ScrollbarThumbLabelResolver? _createThumbLabel() {
    if (settings.playlistsGroupByTags.value) return null; // -- sections dont follow the list order
    final playlists = SearchSortController.inst.playlistSearchList.value;
    final labelOf = SearchSortController.inst.getPlaylistsSortLabelResolver();
    return NamidaScrollbar.createListThumbLabel(playlists, labelOf);
  }

  @override
  Widget build(BuildContext context) {
    final tracksToAdd = widget.tracksToAdd;
    final isInsideDialog = tracksToAdd != null;
    final enableHero = !isInsideDialog;
    final isCompact = !isInsideDialog && settings.playlistsCompactLayout.value;
    final isExpanded = !isInsideDialog && !isCompact;
    const libraryTab = LibraryTab.playlists;
    final isScrolledToTop = libraryTab.scrollPosition <= 0;
    final enableTopSectionHero = enableHero && isScrolledToTop; // -- flights aren't clipped, cards partially scrolled away would cover the filter bar
    final scrollController = isInsideDialog ? null : libraryTab.scrollController;
    final defaultCardHorizontalPadding = Dimensions.inst.availableAppContentWidth * 0.045;
    final defaultCardHorizontalPaddingCenter = Dimensions.inst.availableAppContentWidth * 0.035;
    final countPerRowResolved = widget.countPerRow.resolve(context);

    const listHeader = ExpandableBoxEmptyAnimatedPadding(tab: libraryTab);
    final selectionBar = _PlaylistsSelectionBar(
      selection: _selection,
      onClose: _toggleSelecting,
    );

    final page = BackgroundWrapper(
      child: Listener(
        onPointerMove: (event) {
          final c = scrollController;
          if (c != null) onPointerMove(c, event);
        },
        onPointerUp: (event) => onRefresh(
          () => Future.wait([
            PlaylistController.inst.refreshM3UPlaylists(),
            Indexer.inst.refreshServerPlaylists(),
          ]),
        ),
        onPointerCancel: (event) => onVerticalDragFinish(),
        child: AnimationLimiter(
          child: ExpandableBoxColumn(
            tab: libraryTab,
            header: Obx(
              (context) {
                final finalPlaylistsLength = SearchSortController.inst.playlistSearchList.valueR.length;
                final totalPlaylistsLength = PlaylistController.inst.playlistsMap.valueR.length;
                String leftText = finalPlaylistsLength != totalPlaylistsLength
                    ? '$finalPlaylistsLength/${totalPlaylistsLength.displayPlaylistKeyword}'
                    : finalPlaylistsLength.displayPlaylistKeyword;
                final sorting = settings.groupSortingOfR(MediaType.playlist);
                final sortReverse = sorting.reverse;

                return ExpandableBox(
                  enableHero: widget.enableHero && enableHero,
                  gridWidget: isInsideDialog
                      ? null
                      : const ChangeGridCountWidget(
                          tab: libraryTab,
                        ),
                  isBarVisible: isInsideDialog || libraryTab.isBarVisible.valueR,
                  leftText: leftText,
                  leftTextIcon: libraryTab.toIcon(),
                  onSearchBoxVisibilityChange: (newShow) => ScrollSearchController.inst.onSearchBoxVisibiltyChange(libraryTab, newShow),
                  onCloseButtonPressed: () => ScrollSearchController.inst.clearSearchTextField(libraryTab),
                  sortByMenuWidget: SortByMenu(
                    title: sorting.entries.first.type.toText(),
                    popupMenuChild: const SortByMenuPlaylist(),
                    isCurrentlyReversed: sortReverse,
                    onReverseIconTap: () => SearchSortController.inst.sortMedia(MediaType.playlist, reverse: !sortReverse),
                  ),
                  textFieldController: libraryTab.textSearchControllerR,
                  textFieldHintText: lang.filterPlaylists,
                  onTextFieldValueChanged: (value) => SearchSortController.inst.searchMedia(value, MediaType.playlist),
                );
              },
            ),
            page: Stack(
              children: [
                NamidaScrollbar(
                  controller: scrollController,
                  thumbLabel: _createThumbLabel,
                  child: SmoothCustomScrollView(
                    controller: scrollController ?? _dialogScrollController,
                    slivers: [
                      if (!isInsideDialog) const SliverToBoxAdapter(child: listHeader),

                      if (isExpanded)
                        SliverToBoxAdapter(
                          child: NamidaHero(
                            enabled: enableTopSectionHero,
                            tag: 'PlaylistPage_TopRow',
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12.0),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  const SizedBox(width: 12.0),

                                  // Expanded(
                                  //   child: ObxO(
                                  //     rx: PlaylistController.inst.playlistsMap,
                                  //     builder: (context, playlistsMap) => Text(
                                  //       playlistsMap.length.displayPlaylistKeyword,
                                  //       style: textTheme.displayLarge,
                                  //       maxLines: 2,
                                  //       overflow: TextOverflow.ellipsis,
                                  //     ),
                                  //   ),
                                  // ),
                                  // const SizedBox(width: 12.0),
                                  NamidaButton(
                                    icon: Broken.add,
                                    text: lang.add,
                                    iconSize: 20.0,
                                    onTap: _onAddPlaylistsTap,
                                  ),
                                  // const SizedBox(width: 8.0),
                                  // NamidaButton(
                                  //   icon: Broken.pen_add,
                                  //   text: lang.create,
                                  //   iconSize: 19.0,
                                  //   onTap: () {
                                  //     showSettingDialogWithTextField(
                                  //       title: lang.createNewPlaylist,
                                  //       addNewPlaylist: true,
                                  //     );
                                  //   },
                                  // ),
                                  const SizedBox(width: 8.0),
                                  ObxO(
                                    rx: _isSelecting,
                                    builder: (context, isSelecting) => NBuilder(
                                      builder: (context, colors) => NamidaButton(
                                        icon: Broken.task_square,
                                        iconSize: 20.0,
                                        tooltip: () => lang.selectPlaylists,
                                        onTap: _toggleSelecting,
                                        colorScheme: isSelecting ? colors.secondaryContainer : null,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8.0),
                                  NBuilder(
                                    builder: (context, colors) => NamidaButton(
                                      icon: Broken.edit_2,
                                      iconSize: 20.0,
                                      tooltip: () => _isReordering ? lang.disableReordering : lang.enableReordering,
                                      onTap: _toggleReordering,
                                      colorScheme: _isReordering ? colors.secondaryContainer : null,
                                    ),
                                  ),
                                  const SizedBox(width: 8.0),
                                  NamidaButton(
                                    icon: Broken.setting_4,
                                    iconSize: 20.0,
                                    onTap: _onPlaylistButtonConfigTap,
                                  ),
                                  const SizedBox(width: 8.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (!isCompact) const SliverPadding(padding: EdgeInsets.only(top: 6.0)),

                      /// Default Playlists.
                      if (!isInsideDialog)
                        SliverToBoxAdapter(
                          child: SizedBox(
                            width: context.width,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(height: defaultCardHorizontalPadding * 0.5),
                                if (isCompact) ...[
                                  Row(
                                    children: [
                                      SizedBox(width: defaultCardHorizontalPadding),
                                      Expanded(
                                        child: NamidaHero(
                                          enabled: enableTopSectionHero,
                                          tag: 'DPC_smartplaylists',
                                          child: ObxO(
                                            rx: SmartPlaylistsController.inst.smartPlaylistsList,
                                            builder: (context, smartPlaylists) => DefaultPlaylistCard(
                                              colorScheme: Colors.deepPurple.shade300,
                                              icon: Broken.magicpen,
                                              title: lang.smartPlaylists,
                                              text: smartPlaylists.length.formatDecimal(),
                                              onTap: const SmartPlaylistsPage().navigate,
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: defaultCardHorizontalPaddingCenter),
                                      Expanded(
                                        child: NamidaHero(
                                          enabled: enableTopSectionHero,
                                          tag: 'DPC_add',
                                          child: DefaultPlaylistCard(
                                            colorScheme: Colors.grey,
                                            outlined: true,
                                            icon: Broken.add,
                                            title: lang.add,
                                            onTap: _onAddPlaylistsTap,
                                            trailing: NamidaTooltip(
                                              message: () => lang.configure,
                                              child: NamidaInkWell(
                                                borderRadius: 10.0,
                                                padding: const EdgeInsets.all(8.0),
                                                onTap: _onPlaylistButtonConfigTap,
                                                child: NIcon(
                                                  Broken.setting_4,
                                                  size: 20.0,
                                                  color: NColors.defaultIcon(),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: defaultCardHorizontalPadding),
                                    ],
                                  ),
                                  const SizedBox(height: 12.0),
                                ],
                                Row(
                                  children: [
                                    SizedBox(width: defaultCardHorizontalPadding),
                                    Expanded(
                                      child: NamidaHero(
                                        enabled: enableTopSectionHero,
                                        tag: 'DPC_history',
                                        child: ObxO(
                                          rx: HistoryController.inst.totalHistoryItemsCount,
                                          builder: (context, count) => DefaultPlaylistCard(
                                            colorScheme: Colors.grey,
                                            icon: Broken.refresh,
                                            title: lang.history,
                                            displayLoadingIndicator: count == -1,
                                            text: count.formatDecimal(),
                                            onTap: NamidaOnTaps.inst.onHistoryPlaylistTap,
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: defaultCardHorizontalPaddingCenter),
                                    Expanded(
                                      child: NamidaHero(
                                        enabled: enableTopSectionHero,
                                        tag: 'DPC_mostplayed',
                                        child: Obx(
                                          (context) => DefaultPlaylistCard(
                                            colorScheme: Colors.green,
                                            icon: Broken.award,
                                            title: lang.mostPlayed,
                                            displayLoadingIndicator: HistoryController.inst.isLoadingHistoryR,
                                            text: HistoryController.inst.topTracksMapListens.valueR.length.formatDecimal(),
                                            onTap: () => NamidaOnTaps.inst.onMostPlayedPlaylistTap(),
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: defaultCardHorizontalPadding),
                                  ],
                                ),
                                const SizedBox(height: 12.0),
                                Row(
                                  children: [
                                    SizedBox(width: defaultCardHorizontalPadding),
                                    Expanded(
                                      child: NamidaHero(
                                        enabled: enableTopSectionHero,
                                        tag: 'DPC_favs',
                                        child: ObxOClass(
                                          rx: PlaylistController.inst.favouritesPlaylist,
                                          builder: (context, favouritesPlaylist) => DefaultPlaylistCard(
                                            colorScheme: Colors.red,
                                            icon: Broken.heart,
                                            title: lang.favourites,
                                            text: favouritesPlaylist.value.tracks.length.formatDecimal(),
                                            onTap: () => NamidaOnTaps.inst.onNormalPlaylistTap(k_PLAYLIST_NAME_FAV),
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: defaultCardHorizontalPaddingCenter),
                                    Expanded(
                                      child: NamidaHero(
                                        enabled: enableTopSectionHero,
                                        tag: 'DPC_queues',
                                        child: ObxO(
                                          rx: QueueController.inst.totalQueuesCount,
                                          builder: (context, queuesCount) {
                                            final queuesCountText = queuesCount?.formatDecimal() ?? '';
                                            return DefaultPlaylistCard(
                                              colorScheme: Colors.blue,
                                              icon: Broken.driver,
                                              title: lang.queues,
                                              displayLoadingIndicator: queuesCount == null,
                                              text: queuesCountText,
                                              onTap: const QueuesPage().navigate,
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: defaultCardHorizontalPadding),
                                  ],
                                ),
                                SizedBox(height: defaultCardHorizontalPadding * 0.5),
                              ],
                            ),
                          ),
                        ),
                      if (isExpanded) ...[
                        const SliverPadding(padding: EdgeInsets.only(top: 10.0)),
                        SliverToBoxAdapter(
                          child: ObxO(
                            rx: SmartPlaylistsController.inst.smartPlaylistsList,
                            builder: (context, smartPlaylists) {
                              if (smartPlaylists.isEmpty) return const SizedBox();
                              return SizedBox(
                                height: 48.0,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: NamidaEndEdgeFeather(
                                        child: SuperSmoothListView.builder(
                                          padding: const EdgeInsetsDirectional.only(start: 4.0, end: 16.0),
                                          scrollDirection: Axis.horizontal,
                                          itemCount: smartPlaylists.length,
                                          itemBuilder: (context, index) {
                                            final smplWrapper = smartPlaylists[index];
                                            final imgFile = SmartPlaylistsController.inst.getArtworkFileForPlaylist(smplWrapper.value);
                                            return ConstrainedBox(
                                              constraints: BoxConstraints(maxWidth: context.width * 0.75),
                                              child: NamidaInkWell(
                                                margin: const EdgeInsets.symmetric(horizontal: 2.0),
                                                padding: const EdgeInsets.symmetric(vertical: 2.0),
                                                onTap: () {
                                                  SmartPlaylistTracksPage(
                                                    smartPlaylistWrapper: smplWrapper,
                                                  ).navigate();
                                                },
                                                onLongPress: () => NamidaDialogs.inst.showSmartPlaylistDialog(smplWrapper),
                                                borderRadius: 8.0,
                                                bgColor: const NColors(.secondary, opacity: 0.12),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    const SizedBox(width: 4.0),
                                                    ArtworkWidget(
                                                      key: ValueKey(imgFile),
                                                      track: null,
                                                      thumbnailSize: 48.0,
                                                      path: imgFile.path,
                                                      forceSquared: true,
                                                      icon: Broken.magicpen,
                                                    ),
                                                    const SizedBox(width: 6.0),
                                                    Flexible(
                                                      child: NamidaText(
                                                        smplWrapper.value.name,
                                                        softWrap: false,
                                                        overflow: TextOverflow.fade,
                                                        style: NText.medium,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 12.0),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6.0),
                                    NamidaButton(
                                      dense: true,
                                      iconSize: 20.0,
                                      borderRadius: 12.0,
                                      isMinimumSquared: true,
                                      colors: .normal,
                                      icon: Broken.export_1,
                                      tooltip: () => lang.viewAll,
                                      onTap: const SmartPlaylistsPage().navigate,
                                    ),
                                    const SizedBox(width: 12.0),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      const SliverPadding(padding: EdgeInsets.only(top: 12.0)),
                      if (isInsideDialog)
                        SliverToBoxAdapter(
                          child: ObxOClass(
                            rx: PlaylistController.inst.favouritesPlaylist,
                            builder: (context, favouritesPlaylist) {
                              bool? allTracksExist;
                              if (tracksToAdd.isNotEmpty) {
                                allTracksExist = tracksToAdd.every(favouritesPlaylist.isSubItemFavourite);
                              }
                              return PlaylistTile(
                                enableHero: enableHero,
                                playlistName: k_PLAYLIST_NAME_FAV,
                                onTap: () {
                                  _onAddToPlaylist(
                                    playlist: favouritesPlaylist.value,
                                    allTracksExist: allTracksExist == true,
                                    allowAddingEverything: false,
                                  );
                                },
                                checkmarkStatus: allTracksExist,
                                openPlaylistFocusing: tracksToAdd,
                              );
                            },
                          ),
                        ),
                      if (isInsideDialog)
                        const SliverToBoxAdapter(
                          child: NamidaContainerDivider(margin: EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0)),
                        ),
                      if (!_isReordering)
                        SliverToBoxAdapter(
                          child: PlaylistTagsChipsRow(
                            manager: PlaylistController.inst,
                            padding: const EdgeInsets.only(bottom: 8.0),
                            onPlay: _playFiltered,
                            extraMenuItems: isInsideDialog ? null : _buildTagsMenuItems,
                            showWhenEmpty: isCompact,
                          ),
                        ),
                      if (_isReordering && isCompact)
                        PinnedHeaderSliver(
                          child: _ReorderingBar(
                            onClose: _toggleReordering,
                          ),
                        ),
                      if (!_isReordering && !isInsideDialog)
                        PinnedHeaderSliver(
                          child: ObxO(
                            rx: _isSelecting,
                            builder: (context, isSelecting) => AnimatedShow(
                              show: isSelecting,
                              alignment: Alignment.topCenter,
                              child: selectionBar,
                            ),
                          ),
                        ),
                      _isReordering
                          ? ObxO(
                              rx: PlaylistController.inst.getCustomIndicesOrderListRx(),
                              builder: (context, customIndicesOrderList) => NamidaSliverReorderableList(
                                itemExtent: Dimensions.playlistTileItemExtent,
                                onReorder: (oldIndex, newIndex) async {
                                  final sorting = settings.groupSortingOf(MediaType.playlist);
                                  if (sorting.firstType != GroupSortType.custom) {
                                    final customSorting = sorting.withSingle(GroupSortType.custom);
                                    settings.updateGroupSorting(MediaType.playlist, customSorting);
                                  }
                                  PlaylistController.inst.onPlaylistReorder(oldIndex, newIndex);
                                },
                                itemCount: customIndicesOrderList!.length,
                                itemBuilder: (context, i) {
                                  final name = customIndicesOrderList[i];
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
                                              child: PlaylistTile(
                                                enableHero: enableHero,
                                                playlistName: name,
                                                onTap: null,
                                                checkmarkStatus: null,
                                                showMoreIcon: false,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            )
                          : Obx(
                              (context) {
                                final sorting = settings.groupSortingOfR(MediaType.playlist);
                                final sort = sorting.entries.first.type;
                                final sortTextIsUseless = sort == GroupSortType.title || sort == GroupSortType.numberOfTracks || sort == GroupSortType.duration;
                                final extraTextResolver = sortTextIsUseless ? null : SearchSortController.inst.getGroupSortExtraTextResolverPlaylist(sort);
                                final existingStatus = _addingOrder.existingStatus;

                                return ObxPrefer(
                                  enabled: sort.requiresHistory,
                                  rx: HistoryController.inst.topTracksMapListens,
                                  builder: (context, _) => ObxO(
                                    rx: settings.playlistsGroupByTags,
                                    builder: (context, groupByTags) => ObxO(
                                      rx: PlaylistController.inst.playlistsMap,
                                      builder: (context, playlistsMap) => ObxO(
                                        rx: SearchSortController.inst.playlistSearchList,
                                        builder: (context, playlistSearchListPre) {
                                          final playlistSearchList = tracksToAdd != null && tracksToAdd.isNotEmpty
                                              ? _addingOrder.sort(playlistSearchListPre, playlistsMap, sorting)
                                              : playlistSearchListPre;

                                          final onAddTap = tracksToAdd == null
                                              ? null
                                              : (LocalPlaylist playlist, bool allTracksExist) => _onAddToPlaylist(
                                                  playlist: playlist,
                                                  allTracksExist: allTracksExist,
                                                  allowAddingEverything: true,
                                                );

                                          final isGrouped = groupByTags && !isInsideDialog;
                                          if (!isGrouped) {
                                            return ObxO(
                                              rx: _isSelecting,
                                              builder: (context, isSelecting) => _PlaylistsSliver(
                                                key: _playlistsSliverKey,
                                                names: playlistSearchList,
                                                playlistsMap: playlistsMap,
                                                countPerRow: widget.countPerRow,
                                                countPerRowResolved: countPerRowResolved,
                                                enableHero: enableHero,
                                                shouldAnimate: _shouldAnimate,
                                                extraTextResolver: extraTextResolver,
                                                existingStatus: existingStatus,
                                                onAddTap: onAddTap,
                                                tracksToAdd: tracksToAdd,
                                                selection: isSelecting ? _selection : null,
                                              ),
                                            );
                                          }

                                          final sections = PlaylistController.inst.tagsFilter.groupByTopLevelTag(playlistSearchList);
                                          return ObxO(
                                            rx: _isSelecting,
                                            builder: (context, isSelecting) => ObxO(
                                              rx: _collapsedSections,
                                              builder: (context, collapsedSections) => SliverMainAxisGroup(
                                                slivers: [
                                                  for (final section in sections) ...[
                                                    SliverToBoxAdapter(
                                                      child: _TagSectionHeader(
                                                        section: section,
                                                        isCollapsed: collapsedSections.contains(section.key),
                                                        selection: isSelecting ? _selection : null,
                                                        onTap: () => _toggleSectionCollapsed(section.key),
                                                        onLongPress: () => _toggleSectionSelection(section.names),
                                                      ),
                                                    ),
                                                    if (!collapsedSections.contains(section.key))
                                                      _PlaylistsSliver(
                                                        names: section.names,
                                                        playlistsMap: playlistsMap,
                                                        countPerRow: widget.countPerRow,
                                                        countPerRowResolved: countPerRowResolved,
                                                        enableHero: false, // -- a playlist can show up in multiple sections
                                                        shouldAnimate: _shouldAnimate,
                                                        extraTextResolver: extraTextResolver,
                                                        existingStatus: existingStatus,
                                                        onAddTap: onAddTap,
                                                        tracksToAdd: tracksToAdd,
                                                        selection: isSelecting ? _selection : null,
                                                      ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                      if (!isInsideDialog) kBottomPaddingWidgetSliver,
                    ],
                  ),
                ),
                pullToRefreshWidget,
              ],
            ),
          ),
        ),
      ),
    );
    if (isInsideDialog) return page;
    return _SelectionShortcuts(
      selection: _selection,
      isSelectingRx: _isSelecting,
      focusNode: _selectionFocusNode,
      onClose: _toggleSelecting,
      child: page,
    );
  }
}

/// playlists having the tracks go first, the first add/remove freezes the order so edited playlists don't jump around, until the sorting changes.
class _AddingOrder {
  final Set<Track> tracksToAdd;
  _AddingOrder(this.tracksToAdd);

  final existingStatus = <String, bool>{};

  List<String> _shownNames = const [];
  Map<String, int>? _frozenIndices;
  SortChain<GroupSortType>? _frozenSorting;

  List<String> sort(List<String> names, Map<String, LocalPlaylist> playlistsMap, SortChain<GroupSortType> sorting) {
    final writableNames = <String>[];
    for (final key in names) {
      final playlist = playlistsMap[key]!;
      if (playlist.isReadOnly) continue;
      writableNames.add(key);
      existingStatus[key] = _hasAllTracks(playlist);
    }
    final frozenIndices = sorting == _frozenSorting ? _frozenIndices : null;
    final shownNames = writableNames.sortedByPrecomputed((key) => frozenIndices?[key] ?? (existingStatus[key] == true ? -2 : -1));
    _shownNames = shownNames;
    return shownNames;
  }

  bool _hasAllTracks(LocalPlaylist playlist) {
    final missingTracks = Set<Track>.of(tracksToAdd);
    for (final e in playlist.tracks) {
      if (missingTracks.remove(e.track) && missingTracks.isEmpty) return true;
    }
    return false;
  }

  void freeze(SortChain<GroupSortType> sorting) {
    if (sorting == _frozenSorting) return;
    final indices = <String, int>{};
    int index = 0;
    for (final name in _shownNames) {
      indices[name] = index;
      index++;
    }
    _frozenIndices = indices;
    _frozenSorting = sorting;
  }
}

// by claude
class _PlaylistsSelection {
  final selectedNames = <String>{}.obs;

  /// the last tapped playlist, where a ranged selection starts.
  String? _anchorName;

  /// [visibleNames] is the list [name] was tapped in.
  void onTap(String name, List<String> visibleNames) {
    if (HardwareKeyboard.instance.isShiftPressed) {
      selectRange(name, visibleNames);
    } else {
      toggle(name);
    }
  }

  void toggle(String name) {
    final names = selectedNames.value;
    final wasSelected = names.remove(name);
    if (!wasSelected) names.add(name);
    _anchorName = name;
    selectedNames.refresh();
  }

  /// selects everything between the last tapped playlist and [name].
  void selectRange(String name, List<String> visibleNames) {
    final anchorName = _anchorName;
    final anchorIndex = anchorName == null ? -1 : visibleNames.indexOf(anchorName);
    final index = visibleNames.indexOf(name);
    if (anchorIndex == -1 || index == -1) return toggle(name);
    final startIndex = anchorIndex < index ? anchorIndex : index;
    final endIndex = anchorIndex < index ? index : anchorIndex;
    final range = visibleNames.getRange(startIndex, endIndex + 1);
    selectedNames.value.addAll(range);
    _anchorName = name;
    selectedNames.refresh();
  }

  void selectAll() {
    final visibleNames = SearchSortController.inst.playlistSearchList.value;
    selectedNames.value.addAll(visibleNames);
    selectedNames.refresh();
  }

  void toggleSelectAll() {
    final visibleNames = SearchSortController.inst.playlistSearchList.value;
    final selected = selectedNames.value;
    final isAllSelected = selected.length >= visibleNames.length && visibleNames.every(selected.contains);
    if (isAllSelected) {
      selected.clear();
    } else {
      selected.addAll(visibleNames);
    }
    selectedNames.refresh();
  }

  void toggleNames(List<String> names) {
    final selected = selectedNames.value;
    final isAllSelected = names.every(selected.contains);
    if (isAllSelected) {
      selected.removeAll(names);
    } else {
      selected.addAll(names);
    }
    selectedNames.refresh();
  }

  void invert() {
    final visibleNames = SearchSortController.inst.playlistSearchList.value;
    final selected = selectedNames.value;
    for (final name in visibleNames) {
      final wasSelected = selected.remove(name);
      if (!wasSelected) selected.add(name);
    }
    selectedNames.refresh();
  }

  void _clear() {
    selectedNames.value.clear();
    selectedNames.refresh();
  }

  void reset() {
    _anchorName = null;
    _clear();
  }

  int countTracks() {
    final playlists = PlaylistController.inst.playlistsMap.value;
    int count = 0;
    for (final name in selectedNames.value) {
      count += playlists[name]?.tracks.length ?? 0;
    }
    return count;
  }

  void editTags() {
    showSetPlaylistsTagsDialog(
      manager: PlaylistController.inst,
      playlistsNames: selectedNames.value,
    );
  }

  void togglePin() {
    final playlists = PlaylistController.inst.playlistsMap.value;
    final names = selectedNames.value;
    bool areAllPinned = true;
    for (final name in names) {
      if (playlists[name]?.isPinned != true) {
        areAllPinned = false;
        break;
      }
    }
    final edit = PlaylistMetadataEdit(isPinned: !areAllPinned);
    final edits = {for (final name in names) name: edit};
    PlaylistController.inst.updatePlaylistsMetadata(edits);
  }

  void play({required bool shuffle}) {
    final tracks = PlaylistController.inst.getUniqueTracksOf(selectedNames.value);
    if (tracks.isEmpty) return;
    Player.inst.playOrPause(0, tracks, QueueSource.selectedTracks, shuffle: shuffle);
  }

  static int _countM3UPlaylists(List<String> names) {
    final playlists = PlaylistController.inst.playlistsMap.value;
    int count = 0;
    for (final name in names) {
      if (playlists[name]?.m3uPath != null) count++;
    }
    return count;
  }

  void promptMerge() {
    final names = selectedNames.value.toList();
    final m3uCount = _countM3UPlaylists(names);
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final removeMergedRx = false.obs;
    final deleteM3UFilesRx = false.obs;
    NamidaNavigator.inst.navigateDialog(
      onDisposing: () {
        controller.dispose();
        removeMergedRx.close();
        deleteM3UFilesRx.close();
      },
      dialog: Form(
        key: formKey,
        child: CustomBlurryDialog(
          title: lang.merge,
          normalTitleStyle: true,
          actions: [
            const CancelButton(),
            NamidaButton(
              text: lang.merge,
              onTap: () {
                final isValid = formKey.currentState?.validate() ?? false;
                if (!isValid) return;
                final removeMerged = removeMergedRx.value;
                final deleteM3UFiles = removeMerged && deleteM3UFilesRx.value;
                NamidaNavigator.inst.closeDialog();
                if (removeMerged) _clear();
                PlaylistController.inst.mergePlaylists(names, controller.text, removeMerged: removeMerged, deleteM3UFiles: deleteM3UFiles);
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                height: 12.0,
              ),
              CustomTagTextField(
                controller: controller,
                hintText: names.join(' + '),
                labelText: lang.name,
                validator: PlaylistController.inst.validatePlaylistName,
              ),
              const SizedBox(
                height: 12.0,
              ),
              ListTileWithCheckMark(
                dense: true,
                activeRx: removeMergedRx,
                icon: Broken.trash,
                title: '${lang.delete}: ${names.length.displayPlaylistKeyword}',
                onTap: removeMergedRx.toggle,
              ),
              if (m3uCount > 0) ...[
                const SizedBox(
                  height: 6.0,
                ),
                ObxO(
                  rx: removeMergedRx,
                  builder: (context, removeMerged) => AnimatedEnabled(
                    enabled: removeMerged,
                    child: ListTileWithCheckMark(
                      dense: true,
                      activeRx: deleteM3UFilesRx,
                      icon: Broken.broom,
                      title: '${lang.delete}: ${lang.m3uPlaylist}',
                      subtitle: m3uCount.displayPlaylistKeyword,
                      onTap: deleteM3UFilesRx.toggle,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void export() {
    final names = selectedNames.value.toList();
    final defaultDirectoryPath = AppDirs.M3UPlaylists;
    NamidaNavigator.inst.navigateDialog(
      dialog: CustomBlurryDialog(
        title: '${lang.export} (M3U)',
        normalTitleStyle: true,
        icon: Broken.directbox_send,
        actions: const [
          CancelButton(),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomListTile(
              icon: Broken.folder,
              title: lang.convertToM3UPlaylist,
              subtitle: defaultDirectoryPath.toDisplayPath(),
              trailingRaw: NamidaTooltip(
                message: () => lang.defaultLabel,
                child: const Icon(
                  Broken.star_1,
                  size: 18.0,
                ),
              ),
              onTap: () {
                NamidaNavigator.inst.closeDialog();
                _convertToM3U(names);
              },
            ),
            CustomListTile(
              icon: Broken.folder_add,
              title: lang.pickFromStorage,
              onTap: () async {
                NamidaNavigator.inst.closeDialog();
                final directoryPath = await NamidaFileBrowser.getDirectory(note: lang.export);
                if (directoryPath == null) return;
                await _exportTo(names, directoryPath);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportTo(List<String> names, String directoryPath) async {
    if (!await requestManageStoragePermission()) return;
    final exportedCount = await PlaylistController.inst.exportPlaylistsToM3UFiles(names, directoryPath);
    snackyy(message: '${lang.savedIn}: ${directoryPath.toDisplayPath()} (${exportedCount.displayPlaylistKeyword})');
  }

  Future<void> _convertToM3U(List<String> names) async {
    if (!await requestManageStoragePermission()) return;
    final convertedCount = await PlaylistController.inst.convertPlaylistsToM3U(names);
    snackyy(message: '${lang.savedIn}: ${AppDirs.M3UPlaylists.toDisplayPath()} (${convertedCount.displayPlaylistKeyword})');
  }

  void promptDelete() {
    final names = selectedNames.value.toList();
    if (names.isEmpty) return;
    final m3uCount = _countM3UPlaylists(names);
    final deleteM3UFilesRx = false.obs;
    NamidaNavigator.inst.navigateDialog(
      onDisposing: deleteM3UFilesRx.close,
      dialog: CustomBlurryDialog(
        isWarning: true,
        normalTitleStyle: true,
        actions: [
          const CancelButton(),
          NamidaButton(
            colorScheme: Colors.red,
            text: lang.delete.toUpperCase(),
            onTap: () {
              final deleteM3UFiles = deleteM3UFilesRx.value;
              NamidaNavigator.inst.closeDialog();
              _clear();
              PlaylistController.inst.removePlaylists(names, deleteM3UFiles: deleteM3UFiles);
            },
          ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              NamidaText(
                '${lang.delete}: ${names.length.displayPlaylistKeyword}?',
                style: NText.medium,
              ),
              if (m3uCount > 0) ...[
                const SizedBox(
                  height: 12.0,
                ),
                ListTileWithCheckMark(
                  dense: true,
                  activeRx: deleteM3UFilesRx,
                  icon: Broken.broom,
                  title: '${lang.delete}: ${lang.m3uPlaylist}',
                  subtitle: m3uCount.displayPlaylistKeyword,
                  onTap: deleteM3UFilesRx.toggle,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void dispose() => selectedNames.close();
}

class _PlaylistsSliver extends StatelessWidget {
  final List<String> names;
  final Map<String, LocalPlaylist> playlistsMap;
  final CountPerRow countPerRow;
  final int countPerRowResolved;
  final bool enableHero;
  final bool shouldAnimate;
  final String? Function(LocalPlaylist playlist)? extraTextResolver;
  final Map<String, bool> existingStatus;
  final void Function(LocalPlaylist playlist, bool allTracksExist)? onAddTap;
  final List<Track>? tracksToAdd;
  final _PlaylistsSelection? selection;

  const _PlaylistsSliver({
    super.key,
    required this.names,
    required this.playlistsMap,
    required this.countPerRow,
    required this.countPerRowResolved,
    required this.enableHero,
    required this.shouldAnimate,
    required this.extraTextResolver,
    required this.existingStatus,
    required this.onAddTap,
    required this.tracksToAdd,
    required this.selection,
  });

  @override
  Widget build(BuildContext context) {
    final selection = this.selection;
    if (countPerRowResolved == 1) {
      return SliverFixedExtentList.builder(
        itemCount: names.length,
        itemExtent: Dimensions.playlistTileItemExtent,
        itemBuilder: (context, i) {
          final key = names[i];
          final playlist = playlistsMap[key]!;
          final extraText = extraTextResolver?.call(playlist);
          final Widget tile;
          if (selection != null) {
            tile = ObxO(
              rx: selection.selectedNames,
              builder: (context, selectedNames) => PlaylistTile(
                enableHero: enableHero,
                playlistName: key,
                onTap: () => selection.onTap(key, names),
                onLongPress: () => selection.selectRange(key, names),
                checkmarkStatus: selectedNames.contains(key),
                extraText: extraText,
              ),
            );
          } else {
            final allTracksExist = existingStatus[key];
            final onAddTap = this.onAddTap;
            tile = PlaylistTile(
              enableHero: enableHero,
              playlistName: key,
              onTap: onAddTap != null ? () => onAddTap(playlist, allTracksExist == true) : () => NamidaOnTaps.inst.onNormalPlaylistTap(key),
              checkmarkStatus: allTracksExist,
              extraText: extraText, // dont fallback to prevent confusion
              openPlaylistFocusing: tracksToAdd,
            );
          }
          return AnimatingTile(
            position: i,
            shouldAnimate: shouldAnimate,
            allowTilting: true,
            child: tile,
          );
        },
      );
    }
    if (countPerRowResolved < 1) return const SliverToBoxAdapter();
    return SliverCrossAxisExtentBuilder(
      builder: (context, crossAxisExtent) {
        const childAspectRatio = 0.8;
        final cardWidth = crossAxisExtent / countPerRowResolved;
        final cardHeight = cardWidth / childAspectRatio;
        final cardImageSize = MultiArtworkCard.imageSizeOf(cardWidth);
        final cardTextAreaHeight = (cardHeight - cardImageSize).withMinimum(0.0);
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: countPerRowResolved,
            childAspectRatio: childAspectRatio,
            mainAxisSpacing: 8.0,
          ),
          itemCount: names.length,
          itemBuilder: (context, i) {
            final key = names[i];
            final playlist = playlistsMap[key]!;
            final extraText = extraTextResolver?.call(playlist);
            final Widget card;
            if (selection != null) {
              card = ObxO(
                rx: selection.selectedNames,
                builder: (context, selectedNames) => _PlaylistGridCard(
                  playlist: playlist,
                  countPerRow: countPerRow,
                  width: cardWidth,
                  height: cardHeight,
                  textAreaHeight: cardTextAreaHeight,
                  enableHero: enableHero,
                  extraText: extraText,
                  isSelected: selectedNames.contains(key),
                  onTap: () => selection.onTap(key, names),
                  onLongPress: () => selection.selectRange(key, names),
                ),
              );
            } else {
              card = _PlaylistGridCard(
                playlist: playlist,
                countPerRow: countPerRow,
                width: cardWidth,
                height: cardHeight,
                textAreaHeight: cardTextAreaHeight,
                enableHero: enableHero,
                extraText: extraText,
                isSelected: null,
                onTap: () => NamidaOnTaps.inst.onNormalPlaylistTap(key),
                onLongPress: () => NamidaDialogs.inst.showPlaylistDialog(key),
              );
            }
            return AnimatingGrid(
              countPerRowResolved: countPerRowResolved,
              columnCount: names.length,
              position: i,
              shouldAnimate: shouldAnimate,
              child: card,
            );
          },
        );
      },
    );
  }
}

class _PlaylistGridCard extends StatelessWidget {
  final LocalPlaylist playlist;
  final CountPerRow countPerRow;
  final double width;
  final double height;
  final double textAreaHeight;
  final bool enableHero;
  final String? extraText;
  final bool? isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _PlaylistGridCard({
    required this.playlist,
    required this.countPerRow,
    required this.width,
    required this.height,
    required this.textAreaHeight,
    required this.enableHero,
    required this.extraText,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final name = playlist.name;
    final remoteInfo = playlist.getRemoteInfo();
    final isSelected = this.isSelected;
    final m3uPath = playlist.m3uPath;
    final iconSize = (textAreaHeight * 0.34).withMaximum(18.0);
    Widget? sourceBadge;
    if (m3uPath != null) {
      sourceBadge = _PlaylistSourceBadge(
        tooltip: () => "${lang.m3uPlaylist}\n${m3uPath.toShortDisplayPath()}",
        iconSize: iconSize,
        textAreaHeight: textAreaHeight,
        child: Icon(
          Broken.music_filter,
          size: iconSize,
        ),
      );
    } else if (remoteInfo != null) {
      final assetImagePath = remoteInfo.$2;
      final assetImageHeight = iconSize * 0.9;
      final Widget sourceIcon = assetImagePath != null
          ? Image.asset(
              assetImagePath,
              height: assetImageHeight,
            )
          : Icon(
              Broken.cloud,
              size: iconSize,
            );
      sourceBadge = _PlaylistSourceBadge(
        tooltip: () => "${lang.readOnlyPlaylist}\n${remoteInfo.$1}",
        iconSize: iconSize,
        textAreaHeight: textAreaHeight,
        child: sourceIcon,
      );
    }
    final isPinned = playlist.isPinned;
    final tagColors = PlaylistController.inst.tagsFilter.colorsOf(playlist.tags);
    final hasMarks = isPinned || tagColors.isNotEmpty;
    final marksBadgeBottom = (textAreaHeight - 1.0).withMinimum(0.0); // -- covers the image's antialiased edge row
    return MultiArtworkCard(
      enableHero: enableHero,
      heroTag: 'playlist_$name',
      tracks: playlist.tracks.toTracks(),
      name: name.translatePlaylistName(),
      countPerRow: countPerRow,
      width: width,
      height: height,
      showMenuFunction: onLongPress,
      onTap: onTap,
      artworkFile: PlaylistController.inst.getArtworkFileForPlaylist(name),
      topRightText: extraText,
      widgetsInStack: [
        if (isSelected != null)
          Positioned.fill(
            child: _PlaylistSelectionHighlight(
              isSelected: isSelected,
            ),
          ),
        if (hasMarks)
          Positioned(
            bottom: marksBadgeBottom,
            left: 0.0,
            child: _PlaylistMarksBadge(
              isPinned: isPinned,
              tagColors: tagColors,
              iconSize: iconSize,
            ),
          ),
        if (sourceBadge != null)
          Positioned(
            bottom: 0.0,
            right: 0.0,
            child: sourceBadge,
          ),
        if (isSelected != null)
          Positioned(
            top: 0.0,
            left: 0.0,
            child: _PlaylistSelectionBadge(
              isSelected: isSelected,
            ),
          ),
      ],
    );
  }
}

class _PlaylistSourceBadge extends StatelessWidget {
  final String Function() tooltip;
  final double iconSize;
  final double textAreaHeight;
  final Widget child;

  const _PlaylistSourceBadge({
    required this.tooltip,
    required this.iconSize,
    required this.textAreaHeight,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final fadeWidth = iconSize * 0.8;
    final topPadding = iconSize * 0.2;
    final rightPadding = iconSize * 0.45;
    final bottomPadding = (textAreaHeight * 0.47 - iconSize).withMinimum(0.0);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: NDecoratedBox(
              decoration: (colors) => BoxDecoration(
                gradient: LinearGradient(
                  colors: [colors.card.withOpacityExt(0.0), colors.card],
                  stops: const [0.0, 0.4],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(
            left: fadeWidth,
            top: topPadding,
            right: rightPadding,
            bottom: bottomPadding,
          ),
          child: NamidaTooltip(
            message: tooltip,
            child: child,
          ),
        ),
      ],
    );
  }
}

class _PlaylistMarksBadge extends StatelessWidget {
  final bool isPinned;
  final List<int> tagColors;
  final double iconSize;

  const _PlaylistMarksBadge({
    required this.isPinned,
    required this.tagColors,
    required this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    final pinSize = iconSize * 0.8;
    final dotSize = iconSize * 0.45;
    final cornerRadius = Radius.circular(8.0.multipliedRadius);
    return IgnorePointer(
      child: NamidaBlurryContainer(
        borderRadius: BorderRadius.only(topRight: cornerRadius),
        padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 3.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3.0,
          children: [
            if (isPinned)
              Icon(
                Broken.paperclip,
                size: pinSize,
              ),
            for (final color in tagColors)
              PlaylistTagColorDot(
                color: Color(color),
                size: dotSize,
              ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistSelectionBadge extends StatelessWidget {
  final bool isSelected;

  const _PlaylistSelectionBadge({
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final cornerRadius = Radius.circular(8.0.multipliedRadius);
    return IgnorePointer(
      child: NamidaBlurryContainer(
        borderRadius: BorderRadius.only(bottomRight: cornerRadius),
        padding: const EdgeInsets.all(6.0),
        child: NamidaCheckMark(
          size: 16.0,
          active: isSelected,
        ),
      ),
    );
  }
}

class _PlaylistSelectionHighlight extends StatelessWidget {
  final bool isSelected;

  const _PlaylistSelectionHighlight({
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: isSelected ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        child: NDecoratedBox(
          decoration: (colors) => BoxDecoration(
            color: colors.secondary.withOpacityExt(0.12),
            border: Border.all(
              color: colors.secondary.withOpacityExt(0.8),
              width: 2.0,
            ),
            borderRadius: BorderRadius.circular(12.0.multipliedRadius),
          ),
        ),
      ),
    );
  }
}

class _TagSectionHeader extends StatelessWidget {
  final PlaylistTagSection section;
  final bool isCollapsed;
  final _PlaylistsSelection? selection;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _TagSectionHeader({
    required this.section,
    required this.isCollapsed,
    required this.selection,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final key = section.key;
    final color = section.color;
    final selection = this.selection;
    return NamidaInkWell(
      margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      padding: const EdgeInsets.symmetric(horizontal: 12.0),
      bgColor: const NColors(.secondaryContainer, opacity: 0.15),
      onTap: onTap,
      onLongPress: onLongPress,
      enableSecondaryTap: true,
      child: Row(
        children: [
          if (color != null)
            PlaylistTagColorDot(
              color: Color(color),
              size: 10.0,
            )
          else
            Icon(
              key is PlaylistVirtualTag ? key.toIcon() : Broken.tag,
              size: 16.0,
            ),
          const SizedBox(
            width: 10.0,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10.0),
              child: NamidaText(
                key.toText(),
                style: NText.medium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (selection != null)
            _TagSectionSelectButton(
              selection: selection,
              names: section.names,
            ),
          NamidaText(
            section.names.length.displayPlaylistKeyword,
            style: NText.small,
          ),
          const SizedBox(
            width: 6.0,
          ),
          Icon(
            isCollapsed ? Broken.arrow_right_3 : Broken.arrow_down_2,
            size: 16.0,
          ),
        ],
      ),
    );
  }
}

class _TagSectionSelectButton extends StatelessWidget {
  final _PlaylistsSelection selection;
  final List<String> names;

  const _TagSectionSelectButton({
    required this.selection,
    required this.names,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaTooltip(
      message: () => lang.selectAll,
      child: NamidaInkWell(
        margin: const EdgeInsetsDirectional.only(end: 2.0),
        padding: const EdgeInsets.all(10.0),
        onTap: () => selection.toggleNames(names),
        child: ObxO(
          rx: selection.selectedNames,
          builder: (context, selectedNames) {
            final isAllSelected = names.every(selectedNames.contains);
            return NamidaCheckMark(
              size: 18.0,
              active: isAllSelected,
            );
          },
        ),
      ),
    );
  }
}

class _PinnedBar extends StatelessWidget {
  final Widget child;

  const _PinnedBar({
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return NColoredBox(
      color: NColors.scaffold,
      child: NContainer(
        margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
        padding: const EdgeInsets.all(6.0),
        decoration: (colors) => BoxDecoration(
          color: Color.alphaBlend(colors.secondaryContainer.withOpacityExt(0.3), colors.scaffold),
          borderRadius: BorderRadius.circular(16.0.multipliedRadius),
        ),
        child: child,
      ),
    );
  }
}

class _ReorderingBar extends StatelessWidget {
  final VoidCallback onClose;

  const _ReorderingBar({
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return _PinnedBar(
      child: Row(
        children: [
          _SelectionBarButton(
            icon: Broken.close_circle,
            onTap: onClose,
          ),
          const SizedBox(
            width: 10.0,
          ),
          Expanded(
            child: NamidaText(
              lang.disableReordering,
              style: NText.medium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistsSelectionBar extends StatelessWidget {
  final _PlaylistsSelection selection;
  final VoidCallback onClose;

  const _PlaylistsSelectionBar({
    required this.selection,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return _PinnedBar(
      child: ObxO(
        rx: selection.selectedNames,
        builder: (context, selectedNames) {
          final selectedCount = selectedNames.length;
          final hasSelection = selectedCount > 0;
          final tracksCount = selection.countTracks();
          return Row(
            children: [
              _SelectionBarButton(
                icon: Broken.close_circle,
                tooltip: lang.cancel,
                onTap: onClose,
              ),
              const SizedBox(
                width: 10.0,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NamidaText(
                      selectedCount.displayPlaylistKeyword,
                      style: NText.medium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    NamidaText(
                      tracksCount.displayTrackKeyword,
                      style: NText.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              _SelectionBarButton(
                icon: Broken.task_square,
                tooltip: lang.selectAll,
                onTap: selection.toggleSelectAll,
              ),
              if (hasSelection) ...[
                _SelectionBarButton(
                  icon: Broken.tag,
                  tooltip: '${lang.tags}/${lang.moods}',
                  onTap: selection.editTags,
                ),
                _SelectionBarButton(
                  icon: Broken.paperclip,
                  tooltip: '${lang.pin}/${lang.unpin}',
                  onTap: selection.togglePin,
                ),
                _SelectionBarButton(
                  icon: Broken.play,
                  tooltip: lang.playAll,
                  onTap: () => selection.play(shuffle: false),
                ),
              ],
              NamidaPopupWrapper(
                childrenDefault: () => [
                  NamidaPopupItem(
                    icon: Broken.arrange_square,
                    title: lang.invertSelection,
                    onTap: selection.invert,
                  ),
                  if (hasSelection) ...[
                    NamidaPopupItem(
                      icon: Broken.shuffle,
                      title: lang.shuffleAll,
                      onTap: () => selection.play(shuffle: true),
                    ),
                    if (selectedCount > 1)
                      NamidaPopupItem(
                        icon: Broken.convert,
                        title: lang.merge,
                        onTap: selection.promptMerge,
                      ),
                    NamidaPopupItem(
                      icon: Broken.directbox_send,
                      title: '${lang.export} (M3U)',
                      onTap: selection.export,
                    ),
                    NamidaPopupItem(
                      icon: Broken.trash,
                      title: lang.delete,
                      onTap: selection.promptDelete,
                    ),
                  ],
                ],
                child: const _SelectionBarButton(
                  icon: Broken.more,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SelectionBarButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final VoidCallback? onTap;

  const _SelectionBarButton({
    required this.icon,
    this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tooltip = this.tooltip;
    final button = NamidaInkWell(
      width: 32.0,
      height: 32.0,
      margin: const EdgeInsetsDirectional.only(start: 4.0),
      borderRadius: 11.0,
      bgColor: const NColors(.secondaryContainer, opacity: 0.45),
      alignment: Alignment.center,
      onTap: onTap,
      child: Icon(
        icon,
        size: 18.0,
      ),
    );
    if (tooltip == null) return button;
    return NamidaTooltip(
      message: () => tooltip,
      child: button,
    );
  }
}

class _SelectionShortcuts extends StatelessWidget {
  final _PlaylistsSelection selection;
  final Rx<bool> isSelectingRx;
  final FocusNode focusNode;
  final VoidCallback onClose;
  final Widget child;

  const _SelectionShortcuts({
    required this.selection,
    required this.isSelectingRx,
    required this.focusNode,
    required this.onClose,
    required this.child,
  });

  static final _kSelectAllActivator = HardwareKeyboardUtils.primarySingleActivator(LogicalKeyboardKey.keyA);
  static final _kInvertActivator = HardwareKeyboardUtils.primarySingleActivator(LogicalKeyboardKey.keyI);
  static const _kDeleteActivator = SingleActivator(LogicalKeyboardKey.delete);
  static const _kCloseActivator = SingleActivator(LogicalKeyboardKey.escape);

  @override
  Widget build(BuildContext context) {
    final focusChild = Focus(
      focusNode: focusNode,
      child: child,
    );
    return ObxO(
      rx: isSelectingRx,
      builder: (context, isSelecting) {
        final bindings = <ShortcutActivator, VoidCallback>{
          if (isSelecting) ...{
            _kSelectAllActivator: selection.selectAll,
            _kInvertActivator: selection.invert,
            _kDeleteActivator: selection.promptDelete,
            _kCloseActivator: onClose,
          },
        };
        return CallbackShortcuts(
          bindings: bindings,
          child: focusChild,
        );
      },
    );
  }
}
