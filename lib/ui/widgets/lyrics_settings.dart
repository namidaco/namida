import 'package:flutter/material.dart';

import 'package:namida/class/lyrics_style.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/lyrics_lrc_parsed_view.dart';
import 'package:namida/ui/dialogs/color_picker_dialog.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/font_scale_stepper.dart';
import 'package:namida/ui/widgets/lyrics_karaoke_text.dart';
import 'package:namida/ui/widgets/simple_lyrics_line.dart';

part 'settings/extra_settings.lyrics_effects.dart';

class LyricsSettingsDialog extends StatefulWidget {
  final Widget? miniPreview;
  final double? previewHeight;
  bool get mini => miniPreview != null;

  const LyricsSettingsDialog({super.key, this.miniPreview, this.previewHeight});

  @override
  State<LyricsSettingsDialog> createState() => _LyricsSettingsDialogState();
}

class _LyricsSettingsDialogState extends State<LyricsSettingsDialog> {
  late LyricsView _view = widget.mini ? LyricsView.mini : LyricsView.simpleLine;

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.targetOf(context);
    final view = _view;
    final previewHeight = widget.previewHeight?.clampDouble(88.0, 164.0) ?? (view.isListView ? 164.0 : 88.0);
    return CustomBlurryDialog(
      title: widget.mini ? lang.miniLyricsWindow : lang.lyrics,
      icon: Broken.message_text,
      normalTitleStyle: true,
      horizontalInset: 16.0,
      maxWidth: 680.0,
      actions: const [DoneButton()],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.mini) ...[
            _LyricsCardsGrid(
              perRow: 3,
              children: [
                for (final option in const [LyricsView.simpleLine, LyricsView.normal, LyricsView.expanded])
                  NamidaToggleCard(
                    title: option.toText(),
                    icon: option.toIcon(),
                    showTitle: true,
                    dense: true,
                    mainAxisAlignment: MainAxisAlignment.center,
                    active: view == option,
                    onTap: () => setState(() => _view = option),
                  ),
              ],
            ),
            const SizedBox(height: 8.0),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(14.0),
            child: Container(
              height: previewHeight,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [colors.secondaryContainer, colors.cardTheme]),
              ),
              child: switch (view) {
                LyricsView.mini => widget.miniPreview!,
                LyricsView.simpleLine => Center(
                  child: SizedBox(
                    width: double.infinity,
                    child: SimpleLyricsLineWidget(
                      preview: true,
                      fitToWidth: true,
                      style: NText.medium.of(context).copyWith(fontSize: 14.0, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                LyricsView.normal || LyricsView.expanded => LyricsLRCParsedView(
                  key: ValueKey(view),
                  videoOrImage: const SizedBox.shrink(),
                  isFullScreenView: view == LyricsView.expanded,
                  preview: true,
                  verticalPadding: previewHeight / 2,
                ),
              },
            ),
          ),
          const SizedBox(height: 10.0),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: context.height * (widget.mini ? 0.46 : 0.36)),
            child: NamidaScrollbarWithController(
              key: ValueKey(view),
              child: (controller) => Obx(
                (context) => ListView(
                  controller: controller,
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: _groups(context, view).addSeparators(separator: const SizedBox(height: 2.0)).toFixedList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _groups(BuildContext context, LyricsView view) {
    const defaults = MiniLyricsSettings.defaults;
    final mini = widget.mini ? settings.miniLyrics.valueR : defaults;
    final style = widget.mini ? mini.style : settings.lyricsStyleR(view);
    final defaultColor = widget.mini ? MiniLyricsSettings.foreground(context.isDarkMode) : NText.medium.of(context).color ?? Colors.white;
    final defaultWeight = view.isListView ? NText.medium.of(context).fontWeight?.value ?? 400 : 600;
    final defaultSpacing = view.isListView ? LyricsLRCParsedView.lineHeight : SimpleLyricsLineWidget.lineHeightFactor;
    final defaultAlign = view.isListView ? LyricsLRCParsedView.defaultAlignment(view == LyricsView.expanded, context.width) : TextAlign.center;
    final selectedAlign = style.align ?? (defaultAlign == TextAlign.start ? TextAlign.left : defaultAlign);
    final scaleKey = switch (view) {
      LyricsView.normal => settings.fontScaleLRC,
      LyricsView.expanded => settings.fontScaleLRCFull,
      LyricsView.simpleLine || LyricsView.mini => null,
    };
    final defaultScale = switch (view) {
      LyricsView.mini => settings.fontScaleFactor.valueR,
      LyricsView.expanded => settings.fontScaleLRC.valueR,
      LyricsView.simpleLine || LyricsView.normal => 1.0,
    };
    final scale = scaleKey?.valueR ?? style.scale ?? defaultScale;
    final changedText =
        scale != defaultScale ||
        style.shadow ||
        style.outline ||
        (style.align ?? defaultAlign) != defaultAlign ||
        (style.spacing ?? defaultSpacing) != defaultSpacing ||
        (style.weight ?? defaultWeight) != defaultWeight;

    void saveMini(MiniLyricsSettings value) => settings.miniLyrics.save(value);
    void saveStyle(LyricsStyle value) => settings.saveLyricsStyle(view, value);

    final textDefaults = LyricsStyle(
      scale: defaultScale,
      weight: defaultWeight,
      spacing: defaultSpacing,
      align: defaultAlign,
    );

    void resetScale() {
      if (scaleKey != null) return scaleKey.reset();
      saveStyle(style.copyWith(defaults: textDefaults, scale: defaultScale));
    }

    return [
      if (widget.mini)
        _LyricsGroup(
          icon: Broken.layer,
          title: lang.style,
          expanded: true,
          onReset: mini.hasLayout ? () => saveMini(mini.copyWith(layout: defaults.layout, hideControls: false)) : null,
          children: [
            _LyricsCardsGrid(
              perRow: MiniLyricsLayout.values.length,
              children: [
                for (final layout in MiniLyricsLayout.values)
                  NamidaToggleCard(
                    icon: layout.toIcon(),
                    title: layout.toText(),
                    showTitle: true,
                    mainAxisAlignment: MainAxisAlignment.center,
                    active: layout == mini.layout,
                    onTap: () => saveMini(mini.copyWith(layout: layout)),
                  ),
              ],
            ),
            CustomSwitchListTile(
              title: lang.hidePlaybackControls,
              value: mini.hideControls,
              onChanged: (current) => saveMini(mini.copyWith(hideControls: !current)),
            ),
          ],
        ),
      _LyricsEffectsOptions(
        view: view,
        allowAccentTint: style.allowAccentTint,
      ),
      _LyricsGroup(
        icon: Broken.text,
        title: lang.text,
        onReset: changedText
            ? () => settings.transaction(() {
                scaleKey?.reset();
                saveStyle(style.resetText());
              })
            : null,
        children: [
          CustomListTile(
            title: lang.fontScale,
            trailing: FontScaleStepper(
              readScaleR: () => scale,
              onChanged: (value) {
                if (value == defaultScale) return resetScale();
                if (scaleKey != null) return scaleKey.save(value);
                saveStyle(style.copyWith(defaults: textDefaults, scale: value));
              },
              onReset: resetScale,
              minScale: LyricsLRCParsedView.minFontScale,
              maxScale: LyricsLRCParsedView.maxFontScale,
            ),
          ),
          _LyricsSlider(
            title: lang.fontWeight,
            number: style.weight ?? defaultWeight,
            min: 100,
            max: 900,
            divisions: 8,
            onChanged: (value) => saveStyle(style.copyWith(defaults: textDefaults, weight: value.round())),
          ),
          _LyricsSlider(
            title: lang.lineSpacing,
            number: style.spacing ?? defaultSpacing,
            min: 1,
            max: 2,
            divisions: 20,
            percent: true,
            onChanged: (value) => saveStyle(style.copyWith(defaults: textDefaults, spacing: value)),
          ),
          CustomListTile(
            title: lang.alignment,
            trailingRaw: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (align, title, icon) in [
                  (TextAlign.left, lang.left, Broken.textalign_left),
                  (TextAlign.center, lang.center, Broken.textalign_center),
                  (TextAlign.right, lang.right, Broken.textalign_right),
                ])
                  SizedBox(
                    width: 40.0,
                    child: NamidaToggleCard(
                      title: title,
                      icon: icon,
                      active: selectedAlign == align,
                      onTap: () => saveStyle(style.copyWith(defaults: textDefaults, align: align)),
                    ),
                  ),
              ].addSeparators(separator: const SizedBox(width: 6.0)).toFixedList(),
            ),
          ),
          CustomSwitchListTile(
            title: lang.shadow,
            value: style.shadow,
            onChanged: (current) => saveStyle(style.copyWith(shadow: !current)),
          ),
          CustomSwitchListTile(
            title: lang.outline,
            value: style.outline,
            onChanged: (current) => saveStyle(style.copyWith(outline: !current)),
          ),
        ],
      ),
      _LyricsGroup(
        icon: Broken.colorfilter,
        title: lang.color,
        onReset: style.hasColors ? () => saveStyle(style.copyWith(active: LyricsColor.auto, inactive: LyricsColor.auto)) : null,
        children: [
          _LyricsColor(
            title: lang.active,
            value: style.active,
            onChanged: (color) => saveStyle(style.copyWith(active: color)),
            fallback: defaultColor,
          ),
          _LyricsColor(
            title: lang.nonActive,
            value: style.inactive,
            onChanged: (color) => saveStyle(style.copyWith(inactive: color)),
            fallback: defaultColor.withOpacityExt(0.6),
          ),
        ],
      ),
      if (widget.mini)
        _LyricsGroup(
          icon: Broken.paintbucket,
          title: lang.playerBackground,
          onReset: mini.hasBackground
              ? () => saveMini(
                  mini.copyWith(
                    background: defaults.background,
                    opacity: defaults.opacity,
                    radius: defaults.radius,
                    border: defaults.border,
                  ),
                )
              : null,
          children: [
            _LyricsColor(
              title: lang.color,
              value: mini.background,
              onChanged: (color) => saveMini(mini.copyWith(background: color)),
              fallback: NColorsData.targetOf(context).scaffold,
            ),
            _LyricsSlider(
              title: lang.opacity,
              number: mini.opacity,
              min: 0,
              max: 1,
              divisions: 100,
              percent: true,
              onChanged: (value) => saveMini(mini.copyWith(opacity: value)),
            ),
            _LyricsSlider(
              title: lang.cornerRadius,
              number: mini.radius,
              min: 0,
              max: 48,
              divisions: 48,
              onChanged: (value) => saveMini(mini.copyWith(radius: value)),
            ),
            CustomSwitchListTile(
              title: lang.border,
              value: mini.border,
              onChanged: (current) => saveMini(mini.copyWith(border: !current)),
            ),
          ],
        ),
    ];
  }
}

class _LyricsGroup extends StatelessWidget {
  final String title;
  final IconData icon;
  final String? subtitle;
  final VoidCallback? onReset;
  final List<Widget> children;
  final bool expanded;

  const _LyricsGroup({
    required this.title,
    required this.icon,
    this.subtitle,
    required this.onReset,
    required this.children,
    this.expanded = false,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaExpansionTile(
      titleText: title,
      subtitleText: subtitle,
      icon: icon,
      initiallyExpanded: expanded,
      showRail: false,
      bottomGap: 6.0,
      childrenPadding: const EdgeInsets.symmetric(horizontal: 8.0),
      trailingBuilder: (arrow) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onReset != null)
            NamidaIconButton(
              icon: Broken.refresh,
              tooltip: () => lang.restoreDefaults,
              onPressed: onReset,
            ),
          arrow,
        ],
      ),
      children: children,
    );
  }
}

class _LyricsSlider extends StatelessWidget {
  final String title;
  final num number;
  final double min;
  final double max;
  final int divisions;
  final bool percent;
  final ValueChanged<double> onChanged;

  const _LyricsSlider({
    required this.title,
    required this.number,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.percent = false,
  });

  @override
  Widget build(BuildContext context) {
    final value = number.toDouble().clampDouble(min, max);
    final label = percent ? '${(value * 100).round()}%' : value.round().toString();
    return CustomListTile(
      title: title,
      trailingText: label,
      subtitleWidget: Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
      ),
    );
  }
}

class _LyricsColor extends StatelessWidget {
  final String title;
  final LyricsColor value;
  final ValueChanged<LyricsColor> onChanged;
  final Color fallback;

  const _LyricsColor({
    required this.title,
    required this.value,
    required this.onChanged,
    required this.fallback,
  });

  void _choose(Color initial) {
    NamidaNavigator.inst.navigateDialog(
      dialog: NamidaColorPickerDialog(
        initialColor: initial,
        doneText: lang.done,
        cancelButton: true,
        isAlphaAllowed: false,
        suggestedColors: CurrentColor.inst.getSuggestedColors(),
        extraAction: NamidaButton(
          icon: Broken.image,
          text: lang.artwork,
          onTap: () {
            onChanged(LyricsColor.artwork);
            NamidaNavigator.inst.closeDialog();
          },
        ),
        onDonePressed: (color) {
          onChanged(LyricsColor.fixed(color));
          NamidaNavigator.inst.closeDialog();
        },
        onRefreshButtonPressed: value == LyricsColor.auto
            ? null
            : () {
                onChanged(LyricsColor.auto);
                NamidaNavigator.inst.closeDialog();
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = value.color ?? fallback;
    final follow = value.followsArtwork;
    return CustomListTile(
      title: title,
      subtitle: follow
          ? lang.artwork
          : value == LyricsColor.auto
          ? lang.auto
          : lang.custom,
      onTap: () => _choose(color),
      trailing: follow
          ? const Icon(Broken.image)
          : Container(
              width: 32.0,
              height: 32.0,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: context.theme.dividerColor),
              ),
            ),
    );
  }
}
