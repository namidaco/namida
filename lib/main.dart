// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart' show FlutterVolumeController;
import 'package:http_cache_stream/http_cache_stream.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:namico_db_wrapper/namico_db_wrapper.dart';
import 'package:path_provider/path_provider.dart' as pp;
import 'package:rhttp/rhttp.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:window_manager/window_manager.dart';

import 'package:namida/class/file_parts.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/backup_controller.dart';
import 'package:namida/controller/bookmarks_controller.dart';
import 'package:namida/controller/chapters_controller.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/directory_index.dart';
import 'package:namida/controller/eggs_controller.dart';
import 'package:namida/controller/ffmpeg_controller.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/home_widget_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/lyrics_integrations.dart';
import 'package:namida/controller/music_web_server/music_web_server_base.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/network_proxy_controller.dart';
import 'package:namida/controller/notification_controller.dart';
import 'package:namida/controller/now_playing_broadcaster.dart';
import 'package:namida/controller/party/party_controller.dart';
import 'package:namida/controller/pip_controller.dart';
import 'package:namida/controller/platform/app_single_instance/app_single_instance.dart';
import 'package:namida/controller/platform/base.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/platform/namida_storage/namida_storage.dart';
import 'package:namida/controller/platform/permission_manager/permission_manager.dart';
import 'package:namida/controller/platform/window_manager/window_manager.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/queue_controller.dart';
import 'package:namida/controller/rhythm_controller.dart';
import 'package:namida/controller/screenshots_driver.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/search_sort_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/shortcuts_controller.dart';
import 'package:namida/controller/smtc_controller.dart';
import 'package:namida/controller/storage_cache_manager.dart';
import 'package:namida/controller/subtitles_controller.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/controller/tagger_controller.dart';
import 'package:namida/controller/tray_controller.dart';
import 'package:namida/controller/version_controller.dart';
import 'package:namida/controller/video_controller.dart';
import 'package:namida/controller/waveform_controller.dart';
import 'package:namida/controller/window_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/arb/app_localizations.dart';
import 'package:namida/core/translations/fallback_delegates.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/ui_scale.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/main_page_wrapper.dart';
import 'package:namida/packages/scroll_physics_modified.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/general_popup_dialog.dart';
import 'package:namida/ui/pages/onboarding.dart';
import 'package:namida/ui/pages/party_page.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/effects/effects.dart';
import 'package:namida/ui/widgets/library/track_tile.dart';
import 'package:namida/ui/widgets/mascots/mascots.dart';
import 'package:namida/ui/widgets/mini_lyrics_window.dart';
import 'package:namida/ui/widgets/pip_view.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';
import 'package:namida/youtube/controller/youtube_controller.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';
import 'package:namida/youtube/controller/youtube_subscriptions_controller.dart';
import 'package:namida/youtube/controller/yt_miniplayer_ui_controller.dart';
import 'package:namida/youtube/pages/yt_playlist_subpage.dart';

void main(List<String> args) {
  runZonedGuarded(
    () async {
      final widgetsBinding = isDesktop ? _NamidaDesktopWidgetsBinding() : _NamidaWidgetsBinding();
      FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

      final singleInstance = AppSingleInstanceBase.instance;
      if (singleInstance != null) {
        await singleInstance.acquireSingleInstanceOrExit(args);
      }

      const app = Namida();
      const rootWidget = kScreenshotsMode
          ? ScreenshotsRoot(
              child: app,
            )
          : app;
      runApp(rootWidget);
    },
    (error, stack) => logger.error(error.runtimeType, e: error, st: stack),
    zoneValues: {
      'args': args,
    },
  );
}

Future<bool> _mainAppInitialization() async {
  List<String>? args;

  /// if `true`:
  /// 1. onboarding screen will show
  /// 2. `indexer` and `latest queue` will be executed after permission is granted.
  bool shouldShowOnBoarding = false;

  try {
    if (Platform.isAndroid) {
      // -- its not just obtaining sdk version.. we are making sure method channels are properly initialized on native side
      // -- cuz it can throw on some devices
      int tryCount = 0;
      while (NamidaDeviceInfo.sdkVersion < 0) {
        tryCount++;
        try {
          NamidaDeviceInfo.sdkVersion = await NamidaChannel.inst.getPlatformSdk();
        } catch (_) {
          await Future.delayed(const Duration(milliseconds: 200));
        }
        if (tryCount > 200) {
          // 200*200ms = 40s
          exit(1);
        }
      }
    } else if (Platform.isIOS) {
      NamidaDeviceInfo.iosVersion = await NamidaChannel.inst.getPlatformSdk().catchError((_) => -1);
    }

    await [
      WindowController.instance?.init(),
      SMTCController.instance?.init(),
      HomeWidgetController.instance?.init(),
    ].executeAllAndSilentReportErrors();

    ShortcutsController.instance?.init();

    // -- x this makes some issues with GestureDetector
    // GestureBinding.instance.resamplingEnabled = true; // for 120hz displays, should make scrolling smoother.

    /// Getting Device info
    NamidaDeviceInfo.fetchDeviceInfo();
    NamidaDeviceInfo.fetchPackageInfo().then((value) {
      // -- in case full path was updated before fetching version
      logger.updateLoggerPath();
      NamidaTaggerController.inst.updateLogsPath();
    });

    Future<void> fetchAppData() async {
      final appDatas = await NamidaStorage.inst.getStorageDirectoriesAppData();
      AppDirs.USER_DATA = NamidaStorage.inst.getUserDataDirectory(appDatas);
      logger.updateLoggerPath();
      NamidaTaggerController.inst.updateLogsPath();
    }

    Future<void> fetchRootDir() async {
      String? path;

      if (!isWindowsPortable) {
        Directory? dir;
        for (final fn in [
          pp.getApplicationSupportDirectory,
          pp.getApplicationDocumentsDirectory,
        ]) {
          try {
            dir = await fn();
            break;
          } catch (_) {}
        }
        path = dir?.path;
      }

      if (path == null) {
        final appDatas = await NamidaStorage.inst.getStorageDirectoriesAppData();
        path = appDatas.firstOrNull;
      }
      AppDirs.ROOT_DIR = path ?? '';
    }

    var paths = <String>[];

    await [
      fetchAppData(),
      fetchRootDir(),
      NamidaStorage.inst.getStorageDirectories().then((value) => paths = value),
      NamidaStorage.inst.getStorageDirectoriesAppCache().then((value) => AppDirs.APP_CACHE = value.firstOrNull ?? ''),
    ].executeAllAndSilentReportErrors();

    // -- android sdk must be initialized first
    if (!await PermissionManager.platform.requestStoragePermission(request: false)) {
      shouldShowOnBoarding = true;
    }

    if (paths.isEmpty) {
      final fallback = NamidaStorage.inst.defaultFallbackStoragePath;
      if (fallback != null) paths.add(fallback);
    }
    kStoragePaths.addAll(paths);
    AppDirs.INTERNAL_STORAGE = FileParts.joinPath(
      isWindowsPortable ? AppDirs.ROOT_DIR : paths[0],
      'Namida',
    );

    _initErrorInterpreters();
    _cleanOldLogsSync.thready((dirPath: AppDirs.LOGS_DIRECTORY, currentSuffix: AppPaths.getLogsSuffix()));

    // -- creating directories
    await AppDirs.values.map((p) => Directory(p).create(recursive: true)).executeAllAndSilentReportErrors();

    await NamidaStorage.inst.prepareUserData().ignoreError();

    if (NamidaFeaturesVisibility.isStoragePermissionNotRequired) {
      if (!shouldShowOnBoarding) {
        final settingsExist = await File(AppPaths.SETTINGS).exists().ignoreError() ?? false;
        shouldShowOnBoarding = !settingsExist;
      }
    }

    await settings.prepareAllSettings();
    NetworkProxyController.inst.init();
    NamidaStorage.inst.initPickedDirectories().ignoreError();
    Language.initialize(); // should be done as early as possible
    TrackTileManager.initialize();
    ShortcutsController.instance?.initUserShortcutsFromSettings();
    NamidaEffects.refreshSeason();
    EggsController.inst.refreshDateEgg();

    if (settings.directoriesToScan.value.isEmpty) {
      final defaultDirs = await _getDefaultDirectoriesToScan(paths);
      settings.directoriesToScan.update((list) => list.addAllNoDuplicates(defaultDirs.toList()));
    } else {
      final servers = settings.directoriesToScan.value.allServers();
      if (servers.isNotEmpty) {
        await MusicWebServerAuthDetails.manager.initialize(servers);
        ServerCacheController.inst.initialize().ignoreError();
      }
    }
  } catch (e, st) {
    logger.error('_mainAppInitialization', e: e, st: st);
  }

  try {
    final windowRestoration = WindowController.instance?.restorePosition(); // -- requires settings
    TrayController.instance?.init(); // -- requires paths

    args = Zone.current['args'] as List<String>? ?? [];
    // -- early so files forwarded by other instances join these
    if (args.isNotEmpty) NamidaReceiveIntentManager.executeLaunchArgs(args);

    final ytInfoInitSyncItemsCompleter = Completer<void>();

    /// even tho we don't really need to wait for queue, it's better as to
    /// minimize startup lag as this changes some app-level vars like color scheme
    FutureOr<void> prepareLatestQueue() {
      if (args != null && args.isNotEmpty) {
        // -- will play from args instead of latest queue
      } else if (!shouldShowOnBoarding) {
        return ytInfoInitSyncItemsCompleter.future.whenComplete(QueueController.inst.prepareLatestQueueAndLatestPlayedForSourceAsync);
      }
      QueueController.inst.markLatestQueueRestored();
    }

    YoutubeInfoController.initialize(ytInfoInitSyncItemsCompleter).catchError(logger.report);

    if (settings.player.internalPlayer.value.shouldInitializeMPV) {
      mk.MediaKit.ensureInitialized.ignoreError();
    }

    await [
      windowRestoration,
      if (!shouldShowOnBoarding) Indexer.inst.prepareTracksFile(startupBoost: true).whenComplete(Player.inst.refreshNotification),
      PlaylistController.inst.prepareDefaultPlaylistsFileAsync(),
      YoutubePlaylistController.inst.prepareDefaultPlaylistsFileAsync(),
      YoutubeSubscriptionsController.inst.loadSubscriptionsFileAsync(),
      ConnectivityController.inst.initialize(),
      NamidaChannel.inst.whenActivityAttached(_initActivityState),
      Rhttp.init().then(
        (_) async {
          final proxySettings = NetworkProxyController.inst.rhttpSettings;
          final client = await RhttpCompatibleClient.create(settings: proxySettings);
          final config = _HttpCacheCustomCacheConfig._(client);
          NetworkProxyController.inst.addOnChanged(config._onProxyChanged);
          await HttpCacheManager.init(config: config).ignoreError();
        },
      ),
      NamidaFFMPEG.configure(),
      ytInfoInitSyncItemsCompleter.future,
      NamidaDeviceInfo.packageInfoCompleter.future,
    ].executeAllAndSilentReportErrors();
    NamidaMascots.initialize();

    // -- best to initialize last, so that tracks are prepared (for info/colors) and rhttp is initialized (for network), etc.
    // -- lyrics integrations require the player, and must be active before the latest queue loads lyrics
    try {
      await Player.inst.initializePlayer().then((_) => LyricsIntegrations.init()).whenComplete(prepareLatestQueue);
    } catch (e, st) {
      logger.error('', e: e, st: st);
    }
    HomeWidgetController.onPlayerReady().ignoreError();

    if (SMTCController.instance != null) {
      Player.inst.refreshNotification();
    }

    ScrollSearchController.inst.initialize();
    Subtitles.inst.initialize();
    ChaptersController.inst.initialize();
    BookmarksController.inst.initialize();
  } catch (e, st) {
    logger.error('_mainAppInitialization 2', e: e, st: st);
  }

  NamidaReceiveIntentManager._appReadyCompleter.complete();
  if (args != null && args.isNotEmpty) {
    Player.inst.play();
  }
  return shouldShowOnBoarding;
}

Future<void> _initActivityState() {
  return [
    NamidaNavigator.setSystemUIImmersiveMode(false).then((_) => NamidaNavigator.setDefaultSystemUIOverlayStyle()),
    NamidaChannel.inst.refreshEnabledAppIcon(),
  ].executeAllAndSilentReportErrors();
}

Future<void> _secondaryAppInitialization(bool shouldShowOnBoarding) async {
  try {
    _initializeIntenties();
    _initLifeCycle();
    NamidaChannel.inst.logPreviousAbnormalExits().catchError(logger.report);

    YoutubeAccountController.initialize();
    PipController.inst.init();

    await [
      YoutubeInfoController.utils.fillBackupInfoMap(), // for history videos info.

      HistoryController.inst.prepareHistoryFile().then((_) => Indexer.inst.sortMediaTracksAndSubListsAfterHistoryPrepared()), //
      YoutubeHistoryController.inst.prepareHistoryFile(),

      PlaylistController.inst.prepareAllPlaylists(),
      YoutubePlaylistController.inst.prepareAllPlaylists(),

      VideoController.inst.initialize(),
      YoutubeController.inst.loadDownloadTasksInfoFileAsync(),

      NotificationManager.init(),
      if (!NamidaFeaturesVisibility.hidingVolumeHudIsAppWide) FlutterVolumeController.updateShowSystemUI(false),
    ].executeAllAndSilentReportErrors();

    QueueController.inst.prepareAllQueuesFile().catchError(logger.report);
    RhythmController.inst.loadIfAnalyzed().catchError(logger.report);

    CurrentColor.inst.initialize(); // --> !can block?

    if (!shouldShowOnBoarding) await BackupController.inst.checkForAutoBackup(); // --> !can block
    const StorageCacheManager().trimExtraFiles();
    VersionController.inst.ensureInitialized();
    SyncDiscovery.autoRestoreOnStartup();
    SyncSender.inst.setupAutoSync();
    _clearIntentCachedFiles(); // clearing files cached by intents
    // CurrentColor.inst.generateAllColorPalettes();
  } catch (e, st) {
    logger.error('_secondaryAppInitialization', e: e, st: st);
  }

  if (kScreenshotsMode) ScreenshotsDriver.inst.run();
}

void _recheckTimeAwareEssentials() async {
  YoutubeAccountController.fetchAccSupportDetails();
  await BackupController.inst.checkForAutoBackup();
  const StorageCacheManager().trimExtraFiles();
  VersionController.inst.ensureRefreshed();
  _clearIntentCachedFiles();
}

Future<Set<DirectoryIndex>> _getDefaultDirectoriesToScan(List<String> paths) async {
  final dirsToScanDefault = <DirectoryIndex>{};
  void addDirToScan(String path, {bool ignoreExists = false}) {
    try {
      if (ignoreExists || DirectoryIndexLocal(path).existsSync()) {
        dirsToScanDefault.add(DirectoryIndexLocal(path));
      }
    } catch (_) {}
  }

  if (Platform.isIOS) {
    // -- the files app only exposes the documents folder, music dropped anywhere in it counts.
    addDirToScan(paths[0], ignoreExists: true);
    return dirsToScanDefault;
  }

  for (final sp in kStoragePaths) {
    addDirToScan(FileParts.joinPath(sp, 'Music'), ignoreExists: !isDesktop);
  }
  if (Platform.isLinux) {
    try {
      final p = Process.runSync('xdg-user-dir', ['MUSIC']);
      if (p.exitCode == 0) {
        final outputPath = (p.stdout as String).split('\n').first.trim();
        if (outputPath.isNotEmpty && outputPath != NamidaPlatformBuilder.unixUserHome) {
          addDirToScan(outputPath);
        }
      }
    } catch (_) {}
  }
  if (Platform.isAndroid) {
    // -- its more common to find music in downloads for phones, unlike desktop.
    final downloadsFolder = FileParts.joinPath(paths[0], 'Download'); // pp.getDownloadsDirectory() returns app specific downloads, not what we want here
    addDirToScan(downloadsFolder, ignoreExists: true);
  }
  addDirToScan(AppDirs.INTERNAL_STORAGE, ignoreExists: true);

  return dirsToScanDefault;
}

void _cleanOldLogsSync(({String dirPath, String? currentSuffix}) params) {
  final dirPath = params.dirPath;
  final fileSuffix = params.currentSuffix;
  for (final e in Directory(dirPath).listSyncSafe()) {
    if (e is File) {
      final filename = e.path.getFilename;
      if (filename.startsWith('logs_') && fileSuffix != null && !filename.endsWith("$fileSuffix.txt")) {
        try {
          e.deleteSync();
        } catch (_) {}
      }
    }
  }
}

void _initErrorInterpreters() {
  Isolate.current.addErrorListener(
    RawReceivePort((dynamic pair) async {
      final isolateError = pair as List<dynamic>;
      logger.error(
        isolateError.first.runtimeType,
        e: isolateError.first,
        st: StackTrace.fromString(isolateError.last.toString()),
      );
    }).sendPort,
  );

  PlatformDispatcher.instance.onError = (e, st) {
    logger.error(e.runtimeType, e: e, st: st);
    return true;
  };

  FlutterError.onError = kDebugMode
      ? (details) {
          final msg = details.toString();
          logger.error(msg, e: details.exception, st: details.stack);
        }
      : (details) {
          final msg = details.toDiagnosticsNode().toDescription();
          logger.error(msg, e: details.exception, st: details.stack);
        };
}

void _initLifeCycle() {
  NamidaChannel.inst.addOnDestroy(() async {
    // -- process must go too, a new engine in it can't bind what this one holds (ex: sync server port)
    if (settings.player.killAfterDismissingApp.value.resolveShouldKill()) await Namida.disposeAllResourcesAndExit();
  });

  NamidaChannel.inst.addOnResume(CurrentColor.inst.refreshColorsFromDeviceWallpaper);
  NamidaChannel.inst.addOnResume(() {
    final context = namida.context;
    if (context != null) {
      try {
        _NamidaState.refreshSystemBarsColors(context, forceRefresh: true);
      } catch (_) {}
    }
  });
  NamidaChannel.inst.addOnResume(WaveformController.inst.calculateUIWaveform);
  NamidaChannel.inst.addOnResume(NamidaEffects.refreshSeasonIfDue);
  NamidaChannel.inst.addOnResume(EggsController.inst.refreshDateEggIfDue);
}

Future<void> _clearIntentCachedFiles() async {
  if (!(Platform.isAndroid || Platform.isIOS)) return;
  final cacheDir = await pp.getTemporaryDirectory();
  return Isolate.run(
    () {
      for (final e in cacheDir.listSyncSafe()) {
        if (e is File) {
          try {
            e.deleteSync();
          } catch (_) {}
        }
      }
    },
  );
}

void _initializeIntenties() {
  if (NamidaFeaturesVisibility.recieveSharingIntents) {
    // -- Recieving Initial Android Shared Intent.
    FlutterSharingIntent.instance.getInitialSharing().then(
      (items) => NamidaReceiveIntentManager.executeReceivedItems(items, (f) => f.value, (f) => f.realPath),
    );

    // -- Listening to Android Shared Intents.
    FlutterSharingIntent.instance.getMediaStream().listen(
      (items) => NamidaReceiveIntentManager.executeReceivedItems(items, (f) => f.value, (f) => f.realPath),
      onError: (err) => NamidaReceiveIntentManager.showErrorPlayingFileSnackbar(error: err.toString()),
    );
  }

  // -- ios & macos: opened files arrive as absolute paths, links keep their scheme
  NamidaChannel.inst.listenOpenedUrls(
    (items) => NamidaReceiveIntentManager.executeReceivedItems(items, (f) => f, (f) => f.startsWith('/') ? f : null),
  );
}

Future<bool> requestManageStoragePermission({bool request = true, bool showError = true, String? directoryToCreate}) async {
  return PermissionManager.platform.requestManageStoragePermission(
    request: request,
    showError: showError,
    directoryToCreate: directoryToCreate,
  );
}

BuildContext get rootContext => namida.rootNavigatorKey.currentContext!;

class Namida extends StatefulWidget {
  const Namida({super.key});

  @override
  State<Namida> createState() => _NamidaState();

  static bool _isExiting = false;

  /// macos asks before quitting (cmd+q, the dock & menu bar quit, logging out), and again from [disposeAllResourcesAndExit] itself.
  static Future<AppExitResponse> onExitRequested() async {
    if (_isExiting) return AppExitResponse.exit;
    await disposeAllResourcesAndExit();
  }

  static Future<Never> disposeAllResourcesAndExit() async {
    _isExiting = true;
    final hasWindowManager = WindowController.instance != null;
    await [
      if (hasWindowManager) windowManager.hide(),
      TrayController.instance?.dispose(),
    ].executeAllAndSilentReportErrors();
    await Future.any(
      [
        // -- usually it takes few milliseconds, but limit to 2 seconds just in case.
        Future.delayed(const Duration(seconds: 2)),
        Namida._disposeAllResources().ignoreError(),
      ],
    );
    if (Platform.isWindows) terminateProcessWindows();
    if (hasWindowManager) await windowManager.destroy().ignoreError();
    return exit(0); // -- destroy alone can take seconds to actually close the process
  }

  /// `exit` (ExitProcess) runs dll detach routines while the engine & gpu threads are still alive, some gpu drivers hang or crash there.
  static void terminateProcessWindows() {
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final getCurrentProcess = kernel32.lookupFunction<ffi.IntPtr Function(), int Function()>('GetCurrentProcess');
    final terminateProcess = kernel32.lookupFunction<ffi.Int32 Function(ffi.IntPtr process, ffi.Uint32 exitCode), int Function(int process, int exitCode)>('TerminateProcess');
    final currentProcess = getCurrentProcess();
    terminateProcess(currentProcess, 0);
  }

  static Future<void> _disposeAllResources() async {
    // -- before the dbs, it saves the last position into them
    await Player.inst.disposeForExit().catchError(logger.report);
    await YoutubeInfoController.history.watchReporter.waitForReports();
    YoutubeInfoController.dispose();
    await [
      PortsProvider.disposeAll(),
      ShortcutsController.instance?.dispose(),
      SearchSortController.inst.disposeResources(),
      NamicoDBWrapper.dispose(),
      NowPlayingBroadcaster.inst.waitForServerReports(),
      SMTCController.instance?.dispose(),
      AppSingleInstanceBase.instance?.dispose(),
    ].executeAllAndSilentReportErrors();
    await logger.dispose();
  }

  static final shouldAddEdgeAbsorbers = Platform.isAndroid || Platform.isIOS;

  /// `en` is prepended to be used as the resolution fallback instead of the first supported locale.
  static const _supportedLocales = <Locale>[Locale('en'), ...AppLocalizations.supportedLocales];

  static const _localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    FallbackMaterialLocalizationsDelegate(),
    FallbackCupertinoLocalizationsDelegate(),
    FallbackWidgetsLocalizationsDelegate(),
  ];
}

class _NamidaState extends State<Namida> {
  Widget buildMainApp(Widget widget, Brightness? platformBrightness) => ScrollConfiguration(
    behavior: const ScrollBehaviorModified(),
    child: ObxO(
      rx: Language.inst.currentLanguageRx,
      builder: (_, l) => Obx(
        key: ValueKey(l),
        (context) {
          final mode = settings.themeMode.valueR;
          final isLight = mode.checkIsLight(platformBrightness);
          final theme = AppThemes.inst.getAppTheme(CurrentColor.inst.currentColorScheme, isLight);
          final mainChild = WindowController.instance?.usingCustomWindowTitleBar == true
              ? WrapWithWindowGoodies(
                  child: widget,
                )
              : widget;

          const effectsOverlay = Positioned.fill(
            child: NamidaEffectsLayer.overlay(),
          );

          return NTheme(
            data: theme,
            child: WindowController.instance == null
                ? Stack(
                    fit: StackFit.passthrough,
                    children: [
                      mainChild,
                      effectsOverlay,
                    ],
                  )
                : ObxO(
                    rx: NamidaWindowManager.isMiniLyricsMode,
                    builder: (context, isMiniLyricsMode) => Stack(
                      fit: StackFit.expand,
                      children: [
                        Visibility(
                          maintainState: true,
                          visible: !isMiniLyricsMode,
                          child: mainChild,
                        ),
                        isMiniLyricsMode ? const MiniLyricsWindow() : effectsOverlay,
                        if (NamidaFeaturesVisibility.recieveDragAndDrop) const _NamidaDropZonesOverlay(),
                      ],
                    ),
                  ),
          );
        },
      ),
    ),
  );

  bool? _shouldShowOnBoarding;

  static const _timeAwareRecheckInterval = Duration(hours: 24);
  late DateTime _lastTimeAwareRecheck;
  Timer? _timeAwareRecheckTimer;

  @override
  void initState() {
    super.initState();
    _initStuff();
  }

  Future<void> _initStuff() async {
    final shouldShowOnBoarding = await _mainAppInitialization();
    setState(() => _shouldShowOnBoarding = shouldShowOnBoarding);

    FlutterNativeSplash.remove();

    final windowController = WindowController.instance;
    if (windowController != null) {
      // -- a window shown before its first frame is transparent then flashes white
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) => windowController.ensurePositionRestored(restoreBounds: false)).catchError(logger.report);
    }

    if (Platform.isLinux) {
      WidgetsBinding.instance.endOfFrame.then((_) => _secondaryAppInitialization(shouldShowOnBoarding));
    } else {
      Timer(
        Duration.zero,
        () => _secondaryAppInitialization(shouldShowOnBoarding),
      );
    }

    if (MusicWebServerAuthDetails.manager.hasMissingAuthRx.value) {
      Timer(
        const Duration(seconds: 3),
        MusicWebServerAuthDetails.manager.promptFillMissingAuthDialog,
      );
    }

    // -- without an activity the resume listener sends them once one attaches
    if (NamidaChannel.inst.hasActivity) WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSystemBarsColors());
    settings.themeMode.addListener(_refreshSystemBarsColors);

    _lastTimeAwareRecheck = DateTime.now();
    _timeAwareRecheckTimer = Timer.periodic(
      const Duration(minutes: 30),
      (_) => _recheckTimeAwareEssentialsIfDue(),
    );
    NamidaChannel.inst.addOnResume(_recheckTimeAwareEssentialsIfDue);
  }

  @override
  void dispose() {
    _timeAwareRecheckTimer?.cancel();
    NamidaChannel.inst.removeOnResume(_recheckTimeAwareEssentialsIfDue);
    super.dispose();
  }

  void _recheckTimeAwareEssentialsIfDue() {
    final now = DateTime.now();
    if (now.difference(_lastTimeAwareRecheck) < _timeAwareRecheckInterval) return;
    _lastTimeAwareRecheck = now;
    _recheckTimeAwareEssentials();
  }

  static void refreshSystemBarsColors(BuildContext context, {bool forceRefresh = false}) {
    final mode = settings.themeMode.value;
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    final isLight = mode.checkIsLight(platformBrightness);
    NamidaNavigator.inst.setSystemUIOverlayStyleCustom(isLight, forceRefresh: forceRefresh);
  }

  void _refreshSystemBarsColors() {
    return refreshSystemBarsColors(context);
  }

  @override
  Widget build(BuildContext context) {
    final shouldShowOnBoarding = _shouldShowOnBoarding;
    if (shouldShowOnBoarding == null) return const SizedBox();

    final shouldAddEdgeAbsorbers = Namida.shouldAddEdgeAbsorbers;
    final mainPageWrapper = shouldShowOnBoarding ? const FirstRunConfigureScreen() : const MainPageWrapper();
    Widget finalApp = Directionality(
      textDirection: TextDirection.ltr,
      child: ObxO(
        rx: NamidaChannel.inst.isInPip,
        builder: (context, showPipOnly) => ObxO(
          rx: NamidaWindowManager.isMiniLyricsMode,
          builder: (context, isMiniLyricsMode) => Container(
            color: isMiniLyricsMode ? Colors.transparent : Colors.black,
            alignment: Alignment.topLeft,
            child: Stack(
              alignment: Alignment.bottomLeft,
              children: [
                Visibility(
                  maintainState: true,
                  visible: !showPipOnly,
                  child: ObxO(
                    rx: Language.inst.currentLanguageRx,
                    builder: (context, language) => MaterialApp(
                      color: kDefaultIconLightColor,
                      key: const Key('namida_app'),
                      debugShowCheckedModeBanner: false,
                      navigatorKey: namida.rootNavigatorKey,
                      title: 'Namida',
                      shortcuts: ShortcutsController.instance?.appShortcuts,
                      actions: ShortcutsController.instance?.appActions,
                      // restorationScopeId: 'Namida',
                      // -- we use custom logic for translations, but the locale is still required for
                      // -- region-specific glyphs, ex: CJK ideographs are rendered differently per locale.
                      locale: language?.locale,
                      supportedLocales: [?language?.locale, ...Namida._supportedLocales],
                      localizationsDelegates: Namida._localizationsDelegates,
                      builder: (context, widget) {
                        Brightness platformBrightness = MediaQuery.platformBrightnessOf(context);
                        // overlay entries get rebuilt on any insertion/removal, so we create app here.

                        Widget mainApp = buildMainApp(widget!, platformBrightness);

                        // -- text scaling is applied here rather than above [MaterialApp], so keyboard insets
                        // -- & other media query changes dont recreate the app widget itself.
                        return Directionality(
                          textDirection: TextDirection.ltr,
                          child: _ScaledTextMediaQuery(
                            child: Overlay(
                              initialEntries: [
                                OverlayEntry(
                                  builder: (context) {
                                    final newPlatformBrightness = MediaQuery.platformBrightnessOf(context);
                                    if (newPlatformBrightness != platformBrightness) {
                                      platformBrightness = newPlatformBrightness;
                                      mainApp = buildMainApp(widget, platformBrightness);
                                      YoutubeMiniplayerUiController.inst.startDimTimer(brightness: platformBrightness);
                                    }
                                    return mainApp;
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      home: mainPageWrapper,
                    ),
                  ),
                ),

                // prevent accidental opening for drawer when performing back gesture
                if (shouldAddEdgeAbsorbers)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 18.0,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: FractionallySizedBox(
                        heightFactor: 0.8,
                        child: HorizontalDragDetector(
                          behavior: HitTestBehavior.translucent,
                          onUpdate: (_) {},
                        ),
                      ),
                    ),
                  ),

                // prevent accidental miniplayer/queue swipe up when performing home scween gesture
                if (shouldAddEdgeAbsorbers)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 18.0,
                    child: VerticalDragDetector(
                      behavior: HitTestBehavior.translucent,
                      onUpdate: (_) {},
                    ),
                  ),

                // prevent accidental miniplayer/queue swipe horizontal when performing home scween horizontal gesture
                if (shouldAddEdgeAbsorbers)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 18.0,
                    child: HorizontalDragDetector(
                      behavior: HitTestBehavior.translucent,
                      onUpdate: (_) {},
                    ),
                  ),

                // prevent accidental miniplayer swipe when performing back gesture
                if (shouldAddEdgeAbsorbers)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: 12.0,
                    child: HorizontalDragDetector(
                      behavior: HitTestBehavior.translucent,
                      onUpdate: (_) {},
                    ),
                  ),

                if (showPipOnly) const NamidaPipView(),
              ],
            ),
          ),
        ),
      ),
    );
    if (!NamidaFeaturesVisibility.accessibilitySemantics) finalApp = ExcludeSemantics(child: finalApp);
    if (NamidaFeaturesVisibility.recieveDragAndDrop) finalApp = _NamidaDropRegion(child: finalApp);

    return NamidaUIScaleWrapper(child: finalApp);
  }
}

class _ScaledTextMediaQuery extends StatelessWidget {
  final Widget child;
  const _ScaledTextMediaQuery({required this.child});

  @override
  Widget build(BuildContext context) {
    return ObxO(
      rx: settings.fontScaleFactor,
      builder: (context, fontScaleFactor) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(fontScaleFactor)),
        child: child,
      ),
    );
  }
}

class _HttpCacheCustomCacheConfig extends GlobalCacheConfig {
  _HttpCacheCustomCacheConfig._(RhttpCompatibleClient client)
    : _client = client,
      super(
        cacheDirectory: Directory(''),
        maxBufferSize: 25 * 1024 * 1024, // 25MB
        rangeRequestSplitThreshold: 512 * 1024, // 512KB
        customHttpClient: client,
      );

  RhttpCompatibleClient _client;

  /// read for every download, so a proxy change applies to the next one.
  @override
  RhttpCompatibleClient get httpClient => _client;

  void _onProxyChanged(NetworkProxy? _) {
    final proxySettings = NetworkProxyController.inst.rhttpSettings;
    _client = RhttpCompatibleClient.createSync(settings: proxySettings);
  }
}

/// [AnimationController]s cut their durations while [disableAnimations] is on, same as with the platform setting.
class _NamidaWidgetsBinding extends WidgetsFlutterBinding {
  @override
  bool get disableAnimations => settings.extra.reduceAnimations.value || super.disableAnimations;
}

/// raw pointer listeners run for any mouse button, back & forward shouldn't reach them.
class _NamidaDesktopWidgetsBinding extends _NamidaWidgetsBinding {
  @override
  void handlePointerEvent(PointerEvent event) {
    if (event is PointerDownEvent) {
      final didConsume = ShortcutsController.instance?.tryConsumeMouseButtons(event.buttons) ?? false;
      if (didConsume) return;
    }
    super.handlePointerEvent(event);
  }
}

class ScrollBehaviorModified extends ScrollBehavior {
  const ScrollBehaviorModified();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.android:
        return const BouncingScrollPhysicsModified();
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return const BouncingScrollPhysicsModified();
    }
  }
}

class NamidaReceiveIntentManager {
  static final _appReadyCompleter = Completer<void>();

  static var _pendingArgs = <String>[];
  static Timer? _pendingArgsTimer;

  // -- windows opens one process per selected file, the wait groups them
  static final _kArgsGroupDelay = Platform.isWindows ? const Duration(milliseconds: 400) : Duration.zero;

  static void executeLaunchArgs(List<String> launchArgs) {
    _pendingArgs.addAll(launchArgs);
    _pendingArgsTimer?.cancel();
    _pendingArgsTimer = Timer(_kArgsGroupDelay, _executePendingArgs);
  }

  static Future<void> _executePendingArgs() async {
    if (!_appReadyCompleter.isCompleted) await _appReadyCompleter.future;
    if (_pendingArgs.isEmpty) return;
    final args = _pendingArgs;
    _pendingArgs = <String>[];
    executeReceivedItems(args, (p) => p, (p) => p);
  }

  static void executeReceivedItems<T>(List<T> files, String? Function(T f) valueCallback, String? Function(T f) realPathCallback) {
    _executeReceivedItems(files, valueCallback, realPathCallback, null);
  }

  static void _executeReceivedItems<T>(List<T> files, String? Function(T f) valueCallback, String? Function(T f) realPathCallback, _DropZone? dropZone) {
    // -- deep links
    if (files.length == 1) {
      final linkRaw = valueCallback(files.first);
      if (linkRaw != null) {
        final link = Platform.isAndroid ? linkRaw.replaceAll(r'\', '') : linkRaw;
        if (link.startsWith('app://patreonauth.msob7y.namida')) {
          final link = Platform.isAndroid ? linkRaw.replaceAll(r'\', '') : linkRaw;
          YoutubeAccountController.membership.redirectUrlCompleter?.completeIfWasnt(link);
          return;
        }
        if (NowPlayingBroadcaster.inst.handleDiscordAuthRedirect(link)) return;
        if (PartyController.parseInvite(link) != null) {
          _runAfterNextFrame(() => NamidaPartyPage.openInvite(link));
          return;
        }
      }
    }
    _runAfterNextFrame(() async {
      if (files.isNotEmpty) {
        final paths = <String>[];
        final m3uPaths = <String>{};
        final textFilesPaths = <String>[];
        final unresolved = <String>[];

        bool addLinks(String text) {
          bool didAdd = false;
          for (final e in text.split('\n')) {
            final parts = e.split('https://');
            for (int i = 1; i < parts.length; i++) {
              final line = parts[i].trim();
              if (line.isEmpty) continue;
              paths.add("https://$line");
              didAdd = true;
            }
          }
          return didAdd;
        }

        for (var f in files) {
          final realPath = realPathCallback(f);
          if (realPath != null) {
            final path = Platform.isAndroid ? realPath.replaceAll(r'\', '') : realPath;
            if (NamidaFileExtensionsWrapper.m3u.isPathValid(path)) {
              m3uPaths.add(path);
            } else if (NamidaFileExtensionsWrapper.txt.isPathValid(path)) {
              textFilesPaths.add(path);
            } else {
              paths.add(path);
            }
          } else {
            final value = valueCallback(f);
            if (value != null) {
              if (value.startsWith('content://') || value.startsWith('file://')) {
                unresolved.add(value);
              } else {
                addLinks(value);
              }
            }
          }
        }

        final textFilesWithoutLinks = <String>[];
        for (final path in textFilesPaths) {
          String text;
          try {
            text = await File(path).readAsString();
          } catch (_) {
            unresolved.add(path);
            continue;
          }
          final didAddLinks = addLinks(text);
          if (!didAddLinks) textFilesWithoutLinks.add(path);
        }

        if (m3uPaths.isNotEmpty) {
          final allTracks = await PlaylistController.inst.readM3UFiles(m3uPaths);
          final action = dropZone?.toExternalFileAction() ?? OnExternalFileOpenAction.replaceQueue;
          final err = await _extractAndPlayExternalFiles(allTracks.map((e) => e.path), action);
          if (err != null) showErrorPlayingFileSnackbar(error: err);
        } else if (paths.isNotEmpty) {
          final youtubeIds = paths.map((e) {
            final id = e.getYoutubeID;
            return id == '' ? null : id;
          }).whereType<String>();
          final ytPlaylistsIds = paths.map((e) {
            final matchPlId = e.isEmpty ? null : NamidaLinkUtils.extractPlaylistId(e);
            return matchPlId;
          }).whereType<String>();
          if (youtubeIds.isNotEmpty) {
            if (dropZone != null) {
              dropZone.openYoutubeIds(youtubeIds);
            } else {
              settings.youtube.onYoutubeLinkOpen.value.execute(youtubeIds, isAutomatic: true);
            }
          } else if (ytPlaylistsIds.isNotEmpty) {
            for (final plid in ytPlaylistsIds) {
              YTHostedPlaylistSubpage.fromId(playlistId: plid, userPlaylist: null).navigate();
            }
          } else {
            // -- this for sussy links
            final existing = <String>[];
            for (final path in paths) {
              final type = FileSystemEntity.typeSync(path);
              if (type == FileSystemEntityType.file || type == FileSystemEntityType.directory) {
                existing.add(path);
              } else {
                unresolved.add(path);
              }
            }
            if (existing.isEmpty) {
              showErrorPlayingFileSnackbar(error: _fileNotFoundError(unresolved));
            } else {
              final action = dropZone?.toExternalFileAction() ?? settings.onExternalFileOpen.value;
              final err = await _extractAndPlayExternalFiles(existing, action);
              if (err != null) showErrorPlayingFileSnackbar(error: err);
            }
          }
        } else if (unresolved.isNotEmpty) {
          showErrorPlayingFileSnackbar(error: _fileNotFoundError(unresolved));
        } else if (textFilesWithoutLinks.isNotEmpty) {
          final pathsText = textFilesWithoutLinks.map((e) => e.toDisplayPath()).join(', ');
          showErrorPlayingFileSnackbar(error: 'No links found: $pathsText');
        }
      }
    });
  }

  static String _fileNotFoundError(List<String> paths) {
    final buffer = StringBuffer('File not found or not accessible');
    if (paths.isNotEmpty) {
      buffer.write(': ');
      final displayPaths = paths.map((e) => e.toDisplayPath());
      buffer.writeAll(displayPaths, ', ');
    }
    return buffer.toString();
  }

  static Future<String?> _extractAndPlayExternalFiles(Iterable<String> paths, OnExternalFileOpenAction action) async {
    try {
      final trs = await Indexer.inst.convertPathsToExternalTracks(paths);
      if (trs.isNotEmpty) {
        switch (action) {
          case OnExternalFileOpenAction.replaceQueue:
            await Player.inst.playOrPause(0, trs, QueueSource.externalFile);
          case OnExternalFileOpenAction.keepQueue:
            await Player.inst.playKeepingQueue(trs, QueueSource.externalFile);
          case OnExternalFileOpenAction.playNext:
            await Player.inst.addToQueue(trs, insertNext: true, isAutomatic: true);
          case OnExternalFileOpenAction.playLast:
            await Player.inst.addToQueue(trs, isAutomatic: true);
          case OnExternalFileOpenAction.alwaysAsk:
            await Player.inst.playWithOptions(0, trs, QueueSource.externalFile);
          case OnExternalFileOpenAction.showMenu:
            _showExternalTracksDialog(trs);
        }
        return null;
      } else {
        return 'Empty List (original ${paths.length} | extracted: ${trs.length})';
      }
    } catch (e, st) {
      logger.error('Error playing file', e: e, st: st);
      return e.toString();
    }
  }

  static void _showExternalTracksDialog(List<Track> tracks) {
    if (tracks.length == 1) {
      NamidaDialogs.inst.showTrackDialog(tracks.first, source: QueueSource.externalFile);
      return;
    }
    final subtitle = [tracks.displayTrackKeyword, tracks.totalDurationFormatted].join(' - ');
    showGeneralPopupDialog(
      tracks,
      lang.externalFiles,
      subtitle,
      QueueSource.externalFile,
      extractColor: false,
      forceSquared: true,
    );
  }

  static void showErrorPlayingFileSnackbar({String? error}) {
    _runAfterNextFrame(() {
      final errorMessage = error != null ? '($error)' : '';
      snackyy(title: lang.error, message: '${lang.couldntPlayFile} $errorMessage');
    });
  }

  // -- items can arrive while the app is idle, without a frame coming
  static void _runAfterNextFrame(void Function() callback) {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => callback());
    binding.ensureVisualUpdate();
  }
}

class _NamidaDropRegion extends StatelessWidget {
  final Widget child;
  const _NamidaDropRegion({required this.child});

  static final _hoveredZone = RxnO<_DropZone>();

  static DropOperation _getDropOperation(DropSession session) {
    final item = session.items.first;
    if (item.canProvide(Formats.plainText)) {
      return DropOperation.link;
    }
    if (item.canProvide(Formats.fileUri) || session.allowedOperations.contains(DropOperation.copy)) {
      return DropOperation.copy;
    }

    return DropOperation.none;
  }

  @override
  Widget build(BuildContext context) {
    return DropRegion(
      formats: Formats.standardFormats,
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        final operation = _getDropOperation(event.session);
        final regionSize = context.size;
        if (operation == DropOperation.none || regionSize == null) {
          _hoveredZone.value = null;
        } else {
          _hoveredZone.value = _DropZone.fromOffset(event.position.local.dy, regionSize.height);
        }
        return operation;
      },
      onDropLeave: (_) => _hoveredZone.value = null,
      onDropEnded: (_) => _hoveredZone.value = null,
      onPerformDrop: (event) async {
        final dropZone = _hoveredZone.value;
        _hoveredZone.value = null;
        final finalData = <String>[];
        for (final item in event.session.items) {
          final reader = item.dataReader;
          if (reader == null) continue;
          if (reader.canProvide(Formats.plainText)) {
            final completer = Completer<String?>();
            reader.getValue<String>(Formats.plainText, completer.complete, onError: (_) => completer.complete(null));
            final value = await completer.future.ignoreError();
            if (value != null) finalData.add(value);
          }
          if (reader.canProvide(Formats.fileUri)) {
            final completer = Completer<Uri?>();
            reader.getValue<Uri>(Formats.fileUri, completer.complete, onError: (_) => completer.complete(null));
            final value = await completer.future.ignoreError();
            if (value != null) finalData.add(value.toFilePath());
          }
        }
        NamidaReceiveIntentManager._executeReceivedItems(finalData, (f) => f, (f) => f, dropZone);
      },
      child: child,
    );
  }
}

class _NamidaDropZonesOverlay extends StatelessWidget {
  const _NamidaDropZonesOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ObxO(
        rx: _NamidaDropRegion._hoveredZone,
        builder: (context, hoveredZone) {
          final content = hoveredZone == null ? const SizedBox() : _DropZonesContent(hoveredZone: hoveredZone);
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: content,
          );
        },
      ),
    );
  }
}

class _DropZonesContent extends StatelessWidget {
  final _DropZone hoveredZone;
  const _DropZonesContent({required this.hoveredZone});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ColoredBox(
        color: Colors.black38,
        child: Padding(
          padding: _DropZone.getOverlayMargin(),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.96, end: 1.0),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            builder: (context, scale, child) => Transform.scale(
              scale: scale,
              child: child,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _DropZone.values
                  .map(
                    (e) => Expanded(
                      flex: e.flex,
                      child: _DropZoneBox(
                        zone: e,
                        isHovered: e == hoveredZone,
                      ),
                    ),
                  )
                  .toFixedList(),
            ),
          ),
        ),
      ),
    );
  }
}

class _DropZoneBox extends StatelessWidget {
  final _DropZone zone;
  final bool isHovered;
  const _DropZoneBox({required this.zone, required this.isHovered});

  static const _animationDuration = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final content = AnimatedOpacity(
      opacity: isHovered ? 1.0 : 0.5,
      duration: _animationDuration,
      curve: Curves.easeOut,
      child: AnimatedScale(
        scale: isHovered ? 1.0 : 0.94,
        duration: _animationDuration,
        curve: Curves.easeOutBack,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              zone.toIcon(),
              size: 28.0,
            ),
            const SizedBox(width: 12.0),
            NamidaText(
              zone.toText(),
              style: const NText(.large, size: .s20),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: NBuilder(
        selfAnimated: true,
        builder: (context, colors) {
          final backgroundColor = colors.card.withOpacityExt(isHovered ? 0.95 : 0.85);
          final borderColor = colors.onSurface.withOpacityExt(isHovered ? 0.2 : 0.06);
          return AnimatedDecoration(
            duration: _animationDuration,
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: backgroundColor,
              border: Border.all(color: borderColor),
              borderRadius: BorderRadius.circular(16.0.multipliedRadius),
            ),
            child: content,
          );
        },
      ),
    );
  }
}

enum _DropZone {
  play(flex: 5),
  choose(flex: 2),
  more(flex: 1),
  ;

  final int flex;
  const _DropZone({required this.flex});

  static const _overlayHorizontalMargin = 12.0;
  static const _overlayVerticalMargin = 8.0;
  static final _totalFlex = values.fold<int>(0, (total, e) => total + e.flex);

  static EdgeInsets getOverlayMargin() {
    final titleBarHeight = WindowController.instance?.windowTitleBarHeightIfActive ?? 0.0;
    return EdgeInsets.fromLTRB(
      _overlayHorizontalMargin,
      _overlayVerticalMargin + titleBarHeight,
      _overlayHorizontalMargin,
      _overlayVerticalMargin,
    );
  }

  static _DropZone fromOffset(double dy, double height) {
    final margin = getOverlayMargin();
    final zonesY = dy - margin.top;
    final zonesHeight = height - margin.vertical;
    final position = zonesY / zonesHeight * _totalFlex;
    var zoneEnd = 0;
    for (final zone in values) {
      zoneEnd += zone.flex;
      if (position < zoneEnd) return zone;
    }
    return values.last;
  }

  String toText() => switch (this) {
    _DropZone.play => lang.play,
    _DropZone.choose => '${lang.play} (${lang.choose})',
    _DropZone.more => lang.more,
  };

  IconData toIcon() => switch (this) {
    _DropZone.play => Broken.play,
    _DropZone.choose => Broken.row_vertical,
    _DropZone.more => Broken.more,
  };

  OnExternalFileOpenAction toExternalFileAction() => switch (this) {
    _DropZone.play => OnExternalFileOpenAction.replaceQueue,
    _DropZone.choose => OnExternalFileOpenAction.alwaysAsk,
    _DropZone.more => OnExternalFileOpenAction.showMenu,
  };

  Future<void> openYoutubeIds(Iterable<String> ids) async {
    switch (this) {
      case _DropZone.play:
        await OnYoutubeLinkOpenAction.play.execute(ids);
      case _DropZone.choose:
        final videos = ids.map((id) => YoutubeID(id: id, playlistID: null)).toFixedList();
        await Player.inst.playWithOptions(0, videos, QueueSourceYoutubeID.ytExternalLink);
      case _DropZone.more:
        await OnYoutubeLinkOpenAction.alwaysAsk.execute(ids);
    }
  }
}
