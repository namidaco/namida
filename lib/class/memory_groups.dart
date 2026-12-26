// by claude
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:namida/class/memory_map.dart';

/// songs that are usually played together, each group drawn as an island.
class MemoryGroups {
  /// position of each song in the listens the groups were made of, most played first.
  final Int32List items;
  final Int32List listens;
  final Int32List groupOf;
  final Float64List xs;
  final Float64List ys;
  final Float64List radii;

  /// biggest first.
  final List<MemoryGroup> groups;
  final List<MemoryGroupsLink> groupsLinks;
  final SongsLinks links;
  final double width;
  final double height;

  const MemoryGroups._({
    required this.items,
    required this.listens,
    required this.groupOf,
    required this.xs,
    required this.ys,
    required this.radii,
    required this.groups,
    required this.groupsLinks,
    required this.links,
    required this.width,
    required this.height,
  });

  static const _kMinListensSteps = [10, 5, 3];
  static const _kPreferredMinSongs = 300;
  static const _kMaxSongs = 1500;
  static const _kMinGroupSongs = 3;

  static const kLabelExtent = 16.0;
  static const _kMinRadius = 17.0;
  static const _kMaxExtraRadius = 30.0;
  static const _kSongsSpacing = 3.0;
  static const _kGroupPadding = 12.0;
  static const _kGroupsSpacing = 34.0;
  static const _kWorldPadding = 60.0;
  static const _kLinksPerGroup = 2;

  /// needs the most played item first, and the listens of each item sorted from the oldest.
  static MemoryGroups of(MemoryGroupsParams params) {
    final sequence = _ListensSequence.of(params.packedListens, params.year);
    final songs = _pickSongs(sequence.itemsListens);
    final allLinks = _SongsScorer(sequence, songs).computeStrongestLinks();
    final communities = _Communities.of(songs.length, allLinks);

    final communitiesSizes = Int32List(songs.length);
    for (final community in communities) {
      communitiesSizes[community]++;
    }
    final keptSongs = <int>[];
    for (int i = 0; i < songs.length; i++) {
      if (communitiesSizes[communities[i]] >= _kMinGroupSongs) keptSongs.add(i);
    }

    final groupsSongs = <int, List<int>>{};
    final newPositions = Int32List(songs.length)..fillRange(0, songs.length, -1);
    for (int i = 0; i < keptSongs.length; i++) {
      final song = keptSongs[i];
      newPositions[song] = i;
      (groupsSongs[communities[song]] ??= []).add(i);
    }
    final sortedGroupsSongs = groupsSongs.values.toList()..sort((a, b) => a.length != b.length ? b.length.compareTo(a.length) : a[0].compareTo(b[0]));

    final songsCount = keptSongs.length;
    final items = Int32List(songsCount);
    final listens = Int32List(songsCount);
    final radii = Float64List(songsCount);
    for (int i = 0; i < songsCount; i++) {
      final item = songs[keptSongs[i]];
      items[i] = item;
      listens[i] = sequence.itemsListens[item];
      radii[i] = _kMinRadius + _kMaxExtraRadius * math.pow(listens[i] / listens[0], 0.4);
    }
    final groupOf = Int32List(songsCount);
    for (int g = 0; g < sortedGroupsSongs.length; g++) {
      for (final song in sortedGroupsSongs[g]) {
        groupOf[song] = g;
      }
    }
    final links = SongsLinks._of(songsCount, [
      for (final link in allLinks)
        if (newPositions[link.a] != -1 && newPositions[link.b] != -1) (a: newPositions[link.a], b: newPositions[link.b], weight: link.weight),
    ]);
    return _layOut(items, listens, groupOf, radii, sortedGroupsSongs, links, params.aspectRatio);
  }

  static List<int> _pickSongs(Int32List itemsListens) {
    List<int> songs = const [];
    for (final minListens in _kMinListensSteps) {
      songs = [
        for (int i = 0; i < itemsListens.length; i++)
          if (itemsListens[i] >= minListens) i,
      ];
      if (songs.length >= _kPreferredMinSongs) break;
    }
    songs.sort((a, b) => itemsListens[a] != itemsListens[b] ? itemsListens[b].compareTo(itemsListens[a]) : a.compareTo(b));
    if (songs.length > _kMaxSongs) songs.length = _kMaxSongs;
    return songs;
  }

  static MemoryGroups _layOut(
    Int32List items,
    Int32List listens,
    Int32List groupOf,
    Float64List radii,
    List<List<int>> groupsSongs,
    SongsLinks links,
    double aspectRatio,
  ) {
    final songsCount = items.length;
    final xs = Float64List(songsCount);
    final ys = Float64List(songsCount);
    final groupsRadii = Float64List(groupsSongs.length);
    for (int g = 0; g < groupsSongs.length; g++) {
      final songs = groupsSongs[g];
      final circles = songs.map((song) => _Circle(radii[song] + kLabelExtent / 2 + _kSongsSpacing)).toList();
      groupsRadii[g] = _CirclesPacker(circles).pack() + _kGroupPadding;
      for (int i = 0; i < songs.length; i++) {
        xs[songs[i]] = circles[i].x;
        ys[songs[i]] = circles[i].y - kLabelExtent / 2;
      }
    }

    final groupsWeights = _groupsWeights(groupsSongs.length, groupOf, links);
    final centers = _placeGroups(groupsRadii, groupsWeights, aspectRatio);
    double minX = double.infinity, minY = double.infinity, maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (int g = 0; g < groupsRadii.length; g++) {
      final radius = groupsRadii[g];
      minX = math.min(minX, centers.xs[g] - radius);
      minY = math.min(minY, centers.ys[g] - radius);
      maxX = math.max(maxX, centers.xs[g] + radius);
      maxY = math.max(maxY, centers.ys[g] + radius);
    }
    final hasGroups = groupsSongs.isNotEmpty;
    final offsetX = hasGroups ? _kWorldPadding - minX : 0.0;
    final offsetY = hasGroups ? _kWorldPadding - minY : 0.0;
    final groups = <MemoryGroup>[];
    for (int g = 0; g < groupsSongs.length; g++) {
      final centerX = centers.xs[g] + offsetX;
      final centerY = centers.ys[g] + offsetY;
      for (final song in groupsSongs[g]) {
        xs[song] += centerX;
        ys[song] += centerY;
      }
      groups.add(MemoryGroup._(x: centerX, y: centerY, radius: groupsRadii[g], songs: groupsSongs[g]));
    }
    final groupsCount = groups.length;
    return MemoryGroups._(
      items: items,
      listens: listens,
      groupOf: groupOf,
      xs: xs,
      ys: ys,
      radii: radii,
      groups: groups,
      groupsLinks: _strongestGroupsLinks(groupsCount, groupsWeights),
      links: links,
      width: hasGroups ? maxX - minX + _kWorldPadding * 2 : 0.0,
      height: hasGroups ? maxY - minY + _kWorldPadding * 2 : 0.0,
    );
  }

  static List<MemoryGroupsLink> _strongestGroupsLinks(int groupsCount, Float64List weights) {
    final strongestLinks = <MemoryGroupsLink>{};
    for (int group = 0; group < groupsCount; group++) {
      final groupLinks = <MemoryGroupsLink>[
        for (int other = 0; other < groupsCount; other++)
          if (weights[group * groupsCount + other] > 0.0) (a: math.min(group, other), b: math.max(group, other), weight: weights[group * groupsCount + other]),
      ];
      groupLinks.sort((x, y) => y.weight.compareTo(x.weight));
      strongestLinks.addAll(groupLinks.take(_kLinksPerGroup));
    }
    return strongestLinks.toList();
  }

  /// 0 to 1, how often two groups are played near each other.
  static Float64List _groupsWeights(int groupsCount, Int32List groupOf, SongsLinks links) {
    final weights = Float64List(groupsCount * groupsCount);
    double maxWeight = 0.0;
    for (int song = 0; song < groupOf.length; song++) {
      final group = groupOf[song];
      for (int i = links.offsets[song]; i < links.offsets[song + 1]; i++) {
        final otherGroup = groupOf[links.songs[i]];
        if (otherGroup == group) continue;
        final weight = weights[group * groupsCount + otherGroup] += links.weights[i];
        if (weight > maxWeight) maxWeight = weight;
      }
    }
    if (maxWeight > 0.0) {
      for (int i = 0; i < weights.length; i++) {
        weights[i] /= maxWeight;
      }
    }
    return weights;
  }

  /// linked groups pull each other, then all of them are reshaped to [aspectRatio].
  static ({Float64List xs, Float64List ys}) _placeGroups(Float64List groupsRadii, Float64List weights, double aspectRatio) {
    const pullIterations = 900;
    const reshapeRounds = 4;
    const separateIterations = 150;
    final count = groupsRadii.length;
    final xs = Float64List(count);
    final ys = Float64List(count);
    final pulls = Float64List(weights.length);
    for (int i = 0; i < weights.length; i++) {
      if (weights[i] > 0.0) pulls[i] = math.pow(weights[i], 0.7) * 0.012;
    }
    double startDistance = 0.0;
    for (int g = 0; g < count; g++) {
      final angle = g * 2.399963;
      startDistance += groupsRadii[g] * 0.5;
      xs[g] = math.cos(angle) * startDistance;
      ys[g] = math.sin(angle) * startDistance;
    }

    for (int i = 0; i < pullIterations; i++) {
      _moveGroups(xs, ys, groupsRadii, pulls);
    }
    for (int round = 0; round < reshapeRounds; round++) {
      final stretch = _stretchToFit(xs, ys, groupsRadii, aspectRatio);
      for (int g = 0; g < count; g++) {
        xs[g] *= stretch;
        ys[g] /= stretch;
      }
      for (int i = 0; i < separateIterations; i++) {
        final didMove = _moveGroups(xs, ys, groupsRadii, null);
        if (!didMove) break;
      }
    }
    return (xs: xs, ys: ys);
  }

  static double _stretchToFit(Float64List xs, Float64List ys, Float64List groupsRadii, double aspectRatio) {
    double halfWidth = 1.0;
    double halfHeight = 1.0;
    for (int g = 0; g < xs.length; g++) {
      halfWidth = math.max(halfWidth, xs[g].abs() + groupsRadii[g]);
      halfHeight = math.max(halfHeight, ys[g].abs() + groupsRadii[g]);
    }
    return math.sqrt(aspectRatio * halfHeight / halfWidth);
  }

  /// only separates the overlapping ones when [pulls] is null. returns whether any group overlapped.
  static bool _moveGroups(Float64List xs, Float64List ys, Float64List groupsRadii, Float64List? pulls) {
    const gravity = 0.004;
    final count = xs.length;
    final movesX = Float64List(count);
    final movesY = Float64List(count);
    bool isOverlapping = false;
    for (int a = 0; a < count; a++) {
      for (int b = a + 1; b < count; b++) {
        final dx = xs[a] - xs[b];
        final dy = ys[a] - ys[b];
        final distance = math.sqrt(dx * dx + dy * dy) + 1e-6;
        final overlap = groupsRadii[a] + groupsRadii[b] + _kGroupsSpacing - distance;
        double force = pulls == null ? 0.0 : -pulls[a * count + b];
        if (overlap > 0.0) {
          isOverlapping = true;
          force += overlap * 0.5 / distance;
        }
        movesX[a] += dx * force;
        movesY[a] += dy * force;
        movesX[b] -= dx * force;
        movesY[b] -= dy * force;
      }
    }
    for (int g = 0; g < count; g++) {
      xs[g] += movesX[g] - (pulls == null ? 0.0 : xs[g] * gravity);
      ys[g] += movesY[g] - (pulls == null ? 0.0 : ys[g] * gravity);
    }
    return isOverlapping;
  }
}

class MemoryGroup {
  final double x;
  final double y;
  final double radius;

  /// positions in [MemoryGroups.items], most played first.
  final List<int> songs;

  const MemoryGroup._({required this.x, required this.y, required this.radius, required this.songs});
}

/// songs linked to song `i` are `songs[offsets[i]..offsets[i + 1]]`, strongest first.
class SongsLinks {
  final Int32List offsets;
  final Int32List songs;

  /// 0 to 1.
  final Float64List weights;

  const SongsLinks._(this.offsets, this.songs, this.weights);

  factory SongsLinks._of(int songsCount, List<_Link> links) {
    double maxWeight = 0.0;
    final offsets = Int32List(songsCount + 1);
    for (final link in links) {
      offsets[link.a + 1]++;
      offsets[link.b + 1]++;
      if (link.weight > maxWeight) maxWeight = link.weight;
    }
    for (int i = 0; i < songsCount; i++) {
      offsets[i + 1] += offsets[i];
    }
    final sortedLinks = links..sort((a, b) => b.weight.compareTo(a.weight));
    final cursor = Int32List.fromList(offsets);
    final songs = Int32List(links.length * 2);
    final weights = Float64List(links.length * 2);
    for (final link in sortedLinks) {
      final weight = math.sqrt(link.weight / maxWeight);
      final first = cursor[link.a]++;
      songs[first] = link.b;
      weights[first] = weight;
      final second = cursor[link.b]++;
      songs[second] = link.a;
      weights[second] = weight;
    }
    return SongsLinks._(offsets, songs, weights);
  }

  Iterable<int> songsOf(int song) => songs.getRange(offsets[song], offsets[song + 1]);
}

/// all listens oldest first, one item per time.
class _ListensSequence {
  final Int64List times;
  final Int32List items;
  final Int32List itemsListens;

  const _ListensSequence._(this.times, this.items, this.itemsListens);

  static const _kItemBits = 20;

  factory _ListensSequence.of(MemoryListens packedListens, int? year) {
    final firstTime = year == null ? 1 : DateTime(year).millisecondsSinceEpoch;
    final endTime = DateTime(year == null ? 9999 : year + 1).millisecondsSinceEpoch;
    final listens = packedListens.listens;
    final counts = packedListens.counts;
    final itemsListens = Int32List(counts.length);
    final keys = Int64List(listens.length);
    int listenIndex = 0;
    for (int item = 0; item < counts.length; item++) {
      for (final end = listenIndex + counts[item]; listenIndex < end; listenIndex++) {
        keys[listenIndex] = math.max(0, listens[listenIndex]) << _kItemBits | item;
      }
    }
    keys.sort();

    // -- an import can save one listen for several matching items, the most played one comes first
    final times = Int64List(keys.length);
    final items = Int32List(keys.length);
    int length = 0;
    int previousTime = 0;
    for (final key in keys) {
      final time = key >> _kItemBits;
      if (time == previousTime || time < firstTime) continue;
      if (time >= endTime) break;
      previousTime = time;
      final item = key & ((1 << _kItemBits) - 1);
      times[length] = time;
      items[length] = item;
      itemsListens[item]++;
      length++;
    }
    return _ListensSequence._(times.sublist(0, length), items.sublist(0, length), itemsListens);
  }
}

/// songs are related when played near each other in the same session on several days.
class _SongsScorer {
  final _ListensSequence sequence;
  final List<int> songs;

  const _SongsScorer(this.sequence, this.songs);

  static const _kSessionGapMS = 30 * 60 * 1000;
  static const _kMaxDistance = 5;
  static const _kMinDays = 2;
  static const _kMaxLinksPerSong = 6;
  static const _kDayMS = 24 * 60 * 60 * 1000;

  List<_Link> computeStrongestLinks() {
    final songsCount = songs.length;
    final songOfItem = Int32List(sequence.itemsListens.length)..fillRange(0, sequence.itemsListens.length, -1);
    for (int i = 0; i < songsCount; i++) {
      songOfItem[songs[i]] = i;
    }

    final times = sequence.times;
    final items = sequence.items;
    final pairs = HashMap<int, _Pair>();
    for (int i = 0; i < items.length; i++) {
      final song = songOfItem[items[i]];
      if (song == -1) continue;
      final day = times[i] ~/ _kDayMS;
      final end = math.min(items.length, i + 1 + _kMaxDistance);
      for (int k = i + 1; k < end; k++) {
        if (times[k] - times[k - 1] > _kSessionGapMS) break;
        final other = songOfItem[items[k]];
        if (other == -1 || other == song) continue;
        final key = song < other ? song * songsCount + other : other * songsCount + song;
        final pair = pairs[key] ??= _Pair();
        pair.closeness += 1 / (k - i);
        if (pair.lastDay != day) {
          pair.lastDay = day;
          pair.days++;
        }
      }
    }

    final songsLinks = List.generate(songsCount, (_) => <_Link>[], growable: false);
    for (final e in pairs.entries) {
      final pair = e.value;
      if (pair.days < _kMinDays) continue;
      final a = e.key ~/ songsCount;
      final b = e.key % songsCount;
      final listensA = sequence.itemsListens[songs[a]];
      final listensB = sequence.itemsListens[songs[b]];
      // -- a song that is played all the time is near everything
      final weight = pair.closeness / math.pow(listensA * listensB, 0.4) * (pair.days / (pair.days + 3));
      final link = (a: a, b: b, weight: weight);
      songsLinks[a].add(link);
      songsLinks[b].add(link);
    }
    final strongestLinks = HashSet<_Link>();
    for (final songLinks in songsLinks) {
      songLinks.sort(_compareLinks);
      strongestLinks.addAll(songLinks.take(_kMaxLinksPerSong));
    }
    return strongestLinks.toList()..sort(_compareLinks);
  }

  static int _compareLinks(_Link x, _Link y) {
    if (x.weight != y.weight) return y.weight.compareTo(x.weight);
    return x.a != y.a ? x.a.compareTo(y.a) : x.b.compareTo(y.b);
  }
}

class _Pair {
  double closeness = 0.0;
  int days = 0;
  int lastDay = -1;
}

/// louvain: songs move to the group they are linked to the most, then the groups themselves do.
class _Communities {
  static const _kResolution = 1.3;
  static const _kMaxLevels = 12;
  static const _kMaxPasses = 40;

  static Int32List of(int nodesCount, List<_Link> links) {
    final communities = Int32List(nodesCount);
    for (int i = 0; i < nodesCount; i++) {
      communities[i] = i;
    }
    int levelCount = nodesCount;
    List<_Link> levelLinks = links;
    Float64List selfWeights = Float64List(nodesCount);
    for (int level = 0; level < _kMaxLevels; level++) {
      final moved = _moveNodes(levelCount, levelLinks, selfWeights);
      if (moved.count == levelCount) break;
      for (int i = 0; i < nodesCount; i++) {
        communities[i] = moved.communities[communities[i]];
      }

      final nextSelfWeights = Float64List(moved.count);
      for (int i = 0; i < levelCount; i++) {
        nextSelfWeights[moved.communities[i]] += selfWeights[i];
      }
      final nextWeights = <int, double>{};
      for (final link in levelLinks) {
        final a = moved.communities[link.a];
        final b = moved.communities[link.b];
        if (a == b) {
          nextSelfWeights[a] += link.weight;
          continue;
        }
        final key = a < b ? a * moved.count + b : b * moved.count + a;
        nextWeights[key] = (nextWeights[key] ?? 0.0) + link.weight;
      }
      levelLinks = [
        for (final e in nextWeights.entries) (a: e.key ~/ moved.count, b: e.key % moved.count, weight: e.value),
      ];
      selfWeights = nextSelfWeights;
      levelCount = moved.count;
    }
    return communities;
  }

  static ({Int32List communities, int count}) _moveNodes(int count, List<_Link> links, Float64List selfWeights) {
    final offsets = Int32List(count + 1);
    final degrees = Float64List(count);
    double totalDegree = 0.0;
    for (int i = 0; i < count; i++) {
      degrees[i] = selfWeights[i] * 2;
    }
    for (final link in links) {
      offsets[link.a + 1]++;
      offsets[link.b + 1]++;
      degrees[link.a] += link.weight;
      degrees[link.b] += link.weight;
    }
    for (int i = 0; i < count; i++) {
      offsets[i + 1] += offsets[i];
      totalDegree += degrees[i];
    }
    final cursor = Int32List.fromList(offsets);
    final neighbours = Int32List(links.length * 2);
    final weights = Float64List(links.length * 2);
    for (final link in links) {
      final first = cursor[link.a]++;
      neighbours[first] = link.b;
      weights[first] = link.weight;
      final second = cursor[link.b]++;
      neighbours[second] = link.a;
      weights[second] = link.weight;
    }

    final communities = Int32List(count);
    for (int i = 0; i < count; i++) {
      communities[i] = i;
    }
    final communitiesDegrees = Float64List.fromList(degrees);
    final weightsTo = Float64List(count);
    final touched = <int>[];
    for (int pass = 0; pass < _kMaxPasses; pass++) {
      bool didMove = false;
      for (int node = 0; node < count; node++) {
        final degree = degrees[node];
        if (degree == 0.0) continue;
        final current = communities[node];
        touched.clear();
        for (int e = offsets[node]; e < offsets[node + 1]; e++) {
          final community = communities[neighbours[e]];
          if (weightsTo[community] == 0.0) touched.add(community);
          weightsTo[community] += weights[e];
        }
        communitiesDegrees[current] -= degree;
        final penalty = _kResolution * degree / totalDegree;
        int best = current;
        double bestGain = weightsTo[current] - penalty * communitiesDegrees[current];
        for (final community in touched) {
          final gain = weightsTo[community] - penalty * communitiesDegrees[community];
          if (gain > bestGain + 1e-12) {
            best = community;
            bestGain = gain;
          }
        }
        communitiesDegrees[best] += degree;
        for (final community in touched) {
          weightsTo[community] = 0.0;
        }
        if (best == current) continue;
        communities[node] = best;
        didMove = true;
      }
      if (!didMove) break;
    }

    final numbers = Int32List(count)..fillRange(0, count, -1);
    int communitiesCount = 0;
    for (int i = 0; i < count; i++) {
      final community = communities[i];
      if (numbers[community] == -1) numbers[community] = communitiesCount++;
      communities[i] = numbers[community];
    }
    return (communities: communities, count: communitiesCount);
  }
}

class _Circle {
  final double radius;
  double x = 0.0;
  double y = 0.0;

  _Circle(this.radius);
}

/// each circle touches two placed ones as close to the middle as possible, following the outer ring of circles.
class _CirclesPacker {
  final List<_Circle> circles;

  const _CirclesPacker(this.circles);

  /// returns the radius around all of them, centered at zero.
  double pack() {
    final count = circles.length;
    if (count > 1) {
      circles[0].x = -circles[1].radius;
      circles[1].x = circles[0].radius;
    }
    if (count > 2) _packAround(count);
    return _center();
  }

  void _packAround(int count) {
    _place(circles[1], circles[0], circles[2]);
    _RingNode a = _RingNode(circles[0]);
    _RingNode b = _RingNode(circles[1]);
    _RingNode c = _RingNode(circles[2]);
    a.next = c.previous = b;
    b.next = a.previous = c;
    c.next = b.previous = a;

    int i = 3;
    while (i < count) {
      final circle = circles[i];
      _place(a.circle, b.circle, circle);

      // -- every overlap shortens the ring, so the same circle is retried a limited number of times
      _RingNode forward = b.next;
      _RingNode backward = a.previous;
      double forwardExtent = b.circle.radius;
      double backwardExtent = a.circle.radius;
      bool didOverlap = false;
      do {
        if (forwardExtent <= backwardExtent) {
          if (_overlaps(forward.circle, circle)) {
            b = forward;
            didOverlap = true;
            break;
          }
          forwardExtent += forward.circle.radius;
          forward = forward.next;
        } else {
          if (_overlaps(backward.circle, circle)) {
            a = backward;
            didOverlap = true;
            break;
          }
          backwardExtent += backward.circle.radius;
          backward = backward.previous;
        }
      } while (!identical(forward, backward.next));
      if (didOverlap) {
        a.next = b;
        b.previous = a;
        continue;
      }

      c = _RingNode(circle)
        ..previous = a
        ..next = b;
      a.next = b.previous = b = c;
      double closest = _distanceOf(a);
      _RingNode node = c.next;
      while (!identical(node, b)) {
        final distance = _distanceOf(node);
        if (distance < closest) {
          a = node;
          closest = distance;
        }
        node = node.next;
      }
      b = a.next;
      i++;
    }
  }

  double _center() {
    double sumX = 0.0;
    double sumY = 0.0;
    double sumArea = 0.0;
    for (final circle in circles) {
      final area = circle.radius * circle.radius;
      sumX += circle.x * area;
      sumY += circle.y * area;
      sumArea += area;
    }
    double radius = 0.0;
    for (final circle in circles) {
      circle.x -= sumX / sumArea;
      circle.y -= sumY / sumArea;
      radius = math.max(radius, math.sqrt(circle.x * circle.x + circle.y * circle.y) + circle.radius);
    }
    return radius;
  }

  /// [circle] touching both [a] and [b].
  static void _place(_Circle b, _Circle a, _Circle circle) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final distance2 = dx * dx + dy * dy;
    if (distance2 == 0.0) {
      circle.x = a.x + circle.radius;
      circle.y = a.y;
      return;
    }
    final reachA = a.radius + circle.radius;
    final reachB = b.radius + circle.radius;
    final reachA2 = reachA * reachA;
    final reachB2 = reachB * reachB;
    if (reachA2 > reachB2) {
      final along = (distance2 + reachB2 - reachA2) / (2 * distance2);
      final aside = math.sqrt(math.max(0.0, reachB2 / distance2 - along * along));
      circle.x = b.x - along * dx - aside * dy;
      circle.y = b.y - along * dy + aside * dx;
    } else {
      final along = (distance2 + reachA2 - reachB2) / (2 * distance2);
      final aside = math.sqrt(math.max(0.0, reachA2 / distance2 - along * along));
      circle.x = a.x + along * dx - aside * dy;
      circle.y = a.y + along * dy + aside * dx;
    }
  }

  static bool _overlaps(_Circle a, _Circle b) {
    final reach = a.radius + b.radius - 1e-6;
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    return reach > 0.0 && reach * reach > dx * dx + dy * dy;
  }

  static double _distanceOf(_RingNode node) {
    final a = node.circle;
    final b = node.next.circle;
    final reach = a.radius + b.radius;
    final x = (a.x * b.radius + b.x * a.radius) / reach;
    final y = (a.y * b.radius + b.y * a.radius) / reach;
    return x * x + y * y;
  }
}

class _RingNode {
  final _Circle circle;
  late _RingNode next;
  late _RingNode previous;

  _RingNode(this.circle);
}

typedef _Link = ({int a, int b, double weight});

/// [aspectRatio] of the screen, the groups spread to fit it. listens of all years when [year] is null.
typedef MemoryGroupsParams = ({MemoryListens packedListens, double aspectRatio, int? year});
typedef MemoryGroupsLink = ({int a, int b, double weight});
