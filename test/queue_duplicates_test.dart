// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namico_db_wrapper/namico_db_wrapper.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/lang.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/video.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/dialogs/queue_insertion_dialogs.dart';
import 'package:namida/youtube/class/youtube_id.dart';

void main() {
  late Directory root;
  late _Handler handler;
  late Player player;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_queue_duplicates');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
    handler = _Handler();
    player = Player.forTesting(handler);
    expect(settings.askBeforeAddingQueueDuplicates.value, isFalse);
    settings.askBeforeAddingQueueDuplicates.save(true);
  });

  tearDownAll(() async {
    await NamicoDBWrapper.suspend(() => root.delete(recursive: true));
  });

  Future<void> pumpApp(WidgetTester tester) async {
    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: const SizedBox(),
        ),
      ),
    );
  }

  Future<void> start(WidgetTester tester, List<Playable> queue) async {
    handler.currentQueue.assignAll(queue);
    handler.currentIndex.set(0);
    handler.currentItem.set(queue.first);
    await pumpApp(tester);
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.pumpAndSettle();
    expect(find.text(lang.duplicatedItemsAdding), findsNothing);
    expect(find.text(lang.addAll), findsOneWidget);
    expect(find.text(lang.addAllAndRemoveOldOnes), findsOneWidget);
    expect(find.text(lang.addOnlyMissing), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    if (label != lang.cancel) {
      await tester.tap(find.text(lang.confirm));
      await tester.pumpAndSettle();
    }
  }

  final a = Track.explicit('a.mp3');
  final b = Track.explicit('b.mp3');
  final dated = TrackWithDate(track: b, dateAdded: 123);
  final c = Video.explicit('c.mp4');
  const video = YoutubeID(id: 'abcdefghijk', playlistID: null);
  const watch = YTWatch(dateMSNull: 123, isYTMusic: true);
  const watched = YoutubeID(id: 'abcdefghijk', playlistID: null, watchNull: watch);
  const other = YoutubeID(id: '12345678901', playlistID: null);

  testWidgets('move a dated track to next and keep the next Play After in order', (tester) async {
    await start(tester, [a, c, dated, b]);
    final adding = player.addToQueue([b], insertNext: true, feedback: .none);
    await choose(tester, lang.addAllAndRemoveOldOnes);
    expect(await adding, isTrue);
    expect(player.currentQueue.value, [a, b, c]);
    final d = Track.explicit('d.mp3');
    expect(await player.addToQueue([d], insertAfterLatest: true, feedback: .none), isTrue);
    expect(player.currentQueue.value, [a, b, d, c]);
  });

  testWidgets('one prompt for a batch, add each missing video once', (tester) async {
    await start(tester, [watched]);
    final adding = player.addToQueue([other, video, other], feedback: .none);
    await choose(tester, lang.addOnlyMissing);
    expect(await adding, isTrue);
    expect(player.currentQueue.value, [watched, other]);
  });

  testWidgets('cancel and add only missing leave a fully queued selection alone', (tester) async {
    await start(tester, [a, dated]);
    for (final label in [lang.cancel, lang.addOnlyMissing]) {
      final adding = player.addToQueue([b], feedback: .none);
      await choose(tester, label);
      expect(await adding, isFalse);
      expect(player.currentQueue.value, [a, dated]);
    }
  });

  testWidgets('add all preserves repeats and the playing copy', (tester) async {
    await start(tester, [watched, other]);
    final adding = player.addToQueue([video, video], feedback: .none);
    await choose(tester, lang.addAll);
    expect(await adding, isTrue);
    expect(player.currentQueue.value, [watched, other, video, video]);
    expect(player.currentItem.value, same(watched));
  });

  testWidgets('mixed queue keeps the playing video and its local file', (tester) async {
    settings.mixedQueue.save(true);
    final local = Track.explicit('${video.id}.mp3');
    await start(tester, [watched, local, other, video]);
    final adding = player.addToQueue([video], feedback: .none);
    await choose(tester, lang.addAllAndRemoveOldOnes);
    expect(await adding, isTrue);
    expect(player.currentQueue.value, [watched, local, other, video]);
    expect(player.currentItem.value, same(watched));
    final batch = player.addToQueue([a, local, a, b], insertNext: true, feedback: .none);
    await choose(tester, lang.addOnlyMissing);
    expect(await batch, isTrue);
    expect(player.currentQueue.value, [watched, a, b, local, other, video]);
    settings.mixedQueue.reset();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('automatic and disabled additions skip the prompt', (tester) async {
    await start(tester, [a, b]);
    expect(await player.addToQueue([b], isAutomatic: true, feedback: .none), isTrue);
    settings.askBeforeAddingQueueDuplicates.save(false);
    expect(await player.addToQueue([a], feedback: .none), isTrue);
    settings.askBeforeAddingQueueDuplicates.save(true);
    await tester.pump(const Duration(seconds: 2));
    expect(player.currentQueue.value, [a, b, b, a]);
  });

  testWidgets('confirming Play Next or Play Last replaces the incompatible queue', (tester) async {
    settings.askBeforeReplacingQueue.save(true);
    for (final (playing, first, second) in <(Playable, Playable, Playable)>[(video, a, b), (a, video, other)]) {
      for (final next in [true, false]) {
        await start(tester, [playing]);
        final adding = player.addToQueue([first, second], insertNext: next, feedback: .none);
        await tester.pumpAndSettle();
        expect(player.currentQueue.value, [playing]);
        await tester.tap(find.text('${lang.play} (${lang.replaceQueue})'));
        await tester.pumpAndSettle();
        expect(await adding, isTrue);
        expect(player.currentQueue.value, [first, second]);
        expect(player.currentItem.value, first);
      }
    }
    settings.askBeforeReplacingQueue.reset();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('advanced play and shuffle leave the YouTube queue replacement prompt open', (tester) async {
    settings.askBeforeReplacingQueue.save(true);
    await pumpApp(tester);
    final current = Player.inst.currentItem;
    if (current is! Rxn<Playable>) fail('Expected a writable current item');
    current.set(video);
    Player.inst.currentQueue.value.add(video);
    final tracks = [a, b];
    for (final shuffle in [false, true]) {
      final open = shuffle ? showAdvancedShuffleDialog : showAdvancedPlayDialog;
      for (final action in [lang.playNext, lang.playLast]) {
        open(() => tracks, QueueSource.allTracksAll);
        await tester.pumpAndSettle();
        final tile = find.text(shuffle ? '$action (${lang.shuffle})' : action);
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('${lang.play} (${lang.replaceQueue})'), findsOneWidget);
        await tester.tap(find.text(lang.cancel));
        await tester.pumpAndSettle();
        expect(tile, findsNothing);
        expect(Player.inst.currentQueue.value, [video]);
      }
    }
    Player.inst.currentQueue.value.clear();
    current.set(null);
    settings.askBeforeReplacingQueue.reset();
    await tester.pump(const Duration(seconds: 2));
  });
}

class _Handler extends NamidaAudioVideoHandler<Playable> {
  @override
  // ignore: must_call_super, skip persistence and platform notifications in widget tests
  Future<void> onQueueChanged() async {}

  @override
  void onIndexChanged(int newIndex, Playable newItem) {}

  @override
  void onPlayingStateChange(bool isPlaying) {}

  @override
  // ignore: must_call_super, no platform player in widget tests
  Future<void> onDispose() async {}

  @override
  // ignore: must_call_super, no platform player in widget tests
  Future<void> playFunction(Playable item, int index, Function skipItem) async {}
}
