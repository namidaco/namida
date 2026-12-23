import 'package:flutter/material.dart';

import 'package:namida/class/track.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

class ArtistCard extends StatelessWidget {
  final ArtistIdentifier artist;
  final List<Track> tracks;
  final bool displayIcon;
  final String? bottomCenterText;
  final String additionalHeroTag;
  final HomePageItems? homepageItem;
  final MediaType type;
  final double width;
  final double height;

  const ArtistCard({
    super.key,
    required this.artist,
    required this.tracks,
    this.displayIcon = true,
    this.bottomCenterText,
    this.additionalHeroTag = '',
    this.homepageItem,
    required this.type,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final name = artist.name;
    final hero = 'artist_$artist$additionalHeroTag';
    final imagePath = tracks.pathToImage;
    final imageSize = (width - 12.0).withMinimum(0.0);
    final remainingVerticalSpace = (height - imageSize).withMinimum(0.0);
    double getFontSize(double m) => (remainingVerticalSpace * m).withMaximum(13.0);
    final bottomCenterTextSize = getFontSize(0.5).withMaximum(imageSize * 0.12);
    return NamidaInkWell(
      onTap: () => NamidaOnTaps.inst.onArtistTap(artist, type, tracks),
      onLongPress: () => NamidaDialogs.inst.showArtistDialog(artist, type),
      enableSecondaryTap: true,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: [
                NamidaHero(
                  tag: hero,
                  child: ContainerWithBorder(
                    child: NetworkArtwork.orLocal(
                      key: Key(imagePath),
                      info: NetworkArtworkInfo.artist(artist),
                      path: imagePath,
                      track: tracks.trackOfImage,
                      thumbnailSize: imageSize,
                      borderRadius: 0.0,
                      forceSquared: true,
                      blur: 8.0,
                      disableBlurBgSizeShrink: true,
                      isCircle: true,
                      iconSize: 32.0,
                      displayIcon: displayIcon,
                    ),
                  ),
                ),
                if (bottomCenterText != null && bottomCenterText!.isNotEmpty && bottomCenterText != name)
                  Positioned(
                    bottom: -5.0,
                    child: NDecoratedBox(
                      decoration: (colors) => BoxDecoration(
                        color: colors.scaffold,
                        borderRadius: BorderRadius.circular(99.0.multipliedRadius),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5.0),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: bottomCenterTextSize,
                            minWidth: bottomCenterTextSize.withMaximum(imageSize),
                            maxWidth: imageSize,
                          ),
                          child: Text(
                            bottomCenterText!,
                            style: NText.small.of(context).copyWith(fontSize: bottomCenterTextSize),
                            textAlign: TextAlign.center,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (name.isNotEmpty)
              Positioned(
                left: 0.0,
                bottom: 0.0,
                right: 0.0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(height: remainingVerticalSpace * 0.1),
                      Flexible(
                        child: NamidaHero(
                          tag: 'line1_$hero',
                          child: Text(
                            name,
                            style: NText.medium
                                .of(context)
                                .copyWith(
                                  fontSize: getFontSize(0.5),
                                  fontWeight: FontWeight.w500,
                                ),
                            softWrap: false,
                            overflow: TextOverflow.fade,
                          ),
                        ),
                      ),
                      SizedBox(height: remainingVerticalSpace * 0.2),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
