import 'dart:typed_data';

import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

class Queue {
  String getKey() => date.toString();

  final QueueSourceBase source;
  final HomePageItems? homePageItem;
  final int date;
  final bool isFav;
  final List<Track> tracks;

  /// index in [tracks] of each track in the order it played shuffled, null when it wasn't shuffled.
  final List<int>? shuffleOrder;

  const Queue({
    required this.source,
    required this.homePageItem,
    required this.date,
    required this.isFav,
    required this.tracks,
    required this.shuffleOrder,
  });

  /// // Converts empty queue to AllTracksList.
  /// BREAKING(>v2.5.6): no longer reads empty queue as allTracks.
  factory Queue.fromJson(Map<String, dynamic> json) {
    final finalTracks =
        (json['tracks'] as List?)?.map((e) {
          if (e is Map) {
            return Track.fromJson(e['t'] as String, isVideo: e['v'] == true);
          }
          return Track.fromJson(e as String, isVideo: false);
        }).toList() ??
        [];
    return Queue.fromMeta(json, finalTracks);
  }

  factory Queue.fromMeta(Map<String, dynamic> json, List<Track> tracks) {
    final homePageItemName = json['homePageItem'] ?? '';
    final shuffleOrderJson = json['shuffleOrder'] as List?;
    final shuffleOrder = shuffleOrderJson == null ? null : Int32List.fromList(shuffleOrderJson.cast<int>());
    return Queue(
      source: QueueSource.fromJson(json['source']) ?? QueueSourceYoutubeID.fromJson(json['source']) ?? QueueSource.others(null),
      homePageItem: HomePageItems.fromName(homePageItemName),
      date: json['date'] ?? DateTime(1970),
      isFav: json['isFav'] ?? false,
      tracks: tracks,
      shuffleOrder: shuffleOrder,
    );
  }

  Map<String, dynamic> metaToJson() {
    return {
      'source': source.toJson(),
      'homePageItem': homePageItem?.name,
      'date': date,
      'isFav': isFav,
      'shuffleOrder': ?shuffleOrder,
    };
  }

  /// // Saves an empty queue in case its the same as the AllTracksList.
  /// // this should lower startup time and increase performance.
  /// BREAKING(>v2.5.6): no longer saving allTracks as empty queue.
  Map<String, dynamic> toJson() {
    return {
      ...metaToJson(),
      'tracks': tracks.map((e) {
        return e is Video
            ? {
                't': e.toJson(),
                'v': true,
              }
            : e.toJson();
      }).toFixedList(),
    };
  }

  Queue copyWith({
    QueueSource? source,
    HomePageItems? homePageItem,
    int? date,
    bool? isFav,
  }) {
    return Queue(
      source: source ?? this.source,
      homePageItem: homePageItem ?? this.homePageItem,
      date: date ?? this.date,
      isFav: isFav ?? this.isFav,
      tracks: tracks,
      shuffleOrder: shuffleOrder,
    );
  }
}
