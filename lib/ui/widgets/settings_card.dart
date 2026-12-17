import 'package:flutter/material.dart';

import 'package:namida/core/extensions.dart';
import 'package:namida/core/ntheme.dart';

class SettingsCard extends StatelessWidget {
  final Widget child;
  final Widget? childRaw;
  final Widget? trailing;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final IconData? icon;

  const SettingsCard({
    super.key,
    required this.child,
    this.childRaw,
    required this.title,
    required this.subtitle,
    this.subtitleWidget,
    this.icon,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return NContainer(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.all(12.0),
      decoration: (colors) => BoxDecoration(
        color: colors.card.withOpacityExt(0.6),
        borderRadius: BorderRadius.circular(20.0.multipliedRadius),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withOpacityExt(0.24),
            spreadRadius: 1,
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          NContainer(
            clipBehavior: Clip.antiAlias,
            width: double.infinity,
            // margin: const EdgeInsets.all(12.0),
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            decoration: (colors) => BoxDecoration(
              color: colors.card.withOpacityExt(0.6),
              // borderRadius: BorderRadius.circular(20.0.multipliedRadius),
            ),
            child: Row(
              children: [
                Icon(icon),
                const SizedBox(width: 16.0),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NamidaText(
                        title,
                        style: const NText(.large, size: .s18),
                      ),
                      if (subtitle != null)
                        NamidaText(
                          '⤷ ${subtitle!}',
                          style: NText.small,
                        ),
                      ?subtitleWidget,
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          childRaw ??
              Container(
                padding: const EdgeInsets.all(4.0),
                child: child,
              ),
        ],
      ),
    );
  }
}
