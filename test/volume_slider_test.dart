// by claude
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/volume_slider.dart';

void main() {
  late Directory root;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_volume_slider');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
  });

  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  setUp(() => Player.inst.setAndSaveUserVolume(0.5));

  Future<void> pump(WidgetTester tester, {Size size = const Size(480.0, 420.0)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: const Scaffold(
            body: Align(
              alignment: Alignment(0.4, 0.9),
              child: SoundControlButton(),
            ),
          ),
        ),
      ),
    );
  }

  Future<TestGesture> hoverButton(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(SoundControlButton)));
    await tester.pump();
    return mouse;
  }

  Future<void> waitSettingsWrite(WidgetTester tester) => tester.pump(const Duration(seconds: 3));

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('hovering shows the slider, leaving hides it', (tester) async {
    await pump(tester);
    final mouse = await hoverButton(tester);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(VolumeSlider), findsNothing, reason: 'passing over the button is not enough');
    await settle(tester);
    expect(find.byType(VolumeSlider), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    await mouse.moveTo(tester.getCenter(find.byType(VolumeSlider)));
    await settle(tester);
    expect(find.byType(VolumeSlider), findsOneWidget, reason: 'the mouse can move onto it');

    await mouse.moveTo(Offset.zero);
    await settle(tester);
    expect(find.byType(VolumeSlider), findsNothing);
  });

  testWidgets('dragging outside keeps it open until released', (tester) async {
    await pump(tester);
    final mouse = await hoverButton(tester);
    await settle(tester);
    final center = tester.getCenter(find.byType(Slider));
    await mouse.moveTo(center);
    await mouse.down(center);
    await mouse.moveTo(center - const Offset(0.0, 30.0));
    await tester.pump();
    final draggedVolume = Player.inst.userPlayerVolumeForItem;
    expect(draggedVolume, greaterThan(0.6));
    expect(settings.player.volume.value, draggedVolume);

    await mouse.moveTo(center - const Offset(200.0, 300.0));
    await settle(tester);
    expect(find.byType(VolumeSlider), findsOneWidget);
    expect(Player.inst.userPlayerVolumeForItem, 1.0);

    await mouse.up();
    await settle(tester);
    expect(find.byType(VolumeSlider), findsNothing);
    await waitSettingsWrite(tester);
  });

  testWidgets('wheel changes the volume on the button and on the slider', (tester) async {
    await pump(tester);
    final mouse = await hoverButton(tester);
    await tester.sendEventToBinding(PointerScrollEvent(position: tester.getCenter(find.byType(SoundControlButton)), scrollDelta: const Offset(0.0, -100.0)));
    await settle(tester);
    expect(Player.inst.userPlayerVolumeForItem, closeTo(0.55, 0.0001));
    expect(find.text('55%'), findsOneWidget);

    await mouse.moveTo(tester.getCenter(find.byType(VolumeSlider)));
    await tester.sendEventToBinding(PointerScrollEvent(position: tester.getCenter(find.byType(VolumeSlider)), scrollDelta: const Offset(0.0, 200.0)));
    await settle(tester);
    expect(Player.inst.userPlayerVolumeForItem, closeTo(0.45, 0.0001));
    await waitSettingsWrite(tester);
  });

  testWidgets('right click menu has the slider, and hides the hovered one', (tester) async {
    await pump(tester);
    final mouse = await hoverButton(tester);
    await settle(tester);
    await tester.tap(find.byType(SoundControlButton), buttons: kSecondaryButton);
    await settle(tester);
    expect(find.byType(VolumeSlider), findsOneWidget);
    expect(tester.widget<VolumeSlider>(find.byType(VolumeSlider)).direction, Axis.horizontal);
    final sliderRect = tester.getRect(find.byType(Slider));
    await tester.dragFrom(sliderRect.center, const Offset(40.0, 0.0));
    await tester.pump();
    expect(Player.inst.userPlayerVolumeForItem, greaterThan(0.5));
    NamidaNavigator.inst.popMenu();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    await waitSettingsWrite(tester);
  });

  testWidgets('long press menu fits the slider on a phone', (tester) async {
    await pump(tester, size: const Size(360.0, 780.0));
    await tester.longPress(find.byType(SoundControlButton));
    await settle(tester);
    expect(tester.takeException(), isNull);
    final sliderRect = tester.getRect(find.byType(Slider));
    expect(sliderRect.width, greaterThan(80.0));
    await tester.dragFrom(sliderRect.center, const Offset(30.0, 0.0));
    await tester.pump();
    expect(Player.inst.userPlayerVolumeForItem, greaterThan(0.6));
    NamidaNavigator.inst.popMenu();
    await tester.pumpAndSettle();
    await waitSettingsWrite(tester);
  });

  testWidgets('bit-perfect disables the slider and the wheel', (tester) async {
    settings.player.bitPerfect.save(true);
    addTearDown(() => settings.player.bitPerfect.save(false));
    await pump(tester);
    await hoverButton(tester);
    await settle(tester);
    expect(tester.widget<AnimatedEnabled>(find.ancestor(of: find.byType(Slider), matching: find.byType(AnimatedEnabled))).enabled, false);
    await tester.sendEventToBinding(PointerScrollEvent(position: tester.getCenter(find.byType(SoundControlButton)), scrollDelta: const Offset(0.0, -100.0)));
    expect(Player.inst.userPlayerVolumeForItem, 0.5);
    await waitSettingsWrite(tester);
  });
}
