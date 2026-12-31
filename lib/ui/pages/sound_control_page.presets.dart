// by claude
part of 'sound_control_page.dart';

class _ConfigPresetsRow extends StatelessWidget {
  final _SoundControlMainSlidersColumnUpdateConfig config;

  const _ConfigPresetsRow({required this.config});

  @override
  Widget build(BuildContext context) {
    return Obx(
      (context) {
        final presets = settings.equalizer.configPresets.valueR;
        if (presets.isEmpty) return const SizedBox();
        final current = config.getCurrentConfigR();
        final isDefaultActive = config.target.isDefaultR(current);
        final activePreset = isDefaultActive ? null : presets.firstWhereEff((p) => p.config == current);
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SmoothSingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10.0).add(const EdgeInsets.only(bottom: 8.0)),
            child: Row(
              children: [
                _ConfigPresetChipBox(
                  icon: Broken.refresh,
                  title: lang.defaultLabel,
                  isActive: isDefaultActive,
                  onTap: config.restoreDefaults,
                ),
                ...presets.map(
                  (preset) => _ConfigPresetChip(
                    preset: preset,
                    isActive: preset == activePreset,
                    config: config,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ConfigPresetChip extends StatelessWidget {
  final PlayerConfigPreset preset;
  final bool isActive;
  final _SoundControlMainSlidersColumnUpdateConfig config;

  const _ConfigPresetChip({
    required this.preset,
    required this.isActive,
    required this.config,
  });

  List<NamidaPopupItem> _getMenuItems() {
    final current = config.target.getConfig();
    final duplicate = settings.equalizer.findConfigPresetDuplicate(current, exceptName: preset.name);
    final duplicateText = duplicate == null ? '' : '${lang.savedIn}: ${duplicate.name}';
    return [
      NamidaPopupItem(
        icon: Broken.document_download,
        title: lang.save,
        subtitle: duplicateText,
        enabled: duplicate == null,
        onTap: () {
          final updated = preset.copyWith(config: current);
          settings.equalizer.putConfigPreset(updated);
        },
      ),
      NamidaPopupItem(
        icon: Broken.edit_2,
        title: lang.rename,
        onTap: () => _PresetNameSheet.show(
          initialName: preset.name,
          isNameTaken: settings.equalizer.hasConfigPreset,
          onName: (name) {
            final renamed = preset.copyWith(name: name);
            settings.equalizer.putConfigPreset(renamed, replacing: preset.name);
          },
        ),
      ),
      NamidaPopupItem(
        icon: Broken.trash,
        title: lang.delete,
        onTap: () => settings.equalizer.removeConfigPreset(preset.name),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return NamidaPopupWrapper(
      openOnTap: false,
      childrenDefault: _getMenuItems,
      childBuilder: (openMenu) => _ConfigPresetChipBox(
        icon: Broken.layer,
        title: preset.name,
        isActive: isActive,
        onTap: isActive ? openMenu : () => config.applyConfig(preset.config),
      ),
    );
  }
}

class _ConfigPresetChipBox extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool isActive;
  final VoidCallback onTap;

  const _ConfigPresetChipBox({
    required this.icon,
    required this.title,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final itemsColor = isActive ? const NColors(.secondary, opacity: 0.9) : const NColors(.secondary, opacity: 0.6);
    final bgColor = isActive ? const NColors(.secondary, opacity: 0.18) : const NColors(.secondary, opacity: 0.0);
    final contentWidget = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NIcon(
          icon,
          size: 14.0,
          color: itemsColor,
        ),
        const SizedBox(width: 6.0),
        NamidaText(
          title,
          style: NText.medium,
          color: itemsColor,
        ),
        AnimatedShow(
          isHorizontal: true,
          show: isActive,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 8.0),
            child: NamidaCheckMark(
              size: 14.0,
              active: isActive,
            ),
          ),
        ),
      ],
    );
    return NBuilder(
      selfAnimated: true,
      builder: (context, colors) => NamidaInkWell(
        animationDurationMS: 200,
        bgColor: bgColor,
        borderRadius: 8.0,
        onTap: onTap,
        margin: const EdgeInsets.symmetric(horizontal: 2.0),
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
        decoration: BoxDecoration(
          border: Border.all(
            color: colors.secondary.withOpacityExt(isActive ? 0.7 : 0.3),
            width: 1.5,
          ),
        ),
        child: contentWidget,
      ),
    );
  }
}

abstract final class _ConfigPresetsMenu {
  static final _prefersItem = false.obs;

  static void show(BuildContext context) {
    final canTargetItem = Player.inst.currentItem.value != null && !settings.player.isPerTrackAudioConfigOverriden.value;
    _prefersItem.value = Player.audioConfigs.getForCurrentItem() != null;
    NamidaPopupWrapper(
      childrenAfterChildrenDefault: false,
      children: () => [
        const VolumeScrollDetector(
          child: VolumeSlider(),
        ),
        const NamidaContainerDivider(
          height: 1.5,
          margin: EdgeInsets.only(left: 10.0, right: 10.0, top: 4.0, bottom: 8.0),
        ),
        if (canTargetItem) const _ConfigPresetsTargetCards(),
      ],
      childrenDefault: _getItems,
    ).showPopupMenu(context);
  }

  static PlayerConfigTarget _getTarget(Playable? currentItem, bool prefersItem) {
    return prefersItem && currentItem != null ? PlayerConfigTarget.item(currentItem) : const PlayerConfigTarget.global();
  }

  static PlayerConfigTarget _getCurrentTarget() => _getTarget(Player.inst.currentItem.value, _prefersItem.value);

  static PlayerConfigTarget _getCurrentTargetR() => _getTarget(Player.inst.currentItem.valueR, _prefersItem.valueR);

  static List<NamidaPopupItem> _getItems() {
    final presets = settings.equalizer.configPresets.value;
    return [
      NamidaPopupItem(
        icon: Broken.refresh,
        title: lang.defaultLabel,
        trailing: const _ConfigPresetCheckMark(preset: null),
        onTap: () => _getCurrentTarget().restoreDefaults(),
      ),
      ...presets.map(
        (preset) => NamidaPopupItem(
          icon: Broken.layer,
          title: preset.name,
          trailing: _ConfigPresetCheckMark(preset: preset),
          onTap: () => _getCurrentTarget().apply(preset.config),
        ),
      ),
      NamidaPopupItem(
        hasDividerAbove: true,
        icon: Broken.save_add,
        title: lang.saveAsPreset,
        onTap: () => _ConfigPresetSaveSheet.show(_getCurrentTarget()),
      ),
    ];
  }
}

class _ConfigPresetsTargetCards extends StatelessWidget {
  const _ConfigPresetsTargetCards();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4.0, right: 4.0, bottom: 4.0),
      child: ObxO(
        rx: _ConfigPresetsMenu._prefersItem,
        builder: (context, prefersItem) => Row(
          children: [
            Expanded(
              child: NamidaToggleCard(
                title: lang.global,
                dense: true,
                active: !prefersItem,
                onTap: () => _ConfigPresetsMenu._prefersItem.value = false,
              ),
            ),
            const SizedBox(width: 4.0),
            Expanded(
              child: NamidaToggleCard(
                title: lang.item,
                dense: true,
                active: prefersItem,
                onTap: () => _ConfigPresetsMenu._prefersItem.value = true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConfigPresetCheckMark extends StatelessWidget {
  /// null is the default config.
  final PlayerConfigPreset? preset;

  const _ConfigPresetCheckMark({required this.preset});

  @override
  Widget build(BuildContext context) {
    final preset = this.preset;
    return Obx(
      (context) {
        final target = _ConfigPresetsMenu._getCurrentTargetR();
        final current = target.getConfigR();
        final isDefaultActive = target.isDefaultR(current);
        final isActive = preset == null ? isDefaultActive : !isDefaultActive && preset.config == current;
        return NamidaCheckMark(
          size: 14.0,
          active: isActive,
        );
      },
    );
  }
}

abstract final class _ConfigPresetSaveSheet {
  static void show(PlayerConfigTarget target) {
    final config = target.getConfig();
    final activePreset = settings.equalizer.configPresets.value.firstWhereEff((p) => p.config == config);
    showNamidaBottomSheetWithTextField(
      title: lang.saveAsPreset,
      textfieldConfig: BottomSheetTextFieldConfig(
        initalControllerText: activePreset?.name,
        hintText: lang.name,
        labelText: lang.name,
        validator: (text) {
          final name = text?.trim();
          if (name == null || name.isEmpty) return lang.emptyValue;
          final duplicate = settings.equalizer.findConfigPresetDuplicate(config, exceptName: name);
          if (duplicate != null) return '${lang.alreadyExists}: ${duplicate.name}';
          return null;
        },
      ),
      buttonText: lang.save,
      onButtonTap: (text) {
        final name = text.trim();
        final preset = PlayerConfigPreset(name: name, config: config);
        settings.equalizer.putConfigPreset(preset);
        return true;
      },
    );
  }
}

class _ConfigPresetSaveButton extends StatelessWidget {
  final VoidCallback onTap;

  const _ConfigPresetSaveButton({
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaIconButton(
      horizontalPadding: 8.0,
      tooltip: () => lang.saveAsPreset,
      icon: Broken.save_add,
      iconSize: 20.0,
      iconColor: NColors.defaultIcon(),
      onPressed: onTap,
    );
  }
}

extension _ConfigPresetValues on _SoundControlMainSlidersColumnUpdateConfig {
  PlayerConfig getCurrentConfigR() => PlayerConfig(
    skipSilence: skipSilenceEnabledRx.valueR,
    loudnessEnhancerEnabled: loudnessEnhancerEnabledRx.valueR,
    loudnessEnhancer: loudnessEnhancerRx.valueR,
    equalizerEnabled: equalizerEnabledRx.valueR,
    equalizer: equalizerRx.valueR,
    preset: presetRx.valueR,
    speed: speedRx.valueR,
    volume: volumeRx.valueR,
    pitch: pitchRx.valueR,
  );
}
