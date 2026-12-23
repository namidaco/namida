// by claude
part of '../lyrics_settings.dart';

class LyricsEffectsTile extends StatelessWidget {
  final Color? bgColor;

  const LyricsEffectsTile({super.key, required this.bgColor});

  @override
  Widget build(BuildContext context) {
    return CustomListTile(
      bgColor: bgColor,
      icon: Broken.message_text,
      title: lang.style,
      onTap: () => NamidaNavigator.inst.navigateDialog(dialog: const LyricsSettingsDialog()),
    );
  }
}

class _LyricsEffectsOptions extends StatelessWidget {
  final LyricsView view;
  final bool allowAccentTint;

  const _LyricsEffectsOptions({
    required this.view,
    required this.allowAccentTint,
  });

  @override
  Widget build(BuildContext context) {
    final key = switch (view) {
      LyricsView.mini || LyricsView.simpleLine => settings.lyricsEffectsLine,
      LyricsView.normal => settings.lyricsEffectsNormal,
      LyricsView.expanded => settings.lyricsEffectsExpanded,
    };
    final mini = view == LyricsView.mini;
    return Obx(
      (context) {
        final inherited = key.valueR;
        final defaults = mini ? inherited : key.fallback;
        void reset() {
          if (!mini) return key.reset();
          settings.miniLyrics.save(settings.miniLyrics.value.copyWith(inheritEffects: true));
        }

        return _EffectsSelector(
          title: view.isListView ? lang.effects : lang.karaoke,
          icon: Broken.magic_star,
          allowAccentTint: allowAccentTint,
          enabled: mini ? settings.miniLyrics.valueR.effects ?? inherited : inherited,
          available: view.isListView ? LyricsEffect.values : LyricsEffect.karaokeEffects,
          defaults: defaults,
          onReset: reset,
          onChanged: (effects) {
            if (LyricsEffects.of(effects) == LyricsEffects.of(defaults)) return reset();
            if (!mini) return key.replace(effects);
            settings.miniLyrics.save(settings.miniLyrics.value.copyWith(effects: effects));
          },
        );
      },
    );
  }
}

class _EffectsSelector extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool allowAccentTint;
  final List<LyricsEffect> enabled;
  final List<LyricsEffect> available;
  final List<LyricsEffect> defaults;
  final VoidCallback onReset;
  final ValueChanged<List<LyricsEffect>> onChanged;

  const _EffectsSelector({
    required this.title,
    required this.icon,
    required this.allowAccentTint,
    required this.enabled,
    required this.available,
    required this.defaults,
    required this.onReset,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final current = LyricsEffects.of(enabled);
    final currentPreset = _LyricsEffectsPreset.values.firstWhereEff((e) => LyricsEffects.of(e.resolve(available, defaults)) == current);

    void onPresetTap(_LyricsEffectsPreset preset) {
      if (preset == _LyricsEffectsPreset.defaults) return onReset();
      final presetEffects = preset.resolve(available, defaults);
      onChanged(presetEffects);
    }

    void onEffectTap(LyricsEffect effect) {
      final willEnable = !current.contains(effect);
      final newEffects = available.where((e) => e == effect ? willEnable : current.contains(e)).toFixedList();
      onChanged(newEffects);
    }

    return _LyricsGroup(
      icon: icon,
      title: title,
      subtitle: currentPreset?.toText() ?? lang.custom,
      onReset: current == LyricsEffects.of(defaults) ? null : onReset,
      children: [
        const SizedBox(height: 4.0),
        _LyricsCardsGrid(
          perRow: _LyricsEffectsPreset.values.length,
          children: _LyricsEffectsPreset.values
              .map(
                (e) => _LyricsEffectCard(
                  icon: e.toIcon(),
                  title: e.toText(),
                  active: e == currentPreset,
                  onTap: () => onPresetTap(e),
                ),
              )
              .toFixedList(),
        ),
        const NamidaContainerDivider(
          margin: EdgeInsets.symmetric(vertical: 8.0),
        ),
        _LyricsCardsGrid(
          perRow: 3,
          children: available.map((effect) {
            final card = _LyricsEffectCard(
              icon: effect.toIcon(),
              title: effect.toText(),
              active: current.contains(effect),
              onTap: () => onEffectTap(effect),
            );
            if (effect != LyricsEffect.accentTint) return card;
            return AnimatedEnabled(
              enabled: allowAccentTint,
              child: card,
            );
          }).toFixedList(),
        ),
        const SizedBox(height: 4.0),
      ],
    );
  }
}

class _LyricsCardsGrid extends StatelessWidget {
  final int perRow;
  final List<Widget> children;

  const _LyricsCardsGrid({
    required this.perRow,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(
      width: 4.0,
      height: 4.0,
    );
    final rows = <Widget>[];
    for (int start = 0; start < children.length; start += perRow) {
      final cells = List<Widget>.generate(
        perRow,
        (i) {
          final index = start + i;
          return Expanded(
            child: index < children.length ? children[index] : const SizedBox(),
          );
        },
      );
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: cells.addSeparators(separator: gap).toFixedList(),
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: rows.addSeparators(separator: gap).toFixedList(),
    );
  }
}

class _LyricsEffectCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool active;
  final VoidCallback onTap;

  const _LyricsEffectCard({
    required this.icon,
    required this.title,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tileOpacity = context.isDarkMode ? 0.02 : 0.08;
    final inactiveColor = NColors.custom((c) => Color.alphaBlend(c.onSurface.withOpacityExt(tileOpacity), c.cardTheme));
    final bgColor = active ? NColors.secondaryContainer : inactiveColor;
    return NamidaInkWell(
      borderRadius: 10.0,
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 10.0),
      animationDurationMS: 200,
      bgColor: bgColor,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 20.0,
          ),
          const SizedBox(
            height: 4.0,
          ),
          NamidaText(
            title,
            style: const NText(.small, size: .s12),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

enum _LyricsEffectsPreset {
  off,
  calm,
  defaults,
  full,
  ;

  static const _calmEffects = {LyricsEffect.interludeDots, LyricsEffect.accentTint, LyricsEffect.feather};

  List<LyricsEffect> resolve(List<LyricsEffect> available, List<LyricsEffect> defaults) => switch (this) {
    _LyricsEffectsPreset.off => const [],
    _LyricsEffectsPreset.calm => available.where(_calmEffects.contains).toFixedList(),
    _LyricsEffectsPreset.defaults => defaults,
    _LyricsEffectsPreset.full => available,
  };

  String toText() => switch (this) {
    _LyricsEffectsPreset.off => lang.none,
    _LyricsEffectsPreset.calm => lang.calm,
    _LyricsEffectsPreset.defaults => lang.defaultLabel,
    _LyricsEffectsPreset.full => lang.all,
  };

  IconData toIcon() => switch (this) {
    _LyricsEffectsPreset.off => Broken.slash,
    _LyricsEffectsPreset.calm => Broken.coffee,
    _LyricsEffectsPreset.defaults => Broken.refresh_2,
    _LyricsEffectsPreset.full => Broken.magic_star,
  };
}
