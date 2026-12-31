// by claude

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:history_manager/history_manager.dart';
import 'package:playlist_manager/playlist_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'package:namida/base/setting_subpage_provider.dart';
import 'package:namida/class/eggs_data.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/folder.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/bookmarks_controller.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/folders_controller.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/party/party_connection.dart';
import 'package:namida/controller/party/party_controller.dart';
import 'package:namida/controller/party/party_player_binder.dart';
import 'package:namida/controller/party/party_protocol.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/selected_tracks_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/settings_search_controller.dart';
import 'package:namida/controller/smart_playlists/smart_playlists_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/controller/window_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main.dart';
import 'package:namida/main_page_wrapper.dart';
import 'package:namida/packages/miniplayer.dart';
import 'package:namida/ui/dialogs/add_to_playlist_dialog.dart';
import 'package:namida/ui/dialogs/bookmarks_sheet.dart';
import 'package:namida/ui/dialogs/clear_cache_dialog.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/create_smart_playlist_dialog.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/dialogs/playlist_tags_manager_dialog.dart';
import 'package:namida/ui/dialogs/queue_insertion_dialogs.dart';
import 'package:namida/ui/dialogs/set_lrc_dialog.dart';
import 'package:namida/ui/dialogs/setting_dialog_with_text_field.dart';
import 'package:namida/ui/dialogs/track_advanced_dialog.dart';
import 'package:namida/ui/dialogs/track_info_dialog.dart';
import 'package:namida/ui/dialogs/track_listens_dialog.dart';
import 'package:namida/ui/dialogs/track_stats_dialog.dart';
import 'package:namida/ui/dialogs/tracks_info_dialog.dart';
import 'package:namida/ui/pages/about_page.dart';
import 'package:namida/ui/pages/artists_map_page.dart';
import 'package:namida/ui/pages/discover_page.dart';
import 'package:namida/ui/pages/home_page.dart';
import 'package:namida/ui/pages/lyrics_editor_page.dart';
import 'package:namida/ui/pages/memory_map_page.dart';
import 'package:namida/ui/pages/party_page.dart';
import 'package:namida/ui/pages/settings_page.dart';
import 'package:namida/ui/pages/subpages/indexer_missing_tracks_subpage.dart';
import 'package:namida/ui/pages/subpages/smart_playlist_tracks_subpage.dart';
import 'package:namida/ui/pages/subpages/your_year_page.dart';
import 'package:namida/ui/pages/sync_manager_page.dart';
import 'package:namida/ui/pages/wide_screen_player_page.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/settings/indexer_settings.dart';
import 'package:namida/ui/widgets/settings/youtube_settings.dart';
import 'package:namida/ui/widgets/eggs/eggs.dart';
import 'package:namida/ui/widgets/jellyfish.dart';
import 'package:namida/ui/widgets/settings_search_bar.dart';
import 'package:namida/ui/widgets/stats.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/functions/add_to_playlist_sheet.dart';
import 'package:namida/youtube/functions/download_sheet.dart';
import 'package:namida/youtube/pages/user/youtube_account_manage_page.dart';
import 'package:namida/youtube/pages/yt_channel_subpage.dart';
import 'package:namida/youtube/pages/yt_history_page.dart';
import 'package:namida/youtube/pages/yt_playlist_subpage.dart';
import 'package:namida/youtube/pages/youtube_home_view.dart';
import 'package:namida/youtube/yt_utils.dart';

part 'screenshots_driver.party.dart';

/// runs the scenes in `<user data>/screenshots/scenes.json` once per theme, captures each into `out/<theme>/<id>.png` then exits.
/// only active in builds made with `--dart-define=NAMIDA_SCREENSHOTS=true`.
class ScreenshotsDriver {
  static final inst = ScreenshotsDriver._();
  ScreenshotsDriver._();

  final boundaryKey = GlobalKey();

  /// set while a full page is captured, the app then lays out this tall and the whole list fits one capture.
  final _tallLayoutHeight = ValueNotifier<double?>(null);

  /// the window shows and nothing runs, F12 captures the current screen into `out/manual`.
  late final isInteractive = Platform.environment['NAMIDA_SCREENSHOTS_INTERACTIVE'] == '1';

  static const _kSceneMinSettleMS = 900;
  static const _kInteractivePixelRatio = 2.0;

  late final _rootDir = FileParts.joinPath(AppDirs.USER_DATA, 'screenshots');
  late final _logFile = File(FileParts.joinPath(_rootDir, 'out', 'log.txt'));

  /// settings a scene changed with `set`, restored once it is captured.
  final _sceneSettingsToRestore = <_SettingsValues>[];

  final _party = _ScreenshotsParty();

  /// `deviceCapture` also asks the host for a capture of the whole screen (status bar included, through adb).
  bool _isDeviceCapture = false;

  /// android shots go without system bars, the designs draw a slim status bar of their own.
  bool get hidesSystemBars => _hidesSystemBars;
  bool _hidesSystemBars = false;

  /// the home mixes pick at random, each scene showing home gets its own picks from `mixesSeed` and its id.
  math.Random newMixesRandom() => math.Random(_sceneMixesSeed);
  int _mixesSeed = 1;
  int _sceneMixesSeed = 1;

  /// the mixes follow the history and the run's hour, `mixes` in scenes.json lists the songs each one starts with (by the
  /// end of its title) and a scene's `recommendedFirst` leads its recommended mix.
  void pinMixes<E>(List<MapEntry<String, List<E>?>> mixes, String? Function(E item) titleOf, List<E> libraryItems) {
    E? itemOf(String title) => libraryItems.firstWhereEff((e) => titleOf(e) == title);
    for (int i = 0; i < mixes.length; i++) {
      final mix = mixes[i];
      final mixItems = mix.value;
      final pinned = _pinnedMixes.entries.firstWhereEff((e) => mix.key.endsWith(e.key));
      if (pinned == null || mixItems == null || mixItems.isEmpty) continue;
      final recommendedFirst = mix.key == lang.newTracksRecommended ? _recommendedFirst : null;
      final isMixOfTrack = mix.key != pinned.key;
      final items = {
        if (isMixOfTrack) mixItems[0],
        if (recommendedFirst != null) ?itemOf(recommendedFirst),
        for (final title in pinned.value) ?itemOf(title),
        ...mixItems,
      };
      mixes[i] = MapEntry(mix.key, items.toList());
    }
  }

  Map<String, List<String>> _pinnedMixes = const {};
  String? _recommendedFirst;

  static const _kNowAgoHour = 21;

  /// the Now Ago mix reads the listens around this hour, the seeded sessions sit between 8 and 23 so a night run found none.
  DateTime nowAgoTime(DateTime now) => DateTime(now.year, now.month, now.day, _kNowAgoHour);

  /// set by the `jellys` step, the invasion stops again after the scene.
  bool _isJellysInvading = false;

  Future<void> run() async {
    if (isInteractive) {
      HardwareKeyboard.instance.addHandler(_onInteractiveKey);
      return;
    }
    // -- online fetches would replace the seeded youtube caches, scenes that need network ask for it
    ConnectivityController.inst.setForcedOffline(true);
    final errors = <String>[];
    final shots = <String>[];
    try {
      final scenesFile = File(FileParts.joinPath(_rootDir, 'scenes.json'));
      final config = await scenesFile.readAsJson() as Map<String, dynamic>;
      final platformOverrides = (config['platformOverrides'] as Map<String, dynamic>?)?[Platform.operatingSystem] as Map<String, dynamic>?;
      if (platformOverrides != null) config.addAll(platformOverrides);
      _mixesSeed = config['mixesSeed'] as int? ?? _mixesSeed;
      _pinnedMixes = (config['mixes'] as Map<String, dynamic>? ?? const {}).map((title, songs) => MapEntry(title, (songs as List).cast<String>()));
      _sceneMixesSeed = _mixesSeed;
      await _logFile.create(recursive: true);
      await _waitForLibrary();

      final pixelRatio = (config['pixelRatio'] as num?)?.toDouble() ?? 2.0;
      final themes = (config['themes'] as List?)?.cast<String>() ?? const ['light'];
      // -- scenes without their own `themes` skip the passes left out here, like a pitch black one for a few scenes
      final defaultSceneThemes = (config['sceneThemes'] as List?)?.cast<String>() ?? themes;
      final defaultWindow = config['window'] as Map<String, dynamic>?;
      final setupSteps = (config['setup'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      final scenes = (config['scenes'] as List).cast<Map<String, dynamic>>();
      _isDeviceCapture = config['deviceCapture'] as bool? ?? false;
      _hidesSystemBars = Platform.isAndroid && !_isDeviceCapture;
      if (_hidesSystemBars) await NamidaNavigator.setSystemUIImmersiveMode(true);

      for (final step in setupSteps) {
        await _runStep(step);
      }
      _sceneSettingsToRestore.clear();
      // -- home filled its mixes at launch, before the tracks were indexed (added dates read as now) and before the
      // -- setup's last track played (supremacy follows it)
      HomePageRefresher.requestRefresh();
      await _resetUi();

      for (final themeName in themes) {
        _applyTheme(themeName);
        await _settle(_kSceneMinSettleMS);

        for (final scene in scenes) {
          final id = scene['id'] as String;
          final sceneThemes = (scene['themes'] as List?)?.cast<String>() ?? defaultSceneThemes;
          if (!sceneThemes.contains(themeName)) continue;
          if (!_isForThisPlatform(scene)) continue;
          try {
            final window = scene['window'] as Map<String, dynamic>? ?? defaultWindow;
            await _applyWindow(window);
            await _resetUi();
            final steps = (scene['steps'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
            _applySceneMixes(scene, steps);
            for (final step in steps) {
              await _runStep(step);
            }
            final settleMS = scene['settleMS'] as int? ?? _kSceneMinSettleMS;
            await _settle(settleMS);
            // -- true for the whole page, a number for that many screens of it
            final fullPage = scene['fullPage'];
            if (fullPage == true || fullPage is num) {
              final maxScreens = fullPage is num ? fullPage.toDouble() : double.infinity;
              await _captureFullPage(FileParts.joinPath(_rootDir, 'out', themeName, id), pixelRatio, maxScreens);
            } else {
              final outPathWithoutExtension = FileParts.joinPath(_rootDir, 'out', themeName, id);
              await _capture('$outPathWithoutExtension.png', pixelRatio);
              await _saveCaptureRegions(outPathWithoutExtension, _collectCaptureRegions(pixelRatio));
              if (_isDeviceCapture) await _requestDeviceCapture('$themeName/$id.device.png');
            }
            shots.add('$themeName/$id');
            await _log('shot $themeName/$id');
          } catch (e, st) {
            errors.add('$themeName/$id: $e');
            await _log('error $themeName/$id: $e\n$st');
          } finally {
            await _releaseHeldSwipe();
            _restoreScrolledRows();
            await _party.leave();
            _restoreSceneSettings();
            _stopJellys();
          }
        }
      }
    } catch (e, st) {
      errors.add('$e');
      await _log('fatal: $e\n$st');
    }

    final doneFile = File(FileParts.joinPath(_rootDir, 'out', 'done.json'));
    await doneFile.writeAsJsonAtomic({'shots': shots, 'errors': errors});
    await Namida.disposeAllResourcesAndExit();
  }

  /// `black` is the dark theme with pitch black on.
  void _applyTheme(String themeName) {
    final isPitchBlack = themeName == 'black';
    final namedThemeMode = ThemeMode.values.getEnum(themeName) ?? ThemeMode.light;
    final themeMode = isPitchBlack ? ThemeMode.dark : namedThemeMode;
    settings.transaction(() {
      settings.themeMode.save(themeMode);
      settings.pitchBlack.save(isPitchBlack);
    });
    if (isPitchBlack) CurrentColor.inst.updateColorAfterThemeModeChange();
  }

  bool _onInteractiveKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.f12) return false;
    _captureManually();
    return true;
  }

  Future<void> _captureManually() async {
    final isPitchBlack = settings.pitchBlack.value;
    final themeName = isPitchBlack ? 'black' : settings.themeMode.value.name;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final outPath = FileParts.joinPath(_rootDir, 'out', 'manual', '${themeName}_$timestamp.png');
    await _capture(outPath, _kInteractivePixelRatio);
  }

  static const _kDeviceCaptureTimeoutMS = 30000;
  static const _kDeviceCapturePollMS = 100;

  /// the host polls for the request file, captures the screen into [relativePath] and deletes it.
  Future<void> _requestDeviceCapture(String relativePath) async {
    final requestFile = File(FileParts.joinPath(_rootDir, 'out', 'request.txt'));
    await requestFile.writeAsString(relativePath);
    var waitedMS = 0;
    while (await requestFile.exists()) {
      if (waitedMS >= _kDeviceCaptureTimeoutMS) throw StateError('device capture timed out: $relativePath');
      await Future.delayed(const Duration(milliseconds: _kDeviceCapturePollMS));
      waitedMS += _kDeviceCapturePollMS;
    }
  }

  Future<void> _log(String message) async {
    final line = '${DateTime.now().toIso8601String()} $message\n';
    await _logFile.writeAsString(line, mode: FileMode.append);
  }

  Future<void> _waitForLibrary() async {
    await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
    while (Indexer.inst.isIndexing.value || allTracksInLibrary.isEmpty) {
      await Future.delayed(const Duration(milliseconds: 250));
    }
    // -- artworks and colors are extracted lazily right after indexing
    await Future.delayed(const Duration(seconds: 3));
    await _log('library ready: ${allTracksInLibrary.length} tracks');
  }

  Future<void> _applyWindow(Map<String, dynamic>? window) async {
    if (window == null || WindowController.instance == null) return;
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null) return;
    final width = (window['width'] as num).toDouble();
    final height = (window['height'] as num).toDouble();
    final contentSize = Size(width, height);
    if (_getViewSize(view) == contentSize) return;
    await windowManager.setSize(contentSize);
    await _settle(_kSceneMinSettleMS);
    // -- the window size includes its invisible resize borders, the content is what gets captured
    final viewSize = _getViewSize(view);
    final framesWidth = width - viewSize.width;
    final framesHeight = height - viewSize.height;
    if (framesWidth == 0 && framesHeight == 0) return;
    final windowSize = Size(width + framesWidth, height + framesHeight);
    await windowManager.setSize(windowSize);
    await _settle(_kSceneMinSettleMS);
  }

  Size _getViewSize(ui.FlutterView view) => view.physicalSize / view.devicePixelRatio;

  static const _kMaxPopsPerReset = 12;
  static const _kPopWaitMS = 350;

  Future<void> _resetUi() async {
    final navigator = NamidaNavigator.inst;
    if (navigator.isInFullScreen) await navigator.exitFullScreen();
    await navigator.closeAllDialogs();
    navigator.popAllMenus();
    var rootPops = 0;
    while (navigator.rootNavHasOpenedPages && rootPops < _kMaxPopsPerReset) {
      await navigator.popRoot();
      await Future.delayed(const Duration(milliseconds: _kPopWaitMS));
      rootPops++;
    }
    navigator.innerDrawerKey.currentState?.close();
    final search = ScrollSearchController.inst;
    if (search.isGlobalSearchMenuShown.value) search.toggleSearch(instant: true);
    if (search.searchTextEditingController.text.isNotEmpty) search.resetSearch();
    // -- the search page opens on the last search type, a youtube search would take the next local one
    search.currentSearchType.value = SearchType.localTracks;
    SettingsSearchController.inst.closeSearch();
    SelectedTracksController.inst.clearEverything();
    MiniPlayerController.inst.snapToMini(haptic: false);
    MiniPlayerController.inst.ytMiniplayerKey.currentState?.animateToState(false);
    ConnectivityController.inst.setForcedOffline(true);
    var pops = 0;
    while (navigator.currentWidgetStack.length > 1 && pops < _kMaxPopsPerReset) {
      await navigator.popPage(fromMainPage: true, waitForAnimation: true);
      pops++;
    }
  }

  static const _kSettleIdlePolls = 3;
  static const _kSettlePollMS = 100;
  static const _kSettleTimeoutMS = 4000;

  Future<void> _settle(int minMS) async {
    await Future.delayed(Duration(milliseconds: minMS));
    var idlePolls = 0;
    var elapsedMS = 0;
    while (idlePolls < _kSettleIdlePolls && elapsedMS < _kSettleTimeoutMS) {
      await Future.delayed(const Duration(milliseconds: _kSettlePollMS));
      elapsedMS += _kSettlePollMS;
      // -- a playing track keeps scheduling frames, so only images are awaited
      final hasPendingImages = PaintingBinding.instance.imageCache.pendingImageCount > 0;
      idlePolls = hasPendingImages ? 0 : idlePolls + 1;
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _capture(String outPath, double pixelRatio) async {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) throw StateError('capture boundary is not mounted');
    final image = await renderObject.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) throw StateError('png encoding failed');
    final file = await File(outPath).create(recursive: true);
    await file.writeAsBytes(byteData.buffer.asUint8List());
  }

  /// the search fields focus themselves, the keyboard never shows in a capture yet it still lifts what floats over it.
  Future<void> _hideKeyboard() async {
    await _settle(_kSceneMinSettleMS);
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  }

  static const _kFullPageSettleMS = 400;
  static const _kTallLayoutMaxPasses = 6;

  /// the app laid out as tall as the list, so the page shows the way it scrolls (one background, overlays once).
  /// lazy lists find more of their content with every taller pass.
  Future<void> _captureFullPage(String outPathWithoutExtension, double pixelRatio, double maxScreens) async {
    final screenHeight = (boundaryKey.currentContext!.findRenderObject() as RenderBox).size.height;
    final maxHeight = screenHeight * maxScreens;
    _findScrollPosition().jumpTo(0);
    var height = screenHeight;
    for (var pass = 0; pass < _kTallLayoutMaxPasses && height < maxHeight; pass++) {
      final scrollExtent = _findScrollPosition().maxScrollExtent;
      if (scrollExtent <= 0) break;
      height = (height + scrollExtent).withMaximum(maxHeight);
      _tallLayoutHeight.value = height;
      await _settle(_kFullPageSettleMS);
    }
    try {
      final tallPage = (windowHeight: screenHeight, page: _findPageScrollable().box);
      await _capture('$outPathWithoutExtension.png', pixelRatio);
      await _saveCaptureRegions(outPathWithoutExtension, _collectCaptureRegions(pixelRatio, tallPage: tallPage));
    } finally {
      _tallLayoutHeight.value = null;
      await _settle(_kFullPageSettleMS);
    }
  }

  /// what's on screen in the capture's pixels, from one walk: the settings tiles (the docs put hotspots and previews on
  /// them) and every text (the translations match their strings to the shot with them).
  /// below the window of a [tallPage] nothing can hit test, there only what's inside the grown page counts, the pages
  /// kept alive under it grew too.
  _CaptureRegions _collectCaptureRegions(double pixelRatio, {_TallPage? tallPage}) {
    final boundary = boundaryKey.currentContext?.findRenderObject();
    if (boundary is! RenderBox) return (tiles: const [], texts: const []);
    final screenRect = Offset.zero & boundary.size;
    final tiles = <_CaptureRegion>[];
    final texts = <_CaptureRegion>{};
    final elements = _collectVisibleElements(
      (element) => element.widget is SettingEntryTile || (element is RenderObjectElement && element.renderObject is RenderParagraph),
    );
    for (final element in elements) {
      final renderObject = element.renderObject;
      if (renderObject is! RenderBox || renderObject.size.isEmpty) continue;
      final rect = renderObject.localToGlobal(Offset.zero) & renderObject.size;
      if (!screenRect.overlaps(rect)) continue;
      final isBeyondWindow = tallPage != null && rect.center.dy > tallPage.windowHeight;
      // -- a dialog or the miniplayer over a tile or text would take it
      final isShown = isBeyondWindow ? _isWithin(renderObject, tallPage.page) : _isHittable(element);
      if (!isShown) continue;
      final pixelRect = Rect.fromLTRB(rect.left * pixelRatio, rect.top * pixelRatio, rect.right * pixelRatio, rect.bottom * pixelRatio);
      if (renderObject is RenderParagraph) {
        // -- the whole text, an ellipsis only cuts what is painted
        final text = renderObject.text.toPlainText(includeSemanticsLabels: false, includePlaceholders: false);
        if (_isReadableText(text)) texts.add(_CaptureRegion.of(text, pixelRect));
      } else {
        tiles.add(_CaptureRegion.of((element.widget as SettingEntryTile).entry.title(), pixelRect));
      }
    }
    return (tiles: tiles, texts: texts.toList());
  }

  static bool _isWithin(RenderObject renderObject, RenderObject ancestor) {
    RenderObject? current = renderObject;
    while (current != null) {
      if (identical(current, ancestor)) return true;
      current = current.parent;
    }
    return false;
  }

  static const _kPrivateUseStart = 0xE000;
  static const _kPrivateUseEnd = 0xF8FF;

  /// icons are texts too, of icon font glyphs in the private use area.
  static bool _isReadableText(String text) {
    for (final rune in text.runes) {
      final isGlyph = rune >= _kPrivateUseStart && rune <= _kPrivateUseEnd;
      if (!isGlyph && String.fromCharCode(rune).trim().isNotEmpty) return true;
    }
    return false;
  }

  Future<void> _saveCaptureRegions(String outPathWithoutExtension, _CaptureRegions regions) async {
    if (regions.tiles.isNotEmpty) {
      final tilesJson = regions.tiles.map((tile) => tile.toJson(labelKey: 'title')).toList();
      await File('$outPathWithoutExtension.tiles.json').writeAsJsonAtomic({'tiles': tilesJson});
    }
    if (regions.texts.isNotEmpty) {
      final textsJson = regions.texts.map((text) => text.toJson(labelKey: 'text')).toList();
      await File('$outPathWithoutExtension.texts.json').writeAsJsonAtomic({'texts': textsJson});
    }
  }

  /// scenes and steps can be limited to some platforms with `platforms`.
  static bool _isForThisPlatform(Map<String, dynamic> json) {
    final platforms = (json['platforms'] as List?)?.cast<String>();
    return platforms == null || platforms.contains(Platform.operatingSystem);
  }

  Future<void> _runStep(Map<String, dynamic> step) async {
    if (!_isForThisPlatform(step)) return;
    final action = step['do'] as String;
    final name = step['name'] as String?;
    switch (action) {
      case 'tab':
        final tab = LibraryTab.values.getEnum(name) ?? LibraryTab.home;
        ScrollSearchController.inst.animatePageController(tab);
      case 'album':
        final albumIdentifier = _resolveAlbum(name, step['track'] as String?) ?? _findBiggestAlbum();
        final albumTracks = Indexer.inst.mainMapAlbums.value[albumIdentifier];
        final albumName = albumIdentifier?.album;
        await _playFromPage(step, albumTracks, QueueSource.album(albumIdentifier, albumName));
        NamidaOnTaps.inst.onAlbumTap(albumIdentifier);
      case 'artist':
        final artist = ArtistIdentifier(name ?? '');
        final artistTracks = Indexer.inst.mainMapArtists.value[artist];
        await _playFromPage(step, artistTracks, QueueSource.artist(artist));
        NamidaOnTaps.inst.onArtistTap(artist, MediaType.artist);
      case 'genre':
        final genreName = _resolveGenre(name);
        final genreTracks = Indexer.inst.mainMapGenres.value[genreName];
        await _playFromPage(step, genreTracks, QueueSource.genre(genreName));
        NamidaOnTaps.inst.onGenreTap(genreName);
      case 'playlist':
        final playlistName = name ?? k_PLAYLIST_NAME_FAV;
        final playlistTracks = PlaylistController.inst.getPlaylist(playlistName)?.tracks.map((e) => e.track).toFixedList();
        await _playFromPage(step, playlistTracks, QueueSource.playlist(playlistName));
        NamidaOnTaps.inst.onNormalPlaylistTap(playlistName);
      case 'history':
        final track = _findTrack(step['track'] as String?);
        final listens = track == null ? null : HistoryController.inst.topTracksMapListens.value[track];
        NamidaOnTaps.inst.onHistoryPlaylistTap(initialListen: listens?.lastOrNull, listensToNavigate: listens);
      case 'mostPlayed':
        final range = MostPlayedTimeRange.values.getEnum(step['range'] as String?);
        if (range != null) _rememberSettings(null, const ['mostPlayedTimeRange', 'mostPlayedCustomDateRange_v2']);
        NamidaOnTaps.inst.onMostPlayedPlaylistTap(mptr: range);
      case 'folder':
        final scanDirectory = settings.directoriesToScan.value.first.sourceRaw;
        final folderPath = name == null ? scanDirectory : FileParts.joinPath(scanDirectory, name);
        FoldersController.tracksAndVideos.stepIn(Folder.explicit(folderPath));
      case 'widePlayer':
        NamidaNavigator.inst.navigateToRoot(const WideScreenPlayerPage(), transition: Transition.fade);
      case 'settings':
        final page = SettingSubpageEnum.values.getEnum(name);
        if (page == null) {
          NamidaNavigator.inst.navigateTo(const SettingsPage());
        } else {
          SettingsSearchController.inst.openSubpage(page);
        }
      case 'settingsSearch':
        final query = step['text'] as String? ?? '';
        NamidaNavigator.inst.navigateTo(const SettingsPage());
        await _settle(_kSceneMinSettleMS);
        NamidaSettingSearchBar.open();
        SettingsSearchController.inst.onSearchChanged(query);
        final isModifiedOnly = step['modified'] as bool? ?? false;
        if (isModifiedOnly) SettingsSearchController.inst.toggleModifiedOnly();
        await _hideKeyboard();
      case 'search':
        final query = step['text'] as String? ?? '';
        final search = ScrollSearchController.inst;
        search.showSearchMenu();
        search.searchBarKey.currentState?.openCloseSearchBar(forceOpen: true);
        search.searchLocal(query);
        await _hideKeyboard();
      case 'ytSearch':
        final query = step['text'] as String? ?? '';
        ScrollSearchController.inst.openYoutubeSearch(query);
        await _hideKeyboard();
      case 'select':
        final from = step['from'] as int? ?? 0;
        final to = step['to'] as int? ?? 5;
        SelectedTracksController.inst.selectAllTracks(range: (from, to));
        final isExpanded = step['expanded'] as bool? ?? false;
        SelectedTracksController.inst.isMenuMinimized.value = !isExpanded;
      case 'play':
        await _play(step);
      case 'dismissMiniplayer':
        await Player.inst.clearQueue();
      case 'ytSection':
        final section = YTHomePages.values.getEnum(name) ?? YTHomePages.home;
        YouTubeHomeView.openSection(section);
      case 'ytPlay':
        final videoId = step['id'] as String;
        final video = YoutubeID(id: videoId, playlistID: null);
        await Player.inst.playOrPause(0, [video], QueueSourceYoutubeID.ytPlayerQueue, canAskBeforeReplacing: false);
        final isExpanded = step['expanded'] as bool? ?? true;
        if (isExpanded) YTUtils.expandMiniplayer();
        final seekSeconds = step['seek'] as num?;
        if (seekSeconds != null) await _seek(seekSeconds);
      case 'seek':
        final seconds = step['seconds'] as num? ?? 0;
        await _seek(seconds);
      case 'miniplayer':
        switch (name) {
          case 'expanded':
            MiniPlayerController.inst.snapToExpanded(haptic: false);
          case 'queue':
            MiniPlayerController.inst.snapToQueue(haptic: false);
          default:
            MiniPlayerController.inst.snapToMini(haptic: false);
        }
      case 'videoControls':
        VideoController.inst.videoControlsKey.currentState?.showControlsBriefly();
        VideoController.inst.videoControlsKeyFullScreen.currentState?.showControlsBriefly();
      case 'online':
        ConnectivityController.inst.setForcedOffline(false);
      case 'party':
        await _party.host(step, _findTrack);
        const NamidaPartyPage().navigate();
      case 'partyReact':
        await _party.react(step);
      case 'partyLeave':
        await _party.leave();
      case 'trackDialog':
        final track = _resolveTrack(step);
        NamidaDialogs.inst.showTrackDialog(track, source: QueueSource.allTracks);
      case 'open':
        await _open(step);
      case 'set':
        _setSettings(step);
      case 'tap':
        final holdMS = step['holdMS'] as int? ?? _kTapHoldMS;
        await _tapText(step, holdMS);
      case 'longPress':
        await _tapText(step, _kLongPressHoldMS);
      case 'swipe':
        await _swipe(step);
      case 'pinch':
        final scale = (step['scale'] as num).toDouble();
        await _pinch(scale);
      case 'scrollTo':
        final element = await _scrollUntilTextBuilt(step);
        final alignment = (step['alignment'] as num?)?.toDouble() ?? 0.15;
        await Scrollable.ensureVisible(element, alignment: alignment);
      case 'scrollBy':
        final position = _findScrollPositionFor(step);
        final screens = step['screens'] as num?;
        final pixels = screens == null ? step['pixels'] as num : screens * position.viewportDimension;
        final target = (position.pixels + pixels).withMaximum(position.maxScrollExtent);
        position.jumpTo(target);
      case 'bookmark':
        await BookmarksController.inst.addAtCurrentPosition();
      case 'bookmarkRole':
        await _setBookmarkRole(step);
      case 'hideKeyboard':
        await _hideKeyboard();
      case 'wait':
        final waitMS = step['ms'] as int? ?? 500;
        await Future.delayed(Duration(milliseconds: waitMS));
      case 'jellys':
        NamidaJellys.setInvasion(true);
        _isJellysInvading = true;
      case 'waitVideoCached':
        final timeoutMS = step['timeoutMS'] as int? ?? _kVideoCacheTimeoutMS;
        await _waitForVideoCached(step['id'] as String, timeoutMS);
      default:
        throw ArgumentError.value(action, 'do', 'unknown step');
    }
    final settleMS = step['settleMS'] as int? ?? 400;
    await _settle(settleMS);
  }

  /// pages and dialogs reachable through public calls, by `name`.
  Future<void> _open(Map<String, dynamic> step) async {
    final name = step['name'] as String;
    switch (name) {
      case 'stats':
        const StatsPage(isYoutube: false).navigate();
      case 'discover':
        const DiscoverPage().navigate();
      case 'artistsMap':
        final focusArtist = step['artist'] as String?;
        ArtistsMapPage(type: MediaType.artist, focusArtist: focusArtist == null ? null : ArtistIdentifier(focusArtist)).navigate();
      case 'memoryMap':
        final track = _findTrack(step['track'] as String?);
        final page = track == null ? const MemoryMapPage(isYoutube: false) : MemoryMapPage.ofTrack(track);
        page.navigate();
      case 'syncManager':
        const NamidaSyncManagerPage().navigate();
      case 'about':
        const AboutPage().navigate();
      case 'membership':
        const YoutubeManageSubscriptionPage().navigate();
      case 'yourYear':
        final year = step['year'] as int? ?? DateTime.now().year;
        YourYearPage(year: year).navigate();
      case 'missingTracks':
        const IndexerMissingTracksSubpage().navigate();
      case 'queue':
        final queue = QueueController.inst.queuesMap.value.values.firstOrNull;
        if (queue != null) NamidaOnTaps.inst.onQueueTap(queue);
      case 'smartPlaylist':
        final smartPlaylist = _findSmartPlaylist(step['playlist'] as String?);
        if (smartPlaylist != null) SmartPlaylistTracksPage(smartPlaylistWrapper: smartPlaylist).navigate();
      case 'smartEditor':
        final smartPlaylist = _findSmartPlaylist(step['playlist'] as String?);
        NamidaNavigator.inst.navigateDialog(dialog: CreateSmartPlaylistDialog(initialSmartPlaylistWrapper: smartPlaylist));
      case 'smartPlaylistDialog':
        final smartPlaylist = _findSmartPlaylist(step['playlist'] as String?);
        NamidaDialogs.inst.showSmartPlaylistDialog(smartPlaylist);
      case 'queuesClear':
        NamidaOnTaps.inst.onQueuesClearIconTap();
      case 'playerMenu':
        final track = _resolveTrack(step);
        NamidaMiniPlayerTrack.openMenu(null, track);
      case 'askReplace':
        final tracks = _resolveTracks(step);
        Player.inst.playWithOptions(0, tracks, QueueSource.allTracks);
      case 'trackClear':
        final track = _resolveTrack(step);
        final colorScheme = CurrentColor.inst.color;
        showClearCacheDialog(tracks: [track], colorScheme: colorScheme);
      case 'addFolder':
        const IndexerSettings().promptAddFolderType();
      case 'fontScale':
        showSettingDialogWithTextField(title: lang.fontScale, fontScaleFactor: true);
      case 'lyricsFullscreen':
        Lyrics.inst.lrcViewKey.currentState?.enterFullScreen();
      case 'soundControl':
        NamidaOnTaps.inst.openSoundControl();
      case 'audioPath':
        NamidaOnTaps.inst.openAudioPath();
      case 'sortTracks':
        NamidaOnTaps.inst.onSubPageTracksSortIconTap(MediaType.track);
      case 'sortAlbums':
        NamidaOnTaps.inst.onGroupSortIconTap(MediaType.album);
      case 'advancedPlay':
        showAdvancedPlayDialog(() => allTracksInLibrary, QueueSource.allTracks);
      case 'queueInsertion':
        showQueueInsertionConfigDialog(QueueInsertionType.moreAlbum, title: lang.addMoreFromThisAlbum);
      case 'addTracks':
        TracksAddOnTap().onAddTracksTap(rootContext);
      case 'sleepTimer':
        NamidaDrawer.openSleepTimerDialog(rootContext);
      case 'shortcuts':
        AboutPage.showShortcutsDialog(rootContext);
      case 'drawer':
        NamidaNavigator.inst.toggleDrawer();
      case 'dataSaver':
        YoutubeSettings.openDataSaverConfigureDialog();
      case 'playlistDialog':
        final playlistName = step['playlist'] as String? ?? k_PLAYLIST_NAME_FAV;
        NamidaDialogs.inst.showPlaylistDialog(playlistName);
      case 'playlistTags':
        showPlaylistTagsManagerDialog(PlaylistController.inst);
      case 'albumDialog':
        final albumIdentifier = _resolveAlbum(step['album'] as String?, step['track'] as String?);
        NamidaDialogs.inst.showAlbumDialog(albumIdentifier);
      case 'queueDialog':
        final newestQueueDate = QueueController.inst.queuesMap.value.keys.first;
        NamidaDialogs.inst.showQueueDialog(newestQueueDate);
      case 'artistDialog':
        final artistName = step['artist'] as String? ?? '';
        NamidaDialogs.inst.showArtistDialog(ArtistIdentifier(artistName), MediaType.artist);
      case 'trackInfo':
        final track = _resolveTrack(step);
        showTrackInfoDialog(track, true, heroTag: null);
      case 'trackAdvanced':
        final track = _resolveTrack(step);
        final colorScheme = CurrentColor.inst.color;
        showTrackAdvancedDialog(
          tracks: [track],
          networkArtworkInfo: null,
          trackToExtractColorFrom: track,
          colorScheme: colorScheme,
          source: QueueSource.allTracks,
        );
      case 'trackListens':
        final track = _resolveTrack(step);
        showTrackListensDialog(track);
      case 'trackStats':
        final track = _resolveTrack(step);
        showSetTrackStatsDialog(tracks: [track]);
      case 'addToPlaylist':
        final track = _resolveTrack(step);
        showAddToPlaylistDialog([track]);
      case 'tagEditor':
        final tracks = _resolveTracks(step);
        final physicalTracks = tracks.asPhysicalOrError();
        final isEditingArtwork = step['editArtwork'] as bool? ?? false;
        showEditTracksTagsDialog(physicalTracks, null, instantEditArtwork: isEditingArtwork);
      case 'ytLink':
        final track = _resolveTrack(step);
        final colorScheme = CurrentColor.inst.color;
        showSetYTLinkCommentDialog(track, colorScheme);
      case 'lyricsPicker':
        final item = Player.inst.currentItem.value;
        final colorScheme = CurrentColor.inst.color;
        if (item != null) showLRCSetDialog(item, colorScheme);
      case 'lyricsEditor':
        final item = Player.inst.currentItem.value;
        final track = _resolveTrack(step);
        final lyricsFile = File(FileParts.joinPath(AppDirs.LYRICS, '${track.filename}.lrc'));
        final sourceLyrics = await lyricsFile.readAsString();
        if (item != null) LyricsEditorPage.open(item, sourceLyrics: sourceLyrics);
      case 'bookmarks':
        final item = Player.inst.currentItem.value;
        if (item != null) showBookmarksSheet(item);
      case 'ytHistory':
        const YoutubeHistoryPage().navigate();
      case 'ytChannel':
        final channelId = step['channel'] as String;
        YTChannelSubpage(channelID: channelId).navigate();
      case 'ytLocalPlaylist':
        final playlistName = step['playlist'] as String;
        YTNormalPlaylistSubpage(playlistName: playlistName, queueSource: QueueSourceYoutubeID.ytPlaylist(playlistName)).navigate();
      case 'videoFullscreen':
        VideoController.inst.toggleFullScreenVideoView(isLocal: true);
      case 'advancedShuffle':
        showAdvancedShuffleDialog(() => allTracksInLibrary, QueueSource.allTracks);
      case 'renamePlaylist':
        final playlistName = step['playlist'] as String? ?? k_PLAYLIST_NAME_FAV;
        showRenamePlaylistDialog(manager: PlaylistController.inst, playlistName: playlistName);
      case 'playlistTagsMoods':
        final playlistName = step['playlist'] as String? ?? k_PLAYLIST_NAME_FAV;
        showSetPlaylistsTagsDialog(manager: PlaylistController.inst, playlistsNames: [playlistName]);
      case 'ratingSimple':
        final track = _resolveTrack(step);
        showSetTrackStatsDialogSimple(track: track, stats: track.statsRaw);
      case 'goToArtist':
        final track = _findTrack(step['track'] as String?) ?? allTracksInLibrary.firstWhereEff((e) => e.artistsList.length > 1);
        if (track != null) NamidaOnTaps.inst.onArtistsTap(track.toTrackExt().getArtists());
      case 'duplicates':
        NamidaOnTaps.inst.showDuplicatedDialogAction(PlaylistAddDuplicateAction.valuesForAdd);
      case 'tracksStats':
        final albumIdentifier = _resolveAlbum(step['album'] as String?, step['track'] as String?);
        final tracks = Indexer.inst.mainMapAlbums.value[albumIdentifier] ?? allTracksInLibrary;
        final title = albumIdentifier?.album ?? lang.tracks;
        final colorScheme = CurrentColor.inst.color;
        showTracksInfoDialog(
          tracks: tracks,
          title: title,
          playlistName: null,
          hasOwnOrder: albumIdentifier != null,
          artwork: ArtworkWidget(
            key: Key(tracks.pathToImage),
            track: tracks.trackOfImage,
            path: tracks.pathToImage,
            thumbnailSize: kTracksInfoArtworkSize,
            forceSquared: true,
            borderRadius: 8.0,
            blur: 0.0,
          ),
          colorScheme: colorScheme,
        );
      case 'libraryInfo':
        showLibraryTracksInfoDialog();
      case 'eggsUnlock':
        NamidaNavigator.inst.navigateDialog(
          dialog: UwuDialog(
            unlockable: EggUnlockable.crossfade,
            newEggs: const [],
            onEnable: () {},
          ),
        );
      case 'ytStats':
        const StatsPage(isYoutube: true).navigate();
      case 'ytVideoInfo':
        final videoId = step['id'] as String;
        final video = YoutubeID(id: videoId, playlistID: null);
        NamidaMiniPlayerYoutubeID.openInfoMenu(rootContext, video);
      case 'ytClearVideo':
        final videoId = step['id'] as String;
        showClearCacheDialog(videoIds: [videoId]);
      case 'ytDownload':
        final videoId = step['id'] as String;
        showDownloadVideoBottomSheet(
          videoId: videoId,
          playlistId: null,
          originalIndex: null,
          totalLength: null,
          streamInfoItem: null,
        );
      case 'ytAddToPlaylist':
        final videoId = step['id'] as String;
        showAddToPlaylistSheet(ids: [videoId], idsNamesLookup: const {});
      default:
        throw ArgumentError.value(name, 'name', 'unknown page or dialog');
    }
  }

  void _setSettings(Map<String, dynamic> step) {
    final file = step['file'] as String?;
    final values = step['values'] as Map<String, dynamic>;
    _rememberSettings(file, values.keys);
    _applySettings(file, values);
    // -- home fills only the sections that were on
    if (values.containsKey('homePageItems')) HomePageRefresher.requestRefresh();
  }

  void _rememberSettings(String? file, Iterable<String> keys) {
    final storedJson = _getStoredSettingsJson(file);
    final previousValues = {for (final key in keys) key: storedJson[key]};
    _sceneSettingsToRestore.add((file: file, values: previousValues));
  }

  /// only a scene that shows home refills it, its tab step lets the new mixes settle before the capture.
  void _applySceneMixes(Map<String, dynamic> scene, List<Map<String, dynamic>> steps) {
    final recommendedFirst = scene['recommendedFirst'] as String?;
    final showsHome = recommendedFirst != null || steps.any((step) => step['do'] == 'tab' && step['name'] == 'home');
    if (!showsHome) return;
    _sceneMixesSeed = _mixesSeed + _stableHashOf(scene['id'] as String);
    _recommendedFirst = recommendedFirst;
    HomePageRefresher.requestRefresh();
  }

  /// fnv-1a, String.hashCode isn't promised to stay the same between dart versions.
  static int _stableHashOf(String text) {
    var hash = 0x811c9dc5;
    for (final codeUnit in text.codeUnits) {
      hash = ((hash ^ codeUnit) * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  void _stopJellys() {
    if (!_isJellysInvading) return;
    NamidaJellys.setInvasion(false);
    _isJellysInvading = false;
  }

  void _restoreSceneSettings() {
    for (final restore in _sceneSettingsToRestore.reversed) {
      _applySettings(restore.file, restore.values);
    }
    _sceneSettingsToRestore.clear();
  }

  Map<String, dynamic> _getStoredSettingsJson(String? file) => switch (file) {
    'player' => settings.player.buildJson(),
    'youtube' => settings.youtube.buildJson(),
    'sync' => settings.sync.buildJson(),
    'extra' => settings.extra.buildJson(),
    'equalizer' => settings.equalizer.buildJson(),
    _ => settings.buildJson(),
  };

  /// a null value resets that key to its default.
  void _applySettings(String? file, Map<String, dynamic> values) {
    final json = {'_v': 2, ...values};
    switch (file) {
      case 'player':
        settings.player.applyBackupJson(json);
      case 'youtube':
        settings.youtube.applyBackupJson(json);
      case 'sync':
        settings.sync.applyBackupJson(json);
      case 'extra':
        settings.extra.applyBackupJson(json);
      case 'equalizer':
        settings.equalizer.applyBackupJson(json);
      default:
        settings.applyBackupJson(json);
    }
  }

  static const _kTapHoldMS = 60;
  static const _kLongPressHoldMS = 800;
  static const _kSwipeMoveSteps = 12;
  static const _kSwipeReleaseStillMS = 120;
  int _nextPointer = 1;

  /// a `swipe` stays held through the capture, the scene releases it after.
  _HeldSwipe? _heldSwipe;

  /// taps through the gesture arena directly, no os input is involved.
  Future<void> _tapText(Map<String, dynamic> step, int holdMS) async {
    final target = _findPointerTarget(step);
    final position = target.position;
    final label = step['text'] ?? step['icon'];
    await _log('tap $label at ${position.dx.round()},${position.dy.round()}');
    final pointer = _nextPointer++;
    final downEvent = PointerDownEvent(viewId: target.viewId, pointer: pointer, position: position);
    GestureBinding.instance.handlePointerEvent(downEvent);
    await Future.delayed(Duration(milliseconds: holdMS));
    final upEvent = PointerUpEvent(viewId: target.viewId, pointer: pointer, position: position);
    GestureBinding.instance.handlePointerEvent(upEvent);
  }

  /// drags the text or icon horizontally by `dx` and keeps holding it, so the capture shows the swipe midway.
  Future<void> _swipe(Map<String, dynamic> step) async {
    final target = _findPointerTarget(step);
    final dx = (step['dx'] as num).toDouble();
    final label = step['text'] ?? step['icon'];
    await _log('swipe $label by ${dx.round()}');
    final pointer = _nextPointer++;
    final downEvent = PointerDownEvent(viewId: target.viewId, pointer: pointer, position: target.position);
    GestureBinding.instance.handlePointerEvent(downEvent);
    final position = await _movePointer(target.viewId, pointer, target.position, Offset(dx, 0.0));
    _heldSwipe = (pointer: pointer, viewId: target.viewId, start: target.position, position: position);
  }

  static const _kPinchReach = Offset(140.0, 0.0);

  /// two fingers around the middle of the page, a [scale] below 1 zooms out.
  Future<void> _pinch(double scale) async {
    final page = boundaryKey.currentContext!;
    final viewId = View.of(page).viewId;
    final center = page.size!.center(Offset.zero);
    Future<void> moveFinger(Offset reach) async {
      final pointer = _nextPointer++;
      final start = center + reach;
      GestureBinding.instance.handlePointerEvent(PointerDownEvent(viewId: viewId, pointer: pointer, position: start));
      final end = await _movePointer(viewId, pointer, start, reach * (scale - 1));
      GestureBinding.instance.handlePointerEvent(PointerUpEvent(viewId: viewId, pointer: pointer, position: end));
    }

    await Future.wait([moveFinger(_kPinchReach), moveFinger(-_kPinchReach)]);
  }

  /// one move per frame, so the drag recognizer wins the arena and the dragged widget follows like a finger.
  Future<Offset> _movePointer(int viewId, int pointer, Offset from, Offset offset) async {
    final delta = offset / _kSwipeMoveSteps.toDouble();
    var position = from;
    for (var i = 0; i < _kSwipeMoveSteps; i++) {
      position += delta;
      final moveEvent = PointerMoveEvent(viewId: viewId, pointer: pointer, position: position, delta: delta);
      GestureBinding.instance.handlePointerEvent(moveEvent);
      await WidgetsBinding.instance.endOfFrame;
    }
    return position;
  }

  /// back to where it started and still for a moment before lifting, so the swipe settles without running its action.
  Future<void> _releaseHeldSwipe() async {
    final heldSwipe = _heldSwipe;
    if (heldSwipe == null) return;
    _heldSwipe = null;
    final backOffset = heldSwipe.start - heldSwipe.position;
    await _movePointer(heldSwipe.viewId, heldSwipe.pointer, heldSwipe.position, backOffset);
    await Future.delayed(const Duration(milliseconds: _kSwipeReleaseStillMS));
    final upEvent = PointerUpEvent(viewId: heldSwipe.viewId, pointer: heldSwipe.pointer, position: heldSwipe.start);
    GestureBinding.instance.handlePointerEvent(upEvent);
  }

  /// the center of a step's `text` or `icon`, where its pointer events land.
  _PointerTarget _findPointerTarget(Map<String, dynamic> step) {
    final isIcon = step.containsKey('icon');
    final element = isIcon ? _findIconElement(step) : _findTextElement(step, onlyHittable: true);
    final renderObject = element.renderObject;
    if (renderObject is! RenderBox) throw StateError('no box for ${step['text']}');
    final center = renderObject.size.center(Offset.zero);
    final position = renderObject.localToGlobal(center);
    final viewId = View.of(element).viewId;
    return (position: position, viewId: viewId);
  }

  Element _findTextElement(Map<String, dynamic> step, {required bool onlyHittable}) {
    final matches = _collectTextMatches(step, onlyHittable: onlyHittable);
    return _pickMatch(step, matches, step['text'] as String);
  }

  /// lazy lists only build what is near the viewport, so the topmost list (or the `within` row) pages on until the text is built.
  Future<Element> _scrollUntilTextBuilt(Map<String, dynamic> step) async {
    // -- a row is found first so it goes back after the capture, ensureVisible scrolls it even when the text was built
    final rowPosition = step['within'] == null ? null : _findScrollPositionFor(step);
    var matches = _collectTextMatches(step, onlyHittable: false);
    if (matches.isEmpty) {
      final position = rowPosition ?? _findScrollPosition();
      while (matches.isEmpty && position.pixels < position.maxScrollExtent) {
        position.jumpTo((position.pixels + position.viewportDimension).withMaximum(position.maxScrollExtent));
        await WidgetsBinding.instance.endOfFrame;
        matches = _collectTextMatches(step, onlyHittable: false);
      }
    }
    return _pickMatch(step, matches, step['text'] as String);
  }

  /// [onlyHittable] skips matches that are covered or invisible, a tap on them would land on something else.
  List<Element> _collectTextMatches(Map<String, dynamic> step, {required bool onlyHittable}) {
    final text = step['text'] as String;
    final isContains = step['contains'] as bool? ?? false;
    return _collectVisibleElements((element) {
      final renderObject = element.renderObject;
      if (element is! RenderObjectElement || renderObject is! RenderParagraph) return false;
      final paragraphText = renderObject.text.toPlainText();
      final isMatch = isContains ? paragraphText.contains(text) : paragraphText == text;
      return isMatch && (!onlyHittable || _isHittable(element));
    });
  }

  /// `icon` is a codepoint like `0xe9a5`, from `Broken` in icon_fonts/broken_icons.dart.
  Element _findIconElement(Map<String, dynamic> step) {
    final iconText = step['icon'] as String;
    final codePoint = int.parse(iconText);
    final matches = _collectVisibleElements((element) {
      final widget = element.widget;
      final isMatch = widget is Icon && widget.icon?.codePoint == codePoint;
      return isMatch && _isHittable(element);
    });
    return _pickMatch(step, matches, iconText);
  }

  static const _kHitAncestorMaxScreenFraction = 0.5;

  /// copies kept alive at zero opacity or behind another route still lay out, only the real one wins a hit test at its center.
  /// a card's own ink layer often covers its texts, so a hit on an ancestor smaller than half the screen counts too,
  /// the page sized ancestors a covered copy shares with whatever is on top don't.
  bool _isHittable(Element element) {
    final renderObject = element.renderObject;
    if (renderObject is! RenderBox) return false;
    final center = renderObject.size.center(Offset.zero);
    final position = renderObject.localToGlobal(center);
    final viewId = View.of(element).viewId;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, position, viewId);
    final hitTargets = result.path.map((entry) => entry.target).toSet();
    final screenSize = View.of(element).physicalSize / View.of(element).devicePixelRatio;
    final maxAncestorArea = screenSize.width * screenSize.height * _kHitAncestorMaxScreenFraction;
    RenderObject? current = renderObject;
    while (current is RenderBox && current.hasSize && current.size.width * current.size.height <= maxAncestorArea) {
      if (hitTargets.contains(current)) return true;
      current = current.parent;
    }
    return false;
  }

  static const _kMinScrollableSide = 100.0;

  /// for lazily built lists, where the text to scroll to doesn't exist yet.
  /// the topmost scrollable big enough to be a page or a dialog's list, small ones are chips rows and text fields.
  ScrollPosition _findScrollPosition() => _findPageScrollable().position;

  /// rows a scene scrolled go back after its capture, a kept alive page would show them scrolled in the next scenes.
  final _scrolledRows = <_ScrolledRow>[];

  /// the page (or the topmost list along `axis`), or with `within` the list holding that text (like a horizontal row on the page).
  ScrollPosition _findScrollPositionFor(Map<String, dynamic> step) {
    final rowText = step['within'] as String?;
    if (rowText == null) {
      final axis = Axis.values.getEnum(step['axis'] as String?);
      return _findPageScrollable(axis: axis).position;
    }
    final anchorStep = {'text': rowText};
    final anchor = _findTextElement(anchorStep, onlyHittable: true);
    final row = Scrollable.maybeOf(anchor);
    if (row == null) throw StateError('no list holds $rowText');
    _scrolledRows.add((row: row, pixels: row.position.pixels));
    return row.position;
  }

  void _restoreScrolledRows() {
    for (final scrolledRow in _scrolledRows.reversed) {
      final row = scrolledRow.row;
      if (row.mounted) row.position.jumpTo(scrolledRow.pixels);
    }
    _scrolledRows.clear();
  }

  _PageScrollable _findPageScrollable({Axis? axis}) {
    final matches = _collectVisibleElements((element) => element is StatefulElement && element.state is ScrollableState);
    for (final element in matches.reversed) {
      final state = element is StatefulElement ? element.state : null;
      final renderObject = element.renderObject;
      if (state is! ScrollableState || renderObject is! RenderBox) continue;
      if (axis != null && state.position.axis != axis) continue;
      final size = renderObject.size;
      if (size.width < _kMinScrollableSide || size.height < _kMinScrollableSide) continue;
      return (position: state.position, box: renderObject);
    }
    throw StateError('no scrollable');
  }

  /// in tree order, overlays and newer routes come last.
  List<Element> _collectVisibleElements(bool Function(Element element) test) {
    final matches = <Element>[];
    void visit(Element element) {
      final renderObject = element.renderObject;
      final isLaidOut = renderObject is RenderBox && renderObject.hasSize;
      if (isLaidOut && test(element) && !_isOffstage(renderObject)) matches.add(element);
      element.visitChildElements(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildElements(visit);
    return matches;
  }

  /// `index` picks among the matches, negative counts from the end. the last one by default, the topmost.
  Element _pickMatch(Map<String, dynamic> step, List<Element> matches, String label) {
    if (matches.isEmpty) throw StateError('not found: $label');
    final index = step['index'] as int? ?? -1;
    final resolvedIndex = index < 0 ? matches.length + index : index;
    if (resolvedIndex < 0 || resolvedIndex >= matches.length) throw StateError('no match #$index for $label, found ${matches.length}');
    return matches[resolvedIndex];
  }

  bool _isOffstage(RenderObject renderObject) {
    RenderObject? current = renderObject;
    while (current != null) {
      if (current is RenderOffstage && current.offstage) return true;
      current = current.parent;
    }
    return false;
  }

  SmartPlaylistWrapper? _findSmartPlaylist(String? name) {
    final smartPlaylists = SmartPlaylistsController.inst.smartPlaylistsList.value;
    return smartPlaylists.firstWhereEff((e) => e.value.name == name) ?? smartPlaylists.firstOrNull;
  }

  /// roles name songs, a loop video tagged like its song never stands in for it.
  Track? _findTrack(String? title) {
    if (title == null) return null;
    return allTracksInLibrary.firstWhereEff((e) => e is! Video && e.title == title);
  }

  Track _resolveTrack(Map<String, dynamic> step) {
    final track = _findTrack(step['track'] as String?);
    if (track != null) return track;
    final currentTrack = Player.inst.currentTrack?.track;
    return currentTrack ?? allTracksInLibrary.first;
  }

  /// the biggest genre when [name] is missing, the seed picks genres randomly.
  String _resolveGenre(String? name) {
    final genres = Indexer.inst.mainMapGenres.value;
    if (name != null && genres.containsKey(name)) return name;
    var biggestGenre = '';
    var biggestCount = -1;
    for (final e in genres.entries) {
      if (e.value.length <= biggestCount) continue;
      biggestCount = e.value.length;
      biggestGenre = e.key;
    }
    return biggestGenre;
  }

  List<Track> _resolveTracks(Map<String, dynamic> step) {
    final isFromAlbum = step['fromAlbum'] as bool? ?? false;
    final albumTrackTitle = isFromAlbum ? step['track'] as String? : null;
    final albumIdentifier = _resolveAlbum(step['album'] as String?, albumTrackTitle);
    final albumTracks = Indexer.inst.mainMapAlbums.value[albumIdentifier];
    if (albumTracks != null) return albumTracks;
    final track = _resolveTrack(step);
    return [track];
  }

  /// by name, or the album holding [trackTitle] so scenes survive the seed regrouping albums.
  AlbumIdentifierWrapper? _resolveAlbum(String? name, String? trackTitle) {
    final albums = Indexer.inst.mainMapAlbums.value;
    if (name != null) return albums.keys.firstWhereEff((e) => e.album == name);
    final track = _findTrack(trackTitle);
    if (track == null) return null;
    return albums.entries.firstWhereEff((e) => e.value.contains(track))?.key;
  }

  AlbumIdentifierWrapper? _findBiggestAlbum() {
    AlbumIdentifierWrapper? biggest;
    var biggestCount = 0;
    for (final e in Indexer.inst.mainMapAlbums.value.entries) {
      if (e.value.length <= biggestCount) continue;
      biggestCount = e.value.length;
      biggest = e.key;
    }
    return biggest;
  }

  Future<void> _play(Map<String, dynamic> step) async {
    final isFromAlbum = step['fromAlbum'] as bool? ?? false;
    final albumName = step['album'] as String?;
    final albumTrackTitle = isFromAlbum ? step['track'] as String? : null;
    final albumIdentifier = albumName == null && albumTrackTitle == null ? null : _resolveAlbum(albumName, albumTrackTitle);
    final albumTracks = albumIdentifier == null ? null : Indexer.inst.mainMapAlbums.value[albumIdentifier];
    final tracks = albumTracks ?? allTracksInLibrary;
    final source = albumIdentifier == null ? QueueSource.allTracks : QueueSource.album(albumIdentifier, albumIdentifier.album);
    await _playTracks(step, tracks, source);
  }

  /// pages play their own tracks unless `"play": false`, so the player colors match the page.
  Future<void> _playFromPage(Map<String, dynamic> step, List<Track>? tracks, QueueSource source) async {
    final shouldPlay = step['play'] as bool? ?? true;
    if (!shouldPlay || tracks == null || tracks.isEmpty) return;
    await _playTracks(step, tracks, source);
  }

  /// a named track missing from the library fails the scene, any other track would be shot in its place.
  Future<void> _playTracks(Map<String, dynamic> step, List<Track> tracks, QueueSource source) async {
    final trackTitle = step['track'] as String?;
    final track = _findTrack(trackTitle);
    if (trackTitle != null && track == null) throw StateError('no track titled $trackTitle');
    final trackIndex = track == null ? -1 : tracks.indexOf(track);
    final stepIndex = step['index'] as int? ?? 0;
    final index = trackIndex >= 0 ? trackIndex : stepIndex;
    final isPlaying = step['playing'] as bool? ?? true;
    await Player.inst.playOrPause(index, tracks, source, startPlaying: isPlaying, canAskBeforeReplacing: false);
    // -- replaying the current item toggles it, the requested state is applied after
    if (isPlaying) {
      await Player.inst.play();
    } else {
      await Player.inst.pause();
    }
    final shouldWaitForVideo = step['video'] as bool? ?? false;
    if (shouldWaitForVideo) await _waitForVideo();
    final seekSeconds = step['seek'] as num?;
    if (seekSeconds != null) await _seek(seekSeconds);
  }

  Future<void> _seek(num seconds) async {
    final seekMS = (seconds * 1000).round();
    final position = Duration(milliseconds: seekMS);
    await Player.inst.seek(position);
  }

  /// the bookmark at `seconds` of `track` becomes its `start` or `end`, the track then plays between them.
  Future<void> _setBookmarkRole(Map<String, dynamic> step) async {
    final track = _resolveTrack(step);
    final role = PlayableBookmarkRole.values.getEnum(step['role'] as String?);
    if (role == null) throw ArgumentError.value(step['role'], 'role', 'start or end');
    final seconds = step['seconds'] as num;
    final positionMS = (seconds * 1000).round();
    final bookmarks = await BookmarksController.inst.getBookmarks(track);
    final bookmark = bookmarks?.firstWhereEff((e) => (e.positionMS - positionMS).abs() < BookmarksController.kNearbyRangeMS);
    if (bookmark == null) throw StateError('no bookmark at ${seconds}s of ${track.title}');
    await BookmarksController.inst.toggleRole(track, bookmark, role);
  }

  static const _kVideoTimeoutMS = 60000;
  static const _kVideoPollMS = 250;

  Future<void> _waitForVideo() async {
    var waitedMS = 0;
    while (VideoController.inst.currentVideo.value == null && waitedMS < _kVideoTimeoutMS) {
      await Future.delayed(const Duration(milliseconds: _kVideoPollMS));
      waitedMS += _kVideoPollMS;
    }
    final videoPath = VideoController.inst.currentVideo.value?.path;
    await _log('video after ${waitedMS}ms: $videoPath');
  }

  static const _kVideoCacheTimeoutMS = 20 * 60 * 1000;
  static const _kVideoCachePollMS = 1000;

  /// a finished cache is `<id>_<quality>.mp4`, an unfinished one still ends in `.part`.
  Future<void> _waitForVideoCached(String videoId, int timeoutMS) async {
    final prefix = '${videoId}_';
    final videosDirectory = Directory(AppDirs.VIDEOS_CACHE);
    var waitedMS = 0;
    while (waitedMS < timeoutMS) {
      final isCached = videosDirectory.listSyncSafe().any((e) {
        final filename = e.path.getFilename;
        return filename.startsWith(prefix) && filename.endsWith('.mp4');
      });
      if (isCached) {
        await _log('$videoId cached after ${waitedMS}ms');
        return;
      }
      await Future.delayed(const Duration(milliseconds: _kVideoCachePollMS));
      waitedMS += _kVideoCachePollMS;
    }
    throw StateError('$videoId not cached after ${timeoutMS}ms');
  }
}

/// the app's root in screenshots mode: the capture boundary, and a full page capture's taller layout. the tree stays the
/// same with or without one, a reshaped root would remount the whole app.
class ScreenshotsRoot extends StatelessWidget {
  final Widget child;
  const ScreenshotsRoot({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final driver = ScreenshotsDriver.inst;
    return ValueListenableBuilder(
      valueListenable: driver._tallLayoutHeight,
      child: RepaintBoundary(
        key: driver.boundaryKey,
        child: child,
      ),
      builder: (context, tallHeight, boundary) {
        final mediaQuery = MediaQuery.of(context);
        final size = tallHeight == null ? mediaQuery.size : Size(mediaQuery.size.width, tallHeight);
        // -- hidden bars still leave a camera cutout's inset, the shots have no system ui so the emulator's cutout goes too
        final hidesSystemBars = driver.hidesSystemBars;
        final padding = hidesSystemBars ? mediaQuery.padding.copyWith(top: 0.0) : mediaQuery.padding;
        final viewPadding = hidesSystemBars ? mediaQuery.viewPadding.copyWith(top: 0.0) : mediaQuery.viewPadding;
        return OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: tallHeight,
          maxHeight: tallHeight,
          child: MediaQuery(
            data: mediaQuery.copyWith(size: size, padding: padding, viewPadding: viewPadding),
            child: boundary!,
          ),
        );
      },
    );
  }
}

/// a label and its rect, rounded to whole capture pixels so the same text drawn twice in one spot counts once.
class _CaptureRegion {
  final String label;
  final int x;
  final int y;
  final int w;
  final int h;

  const _CaptureRegion(this.label, this.x, this.y, this.w, this.h);

  factory _CaptureRegion.of(String label, Rect rect) => _CaptureRegion(label, rect.left.round(), rect.top.round(), rect.width.round(), rect.height.round());

  Map<String, Object> toJson({required String labelKey}) => {labelKey: label, 'x': x, 'y': y, 'w': w, 'h': h};

  @override
  bool operator ==(Object other) => other is _CaptureRegion && other.label == label && other.x == x && other.y == y && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(label, x, y, w, h);
}

typedef _SettingsValues = ({String? file, Map<String, dynamic> values});
typedef _CaptureRegions = ({List<_CaptureRegion> tiles, List<_CaptureRegion> texts});
typedef _TallPage = ({double windowHeight, RenderObject page});
typedef _PageScrollable = ({ScrollPosition position, RenderBox box});
typedef _PointerTarget = ({Offset position, int viewId});
typedef _HeldSwipe = ({int pointer, int viewId, Offset start, Offset position});
typedef _ScrolledRow = ({ScrollableState row, double pixels});
