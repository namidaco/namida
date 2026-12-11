// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/lyrics_search_utils/lrc_search_details.dart';

void main() {
  const details = LRCSearchDetails(title: 'Kesariya', artist: 'Arijit Singh', album: '', durationMS: 268000, isDurationModified: false);
  const unknownDurationDetails = LRCSearchDetails(title: 'Kesariya', artist: 'Arijit Singh', album: '', durationMS: 268000, isDurationModified: true);

  Map<String, dynamic> result(String id, {required int durationS, bool synced = false, bool plain = true, String artist = 'Arijit Singh'}) {
    return {
      'id': id,
      'trackName': 'Kesariya',
      'artistName': artist,
      'duration': durationS,
      'syncedLyrics': synced ? '[00:01.00]a' : null,
      'plainLyrics': plain || synced ? 'a' : null,
      'instrumental': !plain && !synced,
    };
  }

  List<String> rankedIds(List<Map<String, dynamic>> results, {LRCSearchDetails searchDetails = details}) {
    final items = <dynamic>[...results];
    Lyrics.debugRankLRCLIBResults(items, searchDetails);
    return items.map((e) => e['id'] as String).toList();
  }

  test('synced beats a closer plain one of the same recording', () {
    expect(rankedIds([result('plain', durationS: 268), result('synced', durationS: 269, synced: true)]), ['synced', 'plain']);
  });

  test('plain stays first when the synced one is another recording', () {
    expect(rankedIds([result('plain', durationS: 268), result('synced', durationS: 275, synced: true)]), ['plain', 'synced']);
  });

  test('outside the same recording the closer length still wins', () {
    expect(rankedIds([result('synced', durationS: 272, synced: true), result('plain', durationS: 271)]), ['plain', 'synced']);
  });

  test('a better name match beats synced lyrics', () {
    expect(rankedIds([result('synced', durationS: 268, synced: true, artist: 'Cover Band'), result('plain', durationS: 268)]), ['plain', 'synced']);
  });

  test('synced wins when the track length is unknown', () {
    expect(rankedIds([result('plain', durationS: 268), result('synced', durationS: 300, synced: true)], searchDetails: unknownDurationDetails), ['synced', 'plain']);
  });

  test('synced lyrics of the same recording beat an instrumental entry', () {
    expect(rankedIds([result('instrumental', durationS: 268, plain: false), result('synced', durationS: 269, synced: true)]), ['synced', 'instrumental']);
  });

  test('among synced ones the closer length wins', () {
    expect(rankedIds([result('far', durationS: 270, synced: true), result('close', durationS: 268, synced: true)]), ['close', 'far']);
  });

  test('among plain ones the closer length wins', () {
    expect(rankedIds([result('far', durationS: 270), result('close', durationS: 268)]), ['close', 'far']);
  });
}
