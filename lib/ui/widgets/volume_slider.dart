// by claude
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Tooltip, TooltipState;

import 'package:namida/controller/audio_output_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_tooltip.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

/// hovering [child] shows a vertical [VolumeSlider], and the mouse wheel changes the volume on both.
class VolumeHoverTooltip extends StatefulWidget {
  final String Function() message;
  final VoidCallback? onChanged;
  final Widget child;

  const VolumeHoverTooltip({
    super.key,
    required this.message,
    this.onChanged,
    required this.child,
  });

  @override
  State<VolumeHoverTooltip> createState() => _VolumeHoverTooltipState();
}

class _VolumeHoverTooltipState extends State<VolumeHoverTooltip> {
  final _tooltipKey = GlobalKey<TooltipState>();

  void _onScroll() {
    _tooltipKey.currentState?.ensureTooltipVisible();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return VolumeScrollDetector(
      onChanged: _onScroll,
      child: Tooltip(
        key: _tooltipKey,
        message: widget.message,
        triggerMode: TooltipTriggerMode.manual,
        waitDuration: const Duration(milliseconds: 800),
        exitDuration: const Duration(milliseconds: 200),
        preferBelow: false,
        verticalOffset: 20.0,
        margin: EdgeInsets.zero,
        padding: EdgeInsets.zero,
        contentBuilder: (context) => VolumeScrollDetector(
          onChanged: widget.onChanged,
          child: NDecoratedBox(
            decoration: (colors) => BoxDecoration(
              borderRadius: BorderRadius.circular(10.0.multipliedRadius),
              border: Border.all(
                color: colors.onSurface.withOpacityExt(0.15),
              ),
            ),
            child: VolumeSlider(
              direction: Axis.vertical,
              onChanged: widget.onChanged,
            ),
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

class VolumeScrollDetector extends StatelessWidget {
  final VoidCallback? onChanged;
  final Widget child;

  const VolumeScrollDetector({
    super.key,
    this.onChanged,
    required this.child,
  });

  /// a mouse wheel notch is ~100 on windows, trackpads send many small ones.
  static const _kScrollDeltaPerFullVolume = 2000.0;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0.0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, _onScroll);
  }

  void _onScroll(PointerSignalEvent event) {
    if (AudioOutputController.inst.isForcedOff(AudioOutputForcedOff.volume)) return;
    final scrollDelta = (event as PointerScrollEvent).scrollDelta.dy;
    final volumeDelta = -scrollDelta / _kScrollDeltaPerFullVolume;
    Player.inst.stepUserVolume(volumeDelta);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onPointerSignal,
      child: child,
    );
  }
}

/// the volume that is heard, the current item's own one or the global one.
class VolumeSlider extends StatelessWidget {
  final Axis direction;
  final VoidCallback? onChanged;

  const VolumeSlider({
    super.key,
    this.direction = Axis.horizontal,
    this.onChanged,
  });

  static const _kVerticalWidth = 42.0;
  static const _kVerticalSliderLength = 100.0;
  static const _kHorizontalHeight = 38.0;
  static const _kHorizontalPercentageWidth = 28.0;

  static IconData _getIcon(double volume) {
    if (volume <= 0) return Broken.volume_slash;
    if (volume < 0.5) return Broken.volume_low_1;
    return Broken.volume_high;
  }

  void _onSliderChanged(double value) {
    Player.inst.setAndSaveUserVolume(value);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final content = ObxO(
      rx: Player.inst.userPlayerVolumeForItemRx,
      builder: (context, volume) {
        final slider = SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4.0,
            trackGap: 3.0,
            padding: EdgeInsets.zero,
            thumbSize: const WidgetStatePropertyAll(Size(4.0, 14.0)),
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: Slider.adaptive(
            value: volume.clampDouble(0.0, 1.0),
            onChanged: _onSliderChanged,
            divisions: 100, // -- without it the track end gets a dot
          ),
        );
        final icon = Icon(
          _getIcon(volume),
          size: 16.0,
        );
        final percentageText = NamidaText(
          '${(volume * 100).round()}%',
          style: NText.small,
        );
        return switch (direction) {
          Axis.vertical => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12.0),
              percentageText,
              const SizedBox(height: 8.0),
              SizedBox(
                width: _kVerticalWidth,
                height: _kVerticalSliderLength,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: slider,
                ),
              ),
              const SizedBox(height: 8.0),
              icon,
              const SizedBox(height: 12.0),
            ],
          ),
          Axis.horizontal => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: Row(
              children: [
                icon,
                const SizedBox(width: 8.0),
                Expanded(
                  child: SizedBox(
                    height: _kHorizontalHeight,
                    child: slider,
                  ),
                ),
                const SizedBox(width: 8.0),
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(_kHorizontalPercentageWidth),
                  child: FittedBox(
                    fit: .scaleDown,
                    alignment: Alignment.centerRight,
                    child: percentageText,
                  ),
                ),
              ],
            ),
          ),
        };
      },
    );
    return Material(
      type: MaterialType.transparency,
      child: Obx(
        (context) => AnimatedEnabled(
          enabled: !AudioOutputController.inst.isForcedOffR(AudioOutputForcedOff.volume),
          child: content,
        ),
      ),
    );
  }
}
