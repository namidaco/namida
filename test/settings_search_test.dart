// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/settings_search_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/translations/language.dart';

void main() {
  final search = SettingsSearchController.inst;
  late Directory root;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_settings_search');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    search.onSearchTap(isOpen: true);
  });

  tearDownAll(() {
    search.closeSearch();
    try {
      root.deleteSync(recursive: true);
    } on PathAccessException {
      // -- settings writes can still hold the files
    }
  });

  Iterable<SettingSearchResultItem> find(String query) {
    search.onSearchChanged(query);
    return search.searchResults.value.values.expand((results) => results);
  }

  Iterable<String> findTitles(String query) => find(query).map((e) => [...e.parentTitles, e.titles[0]].join(' > '));

  test('words can be split between the group and the option, in any order', () {
    final lyricsStyle = '${lang.lyrics} > ${lang.style}';
    expect(findTitles('lyrics color'), contains(lyricsStyle));
    expect(findTitles('style lyrics'), contains(lyricsStyle));
    expect(findTitles(' Lyrics  COLOR '), contains(lyricsStyle));
    expect(findTitles('crossfade smart'), ['${lang.enableCrossfadeEffect} > ${lang.style}']);
    expect(findTitles('lyrics smart'), isEmpty);
  });

  test('word matches show after the direct ones', () {
    final group = lang.enableFadeEffectOnPlayPause;
    expect(findTitles('play fade'), ['$group > ${lang.playFadeDuration}', group]);
  });

  test('a group name does not list everything inside it', () {
    final group = lang.trackTileCustomization;
    final results = find(group);
    expect(results.map((e) => e.titles[0]), contains(group));
    expect(results.where((e) => e.parentTitles.contains(group)), isEmpty);
  });

  test('shows the alias that matched', () {
    final result = find('lyrics color').singleWhere((e) => e.titles[0] == lang.style);
    expect(result.titles[result.matchedTitleIndex], lang.color);
  });
}
