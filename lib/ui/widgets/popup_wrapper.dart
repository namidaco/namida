import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

part '../../../packages/custom_popup.dart';

class NamidaPopupWrapper extends StatelessWidget {
  final Widget child;

  /// takes the place of [child], for a child that handles its own taps (keeps its hover and press feedback).
  final Widget Function(VoidCallback openMenu)? childBuilder;
  final PopupMenuController? controller;
  final FutureOr<Iterable<Widget>> Function()? children;
  final FutureOr<Iterable<NamidaPopupItem>> Function()? childrenDefault;
  final bool childrenAfterChildrenDefault;
  final BoxDecoration? contentDecoration;
  final VoidCallback? onTap;
  final VoidCallback? onPop;
  final bool openOnTap;
  final bool openOnLongPress;
  final Listenable? refreshListenable;

  const NamidaPopupWrapper({
    super.key,
    this.controller,
    this.child = const MoreIcon(),
    this.childBuilder,
    this.children,
    this.childrenAfterChildrenDefault = true,
    this.childrenDefault,
    this.contentDecoration,
    this.onTap,
    this.onPop,
    this.openOnTap = true,
    this.openOnLongPress = true,
    this.refreshListenable,
  });

  void popMenu({bool handleClosing = true}) {
    onPop?.call();
    NamidaNavigator.inst.popMenu(handleClosing: handleClosing);
  }

  Iterable<Widget> _mapChildren(Iterable<Widget> children) {
    return children.map(
      (e) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 12.0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: double.infinity,
            child: e,
          ),
        ),
      ),
    );
  }

  Iterable<Widget> _mapChildrenDefault(BuildContext context, Iterable<NamidaPopupItem> childrenDefault) {
    final theme = context.theme;
    return childrenDefault.map(
      (e) {
        final titleStyle = NText.medium.of(context).copyWith(color: e.enabled ? null : NText.medium.of(context).color?.withOpacityExt(0.4));
        // -- only shows when the title wraps, a single line stays under the item min height
        final textPadding = e.subtitle == '' ? const EdgeInsets.symmetric(vertical: 7.0) : EdgeInsets.zero;
        final plainIcon = Icon(
          e.icon,
          size: 20.0,
          shadows: const [
            Shadow(
              blurRadius: 2.0,
              color: Color(0x10202020),
            ),
          ],
          color: theme.iconTheme.color?.withOpacityExt(0.8),
        );
        Widget popupItem = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6.0),
          child: Row(
            children: [
              e.secondaryIcon != null
                  ? StackedIcon(
                      baseIcon: e.icon,
                      iconSize: 20.0,
                      secondaryIcon: e.secondaryIcon,
                      baseIconColor: const NColors(.icon, opacity: 0.8),
                      secondaryIconColor: const NColors(.icon, opacity: 0.8),
                      secondaryIconSize: 11.0,
                    )
                  : e.iconQuarterTurns == 0
                  ? plainIcon
                  : RotatedBox(
                      quarterTurns: e.iconQuarterTurns,
                      child: plainIcon,
                    ),
              const SizedBox(width: 6.0),
              Expanded(
                child: Padding(
                  padding: textPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      e.titleBuilder?.call(titleStyle) ??
                          Text(
                            e.title,
                            style: titleStyle,
                          ),
                      if (e.subtitle != '')
                        NamidaText(
                          e.subtitle,
                          style: NText.small,
                          maxLines: e.oneLinedSub ? 1 : null,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ),
              if (e.trailing != null) const SizedBox(width: 12.0),
              if (e.trailing != null) e.trailing!,
              const SizedBox(width: 2.0),
            ],
          ),
        );

        if (e.enabled) {
          popupItem = NamidaInkWell(
            borderRadius: 8.0,
            enableSecondaryTap: true,
            bgColor: NColors.fixed(e.selected ? context.theme.colorScheme.secondary.withOpacityExt(0.1) : null),
            onTap: () {
              if (e.popOnTap) popMenu();
              e.onTap();
            },
            onLongPress: e.onLongPress != null
                ? () {
                    popMenu();
                    e.onLongPress!();
                  }
                : null,
            child: popupItem,
          );
        } else {
          popupItem = Opacity(
            opacity: 0.5,
            child: popupItem,
          );
        }
        final popupItemPadded = ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 2.0),
            child: popupItem,
          ),
        );
        if (!e.hasDividerAbove) return popupItemPadded;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NamidaContainerDivider(
              height: 1.5,
              margin: EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
            ),
            popupItemPadded,
          ],
        );
      },
    );
  }

  FutureOr<Widget> _getMenuContent(BuildContext context) async {
    final maxWidth = context.width * 0.5;
    final maxHeight = context.height * 0.7;
    final items = [
      if (children != null && !childrenAfterChildrenDefault) ..._mapChildren(await children!()),

      // ignore: use_build_context_synchronously
      if (childrenDefault != null) ..._mapChildrenDefault(context, await childrenDefault!()),

      if (children != null && childrenAfterChildrenDefault) ..._mapChildren(await children!()),
    ];
    final menu = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      ),
      child: NamidaScrollbarWithController(
        showOnStart: true,
        child: (sc) => SmoothSingleChildScrollView(
          controller: sc,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: items,
            ),
          ),
        ),
      ),
    );
    // ignore: use_build_context_synchronously
    return NamidaNavigator.inst.captureDialogTheme(context, menu);
  }

  void showPopupMenu(BuildContext context) async {
    _toCustomPopup(context).show(context);
  }

  CustomPopup _toCustomPopup(BuildContext context) {
    final colorScheme = NamidaNavigator.inheritedColorOf(context);
    final scaffoldBgColor = Color.alphaBlend(context.theme.scaffoldBackgroundColor.withOpacityExt(0.5), context.isDarkMode ? Colors.black : Colors.white);
    return CustomPopup(
      controller: controller,
      openOnTap: openOnTap,
      onTap: onTap,
      openOnLongPress: openOnLongPress,
      contentPadding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 8.0),
      contentRadius: 12.0.multipliedRadius,
      position: PopupPosition.bottom,
      contentDecoration:
          contentDecoration ??
          BoxDecoration(
            borderRadius: BorderRadius.circular(12.0.multipliedRadius),
            border: Border.all(
              color: colorScheme.withOpacityExt(0.8),
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(scaffoldBgColor.withOpacityExt(0.90), colorScheme).withOpacityExt(1.0),
                Color.alphaBlend(scaffoldBgColor.withOpacityExt(0.65), colorScheme).withOpacityExt(1.0),
              ],
            ),
          ),
      arrowColor: colorScheme,
      backgroundColor: colorScheme,
      onAfterPopup: () => popMenu(handleClosing: false),
      content: () => _getMenuContent(context),
      refreshListenable: refreshListenable,
      childBuilder: childBuilder,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _toCustomPopup(context);
  }
}

class NamidaPopupHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;

  const NamidaPopupHeader({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final titleWidget = Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 6.0),
              child: Icon(
                icon,
                size: 16.0,
              ),
            ),
          ),
          TextSpan(text: title),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: NText.small.of(context),
    );
    final trailing = this.trailing;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
      child: trailing == null
          ? titleWidget
          : Row(
              children: [
                Expanded(
                  child: titleWidget,
                ),
                const SizedBox(width: 6.0),
                trailing,
              ],
            ),
    );
  }
}

class NamidaPopupItem {
  final IconData icon;
  final int iconQuarterTurns;
  final IconData? secondaryIcon;
  final String title;
  final Widget Function(TextStyle? style)? titleBuilder;
  final String subtitle;
  final void Function() onTap;
  final bool popOnTap;
  final void Function()? onLongPress;
  final bool enabled;
  final bool selected;
  final bool oneLinedSub;
  final bool hasDividerAbove;
  final Widget? trailing;

  const NamidaPopupItem({
    required this.icon,
    this.iconQuarterTurns = 0,
    this.secondaryIcon,
    required this.title,
    this.titleBuilder,
    this.subtitle = '',
    required this.onTap,
    this.popOnTap = true,
    this.onLongPress,
    this.enabled = true,
    this.selected = false,
    this.oneLinedSub = false,
    this.hasDividerAbove = false,
    this.trailing,
  });
}
