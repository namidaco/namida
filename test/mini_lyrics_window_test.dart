// by claude
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lrc/lrc.dart';

import 'package:namida/class/color_m.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/lang.dart';
import 'package:namida/class/lyrics_style.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/pip_controller.dart';
import 'package:namida/controller/platform/window_manager/window_manager.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/settings_search_controller.dart';
import 'package:namida/controller/subtitles_controller.dart';
import 'package:namida/controller/window_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/lyrics_lrc_parsed_view.dart';
import 'package:namida/ui/dialogs/color_picker_dialog.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/lyrics_karaoke_text.dart';
import 'package:namida/ui/widgets/lyrics_settings.dart';
import 'package:namida/ui/widgets/mini_lyrics_window.dart';
import 'package:namida/ui/widgets/pip_view.dart';
import 'package:namida/ui/widgets/simple_lyrics_line.dart';
import 'package:namida/ui/widgets/subtitle_overlay.dart';

void main() {
  late Directory root;
  final windowActions = <String>[];
  final sizes = <Size>[];

  const lyrics = '[00:01.00]first\n[00:01.00]translation\n[00:02.00]second\n[00:03.00]\n[00:04.00]third\n[00:05.00]last';
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Dimensions.inst.availableAppContentWidth = 800.0;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(WindowController.instance, isNotNull);
    debugDefaultTargetPlatformOverride = null;
    root = Directory.systemTemp.createTempSync('namida_mini_lyrics');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Directory(AppDirs.PALETTES).createSync(recursive: true);
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
  });

  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } on PathAccessException {
      // -- settings writes can still hold the files
    }
  });

  setUp(() {
    sizes.clear();
    windowActions.clear();
    NamidaWindowManager.isMiniLyricsMode.value = true;
    Lyrics.inst.currentLyricsLRC.value = LrcParser.parse(lyrics);
    Player.inst.partyShowPosition(1100);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.byType(MiniLyricsWindow)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    addTearDown(mouse.removePointer);
  }

  Future<void> expand(WidgetTester tester) async {
    await hover(tester);
    expect(find.byIcon(Broken.setting_4), findsNothing);
    expect(find.byIcon(Broken.maximize_3), findsOneWidget);
    await tester.tap(find.byIcon(Broken.more));
    await tester.pump();
  }

  Future<void> pump(WidgetTester tester, {Size size = NamidaWindowManager.kMiniLyricsDefaultSize, bool editor = false, Widget child = const MiniLyricsWindow()}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async {
        switch (call.method) {
          case 'startDragging':
          case 'startResizing':
          case 'setIgnoreMouseEvents':
            windowActions.add(call.method);
          case 'getBounds':
            return {'x': 10.0, 'y': 10.0, 'width': size.width, 'height': size.height};
          case 'setBounds':
            sizes.add(Size(call.arguments['width'], call.arguments['height']));
          case 'isFullScreen':
          case 'isMaximized':
          case 'isMinimized':
            return false;
        }
        return null;
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.leanflutter.plugins/screen_retriever'),
      (call) async {
        if (call.method == 'getCursorScreenPoint') windowActions.add(call.method);
        return const {
          'displays': [
            {
              'id': 'test',
              'size': {'width': 1920.0, 'height': 1080.0},
            },
          ],
        };
      },
    );
    final theme = AppThemes.inst.getAppTheme(const Color(0xFF4577AA), true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: Material(
            child: ObxO(
              rx: NamidaWindowManager.isMiniLyricsMode,
              builder: (context, mini) => !mini
                  ? const SizedBox.shrink()
                  : Center(
                      child: SizedBox(
                        width: size.width,
                        height: size.height,
                        child: child,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    if (editor) {
      await expand(tester);
      await tester.tap(find.byIcon(Broken.setting_4));
      await settle(tester);
      expect(NamidaWindowManager.isMiniLyricsMode.value, isFalse);
    }
  }

  final active = find.byType(LyricsKaraokeText);
  String current(WidgetTester tester) => tester.widget<LyricsKaraokeText>(active).line.readableText;

  test('every lyrics view, layout and effect has a distinct translation', () {
    expect(LyricsView.values.map((view) => view.toText()), ['Simple line', 'Normal view', 'Expanded view', lang.miniLyricsWindow]);
    expect(MiniLyricsLayout.values.map((layout) => layout.toText()), ['Current line', 'Current + next', 'Alternating', 'Scrolling']);
    final effects = LyricsEffect.values.map((effect) => effect.toText()).toSet();
    expect(effects, hasLength(LyricsEffect.values.length));
    expect(effects, isNot(contains(lang.effects)));
    expect(effects, isNot(contains(lang.karaoke)));
    final english = lang.glow;
    addTearDown(() => Language.inst.update(language: NamidaLanguage.fromCode('en')));
    Language.inst.update(language: NamidaLanguage.fromCode('es'));
    expect(LyricsEffect.glow.toText(), lang.glow);
    expect(lang.glow, isNot(english));
    expect(MiniLyricsLayout.currentAndNext.toText(), isNotEmpty);
  });

  test('returning one text control to its default keeps the other overrides', () {
    const defaults = LyricsStyle(scale: 1.0, weight: 600, align: TextAlign.center, spacing: 1.3);
    const original = LyricsStyle(scale: 1.2, weight: 800, align: TextAlign.center, spacing: 1.1, active: LyricsColor.artwork);
    final scaled = original.copyWith(defaults: defaults, scale: 1.0);
    expect(scaled.scale, isNull);
    expect(scaled.weight, 800);
    expect(scaled.align, TextAlign.center);
    final reset = scaled.copyWith(defaults: defaults, weight: 600, spacing: 1.3, align: TextAlign.center);
    expect(reset.hasText, isFalse);
    expect(reset.active, LyricsColor.artwork);
    expect(reset.toJson(), original.resetText().toJson());
  });

  test('active color temporarily overrides accent tint without losing the selected effects', () {
    final effects = LyricsEffects.of(const [LyricsEffect.accentTint, LyricsEffect.glow]);
    for (final active in const [LyricsColor.auto, LyricsColor.artwork, LyricsColor.fixed(Colors.red)]) {
      final style = LyricsStyle(active: active);
      expect(effects.forStyle(style).contains(LyricsEffect.accentTint), active == LyricsColor.auto);
      expect(effects.forStyle(style).contains(LyricsEffect.glow), isTrue);
      expect(effects.forStyle(style.copyWith(active: LyricsColor.auto)), effects);
    }
  });

  test('mini lyrics and the other views round trip independently', () async {
    final file = File(AppPaths.SETTINGS);
    const mini = MiniLyricsSettings(
      style: LyricsStyle(
        scale: 1.25,
        weight: 700,
        align: TextAlign.right,
        spacing: 1.5,
        active: LyricsColor.artwork,
        inactive: LyricsColor.fixed(Color(0xFF123456)),
        shadow: true,
        outline: true,
      ),
      layout: MiniLyricsLayout.alternating,
      hideControls: true,
      background: LyricsColor.fixed(Color(0xFF667788)),
      opacity: 0.0,
      radius: 10,
      border: false,
      effects: [LyricsEffect.glow],
    );
    settings.miniLyrics.save(mini);
    settings.lyricsEffectsLine.replace(const [LyricsEffect.glow]);
    expect(settings.buildJson().keys.where((k) => k.startsWith('miniLyrics')), ['miniLyrics']);
    for (final view in [LyricsView.simpleLine, LyricsView.normal, LyricsView.expanded]) {
      settings.saveLyricsStyle(view, LyricsStyle(weight: 300 + 100 * view.index));
    }
    final encoded = settings.buildJson();
    expect(encoded['lyricsEffectsLine'], contains('glow'));
    file.writeAsStringSync(jsonEncode(encoded));
    settings.miniLyrics.reset();
    settings.lyricsStyles.reset();
    await settings.prepareSettingsFile();
    expect(settings.miniLyrics.value.toJson(), mini.toJson());
    expect(settings.lyricsEffectsLine.value, [LyricsEffect.glow]);
    expect(settings.lyricsStyleR(LyricsView.simpleLine).weight, 300);
    expect(settings.lyricsStyleR(LyricsView.normal).weight, 400);
    expect(settings.lyricsStyleR(LyricsView.expanded).weight, 500);
    settings.miniLyrics.reset();
    settings.lyricsStyles.reset();
    settings.lyricsEffectsLine.reset();
    expect(settings.buildJson(), isNot(contains('miniLyrics')));
    expect(settings.buildJson(), isNot(contains('lyricsStyles')));
  }, skip: !isDesktop);

  testWidgets('alternating rows stay in place across gaps and seeks', (tester) async {
    settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: MiniLyricsLayout.alternating));
    await pump(tester);
    expect(current(tester), 'first');
    expect(find.text('translation'), findsOneWidget);
    final secondY = tester.getCenter(find.text('second')).dy;
    expect(secondY, greaterThan(tester.getCenter(active).dy));

    Player.inst.partyShowPosition(2200);
    await settle(tester);
    expect(current(tester), 'second');
    expect(tester.getCenter(active).dy, closeTo(secondY, 1.0));
    final thirdY = tester.getCenter(find.text('third')).dy;
    expect(thirdY, lessThan(secondY));

    Player.inst.partyShowPosition(3100);
    await settle(tester);
    expect(active, findsNothing);
    expect(tester.getCenter(find.text('third')).dy, thirdY);
    Player.inst.partyShowPosition(4200);
    await settle(tester);
    expect(current(tester), 'third');
    expect(tester.getCenter(active).dy, closeTo(thirdY, 1.0));

    Player.inst.partyShowPosition(5200);
    await settle(tester);
    expect(current(tester), 'last');
    expect(find.text('third'), findsNothing);
    Player.inst.partyShowPosition(1100);
    await settle(tester);
    expect(current(tester), 'first');
    expect(tester.getCenter(find.text('second')).dy, secondY);
  });

  testWidgets('word timing keeps the upcoming lyric across a vocal gap', (tester) async {
    settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: MiniLyricsLayout.alternating));
    Lyrics.inst.currentLyricsLRC.value = LrcParser.parse(
      '[00:01.00]<00:01.00>one <00:01.50>two<00:02.00>\n[bg:<00:01.10>ooh<00:01.70>]\n[00:09.00]<00:09.00>three <00:09.50>four<00:10.00>',
    );
    await pump(tester);
    expect(current(tester), 'one two');
    expect(find.text('ooh'), findsNothing);
    final nextY = tester.getCenter(find.text('three four')).dy;
    Player.inst.partyShowPosition(5000);
    await settle(tester);
    expect(active, findsNothing);
    expect(tester.getCenter(find.text('three four')).dy, nextY);
    Player.inst.partyShowPosition(9100);
    await settle(tester);
    expect(current(tester), 'three four');
    expect(tester.getCenter(active).dy, closeTo(nextY, 1.0));
  });

  testWidgets('a background vocal starting with the next line never replaces it', (tester) async {
    const ttml =
        '<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>'
        '<p begin="1.0" end="4.0"><span begin="1.0" end="2.9">first</span><span ttm:role="x-bg"><span begin="3.0" end="4.0">ooh</span></span></p>'
        '<p begin="3.0" end="4.9"><span begin="3.0" end="4.9">main</span></p>'
        '<p begin="5.0" end="6.0"><span begin="5.0" end="6.0">after</span></p>'
        '</div></body></tt>';
    final lrc = TtmlParser.parse(ttml);
    expect(lrc.lyrics.map((line) => line.readableText), ['first', 'ooh', 'main', 'after']);
    Lyrics.inst.currentLyricsLRC.value = lrc;
    Player.inst.partyShowPosition(3300);
    await pump(tester);
    for (final layout in MiniLyricsLayout.values) {
      settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: layout));
      await settle(tester);
      expect(current(tester), 'main', reason: layout.name);
      expect(find.text('ooh'), findsNothing, reason: layout.name);
      expect(find.text('after'), layout == MiniLyricsLayout.current ? findsNothing : findsOneWidget, reason: layout.name);
    }
    settings.miniLyrics.reset();
    await settle(tester);
  });

  testWidgets('two rows stay together in a tall window', (tester) async {
    Lyrics.inst.currentLyricsLRC.value = LrcParser.parse('[00:01.00]first\n[00:02.00]second');
    await pump(tester, size: const Size(600, 220));
    for (final layout in [MiniLyricsLayout.currentAndNext, MiniLyricsLayout.alternating]) {
      settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: layout));
      await settle(tester);
      final top = tester.getRect(active);
      final bottom = tester.getRect(find.text('second'));
      final style = tester.widget<LyricsKaraokeText>(active).textStyle;
      final scaler = MediaQuery.textScalerOf(tester.element(active));
      expect(bottom.center.dy - top.center.dy, closeTo(scaler.scale(style.fontSize!) * style.height!, 1));
    }
  });

  testWidgets('layout changes keep the current timestamp and replace the source', (tester) async {
    settings.miniLyrics.reset();
    await pump(tester);
    expect(current(tester), 'first');
    expect(find.text('second'), findsNothing);
    settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: MiniLyricsLayout.currentAndNext));
    await settle(tester);
    expect(find.text('second'), findsOneWidget);
    Player.inst.partyShowPosition(2100);
    await settle(tester);
    expect(tester.getCenter(active).dy, lessThan(tester.getCenter(find.text('third')).dy));
    settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: MiniLyricsLayout.scrolling));
    await settle(tester);
    expect(find.text('first'), findsOneWidget);
    expect(current(tester), 'second');
    expect(find.text('third'), findsOneWidget);
    Lyrics.inst.currentLyricsLRC.value = LrcParser.parse('[00:00.00]new song');
    await settle(tester);
    expect(current(tester), 'new song');
    expect(find.text('first'), findsNothing);
    Lyrics.inst.currentLyricsLRC.value = null;
    await settle(tester);
    expect(active, findsNothing);
    expect(find.text(lang.noSyncedLyrics), findsOneWidget);
  });

  testWidgets('scale and effects override only mini lyrics and reset to inherited values', (tester) async {
    settings.miniLyrics.reset();
    settings.fontScaleFactor.save(0.8);
    final inherited = LyricsEffects.of(settings.lyricsEffectsLine.value);
    await pump(tester);
    double scaled() => MediaQuery.textScalerOf(tester.element(active)).scale(17.0);
    expect(scaled(), closeTo(13.6, 0.01));
    settings.miniLyrics.save(
      const MiniLyricsSettings(
        style: LyricsStyle(
          scale: 2.0,
          active: LyricsColor.fixed(Color(0xFFFFCC00)),
          inactive: LyricsColor.fixed(Color(0xFF775533)),
        ),
        effects: [],
      ),
    );
    await settle(tester);
    final karaoke = tester.widget<LyricsKaraokeText>(active);
    expect(karaoke.textStyle.color, const Color(0xFFFFCC00));
    expect(karaoke.inactiveColor, const Color(0xFF775533));
    expect(karaoke.effects, LyricsEffects.of(const []));
    expect(scaled(), 34.0);
    expect(settings.fontScaleFactor.value, 0.8);
    expect(LyricsEffects.of(settings.lyricsEffectsLine.value), inherited);
    settings.miniLyrics.reset();
    await settle(tester);
    expect(scaled(), closeTo(13.6, 0.01));
    expect(tester.widget<LyricsKaraokeText>(active).effects, inherited);
  });

  testWidgets('transparent panel drops the border and restores it on reset', (tester) async {
    const panelColor = Color(0xFF123456);
    settings.miniLyrics.save(const MiniLyricsSettings(background: LyricsColor.fixed(panelColor), opacity: 0.0));
    await pump(tester);
    final panel = find.byWidgetPredicate((widget) {
      if (widget is! DecoratedBox) return false;
      final decoration = widget.decoration;
      return decoration is BoxDecoration && decoration.color == panelColor.withValues(alpha: 0.0) && decoration.border == null;
    });
    expect(panel, findsOneWidget);
    settings.miniLyrics.save(settings.miniLyrics.value.copyWith(opacity: MiniLyricsSettings.defaults.opacity));
    await settle(tester);
    expect(panel, findsNothing);
    expect(
      find.byWidgetPredicate((widget) {
        if (widget is! DecoratedBox) return false;
        final decoration = widget.decoration;
        return decoration is BoxDecoration && decoration.color?.withValues(alpha: 1.0) == panelColor && decoration.border != null;
      }),
      findsOneWidget,
    );
    settings.miniLyrics.reset();
    await settle(tester);
  });

  testWidgets('smallest window fits hover controls and all layouts at maximum scale', (tester) async {
    settings.miniLyrics.save(
      const MiniLyricsSettings(
        style: LyricsStyle(scale: 2.0, outline: true, shadow: true),
        opacity: 0.0,
      ),
    );
    await pump(tester, size: NamidaWindowManager.kMiniLyricsMinSize);
    await hover(tester);
    for (final layout in MiniLyricsLayout.values) {
      settings.miniLyrics.save(settings.miniLyrics.value.copyWith(layout: layout));
      await settle(tester);
      expect(current(tester), 'first');
      expect(find.byType(NamidaIconButton), findsWidgets);
      expect(tester.takeException(), isNull);
    }
    settings.miniLyrics.reset();
    await settle(tester);
  });

  testWidgets('editor updates the live preview and resets layout independently', (tester) async {
    settings.miniLyrics.reset();
    settings.miniLyrics.save(const MiniLyricsSettings(style: LyricsStyle(weight: 700)));
    const customSize = Size(510.0, 120.0);
    await pump(tester, size: customSize, editor: true);
    final cards = tester.widgetList<NamidaToggleCard>(find.byType(NamidaToggleCard));
    expect(cards.length, MiniLyricsLayout.values.length);
    final heights = tester.elementList(find.byType(NamidaToggleCard)).map((e) => e.size!.height).toSet();
    expect(heights, hasLength(1));
    final firstCard = find.byType(NamidaToggleCard).first;
    final icon = find.descendant(of: firstCard, matching: find.byType(Icon)).first;
    final label = find.text('Current line');
    final top = tester.getTopLeft(icon).dy - tester.getTopLeft(firstCard).dy;
    final bottom = tester.getBottomLeft(firstCard).dy - tester.getBottomLeft(label).dy;
    expect(top, closeTo(bottom, 1.0));
    expect(find.byIcon(Broken.refresh), findsOneWidget);
    final preview = tester.widget<LyricsKaraokeText>(active);
    expect(preview.line.parts, isNotEmpty);
    expect(preview.previewPosition, isNotNull);
    await tester.tap(find.text('Alternating'));
    await tester.pump();
    expect(find.text('bring me back to where we started out'), findsOneWidget);
    expect(settings.miniLyrics.value.layout, MiniLyricsLayout.alternating);
    expect(find.byIcon(Broken.refresh), findsNWidgets(2));
    await tester.tap(find.byIcon(Broken.refresh).first);
    await settle(tester);
    expect(settings.miniLyrics.value.layout, MiniLyricsLayout.current);
    expect(settings.miniLyrics.value.style.weight, 700);
    expect(find.byIcon(Broken.refresh), findsOneWidget);
    settings.miniLyrics.reset();
    await settle(tester);
    expect(find.byIcon(Broken.refresh), findsNothing);
    await tester.tap(find.byType(DoneButton));
    await settle(tester);
    expect(NamidaWindowManager.isMiniLyricsMode.value, isTrue);
    expect(sizes.last, customSize);
    expect(current(tester), 'first');
  });

  testWidgets('preview runs without lyrics and the switches save and reset', (tester) async {
    Lyrics.inst.currentLyricsLRC.value = null;
    settings.miniLyrics.reset();
    await pump(tester, editor: true);
    expect(find.text(lang.noSyncedLyrics), findsNothing);
    final preview = tester.widget<LyricsKaraokeText>(active);
    final before = preview.previewPosition!.value;
    await tester.pump(const Duration(milliseconds: 400));
    expect(preview.previewPosition!.value, greaterThan(before));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    expect(current(tester), 'bring me back to where we started out');
    expect(Player.inst.nowPlayingPosition.value, 1100);
    expect(Lyrics.inst.currentLyricsLRC.value, isNull);
    Future<void> tap(String label) async {
      final target = find.text(label).first;
      await tester.ensureVisible(target);
      await settle(tester);
      await tester.tap(target);
      await settle(tester);
    }

    Future<void> toggle(String label, bool Function() read) async {
      final initial = read();
      await tap(label);
      expect(read(), !initial);
      final tile = find.ancestor(of: find.text(label), matching: find.byType(CustomSwitchListTile));
      final toggle = find.descendant(of: tile, matching: find.byType(CustomSwitch));
      await tester.tapAt(tester.getCenter(toggle));
      await settle(tester);
      expect(read(), initial);
    }

    await toggle(lang.hidePlaybackControls, () => settings.miniLyrics.value.hideControls);
    await tap(lang.text);
    await toggle(lang.shadow, () => settings.miniLyrics.value.style.shadow);
    await toggle(lang.outline, () => settings.miniLyrics.value.style.outline);
    await tap(lang.text);
    await tap(lang.playerBackground);
    await toggle(lang.border, () => settings.miniLyrics.value.border);
    await tap(lang.playerBackground);
    await tap(lang.karaoke);
    final beforeGlow = tester.widget<LyricsKaraokeText>(active).effects.contains(LyricsEffect.glow);
    await tap(lang.glow);
    expect(tester.widget<LyricsKaraokeText>(active).effects.contains(LyricsEffect.glow), !beforeGlow);
    await tester.tap(find.byType(DoneButton));
    await settle(tester);
    expect(find.text(lang.noSyncedLyrics), findsOneWidget);
  });

  testWidgets('artwork choice follows the track while fixed colors stay put', (tester) async {
    final first = Track.explicit('/music/red.mp3');
    final next = Track.explicit('/music/blue.mp3');
    await tester.runAsync(() async {
      for (final (track, color) in [(first, Colors.red), (next, Colors.blue)]) {
        final key = track.cacheKeyForImage(AppDirs.PALETTES);
        final palette = NamidaColor.create(used: color, palette: [color, Colors.white]);
        await FileParts.join(AppDirs.PALETTES, '$key.palette').writeAsJsonAtomic(palette.toJson());
        await CurrentColor.inst.getTrackColors(track, networkArtworkInfo: null, delightnedAndAlpha: false);
      }
    });
    settings.autoColor.save(false);
    final item = Player.inst.currentItem as RxBase<Playable?>;
    item.value = first;
    settings.miniLyrics.save(const MiniLyricsSettings(style: LyricsStyle(align: TextAlign.center)));
    await pump(tester, editor: true);
    final previewClock = tester.widget<LyricsKaraokeText>(active).previewPosition;
    final colorHeader = find.text(lang.color);
    await tester.dragUntilVisible(colorHeader, find.byType(ListView).last, const Offset(0, -80));
    await settle(tester);
    await tester.tap(colorHeader.first);
    await settle(tester);
    await tester.ensureVisible(find.text(lang.active));
    await settle(tester);
    await tester.tap(find.text(lang.active));
    await settle(tester);
    expect(find.byType(NamidaColorPickerDialog), findsOneWidget);
    await tester.tap(find.text(lang.artwork));
    await settle(tester);
    expect(settings.buildJson()['miniLyrics']['activeColor'], 'artwork');
    expect(settings.miniLyrics.value.style.align, TextAlign.center);
    expect(tester.widget<LyricsKaraokeText>(active.last).previewPosition, same(previewClock));
    final mini = settings.miniLyrics.value;
    settings.miniLyrics.save(
      mini.copyWith(
        style: mini.style.copyWith(inactive: const LyricsColor.fixed(Color(0xFF987654))),
        background: LyricsColor.artwork,
      ),
    );
    await settle(tester);
    await tester.tap(find.byType(DoneButton));
    await settle(tester);
    await tester.pump();
    LyricsKaraokeText karaoke() => tester.widget<LyricsKaraokeText>(active);
    expect(karaoke().textStyle.color!.r, greaterThan(karaoke().textStyle.color!.b));
    expect(karaoke().inactiveColor, const Color(0xFF987654));
    expect(settings.buildJson()['miniLyrics']['inactiveColor'], 0xFF987654);
    final firstColor = karaoke().textStyle.color;
    item.value = next;
    await tester.pump();
    expect(karaoke().textStyle.color, firstColor);
    await settle(tester);
    await tester.pump();
    expect(karaoke().textStyle.color!.b, greaterThan(karaoke().textStyle.color!.r));
    expect(karaoke().inactiveColor, const Color(0xFF987654));
    item.value = null;
    await settle(tester);
    expect(karaoke().textStyle.color, MiniLyricsSettings.foreground(tester.element(active).isDarkMode));
    settings.miniLyrics.reset();
    settings.autoColor.reset();
    await settle(tester);
  });

  testWidgets('narrow editor exposes text, color, background and effects groups', (tester) async {
    tester.view.physicalSize = const Size(400.0, 740.0);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Dimensions.inst.availableAppContentWidth = 400.0;
    await pump(tester, editor: true);
    for (final label in [lang.karaoke, lang.text, lang.color, lang.playerBackground]) {
      final header = find.text(label).first;
      await tester.ensureVisible(header);
      await settle(tester);
      await tester.tap(header);
      await settle(tester);
      expect(tester.takeException(), isNull);
      if (label == lang.text) {
        expect(find.byType(Slider), findsWidgets);
        await tester.tap(find.byIcon(Broken.add_circle));
        await settle(tester);
        expect(settings.miniLyrics.value.style.scale, isNotNull);
        expect(MediaQuery.textScalerOf(tester.element(active.last)).scale(17.0), closeTo(17.0 * settings.miniLyrics.value.style.scale!, 0.01));
        final left = find.byIcon(Broken.textalign_left);
        await tester.ensureVisible(left);
        await settle(tester);
        expect(tester.getCenter(find.byIcon(Broken.textalign_center)).dx - tester.getCenter(left).dx, greaterThanOrEqualTo(44.0));
        await tester.tap(left);
        await settle(tester);
        expect(tester.widget<LyricsKaraokeText>(active.last).textAlign, TextAlign.left);
        settings.miniLyrics.reset();
        await tester.ensureVisible(header);
        await settle(tester);
      }
      await tester.tap(header);
      await settle(tester);
    }
    await tester.tap(find.byType(DoneButton));
    await settle(tester);
    Dimensions.inst.availableAppContentWidth = 800.0;
  });

  for (final view in [LyricsView.normal, LyricsView.expanded]) {
    testWidgets('${view.name} aligns plain, timed and untimed lines in both directions', (tester) async {
      const inactive = Color(0xFF123456);
      addTearDown(() {
        settings.lyricsStyles.reset();
        Lyrics.inst.currentLyricsText.value = LrcText.empty;
      });
      for (final text in ['verse', '\u0645\u0642\u0637\u0639']) {
        final plain = LrcText.fromText(text);
        for (final synced in [false, true]) {
          Lyrics.inst.currentLyricsText.value = synced ? LrcText.empty : plain;
          Lyrics.inst.currentLyricsLRC.value = synced ? LrcParser.parse('[00:01.00]first\n$text\n[00:03.00]last') : null;
          await pump(
            tester,
            size: const Size(500.0, 480.0),
            child: LyricsLRCParsedView(
              key: UniqueKey(),
              videoOrImage: const SizedBox.shrink(),
              isFullScreenView: view == LyricsView.expanded,
              allowOverflow: false,
              verticalPadding: 48.0,
            ),
          );
          await settle(tester);
          for (final align in [TextAlign.left, TextAlign.center, TextAlign.right]) {
            settings.saveLyricsStyle(view, LyricsStyle(align: align, inactive: const LyricsColor.fixed(inactive)));
            await settle(tester);
            final row = find.text(text);
            final label = tester.widget<Text>(row);
            expect(label.textAlign, align);
            expect(Directionality.of(tester.element(row)), plain.isRTL ? TextDirection.rtl : TextDirection.ltr);
            if (synced) {
              expect(label.style?.color, inactive);
              final karaoke = tester.widget<LyricsKaraokeText>(active.last);
              expect(karaoke.textAlign, align);
              expect(karaoke.inactiveColor, inactive);
              final offset = tester.getCenter(row).dx - tester.getCenter(find.byType(LyricsLRCParsedView)).dx;
              if (align == TextAlign.left) expect(offset, lessThan(0));
              if (align == TextAlign.right) expect(offset, greaterThan(0));
            } else {
              expect(tester.getSize(row).width, greaterThan(300.0));
            }
          }
        }
      }
    });
  }

  testWidgets('Extra settings previews each lyrics view without playback or a synced track', (tester) async {
    Lyrics.inst.currentLyricsLRC.value = null;
    tester.view.physicalSize = const Size(390.0, 740.0);
    tester.view.devicePixelRatio = 1.0;
    Dimensions.inst.availableAppContentWidth = 390.0;
    addTearDown(() {
      tester.view.reset();
      Dimensions.inst.availableAppContentWidth = 800.0;
    });
    await pump(tester, child: const LyricsEffectsTile(bgColor: null));
    await tester.tap(find.byType(LyricsEffectsTile));
    await settle(tester);
    for (final (view, name) in [(LyricsView.simpleLine, 'Simple line'), (LyricsView.normal, 'Normal view'), (LyricsView.expanded, 'Expanded view')]) {
      await tester.tap(find.text(name));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(active, findsWidgets);
      final karaoke = tester.widget<LyricsKaraokeText>(active.last);
      expect(karaoke.previewPosition, isNotNull);
      expect(LyricsLRCParsedViewState.mountedViews, isEmpty);
      await tester.tap(find.text(lang.text).first);
      await settle(tester);
      await tester.tap(find.byIcon(Broken.add_circle));
      await settle(tester);
      if (view == LyricsView.simpleLine) {
        expect(settings.lyricsStyleR(view).scale, isNotNull);
      } else {
        expect(view == LyricsView.normal ? settings.fontScaleLRC.userValue : settings.fontScaleLRCFull.userValue, isNotNull);
      }
      settings.saveLyricsStyle(view, const LyricsStyle(weight: 800, active: LyricsColor.fixed(Color(0xFFBB3344))));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 700));
      final updated = tester.widget<LyricsKaraokeText>(active.last);
      expect(updated.textStyle.fontWeight, FontWeight.w800);
      expect(updated.textStyle.color, const Color(0xFFBB3344));
      settings.saveLyricsStyle(view, const LyricsStyle());
      settings.fontScaleLRC.reset();
      settings.fontScaleLRCFull.reset();
      await settle(tester);
    }
    expect(Player.inst.nowPlayingPosition.value, 1100);
    expect(Lyrics.inst.currentLyricsLRC.value, isNull);
    await tester.tap(find.byType(DoneButton));
    await settle(tester);
    expect(find.byType(LyricsSettingsDialog), findsNothing);
  });

  test('lyrics style is found inside the lyrics group and resets every view', () {
    final search = SettingsSearchController.inst;
    search.onSearchTap(isOpen: true);
    addTearDown(search.closeSearch);
    for (final query in [lang.style, lang.karaoke, lang.effects, '${lang.lyrics} ${lang.style}', lang.lineSpacing]) {
      search.onSearchChanged(query);
      final results = search.searchResults.value[SettingSubpageEnum.extra] ?? [];
      final result = results.singleWhere((e) => e.titles[0] == lang.style);
      expect(result.parentTitles, [lang.lyrics]);
      expect(result.key.isModified(), isFalse);
    }
    final entry = search.searchResults.value[SettingSubpageEnum.extra]!.singleWhere((e) => e.titles[0] == lang.style).key;
    final changes = <VoidCallback>[
      () => settings.saveLyricsStyle(LyricsView.simpleLine, const LyricsStyle(weight: 800)),
      () => settings.fontScaleLRC.save(1.4),
      () => settings.fontScaleLRCFull.save(1.4),
      () => settings.lyricsEffectsLine.replace(const []),
      () => settings.lyricsEffectsNormal.replace(const []),
      () => settings.lyricsEffectsExpanded.replace(const []),
    ];
    for (final change in changes) {
      change();
      expect(entry.isModified(), isTrue);
      search.resetToDefault(entry);
      expect(entry.isModified(), isFalse);
    }
  });

  testWidgets('returning effects to the inherited choices hides reset and follows the simple line again', (tester) async {
    settings.miniLyrics.reset();
    settings.lyricsEffectsLine.reset();
    await pump(tester, editor: true);
    final header = find.text(lang.karaoke);
    expect(tester.getCenter(header).dy, lessThan(tester.getCenter(find.text(lang.text)).dy));
    await tester.ensureVisible(header);
    await settle(tester);
    await tester.tap(header);
    await settle(tester);
    final glow = find.text(lang.glow);
    await tester.ensureVisible(glow);
    await settle(tester);
    await tester.tap(glow);
    await settle(tester);
    expect(settings.miniLyrics.value.effects, isNotNull);
    expect(find.byIcon(Broken.refresh), findsOneWidget);
    await tester.tap(glow);
    await settle(tester);
    expect(settings.miniLyrics.value.effects, isNull);
    expect(find.byIcon(Broken.refresh), findsNothing);
    settings.lyricsEffectsLine.replace(const []);
    await settle(tester);
    expect(tester.widget<LyricsKaraokeText>(active.last).effects, LyricsEffects.of(const []));
    settings.lyricsEffectsLine.reset();
    await tester.tap(find.byType(DoneButton));
    await settle(tester);
  });

  testWidgets('live simple line picks up its own styling while subtitle text keeps its original style', (tester) async {
    const style = TextStyle(fontSize: 14, color: Colors.white);
    await pump(tester, child: const SimpleLyricsLineWidget(style: style, fitToWidth: true));
    settings.saveLyricsStyle(
      LyricsView.simpleLine,
      const LyricsStyle(
        scale: 1.5,
        weight: 800,
        align: TextAlign.right,
        active: LyricsColor.fixed(Color(0xFFAABBCC)),
      ),
    );
    await settle(tester);
    final actual = tester.widget<LyricsKaraokeText>(active);
    expect(actual.previewPosition, isNull);
    expect(actual.textStyle.fontSize, 21.0);
    expect(actual.textStyle.fontWeight, FontWeight.w800);
    expect(actual.textStyle.color, const Color(0xFFAABBCC));
    expect(actual.textAlign, TextAlign.right);
    Player.inst.partyShowPosition(2100);
    await settle(tester);
    expect(current(tester), 'second');
    await pump(
      tester,
      child: const SimpleLyricsLineWidget(key: ValueKey('subtitle'), style: style, karaoke: false),
    );
    expect(tester.widget<Text>(find.text('second')).style, style);
    settings.lyricsStyles.reset();
    await settle(tester);
  });

  testWidgets('lyrics over a video and in picture in picture ignore the simple line style', (tester) async {
    addTearDown(() {
      settings.lyricsStyles.reset();
      Subtitles.inst.renderMode.value = SubtitleRenderMode.none;
      PipController.inst.content.value = null;
    });
    const style = TextStyle(fontSize: 20.0, color: Colors.white);
    Subtitles.inst.renderMode.value = SubtitleRenderMode.lyrics;
    PipController.inst.content.value = PipContent.lyrics;
    for (final child in const [SubtitleOverlay(style: style), NamidaPipView()]) {
      settings.lyricsStyles.reset();
      await pump(tester, size: const Size(400.0, 300.0), child: child);
      await settle(tester);
      final before = tester.widget<LyricsKaraokeText>(active);
      settings.saveLyricsStyle(
        LyricsView.simpleLine,
        const LyricsStyle(
          scale: 2.0,
          weight: 800,
          spacing: 2.0,
          align: TextAlign.right,
          active: LyricsColor.fixed(Colors.black),
          inactive: LyricsColor.fixed(Colors.red),
        ),
      );
      await settle(tester);
      final after = tester.widget<LyricsKaraokeText>(active);
      expect(before.textStyle.color, Colors.white);
      expect(after.textStyle, before.textStyle);
      expect(after.textAlign, before.textAlign);
      expect(after.lineHeight, before.lineHeight);
      expect(after.inactiveColor, isNull);
      expect(after.effects, before.effects);
    }
  });

  testWidgets('hover keeps the toolbar compact and respects hidden playback controls', (tester) async {
    await pump(tester);
    await hover(tester);
    expect(find.byType(NamidaIconButton), findsNWidgets(3));
    final moreX = tester.getCenter(find.byIcon(Broken.more)).dx;
    expect(tester.getCenter(find.byIcon(Broken.maximize_3)).dx, lessThan(moreX));
    await tester.tap(find.byIcon(Broken.more));
    await tester.pump();
    expect(tester.getCenter(find.byIcon(Broken.arrow_right)).dx, moreX);
    expect(tester.getCenter(find.byIcon(Broken.setting_4)).dx, lessThan(moreX));
    expect(tester.getCenter(find.byIcon(Broken.lock)).dx, lessThan(tester.getCenter(find.byIcon(Broken.setting_4)).dx));
    expect(find.byIcon(Broken.previous), findsOneWidget);
    expect(find.byIcon(Broken.next), findsOneWidget);
    settings.miniLyrics.save(const MiniLyricsSettings(hideControls: true));
    await tester.tap(find.byIcon(Broken.arrow_right));
    await tester.pump();
    expect(find.byType(NamidaIconButton), findsNWidgets(2));
    await tester.tap(find.byIcon(Broken.more));
    await tester.pump();
    expect(find.byIcon(Broken.previous), findsNothing);
    expect(find.byIcon(Broken.next), findsNothing);
    expect(find.byIcon(Broken.setting_4), findsOneWidget);
    settings.miniLyrics.reset();
    await settle(tester);
  });

  testWidgets('lock leaves only the top right button and blocks window gestures until unlocked', (tester) async {
    await pump(tester);
    await expand(tester);
    await tester.tap(find.byIcon(Broken.lock));
    await settle(tester);
    final window = find.byType(MiniLyricsWindow);
    final bounds = tester.getRect(window);
    expect(find.byType(NamidaIconButton), findsOneWidget);
    final lock = find.byIcon(Broken.lock);
    expect(tester.getCenter(lock).dx, greaterThan(bounds.right - 32));
    expect(tester.getCenter(lock).dy, lessThan(bounds.top + 32));

    Future<void> dragWindowAndEdge() async {
      await tester.dragFrom(bounds.center, const Offset(60, 0));
      await tester.dragFrom(bounds.centerLeft + const Offset(2, 0), const Offset(60, 0));
      await tester.pump();
    }

    await dragWindowAndEdge();
    await tester.tapAt(bounds.center);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(bounds.center);
    await settle(tester);
    expect(windowActions, isEmpty);
    expect(NamidaWindowManager.isMiniLyricsMode.value, isTrue);
    await tester.tap(lock);
    await settle(tester);
    expect(find.byIcon(Broken.more), findsOneWidget);
    await dragWindowAndEdge();
    expect(windowActions, ['startDragging', 'startResizing']);
    await tester.tap(find.byIcon(Broken.maximize_3));
    await settle(tester);
    expect(NamidaWindowManager.isMiniLyricsMode.value, isFalse);
  });

  testWidgets('reopening a locked mini window starts unlocked', (tester) async {
    await pump(tester, size: NamidaWindowManager.kMiniLyricsMinSize);
    await expand(tester);
    await tester.tap(find.byIcon(Broken.lock));
    await settle(tester);
    expect(find.byType(NamidaIconButton), findsOneWidget);
    final window = WindowController.instance!;
    await window.exitMiniLyricsMode();
    await settle(tester);
    await window.enterMiniLyricsMode();
    await settle(tester);
    await tester.pump();
    expect(find.byIcon(Broken.more), findsOneWidget);
    expect(find.byIcon(Broken.lock), findsNothing);
    expect(windowActions, isEmpty);
  });

  testWidgets('line spacing grows every kind of line from its default height', (tester) async {
    addTearDown(() {
      settings.lyricsStyles.reset();
      Lyrics.inst.currentLyricsText.value = LrcText.empty;
    });
    for (final view in [LyricsView.normal, LyricsView.expanded]) {
      for (final synced in [true, false]) {
        Lyrics.inst.currentLyricsLRC.value = synced ? LrcParser.parse('[00:01.00]first\n[00:02.00]second\nverse\n[00:03.00]third') : null;
        Lyrics.inst.currentLyricsText.value = synced ? LrcText.empty : LrcText.fromText('plain\nlyrics');
        final kinds = synced ? ['second', 'verse'] : ['plain\nlyrics'];
        Future<List<double>> heightsAt(double? spacing) async {
          settings.saveLyricsStyle(view, LyricsStyle(spacing: spacing));
          await pump(
            tester,
            size: const Size(500.0, 480.0),
            child: LyricsLRCParsedView(
              key: UniqueKey(),
              videoOrImage: const SizedBox.shrink(),
              isFullScreenView: view == LyricsView.expanded,
              allowOverflow: false,
              verticalPadding: 48.0,
            ),
          );
          await settle(tester);
          return kinds.map((text) => tester.getSize(find.text(text)).height).toFixedList();
        }

        final defaults = await heightsAt(null);
        final atDefault = await heightsAt(LyricsLRCParsedView.lineHeight);
        for (int i = 0; i < kinds.length; i++) {
          expect(atDefault[i], defaults[i], reason: '${view.name} ${kinds[i]}');
        }
        List<double>? previous;
        for (int percent = 100; percent <= 200; percent += 5) {
          final heights = await heightsAt(percent / 100);
          for (int i = 0; i < kinds.length; i++) {
            final reason = '${view.name} ${kinds[i]} $percent%';
            if (previous != null) expect(heights[i], greaterThanOrEqualTo(previous[i]), reason: reason);
            if (percent < 150) expect(heights[i], lessThanOrEqualTo(defaults[i]), reason: reason);
            if (percent > 150) expect(heights[i], greaterThanOrEqualTo(defaults[i]), reason: reason);
          }
          previous = heights;
        }
      }
    }
  });
}
