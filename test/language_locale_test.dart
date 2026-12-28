import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/core/translations/arb/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('locale gets the country, code stays the same', () {
    final cases = <(String, Locale)>[
      ('zh', const Locale('zh', 'CN')),
      ('zh_TW', const Locale('zh', 'TW')),
      ('ja', const Locale('ja', 'JP')),
      ('es_CO', const Locale('es', 'CO')),
      ('eo', const Locale('eo')),
    ];
    for (final (code, expectedLocale) in cases) {
      final language = NamidaLanguage.fromJson({'code': code});
      expect(language.locale, expectedLocale);
      expect(language.toJson(), {'code': code});
    }
  });

  test('country changes no translation, label or date format, for every shipped language', () async {
    const delegate = GlobalMaterialLocalizations.delegate;
    final date = DateTime(2026, 3, 9);
    List<Object> describe(MaterialLocalizations l) => [
      l.runtimeType,
      l.firstDayOfWeekIndex,
      l.formatFullDate(date),
      l.formatCompactDate(date),
      l.formatMediumDate(date),
      l.formatMonthYear(date),
      l.formatDecimal(1234567),
    ];

    for (final shippedLocale in AppLocalizations.supportedLocales) {
      final locale = NamidaLanguage.fromLocale(shippedLocale).locale;
      expect(lookupAppLocalizations(locale).runtimeType, lookupAppLocalizations(shippedLocale).runtimeType);
      if (!delegate.isSupported(locale)) continue;
      expect(describe(await delegate.load(locale)), describe(await delegate.load(shippedLocale)), reason: '$locale');
    }
  });
}
