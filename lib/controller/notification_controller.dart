import 'package:flutter/material.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:namida/controller/json_to_history_parser.dart';
import 'package:namida/controller/platform/base.dart';
import 'package:namida/controller/platform/permission_manager/permission_manager.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/translations/language.dart';

class NotificationManager {
  static final instance = NotificationManager._platform();
  const NotificationManager._();

  static NotificationManager _platform() {
    return NamidaPlatformBuilder.initValue(
      android: const NotificationManager._(),
      ios: const _NotificationManagerSuppressed._(),
      windows: const _NotificationManagerSuppressed._(),
      linux: const _NotificationManagerSuppressed._(),
      macos: const _NotificationManagerSuppressed._(),
    );
  }

  static final _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

  static const _historyImportID = 1;
  static const _historyImportPayload = 'history_import';

  static const _youtubeDownloadID = 2;
  static const _youtubeDownloadPayload = 'youtube_download';
  static const _youtubeDownloadTag = 'youtube_download';

  static const _serverCachePayload = 'server_cache';
  static const _serverCacheTag = 'server_cache';

  // -- old ones were high importance, which can't be lowered after creation
  static const _legacyChannelsIds = ['1', '2'];
  static bool _didDeleteLegacyChannels = false;

  /// requested once a notification is about to be shown, see [ensureCanNotify].
  static const _darwinInitializationSettings = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );

  static Future<bool?> init() {
    final didInit = _flutterLocalNotificationsPlugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_musicnote'),
        windows: WindowsInitializationSettings(
          appName: 'Namida',
          appUserModelId: 'namidaco.namida.notification',
          guid: '51435cfe-f7be-4a73-82c1-50d53a8e7ae6',
          iconPath: AppPaths.NAMIDA_LOGO_LAYER,
        ),
        linux: const LinuxInitializationSettings(
          defaultActionName: 'namidaco.namida.notification',
        ),
        iOS: _darwinInitializationSettings,
        macOS: _darwinInitializationSettings,
      ),
      onDidReceiveBackgroundNotificationResponse: _onDidReceiveLocalNotification,
      onDidReceiveNotificationResponse: _onDidReceiveLocalNotification,
    );
    _flutterLocalNotificationsPlugin.cancelAll();
    return didInit;
  }

  Future<void> ensureCanNotify() async {
    if (!_didDeleteLegacyChannels) {
      _didDeleteLegacyChannels = true;
      _deleteLegacyChannels();
    }
    try {
      await PermissionManager.platform.requestNotificationsPermission();
    } catch (_) {}
  }

  static void _deleteLegacyChannels() {
    final androidPlugin = _flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;
    for (final channelId in _legacyChannelsIds) {
      androidPlugin.deleteNotificationChannel(channelId: channelId).ignoreError();
    }
  }

  DownloadNotifications get _downloadNotifications => settings.youtube.downloadNotifications.value;

  bool _shouldPostDownloadResult({required bool failed}) {
    return switch (_downloadNotifications) {
      DownloadNotifications.disableAll => false,
      DownloadNotifications.showAll => true,
      DownloadNotifications.showFailedOnly => failed,
    };
  }

  static void mediaNotification({
    required String title,
    required String subText,
    required String subtitle,
    String? imagePath,
    required int progressMS,
    required int durationMS,
    required DateTime displayTime,
    required Color? color,
  }) {
    const id = 10;
    final pic = imagePath == null ? null : FilePathAndroidBitmap(imagePath);

    _flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: subtitle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          '$id',
          'media',
          channelDescription: 'media',
          groupKey: '$id',
          category: AndroidNotificationCategory.progress,
          setAsGroupSummary: true,
          channelShowBadge: false,
          importance: Importance.high,
          priority: Priority.high,
          onlyAlertOnce: true,
          showProgress: true,
          ongoing: true,
          visibility: NotificationVisibility.public,
          styleInformation: const MediaStyleInformation(), // this gets displayed instead of subtitle
          largeIcon: pic,
          progress: progressMS,
          maxProgress: durationMS,
          icon: 'ic_stat_musicnote',
          subText: subText,
          color: color,
          colorized: true,
          // showWhen: displayTime != null,
          when: displayTime.millisecondsSinceEpoch,
          // tag: tag,
        ),
      ),
      // payload: payload,
    );
  }

  /// false when [downloadYoutubeNotification] shows nothing, its title & image don't need to be fetched.
  bool get postsDownloadProgress => _downloadNotifications != DownloadNotifications.disableAll;

  void downloadYoutubeNotification({
    required String title,
    String? imagePath,
    required int doneCount,
    required int itemsCount,
    required double runningItemsFraction,
    required int bytes,
    required int totalBytes,
    required int speedInBytes,
    required DateTime displayTime,
  }) {
    final bytesText = '${_bytesProgressText(bytes, totalBytes)} (${speedInBytes.fileSizeFormatted}/s)';
    final body = itemsCount > 1 ? '$doneCount/$itemsCount • $bytesText' : bytesText;
    final progress = ((doneCount + runningItemsFraction) * 1000).round();
    _createProgressNotification(
      id: _youtubeDownloadID,
      progress: progress,
      maxProgress: itemsCount * 1000,
      title: title,
      body: body,
      payload: _youtubeDownloadPayload,
      imagePath: imagePath,
      tag: _youtubeDownloadTag,
      displayTime: displayTime,
    );
  }

  Future<void> _removeDownloadingYoutubeNotification() async {
    await _flutterLocalNotificationsPlugin.cancel(id: _youtubeDownloadID, tag: _youtubeDownloadTag);
  }

  void doneDownloadingYoutubeNotification({
    required List<String> finishedNames,
    required List<String> failedNames,
  }) {
    final finishedCount = finishedNames.length;
    final failedCount = failedNames.length;
    final itemsCount = finishedCount + failedCount;
    final failed = failedCount > 0;
    if (itemsCount == 0 || !_shouldPostDownloadResult(failed: failed)) {
      _removeDownloadingYoutubeNotification();
      return;
    }

    final firstName = finishedNames.firstOrNull ?? failedNames.first;
    final title = itemsCount == 1 ? firstName : lang.downloads;
    final body = [
      if (finishedCount > 0) lang.countVideos(count: finishedCount),
      if (failed) '${lang.failed}: $failedCount',
    ].join(' • ');
    final names = failed ? failedNames : finishedNames;
    _createNotification(
      id: _youtubeDownloadID,
      channel: failed ? _NotificationChannel.failed : _NotificationChannel.finished,
      title: title,
      body: body,
      subText: failed ? 'error' : '100% ✓',
      payload: _youtubeDownloadPayload,
      lines: itemsCount > 1 ? names : null,
      tag: _youtubeDownloadTag,
      displayTime: DateTime.now(),
    );
  }

  void serverCacheNotification({
    required String title,
    required int progress,
    required int total,
    required DateTime displayTime,
    required bool isRunning,
  }) {
    final body = _bytesProgressText(progress, total);
    _createProgressNotification(
      id: _youtubeDownloadID,
      progress: progress,
      maxProgress: total,
      title: title,
      body: body,
      payload: _serverCachePayload,
      tag: _serverCacheTag,
      displayTime: displayTime,
      ongoing: isRunning,
    );
  }

  Future<void> removeServerCacheNotification() async {
    await _flutterLocalNotificationsPlugin.cancel(id: _youtubeDownloadID, tag: _serverCacheTag);
  }

  void doneServerCacheNotification({
    required String title,
    required String subtitle,
    required bool failed,
  }) {
    if (!_shouldPostDownloadResult(failed: failed)) {
      removeServerCacheNotification();
      return;
    }
    _createNotification(
      id: _youtubeDownloadID,
      channel: failed ? _NotificationChannel.failed : _NotificationChannel.finished,
      title: title,
      body: subtitle,
      subText: failed ? 'error' : '100% ✓',
      payload: _serverCachePayload,
      tag: _serverCacheTag,
      displayTime: DateTime.now(),
    );
  }

  void importHistoryNotification(String title, int parsed, int total, DateTime displayTime) {
    final body = '${parsed.formatDecimal()} / ${total.formatDecimal()}';
    _createProgressNotification(
      id: _historyImportID,
      progress: parsed,
      maxProgress: total,
      title: title,
      body: body,
      payload: _historyImportPayload,
      displayTime: displayTime,
    );
  }

  void doneImportingHistoryNotification(String title, String resultsText) {
    _createNotification(
      id: _historyImportID,
      channel: _NotificationChannel.finished,
      title: title,
      body: resultsText,
      subText: '100% ✓',
      payload: _historyImportPayload,
      displayTime: DateTime.now(),
    );
  }

  void failedImportingHistoryNotification(String title, String error) {
    _createNotification(
      id: _historyImportID,
      channel: _NotificationChannel.failed,
      title: title,
      body: error,
      subText: 'error',
      payload: '',
      displayTime: DateTime.now(),
    );
  }

  static void _onDidReceiveLocalNotification(NotificationResponse details) async {
    if (details.payload == _historyImportPayload) {
      JsonToHistoryParser.inst.showParsingProgressDialog();
    }
  }

  void _createNotification({
    required int id,
    required _NotificationChannel channel,
    required String title,
    required String body,
    required String subText,
    required String payload,
    List<String>? lines,
    String? tag,
    required DateTime? displayTime,
  }) {
    final style = lines == null ? null : InboxStyleInformation(lines, summaryText: body);
    _flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.channelName,
          channelShowBadge: channel.showBadge,
          importance: channel.importance,
          priority: channel.priority,
          ongoing: false,
          visibility: NotificationVisibility.public,
          styleInformation: style,
          icon: 'ic_stat_musicnote',
          subText: subText,
          tag: tag,
          showWhen: displayTime != null,
          when: displayTime?.millisecondsSinceEpoch,
        ),
      ),
      payload: payload,
    );
  }

  static String _bytesProgressText(int bytes, int totalBytes) => '${bytes.fileSizeFormatted} / ${totalBytes.fileSizeFormatted}';

  static void _createProgressNotification({
    required int id,
    required int progress,
    required int maxProgress,
    required String title,
    required String body,
    required String payload,
    String? imagePath,
    String? tag,
    required DateTime? displayTime,
    bool ongoing = true,
  }) {
    final p = progress / maxProgress;
    final pic = imagePath == null ? null : FilePathAndroidBitmap(imagePath);
    const channel = _NotificationChannel.progress;

    _flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.channelName,
          category: AndroidNotificationCategory.progress,
          channelShowBadge: channel.showBadge,
          importance: channel.importance,
          priority: channel.priority,
          onlyAlertOnce: true,
          showProgress: true,
          ongoing: ongoing,
          visibility: NotificationVisibility.public,
          styleInformation: BigTextStyleInformation(body), // this gets displayed instead of subtitle
          largeIcon: pic,
          maxProgress: maxProgress,
          icon: 'ic_stat_musicnote',
          progress: progress,
          subText: '${((p.isFinite ? p : 0) * 100).round()}%',
          showWhen: displayTime != null,
          when: displayTime?.millisecondsSinceEpoch,
          tag: tag,
        ),
      ),
      payload: payload,
    );
  }
}

class _NotificationManagerSuppressed extends NotificationManager {
  const _NotificationManagerSuppressed._() : super._();

  @override
  bool get postsDownloadProgress => false;

  @override
  void downloadYoutubeNotification({
    required String title,
    String? imagePath,
    required int doneCount,
    required int itemsCount,
    required double runningItemsFraction,
    required int bytes,
    required int totalBytes,
    required int speedInBytes,
    required DateTime displayTime,
  }) {
    return;
  }

  @override
  void serverCacheNotification({
    required String title,
    required int progress,
    required int total,
    required DateTime displayTime,
    required bool isRunning,
  }) {
    return;
  }

  @override
  void importHistoryNotification(String title, int parsed, int total, DateTime displayTime) {
    return;
  }
}

enum _NotificationChannel {
  progress('progress', 'Progress', Importance.low, Priority.low, false),
  finished('finished', 'Finished', Importance.low, Priority.low, true),
  failed('failed', 'Failed', Importance.defaultImportance, Priority.defaultPriority, true),
  ;

  final String id;
  final String channelName;
  final Importance importance;
  final Priority priority;
  final bool showBadge;

  const _NotificationChannel(this.id, this.channelName, this.importance, this.priority, this.showBadge);
}
