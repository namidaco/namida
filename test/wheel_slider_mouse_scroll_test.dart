// by claude
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:namida/core/constants.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

void main() {
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('namida_wheel_slider_test');
    AppDirs.USER_DATA = '${p.join(root.path, 'user_data')}${Platform.pathSeparator}';
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  const kWheelTop = 300.0;
  const kScrollDelta = Offset(0.0, 100.0);

  Future<({List<int> values, ScrollController page})> pumpPage(WidgetTester tester) async {
    final values = <int>[];
    final page = ScrollController();
    addTearDown(page.dispose);
    tester.view.physicalSize = const Size(400.0, 800.0);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final theme = AppThemes.inst.getAppTheme(const Color(0xFF3F51B5), true);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: NTheme(
          data: theme,
          child: Material(
            child: SingleChildScrollView(
              controller: page,
              child: Column(
                children: [
                  const SizedBox(height: kWheelTop),
                  NamidaWheelSlider(
                    width: 200.0,
                    max: 600,
                    initValue: 300,
                    onValueChanged: values.add,
                  ),
                  const SizedBox(height: 3000.0),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return (values: values, page: page);
  }

  Offset wheelCenter(WidgetTester tester) => tester.getCenter(find.byType(ListWheelScrollView));

  testWidgets('a page scroll that brings the wheel under a still mouse keeps scrolling the page', (tester) async {
    final (:values, :page) = await pumpPage(tester);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final wheelAfterOneScroll = wheelCenter(tester) - kScrollDelta;
    await tester.sendEventToBinding(mouse.hover(wheelAfterOneScroll));
    await tester.pump();

    await tester.sendEventToBinding(mouse.scroll(kScrollDelta));
    await tester.pumpAndSettle();
    expect(page.offset, 100.0);
    expect(wheelCenter(tester), offsetMoreOrLessEquals(wheelAfterOneScroll));

    await tester.sendEventToBinding(mouse.scroll(kScrollDelta));
    await tester.pumpAndSettle();
    expect(page.offset, 200.0);
    expect(values, isEmpty);
  });

  testWidgets('moving the mouse over the wheel lets it take the scroll', (tester) async {
    final (:values, :page) = await pumpPage(tester);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final center = wheelCenter(tester);
    await tester.sendEventToBinding(mouse.hover(center - const Offset(0.0, 100.0)));
    await tester.sendEventToBinding(mouse.hover(center));
    await tester.pump();

    await tester.sendEventToBinding(mouse.scroll(kScrollDelta));
    await tester.pumpAndSettle();
    expect(page.offset, 0.0);
    expect(values, isNotEmpty);
  });

  testWidgets('a still mouse that got passed through gets the wheel back once it moves', (tester) async {
    final (:values, :page) = await pumpPage(tester);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final wheelAfterOneScroll = wheelCenter(tester) - kScrollDelta;
    await tester.sendEventToBinding(mouse.hover(wheelAfterOneScroll));
    await tester.sendEventToBinding(mouse.scroll(kScrollDelta));
    await tester.pumpAndSettle();
    expect(values, isEmpty);

    await tester.sendEventToBinding(mouse.hover(wheelAfterOneScroll + const Offset(4.0, 0.0)));
    await tester.pump();
    await tester.sendEventToBinding(mouse.scroll(kScrollDelta));
    await tester.pumpAndSettle();
    expect(page.offset, 100.0);
    expect(values, isNotEmpty);
  });

  testWidgets('touch drags still turn the wheel', (tester) async {
    final (:values, :page) = await pumpPage(tester);
    await tester.dragFrom(wheelCenter(tester), const Offset(-80.0, 0.0));
    await tester.pumpAndSettle();
    expect(page.offset, 0.0);
    expect(values, isNotEmpty);
  });
}
