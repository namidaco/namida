part of 'namida_channel.dart';

abstract class NamidaChannel {
  static final NamidaChannel inst = NamidaChannel._platform();

  static NamidaChannel _platform() {
    return NamidaPlatformBuilder.init(
      android: _NamidaChannelAndroid._init,
      ios: _NamidaChannelIOS._init,
      windows: _NamidaChannelWindows._internal,
      linux: _NamidaChannelLinux._internal,
      macos: _NamidaChannelMacOS._init,
    );
  }

  static NamidaAppIcons get defaultAppIconForPlatform => NamidaPlatformBuilder.initValue(
    android: NamidaAppIcons.namida,
    ios: NamidaAppIcons.namida,
    windows: NamidaJellys.enabled ? NamidaAppIcons.jellyda : NamidaAppIcons.namida,
    linux: NamidaJellys.enabled ? NamidaAppIcons.jellyda : NamidaAppIcons.namida,
    macos: NamidaJellys.enabled ? NamidaAppIcons.jellyda : NamidaAppIcons.namida,
  );
  static const defaultLayerIconForPlatform = 'assets/namida.png';

  final isInPip = false.obs;

  /// null until [refreshEnabledAppIcon] runs, and on platforms without app icons.
  final enabledAppIcon = Rxn<NamidaAppIcons>();

  Future<void> refreshEnabledAppIcon() async {
    if (!supportsAppIcons) return;
    final key = await _getEnabledAppIconKey();
    enabledAppIcon.value = NamidaAppIcons.values.getEnum(key);
  }

  Future<void> changeAppIcon(NamidaAppIcons type) async {
    await _changeAppIcon(type);
    await refreshEnabledAppIcon();
  }

  bool get canOpenFileInExplorer;
  Future<void>? openFileInExplorer(String filePath, {bool isDirectory = false});

  /// windows only, also minimizes a fullscreen window which window_manager refuses.
  Future<void> minimizeWindow() async {}

  bool get supportsAppIcons => false;
  Future<String?> _getEnabledAppIconKey() async => null;
  Future<void> _changeAppIcon(NamidaAppIcons type) async {}

  /// a null ratio disables entering pip, [sourceRect] is in physical pixels.
  Future<void> setPipState({required int? width, required int? height, required bool isPlaying, required Rect? sourceRect}) async {}

  /// an in-app snackbar where the system has no toasts.
  Future<void> showToast({required String message, required SnackDisplayDuration duration}) async {
    snackyy(message: message, displayDuration: duration);
  }

  Future<int> getPlatformSdk() async => 1;

  Future<bool> setMonoAudio(bool? enabled) async => false;

  Future<bool> setMusicAs({required String path, required List<SetMusicAsAction> types}) async => false;

  Future<bool> openSystemEqualizer(int? sessionId, {String? package}) async => false;

  Future<bool> openNamidaSync(String backupFolder, String musicFoldersJoined) async => false;

  Future<bool> openHomeWidgetSettings() async => false;

  final _multicastLockOwners = <MulticastLockOwner>{};

  /// android drops multicast packets unless a lock is held, it stays held while any owner needs it.
  void setMulticastLock(MulticastLockOwner owner, bool enabled) {
    final wasHeld = _multicastLockOwners.isNotEmpty;
    if (enabled) {
      _multicastLockOwners.add(owner);
    } else {
      _multicastLockOwners.remove(owner);
    }
    final isHeld = _multicastLockOwners.isNotEmpty;
    if (isHeld != wasHeld) _setMulticastLockNative(isHeld);
  }

  Future<void> _setMulticastLockNative(bool enabled) async {}

  Future<void> sendBroadcast(String action, Map<String, Object?> extras) async {}

  /// null [text] sends a stop. false when the SuperLyric module isn't active.
  Future<bool> sendSuperLyric({required String? title, required String? artist, required String? album, required String? text, required int startMS, required int endMS}) async =>
      false;

  Future<void> releaseSuperLyric() async {}

  /// lets android offer namida as a plugged usb dac's default app.
  Future<void> setUsbDacHandlerEnabled(bool enabled) async {}

  /// android 12+: the wallpaper color. desktop: the accent color of the system settings.
  Future<Color?> getSystemAccentColor() async => null;

  /// [onChanged] re-reads [getSystemAccentColor], called only by native change events. null stops listening.
  /// android needs none, the system recreates the activity when its palette changes.
  void setSystemAccentColorListener(void Function()? onChanged) {}

  static Future<Color?> _getSystemAccentColorFromChannel(MethodChannel channel) async {
    final argb = await channel.invokeMethod<int>('getSystemAccentColor');
    if (argb == null) return null;
    return Color(argb);
  }

  /// the proxy set in the system settings. env proxies are read for every platform by [NetworkProxyController].
  Future<NetworkProxy?> getSystemProxy() async => null;

  /// [onChanged] re-reads [getSystemProxy], called only by native change events.
  void listenSystemProxyChanges(Future<void> Function() onChanged) {}

  /// automation apps ask for it after changing files outside namida. [onRequested] is called only by native events.
  void listenLibraryRefreshRequests(void Function() onRequested) {}

  /// the proxy for networking outside dart & rhttp (android player streams, notification artwork). null restores the system behavior.
  Future<void> setAppProxy(NetworkProxy? proxy) async {}

  Future<bool> shareFiles(List<String> paths) async => false;

  Future<void> scanMediaFilesTry(List<String> paths) async {}

  /// files and links the system opened namida with, ex: "open in" or an oauth redirect. file urls arrive as paths.
  /// android & desktop get them through intents and launch args instead.
  Future<void> listenOpenedUrls(void Function(List<String> items) onItems) async {}

  /// ios resamples to the audio session rate, matching it to the source keeps the output bit-perfect.
  Future<void> setPreferredSampleRate(int sampleRate) async {}

  /// ios suspends the app shortly after leaving it unless audio plays, this asks for the time to finish ongoing work.
  /// sent again for every new batch the user starts, it renews what the system let expire.
  Future<void> setKeepRunningInBackground(bool keepRunning) async {}

  /// progress shown by ios for the work kept running by [setKeepRunningInBackground].
  Future<void> updateBackgroundWorkProgress({required int progress, required int totalProgress, required int itemsCount}) async {}

  Future<void> logPreviousAbnormalExits() async {}

  /// wether the media command (play, next, etc) that woke the app was sent by us (home widget/quick settings tile)
  /// or by an app browsing the library (android auto, wear).
  /// external commands (bluetooth, system media resumption, etc) can be sent without user intention,
  /// so they shouldn't start playback on a cold start.
  Future<bool> consumeTrustedMediaCommand() async => true;

  /// false while android auto/wear run the engine alone, flutter never answers `SystemChrome` calls then.
  bool get hasActivity => true;

  /// [fn] runs now, or once an activity attaches.
  Future<void> whenActivityAttached(Future<void> Function() fn) => fn();

  final _onResume = <FutureOr<void> Function()>[];
  final _onSuspending = <FutureOr<void> Function()>[];
  final _onDestroy = <FutureOr<void> Function()>[];

  void addOnDestroy(FutureOr<void> Function() fn) {
    _onDestroy.add(fn);
  }

  void addOnResume(FutureOr<void> Function() fn) {
    _onResume.add(fn);
  }

  void addOnSuspending(FutureOr<void> Function() fn) {
    _onSuspending.add(fn);
  }

  void removeOnDestroy(FutureOr<void> Function() fn) {
    _onDestroy.remove(fn);
  }

  void removeOnResume(FutureOr<void> Function() fn) {
    _onResume.remove(fn);
  }

  void removeOnSuspending(FutureOr<void> Function() fn) {
    _onSuspending.remove(fn);
  }
}

enum MulticastLockOwner {
  sync,
  partyHost,
  partyScan,
}

extension NamidaAppIconsUtils on NamidaAppIcons {
  bool get isJelly => this == NamidaAppIcons.jellyda;

  AuthorInfo get preferredAuthorInfo => authorInfos.first;

  String get authorInfoText {
    final info = preferredAuthorInfo;
    String finalText;
    String? username = info.username;
    if (username != null) {
      finalText = '@$username';
    } else {
      finalText = info.name;
    }
    final platform = info.platform?.name;
    if (platform != null) finalText += ' ($platform)';

    return finalText;
  }
}

// SPLASH_AUTO_GENERATED START
enum NamidaAppIcons {
  namida("assets/namida_icon.png", [AuthorInfo("شاكور", null, AuthorPlatform.discord, null), AuthorInfo("MSOB7YY", "MSOB7YY", AuthorPlatform.github, null)]),
  cutsie("assets/namida_icon_cutsie.webp", [AuthorInfo("smilez", null, AuthorPlatform.discord, AuthorAIModel.gpt4)]),
  jellyda("assets/namida_icon_jellyda.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  yukida("assets/namida_icon_yukida.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  cozyda("assets/namida_icon_cozyda.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  cutsieda("assets/namida_icon_cutsieda.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  kyunda("assets/namida_icon_kyunda.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  dokida("assets/namida_icon_dokida.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  namiween("assets/namida_icon_namiween.webp", [AuthorInfo("Tsuune", "tsuuneki", AuthorPlatform.discord, null), AuthorInfo("Tsuune", "TsunekiHouse", AuthorPlatform.telegram, null)]),
  eddy("assets/namida_icon_eddy.webp", [AuthorInfo(":𝟛𝓗𝓪𝓹𝓹𝔂", null, AuthorPlatform.discord, null)]),
  namichin("assets/namida_icon_namichin.webp", [AuthorInfo("Scarecloud", null, AuthorPlatform.discord, null)]),
  tetoda("assets/namida_icon_tetoda.webp", [AuthorInfo("𝙆𝙖𝙢𝙨𝙘", null, AuthorPlatform.discord, AuthorAIModel.unknown)]),
  space("assets/namida_icon_space.webp", [AuthorInfo(":𝟛𝓗𝓪𝓹𝓹𝔂", null, AuthorPlatform.discord, null)]),
  retro("assets/namida_icon_retro.png", [AuthorInfo("sgfreak", null, AuthorPlatform.discord, null)]),
  ookami("assets/namida_icon_ookami.webp", [AuthorInfo("神 ᴛᴀᴋᴜᴍɪ", null, AuthorPlatform.discord, AuthorAIModel.unknown)]),
  original("assets/namida_icon_original.webp", [AuthorInfo("MSOB7YY", "MSOB7YY", AuthorPlatform.github, AuthorAIModel.midjourney)]),
  enhanced("assets/namida_icon_enhanced.webp", [AuthorInfo("im_mehu", null, AuthorPlatform.discord, null)]),
  hollow("assets/namida_icon_hollow.png", [AuthorInfo("wispy", null, AuthorPlatform.discord, null)]),
  pastel("assets/namida_icon_pastel.webp", [AuthorInfo("cui", null, AuthorPlatform.discord, AuthorAIModel.gemini)]),
  monet("assets/namida_icon_monet.png", [AuthorInfo("Sujal", null, AuthorPlatform.telegram, null)]),
  glowy("assets/namida_icon_glowy.webp", [AuthorInfo("Sujal", null, AuthorPlatform.telegram, null)]),
  spooky("assets/namida_icon_spooky.webp", [AuthorInfo("Miguquis", null, AuthorPlatform.discord, AuthorAIModel.gemini)]),
  tired("assets/namida_icon_tired.webp", [AuthorInfo("Zephyr", null, AuthorPlatform.discord, AuthorAIModel.unknown)]),
  ;

  final String assetPath;
  final List<AuthorInfo> authorInfos;
  const NamidaAppIcons(this.assetPath, this.authorInfos);
}

class AuthorInfo {
  final String name;
  final String? username;
  final AuthorPlatform? platform;
  final AuthorAIModel? aiModel;

  const AuthorInfo(this.name, this.username, this.platform, this.aiModel);
}

enum AuthorPlatform {
  github,
  telegram,
  discord,
}

enum AuthorAIModel {
  midjourney,
  gemini,
  gpt4,
  unknown,
}

// SPLASH_AUTO_GENERATED END
