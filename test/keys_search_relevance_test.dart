// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/base/tracks_search_wrapper.dart';

void main() {
  final albums = [
    (album: 'Pinkerton', albumArtist: 'Weezer'),
    (album: 'The Wall', albumArtist: 'Pink Floyd'),
    (album: 'Wish', albumArtist: 'The Cure'),
    (album: 'Animals', albumArtist: 'Pink Floyd'),
  ];

  final wrapper = KeysSearchWrapper.init(
    albums,
    title: (a) => a.album,
    subtitle: (a) => a.albumArtist,
    weights: (listensCounts: const [0, 0, 0, 0], tracksCounts: const [12, 26, 10, 5]),
    cleanup: true,
  );

  test('exact album artist counts as much as an exact album name', () {
    final byArtist = wrapper.filterRelevantFirst('Pink Floyd');
    final byName = wrapper.filterRelevantFirst('The Wall');
    expect(byArtist.bestScore, byName.bestScore);
  });

  test('relevant matches come first, the rest keep their order after them', () {
    final r = wrapper.filterRelevantFirst('Pink Floyd');
    expect(r.relevantCount, 2);
    expect(r.results.take(2), [albums[1], albums[3]]);
    expect(r.results.skip(2), [albums[0]]);
    expect(r.results.toSet(), wrapper.filter('Pink Floyd').toSet());
  });

  group('other names', () {
    final artists = [
      (name: 'Akari', aliases: const ['ASU', 'Asuka M']),
      (name: 'Asunder', aliases: null),
      (name: 'Yara', aliases: const <String>[]),
    ];
    final artistsWrapper = KeysSearchWrapper.init(
      artists,
      title: (artist) => artist.name,
      titleAliases: (artist) => artist.aliases,
      cleanup: true,
    );

    test('count as much as the main name', () {
      for (final (alias, name) in [('asu', 'akari'), ('asuka m', 'akari'), ('asuk', 'akar')]) {
        final byAlias = artistsWrapper.filterRelevantFirst(alias);
        final byName = artistsWrapper.filterRelevantFirst(name);
        expect(byAlias.results.first, artists[0], reason: alias);
        expect(byAlias.bestScore, byName.bestScore, reason: alias);
      }
    });

    test('only the best matching name counts', () {
      final sameNames = KeysSearchWrapper.init(
        const ['Asu'],
        title: (name) => name,
        titleAliases: (name) => const ['ASU', 'Asu M'],
        cleanup: true,
      );
      expect(sameNames.filterRelevantFirst('asu').bestScore, artistsWrapper.filterRelevantFirst('asu').bestScore);
    });
  });

  test('no matches', () {
    final r = wrapper.filterRelevantFirst('zzzz');
    expect(r.results, isEmpty);
    expect(r.relevantCount, 0);
    expect(r.bestScore, 0);
  });
}
