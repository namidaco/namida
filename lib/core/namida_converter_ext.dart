import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:basic_audio_handler/basic_audio_handler.dart' show EqualizerBandType, EqualizerChannel, SleepTimerConfig;
import 'package:history_manager/history_manager.dart';
import 'package:path/path.dart' as p;
import 'package:playlist_manager/playlist_manager.dart';
import 'package:youtipie/class/streams/audio_stream.dart';
import 'package:youtipie/class/streams/audio_track.dart';
import 'package:youtipie/class/streams/video_stream.dart';
import 'package:youtipie/class/youtipie_feed/playlist_basic_info.dart';
import 'package:youtipie/core/enum.dart';
import 'package:youtipie/core/extensions.dart';
import 'package:youtipie/core/url_utils.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/count_per_row.dart';
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/folder.dart';
import 'package:namida/class/listener_type.dart';
import 'package:namida/class/media_info.dart';
import 'package:namida/class/queue.dart';
import 'package:namida/class/queue_insertion.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/audio_output_controller.dart';
import 'package:namida/controller/back_cover_controller.dart';
import 'package:namida/controller/bookmarks_controller.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/edit_delete_controller.dart';
import 'package:namida/controller/ffmpeg_controller.dart';
import 'package:namida/controller/folders_controller.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/json_to_history_parser.dart';
import 'package:namida/controller/music_web_server/music_web_server_base.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/party/party_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/romanizer/romanizer_engine.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/smart_playlists/smart_playlists_controller.dart';
import 'package:namida/controller/stats_controller.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/controller/version_controller.dart';
import 'package:namida/controller/vibrator_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/add_to_playlist_dialog.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/dialogs/track_advanced_dialog.dart';
import 'package:namida/ui/dialogs/track_info_dialog.dart';
import 'package:namida/ui/dialogs/track_listens_dialog.dart';
import 'package:namida/ui/dialogs/track_stats_dialog.dart';
import 'package:namida/ui/pages/albums_page.dart';
import 'package:namida/ui/pages/artists_map_page.dart';
import 'package:namida/ui/pages/artists_page.dart';
import 'package:namida/ui/pages/current_queue_page.dart';
import 'package:namida/ui/pages/folders_page.dart';
import 'package:namida/ui/pages/genres_page.dart';
import 'package:namida/ui/pages/home_page.dart';
import 'package:namida/ui/pages/languages_page.dart';
import 'package:namida/ui/pages/main_page.dart';
import 'package:namida/ui/pages/moods_tags_page.dart';
import 'package:namida/ui/pages/party_page.dart';
import 'package:namida/ui/pages/playlists_page.dart';
import 'package:namida/ui/pages/queues_page.dart';
import 'package:namida/ui/pages/settings_page.dart';
import 'package:namida/ui/pages/smart_playlists_page.dart';
import 'package:namida/ui/pages/subpages/playlist_tracks_subpage.dart';
import 'package:namida/ui/pages/sync_manager_page.dart';
import 'package:namida/ui/pages/tracks_page.dart';
import 'package:namida/ui/widgets/circular_percentages.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/network_artwork.dart';
import 'package:namida/ui/widgets/settings/extra_settings.dart';
import 'package:namida/ui/widgets/settings_search_bar.dart';
import 'package:namida/ui/widgets/stats.dart';
import 'package:namida/youtube/class/sponsorblock.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart' as ytplc;
import 'package:namida/youtube/functions/add_to_playlist_sheet.dart';
import 'package:namida/youtube/functions/download_sheet.dart';
import 'package:namida/youtube/functions/video_listens_dialog.dart';
import 'package:namida/youtube/pages/youtube_home_view.dart';
import 'package:namida/youtube/pages/yt_channel_subpage.dart';
import 'package:namida/youtube/pages/yt_playlist_download_subpage.dart';
import 'package:namida/youtube/widgets/video_info_dialog.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

extension MediaTypeUtils on MediaType {
  LibraryTab toLibraryTab() {
    return switch (this) {
      MediaType.track => LibraryTab.tracks,
      MediaType.album => LibraryTab.albums,
      MediaType.artist || MediaType.albumArtist || MediaType.composer => LibraryTab.artists,
      MediaType.genre || MediaType.style => LibraryTab.genres,
      MediaType.language => LibraryTab.languages,
      MediaType.folder => LibraryTab.folders,
      MediaType.folderMusic => LibraryTab.foldersMusic,
      MediaType.folderVideo => LibraryTab.foldersVideos,
      MediaType.mood => LibraryTab.moods,
      MediaType.tag => LibraryTab.tags,
      MediaType.rating => LibraryTab.rating,
      MediaType.playlist => LibraryTab.playlists,
    };
  }

  String toGenreHeroTag(String name) => switch (this) {
    MediaType.style => 'style_$name',
    MediaType.language => 'language_$name',
    _ => 'genre_$name',
  };

  MediaType toSubpageInfoType() => switch (this) {
    MediaType.album => MediaType.album,
    MediaType.artist || MediaType.albumArtist || MediaType.composer => MediaType.artist,
    MediaType.genre || MediaType.style || MediaType.language || MediaType.mood || MediaType.tag || MediaType.rating => MediaType.genre,
    MediaType.track || MediaType.playlist || MediaType.folder || MediaType.folderMusic || MediaType.folderVideo => MediaType.playlist,
  };
}

extension LibraryTabsListUtils on List<LibraryTab> {
  List<LibraryTab> toNavTabs() => map((e) => e.activeVariant()).toFixedList();
}

extension LibraryTabUtils on LibraryTab {
  List<LibraryTab> availableVariants(bool includeVideos) {
    if (!includeVideos && group == LibraryTab.tracks) return const [];
    return groupVariants;
  }

  LibraryTab activeVariant() {
    final group = this.group;
    final variants = availableVariants(settings.includeVideos.value);
    if (variants.isEmpty) return group;
    final selected = settings.extra.selectedLibraryTab.value;
    if (selected.group == group) return selected;
    return settings.extra.libraryTabGroupVariants.value[group] ?? group;
  }

  MediaType? toMediaType() {
    return switch (this) {
      LibraryTab.tracks || LibraryTab.tracksMusic || LibraryTab.tracksVideos => MediaType.track,
      LibraryTab.albums => MediaType.album,
      LibraryTab.artists => MediaType.artist,
      LibraryTab.genres => MediaType.genre,
      LibraryTab.languages => MediaType.language,
      LibraryTab.playlists => MediaType.playlist,
      LibraryTab.smartPlaylists => null,
      LibraryTab.folders => MediaType.folder,
      LibraryTab.foldersMusic => MediaType.folderMusic,
      LibraryTab.foldersVideos => MediaType.folderVideo,
      LibraryTab.home => null,
      LibraryTab.search => null,
      LibraryTab.youtube => null,
      LibraryTab.ytHome => null,
      LibraryTab.ytMusic => null,
      LibraryTab.ytNotifications => null,
      LibraryTab.ytChannels => null,
      LibraryTab.ytPlaylists => null,
      LibraryTab.ytDownloads => null,
      LibraryTab.queues => null,
      LibraryTab.currentQueue => null,
      LibraryTab.favourites => null,
      LibraryTab.history => null,
      LibraryTab.mostPlayed => null,
      LibraryTab.moods => null,
      LibraryTab.tags => null,
      LibraryTab.rating => null,
      LibraryTab.stats => null,
      LibraryTab.party => null,
    };
  }

  int toInt() => settings.libraryTabs.value.indexOf(group);

  NamidaRouteWidget toWidget([CountPerRow? gridCount, bool animateTiles = true, bool enableHero = false]) {
    gridCount ??= settings.mediaGridCounts.value.get(this);
    return switch (this) {
      LibraryTab.tracks || LibraryTab.tracksMusic || LibraryTab.tracksVideos => TracksPage(
        tab: this,
        animateTiles: animateTiles,
      ),
      LibraryTab.albums => AlbumsPage(
        countPerRow: gridCount,
        animateTiles: animateTiles,
        enableHero: enableHero,
      ),
      LibraryTab.artists => ArtistsPage(
        countPerRow: gridCount,
        animateTiles: animateTiles,
        enableHero: enableHero,
      ),
      LibraryTab.genres => GenresPage(
        countPerRow: gridCount,
        animateTiles: animateTiles,
        enableHero: enableHero,
      ),
      LibraryTab.languages => LanguagesPage(
        countPerRow: gridCount,
        animateTiles: animateTiles,
        enableHero: enableHero,
      ),
      LibraryTab.playlists => PlaylistsPage(
        countPerRow: gridCount,
        animateTiles: animateTiles,
        enableHero: enableHero,
      ),
      LibraryTab.smartPlaylists => const SmartPlaylistsPage(isLibraryTab: true),
      LibraryTab.folders => FoldersPage.tracksAndVideos(),
      LibraryTab.foldersMusic => FoldersPage.tracks(),
      LibraryTab.foldersVideos => FoldersPage.videos(),
      LibraryTab.home => const HomePageLocal(),
      LibraryTab.youtube => const YouTubeHomeView(),
      LibraryTab.ytHome => const YouTubeHomeSectionView(section: YTHomePages.home),
      LibraryTab.ytMusic => const YouTubeHomeSectionView(section: YTHomePages.music),
      LibraryTab.ytNotifications => const YouTubeHomeSectionView(section: YTHomePages.notifications),
      LibraryTab.ytChannels => const YouTubeHomeSectionView(section: YTHomePages.channels),
      LibraryTab.ytPlaylists => const YouTubeHomeSectionView(section: YTHomePages.playlists),
      LibraryTab.ytDownloads => const YouTubeHomeSectionView(section: YTHomePages.downloads),
      LibraryTab.search => const NamidaDummyPage(),
      LibraryTab.queues => const QueuesPage(isLibraryTab: true),
      LibraryTab.currentQueue => const CurrentQueuePage(),
      LibraryTab.favourites => const NormalPlaylistTracksPage(
        playlistName: k_PLAYLIST_NAME_FAV,
        disableAnimation: true,
        isLibraryTab: true,
      ),
      LibraryTab.history => const HistoryTracksPage(isLibraryTab: true),
      LibraryTab.mostPlayed => const MostPlayedTracksPage(isLibraryTab: true),
      LibraryTab.moods => const MoodsPage(),
      LibraryTab.tags => const TagsPage(),
      LibraryTab.rating => const RatingsPage(),
      LibraryTab.stats => const StatsPage(
        isYoutube: false,
        isLibraryTab: true,
      ),
      LibraryTab.party => const NamidaPartyPage(),
    };
  }
}

extension YTVideoQuality on String {
  String settingLabeltoVideoLabel() {
    final val = split('p').first;
    return const <String, String>{
          '144': '144',
          '240': '240',
          '360': '360',
          '480': '480',
          '720': '720',
          '1080': '1080',
          '2k': '1440',
          '4k': '2160',
          '8k': '4320',
        }[val] ??
        '144';
  }

  String videoLabelToSettingLabel() {
    final val = split('p').first;
    return const <String, String>{
          '144': '144p',
          '240': '240p',
          '360': '360p',
          '480': '480p',
          '720': '720p',
          '1080': '1080p',
          '1440': '2k',
          '2160': '4k',
          '4320': '8k',
        }[val] ??
        '144';
  }
}

extension AudioTrackUtils on AudioTrack {
  String? get displayNameOrLangCode {
    final name = displayName;
    if (name != null && name.isNotEmpty) return name;
    final code = langCode;
    if (code != null && code.isNotEmpty) return code.toUpperCase();
    return null;
  }
}

extension CacheGetterAudio on AudioStream {
  String cacheKey(String id) {
    final audio = this;
    // -- wont save english track, only saves non-english ones.
    String languageText = '';

    final audioTrack = audio.audioTrack;
    if (audioTrack != null) {
      final langCode = audioTrack.langCode?.toLowerCase();
      final langName = audioTrack.displayName?.toLowerCase();

      if (langCode == 'en' && audioTrack.isDefault == true) {
        // -- is original english
        // -- isDefault check is required cuz there can be more than 1 english audio
      } else {
        languageText = '_${langCode}_$langName';
      }
    }

    return "$id${languageText}_${audio.bitrate}.${audio.codecInfo.container}";
  }

  String cachePath(String id) {
    return p.join(AppDirs.AUDIOS_CACHE, cacheKey(id));
  }

  File? getCachedFileSync(String? id) {
    if (id == null) return null;
    final path = cachePath(id);
    return File(path).existsSync() ? File(path) : null;
  }

  Future<File?> getCachedFile(String? id) async {
    if (id == null) return null;
    final path = cachePath(id);
    return await File(path).exists() ? File(path) : null;
  }
}

extension CacheGetterVideo on VideoStream {
  String cacheKey(String id) {
    final video = this;
    var codecIdentifier = codecInfo.codecIdentifierIfCustom();
    var suffix = codecIdentifier != null ? '-$codecIdentifier' : '';
    return "${id}_${video.qualityLabel}$suffix.${video.codecInfo.container}";
  }

  String cachePath(String id) {
    return p.join(AppDirs.VIDEOS_CACHE, cacheKey(id));
  }

  String cachePathTemp(String id) {
    return p.join(AppDirs.VIDEOS_CACHE_TEMP, cacheKey(id));
  }

  File? getCachedFileSync(String? id) {
    if (id == null) return null;
    final path = cachePath(id);
    return File(path).existsSync() ? File(path) : null;
  }

  Future<File?> getCachedFile(String? id) async {
    if (id == null) return null;
    final path = cachePath(id);
    return await File(path).exists() ? File(path) : null;
  }
}

extension FAudioModelExtensions on FAudioModel {
  FAudioModel merge(FAudioModel? original) {
    if (original == null) return this;
    return FAudioModel(
      tags: FTags(
        path: original.tags.path.isNotEmpty ? original.tags.path : this.tags.path,
        artwork: original.tags.artwork.hasArtwork ? original.tags.artwork : this.tags.artwork,
        title: original.tags.title ?? this.tags.title,
        album: original.tags.album ?? this.tags.album,
        albumArtist: original.tags.albumArtist ?? this.tags.albumArtist,
        artist: original.tags.artist ?? this.tags.artist,
        composer: original.tags.composer ?? this.tags.composer,
        genre: original.tags.genre ?? this.tags.genre,
        style: original.tags.style ?? this.tags.style,
        trackNumber: original.tags.trackNumber ?? this.tags.trackNumber,
        trackTotal: original.tags.trackTotal ?? this.tags.trackTotal,
        discNumber: original.tags.discNumber ?? this.tags.discNumber,
        discTotal: original.tags.discTotal ?? this.tags.discTotal,
        discSubtitle: original.tags.discSubtitle ?? this.tags.discSubtitle,
        lyrics: original.tags.lyrics ?? this.tags.lyrics,
        comment: original.tags.comment ?? this.tags.comment,
        description: original.tags.description ?? this.tags.description,
        synopsis: original.tags.synopsis ?? this.tags.synopsis,
        year: original.tags.year ?? this.tags.year,
        language: original.tags.language ?? this.tags.language,
        lyricist: original.tags.lyricist ?? this.tags.lyricist,
        djmixer: original.tags.djmixer ?? this.tags.djmixer,
        mixer: original.tags.mixer ?? this.tags.mixer,
        mood: original.tags.mood ?? this.tags.mood,
        rating: original.tags.rating ?? this.tags.rating,
        remixer: original.tags.remixer ?? this.tags.remixer,
        tags: original.tags.tags ?? this.tags.tags,
        tempo: original.tags.tempo ?? this.tags.tempo,
        country: original.tags.country ?? this.tags.country,
        recordLabel: original.tags.recordLabel ?? this.tags.recordLabel,
        releaseType: original.tags.releaseType ?? this.tags.releaseType,
        bpm: original.tags.bpm ?? this.tags.bpm,
        musicalKey: original.tags.musicalKey ?? this.tags.musicalKey,
        itunesAdvisory: original.tags.itunesAdvisory ?? this.tags.itunesAdvisory,
        mbAlbumId: original.tags.mbAlbumId ?? this.tags.mbAlbumId,
        mbAlbumArtistId: original.tags.mbAlbumArtistId ?? this.tags.mbAlbumArtistId,
        ratingPercentage: original.tags.ratingPercentage ?? this.tags.ratingPercentage,
        gainData: original.tags.gainData ?? this.tags.gainData,
        sortInfo: original.tags.sortInfo ?? this.tags.sortInfo,
      ),
      durationMS: original.durationMS ?? this.durationMS,
      bitRate: original.bitRate ?? this.bitRate,
      channels: original.channels ?? this.channels,
      encodingType: original.encodingType ?? this.encodingType,
      format: original.format ?? this.format,
      sampleRate: original.sampleRate ?? this.sampleRate,
      bits: original.bits ?? this.bits,
      isVariableBitRate: original.isVariableBitRate ?? this.isVariableBitRate,
      isLossless: original.isLossless ?? this.isLossless,
      hasError: this.hasError,
      errorsMap: this.errorsMap,
    );
  }
}

extension MediaInfoToFAudioModel on MediaInfo {
  FAudioModel toFAudioModel({required FArtwork? artwork}) {
    final infoFull = this;
    final info = infoFull.format?.tags;
    final trackNumberTotal = info?.track?.split('/');
    final discNumberTotal = info?.disc?.split('/');
    final audioStream = infoFull.getAudioStream();
    int? parsy(String? v) => v == null ? null : int.tryParse(v);
    final bitrate = parsy(infoFull.format?.bitRate); // 234292
    final bitrateThousands = bitrate == null ? null : bitrate / 1000; // 234
    String? format = audioStream?.codecName ?? infoFull.format?.formatName;
    int? channels = audioStream?.channels;
    return FAudioModel(
      tags: FTags(
        path: infoFull.path,
        artwork: artwork ?? FArtwork(),
        title: info?.title ?? audioStream?.tags?.title,
        album: info?.album ?? audioStream?.tags?.album,
        albumArtist: info?.albumArtist ?? audioStream?.tags?.albumArtist,
        artist: info?.artist ?? audioStream?.tags?.artist,
        composer: info?.composer,
        genre: info?.genre,
        style: info?.style,
        trackNumber: trackNumberTotal?.first ?? info?.track ?? audioStream?.tags?.track,
        trackTotal: info?.trackTotal ?? (trackNumberTotal?.length == 2 ? trackNumberTotal?.last : null),
        discNumber: discNumberTotal?.first ?? info?.disc,
        discTotal: info?.discTotal ?? (discNumberTotal?.length == 2 ? discNumberTotal?.last : null),
        lyrics: info?.lyrics,
        comment: info?.comment,
        description: info?.description,
        synopsis: info?.synopsis,
        year: info?.date,
        language: info?.language,
        lyricist: info?.lyricist,
        remixer: info?.remixer,
        mood: info?.mood,
        country: info?.country,
        recordLabel: info?.label,
        releaseType: info?.releaseType,
        bpm: info?.bpm,
        musicalKey: info?.musicalKey,
        itunesAdvisory: info?.itunesAdvisory,
        mbAlbumId: info?.mbAlbumId,
        mbAlbumArtistId: info?.mbAlbumArtistId,
        gainData: info?.gainData,
        sortInfo: info?.sortInfo,
        ratingPercentage: info?.rating,
        djmixer: info?.djmixer,
        mixer: info?.mixer,
        tags: info?.tags,
        tempo: info?.tempo,
        rating: info?.rating?.toString(),
      ),
      durationMS: infoFull.format?.duration?.inMilliseconds,
      bitRate: bitrateThousands?.round(),
      channels: switch (channels) {
        null => null,
        0 => null,
        1 => 'mono',
        2 => 'stereo',
        _ => channels.toString(),
      },
      format: format,
      sampleRate: parsy(audioStream?.sampleRate),
      bits: audioStream?.bitsPerSample,
      isLossless: infoFull.isLossless(),
    );
  }
}

extension QueueNameGetter on Queue {
  String? toSourceText() =>
      homePageItem?.toText() ??
      switch (source) {
        final QueueSource s => switch (s.s) {
          QueueSourceEnum.playlist || QueueSourceEnum.favourites || QueueSourceEnum.history || QueueSourceEnum.mostPlayed => s.title?.translatePlaylistName(),
          QueueSourceEnum.folder || QueueSourceEnum.folderMusic || QueueSourceEnum.folderVideos => s.title?.toShortDisplayPath(),
          QueueSourceEnum.queuePage => null, // has date as title
          _ => s.title,
        },
        final QueueSourceYoutubeID s => switch (s.s) {
          QueueSourceYoutubeIDEnum.ytPlaylist ||
          QueueSourceYoutubeIDEnum.ytFavourites ||
          QueueSourceYoutubeIDEnum.ytHistory ||
          QueueSourceYoutubeIDEnum.ytHistoryFiltered ||
          QueueSourceYoutubeIDEnum.ytMostPlayed => s.title?.translatePlaylistName(),
          _ => s.title,
        },
      };
}

// extension QUEUESOURCEtoTRACKS on QueueSource {

//   List<Selectable> toTracksObso([int? limit, int? dayOfHistory]) {
//     final trs = <Selectable>[];
//     void addThese(Iterable<Selectable> tracks) => trs.addAll(tracks.withLimit(limit));
//     switch (this) {
//       case QueueSource.allTracksAll:
//         addThese(SearchSortController.inst.trackSearchList.value);
//         break;
//       case QueueSource.allTracks:
//         addThese(SearchSortController.inst.trackSearchList.value);
//         break;
//       case QueueSource.search:
//         addThese(SearchSortController.inst.trackSearchTemp.value);
//         break;
//       case QueueSource.mostPlayed:
//         addThese(HistoryController.inst.currentMostPlayedTracks);
//         break;
//       case QueueSource.history:
//         dayOfHistory != null ? addThese(HistoryController.inst.historyMap.value[dayOfHistory] ?? []) : addThese(HistoryController.inst.historyTracks);
//         break;
//       case QueueSource.favourites:
//         addThese(PlaylistController.inst.favouritesPlaylist.value.tracks);
//         break;
//       case QueueSource.queuePage:
//         addThese(SelectedTracksController.inst.getCurrentAllTracks());
//         break;
//       case QueueSource.selectedTracks:
//         addThese(SelectedTracksController.inst.selectedTracks.value);
//         break;
//       case QueueSource.playerQueue:
//         addThese(Player.inst.currentQueue.value.whereType<Selectable>());
//         break;
//       case QueueSource.recentlyAdded:
//         addThese(Indexer.inst.recentlyAddedTracksSorted());
//         break;
//       default:
//         addThese(SelectedTracksController.inst.getCurrentAllTracks());
//     }

//     return trs;
//   }
// }

extension QueueSourceTracks on QueueSource {
  List<Selectable> getLibraryTracks() {
    final List<Selectable>? tracks = switch ((s, title)) {
      (QueueSourceEnum.folder, final path?) => FoldersController.tracksAndVideos.folderToTracks(Folder.explicit(path)),
      (QueueSourceEnum.album, _) => albumIdentifier?.getAlbumTracks(),
      (QueueSourceEnum.artist, _) => artistIdentifier?.getArtistTracks(),
      (QueueSourceEnum.albumArtist, _) => artistIdentifier?.getAlbumArtistTracks(),
      (QueueSourceEnum.composer, _) => artistIdentifier?.getComposerTracks(),
      (QueueSourceEnum.genre, final name?) => name.getGenresTracks(),
      (QueueSourceEnum.style, final name?) => name.getStylesTracks(),
      (QueueSourceEnum.playlist, final name?) => PlaylistController.inst.getPlaylist(name)?.tracks,
      (QueueSourceEnum.favourites, _) => PlaylistController.inst.favouritesPlaylist.value.tracks,
      _ => null,
    };
    return tracks ?? const [];
  }
}

extension PlaylistToQueueSource on LocalPlaylist {
  QueueSource toQueueSource() {
    // if (name == k_PLAYLIST_NAME_MOST_PLAYED) {
    //   return QueueSource.mostPlayed;
    // }
    // if (name == k_PLAYLIST_NAME_HISTORY) {
    //   return QueueSource.history;
    // }
    if (name == k_PLAYLIST_NAME_FAV) {
      return QueueSource.favourites;
    }
    return QueueSource.playlist(name);
  }
}

extension FFMPEGTagFieldUtilsC on FFMPEGTagField {
  String ffmpegTagToText() => switch (this) {
    FFMPEGTagField.title => lang.title,
    FFMPEGTagField.album => lang.album,
    FFMPEGTagField.artist => lang.artist,
    FFMPEGTagField.albumArtist => lang.albumArtist,
    FFMPEGTagField.genre => lang.genre,
    FFMPEGTagField.style => lang.style,
    FFMPEGTagField.mood => lang.mood,
    FFMPEGTagField.composer => lang.composer,
    FFMPEGTagField.comment => lang.comment,
    FFMPEGTagField.description => lang.description,
    FFMPEGTagField.synopsis => lang.synopsis,
    FFMPEGTagField.lyrics => lang.lyrics,
    FFMPEGTagField.trackNumber => lang.trackNumber,
    FFMPEGTagField.discNumber => lang.discNumber,
    FFMPEGTagField.trackTotal => lang.trackNumberTotal,
    FFMPEGTagField.discTotal => lang.discNumberTotal,
    FFMPEGTagField.year => lang.year,
    FFMPEGTagField.remixer => lang.remixer,
    FFMPEGTagField.lyricist => lang.lyricist,
    FFMPEGTagField.language => lang.language,
    FFMPEGTagField.recordLabel => lang.recordLabel,
    FFMPEGTagField.releaseType => lang.releaseType,
    FFMPEGTagField.country => lang.country,
    FFMPEGTagField.rating => lang.rating,
    FFMPEGTagField.tags => lang.tags,
    FFMPEGTagField.titleSort => '${lang.title} (${lang.sortBy})',
    FFMPEGTagField.albumSort => '${lang.album} (${lang.sortBy})',
    FFMPEGTagField.albumArtistSort => '${lang.albumArtist} (${lang.sortBy})',
    FFMPEGTagField.artistSort => '${lang.artist} (${lang.sortBy})',
    FFMPEGTagField.composerSort => '${lang.composer} (${lang.sortBy})',
  };

  IconData ffmpegTagToIcon() => switch (this) {
    FFMPEGTagField.title => Broken.music,
    FFMPEGTagField.album => MediaType.album.toIcon(),
    FFMPEGTagField.artist => MediaType.artist.toIcon(),
    FFMPEGTagField.albumArtist => MediaType.albumArtist.toIcon(),
    FFMPEGTagField.genre => MediaType.genre.toIcon(),
    FFMPEGTagField.style => MediaType.style.toIcon(),
    FFMPEGTagField.mood => MediaType.mood.toIcon(),
    FFMPEGTagField.composer => MediaType.composer.toIcon(),
    FFMPEGTagField.comment => Broken.text_block,
    FFMPEGTagField.description => Broken.note_text,
    FFMPEGTagField.synopsis => Broken.text,
    FFMPEGTagField.lyrics => Broken.message_text,
    FFMPEGTagField.trackNumber => Broken.hashtag,
    FFMPEGTagField.discNumber => Broken.hashtag,
    FFMPEGTagField.trackTotal => Broken.hashtag,
    FFMPEGTagField.discTotal => Broken.hashtag,
    FFMPEGTagField.year => Broken.calendar,
    FFMPEGTagField.remixer => Broken.radio,
    FFMPEGTagField.lyricist => Broken.pen_add,
    FFMPEGTagField.language => MediaType.language.toIcon(),
    FFMPEGTagField.recordLabel => Broken.ticket,
    FFMPEGTagField.releaseType => Broken.cd,
    FFMPEGTagField.country => Broken.house,
    FFMPEGTagField.rating => MediaType.rating.toIcon(),
    FFMPEGTagField.tags => MediaType.tag.toIcon(),
    FFMPEGTagField.titleSort => Broken.music,
    FFMPEGTagField.albumSort => MediaType.album.toIcon(),
    FFMPEGTagField.albumArtistSort => MediaType.albumArtist.toIcon(),
    FFMPEGTagField.artistSort => MediaType.artist.toIcon(),
    FFMPEGTagField.composerSort => MediaType.composer.toIcon(),
  };
}

extension PlayerRepeatModeUtils on PlayerRepeatMode {
  String buildText({int? numberOfRepeats}) => switch (this) {
    PlayerRepeatMode.none => lang.repeatModeNone,
    PlayerRepeatMode.one => lang.repeatModeOne,
    PlayerRepeatMode.all => lang.repeatModeAll,
    PlayerRepeatMode.allShuffle => "${lang.repeatModeAll} (${lang.shuffle})",
    // PlayerRepeatMode.shuffle => lang.shuffle,
    PlayerRepeatMode.forNtimes => lang.repeatForNTimes(number: numberOfRepeats ?? Player.inst.numberOfRepeats.value),
  };
}

extension SleepTimerConfigL10n on SleepTimerConfig {
  String? toText() {
    if (enableSleepAfterMins) return '$sleepAfterMin ${lang.minutes}';
    if (enableSleepAfterItems) return sleepAfterItems.displayTrackKeyword;
    return null;
  }
}

extension DataSaverModeUtils on DataSaverMode {
  String toText() => switch (this) {
    DataSaverMode.off => lang.disable,
    DataSaverMode.medium => lang.medium,
    DataSaverMode.extreme => lang.extreme,
  };
}

extension TrackExecuteActionsUtils on TrackExecuteActions {
  String toText() => switch (this) {
    TrackExecuteActions.none => lang.none,
    TrackExecuteActions.play => "${lang.play} (${lang.single})",
    TrackExecuteActions.playOptions => "${lang.play} (${lang.choose})",
    TrackExecuteActions.playnext => lang.playNext,
    TrackExecuteActions.playlast => lang.playLast,
    TrackExecuteActions.playafter => lang.playAfter,
    TrackExecuteActions.addtoplaylist => lang.addToPlaylist,
    TrackExecuteActions.addBookmark => lang.addBookmark,
    TrackExecuteActions.stopAfterCurrent => lang.stopAfterThisTrack,
    TrackExecuteActions.openinfo => lang.info,
    TrackExecuteActions.openArtwork => "${lang.artwork} (${lang.open})",
    TrackExecuteActions.editArtwork => lang.editArtwork,
    TrackExecuteActions.saveArtwork => "${lang.artwork} (${lang.save})",
    TrackExecuteActions.flipArtwork => lang.flipArtwork,
    TrackExecuteActions.editTags => lang.editTags,
    TrackExecuteActions.setRating => lang.setRating,
    TrackExecuteActions.setRatingAdv => "${lang.rating}/${lang.moods}/${lang.tags}",
    TrackExecuteActions.openListens => lang.totalListens,
    TrackExecuteActions.focus => lang.focus,
    TrackExecuteActions.goToTrack => lang.goToTrack,
    TrackExecuteActions.goToAlbum => lang.goToAlbum,
    TrackExecuteActions.goToArtist => lang.goToArtist,
    TrackExecuteActions.goToFolder => lang.goToFolder,
    TrackExecuteActions.copyTitle => "${lang.copy} (${lang.title})",
    TrackExecuteActions.copyArtist => "${lang.copy} (${lang.artist})",
    TrackExecuteActions.copyArtistAndTitle => "${lang.copy} (${lang.artist} + ${lang.title})",
    TrackExecuteActions.copyYTLink => "${lang.copy} (${lang.link})",
    TrackExecuteActions.searchYTSimilar => lang.searchYoutube,
    TrackExecuteActions.delete => lang.delete,
  };

  IconData toIcon() {
    return switch (this) {
      TrackExecuteActions.none => Broken.minus_cirlce,
      TrackExecuteActions.play => Broken.play,
      TrackExecuteActions.playOptions => Broken.play_add,
      TrackExecuteActions.playnext => Broken.next,
      TrackExecuteActions.playlast => Broken.play_cricle,
      TrackExecuteActions.playafter => Broken.hierarchy_square,
      TrackExecuteActions.addtoplaylist => Broken.music_library_2,
      TrackExecuteActions.addBookmark => Broken.book_saved,
      TrackExecuteActions.stopAfterCurrent => Broken.pause_circle,
      TrackExecuteActions.openinfo => Broken.info_circle,
      TrackExecuteActions.openArtwork => Broken.gallery,
      TrackExecuteActions.editArtwork => Broken.gallery_edit,
      TrackExecuteActions.saveArtwork => Broken.gallery_import,
      TrackExecuteActions.flipArtwork => Broken.convert_card,
      TrackExecuteActions.editTags => Broken.edit,
      TrackExecuteActions.setRating => Broken.grammerly,
      TrackExecuteActions.setRatingAdv => Broken.smileys,
      TrackExecuteActions.openListens => Broken.math,
      TrackExecuteActions.focus => Broken.music_square_search,
      TrackExecuteActions.goToTrack => Broken.music_square,
      TrackExecuteActions.goToAlbum => Broken.music_dashboard,
      TrackExecuteActions.goToArtist => Broken.profile_2user,
      TrackExecuteActions.goToFolder => Broken.folder,
      TrackExecuteActions.copyTitle => Broken.copy,
      TrackExecuteActions.copyArtist => Broken.copy,
      TrackExecuteActions.copyArtistAndTitle => Broken.copy,
      TrackExecuteActions.copyYTLink => Broken.copy,
      TrackExecuteActions.searchYTSimilar => Broken.search_normal_1,
      TrackExecuteActions.delete => Broken.danger,
    };
  }

  void executePlayingItem(Playable currentItem) {
    final queueSource =
        currentItem.execute(
              selectable: (_) => QueueSource.playerQueue,
              youtubeID: (_) => QueueSourceYoutubeID.ytPlayerQueue,
            )
            as QueueSourceBase;
    this.execute(
      currentItem,
      info: SwipeQueueAddTileInfo(
        queueSource: queueSource,
        heroTag: null,
      ),
    );
  }

  void execute(Playable item, {required SwipeQueueAddTileInfo info}) async {
    switch (this) {
      case TrackExecuteActions.none:
        return;
      case TrackExecuteActions.play:
        Player.inst.playOrPause(0, [item], info.queueSource);
      case TrackExecuteActions.playOptions:
        final queue = info.queue ?? [item];
        Player.inst.playWithOptions(info.index, queue, info.queueSource);
      case TrackExecuteActions.playnext:
        Player.inst.addToQueue([item], insertNext: true);
      case TrackExecuteActions.playlast:
        Player.inst.addToQueue([item], insertNext: false);
      case TrackExecuteActions.playafter:
        Player.inst.addToQueue([item], insertAfterLatest: true);
      case TrackExecuteActions.addtoplaylist:
        item.execute(
          selectable: (finalItem) {
            showAddToPlaylistDialog([finalItem.track]);
          },
          youtubeID: (finalItem) {
            showAddToPlaylistSheet(ids: [finalItem.id], idsNamesLookup: {finalItem.id: info.videoTitle});
          },
        );
      case TrackExecuteActions.addBookmark:
        if (Player.inst.isCurrentItem(item)) await BookmarksController.inst.addAtCurrentPosition();
      case TrackExecuteActions.stopAfterCurrent:
        if (Player.inst.isCurrentItem(item)) {
          final isStopping = Player.inst.toggleStopAfterCurrent();
          snackyy(
            icon: Broken.pause_circle,
            message: "${lang.stopAfterThisTrack}: ${isStopping ? '✓' : '✗'}",
            top: false,
            type: SnackbarType.playerInfo,
          );
        }
      case TrackExecuteActions.openinfo:
        item.execute(
          selectable: (finalItem) {
            showTrackInfoDialog(
              finalItem.track,
              true,
              heroTag: info.heroTag,
            );
          },
          youtubeID: (finalItem) {
            NamidaNavigator.inst.navigateDialog(
              dialog: VideoInfoDialog(
                videoId: finalItem.id,
              ),
            );
          },
        );

      case TrackExecuteActions.openArtwork:
        item.execute(
          selectable: (finalItem) {
            final track = finalItem.track;
            final details = NamidaArtworkExpandableToFullscreen(
              artwork: const SizedBox(),
              heroTag: info.heroTag,
              imageFile: () => File(track.pathToImage),
              fetchImage: () => Indexer.inst.getArtwork(
                imagePath: track.pathToImage,
                track: track,
                compressed: false,
              ),
              onSave: (_, _) => EditDeleteController.inst.saveTrackArtworkToStorage(track),
              themeColor: null,
            );
            details.openInFullscreen();
          },
          youtubeID: (finalItem) {
            final videoId = finalItem.id;
            final details = NamidaArtworkExpandableToFullscreen(
              artwork: const SizedBox(),
              heroTag: null,
              imageFile: () => ThumbnailManager.inst.getYoutubeThumbnailFromCache(
                id: videoId,
                type: ThumbnailType.video,
                isTemp: null,
              ),
              fetchImage: () async => FArtwork(
                file: await ThumbnailManager.inst.getYoutubeThumbnailAndCache(
                  id: videoId,
                  type: ThumbnailType.video,
                ),
              ),
              onSave: (_, _) => YTUtils.copyThumbnailToStorage(videoId),
              themeColor: null,
            );
            details.openInFullscreen();
          },
        );

      case TrackExecuteActions.saveArtwork:
        item.execute(
          selectable: (finalItem) async {
            final savePath = await EditDeleteController.inst.saveTrackArtworkToStorage(finalItem.track);
            NamidaOnTaps.inst.showSavedImageInSnack(savePath, null);
          },
          youtubeID: (finalItem) async {
            final savePath = await YTUtils.copyThumbnailToStorage(finalItem.id);
            NamidaOnTaps.inst.showSavedImageInSnack(savePath, null);
          },
        );
      case TrackExecuteActions.flipArtwork:
        item.execute(
          selectable: (finalItem) async {
            if (!Player.inst.isCurrentItem(finalItem)) return;
            final hasBackCover = await BackCoverController.inst.toggle(finalItem.track);
            if (!hasBackCover) {
              snackyy(
                icon: Broken.gallery_slash,
                message: lang.noBackCoverFound,
                top: false,
                type: SnackbarType.playerInfo,
              );
            }
          },
          youtubeID: (finalItem) {},
        );
      case TrackExecuteActions.editTags:
        item.execute(
          selectable: (finalItem) {
            final tr = finalItem.track.asPhysicalOrError();
            if (tr == null) return;
            showEditTracksTagsDialog([tr], null);
          },
          youtubeID: (finalItem) {},
        );
      case TrackExecuteActions.editArtwork:
        item.execute(
          selectable: (finalItem) {
            final tr = finalItem.track.asPhysicalOrError();
            if (tr == null) return;
            showEditTracksTagsDialog([tr], null, instantEditArtwork: true);
          },
          youtubeID: (finalItem) {},
        );

      case TrackExecuteActions.setRating:
        item.execute(
          selectable: (finalItem) {
            final track = finalItem.track;
            showSetTrackStatsDialogSimple(
              track: track,
              stats: track.statsRaw,
            );
          },
          youtubeID: (finalItem) {},
        );

      case TrackExecuteActions.setRatingAdv:
        item.execute(
          selectable: (finalItem) {
            showSetTrackStatsDialog(
              tracks: [finalItem.track],
            );
          },
          youtubeID: (finalItem) {},
        );
      case TrackExecuteActions.openListens:
        item.execute(
          selectable: (finalItem) {
            showTrackListensDialog(finalItem.track);
          },
          youtubeID: (finalItem) {
            showVideoListensDialog(finalItem.id);
          },
        );

      case TrackExecuteActions.focus:
        item.execute(
          selectable: (finalItem) {
            MainPageFABResumeButton.jumpToTrackInCurrentRoute(finalItem, fallbackToOpenTracksPage: true);
          },
          youtubeID: (finalItem) {},
        );

      case TrackExecuteActions.goToTrack:
        item.execute(
          selectable: (finalItem) {
            MainPageFABResumeButton.jumpToTrackInTracksPage(finalItem);
          },
          youtubeID: (finalItem) {},
        );

      case TrackExecuteActions.goToAlbum:
        item.execute(
          selectable: (finalItem) {
            NamidaOnTaps.inst.onAlbumTap(finalItem.track.albumsIdentifiersModified.firstOrNull);
          },
          youtubeID: (finalItem) {},
        );

      case TrackExecuteActions.goToArtist:
        item.execute(
          selectable: (finalItem) {
            NamidaOnTaps.inst.onArtistsTap(finalItem.track.toTrackExt().getArtists());
          },
          youtubeID: (finalItem) async {
            final channelId = await YoutubeInfoController.utils.getVideoChannelID(finalItem.id);
            if (channelId != null) {
              YTChannelSubpage(channelID: channelId).navigate();
            }
          },
        );

      case TrackExecuteActions.goToFolder:
        item.execute(
          selectable: (finalItem) {
            final track = finalItem.track;
            final folder = track.folder;
            NamidaOnTaps.inst.onFolderTapNavigate(folder, null, trackToScrollTo: track);
          },
          youtubeID: (finalItem) {},
        );

      case TrackExecuteActions.copyTitle:
        item.execute(
          selectable: (finalItem) {
            final title = finalItem.track.title;
            info.copyToClipboard(title);
          },
          youtubeID: (finalItem) async {
            final title = await YoutubeInfoController.utils.getVideoName(finalItem.id);
            if (title != null) {
              info.copyToClipboard(title);
            }
          },
        );
      case TrackExecuteActions.copyArtist:
        item.execute(
          selectable: (finalItem) {
            final artist = finalItem.track.originalArtist;
            info.copyToClipboard(artist);
          },
          youtubeID: (finalItem) async {
            final artist = await YoutubeInfoController.utils.getVideoChannelName(finalItem.id);
            if (artist != null) {
              info.copyToClipboard(artist);
            }
          },
        );
      case TrackExecuteActions.copyArtistAndTitle:
        item.execute(
          selectable: (finalItem) {
            final title = finalItem.track.title;
            final artist = finalItem.track.originalArtist;
            info.copyToClipboard("$artist - $title");
          },
          youtubeID: (finalItem) async {
            final title = await YoutubeInfoController.utils.getVideoName(finalItem.id);
            final artist = await YoutubeInfoController.utils.getVideoChannelName(finalItem.id);
            if (title?.isNotEmpty == true || artist?.isNotEmpty == true) {
              info.copyToClipboard("${artist ?? ''} - ${title ?? ''}");
            }
          },
        );
      case TrackExecuteActions.copyYTLink:
        item.execute(
          selectable: (finalItem) {
            final link = finalItem.track.youtubeLink;
            if (link.isNotEmpty) {
              info.copyToClipboard(link);
            } else {
              snackyy(title: lang.error, message: lang.couldntOpenYtLink, top: false);
            }
          },
          youtubeID: (finalItem) async {
            final videoLink = YTUrlUtils.buildVideoUrl(finalItem.id);
            info.copyToClipboard(videoLink);
          },
        );
      case TrackExecuteActions.searchYTSimilar:
        final text = await item.execute<FutureOr<String>>(
          selectable: (finalItem) {
            final title = finalItem.track.title;
            final artist = finalItem.track.originalArtist;
            return "$artist - $title";
          },
          youtubeID: (finalItem) async {
            final title = await YoutubeInfoController.utils.getVideoName(finalItem.id);
            final artist = await YoutubeInfoController.utils.getVideoChannelName(finalItem.id);
            if (title?.isNotEmpty == true || artist?.isNotEmpty == true) {
              return "${artist ?? ''} - ${title ?? ''}";
            }
            return '';
          },
        );
        if (text != null && text.isNotEmpty) {
          ScrollSearchController.inst.openYoutubeSearch(text);
        }
      case TrackExecuteActions.delete:
        item.execute(
          selectable: (finalItem) {
            showTrackDeletePermanentlyDialog(
              [finalItem],
              null,
              afterDone: NamidaNavigator.inst.closeDialog,
            );
          },
          youtubeID: (finalItem) {},
        );
    }
    VibratorController.verylight();
  }
}

extension OnYoutubeLinkOpenActionUtils on OnYoutubeLinkOpenAction {
  Future<bool> execute(Iterable<String> ids, {ThemeData? theme, bool isAutomatic = false}) async {
    Iterable<YoutubeID> getPlayables() => ids.map((e) => YoutubeID(id: e, playlistID: null));
    switch (this) {
      case OnYoutubeLinkOpenAction.showDownload:
        if (ids.length == 1) {
          showDownloadVideoBottomSheet(
            videoId: ids.first,
            originalIndex: null,
            totalLength: null,
            playlistId: null,
            streamInfoItem: null,
          );
        } else {
          final ptitle = 'External - ${DateTime.now().dateAndClockFormattedOriginal}';
          YTPlaylistDownloadPage(
            ids: ids.map((e) => YoutubeID(id: e, playlistID: null)).toList(),
            playlistName: ptitle,
            infoLookup: const {},
            playlistInfo: PlaylistBasicInfo(
              id: '',
              title: ptitle,
              videosCountText: ids.length.toString(),
              videosCount: ids.length,
              thumbnails: [],
            ),
          ).navigate();
        }
        return true;
      case OnYoutubeLinkOpenAction.addToPlaylist:
        showAddToPlaylistSheet(ids: ids, idsNamesLookup: {});
        return true;
      case OnYoutubeLinkOpenAction.play:
        await Player.inst.playOrPause(0, getPlayables(), QueueSourceYoutubeID.ytExternalLink, gentlePlay: true);
        return true;
      case OnYoutubeLinkOpenAction.playNext:
        return Player.inst.addToQueue(getPlayables(), insertNext: true, isAutomatic: isAutomatic);
      case OnYoutubeLinkOpenAction.playLast:
        return Player.inst.addToQueue(getPlayables(), insertNext: false, isAutomatic: isAutomatic);
      case OnYoutubeLinkOpenAction.playAfter:
        return Player.inst.addToQueue(getPlayables(), insertAfterLatest: true, isAutomatic: isAutomatic);
      case OnYoutubeLinkOpenAction.alwaysAsk:
        final videoNamesSubtitle =
            await ids
                .take(3)
                .mapAsync((id) async => await YoutubeInfoController.utils.getVideoName(id) ?? id) //
                .join(', ') +
            (ids.length > 3 ? '... + ${ids.length - 3}' : '');
        _showAskDialog((action) => action.execute(ids), title: videoNamesSubtitle, theme: theme);
        return true;
    }
  }

  void _showAskDialog(void Function(OnYoutubeLinkOpenAction action) onTap, {String? title, ThemeData? theme}) async {
    final isItemEnabled = <OnYoutubeLinkOpenAction, bool>{
      OnYoutubeLinkOpenAction.playNext: true,
      OnYoutubeLinkOpenAction.playAfter: true,
      OnYoutubeLinkOpenAction.playLast: true,
    }.obs;

    final playAfterVid = await YTUtils.getPlayerAfterVideo();

    NamidaNavigator.inst.navigateDialog(
      onDisposing: () {
        isItemEnabled.close();
      },
      theme: theme,
      dialogBuilder: (theme) => CustomBlurryDialog(
        theme: theme,
        title: lang.choose,
        titleWidgetInPadding: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NamidaText(
              lang.choose,
              style: NText.large,
            ),
            if (title != null && title.isNotEmpty)
              NamidaText(
                title,
                style: NText.small,
              ),
          ],
        ),
        normalTitleStyle: true,
        actions: const [
          DoneButton(),
        ],
        child: Column(
          children: [
            ...[
              OnYoutubeLinkOpenAction.showDownload,
              OnYoutubeLinkOpenAction.play,
              OnYoutubeLinkOpenAction.playNext,
              if (playAfterVid != null) OnYoutubeLinkOpenAction.playAfter,
              OnYoutubeLinkOpenAction.playLast,
              OnYoutubeLinkOpenAction.addToPlaylist,
            ].map(
              (e) {
                final isPlayAfter = e == OnYoutubeLinkOpenAction.playAfter && playAfterVid != null;
                final extraTitle = isPlayAfter ? ": ${playAfterVid.diff.displayVideoKeyword}" : "";
                String? subtitle = isPlayAfter ? playAfterVid.name : null;
                if (subtitle == '') subtitle = null;
                return Obx(
                  (context) {
                    final isEnabled = isItemEnabled[e] ?? true;
                    return NBuilder(
                      builder: (context, colors) => CustomListTile(
                        passedColor: colors.primaryContainer,
                        enabled: isEnabled,
                        icon: e.toIcon(),
                        title: e.toText() + extraTitle,
                        subtitle: subtitle,
                        onTap: () {
                          onTap(e);
                          if (isItemEnabled[e] != null) {
                            isItemEnabled[e] = false; // only disable existing item
                          }
                        },
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

extension PerformanceModeUtils on PerformanceMode {
  Future<void> executeAndSave() async {
    switch (this) {
      case PerformanceMode.highPerformance:
        settings.transaction(() {
          settings.performanceMode.save(PerformanceMode.highPerformance);
          settings.enableBlurEffect.save(false);
          settings.enableGlowEffect.save(false);
          settings.enableMiniplayerParallaxEffect.save(false);
          settings.enableMiniplayerParticles.save(false);
          settings.miniplayerVisualizers.reset();
          settings.visualizerArtworkColors.save(false);
          settings.effectsBackground.save(EffectTheme.none);
          settings.effectsOverlay.save(EffectTheme.none);
          settings.playerBackground.save(PlayerBackground.none);
          settings.lyricsBackground.save(LyricsBackground.artwork);
          settings.lyricsVisualizer.save(LyricsVisualizer.none);
          settings.artworkCacheHeightMultiplier.save(0.8);
          settings.autoColor.save(false);
          settings.animatedTheme.save(false);
        });
      case PerformanceMode.balanced:
        settings.transaction(() {
          settings.performanceMode.save(PerformanceMode.balanced);
          settings.enableBlurEffect.save(false);
          settings.enableGlowEffect.save(false);
          settings.enableMiniplayerParallaxEffect.save(true);
          settings.artworkCacheHeightMultiplier.save(0.9);
          settings.autoColor.save(true);
          settings.animatedTheme.save(false);
        });
      case PerformanceMode.goodLooking:
        settings.transaction(() {
          settings.performanceMode.save(PerformanceMode.goodLooking);
          settings.enableBlurEffect.save(true);
          settings.enableGlowEffect.save(true);
          settings.enableMiniplayerParallaxEffect.save(true);
          settings.artworkCacheHeightMultiplier.save(1.0);
          settings.autoColor.save(true);
          settings.animatedTheme.save(true);
        });
      case PerformanceMode.custom:
        settings.performanceMode.save(PerformanceMode.custom);
    }
  }
}

extension QueueInsertionTypeToQI on QueueInsertionType {
  QueueInsertion toQueueInsertion() => settings.queueInsertion.value[this] ?? const QueueInsertion(numberOfTracks: 0, insertNext: true);
}

extension SimilarTracksSourceL10n on SimilarTracksSource {
  String toText() => switch (this) {
    SimilarTracksSource.genre => lang.genre,
    SimilarTracksSource.style => lang.style,
    SimilarTracksSource.mood => lang.mood,
    SimilarTracksSource.tag => lang.tags,
    SimilarTracksSource.artist => lang.artist,
    SimilarTracksSource.albumArtist => lang.albumArtist,
    SimilarTracksSource.composer => lang.composer,
    SimilarTracksSource.year => lang.year,
    SimilarTracksSource.language => lang.language,
    SimilarTracksSource.bpm => 'BPM',
    SimilarTracksSource.key => lang.musicalKey,
    SimilarTracksSource.history => lang.history,
  };

  IconData toIcon() => switch (this) {
    SimilarTracksSource.genre => MediaType.genre.toIcon(),
    SimilarTracksSource.style => MediaType.style.toIcon(),
    SimilarTracksSource.mood => MediaType.mood.toIcon(),
    SimilarTracksSource.tag => MediaType.tag.toIcon(),
    SimilarTracksSource.artist => MediaType.artist.toIcon(),
    SimilarTracksSource.albumArtist => MediaType.albumArtist.toIcon(),
    SimilarTracksSource.composer => MediaType.composer.toIcon(),
    SimilarTracksSource.year => Broken.calendar,
    SimilarTracksSource.language => MediaType.language.toIcon(),
    SimilarTracksSource.bpm => Broken.alarm,
    SimilarTracksSource.key => Broken.musicnote,
    SimilarTracksSource.history => Broken.refresh,
  };
}

extension SponsorBlockCategoryExt on SponsorBlockCategory {
  String toText() => this.name.sponsorCategoryToText();
}

extension SponsorBlockCategoryNamesExt on String {
  String sponsorCategoryToText() => switch (this) {
    'sponsor' => lang.sponsor,
    'selfpromo' => lang.selfPromotion,
    'interaction' => lang.interactionReminder,
    'poi_highlight' => lang.highlight,
    'intro' => lang.intro,
    'outro' => lang.outro,
    'preview' => lang.preview,
    'hook' => lang.hook,
    'filler' => lang.filler,
    'music_offtopic' => lang.musicOfftopic,
    _ => '',
  };
}

extension SponsorBlockActionExt on SponsorBlockAction {
  String toText() => switch (this) {
    SponsorBlockAction.showInSeekbar => lang.showInSeekbar,
    SponsorBlockAction.showSkipButton => lang.showSkipButton,
    SponsorBlockAction.autoSkip => lang.autoSkip,
    SponsorBlockAction.autoSkipOnce => lang.autoSkipOnce,
    SponsorBlockAction.disabled => lang.disable,
  };

  IconData toIcon() {
    return switch (this) {
      SponsorBlockAction.showInSeekbar => Broken.settings,
      SponsorBlockAction.showSkipButton => Broken.next,
      SponsorBlockAction.autoSkip => Broken.forward,
      SponsorBlockAction.autoSkipOnce => Broken.forward,
      SponsorBlockAction.disabled => Broken.slash,
    };
  }
}

extension FeedbackMenuActionTypeUtils on FeedbackMenuActionType {
  IconData toIcon() => switch (this) {
    FeedbackMenuActionType.notInterested => Broken.eye_slash,
    FeedbackMenuActionType.dontRecommendChannel => Broken.user_remove,
  };
}

extension RouteUtils on NamidaRoute {
  AlbumIdentifierWrapper? get routeDataAlbumIdentifier => routeData is AlbumIdentifierWrapper ? (routeData as AlbumIdentifierWrapper) : null;
  ArtistIdentifier? get routeDataArtistIdentifier => routeData is ArtistIdentifier ? (routeData as ArtistIdentifier) : null;

  AppDocsLinks? getDocsLink() {
    final routeData = this.routeData;
    if (routeData is AppDocsLinks) return routeData;

    return switch (route) {
      RouteType.SETTINGS_page => AppDocsLinks.SETTINGS,
      RouteType.PAGE_Sync => AppDocsLinks.SETTINGS_SYNC,
      RouteType.PAGE_about => AppDocsLinks.BASE,
      _ => null,
    };
  }

  List<Selectable> tracksListInside() {
    final iter = tracksInside();
    return iter is List ? iter as List<Selectable> : iter.toList();
  }

  List<YoutubeID> videosListInside() {
    final iter = videosInside();
    return iter is List ? iter as List<YoutubeID> : iter.toList();
  }

  bool hasTracksInside() => tracksInside().isNotEmpty;
  bool hasTracksInsideReactive() => tracksInsideReactive().isNotEmpty;

  QueueSourceBase toQueueSource() {
    return switch (route) {
      RouteType.PAGE_allTracks || RouteType.PAGE_allTracks_music || RouteType.PAGE_allTracks_videos => QueueSource.allTracksAll,
      RouteType.PAGE_folders => QueueSource.folder(name),
      RouteType.PAGE_folders_music => QueueSource.folderMusic(name),
      RouteType.PAGE_folders_videos => QueueSource.folderVideos(name),
      RouteType.SUBPAGE_albumTracks => QueueSource.album(routeDataAlbumIdentifier, name),
      RouteType.SUBPAGE_artistTracks => QueueSource.artist(routeDataArtistIdentifier),
      RouteType.SUBPAGE_albumArtistTracks => QueueSource.albumArtist(routeDataArtistIdentifier),
      RouteType.SUBPAGE_composerTracks => QueueSource.composer(routeDataArtistIdentifier),
      RouteType.SUBPAGE_genreTracks => QueueSource.genre(name),
      RouteType.SUBPAGE_styleTracks => QueueSource.style(name),
      RouteType.SUBPAGE_languageTracks => QueueSource.language(name),
      RouteType.SUBPAGE_queueTracks => QueueSource.queuePageByName(name),
      RouteType.SUBPAGE_playlistTracks => QueueSource.playlist(name),
      RouteType.SUBPAGE_favPlaylistTracks => QueueSource.favourites,
      RouteType.SUBPAGE_historyTracks => QueueSource.history,
      RouteType.SUBPAGE_mostPlayedTracks => QueueSource.mostPlayed,
      RouteType.SUBPAGE_recentlyAddedTracks => QueueSource.recentlyAdded,

      // -- YOUTUBE
      RouteType.YOUTUBE_HOME || RouteType.YOUTUBE_HOME_SECTION => QueueSourceYoutubeID.ytHomeFeed,
      RouteType.YOUTUBE_PLAYLIST_SUBPAGE => QueueSourceYoutubeID.ytPlaylist(name),
      RouteType.YOUTUBE_PLAYLIST_DOWNLOAD_SUBPAGE => QueueSourceYoutubeID.ytDownloadTask,
      RouteType.YOUTUBE_PLAYLIST_SUBPAGE_HOSTED => QueueSourceYoutubeID.ytPlaylistHosted,
      RouteType.YOUTUBE_LIKED_SUBPAGE => QueueSourceYoutubeID.ytFavourites,
      RouteType.YOUTUBE_HISTORY_SUBPAGE => QueueSourceYoutubeID.ytHistory,
      RouteType.YOUTUBE_MOST_PLAYED_SUBPAGE => QueueSourceYoutubeID.ytMostPlayed,
      RouteType.YOUTUBE_CHANNEL_SUBPAGE => QueueSourceYoutubeID.ytChannel(name),
      RouteType.YOUTUBE_HASHTAG_SUBPAGE => QueueSourceYoutubeID.ytHashtag(name),
      RouteType.YOUTUBE_MUSIC_BROWSE_SUBPAGE => QueueSourceYoutubeID.ytMusic(name),
      RouteType.YOUTUBE_USER_CHANNELS_PAGE_HOSTED => QueueSourceYoutubeID.ytChannelHosted,
      RouteType.YOUTUBE_HISTORY_HOSTED_SUBPAGE => QueueSourceYoutubeID.ytHistoryHosted,
      // -----------
      _ => QueueSource.others(name),
    };
  }

  /// NOTE: any modification done to this will be reflected in the original list.
  Iterable<Selectable> tracksInside() {
    return switch (route) {
          RouteType.PAGE_allTracks || RouteType.PAGE_allTracks_music || RouteType.PAGE_allTracks_videos => SearchSortController.inst.trackSearchList.value,
          RouteType.PAGE_folders => FoldersController.tracksAndVideos.currentFolderTracksList,
          RouteType.PAGE_folders_music => FoldersController.tracks.currentFolderTracksList,
          RouteType.PAGE_folders_videos => FoldersController.videos.currentFolderTracksList,
          RouteType.SUBPAGE_albumTracks => routeDataAlbumIdentifier?.getAlbumTracks(),
          RouteType.SUBPAGE_artistTracks => routeDataArtistIdentifier?.getArtistTracks(),
          RouteType.SUBPAGE_albumArtistTracks => routeDataArtistIdentifier?.getAlbumArtistTracks(),
          RouteType.SUBPAGE_composerTracks => routeDataArtistIdentifier?.getComposerTracks(),
          RouteType.SUBPAGE_genreTracks => name?.getGenresTracks(),
          RouteType.SUBPAGE_styleTracks => name?.getStylesTracks(),
          RouteType.SUBPAGE_languageTracks => name?.getLanguagesTracks(),
          RouteType.SUBPAGE_moodsTracks => Indexer.inst.getTracksForMood(name),
          RouteType.SUBPAGE_tagsTracks => Indexer.inst.getTracksForTag(name),
          RouteType.SUBPAGE_ratingTracks => Indexer.inst.getTracksForRating(name),
          RouteType.SUBPAGE_queueTracks => name?.getQueue()?.tracks,
          RouteType.SUBPAGE_smartPlaylistTracks => SmartPlaylistsController.inst.smartPlaylistsMap.value[name]?.resolve(),
          RouteType.SUBPAGE_playlistTracks => name == null ? null : PlaylistController.inst.getPlaylist(name!)?.tracks,
          RouteType.SUBPAGE_favPlaylistTracks => name == null ? null : PlaylistController.inst.favouritesPlaylist.value.tracks,
          RouteType.SUBPAGE_historyTracks => HistoryController.inst.historyTracks,
          // RouteType.SUBPAGE_mostPlayedTracks => HistoryController.inst.currentMostPlayedTracks,
          RouteType.SUBPAGE_recentlyAddedTracks => Indexer.inst.recentlyAddedTracksSorted(),
          _ => null,
        } ??
        [];
  }

  /// NOTE: only few pages supported based on [QueueSourceYoutubeIDEnum.supportResuming]
  Iterable<YoutubeID> videosInside() {
    return switch (route) {
          RouteType.YOUTUBE_PLAYLIST_SUBPAGE => name == null ? null : ytplc.YoutubePlaylistController.inst.getPlaylist(name!)?.tracks,
          RouteType.YOUTUBE_LIKED_SUBPAGE => name == null ? null : ytplc.YoutubePlaylistController.inst.favouritesPlaylist.value.tracks,
          _ => null,
        } ??
        [];
  }

  Iterable<Selectable>? _registerAndReturn(Iterable<Selectable>? trs, void Function() fn) {
    fn();
    return trs;
  }

  Iterable<Selectable> tracksInsideReactive() {
    return switch (route) {
          RouteType.PAGE_allTracks || RouteType.PAGE_allTracks_music || RouteType.PAGE_allTracks_videos => SearchSortController.inst.trackSearchList.valueR,
          RouteType.PAGE_folders => FoldersController.tracksAndVideos.currentFolderTracksList,
          RouteType.PAGE_folders_music => FoldersController.tracks.currentFolderTracksList,
          RouteType.PAGE_folders_videos => FoldersController.videos.currentFolderTracksList,
          RouteType.SUBPAGE_mostPlayedTracks =>
            HistoryController.inst.currentTopTracksMapListensReactive(HistoryController.inst.currentMostPlayedTimeRange.valueR).valueR.keysSortedByValue,
          RouteType.SUBPAGE_albumTracks => _registerAndReturn(routeDataAlbumIdentifier?.getAlbumTracks(), () => Indexer.inst.mainMapAlbums.valueR),
          RouteType.SUBPAGE_artistTracks => _registerAndReturn(routeDataArtistIdentifier?.getArtistTracks(), () => Indexer.inst.mainMapArtists.valueR),
          RouteType.SUBPAGE_albumArtistTracks => _registerAndReturn(routeDataArtistIdentifier?.getAlbumArtistTracks(), () => Indexer.inst.mainMapAlbumArtists.valueR),
          RouteType.SUBPAGE_composerTracks => _registerAndReturn(routeDataArtistIdentifier?.getComposerTracks(), () => Indexer.inst.mainMapComposer.valueR),
          RouteType.SUBPAGE_genreTracks => _registerAndReturn(name?.getGenresTracks(), () => Indexer.inst.mainMapGenres.valueR),
          RouteType.SUBPAGE_styleTracks => _registerAndReturn(name?.getStylesTracks(), () => Indexer.inst.mainMapStyles.valueR),
          RouteType.SUBPAGE_languageTracks => _registerAndReturn(name?.getLanguagesTracks(), () => Indexer.inst.mainMapLanguages.valueR),

          RouteType.SUBPAGE_moodsTracks => _registerAndReturn(
            Indexer.inst.getTracksForMood(name),
            () {
              Indexer.inst.tracksInfoList.valueR;
              Indexer.inst.trackStatsMap.valueR;
            },
          ),
          RouteType.SUBPAGE_tagsTracks => _registerAndReturn(
            Indexer.inst.getTracksForTag(name),
            () {
              Indexer.inst.tracksInfoList.valueR;
              Indexer.inst.trackStatsMap.valueR;
            },
          ),
          RouteType.SUBPAGE_ratingTracks => _registerAndReturn(
            Indexer.inst.getTracksForRating(name),
            () {
              Indexer.inst.tracksInfoList.valueR;
              Indexer.inst.trackStatsMap.valueR;
            },
          ),
          RouteType.SUBPAGE_queueTracks => _registerAndReturn(name?.getQueue()?.tracks, () => QueueController.inst.queuesMap.valueR),
          RouteType.SUBPAGE_smartPlaylistTracks => SmartPlaylistsController.inst.smartPlaylistsMap.valueR[name]?.resolve(),
          RouteType.SUBPAGE_playlistTracks =>
            name == null ? null : _registerAndReturn(PlaylistController.inst.getPlaylist(name!)?.tracks, () => PlaylistController.inst.playlistsMap.valueR),
          RouteType.SUBPAGE_favPlaylistTracks => name == null ? null : PlaylistController.inst.favouritesPlaylist.valueR.tracks,
          RouteType.SUBPAGE_historyTracks => HistoryController.inst.historyTracksR,
          // RouteType.SUBPAGE_mostPlayedTracks => HistoryController.inst.currentMostPlayedTracks,
          RouteType.SUBPAGE_recentlyAddedTracks => _registerAndReturn(Indexer.inst.recentlyAddedTracksSorted(), () => Indexer.inst.tracksInfoList.valueR),
          _ => null,
        } ??
        [];
  }

  /// Currently Supports only [RouteType.SUBPAGE_albumTracks], [RouteType.SUBPAGE_artistTracks],
  /// [RouteType.SUBPAGE_albumArtistTracks] & [RouteType.SUBPAGE_composerTracks].
  Track? get trackOfColor {
    if (route == RouteType.SUBPAGE_albumTracks) return routeDataAlbumIdentifier?.getAlbumTracks().trackOfImage;
    if (route == RouteType.SUBPAGE_artistTracks) return routeDataArtistIdentifier?.getArtistTracks().trackOfImage;
    if (route == RouteType.SUBPAGE_albumArtistTracks) return routeDataArtistIdentifier?.getAlbumArtistTracks().trackOfImage;
    if (route == RouteType.SUBPAGE_composerTracks) return routeDataArtistIdentifier?.getComposerTracks().trackOfImage;
    return null;
  }

  NetworkArtworkInfo? get getNetworkArtworkInfo {
    if (route == RouteType.SUBPAGE_albumTracks) {
      final identifier = routeDataAlbumIdentifier;
      if (identifier == null) return null;
      return NetworkArtworkInfo.albumAutoArtist(identifier);
    }
    final artist = routeDataArtistIdentifier;
    if (artist != null) return NetworkArtworkInfo.artist(artist);
    return null;
  }

  /// Currently Supports only [RouteType.SUBPAGE_albumTracks], [RouteType.SUBPAGE_artistTracks],
  /// [RouteType.SUBPAGE_albumArtistTracks] & [RouteType.SUBPAGE_composerTracks].
  Future<void> updateColorScheme() async {
    // a delay to prevent navigation glitches
    await Future.delayed(const Duration(milliseconds: 500));

    Color? color;
    final trackToExtractFrom = trackOfColor;
    final networkArtworkInfo = getNetworkArtworkInfo;
    if (trackToExtractFrom != null || networkArtworkInfo != null) {
      color = await CurrentColor.inst.getTrackDelightnedColor(trackToExtractFrom ?? kDummyTrack, networkArtworkInfo);
    }
    CurrentColor.inst.updateCurrentColorSchemeOfSubPages(color);
  }

  Widget? toTitle(BuildContext context) {
    final textTheme = context.textTheme;
    final routeData = this.routeData;
    Widget getTextWidget(String t) => Text(
      t,
      style: textTheme.titleLarge,
    );
    Widget? finalWidget;
    bool displaySettingSearch = false;
    switch (route) {
      case RouteType.SETTINGS_page:
        displaySettingSearch = true;
        finalWidget = getTextWidget(lang.settings);
        break;
      case RouteType.SETTINGS_subpage || RouteType.PAGE_Sync:
        displaySettingSearch = true;
        finalWidget = getTextWidget(name ?? '');
        break;
      case RouteType.SEARCH_albumResults:
        finalWidget = ObxO(
          rx: SearchSortController.inst.albumSearchTemp,
          builder: (context, albums) => getTextWidget("${lang.albums} • ${albums.length}"),
        );
        break;
      case RouteType.SEARCH_albumCustomResults:
        if (routeData is List<AlbumIdentifierWrapper>) {
          final title = name ?? lang.albums;
          finalWidget = getTextWidget("$title • ${routeData.length}");
        }
        break;
      case RouteType.SEARCH_artistResults:
        if (routeData is RxList<String>) {
          finalWidget = ObxO(
            rx: routeData,
            builder: (context, artists) => getTextWidget("${lang.artists} • ${artists.length}"),
          );
        }
        break;
      case RouteType.PAGE_queue:
        finalWidget = ObxO(
          rx: QueueController.inst.totalQueuesCount,
          builder: (context, count) => getTextWidget(count == null ? lang.queues : "${lang.queues} • $count"),
        );
        break;
      case RouteType.PAGE_smartPlaylists:
        finalWidget = ObxO(
          rx: SmartPlaylistsController.inst.smartPlaylistsMap,
          builder: (context, spmap) => getTextWidget("${lang.smartPlaylists} • ${spmap.length}"),
        );
        break;
      case RouteType.PAGE_discover:
        finalWidget = getTextWidget(lang.discoverPage);
        break;
      case RouteType.PAGE_artistsMap:
        finalWidget = getTextWidget(lang.artistsMap);
        break;
      case RouteType.PAGE_memoryMap:
        finalWidget = getTextWidget(routeData is Set<Track> ? '${lang.memoryMap} • $name' : lang.memoryMap);
        break;
      case RouteType.PAGE_party:
        finalWidget = getTextWidget(lang.partyListeningParty);
        break;
      case RouteType.SUBPAGE_INDEXER_DUPLICATE_TRACKS:
        finalWidget = getTextWidget(lang.duplicatedTracks);
        break;
      case RouteType.SUBPAGE_INDEXER_FILTERED_TRACKS:
        finalWidget = getTextWidget(lang.filteredBySizeAndDuration);
        break;
      case RouteType.SUBPAGE_INDEXER_NOMEDIA_FOLDERS:
        finalWidget = getTextWidget(lang.tracksExcludedByNomedia);
        break;
      default:
        null;
    }

    return CustomAnimatedSwitcher(
      alignment: AlignmentDirectional.centerStart,
      duration: const Duration(milliseconds: 400),
      child:
          displaySettingSearch //
          ? NamidaSettingSearchBar(closedChild: finalWidget)
          : finalWidget ?? ScrollSearchController.inst.searchBarWidget,
    );
  }

  Widget _getMoreIcon(void Function()? onPressed) {
    return NamidaAppBarIcon(
      icon: Broken.more_2,
      onPressed: onPressed,
    );
  }

  Widget _getAnimatedCrossFade({required Widget child, required bool shouldShow}) {
    return AnimatedShow(
      show: shouldShow,
      isHorizontal: true,
      curve: Curves.fastEaseInToSlowEaseOut,
      duration: const Duration(milliseconds: 400),
      child: child,
    );
  }

  List<Widget> toActions({required bool isInnerPage}) {
    final shouldShowProgressPercentage = route != RouteType.SETTINGS_page && route != RouteType.SETTINGS_subpage;
    const shouldShowMissingServerDirAuth = true;

    final name = this.name;

    final queue = route == RouteType.SUBPAGE_queueTracks ? name?.getQueue() : null;

    final showMainMenu =
        route == RouteType.SUBPAGE_albumTracks ||
        route == RouteType.SUBPAGE_artistTracks ||
        route == RouteType.SUBPAGE_albumArtistTracks ||
        route == RouteType.SUBPAGE_composerTracks ||
        route == RouteType.SUBPAGE_genreTracks ||
        route == RouteType.SUBPAGE_styleTracks ||
        route == RouteType.SUBPAGE_languageTracks ||
        route == RouteType.SUBPAGE_moodsTracks ||
        route == RouteType.SUBPAGE_tagsTracks ||
        route == RouteType.SUBPAGE_ratingTracks ||
        route == RouteType.SUBPAGE_queueTracks ||
        route == RouteType.SUBPAGE_smartPlaylistTracks;

    final showPlaylistMenu =
        route == RouteType.SUBPAGE_playlistTracks ||
        route == RouteType.SUBPAGE_favPlaylistTracks ||
        route == RouteType.SUBPAGE_historyTracks ||
        route == RouteType.SUBPAGE_mostPlayedTracks;

    final shouldShowSettingsIcon =
        !showMainMenu && //
        !showPlaylistMenu &&
        !route.isOpenableFromSettings &&
        route != RouteType.PAGE_stats &&
        route != RouteType.PAGE_yourYear;

    final docsLink = this.getDocsLink();

    return <Widget>[
      const SizedBox(width: 2.0),

      _getAnimatedCrossFade(
        child: NamidaAppBarIcon(
          icon: Broken.trush_square,
          onPressed: () => NamidaOnTaps.inst.onQueuesClearIconTap(),
        ),
        shouldShow: route == RouteType.PAGE_queue,
      ),

      // -- Parsing Json Icon
      _getAnimatedCrossFade(
        child: const ParsingJsonPercentage(
          size: 30.0,
          hero: false,
        ),
        shouldShow: shouldShowProgressPercentage,
      ),

      // -- Indexer Icon
      _getAnimatedCrossFade(
        child: const IndexingPercentage(
          size: 30.0,
          hero: false,
        ),
        shouldShow: shouldShowProgressPercentage,
      ),

      // -- Videos Icon
      // _getAnimatedCrossFade(
      //   child: const VideosExtractingPercentage(
      //     size: 30.0,
      //     hero: false,
      //   ),
      //   shouldShow: shouldShowProgressPercentage,
      // ),

      _getAnimatedCrossFade(
        child: NamidaAppBarIcon(
          icon: Broken.activity,
          onPressed: () => JsonToHistoryParser.inst.showMissingEntriesDialog(),
        ),
        shouldShow: JsonToHistoryParser.inst.shouldShowMissingEntriesDialog,
      ),

      _getAnimatedCrossFade(
        child: ObxO(
          rx: MusicWebServerAuthDetails.manager.hasMissingAuthRx,
          builder: (context, missingAuth) => missingAuth
              ? NamidaAppBarIcon(
                  icon: Broken.danger,
                  onPressed: MusicWebServerAuthDetails.manager.promptFillMissingAuthDialog,
                )
              : const SizedBox(),
        ),
        shouldShow: shouldShowMissingServerDirAuth,
      ),

      ObxO(
        rx: PartyController.inst.isActive,
        builder: (context, isActive) => _getAnimatedCrossFade(
          child: NamidaAppBarIcon(
            icon: Broken.people,
            tooltip: () => lang.partyListeningParty,
            onPressed: const NamidaPartyPage().navigate,
          ),
          shouldShow: isActive && route != RouteType.PAGE_party,
        ),
      ),

      ObxO(
        rx: VersionController.inst.latestVersion,
        builder: (context, value) => _getAnimatedCrossFade(
          child: const NamidaUpdateButton(),
          shouldShow: !showMainMenu && (value?.isUpdate() ?? false),
        ),
      ),

      _getAnimatedCrossFade(
        child: NamidaRawLikeButton(
          padding: const EdgeInsets.symmetric(horizontal: 3.0),
          isLiked: queue?.isFav,
          removeConfirmationAction: lang.removeFromFavourites,
          onTap: (isLiked) async => await QueueController.inst.toggleFavButton(queue!),
        ),
        shouldShow: queue != null,
      ),

      _getAnimatedCrossFade(
        child: NamidaAppBarIcon(
          icon: Broken.sort,
          onPressed: () {
            NamidaOnTaps.inst.onPlaylistSubPageTracksSortIconTap(
              name ?? '',
              ytplc.YoutubePlaylistController.inst,
              YTSortType.values,
              (sort) => sort.toText(),
              (sort) => sort.toIcon(),
            );
          },
        ),
        shouldShow: route == RouteType.YOUTUBE_PLAYLIST_SUBPAGE || route == RouteType.YOUTUBE_LIKED_SUBPAGE,
      ),

      _getAnimatedCrossFade(
        child: HistoryJumpToDayIcon(
          considerInfoBoxPadding: true,
          controller: HistoryController.inst,
          itemExtentAndDayHeaderExtent: () => (
            itemExtent: Dimensions.inst.trackTileItemExtent,
            dayHeaderExtent: kHistoryDayHeaderHeightWithPadding,
          ),
        ),
        shouldShow: route == RouteType.SUBPAGE_historyTracks,
      ),

      _getAnimatedCrossFade(
        child: HistoryJumpToDayIcon(
          considerInfoBoxPadding: false,
          controller: YoutubeHistoryController.inst,
          itemExtentAndDayHeaderExtent: () => (
            itemExtent: Dimensions.youtubeCardItemExtent,
            dayHeaderExtent: kYoutubeHistoryDayHeaderHeightWithPadding,
          ),
        ),
        shouldShow: route == RouteType.YOUTUBE_HISTORY_SUBPAGE,
      ),

      _getAnimatedCrossFade(
        child: NamidaAppBarIcon(
          icon: Broken.gallery_export,
          tooltip: () => lang.share,
          onPressed: StatsController.inst.shareAll,
        ),
        shouldShow: route == RouteType.PAGE_stats || route == RouteType.PAGE_yourYear,
      ),

      // ---- Playlist Tracks ----
      _getAnimatedCrossFade(
        child: EnableDisablePlaylistReordering(
          playlistName: name ?? '',
          playlistManager: PlaylistController.inst,
        ),
        shouldShow: route == RouteType.SUBPAGE_playlistTracks || route == RouteType.SUBPAGE_favPlaylistTracks,
      ),

      _getAnimatedCrossFade(
        child: EnableDisablePlaylistReordering(
          playlistName: name ?? '',
          playlistManager: ytplc.YoutubePlaylistController.inst,
        ),
        shouldShow: route == RouteType.YOUTUBE_PLAYLIST_SUBPAGE || route == RouteType.YOUTUBE_LIKED_SUBPAGE,
      ),

      _getAnimatedCrossFade(
        child: NamidaAppBarIcon(
          icon: Broken.map,
          tooltip: () => lang.artistsMap,
          onPressed: () {
            final type = switch (route) {
              RouteType.SUBPAGE_albumArtistTracks => MediaType.albumArtist,
              RouteType.SUBPAGE_composerTracks => MediaType.composer,
              _ => MediaType.artist,
            };
            ArtistsMapPage(type: type, focusArtist: routeDataArtistIdentifier).navigate();
          },
        ),
        shouldShow: route == RouteType.SUBPAGE_artistTracks || route == RouteType.SUBPAGE_albumArtistTracks || route == RouteType.SUBPAGE_composerTracks,
      ),

      _getAnimatedCrossFade(
        child: _getMoreIcon(() {
          if (name == null) return;
          switch (route) {
            case RouteType.SUBPAGE_albumTracks:
              NamidaDialogs.inst.showAlbumDialog(routeDataAlbumIdentifier);
              break;
            case RouteType.SUBPAGE_artistTracks:
              NamidaDialogs.inst.showArtistDialog(routeDataArtistIdentifier, MediaType.artist);
              break;
            case RouteType.SUBPAGE_albumArtistTracks:
              NamidaDialogs.inst.showArtistDialog(routeDataArtistIdentifier, MediaType.albumArtist);
              break;
            case RouteType.SUBPAGE_composerTracks:
              NamidaDialogs.inst.showArtistDialog(routeDataArtistIdentifier, MediaType.composer);
              break;
            case RouteType.SUBPAGE_genreTracks:
              NamidaDialogs.inst.showGenreDialog(name, MediaType.genre);
              break;
            case RouteType.SUBPAGE_styleTracks:
              NamidaDialogs.inst.showGenreDialog(name, MediaType.style);
              break;
            case RouteType.SUBPAGE_languageTracks:
              NamidaDialogs.inst.showGenreDialog(name, MediaType.language);
              break;
            case RouteType.SUBPAGE_moodsTracks:
              NamidaDialogs.inst.showMoodDialog(name, tracksListInside().whereType<Track>().toList());
              break;
            case RouteType.SUBPAGE_tagsTracks:
              NamidaDialogs.inst.showTagDialog(name, tracksListInside().whereType<Track>().toList());
              break;
            case RouteType.SUBPAGE_ratingTracks:
              NamidaDialogs.inst.showRatingDialog(name, tracksListInside().whereType<Track>().toList());
              break;
            case RouteType.SUBPAGE_queueTracks:
              NamidaDialogs.inst.showQueueDialog(int.parse(name));
              break;
            case RouteType.SUBPAGE_smartPlaylistTracks:
              NamidaDialogs.inst.showSmartPlaylistDialog(SmartPlaylistsController.inst.getPlaylistForKey(name));
              break;

            default:
              null;
          }
        }),
        shouldShow: showMainMenu && name != null,
      ),

      _getAnimatedCrossFade(
        child: _getMoreIcon(() {
          if (name == null) return;
          NamidaDialogs.inst.showPlaylistDialog(name);
        }),
        shouldShow: showPlaylistMenu && name != null,
      ),

      _getAnimatedCrossFade(
        child: NamidaAppBarIcon(
          icon: Broken.message_question,
          tooltip: () => lang.guide,
          onPressed: docsLink?.launch,
        ),
        shouldShow: docsLink != null,
      ),

      // if (kDebugMode) const SnackbarTestAppBarIcon(),

      // -- Settings Icon
      _getAnimatedCrossFade(
        child: AnimatedRotation(
          duration: const Duration(milliseconds: 300),
          turns: shouldShowSettingsIcon ? 0.0 : 0.25,
          curve: Curves.easeOutQuart,
          child: NamidaAppBarIcon(
            icon: Broken.setting_2,
            onPressed: const SettingsPage().navigate,
            child: const DiscordSharingDotWrapper(
              child: SyncStatusIconWrapper(
                icon: Broken.setting_2,
                showDisconnectedDot: false,
              ),
            ),
          ),
        ),
        shouldShow: shouldShowSettingsIcon,
      ),

      const SizedBox(width: 8.0),
    ];
  }
}

extension AlbumsFromMaps on AlbumIdentifierWrapper {
  List<Track> getAlbumTracks() => Indexer.inst.mainMapAlbums.value[this.modifiedOnly()] ?? [];
  bool isSingle() => getAlbumType() == AlbumType.single;

  AlbumType getAlbumType() => albumTypeOfTracks(getAlbumTracks());

  static AlbumType albumTypeOfTracks(List<Track> tracks) => albumTypeOf(tracks, releaseTypesOfTracks(tracks));

  /// when the tracks disagree the biggest type wins, whatever they are sorted by.
  static AlbumType albumTypeOf(List<Track> tracks, Set<String> releaseTypes) {
    if (releaseTypes.isNotEmpty) {
      AlbumType? biggestType;
      for (final releaseType in releaseTypes) {
        final albumType = albumTypeOfReleaseType(releaseType);
        if (albumType == AlbumType.normal) return AlbumType.normal;
        if (biggestType != AlbumType.ep) biggestType = albumType ?? biggestType;
      }
      return biggestType ?? AlbumType.normal;
    }
    if (tracks.length == 1) {
      final track = tracks.first;
      final isAlbum = track.trackTo > 1 || track.trackNo > 1;
      if (!isAlbum) return AlbumType.single;
    }
    return AlbumType.normal;
  }

  /// null for an additional type, ex: `live`.
  static AlbumType? albumTypeOfReleaseType(String releaseTypeLower) {
    if (releaseTypeLower == 'album') return AlbumType.normal;
    if (releaseTypeLower.startsWith('single')) return AlbumType.single;
    if (releaseTypeLower.startsWith('ep')) return AlbumType.ep;
    return null;
  }

  static Set<String> releaseTypesOfTracks(List<Track> tracks) {
    final releaseTypes = <String>{};
    String lastReleaseType = '';
    for (final track in tracks) {
      final releaseType = track.releaseType;
      if (releaseType.isEmpty || releaseType == lastReleaseType) continue;
      lastReleaseType = releaseType;
      releaseTypes.addAll(splitReleaseType(releaseType));
    }
    return releaseTypes;
  }

  static List<String> splitReleaseType(String releaseType) {
    final releaseTypeLower = releaseType.toLowerCase();
    return FTagsMultiValues.splitJoined(releaseTypeLower) ?? [releaseTypeLower];
  }
}

extension ArtistTracksFromMaps on ArtistIdentifier {
  List<Track> getArtistTracks() => Indexer.inst.mainMapArtists.value[this] ?? [];

  List<Track> getArtistTracksFor(MediaType type) {
    return Indexer.inst.getArtistMapFor(type).value[this] ?? [];
  }

  List<Track> getAlbumArtistTracks() => Indexer.inst.mainMapAlbumArtists.value[this] ?? [];
  List<Track> getComposerTracks() => Indexer.inst.mainMapComposer.value[this] ?? [];

  /// an album without album artist belongs to whoever is credited on all of its tracks.
  bool isAlbumArtistOf(List<Track> albumTracks) {
    bool hasAlbumArtist = false;
    bool isOnAllTracks = true;
    for (final track in albumTracks) {
      final trExt = track.toTrackExt();
      if (trExt.hasUnknownAlbumArtist) {
        isOnAllTracks = isOnAllTracks && _isOneOf(trExt.getArtists());
        continue;
      }
      hasAlbumArtist = true;
      final albumArtists = trExt.getAlbumArtists();
      if (_isOneOf(albumArtists) || albumArtists.any(_isNamedInside)) return true;
    }
    return !hasAlbumArtist && isOnAllTracks;
  }

  bool _isOneOf(List<ArtistIdentifier> artists) {
    final key = libraryKey;
    return artists.any((artist) => artist.libraryKey == key);
  }

  /// a joined name the separators didn't split, ex: `Name & Other`.
  bool _isNamedInside(ArtistIdentifier joinedArtist) {
    final joinedName = joinedArtist.name.toLowerCase();
    bool isInside(String ownName) {
      final nameLower = ownName.toLowerCase();
      return joinedName != nameLower && joinedName.contains(nameLower);
    }

    return isInside(name) || aliases.any(isInside);
  }
}

extension TracksFromMaps on String {
  List<Track> getGenresTracks() => Indexer.inst.mainMapGenres.value[this] ?? [];
  List<Track> getStylesTracks() => Indexer.inst.mainMapStyles.value[this] ?? [];
  List<Track> getLanguagesTracks() => Indexer.inst.mainMapLanguages.value[this] ?? [];

  List<Track> getGenresTracksFor(MediaType type) {
    return Indexer.inst.getGenreMapFor(type).value[this] ?? [];
  }

  Queue? getQueue() => QueueController.inst.queuesMap.value[int.tryParse(this)];
}

extension QueueFromMap on int {
  Queue? getQueue() => QueueController.inst.queuesMap.value[this];
}

void showMinimumItemsSnack([int minimum = 1]) {
  snackyy(
    title: lang.minimumOneItem,
    message: lang.minimumOneItemSubtitle(number: minimum),
  );
}

extension InterruptionActionL10n on InterruptionAction {
  String toText() => switch (this) {
    InterruptionAction.doNothing => lang.doNothing,
    InterruptionAction.duckAudio => lang.duckAudio,
    InterruptionAction.pause => lang.pausePlayback,
  };

  IconData toIcon() => switch (this) {
    InterruptionAction.doNothing => Broken.minus_cirlce,
    InterruptionAction.duckAudio => Broken.volume_low_1,
    InterruptionAction.pause => Broken.pause_circle,
  };
}

extension InterruptionTypeL10n on InterruptionType {
  String toText() => switch (this) {
    InterruptionType.shouldPause => lang.shouldPause,
    InterruptionType.shouldDuck => lang.shouldDuck,
    InterruptionType.unknown => lang.others,
  };

  String? toSubtitle() => switch (this) {
    InterruptionType.shouldPause => lang.shouldPauseNote,
    InterruptionType.shouldDuck => lang.shouldDuckNote,
    InterruptionType.unknown => null,
  };

  IconData toIcon() => switch (this) {
    InterruptionType.shouldPause => Broken.pause_circle,
    InterruptionType.shouldDuck => Broken.volume_low_1,
    InterruptionType.unknown => Broken.status,
  };
}

extension TrackSourceL10n on TrackSource {
  String toText() => switch (this) {
    TrackSource.local => lang.local,
    TrackSource.youtube => lang.youtube,
    TrackSource.youtubeMusic => lang.youtubeMusic,
    TrackSource.lastfm => 'Last.fm',
    TrackSource.spotify => 'Spotify',
    TrackSource.listenbrainz => 'ListenBrainz',
    TrackSource.appleMusic => 'Apple Music',
  };
}

extension SyncDataItemL10n on SyncDataItem {
  String toText() => switch (this) {
    SyncDataItem.history => lang.history,
    SyncDataItem.historyYt => '${lang.history} (${lang.youtube})',
    SyncDataItem.playlists => lang.playlists,
    SyncDataItem.playlistsYt => '${lang.playlists} (${lang.youtube})',
    SyncDataItem.favourites => lang.favourites,
    SyncDataItem.favouritesYt => '${lang.favourites} (${lang.youtube})',
    SyncDataItem.stats => lang.stats,
    SyncDataItem.statsYt => '${lang.stats} (${lang.youtube})',
    SyncDataItem.latestPlayedForSource => lang.lastPlayed,
    SyncDataItem.audioConfigs => lang.audioConfigs,
    SyncDataItem.smartPlaylists => lang.smartPlaylists,
    SyncDataItem.playlistsOrder => '${lang.playlists} • ${lang.sortBy}: ${lang.custom}',
    SyncDataItem.videosPriority => '${lang.videoCache} • ${lang.priority}',
    SyncDataItem.subscriptionsYt => '${lang.subscriptions} (${lang.youtube})',
    SyncDataItem.queues => lang.queues,
    SyncDataItem.lyrics => lang.lyrics,
    SyncDataItem.videosCache => lang.videoCache,
    SyncDataItem.audiosCache => lang.audioCache,
    SyncDataItem.playlistsArtworks => '${lang.playlists} • ${lang.artworks}',
    SyncDataItem.smartPlaylistsArtworks => '${lang.smartPlaylists} • ${lang.artworks}',
    SyncDataItem.playlistsArtworksYt => '${lang.playlists} • ${lang.artworks} (${lang.youtube})',
    SyncDataItem.artworksArtists => '${lang.artworks} • ${lang.artists}',
    SyncDataItem.artworksAlbums => '${lang.artworks} • ${lang.albums}',
    SyncDataItem.thumbnailsYt => '${lang.thumbnails} (${lang.youtube})',
    SyncDataItem.thumbnailsChannelsYt => '${lang.thumbnails} • ${lang.channels} (${lang.youtube})',
    SyncDataItem.playerQueue => lang.queue,
    SyncDataItem.playback => lang.playbackSetting,
    SyncDataItem.settingsGeneral => lang.settings,
    SyncDataItem.settingsPlayer => '${lang.settings} (${lang.playbackSetting})',
    SyncDataItem.settingsYoutube => '${lang.settings} (${lang.youtube})',
  };

  IconData toIcon() => switch (this) {
    SyncDataItem.history => Broken.refresh,
    SyncDataItem.historyYt => Broken.video_play,
    SyncDataItem.playlists => Broken.music_library_2,
    SyncDataItem.playlistsYt => Broken.video_square,
    SyncDataItem.favourites => Broken.heart,
    SyncDataItem.favouritesYt => Broken.like_1,
    SyncDataItem.stats => Broken.chart_2,
    SyncDataItem.statsYt => Broken.chart,
    SyncDataItem.latestPlayedForSource => Broken.clock,
    SyncDataItem.audioConfigs => Broken.sound,
    SyncDataItem.smartPlaylists => Broken.magicpen,
    SyncDataItem.playlistsOrder => Broken.format_circle,
    SyncDataItem.videosPriority => Broken.ranking,
    SyncDataItem.subscriptionsYt => Broken.user_tick,
    SyncDataItem.queues => Broken.driver,
    SyncDataItem.lyrics => Broken.document,
    SyncDataItem.videosCache => Broken.video,
    SyncDataItem.audiosCache => Broken.audio_square,
    SyncDataItem.playlistsArtworks => Broken.image,
    SyncDataItem.smartPlaylistsArtworks => Broken.image,
    SyncDataItem.playlistsArtworksYt => Broken.image,
    SyncDataItem.artworksArtists => Broken.image,
    SyncDataItem.artworksAlbums => Broken.image,
    SyncDataItem.thumbnailsYt => Broken.image,
    SyncDataItem.thumbnailsChannelsYt => Broken.image,
    SyncDataItem.playerQueue => Broken.rotate_left_1,
    SyncDataItem.playback => Broken.play,
    SyncDataItem.settingsGeneral => Broken.setting_2,
    SyncDataItem.settingsPlayer => Broken.setting_2,
    SyncDataItem.settingsYoutube => Broken.setting_2,
  };
}

extension LibraryTabL10n on LibraryTab {
  String toText() => switch (this) {
    LibraryTab.albums => lang.albums,
    LibraryTab.tracks => lang.tracks,
    LibraryTab.tracksMusic => "${lang.tracks}: ${lang.audio}",
    LibraryTab.tracksVideos => "${lang.tracks}: ${lang.videos}",
    LibraryTab.artists => lang.artists,
    LibraryTab.genres => lang.genres,
    LibraryTab.playlists => lang.playlists,
    LibraryTab.smartPlaylists => lang.smartPlaylists,
    LibraryTab.folders => lang.folders,
    LibraryTab.foldersMusic => "${lang.folders}: ${lang.tracks}",
    LibraryTab.foldersVideos => "${lang.folders}: ${lang.videos}",
    LibraryTab.home => lang.home,
    LibraryTab.search => lang.search,
    LibraryTab.youtube => lang.youtube,
    LibraryTab.ytHome => YTHomePages.home._toLibraryTabText(),
    LibraryTab.ytMusic => YTHomePages.music._toLibraryTabText(),
    LibraryTab.ytNotifications => YTHomePages.notifications._toLibraryTabText(),
    LibraryTab.ytChannels => YTHomePages.channels._toLibraryTabText(),
    LibraryTab.ytPlaylists => YTHomePages.playlists._toLibraryTabText(),
    LibraryTab.ytDownloads => YTHomePages.downloads._toLibraryTabText(),
    LibraryTab.queues => lang.queues,
    LibraryTab.currentQueue => lang.queue,
    LibraryTab.favourites => lang.favourites,
    LibraryTab.history => lang.history,
    LibraryTab.mostPlayed => lang.mostPlayed,
    LibraryTab.moods => lang.moods,
    LibraryTab.tags => lang.tags,
    LibraryTab.languages => lang.languages,
    LibraryTab.rating => lang.rating,
    LibraryTab.stats => lang.stats,
    LibraryTab.party => lang.partyListeningParty,
  };

  String toShortText() => isGroupHead ? toText() : toVariantText();

  String toVariantText() => switch (this) {
    LibraryTab.tracks || LibraryTab.folders => lang.all,
    LibraryTab.tracksMusic => lang.audio,
    LibraryTab.foldersMusic => lang.tracks,
    LibraryTab.tracksVideos || LibraryTab.foldersVideos => lang.videos,
    _ => toText(),
  };

  IconData toIcon() => switch (this) {
    LibraryTab.albums => MediaType.album.toIcon(),
    LibraryTab.tracks => MediaType.track.toIcon(),
    LibraryTab.tracksMusic => Broken.musicnote,
    LibraryTab.tracksVideos => Broken.video_circle,
    LibraryTab.artists => Broken.profile_2user,
    LibraryTab.genres => MediaType.genre.toIcon(),
    LibraryTab.playlists => MediaType.playlist.toIcon(),
    LibraryTab.smartPlaylists => Broken.magicpen,
    LibraryTab.folders => MediaType.folder.toIcon(),
    LibraryTab.foldersMusic => MediaType.folderMusic.toIcon(),
    LibraryTab.foldersVideos => MediaType.folderVideo.toIcon(),
    LibraryTab.home => Broken.home_2,
    LibraryTab.search => Broken.search_normal_1,
    LibraryTab.youtube => Broken.video_square,
    LibraryTab.ytHome => YTHomePages.home.toIcon(),
    LibraryTab.ytMusic => YTHomePages.music.toIcon(),
    LibraryTab.ytNotifications => YTHomePages.notifications.toIcon(),
    LibraryTab.ytChannels => YTHomePages.channels.toIcon(),
    LibraryTab.ytPlaylists => YTHomePages.playlists.toIcon(),
    LibraryTab.ytDownloads => YTHomePages.downloads.toIcon(),
    LibraryTab.queues => Broken.driver,
    LibraryTab.currentQueue => Broken.row_vertical,
    LibraryTab.favourites => Broken.heart,
    LibraryTab.history => Broken.refresh,
    LibraryTab.mostPlayed => Broken.award,
    LibraryTab.moods => Broken.smileys,
    LibraryTab.tags => MediaType.tag.toIcon(),
    LibraryTab.languages => MediaType.language.toIcon(),
    LibraryTab.rating => MediaType.rating.toIcon(),
    LibraryTab.stats => Broken.chart_21,
    LibraryTab.party => Broken.people,
  };
}

extension MediaTypeL10n on MediaType {
  String toText() => switch (this) {
    MediaType.album => lang.albums,
    MediaType.track => lang.tracks,
    MediaType.artist => lang.artists,
    MediaType.albumArtist => lang.albumArtists,
    MediaType.composer => lang.composer,
    MediaType.genre => lang.genres,
    MediaType.style => lang.styles,
    MediaType.language => lang.languages,
    MediaType.playlist => lang.playlists,
    MediaType.folder => lang.folders,
    MediaType.mood => lang.moods,
    MediaType.tag => lang.tags,
    MediaType.rating => lang.rating,
    MediaType.folderMusic => "${lang.folders}: ${lang.tracks}",
    MediaType.folderVideo => "${lang.folders}: ${lang.videos}",
  };

  IconData toIcon() => switch (this) {
    MediaType.album => Broken.music_dashboard,
    MediaType.track => Broken.music_circle,
    MediaType.artist => Broken.microphone,
    MediaType.albumArtist => Broken.user_square,
    MediaType.composer => Broken.user_edit,
    MediaType.genre => Broken.buildings_2,
    MediaType.style => Broken.brush_1,
    MediaType.language => Broken.language_square,
    MediaType.playlist => Broken.music_library_2,
    MediaType.folder => Broken.folder,
    MediaType.mood => Broken.emoji_happy,
    MediaType.tag => Broken.tag,
    MediaType.rating => Broken.grammerly,
    MediaType.folderMusic => Broken.folder_2,
    MediaType.folderVideo => Broken.video_play,
  };
}

extension AlbumTypeL10n on AlbumType {
  String toText() => switch (this) {
    AlbumType.single => lang.singles,
    AlbumType.ep => lang.eps,
    AlbumType.normal => lang.albums,
  };

  IconData toIcon() => switch (this) {
    AlbumType.single => Broken.music_square,
    AlbumType.ep => Broken.music_playlist,
    AlbumType.normal => MediaType.album.toIcon(),
  };
}

extension SubpageInfoStyleL10n on SubpageInfoStyle {
  String toText() => switch (this) {
    SubpageInfoStyle.compact => 'Compact',
    SubpageInfoStyle.banner => 'Banner',
    SubpageInfoStyle.heroBanner => 'Hero Banner',
    SubpageInfoStyle.overlay => 'Overlay',
    SubpageInfoStyle.blurBackdrop => 'Blur Backdrop',
  };

  IconData toIcon() => switch (this) {
    SubpageInfoStyle.compact => Broken.element_3,
    SubpageInfoStyle.banner => Broken.card,
    SubpageInfoStyle.heroBanner => Broken.maximize_4,
    SubpageInfoStyle.overlay => Broken.layer,
    SubpageInfoStyle.blurBackdrop => Broken.blur,
  };
}

extension ArtworkCollageStyleL10n on ArtworkCollageStyle {
  String toText() => switch (this) {
    ArtworkCollageStyle.grid => 'Grid',
    ArtworkCollageStyle.denseGrid => 'Dense Grid',
    ArtworkCollageStyle.mosaic => 'Mosaic',
    ArtworkCollageStyle.fanStack => 'Fan Stack',
    ArtworkCollageStyle.flow => 'Flow',
    ArtworkCollageStyle.stack => 'Stack',
    ArtworkCollageStyle.collage => 'Collage',
  };

  IconData toIcon() => switch (this) {
    ArtworkCollageStyle.grid => Broken.grid_2,
    ArtworkCollageStyle.denseGrid => Broken.grid_1,
    ArtworkCollageStyle.mosaic => Broken.element_4,
    ArtworkCollageStyle.fanStack => Broken.note,
    ArtworkCollageStyle.flow => Broken.slider_horizontal,
    ArtworkCollageStyle.stack => Broken.cards,
    ArtworkCollageStyle.collage => Broken.picture_frame,
  };
}

extension AlbumIdentifierL10n on AlbumIdentifier {
  String toText() => switch (this) {
    AlbumIdentifier.albumName => lang.name,
    AlbumIdentifier.albumArtist => lang.albumArtist,
    AlbumIdentifier.year => lang.year,
    AlbumIdentifier.mbAlbumId => 'MusicBrainz Album ID',
    AlbumIdentifier.mbAlbumArtistId => 'MusicBrainz Album Artist ID',
  };
}

extension SortTypeL10n on SortType {
  String toText() => switch (this) {
    SortType.title => lang.title,
    SortType.album => lang.album,
    SortType.albumArtist => lang.albumArtist,
    SortType.artistsList => lang.artists,
    SortType.bitrate => lang.bitrate,
    SortType.composer => lang.composer,
    SortType.dateAdded => lang.dateAdded,
    SortType.dateModified => lang.dateModified,
    SortType.discNo => lang.discNumber,
    SortType.trackNo => lang.trackNumber,
    SortType.filename => lang.fileName,
    SortType.path => lang.path,
    SortType.duration => lang.duration,
    SortType.genresList => lang.genres,
    SortType.stylesList => lang.styles,
    SortType.sampleRate => lang.sampleRate,
    SortType.bitDepth => lang.bitDepth,
    SortType.bpm => 'BPM',
    SortType.size => lang.size,
    SortType.year => lang.year,
    SortType.rating => lang.rating,
    SortType.favourite => lang.favourites,
    SortType.shuffle => lang.random,
    SortType.shuffleDaily => '${lang.random} (${lang.daily})',
    SortType.mostPlayed => lang.mostPlayed,
    SortType.latestPlayed => lang.recentListens,
    SortType.firstListen => lang.firstListen,
    SortType.titleSort => '${lang.title} (${lang.sortBy})',
    SortType.albumSort => '${lang.album} (${lang.sortBy})',
    SortType.albumArtistSort => '${lang.albumArtist} (${lang.sortBy})',
    SortType.artistSort => '${lang.artist} (${lang.sortBy})',
    SortType.composerSort => '${lang.composer} (${lang.sortBy})',
  };

  IconData toIcon() => switch (this) {
    SortType.title => Broken.music,
    SortType.album => MediaType.album.toIcon(),
    SortType.artistsList => MediaType.artist.toIcon(),
    SortType.albumArtist => MediaType.albumArtist.toIcon(),
    SortType.genresList => MediaType.genre.toIcon(),
    SortType.stylesList => MediaType.style.toIcon(),
    SortType.composer => MediaType.composer.toIcon(),
    SortType.trackNo => Broken.hashtag,
    SortType.discNo => Broken.hashtag,
    SortType.year => Broken.calendar,
    SortType.duration => Broken.timer_1,
    SortType.dateAdded => Broken.calendar_add,
    SortType.dateModified => Broken.calendar_edit,
    SortType.rating => MediaType.rating.toIcon(),
    SortType.favourite => Broken.heart,
    SortType.bitrate => Broken.voice_cricle,
    SortType.filename => Broken.quote_up_circle,
    SortType.path => Broken.location,
    SortType.sampleRate => Broken.voice_cricle,
    SortType.bitDepth => Broken.voice_cricle,
    SortType.bpm => Broken.alarm,
    SortType.size => Broken.size,
    SortType.shuffle => Broken.shuffle,
    SortType.shuffleDaily => Broken.calendar_tick,
    SortType.mostPlayed => Broken.award,
    SortType.latestPlayed => Broken.clock,
    SortType.firstListen => Broken.calendar_search,
    SortType.titleSort => Broken.music,
    SortType.albumSort => MediaType.album.toIcon(),
    SortType.albumArtistSort => MediaType.albumArtist.toIcon(),
    SortType.artistSort => MediaType.artist.toIcon(),
    SortType.composerSort => MediaType.composer.toIcon(),
  };
}

extension YTSortTypeL10n on YTSortType {
  String toText() => switch (this) {
    YTSortType.title => lang.title,
    YTSortType.channelTitle => lang.channel,
    YTSortType.duration => lang.duration,
    YTSortType.date => lang.date,
    YTSortType.dateAdded => lang.dateAdded,
    YTSortType.shuffle => lang.random,
    YTSortType.mostPlayed => lang.mostPlayed,
    YTSortType.latestPlayed => lang.recentListens,
    YTSortType.firstListen => lang.firstListen,
  };

  IconData toIcon() => switch (this) {
    YTSortType.title => Broken.music,
    YTSortType.channelTitle => Broken.user,
    YTSortType.duration => Broken.timer_1,
    YTSortType.date => Broken.calendar,
    YTSortType.dateAdded => Broken.calendar_add,
    YTSortType.shuffle => Broken.shuffle,
    YTSortType.mostPlayed => Broken.award,
    YTSortType.latestPlayed => Broken.clock,
    YTSortType.firstListen => Broken.calendar_search,
  };
}

extension CacheVideoPriorityL10n on CacheVideoPriority {
  String toText() => switch (this) {
    CacheVideoPriority.VIP => 'VIP',
    CacheVideoPriority.high => 'High',
    CacheVideoPriority.normal => 'Normal',
    CacheVideoPriority.low => 'Low',
    CacheVideoPriority.GETOUT => 'Disable',
  };
}

extension GroupSortTypeL10n on GroupSortType {
  String toText() => switch (this) {
    GroupSortType.title => lang.title,
    GroupSortType.album => lang.album,
    GroupSortType.albumArtist => lang.albumArtist,
    GroupSortType.artistsList => lang.artist,
    GroupSortType.genresList => lang.genres,
    GroupSortType.stylesList => lang.styles,
    GroupSortType.composer => lang.composer,
    GroupSortType.label => lang.recordLabel,
    GroupSortType.releaseType => lang.releaseType,
    GroupSortType.bpm => 'BPM',
    GroupSortType.dateAdded => lang.dateAdded,
    GroupSortType.dateModified => lang.dateModified,
    GroupSortType.duration => lang.duration,
    GroupSortType.numberOfTracks => lang.numberOfTracks,
    GroupSortType.lastPlayed => lang.lastPlayed,
    GroupSortType.playCount => '${lang.totalListens} (${lang.tracks})',
    GroupSortType.firstListen => '${lang.firstListen} (${lang.tracks})',
    GroupSortType.latestPlayed => '${lang.recentListens} (${lang.tracks})',
    GroupSortType.albumsCount => lang.albumsCount,
    GroupSortType.year => lang.year,
    GroupSortType.creationDate => lang.dateCreated,
    GroupSortType.modifiedDate => lang.dateModified,
    GroupSortType.albumSort => '${lang.album} (${lang.sortBy})',
    GroupSortType.albumArtistSort => '${lang.albumArtist} (${lang.sortBy})',
    GroupSortType.artistSort => '${lang.artist} (${lang.sortBy})',
    GroupSortType.composerSort => '${lang.composer} (${lang.sortBy})',
    GroupSortType.shuffle => lang.random,
    GroupSortType.shuffleDaily => '${lang.random} (${lang.daily})',
    GroupSortType.custom => lang.custom,
  };

  IconData toIcon() => switch (this) {
    GroupSortType.title => Broken.music,
    GroupSortType.album => MediaType.album.toIcon(),
    GroupSortType.artistsList => MediaType.artist.toIcon(),
    GroupSortType.albumArtist => MediaType.albumArtist.toIcon(),
    GroupSortType.genresList => MediaType.genre.toIcon(),
    GroupSortType.stylesList => MediaType.style.toIcon(),
    GroupSortType.composer => MediaType.composer.toIcon(),
    GroupSortType.numberOfTracks => Broken.hashtag,
    GroupSortType.year => Broken.calendar,
    GroupSortType.duration => Broken.timer_1,
    GroupSortType.creationDate => Broken.calendar_add,
    GroupSortType.dateAdded => Broken.calendar_add,
    GroupSortType.dateModified => Broken.calendar_edit,
    GroupSortType.modifiedDate => Broken.calendar_edit,
    GroupSortType.label => Broken.ticket,
    GroupSortType.releaseType => Broken.cd,
    GroupSortType.bpm => Broken.alarm,
    GroupSortType.albumsCount => Broken.cards,
    GroupSortType.custom => Broken.format_circle,
    GroupSortType.shuffle => Broken.shuffle,
    GroupSortType.shuffleDaily => Broken.calendar_tick,
    GroupSortType.lastPlayed => Broken.play_circle,
    GroupSortType.playCount => Broken.award,
    GroupSortType.latestPlayed => Broken.clock,
    GroupSortType.firstListen => Broken.calendar_search,
    GroupSortType.albumSort => MediaType.album.toIcon(),
    GroupSortType.albumArtistSort => MediaType.albumArtist.toIcon(),
    GroupSortType.artistSort => MediaType.artist.toIcon(),
    GroupSortType.composerSort => MediaType.composer.toIcon(),
  };
}

extension TrackTileItemL10n on TrackTileItem {
  String toText() => switch (this) {
    TrackTileItem.none => lang.none,
    TrackTileItem.title => lang.title,
    TrackTileItem.artists => lang.artists,
    TrackTileItem.album => lang.album,
    TrackTileItem.albumArtist => lang.albumArtist,
    TrackTileItem.genres => lang.genres,
    TrackTileItem.styles => lang.styles,
    TrackTileItem.languages => lang.languages,
    TrackTileItem.composer => lang.composer,
    TrackTileItem.year => lang.year,
    TrackTileItem.bitrate => lang.bitrate,
    TrackTileItem.channels => lang.channels,
    TrackTileItem.comment => lang.comment,
    TrackTileItem.dateAdded => lang.dateAdded,
    TrackTileItem.dateModified => lang.dateModified,
    TrackTileItem.dateModifiedClock => "${lang.dateModified} (${lang.clock})",
    TrackTileItem.dateModifiedDate => "${lang.dateModified} (${lang.date})",
    TrackTileItem.discNumber => lang.discNumber,
    TrackTileItem.trackNumber => lang.trackNumber,
    TrackTileItem.duration => lang.duration,
    TrackTileItem.fileName => lang.fileName,
    TrackTileItem.fileNameWOExt => lang.fileNameWoExt,
    TrackTileItem.extension => lang.extension,
    TrackTileItem.folder => lang.folderName,
    TrackTileItem.format => lang.format,
    TrackTileItem.path => lang.path,
    TrackTileItem.sampleRate => lang.sampleRate,
    TrackTileItem.bitDepth => lang.bitDepth,
    TrackTileItem.lossless => lang.lossless,
    TrackTileItem.bpm => 'BPM',
    TrackTileItem.size => lang.size,
    TrackTileItem.rating => lang.rating,
    TrackTileItem.moods => lang.moods,
    TrackTileItem.tags => lang.tags,
    TrackTileItem.listenCount => lang.totalListens,
    TrackTileItem.latestListenDate => lang.recentListens,
    TrackTileItem.firstListenDate => lang.firstListen,
    TrackTileItem.titleSort => TagField.titleSort.toText(),
    TrackTileItem.albumSort => TagField.albumSort.toText(),
    TrackTileItem.artistSort => TagField.artistSort.toText(),
    TrackTileItem.albumArtistSort => TagField.albumArtistSort.toText(),
    TrackTileItem.composerSort => TagField.composerSort.toText(),
  };

  IconData toIcon() => switch (this) {
    TrackTileItem.none => Broken.minus_cirlce,
    TrackTileItem.title => Broken.music,
    TrackTileItem.artists => MediaType.artist.toIcon(),
    TrackTileItem.album => MediaType.album.toIcon(),
    TrackTileItem.albumArtist => MediaType.albumArtist.toIcon(),
    TrackTileItem.genres => MediaType.genre.toIcon(),
    TrackTileItem.styles => MediaType.style.toIcon(),
    TrackTileItem.languages => MediaType.language.toIcon(),
    TrackTileItem.composer => MediaType.composer.toIcon(),
    TrackTileItem.year => Broken.calendar,
    TrackTileItem.bitrate => Broken.voice_cricle,
    TrackTileItem.channels => Broken.airpods,
    TrackTileItem.comment => Broken.message_text,
    TrackTileItem.dateAdded => Broken.calendar_add,
    TrackTileItem.dateModified => Broken.calendar_edit,
    TrackTileItem.dateModifiedClock => Broken.clock,
    TrackTileItem.dateModifiedDate => Broken.calendar_edit,
    TrackTileItem.discNumber => Broken.hashtag,
    TrackTileItem.trackNumber => Broken.hashtag,
    TrackTileItem.duration => Broken.timer_1,
    TrackTileItem.fileName => Broken.quote_up_circle,
    TrackTileItem.fileNameWOExt => Broken.quote_up_circle,
    TrackTileItem.extension => Broken.document,
    TrackTileItem.folder => MediaType.folder.toIcon(),
    TrackTileItem.format => Broken.voice_cricle,
    TrackTileItem.path => Broken.location,
    TrackTileItem.sampleRate => Broken.voice_cricle,
    TrackTileItem.bitDepth => Broken.voice_cricle,
    TrackTileItem.lossless => Broken.voice_cricle,
    TrackTileItem.bpm => Broken.alarm,
    TrackTileItem.size => Broken.size,
    TrackTileItem.rating => MediaType.rating.toIcon(),
    TrackTileItem.moods => Broken.smileys,
    TrackTileItem.tags => MediaType.tag.toIcon(),
    TrackTileItem.listenCount => Broken.award,
    TrackTileItem.latestListenDate => Broken.clock,
    TrackTileItem.firstListenDate => Broken.calendar_search,
    TrackTileItem.titleSort => TagField.titleSort.toIcon(),
    TrackTileItem.albumSort => TagField.albumSort.toIcon(),
    TrackTileItem.artistSort => TagField.artistSort.toIcon(),
    TrackTileItem.albumArtistSort => TagField.albumArtistSort.toIcon(),
    TrackTileItem.composerSort => TagField.composerSort.toIcon(),
  };
}

extension QueueSourceL10n on QueueSourceEnum {
  String toText() => switch (this) {
    QueueSourceEnum.allTracksAll => lang.tracks,
    QueueSourceEnum.allTracks => lang.tracks,
    QueueSourceEnum.album => lang.album,
    QueueSourceEnum.artist => lang.artist,
    QueueSourceEnum.albumArtist => lang.albumArtist,
    QueueSourceEnum.composer => lang.composer,
    QueueSourceEnum.genre => lang.genre,
    QueueSourceEnum.style => lang.style,
    QueueSourceEnum.language => lang.language,
    QueueSourceEnum.playlist => lang.playlist,
    QueueSourceEnum.favourites => lang.favourites,
    QueueSourceEnum.history => lang.history,
    QueueSourceEnum.mostPlayed => lang.mostPlayed,
    QueueSourceEnum.folder => lang.folder,
    QueueSourceEnum.folderMusic => "${lang.folder} (${lang.tracks})",
    QueueSourceEnum.folderVideos => "${lang.folder} (${lang.videos})",
    QueueSourceEnum.search => lang.search,
    QueueSourceEnum.playerQueue => lang.queue,
    QueueSourceEnum.queuePage => lang.queues,
    QueueSourceEnum.selectedTracks => lang.selectedTracks,
    QueueSourceEnum.externalFile => lang.externalFiles,
    QueueSourceEnum.recentlyAdded => lang.recentlyAdded,
    QueueSourceEnum.smartPlaylist => lang.smartPlaylist,
    QueueSourceEnum.moods => lang.moods,
    QueueSourceEnum.tags => lang.tags,
    QueueSourceEnum.rating => lang.rating,
    QueueSourceEnum.playlistTags => lang.playlistTags,
    QueueSourceEnum.homePageItem => lang.home,
    QueueSourceEnum.others => lang.others,
  };
}

extension QueueSourceYoutubeIDL10n on QueueSourceYoutubeIDEnum {
  String toText() => switch (this) {
    QueueSourceYoutubeIDEnum.ytChannel => lang.channel,
    QueueSourceYoutubeIDEnum.ytPlaylist => lang.playlist,
    QueueSourceYoutubeIDEnum.ytSearch => lang.search,
    QueueSourceYoutubeIDEnum.ytPlayerQueue => lang.queue,
    QueueSourceYoutubeIDEnum.ytMostPlayed => lang.mostPlayed,
    QueueSourceYoutubeIDEnum.ytHistory => lang.history,
    QueueSourceYoutubeIDEnum.ytHistoryFiltered => lang.history,
    QueueSourceYoutubeIDEnum.ytFavourites => lang.favourites,
    QueueSourceYoutubeIDEnum.ytExternalLink => lang.externalFiles,
    QueueSourceYoutubeIDEnum.ytHomeFeed => lang.home,
    QueueSourceYoutubeIDEnum.ytHomePageItem => lang.home,
    QueueSourceYoutubeIDEnum.ytHashtag => lang.hashtag,
    QueueSourceYoutubeIDEnum.ytMusic => lang.music,
    QueueSourceYoutubeIDEnum.ytRelatedVideos => lang.relatedVideos,
    QueueSourceYoutubeIDEnum.ytHistoryFilteredHosted => lang.history,
    QueueSourceYoutubeIDEnum.ytSearchHosted => lang.search,
    QueueSourceYoutubeIDEnum.ytChannelHosted => lang.channel,
    QueueSourceYoutubeIDEnum.ytHistoryHosted => lang.history,
    QueueSourceYoutubeIDEnum.ytPlaylistHosted => lang.playlist,
    QueueSourceYoutubeIDEnum.ytDownloadTask => lang.downloads,
    QueueSourceYoutubeIDEnum.ytVideoEndCard => lang.video,
    QueueSourceYoutubeIDEnum.ytVideoDescription => lang.description,
    QueueSourceYoutubeIDEnum.ytNotificationsHosted => lang.notifications,
  };
}

extension TagFieldL10n on TagField {
  String toText() => switch (this) {
    TagField.title => lang.title,
    TagField.album => lang.album,
    TagField.artist => lang.artist,
    TagField.albumArtist => lang.albumArtist,
    TagField.genre => lang.genre,
    TagField.style => lang.style,
    TagField.mood => lang.mood,
    TagField.composer => lang.composer,
    TagField.comment => lang.comment,
    TagField.description => lang.description,
    TagField.synopsis => lang.synopsis,
    TagField.lyrics => lang.lyrics,
    TagField.trackNumber => lang.trackNumber,
    TagField.discNumber => lang.discNumber,
    TagField.year => lang.year,
    TagField.remixer => lang.remixer,
    TagField.trackTotal => lang.trackNumberTotal,
    TagField.discTotal => lang.discNumberTotal,
    TagField.discSubtitle => lang.discSubtitle,
    TagField.lyricist => lang.lyricist,
    TagField.language => lang.language,
    TagField.recordLabel => lang.recordLabel,
    TagField.releaseType => lang.releaseType,
    TagField.mbArtistId => 'MusicBrainz Artist ID',
    TagField.mbAlbumArtistId => AlbumIdentifier.mbAlbumArtistId.toText(),
    TagField.country => lang.country,
    TagField.bpm => 'BPM',
    TagField.musicalKey => lang.musicalKey,
    TagField.rating => lang.rating,
    TagField.tags => lang.tags,
    TagField.explicit => lang.explicit,
    TagField.titleSort => '${lang.title} (${lang.sortBy})',
    TagField.albumSort => '${lang.album} (${lang.sortBy})',
    TagField.albumArtistSort => '${lang.albumArtist} (${lang.sortBy})',
    TagField.artistSort => '${lang.artist} (${lang.sortBy})',
    TagField.composerSort => '${lang.composer} (${lang.sortBy})',
  };

  IconData toIcon() => switch (this) {
    TagField.title => Broken.music,
    TagField.album => MediaType.album.toIcon(),
    TagField.artist => MediaType.artist.toIcon(),
    TagField.albumArtist => MediaType.albumArtist.toIcon(),
    TagField.genre => MediaType.genre.toIcon(),
    TagField.style => MediaType.style.toIcon(),
    TagField.mood => MediaType.mood.toIcon(),
    TagField.composer => MediaType.composer.toIcon(),
    TagField.comment => Broken.text_block,
    TagField.description => Broken.note_text,
    TagField.synopsis => Broken.text,
    TagField.lyrics => Broken.message_text,
    TagField.trackNumber => Broken.hashtag,
    TagField.discNumber => Broken.hashtag,
    TagField.year => Broken.calendar,
    TagField.remixer => Broken.radio,
    TagField.trackTotal => Broken.hashtag,
    TagField.discTotal => Broken.hashtag,
    TagField.discSubtitle => Broken.cd,
    TagField.lyricist => Broken.pen_add,
    TagField.language => MediaType.language.toIcon(),
    TagField.recordLabel => Broken.ticket,
    TagField.releaseType => Broken.cd,
    TagField.mbArtistId => MediaType.artist.toIcon(),
    TagField.mbAlbumArtistId => MediaType.albumArtist.toIcon(),
    TagField.country => Broken.house,
    TagField.bpm => Broken.alarm,
    TagField.musicalKey => Broken.musicnote,
    TagField.rating => MediaType.rating.toIcon(),
    TagField.tags => MediaType.tag.toIcon(),
    TagField.explicit => Icons.explicit_rounded,
    TagField.titleSort => Broken.music,
    TagField.albumSort => MediaType.album.toIcon(),
    TagField.albumArtistSort => MediaType.albumArtist.toIcon(),
    TagField.artistSort => MediaType.artist.toIcon(),
    TagField.composerSort => MediaType.composer.toIcon(),
  };
}

extension ListenerTypeL10n on ListenerType {
  String toText() => switch (this) {
    ListenerType.explorer => lang.listenerExplorer,
    ListenerType.loyal => lang.listenerLoyal,
    ListenerType.nightOwl => lang.listenerNightOwl,
    ListenerType.earlyBird => lang.listenerEarlyBird,
    ListenerType.allRounder => lang.listenerAllRounder,
  };
}

extension ExplicitStatusL10n on ExplicitStatus {
  String toText() => switch (this) {
    ExplicitStatus.explicit => lang.explicit,
    ExplicitStatus.clean => lang.clean,
  };
}

extension VideoPlaybackSourceL10n on VideoPlaybackSource {
  String toText() => switch (this) {
    VideoPlaybackSource.auto => lang.auto,
    VideoPlaybackSource.youtube => lang.videoPlaybackSourceYoutube,
    VideoPlaybackSource.local => lang.videoPlaybackSourceLocal,
  };

  String toSubtitle() => switch (this) {
    VideoPlaybackSource.auto => lang.videoPlaybackSourceAutoSubtitle,
    VideoPlaybackSource.youtube => lang.videoPlaybackSourceYoutubeSubtitle,
    VideoPlaybackSource.local => lang.videoPlaybackSourceLocalSubtitle,
  };
}

extension LyricsSourceL10n on LyricsSource {
  String toText() => switch (this) {
    LyricsSource.auto => lang.auto,
    LyricsSource.local => lang.local,
    LyricsSource.internet => lang.database,
  };
}

extension EmbeddedLyricsPriorityL10n on EmbeddedLyricsPriority {
  String toText() => switch (this) {
    EmbeddedLyricsPriority.off => lang.never,
    EmbeddedLyricsPriority.onlyWhenSynced => lang.synced,
    EmbeddedLyricsPriority.always => lang.always,
  };
}

extension LyricsSaveLocationL10n on LyricsSaveLocation {
  String toText() => switch (this) {
    LyricsSaveLocation.cache => lang.cache,
    LyricsSaveLocation.trackFolder => lang.trackFolder,
    LyricsSaveLocation.customFolder => lang.lyricsFolders,
  };
}

extension LyricsProviderL10n on LyricsProvider {
  String toText() => switch (this) {
    LyricsProvider.lrclib => 'LRCLIB',
    LyricsProvider.kugou => 'KuGou',
  };
}

extension WakelockModeL10n on WakelockMode {
  String toText() => switch (this) {
    WakelockMode.none => lang.keepScreenAwakeNone,
    WakelockMode.expanded => lang.keepScreenAwakeMiniplayerExpanded,
    WakelockMode.expandedAndVideo => lang.keepScreenAwakeMiniplayerExpandedAndVideo,
  };
}

extension CrossfadeModeL10n on CrossfadeMode {
  String toText() => switch (this) {
    CrossfadeMode.standard => lang.defaultLabel,
    CrossfadeMode.smart => lang.smart,
    CrossfadeMode.beatMatched => lang.beatMatching,
  };

  IconData toIcon() => switch (this) {
    CrossfadeMode.standard => Broken.blend,
    CrossfadeMode.smart => Broken.magicpen,
    CrossfadeMode.beatMatched => Broken.buy_crypto,
  };
}

extension LocalVideoMatchingTypeL10n on LocalVideoMatchingType {
  String toText() => switch (this) {
    LocalVideoMatchingType.auto => lang.auto,
    LocalVideoMatchingType.titleAndArtist => "${lang.title} & ${lang.artist}",
    LocalVideoMatchingType.filename => lang.fileName,
    LocalVideoMatchingType.youtubeID => "${lang.fileName} (${lang.youtube})",
  };
}

extension TrackPlayModeL10n on TrackPlayMode {
  String toText() => switch (this) {
    TrackPlayMode.selectedTrack => lang.trackPlayModeSelectedOnly,
    TrackPlayMode.searchResults => lang.trackPlayModeSearchResults,
    TrackPlayMode.trackAlbum => lang.trackPlayModeTrackAlbum,
    TrackPlayMode.trackArtist => lang.trackPlayModeTrackArtist,
    TrackPlayMode.trackGenre => lang.trackPlayModeTrackGenre,
    TrackPlayMode.trackStyle => lang.trackPlayModeTrackStyle,
  };

  IconData toIcon() => switch (this) {
    TrackPlayMode.selectedTrack => Broken.music_circle,
    TrackPlayMode.searchResults => Broken.search_normal_1,
    TrackPlayMode.trackAlbum => MediaType.album.toIcon(),
    TrackPlayMode.trackArtist => MediaType.artist.toIcon(),
    TrackPlayMode.trackGenre => MediaType.genre.toIcon(),
    TrackPlayMode.trackStyle => MediaType.style.toIcon(),
  };
}

extension MostPlayedTimeRangeL10n on MostPlayedTimeRange {
  String toText() => switch (this) {
    MostPlayedTimeRange.custom => lang.custom,
    MostPlayedTimeRange.day => lang.day,
    MostPlayedTimeRange.day3 => lang.countDays(count: 3),
    MostPlayedTimeRange.week => lang.week,
    MostPlayedTimeRange.month => lang.month,
    MostPlayedTimeRange.month3 => lang.countMonths(count: 3),
    MostPlayedTimeRange.month6 => lang.countMonths(count: 6),
    MostPlayedTimeRange.year => lang.year,
    MostPlayedTimeRange.allTime => lang.allTime,
  };

  IconData toIcon() => switch (this) {
    MostPlayedTimeRange.custom => Broken.calendar_edit,
    MostPlayedTimeRange.allTime => Broken.calendar,
    MostPlayedTimeRange.day || MostPlayedTimeRange.day3 || MostPlayedTimeRange.week => Broken.calendar_1,
    MostPlayedTimeRange.month || MostPlayedTimeRange.month3 || MostPlayedTimeRange.month6 || MostPlayedTimeRange.year => Broken.calendar_2,
  };
}

extension HomePageItemsL10n on HomePageItems {
  String toText() => switch (this) {
    HomePageItems.mixes => lang.mixes,
    HomePageItems.recentListens => lang.recentListens,
    HomePageItems.topRecentListens => lang.topRecents,
    HomePageItems.lostMemories => lang.lostMemories,
    HomePageItems.recentQueues => lang.recentQueues,
    HomePageItems.recentlyAdded => lang.recentlyAdded,
    HomePageItems.recentlyAddedAlbums => lang.recentlyAddedAlbums,
    HomePageItems.recentAlbums => lang.recentAlbums,
    HomePageItems.recentArtists => lang.recentArtists,
    HomePageItems.topRecentAlbums => lang.topRecentAlbums,
    HomePageItems.topRecentArtists => lang.topRecentArtists,
    HomePageItems.forgottenAlbums => lang.forgottenAlbums,
    HomePageItems.pinned => lang.pinned,
  };

  IconData toMainIcon() => switch (this) {
    HomePageItems.mixes => Broken.scanning,
    HomePageItems.recentListens => Broken.command_square,
    HomePageItems.topRecentListens => Broken.crown_1,
    HomePageItems.lostMemories => Broken.link_21,
    HomePageItems.recentQueues => Broken.undo,
    HomePageItems.recentlyAdded || HomePageItems.recentlyAddedAlbums => Broken.back_square,
    HomePageItems.recentAlbums => Broken.undo,
    HomePageItems.recentArtists => Broken.undo,
    HomePageItems.topRecentAlbums => Broken.crown_1,
    HomePageItems.topRecentArtists => Broken.crown_1,
    HomePageItems.forgottenAlbums => Broken.link_21,
    HomePageItems.pinned => Broken.paperclip,
  };

  IconData? toIcon() => switch (this) {
    HomePageItems.mixes => null,
    HomePageItems.recentListens => null,
    HomePageItems.topRecentListens => null,
    HomePageItems.lostMemories => null,
    HomePageItems.recentQueues => Broken.driver,
    HomePageItems.recentlyAdded => null,
    HomePageItems.recentlyAddedAlbums || HomePageItems.recentAlbums || HomePageItems.topRecentAlbums || HomePageItems.forgottenAlbums => Broken.music_dashboard,
    HomePageItems.recentArtists => Broken.user,
    HomePageItems.topRecentArtists => Broken.user,
    HomePageItems.pinned => null,
  };
}

extension PinnedItemTypeL10n on PinnedItemType {
  String toText() => switch (this) {
    PinnedItemType.playlist => lang.playlists,
    PinnedItemType.smartPlaylist => lang.smartPlaylists,
  };
}

extension NotificationTapActionL10n on NotificationTapAction {
  String toText() => switch (this) {
    NotificationTapAction.openApp => lang.openApp,
    NotificationTapAction.openMiniplayer => lang.openMiniplayer,
    NotificationTapAction.openQueue => lang.openQueue,
  };
}

extension NotificationButtonUtils on NotificationButton {
  String toText() => switch (this) {
    NotificationButton.previous => lang.previous,
    NotificationButton.playPause => "${lang.play}/${lang.pause}",
    NotificationButton.next => lang.next,
    NotificationButton.favourite => lang.favourite,
    NotificationButton.stop => lang.stop,
    NotificationButton.shuffle => lang.shuffle,
    NotificationButton.repeatMode => lang.repeatMode,
    NotificationButton.seekBackward => lang.seekBackward,
    NotificationButton.seekForward => lang.seekForward,
    NotificationButton.previousChapter => lang.previousChapter,
    NotificationButton.nextChapter => lang.nextChapter,
    NotificationButton.sleepTimer => lang.sleepTimer,
    NotificationButton.stopAfterCurrent => lang.stopAfterThisTrack,
    NotificationButton.addToPlaylist => lang.addToPlaylist,
    NotificationButton.bookmark => lang.addBookmark,
  };

  IconData toIcon() => switch (this) {
    NotificationButton.previous => Broken.previous,
    NotificationButton.playPause => Broken.play,
    NotificationButton.next => Broken.next,
    NotificationButton.favourite => Broken.heart,
    NotificationButton.stop => Broken.close_circle,
    NotificationButton.shuffle => Broken.shuffle,
    NotificationButton.repeatMode => Broken.repeat,
    NotificationButton.seekBackward => Broken.backward,
    NotificationButton.seekForward => Broken.forward,
    NotificationButton.previousChapter => Broken.arrow_square_left,
    NotificationButton.nextChapter => Broken.arrow_square_right,
    NotificationButton.sleepTimer => Broken.timer_1,
    NotificationButton.stopAfterCurrent => Broken.pause_circle,
    NotificationButton.addToPlaylist => Broken.music_library_2,
    NotificationButton.bookmark => Broken.bookmark,
  };
}

extension NotificationButtonListUtils on List<NotificationButton> {
  /// play/pause can't be removed, it goes back after previous when missing.
  List<NotificationButton> ensurePlayPause() {
    if (contains(NotificationButton.playPause)) return this;
    final previousIndex = indexOf(NotificationButton.previous);
    final buttons = [...this];
    buttons.insert(previousIndex + 1, NotificationButton.playPause);
    return buttons;
  }
}

extension ShuffleButtonModeUtils on ShuffleButtonMode {
  String toText() => switch (this) {
    ShuffleButtonMode.toggle => lang.shuffleOnOff,
    ShuffleButtonMode.next => lang.shuffleNext,
    ShuffleButtonMode.all => lang.shuffleAll,
  };

  IconData? toSecondaryIcon() => switch (this) {
    ShuffleButtonMode.toggle => null,
    ShuffleButtonMode.next => Broken.forward,
    ShuffleButtonMode.all => Broken.task,
  };
}

extension OnYoutubeLinkOpenActionL10n on OnYoutubeLinkOpenAction {
  String toText() => switch (this) {
    OnYoutubeLinkOpenAction.showDownload => lang.download,
    OnYoutubeLinkOpenAction.play => lang.play,
    OnYoutubeLinkOpenAction.playNext => lang.playNext,
    OnYoutubeLinkOpenAction.playAfter => lang.playAfter,
    OnYoutubeLinkOpenAction.playLast => lang.playLast,
    OnYoutubeLinkOpenAction.addToPlaylist => lang.addToPlaylist,
    OnYoutubeLinkOpenAction.alwaysAsk => lang.alwaysAsk,
  };

  IconData toIcon() => switch (this) {
    OnYoutubeLinkOpenAction.showDownload => Broken.import,
    OnYoutubeLinkOpenAction.play => Broken.play,
    OnYoutubeLinkOpenAction.playNext => Broken.next,
    OnYoutubeLinkOpenAction.playAfter => Broken.hierarchy_square,
    OnYoutubeLinkOpenAction.playLast => Broken.play_cricle,
    OnYoutubeLinkOpenAction.addToPlaylist => Broken.music_library_2,
    OnYoutubeLinkOpenAction.alwaysAsk => Broken.message_question,
  };
}

extension OnExternalFileOpenActionL10n on OnExternalFileOpenAction {
  String toText() => switch (this) {
    OnExternalFileOpenAction.replaceQueue => '${lang.play} (${lang.replaceQueue})',
    OnExternalFileOpenAction.keepQueue => '${lang.play} (${lang.keepQueue})',
    OnExternalFileOpenAction.playNext => lang.playNext,
    OnExternalFileOpenAction.playLast => lang.playLast,
    OnExternalFileOpenAction.alwaysAsk => lang.alwaysAsk,
    OnExternalFileOpenAction.showMenu => lang.more,
  };

  IconData toIcon() => switch (this) {
    OnExternalFileOpenAction.replaceQueue => Broken.play,
    OnExternalFileOpenAction.keepQueue => Broken.additem,
    OnExternalFileOpenAction.playNext => Broken.next,
    OnExternalFileOpenAction.playLast => Broken.play_cricle,
    OnExternalFileOpenAction.alwaysAsk => Broken.message_question,
    OnExternalFileOpenAction.showMenu => Broken.more,
  };
}

extension PerformanceModeL10n on PerformanceMode {
  String toText() => switch (this) {
    PerformanceMode.highPerformance => lang.highPerformance,
    PerformanceMode.balanced => lang.balanced,
    PerformanceMode.goodLooking => lang.goodLooking,
    PerformanceMode.custom => lang.custom,
  };

  IconData toIcon() => switch (this) {
    PerformanceMode.highPerformance => Broken.activity,
    PerformanceMode.balanced => Broken.cd,
    PerformanceMode.goodLooking => Broken.buy_crypto,
    PerformanceMode.custom => Broken.candle,
  };
}

extension MiniplayerVisualizerL10n on MiniplayerVisualizer {
  String toText() => switch (this) {
    MiniplayerVisualizer.bars => lang.bars,
    MiniplayerVisualizer.mirroredBars => lang.mirroredBars,
    MiniplayerVisualizer.waves => lang.waves,
    MiniplayerVisualizer.edgeLights => lang.edgeLights,
    MiniplayerVisualizer.glow => lang.glow,
    MiniplayerVisualizer.outline => lang.outline,
    MiniplayerVisualizer.beatRings => lang.beatRings,
    MiniplayerVisualizer.reactiveParticles => lang.reactiveParticles,
  };

  IconData toIcon() => switch (this) {
    MiniplayerVisualizer.bars => Broken.chart_2,
    MiniplayerVisualizer.mirroredBars => Broken.sound,
    MiniplayerVisualizer.waves => Broken.wind_2,
    MiniplayerVisualizer.edgeLights => Broken.slider,
    MiniplayerVisualizer.glow => Broken.sun_1,
    MiniplayerVisualizer.outline => Broken.record_circle,
    MiniplayerVisualizer.beatRings => Broken.radar,
    MiniplayerVisualizer.reactiveParticles => Broken.flash_1,
  };
}

extension PlayerBackgroundL10n on PlayerBackground {
  String toText() => switch (this) {
    PlayerBackground.none => lang.none,
    PlayerBackground.artwork => lang.artwork,
    PlayerBackground.image => lang.custom,
    PlayerBackground.meshGradient => lang.meshGradient,
    PlayerBackground.ambientLights => lang.ambientLights,
    PlayerBackground.bokeh => lang.bokeh,
  };

  IconData toIcon() => switch (this) {
    PlayerBackground.none => Broken.slash,
    PlayerBackground.artwork => Broken.music_square,
    PlayerBackground.image => Broken.gallery,
    PlayerBackground.meshGradient => AmbientBackdrop.meshGradient.toIcon(),
    PlayerBackground.ambientLights => AmbientBackdrop.ambientLights.toIcon(),
    PlayerBackground.bokeh => AmbientBackdrop.bokeh.toIcon(),
  };
}

extension LyricsBackgroundL10n on LyricsBackground {
  String toText() => switch (this) {
    LyricsBackground.artwork => lang.artwork,
    LyricsBackground.ambientLights => lang.ambientLights,
    LyricsBackground.bokeh => lang.bokeh,
  };

  IconData toIcon() => switch (this) {
    LyricsBackground.artwork => Broken.music_square,
    LyricsBackground.ambientLights => AmbientBackdrop.ambientLights.toIcon(),
    LyricsBackground.bokeh => AmbientBackdrop.bokeh.toIcon(),
  };
}

extension LyricsVisualizerL10n on LyricsVisualizer {
  String toText() => switch (this) {
    LyricsVisualizer.none => lang.none,
    LyricsVisualizer.bars => lang.bars,
    LyricsVisualizer.mirroredBars => lang.mirroredBars,
    LyricsVisualizer.waves => lang.waves,
  };

  IconData toIcon() => switch (this) {
    LyricsVisualizer.none => Broken.slash,
    LyricsVisualizer.bars => MiniplayerVisualizer.bars.toIcon(),
    LyricsVisualizer.mirroredBars => MiniplayerVisualizer.mirroredBars.toIcon(),
    LyricsVisualizer.waves => MiniplayerVisualizer.waves.toIcon(),
  };
}

extension _AmbientBackdropUtils on AmbientBackdrop {
  IconData toIcon() => switch (this) {
    AmbientBackdrop.meshGradient => Broken.blend_2,
    AmbientBackdrop.ambientLights => Broken.sun_fog,
    AmbientBackdrop.bokeh => Broken.bubble,
  };
}

extension EffectThemeL10n on EffectTheme {
  String toText() => switch (this) {
    EffectTheme.auto => lang.auto,
    EffectTheme.none => lang.none,
    EffectTheme.particles => lang.particles,
    EffectTheme.fireflies => lang.fireflies,
    EffectTheme.starfield => lang.starfield,
    EffectTheme.galaxy => lang.galaxy,
    EffectTheme.aurora => lang.aurora,
    EffectTheme.deepOcean => lang.deepOcean,
    EffectTheme.rain => lang.rain,
    EffectTheme.sakura => lang.sakura,
    EffectTheme.fireworks => lang.fireworks,
    EffectTheme.halloween => lang.halloween,
    EffectTheme.christmas => lang.christmas,
    EffectTheme.ramadan => lang.ramadan,
  };

  IconData toIcon() => switch (this) {
    EffectTheme.auto => Broken.magicpen,
    EffectTheme.none => Broken.slash,
    EffectTheme.particles => Broken.buy_crypto,
    EffectTheme.fireflies => Broken.lamp_on,
    EffectTheme.starfield => Broken.star_1,
    EffectTheme.galaxy => Broken.global,
    EffectTheme.aurora => Broken.wind,
    EffectTheme.deepOcean => Broken.bubble,
    EffectTheme.rain => Broken.cloud_drizzle,
    EffectTheme.sakura => Broken.tree,
    EffectTheme.fireworks => Broken.magic_star,
    EffectTheme.halloween => Broken.ghost,
    EffectTheme.christmas => Broken.sun,
    EffectTheme.ramadan => Broken.moon,
  };
}

extension KillAppModeL10n on KillAppMode {
  String toText() => switch (this) {
    KillAppMode.never => lang.never,
    KillAppMode.ifNotPlaying => lang.ifNotPlaying,
    KillAppMode.always => lang.always,
  };
}

extension FABTypeL10n on FABType {
  String toText() => switch (this) {
    FABType.none => lang.none,
    FABType.search => lang.search,
    FABType.play || FABType.shuffle || FABType.playNext || FABType.playLast => quickPlayMode!.toText(),
  };

  IconData toIcon() => switch (this) {
    FABType.none => Broken.status,
    FABType.search => Broken.search_normal,
    FABType.play || FABType.shuffle || FABType.playNext || FABType.playLast => quickPlayMode!.toIcon(),
  };
}

extension QuickPlayModeL10n on QuickPlayMode {
  String toText() => switch (this) {
    QuickPlayMode.play => lang.play,
    QuickPlayMode.shuffle => lang.shuffle,
    QuickPlayMode.playNext => lang.playNext,
    // QuickPlayMode.playAfter => lang.playAfter,
    QuickPlayMode.playLast => lang.playLast,
  };

  IconData toIcon() => switch (this) {
    QuickPlayMode.play => Broken.play,
    QuickPlayMode.shuffle => Broken.shuffle,
    QuickPlayMode.playNext => Broken.next,
    // QuickPlayMode.playAfter => Broken.hierarchy_square,
    QuickPlayMode.playLast => Broken.play_cricle,
  };
}

extension QuickPlayModeUtils on QuickPlayMode {
  Future<void> execute(List<Selectable> tracks, QueueSourceBase source, {HomePageItems? homePageItem}) async {
    switch (this) {
      case QuickPlayMode.play:
        await Player.inst.playOrPause(0, tracks, source, homePageItem: homePageItem);
      case QuickPlayMode.shuffle:
        await Player.inst.playOrPause(0, tracks, source, shuffle: true, homePageItem: homePageItem);
      case QuickPlayMode.playNext:
        await Player.inst.addToQueue(tracks, insertNext: true);
      // case QuickPlayMode.playAfter:
      //   await Player.inst.addToQueue(tracks, insertAfterLatest: true);
      case QuickPlayMode.playLast:
        await Player.inst.addToQueue(tracks);
    }
  }
}

extension YTHomeSourceL10n on YTHomeSource {
  String toText() => switch (this) {
    YTHomeSource.local => lang.local,
    YTHomeSource.youtube => lang.youtube,
    YTHomeSource.youtubeMusic => lang.youtubeMusic,
  };

  IconData toIcon() => switch (this) {
    YTHomeSource.local => Broken.driver,
    YTHomeSource.youtube => Broken.video_square,
    YTHomeSource.youtubeMusic => Broken.music_circle,
  };
}

extension YoutiPieOperationL10n on YoutiPieOperation {
  String toText() => switch (this) {
    YoutiPieOperation.fetchFeed || YoutiPieOperation.fetchFeedNext => lang.home,
    YoutiPieOperation.fetchHistory || YoutiPieOperation.fetchHistoryNext || YoutiPieOperation.addVideoToHistory => lang.history,
    YoutiPieOperation.hideNotification || //
    YoutiPieOperation.optOutNotifications ||
    YoutiPieOperation.changeChannelNotificationStatus => '${lang.configure} (${lang.notifications})',
    YoutiPieOperation.changeChannelSubscriptionStatus => lang.subscribe,
    YoutiPieOperation.editPlaylist => '${lang.edit} (${lang.playlist})',
    YoutiPieOperation.createPlaylist => lang.createNewPlaylist,
    YoutiPieOperation.deletePlaylist => lang.deletePlaylist,
    YoutiPieOperation.getPlaylistsForVideo || YoutiPieOperation.addRemoveVideosPlaylist => lang.addToPlaylist,
    YoutiPieOperation.addHostedPlaylistToLibrary => lang.saveToLibrary,
    YoutiPieOperation.removeHostedPlaylistFromLibrary => lang.removeFromLibrary,
    YoutiPieOperation.createComment || YoutiPieOperation.editComment || YoutiPieOperation.deleteComment => lang.comment,
    YoutiPieOperation.createReply || YoutiPieOperation.editReply || YoutiPieOperation.deleteReply => lang.reply,
    YoutiPieOperation.changeVideoLikeStatus => lang.like,
    YoutiPieOperation.changeCommentLikeStatus || YoutiPieOperation.changeReplyLikeStatus => '${lang.like} (${lang.comment})',
    _ => name,
  };
}

extension YTHomePagesL10n on YTHomePages {
  String toText() => switch (this) {
    YTHomePages.home => lang.home,
    YTHomePages.music => lang.music,
    YTHomePages.notifications => lang.notifications,
    YTHomePages.channels => lang.channels,
    YTHomePages.playlists => lang.playlists,
    YTHomePages.downloads => lang.downloads,
  };

  String _toLibraryTabText() => '${toText()} (${lang.youtube})';

  IconData toIcon() => switch (this) {
    YTHomePages.home => Broken.home_1,
    YTHomePages.music => Broken.music_dashboard,
    YTHomePages.notifications => Broken.notification_bing,
    YTHomePages.channels => Broken.profile_2user,
    YTHomePages.playlists => Broken.music_library_2,
    YTHomePages.downloads => Broken.import,
  };
}

extension TrackSearchFilterL10n on TrackSearchFilter {
  String toText() => switch (this) {
    TrackSearchFilter.filename => lang.fileName,
    TrackSearchFilter.folder => lang.folder,
    TrackSearchFilter.title => lang.title,
    TrackSearchFilter.album => lang.album,
    TrackSearchFilter.artist => lang.artist,
    TrackSearchFilter.albumartist => lang.albumArtist,
    TrackSearchFilter.genre => lang.genre,
    TrackSearchFilter.style => lang.style,
    TrackSearchFilter.language => lang.language,
    TrackSearchFilter.composer => lang.composer,
    TrackSearchFilter.comment => lang.comment,
    TrackSearchFilter.description => lang.description,
    TrackSearchFilter.year => lang.year,
    TrackSearchFilter.moods => lang.moods,
    TrackSearchFilter.tags => lang.tags,
    TrackSearchFilter.lyrics => lang.lyrics,
  };

  IconData toIcon() => switch (this) {
    TrackSearchFilter.filename => SortType.filename.toIcon(),
    TrackSearchFilter.folder => MediaType.folder.toIcon(),
    TrackSearchFilter.title => TagField.title.toIcon(),
    TrackSearchFilter.album => TagField.album.toIcon(),
    TrackSearchFilter.artist => TagField.artist.toIcon(),
    TrackSearchFilter.albumartist => TagField.albumArtist.toIcon(),
    TrackSearchFilter.genre => TagField.genre.toIcon(),
    TrackSearchFilter.style => TagField.style.toIcon(),
    TrackSearchFilter.language => TagField.language.toIcon(),
    TrackSearchFilter.composer => TagField.composer.toIcon(),
    TrackSearchFilter.comment => TagField.comment.toIcon(),
    TrackSearchFilter.description => TagField.description.toIcon(),
    TrackSearchFilter.year => TagField.year.toIcon(),
    TrackSearchFilter.moods => TagField.mood.toIcon(),
    TrackSearchFilter.tags => TagField.tags.toIcon(),
    TrackSearchFilter.lyrics => TagField.lyrics.toIcon(),
  };
}

extension VibrationTypeL10n on VibrationType {
  String toText() => switch (this) {
    VibrationType.none => lang.none,
    VibrationType.vibration => lang.vibration,
    VibrationType.haptic_feedback => lang.hapticFeedback,
  };

  IconData toIcon() => switch (this) {
    VibrationType.none => Broken.slash,
    VibrationType.vibration => Broken.alarm,
    VibrationType.haptic_feedback => Broken.wind_2,
  };
}

extension ReplayGainTypeL10n on ReplayGainType {
  String toText() => switch (this) {
    ReplayGainType.off => lang.none,
    ReplayGainType.platform_default => lang.defaultLabel,
    ReplayGainType.loudness_enhancer => lang.loudnessEnhancer,
    ReplayGainType.volume => lang.volume,
  };
}

extension EqualizerBandTypeL10n on EqualizerBandType {
  String toText() => switch (this) {
    EqualizerBandType.peak => lang.eqPeak,
    EqualizerBandType.lowShelf => lang.eqLowShelf,
    EqualizerBandType.highShelf => lang.eqHighShelf,
    EqualizerBandType.lowPass => lang.eqLowPass,
    EqualizerBandType.highPass => lang.eqHighPass,
    EqualizerBandType.bandPass => lang.eqBandPass,
    EqualizerBandType.notch => lang.eqNotch,
    EqualizerBandType.allPass => lang.eqAllPass,
  };
}

extension EqualizerChannelL10n on EqualizerChannel {
  String toText() => switch (this) {
    EqualizerChannel.all => lang.all,
    EqualizerChannel.left => lang.left,
    EqualizerChannel.right => lang.right,
  };
}

extension AudioOutputDeviceTypeUtils on AudioOutputDeviceType {
  IconData toIcon() => switch (this) {
    AudioOutputDeviceType.speaker => Broken.speaker,
    AudioOutputDeviceType.wired => Broken.headphone,
    AudioOutputDeviceType.bluetooth => Broken.bluetooth,
    AudioOutputDeviceType.usb => Broken.cpu,
    AudioOutputDeviceType.digital => Broken.monitor,
    AudioOutputDeviceType.other => Broken.radar_1,
  };
}

extension AudioOutputForcedOffCauseUtils on AudioOutputForcedOffCause {
  String toText() => switch (this) {
    AudioOutputForcedOffCause.bitPerfect => lang.bitPerfect,
    AudioOutputForcedOffCause.usbDirect => lang.usbDirect,
    AudioOutputForcedOffCause.exclusiveMode => lang.exclusiveMode,
  };

  IconData toIcon() => switch (this) {
    AudioOutputForcedOffCause.bitPerfect => Broken.flash,
    AudioOutputForcedOffCause.usbDirect => Broken.cpu,
    AudioOutputForcedOffCause.exclusiveMode => Broken.lock,
  };

  bool isAvailable() => switch (this) {
    AudioOutputForcedOffCause.bitPerfect => true,
    AudioOutputForcedOffCause.usbDirect => Platform.isAndroid,
    AudioOutputForcedOffCause.exclusiveMode => NamidaFeaturesVisibility.showExclusiveMode,
  };
}

extension AudioOutputForcedOffUtils on AudioOutputForcedOff {
  String toText() => switch (this) {
    AudioOutputForcedOff.equalizer => lang.equalizer,
    AudioOutputForcedOff.loudnessEnhancer => lang.loudnessEnhancer,
    AudioOutputForcedOff.speed => lang.speed,
    AudioOutputForcedOff.pitch => lang.pitch,
    AudioOutputForcedOff.skipSilence => lang.skipSilence,
    AudioOutputForcedOff.monoAudio => lang.monoAudio,
    AudioOutputForcedOff.soundEffects => lang.soundEffects,
    AudioOutputForcedOff.volume => lang.volume,
    AudioOutputForcedOff.fadeOnPlayPause => lang.fadeOnPlayPause,
    AudioOutputForcedOff.crossfade => lang.crossfade,
    AudioOutputForcedOff.systemEffects => lang.systemAudioEffects,
    AudioOutputForcedOff.systemVolume => '${lang.volumeKeys} (${lang.someDacs})',
    AudioOutputForcedOff.otherSounds => lang.otherAppsSounds,
  };

  bool isAvailable() => switch (this) {
    AudioOutputForcedOff.equalizer => NamidaFeaturesVisibility.equalizerAvailable,
    AudioOutputForcedOff.loudnessEnhancer => NamidaFeaturesVisibility.loudnessEnhancerAvailable,
    AudioOutputForcedOff.skipSilence => NamidaFeaturesVisibility.skipSilenceAvailable,
    AudioOutputForcedOff.soundEffects => NamidaFeaturesVisibility.soundEffectsAvailable,
    AudioOutputForcedOff.systemEffects || AudioOutputForcedOff.systemVolume => Platform.isAndroid,
    _ => true,
  };
}

extension SoundEffectTypeUtils on SoundEffectType {
  String toText() => switch (this) {
    SoundEffectType.crossfeed => lang.crossfeed,
    SoundEffectType.virtualSurround => lang.virtualSurround,
    SoundEffectType.echo => lang.echo,
    SoundEffectType.chorus => lang.chorus,
    SoundEffectType.autoPan => lang.autoPan,
    SoundEffectType.compressor => lang.compressor,
    SoundEffectType.instrumental => lang.instrumental,
    SoundEffectType.bassEnhancer => lang.bassEnhancer,
    SoundEffectType.tubeWarmth => lang.tubeWarmth,
    SoundEffectType.reverb => lang.reverb,
  };

  IconData toIcon() => switch (this) {
    SoundEffectType.crossfeed => Broken.headphone,
    SoundEffectType.virtualSurround => Broken.alarm,
    SoundEffectType.echo => Broken.radar_1,
    SoundEffectType.chorus => Broken.voice_cricle,
    SoundEffectType.autoPan => Broken.d_rotate,
    SoundEffectType.compressor => Broken.pharagraphspacing,
    SoundEffectType.instrumental => Broken.microphone_slash,
    SoundEffectType.bassEnhancer => Broken.speaker,
    SoundEffectType.tubeWarmth => Broken.lamp_on,
    SoundEffectType.reverb => Broken.airdrop,
  };
}

extension LibraryImageSourceL10n on LibraryImageSource {
  String toText() => switch (this) {
    LibraryImageSource.local => lang.local,
    LibraryImageSource.cache => lang.cache,
    LibraryImageSource.lastfm => 'last.fm',
  };

  IconData toIcon() => switch (this) {
    LibraryImageSource.local => Broken.music_library_2,
    LibraryImageSource.cache => Broken.gallery,
    LibraryImageSource.lastfm => Broken.cloud,
  };
}

extension SetMusicAsActionL10n on SetMusicAsAction {
  String toText() => switch (this) {
    SetMusicAsAction.ringtone => lang.ringtone,
    SetMusicAsAction.notification => lang.notification,
    SetMusicAsAction.alarm => lang.alarm,
  };
}

extension PlaylistAddDuplicateActionL10n on PlaylistAddDuplicateAction {
  String toText() => switch (this) {
    PlaylistAddDuplicateAction.justAddEverything => lang.addAll,
    PlaylistAddDuplicateAction.addAllAndRemoveOldOnes => lang.addAllAndRemoveOldOnes,
    PlaylistAddDuplicateAction.addOnlyMissing => lang.addOnlyMissing,
    PlaylistAddDuplicateAction.mergeAndSortByAddedDate => '${lang.merge} + ${lang.sortBy}: ${lang.dateAdded}',
    PlaylistAddDuplicateAction.deleteAndCreateNewPlaylist => '${lang.deletePlaylist} + ${lang.createNewPlaylist}',
  };
}

extension PlaylistTagsSelectionL10n on PlaylistTagsSelection {
  /// ex: `gym + rock - live`
  String toText() {
    final includedText = included.map((e) => e.toText()).join(' + ');
    if (excluded.isEmpty) return includedText;
    final excludedText = excluded.map((e) => e.toText()).join(' - ');
    return '$includedText - $excludedText';
  }
}

extension PlaylistTagKeyL10n on PlaylistTagKey {
  String toText() {
    final key = this;
    return switch (key) {
      PlaylistUserTag() => key.path,
      PlaylistVirtualTag() => key.toVirtualText(),
    };
  }
}

extension PlaylistVirtualTagL10n on PlaylistVirtualTag {
  String toVirtualText() => switch (this) {
    PlaylistVirtualTag.pinned => lang.pinned,
    PlaylistVirtualTag.untagged => lang.untagged,
    PlaylistVirtualTag.m3u => lang.m3uPlaylist,
    PlaylistVirtualTag.remote => lang.server,
  };

  IconData toIcon() => switch (this) {
    PlaylistVirtualTag.pinned => Broken.paperclip,
    PlaylistVirtualTag.untagged => Broken.tag_cross,
    PlaylistVirtualTag.m3u => Broken.music_filter,
    PlaylistVirtualTag.remote => Broken.cloud,
  };
}

extension YTSeekActionModeL10n on YTSeekActionMode {
  String toText() => switch (this) {
    YTSeekActionMode.none => lang.none,
    YTSeekActionMode.minimizedMiniplayer => lang.minimizedMiniplayer,
    YTSeekActionMode.expandedMiniplayer => lang.expandedMiniplayer,
    YTSeekActionMode.all => lang.all,
  };
}

extension YTHorizontalDragModeL10n on YTHorizontalDragMode {
  String toText() => switch (this) {
    YTHorizontalDragMode.never => lang.never,
    YTHorizontalDragMode.expandedMiniplayer => lang.expandedMiniplayer,
    YTHorizontalDragMode.fullscreen => lang.fullscreen,
    YTHorizontalDragMode.always => lang.always,
  };
}

extension CommentsSortTypeL10n on CommentsSortType {
  String toText() => switch (this) {
    CommentsSortType.top => lang.top,
    CommentsSortType.newest => lang.newest,
  };
}

extension ChannelNotificationsL10n on ChannelNotifications {
  String toText() => switch (this) {
    ChannelNotifications.all => lang.all,
    ChannelNotifications.personalized => lang.personalized,
    ChannelNotifications.none => lang.none,
  };
}

extension YTVisibleShortPlacesL10n on YTVisibleShortPlaces {
  String toText() => switch (this) {
    YTVisibleShortPlaces.homeFeed => lang.home,
    YTVisibleShortPlaces.relatedVideos => lang.relatedVideos,
    YTVisibleShortPlaces.history => lang.history,
    YTVisibleShortPlaces.search => lang.search,
  };
}

extension YTVisibleMixesPlacesL10n on YTVisibleMixesPlaces {
  String toText() => switch (this) {
    YTVisibleMixesPlaces.homeFeed => lang.home,
    YTVisibleMixesPlaces.relatedVideos => lang.relatedVideos,
    YTVisibleMixesPlaces.search => lang.search,
  };
}

extension PlaylistPrivacyL10n on PlaylistPrivacy {
  String toText() => switch (this) {
    PlaylistPrivacy.public => lang.public,
    PlaylistPrivacy.unlisted => lang.unlisted,
    PlaylistPrivacy.private => lang.private,
  };
}

extension DownloadNotificationsL10n on DownloadNotifications {
  String toText() => switch (this) {
    DownloadNotifications.disableAll => lang.disableAll,
    DownloadNotifications.showAll => lang.showAll,
    DownloadNotifications.showFailedOnly => lang.showFailedOnly,
  };
}

extension PlayerRepeatModeL10n on PlayerRepeatMode {
  IconData toMainIcon() => switch (this) {
    PlayerRepeatMode.none => Broken.repeate_music,
    PlayerRepeatMode.one => Broken.repeate_one,
    PlayerRepeatMode.all => Broken.repeat,
    PlayerRepeatMode.allShuffle => Broken.repeat,
    // PlayerRepeatMode.shuffle => Broken.shuffle,
    PlayerRepeatMode.forNtimes => Broken.status,
  };

  // IconData? toSecondaryIcon({bool shuffleReflectInQueue = false}) => switch (this) {
  IconData? toSecondaryIcon() => switch (this) {
    PlayerRepeatMode.none => null,
    PlayerRepeatMode.one => null,
    PlayerRepeatMode.all => null,
    PlayerRepeatMode.allShuffle => Broken.shuffle,
    // PlayerRepeatMode.shuffle => shuffleReflectInQueue ? Broken.task : null,
    PlayerRepeatMode.forNtimes => null,
  };
}

extension ThemeModeL10n on ThemeMode {
  IconData toIcon() => switch (this) {
    ThemeMode.light => Broken.sun_1,
    ThemeMode.dark => Broken.moon,
    ThemeMode.system => Broken.autobrightness,
  };
}

extension WebhookEventL10n on WebhookEvent {
  String toText() => switch (this) {
    WebhookEvent.trackChanged => 'Track changed',
    WebhookEvent.play => lang.play,
    WebhookEvent.pause => lang.pause,
    WebhookEvent.favouriteChanged => lang.favourite,
  };
}

extension WebhookEventUtils on WebhookEvent {
  IconData toIcon() => switch (this) {
    WebhookEvent.trackChanged => Broken.music,
    WebhookEvent.play => Broken.play,
    WebhookEvent.pause => Broken.pause,
    WebhookEvent.favouriteChanged => Broken.heart,
  };
}

extension DiscordPresenceStatusL10n on DiscordPresenceStatus {
  String? toText() => switch (this) {
    DiscordPresenceStatus.idle => null,
    DiscordPresenceStatus.connecting => lang.partyStatusConnecting,
    DiscordPresenceStatus.connected => lang.partyStatusConnected,
    DiscordPresenceStatus.unreachable => lang.couldNotConnectToName(name: 'Discord'),
  };
}

extension PipContentL10n on PipContent {
  String toText() => switch (this) {
    PipContent.video => lang.video,
    PipContent.lyrics => lang.lyrics,
    PipContent.artwork => lang.artwork,
  };
}

extension PipContentUtils on PipContent {
  IconData toIcon() => switch (this) {
    PipContent.video => Broken.video,
    PipContent.lyrics => Broken.message_text,
    PipContent.artwork => Broken.gallery,
  };
}

extension LyricsIntegrationL10n on LyricsIntegration {
  String toText() => switch (this) {
    LyricsIntegration.lyricInfo => 'ColorOS & HyperLyric',
    LyricsIntegration.superLyric => 'SuperLyric',
    LyricsIntegration.flymeTicker => 'Flyme & Lyricon',
    LyricsIntegration.menuBar => 'macOS menu bar',
    LyricsIntegration.liveActivity => 'Live Activity',
    LyricsIntegration.mpris => 'MPRIS',
  };
}

extension LyricsViewL10n on LyricsView {
  String toText() => switch (this) {
    LyricsView.simpleLine => lang.simpleLine,
    LyricsView.normal => lang.normalView,
    LyricsView.expanded => lang.expandedView,
    LyricsView.mini => lang.miniLyricsWindow,
  };

  IconData toIcon() => switch (this) {
    LyricsView.simpleLine => Broken.text_block,
    LyricsView.normal || LyricsView.mini => Broken.message_text,
    LyricsView.expanded => Broken.maximize_4,
  };
}

extension LyricsEffectL10n on LyricsEffect {
  String toText() => switch (this) {
    LyricsEffect.focalScale => lang.shrinkFarLines,
    LyricsEffect.depthBlur => lang.blurFarLines,
    LyricsEffect.springPop => lang.lineBounce,
    LyricsEffect.interludeDots => lang.waitingDots,
    LyricsEffect.seekGlide => lang.smoothSeeking,
    LyricsEffect.lineReveal => lang.quickLineFill,
    LyricsEffect.accentTint => lang.artworkColor,
    LyricsEffect.glow => lang.glow,
    LyricsEffect.wordBump => lang.wordZoom,
    LyricsEffect.shimmer => lang.shine,
    LyricsEffect.feather => lang.softEdge,
    LyricsEffect.untimedLineSweep => lang.slowLineFill,
  };

  IconData toIcon() => switch (this) {
    LyricsEffect.focalScale => Broken.size,
    LyricsEffect.depthBlur => Broken.blur,
    LyricsEffect.springPop => Broken.flash_1,
    LyricsEffect.interludeDots => Broken.more,
    LyricsEffect.seekGlide => Broken.scroll,
    LyricsEffect.lineReveal => Broken.eye,
    LyricsEffect.accentTint => Broken.colorfilter,
    LyricsEffect.glow => Broken.lamp_on,
    LyricsEffect.wordBump => Broken.text,
    LyricsEffect.shimmer => Broken.magic_star,
    LyricsEffect.feather => Broken.blend,
    LyricsEffect.untimedLineSweep => Broken.textalign_justifyleft,
  };
}

extension MiniLyricsLayoutL10n on MiniLyricsLayout {
  String toText() => switch (this) {
    MiniLyricsLayout.current => lang.currentLine,
    MiniLyricsLayout.currentAndNext => lang.currentAndNext,
    MiniLyricsLayout.alternating => lang.alternating,
    MiniLyricsLayout.scrolling => lang.scrolling,
  };

  IconData toIcon() => switch (this) {
    MiniLyricsLayout.current => Broken.text,
    MiniLyricsLayout.currentAndNext => Broken.row_vertical,
    MiniLyricsLayout.alternating => Broken.arrange_square,
    MiniLyricsLayout.scrolling => Broken.scroll,
  };
}

extension LyricsIntegrationUtils on LyricsIntegration {
  IconData toIcon() => switch (this) {
    LyricsIntegration.lyricInfo => Broken.mobile,
    LyricsIntegration.superLyric => Broken.status,
    LyricsIntegration.flymeTicker => Broken.notification_status,
    LyricsIntegration.menuBar => Broken.monitor,
    LyricsIntegration.liveActivity => Broken.lock,
    LyricsIntegration.mpris => Broken.music_dashboard,
  };
}

extension RomanizationScriptL10n on RomanizationScript {
  String toText() => switch (this) {
    RomanizationScript.japanese => '日本語 (Japanese)',
    RomanizationScript.chinese => '中文 (Chinese)',
    RomanizationScript.korean => '한국어 (Korean)',
    RomanizationScript.greek => 'Ελληνικά (Greek)',
    RomanizationScript.cyrillic => 'Кириллица (Cyrillic)',
    RomanizationScript.armenian => 'Հայերեն (Armenian)',
    RomanizationScript.georgian => 'ქართული (Georgian)',
    RomanizationScript.devanagari => 'देवनागरी (Devanagari)',
    RomanizationScript.gurmukhi => 'ਪੰਜਾਬੀ (Punjabi)',
  };
}

extension PlayableBookmarkRoleL10n on PlayableBookmarkRole {
  String toText() => switch (this) {
    PlayableBookmarkRole.start => lang.start,
    PlayableBookmarkRole.end => lang.stop,
  };

  IconData toIcon() => switch (this) {
    PlayableBookmarkRole.start => Broken.play_circle,
    PlayableBookmarkRole.end => Broken.stop_circle,
  };
}

extension MemoryMapViewL10n on MemoryMapView {
  String toText() => switch (this) {
    MemoryMapView.months => lang.months,
    MemoryMapView.weeks => lang.weeks,
    MemoryMapView.groups => lang.playedTogether,
  };

  IconData toIcon() => switch (this) {
    MemoryMapView.months => Broken.grid_2,
    MemoryMapView.weeks => Broken.grid_1,
    MemoryMapView.groups => Broken.hierarchy_3,
  };
}

extension HistoryItemsGroupingL10n on HistoryItemsGrouping {
  String toText() => switch (this) {
    HistoryItemsGrouping.none => lang.none,
    HistoryItemsGrouping.successive => lang.successive,
    HistoryItemsGrouping.sameDay => lang.daily,
  };

  IconData toIcon() => switch (this) {
    HistoryItemsGrouping.none => Broken.layer,
    HistoryItemsGrouping.successive => Broken.blend_2,
    HistoryItemsGrouping.sameDay => Broken.calendar_tick,
  };
}
