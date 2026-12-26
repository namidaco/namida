// by claude
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/packages/mp.dart';
import 'package:namida/youtube/widgets/yt_queue_chip.dart';

typedef _Move = ({int atMS, double dy});

void main() {
  const minHeight = 80.0;
  const maxHeight = 800.0;
  final key = GlobalKey<NamidaYTMiniplayerState>();
  int pointer = 1;
  int dismissCount = 0;

  setUp(() => dismissCount = 0);

  Future<void> pumpMiniplayer(WidgetTester tester, {required bool expanded}) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400.0, maxHeight);
    addTearDown(tester.view.reset);
    NamidaYTMiniplayer.setInitialExpanded(expanded);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400.0, maxHeight)),
          child: NamidaYTMiniplayer(
            key: key,
            minHeight: minHeight,
            maxHeight: maxHeight,
            bgColor: const Color(0xFF000000),
            onDismiss: () => dismissCount++,
            builder: (_, _, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(key.currentState!.isExpanded, expanded);
  }

  Future<void> swipe(WidgetTester tester, List<_Move> moves, {required int liftAtMS, double startY = 200.0}) async {
    final touch = TestPointer(pointer++, PointerDeviceKind.touch);
    final start = Offset(200.0, startY);
    int elapsedMS = 0;
    Future<void> waitUntil(int ms) async {
      await tester.pump(Duration(milliseconds: ms - elapsedMS));
      elapsedMS = ms;
    }

    await tester.sendEventToBinding(touch.down(start));
    for (final move in moves) {
      await waitUntil(move.atMS);
      await tester.sendEventToBinding(touch.move(start + Offset(0.0, move.dy), timeStamp: Duration(milliseconds: move.atMS)));
    }
    await waitUntil(liftAtMS);
    await tester.sendEventToBinding(touch.up(timeStamp: Duration(milliseconds: liftAtMS)));
    await tester.pumpAndSettle();
  }

  List<_Move> movesOf(double distance, {required int durationMS, required int intervalMS, Curve curve = Curves.linear}) => [
    for (int ms = intervalMS; ms <= durationMS; ms += intervalMS) (atMS: ms, dy: distance * curve.transform(ms / durationMS)),
  ];

  for (final curve in [Curves.linear, Curves.easeOut, Curves.easeInOut, Curves.decelerate]) {
    for (final intervalMS in [8, 16, 33, 45]) {
      for (final liftDelayMS in [0, 16, 50]) {
        testWidgets('quick swipe counts both ways, $curve, sample every ${intervalMS}ms, lifted after ${liftDelayMS}ms', (tester) async {
          for (final durationMS in [90, 150, 220]) {
            for (final distance in [120.0, 250.0]) {
              final liftAtMS = durationMS + liftDelayMS;
              await pumpMiniplayer(tester, expanded: true);
              await swipe(tester, movesOf(distance, durationMS: durationMS, intervalMS: intervalMS, curve: curve), liftAtMS: liftAtMS);
              expect(key.currentState!.isExpanded, false, reason: 'down $distance in ${durationMS}ms');

              await swipe(tester, movesOf(-distance, durationMS: durationMS, intervalMS: intervalMS, curve: curve), liftAtMS: liftAtMS, startY: 760.0);
              expect(key.currentState!.isExpanded, true, reason: 'up $distance in ${durationMS}ms');
              await tester.pumpWidget(const SizedBox());
            }
          }
          expect(dismissCount, 0);
        });
      }
    }
  }

  testWidgets('dragging down then holding still goes back to expanded', (tester) async {
    await pumpMiniplayer(tester, expanded: true);
    await swipe(tester, movesOf(250.0, durationMS: 400, intervalMS: 16), liftAtMS: 1000);
    expect(key.currentState!.isExpanded, true);
  });

  testWidgets('dragging down then swiping back up goes back to expanded', (tester) async {
    await pumpMiniplayer(tester, expanded: true);
    final down = movesOf(300.0, durationMS: 160, intervalMS: 16);
    final backUp = [for (int ms = 16; ms <= 128; ms += 16) (atMS: 160 + ms, dy: 300.0 - ms * 0.4)];
    await swipe(tester, [...down, ...backUp], liftAtMS: 288);
    expect(key.currentState!.isExpanded, true);
  });

  testWidgets('quick swipe counts when the first frame drops most of it', (tester) async {
    await pumpMiniplayer(tester, expanded: true);
    await swipe(tester, [(atMS: 100, dy: 170.0), (atMS: 116, dy: 195.0)], liftAtMS: 125);
    expect(key.currentState!.isExpanded, false);
  });

  testWidgets('second finger does not turn a slow drag into a swipe', (tester) async {
    await pumpMiniplayer(tester, expanded: true);
    final dragging = TestPointer(pointer++, PointerDeviceKind.touch);
    final tapping = TestPointer(pointer++, PointerDeviceKind.touch);
    await tester.sendEventToBinding(dragging.down(const Offset(100.0, 500.0)));
    for (final move in movesOf(100.0, durationMS: 800, intervalMS: 16)) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.sendEventToBinding(dragging.move(Offset(100.0, 500.0 + move.dy), timeStamp: Duration(milliseconds: move.atMS)));
    }
    await tester.sendEventToBinding(tapping.down(const Offset(300.0, 200.0), timeStamp: const Duration(milliseconds: 850)));
    await tester.sendEventToBinding(tapping.up(timeStamp: const Duration(milliseconds: 900)));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.sendEventToBinding(dragging.up(timeStamp: const Duration(milliseconds: 950)));
    await tester.pumpAndSettle();
    expect(key.currentState!.isExpanded, true);
  });

  testWidgets('trackpad drag does not reuse the speed of an older swipe', (tester) async {
    await pumpMiniplayer(tester, expanded: true);
    await swipe(tester, movesOf(250.0, durationMS: 90, intervalMS: 16), liftAtMS: 90);
    expect(key.currentState!.isExpanded, false);
    key.currentState!.animateToState(true);
    await tester.pumpAndSettle();

    final trackpad = TestPointer(pointer++, PointerDeviceKind.trackpad);
    const start = Offset(200.0, 200.0);
    await tester.sendEventToBinding(trackpad.panZoomStart(start));
    for (final move in movesOf(100.0, durationMS: 800, intervalMS: 16)) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.sendEventToBinding(trackpad.panZoomUpdate(start, pan: Offset(0.0, move.dy), timeStamp: Duration(milliseconds: move.atMS)));
    }
    await tester.pump(const Duration(milliseconds: 150));
    await tester.sendEventToBinding(trackpad.panZoomEnd(timeStamp: const Duration(milliseconds: 950)));
    await tester.pumpAndSettle();
    expect(key.currentState!.isExpanded, true);
  });

  testWidgets('quick swipe down while collapsed dismisses', (tester) async {
    await pumpMiniplayer(tester, expanded: false);
    await swipe(tester, movesOf(35.0, durationMS: 50, intervalMS: 16), liftAtMS: 50, startY: 740.0);
    expect(dismissCount, 1);
  });

  group('queue sheet', () {
    final sheetKey = GlobalKey<YTMiniplayerQueueChipState>();
    late Directory root;

    setUpAll(() async {
      root = Directory.systemTemp.createTempSync('namida_queue_sheet_swipe');
      AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
      Language.inst.update(language: NamidaLanguage.fromCode('en'));
      await Player.inst.initializePlayer();
    });

    tearDownAll(() => NamicoDBWrapper.suspend(() => root.delete(recursive: true)));

    Future<void> pumpSheet(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(400.0, maxHeight);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: YTMiniplayerQueueChip(
              key: sheetKey,
              onExpandedStateChange: null,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      if (sheetKey.currentState!.isOpened) sheetKey.currentState!.dismissSheet();
      await tester.pump(const Duration(seconds: 1));
      expect(sheetKey.currentState!.isOpened, false);
    }

    Future<void> finishTimers(WidgetTester tester) => tester.pump(const Duration(seconds: 6));

    for (final intervalMS in [8, 16, 33, 45]) {
      for (final liftDelayMS in [0, 16, 50]) {
        testWidgets('quick swipe opens and closes, sample every ${intervalMS}ms, lifted after ${liftDelayMS}ms', (tester) async {
          await pumpSheet(tester);
          for (final durationMS in [90, 150, 220]) {
            final liftAtMS = durationMS + liftDelayMS;
            await swipe(tester, movesOf(-120.0, durationMS: durationMS, intervalMS: intervalMS, curve: Curves.decelerate), liftAtMS: liftAtMS, startY: maxHeight - 24.0);
            expect(sheetKey.currentState!.isOpened, true, reason: 'up in ${durationMS}ms');

            await swipe(tester, movesOf(120.0, durationMS: durationMS, intervalMS: intervalMS, curve: Curves.decelerate), liftAtMS: liftAtMS, startY: 300.0);
            expect(sheetKey.currentState!.isOpened, false, reason: 'down in ${durationMS}ms');
          }
          await finishTimers(tester);
        });
      }
    }

    testWidgets('short slow drags do not open or close it', (tester) async {
      await pumpSheet(tester);
      await swipe(tester, movesOf(-120.0, durationMS: 800, intervalMS: 16), liftAtMS: 950, startY: maxHeight - 24.0);
      expect(sheetKey.currentState!.isOpened, false);

      sheetKey.currentState!.openSheet();
      await tester.pump(const Duration(seconds: 1));
      await swipe(tester, movesOf(120.0, durationMS: 800, intervalMS: 16), liftAtMS: 950, startY: 300.0);
      expect(sheetKey.currentState!.isOpened, true);
      await finishTimers(tester);
    });
  });
}
