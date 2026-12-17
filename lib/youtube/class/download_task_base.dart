import 'dart:io';

import 'package:namida/core/extensions.dart';

class DownloadTaskFilename {
  static final int _fullPathLimit = Platform.isWindows
      ? 258
      : Platform.isMacOS || Platform.isIOS
      ? 1024
      : 4096;

  static const _kInvalidFilenameChars = r'*#\$|/\\!^:"\?%<>\u2F38\u2044\u29F8';

  /// control characters are valid in file names everywhere except windows.
  static final RegExp cleanupFilenameRegex = RegExp(Platform.isWindows ? '[$_kInvalidFilenameChars' r'\x00-\x1F]' : '[$_kInvalidFilenameChars]', caseSensitive: false);
  static String badCharactersIn(String filename) => filename.split('').where(cleanupFilenameRegex.hasMatch).toSet().join();
  static String cleanupFilename(String filename, {required String parentDirPath}) {
    final cleaned = filename.replaceAll(cleanupFilenameRegex, '_');
    final maxLength = 255.withMaximum(_fullPathLimit - parentDirPath.length);
    if (cleaned.length <= maxLength) return cleaned;
    final dotIndex = cleaned.lastIndexOf('.');
    final ext = dotIndex > 0 ? cleaned.substring(dotIndex) : '';
    if (ext.length >= maxLength) return cleaned.substring(0, maxLength);
    return '${cleaned.substring(0, maxLength - ext.length)}$ext';
  }

  /// `name.ext` -> `name (number).ext`, trimming the name if needed to keep the suffix within limits.
  static String withNumberSuffix(String filename, int number, {required String parentDirPath}) {
    final dotIndex = filename.lastIndexOf('.');
    final base = dotIndex > 0 ? filename.substring(0, dotIndex) : filename;
    final ext = dotIndex > 0 ? filename.substring(dotIndex) : '';
    final suffix = ' ($number)';
    final maxBaseLength = (255.withMaximum(_fullPathLimit - parentDirPath.length) - ext.length - suffix.length).withMinimum(0);
    final trimmedBase = base.length > maxBaseLength ? base.substring(0, maxBaseLength) : base;
    return '$trimmedBase$suffix$ext';
  }

  // A batch of tasks can share the same timestamp. Seed once, then assign a distinct key per row.
  static int _nextKey = DateTime.now().microsecondsSinceEpoch;

  String filename;
  final String key;

  static DownloadTaskFilename create({
    required String initialFilename,
  }) => DownloadTaskFilename._(
    filename: initialFilename,
    key: _createKey(),
  );

  DownloadTaskFilename._({
    required this.filename,
    required String? key,
  }) : this.key = key ?? _createKey();

  DownloadTaskFilename copyWithNewName(String newFilename) => DownloadTaskFilename._(filename: newFilename, key: key);

  static String _createKey() => (_nextKey++).toString();

  @override
  String toString() => filename;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'filename': filename,
      'key': key,
    };
  }

  factory DownloadTaskFilename.fromMap(dynamic value) {
    if (value is Map) {
      return DownloadTaskFilename._(
        filename: value['filename'] as String? ?? 'UNKNOWN_FILENAME',
        key: value['key'] as String?,
      );
    }
    // -- old string only
    return DownloadTaskFilename._(
      filename: value as String,
      key: null,
    );
  }

  @override
  bool operator ==(other) {
    return other is DownloadTaskFilename && key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

class DownloadTaskVideoId {
  final String videoId;

  const DownloadTaskVideoId({
    required this.videoId,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DownloadTaskVideoId) return false;
    return videoId == other.videoId;
  }

  @override
  int get hashCode => videoId.hashCode;

  @override
  String toString() => videoId;
}

class DownloadTaskGroupName {
  final String groupName;

  DownloadTaskGroupName({
    required String groupName,
  }) : this.groupName = _sanitize(groupName);

  static String _sanitize(String name) {
    int charsToRemove = 0;
    // -- remove all starting dots ..
    const dotCode = 0x2E;
    for (final code in name.codeUnits) {
      if (code != dotCode) break;
      charsToRemove++;
    }
    String finalName = name;
    if (charsToRemove > 0) {
      if (charsToRemove >= finalName.length) {
        finalName = '';
      } else {
        finalName = name.substring(charsToRemove);
      }
    }
    finalName = finalName.replaceAll(DownloadTaskFilename.cleanupFilenameRegex, '_');
    return finalName;
  }

  const DownloadTaskGroupName.defaulty() : groupName = '';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DownloadTaskGroupName) return false;
    return groupName == other.groupName;
  }

  @override
  int get hashCode => groupName.hashCode;

  @override
  String toString() => groupName;
}
