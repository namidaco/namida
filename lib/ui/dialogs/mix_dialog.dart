import 'package:flutter/material.dart';

import 'package:namida/class/color_m.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/general_popup_dialog.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/library/track_tile.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/widgets/yt_history_video_card.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

/// [listensCounts] shows a listens count for each track.
void showTracksMixDialog({
  required String title,
  required String heroTag,
  required List<Track> tracks,
  required QueueSource queueSource,
  HomePageItems? homePageItem,
  List<int>? listensCounts,
  void Function(Track track)? onListensTap,
}) {
  final imageTrack = tracks.trackOfImage;
  final color = imageTrack == null ? null : CurrentColor.inst.getTrackColorsSync(imageTrack, networkArtworkInfo: null)?.color;
  NamidaNavigator.inst.navigateDialog(
    colorScheme: color,
    durationInMs: _MixDialog.transitionDurationMS,
    dialog: _TracksMixDialog(
      title: title,
      heroTag: heroTag,
      tracks: tracks,
      imageTrack: imageTrack,
      initialColor: color,
      queueSource: queueSource,
      homePageItem: homePageItem,
      listensCounts: listensCounts,
      onListensTap: onListensTap,
    ),
  );
}

/// [listensCounts] replaces the all time listens count of each video.
void showVideosMixDialog({
  required String title,
  required String heroTag,
  required List<String> videoIds,
  required QueueSourceYoutubeID queueSource,
  HomePageItems? homePageItem,
  List<int>? listensCounts,
  Color? color,
}) {
  NamidaNavigator.inst.navigateDialog(
    colorScheme: color,
    durationInMs: _MixDialog.transitionDurationMS,
    dialog: _VideosMixDialog(
      title: title,
      heroTag: heroTag,
      videoIds: videoIds,
      initialColor: color,
      queueSource: queueSource,
      homePageItem: homePageItem,
      listensCounts: listensCounts,
    ),
  );
}

class _TracksMixDialog extends StatefulWidget {
  final String title;
  final String heroTag;
  final List<Track> tracks;
  final Track? imageTrack;
  final Color? initialColor;
  final QueueSource queueSource;
  final HomePageItems? homePageItem;
  final List<int>? listensCounts;
  final void Function(Track track)? onListensTap;

  const _TracksMixDialog({
    required this.title,
    required this.heroTag,
    required this.tracks,
    required this.imageTrack,
    required this.initialColor,
    required this.queueSource,
    required this.homePageItem,
    required this.listensCounts,
    required this.onListensTap,
  });

  @override
  State<_TracksMixDialog> createState() => _TracksMixDialogState();
}

class _TracksMixDialogState extends State<_TracksMixDialog> {
  static const _artworkHeight = 240.0;

  late Color? _color = widget.initialColor;

  @override
  void initState() {
    super.initState();
    final imageTrack = widget.imageTrack;
    if (_color == null && imageTrack != null) _extractColor(imageTrack);
  }

  Future<void> _extractColor(Track imageTrack) async {
    final trackColors = await CurrentColor.inst
        .getTrackColors(imageTrack, networkArtworkInfo: null)
        .executeWithMinDelay(
          delayMS: _MixDialog.transitionDurationMS,
        );
    if (mounted) setState(() => _color = trackColors.color);
  }

  void _play() {
    Player.inst.playOrPause(
      0,
      widget.tracks,
      widget.queueSource,
      homePageItem: widget.homePageItem,
    );
  }

  void _openMenu() {
    final tracks = widget.tracks;
    showGeneralPopupDialog(
      tracks,
      widget.title,
      tracks.length.displayTrackKeyword,
      widget.queueSource,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final imageTrack = widget.imageTrack;
    final heroTag = widget.heroTag;
    final listensCounts = widget.listensCounts;
    final onListensTap = widget.onListensTap;
    return _MixDialog(
      title: widget.title,
      icon: Broken.audio_square,
      color: _color,
      itemsCount: tracks.length,
      onPlay: _play,
      moreButton: _MixMoreButton(onTap: _openMenu),
      thumbnail: NamidaHero(
        tag: heroTag,
        child: ArtworkWidget(
          key: Key(heroTag),
          track: imageTrack,
          compressed: false,
          blur: 10,
          disableBlurBgSizeShrink: true,
          borderRadius: 12.0,
          forceSquared: true,
          path: imageTrack?.pathToImage,
          displayIcon: imageTrack != null,
          thumbnailSize: _artworkHeight,
          width: context.width,
          onTopWidgets: const [
            _MixBackButton(),
          ],
        ),
      ),
      list: TrackTilePropertiesProvider(
        configs: TrackTilePropertiesConfigs(
          queueSource: widget.queueSource,
        ),
        builder: (properties) => SuperSmoothListView.builder(
          itemExtent: Dimensions.inst.trackTileItemExtent,
          itemCount: tracks.length,
          itemBuilder: (context, index) {
            final track = tracks[index];
            final listensCount = listensCounts?[index];
            return NContainer(
              margin: const EdgeInsets.symmetric(vertical: 2.0, horizontal: 4.0),
              clipBehavior: Clip.antiAlias,
              decoration: (colors) => BoxDecoration(
                color: colors.scaffold,
                borderRadius: BorderRadius.circular(12.0.multipliedRadius),
              ),
              child: TrackTile(
                properties: properties,
                homePageItem: widget.homePageItem,
                trackOrTwd: track,
                index: index,
                tracks: tracks,
                onRightAreaTap: onListensTap == null ? null : () => onListensTap(track),
                trailingWidget: listensCount == null ? null : TrackTileListensCount(listensCount),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _VideosMixDialog extends StatefulWidget {
  final String title;
  final String heroTag;
  final List<String> videoIds;
  final Color? initialColor;
  final QueueSourceYoutubeID queueSource;
  final HomePageItems? homePageItem;
  final List<int>? listensCounts;

  const _VideosMixDialog({
    required this.title,
    required this.heroTag,
    required this.videoIds,
    required this.initialColor,
    required this.queueSource,
    required this.homePageItem,
    required this.listensCounts,
  });

  @override
  State<_VideosMixDialog> createState() => _VideosMixDialogState();
}

class _VideosMixDialogState extends State<_VideosMixDialog> {
  late Color? _color = widget.initialColor;

  static (String, YTWatch?) _videoIdToYTVideoId(String id) => (id, null);

  void _onColorReady(NamidaColor? thumbnailColor) {
    final color = thumbnailColor?.color;
    if (color == null || color == _color || !mounted) return;
    setState(() => _color = color);
  }

  Iterable<YoutubeID> _toVideos() => widget.videoIds.map((id) => YoutubeID(id: id, playlistID: null));

  void _play() {
    Player.inst.playOrPause(
      0,
      _toVideos(),
      widget.queueSource,
      homePageItem: widget.homePageItem,
    );
  }

  @override
  Widget build(BuildContext context) {
    final videoIds = widget.videoIds;
    final heroTag = widget.heroTag;
    final listensCounts = widget.listensCounts;
    final thumbnailWidth = context.width;
    return _MixDialog(
      title: widget.title,
      icon: Broken.video_square,
      color: _color,
      itemsCount: videoIds.length,
      onPlay: _play,
      moreButton: NamidaPopupWrapper(
        childrenDefault: () => YTUtils.getVideosMenuItems(
          queueSource: widget.queueSource,
          context: context,
          videos: _toVideos().toFixedList(),
          playlistName: '',
        ),
        childBuilder: (openMenu) => _MixMoreButton(onTap: openMenu),
      ),
      thumbnail: NamidaHero(
        tag: heroTag,
        child: YoutubeThumbnail(
          key: Key(heroTag),
          type: ThumbnailType.video,
          videoId: videoIds.firstOrNull,
          width: thumbnailWidth,
          height: thumbnailWidth * 9 / 16,
          borderRadius: 12.0,
          isImportantInCache: true,
          preferLowerRes: false,
          extractColor: true,
          onColorReady: _onColorReady,
          onTopWidgets: (_) => const [
            _MixBackButton(),
          ],
        ),
      ),
      list: VideoTilePropertiesProvider(
        configs: VideoTilePropertiesConfigs(
          queueSource: widget.queueSource,
        ),
        builder: (properties) => SuperSmoothListView.builder(
          itemExtent: Dimensions.youtubeCardItemExtent,
          itemCount: videoIds.length,
          itemBuilder: (context, index) {
            final listensCount = listensCounts?[index];
            return YTHistoryVideoCardBase<String>(
              mainList: videoIds,
              itemToYTVideoId: _videoIdToYTVideoId,
              info: null,
              day: null,
              index: index,
              overrideListens: listensCount == null ? const [] : List.filled(listensCount, 0),
              properties: properties,
            );
          },
        ),
      ),
    );
  }
}

class _MixDialog extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color? color;
  final int itemsCount;
  final VoidCallback onPlay;
  final Widget moreButton;
  final Widget thumbnail;
  final Widget list;

  const _MixDialog({
    required this.title,
    required this.icon,
    required this.color,
    required this.itemsCount,
    required this.onPlay,
    required this.moreButton,
    required this.thumbnail,
    required this.list,
  });

  static const transitionDurationMS = 250;
  static const contentColor = Color.fromRGBO(242, 242, 242, 0.7);
  static const contentColorAlt = Color.fromRGBO(42, 42, 42, 0.8);
  static final buttonColor = NColors.fixed(contentColor.withOpacityExt(0.6));

  @override
  Widget build(BuildContext context) {
    final dialogColor = color ?? NamidaNavigator.inst.inheritedColor;
    final headerTint = color?.withOpacityExt(0.4) ?? Colors.transparent;
    final headerColor = Color.alphaBlend(headerTint, const Color.fromRGBO(80, 80, 80, 0.4)).withOpacityExt(0.9);
    return NamidaDialogTheme(
      data: AppThemes.inst.getAppTheme(dialogColor),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: Dimensions.inst.availableAppContentWidth,
          child: SafeArea(
            child: SmoothCustomScrollView(
              slivers: [
                const SliverPadding(padding: EdgeInsets.only(top: kToolbarHeight)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  sliver: SliverToBoxAdapter(
                    child: thumbnail,
                  ),
                ),
                SliverToBoxAdapter(
                  child: NamidaInkWell(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(12.0.multipliedRadius),
                      ),
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 32.0).add(const EdgeInsets.only(top: 12.0)),
                    padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 8.0),
                    bgColor: NColors.fixed(headerColor),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          size: 26.0,
                          color: contentColor,
                        ),
                        const SizedBox(width: 6.0),
                        Expanded(
                          child: NamidaText(
                            title,
                            style: const NText(.large, size: .s15),
                            color: NColors.fixed(contentColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        NamidaInkWell(
                          onTap: onPlay,
                          borderRadius: 8.0,
                          padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
                          bgColor: buttonColor,
                          child: Row(
                            children: [
                              const Icon(
                                Broken.play_circle,
                                size: 20.0,
                                color: contentColorAlt,
                              ),
                              const SizedBox(width: 4.0),
                              NamidaText(
                                "$itemsCount",
                                style: const NText(.large, size: .s15),
                                color: NColors.fixed(contentColorAlt),
                              ),
                              const SizedBox(width: 2.0),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        moreButton,
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18.0),
                  sliver: SliverFillRemaining(
                    fillOverscroll: true,
                    child: NContainer(
                      clipBehavior: Clip.antiAlias,
                      decoration: (colors) => BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(18.0.multipliedRadius),
                      ),
                      child: list,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MixMoreButton extends StatelessWidget {
  final VoidCallback onTap;

  const _MixMoreButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return NamidaInkWell(
      onTap: onTap,
      borderRadius: 8.0,
      padding: const EdgeInsets.symmetric(vertical: 3.0, horizontal: 4.0),
      bgColor: _MixDialog.buttonColor,
      child: const MoreIcon(
        iconSize: 20.0,
        iconColor: _MixDialog.contentColorAlt,
        padding: 0.0,
      ),
    );
  }
}

class _MixBackButton extends StatelessWidget {
  const _MixBackButton();

  @override
  Widget build(BuildContext context) {
    const backgroundColor = Color.fromRGBO(242, 242, 242, 0.1);
    const iconColor = Color.fromRGBO(242, 242, 242, 0.8);
    return Positioned(
      top: 12.0,
      left: 0.0,
      child: NamidaBgBlurClipped(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        blur: 8.0,
        child: Padding(
          padding: const EdgeInsets.all(2.0),
          child: NamidaIconButton(
            verticalPadding: 4.0,
            horizontalPadding: 12.0,
            icon: Broken.arrow_left_2,
            iconColor: NColors.fixed(iconColor),
            onPressed: NamidaNavigator.inst.closeDialog,
          ),
        ),
      ),
    );
  }
}
