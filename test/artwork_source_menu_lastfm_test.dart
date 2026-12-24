// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/artwork_source_menu.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

void main() {
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('namida_artwork_source_menu_lastfm_test');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    settings.autoColor.save(false);
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  Future<void> openMenu(WidgetTester tester, {required NetworkArtworkInfo? info}) async {
    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: Material(
            child: NamidaNavigatorWidget(
              navKey: NamidaNavigator.inst.navKey,
              onGenerateInitialRoutes: (_, _) => [
                MaterialPageRoute(
                  builder: (_) => ArtworkSourceMenu(
                    onArtworkObtained: (_) {},
                    onRemove: () {},
                    canRemove: () => false,
                    canCrop: () => false,
                    getArtworkBytes: () async => null,
                    getSearchQuery: () => '',
                    getNetworkArtworkInfo: () => info,
                    childBuilder: (openMenu) => TextButton(onPressed: openMenu, child: const Text('edit')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await tester.pumpAndSettle();
  }

  testWidgets('last.fm link and images show for known tags', (tester) async {
    final info = NetworkArtworkInfo.ofTagTexts(albumArtist: '', artist: 'Mili', album: 'Miracle Milk', title: '');
    await openMenu(tester, info: info);
    expect(find.text('Open: Last.fm'), findsOneWidget);
    expect(find.text('Last.fm'), findsOneWidget);
  });

  testWidgets('no last.fm without an artist', (tester) async {
    final info = NetworkArtworkInfo.ofTagTexts(albumArtist: '', artist: '', album: 'Miracle Milk', title: '');
    await openMenu(tester, info: info);
    expect(find.text('Search: Google'), findsOneWidget);
    expect(find.textContaining('Last.fm'), findsNothing);
  });
}
