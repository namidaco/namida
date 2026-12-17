// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/controller/text_suggestions_provider.dart';

void main() {
  const library = TextSuggestionsValues(['Mili', 'Milk', 'Other'], ['mili', 'milk', 'other']);
  final values = library.withItemValues(['World Execute Me', 'mili', 'world.execute(me)', 'World Execute Me']);

  List<String> resultsOf(String query, {required bool filterItemValues, Set<String>? excludeLowercased}) {
    final indices = TextSuggestionsMatcher.filter(
      values: values,
      query: query,
      excludeLowercased: excludeLowercased,
      filterItemValues: filterItemValues,
    );
    return indices.map(values.valueAt).toList();
  }

  test('item values come first, deduped against themselves & the library', () {
    expect(resultsOf('', filterItemValues: true), ['World Execute Me', 'mili', 'world.execute(me)', 'Milk', 'Other']);
    expect(identical(values.values, library.values), isTrue);
    expect(identical(values.lowercased, library.lowercased), isTrue);
  });

  test('item values ignore the untyped field text, except the value it already holds', () {
    expect(resultsOf('mili', filterItemValues: false), ['World Execute Me', 'world.execute(me)']);
    expect(resultsOf('mil', filterItemValues: false), ['World Execute Me', 'mili', 'world.execute(me)', 'Milk']);
    expect(resultsOf('Some Real Tag', filterItemValues: false), ['World Execute Me', 'mili', 'world.execute(me)']);
    expect(resultsOf('', filterItemValues: false), resultsOf('', filterItemValues: true));
  });

  test('typed text filters item values like the rest', () {
    expect(resultsOf('mil', filterItemValues: true), ['mili', 'Milk']);
    expect(resultsOf('exec', filterItemValues: true), ['World Execute Me', 'world.execute(me)']);
  });

  test('values already in a multi value field stay out', () {
    expect(resultsOf('', filterItemValues: false, excludeLowercased: {'world execute me'}), ['mili', 'world.execute(me)', 'Milk', 'Other']);
  });

  test('labels & search texts stay aligned', () {
    const labeled = TextSuggestionsValues(['eng', 'jpn'], ['eng', 'jpn'], labels: ['English', 'Japanese'], searchTexts: ['english en', 'japanese ja']);
    final merged = labeled.withItemValues(['jpn', 'x']);
    final indices = TextSuggestionsMatcher.filter(values: merged, query: '');
    expect(indices.map(merged.valueAt), ['jpn', 'x', 'eng']);
    expect(indices.map(merged.labelAt), ['jpn', 'x', 'English']);
    expect(TextSuggestionsMatcher.filter(values: merged, query: 'english').map(merged.valueAt), ['eng']);
  });

  test('stop at the limit and resume for later queries', () {
    int generated = 0;
    Iterable<String> runs() sync* {
      for (int i = 0; i < 200; i++) {
        generated++;
        yield 'item $i';
      }
    }

    final merged = TextSuggestionsValues.empty.withItemValues(runs());
    expect(generated, 0);
    for (int i = 0; i < 2; i++) {
      expect(TextSuggestionsMatcher.filter(values: merged, query: '', limit: 2).map(merged.valueAt), ['item 0', 'item 1']);
      expect(generated, 2);
    }
    expect(TextSuggestionsMatcher.filter(values: merged, query: '199').map(merged.valueAt), ['item 199']);
  });
}
