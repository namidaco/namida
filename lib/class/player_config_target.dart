import 'package:basic_audio_handler/basic_audio_handler.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';

abstract class PlayerConfigTarget {
  const PlayerConfigTarget._();

  const factory PlayerConfigTarget.global() = _GlobalConfigTarget;
  const factory PlayerConfigTarget.item(Playable item) = _ItemConfigTarget;

  PlayerConfig getConfig();
  PlayerConfig getConfigR();
  PlayerConfig getDefaultConfig();
  bool isDefaultR(PlayerConfig current);

  Future<void> apply(PlayerConfig config);
  Future<void> restoreDefaults();

  static Future<void> _refreshPlayer() {
    final loudnessEnhancer = Player.inst.loudnessEnhancerExtended;
    if (loudnessEnhancer != null) {
      final overrides = Player.audioConfigs.getForCurrentItem();
      final shouldEnable = overrides?.loudnessEnhancerEnabled ?? settings.equalizer.loudnessEnhancerEnabled.value;
      final willToggle = shouldEnable != loudnessEnhancer.enabledUser.value;
      if (willToggle) return Player.inst.executeWithPausedOutput(Player.inst.refreshCurrentItemPlayerConfig);
    }
    return Player.inst.refreshCurrentItemPlayerConfig();
  }
}

class _GlobalConfigTarget extends PlayerConfigTarget {
  const _GlobalConfigTarget() : super._();

  static final _defaultConfig = PlayerConfig(
    skipSilence: settings.player.skipSilenceEnabled.fallback,
    loudnessEnhancerEnabled: settings.equalizer.loudnessEnhancerEnabled.fallback,
    loudnessEnhancer: settings.equalizer.loudnessEnhancer.fallback,
    equalizerEnabled: settings.equalizer.equalizerEnabled.fallback,
    equalizer: settings.equalizer.equalizer.fallback,
    preset: settings.equalizer.preset.fallback,
    speed: settings.player.speed.fallback,
    volume: settings.player.volume.fallback,
    pitch: settings.player.pitch.fallback,
  );

  @override
  PlayerConfig getConfig() => Player.inst.getDefaultPlayerConfig(null);

  @override
  PlayerConfig getConfigR() => Player.inst.getDefaultPlayerConfigR(null);

  @override
  PlayerConfig getDefaultConfig() => _defaultConfig;

  @override
  bool isDefaultR(PlayerConfig current) => current == _defaultConfig;

  @override
  Future<void> apply(PlayerConfig config) {
    settings.player.transaction(() {
      settings.player.skipSilenceEnabled.save(config.skipSilence);
      settings.player.speed.save(config.speed);
      settings.player.volume.save(config.volume);
      settings.player.pitch.save(config.pitch);
    });
    settings.equalizer.transaction(() {
      settings.equalizer.loudnessEnhancerEnabled.save(config.loudnessEnhancerEnabled);
      settings.equalizer.loudnessEnhancer.save(config.loudnessEnhancer);
      settings.equalizer.equalizerEnabled.save(config.equalizerEnabled);
      settings.equalizer.equalizer.save(config.equalizer);
      settings.equalizer.preset.save(config.preset);
    });
    return PlayerConfigTarget._refreshPlayer();
  }

  @override
  Future<void> restoreDefaults() => apply(_defaultConfig);
}

class _ItemConfigTarget extends PlayerConfigTarget {
  final Playable item;

  const _ItemConfigTarget(this.item) : super._();

  @override
  PlayerConfig getConfig() {
    final globalConfig = Player.inst.getDefaultPlayerConfig(item);
    final overrides = Player.audioConfigs.getSyncOrNull(item.key);
    return overrides?.resolve(globalConfig) ?? globalConfig;
  }

  @override
  PlayerConfig getConfigR() {
    final globalConfig = Player.inst.getDefaultPlayerConfigR(item);
    final overrides = Player.audioConfigs.map.valueR[item.key];
    return overrides?.resolve(globalConfig) ?? globalConfig;
  }

  @override
  PlayerConfig getDefaultConfig() => Player.inst.getDefaultPlayerConfig(item);

  @override
  bool isDefaultR(PlayerConfig current) => Player.audioConfigs.map.valueR[item.key] == null;

  @override
  Future<void> apply(PlayerConfig config) {
    final overrides = PlayerConfigOverrides.all(config);
    Player.audioConfigs.put(item.key, overrides);
    return PlayerConfigTarget._refreshPlayer();
  }

  @override
  Future<void> restoreDefaults() async {
    await Player.audioConfigs.delete(item.key);
    await PlayerConfigTarget._refreshPlayer();
  }
}
