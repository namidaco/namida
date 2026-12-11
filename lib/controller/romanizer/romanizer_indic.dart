// by claude
part of 'romanizer_engine.dart';

/// devanagari (hindi, marathi) & gurmukhi (punjabi) in the casual latin people write lyrics in (`pyaar`, `main hoon`).
/// both blocks share one layout, so the tables are indexed by the offset inside the block.
abstract final class _IndicRomanizer {
  static const blocksStart = 0x0900;
  static const blocksEnd = 0x0A80;
  static const _gurmukhiStart = 0x0A00;
  static const _blockMask = 0x7F;

  static const _kUnknown = 0;
  static const _kConsonant = 1;
  static const _kVowel = 2;
  static const _kVowelSign = 3;
  static const _kVirama = 4;
  static const _kNasal = 5;
  static const _kVisarga = 6;
  static const _kNukta = 7;
  static const _kAddak = 8;
  static const _kSymbol = 9;
  static const _kSilent = 10;

  static const _devanagariKinds = <int>[
    _kNasal, _kNasal, _kNasal, _kVisarga, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, //
    _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant,
    _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant,
    _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kVowelSign, _kVowelSign, _kNukta, _kSilent, _kVowelSign, _kVowelSign,
    _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVowelSign, _kVirama, _kVowelSign, _kVowelSign,
    _kSymbol, _kSilent, _kSilent, _kSilent, _kSilent, _kVowelSign, _kVowelSign, _kVowelSign, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant,
    _kVowel, _kVowel, _kVowelSign, _kVowelSign, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol, _kSymbol,
    _kSymbol, _kSilent, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kVowel, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kConsonant, _kSilent, _kConsonant, _kConsonant,
  ];

  static const _devanagariRomans = <String>[
    '', '', '', '', 'a', 'a', 'aa', 'i', 'ee', 'u', 'oo', 'ri', 'li', 'e', 'e', 'e', //
    'ai', 'o', 'o', 'o', 'au', 'k', 'kh', 'g', 'gh', 'n', 'ch', 'chh', 'j', 'jh', 'n', 't',
    'th', 'd', 'dh', 'n', 't', 'th', 'd', 'dh', 'n', 'n', 'p', 'ph', 'b', 'bh', 'm', 'y',
    'r', 'r', 'l', 'l', 'l', 'v', 'sh', 'sh', 's', 'h', 'e', 'oo', '', '', 'aa', 'i',
    'ee', 'u', 'oo', 'ri', 'ri', 'e', 'e', 'e', 'ai', 'o', 'o', 'o', 'au', '', 'e', 'au',
    'om', '', '', '', '', 'e', 'u', 'oo', 'q', 'kh', 'gh', 'z', 'd', 'dh', 'f', 'y',
    'ri', 'li', 'li', 'li', '.', '.', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
    '.', '', 'a', 'o', 'oo', 'au', 'u', 'oo', 'd', 'zh', 'y', 'g', 'j', '', 'd', 'b',
  ];

  /// tippi, addak, iri, ura, ek onkar, yakash, abbreviation sign.
  static final _gurmukhiKinds = List<int>.of(_devanagariKinds)..setAll(0x70, const [_kNasal, _kAddak, _kVowel, _kVowel, _kSymbol, _kSilent, _kSymbol]);
  static final _gurmukhiRomans = List<String>.of(_devanagariRomans)..setAll(0x72, const ['i', 'u', 'ik onkar', '', '.']);

  static const _nuktaFlag = 0x100;
  static const _ja = 0x1C;
  static const _nya = 0x1E;
  static const _n = 0x6E;
  static const _m = 0x6D;
  static const _p = 0x70;
  static const _b = 0x62;

  static const _inherentVowel = -1;
  static const _noVowel = -2;

  static const _noCoda = 0;
  static const _nasalCoda = 1;
  static const _visargaCoda = 2;
  static const _geminationCoda = 3;

  static var _consonants = Int32List(64);
  static var _onsetStarts = Int32List(64);
  static var _onsetLengths = Int32List(64);
  static var _vowels = Int32List(64);
  static var _codas = Int32List(64);

  /// [codeUnit] must be within [blocksStart] and [blocksEnd].
  static int scriptOfCodeUnitInBlocks(int codeUnit) {
    if (codeUnit < 0x0980) return RomanizerEngine._devanagari;
    if (codeUnit >= _gurmukhiStart) return RomanizerEngine._gurmukhi;
    return 0;
  }

  static String romanize(String text, int enabledScripts) {
    final buffer = StringBuffer();
    final length = text.length;
    var i = 0;
    while (i < length) {
      final c = text.codeUnitAt(i);
      final isInBlocks = c >= blocksStart && c < blocksEnd;
      final script = isInBlocks ? scriptOfCodeUnitInBlocks(c) & enabledScripts : 0;
      if (script == 0) {
        buffer.writeCharCode(c);
        i++;
        continue;
      }
      final isGurmukhi = script == RomanizerEngine._gurmukhi;
      final blockStart = isGurmukhi ? _gurmukhiStart : blocksStart;
      final kinds = isGurmukhi ? _gurmukhiKinds : _devanagariKinds;
      final romans = isGurmukhi ? _gurmukhiRomans : _devanagariRomans;
      final offset = c - blockStart;
      final kind = kinds[offset];
      if (kind == _kSymbol) {
        buffer.write(romans[offset]);
        i++;
      } else if (kind == _kUnknown) {
        buffer.writeCharCode(c);
        i++;
      } else {
        i = _romanizeWord(text, i, blockStart, kinds, romans, buffer);
      }
    }
    return buffer.toString();
  }

  /// returns the index after the word.
  static int _romanizeWord(String text, int start, int blockStart, List<int> kinds, List<String> romans, StringBuffer buffer) {
    final length = text.length;
    final maxSyllables = length - start;
    if (_vowels.length < maxSyllables) {
      final capacity = maxSyllables * 2;
      _consonants = Int32List(capacity);
      _onsetStarts = Int32List(capacity);
      _onsetLengths = Int32List(capacity);
      _vowels = Int32List(capacity);
      _codas = Int32List(capacity);
    }
    final consonants = _consonants;
    final onsetStarts = _onsetStarts;
    final onsetLengths = _onsetLengths;
    final vowels = _vowels;
    final codas = _codas;

    var consonantsCount = 0;
    var count = 0;
    var isAfterVirama = false;
    var i = start;
    for (; i < length; i++) {
      final c = text.codeUnitAt(i);
      // -- zwj & zwnj only pick the glyph form
      if (c == 0x200C || c == 0x200D) continue;
      final offset = c - blockStart;
      if (offset < 0 || offset > _blockMask) break;
      final kind = kinds[offset];
      final last = count - 1;
      if (kind == _kConsonant) {
        consonants[consonantsCount++] = offset;
        if (isAfterVirama) {
          onsetLengths[last]++;
          vowels[last] = _inherentVowel;
        } else {
          onsetStarts[count] = consonantsCount - 1;
          onsetLengths[count] = 1;
          vowels[count] = _inherentVowel;
          codas[count] = _noCoda;
          count++;
        }
        isAfterVirama = false;
      } else if (kind == _kVowel || (kind == _kVowelSign && count == 0)) {
        onsetStarts[count] = consonantsCount;
        onsetLengths[count] = 0;
        vowels[count] = offset;
        codas[count] = _noCoda;
        count++;
        isAfterVirama = false;
      } else if (kind == _kVowelSign) {
        vowels[last] = offset;
        isAfterVirama = false;
      } else if (kind == _kVirama) {
        if (count > 0 && vowels[last] == _inherentVowel && codas[last] == _noCoda) {
          vowels[last] = _noVowel;
          isAfterVirama = true;
        }
      } else if (kind == _kNukta) {
        if (consonantsCount > 0) consonants[consonantsCount - 1] |= _nuktaFlag;
      } else if (kind == _kNasal) {
        if (count > 0) codas[last] = _nasalCoda;
      } else if (kind == _kVisarga) {
        if (count > 0) codas[last] = _visargaCoda;
      } else if (kind == _kAddak) {
        if (count > 0) codas[last] = _geminationCoda;
      } else if (kind != _kSilent) {
        break;
      }
    }

    _dropSilentVowels(count);
    final isGurmukhi = blockStart == _gurmukhiStart;
    _writeSyllables(count, romans, isGurmukhi, buffer);
    return i;
  }

  /// the inherent `a` is silent at the end of a word & between two consonants that each carry a vowel (`samajhna`, not `samajhanaa`).
  /// right to left, a dropped one keeps the next one to its left (`kamal`).
  static void _dropSilentVowels(int count) {
    if (count < 2) return;
    final onsetLengths = _onsetLengths;
    final vowels = _vowels;
    final codas = _codas;
    final last = count - 1;
    if (vowels[last] == _inherentVowel && onsetLengths[last] > 0 && codas[last] == _noCoda) vowels[last] = _noVowel;
    for (var k = last - 1; k >= 1; k--) {
      if (vowels[k] != _inherentVowel || onsetLengths[k] != 1 || codas[k] != _noCoda) continue;
      final previousCoda = codas[k - 1];
      final isPreviousOpen = vowels[k - 1] != _noVowel && (previousCoda == _noCoda || previousCoda == _geminationCoda);
      final isNextVoicedConsonant = onsetLengths[k + 1] == 1 && vowels[k + 1] != _noVowel;
      if (isPreviousOpen && isNextVoicedConsonant) vowels[k] = _noVowel;
    }
  }

  static void _writeSyllables(int count, List<String> romans, bool isGurmukhi, StringBuffer buffer) {
    final consonants = _consonants;
    final onsetStarts = _onsetStarts;
    final onsetLengths = _onsetLengths;
    final vowels = _vowels;
    final codas = _codas;
    final last = count - 1;
    for (var k = 0; k < count; k++) {
      final onsetStart = onsetStarts[k];
      final onsetEnd = onsetStart + onsetLengths[k];
      var m = onsetStart;
      while (m < onsetEnd) {
        final consonant = consonants[m];
        final hasNextInOnset = m + 1 < onsetEnd;
        final nextConsonant = hasNextInOnset ? consonants[m + 1] : -1;
        if (consonant == _ja && nextConsonant == _nya) {
          buffer.write('gy');
          m += 2;
          continue;
        }
        final roman = _consonantRomanOf(consonant, romans);
        final isDoubled = hasNextInOnset && _consonantRomanOf(nextConsonant, romans).startsWith(roman);
        buffer.write(isDoubled ? roman[0] : roman);
        m++;
      }

      final vowel = vowels[k];
      final coda = codas[k];
      final hasNext = k < last;
      final nextHasConsonant = hasNext && onsetLengths[k + 1] > 0;
      if (vowel != _noVowel) {
        final roman = vowel == _inherentVowel ? 'a' : romans[vowel];
        final isBeforeVowel = hasNext && !nextHasConsonant && coda == _noCoda;
        if (isBeforeVowel) {
          final nextVowelRoman = romans[vowels[k + 1]];
          final joinedRoman = _vowelBeforeVowelOf(roman, nextVowelRoman);
          buffer.write(joinedRoman);
        } else {
          final isWordEnd = !hasNext && (count > 1 || onsetEnd > onsetStart);
          if (!isWordEnd) {
            buffer.write(roman);
          } else if (coda == _nasalCoda) {
            final nasalEnding = _wordEndNasalVowelOf(roman, isGurmukhi);
            buffer.write(nasalEnding);
            continue;
          } else {
            final ending = coda == _noCoda ? _wordEndVowelOf(roman) : roman;
            buffer.write(ending);
          }
        }
      }

      if (coda == _noCoda) continue;
      final nextRoman = nextHasConsonant ? _consonantRomanOf(consonants[onsetStarts[k + 1]], romans) : '';
      if (coda == _nasalCoda) {
        final nextFirstLetter = nextRoman.isEmpty ? 0 : nextRoman.codeUnitAt(0);
        final isBeforeNasal = nextFirstLetter == _n || nextFirstLetter == _m;
        final isBeforeLabial = nextFirstLetter == _p || nextFirstLetter == _b;
        if (!isBeforeNasal) buffer.write(isBeforeLabial ? 'm' : 'n');
      } else if (coda == _visargaCoda) {
        buffer.write('h');
      } else if (coda == _geminationCoda && nextRoman.isNotEmpty) {
        // -- `chalde`, not `challde`
        final isNextInCluster = k + 1 < last && vowels[k + 1] == _noVowel;
        if (!isNextInCluster) buffer.write(nextRoman[0]);
      }
    }
  }

  /// a `y` joins vowels, `challiye`, `lambiyaan`, `gaye`.
  static String _vowelBeforeVowelOf(String roman, String nextRoman) {
    if (roman == 'i' || roman == 'ee') return 'iy';
    if (nextRoman != 'e') return roman;
    if (roman == 'a') return 'ay';
    if (roman == 'aa') return 'aay';
    return roman;
  }

  static String _consonantRomanOf(int consonant, List<String> romans) {
    if (consonant & _nuktaFlag == 0) return romans[consonant];
    final base = consonant & _blockMask;
    return switch (base) {
      0x15 => 'q',
      0x17 => 'gh',
      0x1C => 'z',
      0x2B => 'f',
      0x38 => 'sh',
      _ => romans[base],
    };
  }

  /// `mera`, `kabhi`, `tu`.
  static String _wordEndVowelOf(String roman) {
    return switch (roman) {
      'aa' => 'a',
      'ee' => 'i',
      'oo' => 'u',
      _ => roman,
    };
  }

  /// `haan`, `nahin`, `mein`, `hoon`, but `mainu` in punjabi.
  static String _wordEndNasalVowelOf(String roman, bool isGurmukhi) {
    return switch (roman) {
      'a' => 'an',
      'aa' => 'aan',
      'i' || 'ee' => 'in',
      'u' => 'un',
      'oo' => isGurmukhi ? 'u' : 'oon',
      'e' => 'ein',
      'ai' => 'ain',
      'o' => 'on',
      'au' => 'aun',
      'ri' => 'rin',
      'li' => 'lin',
      _ => roman,
    };
  }
}
