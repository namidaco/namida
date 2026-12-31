// by claude
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:basic_audio_handler/basic_audio_handler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:nampack/nampack.dart' show Rx, RxBaseCore;

import 'package:namida/class/track.dart';
import 'package:namida/controller/party/party_host.dart';
import 'package:namida/controller/party/party_player_binder.dart';
import 'package:namida/controller/party/party_player_gate.dart';
import 'package:namida/controller/party/party_protocol.dart';
import 'package:namida/controller/party/party_state.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/youtube/class/youtube_id.dart';

/// the real playback handler, party host & binder of each member, only the player and the network are simulated.
class _Room implements PartyHostDelegate {
  final int Function() clock;
  final hostState = PartyState();
  final members = <int, _Member>{};
  late final PartyHost host;

  _Room(this.clock) {
    host = PartyHost.create(
      state: hostState,
      selfN: 1,
      selfName: 'host',
      roomName: 'room',
      listening: true,
      repeat: PartyRepeat.initial,
      crossfadeMS: 0,
      delegate: this,
    );
  }

  static const _latency = Duration(milliseconds: 50);

  Future<_Member> addMember(int n, _FakeHandler handler) async {
    final member = _Member(this, n, n == 1 ? hostState : PartyState(), handler);
    members[n] = member;
    member.state.listener = member.binder;
    await member.binder.bind(listening: true);
    if (n != 1) {
      host.onMemberJoined(n, 'm$n');
      host.onCommand(n, PartyMsg.hello(listening: true));
    }
    return member;
  }

  void send(PartyMsg command) => host.onCommand(1, command);

  int get timelineMS => hostState.anchor.positionAt(clock());

  Future<void> dispose() async {
    host.dispose();
    for (final member in members.values) {
      await member.binder.unbind(restoreQueue: false);
      await member.handler.onDispose();
    }
  }

  @override
  int nowMS() => clock();

  @override
  void broadcast(PartyMsg event) {
    for (final n in members.keys) {
      if (n != 1) sendTo(n, event);
    }
  }

  @override
  void sendTo(int n, PartyMsg event) {
    final bytes = event.encode();
    Timer(_latency, () => members[n]?.state.apply(PartyMsg.decode(bytes)));
  }

  @override
  void relayKick(int n, {required bool ban}) {}

  @override
  void relaySuccessors(List<int> ns) {}

  @override
  void resolveFallback(PartyEntry entry) {}
}

class _Member implements PartyBinderDelegate {
  final _Room room;
  final int n;
  final PartyState state;
  final _FakeHandler handler;
  late final binder = PartyPlayerBinder.withPlayer(state, this, _FakePlayer(handler));

  _Member(this.room, this.n, this.state, this.handler);

  /// where the audio of the current item jumped to, without the ones to its start.
  List<int> get jumps => handler.seeks.where((ms) => ms > 0).toList();

  int get positionMS => handler.currentPositionMS.value;

  bool get isPlaying => handler.playWhenReady.value;

  void userPause() {
    if (!binder.interceptPause(isUserInitiated: true)) handler.pause();
  }

  void userPlay() {
    if (!binder.interceptPlay()) handler.play();
  }

  @override
  bool get isHost => n == 1;

  @override
  PartyMember? get me => state.members[n];

  @override
  int nowMS() => room.clock();

  @override
  void sendCommand(PartyMsg command) {
    binder.onOwnCommand(command.type);
    if (isHost) return room.host.onCommand(n, command);
    final bytes = command.encode();
    Timer(_Room._latency, () => room.host.onCommand(n, PartyMsg.decode(bytes)));
  }

  @override
  void notifyDenied(PartyDenyReason reason, {String? details}) => fail('denied: $reason');

  @override
  void onForcesMixedQueueChanged(bool forcesMixedQueue) {}

  @override
  void onSyncStateChanged(PartySyncState state) {}
}

class _FakeHandler extends BasicAudioHandler<Playable> {
  /// getting the item's info, skipped when it was prepared ahead.
  final int fetchMS;
  final int loadMS;
  final int seekBufferMS;
  final bool isCrossfadeEnabled;
  final bool isGaplessEnabled;

  _FakeHandler({
    this.fetchMS = 0,
    this.loadMS = 0,
    this.seekBufferMS = 0,
    this.isCrossfadeEnabled = false,
    this.isGaplessEnabled = false,
  });

  PartyPlayerGate? gate;

  /// how much this device's copies differ from the party's length.
  int copyExtraMS = 0;
  final itemDuration = Rx<Duration?>(null);
  final changes = <String>[];
  final isLoadingCurrentItem = Rx<bool>(false);
  final loads = <String>[];
  final seeks = <int>[];
  int fetches = 0;
  int _latestLoadId = 0;

  void stall(int durationMS) => (currentPlayer as _FakeAVPlayer).stall(durationMS);

  @override
  AVPlayer createPlayerInstance() => _FakeAVPlayer(this);

  @override
  Future<ItemPrepareConfig<Playable, UriSource>?> prepareItem(Playable item, int index) async {
    fetches++;
    await Future<void>.delayed(Duration(milliseconds: fetchMS));
    return ItemPrepareConfig(
      AudioVideoSource.file((item as YoutubeID).id),
      item: item,
      index: index,
      initialPosition: null,
      audioTrackId: null,
      videoOptions: null,
    );
  }

  @override
  Future<void> onItemPlay(Playable item, int index, Function skipItem, ItemPreparedPlayerInfo<Playable>? preparedItemInfo) async {
    final loadId = ++_latestLoadId;
    isLoadingCurrentItem.value = true;
    itemDuration.value = null;
    if (!defaultGaplessEnabled) currentState.value = null;
    beginEarlyCrossFadeOutIfRequired();
    final config = preparedItemInfo?.config ?? await prepareItem(item, index);
    if (currentItem.value != item) return;
    await setAudioSource(config!);
    if (loadId != _latestLoadId) return;
    isLoadingCurrentItem.value = false;
    itemDuration.value = currentPlayer.duration;
  }

  @override
  void onIndexChanged(int newIndex, Playable newItem) {
    changes.add((newItem as YoutubeID).id);
    gate?.onLocalIndexChanged(newIndex);
  }

  @override
  bool interceptAutoAdvance() => gate?.interceptAutoAdvance() ?? false;

  @override
  bool get shouldPrepareNextItem => gate?.crossfadeMS == 0;

  @override
  PlayerRepeatMode get playerRepeatMode => gate?.getPlaybackRepeatMode() ?? PlayerRepeatMode.all;

  @override
  bool get enableCrossFade => isCrossfadeEnabled && gate?.canFlowIntoNextItem != false;

  @override
  bool get defaultGaplessEnabled => isGaplessEnabled && gate?.canFlowIntoNextItem != false;

  @override
  int get defaultCrossFadeMilliseconds => 1500;

  @override
  int get defaultCrossFadeTriggerStartOffsetSeconds => 0;

  @override
  bool get defaultShouldStartPlayingOnNextPrev => true;

  @override
  PlayerConfig getDefaultPlayerConfig(Playable? item) => PlayerConfig(
    skipSilence: false,
    loudnessEnhancerEnabled: false,
    loudnessEnhancer: 0.0,
    equalizerEnabled: false,
    equalizer: ParametricEqualizer.flat,
    preset: null,
    speed: 1.0,
    volume: 1.0,
    pitch: 1.0,
  );

  @override
  bool get jumpToFirstItemAfterFinishingQueue => false;
  @override
  bool get enableVolumeFadeOnPlayPause => false;
  @override
  int get playerPlayFadeDurInMilli => 0;
  @override
  int get playerPauseFadeDurInMilli => 0;
  @override
  bool get playerPauseOnVolume0 => false;
  @override
  bool get playerInfiniyQueueOnNextPrevious => true;
  @override
  bool get publishQueueToMediaBrowser => false;
  @override
  double get replayGainLinearVolumeMultiplierValue => 1.0;
  @override
  int getListenRestartPositionThresholdMS() => 5000;
  @override
  int get listenCounterMarkPlayedSeconds => 40;
  @override
  int get listenCounterMarkPlayedPercentage => 40;
  @override
  bool getLoudnessEnhancerEnabledTrackValue() => false;
  @override
  bool getLoudnessEnhancerEnabledTrackValueR() => false;
  @override
  PlayerConfig? getPlayerConfigForItem(Playable? item, AVPlayer player) => null;
  @override
  void ensureReplayGainVolumeUpdated(Playable? item) {}
  @override
  Future<Map<String, int>> prepareTotalListenTime() async => {};
  @override
  int itemToDurationInSeconds(Playable item) => 60;
  @override
  String? itemToTotalListenTimeKey(Playable? item) => null;
  @override
  void onItemLastPositionReport(Playable? currentItem, int currentPositionMs) {}
  @override
  void onItemMarkedListened(Playable item, int listenedSeconds, double listenedPercentage) {}
  @override
  void onPlaybackEventStream(PlaybackEvent event) {}
  @override
  Object identifyBy(Playable item) => item.key;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

const _durationsMS = {'a': 20000, 'b': 60000, 'c': 60000};

class _FakeAVPlayer implements AVPlayer {
  final _FakeHandler handler;
  _FakeAVPlayer(this.handler);

  static const _tick = Duration(milliseconds: 200);

  final _events = StreamController<PlaybackEvent>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  final _states = StreamController<ProcessingState>.broadcast();
  final _playings = StreamController<bool>.broadcast();
  Timer? _timer;
  Timer? _bufferTimer;
  AudioVideoSource? _nextSource;

  @override
  AudioVideoSource? audioSource;
  @override
  Duration position = Duration.zero;
  @override
  Duration? duration;
  @override
  ProcessingState processingState = ProcessingState.idle;
  @override
  bool playing = false;
  @override
  bool isDisposed = false;
  @override
  double volume = 1.0;

  void _setState(ProcessingState state) {
    processingState = state;
    _states.add(state);
  }

  void _setSource(AudioVideoSource source) {
    final id = (source as UriSource).uri.pathSegments.last;
    audioSource = source;
    duration = Duration(milliseconds: _durationsMS[id]! + handler.copyExtraMS);
  }

  void stall(int durationMS) {
    _setState(ProcessingState.buffering);
    _bufferTimer?.cancel();
    _bufferTimer = Timer(Duration(milliseconds: durationMS), () => _setState(ProcessingState.ready));
  }

  @override
  Future<Duration?> setSource<T>(ItemPrepareConfig<T, UriSource> config) async {
    handler.loads.add((config.item as YoutubeID).id);
    _nextSource = null;
    _setSource(config.source);
    _setState(ProcessingState.loading);
    await Future<void>.delayed(Duration(milliseconds: handler.loadMS));
    position = Duration.zero;
    _setState(ProcessingState.ready);
    _timer?.cancel();
    _timer = Timer.periodic(_tick, (_) => _onTick());
    return duration;
  }

  void _onTick() {
    if (!playing || processingState != ProcessingState.ready) return;
    position += _tick;
    if (position < duration!) return _positions.add(position);
    final nextSource = _nextSource;
    if (nextSource == null) return _setState(ProcessingState.completed);
    _nextSource = null;
    _setSource(nextSource);
    position = Duration.zero;
    _events.add(PlaybackEvent(autoTransition: true));
  }

  @override
  Future<bool> addMediaNext<T>(ItemPrepareConfig<T, UriSource> config) async {
    _nextSource = config.source;
    return true;
  }

  @override
  Future<void> removeAllMediaNext() async => _nextSource = null;

  @override
  Future<void> play() async {
    playing = true;
    _playings.add(true);
  }

  @override
  Future<void> pause() async {
    playing = false;
    _playings.add(false);
  }

  @override
  Future<void> seek(Duration? position) async {
    handler.seeks.add(position!.inMilliseconds);
    this.position = position;
    _positions.add(position);
    if (processingState != ProcessingState.idle) stall(handler.seekBufferMS);
  }

  @override
  Future<void> freePlayer() async {
    _timer?.cancel();
    _setState(ProcessingState.idle);
  }

  @override
  Future<void> dispose() async {
    isDisposed = true;
    _timer?.cancel();
    _bufferTimer?.cancel();
  }

  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  double get speed => 1.0;
  @override
  double get pitch => 1.0;
  @override
  bool get hasVideoOptions => false;
  @override
  Stream<PlaybackEvent> get playbackEventStream => _events.stream;
  @override
  Stream<Duration> get positionStream => _positions.stream;
  @override
  Stream<ProcessingState> get processingStateStream => _states.stream;
  @override
  Stream<bool> get playingStream => _playings.stream;
  @override
  Stream<List<AudioTrack>?> get audioTracksStream => const Stream.empty();
  @override
  Stream<List<TextTrack>?> get textTracksStream => const Stream.empty();
  @override
  Stream<String?> get subtitleTextStream => const Stream.empty();
  @override
  Stream<VideoInfoData> get videoInfoStream => const Stream.empty();
  @override
  Stream<Duration> get bufferedPositionStream => const Stream.empty();
  @override
  Stream<double> get speedStream => const Stream.empty();
  @override
  Stream<LiveWindow?> get liveWindowStream => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// what [Player] does for the binder.
class _FakePlayer implements Player {
  final _FakeHandler handler;
  _FakePlayer(this.handler);

  @override
  set partyGate(PartyPlayerGate? gate) => handler.gate = gate;
  @override
  RxBaseCore<List<Playable>> get currentQueue => handler.currentQueue.queueRx;
  @override
  RxBaseCore<int> get currentIndex => handler.currentIndex;
  @override
  RxBaseCore<int> get nowPlayingPosition => handler.currentPositionMS;
  @override
  RxBaseCore<Duration?> get currentItemDuration => handler.itemDuration;
  @override
  RxBaseCore<bool> get isPlaying => handler.isPlaying;
  @override
  RxBaseCore<bool> get playWhenReady => handler.playWhenReady;
  @override
  RxBaseCore<int> get numberOfRepeats => handler.numberOfRepeats;
  @override
  RxBaseCore<bool> get isLoadingCurrentItem => handler.isLoadingCurrentItem;
  @override
  bool get isLoadingR => handler.currentState.value == ProcessingState.loading;
  @override
  bool get isBufferingR => handler.currentState.value == ProcessingState.buffering;
  @override
  bool get isCurrentItemLive => false;
  @override
  void updateNumberOfRepeats(int newNumber) {}
  @override
  void partySetRepeat(PlayerRepeatMode repeatMode, int times) {}
  @override
  Future<void> partyAssignQueue(List<Playable> queue, int index, {required bool startPlaying, required String roomName}) {
    handler.setPlayWhenReady(startPlaying);
    return handler.assignNewQueue<Object>(playAtIndex: index, queue: queue);
  }

  @override
  Future<void> partySkipTo(int index, {required bool startPlaying}) {
    handler.setPlayWhenReady(startPlaying);
    return handler.skipToQueueItem(index, isManualSkip: false);
  }

  @override
  Future<void> partySeek(Duration position) => handler.seek(position);
  @override
  Future<void> partyPlay() => handler.play(checkIfPlaybackEnded: false);
  @override
  Future<void> partyPause() => handler.pause(isUserInitiated: false);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _queue = _durationsMS.entries
    .map(
      (e) => PartyEntry(
        id: 0,
        by: 0,
        ytId: e.key,
        fingerprint: null,
        title: e.key,
        artist: '',
        album: '',
        durationMS: e.value,
      ),
    )
    .toList();

void main() {
  // -- built in an isolate, which never finishes on fake time
  setUpAll(SyncPathResolver.localCoreIndex);

  setUp(() {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    const channels = [
      'com.ryanheise.audio_session',
      'com.yosemiteyss.flutter_volume_controller/method',
      'com.yosemiteyss.flutter_volume_controller/event',
    ];
    for (final name in channels) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });

  /// [play] runs on fake time after [handlers] joined, the first one is the host.
  void testRoom(String description, List<_FakeHandler> Function() handlers, Future<void> Function(_Room room, List<_Member> members, Future<void> Function(int ms) wait) play) {
    testWidgets(description, (tester) async {
      Future<void> wait(int ms) async {
        for (var i = 0; i < ms; i += 50) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      final room = _Room(() => tester.binding.clock.now().millisecondsSinceEpoch);
      final members = <_Member>[];
      for (final handler in handlers()) {
        members.add(await room.addMember(members.length + 1, handler));
      }
      await wait(200);
      room.send(PartyMsg.add(_queue));
      await play(room, members, wait);
      await room.dispose();
      await wait(2000);
    });
  }

  void expectOnTimeline(_Room room, _Member member) => expect((member.positionMS - room.timelineMS).abs(), lessThanOrEqualTo(500));

  for (final isGaplessEnabled in [false, true]) {
    testRoom(
      'alone, a slow next item plays from its start & loads once, gapless: $isGaplessEnabled',
      () => [_FakeHandler(fetchMS: 2500, loadMS: 2500, isGaplessEnabled: isGaplessEnabled)],
      (
        room,
        members,
        wait,
      ) async {
        final host = members.single;
        await wait(4900);
        expect(room.timelineMS, 0);
        await wait(20000 + 2500 + 8000);
        expect(host.jumps, isEmpty);
        expect(host.handler.loads, ['a', if (!isGaplessEnabled) 'b']);
        expect(host.handler.fetches, 2);
        expect(room.hostState.currentEntry?.ytId, 'b');
        expect(host.positionMS, greaterThan(6000));
        expectOnTimeline(room, host);
      },
    );
  }

  testRoom('the next item is prepared before the current one ends', () => [_FakeHandler(fetchMS: 5000)], (room, members, wait) async {
    await wait(5000 + 11000);
    expect(members.single.handler.fetches, 2);
    expect(room.hostState.currentEntry?.ytId, 'a');
    await wait(9000 + 1000);
    expect(room.hostState.currentEntry?.ytId, 'b');
    expect(room.timelineMS, greaterThan(0));
  });

  for (final (hostLoadMS, guestLoadMS) in [(500, 4500), (4500, 500)]) {
    testRoom(
      'the first player starts the item, slower ones catch up, host: $hostLoadMS guest: $guestLoadMS',
      () => [_FakeHandler(loadMS: hostLoadMS), _FakeHandler(loadMS: guestLoadMS)],
      (
        room,
        members,
        wait,
      ) async {
        final [host, guest] = members;
        final (faster, slower) = hostLoadMS < guestLoadMS ? (host, guest) : (guest, host);
        await wait(20000 + 500 + 500 + 14000);
        expect(room.hostState.currentEntry?.ytId, 'b');
        expect(faster.jumps, isEmpty);
        expect(slower.jumps, isNotEmpty);
        expect(slower.handler.loads, ['a', 'b']);
        expect(faster.handler.loads, ['a', 'b']);
        for (final member in members) {
          expectOnTimeline(room, member);
        }
      },
    );
  }

  for (final stallMS in [2000, 15000]) {
    testRoom('alone, the timeline waits for buffering: $stallMS', () => [_FakeHandler()], (room, members, wait) async {
      final host = members.single;
      await wait(6000);
      host.handler.stall(stallMS);
      await wait(stallMS + 6000);
      expect(host.jumps, isEmpty);
      expect(room.hostState.currentEntry?.ytId, 'a');
      expect(host.positionMS, inInclusiveRange(11000, 12000));
      expectOnTimeline(room, host);
    });
  }

  testRoom('others go on while one is buffering', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
    final [host, guest] = members;
    await wait(4000);
    host.handler.stall(5000);
    await wait(12000);
    expect(guest.jumps, isEmpty);
    expect(guest.positionMS, greaterThan(15000));
    expect(host.jumps, hasLength(1));
    for (final member in members) {
      expectOnTimeline(room, member);
    }
  });

  testRoom('a seek that buffers continues from where it was asked', () => [_FakeHandler(seekBufferMS: 4000), _FakeHandler(seekBufferMS: 4000)], (room, members, wait) async {
    room.send(PartyMsg.skip(2));
    await wait(3000);
    room.send(PartyMsg.seek(30000));
    await wait(3900);
    expect(room.timelineMS, 30000);
    await wait(6000);
    for (final member in members) {
      expect(member.jumps, [30000]);
      expectOnTimeline(room, member);
    }
  });

  testRoom('pausing & resuming never jumps', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
    await wait(5000);
    room.send(const PartyMsg.pause());
    await wait(10000);
    final pausedMS = room.timelineMS;
    room.send(const PartyMsg.play());
    await wait(5000);
    expect(room.timelineMS, inInclusiveRange(pausedMS + 4000, pausedMS + 5000));
    for (final member in members) {
      expect(member.jumps, isEmpty);
      expectOnTimeline(room, member);
    }
  });

  for (final canGuestControl in [false, true]) {
    testRoom('a pause holds on its own device until it plays again, control: $canGuestControl', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
      final guest = members[1];
      room.send(PartyMsg.perms(PartyPermissions(control: canGuestControl)));
      await wait(5000);
      guest.userPause();
      await wait(1000);
      expect(room.hostState.anchor.playing, !canGuestControl);
      room.send(const PartyMsg.pause());
      await wait(1000);
      room.send(const PartyMsg.play());
      await wait(6000);
      expect(members.map((e) => e.isPlaying), [true, false]);
      guest.userPlay();
      await wait(3000);
      expect(guest.isPlaying, true);
      expect((guest.positionMS - room.timelineMS).abs(), lessThanOrEqualTo(1200));
    });
  }

  testRoom('a pause by the system holds until the player resumes by itself', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
    final guest = members[1];
    await wait(5000);
    guest.handler.pause(isUserInitiated: false);
    await wait(9000);
    expect(members.map((e) => e.isPlaying), [true, false]);
    guest.handler.play();
    await wait(6000);
    expect(guest.isPlaying, true);
    expectOnTimeline(room, guest);
  });

  testRoom('a pause ends when the same device skips, not when others do', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
    final [host, _] = members;
    await wait(3000);
    host.userPause();
    await wait(1000);
    expect(members.map((e) => e.isPlaying), [false, false]);
    room.send(PartyMsg.skip(2));
    await wait(5000);
    expect(members.map((e) => e.isPlaying), [false, true]);
    host.binder.interceptSkip(offset: 1);
    await wait(5000);
    expect(members.map((e) => e.isPlaying), [true, true]);
    for (final member in members) {
      expectOnTimeline(room, member);
    }
  });

  for (final repeatMode in [PlayerRepeatMode.none, PlayerRepeatMode.allShuffle]) {
    testRoom('the end of the queue is no pause of a device, repeat: $repeatMode', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
      room.send(PartyMsg.repeat(PartyRepeat(mode: repeatMode, times: 0)));
      room.send(PartyMsg.skip(3));
      await wait(3000);
      room.send(PartyMsg.seek(55000));
      await wait(9000);
      final isStopped = repeatMode == PlayerRepeatMode.none;
      expect(room.hostState.anchor.playing, !isStopped);
      if (isStopped) room.send(const PartyMsg.play());
      await wait(5000);
      expect(members.map((e) => e.isPlaying), [true, true]);
      for (final member in members) {
        expectOnTimeline(room, member);
      }
    });
  }

  for (final isGaplessEnabled in [false, true]) {
    for (final (hostExtraMS, guestExtraMS) in [(-16000, 0), (0, -16000), (-16000, -16000), (3000, 3000)]) {
      testRoom(
        'copies of another length never go back to the previous item, host: $hostExtraMS guest: $guestExtraMS gapless: $isGaplessEnabled',
        () => [
          _FakeHandler(isGaplessEnabled: isGaplessEnabled)..copyExtraMS = hostExtraMS,
          _FakeHandler(isGaplessEnabled: isGaplessEnabled)..copyExtraMS = guestExtraMS,
        ],
        (room, members, wait) async {
          await wait(28000);
          for (final member in members) {
            expect(member.handler.changes, ['a', 'b']);
            expect((member.positionMS - room.timelineMS).abs(), lessThanOrEqualTo(1200));
          }
        },
      );
    }
  }

  testRoom('repeat one restarts without loading again', () => [_FakeHandler(), _FakeHandler()], (room, members, wait) async {
    room.send(PartyMsg.repeat(const PartyRepeat(mode: .one, times: 0)));
    await wait(25000);
    expect(room.hostState.currentEntry?.ytId, 'a');
    for (final member in members) {
      expect(member.handler.loads, ['a']);
      expect(member.jumps, isEmpty);
      expect(member.positionMS, inInclusiveRange(3000, 5500));
      expectOnTimeline(room, member);
    }
  });

  testRoom('an item nobody can load does not hold the party forever', () => [_FakeHandler(loadMS: 40000)], (room, members, wait) async {
    await wait(29000);
    expect(room.timelineMS, 0);
    await wait(6000);
    expect(room.timelineMS, greaterThan(3000));
    await wait(6000);
  });

  // -- fades run on a real stopwatch
  test('crossfade without automatic crossfade, a slow next item plays from its start & loads once', () async {
    Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

    final room = _Room(() => DateTime.now().millisecondsSinceEpoch);
    final host = await room.addMember(1, _FakeHandler(loadMS: 2000, isCrossfadeEnabled: true));
    room.send(PartyMsg.setQueue(_queue, index: 0, positionMS: 19000, playing: true));
    await wait(2000 + 1500 + 2000 + 5000);
    expect(host.jumps, [19000]);
    expect(host.handler.loads, ['a', 'b']);
    expect(room.hostState.currentEntry?.ytId, 'b');
    expect(host.positionMS, greaterThan(3000));
    expectOnTimeline(room, host);
    await room.dispose();
  });
}
