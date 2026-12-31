import 'dart:io';

import 'package:flutter/material.dart';

import 'package:namida/class/route.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/ui/dialogs/track_listens_dialog.dart';
import 'package:namida/ui/pages/memory_map_page.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

void showVideoListensDialog(String videoId, {List<int> datesOfListen = const [], Color? colorScheme}) async {
  final releaseDate = await YoutubeInfoController.utils.getVideoReleaseDate(videoId);
  final subtitle = releaseDate?.dateAndClockFormattedOriginal;
  final listens = datesOfListen.isNotEmpty ? datesOfListen : YoutubeHistoryController.inst.topTracksMapListens.value[videoId] ?? <int>[];
  showListensDialog(
    datesOfListen: listens,
    subtitle: subtitle,
    colorScheme: colorScheme,
    colorSchemeFunction: () async {
      final image = await ThumbnailManager.inst.getYoutubeThumbnailFromCache(id: videoId, type: ThumbnailType.video);
      if (image != null) {
        final color = await CurrentColor.inst.extractPaletteFromImage(image.path, paletteSaveDirectory: Directory(AppDirs.YT_PALETTES));
        return color?.color;
      }
      return null;
    },
    colorSchemeFunctionSync: null,
    onListenTap: (listen) => YTUtils.onYoutubeHistoryPlaylistTap(initialListen: listen, listensToNavigate: listens),
    onTopListensRangeTap: (customRange) {
      YTUtils.onYoutubeMostPlayedPlaylistTap(
        mptr: .custom,
        dateCustom: customRange,
      );
    },
    onMemoryMapTap: () => MemoryMapPage.ofVideo(videoId).navigate(),
  );
}
