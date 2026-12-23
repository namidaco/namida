import 'package:flutter/material.dart';

import 'package:namida/class/track.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

class ArtistTile extends StatelessWidget {
  final ArtistIdentifier artist;
  final List<Track> tracks;
  final Set<AlbumIdentifierWrapper> albums;
  final MediaType type;
  final String? extraText;

  const ArtistTile({
    super.key,
    required this.artist,
    required this.tracks,
    required this.albums,
    required this.type,
    this.extraText,
  });

  @override
  Widget build(BuildContext context) {
    final name = artist.name;
    final hero = 'artist_$artist';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0).add(const EdgeInsets.only(bottom: Dimensions.tileBottomMargin)),
      child: NamidaInkWell(
        onTap: () => NamidaOnTaps.inst.onArtistTap(artist, type, tracks),
        onLongPress: () => NamidaDialogs.inst.showArtistDialog(artist, type),
        enableSecondaryTap: true,
        child: SizedBox(
          height: Dimensions.artistTileItemExtent,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Dimensions.tileVerticalPadding),
            child: Row(
              children: [
                const SizedBox(width: 8.0),
                NamidaHero(
                  tag: hero,
                  child: ContainerWithBorder(
                    child: NetworkArtwork.orLocal(
                      key: Key(tracks.pathToImage),
                      path: tracks.pathToImage,
                      track: tracks.trackOfImage,
                      info: NetworkArtworkInfo.artist(artist),
                      thumbnailSize: Dimensions.artistThumbnailSize,
                      borderRadius: 0,
                      forceSquared: true,
                      blur: 6.0,
                      disableBlurBgSizeShrink: true,
                      isCircle: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12.0),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NamidaHero(
                        tag: 'line1_$hero',
                        child: NamidaText(
                          name,
                          style: NText.medium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      NamidaHero(
                        tag: 'line2_$hero',
                        child: NamidaText(
                          [
                            tracks.displayTrackKeyword,
                            albums.length.displayAlbumKeyword,
                          ].join(' & '),
                          style: const NText(.small, size: .s14),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (extraText != null && extraText!.isNotEmpty && extraText != name)
                        NamidaText(
                          extraText!,
                          style: const NText(.small, size: .s12),
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                NamidaText(
                  tracks.totalDurationFormatted,
                  style: const NText(.small, weight: FontWeight.w500),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(width: 4.0),
                MoreIcon(
                  padding: 6.0,
                  onPressed: () => NamidaDialogs.inst.showArtistDialog(artist, type),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
