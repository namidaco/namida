import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/files_download_manager.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/controller/youtube_controller.dart';

void main() {
  const folder = '/storage/card/Music';
  const otherFolder = '/storage/internal/Music';
  const readOnly = OSError('Read-only file system', 30);
  const full = OSError('No space left on device', 28);
  const error = FileSystemException('Cannot copy file', '$folder/a.m4a', readOnly);

  late Directory root;
  setUpAll(() {
    root = Directory.systemTemp.createTempSync('namida_snackbar');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    final language = NamidaLanguage.fromCode('en');
    Language.inst.update(language: language);
  });
  tearDownAll(() => root.deleteSync(recursive: true));

  test('only matching folders and filesystem errors merge across filenames', () {
    final first = YoutubeController.getDownloadErrorSnackbar(error, folder);
    expect(first.message, error.toString());
    for (final path in [folder, otherFolder]) {
      for (final cause in [readOnly, full]) {
        for (final file in ['b.m4a', 'c.webm']) {
          final failure = FileSystemException('Cannot open file', '$path/$file', cause);
          final next = YoutubeController.getDownloadErrorSnackbar(failure, path);
          expect(next.merge!.id == first.merge!.id, path == folder && cause == readOnly);
        }
      }
    }
    const unknown = FileSystemException('Cannot copy file');
    expect(YoutubeController.getDownloadErrorSnackbar(unknown, folder).merge, isNull);
  });

  test('request failures still merge across folders without exposing the stream URL', () {
    const request = DownloadRequestException(statusCode: 403, userText: 'HTTP 403', url: 'https://example.org/stream');
    final first = YoutubeController.getDownloadErrorSnackbar(request, folder);
    final next = YoutubeController.getDownloadErrorSnackbar(request, otherFolder);
    expect(first.merge!.id, next.merge!.id);
    expect(first.merge!.id, first.message);
    expect(first.message, isNot(contains(request.url)));
  });

  testWidgets('counts failures before the first frame and resets after dismissal', (tester) async {
    final snackbar = YoutubeController.getDownloadErrorSnackbar(error, folder);
    SnackbarController showFailure() => snackyy(
      message: snackbar.message,
      isError: true,
      merge: snackbar.merge,
      displayDuration: .short,
    );

    final theme = AppThemes.inst.getAppTheme(null, true);
    final first = showFailure();
    expect(showFailure(), same(first));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        builder: (context, child) => Overlay(
          initialEntries: [OverlayEntry(builder: (context) => child!)],
        ),
        home: const SizedBox(),
      ),
    );

    for (int i = 2; i < 18; i++) {
      expect(showFailure(), same(first));
    }
    await tester.pump();
    expect(find.text('${lang.failed}: 18\n$readOnly\n$folder'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 750));
    expect(showFailure(), same(first));
    await tester.pump();
    expect(find.text('${lang.failed}: 19\n$readOnly\n$folder'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(first.remainingTimeFraction.value, greaterThan(0.5));
    await tester.pumpAndSettle();
    expect(find.textContaining(folder), findsNothing);

    expect(showFailure(), isNot(same(first)));
    await tester.pump();
    expect(find.text(snackbar.message), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
