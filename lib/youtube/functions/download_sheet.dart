import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:youtipie/class/stream_info_item/stream_info_item.dart';
import 'package:youtipie/class/streams/audio_stream.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/streams/video_stream_info.dart';
import 'package:youtipie/class/streams/video_streams_result.dart';
import 'package:youtipie/class/youtipie_feed/playlist_basic_info.dart';
import 'package:youtipie/core/extensions.dart' hide ListUtils;

import 'package:namida/class/file_parts.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/platform/permission_manager/permission_manager.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/youtube/class/download_task_base.dart';
import 'package:namida/youtube/class/youtube_item_download_config.dart';
import 'package:namida/youtube/controller/youtube_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/functions/video_download_options.dart';
import 'package:namida/youtube/pages/yt_playlist_download_subpage.dart';
import 'package:namida/youtube/widgets/yt_shimmer.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

/// [onConfirmButtonTap] should return wether to pop sheet or not.
Future<void> showDownloadVideoBottomSheet({
  BuildContext? ctx,
  required String videoId,
  Color? colorScheme,
  String confirmButtonText = '',
  bool Function(String groupName, YoutubeItemDownloadConfig config)? onConfirmButtonTap,
  bool showFolderPicker = true,
  YoutubeItemDownloadConfig? initialItemConfig,
  PlaylistBasicInfo? playlistInfo,
  required String? playlistId,
  required int? originalIndex,
  required int? totalLength,
  required StreamInfoItem? streamInfoItem,
  String? initialGroupName,
  YoutubeDownloadChapter? chapter,
}) async {
  colorScheme ??= NamidaNavigator.inst.inheritedColor;

  originalIndex ??= initialItemConfig?.originalIndex;
  totalLength ??= initialItemConfig?.totalLength;
  streamInfoItem ??= initialItemConfig?.streamInfoItem;
  playlistId ??= initialItemConfig?.playlistId;
  playlistInfo ??= initialItemConfig?.playlistInfo;
  final canEditFileOptions = initialItemConfig == null;
  final downloadChapter = chapter ?? initialItemConfig?.chapter;
  final chapterSuffix = downloadChapter == null ? '' : ' - ${downloadChapter.title}';

  final showAudioWebm = settings.youtube.preferOpusFormat.value.obs;
  final showVideoWebm = settings.youtube.allowExperimentalCodecs.value.obs;
  final isLoadingInfoRx = Rx<bool>(true);
  final isLoadingStreamsRx = Rx<bool>(true);
  final streamResultRx = Rxn<VideoStreamsResult>();
  final selectedAudioOnlyStream = Rxn<AudioStream>();
  final selectedVideoOnlyStream = Rxn<VideoStream>();
  final videoInfo = Rxn<VideoStreamInfo>();
  final videoOutputFilenameController = TextEditingController();
  final videoThumbnail = Rxn<File>();
  DateTime? videoDateTime;

  final existingFileSize = Rxn<int>();

  String groupName = initialGroupName ?? '';

  final sponsorSegmentsCategories = Rxn<List<String>>(initialItemConfig?.sponsorSegmentsCategories);

  final tagsMap = <String, String?>{};
  void updateTagsMap(Map<String, String?> map) {
    for (final e in map.entries) {
      tagsMap[e.key] = e.value;
    }
  }

  final defaultInitialTags = YTUtils.getDefaultTagsFieldsBuilders(initialItemConfig?.autoExtractTitleAndArtist ?? settings.youtube.autoExtractVideoTagsFromInfo.value);
  updateTagsMap(defaultInitialTags.map((key, value) => MapEntry(key.tagKey, value)));
  updateTagsMap(settings.youtube.initialDefaultMetadataTags.value);

  bool videoOutputFilenameWasUserEdited = false;
  Timer? filenameDebounce;
  String? lastFilename;
  int checkId = 0;
  bool closed = false;

  void checkOutputFile() {
    if (closed) return;
    final id = ++checkId;
    existingFileSize.value = null;
    filenameDebounce?.cancel();
    filenameDebounce = Timer(const Duration(milliseconds: 150), () async {
      final video = selectedVideoOnlyStream.value;
      final audio = selectedAudioOnlyStream.value;
      if (video == null && audio == null) return;
      final filename = videoOutputFilenameController.text;
      final builder = YoutubeController.filenameBuilder;
      final decoded = builder.rebuildFilenameWithDecodedParams(
        filename,
        videoId,
        videoInfo.value,
        null,
        streamInfoItem,
        playlistInfo,
        video,
        audio,
        originalIndex,
        totalLength,
      );
      final directory = FileParts.joinPath(AppDirs.YOUTUBE_DOWNLOADS, groupName);
      final extension = YoutubeController.getOutputContainer(video, audio) ?? 'm4a';
      final name = YoutubeController.outputFilename(decoded == null || decoded.isEmpty ? filename : decoded, extension, directory);
      final path = FileParts.joinPath(directory, name);
      final stat = await FileStat.stat(path);
      if (id == checkId && stat.type == FileSystemEntityType.file) existingFileSize.value = stat.size;
    });
  }

  videoOutputFilenameController.addListener(() {
    final text = videoOutputFilenameController.text;
    if (lastFilename == text) return;
    lastFilename = text;
    checkOutputFile();
  });
  selectedAudioOnlyStream.addListener(checkOutputFile);
  selectedVideoOnlyStream.addListener(checkOutputFile);
  void updatefilenameOutput({String customName = ''}) async {
    if (videoOutputFilenameWasUserEdited) return;

    if (customName != '') {
      videoOutputFilenameController.text = customName;
      return;
    }

    final filenameBuilderInSetting = settings.youtube.downloadFilenameBuilder.value;
    if (filenameBuilderInSetting.isNotEmpty) {
      final streamInfo = await YoutubeInfoController.utils.buildOrUseVideoStreamInfo(videoId, streamResultRx.value);
      if (closed || videoOutputFilenameWasUserEdited) return;
      final finalFilenameTempRebuilt = YoutubeController.filenameBuilder.rebuildFilenameWithDecodedParams(
        filenameBuilderInSetting,
        videoId,
        streamInfo,
        null,
        streamInfoItem,
        playlistInfo,
        selectedVideoOnlyStream.value,
        selectedAudioOnlyStream.value,
        originalIndex,
        totalLength,
      );
      if (finalFilenameTempRebuilt != null && finalFilenameTempRebuilt.isNotEmpty) {
        videoOutputFilenameController.text = '$finalFilenameTempRebuilt$chapterSuffix';
        return;
      }
    }

    final videoTitle = '${videoInfo.value?.title ?? videoId}$chapterSuffix';
    if (selectedAudioOnlyStream.value == null && selectedVideoOnlyStream.value == null) {
      videoOutputFilenameController.text = videoTitle;
    } else {
      final audioOnly = selectedAudioOnlyStream.value != null && selectedVideoOnlyStream.value == null;
      if (audioOnly) {
        final filenameRealAudio = videoTitle;
        videoOutputFilenameController.text = filenameRealAudio;
      } else {
        final ql = selectedVideoOnlyStream.value?.qualityLabel;
        final filenameRealVideo = ql == null ? videoTitle : "${videoTitle}_$ql";
        videoOutputFilenameController.text = filenameRealVideo;
      }
    }
  }

  if (initialItemConfig != null) {
    // -- yeah filename can stay encoded, but thats good as to not make confusion with other playlist items
    updatefilenameOutput(customName: initialItemConfig.filename.filename);
    updateTagsMap(initialItemConfig.ffmpegTags);
    videoOutputFilenameWasUserEdited = true;
  } else {
    final filenameBuilderInSetting = settings.youtube.downloadFilenameBuilder.value;
    updatefilenameOutput(customName: filenameBuilderInSetting.isEmpty ? '' : '$filenameBuilderInSetting$chapterSuffix');
  }

  void onVideoSelectionChanged() {
    if (initialItemConfig != null) return;
    if (selectedVideoOnlyStream.value == null) {
      if (!settings.downloadAudioOnly.value) settings.downloadAudioOnly.save(true);
    } else {
      if (settings.downloadAudioOnly.value) settings.downloadAudioOnly.save(false);
    }
  }

  YoutubeItemDownloadConfig buildItemConfig(DownloadTaskGroupName group) {
    final filenameText = videoOutputFilenameController.text;
    final filename = initialItemConfig?.filename.copyWithNewName(filenameText) ?? DownloadTaskFilename.create(initialFilename: filenameText);
    final videoStream = selectedVideoOnlyStream.value;
    final audioStream = selectedAudioOnlyStream.value;
    final bool? addAudioToLocalLibrary;
    final bool? autoExtractTitleAndArtist;
    final bool? keepCachedVersionsIfDownloaded;
    final bool? downloadFilesWriteUploadDate;
    final bool? deleteOldFile;
    final bool? removeSponsorSegments;
    final bool? splitByChapters;
    if (initialItemConfig != null) {
      addAudioToLocalLibrary = initialItemConfig.addAudioToLocalLibrary;
      autoExtractTitleAndArtist = initialItemConfig.autoExtractTitleAndArtist;
      keepCachedVersionsIfDownloaded = initialItemConfig.keepCachedVersionsIfDownloaded;
      downloadFilesWriteUploadDate = initialItemConfig.downloadFilesWriteUploadDate;
      deleteOldFile = initialItemConfig.deleteOldFile;
      removeSponsorSegments = initialItemConfig.removeSponsorSegments;
      splitByChapters = initialItemConfig.splitByChapters;
    } else {
      addAudioToLocalLibrary = settings.downloadAddAudioToLocalLibrary.value;
      autoExtractTitleAndArtist = settings.youtube.autoExtractVideoTagsFromInfo.value;
      keepCachedVersionsIfDownloaded = settings.downloadFilesKeepCachedVersions.value;
      downloadFilesWriteUploadDate = settings.downloadFilesWriteUploadDate.value;
      deleteOldFile = settings.downloadOverrideOldFiles.value;
      removeSponsorSegments = settings.youtube.sponsorBlockSettings.value.removeSegmentsFromDownloads;
      splitByChapters = downloadChapter == null && settings.youtube.splitDownloadsByChapters.value;
    }
    return YoutubeItemDownloadConfig(
      originalIndex: originalIndex,
      totalLength: totalLength,
      playlistId: playlistId,
      playlistInfo: playlistInfo,
      id: DownloadTaskVideoId(videoId: videoId),
      groupName: group,
      filename: filename,
      ffmpegTags: tagsMap,
      fileDate: videoDateTime,
      videoStream: videoStream,
      audioStream: audioStream,
      streamInfoItem: streamInfoItem,
      prefferedVideoQualityID: videoStream?.itag.toString(),
      prefferedAudioQualityID: audioStream?.itag.toString(),
      fetchMissingAudio: audioStream != null,
      fetchMissingVideo: videoStream != null,
      addedAt: initialItemConfig?.addedAt,
      addAudioToLocalLibrary: addAudioToLocalLibrary,
      autoExtractTitleAndArtist: autoExtractTitleAndArtist,
      keepCachedVersionsIfDownloaded: keepCachedVersionsIfDownloaded,
      downloadFilesWriteUploadDate: downloadFilesWriteUploadDate,
      deleteOldFile: deleteOldFile,
      removeSponsorSegments: removeSponsorSegments,
      splitByChapters: splitByChapters,
      chapter: downloadChapter,
      sponsorSegmentsCategories: sponsorSegmentsCategories.value,
      localPlaylistName: initialItemConfig?.localPlaylistName,
      cacheOnly: false,
    );
  }

  void onStreamsObtained(VideoStreamsResult? streams) async {
    if (closed) return;
    streamResultRx.value = streams;
    isLoadingStreamsRx.value = false;
    isLoadingInfoRx.value = false;

    final sInfo = streams?.info;
    if (sInfo != null) videoInfo.value = sInfo;

    if (initialItemConfig?.wantsAudio ?? true) {
      final audioStreams = streamResultRx.value?.audioStreams;
      // -- keeping the already chosen stream (language included) if this was opened for an existing config
      selectedAudioOnlyStream.value =
          YoutubeController.matchAudioStreamOrSimilar(audioStreams, initialItemConfig?.audioStream, prefferedItag: initialItemConfig?.prefferedAudioQualityID) ??
          YoutubeController.getPreferredAudioStream(audioStreams) ??
          audioStreams?.firstOrNull;
      if (selectedAudioOnlyStream.value?.isWebm == true) showAudioWebm.value = true;
    }

    final audioOnlyDefault = settings.downloadAudioOnly.value;
    final includeVideo = initialItemConfig?.wantsVideo(audioOnlyDefault: audioOnlyDefault) ?? !audioOnlyDefault;
    if (includeVideo) {
      final videoStreams = streams?.videoStreams;
      selectedVideoOnlyStream.value = YoutubeController.matchVideoStreamOrSimilar(
        videoStreams,
        initialItemConfig?.videoStream,
        prefferedItag: initialItemConfig?.prefferedVideoQualityID,
      );
      if (selectedVideoOnlyStream.value == null) {
        final preferred =
            await videoStreams?.firstWhereEffAsync(
              (e) async {
                final cached = await e.getCachedFile(videoId);
                if (cached != null) return true;
                final strQualityLabel = e.qualityLabel.videoLabelToSettingLabel();
                return !e.isWebm && settings.youtubeVideoQualities.value.contains(strQualityLabel);
              },
            ) ??
            videoStreams?.firstWhereEff((e) => !e.isWebm);
        if (closed) return;
        selectedVideoOnlyStream.value = preferred;
      }
      if (selectedVideoOnlyStream.value?.isWebm == true) showVideoWebm.value = true;
    }

    onVideoSelectionChanged();
    updatefilenameOutput();
    videoDateTime = videoInfo.value?.publishDate.accurateDate ?? videoInfo.value?.uploadDate.accurateDate ?? streamInfoItem?.publishedAt.accurateDate;

    if (initialItemConfig == null ||
        initialItemConfig.ffmpegTags.isEmpty ||
        initialItemConfig.ffmpegTags.values.any((element) => element != null && YoutubeController.filenameBuilder.paramRegex.hasMatch(element))) {
      YTUtils.getMetadataInitialMap(
        videoId,
        streamInfoItem,
        null,
        null,
        streamResultRx.value,
        playlistInfo,
        playlistId,
        originalIndex,
        totalLength,
        autoExtract: initialItemConfig?.autoExtractTitleAndArtist ?? settings.youtube.autoExtractVideoTagsFromInfo.value,
        initialBuilding: initialItemConfig?.ffmpegTags,
      ).then(updateTagsMap);
    }
  }

  void onStreamsFetched(VideoStreamsResult? streams) async {
    if (streams == null || streams.audioStreams.isEmpty) {
      // -- offline or removed video, old streams still match the cached files
      final cachedStreams = await YoutubeInfoController.video.fetchVideoStreamsCache(videoId);
      if (cachedStreams != null && cachedStreams.audioStreams.isNotEmpty) streams = cachedStreams;
    }
    onStreamsObtained(streams);
  }

  final streamsInCache = await YoutubeInfoController.video.fetchVideoStreamsCache(videoId, infoOnly: false);
  if (streamsInCache != null) {
    if (streamsInCache.hasExpired() || streamsInCache.audioStreams.isEmpty) {
      YoutubeInfoController.video.fetchVideoStreams(videoId).catchError((_) => null).then(onStreamsFetched);
    } else {
      onStreamsObtained(streamsInCache);
    }
  } else {
    YoutubeInfoController.video.fetchVideoStreams(videoId).catchError((_) => null).then(onStreamsFetched);
  }

  Widget getQualityChipBase({
    double? height,
    double? width,
    NColors? bgColor,
    required Color? selectedColor,
    double verticalPadding = 8.0,
    required void Function() onTap,
    required Widget? child,
  }) {
    NColors? chipBgColor = bgColor;
    chipBgColor ??= selectedColor == null ? NColors.cardTheme : NColors.custom((c) => Color.alphaBlend(selectedColor.withOpacityExt(0.16), c.cardTheme));
    return NamidaInkWell(
      decoration: selectedColor != null
          ? BoxDecoration(
              border: Border.all(
                color: selectedColor,
              ),
            )
          : const BoxDecoration(),
      height: height,
      width: width,
      animationDurationMS: 100,
      margin: const EdgeInsets.symmetric(horizontal: 3.0, vertical: 4.0),
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      onTap: onTap,
      borderRadius: 8.0,
      bgColor: chipBgColor,
      child: child,
    );
  }

  Widget getDummyQualityChip({double width = 112.0}) {
    return getQualityChipBase(
      verticalPadding: 0.0,
      selectedColor: null,
      onTap: () {},
      width: width,
      height: 38.0,
      bgColor: NColors.surface,
      child: null,
    );
  }

  Widget getQualityButton({
    required String title,
    String subtitle = '',
    required bool cacheExists,
    required bool selected,
    double horizontalPadding = 8.0,
    double verticalPadding = 8.0,
    required void Function() onTap,
  }) {
    final selectedColor = colorScheme!;
    return getQualityChipBase(
      selectedColor: selected ? selectedColor : null,
      verticalPadding: verticalPadding,
      onTap: () {
        onTap();
        updatefilenameOutput();
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: horizontalPadding),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 196.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                NamidaText(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const NText(.medium, size: .s12),
                ),
                if (subtitle != '')
                  NamidaText(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const NText(.small, size: .s12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6.0),
          Icon(
            cacheExists ? Broken.tick_circle : Broken.import,
            size: 18.0,
          ),
          SizedBox(width: horizontalPadding),
        ],
      ),
    );
  }

  Widget getTextWidget({
    required String title,
    required String? subtitle,
    IconData? icon,
    Widget? leading,
    NText? style,
    required bool hasWebm,
    required bool webmIconEnabled,
    required void Function()? onSussyIconTap,
    required void Function() onCloseIconTap,
  }) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        children: [
          leading ?? Icon(icon),
          const SizedBox(width: 8.0),
          NamidaText(
            title,
            style: style ?? NText.medium,
          ),
          if (subtitle != null) ...[
            const SizedBox(width: 8.0),
            Expanded(
              child: NamidaText(
                '• $subtitle',
                style: style ?? NText.small,
              ),
            ),
            const SizedBox(width: 8.0),
          ] else
            const Spacer(),
          if (hasWebm)
            NamidaIconButton(
              tooltip: () => lang.showWebm,
              verticalPadding: 6.0,
              horizontalPadding: 6.0,
              iconSize: 20.0,
              icon: webmIconEnabled ? null : Broken.video_octagon,
              onPressed: onSussyIconTap,
              child: webmIconEnabled
                  ? NBuilder(
                      builder: (context, colors) => StackedIcon(
                        baseIcon: Broken.video_octagon,
                        secondaryIcon: Broken.cpu,
                        baseIconColor: NColors.fixed(colors.secondary),
                        iconSize: 20.0,
                        secondaryIconSize: 13.0,
                      ),
                    )
                  : null,
            ),
          NamidaIconButton(
            verticalPadding: 6.0,
            horizontalPadding: 6.0,
            iconSize: 20.0,
            icon: Broken.close_circle,
            onPressed: () {
              onCloseIconTap();
              updatefilenameOutput();
            },
          ),
          const SizedBox(width: 12.0),
        ],
      ),
    );
  }

  Widget getDivider() => const NamidaContainerDivider(margin: EdgeInsets.symmetric(vertical: 8.0));

  Widget getPopupItem<T>({required Iterable<T> items, required Widget Function(T item) itemBuilder}) {
    return Wrap(
      alignment: WrapAlignment.start,
      runAlignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.start,
      children: items.map((element) => itemBuilder(element)).toFixedList(),
    );
  }

  // --- i tried every single possibility, this is the only way logical.
  const verticalPadding = 18.0;
  final headerKey = GlobalKey();
  final footerKey = GlobalKey();
  final bodyHeightRx = Rxn<double>();
  void updateBodyHeight(double maxHeight) {
    final headerHeight = headerKey.calulateSize()?.height ?? 0;
    final footerHeight = footerKey.calulateSize()?.height ?? 0;
    bodyHeightRx.value = (maxHeight - headerHeight - footerHeight - verticalPadding * 2).withMinimum(128.0);
  }
  // ---------------------------

  await NamidaNavigator.inst.showSheet(
    isScrollControlled: true,
    heightPercentage: 0.7,
    builder: (context, bottomPadding, maxWidth, maxHeight) {
      WidgetsBinding.instance.addPostFrameCallback((_) => updateBodyHeight(maxHeight - bottomPadding)); // has to be always updated
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18.0),
        child: ObxO(
          rx: streamResultRx,
          builder: (context, streamResult) {
            final hasAudioWebm = streamResult?.audioStreams.firstWhereEff((e) => e.isWebm) != null;
            final hasVideoWebm = streamResult?.videoStreams.firstWhereEff((e) => e.isWebm) != null;

            return ObxO(
              rx: videoInfo,
              builder: (context, videoInfo) {
                return SizedBox(
                  height: maxHeight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: verticalPadding),
                    child: SmoothSingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.start,
                        children: [
                          Padding(
                            key: headerKey,
                            padding: const EdgeInsets.all(8.0),
                            child: ObxO(
                              rx: isLoadingInfoRx,
                              builder: (context, isLoadingInfo) {
                                final infoShimmerEnabled = streamResult == null && videoInfo == null;

                                return Row(
                                  children: [
                                    YoutubeThumbnail(
                                      type: ThumbnailType.video,
                                      key: Key(videoId),
                                      isImportantInCache: true,
                                      borderRadius: 10.0,
                                      videoId: videoId,
                                      customUrl: videoInfo?.thumbnails.pick()?.url,
                                      width: maxWidth * 0.2,
                                      height: maxWidth * 0.2 * 9 / 16,
                                      onImageReady: (imageFile) {
                                        if (imageFile != null) videoThumbnail.value = imageFile;
                                      },
                                    ),
                                    const SizedBox(width: 12.0),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          ShimmerWrapper(
                                            shimmerEnabled: isLoadingInfo,
                                            alignment: AlignmentDirectional.centerStart,
                                            child: NamidaDummyContainer(
                                              borderRadius: 6.0,
                                              width: maxWidth,
                                              height: 18.0,
                                              shimmerEnabled: infoShimmerEnabled,
                                              child: NamidaText(
                                                videoInfo?.title ?? videoId,
                                                style: NText.medium,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 2.0),
                                          ShimmerWrapper(
                                            shimmerEnabled: isLoadingInfo,
                                            alignment: AlignmentDirectional.centerStart,
                                            child: NamidaDummyContainer(
                                              borderRadius: 4.0,
                                              width: maxWidth - 24.0,
                                              height: 12.0,
                                              shimmerEnabled: infoShimmerEnabled,
                                              child: () {
                                                final date =
                                                    streamResultRx.value?.info?.uploadDate.date ?? streamResultRx.value?.info?.publishDate.date ?? videoInfo?.publishedAt.date;
                                                final dateFormatted = date?.dateFormattedOriginal;
                                                return NamidaText(
                                                  [
                                                    videoInfo?.durSeconds?.secondsLabel ?? "00:00",
                                                    ?dateFormatted,
                                                  ].join(' - '),
                                                  style: NText.small,
                                                );
                                              }(),
                                            ),
                                          ),
                                          if (downloadChapter != null) ...[
                                            const SizedBox(height: 2.0),
                                            NamidaText(
                                              '${downloadChapter.number}. ${downloadChapter.title}',
                                              style: const NText(.small, weight: FontWeight.w600),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6.0),
                                    NamidaIconButton(
                                      verticalPadding: 4.0,
                                      horizontalPadding: 8.0,
                                      icon: Broken.edit,
                                      onPressed: () {
                                        if (videoInfo == null && tagsMap.isEmpty) return;

                                        showVideoDownloadOptionsSheet(
                                          videoTitle: videoInfo?.title,
                                          videoUploader: videoInfo?.channelName,
                                          tagMaps: tagsMap,
                                        );
                                      },
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          ObxO(
                            rx: isLoadingStreamsRx,
                            builder: (context, isLoadingStreams) => ObxO(
                              rx: bodyHeightRx,
                              builder: (context, bodyHeight) => SizedBox(
                                height: bodyHeight,
                                child: SmoothSingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Obx(
                                        (context) {
                                          final webmIconEnabled = showAudioWebm.valueR;
                                          final e = selectedAudioOnlyStream.valueR;
                                          final language = e?.audioTrack?.displayNameOrLangCode;
                                          final subtitle = e == null
                                              ? null
                                              : [
                                                  ?language,
                                                  e.bitrateText(),
                                                  e.codecInfo.container,
                                                  e.sizeInBytes.fileSizeFormatted,
                                                ].join(' • ');
                                          return getTextWidget(
                                            hasWebm: hasAudioWebm,
                                            title: lang.audio,
                                            subtitle: subtitle,
                                            icon: Broken.audio_square,
                                            webmIconEnabled: webmIconEnabled,
                                            onCloseIconTap: () {
                                              selectedAudioOnlyStream.value = null;
                                            },
                                            onSussyIconTap: () {
                                              showAudioWebm.toggle();
                                              if (showAudioWebm.value == false && selectedAudioOnlyStream.value?.isWebm == true) {
                                                selectedAudioOnlyStream.value = streamResult?.audioStreams.firstOrNull;
                                              }
                                            },
                                          );
                                        },
                                      ),
                                      SizedBox(
                                        width: maxWidth,
                                        child: streamResult?.audioStreams == null
                                            ? Padding(
                                                padding: const EdgeInsets.all(8.0),
                                                child: ShimmerWrapper(
                                                  shimmerEnabled: isLoadingStreams,
                                                  child: getPopupItem(
                                                    items: List.filled(2, null),
                                                    itemBuilder: (item) => getDummyQualityChip(width: 164.0),
                                                  ),
                                                ),
                                              )
                                            : ObxO(
                                                rx: showAudioWebm,
                                                builder: (context, showAudioWebm) => getPopupItem(
                                                  items: showAudioWebm ? streamResult!.audioStreams : streamResult!.audioStreams.where((element) => !element.isWebm),
                                                  itemBuilder: (element) {
                                                    return Obx(
                                                      (context) {
                                                        final cacheFile = element.getCachedFileSync(videoId);
                                                        final language = element.audioTrack?.displayNameOrLangCode;
                                                        return getQualityButton(
                                                          selected: selectedAudioOnlyStream.valueR == element,
                                                          cacheExists: cacheFile != null,
                                                          title: language == null
                                                              ? "${element.codecInfo.codecCleaned()} • ${element.sizeInBytes.fileSizeFormatted}"
                                                              : "$language • ${element.sizeInBytes.fileSizeFormatted}",
                                                          subtitle: language == null
                                                              ? "${element.codecInfo.container} • ${element.bitrateText()}"
                                                              : "${element.codecInfo.codecCleaned()} • ${element.bitrateText()}",
                                                          onTap: () {
                                                            selectedAudioOnlyStream.value = element;
                                                          },
                                                        );
                                                      },
                                                    );
                                                  },
                                                ),
                                              ),
                                      ),
                                      getDivider(),
                                      Obx(
                                        (context) {
                                          final webmIconEnabled = showVideoWebm.valueR;
                                          final vostream = selectedVideoOnlyStream.valueR;
                                          final subtitle = vostream == null ? null : "${vostream.qualityLabel} • ${vostream.sizeInBytes.fileSizeFormatted}";
                                          return getTextWidget(
                                            hasWebm: hasVideoWebm,
                                            title: lang.video,
                                            subtitle: subtitle,
                                            icon: Broken.video_square,
                                            webmIconEnabled: webmIconEnabled,
                                            onCloseIconTap: () {
                                              selectedVideoOnlyStream.value = null;
                                              onVideoSelectionChanged();
                                            },
                                            onSussyIconTap: () {
                                              showVideoWebm.toggle();
                                              if (showVideoWebm.value == false && selectedVideoOnlyStream.value?.isWebm == true) {
                                                selectedVideoOnlyStream.value = streamResult?.videoStreams.firstOrNull;
                                                onVideoSelectionChanged();
                                              }
                                            },
                                          );
                                        },
                                      ),
                                      SizedBox(
                                        width: maxWidth,
                                        child: streamResult?.videoStreams == null
                                            ? Padding(
                                                padding: const EdgeInsets.all(8.0),
                                                child: ShimmerWrapper(
                                                  shimmerEnabled: isLoadingStreams,
                                                  child: getPopupItem(
                                                    items: List.filled(8, null),
                                                    itemBuilder: (item) => getDummyQualityChip(),
                                                  ),
                                                ),
                                              )
                                            : ObxO(
                                                rx: showVideoWebm,
                                                builder: (context, showVideoWebm) => getPopupItem(
                                                  items: showVideoWebm ? streamResult!.videoStreams : streamResult!.videoStreams.where((element) => !element.isWebm),
                                                  itemBuilder: (element) {
                                                    return Obx(
                                                      (context) {
                                                        final cacheFile = element.getCachedFileSync(videoId);

                                                        var codecIdentifier = element.codecInfo.codecIdentifierIfCustom();
                                                        var codecIdentifierText = codecIdentifier != null ? ' (${codecIdentifier.toUpperCase()})' : '';

                                                        return getQualityButton(
                                                          selected: selectedVideoOnlyStream.valueR == element,
                                                          cacheExists: cacheFile != null,
                                                          title: "${element.qualityLabel} • ${element.sizeInBytes.fileSizeFormatted}",
                                                          subtitle: "${element.codecInfo.container} • ${element.bitrateText()}$codecIdentifierText",
                                                          onTap: () {
                                                            selectedVideoOnlyStream.value = element;
                                                            onVideoSelectionChanged();
                                                          },
                                                        );
                                                      },
                                                    );
                                                  },
                                                ),
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            key: footerKey,
                            padding: EdgeInsets.only(top: 8.0, bottom: bottomPadding + verticalPadding),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Obx((context) {
                                        final videoOnly = selectedVideoOnlyStream.valueR != null && selectedAudioOnlyStream.valueR == null ? lang.videoOnly : null;
                                        final audioOnly = selectedVideoOnlyStream.valueR == null && selectedAudioOnlyStream.valueR != null ? lang.audioOnly : null;
                                        final audioAndVideo = selectedVideoOnlyStream.valueR != null && selectedAudioOnlyStream.valueR != null
                                            ? "${lang.video} + ${lang.audio}"
                                            : null;

                                        return Text.rich(
                                          TextSpan(
                                            text: "${lang.output}: ",
                                            style: NText.small.of(context),
                                            children: [
                                              TextSpan(
                                                text: videoOnly ?? audioOnly ?? audioAndVideo ?? lang.none,
                                                style: NText.medium.of(context).copyWith(color: videoOnly != null ? Colors.red : null),
                                              ),
                                            ],
                                          ),
                                        );
                                      }),
                                    ),
                                    if (canEditFileOptions) ...[
                                      const SizedBox(width: 8.0),
                                      _ConfigureChip(
                                        onTap: () {
                                          NamidaNavigator.inst.navigateDialog(
                                            dialog: YTDownloadOptionsDialog(
                                              sponsorSegmentsCategories: sponsorSegmentsCategories,
                                              showSplitByChapters: downloadChapter == null,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                    if (showFolderPicker) ...[
                                      const SizedBox(width: 8.0),
                                      YTDownloadFolderPicker(
                                        initialFolder: groupName,
                                        playlistName: initialGroupName ?? '',
                                        maxTextWidth: maxWidth * 0.34,
                                        onChanged: (newGroupName) {
                                          groupName = newGroupName;
                                          checkOutputFile();
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 18.0),
                                Obx(
                                  (context) {
                                    final size = existingFileSize.valueR;
                                    final taskDeleteOldFile = initialItemConfig?.deleteOldFile;
                                    final isOverrideOldFiles = taskDeleteOldFile ?? settings.downloadOverrideOldFiles.valueR;
                                    final overrideToggleButton = size != null && taskDeleteOldFile == null
                                        ? NamidaIconButton(
                                            tooltip: () => lang.overrideOldFilesInTheSameFolder,
                                            iconSize: 20.0,
                                            icon: Broken.danger,
                                            iconColor: isOverrideOldFiles ? const NColors(.secondary) : null,
                                            onPressed: () => settings.downloadOverrideOldFiles.save(!isOverrideOldFiles),
                                          )
                                        : null;
                                    return CustomTagTextField(
                                      controller: videoOutputFilenameController,
                                      hintText: videoOutputFilenameController.text,
                                      labelText: lang.fileName,
                                      suffixIcon: overrideToggleButton,
                                      onChanged: (_) => videoOutputFilenameWasUserEdited = true,
                                      validatorMode: AutovalidateMode.always,
                                      validator: (value) {
                                        if (size == null) return null;
                                        final sizeText = '(${size.fileSizeFormatted})';
                                        return isOverrideOldFiles
                                            ? "${lang.fileAlreadyExists}, ${lang.downloadingWillOverrideIt} $sizeText"
                                            : "${lang.fileAlreadyExists}, ${lang.downloadingWillBeSkipped} $sizeText";
                                      },
                                    );
                                  },
                                ),
                                const SizedBox(height: 6.0),
                                YTDownloadFilenameBuilderRow(
                                  controller: videoOutputFilenameController,
                                ),
                                const SizedBox(height: 12.0),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Expanded(
                                      flex: 1,
                                      child: NamidaTextButton(
                                        text: lang.cancel,
                                        minHeight: NamidaButton.kDefaultMinHeight * 1.25,
                                        onTap: () => Navigator.pop(context),
                                      ),
                                    ),
                                    const SizedBox(width: 12.0),
                                    Expanded(
                                      flex: 2,
                                      child: Obx(
                                        (context) {
                                          final sizeSum = (selectedVideoOnlyStream.valueR?.sizeInBytes ?? 0) + (selectedAudioOnlyStream.valueR?.sizeInBytes ?? 0);
                                          final enabled = sizeSum > 0;
                                          final sizeText = enabled ? "(${sizeSum.fileSizeFormatted})" : '';
                                          return IgnorePointer(
                                            ignoring: !enabled,
                                            child: AnimatedOpacity(
                                              duration: const Duration(milliseconds: 200),
                                              opacity: enabled ? 1.0 : 0.6,
                                              child: NamidaButton(
                                                colorScheme: existingFileSize.valueR != null ? Colors.red.withOpacityExt(0.31) : null,
                                                minHeight: NamidaButton.kDefaultMinHeight * 1.5,
                                                colors: .saturated,
                                                icon: Broken.import,
                                                text: '${confirmButtonText == '' ? lang.download : confirmButtonText} $sizeText',
                                                onTap: () async {
                                                  final group = DownloadTaskGroupName(groupName: groupName);
                                                  final itemConfig = buildItemConfig(group);
                                                  if (onConfirmButtonTap != null) {
                                                    final accept = onConfirmButtonTap(groupName, itemConfig);
                                                    if (accept) context.safePop();
                                                  } else {
                                                    if (!await requestManageStoragePermission(directoryToCreate: AppDirs.YOUTUBE_DOWNLOADS)) return;
                                                    PermissionManager.platform.requestIgnoreBatteryOptimizations();
                                                    if (context.mounted) context.safePop();
                                                    YoutubeController.inst.downloadYoutubeVideos(
                                                      useCachedVersionsIfAvailable: true,
                                                      groupName: group,
                                                      itemsConfig: [itemConfig],
                                                    );
                                                  }
                                                },
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      );
    },
  );

  void closeStreams() {
    closed = true;
    checkId++;
    filenameDebounce?.cancel();
    showAudioWebm.close();
    showVideoWebm.close();
    streamResultRx.close();
    isLoadingStreamsRx.close();
    isLoadingInfoRx.close();
    selectedAudioOnlyStream.close();
    selectedVideoOnlyStream.close();
    videoInfo.close();
    videoOutputFilenameController.dispose();
    videoThumbnail.close();
    existingFileSize.close();
    sponsorSegmentsCategories.close();
    bodyHeightRx.close();
  }

  closeStreams.executeAfterDelay();
}

class _ConfigureChip extends StatelessWidget {
  final VoidCallback onTap;

  const _ConfigureChip({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaTooltip(
      message: () => lang.configure,
      child: NamidaInkWell(
        bgColor: NColors.card,
        borderRadius: 8.0,
        height: YTDownloadFolderPicker.getChipHeight(context),
        padding: const EdgeInsets.symmetric(horizontal: 8.0),
        onTap: onTap,
        child: const Icon(
          Broken.setting_3,
          size: 16.0,
        ),
      ),
    );
  }
}
