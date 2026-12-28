// by claude
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_audio_handler/basic_audio_handler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:media_kit/media_kit.dart' as mk;

import 'package:namida/class/custom_mpv_player.dart';

void main() {
  final libmpvFile = File('build/windows/x64/libmpv/libmpv-2.dll');
  final canRun = Platform.isWindows && libmpvFile.existsSync();

  test('a missing output device plays on the default one', () async {
    mk.MediaKit.ensureInitialized(libmpv: libmpvFile.absolute.path);
    final dir = Directory.systemTemp.createTempSync('namida_mpv_output');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}silence.wav')..writeAsBytesSync(_createSilentWav());

    for (final device in [
      null,
      '4:h2w:',
      '8:WH-1000XM4:AA:BB:CC:DD:EE:FF',
      'wasapi/{00000000-0000-0000-0000-000000000000}',
      'coreaudio/BuiltInSpeakerDevice',
      'pipewire/alsa_output.pci-0000_00_1f.3.analog-stereo',
    ]) {
      final player = CustomMPVPlayer(disableVideo: true);
      final errors = <Object>[];
      player.playbackEventStream.listen((_) {}, onError: errors.add);
      player.setAudioOutput(device, bitPerfect: false, exclusive: false, mono: false);
      final config = ItemPrepareConfig(
        AudioVideoSource.file(file.path),
        index: 0,
        initialPosition: null,
        audioTrackId: null,
        videoOptions: null,
      );
      await player.setSource(config);
      await player.play();
      await Future.delayed(const Duration(milliseconds: 700));
      final signalPath = await player.getSignalPath();
      await player.dispose();
      expect(signalPath.outputDriver, 'wasapi', reason: device);
      expect(errors, isEmpty, reason: device);
    }
  }, skip: canRun ? false : 'needs a windows build');
}

Uint8List _createSilentWav() {
  const sampleRate = 48000;
  const bytesPerFrame = 4;
  const dataSize = sampleRate * bytesPerFrame * 5;
  final wav = ByteData(44 + dataSize)
    ..setUint32(0, 0x52494646)
    ..setUint32(4, 36 + dataSize, Endian.little)
    ..setUint32(8, 0x57415645)
    ..setUint32(12, 0x666d7420)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 2, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * bytesPerFrame, Endian.little)
    ..setUint16(32, bytesPerFrame, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461)
    ..setUint32(40, dataSize, Endian.little);
  return wav.buffer.asUint8List();
}
