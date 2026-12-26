import 'package:flutter/material.dart';

import 'package:namida/controller/pip_controller.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/controller/wakelock_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/vertical_swipe_detector.dart';

/// Used to retain state for cases like navigating after pip mode.
bool _wasExpanded = false;

/// this exists as a workaround for using pip widget height instead of device real height.
/// using split screen might make this buggy.
///
/// another possible workaround is to wait until activity gets resized, but we dont know exact numbers.
double _maxHeight = 0;

class NamidaYTMiniplayer extends StatefulWidget {
  static void setInitialExpanded(bool expanded) => _wasExpanded = expanded;

  final bool enforceExpanded;
  final double minHeight, maxHeight, bottomMargin;

  /// called on rebuilds only, per frame values come through the animations.
  final Widget Function(Animation<double> percentage, Animation<double> reverseOpacityAnimation, double expandedHeight) builder;
  final Color bgColor;
  final void Function(double percentage)? onHeightChange;
  final void Function(bool isExpanded)? onExpandedStateChange;
  final void Function(double dismissPercentage)? onDismissing;
  final Duration duration;
  final Curve curve;
  final void Function()? onDismiss;
  final bool displayBottomBGLayer;
  final void Function()? onAlternativePercentageExecute;

  const NamidaYTMiniplayer({
    super.key,
    this.enforceExpanded = false,
    required this.minHeight,
    required this.maxHeight,
    required this.builder,
    required this.bgColor,
    this.onHeightChange,
    this.onExpandedStateChange,
    this.onDismissing,
    this.bottomMargin = 0.0,
    this.duration = const Duration(milliseconds: 300),
    this.curve = Curves.decelerate,
    this.onDismiss,
    this.displayBottomBGLayer = false,
    this.onAlternativePercentageExecute,
  });

  @override
  State<NamidaYTMiniplayer> createState() => NamidaYTMiniplayerState();
}

class NamidaYTMiniplayerState extends State<NamidaYTMiniplayer> with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    final startExpanded = widget.enforceExpanded || _wasExpanded;
    if (_maxHeight < maxHeight) _maxHeight = maxHeight;

    controller = AnimationController(
      vsync: this,
      duration: Duration.zero,
      lowerBound: 0,
      upperBound: 1,
      value: startExpanded ? 1.0 : widget.minHeight / _maxHeight,
    );
    if (PipController.kEnableSourceRectHint) controller.addStatusListener(PipController.inst.onMiniplayerAnimationStatus);

    if (widget.onHeightChange != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _listenerHeightChange());
      controller.addListener(_listenerHeightChange);
    }
    if (widget.onDismissing != null) {
      controller.addListener(_listenerDismissing);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => animateToState(startExpanded));

    WakelockController.inst.updateMiniplayerStatus(startExpanded);
  }

  @override
  void didUpdateWidget(NamidaYTMiniplayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.maxHeight != oldWidget.maxHeight) WidgetsBinding.instance.addPostFrameCallback((_) => _reapplyHeight());
  }

  void _reapplyHeight() {
    if (!mounted || NamidaChannel.inst.isInPip.value) return;
    _updateHeight(_wasExpanded ? maxHeight : widget.minHeight, duration: Duration.zero);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  // -- we using context directly. hopefully this doesn't cause war crimes
  // void _ensureCorrectInitializedPadding() async {
  //   await Future.delayed(Duration.zero);

  //   for (int i = 0; i < 10; i++) {
  //     if (!mounted) break;
  //     // -- context access in build makes it awful for yt miniplayer (since it has MaterialPage),
  //     // -- the keyboard keeps showing/hiding
  //     // -- so yeah we only check once
  //     final padding = MediaQuery.paddingOf(context);
  //     if (_padding != padding) {
  //       if (padding.bottom > _padding.bottom) {
  //         // bottom only bcz.. well..
  //         _padding = padding;
  //         animateToState(_wasExpanded);
  //         break;
  //       } else {
  //         _padding = padding;
  //       }
  //     }

  //     await Future.delayed(Duration(milliseconds: 800));
  //   }
  // }

  void _listenerHeightChange() {
    widget.onHeightChange!(percentage);
  }

  void _listenerDismissing() {
    if (controllerHeight <= widget.minHeight) {
      widget.onDismissing!(dismissPercentage);
    }
  }

  /// used to invoke other animation (eg. entering video fullscreen),
  bool _alternativePercentage = false;
  bool _isDraggingDownwards = false;
  double get _percentageMultiplier => _alternativePercentage && _isDraggingDownwards ? 0.25 : 1.0;

  bool _isDragManagedInternally = true;

  void setDragExternally(bool external) {
    _alternativePercentage = external;
    _isDragManagedInternally = !external;
  }

  void saveDragHeightStart() {
    _startedDragAtHeight = _dragheight;
  }

  double? _startedDragAtHeight;

  bool get isExpanded => percentage >= 0.5;

  bool get _dismissible => widget.onDismiss != null;

  double _dragheight = 0;

  EdgeInsets _padding = EdgeInsets.zero;

  double get maxHeight => widget.maxHeight - _padding.bottom - _padding.top;
  double get controllerHeight => controller.value * maxHeight;
  double get percentage => (controllerHeight - widget.minHeight) / (maxHeight - widget.minHeight);
  double get dismissPercentage => (controllerHeight / widget.minHeight).clampDouble(0.0, 1.0);

  TickerFuture _updateHeight(double heightPre, {Duration? duration}) {
    if (widget.maxHeight == 0) return TickerFuture.complete();
    final height = _dismissible ? heightPre : heightPre.withMinimum(widget.minHeight);
    _dragheight = height;
    return controller.animateTo(
      height / maxHeight,
      duration: duration,
      curve: widget.curve,
    );
  }

  void animateToState(bool toExpanded, {Duration? dur, bool dismiss = false, bool bypassEnforceExpanded = false}) async {
    if (widget.enforceExpanded && bypassEnforceExpanded == false) {
      toExpanded = true;
      dismiss = false;
    }

    if (dismiss) {
      // -- gets disposed mid-animation, onDismiss snaps the shared animation back to rest
      controller.removeListener(_listenerHeightChange);
      // widget.onHeightChange?.call(0.0); // -- jumps instantly, the onDismiss snap animates instead
      _updateHeight(0, duration: dur ?? widget.duration);
      WakelockController.inst.updateMiniplayerStatus(false);
      return;
    }

    _wasExpanded = toExpanded;
    WakelockController.inst.updateMiniplayerStatus(toExpanded);

    if (toExpanded) {
      ScrollSearchController.inst.unfocusKeyboard();
    }

    await _updateHeight(toExpanded ? maxHeight : widget.minHeight, duration: dur ?? widget.duration);

    if (widget.onExpandedStateChange != null) {
      widget.onExpandedStateChange!(toExpanded);
    }
  }

  void onVerticalDragUpdate(double dy) {
    _isDraggingDownwards = dy > 0;
    if (_isDraggingDownwards && widget.enforceExpanded) return;
    _dragheight -= dy * _percentageMultiplier;
    _updateHeight(_dragheight, duration: Duration.zero);
  }

  void _resetValues() {
    _alternativePercentage = false;
    _startedDragAtHeight = null;
  }

  void onVerticalDragEnd(double v) {
    if (!_alternativePercentage && widget.onDismiss != null && ((v > 200 && _dragheight <= widget.minHeight * 0.9) || _dragheight <= widget.minHeight * 0.65)) {
      animateToState(false, dismiss: true);
      widget.onDismiss!();
      _resetValues();
      return;
    }

    bool shouldSnapToMax = false;
    if (v > 200) {
      shouldSnapToMax = false;
    } else if (v < -200) {
      shouldSnapToMax = true;
    } else {
      final percentage = _dragheight / maxHeight * _percentageMultiplier;
      if (percentage > 0.4) {
        shouldSnapToMax = true;
      } else {
        shouldSnapToMax = false;
      }
    }

    if (shouldSnapToMax) {
      animateToState(true);
    } else {
      if (_alternativePercentage) {
        final didDragDownwards = _startedDragAtHeight != null && (_startedDragAtHeight! - _dragheight) > 32.0;
        if (didDragDownwards) widget.onAlternativePercentageExecute?.call();
        animateToState(_wasExpanded);
      } else {
        animateToState(false);
      }
    }
    _resetValues();
  }

  void onVerticalDragCancel() {
    animateToState(_wasExpanded);
    _resetValues();
  }

  late final reverseOpacityAnimation = controller.drive(
    Animatable.fromCallback(
      (value) {
        final inversePerc = 1 - percentage;
        final val = (inversePerc * 8 - 7).clampDouble(0.0, 1.0);
        if (val > 0.99) return 1.0;
        if (val < 0.01) return 0.0;
        return val;
      },
    ),
  );
  late final dismissPercentageAnimation = controller.drive(
    Animatable.fromCallback(
      (value) {
        final controllerHeight = value * maxHeight;
        return (controllerHeight / widget.minHeight).clampDouble(0.0, 1.0);
      },
    ),
  );
  late final percentageAnimation = controller.drive(
    Animatable.fromCallback((_) => percentage),
  );
  late final _heightConstraints = controller.drive(
    Animatable.fromCallback((_) => BoxConstraints.tightFor(height: controllerHeight)),
  );
  late final _bottomLayerConstraints = controller.drive(
    Animatable.fromCallback((_) => BoxConstraints.tightFor(height: _computeTotalBottomPadding())),
  );
  late final _contentPadding = controller.drive(
    Animatable.fromCallback((_) => EdgeInsets.only(top: _padding.top, bottom: _computeTotalBottomPadding())),
  );

  double _computeTotalBottomPadding() => _padding.bottom + (widget.bottomMargin * (1.0 - percentage)).clampDouble(0, widget.bottomMargin);

  bool _isHeadingToCollapsed(double _) => _dragheight == widget.minHeight;

  void _onTapWhileCollapsed() => animateToState(true);

  void _onDragUpdate(DragUpdateDetails details) => onVerticalDragUpdate(details.delta.dy);

  bool _wasPointerCancelled = false;
  bool get wasPointerCancelled => _wasPointerCancelled;

  void _onPointerDown(PointerDownEvent _) => _wasPointerCancelled = false;
  void _onPointerCancel(PointerCancelEvent _) => _wasPointerCancelled = true;

  void _onDragEnd(double velocity) {
    if (!_isDragManagedInternally) return;
    if (_wasPointerCancelled) {
      onVerticalDragCancel();
      return;
    }
    onVerticalDragEnd(velocity);
  }

  @override
  Widget build(BuildContext context) {
    _padding = MediaQuery.paddingOf(context);
    final maxWidth = context.width;
    final content = widget.builder(percentageAnimation, reverseOpacityAnimation, maxHeight);

    return RepaintBoundary(
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          if (widget.displayBottomBGLayer)
            SizedBox(
              width: maxWidth,
              child: ListenableConstrainedBox(
                constraints: _bottomLayerConstraints,
                child: ColoredBox(color: widget.bgColor),
              ),
            ),
          ListenablePadding(
            padding: _contentPadding,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Listener(
                onPointerDown: _onPointerDown,
                onPointerCancel: _onPointerCancel,
                child: ValueConditionBuilder(
                  listenable: controller,
                  condition: _isHeadingToCollapsed,
                  builder: (context, isHeadingToCollapsed, child) => VerticalSwipeDetector(
                    onTap: isHeadingToCollapsed ? _onTapWhileCollapsed : null,
                    onDragUpdate: _onDragUpdate,
                    onDragEnd: _onDragEnd,
                    child: child,
                  ),
                  child: Material(
                    clipBehavior: Clip.hardEdge,
                    type: MaterialType.transparency,
                    child: FadeTransition(
                      opacity: dismissPercentageAnimation,
                      child: ListenableConstrainedBox(
                        constraints: _heightConstraints,
                        child: ColoredBox(
                          color: widget.bgColor,
                          child: content,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
