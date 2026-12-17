import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/party/party_player_binder.dart';
import 'package:namida/controller/party/party_protocol.dart';
import 'package:namida/controller/party/party_state.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/ui/widgets/queue_added_pill.dart';
import 'package:namida/youtube/class/youtube_id.dart';

void main() {
  late Directory root;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_queue_pill');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
    MiniPlayerController.inst.initialize(const TestVSync());
  });

  tearDownAll(() async {
    MiniPlayerController.inst.animation.dispose();
    await NamicoDBWrapper.suspend(() => root.delete(recursive: true));
  });

  setUp(() {
    MiniPlayerController.inst.animation.value = 1;
    NamidaNavigator.inst.isQueueSheetOpen = true;
  });

  Future<void> pumpAnchor(WidgetTester tester, {bool isPainted = true, Widget? anchor}) async {
    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: NTheme(
          data: theme,
          child: Center(
            child: Offstage(
              offstage: !isPainted,
              child:
                  anchor ??
                  const QueueAddedPill(
                    spot: QueueAddedPillSpot.ytQueueSheet,
                    child: Text('1/10'),
                  ),
            ),
          ),
        ),
      ),
    );
  }

  // -- the first frame after starting only sets the ticker's start time
  Future<void> showAndStart(WidgetTester tester, int count, {IconData icon = Broken.play_cricle}) async {
    QueueAddedPill.tryShow(count, icon: icon);
    await tester.pump();
  }

  Future<void> waitPillHidden(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  testWidgets('no spot on screen falls back', (tester) async {
    await tester.pumpWidget(const SizedBox());
    expect(QueueAddedPill.tryShow(3, icon: Broken.play_cricle), isFalse);
  });

  testWidgets('spot not painted falls back', (tester) async {
    await pumpAnchor(tester, isPainted: false);
    expect(QueueAddedPill.tryShow(3, icon: Broken.play_cricle), isFalse);
  });

  testWidgets('shows the count with the kind icon, then leaves the overlay', (tester) async {
    await pumpAnchor(tester);
    expect(find.text('+3'), findsNothing);
    expect(QueueAddedPill.tryShow(3, icon: Broken.next), isTrue);
    await tester.pump();
    expect(find.text('+3'), findsOneWidget);
    expect(find.byIcon(Broken.next), findsOneWidget);
    await tester.pump();
    await waitPillHidden(tester);
    expect(find.text('+3'), findsNothing);
  });

  testWidgets('sits right after the anchor', (tester) async {
    await pumpAnchor(tester);
    await showAndStart(tester, 3);
    await tester.pump(const Duration(milliseconds: 600));
    final anchorRect = tester.getRect(find.text('1/10'));
    final pillRect = tester.getRect(find.text('+3'));
    expect(pillRect.left, greaterThan(anchorRect.right));
    expect(pillRect.center.dy, closeTo(anchorRect.center.dy, 1.0));
    await waitPillHidden(tester);
  });

  testWidgets('badge sits on the top right edge of a round button', (tester) async {
    const buttonKey = Key('button');
    await pumpAnchor(
      tester,
      anchor: const QueueAddedPill(
        spot: QueueAddedPillSpot.localPlayButton,
        child: SizedBox(key: buttonKey, width: 48.0, height: 48.0),
      ),
    );
    await showAndStart(tester, 3);
    await tester.pump(const Duration(milliseconds: 600));
    final buttonRect = tester.getRect(find.byKey(buttonKey));
    final pillFinder = find.ancestor(of: find.text('+3'), matching: find.byType(DecoratedBox)).first;
    final pillRect = tester.getRect(pillFinder);
    expect(pillRect.center.dx, greaterThan(buttonRect.center.dx));
    expect(pillRect.center.dx, lessThan(buttonRect.right));
    expect(pillRect.bottom, lessThan(buttonRect.center.dy));
    expect(pillRect.bottom, greaterThan(buttonRect.top - 24.0));
    await waitPillHidden(tester);
  });

  testWidgets('adds of the same kind merge while shown', (tester) async {
    await pumpAnchor(tester);
    await showAndStart(tester, 3);
    await tester.pump(const Duration(milliseconds: 800));
    QueueAddedPill.tryShow(2, icon: Broken.play_cricle);
    await tester.pump();
    expect(find.text('+5'), findsOneWidget);
    expect(find.byIcon(Broken.play_cricle), findsOneWidget);

    // -- the merge restarted the display time, the first add alone would be gone by now
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('+5'), findsOneWidget);
    await waitPillHidden(tester);
    expect(find.text('+5'), findsNothing);
  });

  testWidgets('another action restarts the count', (tester) async {
    await pumpAnchor(tester);
    await showAndStart(tester, 3);
    await tester.pump(const Duration(milliseconds: 300));
    QueueAddedPill.tryShow(1, icon: Broken.hierarchy_square);
    await tester.pump();
    expect(find.text('+1'), findsOneWidget);
    expect(find.byIcon(Broken.hierarchy_square), findsOneWidget);
    await waitPillHidden(tester);
  });

  testWidgets('a new add after hiding starts over', (tester) async {
    await pumpAnchor(tester);
    await showAndStart(tester, 3);
    await waitPillHidden(tester);
    await showAndStart(tester, 4);
    expect(find.text('+4'), findsOneWidget);
    await waitPillHidden(tester);
  });

  testWidgets('idle and steady pill have no leader layer or scheduled frames', (tester) async {
    await pumpAnchor(tester);
    await tester.pumpAndSettle();
    expect(tester.layers.whereType<LeaderLayer>(), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await showAndStart(tester, 1);
    await tester.pump(const Duration(milliseconds: 250));
    for (var i = 0; i < 60; i++) {
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('+1'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await waitPillHidden(tester);
    expect(tester.layers.whereType<LeaderLayer>(), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('translated spot outside the overlay falls back', (tester) async {
    await pumpAnchor(
      tester,
      anchor: Transform.translate(
        offset: const Offset(0, 1000),
        child: const QueueAddedPill(
          spot: QueueAddedPillSpot.localPlayButton,
          child: Text('outside'),
        ),
      ),
    );
    expect(QueueAddedPill.tryShow(3, icon: Broken.play_cricle), isFalse);
  });

  testWidgets('only the current YouTube spot shows the running count', (tester) async {
    await pumpAnchor(
      tester,
      anchor: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          QueueAddedPill(
            spot: QueueAddedPillSpot.ytQueueSheet,
            child: Text('sheet'),
          ),
          QueueAddedPill(
            spot: QueueAddedPillSpot.ytQueueChip,
            child: Text('chip'),
          ),
          QueueAddedPill(
            spot: QueueAddedPillSpot.ytPlayButton,
            child: Text('play'),
          ),
        ],
      ),
    );
    int total = 0;
    for (final (expanded, open, target) in [(false, true, 'play'), (true, true, 'sheet'), (true, false, 'chip'), (false, false, 'play')]) {
      MiniPlayerController.inst.animation.value = expanded ? 1 : 0;
      NamidaNavigator.inst.isQueueSheetOpen = open;
      await showAndStart(tester, 1);
      await tester.pump(const Duration(milliseconds: 200));
      total++;
      expect(find.byIcon(Broken.play_cricle), findsOneWidget);
      final pill = tester.getRect(find.text('+$total'));
      final button = tester.getRect(find.text(target));
      if (expanded) {
        expect(pill.center.dy, closeTo(button.center.dy, 2.1));
      } else {
        expect(pill.bottom, lessThan(button.center.dy));
      }
    }
    await waitPillHidden(tester);
  });

  testWidgets('new add during the last fade frame stays visible', (tester) async {
    await pumpAnchor(tester);
    await showAndStart(tester, 1);
    await tester.pump(const Duration(milliseconds: 1280));
    await tester.pump(const Duration(milliseconds: 310));
    expect(find.text('+1'), findsOneWidget);
    QueueAddedPill.tryShow(2, icon: Broken.play_cricle);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('+3'), findsOneWidget);
    await waitPillHidden(tester);
    expect(find.text('+3'), findsNothing);
  });

  testWidgets('hiding the queue during fade does not leave a stale count', (tester) async {
    Future<void> pumpChip(bool visible) => pumpAnchor(
      tester,
      anchor: Visibility(
        visible: visible,
        maintainState: true,
        child: const QueueAddedPill(
          spot: QueueAddedPillSpot.ytQueueChip,
          child: Text('chip'),
        ),
      ),
    );

    NamidaNavigator.inst.isQueueSheetOpen = false;
    await pumpChip(true);
    await showAndStart(tester, 5);
    await tester.pump(const Duration(milliseconds: 1280));
    MiniPlayerController.inst.animation.value = 0;
    await pumpChip(false);
    await waitPillHidden(tester);
    MiniPlayerController.inst.animation.value = 1;
    await pumpChip(true);
    await showAndStart(tester, 1);
    expect(find.text('+1'), findsOneWidget);
    await waitPillHidden(tester);
  });

  testWidgets('short and long counts keep equal space at both ends', (tester) async {
    await pumpAnchor(tester);
    for (final count in [1, 51, 1000]) {
      await showAndStart(tester, count);
      await tester.pump(const Duration(milliseconds: 200));
      final text = find.text('+$count');
      final pill = find.ancestor(of: text, matching: find.byType(DecoratedBox)).first;
      final bounds = tester.getRect(pill);
      final iconBounds = tester.getRect(find.byIcon(Broken.play_cricle));
      final textBounds = tester.getRect(text);
      expect(iconBounds.left - bounds.left, closeTo(5, 0.01));
      expect(bounds.right - textBounds.right, closeTo(5, 0.01));
      expect(iconBounds.center.dy, closeTo(textBounds.center.dy, 0.01));
      await waitPillHidden(tester);
    }
  });

  testWidgets('a denied party add never falls through to the local queue or pill', (tester) async {
    await pumpAnchor(tester);
    final guest = _Guest();
    final state = PartyState()..perms = const PartyPermissions(add: false);
    final player = Player.inst;
    player.partyGate = PartyPlayerBinder(state, guest);
    addTearDown(() => player.partyGate = null);
    const videos = [YoutubeID(id: 'abcdefghijk', playlistID: null)];
    expect(await player.addToQueue(videos), isFalse);
    await player.insertInQueue(videos, 0);
    await tester.pump();
    expect(guest.denied, 2);
    expect(guest.sent, 0);
    expect(player.currentQueue.value, isEmpty);
    expect(find.text('+1'), findsNothing);

    state.perms = const PartyPermissions(add: true);
    expect(await player.addToQueue(videos), isTrue);
    await tester.pump();
    expect(guest.sent, 1);
    expect(find.text('+1'), findsOneWidget);
    await waitPillHidden(tester);
  });
}

class _Guest implements PartyBinderDelegate {
  int denied = 0;
  int sent = 0;

  @override
  final me = PartyMember(
    n: 2,
    name: 'guest',
    role: .guest,
    listening: true,
  );

  @override
  bool get isHost => false;

  @override
  void sendCommand(PartyMsg command) => sent++;

  @override
  void notifyDenied(PartyDenyReason reason, {String? details}) => denied++;

  @override
  int nowMS() => 0;

  @override
  void onForcesMixedQueueChanged(bool forcesMixedQueue) {}

  @override
  void onSyncStateChanged(PartySyncState state) {}
}
