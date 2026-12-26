// by claude
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/memory_groups.dart';
import 'package:namida/class/memory_map.dart';

void main() {
  /// every session plays one mix in a random order, the items of a mix are never played with the ones of another.
  List<List<int>> listensOfMixes(List<int> mixesSizes, {required int sessions, int alwaysPlayed = 0, int year = 2022}) {
    final random = math.Random(7);
    final itemsListens = List.generate(alwaysPlayed + mixesSizes.fold<int>(0, (a, b) => a + b), (_) => <int>[]);
    int time = DateTime(year, 1, 1, 8).millisecondsSinceEpoch;
    for (int session = 0; session < sessions; session++) {
      final mix = session % mixesSizes.length;
      final firstItem = alwaysPlayed + mixesSizes.take(mix).fold<int>(0, (a, b) => a + b);
      final items = [
        for (int i = 0; i < mixesSizes[mix]; i++) firstItem + i,
        for (int i = 0; i < alwaysPlayed; i++) i,
      ]..shuffle(random);
      for (final item in items) {
        itemsListens[item].add(time);
        time += const Duration(minutes: 3).inMilliseconds;
      }
      time += const Duration(hours: 13).inMilliseconds;
    }
    return itemsListens;
  }

  MemoryGroups groupsOf(List<List<int>> itemsListens, {double aspectRatio = 1.0, int? year}) {
    return MemoryGroups.of((packedListens: MemoryMap.packListens(itemsListens), aspectRatio: aspectRatio, year: year));
  }

  Set<Set<int>> itemsOfGroups(MemoryGroups groups) => groups.groups.map((e) => e.songs.map((song) => groups.items[song]).toSet()).toSet();

  test('nothing to group', () {
    expect(groupsOf(const []).groups, isEmpty);
    expect(groupsOf(const [[]]).groups, isEmpty);
    final playedOnce = List.generate(40, (i) => [DateTime(2022, 1, 1, 8, i).millisecondsSinceEpoch]);
    expect(groupsOf(playedOnce).groups, isEmpty);
  });

  test('mixes that are played apart become their own groups', () {
    final groups = groupsOf(listensOfMixes([12, 9, 7], sessions: 45));
    expect(itemsOfGroups(groups), {
      {for (int i = 0; i < 12; i++) i},
      {for (int i = 12; i < 21; i++) i},
      {for (int i = 21; i < 28; i++) i},
    });
    expect(groups.groups.map((e) => e.songs.length), [12, 9, 7]);
    expect(groups.groupsLinks, isEmpty);
  });

  test('a song played with everything does not merge the groups', () {
    final groups = groupsOf(listensOfMixes([12, 9, 7], sessions: 45, alwaysPlayed: 1));
    expect(groups.groups.length, 3);
    expect(groups.items[0], 0);
    expect(groups.groupsLinks, isNotEmpty);
  });

  test('listens of one day are not enough to relate songs', () {
    final start = DateTime(2022, 1, 1, 8).millisecondsSinceEpoch;
    final sameDay = List.generate(5, (item) => List.generate(12, (i) => start + (i * 5 + item) * 60000));
    expect(groupsOf(sameDay).groups, isEmpty);
  });

  test('links are strongest first, and go both ways', () {
    final groups = groupsOf(listensOfMixes([14, 11], sessions: 40, alwaysPlayed: 1));
    final links = groups.links;
    for (int song = 0; song < groups.items.length; song++) {
      final weights = links.weights.sublist(links.offsets[song], links.offsets[song + 1]);
      expect(weights, orderedEquals([...weights]..sort((a, b) => b.compareTo(a))));
      for (final linkedSong in links.songsOf(song)) {
        expect(linkedSong, isNot(song));
        expect(links.songsOf(linkedSong), contains(song));
      }
    }
  });

  test('a year only has the listens of that year', () {
    final before = listensOfMixes([14, 11], sessions: 40, year: 2021);
    final after = listensOfMixes([12, 9, 4], sessions: 45, year: 2022);
    final itemsListens = List.generate(25, (i) => [...before[i], ...after[i]]);
    void expectGroupsInside(MemoryGroups groups, List<int> mixesEnds, int listens) {
      int mixOf(int item) => mixesEnds.indexWhere((end) => item < end);
      expect(groups.items.toSet(), {for (int i = 0; i < 25; i++) i});
      expect(groups.listens, everyElement(listens));
      for (final items in itemsOfGroups(groups)) {
        expect(items.map(mixOf).toSet(), hasLength(1));
      }
    }

    expectGroupsInside(groupsOf(itemsListens, year: 2021), [14, 25], 20);
    expectGroupsInside(groupsOf(itemsListens, year: 2022), [12, 21, 25], 15);
    expect(groupsOf(itemsListens, year: 2020).groups, isEmpty);
  });

  test('groups spread to fit the screen', () {
    final itemsListens = listensOfMixes([30, 28, 26, 24, 22, 20, 18, 16, 14, 12, 10, 8], sessions: 160, alwaysPlayed: 2);
    final tall = groupsOf(itemsListens, aspectRatio: 0.6);
    final wide = groupsOf(itemsListens, aspectRatio: 1.6);
    expect(tall.width, lessThan(tall.height));
    expect(wide.width, greaterThan(wide.height));
    expect(itemsOfGroups(tall), itemsOfGroups(wide));
  });

  test('songs stay inside their group, and nothing overlaps', () {
    final groups = groupsOf(listensOfMixes([60, 41, 23, 17, 9, 5, 4, 3], sessions: 160, alwaysPlayed: 2));
    double distanceOf(double x1, double y1, double x2, double y2) => math.sqrt(math.pow(x1 - x2, 2) + math.pow(y1 - y2, 2));
    for (int g = 0; g < groups.groups.length; g++) {
      final group = groups.groups[g];
      expect(group.x - group.radius, greaterThanOrEqualTo(0.0));
      expect(group.y + group.radius, lessThanOrEqualTo(groups.height));
      for (int other = 0; other < g; other++) {
        final otherGroup = groups.groups[other];
        expect(distanceOf(group.x, group.y, otherGroup.x, otherGroup.y), greaterThan(group.radius + otherGroup.radius));
      }
      for (final song in group.songs) {
        expect(groups.groupOf[song], g);
        expect(distanceOf(groups.xs[song], groups.ys[song], group.x, group.y) + groups.radii[song], lessThanOrEqualTo(group.radius));
        for (final otherSong in group.songs) {
          if (otherSong >= song) continue;
          final distance = distanceOf(groups.xs[song], groups.ys[song], groups.xs[otherSong], groups.ys[otherSong]);
          expect(distance, greaterThan(groups.radii[song] + groups.radii[otherSong]));
        }
      }
    }
  });
}
