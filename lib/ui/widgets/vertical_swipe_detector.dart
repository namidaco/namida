import 'package:flutter/material.dart';

/// [GestureDetector] for vertical drags that also counts quick swipes with no release velocity.
class VerticalSwipeDetector extends StatefulWidget {
  final HitTestBehavior behavior;
  final GestureTapCallback? onTap;
  final GestureDragUpdateCallback onDragUpdate;
  final void Function(double velocity) onDragEnd;
  final Widget? child;

  const VerticalSwipeDetector({
    super.key,
    this.behavior = HitTestBehavior.deferToChild,
    this.onTap,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.child,
  });

  @override
  State<VerticalSwipeDetector> createState() => _VerticalSwipeDetectorState();
}

class _VerticalSwipeDetectorState extends State<VerticalSwipeDetector> {
  static const _kMinSwipeVelocity = 300.0;

  double _swipeVelocity = 0.0;
  PointerDownEvent? _pointerDownEvent;

  void _onPointerDown(PointerDownEvent event) => _pointerDownEvent = event;

  void _onPointerUp(PointerUpEvent event) {
    final downEvent = _pointerDownEvent;
    if (downEvent == null || downEvent.pointer != event.pointer) return;
    final swipeDistance = event.localPosition.dy - downEvent.localPosition.dy;
    final swipeDurationMS = (event.timeStamp - downEvent.timeStamp).inMilliseconds;
    _swipeVelocity = swipeDistance / swipeDurationMS * 1000;
  }

  void _onDragStart(DragStartDetails _) => _swipeVelocity = 0.0;

  void _onDragEnd(DragEndDetails details) {
    // -- release velocity is 0 for many quick swipes
    final releaseVelocity = details.velocity.pixelsPerSecond.dy;
    final isSwipingBack = releaseVelocity * _swipeVelocity < 0;
    final isQuickSwipe = !isSwipingBack && _swipeVelocity.abs() > _kMinSwipeVelocity;
    widget.onDragEnd(isQuickSwipe ? _swipeVelocity : releaseVelocity);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: widget.behavior,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerUp,
      child: GestureDetector(
        behavior: widget.behavior,
        onTap: widget.onTap,
        onVerticalDragStart: _onDragStart,
        onVerticalDragUpdate: widget.onDragUpdate,
        onVerticalDragEnd: _onDragEnd,
        child: widget.child,
      ),
    );
  }
}
