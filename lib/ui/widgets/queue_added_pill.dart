// by claude

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/ntheme.dart';

class QueueAddedPill extends StatefulWidget {
  final QueueAddedPillSpot spot;
  final Widget child;

  const QueueAddedPill({
    super.key,
    required this.spot,
    required this.child,
  });

  static final _anchors = <_QueueAddedPillState>{};
  static _QueueAddedPillState? _active;

  static bool tryShow(int count, {required IconData icon}) {
    final navigator = NamidaNavigator.inst;
    if (navigator.openedDialogsCount > 0 || navigator.openedSheetsCount > 0) return false;

    for (final anchor in _anchors) {
      if (!anchor.widget.spot.isActive()) continue;
      final overlay = anchor._visibleOverlay();
      if (overlay == null) continue;
      final previous = _active;
      final total = previous != null && previous._icon == icon ? previous._total + count : count;
      if (previous != anchor) previous?._hide();
      _active = anchor;
      anchor._show(total, icon, overlay);
      return true;
    }
    return false;
  }

  @override
  State<QueueAddedPill> createState() => _QueueAddedPillState();
}

class _QueueAddedPillState extends State<QueueAddedPill> {
  static const _kBesideGap = 6.0;
  static const _kBadgeOverlap = 3.0;

  // -- 45° on the circle inscribed in the anchor, so round buttons get it on their edge
  static const _kCircleEdgeRight = Alignment(0.7071, -0.7071);
  static const _kCircleEdgeLeft = Alignment(-0.7071, -0.7071);

  final _portal = OverlayPortalController();
  late int _total;
  late IconData _icon;

  @override
  void initState() {
    super.initState();
    QueueAddedPill._anchors.add(this);
  }

  @override
  void dispose() {
    QueueAddedPill._anchors.remove(this);
    if (QueueAddedPill._active == this) QueueAddedPill._active = null;
    _fadeTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  OverlayState? _visibleOverlay() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return null;
    final overlay = Overlay.of(context);
    final overlayBox = overlay.context.findRenderObject();
    if (overlayBox is! RenderBox) return null;
    RenderObject child = box;
    while (child != overlayBox) {
      final parent = child.parent;
      if (parent == null || !parent.paintsChild(child)) return null;
      child = parent;
    }
    final center = box.size.center(Offset.zero);
    final position = box.localToGlobal(center, ancestor: overlayBox);
    return overlayBox.size.contains(position) ? overlay : null;
  }

  static const _kPopMS = 160;
  static const _kFadeMS = 320;
  static const _kMotionMS = _kPopMS + _kFadeMS;
  static const _kPopEnd = _kPopMS / _kMotionMS;
  static final _opacityTween = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: _kPopEnd),
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeIn)),
      weight: 1 - _kPopEnd,
    ),
  ]);
  static final _scaleTween = Tween(begin: 0.6, end: 1.0).chain(CurveTween(curve: const Interval(0, _kPopEnd, curve: Curves.easeOutBack)));

  AnimationController? _controller;
  Timer? _fadeTimer;

  void _show(int total, IconData icon, OverlayState overlay) {
    _total = total;
    _icon = icon;
    final isShowing = _controller != null;
    // -- the queue can mute its own tickers while the pill is fading out
    final controller = _controller ??= AnimationController(
      vsync: overlay,
      duration: const Duration(milliseconds: _kMotionMS),
    );
    _fadeTimer?.cancel();
    if (isShowing) {
      controller.value = _kPopEnd;
    } else {
      controller.animateTo(_kPopEnd);
    }
    const holdMS = 1120;
    final delay = Duration(milliseconds: isShowing ? holdMS : holdMS + _kPopMS);
    _fadeTimer = Timer(delay, () {
      controller.forward(from: _kPopEnd).then((_) => _hide());
    });
    _portal.show();
  }

  void _hide() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _controller?.dispose();
    _controller = null;
    _portal.hide();
    QueueAddedPill._active = null;
  }

  Widget _buildOverlay(BuildContext context, OverlayChildLayoutInfo info) {
    final spot = widget.spot;
    if (!spot.isActive()) return const SizedBox.shrink();
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final Alignment target;
    final Offset translation;
    final Offset offset;
    if (spot.isBadge) {
      target = isRtl ? _kCircleEdgeLeft : _kCircleEdgeRight;
      translation = const Offset(-0.5, -1);
      offset = const Offset(0, _kBadgeOverlap);
    } else {
      target = isRtl ? Alignment.centerLeft : Alignment.centerRight;
      translation = Offset(isRtl ? -1 : 0, -0.5);
      offset = Offset(isRtl ? -_kBesideGap : _kBesideGap, spot.besideShiftY);
    }
    final point = target.alongSize(info.childSize) + offset;
    final position = MatrixUtils.transformPoint(info.childPaintTransform, point);
    final controller = _controller!;
    return Positioned(
      left: position.dx,
      top: position.dy,
      child: IgnorePointer(
        child: FractionalTranslation(
          translation: translation,
          child: FadeTransition(
            opacity: controller.drive(_opacityTween),
            child: ScaleTransition(
              scale: controller.drive(_scaleTween),
              child: _QueueAddedPillBox(
                total: _total,
                icon: _icon,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: widget.child,
    );
  }
}

enum QueueAddedPillSpot {
  localPlayButton(isBadge: true),
  ytPlayButton(isBadge: true),
  ytQueueChip(isBadge: false, besideShiftY: -2.0),
  ytQueueSheet(isBadge: false),
  ;

  final bool isBadge;
  final double besideShiftY;

  const QueueAddedPillSpot({required this.isBadge, this.besideShiftY = 0.0});

  bool isActive() {
    if (this == localPlayButton) return true;
    if (MiniPlayerController.inst.animation.value < 0.5) return this == ytPlayButton;
    return NamidaNavigator.inst.isQueueSheetOpen ? this == ytQueueSheet : this == ytQueueChip;
  }
}

class _QueueAddedPillBox extends StatelessWidget {
  final int total;
  final IconData icon;

  const _QueueAddedPillBox({
    required this.total,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    final textStyle = NText.small
        .of(context)
        .copyWith(
          fontSize: 10.5,
          height: 1.0,
          fontWeight: FontWeight.w700,
          color: colors.onSurface.withOpacityExt(0.75),
        );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: Color.alphaBlend(colors.primary.withOpacityExt(0.07), colors.scaffold),
        shape: StadiumBorder(side: BorderSide(color: colors.primary.withOpacityExt(0.2))),
        shadows: [
          BoxShadow(
            color: colors.shadow.withOpacityExt(0.12),
            blurRadius: 6.0,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 3.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 11.0,
              color: colors.primary.withOpacityExt(0.5),
            ),
            const SizedBox(width: 3.0),
            Text(
              '+$total',
              style: textStyle,
            ),
          ],
        ),
      ),
    );
  }
}
