// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/ui/pages/subpages/album_tracks_subpage.dart';

void main() {
  late Directory dir;
  final sep = Platform.pathSeparator;
  int pathCounter = 0;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_album_tracks_sections_test');
    AppDirs.USER_DATA = '${dir.path}$sep';
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Track trackOf(String title, {int discNo = 1, String? discSubtitle}) {
    final path = '${dir.path}$sep${pathCounter++}.mp3';
    Indexer.inst.allTracksMappedByPath[path] = kDummyExtendedTrack.copyWith(
      path: path,
      title: title,
      discNo: discNo,
      discSubtitle: discSubtitle,
      generatePathHash: false,
    );
    return Track.explicit(path);
  }

  List<Track> tracksOf(List<String> titles, {int discNo = 1}) => titles.map((e) => trackOf(e, discNo: discNo)).toList();

  AlbumTracksSections? sectionsOf(List<Track> tracks) => AlbumTracksSections.ofAlbumTracks(tracks, firstSort: SortType.discNo);

  /// `work: [movements]` per work segment, `-` + count for plain ones, across discs.
  List<String> describe(AlbumTracksSections sections) => [
    for (final disc in sections.discs)
      for (final segment in disc.segments)
        switch (segment) {
          AlbumPlainSegment() => '-${segment.end - segment.start}',
          AlbumWorkSegment() => '${segment.work}: ${segment.movementTitles}',
        },
  ];

  void expectSegmentsCoverTracks(AlbumTracksSections sections, int tracksCount) {
    int next = 0;
    for (final disc in sections.discs) {
      expect(disc.start, next);
      for (final segment in disc.segments) {
        expect(segment.start, next);
        expect(segment.end > segment.start, true);
        next = segment.end;
      }
      expect(disc.end, next);
    }
    expect(next, tracksCount);
  }

  group('work captions from titles', () {
    test('one work per side with dash separators', () {
      final tracks = tracksOf([
        'Concerto No. 2 in B-flat major for Piano and Orchestra, Op. 19 - I. Allegro con brio',
        'Concerto No. 2 in B-flat major for Piano and Orchestra, Op. 19 - II. Adagio',
        'Concerto No. 2 in B-flat major for Piano and Orchestra, Op. 19 - III. Rondo. Molto allegro',
        'Concerto No. 1 in D minor for Piano and Orchestra - I. Allegro',
        'Concerto No. 1 in D minor for Piano and Orchestra - II. Adagio',
        'Concerto No. 1 in D minor for Piano and Orchestra - III. Allegro',
      ]);
      final sections = sectionsOf(tracks)!;
      expect(sections.showDiscHeaders, false);
      expect(describe(sections), [
        'Concerto No. 2 in B-flat major for Piano and Orchestra, Op. 19: [I. Allegro con brio, II. Adagio, III. Rondo. Molto allegro]',
        'Concerto No. 1 in D minor for Piano and Orchestra: [I. Allegro, II. Adagio, III. Allegro]',
      ]);
      expectSegmentsCoverTracks(sections, tracks.length);
    });

    test('works with unnumbered tracks between them', () {
      final tracks = tracksOf([
        'Partita No. 5 in G Major - I. Praeambulum',
        'Partita No. 5 in G Major - II. Allemande',
        'Partita No. 5 in G Major - VII. Gigue',
        'From "The Well-Tempered Clavier", Book II - Fugue in F-sharp minor',
        'From "The Well-Tempered Clavier", Book II - Fugue in E major',
        'Partita No. 6 in E minor - I. Toccata',
        'Partita No. 6 in E minor - II. Allemande',
      ]);
      final sections = sectionsOf(tracks)!;
      expect(describe(sections), [
        'Partita No. 5 in G Major: [I. Praeambulum, II. Allemande, VII. Gigue]',
        '-2',
        'Partita No. 6 in E minor: [I. Toccata, II. Allemande]',
      ]);
      expectSegmentsCoverTracks(sections, tracks.length);
    });

    test('colon separators and a plain track before and after', () {
      final tracks = tracksOf([
        'Egmont Overture, Op. 84',
        'Symphony No. 5 in C minor, Op. 67: I. Allegro con brio',
        'Symphony No. 5 in C minor, Op. 67: II. Andante con moto',
        'Symphony No. 5 in C minor, Op. 67: III. Scherzo. Allegro',
        'Symphony No. 5 in C minor, Op. 67: IV. Allegro',
        'Coriolan Overture, Op. 62',
      ]);
      final sections = sectionsOf(tracks)!;
      expect(describe(sections), [
        '-1',
        'Symphony No. 5 in C minor, Op. 67: [I. Allegro con brio, II. Andante con moto, III. Scherzo. Allegro, IV. Allegro]',
        '-1',
      ]);
      expectSegmentsCoverTracks(sections, tracks.length);
    });

    test('the last separator splits, earlier ones stay in the work', () {
      final sections = sectionsOf(tracksOf(['Bach: Partita No. 1 - I. Prelude', 'Bach: Partita No. 1 - II. Allemande']))!;
      expect(describe(sections), ['Bach: Partita No. 1: [I. Prelude, II. Allemande]']);
    });

    test('two works back to back with the same numbering', () {
      final sections = sectionsOf(tracksOf(['A: I. x', 'A: II. y', 'B: I. x', 'B: II. y']))!;
      expect(describe(sections), ['A: [I. x, II. y]', 'B: [I. x, II. y]']);
    });

    test('same work again after its numbering restarts makes a second caption', () {
      final sections = sectionsOf(tracksOf(['A: I. x', 'A: II. y', 'A: I. x', 'A: II. y']))!;
      expect(describe(sections), ['A: [I. x, II. y]', 'A: [I. x, II. y]']);
    });

    test('titles that are not movements give nothing', () {
      final cases = <String, List<String>>{
        'remixes': ['Strobe - Radio Edit', 'Strobe - Extended Mix', 'Strobe - Remix 1'],
        'remasters': ['Help! - Remastered 2009', 'Help! - Live', 'Yesterday - Remastered 2009'],
        'roman numerals without a dot': ['Shine On You Crazy Diamond (Parts I-V)', 'Shine On You Crazy Diamond (Parts VI-IX)'],
        'words starting with I': ["Nightcore - I'm Electric", 'Nightcore - I Used To Think'],
        'arabic numbers': ['Album - 1. Intro', 'Album - 2. Song'],
        'initials, not increasing': ['Tribute - V. Horowitz', 'Tribute - I. Stern'],
        'initials C and L': ['Tribute - C. Basie', 'Tribute - L. Armstrong'],
        'same movement twice': ['Suite: II. Air', 'Suite: II. Air'],
        'decreasing': ['Suite: III. Gigue', 'Suite: I. Prelude'],
        'single movement': ['Sonata: I. Allegro', 'Other Song'],
        'feat dots': ['After The Rain (feat. Such)', 'Headlights (feat. KIDDO)'],
      };
      for (final e in cases.entries) {
        expect(sectionsOf(tracksOf(e.value)), null, reason: e.key);
      }
    });

    test('works stay inside their disc', () {
      final tracks = [
        ...tracksOf(['A: I. x', 'A: II. y'], discNo: 1),
        ...tracksOf(['A: III. z', 'A: IV. w'], discNo: 2),
      ];
      final sections = sectionsOf(tracks)!;
      expect(sections.showDiscHeaders, true);
      expect(sections.discs.length, 2);
      expect(describe(sections), ['A: [I. x, II. y]', 'A: [III. z, IV. w]']);
      expectSegmentsCoverTracks(sections, tracks.length);
    });

    test('a run broken by a disc change needs 2 tracks on each side', () {
      final tracks = [
        ...tracksOf(['Pop song', 'A: I. x'], discNo: 1),
        ...tracksOf(['A: II. y', 'Other'], discNo: 2),
      ];
      final sections = sectionsOf(tracks)!;
      expect(describe(sections), ['-2', '-2']);
    });
  });

  group('disc headers', () {
    test('a single disc without a name shows nothing', () {
      expect(sectionsOf(tracksOf(['a', 'b'])), null);
    });

    test('a single disc with a name shows its header', () {
      final tracks = [trackOf('a', discSubtitle: 'Outside'), trackOf('b', discSubtitle: 'Outside')];
      final sections = sectionsOf(tracks)!;
      expect(sections.showDiscHeaders, true);
      expect(sections.discs.single.name, 'Outside');
    });

    test('the first track holding a name names the disc', () {
      final tracks = [
        trackOf('a', discNo: 1),
        trackOf('b', discNo: 1, discSubtitle: 'Outside'),
        trackOf('c', discNo: 2, discSubtitle: 'Inside'),
        trackOf('d', discNo: 2),
      ];
      final sections = sectionsOf(tracks)!;
      expect(sections.discs.map((e) => e.name), ['Outside', 'Inside']);
      expectSegmentsCoverTracks(sections, tracks.length);
    });

    test('another name inside a disc starts a new section', () {
      final tracks = [
        trackOf('a', discSubtitle: 'Mono'),
        trackOf('b', discSubtitle: 'Mono'),
        trackOf('c'),
        trackOf('a', discSubtitle: 'Stereo'),
        trackOf('b', discSubtitle: 'Stereo'),
        trackOf('x', discNo: 2, discSubtitle: 'Bonus'),
      ];
      final sections = sectionsOf(tracks)!;
      expect(sections.showDiscHeaders, true);
      expect(sections.discs.map((e) => '${e.discNo} ${e.name} ${e.end - e.start}'), ['1 Mono 3', '1 Stereo 2', '2 Bonus 1']);
      expectSegmentsCoverTracks(sections, tracks.length);
    });

    test('works restart in a new section', () {
      final tracks = [
        trackOf('A: I. x', discSubtitle: 'Mono'),
        trackOf('A: II. y', discSubtitle: 'Stereo'),
        trackOf('A: III. z', discSubtitle: 'Stereo'),
      ];
      final sections = sectionsOf(tracks)!;
      expect(describe(sections), ['-1', 'A: [II. y, III. z]']);
    });

    test('a caption is below a header only when no tracks come before it', () {
      final withHeaders = sectionsOf([
        ...tracksOf(['A: I. x', 'A: II. y', 'Pop'], discNo: 1),
        ...tracksOf(['Pop', 'B: I. x', 'B: II. y'], discNo: 2),
      ])!;
      final withoutHeaders = sectionsOf([
        ...tracksOf(['A: I. x', 'A: II. y'], discNo: 0),
        ...tracksOf(['B: I. x', 'B: II. y'], discNo: 1),
      ])!;
      List<bool> belowHeaderOf(AlbumTracksSections sections) => [
        for (final disc in sections.discs)
          for (final segment in disc.segments)
            if (segment is AlbumWorkSegment) segment.isBelowHeader,
      ];
      expect(belowHeaderOf(withHeaders), [true, false]);
      expect(withoutHeaders.showDiscHeaders, false);
      expect(belowHeaderOf(withoutHeaders), [true, false]);
    });

    test('another first sort shows nothing', () {
      final tracks = [trackOf('a', discNo: 1), trackOf('b', discNo: 2)];
      expect(AlbumTracksSections.ofAlbumTracks(tracks, firstSort: SortType.title), null);
      expect(sectionsOf(tracks), isNotNull);
    });
  });

  group('headers extent before a track', () {
    const listWidth = 400.0;
    const nameFontSize = 15.0;

    Future<BuildContext> pumpListContext(WidgetTester tester) async {
      late BuildContext listContext;
      final theme = ThemeData(
        textTheme: const TextTheme(displayMedium: TextStyle(fontSize: nameFontSize, height: 1.0)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Center(
            child: SizedBox(
              width: listWidth,
              height: listWidth,
              child: Builder(
                builder: (context) {
                  listContext = context;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      return listContext;
    }

    const captionFontSize = 13.0;
    const captionBelowTracks = 12.0 + captionFontSize + 4.0;
    const captionBelowHeader = 4.0 + captionFontSize + 4.0;

    testWidgets('counts disc headers, separators and captions above the index', (tester) async {
      final listContext = await pumpListContext(tester);
      final tracks = [
        ...tracksOf(['Overture', 'A: I. x', 'A: II. y'], discNo: 1),
        ...tracksOf(['B: I. x', 'B: II. y', 'Encore'], discNo: 2),
      ];
      final sections = sectionsOf(tracks)!;
      const disc = AlbumTracksSections.kDiscHeaderHeight;
      const separator = AlbumTracksSections.kDiscSeparatorHeight;
      expect(sections.computeHeadersExtentBefore(0, listContext), disc);
      expect(sections.computeHeadersExtentBefore(1, listContext), disc + captionBelowTracks);
      expect(sections.computeHeadersExtentBefore(2, listContext), disc + captionBelowTracks);
      expect(sections.computeHeadersExtentBefore(3, listContext), disc + captionBelowTracks + separator + disc + captionBelowHeader);
      expect(sections.computeHeadersExtentBefore(5, listContext), disc + captionBelowTracks + separator + disc + captionBelowHeader);
    });

    testWidgets('captions only, without disc headers', (tester) async {
      final listContext = await pumpListContext(tester);
      final sections = sectionsOf(tracksOf(['Intro', 'A: I. x', 'A: II. y', 'Outro']))!;
      expect(sections.showDiscHeaders, false);
      expect(sections.computeHeadersExtentBefore(0, listContext), 0.0);
      expect(sections.computeHeadersExtentBefore(1, listContext), captionBelowTracks);
      expect(sections.computeHeadersExtentBefore(3, listContext), captionBelowTracks);
    });

    testWidgets('a caption at the top of the list and a long caption', (tester) async {
      final listContext = await pumpListContext(tester);
      const longWork = 'Sonata No. 13 in E-flat major, Op. 27 No. 1';
      final sections = sectionsOf(tracksOf(['$longWork: I. x', '$longWork: II. y', 'Outro']))!;
      expect(sections.computeHeadersExtentBefore(0, listContext), 4.0 + 2 * captionFontSize + 4.0);
    });

    testWidgets('long disc names take a second line, at most', (tester) async {
      final listContext = await pumpListContext(tester);
      final tracks = [
        trackOf('a', discNo: 1, discSubtitle: 'Mono'),
        trackOf('b', discNo: 2, discSubtitle: 'Sertões Veredas - Tributo à Miscigenação'),
        trackOf('c', discNo: 3, discSubtitle: 'Sertões Veredas - Tributo à Miscigenação - Sertões Veredas - Tributo à Miscigenação'),
        trackOf('d', discNo: 4),
      ];
      final sections = sectionsOf(tracks)!;
      const disc = AlbumTracksSections.kDiscHeaderHeight;
      const separator = AlbumTracksSections.kDiscSeparatorHeight;
      const twoLinesDisc = 2 * nameFontSize + 2 * 6.0 + 4.0;
      expect(sections.computeHeadersExtentBefore(0, listContext), disc);
      expect(sections.computeHeadersExtentBefore(1, listContext), disc + separator + twoLinesDisc);
      expect(sections.computeHeadersExtentBefore(2, listContext), disc + 2 * (separator + twoLinesDisc));
      expect(sections.computeHeadersExtentBefore(3, listContext), disc + 2 * (separator + twoLinesDisc) + separator + disc);
    });

    testWidgets('the name gets the width left after the number', (tester) async {
      final listContext = await pumpListContext(tester);
      final tracks = [
        trackOf('a', discNo: 1, discSubtitle: 'Monosss'),
        trackOf('b', discNo: 2),
      ];
      final sections = sectionsOf(tracks)!;
      const separator = AlbumTracksSections.kDiscSeparatorHeight;
      const twoLinesDisc = 2 * nameFontSize + 2 * 6.0 + 4.0;
      expect(sections.computeHeadersExtentBefore(1, listContext), twoLinesDisc + separator + AlbumTracksSections.kDiscHeaderHeight);
    });
  });
}
