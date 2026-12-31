import 'package:flutter/material.dart';

import 'package:flutter_scrollbar_modified/flutter_scrollbar_modified.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import 'package:namida/class/count_per_row.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/expandable_box.dart';
import 'package:namida/ui/widgets/library/album_card.dart';
import 'package:namida/ui/widgets/library/album_tile.dart';
import 'package:namida/ui/widgets/sliver_cross_axis_extent_builder.dart';
import 'package:namida/ui/widgets/sort_by_button.dart';

class AlbumsPage extends StatelessWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.PAGE_albums;

  final RxList<AlbumIdentifierWrapper>? albumIdentifiers;
  final CountPerRow countPerRow;
  final bool animateTiles;
  final bool enableHero;

  const AlbumsPage({
    super.key,
    this.albumIdentifiers,
    required this.countPerRow,
    this.animateTiles = true,
    this.enableHero = true,
  });

  bool get _shouldAnimate => animateTiles && LibraryTab.albums.shouldAnimateTiles;

  ScrollbarThumbLabelResolver? _createThumbLabel() {
    final albums = SearchSortController.inst.albumSearchList.value;
    final labelOf = SearchSortController.inst.getAlbumsSortLabelResolver();
    return NamidaScrollbar.createListThumbLabel(albums, labelOf);
  }

  @override
  Widget build(BuildContext context) {
    const libraryTab = LibraryTab.albums;
    final scrollController = libraryTab.scrollController;
    final countPerRowResolved = countPerRow.resolve(context);
    final isCustomList = albumIdentifiers != null;

    const listHeader = ExpandableBoxEmptyAnimatedPadding(tab: libraryTab);

    return BackgroundWrapper(
      child: AnimationLimiter(
        child: ObxO(
          rx: albumIdentifiers ?? SearchSortController.inst.albumSearchList,
          builder: (context, finalAlbums) {
            final pageWidget = NamidaScrollbar(
              controller: scrollController,
              thumbLabel: isCustomList ? null : _createThumbLabel,
              child: SmoothCustomScrollView(
                controller: scrollController,
                slivers: [
                  if (!isCustomList) const SliverToBoxAdapter(child: listHeader),
                  Obx(
                    (context) {
                      final albumTileExtent = settings.albumListTileHeight.valueR + 4.0 * 5;

                      final sort = settings.groupSortingOfR(MediaType.album).entries.first.type;
                      final sortTextIsUseless =
                          sort == GroupSortType.album ||
                          sort == GroupSortType.albumSort ||
                          sort == GroupSortType.year ||
                          sort == GroupSortType.albumArtist ||
                          sort == GroupSortType.albumArtistSort ||
                          sort == GroupSortType.numberOfTracks ||
                          sort == GroupSortType.duration;

                      final extraTextResolver = sortTextIsUseless ? null : SearchSortController.inst.getAlbumsExtraTextResolver(sort);
                      final useStaggeredGrid = settings.useAlbumStaggeredGridView.valueR;

                      return ObxPrefer(
                        enabled: sort.requiresHistory,
                        rx: HistoryController.inst.topTracksMapListens,
                        builder: (context, _) => countPerRowResolved == 1
                            ? SliverFixedExtentList.builder(
                                itemCount: finalAlbums.length,
                                itemExtent: albumTileExtent,
                                itemBuilder: (context, i) {
                                  final albumId = finalAlbums[i];
                                  final tracks = albumId.getAlbumTracks();
                                  return AnimatingTile(
                                    position: i,
                                    shouldAnimate: _shouldAnimate,
                                    allowTilting: true,
                                    child: AlbumTile(
                                      identifier: albumId,
                                      album: tracks,
                                      extraText: extraTextResolver?.call(albumId, tracks),
                                    ),
                                  );
                                },
                              )
                            : SliverCrossAxisExtentBuilder(
                                builder: (context, crossAxisExtent) {
                                  final cardWidth = crossAxisExtent / countPerRowResolved;
                                  if (useStaggeredGrid) {
                                    return SliverMasonryGrid.count(
                                      crossAxisCount: countPerRowResolved,
                                      childCount: finalAlbums.length,
                                      mainAxisSpacing: 8.0,
                                      itemBuilder: (context, i) {
                                        final albumId = finalAlbums[i];
                                        final tracks = albumId.getAlbumTracks();
                                        return AnimatingGrid(
                                          isInOpenSpace: true,
                                          countPerRowResolved: countPerRowResolved,
                                          columnCount: finalAlbums.length,
                                          position: i,
                                          shouldAnimate: _shouldAnimate,
                                          child: AlbumCard(
                                            identifier: albumId,
                                            album: tracks,
                                            staggered: true,
                                            extraInfo: extraTextResolver?.call(albumId, tracks),
                                            width: cardWidth,
                                            height: null,
                                          ),
                                        );
                                      },
                                    );
                                  }
                                  const childAspectRatio = 0.75;
                                  final cardHeight = cardWidth / childAspectRatio;
                                  return SliverGrid.builder(
                                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: countPerRowResolved,
                                      childAspectRatio: childAspectRatio,
                                      mainAxisSpacing: 8.0,
                                    ),
                                    itemCount: finalAlbums.length,
                                    itemBuilder: (context, i) {
                                      final albumId = finalAlbums[i];
                                      final tracks = albumId.getAlbumTracks();
                                      return AnimatingGrid(
                                        countPerRowResolved: countPerRowResolved,
                                        columnCount: finalAlbums.length,
                                        position: i,
                                        shouldAnimate: _shouldAnimate,
                                        child: AlbumCard(
                                          identifier: albumId,
                                          album: tracks,
                                          staggered: false,
                                          extraInfo: extraTextResolver?.call(albumId, tracks),
                                          width: cardWidth,
                                          height: cardHeight,
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                      );
                    },
                  ),
                  kBottomPaddingWidgetSliver,
                ],
              ),
            );
            if (isCustomList) return pageWidget;

            return ExpandableBoxColumn(
              tab: libraryTab,
              header: Obx(
                (context) {
                  final sorting = settings.groupSortingOfR(MediaType.album);
                  final sort = sorting.entries.first.type;
                  final sortReverse = sorting.reverse;
                  final sortByMenu = SortByMenu(
                    title: sort.toText(),
                    popupMenuChild: const SortByMenuAlbums(),
                    isCurrentlyReversed: sortReverse,
                    onReverseIconTap: () => SearchSortController.inst.sortMedia(MediaType.album, reverse: !sortReverse),
                  );

                  final finalAlbumsLength = finalAlbums.length;
                  final totalAlbumsLength = Indexer.inst.mainMapAlbums.valueR.length;
                  final activeAlbumTypes = settings.activeAlbumTypes.valueR;
                  final onlyShownAlbumType = SearchSortController.onlyShownAlbumTypeOf(activeAlbumTypes);

                  final String leftText;
                  if (onlyShownAlbumType == null) {
                    leftText = finalAlbumsLength != totalAlbumsLength ? '$finalAlbumsLength/${totalAlbumsLength.displayAlbumKeyword}' : finalAlbumsLength.displayAlbumKeyword;
                  } else {
                    final typeTotal = SearchSortController.inst.albumsOfOnlyShownTypeTotal;
                    final countText = typeTotal == null || typeTotal == finalAlbumsLength ? finalAlbumsLength.formatDecimal() : '$finalAlbumsLength/${typeTotal.formatDecimal()}';
                    leftText = '${onlyShownAlbumType.toText()}: $countText';
                  }

                  final hasAdditionalFilter = settings.additionalReleaseTypesFilter.valueR.isNotEmpty;
                  final albumTypeIcon = onlyShownAlbumType?.toIcon() ?? MediaType.album.toIcon();
                  final chipIcon = hasAdditionalFilter ? Broken.filter : albumTypeIcon;

                  return ExpandableBox(
                    enableHero: enableHero,
                    gridWidget: ChangeGridCountWidget(
                      tab: libraryTab,
                      forStaggered: settings.useAlbumStaggeredGridView.valueR,
                    ),
                    isBarVisible: libraryTab.isBarVisible.valueR,
                    leftText: '',
                    leftTextIcon: MediaType.album.toIcon(),
                    leftWidgets: [
                      NamidaPopupWrapper(
                        childrenDefault: _getReleaseTypesToggles,
                        childBuilder: (openMenu) => ExpandableBoxChip(
                          icon: chipIcon,
                          label: leftText,
                          showArrow: true,
                          onTap: openMenu,
                        ),
                      ),
                    ],
                    onSearchBoxVisibilityChange: (newShow) => ScrollSearchController.inst.onSearchBoxVisibiltyChange(libraryTab, newShow),
                    onCloseButtonPressed: () => ScrollSearchController.inst.clearSearchTextField(libraryTab),
                    sortByMenuWidget: sortByMenu,
                    textFieldController: libraryTab.textSearchControllerR,
                    textFieldHintText: lang.filterAlbums,
                    onTextFieldValueChanged: (value) => SearchSortController.inst.searchMedia(value, MediaType.album),
                  );
                },
              ),
              page: pageWidget,
            );
          },
        ),
      ),
    );
  }

  List<NamidaPopupItem> _getReleaseTypesToggles() {
    void refreshAlbums() => SearchSortController.inst.searchMedia(LibraryTab.albums.textSearchController?.text ?? '', MediaType.album);

    final activeAlbumTypes = settings.activeAlbumTypes.value;
    NamidaPopupItem buildItem(AlbumType type) {
      final isActive = activeAlbumTypes[type] ?? true;
      void onTap() {
        settings.activeAlbumTypes.update((types) => types[type] = !isActive);
        refreshAlbums();
      }

      return NamidaPopupItem(
        icon: type.toIcon(),
        title: type.toText(),
        selected: isActive,
        onTap: onTap,
        trailing: NamidaCheckMark(
          active: isActive,
          size: 14.0,
        ),
      );
    }

    final additionalReleaseTypesFilter = settings.additionalReleaseTypesFilter.value;
    final additionalTypes = SearchSortController.getAdditionalReleaseTypes();
    NamidaPopupItem buildAdditionalItem(String type) {
      final isShown = additionalReleaseTypesFilter[type]; // -- null when not filtered
      void toggle(bool newIsShown) {
        settings.additionalReleaseTypesFilter.update((types) {
          if (isShown == newIsShown) {
            types.remove(type);
          } else {
            types[type] = newIsShown;
          }
        });
        refreshAlbums();
      }

      return NamidaPopupItem(
        icon: Broken.cd,
        title: type.capitalizeFirst(),
        hasDividerAbove: type == additionalTypes.first,
        selected: isShown == true,
        onTap: () => toggle(true),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NamidaIconButton(
              icon: Broken.minus_cirlce,
              iconSize: 14.0,
              iconColor: isShown == false ? NColors.secondary : const NColors(.icon, opacity: 0.4),
              tooltip: () => lang.exclude,
              onPressed: () {
                NamidaNavigator.inst.popMenu();
                toggle(false);
              },
            ),
            NamidaCheckMark(
              active: isShown == true,
              size: 14.0,
            ),
          ],
        ),
      );
    }

    return [
      ...AlbumType.values.map(buildItem),
      ...additionalTypes.map(buildAdditionalItem),
    ];
  }
}
