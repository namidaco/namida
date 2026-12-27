// by claude
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' as mk;

import 'package:namida/class/custom_mpv_player.dart';
import 'package:namida/class/lang.dart';
import 'package:namida/controller/audio_output_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/translations/language.dart';

void main() {
  late Directory dir;
  final player = Player.inst;
  final output = AudioOutputController.inst;

  const headphones = mk.AudioDevice('headphones', 'Headphones');
  const speaker = mk.AudioDevice('speaker', 'Speaker');

  void play(mk.AudioDevice? selected, {List<mk.AudioDevice> connected = const [headphones, speaker]}) {
    settings.player.audioOutputDevice.save(selected?.name);
    CustomMPVPlayer.outputDevices.value = [...connected];
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('namida_heard_position');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await player.initializePlayer();
  });

  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } on PathAccessException {
      // -- settings writes can still hold the files
    }
  });

  setUp(() {
    settings.visualDelaysMS.reset();
    play(null);
    player.partyShowPosition(1000);
  });

  test('no delay by default', () {
    for (final device in [null, headphones, speaker]) {
      play(device);
      expect(player.heardPosition.value, 1000);
    }
  });

  test('delay per device', () {
    play(headphones);
    output.setVisualDelay(200);
    expect(player.heardPosition.value, 800);
    expect(player.nowPlayingPosition.value, 1000);

    play(speaker);
    expect(player.heardPosition.value, 1000);
    output.setVisualDelay(50);
    expect(player.heardPosition.value, 950);

    play(headphones);
    expect(player.heardPosition.value, 800);
    play(headphones, connected: const [speaker]);
    expect(player.heardPosition.value, 1000);
    expect(settings.visualDelaysMS.value, {'headphones': 200, 'speaker': 50});
  });

  test('system default has its own delay', () {
    output.setVisualDelay(120);
    expect(player.heardPosition.value, 880);
    play(headphones);
    expect(player.heardPosition.value, 1000);
  });

  test('follows the position', () {
    output.setVisualDelay(200);
    final heard = <int>[];
    void listener() => heard.add(player.heardPosition.value);
    player.heardPosition.addListener(listener);
    for (final positionMS in [1000, 1200, 1400, 0]) {
      player.partyShowPosition(positionMS);
    }
    player.heardPosition.removeListener(listener);
    expect(heard, [1000, 1200, -200]);
  });

  test('zero and reset', () {
    output.setVisualDelay(200);
    output.setVisualDelay(0);
    expect(settings.visualDelaysMS.userValue, null);
    expect(player.heardPosition.value, 1000);

    output.setVisualDelay(200);
    settings.visualDelaysMS.reset();
    expect(player.heardPosition.value, 1000);
  });

  test('old delay is dropped', () async {
    for (final file in [
      {'visualDelayMS': 250},
      {'_v': 2, 'visualDelayMS': 250},
    ]) {
      File(AppPaths.SETTINGS).writeAsStringSync(jsonEncode(file));
      await settings.prepareSettingsFile();
      expect(settings.visualDelaysMS.value, isEmpty);
      expect(settings.buildJson().containsKey('visualDelayMS'), false);
      expect(player.heardPosition.value, 1000);
    }
  });
}
