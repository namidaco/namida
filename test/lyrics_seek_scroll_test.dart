// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lrc/lrc.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/packages/lyrics_lrc_parsed_view.dart';
import 'package:namida/ui/widgets/lyrics_karaoke_text.dart';

void main() {
  late Directory dir;
  const linesCount = 60;
  const viewSize = Size(400.0, 600.0);

  String textOf(int index) => index % 3 == 0 ? 'line $index is long enough to wrap into more than one row on a phone' : 'line $index';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('namida_lyrics_seek');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
    Dimensions.inst.availableAppContentWidth = viewSize.width;
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
  });

  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } on PathAccessException {
      // -- settings writes can still hold the files
    }
  });

  Future<void> pumpLyrics(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = viewSize;
    addTearDown(tester.view.reset);
    final lines = List.generate(linesCount, (i) => '[${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')}.00]${textOf(i)}');
    Lyrics.inst.currentLyricsLRC.value = LrcParser.parse(lines.join('\n'));
    Player.inst.partyShowPosition(0);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.inst.getAppTheme(const Color(0xFF4577AA), true),
        home: const Scaffold(
          body: LyricsLRCParsedView(
            videoOrImage: SizedBox(),
            allowOverflow: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> seekToLine(WidgetTester tester, int index) async {
    Player.inst.partyShowPosition(index * 1000 + 100);
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  for (final target in [10, 25, 45]) {
    testWidgets('the first seek to line $target puts it near the middle', (tester) async {
      await pumpLyrics(tester);
      await seekToLine(tester, target);
      final activeLine = find.byWidgetPredicate((widget) => widget is LyricsKaraokeText && widget.line.readableText == textOf(target));
      expect(activeLine, findsOneWidget);
      final centerY = tester.getCenter(activeLine).dy;
      expect(centerY, inInclusiveRange(viewSize.height * 0.38, viewSize.height * 0.45));
    });
  }

  testWidgets('leaving the lyrics in the middle of a seek', (tester) async {
    await pumpLyrics(tester);
    Player.inst.partyShowPosition(45100);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
