import 'dart:async';
import 'dart:io';

import 'package:history_manager/history_manager.dart';
import 'package:playlist_manager/module/playlist_id.dart';
import 'package:playlist_manager/playlist_manager.dart';
import 'package:youtipie/core/url_utils.dart';

import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';

class YoutubeID with ItemWithDate, PlaylistItemWithDate implements Playable<Map<String, dynamic>> {
  @override
  String get key => id;

  @override
  PlayableType get playableType => PlayableType.ytVideo;

  final String id;
  final YTWatch? watchNull;
  final PlaylistID? playlistID;
  final QueueSourceBase? queueSource;

  @override
  final TrackSource? sourceNull;

  @override
  int get dateAddedMS => watchNull?.dateMSNull ?? 0;

  YTWatch get watch => watchNull ?? const YTWatch(dateMSNull: null, isYTMusic: false);

  const YoutubeID({
    required this.id,
    TrackSource? source,
    this.watchNull,
    this.queueSource,
    required this.playlistID,
  }) : sourceNull = source;

  factory YoutubeID.fromJson(Map<String, dynamic> json) {
    return YoutubeID(
      id: json['id'] ?? '',
      watchNull: YTWatch.fromJson(json['watch']),
      queueSource: QueueSourceYoutubeID.fromJson(json['qs']),
      source: json['source'] == null ? null : TrackSource.values.getEnum(json['source']),
      playlistID: json['playlistID'] == null ? null : PlaylistID.fromJson(json['playlistID']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      "id": id,
      "watch": watch.toJson(),
      if (queueSource != null) 'qs': queueSource?.toJson(),
      if (sourceNull != null) "source": sourceNull!.name,
      if (playlistID != null) "playlistID": playlistID?.toJson(),
    };
  }

  @override
  bool operator ==(other) {
    return other is YoutubeID && id == other.id && dateAddedMS == other.dateAddedMS && sourceNull == other.sourceNull;
  }

  @override
  int get hashCode => id.hashCode ^ dateAddedMS.hashCode ^ sourceNull.hashCode;

  @override
  String toString() => "YoutubeID(id: $id, dateAddedMS: $dateAddedMS, playlistID: $playlistID)";
}

extension YoutubeIDUtils on YoutubeID {
  Future<File?> getThumbnail({required bool temp}) {
    return ThumbnailManager.inst.getYoutubeThumbnailFromCache(id: id, isTemp: temp, type: ThumbnailType.video);
  }
}

extension YoutubeIDSUtils on List<YoutubeID> {
  Future<void> shareVideos() async {
    await NamidaUtils.shareText(map((e) => "${YTUrlUtils.buildVideoUrl(e.id)} - ${e.dateAddedMS.dateAndClockFormattedOriginal}\n").join());
  }

  int getTotalListenCountOfUniqueVideos() {
    final listensMap = YoutubeHistoryController.inst.topTracksMapListens.value;
    final playedIds = <String>{};
    int total = 0;
    for (final video in this) {
      final id = video.id;
      final listens = listensMap[id];
      if (listens != null && playedIds.add(id)) total += listens.length;
    }
    return total;
  }

  int? getFirstListen() {
    int? generalFirstListen;
    for (final video in this) {
      final e = video.id;
      final firstListen = YoutubeHistoryController.inst.topTracksMapListens.value[e]?.firstOrNull;
      if (firstListen != null && (generalFirstListen == null || firstListen < generalFirstListen)) {
        generalFirstListen = firstListen;
      }
    }
    return generalFirstListen;
  }

  int? getLatestListen() {
    int? generalLastListen;
    for (final video in this) {
      final e = video.id;
      final lastListen = YoutubeHistoryController.inst.topTracksMapListens.value[e]?.lastOrNull;
      if (lastListen != null && (generalLastListen == null || lastListen > generalLastListen)) {
        generalLastListen = lastListen;
      }
    }
    return generalLastListen;
  }
}
