import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/split_config.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/platform/tags_extractor/tags_extractor.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

class NamidaTaggerController {
  static final NamidaTaggerController inst = NamidaTaggerController._internal();
  NamidaTaggerController._internal();

  final _extractor = TagsExtractor.platform();

  // RxDMap<int, String> get currentPathsBeingExtracted => _extractor.currentPathsBeingExtracted;

  Future<void> updateLogsPath() => _extractor.updateLogsPath();

  Future<Stream<FAudioModel>> extractMetadataAsStream({
    required List<String> paths,
    required ExtractingPathKey keyWrapper,
    required bool? extractArtwork,
    bool? saveArtworkToCache,
    bool overrideArtwork = false,
    required bool isNetwork,
  }) async {
    extractArtwork ??= settings.cacheArtworks.value; // no need to extract artwork while indexing if caching is disabled
    saveArtworkToCache ??= settings.cacheArtworks.value;
    return _extractor.extractMetadataAsStream(
      paths: paths,
      keyWrapper: keyWrapper,
      extractArtwork: extractArtwork,
      audioArtworkDirectory: saveArtworkToCache ? AppDirs.ARTWORKS : null,
      videoArtworkDirectory: saveArtworkToCache ? AppDirs.THUMBNAILS : null,
      overrideArtwork: overrideArtwork,
      isNetwork: isNetwork,
    );
  }

  Future<FAudioModel> extractMetadata({
    required String trackPath,
    required bool? extractArtwork,
    bool? saveArtworkToCache,
    String? cacheDirectoryPath,
    Set<AlbumIdentifier>? identifiers,
    bool overrideArtwork = false,
    required bool isVideo,
    required bool isNetwork,
    String? networkId,
    Map<String, String>? httpHeaders,
  }) async {
    extractArtwork ??= settings.cacheArtworks.value;
    saveArtworkToCache ??= settings.cacheArtworks.value;
    final artworkDirectory = saveArtworkToCache ? cacheDirectoryPath ?? (isVideo ? AppDirs.THUMBNAILS : AppDirs.ARTWORKS) : null;
    return _extractor.extractMetadata(
      trackPath: trackPath,
      extractArtwork: extractArtwork,
      artworkDirectory: artworkDirectory,
      identifiers: identifiers,
      overrideArtwork: overrideArtwork,
      isVideo: isVideo,
      isNetwork: isNetwork,
      networkId: networkId,
      httpHeaders: httpHeaders,
    );
  }

  Future<FArtwork?> extractArtwork({
    required String trackPath,
    required bool isVideo,
    Map<String, String>? httpHeaders,
  }) async {
    return _extractor.extractArtwork(
      trackPath: trackPath,
      isVideo: isVideo,
      httpHeaders: httpHeaders,
    );
  }

  Future<String?> writeTagsRaw({
    required String path,
    required FTags newTags,
  }) async {
    return _extractor.writeTags(
      path: path,
      newTags: newTags,
      commentToInsert: null,
      oldComment: null,
      displayFFmpegFallbackWarning: false,
    );
  }

  /// [commentToInsert] is applicable for first track only.
  /// [editedTagsPerTrack] are merged over [editedTags] for their track.
  Future<void> updateTracksMetadata({
    required List<Track> tracks,
    required Map<TagField, String> editedTags,
    Map<Track, Map<TagField, String>>? editedTagsPerTrack,
    String imagePath = '',
    bool removeArtwork = false,
    String commentToInsert = '',
    void Function(bool didUpdate, String? error, Track track)? onEdit,
    void Function()? onUpdatingTracksStart,
    void Function(TrackStats newStats)? onStatsEdit,
    bool displayFFmpegFallbackWarning = true,
  }) async {
    final imageFile = imagePath.isNotEmpty ? File(imagePath) : null;
    // -- empty bytes make taglib remove the cover
    final artwork = removeArtwork ? FArtwork(bytes: Uint8List(0)) : FArtwork(file: imageFile);
    final isArtworkEdited = imageFile != null || removeArtwork;

    String oldComment = '';
    if (commentToInsert.isNotEmpty) {
      final tr = tracks.first;
      if (tr.isPhysical) {
        // -- tho its almost always physical, but just in case since this fn can be used to update stats
        oldComment = await NamidaTaggerController.inst
            .extractMetadata(
              trackPath: tr.path,
              isVideo: tr is Video,
              extractArtwork: false,
              isNetwork: false,
            )
            .then((value) => value.tags.comment ?? '');
      }
    }

    final newTags = commentToInsert.isNotEmpty
        ? FTags.edit(
            path: '',
            comment: oldComment.isEmpty ? commentToInsert : '$commentToInsert\n$oldComment',
            artwork: FArtwork(),
          )
        : _editedTagsToFTags(editedTags, artwork);

    const kStatsFields = {TagField.mood, TagField.tags, TagField.rating};

    await _extractor.initializeForWrite();
    final splittersConfigs = SplitArtistGenreConfigsWrapper.settings();
    final keepFileDates = settings.editTagsKeepFileDates.value;
    final tracksMap = <Track, TrackExtended>{};
    for (final track in tracks) {
      String? error;

      final trackOnlyEditedTags = editedTagsPerTrack?[track];
      final trackEditedTags = trackOnlyEditedTags == null ? editedTags : {...editedTags, ...trackOnlyEditedTags};
      final trackNewTags = trackOnlyEditedTags == null ? newTags : _editedTagsToFTags(trackEditedTags, artwork);
      final shouldEditStats = kStatsFields.any((f) => trackEditedTags[f] != null);

      if (shouldEditStats && track.isNetwork) {
        final newStats = await Indexer.inst.updateTrackStats(
          track,
          ratingString: trackEditedTags[TagField.rating],
          moodsString: trackEditedTags[TagField.mood],
          tagsString: trackEditedTags[TagField.tags],
        );
        onStatsEdit?.call(newStats);

        if (onEdit != null) {
          final wantedToEditNonStatsTags = trackEditedTags.keys.any((et) => !kStatsFields.contains(et));
          if (wantedToEditNonStatsTags) {
            error = 'Not Supported for network files';
            onEdit(false, error, track);
          } else {
            onEdit(true, error, track);
          }
        }
      } else {
        final file = File(track.path);
        bool fileExists = false;
        try {
          fileExists = await file.exists();
          if (!fileExists) error = 'file not found';
        } catch (e) {
          error = e.toString();
        }

        if (error != null) {
          printo('Did Update Metadata: false', isError: true);
          if (onEdit != null) onEdit(false, error, track);
          continue;
        }

        await file.executeAndKeepStats(
          () async {
            // -- 1. try tagger
            error = await _extractor.writeTags(
              path: track.path,
              newTags: trackNewTags,
              commentToInsert: commentToInsert,
              oldComment: oldComment,
              displayFFmpegFallbackWarning: displayFFmpegFallbackWarning,
            );

            if (error == null) {
              final trExt = track.toTrackExt();
              final newTrExt = trExt.copyWithTag(tag: trackNewTags, splittersConfigs: splittersConfigs, generatePathHash: TagsExtractor.defaultUniqueArtworkHash);
              tracksMap[track] = newTrExt;
              if (imageFile != null) await imageFile.copy(newTrExt.pathToImage);
              if (removeArtwork) {
                final oldImageFile = File(trExt.pathToImage);
                await oldImageFile.tryDeleting();
              }
            }
            printo('Did Update Metadata: $error', isError: error != null);
            if (onEdit != null) onEdit(error == null, error, track);

            // -- update app-related stats even if tags editing failed.
            if (shouldEditStats) {
              final newStats = await Indexer.inst.updateTrackStats(
                track,
                ratingString: trackEditedTags[TagField.rating],
                moodsString: trackEditedTags[TagField.mood],
                tagsString: trackEditedTags[TagField.tags],
              );
              onStatsEdit?.call(newStats);
            }
          },
          keepStats: keepFileDates,
        );

        final newTrExt = tracksMap[track];
        if (newTrExt != null) {
          // -- otherwise refreshing the library sees the file as modified
          final newStat = await file.stat();
          final newDateModified = newStat.modified.millisecondsSinceEpoch;
          final hasNoEmbeddedArtwork = removeArtwork ? true : null;
          tracksMap[track] = newTrExt.copyWith(
            size: newStat.size,
            dateModified: newDateModified,
            hasNoEmbeddedArtwork: hasNoEmbeddedArtwork,
            generatePathHash: TagsExtractor.defaultUniqueArtworkHash,
          );
        }
      }
    }

    await _extractor.disposeForWrite();

    if (onUpdatingTracksStart != null) onUpdatingTracksStart();

    if (tracksMap.isNotEmpty) {
      final editedPaths = tracksMap.keys.map((e) => e.path).toFixedList();
      NamidaChannel.inst.scanMediaFilesTry(editedPaths);
      await Indexer.inst.updateTrackMetadata(
        tracksMap: tracksMap,
        artworkWasEdited: isArtworkEdited,
      );
    }
  }

  /// writes each [FTags] only into a file holding none of its fields yet.
  Future<void> writeTagsIfMissing({
    required Map<Track, FTags> tagsPerTrack,
    required void Function(Track track, WriteIfMissingResult result) onTrack,
  }) async {
    await _extractor.initializeForWrite();
    final splittersConfigs = SplitArtistGenreConfigsWrapper.settings();
    final keepFileDates = settings.editTagsKeepFileDates.value;
    final tracksMap = <Track, TrackExtended>{};
    for (final e in tagsPerTrack.entries) {
      final track = e.key;
      final newTags = e.value;
      final file = File(track.path);
      final res = await file.executeAndKeepStats(
        () => _extractor.writeTagsIfMissing(path: track.path, newTags: newTags),
        keepStats: keepFileDates,
      );
      onTrack(track, res);
      if (!res.didWrite || res.error != null) continue;

      final newStat = await file.stat();
      final newDateModified = newStat.modified.millisecondsSinceEpoch;
      final trExt = track.toTrackExt();
      final newTrExt = trExt.copyWithTag(tag: newTags, splittersConfigs: splittersConfigs, generatePathHash: TagsExtractor.defaultUniqueArtworkHash);
      tracksMap[track] = newTrExt.copyWith(size: newStat.size, dateModified: newDateModified, generatePathHash: TagsExtractor.defaultUniqueArtworkHash);
    }
    await _extractor.disposeForWrite();

    if (tracksMap.isNotEmpty) {
      final editedPaths = tracksMap.keys.map((e) => e.path).toFixedList();
      NamidaChannel.inst.scanMediaFilesTry(editedPaths);
      await Indexer.inst.updateTrackMetadata(
        tracksMap: tracksMap,
        artworkWasEdited: false,
      );
    }
  }

  FTags _editedTagsToFTags(Map<TagField, String> editedTags, FArtwork artwork) {
    final mbAlbumArtistIds = editedTags[TagField.mbAlbumArtistId];
    final mbIds = <String, String>{
      TagLibField.MUSICBRAINZ_ARTISTID: ?editedTags[TagField.mbArtistId],
      TagLibField.MUSICBRAINZ_ALBUMARTISTID: ?mbAlbumArtistIds,
    };
    return FTags.edit(
      path: '',
      artwork: artwork,
      title: editedTags[TagField.title],
      album: editedTags[TagField.album],
      artist: editedTags[TagField.artist],
      albumArtist: editedTags[TagField.albumArtist],
      composer: editedTags[TagField.composer],
      genre: editedTags[TagField.genre],
      style: editedTags[TagField.style],
      mood: editedTags[TagField.mood],
      trackNumber: editedTags[TagField.trackNumber],
      discNumber: editedTags[TagField.discNumber],
      year: editedTags[TagField.year],
      comment: editedTags[TagField.comment],
      description: editedTags[TagField.description],
      synopsis: editedTags[TagField.synopsis],
      lyrics: editedTags[TagField.lyrics],
      remixer: editedTags[TagField.remixer],
      trackTotal: editedTags[TagField.trackTotal],
      discTotal: editedTags[TagField.discTotal],
      discSubtitle: editedTags[TagField.discSubtitle],
      lyricist: editedTags[TagField.lyricist],
      language: editedTags[TagField.language],
      recordLabel: editedTags[TagField.recordLabel],
      releaseType: editedTags[TagField.releaseType],
      country: editedTags[TagField.country],
      bpm: _bpmStringToInt(editedTags[TagField.bpm]),
      musicalKey: editedTags[TagField.musicalKey],
      itunesAdvisory: editedTags[TagField.explicit],
      mbAlbumArtistId: mbAlbumArtistIds?.splitFirst(FTagsMultiValues.kSeparator).trim(),
      extraTags: mbIds.isEmpty ? null : mbIds,
      tags: editedTags[TagField.tags],
      ratingPercentage: () {
        final ratingString = editedTags[TagField.rating];
        if (ratingString != null) {
          return _ratingStringToPercentage(ratingString);
        }
        return null;
      }(),
      sortInfo: FTagsSortInfo.orNull(
        title: editedTags[TagField.titleSort],
        album: editedTags[TagField.albumSort],
        albumArtist: editedTags[TagField.albumArtistSort],
        artist: editedTags[TagField.artistSort],
        composer: editedTags[TagField.composerSort],
      ),
    );
  }

  double? _ratingStringToPercentage(String ratingString) {
    if (ratingString.isEmpty) return 0.0;
    final intval = int.tryParse(ratingString);
    if (intval == null) return null;
    return intval / 100;
  }

  /// 0 clears the tag.
  int? _bpmStringToInt(String? bpmString) {
    if (bpmString == null) return null;
    if (bpmString.isEmpty) return 0;
    return int.tryParse(bpmString);
  }
}
