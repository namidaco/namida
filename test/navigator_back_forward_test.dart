// by claude
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:namida/class/lang.dart';
import 'package:namida/class/route.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/platform/shortcuts_manager/shortcuts_manager.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

void main() {
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('namida_navigator_back_forward_test');
    AppDirs.USER_DATA = '${p.join(root.path, 'user_data')}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    settings.autoColor.save(false);
    settings.extra.autoLibraryTab.save(true);
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  final navigator = NamidaNavigator.inst;

  List<String?> stack() => navigator.currentWidgetStack.value.map((e) => e.name).toList();

  Future<void> pumpApp(WidgetTester tester) async {
    navigator.currentWidgetStack.value.clear();
    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: Material(
            child: NamidaPopScope(
              onWillPop: () async {
                await navigator.popPage(fromMainPage: true, canReopen: true); // -- the player layer needs an audio handler
                return false;
              },
              child: NamidaNavigatorWidget(
                navKey: navigator.navKey,
                onGenerateInitialRoutes: (_, _) => [MaterialPageRoute(builder: (_) => const SizedBox())],
              ),
            ),
          ),
        ),
      ),
    );
    navigator.navigateOffAll(const _TestPage('tab'));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String name) async {
    navigator.navigateTo(_TestPage(name));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    navigator.back();
    await tester.pumpAndSettle();
  }

  Future<void> forward(WidgetTester tester) async {
    navigator.forward();
    await tester.pumpAndSettle();
  }

  testWidgets('forward reopens closed pages in order', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    await open(tester, 'b');
    expect(stack(), ['tab', 'a', 'b']);

    await back(tester);
    await back(tester);
    expect(stack(), ['tab']);
    expect(find.text('tab'), findsOneWidget);

    await forward(tester);
    expect(stack(), ['tab', 'a']);
    await forward(tester);
    expect(stack(), ['tab', 'a', 'b']);
    expect(find.text('b'), findsOneWidget);

    await forward(tester);
    expect(stack(), ['tab', 'a', 'b']);

    await back(tester);
    await forward(tester);
    expect(stack(), ['tab', 'a', 'b']);
  });

  testWidgets('back and forward pressed faster than the animations', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    await open(tester, 'b');
    for (int i = 0; i < 2; i++) {
      navigator.back();
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(stack(), ['tab']);
    for (int i = 0; i < 2; i++) {
      navigator.forward();
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(stack(), ['tab', 'a', 'b']);
    expect(find.text('b'), findsOneWidget);
    expect(tester.takeException(), null);
  });

  testWidgets('opening a page drops what was closed', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    await back(tester);
    await open(tester, 'c');
    await forward(tester);
    expect(stack(), ['tab', 'c']);

    await back(tester);
    await forward(tester);
    expect(stack(), ['tab', 'c']);
  });

  testWidgets('switching tabs drops what was closed', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    await back(tester);
    navigator.navigateOffAll(const _TestPage('tab2'));
    await tester.pumpAndSettle();
    await forward(tester);
    expect(stack(), ['tab2']);
  });

  testWidgets('pages closed by the app are never reopened', (tester) async {
    await pumpApp(tester);
    await open(tester, 'playlist');
    await open(tester, 'album');
    await back(tester);
    navigator.popPage(fromMainPage: true);
    await tester.pumpAndSettle();
    expect(stack(), ['tab']);
    await forward(tester);
    expect(stack(), ['tab']);
  });

  testWidgets('back closes a root page and not the one behind it', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    navigator.navigateToRoot(const _TestPage('fullscreen lyrics'));
    await tester.pumpAndSettle();
    expect(navigator.rootNavHasOpenedPages, true);

    await back(tester);
    expect(navigator.rootNavHasOpenedPages, false);
    expect(stack(), ['tab', 'a']);
    await back(tester);
    expect(stack(), ['tab']);
  });

  testWidgets('back on a root page runs its own pop handler', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    int handledPops = 0;
    navigator.navigateToRoot(
      NamidaPopScope(
        onWillPop: () async {
          handledPops++;
          return false;
        },
        child: const _TestPage('file browser'),
      ),
    );
    await tester.pumpAndSettle();
    await back(tester);
    expect(handledPops, 1);
    expect(navigator.rootNavHasOpenedPages, true);
    expect(stack(), ['tab', 'a']);
    navigator.popRoot();
    await tester.pumpAndSettle();
  });

  testWidgets('back closes dialogs and sheets one by one, forward waits for them', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    await open(tester, 'b');
    await back(tester);

    navigator.navigateDialog(dialog: const Text('dialog'));
    await tester.pumpAndSettle();
    navigator.showSheet(builder: (context, bottomPadding, maxWidth, maxHeight) => const Text('sheet'));
    await tester.pumpAndSettle();
    expect(navigator.openedSheetsCount, 1);
    expect(navigator.openedDialogsCount, 1);

    await forward(tester);
    expect(stack(), ['tab', 'a']);

    await back(tester);
    expect(navigator.openedSheetsCount, 0);
    expect(navigator.openedDialogsCount, 1);
    await back(tester);
    expect(navigator.openedDialogsCount, 0);
    expect(stack(), ['tab', 'a']);

    await forward(tester);
    expect(stack(), ['tab', 'a', 'b']);
  });

  testWidgets('back closes nested menus one by one', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    final context = navigator.navKey.currentContext!;
    for (final name in const ['menu', 'submenu']) {
      NamidaPopupWrapper(
        openOnTap: false,
        openOnLongPress: false,
        children: () => [Text(name)],
        child: const SizedBox(),
      ).showPopupMenu(context);
      await tester.pumpAndSettle();
    }
    expect(navigator.openedMenusCount, 2);
    expect(find.text('submenu'), findsOneWidget);

    await back(tester);
    expect(navigator.openedMenusCount, 1);
    expect(find.text('submenu'), findsNothing);
    expect(find.text('menu'), findsOneWidget);

    await back(tester);
    expect(navigator.openedMenusCount, 0);
    expect(find.text('menu'), findsNothing);
    expect(stack(), ['tab', 'a']);
  });

  testWidgets('mouse buttons', (tester) async {
    await pumpApp(tester);
    await open(tester, 'a');
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final manager = ShortcutsManager.platform()!;
    debugDefaultTargetPlatformOverride = null;
    for (final buttons in const [kPrimaryMouseButton, kSecondaryMouseButton, kMiddleMouseButton, kPrimaryMouseButton | kBackMouseButton]) {
      expect(manager.tryConsumeMouseButtons(buttons), false);
    }
    await tester.pumpAndSettle();
    expect(stack(), ['tab', 'a']);

    expect(manager.tryConsumeMouseButtons(kBackMouseButton), true);
    await tester.pumpAndSettle();
    expect(stack(), ['tab']);

    expect(manager.tryConsumeMouseButtons(kForwardMouseButton), true);
    await tester.pumpAndSettle();
    expect(stack(), ['tab', 'a']);
  }, skip: !isDesktop);
}

class _TestPage extends StatelessWidget with NamidaRouteWidget {
  @override
  final String name;

  const _TestPage(this.name);

  @override
  RouteType get route => RouteType.UNKNOWN;

  @override
  Widget build(BuildContext context) => Text(name);
}
