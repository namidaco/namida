import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

void main() {
  const icon = Broken.musicnote;
  const iconSize = 22.0;
  const cardKey = ValueKey('card');

  Future<void> pumpCard(WidgetTester tester, {double? width, EdgeInsets? padding, bool showTitle = false}) async {
    final theme = AppThemes.inst.getAppTheme(null, true);
    final card = NamidaToggleCard(
      key: cardKey,
      icon: icon,
      title: 'Key',
      showTitle: showTitle,
      active: true,
      onTap: () {},
      padding: padding,
      iconSize: iconSize,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: NTheme(
          data: theme,
          child: Center(
            child: width == null
                ? card
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: width,
                        child: card,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  void expectIconCentered(WidgetTester tester, {required double maxSize}) {
    final cardRect = tester.getRect(find.byKey(cardKey));
    final iconRect = tester.getRect(find.byIcon(icon));
    expect(iconRect.width, moreOrLessEquals(iconRect.height), reason: 'icon box squeezed, glyph draws off center');
    expect(iconRect.width, lessThanOrEqualTo(maxSize + 0.01));
    expect(iconRect.center.dx, moreOrLessEquals(cardRect.center.dx));
  }

  const paddings = [null, EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0)];

  testWidgets('icon only card keeps the icon centered at any width', (tester) async {
    for (final padding in paddings) {
      for (final width in [12.0, 16.0, 30.0, 44.0, 50.0, 120.0]) {
        if (padding != null && width <= padding.horizontal) continue;
        await pumpCard(tester, width: width, padding: padding);
        expectIconCentered(tester, maxSize: iconSize);
      }
    }
  });

  testWidgets('titled card keeps the icon centered at any width', (tester) async {
    for (final width in [12.0, 16.0, 44.0, 120.0]) {
      await pumpCard(tester, width: width, showTitle: true);
      expectIconCentered(tester, maxSize: iconSize);
    }
  });

  testWidgets('roomy card keeps its full icon size and its own size', (tester) async {
    await pumpCard(tester, width: 120.0);
    expect(tester.getSize(find.byIcon(icon)), const Size(iconSize, iconSize));
    expect(tester.getSize(find.byKey(cardKey)).height, iconSize + 20.0);

    await pumpCard(tester);
    expect(tester.getSize(find.byKey(cardKey)), const Size(iconSize + 8.0, iconSize + 20.0));
  });
}
