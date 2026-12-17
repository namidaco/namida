import 'package:flutter/widgets.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

class QueueScrollFollower {
  /// null when the current item isn't in the list.
  final double? Function() currentItemStart;
  final bool Function()? canFollow;

  QueueScrollFollower({required this.currentItemStart, this.canFollow}) {
    scrollController.addListener(_onScrolled);
  }

  final scrollController = NamidaScrollController.create();
  final arrowIcon = Broken.cd.obso;

  static const _kComfortZoneStart = 0.1;
  static const _kComfortZoneEnd = 0.7;

  bool _isFollowing = true;
  bool _isFollowScheduled = false;
  bool _isAutoSkipScheduled = false;
  int _runningAnimations = 0;
  Playable? _placedItem;
  double? _placedItemStart;

  void dispose() {
    scrollController.removeListener(_onScrolled);
    scrollController.dispose();
    arrowIcon.close();
  }

  void onCurrentItemMoved() {
    final canFollow = this.canFollow;
    final shouldFollow = _isFollowing && scrollController.hasClients && !Player.inst.isModifyingQueue && (canFollow == null || canFollow());
    if (!shouldFollow) {
      _updateArrowIcon();
      return;
    }
    if (Player.inst.isAutoSkipping) _isAutoSkipScheduled = true;
    if (_isFollowScheduled) return;
    _isFollowScheduled = true;
    // -- after layout, so a replaced queue has its new extents
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final wasAutoSkip = _isAutoSkipScheduled;
      _isFollowScheduled = false;
      _isAutoSkipScheduled = false;
      final itemStart = currentItemStart();
      final didItemMove = Player.inst.currentItem.value != _placedItem || itemStart != _placedItemStart;
      if (itemStart != null && (wasAutoSkip || (didItemMove && !_isItemInComfortZone(itemStart)))) {
        _animateToItem(itemStart);
      } else {
        _rememberPlacedItem(itemStart);
        _updateArrowIcon();
      }
    });
  }

  void _rememberPlacedItem(double? itemStart) {
    _placedItem = Player.inst.currentItem.value;
    _placedItemStart = itemStart;
  }

  bool _isItemInComfortZone(double itemStart) {
    final position = scrollController.positions.lastOrNull;
    if (position == null || !position.hasContentDimensions) return false;
    final viewport = position.viewportDimension;
    final itemOffsetInViewport = itemStart - position.pixels;
    return itemOffsetInViewport >= viewport * _kComfortZoneStart && itemOffsetInViewport <= viewport * _kComfortZoneEnd;
  }

  /// jumps to the list start when the current item isn't in the list.
  void jumpToCurrentItem() {
    final position = scrollController.positions.lastOrNull;
    if (position == null || !position.hasContentDimensions) return;
    _isFollowing = true;
    final itemStart = currentItemStart();
    _rememberPlacedItem(itemStart);
    final target = itemStart == null ? position.minScrollExtent : _itemScrollOffset(itemStart, position);
    position.jumpTo(target);
    _updateArrowIcon();
  }

  /// [itemStart] is the item's offset in the list, it gets placed like the current item.
  void jumpToItem(double itemStart) {
    final position = scrollController.positions.lastOrNull;
    if (position == null || !position.hasContentDimensions) return;
    final target = _itemScrollOffset(itemStart, position);
    position.jumpTo(target);
    _updateArrowIcon();
  }

  Future<void> animateToCurrentItem() async {
    final itemStart = currentItemStart();
    if (itemStart == null) return;
    await _animateToItem(itemStart);
  }

  Future<void> _animateToItem(double itemStart) async {
    final position = scrollController.positions.lastOrNull;
    if (position == null || !position.hasContentDimensions) return;
    _rememberPlacedItem(itemStart);
    final target = _itemScrollOffset(itemStart, position);
    _isFollowing = true;
    if (position.pixels == target) {
      _updateArrowIcon();
      return;
    }
    _runningAnimations++;
    await position.animateToEff(
      target,
      duration: const Duration(milliseconds: 600),
      curve: Curves.fastEaseInToSlowEaseOut,
    );
    _runningAnimations--;
  }

  void _onScrolled() {
    _updateArrowIcon();
    if (_runningAnimations == 0) _isFollowing = arrowIcon.value == Broken.cd;
  }

  double? _currentItemScrollOffset(ScrollPosition position) {
    final itemStart = currentItemStart();
    if (itemStart == null) return null;
    return _itemScrollOffset(itemStart, position);
  }

  /// clamped, otherwise the icon never settles on [Broken.cd] for items near the edges.
  static double _itemScrollOffset(double itemStart, ScrollPosition position) {
    final offset = itemStart - position.viewportDimension * 0.2;
    return offset.clampDouble(position.minScrollExtent, position.maxScrollExtent);
  }

  void _updateArrowIcon() {
    final position = scrollController.positions.lastOrNull;
    if (position == null || !position.hasContentDimensions) return;
    final target = _currentItemScrollOffset(position);
    final pixels = position.pixels;
    arrowIcon.value = target == null
        ? Broken.cd
        : pixels > target
        ? Broken.arrow_up_1
        : pixels < target
        ? Broken.arrow_down
        : Broken.cd;
  }
}
