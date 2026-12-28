import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/core/themes.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const color = Color(0xFF0000FF);
  const ja = Locale('ja', 'JP');
  const zhCN = Locale('zh', 'CN');
  const zhHans = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN');
  const zhHant = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW');
  const ko = Locale('ko', 'KR');
  const en = Locale('en', 'US');
  const de = Locale('de', 'DE');

  tearDown(binding.platformDispatcher.clearLocalesTestValue);

  Locale? resolve(Locale uiLocale, List<Locale> systemLocales) {
    binding.platformDispatcher.localesTestValue = systemLocales;
    AppThemes.inst.refreshCJKTextLocale(uiLocale);
    return AppThemes.inst.cjkTextLocale;
  }

  test('resolution matrix', () {
    final cases = <(Locale, List<Locale>, Locale?)>[
      (en, [en], null),
      (en, [en, de], null),
      (en, [en, ja], ja),
      (en, [ja, en], ja),
      (en, [en, zhHans, ja], zhHans),
      (en, [en, ja, zhHans], ja),
      (en, [en, zhHant], zhHant),
      (en, [en, ko, ja], ko),
      (de, [de, ja], ja),
      (ja, [en, zhHans], ja),
      (zhCN, [en, ja], zhCN),
      (zhCN, [en, zhHant], zhCN),
      (ko, [ja], ko),
    ];
    for (final (uiLocale, systemLocales, expected) in cases) {
      final resolved = resolve(uiLocale, systemLocales);
      expect(resolved, expected, reason: 'ui: $uiLocale, system: $systemLocales');
    }
  });

  test('every theme text style gets the locale, both brightnesses, and switches back', () {
    resolve(en, [en, ja]);
    for (final light in [true, false]) {
      final textTheme = AppThemes.inst.getAppTheme(color, light).textTheme;
      expect(textTheme.bodyMedium?.locale, ja);
      expect(textTheme.displayLarge?.locale, ja);
      expect(textTheme.displayMedium?.locale, ja);
      expect(textTheme.displaySmall?.locale, ja);
    }

    resolve(zhCN, [en, ja]);
    final cjkUiTextTheme = AppThemes.inst.getAppTheme(color, true).textTheme;
    expect(cjkUiTextTheme.bodyMedium?.locale, zhCN);

    resolve(en, [en]);
    final noCjkTextTheme = AppThemes.inst.getAppTheme(color, true).textTheme;
    expect(noCjkTextTheme.bodyMedium?.locale, null);

    resolve(en, [en, zhHant]);
    final zhHantTextTheme = AppThemes.inst.getAppTheme(color, false).textTheme;
    expect(zhHantTextTheme.displayMedium?.locale, zhHant);
  });

  testWidgets('Text inside the app gets the locale through DefaultTextStyle and textTheme', (tester) async {
    resolve(en, [en, ja]);
    final theme = AppThemes.inst.getAppTheme(color, true);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        theme: theme,
        home: Material(
          child: Builder(
            builder: (context) => Column(
              children: [
                const Text('直骨'),
                Text(
                  '今',
                  style: Theme.of(context).textTheme.displayMedium?.copyWith(fontSize: 20.0),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final plain = tester.renderObject<RenderParagraph>(find.text('直骨'));
    final styled = tester.renderObject<RenderParagraph>(find.text('今'));
    expect(plain.text.style?.locale, ja);
    expect(styled.text.style?.locale, ja);
    expect(plain.locale?.languageCode, 'en');
  });
}
