import 'package:flutter_test/flutter_test.dart';

import 'package:namida/controller/audio_output_controller.dart';

void main() {
  test('device name is read back from android keys', () {
    final cases = <String, String?>{
      '2:Pixel 7:': 'Pixel 7',
      '3:USB-C to 3.5mm:': 'USB-C to 3.5mm',
      '8:WH-1000XM4:AA:BB:CC:DD:EE:FF': 'WH-1000XM4',
      '26:Galaxy Buds2 Pro:12:34:56:78:9a:bc': 'Galaxy Buds2 Pro',
      '8:Car: Front:AA:BB:CC:DD:EE:FF': 'Car: Front',
      '8:Buds:': 'Buds',
      '4:Dock:AA:BB:CC:DD:EE:FF:': 'Dock:AA:BB:CC:DD:EE:FF',
      '8:X:11:22:33:44:55:66:AA:BB:CC:DD:EE:FF': 'X:11:22:33:44:55:66',
      '3::': null,
      'wasapi/{0.0.0.00000000}.{guid}': null,
      'pulse/alsa_output.pci-0000_00_1f.3.analog-stereo': null,
      'coreaudio/AppleHDAEngineOutput:1B,0,1,1:0': null,
      '': null,
    };
    for (final e in cases.entries) {
      expect(AudioOutputDevice.nameOfAndroidKey(e.key), e.value, reason: e.key);
    }
  });
}
