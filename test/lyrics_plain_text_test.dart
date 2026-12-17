// by claude
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/lyrics.dart';

void main() {
  test('tags, timestamps & word timings are dropped', () {
    const lrc = '[ar:Artist]\n[ti:Title]\n[length:03:00.00]\n[00:01.00]First line\n[00:03.50]<00:03.50>Second <00:04.00>line\n[00:06.00]v1: Third line';
    expect(LrcPlainText.of(lrc), 'First line\nSecond line\nThird line');
  });

  test('lines with several timestamps are repeated where sung', () {
    const lrc = '[00:01.00][00:10.00]Chorus\n[00:05.00]Verse';
    expect(LrcPlainText.of(lrc), 'Chorus\nVerse\nChorus');
  });

  test('verse gaps & headers are kept, runs of empty lines are one', () {
    const lrc = '[00:01.00]A\n[00:02.00]B\n\n\n[Chorus]\n[00:03.00]C\n[00:04.00]\n[00:05.00]D\n';
    expect(LrcPlainText.of(lrc), 'A\nB\n\n[Chorus]\nC\n\nD');
  });

  test('same-timestamp translations stay right after their line', () {
    const lrc = '[00:01.00]Hola\n[00:01.00]Hello\n[00:02.00]Adios\n[00:02.00]Bye';
    expect(LrcPlainText.of(lrc), 'Hola\nHello\nAdios\nBye');
  });

  test('a translation written as its own block keeps only the first block headers', () {
    const lrc = '[Verse]\n[00:01.00]Hola\n[00:02.00]Adios\n\n[Verse]\n[00:01.00]Hello\n[00:02.00]Bye';
    expect(LrcPlainText.of(lrc), '[Verse]\nHola\nHello\nAdios\nBye');
  });

  test('double spaced files lose their empty lines', () {
    const lrc = '[00:01.00]A\n\n[00:02.00]B\n\n[00:03.00]C\n';
    expect(LrcPlainText.of(lrc), 'A\nB\nC');
  });

  test('word synced gaps add no empty lines', () {
    const lrc = '[00:01.00]<00:01.00>A <00:01.50>a <00:02.00>\n[00:09.00]<00:09.00>B <00:09.50>b <00:10.00>';
    expect(LrcPlainText.of(lrc), 'A a\nB b');
  });

  test('srt', () {
    const srt = '1\n00:00:01,000 --> 00:00:02,000\nFirst\n\n2\n00:00:03,000 --> 00:00:04,000\nSecond\n';
    expect(LrcPlainText.of(srt), 'First\nSecond');
  });

  test('plain lyrics are not lrc', () {
    expect(LrcPlainText.of('just text\nmore text'), null);
  });
}
