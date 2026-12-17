// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/file_matcher.dart';
import 'package:namida/core/constants.dart';

void main() {
  String titleOf(String filenameWOExt, {List<String>? artists}) => FilenameParts.parse(filenameWOExt).titleFor(artists: artists);
  String artistOf(String filenameWOExt, {String? title}) => FilenameParts.parse(filenameWOExt).artistFor(title: title);
  (String, String) guess(String filenameWOExt) => (titleOf(filenameWOExt), artistOf(filenameWOExt));

  group('matrix: separators x track number x order x known tag', () {
    const artist = 'Some Artist';
    const title = 'Song Name';
    const separators = [' - ', ' – ', ' — ', '- ', ' -', ' —', '– '];
    const trackNumbers = ['', '01', '1-01', '7'];

    for (final separator in separators) {
      for (final trackNumber in trackNumbers) {
        final prefix = trackNumber.isEmpty ? '' : '$trackNumber$separator';
        final artistFirst = '$prefix$artist$separator$title';
        final titleFirst = '$prefix$title$separator$artist';
        final body = '$artist$separator$title'.trim();

        test('"$artistFirst" / "$titleFirst"', () {
          expect(titleOf(artistFirst, artists: [artist]), title);
          expect(titleOf(titleFirst, artists: [artist]), title);
          expect(artistOf(artistFirst, title: title), artist);
          expect(artistOf(titleFirst, title: title), artist);

          expect(guess(artistFirst), (title, artist));
          expect(guess(titleFirst), (artist, title));

          expect(titleOf(artistFirst, artists: ['Other']), body);
          expect(artistOf(artistFirst, title: 'Other'), artist);
        });
      }
    }
  });

  group('hyphenated names stay whole', () {
    for (final filename in ['Some Artist-Song Name', 'Spider-Man Theme', 'Jay-Z', 'Wu-Tang Forever', 'Theme 1 --(Remix)', 'A--B']) {
      test(filename, () {
        expect(guess(filename), (filename, UnknownTags.ARTIST));
        expect(titleOf(filename, artists: ['Some Artist']), filename);
        expect(artistOf(filename, title: 'Song Name'), UnknownTags.ARTIST);
      });
    }
  });

  test('reporter case keeps the whole filename when the artist tag differs (#1483)', () {
    expect(titleOf('Hello - Goodbye', artists: ['Someone']), 'Hello - Goodbye');
    expect(guess('Hello - Goodbye'), ('Goodbye', 'Hello'));
  });

  test('artist credits are distinct from words in the title', () {
    expect(titleOf('【Rock】Yes (Official) - Song', artists: ['【Rock】Yes']), 'Song');
    for (final dash in [' - ', ' – ', ' — ', '- ', ' -']) {
      for (final title in ['Say Yes', 'Yes Please', 'Say Yes Please']) {
        expect(titleOf('$title${dash}Live', artists: ['Yes']), '$title${dash}Live');
        expect(titleOf('Live$dash$title', artists: ['Yes']), 'Live$dash$title');
      }
      for (final credit in ['Yes', 'Yes & Y', 'Yes ft. X', 'Yes (feat. X)', 'Yes feat.X', '【Rock】Yes', '「Music」~ Yes', '『Rock』Yes']) {
        expect(titleOf('$credit${dash}Song', artists: ['Yes']), 'Song');
        expect(titleOf('Song$dash$credit', artists: ['Yes']), 'Song');
      }
    }
    expect(titleOf('A & B feat. C - Song', artists: ['A & B']), 'Song');
  });

  test('a bracketed title never becomes empty', () {
    expect(titleOf('___'), '___');
    for (final prefix in ['', '01 - ', '1-02 - ']) {
      for (final name in ['[Intro]', '[Live]', '[Title] [HQ]']) {
        expect(titleOf('$prefix$name'), name);
        expect(titleOf('$prefix$name', artists: ['Singer']), name);
        expect(titleOf('${prefix}Singer - $name', artists: ['Singer']), name);
        expect(titleOf('$prefix$name - Singer', artists: ['Singer']), name);
      }
    }
  });

  test('artists compare per name, as whole words', () {
    expect(titleOf('Albany, Yung Beef - Song', artists: ['Albany', 'Yung Beef']), 'Song');
    expect(titleOf('Albany - Song', artists: ['Albany', 'Yung Beef']), 'Song');
    expect(titleOf('Yung Beef - Song', artists: ['Albany', 'Yung Beef']), 'Song');
    expect(titleOf('Albany feat. X - Song', artists: ['Albany']), 'Song');
    expect(titleOf('Sean Kingston,Justin Bieber - Eenie Meenie', artists: ['Sean Kingston', 'Justin Bieber']), 'Eenie Meenie');
    expect(titleOf('Alan Walker, K-391, Tungevaag - PLAY', artists: ['K-391']), 'PLAY');
    expect(titleOf('beyoncé - halo', artists: ['Beyonce']), 'halo');
    expect(titleOf('AC-DC - Thunderstruck', artists: ['AC/DC']), 'Thunderstruck');
    expect(titleOf('AC_DC - Thunderstruck', artists: ['AC/DC']), 'Thunderstruck');
    expect(titleOf('Abba - Song', artists: ['A']), 'Abba - Song');
    expect(titleOf('A - Song', artists: ['Abba']), 'A - Song');
  });

  test('a title matching the first part means the artist is last', () {
    expect(artistOf('In my Head - Galantis', title: 'In My Head'), 'Galantis');
    expect(artistOf('Song (Official Video) - Artist', title: 'Song'), 'Artist');
    expect(artistOf('Artist - Song (Official Video) [1080p]', title: 'Song'), 'Artist');
    expect(artistOf('Artist - Song', title: 'Song (feat. X)'), 'Artist');
    expect(artistOf('Don_t Stop - Artist', title: "Don't Stop"), 'Artist');
  });

  test('a title tag holding the whole `artist - title` keeps the first part as artist', () {
    expect(artistOf('Convex - Labyrinth (feat. Elle Vee)(MP3_160K)', title: 'Convex - Labyrinth (feat. Elle Vee)'), 'Convex');
    expect(artistOf('Cyber Hunter OST - Zero_s Theme 1 [HQ] --(MP3_160K)_1', title: "Cyber Hunter OST - Zero's Theme 1 [HQ]"), 'Cyber Hunter OST');
    expect(artistOf('Nightcore - Lily (Alan Walker) - (Lyrics)(MP3_160K)', title: 'Nightcore - Lily (Alan Walker) - (Lyrics)'), 'Nightcore');
  });

  test('more than 2 parts keep the rest whole', () {
    expect(titleOf('Artist - Song - Live Version', artists: ['Artist']), 'Song - Live Version');
    expect(titleOf('Song - Live Version - Artist', artists: ['Artist']), 'Song - Live Version');
    expect(guess('Artist - Album - 01 - Title'), ('Album - 01 - Title', 'Artist'));
    expect(artistOf('Artist - Song - Live Version', title: 'Song - Live Version'), 'Artist');
    expect(guess('Koven - Miracle - Club Mix'), ('Miracle - Club Mix', 'Koven'));
  });

  test('leftover separators after dropping tags', () {
    expect(guess('Nightcore - Drink Beer - (Lyrics)'), ('Drink Beer', 'Nightcore'));
    expect(guess('[066] Nightcore - Lights Out - (Lyrics) [(Syrex)]'), ('Lights Out', 'Nightcore'));
    expect(guess('Lily -'), ('Lily', UnknownTags.ARTIST));
    expect(guess('- Lily'), ('Lily', UnknownTags.ARTIST));
    expect(guess('A - - B'), ('B', 'A'));
    expect(guess('A -  - B'), ('B', 'A'));
    expect(titleOf('Hello – Goodbye', artists: ['Someone']), 'Hello – Goodbye');
  });

  test('track number prefix', () {
    expect(guess('01 - Song'), ('Song', UnknownTags.ARTIST));
    expect(titleOf('01 - Song', artists: ['X']), 'Song');
    expect(titleOf('07 - 311 - Amber', artists: ['311']), 'Amber');
    expect(guess('311 - Amber'), ('Amber', '311'));
    expect(guess('1999 - Song'), ('Song', '1999'));
    expect(guess('01'), ('01', UnknownTags.ARTIST));
  });

  test('brackets, underscores and cleanups', () {
    expect(guess('Title 『C - D』'), ('Title 『C - D』', UnknownTags.ARTIST));
    expect(titleOf('Artist - Title 『C - D』', artists: ['Artist']), 'Title 『C - D』');
    expect(guess('Some_Artist_-_Song_Name'), ('Song Name', 'Some Artist'));
    expect(guess('LUNAX- I Like [(MrMoMMusic)]'), ('I Like', 'LUNAX'));
    expect(guess('OneRepublic -Wherever I Go'), ('Wherever I Go', 'OneRepublic'));
    expect(titleOf('Artist - Song (Official Video) [1080p]', artists: ['Artist']), 'Song');
    expect(titleOf('Song (Official Video)', artists: ['Artist']), 'Song');
    expect(titleOf('[Group] Artist - Song', artists: ['Artist']), 'Song');
  });

  group('tag editor', () {
    List<String> splitArtist(String artist) => artist.split(', ');
    (String, String) guessFor(String filenameWOExt, {String title = '', String artist = ''}) {
      return FilenameParts.parse(filenameWOExt).guessTitleAndArtist(title: title, artist: artist, splitArtist: splitArtist);
    }

    test('suggestions: parts then runs, cleaned up then as written', () {
      expect(FilenameParts.parse('World Execute Me - Mili - world.execute(me)').toSuggestions(), [
        'World Execute Me',
        'Mili',
        'world.execute',
        'world.execute(me)',
        'World Execute Me - Mili',
        'Mili - world.execute',
        'Mili - world.execute(me)',
        'World Execute Me - Mili - world.execute',
        'World Execute Me - Mili - world.execute(me)',
      ]);
      expect(FilenameParts.parse('01 - Artist - Song (Official Video) [1080p]').toSuggestions(), [
        'Artist',
        'Song',
        'Song (Official Video) [1080p]',
        'Artist - Song',
        'Artist - Song (Official Video) [1080p]',
      ]);
      expect(FilenameParts.parse('Spider-Man Theme').toSuggestions(), ['Spider-Man Theme']);
      expect(FilenameParts.parse('Some_Artist_–_Song').toSuggestions(), ['Some Artist', 'Song', 'Some Artist – Song']);
    });

    test('extract guesses both when both or none are filled', () {
      expect(guessFor('Artist - Song'), ('Song', 'Artist'));
      expect(guessFor('Artist - Song', title: 'Old', artist: 'Old'), ('Song', 'Artist'));
      expect(guessFor('Spider-Man Theme'), ('Spider-Man Theme', UnknownTags.ARTIST));
      expect(guessFor('Artist - Song - Live Version'), ('Song - Live Version', 'Artist'));
    });

    test('extract keeps the filled one and uses it to find the other', () {
      expect(guessFor('Song - Artist', artist: 'Artist'), ('Song', 'Artist'));
      expect(guessFor('Song - A', artist: 'A, B'), ('Song', 'A, B'));
      expect(guessFor('In my Head - Galantis', title: 'In My Head'), ('In My Head', 'Galantis'));
      expect(guessFor('Artist - Song', title: 'Song'), ('Song', 'Artist'));
    });
  });

  test('old matcher parse keeps its results', () {
    expect(FileMatcher.getTitleAndArtistFromFilename('Spider-Man Theme'), ('Man Theme', 'Spider'));
    expect(FileMatcher.getTitleAndArtistFromFilename('Artist - Song (Official Video) [1080p]'), ('Song', 'Artist'));
    expect(FileMatcher.getTitleAndArtistFromFilename('Song'), ('Song', UnknownTags.ARTIST));
  });
}
