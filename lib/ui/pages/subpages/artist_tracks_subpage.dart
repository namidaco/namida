import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/base/tracks_search_wrapper.dart';
import 'package:namida/base/tracks_search_widget_mixin.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/sort_chain.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/edit_delete_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/selected_tracks_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/pages/main_page.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/library/album_card.dart';
import 'package:namida/ui/widgets/library/track_tile.dart';
import 'package:namida/ui/widgets/network_artwork.dart';
import 'package:namida/ui/widgets/sort_by_button.dart';

class ArtistTracksPage extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route {
    return type == MediaType.albumArtist
        ? RouteType.SUBPAGE_albumArtistTracks
        : type == MediaType.composer
        ? RouteType.SUBPAGE_composerTracks
        : RouteType.SUBPAGE_artistTracks;
  }

  @override
  String get name => artist.name;

  @override
  ArtistIdentifier get routeData => artist;

  final ArtistIdentifier artist;
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> albums;
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> singlesAndEps;
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> extras;
  final MediaType type;

  const ArtistTracksPage({
    super.key,
    required this.artist,
    required this.albums,
    required this.singlesAndEps,
    required this.extras,
    required this.type,
  });

  @override
  State<ArtistTracksPage> createState() => _ArtistTracksPageState();
}

class _ArtistTracksPageState extends State<ArtistTracksPage> with PortsProvider<TracksSearchParams>, TracksSearchWidgetMixin<ArtistTracksPage> {
  @override
  List<Track> getSearchableTracks() => widget.artist.getArtistTracksFor(widget.type);

  @override
  RxBaseCore listChangesListenerRx() => Indexer.inst.getArtistMapFor(widget.type).rx;

  @override
  Widget build(BuildContext context) {
    final artist = widget.artist;
    final name = widget.name;
    final type = widget.type;
    final queueSource = QueueSource.artistFor(type)(artist);
    final searchResults = this.searchResults;
    final rangeOrder = searchResults == null ? null : FilteredRangeOrder(searchResults);
    final heroTag = 'artist_$artist';
    final aliasesText = artist.aliases.join(', ');
    return AnimationLimiter(
      child: BackgroundWrapper(
        child: TrackTilePropertiesProvider(
          configs: TrackTilePropertiesConfigs(
            queueSource: queueSource,
          ),
          builder: (properties) => Obx(
            (context) {
              // to update after sorting
              Indexer.inst.getArtistMapFor(widget.type).valueR;
              final tracks = getSearchableTracks();
              final yearsText = tracks._yearsRangeFormatted;

              return NamidaListView(
                header: _ArtistAlbumsHeader(
                  albums: widget.albums,
                  singlesAndEps: widget.singlesAndEps,
                  extras: widget.extras,
                ),
                stickyHeader: TracksSearchWidgetBox(
                  state: this,
                  leftText: [
                    tracks.displayTrackKeyword,
                    tracks.totalDurationFormatted,
                  ].join(' - '),
                  type: type,
                  pageTitle: name,
                ),
                infoBox: (maxWidth) => SubpageInfoContainer(
                  maxWidth: maxWidth,
                  type: type,
                  onOpenMenu: () => NamidaDialogs.inst.showArtistDialog(artist, type),
                  customArtworkManager: NetworkArtworkInfo.artist(artist).toManager(),
                  topPadding: 8.0,
                  bottomPadding: 8.0,
                  title: name,
                  source: queueSource,
                  subtitle: aliasesText.isEmpty ? yearsText : aliasesText,
                  thirdLineText: aliasesText.isEmpty ? '' : yearsText,
                  heroTag: heroTag,
                  imageBuilder: (size) {
                    final info = NetworkArtworkInfo.artist(artist);
                    final tracksPathToImage = tracks.pathToImage;
                    final artworkPre = NetworkArtwork.orLocal(
                      key: Key(tracksPathToImage),
                      info: info,
                      path: tracksPathToImage,
                      track: tracks.trackOfImage,
                      thumbnailSize: size,
                      fit: BoxFit.cover,
                      forceSquared: true,
                      isCircle: true,
                      blur: 12.0,
                      iconSize: 32.0,
                    );
                    final artwork = NamidaArtworkExpandableToFullscreen(
                      artwork: artworkPre,
                      heroTag: heroTag,
                      imageFile: () => info.toArtworkIfExistsAndValidAndEnabled() ?? File(tracksPathToImage),
                      fetchImage: () => null,
                      onSave: (imgFile, _) => imgFile == null ? null : EditDeleteController.inst.saveImageToStorage(imgFile),
                      themeColor: null,
                    );
                    return NamidaHero(
                      tag: heroTag,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2.0),
                        child: ContainerWithBorder(
                          child: artwork,
                        ),
                      ),
                    );
                  },
                  tracksFn: () => tracks,
                  bannerBuilder: (width, height) {
                    final info = NetworkArtworkInfo.artist(artist);
                    final tracksPathToImage = tracks.pathToImage;
                    final banner = NetworkArtwork.orLocal(
                      key: Key(tracksPathToImage),
                      path: tracksPathToImage,
                      track: tracks.trackOfImage,
                      info: info,
                      thumbnailSize: height,
                      width: width,
                      height: height,
                      forceSquared: true,
                      compressed: true,
                      borderRadius: 0.0,
                      blur: 0.0,
                      iconSize: 32.0,
                    );
                    return NamidaArtworkExpandableToFullscreen(
                      artwork: banner,
                      heroTag: null,
                      imageFile: () => info.toArtworkIfExistsAndValidAndEnabled() ?? File(tracksPathToImage),
                      fetchImage: () => null,
                      onSave: (imgFile, _) => imgFile == null ? null : EditDeleteController.inst.saveImageToStorage(imgFile),
                      themeColor: null,
                    );
                  },
                ),
                itemCount: searchResults?.length ?? tracks.length,
                itemExtent: Dimensions.inst.trackTileItemExtent,
                itemBuilder: (context, i) {
                  final index = searchResults == null ? i : searchResults[i];
                  final track = tracks[index];
                  return AnimatingTile(
                    key: ValueKey(index),
                    position: i,
                    child: TrackTile(
                      properties: properties,
                      index: index,
                      trackOrTwd: track,
                      tracks: tracks,
                      rangeOrder: rangeOrder,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ArtistAlbumsHeader extends StatefulWidget {
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> albums;
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> singlesAndEps;
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> extras;

  const _ArtistAlbumsHeader({
    required this.albums,
    required this.singlesAndEps,
    required this.extras,
  });

  static final _newestFirstSorting = SortChain.of(const [GroupSortType.year], reverse: true);

  static SortChain<GroupSortType> globalSortingOrNewestFirst() {
    final albumSorting = settings.groupSortingOf(MediaType.album);
    final firstType = albumSorting.firstType;
    final isSortedByName = firstType == GroupSortType.album;
    final isArtistLevel = firstType?.isArtistLevel ?? false;
    if (isSortedByName || isArtistLevel) return _newestFirstSorting;
    return albumSorting;
  }

  @override
  State<_ArtistAlbumsHeader> createState() => _ArtistAlbumsHeaderState();
}

class _ArtistAlbumsHeaderState extends State<_ArtistAlbumsHeader> {
  @override
  void initState() {
    _sortAll();
    settings.artistAlbumsSort.addListener(_onSortingChanged);
    settings.artistAlbumsSortReversed.addListener(_onSortingChanged);
    settings.mediaGroupSorting.addListener(_onSortingChanged);
    super.initState();
  }

  @override
  void dispose() {
    settings.artistAlbumsSort.removeListener(_onSortingChanged);
    settings.artistAlbumsSortReversed.removeListener(_onSortingChanged);
    settings.mediaGroupSorting.removeListener(_onSortingChanged);
    super.dispose();
  }

  void _sortAll() {
    final sort = settings.artistAlbumsSort.value;
    final sorting = sort == null ? _ArtistAlbumsHeader.globalSortingOrNewestFirst() : SortChain.of([sort], reverse: settings.artistAlbumsSortReversed.value);
    for (final list in [widget.albums, widget.singlesAndEps, widget.extras]) {
      if (list.length > 1) SearchSortController.inst.sortAlbumsListRaw(list, sorting);
    }
  }

  void _onSortingChanged() {
    _sortAll();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final albumsInitiallyExpanded = settings.extra.artistAlbumsExpanded.value;
    final singlesAndEpsInitiallyExpanded = settings.extra.artistSinglesExpanded.value;
    final extrasInitiallyExpanded = widget.albums.isEmpty && widget.singlesAndEps.isEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 4.0),
        if (widget.albums.isNotEmpty) ...[
          _AlbumsRow(
            title: lang.albums,
            icon: AlbumType.normal.toIcon(),
            albums: widget.albums,
            initiallyExpanded: albumsInitiallyExpanded,
            onExpansionChanged: (value) => settings.extra.artistAlbumsExpanded.save(value),
          ),
        ],
        if (widget.singlesAndEps.isNotEmpty) ...[
          const SizedBox(height: 6.0),
          _AlbumsRow(
            title: '${lang.singles} & ${lang.eps}',
            icon: AlbumType.single.toIcon(),
            albums: widget.singlesAndEps,
            initiallyExpanded: singlesAndEpsInitiallyExpanded,
            onExpansionChanged: (value) => settings.extra.artistSinglesExpanded.save(value),
          ),
        ],
        if (widget.extras.isNotEmpty) ...[
          const SizedBox(height: 6.0),
          _AlbumsRow(
            title: lang.appearsOn,
            icon: Broken.format_circle,
            albums: widget.extras,
            initiallyExpanded: extrasInitiallyExpanded,
            onExpansionChanged: (value) {},
          ),
        ],
        const SizedBox(height: 4.0),
      ],
    );
  }
}

class _AlbumsRow extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<MapEntry<AlbumIdentifierWrapper, List<Track>>> albums;
  final bool initiallyExpanded;
  final ValueChanged<bool>? onExpansionChanged;

  const _AlbumsRow({
    required this.title,
    required this.icon,
    required this.albums,
    required this.initiallyExpanded,
    required this.onExpansionChanged,
  });

  @override
  Widget build(BuildContext context) {
    final leading = _AlbumsRowLeading(
      icon: icon,
    );
    final children = albums.isEmpty
        ? const <Widget>[]
        : <Widget>[
            SizedBox(
              height: 134.0 + 6.0,
              child: SuperSmoothListView.builder(
                padding: const EdgeInsets.only(top: 6.0),
                clipBehavior: Clip.none,
                scrollDirection: Axis.horizontal,
                itemExtent: 100.0,
                itemCount: albums.length,
                itemBuilder: (context, i) {
                  final album = albums[i];
                  return Padding(
                    padding: const EdgeInsets.only(left: 2.0),
                    child: AlbumCard(
                      identifier: album.key,
                      album: album.value,
                      staggered: false,
                      compact: true,
                      width: 98.0,
                      height: 134.0,
                    ),
                  );
                },
              ),
            ),
          ];
    return Padding(
      padding: const EdgeInsetsGeometry.symmetric(horizontal: 8.0),
      child: BorderRadiusClip(
        borderRadius: BorderRadiusGeometry.circular(8.0.multipliedRadius),
        child: NBuilder(
          builder: (context, colors) => NamidaExpansionTile(
            bgColor: colors.card,
            leading: leading,
            titleText: "$title: ${albums.length}",
            showRail: false,
            initiallyExpanded: albums.isNotEmpty && initiallyExpanded,
            onExpansionChanged: albums.isEmpty ? null : onExpansionChanged,
            trailingBuilder: (iconWidget) => Row(
              mainAxisSize: .min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1.0),
                  child: NamidaIconButton(
                    icon: Broken.export_2,
                    iconSize: 18.0,
                    disableColor: true,
                    onPressed: () {
                      final albumIdentifiers = albums.map((e) => e.key).toFixedList();
                      final page = AlbumCustomResultsPage(
                        title: title,
                        albumIdentifiers: albumIdentifiers,
                      );
                      page.navigate();
                    },
                  ),
                ),
                iconWidget,
              ],
            ),
            children: children,
          ),
        ),
      ),
    );
  }
}

class _AlbumsRowLeading extends StatelessWidget {
  final IconData icon;

  const _AlbumsRowLeading({
    required this.icon,
  });

  void _showSortMenu(BuildContext context) {
    NamidaPopupWrapper(
      children: () => const [_ArtistAlbumsSortMenu()],
    ).showPopupMenu(context);
  }

  @override
  Widget build(BuildContext context) {
    return LongPressDetector(
      behavior: HitTestBehavior.opaque,
      enableSecondaryTap: true,
      onLongPress: () => _showSortMenu(context),
      child: Icon(
        icon,
      ),
    );
  }
}

class _ArtistAlbumsSortMenu extends StatelessWidget {
  const _ArtistAlbumsSortMenu();

  void _pin(GroupSortType sort, bool reversed) {
    settings.artistAlbumsSortReversed.save(reversed);
    settings.artistAlbumsSort.save(sort);
  }

  void _onSortTap(GroupSortType tapped, GroupSortType effectiveSort, bool effectiveReversed) {
    final reversed = tapped == effectiveSort ? effectiveReversed : settings.artistAlbumsSortReversed.value;
    _pin(tapped, reversed);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(
      (context) {
        final sort = settings.artistAlbumsSort.valueR;
        final sortReversed = settings.artistAlbumsSortReversed.valueR;
        final autoSorting = _ArtistAlbumsHeader.globalSortingOrNewestFirst();
        final autoSort = autoSorting.entries.first.type;
        final effectiveSort = sort ?? autoSort;
        final effectiveReversed = sort == null ? autoSorting.reverse : sortReversed;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SortOptionsCards(
              isReversed: effectiveReversed,
              onReverseTap: () => _pin(effectiveSort, !effectiveReversed),
              withSortKeyOptions: false,
              prefixFilters: null,
            ),
            SmallListTile(
              borderRadius: 12.0,
              visualDensity: const VisualDensity(horizontal: -4.0, vertical: -4.0),
              title: lang.auto,
              subtitle: autoSort.toText(),
              trailingIcon: Broken.medal_star,
              active: sort == null,
              onTap: () => settings.artistAlbumsSort.save(null),
            ),
            ...GroupSortType.forAlbums().where((e) => !e.isArtistLevel).map(
              (e) => SmallListTile(
                borderRadius: 12.0,
                visualDensity: const VisualDensity(horizontal: -4.0, vertical: -4.0),
                title: e.toText(),
                trailingIcon: e.toIcon(),
                active: sort == e,
                onTap: () => _onSortTap(e, effectiveSort, effectiveReversed),
              ),
            ),
          ],
        );
      },
    );
  }
}

extension _TracksYearsRange on List<Track> {
  String get _yearsRangeFormatted {
    int oldest = 0;
    int newest = 0;
    for (int i = 0; i < length; i++) {
      int y = this[i].year;
      if (y == 0) continue;
      while (y > 9999) {
        y ~/= 10;
      }
      if (oldest == 0 || y < oldest) oldest = y;
      if (y > newest) newest = y;
    }
    if (oldest == 0) return '';
    return oldest == newest ? '$oldest' : '$oldest – $newest';
  }
}
