import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:youtipie/class/stream_info_item/stream_info_item.dart';
import 'package:youtipie/class/streams/audio_stream.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/youtipie_feed/playlist_basic_info.dart';

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/media_chapter.dart';
import 'package:namida/controller/ffmpeg_controller.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/class/download_task_base.dart';

class YoutubeItemDownloadConfig {
  DownloadTaskFilename get filename => _filename.value;
  // ignore: avoid_rx_value_getter_outside_obx
  DownloadTaskFilename get filenameR => _filename.valueR;

  final DownloadTaskVideoId id;
  final DownloadTaskGroupName groupName;
  final Rx<DownloadTaskFilename> _filename; // filename can be changed after deciding quality/codec, or manually.
  final Map<String, String?> ffmpegTags;
  DateTime? fileDate;
  VideoStream? videoStream;
  AudioStream? audioStream;
  final StreamInfoItem? streamInfoItem;
  final String? prefferedVideoQualityID;
  final String? prefferedAudioQualityID;
  final bool? fetchMissingAudio;
  final bool? fetchMissingVideo;
  final int? originalIndex;
  final int? totalLength;
  final String? playlistId;
  final PlaylistBasicInfo? playlistInfo;
  final DateTime? addedAt;

  final bool? addAudioToLocalLibrary;
  final bool? autoExtractTitleAndArtist;
  final bool? keepCachedVersionsIfDownloaded;
  final bool? downloadFilesWriteUploadDate;
  final bool? deleteOldFile;
  final bool? removeSponsorSegments;
  final bool? splitByChapters;
  final YoutubeDownloadChapter? chapter;
  final List<String>? sponsorSegmentsCategories;
  final String? localPlaylistName;
  final bool cacheOnly;

  // Older tasks may only have streams, without explicit media flags.
  bool get wantsAudio => fetchMissingAudio ?? (audioStream != null || videoStream == null);

  bool wantsVideo({required bool audioOnlyDefault}) => fetchMissingVideo ?? (videoStream != null || audioStream == null && !audioOnlyDefault);

  bool canAddToLocalLibrary({required bool includeVideos}) => audioStream != null && (videoStream == null || includeVideos);

  YoutubeItemDownloadConfig({
    required this.id,
    required this.groupName,
    required DownloadTaskFilename filename,
    required this.ffmpegTags,
    required this.fileDate,
    required this.videoStream,
    required this.audioStream,
    required this.streamInfoItem,
    required this.prefferedVideoQualityID,
    required this.prefferedAudioQualityID,
    required this.fetchMissingAudio,
    required this.fetchMissingVideo,
    required this.originalIndex,
    required this.totalLength,
    required this.playlistId,
    required this.playlistInfo,
    required DateTime? addedAt,
    required this.addAudioToLocalLibrary,
    required this.autoExtractTitleAndArtist,
    required this.keepCachedVersionsIfDownloaded,
    required this.downloadFilesWriteUploadDate,
    required this.deleteOldFile,
    required this.removeSponsorSegments,
    required this.splitByChapters,
    required this.chapter,
    required this.sponsorSegmentsCategories,
    required this.localPlaylistName,
    required this.cacheOnly,
  }) : _filename = filename.obs,
       this.addedAt = addedAt ?? DateTime.now();

  YoutubeItemDownloadConfig.cache({
    required this.id,
    required this.groupName,
    required String title,
    required this.streamInfoItem,
    required bool audioOnly,
  }) : _filename = DownloadTaskFilename.create(initialFilename: title).obs,
       ffmpegTags = {},
       videoStream = null,
       audioStream = null,
       prefferedVideoQualityID = null,
       prefferedAudioQualityID = null,
       fetchMissingAudio = true,
       fetchMissingVideo = !audioOnly,
       originalIndex = null,
       totalLength = null,
       playlistId = null,
       playlistInfo = null,
       addedAt = DateTime.now(),
       addAudioToLocalLibrary = null,
       autoExtractTitleAndArtist = null,
       keepCachedVersionsIfDownloaded = null,
       downloadFilesWriteUploadDate = null,
       deleteOldFile = null,
       removeSponsorSegments = null,
       splitByChapters = null,
       chapter = null,
       sponsorSegmentsCategories = null,
       localPlaylistName = null,
       cacheOnly = true;

  /// Using this method is restricted only for the function that will rename all the other instances in other parts.
  @protected
  void rename(String newName) {
    _filename.value.filename = newName;
    _filename.refresh();
  }

  factory YoutubeItemDownloadConfig.fromJson(Map<String, dynamic> map) {
    VideoStream? vids;
    AudioStream? auds;
    StreamInfoItem? streamInfoItem;
    try {
      vids = VideoStream.fromMap(map['videoStream']);
    } catch (_) {}
    try {
      auds = AudioStream.fromMap(map['audioStream']);
    } catch (_) {}
    try {
      streamInfoItem = StreamInfoItem.fromMap(map['streamInfoItem']);
    } catch (_) {}

    final fileDateMS = map['fileDate'] as int?;
    final fileDate = fileDateMS == null || fileDateMS == 0 ? null : DateTime.fromMillisecondsSinceEpoch(fileDateMS); // -- 0: unknown dates used to be saved as 1970

    return YoutubeItemDownloadConfig(
      id: DownloadTaskVideoId(videoId: map['id'] ?? ''),
      filename: DownloadTaskFilename.fromMap(map['filename']),
      groupName: DownloadTaskGroupName(groupName: map['groupName'] ?? ''),
      fileDate: fileDate,
      ffmpegTags: (map['ffmpegTags'] as Map<String, dynamic>?)?.cast() ?? {},
      videoStream: vids,
      audioStream: auds,
      streamInfoItem: streamInfoItem,
      prefferedVideoQualityID: map['prefferedVideoQualityID'],
      prefferedAudioQualityID: map['prefferedAudioQualityID'],
      fetchMissingAudio: map['fetchMissingAudio'],
      fetchMissingVideo: map['fetchMissingVideo'],
      originalIndex: map['index'],
      totalLength: map['totalLength'],
      playlistId: map['playlistId'],
      playlistInfo: map['playlistInfo'] == null ? null : PlaylistBasicInfo.fromMap(map['playlistInfo']),
      addedAt: map['addedAt'] is int ? DateTime.fromMicrosecondsSinceEpoch(map['addedAt'] as int) : null,
      addAudioToLocalLibrary: map['addAudioToLocalLibrary'] as bool?,
      autoExtractTitleAndArtist: map['autoExtractTitleAndArtist'] as bool?,
      keepCachedVersionsIfDownloaded: map['keepCachedVersionsIfDownloaded'] as bool?,
      downloadFilesWriteUploadDate: map['downloadFilesWriteUploadDate'] as bool?,
      deleteOldFile: map['deleteOldFile'] as bool?,
      removeSponsorSegments: map['removeSponsorSegments'] as bool?,
      splitByChapters: map['splitByChapters'] as bool?,
      chapter: map['chapter'] is Map ? YoutubeDownloadChapter.fromMap(map['chapter'] as Map) : null,
      sponsorSegmentsCategories: (map['sponsorSegmentsCategories'] as List?)?.cast<String>(),
      localPlaylistName: map['localPlaylistName'] as String?,
      cacheOnly: map['cacheOnly'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id.videoId,
      'groupName': groupName.groupName,
      'filename': filename.toMap(),
      'ffmpegTags': ffmpegTags,
      'fileDate': fileDate?.millisecondsSinceEpoch,
      'videoStream': videoStream?.toMap(),
      'audioStream': audioStream?.toMap(),
      'streamInfoItem': streamInfoItem?.toMap(),
      'prefferedVideoQualityID': prefferedVideoQualityID,
      'prefferedAudioQualityID': prefferedAudioQualityID,
      'fetchMissingAudio': fetchMissingAudio,
      'fetchMissingVideo': fetchMissingVideo,
      'index': originalIndex,
      'totalLength': totalLength,
      'playlistId': playlistId,
      'playlistInfo': playlistInfo?.toMap(),
      'addedAt': addedAt?.microsecondsSinceEpoch,
      'addAudioToLocalLibrary': ?addAudioToLocalLibrary,
      'autoExtractTitleAndArtist': ?autoExtractTitleAndArtist,
      'keepCachedVersionsIfDownloaded': ?keepCachedVersionsIfDownloaded,
      'downloadFilesWriteUploadDate': ?downloadFilesWriteUploadDate,
      'deleteOldFile': ?deleteOldFile,
      'removeSponsorSegments': ?removeSponsorSegments,
      'splitByChapters': ?splitByChapters,
      'chapter': ?chapter?.toMap(),
      'sponsorSegmentsCategories': ?sponsorSegmentsCategories,
      'localPlaylistName': ?localPlaylistName,
      if (cacheOnly) 'cacheOnly': true,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! YoutubeItemDownloadConfig) return false;
    return id == other.id && groupName == other.groupName && filename == other.filename;
  }

  /// only [id], [groupName] && [filename] are matched. [filename] hashes by its immutable
  /// key, so this stays stable across [rename].
  @override
  int get hashCode => id.videoId.hashCode ^ groupName.hashCode ^ filename.hashCode;
}

extension YoutubeItemDownloadConfigUtils on YoutubeItemDownloadConfig {
  YoutubeItemDownloadConfig copyWith({
    DownloadTaskVideoId? id,
    DownloadTaskGroupName? groupName,
    DownloadTaskFilename? filename,
    Map<String, String?>? ffmpegTags,
    DateTime? fileDate,
    VideoStream? videoStream,
    AudioStream? audioStream,
    StreamInfoItem? streamInfoItem,
    String? prefferedVideoQualityID,
    String? prefferedAudioQualityID,
    bool? fetchMissingAudio,
    bool? fetchMissingVideo,
    int? originalIndex,
    int? totalLength,
    String? playlistId,
    PlaylistBasicInfo? playlistInfo,
    DateTime? addedAt,
    bool? addAudioToLocalLibrary,
    bool? autoExtractTitleAndArtist,
    bool? keepCachedVersionsIfDownloaded,
    bool? downloadFilesWriteUploadDate,
    bool? deleteOldFile,
    bool? removeSponsorSegments,
    bool? splitByChapters,
    YoutubeDownloadChapter? chapter,
    List<String>? sponsorSegmentsCategories,
    String? localPlaylistName,
    bool? cacheOnly,
  }) {
    return YoutubeItemDownloadConfig(
      id: id ?? this.id,
      groupName: groupName ?? this.groupName,
      filename: filename ?? this.filename,
      ffmpegTags: ffmpegTags ?? this.ffmpegTags,
      fileDate: fileDate ?? this.fileDate,
      videoStream: fetchMissingVideo == false ? null : videoStream ?? this.videoStream,
      audioStream: fetchMissingAudio == false ? null : audioStream ?? this.audioStream,
      streamInfoItem: streamInfoItem ?? this.streamInfoItem,
      prefferedVideoQualityID: fetchMissingVideo == false ? null : prefferedVideoQualityID ?? this.prefferedVideoQualityID,
      prefferedAudioQualityID: fetchMissingAudio == false ? null : prefferedAudioQualityID ?? this.prefferedAudioQualityID,
      fetchMissingAudio: fetchMissingAudio ?? this.fetchMissingAudio,
      fetchMissingVideo: fetchMissingVideo ?? this.fetchMissingVideo,
      originalIndex: originalIndex ?? this.originalIndex,
      totalLength: totalLength ?? this.totalLength,
      playlistId: playlistId ?? this.playlistId,
      playlistInfo: playlistInfo ?? this.playlistInfo,
      addedAt: addedAt ?? this.addedAt,
      addAudioToLocalLibrary: addAudioToLocalLibrary ?? this.addAudioToLocalLibrary,
      autoExtractTitleAndArtist: autoExtractTitleAndArtist ?? this.autoExtractTitleAndArtist,
      keepCachedVersionsIfDownloaded: keepCachedVersionsIfDownloaded ?? this.keepCachedVersionsIfDownloaded,
      downloadFilesWriteUploadDate: downloadFilesWriteUploadDate ?? this.downloadFilesWriteUploadDate,
      deleteOldFile: deleteOldFile ?? this.deleteOldFile,
      removeSponsorSegments: removeSponsorSegments ?? this.removeSponsorSegments,
      splitByChapters: splitByChapters ?? this.splitByChapters,
      chapter: chapter ?? this.chapter,
      sponsorSegmentsCategories: sponsorSegmentsCategories ?? this.sponsorSegmentsCategories,
      localPlaylistName: localPlaylistName ?? this.localPlaylistName,
      cacheOnly: cacheOnly ?? this.cacheOnly,
    );
  }

  FTags buildTagsValues({
    required String path,
    required File? thumbnailFile,
    ({String title, String album, String trackNumber, String trackTotal})? chapterOverrides,
    List<MediaChapter>? chapters,
  }) {
    final ffmpegTags = this.ffmpegTags;
    final rating = ffmpegTags[FFMPEGTagField.rating.tagKey];
    return FTags(
      path: path,
      artwork: FArtwork(file: thumbnailFile),
      title: chapterOverrides?.title ?? ffmpegTags[FFMPEGTagField.title.tagKey],
      album: chapterOverrides?.album ?? ffmpegTags[FFMPEGTagField.album.tagKey],
      albumArtist: ffmpegTags[FFMPEGTagField.albumArtist.tagKey],
      artist: ffmpegTags[FFMPEGTagField.artist.tagKey],
      composer: ffmpegTags[FFMPEGTagField.composer.tagKey],
      genre: ffmpegTags[FFMPEGTagField.genre.tagKey],
      style: ffmpegTags[FFMPEGTagField.style.tagKey],
      trackNumber: chapterOverrides?.trackNumber ?? ffmpegTags[FFMPEGTagField.trackNumber.tagKey],
      trackTotal: chapterOverrides?.trackTotal ?? ffmpegTags[FFMPEGTagField.trackTotal.tagKey],
      discNumber: ffmpegTags[FFMPEGTagField.discNumber.tagKey],
      discTotal: ffmpegTags[FFMPEGTagField.discTotal.tagKey],
      lyrics: ffmpegTags[FFMPEGTagField.lyrics.tagKey],
      comment: ffmpegTags[FFMPEGTagField.comment.tagKey],
      description: ffmpegTags[FFMPEGTagField.description.tagKey],
      synopsis: ffmpegTags[FFMPEGTagField.synopsis.tagKey],
      year: ffmpegTags[FFMPEGTagField.year.tagKey],
      language: ffmpegTags[FFMPEGTagField.language.tagKey],
      lyricist: ffmpegTags[FFMPEGTagField.lyricist.tagKey],
      mood: ffmpegTags[FFMPEGTagField.mood.tagKey],
      rating: rating,
      remixer: ffmpegTags[FFMPEGTagField.remixer.tagKey],
      tags: ffmpegTags[FFMPEGTagField.tags.tagKey],
      country: ffmpegTags[FFMPEGTagField.country.tagKey],
      recordLabel: ffmpegTags[FFMPEGTagField.recordLabel.tagKey],
      releaseType: ffmpegTags[FFMPEGTagField.releaseType.tagKey],
      ratingPercentage: FTags.ratingToPercentage(rating),
      djmixer: null,
      mixer: null,
      tempo: null,
      bpm: null,
      musicalKey: null,
      gainData: null,
      sortInfo: FTagsSortInfo.orNull(
        title: ffmpegTags[FFMPEGTagField.titleSort.tagKey],
        album: ffmpegTags[FFMPEGTagField.albumSort.tagKey],
        albumArtist: ffmpegTags[FFMPEGTagField.albumArtistSort.tagKey],
        artist: ffmpegTags[FFMPEGTagField.artistSort.tagKey],
        composer: ffmpegTags[FFMPEGTagField.composerSort.tagKey],
      ),
      chapters: chapters,
    );
  }
}

/// [endMS] is null for the last chapter.
class YoutubeDownloadChapter {
  final int startMS;
  final int? endMS;
  final String title;
  final int number;
  final int total;

  const YoutubeDownloadChapter({
    required this.startMS,
    required this.endMS,
    required this.title,
    required this.number,
    required this.total,
  });

  factory YoutubeDownloadChapter.fromMap(Map map) {
    return YoutubeDownloadChapter(
      startMS: map['startMS'] as int? ?? 0,
      endMS: map['endMS'] as int?,
      title: map['title'] as String? ?? '',
      number: map['number'] as int? ?? 1,
      total: map['total'] as int? ?? 1,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'startMS': startMS,
      'endMS': ?endMS,
      'title': title,
      'number': number,
      'total': total,
    };
  }
}
