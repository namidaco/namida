import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/media_info.dart';
import 'package:namida/class/tag_rating.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

import 'platform/ffmpeg_executer/ffmpeg_executer.dart';

class NamidaFFMPEG {
  static NamidaFFMPEG get inst => _instance;
  static final NamidaFFMPEG _instance = NamidaFFMPEG._internal();
  NamidaFFMPEG._internal();

  /// loads ffmpeg early, so the first call doesn't pay for it.
  static Future<void> configure() async {
    await _instance._executer.init();
    // -- obsolete, see _FFMPEGExecuterFFI
    // if (Platform.isAndroid) {
    //   await [
    //     FFmpegKitConfig.disableLogs(),
    //     FFmpegKitConfig.setSessionHistorySize(900),
    //   ].executeAllAndSilentReportErrors();
    // }
  }

  final _executer = FFMPEGExecuter.platform()..init();

  Future<bool> supportsWebDAV({required bool isHttps}) => _executer.supportsWebDAV(isHttps: isHttps);
  Future<bool> supportsSMB() => _executer.supportsSMB();

  final currentOperations = <OperationType, Rx<OperationProgress>>{
    OperationType.imageCompress: OperationProgress().obs,
    OperationType.ytdlpThumbnailFix: OperationProgress().obs,
  };

  Future<MediaInfo?> ffmpegExtractMetadata(String path) async {
    return _executer.extractMetadata(path);
  }

  Future<bool> ffmpegEditMetadata({
    required String path,
    MIFormatTags? oldTags,
    required Map<String, String?> tagsMap,
    bool keepFileStats = true,
  }) async {
    final originalFile = File(path);
    final originalStats = keepFileStats ? await originalFile.stat() : null;
    String ext = 'm4a';
    try {
      ext = path.getExtension;
    } catch (_) {}
    final cacheFile = FileParts.join(AppDirs.INTERNAL_STORAGE, ".temp_${path.hashCode}.$ext");

    // if (tagsMap[FFMPEGTagField.trackNumber] != null || tagsMap[FFMPEGTagField.discNumber] != null) {
    //   oldTags ??= await extractMetadata(path).then((value) => value?.format?.tags);
    //   void plsAddDT(String valInMap, (String, String?)? trackOrDisc) {
    //     if (trackOrDisc != null) {
    //       final trackN = trackOrDisc.$1;
    //       final trackT = trackOrDisc.$2;
    //       if (trackT == null && trackN != "0") {
    //         tagsMapToEditConverted[valInMap] = trackN;
    //       } else if (trackT != null) {
    //         tagsMapToEditConverted[valInMap] = "${trackOrDisc.$1}/${trackOrDisc.$2}";
    //       }
    //     }
    //   }

    //   final trackNT = _trackAndDiscSplitter(oldTags?.track);
    //   final discNT = _trackAndDiscSplitter(oldTags?.disc);
    //   plsAddDT("track", (tagsMapToEditConverted["track"] ?? trackNT?.$1 ?? "0", trackNT?.$2));
    //   plsAddDT("disc", (tagsMapToEditConverted["disc"] ?? discNT?.$1 ?? "0", trackNT?.$2));
    // }

    final params = [
      '-i',
      originalFile.path,
    ];

    final oldMetadata = await ffmpegExtractMetadata(originalFile.path);

    // -- ogg keeps tags on the audio stream, global ones never overwrite them
    final isOgg = oldMetadata?.format?.formatName == 'ogg';
    final metadataOption = isOgg ? '-metadata:s:a' : '-metadata';
    if (isOgg) {
      params.addAll(_kOggStreamsMapping);
      final coverStream = _OggPicture.pickCoverStream(oldMetadata?.streams);
      if (coverStream != null) {
        final picture = await _extractOggPicture(originalFile.path, coverStream);
        if (picture == null) return false;
        final pictureTag = picture.toMetadataTag();
        params.add(metadataOption);
        params.add(pictureTag);
      }
    }

    for (final e in tagsMap.entries) {
      final val = e.value;
      if (val != null) {
        params.add(metadataOption);
        params.add('${e.key}=$val');
      }
    }

    params.addAll([
      '-id3v2_version',
      '3',
      '-write_id3v2',
      '1',
      '-c',
      'copy',
      '-y',
      cacheFile.path,
    ]);

    final didSuccess = await _executer.ffmpegExecute(params);

    return await _ensureFileValidBeforeMovingBack(
      didSuccess,
      originalFile,
      cacheFile,
      originalStats,
    );
  }

  Future<File?> extractAudioThumbnail({
    required String audioPath,
    required String thumbnailSavePath,
    bool compress = false,
    bool forceReExtract = false,
  }) async {
    if (!forceReExtract && await File(thumbnailSavePath).exists()) {
      return File(thumbnailSavePath);
    }

    final codecParams = compress ? ['-filter:v', 'scale=-2:250', '-an'] : ['-c', 'copy'];

    bool didSuccess = await _executer.ffmpegExecute(['-i', audioPath, '-map', '0:v', '-map', '-0:V', ...codecParams, '-y', thumbnailSavePath]);
    if (didSuccess) return File(thumbnailSavePath);

    didSuccess = await _executer.ffmpegExecute(['-i', audioPath, '-an', '-c:v', 'copy', '-y', thumbnailSavePath]);
    if (didSuccess) return File(thumbnailSavePath);

    return null;
  }

  /// the square between [topFraction] and [bottomFraction] of the image height, centered horizontally.
  Future<bool> cropImageCenterSquare({required String imagePath, required String outputPath, required double topFraction, required double bottomFraction}) {
    final sideText = (bottomFraction - topFraction).toStringAsFixed(6);
    final topText = topFraction.toStringAsFixed(6);
    final cropFilter = 'crop=w=ih*$sideText:h=ih*$sideText:x=(iw-ow)/2:y=ih*$topText';
    return _executer.ffmpegExecute(['-i', imagePath, '-vf', cropFilter, '-y', outputPath]);
  }

  Future<bool> editAudioThumbnail({
    required String audioPath,
    required String thumbnailPath,
    bool keepOriginalFileStats = true,
  }) async {
    final audioFile = File(audioPath);
    final originalStats = keepOriginalFileStats ? await audioFile.stat() : null;

    String ext = 'm4a';
    try {
      ext = audioPath.getExtension;
    } catch (_) {}

    final isVideoFile = NamidaFileExtensionsWrapper.video.isExtensionValid(ext);
    final cacheFile = FileParts.join(AppDirs.APP_CACHE, "${audioPath.hashCode}.$ext");
    bool didSuccess = await _executer.ffmpegExecute([
      '-i',
      audioPath,
      '-i',
      thumbnailPath,
      '-map',
      '0:a?',
      if (isVideoFile) ...[
        '-map',
        '0:v:0?',
      ],
      '-map',
      '1',
      '-c',
      'copy',
      isVideoFile ? '-disposition:v:1' : '-disposition:v:0',
      'attached_pic',
      '-y',
      cacheFile.path,
    ]);
    if (!didSuccess) didSuccess = await _editOggPicture(audioPath: audioPath, thumbnailPath: thumbnailPath, outputPath: cacheFile.path);

    return await _ensureFileValidBeforeMovingBack(
      didSuccess,
      audioFile,
      cacheFile,
      originalStats,
    );
  }

  /// ffmpeg reads ogg pictures as cover streams but can't mux them back, so they go in as a tag.
  static const _kOggStreamsMapping = ['-map', '0:a', '-map', '0:V?'];

  Future<_OggPicture?> _extractOggPicture(String path, MIStream coverStream) async {
    final streamIndex = coverStream.index;
    final mime = _OggPicture.mimeOfCodec(coverStream.codecName);
    if (streamIndex == null || mime == null) return null;

    final coverFile = FileParts.join(AppDirs.APP_CACHE, ".ogg_cover_${path.hashCode}");
    try {
      final didExtract = await _executer.ffmpegExecute(['-i', path, '-map', '0:$streamIndex', '-c', 'copy', '-f', 'image2', '-y', coverFile.path]);
      if (!didExtract) return null;
      final coverBytes = await coverFile.readAsBytes();
      final coverTags = coverStream.tags;
      return _OggPicture(
        type: _OggPicture.typeOfName(coverTags?.comment),
        mime: mime,
        description: coverTags?.title ?? '',
        width: coverStream.width ?? 0,
        height: coverStream.height ?? 0,
        data: coverBytes,
      );
    } finally {
      coverFile.tryDeleting();
    }
  }

  Future<bool> _editOggPicture({required String audioPath, required String thumbnailPath, required String outputPath}) async {
    final audioInfo = await ffmpegExtractMetadata(audioPath);
    if (audioInfo?.format?.formatName != 'ogg') return false;

    final imageInfo = await ffmpegExtractMetadata(thumbnailPath);
    final imageStream = imageInfo?.streams?.firstOrNull;
    final mime = _OggPicture.mimeOfCodec(imageStream?.codecName);
    if (imageStream == null || mime == null) return false;

    final imageBytes = await File(thumbnailPath).readAsBytes();
    final picture = _OggPicture(
      type: _OggPicture.kFrontCoverType,
      mime: mime,
      description: '',
      width: imageStream.width ?? 0,
      height: imageStream.height ?? 0,
      data: imageBytes,
    );
    final pictureTag = picture.toMetadataTag();
    return _executer.ffmpegExecute(['-i', audioPath, ..._kOggStreamsMapping, '-metadata:s:a', pictureTag, '-c', 'copy', '-y', outputPath]);
  }

  Future<bool> _ensureFileValidBeforeMovingBack(bool didSuccess, File originalFile, File cacheFile, FileStat? originalStats) async {
    bool canSafelyMoveBack = false;
    try {
      int? preferredMinSize;
      if (originalStats != null) {
        if (originalStats.size > 0) {
          preferredMinSize = (originalStats.size * 0.1).round().withMinimum(1);
        }
      }
      preferredMinSize ??= 0;
      canSafelyMoveBack = didSuccess && await cacheFile.exists() && await cacheFile.length() > preferredMinSize;
    } catch (_) {}

    try {
      if (canSafelyMoveBack) {
        // -- only move output file back in case of success.
        await cacheFile.copy(originalFile.path);
        if (originalStats != null) {
          await setFileStats(originalFile, originalStats);
        }
      }
    } finally {
      cacheFile.tryDeleting();
    }

    return canSafelyMoveBack;
  }

  Future<bool> setFileStats(File file, FileStat stats) async {
    try {
      await file.setLastAccessed(stats.accessed);
      await file.setLastModified(stats.modified);
      return true;
    } catch (e) {
      printy(e, isError: true);
      return false;
    }
  }

  /// written only when smaller, [outputPath] can be [path].
  Future<bool> _compressImage({
    required String path,
    required String outputPath,
    required _ImageKind kind,
    required bool keepOriginalFileStats,
    required int percentage,
  }) async {
    assert(percentage >= 0 && percentage <= 100);

    final toQSC = (percentage / 3.2).round();
    final encodingArgs = switch (kind) {
      _ImageKind.opaque => ['-qscale:v', '$toQSC'],
      _ImageKind.transparent => const ['-compression_level', '9', '-pred', 'mixed'],
    };

    final tempFile = FileParts.join(AppDirs.APP_CACHE, '.compress_${path.hashCode}.${kind.outputExtension}');
    try {
      final originalStats = await File(path).stat();
      final didSuccess = await _executer.ffmpegExecute(['-i', path, '-frames:v', '1', ...encodingArgs, '-y', tempFile.path]);
      if (!didSuccess) return false;

      final compressedSize = await tempFile.length();
      if (compressedSize >= originalStats.size) return true;

      if (outputPath != path) {
        final outputDirectory = Directory(outputPath.getDirectoryPath);
        await outputDirectory.create(recursive: true);
      }
      final outputFile = await tempFile.copy(outputPath);
      if (keepOriginalFileStats) await setFileStats(outputFile, originalStats);
      return true;
    } catch (e) {
      printy(e, isError: true);
      return false;
    } finally {
      tempFile.tryDeleting();
    }
  }

  static bool _isAppDataDirectory(String dirPath) {
    final sep = Platform.pathSeparator;
    final dirPathWithSep = dirPath.endsWith(sep) ? dirPath : '$dirPath$sep';
    return dirPathWithSep.startsWith('${AppDirs.USER_DATA}$sep');
  }

  Future<void> compressImageDirectories({
    required Iterable<String> dirs,
    required int compressionPerc,
    required bool keepOriginalFileStats,
    bool recursive = true,
  }) async {
    final saveDirPath = AppDirs.COMPRESSED_IMAGES;
    final hasAppDirs = dirs.any(_isAppDataDirectory);
    final hasOtherDirs = dirs.any((d) => !_isAppDataDirectory(d));
    if (hasOtherDirs && !await requestManageStoragePermission(directoryToCreate: saveDirPath)) return;

    final imagesToCompress = <({String path, String outputPath, _ImageKind kind})>[];
    final usedOutputPaths = <String>{};

    for (final d in dirs) {
      final isAppDir = _isAppDataDirectory(d);
      final dirName = d.getFilename;
      final dirFiles = await Directory(d).listAllIsolate(recursive: recursive);
      for (final f in dirFiles) {
        final path = f.path;
        if (f is! File || !NamidaFileExtensionsWrapper.image.isPathValid(path)) continue;
        final kind = await _ImageKindSniffer.sniff(path);
        if (kind == null) continue;
        final outputExtension = kind.outputExtension;
        if (isAppDir) {
          if (usedOutputPaths.add(path)) imagesToCompress.add((path: path, outputPath: path, kind: kind));
          continue;
        }
        final relativePath = p.relative(path, from: d);
        final relativePathWOExt = p.withoutExtension(relativePath);
        var outputPath = FileParts.joinPath(saveDirPath, dirName, '$relativePathWOExt.$outputExtension');
        if (!usedOutputPaths.add(outputPath)) {
          // -- same name with another extension
          outputPath = FileParts.joinPath(saveDirPath, dirName, '$relativePath.$outputExtension');
          if (!usedOutputPaths.add(outputPath)) continue;
        }
        imagesToCompress.add((path: path, outputPath: outputPath, kind: kind));
      }
    }

    currentOperations[OperationType.imageCompress]!.value = OperationProgress(); // resetting

    final totalFiles = imagesToCompress.length;
    int currentProgress = 0;
    int currentFailed = 0;
    final newOutputPaths = <String>[];
    final replacedPaths = <String>[];

    for (final image in imagesToCompress) {
      final didUpdate = await _compressImage(
        path: image.path,
        outputPath: image.outputPath,
        kind: image.kind,
        percentage: compressionPerc,
        keepOriginalFileStats: keepOriginalFileStats,
      );
      if (!didUpdate) {
        currentFailed++;
      } else if (image.outputPath != image.path) {
        newOutputPaths.add(image.outputPath);
      } else {
        replacedPaths.add(image.path);
      }
      currentProgress++;
      currentOperations[OperationType.imageCompress]!.value = OperationProgress(
        totalFiles: totalFiles,
        progress: currentProgress,
        currentFilePath: image.path,
        totalFailed: currentFailed,
      );
    }
    currentOperations[OperationType.imageCompress]!.value.currentFilePath = null;
    NamidaChannel.inst.scanMediaFilesTry(newOutputPaths);

    if (hasAppDirs) {
      Indexer.refreshArtworkFiles(replacedPaths);
      Indexer.inst.calculateAllImageSizesInStorage();
    }
  }

  Future<void> fixYTDLPBigThumbnailSize({required List<String> directoriesPaths, bool recursive = true}) async {
    if (!await requestManageStoragePermission()) return;

    final allFiles = <FileSystemEntity>[];
    int remainingDirsLength = directoriesPaths.length;
    final completer = Completer<void>();
    for (var e in directoriesPaths) {
      Directory(e).listAllIsolate(recursive: recursive).then(
        (value) {
          allFiles.addAll(value);
          remainingDirsLength--;
          if (remainingDirsLength == 0) completer.complete();
        },
      );
    }
    await completer.future;
    final totalFilesLength = allFiles.length;

    int currentProgress = 0;
    int currentFailed = 0;

    currentOperations[OperationType.ytdlpThumbnailFix]!.value = OperationProgress(); // resetting

    final tracksWithNewArtwork = <Track, TrackExtended>{};
    for (final filee in allFiles) {
      currentProgress++;
      if (filee is File) {
        final tr =
            Indexer.inst.allTracksMappedByPath[filee.path] ??
            await Indexer.inst.getTrackInfo(
              trackPath: filee.path,
              onMinDurTrigger: () => null,
              onMinSizeTrigger: () => null,
              isNetwork: false,
            );
        if (tr == null) continue;
        final videoId = tr.youtubeID;
        if (videoId.isEmpty) continue;

        final tempDirectoryPath = Directory.systemTemp.path;
        final tempFilePath = FileParts.joinPath(tempDirectoryPath, '$videoId.png');
        final thumbnail = await YoutubeInfoController.utils.getVideoThumbnailOrSquareCover(videoId, tempFilePath: tempFilePath, allowVideoFrame: false);
        final thumbnailFile = thumbnail?.file;
        final isTempThumbnail = thumbnail?.isTemp ?? false;

        if (thumbnailFile == null) {
          currentFailed++;
        } else {
          final didUpdate = await editAudioThumbnail(
            audioPath: filee.path,
            thumbnailPath: thumbnailFile.path,
          );
          if (!didUpdate) {
            currentFailed++;
          } else {
            final newTrExt = tr.hasNoEmbeddedArtwork ? tr.copyWith(hasNoEmbeddedArtwork: false, generatePathHash: false) : tr;
            await thumbnailFile.copy(newTrExt.pathToImage);
            tracksWithNewArtwork[tr.asTrack()] = newTrExt;
          }

          if (isTempThumbnail) {
            thumbnailFile.tryDeleting();
          }
        }

        currentOperations[OperationType.ytdlpThumbnailFix]!.value = OperationProgress(
          totalFiles: totalFilesLength,
          progress: currentProgress,
          currentFilePath: filee.path,
          totalFailed: currentFailed,
        );
      }
    }
    currentOperations[OperationType.ytdlpThumbnailFix]!.value.currentFilePath = null;

    if (tracksWithNewArtwork.isNotEmpty) {
      final editedPaths = tracksWithNewArtwork.keys.map((e) => e.path).toFixedList();
      NamidaChannel.inst.scanMediaFilesTry(editedPaths);
      await Indexer.inst.updateTrackMetadata(tracksMap: tracksWithNewArtwork);
    }
  }

  /// * Extracts thumbnail from a given video, usually this tries to get embed thumbnail,
  ///   if failed then it will extract a frame at a given duration.
  /// * [quality] & [atDuration] will not be used in case an embed thumbnail was found
  /// * [quality] ranges on a scale of 1-31, where 1 is the best & 31 is the worst.
  /// * if [atDuration] is not specified, it will try to calculate based on video duration
  ///   (typically thumbnail at duration of 10% of the original duration),
  ///   if failed then a thumbnail at Duration.zero will be extracted.
  Future<bool> extractVideoThumbnail({
    required String videoPath,
    required String thumbnailSavePath,
    int quality = 1,
    Duration? atDuration,
  }) async {
    assert(quality >= 1 && quality <= 31, 'quality ranges only between 1 & 31');

    final didExecute = await _executer.ffmpegExecute(['-i', videoPath, '-map', '0:v', '-map', '-0:V', '-c', 'copy', '-y', thumbnailSavePath]);
    if (didExecute) return true;

    int? atMillisecond = atDuration?.inMilliseconds;
    if (atMillisecond == null) {
      final duration = await getMediaDuration(videoPath);
      if (duration != null) atMillisecond = duration.inMilliseconds;
    }

    final totalSeconds = (atMillisecond ?? 0) / 1000; // converting to decimal seconds.
    final extractFromSecond = totalSeconds * 0.1; // thumbnail at 10% of duration.
    return await _executer.ffmpegExecute(['-ss', '$extractFromSecond', '-i', videoPath, '-frames:v', '1', '-q:v', '$quality', '-y', thumbnailSavePath]);
  }

  Future<Duration?> getMediaDuration(String path) async {
    final output = await _executer.ffprobeExecute(['-show_entries', 'format=duration', '-of', 'default=noprint_wrappers=1:nokey=1', path]);
    final duration = output == null ? null : double.tryParse(output);
    return duration == null ? null : Duration(microseconds: (duration * 1000 * 1000).floor());
  }

  // Future<List<String>> getTrackAndDiscField(String path) async {
  //   await _ffprobeExecute('-v quiet -loglevel error -show_entries format_tags=track,disc -of default=noprint_wrappers=1:nokey=1 "$path"');
  //   final output = await _ffmpegConfig.getLastCommandOutput();
  //   return output.split('\n');
  // }

  Future<bool> mergeAudioAndVideo({
    required String videoPath,
    required String audioPath,
    required String outputPath,
    bool override = true,
  }) async {
    return await _executer.ffmpegExecute([
      '-i',
      videoPath,
      '-i',
      audioPath,
      '-map',
      '0:V:0', // uppercase V to skip cover arts, they are video streams too
      '-map',
      '1:a:0', // map to ensure audio only is merged (in case file extension was mp4 etc)
      '-c',
      'copy',
      if (override) '-y',
      outputPath,
    ], noTimeout: true);
  }

  /// Cuts [sortedCutRangesMS] out of [path] & stitches the remaining parts back together, without re-encoding.
  /// Cuts are keyframe aligned, so a video part can start slightly before its requested point.
  ///
  /// [sortedCutRangesMS] must be sorted & non-overlapping. [cutStartPaddingMS] delays every cut, to keep
  /// some room before it for containers whose last packets before a non keyframe boundary go unplayed.
  ///
  /// Attached cover arts are dropped, the caller is responsible for re-writing them.
  Future<bool> removeSegments({
    required String path,
    required List<(int, int)> sortedCutRangesMS,
    int cutStartPaddingMS = 0,
  }) async {
    final totalDuration = await getMediaDuration(path);
    if (totalDuration == null) return false;

    final totalDurationMS = totalDuration.inMilliseconds;
    final keepRanges = _buildKeepRanges(sortedCutRangesMS, totalDurationMS, cutStartPaddingMS);
    if (keepRanges.isEmpty) return false; // nothing would be left, the file is kept as is
    if (keepRanges.length == 1 && keepRanges.first.$1 <= 0 && keepRanges.first.$2 >= totalDurationMS) return false;

    String ext = 'mp4';
    try {
      ext = path.getExtension;
    } catch (_) {}

    // -- kept next to the target so the finished file is a rename away instead of a full cross volume copy
    final workingDirPath = FileParts.joinPath(path.getDirectoryPath, '.tempcut_${path.hashCode}');
    final workingDir = Directory(workingDirPath);

    try {
      await workingDir.create(recursive: true);

      final partsPaths = <String>[];
      for (int i = 0; i < keepRanges.length; i++) {
        final range = keepRanges[i];
        final partPath = FileParts.joinPath(workingDirPath, 'part_$i.$ext');
        final didExtract = await extractRange(
          path: path,
          startMS: range.$1,
          endMS: range.$2,
          outputPath: partPath,
        );
        if (!didExtract) return false;
        partsPaths.add(partPath);
      }

      if (partsPaths.length == 1) {
        return await _moveResultBack(File(partsPaths.first), path);
      }

      final listFile = FileParts.join(workingDirPath, 'parts.txt');
      final partsList = partsPaths.map((p) => "file '${p.replaceAll('\\', '/').replaceAll("'", r"'\''")}'").join('\n');
      await listFile.writeAsString(partsList);

      final outputPath = FileParts.joinPath(workingDirPath, 'output.$ext');
      final didConcat = await _executer.ffmpegExecute([
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        listFile.path,
        '-map',
        '0',
        '-c',
        'copy',
        '-y',
        outputPath,
      ], noTimeout: true);

      if (!didConcat) return false;
      return await _moveResultBack(File(outputPath), path);
    } catch (_) {
      return false;
    } finally {
      workingDir.delete(recursive: true).ignoreError();
    }
  }

  /// Copies `[startMS, endMS]` of [path] into [outputPath] without re-encoding.
  /// The start snaps back to the closest keyframe, so a part can begin slightly early but never ends late.
  ///
  /// Attached cover arts are dropped, the caller is responsible for re-writing them.
  Future<bool> extractRange({
    required String path,
    required int startMS,
    required int endMS,
    required String outputPath,
  }) async {
    return await _executer.ffmpegExecute([
      // -- both as input options, so [-to] stays absolute on the source timeline & no wanted content is lost
      '-ss',
      '${startMS / 1000}',
      '-to',
      '${endMS / 1000}',
      '-i',
      path,
      '-map',
      '0:V?', // uppercase V to skip cover arts, they would break concat demuxing
      '-map',
      '0:a?',
      '-c',
      'copy',
      '-avoid_negative_ts',
      'make_zero',
      '-y',
      outputPath,
    ], noTimeout: true);
  }

  static Future<bool> _moveResultBack(File resultFile, String targetPath) async {
    final resultSize = await resultFile.fileSize();
    if (resultSize == null || resultSize <= 0) return false;
    final moved = await resultFile.move(targetPath);
    return moved != null;
  }

  static List<(int, int)> _buildKeepRanges(List<(int, int)> sortedCutRangesMS, int totalDurationMS, int cutStartPaddingMS) {
    const minimumKeepDurationMS = 100;
    final keepRanges = <(int, int)>[];
    int cursorMS = 0;
    for (final cut in sortedCutRangesMS) {
      final endMS = cut.$2.withMaximum(totalDurationMS);
      if (endMS <= cursorMS) continue;
      final startMS = (cut.$1 + cutStartPaddingMS).withMaximum(endMS).withMinimum(cursorMS);
      if (startMS - cursorMS >= minimumKeepDurationMS) keepRanges.add((cursorMS, startMS));
      cursorMS = endMS;
    }
    if (totalDurationMS - cursorMS >= minimumKeepDurationMS) keepRanges.add((cursorMS, totalDurationMS));
    return keepRanges;
  }

  Future<bool> convertToWav({
    required String audioPath,
    required String outputPath,
  }) async {
    return await _executer.ffmpegExecute(
      ['-i', audioPath, '-f', 'wav', outputPath],
    );
  }

  /// First field is track/disc number, can be 0 or more.
  ///
  /// Second is track/disc total, can exist or can be null.
  ///
  /// Returns null if splitting failed or [discOrTrack] == null.
  // (String, String?)? _trackAndDiscSplitter(String? discOrTrack) {
  //   if (discOrTrack != null) {
  //     final discNT = discOrTrack.split('/');
  //     if (discNT.length == 2) {
  //       // -- track/disc total exist
  //       final discN = discNT.first; // might be 0 or more
  //       final discT = discNT.last; // always more than 0
  //       return (discN, discT);
  //     } else if (discNT.length == 1) {
  //       // -- only track/disc number is provided
  //       final discN = discNT.first;
  //       return (discN, null);
  //     }
  //   }
  //   return null;
  // }
}

// by claude
class _ImageKindSniffer {
  static const _kPngSignature = '\x89PNG\r\n\x1a\n';
  static const _kHeadLength = 30;
  static const _kPngColorTypeOffset = 25;
  static const _kPngColorTypeGrayAlpha = 4;
  static const _kPngColorTypeRgba = 6;
  static const _kPngChunkHeaderLength = 8;
  static const _kPngChunkCrcLength = 4;
  static const _kWebpChunkTypeOffset = 12;
  static const _kWebpChunkDataOffset = 20;
  static const _kWebpAnimationFlag = 0x02;
  static const _kWebpAlphaFlag = 0x10;
  static const _kWebpLosslessAlphaBit = 28;

  /// by content, cached images are named `.png` whatever they hold. null for animated ones, gifs included.
  static Future<_ImageKind?> sniff(String path) async {
    RandomAccessFile? file;
    try {
      file = await File(path).open();
      final head = await file.read(_kHeadLength);
      final signature = String.fromCharCodes(head, 0, 8);
      if (signature == _kPngSignature) return await _sniffPng(file, head);
      if (signature.startsWith('GIF8')) return null;
      if (signature.startsWith('RIFF')) return _sniffWebp(head);
      return _ImageKind.opaque;
    } catch (_) {
      return _ImageKind.opaque; // -- unreadable files are reported by ffmpeg
    } finally {
      await file?.close();
    }
  }

  /// `acTL` and `tRNS` both come before the first `IDAT`.
  static Future<_ImageKind?> _sniffPng(RandomAccessFile file, Uint8List head) async {
    final colorType = head[_kPngColorTypeOffset];
    bool isTransparent = colorType == _kPngColorTypeGrayAlpha || colorType == _kPngColorTypeRgba;
    int position = _kPngSignature.length;
    while (true) {
      await file.setPosition(position);
      final chunkHeader = await file.read(_kPngChunkHeaderLength);
      if (chunkHeader.length < _kPngChunkHeaderLength) break;
      final chunkType = String.fromCharCodes(chunkHeader, 4, _kPngChunkHeaderLength);
      if (chunkType == 'acTL') return null;
      if (chunkType == 'IDAT') break;
      if (chunkType == 'tRNS') isTransparent = true;
      final chunkDataLength = ByteData.sublistView(chunkHeader).getUint32(0);
      position += _kPngChunkHeaderLength + chunkDataLength + _kPngChunkCrcLength;
    }
    return isTransparent ? _ImageKind.transparent : _ImageKind.opaque;
  }

  static _ImageKind? _sniffWebp(Uint8List head) {
    final chunkType = String.fromCharCodes(head, _kWebpChunkTypeOffset, _kWebpChunkTypeOffset + 4);
    if (chunkType == 'VP8X') {
      final flags = head[_kWebpChunkDataOffset];
      final isAnimated = flags & _kWebpAnimationFlag != 0;
      if (isAnimated) return null;
      final hasAlpha = flags & _kWebpAlphaFlag != 0;
      return hasAlpha ? _ImageKind.transparent : _ImageKind.opaque;
    }
    if (chunkType == 'VP8L') {
      final bits = ByteData.sublistView(head).getUint32(_kWebpChunkDataOffset + 1, Endian.little); // -- after the 0x2f signature
      final hasAlpha = (bits >> _kWebpLosslessAlphaBit) & 1 == 1;
      return hasAlpha ? _ImageKind.transparent : _ImageKind.opaque;
    }
    return _ImageKind.opaque;
  }
}

enum FFMPEGTagField {
  title('title'),
  artist('artist'),
  album('album'),
  albumArtist('album_artist'),
  composer('composer'),
  synopsis('synopsis'),
  description('description'),
  genre('genre'),
  style('STYLE'),
  year('date'),
  trackNumber('track'),
  discNumber('disc'),
  trackTotal('TRACKTOTAL'),
  discTotal('DISCTOTAL'),
  comment('comment'),
  lyrics('lyrics'),
  remixer('REMIXER'),
  lyricist('LYRICIST'),
  language('LANGUAGE'),
  recordLabel('LABEL'),
  releaseType('RELEASETYPE'),
  country('Country'),

  // -- NOT WORKING
  mood('mood'),
  rating('rating'),
  tags('tags'),
  // ---------

  titleSort('titlesort'),
  artistSort('artistsort'),
  albumSort('albumsort'),
  albumArtistSort('albumartistsort'),
  composerSort('composersort'),
  ;

  final String tagKey;
  const FFMPEGTagField(this.tagKey);

  @override
  String toString() {
    return tagKey;
  }

  static String? _fieldToValue(FFMPEGTagField f, FTags newTags) {
    return switch (f) {
      FFMPEGTagField.title => newTags.title,
      FFMPEGTagField.artist => newTags.artist,
      FFMPEGTagField.album => newTags.album,
      FFMPEGTagField.albumArtist => newTags.albumArtist,
      FFMPEGTagField.composer => newTags.composer,
      FFMPEGTagField.genre => newTags.genre,
      FFMPEGTagField.style => newTags.style,
      FFMPEGTagField.year => newTags.year,
      FFMPEGTagField.trackNumber => newTags.trackNumber,
      FFMPEGTagField.discNumber => newTags.discNumber,
      FFMPEGTagField.trackTotal => newTags.trackTotal,
      FFMPEGTagField.discTotal => newTags.discTotal,
      FFMPEGTagField.comment => newTags.comment,
      FFMPEGTagField.description => newTags.description,
      FFMPEGTagField.synopsis => newTags.synopsis,
      FFMPEGTagField.lyrics => newTags.lyrics,
      FFMPEGTagField.remixer => newTags.remixer,
      FFMPEGTagField.lyricist => newTags.lyricist,
      FFMPEGTagField.language => newTags.language,
      FFMPEGTagField.recordLabel => newTags.recordLabel,
      FFMPEGTagField.releaseType => newTags.releaseType,
      FFMPEGTagField.country => newTags.country,

      // -- TESTED NOT WORKING. disabling to prevent unwanted fields corruption etc.
      FFMPEGTagField.mood => null,
      FFMPEGTagField.tags => null,
      FFMPEGTagField.rating => _ratingToText(newTags.ratingPercentage),
      // ----------
      FFMPEGTagField.titleSort => newTags.sortInfo?.title,
      FFMPEGTagField.artistSort => newTags.sortInfo?.artist,
      FFMPEGTagField.albumSort => newTags.sortInfo?.album,
      FFMPEGTagField.albumArtistSort => newTags.sortInfo?.albumArtist,
      FFMPEGTagField.composerSort => newTags.sortInfo?.composer,
    };
  }

  static String? _ratingToText(double? ratingPercentage) {
    if (ratingPercentage == null) return null;
    final percent = TagRating.percentOf(ratingPercentage);
    return TagRating.toDefaultFieldText(percent);
  }

  static Map<String, String?> createTagsMapfromFTag(FTags newTags) {
    return {for (final f in FFMPEGTagField.values) f.tagKey: ?_fieldToValue(f, newTags), ...?newTags.extraTags};
  }
}

class OperationProgress {
  final int totalFiles;
  final int progress;
  String? currentFilePath;
  final int totalFailed;

  OperationProgress({
    this.totalFiles = 0,
    this.progress = 0,
    this.currentFilePath,
    this.totalFailed = 0,
  });
}

enum OperationType {
  imageCompress,
  ytdlpThumbnailFix,
}

enum _ImageKind {
  opaque(outputExtension: 'jpg'),
  transparent(outputExtension: 'png'),
  ;

  final String outputExtension;
  const _ImageKind({required this.outputExtension});
}

// by claude
class _OggPicture {
  static const kFrontCoverType = 3;

  /// the name ffmpeg gives each picture type, in type order.
  static const _kTypeNames = [
    'Other', "32x32 pixels 'file icon'", 'Other file icon', 'Cover (front)', 'Cover (back)', 'Leaflet page', //
    'Media (e.g. label side of CD)', 'Lead artist/lead performer/soloist', 'Artist/performer', 'Conductor', //
    'Band/Orchestra', 'Composer', 'Lyricist/text writer', 'Recording Location', 'During recording', //
    'During performance', 'Movie/video screen capture', 'A bright coloured fish', 'Illustration', //
    'Band/artist logotype', 'Publisher/Studio logotype', //
  ];
  static const _kBlockHeaderLength = 32;
  static const _kUnknownColorDepth = 0;
  static const _kNotIndexedColorsCount = 0;

  final int type;
  final String mime;
  final String description;
  final int width;
  final int height;
  final Uint8List data;

  const _OggPicture({
    required this.type,
    required this.mime,
    required this.description,
    required this.width,
    required this.height,
    required this.data,
  });

  /// `-metadata` holds one value per key, so only one picture is kept, the front cover when there is one.
  static MIStream? pickCoverStream(List<MIStream>? streams) {
    if (streams == null) return null;
    final frontCoverName = _kTypeNames[kFrontCoverType];
    MIStream? coverStream;
    for (final stream in streams) {
      if (!stream.isCoverArt) continue;
      if (stream.tags?.comment == frontCoverName) return stream;
      coverStream ??= stream;
    }
    return coverStream;
  }

  static int typeOfName(String? name) {
    if (name == null) return kFrontCoverType;
    final type = _kTypeNames.indexOf(name);
    return type == -1 ? kFrontCoverType : type;
  }

  static String? mimeOfCodec(String? codecName) => switch (codecName) {
    'mjpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    _ => null,
  };

  /// a flac picture block, the way ogg stores pictures.
  String toMetadataTag() {
    final mimeBytes = utf8.encode(mime);
    final descriptionBytes = utf8.encode(description);
    final block = Uint8List(_kBlockHeaderLength + mimeBytes.length + descriptionBytes.length + data.length);
    final blockData = ByteData.sublistView(block);
    int offset = 0;

    void addUint32(int value) {
      blockData.setUint32(offset, value);
      offset += 4;
    }

    void addBytes(List<int> bytes) {
      block.setAll(offset, bytes);
      offset += bytes.length;
    }

    addUint32(type);
    addUint32(mimeBytes.length);
    addBytes(mimeBytes);
    addUint32(descriptionBytes.length);
    addBytes(descriptionBytes);
    addUint32(width);
    addUint32(height);
    addUint32(_kUnknownColorDepth);
    addUint32(_kNotIndexedColorsCount);
    addUint32(data.length);
    addBytes(data);
    return 'METADATA_BLOCK_PICTURE=${base64Encode(block)}';
  }
}
