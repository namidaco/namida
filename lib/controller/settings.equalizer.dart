part of 'settings_controller.dart';

class _EqualizerSettings extends _SettingsKeysWriter {
  _EqualizerSettings._internal();

  late final preset = _keyObject<EqualizerPreset?>('preset_v3', null, EqualizerPreset.fromMap, (v) => v?.toMap());
  late final equalizerEnabled = _key('equalizerEnabled', false);
  late final equalizer = _keyObject<ParametricEqualizer>('parametricEqualizer', ParametricEqualizer.flat, ParametricEqualizer.fromMap, (v) => v.toMap());
  late final loudnessEnhancerEnabled = _key('loudnessEnhancerEnabled', false);
  late final loudnessEnhancer = _key('loudnessEnhancer', 0.0);
  late final soundEffects = _keySet<SoundEffectType>('soundEffects', const {}, item: SoundEffectType.values.asCodec());

  /// kept for disabled effects too, re-enabling one brings back its last intensity.
  late final soundEffectIntensities = _keyMap<SoundEffectType, double>('soundEffectIntensities', const {}, key: SoundEffectType.values.asCodec());

  late final eqPresets = _keyList('eqPresets_v2', EqualizerPreset.allDefaults, item: _ObjectCodec(EqualizerPreset.fromMap, (v) => v.toMap()));

  /// [AudioOutputDevice.key] -> preset applied when that device becomes the output.
  late final devicePresets = _keyMap<String, EqualizerDeviceLink>('devicePresets_v2', const {}, value: _ObjectCodec(EqualizerDeviceLink.fromMap, (v) => v.toMap()), sync: false);

  /// what devices without a preset play, held only while a device preset is applied.
  late final unlinkedEqualizer = _keyObject<ParametricEqualizer?>('unlinkedEqualizer', null, ParametricEqualizer.fromMap, (v) => v?.toMap(), sync: false);
  late final unlinkedPreset = _keyObject<EqualizerPreset?>('unlinkedPreset', null, EqualizerPreset.fromMap, (v) => v?.toMap(), sync: false);
  late final configPresets = _keyList('configPresets', const <PlayerConfigPreset>[], item: _ObjectCodec(PlayerConfigPreset.fromMap, (v) => v.toMap()));
  late final uiTapToUpdate = _key('uiTapToUpdate', isKuru ? false : true);

  /// replaces the preset named [replacing], or [preset]'s own name, in place, appends it otherwise.
  void putPreset(EqualizerPreset preset, {String? replacing}) {
    final oldName = replacing ?? preset.name;
    transaction(() {
      eqPresets.update((presets) {
        final index = presets.indexWhere((p) => p.name == oldName);
        if (index < 0) {
          presets.add(preset);
        } else {
          presets[index] = preset;
        }
      });
      if (oldName != preset.name) _renameDevicePresets(oldName, preset.name);
    });
  }

  bool hasPreset(String name) => eqPresets.value.any((p) => p.name == name);

  void removePreset(String name) {
    transaction(() {
      eqPresets.update((presets) => presets.removeWhere((p) => p.name == name));
      _renameDevicePresets(name, null);
    });
  }

  /// replaces the config preset named [replacing], or [preset]'s own name, in place, appends it otherwise.
  void putConfigPreset(PlayerConfigPreset preset, {String? replacing}) {
    final oldName = replacing ?? preset.name;
    configPresets.update((presets) {
      final index = presets.indexWhere((p) => p.name == oldName);
      if (index < 0) {
        presets.add(preset);
      } else {
        presets[index] = preset;
      }
    });
  }

  PlayerConfigPreset? findConfigPresetDuplicate(PlayerConfig config, {required String exceptName}) {
    return configPresets.value.firstWhereEff((p) => p.name != exceptName && p.config == config);
  }

  bool hasConfigPreset(String name) => configPresets.value.any((p) => p.name == name);

  void removeConfigPreset(String name) {
    configPresets.update((presets) => presets.removeWhere((p) => p.name == name));
  }

  void _renameDevicePresets(String oldName, String? newName) {
    if (!devicePresets.value.values.any((link) => link.presetName == oldName)) return;
    devicePresets.update((map) {
      for (final deviceKey in map.keys.toList()) {
        final link = map[deviceKey]!;
        if (link.presetName != oldName) continue;
        if (newName == null) {
          map.remove(deviceKey);
        } else {
          map[deviceKey] = link.copyWith(presetName: newName);
        }
      }
    });
  }

  @override
  void _migrateLegacy() {
    _dropKey('preset');
  }

  @override
  void _migrateKeys() {
    _migrateKey('equalizer', 'parametricEqualizer', (json) {
      if (json is! Map || json.isEmpty) return null;
      final gains = <double, double>{};
      for (final e in json.entries) {
        final frequency = double.tryParse('${e.key}');
        final gain = e.value;
        if (frequency != null && gain is num) gains[frequency] = gain.toDouble();
      }
      return gains.isEmpty ? null : ParametricEqualizer.fromLegacyGains(gains).toMap();
    });
    _migrateKey('preset_v2', 'preset_v3', (json) => json is Map ? EqualizerPreset.fromMap(json)?.toMap() : null);
    _migrateKey('devicePresets', 'devicePresets_v2', (json) {
      if (json is! Map) return null;
      final links = <String, dynamic>{};
      for (final e in json.entries) {
        final deviceKey = '${e.key}';
        final presetName = e.value;
        if (presetName is! String) continue;
        final deviceName = AudioOutputDevice.nameOfAndroidKey(deviceKey);
        links[deviceKey] = EqualizerDeviceLink(presetName: presetName, deviceName: deviceName).toMap();
      }
      return links;
    });
    _migrateKey('eqPresets', 'eqPresets_v2', (json) {
      if (json is! List) return null;
      return [
        for (final item in json)
          if (item is Map) ?EqualizerPreset.fromMap(item)?.toMap(),
      ];
    });
  }

  @override
  String get filePath => AppPaths.SETTINGS_EQUALIZER;
}
