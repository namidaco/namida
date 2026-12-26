// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/audio_output_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/pages/sound_control_page.dart';

void main() {
  const dacName = 'USB-Audio - KA13';
  const methodChannel = MethodChannel('com.ryanheise.just_audio.methods');
  final output = AudioOutputController.inst;
  final allowedDevicesSent = <List<Object?>>[];
  late Directory root;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_bit_perfect_allowed');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  void setReason(BitPerfectReasonMessage reason) {
    output.bitPerfectStatus.value = BitPerfectStatusMessage(supported: true, reason: reason, deviceId: 4, deviceName: dacName, sampleRate: 0, bitDepth: 0);
  }

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpPage(WidgetTester tester) async {
    allowedDevicesSent.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(methodChannel, (call) async {
      if (call.method == 'setBitPerfectEnabled') allowedDevicesSent.add(call.arguments['allowedDevices'] as List<Object?>);
      return const <dynamic, dynamic>{};
    });
    settings.player.bitPerfect.save(true);
    settings.player.bitPerfectAllowedDevices.replace({});
    setReason(BitPerfectReasonMessage.notAllowed);
    tester.view.physicalSize = const Size(700.0, 1600.0);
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
            body: SoundControlPage(),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3)); // -- settings write
  }

  final card = find.text('Bit-perfect').first;
  final warning = find.textContaining('may ignore the volume on $dacName');
  Finder button(String text) => find.textContaining(RegExp('^$text\$', caseSensitive: false));

  testWidgets('tapping the card asks first, confirming allows only that device', (tester) async {
    await pumpPage(tester);
    expect(warning, findsNothing, reason: 'nothing pops up by itself');
    await tester.tap(card);
    await settle(tester);
    expect(warning, findsOneWidget);
    expect(settings.player.bitPerfect.value, isTrue);
    await tester.tapAt(const Offset(2.0, 2.0));
    await settle(tester);
    expect(warning, findsNothing);
    expect(settings.player.bitPerfectAllowedDevices.value, isEmpty, reason: 'dismissing changes nothing');
    expect(allowedDevicesSent, isEmpty);

    await tester.tap(card);
    await settle(tester);
    await tester.tap(button(lang.confirm));
    await settle(tester);
    expect(warning, findsNothing);
    expect(NamidaNavigator.inst.openedDialogsCount, 0);
    expect(settings.player.bitPerfectAllowedDevices.value, {dacName});
    expect(allowedDevicesSent, [
      [dacName],
    ]);
    await close(tester);
  });

  testWidgets('the warning can turn bit-perfect off', (tester) async {
    await pumpPage(tester);
    await tester.tap(card);
    await settle(tester);
    await tester.tap(button(lang.disable));
    await settle(tester);
    expect(warning, findsNothing);
    expect(settings.player.bitPerfect.value, isFalse);
    expect(settings.player.bitPerfectAllowedDevices.value, isEmpty);
    await close(tester);
  });

  testWidgets('every other status keeps the card a plain toggle', (tester) async {
    await pumpPage(tester);
    for (final reason in BitPerfectReasonMessage.values) {
      if (reason == BitPerfectReasonMessage.notAllowed) continue;
      settings.player.bitPerfect.save(true);
      setReason(reason);
      await settle(tester);
      await tester.tap(card);
      await settle(tester);
      expect(warning, findsNothing, reason: reason.name);
      expect(settings.player.bitPerfect.value, isFalse, reason: reason.name);
    }
    setReason(BitPerfectReasonMessage.notAllowed);
    await settle(tester);
    await tester.tap(card);
    await settle(tester);
    expect(warning, findsNothing, reason: 'turning it on never asks');
    expect(settings.player.bitPerfect.value, isTrue);
    await close(tester);
  });
}
