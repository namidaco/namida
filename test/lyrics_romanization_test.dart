// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lrc/lrc.dart';

import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/romanizer/romanizer.dart';
import 'package:namida/controller/romanizer/romanizer_engine.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';

void main() {
  late Directory dir;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_romanization_test');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
    settings.romanizeLyrics.save(true);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  List<String> displayedLines(String content) {
    final lrc = Lrc.parse(content);
    final romanizer = Romanizer.inst.lyricsRomanizer(lrc);
    final ui = lrc.forUiDisplay(0, romanizer: romanizer);
    return ui.uiLyricsLines.map((e) => e.readableText).where((e) => e.isNotEmpty).toList();
  }

  test('a line shipping its own romanization gets no generated copy', () {
    expect(displayedLines('[00:01.00]きみのなは\n[00:01.00]kimi no na wa'), ['きみのなは', 'kimi no na wa']);
  });

  test('long vowels written as macrons still count as the same romanization', () {
    expect(displayedLines('[00:01.00]とうきょう\n[00:01.00]Tōkyō'), ['とうきょう', 'Tōkyō']);
  });

  test('a translation sharing the timestamp keeps the generated romanization', () {
    expect(displayedLines('[00:01.00]さくら\n[00:01.00]cherry blossoms'), ['さくら', 'sakura', 'cherry blossoms']);
  });

  test('lines without siblings are romanized', () {
    expect(displayedLines('[00:01.00]さくら\n[00:05.00]hello'), ['さくら', 'sakura', 'hello']);
  });

  test('the same text is skipped only where its romanization ships with it', () {
    expect(displayedLines('[00:01.00]さくら\n[00:01.00]sakura\n[00:05.00]さくら'), ['さくら', 'sakura', 'さくら', 'sakura']);
  });

  test('a romanization with extra text still counts', () {
    const romaji = 'Akaku tokekonda jouzai (Tu-ru-ru, tu-ru-ru-ru, tu)';
    expect(displayedLines('[00:01.00]あかくとけこんだじょうざい\n[00:01.00]$romaji'), ['あかくとけこんだじょうざい', romaji]);
  });

  test('latin words of the line itself can be left out of its romanization', () {
    expect(displayedLines('[00:01.00]ひいろにそまって (of destiny)\n[00:01.00]Hi-iro ni somatte'), ['ひいろにそまって (of destiny)', 'Hi-iro ni somatte']);
  });

  test('one romanization can cover several lines', () {
    const romaji = 'yokou shimamatou shujin famu-fataru';
    expect(displayedLines('[00:01.00]よこじままとう\n[00:01.00]しゅうじんファム・ファタール\n[00:01.00]$romaji'), ['よこじままとう', 'しゅうじんファム・ファタール', romaji]);
  });

  test('characters left unromanized match any reading', () {
    expect(displayedLines('[00:01.00]いわかんが殘業している\n[00:01.00]miagan ga zangyo shiteiru'), ['いわかんが殘業している', 'miagan ga zangyo shiteiru']);
  });

  test('a long translation keeps the generated romanization', () {
    const translation = 'I was calling your name, over and over again';
    expect(displayedLines('[00:01.00]きみのなまえをよんでいた\n[00:01.00]$translation'), ['きみのなまえをよんでいた', 'kiminonamaewoyondeita', translation]);
  });

  test('lyrics romanizing most lines get no generated copy on lines that failed to match', () {
    const lrc = '[00:01.00]さくら\n[00:01.00]sakura\n[00:02.00]きみのなは\n[00:02.00]kimi no na wa\n[00:03.00]あした\n[00:03.00]asu';
    expect(displayedLines(lrc), ['さくら', 'sakura', 'きみのなは', 'kimi no na wa', 'あした', 'asu']);
  });

  test('lyrics translating most lines keep the generated romanization', () {
    const lrc = '[00:01.00]さくら\n[00:01.00]sakura\n[00:02.00]あした\n[00:02.00]tomorrow\n[00:03.00]そら\n[00:03.00]sky';
    expect(displayedLines(lrc), ['さくら', 'sakura', 'あした', 'ashita', 'tomorrow', 'そら', 'sora', 'sky']);
  });

  test('a romanization written inside the line itself counts', () {
    expect(displayedLines('[00:01.00]かたくさいかいを (kataku saikai o)\n[00:05.00]さくら'), ['かたくさいかいを (kataku saikai o)', 'さくら', 'sakura']);
  });

  test('latin words of a line never count as its own romanization', () {
    expect(displayedLines('[00:01.00]oh yeah ぼくは'), ['oh yeah ぼくは', 'oh yeah bokuha']);
  });

  test('a sibling mixing japanese with the romanization still counts', () {
    const sibling = 'いturururu (kataku saikai o)';
    expect(displayedLines('[00:01.00]かたくさいかいを\n[00:01.00]$sibling\n[00:05.00]さくら'), ['かたくさいかいを', sibling, 'iturururu (kataku saikai o)', 'さくら', 'sakura']);
  });

  test('kana next to kanji gets no half romanized copy without the dictionary', () {
    const lrc = '[00:01.00]逃げ出した僕の青さの\n[00:02.00]さくら\n[00:03.00]사랑\n[00:03.00]愛';
    expect(displayedLines(lrc), ['逃げ出した僕の青さの', 'さくら', 'sakura', '사랑', 'sarang', '愛']);
  });

  test('latin synced lyrics get no romanizer', () {
    expect(Romanizer.inst.lyricsRomanizer(Lrc.parse('[00:01.00]hello\n[00:02.00]world')), null);
  });

  group('plain lyrics', () {
    List<(String, bool)> segments(String text) {
      final segments = Romanizer.inst.plainLyricsSegments(LrcText.fromText(text));
      return segments.map((e) => (e.text, e.isRomanized)).toList();
    }

    test('latin text gets no segments', () {
      expect(segments('hello\nworld'), isEmpty);
    });

    test('each romanizable line gets its romanized line below', () {
      expect(segments('さくら\nhello\nそら'), [('さくら\n', false), ('sakura\n', true), ('hello\nそら', false), ('\nsora', true)]);
    });

    test('crlf line breaks are kept', () {
      expect(segments('さくら\r\nhello'), [('さくら\r\n', false), ('sakura\r\n', true), ('hello', false)]);
    });

    test('romaji alternating with the lines gets none', () {
      expect(segments('さくら\nsakura\nきみのなは\nkimi no na wa\nあした\nasu'), isEmpty);
    });

    test('a romaji block after the lines gets none', () {
      expect(segments('さくら\nきみのなは\nあした\n\nsakura\nkimi no na wa\nasu'), isEmpty);
    });

    test('a translation keeps every romanized line', () {
      expect(segments('さくら\ncherry blossoms\nそら\nsky'), [('さくら\n', false), ('sakura\n', true), ('cherry blossoms\nそら\n', false), ('sora\n', true), ('sky', false)]);
    });

    test('romaji elsewhere in a translated text never removes a romanized line', () {
      const text = 'さくら\ncherry blossoms\nそら\nsora\nあした\ntomorrow';
      expect(segments(text), [('さくら\n', false), ('sakura\n', true), ('cherry blossoms\nそら\n', false), ('sora\n', true), ('sora\nあした\n', false), ('ashita\n', true), ('tomorrow', false)]);
    });

    test('a line carrying its own romaji gets no copy', () {
      const line = 'かたくさいかいを (kataku saikai o)';
      expect(segments('$line\nさくら\nそら'), [('$line\nさくら\n', false), ('sakura\n', true), ('そら', false), ('\nsora', true)]);
    });

    test('latin words of a line never count as its own romaji', () {
      expect(segments('oh yeah ぼくは'), [('oh yeah ぼくは', false), ('\noh yeah bokuha', true)]);
    });
  });

  group('script toggles', () {
    const samples = <RomanizationScript, (String, String)>{
      RomanizationScript.japanese: ('さくら', 'sakura'),
      RomanizationScript.korean: ('안녕', 'annyeong'),
      RomanizationScript.greek: ('Γεια', 'Geia'),
      RomanizationScript.cyrillic: ('Привет', 'Privet'),
      RomanizationScript.armenian: ('Բարեւ', 'Barew'),
      RomanizationScript.georgian: ('გამარჯობა', 'gamarjoba'),
      RomanizationScript.devanagari: ('दिल', 'dil'),
      RomanizationScript.gurmukhi: ('ਪੱਕਾ', 'pakka'),
    };
    final text = samples.values.map((e) => e.$1).join(' ');

    String romanizeWithout(List<RomanizationScript> disabled, String text, {bool chinese = false}) {
      final engine = RomanizerEngine()..setDisabledScripts(disabled);
      return engine.romanize(text, chinese: chinese);
    }

    test('every script is romanized by default', () {
      final expected = samples.values.map((e) => e.$2).join(' ');
      expect(romanizeWithout(const [], text), expected);
    });

    for (final script in samples.keys) {
      test('a disabled ${script.name} keeps only its own text', () {
        final expected = samples.entries.map((e) => e.key == script ? e.value.$1 : e.value.$2).join(' ');
        expect(romanizeWithout([script], text), expected);
      });
    }

    test('everything disabled returns the same text', () {
      final romanized = romanizeWithout(RomanizationScript.values, text);
      expect(identical(romanized, text), true);
    });

    test('disabled japanese keeps kana and the han next to it, chinese lyrics too', () {
      const japanese = 'さくら東京';
      expect(romanizeWithout(const [RomanizationScript.japanese], japanese, chinese: true), japanese);
    });

    test('disabled chinese keeps kana romanized', () {
      expect(romanizeWithout(const [RomanizationScript.chinese], 'さくら', chinese: true), 'sakura');
    });
  });

  group('devanagari & gurmukhi', () {
    final engine = RomanizerEngine();

    const words = <String, String>{
      'दिल': 'dil', 'प्यार': 'pyaar', 'कमल': 'kamal', 'अपना': 'apna', 'सपने': 'sapne', 'समझना': 'samajhna', 'रहना': 'rahna', //
      'मोहब्बत': 'mohabbat', 'इश्क़': 'ishq', 'दर्द': 'dard', 'धड़कन': 'dhadkan',
      'अंदर': 'andar', 'अंबर': 'ambar', 'ज्ञान': 'gyaan', 'नमस्ते': 'namaste', 'क्या': 'kya', 'कभी': 'kabhi', 'तू': 'tu',
      'हाँ': 'haan', 'नहीं': 'nahin', 'में': 'mein', 'आँखें': 'aankhein', 'हूँ': 'hoon', 'भाई': 'bhaai', 'आ': 'aa', 'न': 'na',
      'दुःख': 'duhkh', 'झिंगाट': 'jhingaat', 'अप्सरा': 'apsara', 'अच्छा': 'acchha', 'सच्चा': 'saccha', 'मैंने': 'maine', 'चंपा': 'champa',
      'बताए': 'bataaye', 'गए': 'gaye', 'जाइए': 'jaaiye',
      'ਦਿਲ': 'dil', 'ਪੱਕਾ': 'pakka', 'ਗੱਲ': 'gall', 'ਮੁੰਡੇ': 'munde', 'ਸੋਹਣਾ': 'sohna', 'ਕੁੜੀ': 'kudi', 'ਪਿਆਰ': 'piyaar', 'ਖ਼ਾਬ': 'khaab',
      'ਚੱਲੀਏ': 'challiye', 'ਚੱਲਦੇ': 'chalde', 'ਉੱਡਦੇ': 'udde', 'ਸੱਜਣਾ': 'sajna', 'ਅੱਖਰ': 'akkhar', 'ਲੰਬੀਆਂ': 'lambiyaan', 'ਮੁੰਡਿਆਂ': 'mundiyaan',
      'ਮੈਨੂੰ': 'mainu', 'ਤੂੰ': 'tu',
    };
    for (final MapEntry(key: word, value: romanized) in words.entries) {
      test('$word is $romanized', () => expect(engine.romanize(word), romanized));
    }

    test('a nukta reads the same written apart or precomposed', () {
      expect(engine.romanize('\u091C\u093C\u093F\u0902\u0926\u0917\u0940'), 'zindagi');
      expect(engine.romanize('\u095B\u093F\u0902\u0926\u0917\u0940'), 'zindagi');
    });

    test('lines keep spaces, latin words, digits and dandas', () {
      expect(engine.romanize('मैं हूँ तेरा दिल।'), 'main hoon tera dil.');
      expect(engine.romanize('oh दिल २०२४'), 'oh dil 2024');
    });

    test('stray marks without a letter before them end', () {
      expect(engine.romanize('ा ् ं'), 'aa  ');
    });

    test('a hinglish line sharing the timestamp gets no generated copy', () {
      expect(displayedLines('[00:01.00]तेरा प्यार\n[00:01.00]Tera pyar'), ['तेरा प्यार', 'Tera pyar']);
    });
  });
}
