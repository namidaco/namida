// by claude
import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart' show TextTrack;
import 'package:lrc/lrc.dart';
import 'package:youtipie/class/streams/video_streams_result.dart';

import 'package:namida/class/file_parts.dart';
import 'package:namida/class/subtitle_cue.dart';
import 'package:namida/class/subtitle_track.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

/// who draws the current subtitle.
enum SubtitleRenderMode {
  /// nothing selected.
  none,

  /// the player draws it itself, mpv with libass keeps the original ass styling & positioning.
  playerInternal,

  /// the player reports the current cue text, see [Subtitles.playerText].
  playerText,

  /// parsed on our side, see [Subtitles.currentSubtitle].
  lrc,

  /// parsed on our side, keeping youtube's colors & karaoke, see [Subtitles.currentStyledSubtitle].
  styled,

  /// the current lyrics, drawn like the lyrics line, see [SubtitleTrackLyrics].
  lyrics,
}

/// tracks come from 4 places: the player demuxer (embedded), sidecar files next to local media,
/// youtube captions and the current lyrics. the player owns whatever selection it was given and re-applies it on
/// reloads, so this controller only decides *what* to select and never re-applies on its own.
///
/// the player keeps reporting the previous item's embedded tracks until the new one loads, and
/// those reports can even land after the new item started loading, so nothing embedded is trusted
/// blindly: a selection is dropped as soon as the player reports a list that doesn't carry it.
class Subtitles {
  static Subtitles get inst => _instance;
  static final Subtitles _instance = Subtitles._internal();
  Subtitles._internal();

  /// lyrics-style parsed subtitle, only used when [renderMode] is [SubtitleRenderMode.lrc].
  final currentSubtitle = Rxn<Lrc>();

  /// styled cues, only used when [renderMode] is [SubtitleRenderMode.styled].
  final currentStyledSubtitle = Rxn<SubtitleCues>();

  /// sidecar files/embedded/youtube/lyrics in that order, null until the item was looked up.
  final availableTracks = Rxn<List<SubtitleTrack>>();

  final selectedTrack = Rxn<SubtitleTrack>();

  final renderMode = SubtitleRenderMode.none.obs;

  /// cheap heuristic, tells wether the button should be displayed at all.
  final canHaveSubtitles = false.obs;

  /// a selection is being applied.
  final isLoading = false.obs;

  RxBaseCore<String?> get playerText => Player.inst.subtitleText;

  static const _fetchTimeout = Duration(seconds: 20);

  Playable? _currentItem;

  /// invalidates in-flight selections.
  int _operationId = 0;

  /// set while the selection came from [_maybeAutoSelect], null for manual picks.
  int? _autoSelectedPriorityIndex;

  /// invalidates in-flight lookups.
  int _discoveryId = 0;

  /// embedded tracks reported by the player for the current item.
  List<TextTrack>? _playerTracks;

  /// sidecar files or youtube captions, null until looked up.
  List<SubtitleTrack>? _itemTracks;

  /// the player was given a selection, it has to be told to drop it on item change.
  bool _playerHoldsSelection = false;

  /// what the player reported for the previous item, telling it to drop its selection makes it
  /// report them once more. cleared once it reports anything else.
  List<TextTrack>? _staleTracks;

  void initialize() {
    YoutubeInfoController.current.currentYTStreams.addListener(_onYTStreamsChanged);
    VideoController.inst.currentVideo.addListener(_onLocalVideoChanged);
    Player.inst.textTracks.addListener(_onPlayerTextTracksChanged);
    Lyrics.inst.currentLyricsLRC.addListener(_onLyricsChanged);
  }

  Future<void> onItemChange(Playable item) async {
    _reset(item);
    canHaveSubtitles.value = _canItemHaveSubtitles(item);
    if (canHaveSubtitles.value && settings.enableSubtitles.value) await _discoverItemTracks(item);
  }

  /// toggles subtitles globally, auto selecting for the current item when possible.
  Future<void> toggleEnabled() async {
    if (settings.enableSubtitles.value) {
      _deselect();
      return;
    }
    settings.enableSubtitles.save(true);
    final item = _currentItem;
    if (item == null) return;

    if (_itemTracks == null) {
      await _discoverItemTracks(item);
    } else {
      _maybeAutoSelect();
    }

    // if (selectedTrack.value == null && _allTracks().isEmpty) {
    //   snackyy(
    //     message: lang.noSubtitlesFound,
    //     top: false,
    //     icon: Broken.text_block,
    //   );
    // }
  }

  /// used by the picker, looks up without selecting anything.
  Future<List<SubtitleTrack>> ensureDiscovered() async {
    final existing = availableTracks.value;
    if (existing != null) return existing;
    final item = _currentItem;
    if (item == null) return [];
    await _discoverItemTracks(item);
    return availableTracks.value ?? _allTracks();
  }

  /// image based embedded tracks need a player that draws subtitles itself.
  bool isTrackSupported(SubtitleTrack track) {
    if (track is! SubtitleTrackPlayer) return true;
    if (!track.textTrack.isSupported) return false;
    return !track.isBitmap || Player.inst.rendersSubtitlesInternally;
  }

  Future<void> selectTrack(SubtitleTrack? track) async {
    if (track == null) {
      _deselect();
      return;
    }
    if (!isTrackSupported(track)) {
      snackyy(
        message: "${lang.failed}: ${track.displayName}",
        top: false,
        icon: Broken.text_block,
      );
      return;
    }
    if (!settings.enableSubtitles.value) settings.enableSubtitles.save(true);
    _promoteLanguage(track.priorityCode);
    _autoSelectedPriorityIndex = null;
    await _apply(track, ++_operationId, notifyFailure: true);
  }

  // ------------------------ state ------------------------

  void _reset(Playable item) {
    _discoveryId++;
    _currentItem = item;
    _staleTracks = _playerTracks;
    _playerTracks = null;
    _itemTracks = null;
    availableTracks.value = null;
    _dropSelection();
  }

  void _deselect() {
    _dropSelection();
    if (settings.enableSubtitles.value) settings.enableSubtitles.save(false);
  }

  void _clearPlayerSelection() {
    if (!_playerHoldsSelection) return;
    _playerHoldsSelection = false;
    Player.inst.setTextTrack(null).ignoreError();
  }

  /// auto selection runs again once something new gets listed.
  void _dropSelection() {
    _operationId++;
    _autoSelectedPriorityIndex = null;
    selectedTrack.value = null;
    currentSubtitle.value = null;
    currentStyledSubtitle.value = null;
    renderMode.value = SubtitleRenderMode.none;
    isLoading.value = false;
    _clearPlayerSelection();
  }

  /// sidecar files first, then embedded, then youtube captions, lyrics last.
  List<SubtitleTrack> _allTracks() {
    final itemTracks = _itemTracks;
    final playerTracks = _playerTracks;
    final tracks = <SubtitleTrack>[];
    final itemTracksFirst = _currentItem is! YoutubeID;
    if (itemTracksFirst && itemTracks != null) tracks.addAll(itemTracks);
    if (playerTracks != null) {
      for (final t in playerTracks) {
        tracks.add(SubtitleTrackPlayer(t));
      }
    }
    if (!itemTracksFirst && itemTracks != null) tracks.addAll(itemTracks);
    if (Lyrics.inst.currentLyricsLRC.value != null) tracks.add(const SubtitleTrackLyrics());
    return tracks;
  }

  void _rebuildAvailable() {
    availableTracks.value = _itemTracks == null ? null : _allTracks();
  }

  /// an auto selected track gives way to one higher in the language priority that got listed later.
  void _maybeAutoSelect() {
    if (!settings.enableSubtitles.value) return;
    final autoSelectedPriorityIndex = _autoSelectedPriorityIndex;
    if (selectedTrack.value != null && autoSelectedPriorityIndex == null) return;
    final best = _pickByLanguagePriority(_allTracks());
    if (best == null) return;
    if (autoSelectedPriorityIndex != null && best.priorityIndex >= autoSelectedPriorityIndex) return;
    _autoSelectedPriorityIndex = best.priorityIndex;
    _apply(best.track, ++_operationId, notifyFailure: false).ignoreError();
  }

  // ------------------------ listeners ------------------------

  void _onPlayerTextTracksChanged() {
    final tracks = Player.inst.textTracks.value;
    final selected = selectedTrack.value;

    if (tracks == null || tracks.isEmpty) {
      _staleTracks = null;
      _playerTracks = null;
      // -- null is a new source, an empty list is also reported while the same source gets remuxed.
      if (tracks == null && selected is SubtitleTrackPlayer) _dropSelection();
      _rebuildAvailable();
      return;
    }

    final staleTracks = _staleTracks;
    if (staleTracks != null) {
      if (_sameTrackList(tracks, staleTracks)) return;
      _staleTracks = null;
    }

    _playerTracks = tracks;
    canHaveSubtitles.value = true;
    if (selected is SubtitleTrackPlayer) {
      final fresh = tracks.firstWhereEff((t) => SubtitleTrackPlayer.idOf(t) == selected.playerTrackId);
      if (fresh == null || !_sameTrack(fresh, selected.textTrack)) _dropSelection();
    }
    _rebuildAvailable();

    final item = _currentItem;
    if (item != null && _itemTracks == null && settings.enableSubtitles.value) {
      _discoverItemTracks(item);
    } else {
      _maybeAutoSelect();
    }
  }

  void _onYTStreamsChanged() {
    final item = _currentItem;
    if (item is! YoutubeID) return;
    final streams = YoutubeInfoController.current.currentYTStreams.value;
    if (streams == null || streams.videoId != item.id) return;

    if (streams.captions.isEmpty) {
      if (_playerTracks == null && Lyrics.inst.currentLyricsLRC.value == null) canHaveSubtitles.value = false;
      return;
    }
    canHaveSubtitles.value = true;

    // -- rebuilt even when listed, new streams carry fresh caption urls
    final wasDiscovered = _itemTracks != null;
    if (wasDiscovered || settings.enableSubtitles.value) _discoverItemTracks(item);
  }

  void _onLocalVideoChanged() {
    final item = _currentItem;
    if (item is! Selectable) return;

    if (_localMediaPaths(item.track).isNotEmpty) canHaveSubtitles.value = true;
    if (_itemTracks == null) return;

    // -- sidecar files depend on the media path
    if (settings.enableSubtitles.value) {
      _discoverItemTracks(item);
    } else {
      _discoveryId++;
      _itemTracks = null;
      _rebuildAvailable();
    }
  }

  void _onLyricsChanged() {
    final hasLyrics = Lyrics.inst.currentLyricsLRC.value != null;
    if (hasLyrics) {
      canHaveSubtitles.value = true;
    } else if (selectedTrack.value is SubtitleTrackLyrics) {
      _dropSelection();
    }
    _rebuildAvailable();
    // -- lyrics get cleared right before the next item resets everything here
    if (Player.inst.currentItem.value == _currentItem) _maybeAutoSelect();
  }

  // ------------------------ applying ------------------------

  Future<void> _apply(SubtitleTrack track, int opId, {required bool notifyFailure}) async {
    selectedTrack.value = track;
    currentSubtitle.value = null;
    currentStyledSubtitle.value = null;
    renderMode.value = SubtitleRenderMode.none;
    isLoading.value = true;
    try {
      SubtitleRenderMode? mode;
      try {
        mode = await _applyToPlayer(track, opId);
      } catch (_) {}
      if (opId != _operationId) return;
      if (mode == null) {
        _autoSelectedPriorityIndex = null;
        selectedTrack.value = null;
        if (notifyFailure) {
          snackyy(
            message: "${lang.failed}: ${track.displayName}",
            top: false,
            isError: true,
            icon: Broken.text_block,
          );
        }
        return;
      }
      renderMode.value = mode;
    } finally {
      if (opId == _operationId) isLoading.value = false;
    }
  }

  /// null when the track couldn't be loaded.
  Future<SubtitleRenderMode?> _applyToPlayer(SubtitleTrack track, int opId) async {
    if (track is SubtitleTrackPlayer) {
      _playerHoldsSelection = true;
      await Player.inst.setTextTrack(track.playerTrackId);
      return Player.inst.rendersSubtitlesInternally ? SubtitleRenderMode.playerInternal : SubtitleRenderMode.playerText;
    }

    if (track is SubtitleTrackLyrics) {
      _clearPlayerSelection();
      return SubtitleRenderMode.lyrics;
    }

    // -- a sidecar file or a fetched youtube caption
    final file = track is SubtitleTrackYoutube ? await _fetchYoutubeCaption(track, opId) : await track.ensureLocalFile();
    if (opId != _operationId || file == null) return null;

    String? content;

    // -- youtube ships colors & karaoke as `::cue` classes, which libass drops, so those are drawn by us
    if (track is SubtitleTrackYoutube) {
      try {
        content = await file.readAsString();
      } catch (_) {}
      if (opId != _operationId) return null;

      final styledCues = content == null ? null : SubtitleCues.parseVTT(content);
      if (styledCues != null && styledCues.hasStyling) {
        _clearPlayerSelection();
        currentStyledSubtitle.value = styledCues;
        return SubtitleRenderMode.styled;
      }
    }

    if (Player.inst.rendersSubtitlesInternally) {
      _playerHoldsSelection = true;
      final loaded = await Player.inst.setExternalSubtitle(file.path);
      if (opId != _operationId) return null;
      if (loaded) return SubtitleRenderMode.playerInternal;
      // -- the player dropped whatever it had, the file gets drawn by us instead
      _playerHoldsSelection = false;
    }

    // -- drawn by us, the player has no business decoding an embedded one anymore
    _clearPlayerSelection();

    if (content == null) {
      try {
        content = await file.readAsString();
      } catch (_) {}
      if (opId != _operationId) return null;
    }

    final lrc = content == null || content.isEmpty ? null : content.parseLRC();
    if (lrc == null) return null;
    currentSubtitle.value = lrc;
    return SubtitleRenderMode.lrc;
  }

  /// caption urls expire after a few hours, a failed fetch is retried once with a fresh url.
  Future<File?> _fetchYoutubeCaption(SubtitleTrackYoutube track, int opId) async {
    Object? error;
    Future<File?> fetch(SubtitleTrackYoutube t) async {
      try {
        return await t.ensureLocalFile().timeout(_fetchTimeout);
      } catch (e) {
        error = e;
        return null;
      }
    }

    final file = await fetch(track);
    if (file != null || opId != _operationId) return file;

    final freshTrack = await _getFreshYoutubeTrack(track, opId);
    if (opId != _operationId) return null;
    final freshFile = freshTrack == null ? null : await fetch(freshTrack);
    if (freshFile == null && opId == _operationId) logger.error('Failed fetching caption ${track.id} of ${track.videoId}', e: error);
    return freshFile;
  }

  /// the listed one when newer streams already replaced it, otherwise refetches the streams. null when the url stays the same.
  Future<SubtitleTrackYoutube?> _getFreshYoutubeTrack(SubtitleTrackYoutube track, int opId) async {
    final listedTrack = _itemTracks?.firstWhereEff((e) => e.id == track.id);
    if (listedTrack is SubtitleTrackYoutube && listedTrack.caption.url != track.caption.url) return listedTrack;

    VideoStreamsResult? streams;
    try {
      streams = await YoutubeInfoController.video.fetchVideoStreams(track.videoId);
    } catch (_) {}
    if (opId != _operationId) return null;

    final freshTracks = _discoverYoutube(track.videoId, streams);
    if (freshTracks.isEmpty) return null;
    _discoveryId++;
    _itemTracks = freshTracks;
    _rebuildAvailable();

    final freshTrack = freshTracks.firstWhereEff((e) => e.id == track.id);
    if (freshTrack == null || freshTrack.caption.url == track.caption.url) return null;
    return freshTrack;
  }

  // ------------------------ lookup ------------------------

  bool _canItemHaveSubtitles(Playable item) {
    if (item is YoutubeID) {
      final streams = YoutubeInfoController.current.currentYTStreams.value;

      // maybe allow it as a flag too
      if (isKuru) {
        if (streams == null || streams.videoId != item.id) return false;
        final captions = streams.captions;
        if (captions.length == 1 && captions.first.autoGenerated) {
          return false;
        }
      }

      if (streams == null || streams.videoId != item.id) return true; // unknown yet -> assume yes
      return streams.captions.isNotEmpty;
    } else if (item is Selectable) {
      return _localMediaPaths(item.track).isNotEmpty;
    }
    return false;
  }

  /// local files that could carry subtitles next to them, the track itself when it is a
  /// video file, and the local video currently matched to it.
  List<String> _localMediaPaths(Track track) {
    final paths = <String>[];

    void addIfValid(String? path) {
      if (path == null || path.isEmpty) return;
      if (path.startsWith('http')) return;
      if (paths.contains(path)) return;
      if (path.startsWith(AppDirs.VIDEOS_CACHE)) return;
      if (!NamidaFileExtensionsWrapper.video.isPathValid(path)) return;
      paths.add(path);
    }

    addIfValid(track.path);
    addIfValid(VideoController.inst.currentVideo.value?.path);
    return paths;
  }

  Future<void> _discoverItemTracks(Playable item) async {
    final discoveryId = ++_discoveryId;
    final tracks = await _discover(item);
    if (discoveryId != _discoveryId) return;

    _itemTracks = tracks;
    if (tracks.isNotEmpty) canHaveSubtitles.value = true;
    _rebuildAvailable();
    _maybeAutoSelect();
  }

  Future<List<SubtitleTrack>> _discover(Playable item) async {
    if (item is YoutubeID) {
      return _discoverYoutube(item.id, YoutubeInfoController.current.currentYTStreams.value);
    } else if (item is Selectable) {
      return _discoverSidecarFiles(item.track);
    }
    return [];
  }

  List<SubtitleTrackYoutube> _discoverYoutube(String videoId, VideoStreamsResult? streams) {
    if (streams == null || streams.videoId != videoId) return [];
    final captions = streams.captions;
    if (captions.isEmpty) return [];
    return captions
        .map(
          (e) => SubtitleTrackYoutube(
            videoId: videoId,
            caption: e,
          ),
        )
        .toList();
  }

  Future<List<SubtitleTrack>> _discoverSidecarFiles(Track track) async {
    final tracks = <SubtitleTrack>[];
    for (final mediaPath in _localMediaPaths(track)) {
      final dirPath = mediaPath.getDirectoryPath;
      final fwoe = mediaPath.getFilenameWOExt;
      for (final ext in NamidaFileExtensionsWrapper.lrcOrTxt.extensions) {
        final file = FileParts.join(dirPath, '$fwoe.$ext');
        if (await file.existsAndValid()) tracks.add(SubtitleTrackFile(file));
      }
    }
    return tracks;
  }

  static bool _sameTrack(TextTrack a, TextTrack b) =>
      SubtitleTrackPlayer.idOf(a) == SubtitleTrackPlayer.idOf(b) && a.label == b.label && a.language == b.language && a.mimeType == b.mimeType;

  static bool _sameTrackList(List<TextTrack> a, List<TextTrack> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_sameTrack(a[i], b[i])) return false;
    }
    return true;
  }

  // ------------------------ language ------------------------

  _PriorityPick? _pickByLanguagePriority(List<SubtitleTrack> tracks) {
    if (tracks.isEmpty) return null;

    int priorityIndex = 0;
    for (final code in _languagePriority()) {
      SubtitleTrack? autoGeneratedMatch;
      for (final track in tracks) {
        final trackCode = track.priorityCode;
        if (trackCode.isEmpty) continue;
        if (!_codesMatch(trackCode, code)) continue;
        if (!isTrackSupported(track)) continue;
        if (track.isAutoGenerated) {
          autoGeneratedMatch ??= track;
        } else {
          return (track: track, priorityIndex: priorityIndex);
        }
      }
      if (autoGeneratedMatch != null) return (track: autoGeneratedMatch, priorityIndex: priorityIndex);
      priorityIndex++;
    }

    return null;
  }

  Iterable<String> _languagePriority() sync* {
    final saved = settings.subtitlesLanguages.value;
    if (saved.isNotEmpty) {
      yield* saved;
      return;
    }
    final appLanguageCode = settings.language.value?.codeOnly;
    if (appLanguageCode != null && appLanguageCode.isNotEmpty) yield appLanguageCode;
    if (appLanguageCode != 'en') yield 'en';
  }

  static bool _codesMatch(String a, String b) {
    if (a == b) return true;
    // -- containers use 3 letter codes (`eng`) while the app & youtube use 2 letter ones (`en`)
    final aBase = SubtitleTrack.normalizeLanguageCode(a);
    return aBase.isNotEmpty && aBase == SubtitleTrack.normalizeLanguageCode(b);
  }

  void _promoteLanguage(String code) {
    if (code.isEmpty) return;
    final current = _languagePriority();
    if (current.firstOrNull == code) return;
    final newList = <String>[code, ...current.where((e) => e != code)];
    settings.subtitlesLanguages.replace(newList);
  }
}

typedef _PriorityPick = ({SubtitleTrack track, int priorityIndex});
