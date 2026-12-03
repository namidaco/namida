import 'package:flutter/material.dart';

import 'package:namida/core/ntheme.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/youtube/widgets/yt_shimmer.dart';

class SmallYTActionButton extends StatelessWidget {
  final String? title;
  final IconData? icon;
  final void Function()? onPressed;
  final void Function()? onLongPress;
  final Widget? iconWidget;
  final Widget? smallIconWidget;
  final Widget? titleWidget;
  final double? width;

  const SmallYTActionButton({
    super.key,
    required this.title,
    this.icon,
    this.onPressed,
    this.onLongPress,
    this.iconWidget,
    this.smallIconWidget,
    this.titleWidget,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final titleWidget = this.titleWidget;
    return SizedBox(
      width: width,
      child: NamidaInkWell(
        onTap: onPressed,
        onLongPress: onLongPress,
        enableSecondaryTap: true,
        borderRadius: 12.0,
        child: NamidaMouseRegion(
          enabled: onPressed != null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 2.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child:
                      iconWidget ??
                      smallIconWidget ??
                      Icon(
                        icon,
                        size: 25.0,
                      ),
                ),
                const SizedBox(height: 6.0),
                title == null
                    ? const _TitleLineBox(
                        child: NamidaDummyContainer(
                          width: 24.0,
                          height: 8.0,
                          borderRadius: 4.0,
                          shimmerEnabled: true,
                          child: null,
                        ),
                      )
                    : CustomAnimatedSwitcher(
                        duration: Duration(milliseconds: titleWidget == null ? 600 : 100),
                        child: titleWidget != null
                            ? _TitleLineBox(child: titleWidget)
                            : NamidaText(
                                title,
                                style: NText.small,
                                softWrap: false,
                                overflow: TextOverflow.fade,
                              ),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleLineBox extends StatelessWidget {
  final Widget child;

  const _TitleLineBox({required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        const NamidaText('', style: NText.small),
        child,
      ],
    );
  }
}
