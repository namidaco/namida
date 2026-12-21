import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/packages/miniplayer_raw.dart';
import 'package:namida/packages/mp.dart';

void main() {
  const fullSize = Size(360.0, 780.0);
  const splitScreenSize = Size(360.0, 600.0);

  late Directory root;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_miniplayer_screen_size');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
  });

  tearDownAll(() => NamicoDBWrapper.suspend(() => root.delete(recursive: true)));

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> setScreenSize(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await settle(tester);
  }

  group('namida style', () {
    double getPosition() => MiniPlayerController.inst.animation.value;

    Future<void> tapPanel(WidgetTester tester) async {
      await tester.tapAt(const Offset(180.0, 300.0));
      await settle(tester);
    }

    testWidgets('stays minimized when built before the screen has a size', (tester) async {
      await setScreenSize(tester, Size.zero);
      await tester.pumpWidget(const _NamidaStylePlayer());
      await settle(tester);
      expect(getPosition(), 0.0);

      await setScreenSize(tester, fullSize);
      expect(getPosition(), 0.0);
    });

    testWidgets('expanding before the screen has a size holds once it does', (tester) async {
      await setScreenSize(tester, Size.zero);
      await tester.pumpWidget(const _NamidaStylePlayer());
      MiniPlayerController.inst.snapToExpanded();
      await settle(tester);
      await setScreenSize(tester, fullSize);
      expect(getPosition(), 1.0);

      await tapPanel(tester);
      expect(getPosition(), 1.0);
      expect(MiniPlayerController.inst.onWillPop(), false);
      await settle(tester);
      expect(getPosition(), 0.0);
    });

    for (final (fromSize, toSize) in [(fullSize, splitScreenSize), (splitScreenSize, fullSize)]) {
      testWidgets('a tap keeps the position after the height changes from ${fromSize.height} to ${toSize.height}', (tester) async {
        await setScreenSize(tester, fromSize);
        await tester.pumpWidget(const _NamidaStylePlayer());

        MiniPlayerController.inst.snapToExpanded();
        await settle(tester);
        await setScreenSize(tester, toSize);
        await tapPanel(tester);
        expect(getPosition(), 1.0);

        await setScreenSize(tester, fromSize);
        MiniPlayerController.inst.snapToQueue();
        await settle(tester);
        await setScreenSize(tester, toSize);
        await tapPanel(tester);
        expect(getPosition(), 2.0);
        expect(MiniPlayerController.inst.onWillPop(), false);
        await settle(tester);
        expect(getPosition(), 1.0);
      });
    }
  });

  group('youtube style', () {
    final playerKey = GlobalKey<NamidaYTMiniplayerState>();
    final dismissPercentages = <double>[];

    setUp(() {
      dismissPercentages.clear();
      NamidaYTMiniplayer.setInitialExpanded(false);
    });

    Widget buildPlayer() => _YoutubeStylePlayer(
      playerKey: playerKey,
      onDismissing: dismissPercentages.add,
    );

    double getHeight() => playerKey.currentState!.controllerHeight;

    testWidgets('stays minimized when built before the screen has a size', (tester) async {
      await setScreenSize(tester, Size.zero);
      await tester.pumpWidget(buildPlayer());
      await settle(tester);
      expect(dismissPercentages, isEmpty, reason: 'it would mute the player');

      await setScreenSize(tester, fullSize);
      expect(getHeight(), closeTo(_YoutubeStylePlayer.minHeight, 0.01));
    });

    for (final (fromSize, toSize) in [(fullSize, splitScreenSize), (splitScreenSize, fullSize)]) {
      testWidgets('keeps its state after the height changes from ${fromSize.height} to ${toSize.height}', (tester) async {
        await setScreenSize(tester, fromSize);
        await tester.pumpWidget(buildPlayer());
        await settle(tester);
        await setScreenSize(tester, toSize);
        expect(getHeight(), closeTo(_YoutubeStylePlayer.minHeight, 0.01));

        playerKey.currentState!.animateToState(true);
        await settle(tester);
        await setScreenSize(tester, fromSize);
        expect(getHeight(), fromSize.height);
      });
    }
  });
}

class _NamidaStylePlayer extends StatefulWidget {
  const _NamidaStylePlayer();

  @override
  State<_NamidaStylePlayer> createState() => _NamidaStylePlayerState();
}

class _NamidaStylePlayerState extends State<_NamidaStylePlayer> with TickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    MiniPlayerController.inst.initialize(this);
    MiniPlayerController.inst.updateScreenValuesInitial();
    MiniPlayerController.inst.initializeSAnim(this);
    MiniPlayerController.inst.snapToMini();
  }

  @override
  void dispose() {
    MiniPlayerController.inst.animation.dispose();
    MiniPlayerController.inst.sAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    MiniPlayerController.inst.updateScreenValues(context);
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: MiniplayerRaw(
        child: ColoredBox(
          color: Colors.black,
          child: SizedBox.expand(),
        ),
      ),
    );
  }
}

class _YoutubeStylePlayer extends StatelessWidget {
  final GlobalKey<NamidaYTMiniplayerState> playerKey;
  final void Function(double dismissPercentage) onDismissing;

  const _YoutubeStylePlayer({
    required this.playerKey,
    required this.onDismissing,
  });

  static const minHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: NamidaYTMiniplayer(
        key: playerKey,
        minHeight: minHeight,
        maxHeight: MediaQuery.sizeOf(context).height,
        bgColor: Colors.black,
        onDismissing: onDismissing,
        builder: (percentage, reverseOpacityAnimation, expandedHeight) => const SizedBox(),
      ),
    );
  }
}
