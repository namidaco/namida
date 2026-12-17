part of 'youtube_controller.dart';

class _YtFilenameRebuilder {
  _YtFilenameRebuilder();

  final paramRegex = RegExp(r'%\((\w+)\)s');
  static final _uploadDateFormat = DateFormat('yyyyMMdd');
  static final _nightcoreRegex = RegExp('Nightcore\\W*', caseSensitive: false);
  static final _artistLineRegex = RegExp('artist:(.*)', caseSensitive: false);
  static final _titleLineRegex = RegExp('title:(.*)', caseSensitive: false);
  static final _songInfoLineRegex = RegExp('^\\W*(song|info|details)(.*)', caseSensitive: false);
  static final _linkRegex = RegExp(r'https?://|www\.', caseSensitive: false);
  static final _trailingSeparatorsRegex = RegExp(r'[\s\-–—|]+$');
  static final _leadingSeparatorsRegex = RegExp(r'^[\s:\-–—|•·>»]+');

  String? rebuildFilenameWithDecodedParams(
    String filenameEncoded,
    String videoId,
    VideoStreamInfo? streamInfo,
    YoutiPieVideoPageResult? pageResult,
    StreamInfoItem? videoItem,
    PlaylistBasicInfo? playlistInfo,
    VideoStream? videoStream,
    AudioStream? audioStream,
    int? originalIndex,
    int? totalLength, {
    String fallback = 'NA',
    String fallbackExt = 'mp4',
  }) {
    final decode = buildDecoder(
      videoId,
      streamInfo,
      pageResult,
      videoItem,
      playlistInfo,
      videoStream,
      audioStream,
      originalIndex,
      totalLength,
      fallback: fallback,
      fallbackExt: fallbackExt,
    );
    return decode(filenameEncoded);
  }

  bool isBuildingDefaultFilenameSafe(String defaultFilename) {
    return encodedParamsThatShouldExistInFilename.any((element) => defaultFilename.contains(buildParamForFilename(element)));
  }

  final encodedParamsThatShouldExistInFilename = const [
    'video_id',
    'id',
    'video_url',
    'url',
    'video_title',
    'title',
    'playlist_index',
    'playlist_autonumber',
  ];

  final availableEncodedParams = const [
    'video_id', // 'id'
    'video_url', // 'url'
    'video_title', // 'fulltitle'
    'title',
    'artist',
    'album',
    'genre',
    'ext',
    'channel_fulltitle',
    'channel', // 'uploader'
    'channel_id', //'uploader_id'
    'channel_url', // 'uploader_url'
    'timestamp',
    'upload_date',
    'release_date',
    'view_count',
    'like_count',
    'description',
    'duration',
    'duration_string',
    'playlist_title',
    'playlist_id',
    'playlist',
    'playlist_count',
    'playlist_index',
    'playlist_autonumber',
    'none',
  ];

  String buildParamForFilename(String e) => '%($e)s';

  String? Function(String) buildDecoder(
    String videoId,
    VideoStreamInfo? streamInfo,
    YoutiPieVideoPageResult? pageResult,
    StreamInfoItem? videoItem,
    PlaylistBasicInfo? playlistInfo,
    VideoStream? videoStream,
    AudioStream? audioStream,
    int? originalIndex,
    int? totalLength, {
    String fallback = 'NA',
    String fallbackExt = 'mp4',
  }) {
    late final fullTitle = pageResult?.videoInfo?.title.nullifyEmpty() ?? videoItem?.title.nullifyEmpty() ?? streamInfo?.title.nullifyEmpty();
    late final fullChannel = pageResult?.channelInfo?.title?.nullifyEmpty() ?? videoItem?.channel?.title?.nullifyEmpty() ?? streamInfo?.channelName?.nullifyEmpty();
    late final topicArtist = fullChannel == null ? null : YoutubeInfoController.utils.getTopicChannelArtist(fullChannel);
    late final channel = (topicArtist ?? fullChannel)?.trimAll();
    late final streamDescription = streamInfo?.description?.nullifyEmpty();
    late final rawDescription = pageResult?.videoInfo?.description?.rawText?.nullifyEmpty() ?? streamDescription ?? videoItem?.availableDescription?.nullifyEmpty();
    late final extractDescription = settings.youtube.fallbackExtractInfoDescription.value;
    late final artTrack = extractDescription ? _getArtTrackInfo(streamDescription ?? rawDescription) : null;
    late final split = topicArtist == null ? _extractArtistAndTitle(fullTitle, extractDescription ? rawDescription : null) : (null, fullTitle);
    // tries extracting artist from video title, or else uses channel name
    late final artist = artTrack == null ? split.$1 ?? channel : _joinArtTrackArtists(artTrack);
    late final uploadDate = _getUploadDate(streamInfo, videoItem);
    late final channelId = pageResult?.channelInfo?.id.nullifyEmpty() ?? videoItem?.channel?.id.nullifyEmpty() ?? streamInfo?.channelId?.nullifyEmpty();
    late final durationSeconds = videoStream?.duration?.inSeconds ?? audioStream?.duration?.inSeconds ?? streamInfo?.durSeconds ?? videoItem?.durSeconds;

    String? keywordToInfo(String keyword) {
      return switch (keyword) {
        'none' => '',
        'id' || 'video_id' => videoId,
        'url' || 'video_url' => YTUrlUtils.buildVideoUrl(videoId),
        'video_title' || 'fulltitle' => fullTitle,
        'title' => artTrack?.title ?? split.$2 ?? streamInfo?.title.nullifyEmpty() ?? fullTitle,
        'artist' => artist,
        'album' => artTrack?.album ?? channel,
        'genre' => fullTitle != null && _nightcoreRegex.hasMatch(fullTitle) ? 'Nightcore' : null,
        'ext' => YoutubeController.getOutputContainer(videoStream, audioStream)?.nullifyEmpty() ?? fallbackExt,
        'channel_fulltitle' => fullChannel,
        'uploader' || 'channel' => channel,
        'uploader_id' || 'channel_id' => channelId,
        'uploader_url' || 'channel_url' => channelId == null ? null : YTUrlUtils.buildChannelUrl(channelId),
        'timestamp' =>
          (streamInfo?.publishDate.accurateDate ?? streamInfo?.uploadDate.accurateDate ?? pageResult?.videoInfo?.publishedAt.accurateDate ?? videoItem?.publishedAt.accurateDate)
              ?.millisecondsSinceEpoch
              .toString(),
        'upload_date' => uploadDate,
        'release_date' => artTrack?.releaseDate ?? uploadDate,
        'view_count' =>
          streamInfo?.viewsCount?.toString() ??
              pageResult?.videoInfo?.viewsCount?.toString() ??
              pageResult?.videoInfo?.viewsText?.nullifyEmpty() ??
              videoItem?.viewsCount?.toString(),
        'like_count' => pageResult?.videoInfo?.engagement?.likesCount?.toString() ?? pageResult?.videoInfo?.engagement?.likesCountText?.nullifyEmpty(),
        'description' => _getDescription(pageResult, rawDescription),
        'duration' => durationSeconds?.toString(),
        'duration_string' => durationSeconds?.secondsLabel,
        'playlist_title' => playlistInfo?.title,
        'playlist_id' => playlistInfo?.id,
        'playlist' => () {
          var finalTitle = playlistInfo?.title;
          if (finalTitle == null || finalTitle.isEmpty) finalTitle = playlistInfo?.id;
          return finalTitle;
        }(),
        'playlist_count' => (totalLength ?? playlistInfo?.videosCount)?.toString(),
        'playlist_index' => originalIndex?.toString().padLeft((totalLength ?? playlistInfo?.videosCount)?.toString().length ?? 0, '0'),
        'playlist_autonumber' => originalIndex == null ? null : (originalIndex + 1).toString().padLeft((totalLength ?? playlistInfo?.videosCount)?.toString().length ?? 0, '0'),
        _ => throw const _NonMatched(),
      };
    }

    return (String template) {
      bool didConvertSmth = false;
      var decodedFilename = template.replaceAllMapped(
        paramRegex,
        (match) {
          var keyword = match.group(1)?.toLowerCase();
          if (keyword != null) {
            try {
              var converted = keywordToInfo(keyword);
              didConvertSmth = true; // always set to true, even if converted value is null (ex. null playlist name)
              if (converted != null) return converted;
            } on _NonMatched catch (_) {
              // confusing param, ex: `%(blabla)s`
              // ain't changing it to 'NA' or etc.
              return match.group(0)!;
            }
          }

          return fallback;
        },
      );
      return didConvertSmth ? decodedFilename : null;
    };
  }

  String? _getUploadDate(VideoStreamInfo? streamInfo, StreamInfoItem? videoItem) {
    final date = streamInfo?.publishDate.accurateDate ?? streamInfo?.uploadDate.accurateDate ?? videoItem?.publishedAt.accurateDate;
    return date == null ? null : _uploadDateFormat.format(date.toLocal());
  }

  String? _lastArtTrackDescription;
  YTArtTrackInfo? _lastArtTrackInfo;

  YTArtTrackInfo? _getArtTrackInfo(String? description) {
    if (description == null) return null;
    if (identical(description, _lastArtTrackDescription)) return _lastArtTrackInfo;
    final info = YTArtTrackInfo.parseDescription(description);
    _lastArtTrackDescription = description;
    _lastArtTrackInfo = info;
    return info;
  }

  String _joinArtTrackArtists(YTArtTrackInfo artTrack) {
    final artistsText = artTrack.artistsText;
    if (!artistsText.contains(YTArtTrackInfo.kArtistsSeparator)) return artistsText;
    final artists = artistsText.split(YTArtTrackInfo.kArtistsSeparator);
    return SplitDelimiter.normalizeValues(artists).join(FTagsMultiValues.kJoiner);
  }

  String? _getDescription(YoutiPieVideoPageResult? pageResult, String? rawDescription) {
    final parts = pageResult?.videoInfo?.description?.parts;
    if (parts != null && parts.isNotEmpty) return _formatDescription(parts);
    return rawDescription;
  }

  (String?, String?) _extractArtistAndTitle(String? fullTitle, String? description) {
    final split = fullTitle?.splitArtistAndTitle();
    var artist = split?.$1;
    var title = split?.$2;
    if (description != null && (artist == null || artist.toLowerCase() == 'nightcore')) {
      final extracted = _extractFromDescription(description, title);
      artist = extracted.$1 ?? artist;
      title = extracted.$2 ?? title;
    }
    return (artist, title?.keepFeatKeywordsOnly().nullifyEmpty());
  }

  (String?, String?) _extractFromDescription(String description, String? splitTitle) {
    final titleRaw = splitTitle?.splitFirst('(').splitFirst('[');
    final title = titleRaw?.replaceFirst(_trailingSeparatorsRegex, '').nullifyEmpty();
    final regex = title == null ? _songInfoLineRegex : RegExp('^\\W*(song|info|details)?(.*${RegExp.escape(title)}.*)', caseSensitive: false);
    String? lineArtist;
    String? lineTitle;
    int start = 0;
    while (start < description.length) {
      final end = description.indexOf('\n', start);
      final rawLine = end < 0 ? description.substring(start) : description.substring(start, end);
      start = end < 0 ? description.length : end + 1;
      if (rawLine.isEmpty) continue;
      final line = rawLine.replaceFirst(_nightcoreRegex, '');
      final song = regex.firstMatch(line)?.group(2);
      if (song != null) {
        final text = song.replaceFirst(_leadingSeparatorsRegex, '');
        final info = text.splitArtistAndTitle(fromSongLine: true, knownTitle: title);
        lineArtist ??= _nullifyEmptyOrLink(info.$1);
        lineTitle ??= _nullifyEmptyOrLink(info.$2);
      } else {
        lineArtist ??= _nullifyEmptyOrLink(_artistLineRegex.firstMatch(line)?.group(1)?.trim());
        lineTitle ??= _nullifyEmptyOrLink(_titleLineRegex.firstMatch(line)?.group(1)?.trim());
      }
      if (lineArtist != null && lineTitle != null) break;
    }
    return (lineArtist, lineTitle);
  }

  String? _nullifyEmptyOrLink(String? text) {
    final nonEmptyText = text?.nullifyEmpty();
    if (nonEmptyText == null) return null;
    if (_linkRegex.hasMatch(nonEmptyText)) return null;
    return nonEmptyText;
  }

  String _formatDescription(List<StylesWrapper> parts) {
    var buffer = StringBuffer();
    for (var item in parts) {
      String? finalLink;

      if (item.channelId != null) {
        finalLink = YTUrlUtils.buildChannelUrl(item.channelId!);
      } else if (item.playlistId != null) {
        finalLink = YTUrlUtils.buildPlaylistUrl(item.playlistId!);
      } else if (item.videoId != null) {
        finalLink = YTUrlUtils.buildVideoUrl(item.videoId!);
      } else if (item.link != null) {
        finalLink = item.linkClean ?? item.link!;
      }

      if (finalLink != null && finalLink != item.text) {
        buffer.write('[');
        buffer.write(item.text);
        buffer.write('](');
        buffer.write(finalLink);
        buffer.write(')');
      } else {
        buffer.write(item.text);
      }
    }
    return buffer.toString();
  }
}

class _NonMatched implements Exception {
  const _NonMatched();
}
