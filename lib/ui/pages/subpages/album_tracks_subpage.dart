import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/base/tracks_search_wrapper.dart';
import 'package:namida/base/tracks_search_widget_mixin.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/edit_delete_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/selected_tracks_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/library/multi_artwork_container.dart';
import 'package:namida/ui/widgets/library/track_tile.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

class AlbumTracksPage extends StatefulWidget with NamidaRouteWidget {
  @override
  String? get name => albumIdentifier.resolved();
  @override
  AlbumIdentifierWrapper? get routeData => albumIdentifier.modifiedOnly();

  @override
  RouteType get route => RouteType.SUBPAGE_albumTracks;

  final AlbumIdentifierWrapper albumIdentifier;
  final List<Track> tracks;

  const AlbumTracksPage({
    super.key,
    required this.albumIdentifier,
    required this.tracks,
  });

  @override
  State<AlbumTracksPage> createState() => _AlbumTracksPageState();
}

class _AlbumTracksPageState extends State<AlbumTracksPage> with PortsProvider<TracksSearchParams>, TracksSearchWidgetMixin<AlbumTracksPage> {
  @override
  List<Selectable> getSearchableTracks() {
    return widget.tracks;
  }

  @override
  RxBaseCore listChangesListenerRx() => Indexer.inst.mainMapAlbums.rx;

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final name = widget.albumIdentifier.displayAlbumName;
    final displayTrackNumberinAlbumPage = settings.displayTrackNumberinAlbumPage.value;
    final queueSource = QueueSource.album(widget.albumIdentifier, name);
    final heroTag = 'album_${widget.albumIdentifier}';
    final searchResults = this.searchResults;
    final rangeOrder = searchResults == null ? null : FilteredRangeOrder(searchResults);

    return BackgroundWrapper(
      child: AnimationLimiter(
        child: TrackTilePropertiesProvider(
          configs: TrackTilePropertiesConfigs(
            queueSource: queueSource,
            displayTrackNumber: displayTrackNumberinAlbumPage,
            fallbackToAlbumCover: false,
          ),
          builder: (properties) {
            return ObxO(
              rx: settings.mediaItemsTrackSorting,
              builder: (context, sortingModes) {
                final firstSort = sortingModes[MediaType.album]?.firstType;
                final canSplitToSections = searchResults == null;
                return Obx(
                  (context) {
                    Indexer.inst.mainMapAlbums.valueR; // to update after sorting
                    final description = tracks.computeAlbumDescription();
                    final sections = canSplitToSections ? AlbumTracksSections.ofAlbumTracks(tracks, firstSort: firstSort) : null;
                    return NamidaListViewRaw(
                      infoBox: (maxWidth) => SubpageInfoContainer(
                        maxWidth: maxWidth,
                        type: MediaType.album,
                        onOpenMenu: () => NamidaDialogs.inst.showAlbumDialog(widget.albumIdentifier),
                        customArtworkManager: NetworkArtworkInfo.albumAutoArtist(widget.albumIdentifier).toManager(),
                        title: name,
                        source: queueSource,
                        subtitle: tracks.albumArtist,
                        thirdLineText: tracks.yearOldest.yearFormatted,
                        description: description ?? '',
                        isDescriptionCompact: true,
                        heroTag: 'album_${widget.albumIdentifier}',
                        imageBuilder: (size) {
                          final squared = Dimensions.inst.shouldAlbumBeSquared(context);
                          final info = NetworkArtworkInfo.albumAutoArtist(widget.albumIdentifier);
                          final tracksPathToImage = tracks.pathToImage;
                          final artworkPre = NetworkArtwork.orLocal(
                            key: Key(tracksPathToImage),
                            path: tracksPathToImage,
                            track: tracks.trackOfImage,
                            info: info,
                            thumbnailSize: size,
                            forceSquared: squared,
                            compressed: false,
                            borderRadius: 12.0,
                            staggered: false, // -- keep false
                          );
                          final artwork = NamidaArtworkExpandableToFullscreen(
                            artwork: artworkPre,
                            heroTag: heroTag,
                            imageFile: () => info.toArtworkIfExistsAndValidAndEnabled() ?? File(tracksPathToImage),
                            fetchImage: () => null,
                            onSave: (imgFile, _) => imgFile == null ? null : EditDeleteController.inst.saveImageToStorage(imgFile),
                            themeColor: null,
                          );
                          return squared
                              ? MultiArtworkContainer(
                                  size: size,
                                  heroTag: heroTag,
                                  child: artwork,
                                )
                              : Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 12.0),
                                  padding: const EdgeInsets.all(3.0),
                                  child: NamidaHero(
                                    tag: heroTag,
                                    child: artwork,
                                  ),
                                );
                        },
                        tracksFn: () => tracks,
                        bannerBuilder: (width, height) {
                          final info = NetworkArtworkInfo.albumAutoArtist(widget.albumIdentifier);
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
                      stickyHeader: TracksSearchWidgetBox(
                        state: this,
                        leftText: [
                          tracks.displayTrackKeyword,
                          tracks.totalDurationFormatted,
                        ].join(' - '),
                        type: MediaType.album,
                        pageTitle: widget.albumIdentifier.album,
                      ),
                      slivers: [
                        if (sections == null)
                          SliverFixedExtentList.builder(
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
                                  tracks: tracks, // all tracks even if in disc section
                                  rangeOrder: rangeOrder,
                                ),
                              );
                            },
                          )
                        else if (sections.showDiscHeaders)
                          ...sections.discs
                              .map(
                                (disc) => _DiscSliver(
                                  disc: disc,
                                  tracks: tracks,
                                  properties: properties,
                                ),
                              )
                              .addSeparators(
                                separator: const SliverPadding(
                                  padding: EdgeInsets.symmetric(vertical: AlbumTracksSections.kDiscSeparatorHeight / 2),
                                ),
                              )
                        else
                          ...sections.discs
                              .expand((disc) => disc.segments)
                              .map(
                                (segment) => _SegmentSliver(
                                  segment: segment,
                                  tracks: tracks,
                                  properties: properties,
                                ),
                              ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// rework by claude
class AlbumTracksSections {
  static const kDiscHeaderHeight = 36.0;
  static const kDiscSeparatorHeight = 24.0;

  final List<AlbumDiscSection> discs;
  final bool showDiscHeaders;

  const AlbumTracksSections._(this.discs, this.showDiscHeaders);

  /// null when the tracks aren't listed by disc, or when nothing would show above them.
  static AlbumTracksSections? ofAlbumTracks(List<Selectable> tracks, {required SortType? firstSort}) {
    if (firstSort != SortType.discNo) return null;

    final discs = <AlbumDiscSection>[];
    AlbumDiscSection? disc;
    _TitleMovement? previousMovement;
    AlbumWorkSegment? openWork;
    bool showDiscHeaders = false;
    bool hasWorks = false;

    for (int i = 0; i < tracks.length; i++) {
      final trExt = tracks[i].track.toTrackExt();
      final discNo = trExt.discNo;
      final discSubtitle = trExt.discSubtitle;
      final discName = disc?.name;
      // -- ex: mono & stereo mixes on one disc
      final isOtherDiscName = discSubtitle != null && discName != null && discSubtitle != discName;
      if (disc == null || disc.discNo != discNo || isOtherDiscName) {
        disc = AlbumDiscSection._(discNo, i);
        discs.add(disc);
        previousMovement = null;
        openWork = null;
        if (discNo > 1) showDiscHeaders = true;
      }
      disc.end = i + 1;

      if (discSubtitle != null && disc.name == null) {
        disc.name = discSubtitle;
        showDiscHeaders = true;
      }

      final movement = _TitleMovement.tryParse(trExt.title);
      if (movement != null && previousMovement != null && previousMovement.isFollowedBy(movement)) {
        if (openWork == null) {
          openWork = disc._startWork(previousMovement);
          hasWorks = true;
        }
        openWork._addMovement(movement);
        previousMovement = movement;
        continue;
      }
      openWork = null;
      previousMovement = movement;
      disc._addPlainTrack(i);
    }

    if (!showDiscHeaders && !hasWorks) return null;

    if (hasWorks) {
      for (int i = 0; i < discs.length; i++) {
        if (i > 0 && !showDiscHeaders) break;
        final firstSegment = discs[i].segments.first;
        if (firstSegment is AlbumWorkSegment) firstSegment.isBelowHeader = true;
      }
    }

    return AlbumTracksSections._(discs, showDiscHeaders);
  }

  double computeHeadersExtentBefore(int index, BuildContext listContext) {
    final listWidth = listContext.size?.width ?? 0.0;
    _HeaderTextMeasurer? textMeasurer;
    double extent = 0.0;
    for (int i = 0; i < discs.length; i++) {
      final disc = discs[i];
      if (index < disc.start) break;
      if (showDiscHeaders) {
        final discName = disc.name;
        if (discName == null) {
          extent += kDiscHeaderHeight;
        } else {
          textMeasurer ??= _HeaderTextMeasurer(listContext, listWidth);
          final numberText = _DiscHeader._numberTextOf(disc);
          extent += textMeasurer.computeDiscHeaderExtent(numberText, discName);
        }
        if (i > 0) extent += kDiscSeparatorHeight;
      }
      for (final segment in disc.segments) {
        if (index < segment.start) break;
        if (segment is AlbumWorkSegment) {
          textMeasurer ??= _HeaderTextMeasurer(listContext, listWidth);
          extent += textMeasurer.computeWorkCaptionExtent(segment);
        }
      }
    }
    textMeasurer?.dispose();
    return extent;
  }
}

class _TitleMovement {
  final String work;
  final String movement;
  final int number;

  const _TitleMovement(this.work, this.movement, this.number);

  // -- roman numerals only, arabic ones match `Album - 1. Intro`
  static final _movementTitleRegex = RegExp(r'^(.+)(?:\s*:|\s[-–—])\s+((?=[IVX])(X{0,3}(?:IX|IV|V?I{0,3}))\.\s+\S.*)$');

  /// `Work - VII. Movement` or `Work: VII. Movement`.
  static _TitleMovement? tryParse(String title) {
    if (!title.contains('. ')) return null;
    final match = _movementTitleRegex.firstMatch(title);
    if (match == null) return null;
    final work = match[1]!.trim();
    if (work.isEmpty) return null;
    final number = _romanToInt(match[3]!);
    return _TitleMovement(work, match[2]!, number);
  }

  bool isFollowedBy(_TitleMovement next) => next.work == work && next.number > number;

  static const _kCharX = 0x58;
  static const _kCharV = 0x56;

  static int _romanToInt(String numeral) {
    int total = 0;
    int previous = 0;
    for (int i = numeral.length - 1; i >= 0; i--) {
      final value = switch (numeral.codeUnitAt(i)) {
        _kCharX => 10,
        _kCharV => 5,
        _ => 1,
      };
      if (value < previous) {
        total -= value;
      } else {
        total += value;
        previous = value;
      }
    }
    return total;
  }
}

class AlbumDiscSection {
  final int discNo;
  final int start;
  int end;
  String? name;
  final segments = <AlbumTracksSegment>[];

  AlbumDiscSection._(this.discNo, this.start) : end = start;

  void _addPlainTrack(int index) {
    final last = segments.lastOrNull;
    if (last is AlbumPlainSegment) {
      last.end = index + 1;
    } else {
      segments.add(AlbumPlainSegment._(index));
    }
  }

  /// moves the last plain track, which holds [firstMovement], into a new work segment.
  AlbumWorkSegment _startWork(_TitleMovement firstMovement) {
    final last = segments.last;
    final start = last.end - 1;
    last.end = start;
    if (last.end == last.start) segments.removeLast();
    final segment = AlbumWorkSegment._(start, firstMovement);
    segments.add(segment);
    return segment;
  }
}

sealed class AlbumTracksSegment {
  final int start;
  int end;

  AlbumTracksSegment._(this.start) : end = start + 1;
}

class AlbumPlainSegment extends AlbumTracksSegment {
  AlbumPlainSegment._(super.start) : super._();
}

class AlbumWorkSegment extends AlbumTracksSegment {
  final String work;

  /// the titles without the work, by index from [start].
  final List<String> movementTitles;

  /// right below a disc header or the top of the list, with no tracks above it.
  bool isBelowHeader = false;

  AlbumWorkSegment._(super.start, _TitleMovement firstMovement) : work = firstMovement.work, movementTitles = [firstMovement.movement], super._();

  void _addMovement(_TitleMovement movement) {
    movementTitles.add(movement.movement);
    end++;
  }
}

class _DiscSliver extends StatelessWidget {
  final AlbumDiscSection disc;
  final List<Track> tracks;
  final TrackTileProperties properties;

  const _DiscSliver({
    required this.disc,
    required this.tracks,
    required this.properties,
  });

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        PinnedHeaderSliver(
          child: _DiscHeader(
            disc: disc,
            tracks: tracks,
          ),
        ),
        ...disc.segments.map(
          (segment) => _SegmentSliver(
            segment: segment,
            tracks: tracks,
            properties: properties,
          ),
        ),
      ],
    );
  }
}

class _DiscHeader extends StatelessWidget {
  final AlbumDiscSection disc;
  final List<Track> tracks;

  const _DiscHeader({
    required this.disc,
    required this.tracks,
  });

  static const _kNameMaxLines = 2;
  static const _kNameVerticalPadding = 6.0;
  static const _kBottomPadding = 4.0;
  static const _kIconSize = 20.0;
  static const _kNameStartGap = 8.0;
  static const _kIconGap = 4.0;
  static const _kNameEndGap = 12.0;
  static const _kNameHorizontalSpace = _kNameStartGap + _kIconSize + _kIconGap + _kNameEndGap;

  static String _numberTextOf(AlbumDiscSection disc) => disc.name == null ? ' ${disc.discNo}' : ' ${disc.discNo} - ';

  @override
  Widget build(BuildContext context) {
    final numberText = _numberTextOf(disc);
    final discName = disc.name;
    if (discName == null) {
      return _DiscHeaderBox(
        disc: disc,
        tracks: tracks,
        numberText: numberText,
        extent: AlbumTracksSections.kDiscHeaderHeight,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final textMeasurer = _HeaderTextMeasurer(context, constraints.maxWidth);
        final extent = textMeasurer.computeDiscHeaderExtent(numberText, discName);
        textMeasurer.dispose();
        return _DiscHeaderBox(
          disc: disc,
          tracks: tracks,
          numberText: numberText,
          extent: extent,
        );
      },
    );
  }
}

class _DiscHeaderBox extends StatelessWidget {
  final AlbumDiscSection disc;
  final List<Track> tracks;
  final String numberText;
  final double extent;

  const _DiscHeaderBox({
    required this.disc,
    required this.tracks,
    required this.numberText,
    required this.extent,
  });

  @override
  Widget build(BuildContext context) {
    final sectionTracks = tracks.getRange(disc.start, disc.end);
    final discName = disc.name;
    final nameWidget = discName == null
        ? null
        : Flexible(
            child: FullTextOnTap(
              title: '${lang.discNumber} ${disc.discNo}',
              icon: Broken.cd,
              text: discName,
              child: NamidaText(
                discName,
                style: NText.medium,
                maxLines: _DiscHeader._kNameMaxLines,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          );
    return SizedBox(
      height: extent,
      child: Padding(
        padding: const EdgeInsets.only(bottom: _DiscHeader._kBottomPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: NDecoratedBox(
                decoration: (colors) => BoxDecoration(
                  color: Color.alphaBlend(colors.secondaryContainer.withOpacityExt(0.5), colors.scaffold),
                  borderRadius: BorderRadius.horizontal(
                    right: Radius.circular(6.0.multipliedRadius),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: _DiscHeader._kNameVerticalPadding),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: _DiscHeader._kNameStartGap),
                      const Icon(
                        Broken.cd,
                        size: _DiscHeader._kIconSize,
                      ),
                      const SizedBox(width: _DiscHeader._kIconGap),
                      NamidaText(
                        numberText,
                        style: NText.medium,
                      ),
                      ?nameWidget,
                      const SizedBox(width: _DiscHeader._kNameEndGap),
                    ],
                  ),
                ),
              ),
            ),
            Flexible(
              child: NDecoratedBox(
                decoration: (colors) => BoxDecoration(
                  color: colors.scaffold,
                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(6.0.multipliedRadius),
                  ),
                ),
                child: Align(
                  widthFactor: 1.0,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 8.0),
                        NamidaText(
                          [
                            sectionTracks.displayTrackKeyword,
                            sectionTracks.totalDurationFormatted,
                          ].join(' • '),
                          style: const NText(.small, weight: FontWeight.w500),
                        ),
                        const SizedBox(width: 12.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderTextMeasurer {
  final BuildContext _context;
  final double _rowWidth;
  final TextPainter _painter;

  _HeaderTextMeasurer(this._context, this._rowWidth)
    : _painter = TextPainter(
        textDirection: Directionality.of(_context),
        textScaler: MediaQuery.textScalerOf(_context),
      );

  late final _defaultStyle = DefaultTextStyle.of(_context).style;
  late final _discNameStyle = _defaultStyle.merge(NText.medium.of(_context));
  late final _workCaptionStyle = _defaultStyle.merge(_WorkCaption._kStyle.of(_context));

  double computeDiscHeaderExtent(String numberText, String discName) {
    final style = _discNameStyle;
    _painter.maxLines = _DiscHeader._kNameMaxLines;
    _painter.text = TextSpan(text: numberText, style: style);
    _painter.layout();
    final maxTextWidth = _rowWidth / 2 - _DiscHeader._kNameHorizontalSpace;
    final maxNameWidth = (maxTextWidth - _painter.width).withMinimum(0.0);
    _painter.text = TextSpan(text: discName, style: style);
    _painter.layout(maxWidth: maxNameWidth);
    final extent = _painter.height + 2 * _DiscHeader._kNameVerticalPadding + _DiscHeader._kBottomPadding;
    return extent.withMinimum(AlbumTracksSections.kDiscHeaderHeight);
  }

  double computeWorkCaptionExtent(AlbumWorkSegment segment) {
    _painter.maxLines = _WorkCaption._kMaxLines;
    _painter.text = TextSpan(text: segment.work, style: _workCaptionStyle);
    final maxWidth = (_rowWidth - 2 * _WorkCaption._kHorizontalPadding).withMinimum(0.0);
    _painter.layout(maxWidth: maxWidth);
    final topGap = _WorkCaption._topGapOf(segment);
    return topGap + _painter.height + _WorkCaption._kBottomGap;
  }

  void dispose() => _painter.dispose();
}

class _SegmentSliver extends StatelessWidget {
  final AlbumTracksSegment segment;
  final List<Track> tracks;
  final TrackTileProperties properties;

  const _SegmentSliver({
    required this.segment,
    required this.tracks,
    required this.properties,
  });

  @override
  Widget build(BuildContext context) {
    final segment = this.segment;
    return switch (segment) {
      AlbumPlainSegment() => _TracksRangeSliver(
        start: segment.start,
        end: segment.end,
        tracks: tracks,
        properties: properties,
        titleOverrides: null,
      ),
      AlbumWorkSegment() => SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: _WorkCaption(segment: segment),
          ),
          _TracksRangeSliver(
            start: segment.start,
            end: segment.end,
            tracks: tracks,
            properties: properties,
            titleOverrides: segment.movementTitles,
          ),
        ],
      ),
    };
  }
}

class _TracksRangeSliver extends StatelessWidget {
  final int start;
  final int end;
  final List<Track> tracks;
  final TrackTileProperties properties;
  final List<String>? titleOverrides;

  const _TracksRangeSliver({
    required this.start,
    required this.end,
    required this.tracks,
    required this.properties,
    required this.titleOverrides,
  });

  @override
  Widget build(BuildContext context) {
    final titleOverrides = this.titleOverrides;
    return SliverFixedExtentList.builder(
      itemCount: end - start,
      itemExtent: Dimensions.inst.trackTileItemExtent,
      itemBuilder: (context, i) {
        final trackIndex = start + i;
        final track = tracks[trackIndex];
        return AnimatingTile(
          key: ValueKey(i),
          position: trackIndex,
          child: TrackTile(
            properties: properties,
            index: trackIndex,
            trackOrTwd: track,
            tracks: tracks, // all tracks not just disc section
            titleOverride: titleOverrides?[i],
          ),
        );
      },
    );
  }
}

class _WorkCaption extends StatelessWidget {
  final AlbumWorkSegment segment;

  const _WorkCaption({required this.segment});

  static const _kStyle = NText(.medium, size: .s13);
  static const _kMaxLines = 2;
  static const _kHorizontalPadding = 12.0;
  static const _kTopGapBelowHeader = 4.0;
  static const _kTopGapBelowTracks = 12.0;
  static const _kBottomGap = 4.0;

  static double _topGapOf(AlbumWorkSegment segment) => segment.isBelowHeader ? _kTopGapBelowHeader : _kTopGapBelowTracks;

  @override
  Widget build(BuildContext context) {
    final topGap = _topGapOf(segment);
    return Padding(
      padding: EdgeInsets.only(
        left: _kHorizontalPadding,
        right: _kHorizontalPadding,
        top: topGap,
        bottom: _kBottomGap,
      ),
      child: NamidaText(
        segment.work,
        style: _kStyle,
        maxLines: _kMaxLines,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
