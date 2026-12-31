import 'package:basic_audio_handler/basic_audio_handler.dart';

import 'package:namida/class/track.dart';

enum PartyQueueRewrite {
  shuffleAll,
  shuffleNext,
  removeDuplicates,
  clear,
}

/// set on the audio handler only while the player is bound to a party.
/// `intercept*` return true when the action was taken over and must not run locally.
abstract class PartyPlayerGate {
  bool get forcesMixedQueue;

  /// whether skip commands would be accepted, for ui that animates before acting.
  bool get canSkip;

  /// what the local player does when an item ends, only a prediction of what the party timeline does.
  PlayerRepeatMode getPlaybackRepeatMode();

  /// the party's crossfade, followed instead of the user's own so every member starts the next item together.
  int get crossfadeMS;

  /// false when the local copy ends well before the party's, it waits for the party then.
  bool get canFlowIntoNextItem;

  bool interceptPlay();
  bool interceptPause({required bool isUserInitiated});
  bool interceptSeek(Duration position);

  /// [times] is only meaningful for [PlayerRepeatMode.forNtimes].
  bool interceptRepeatMode(PlayerRepeatMode mode, int times);

  /// [index] for a direct jump, otherwise [offset] is 1 or -1.
  bool interceptSkip({int? index, int offset = 0});

  /// returns whether the add was sent to the party.
  bool requestAdd(Iterable<Playable> items, {required bool insertNext, int? atIndex});

  /// [end] is exclusive.
  bool interceptRemove(int start, int end);

  /// indices follow the reorderable list convention, [newIndex] counts the dragged item.
  bool interceptReorder(int oldIndex, int newIndex);

  /// [sortedIndices] ascending & unique, they end up in order right after [afterIndex], -1 for the top.
  bool interceptMoveItems(List<int> sortedIndices, {required int afterIndex});

  bool interceptNewQueue(Iterable<Playable> queue, int index, {required bool startPlaying, required bool shuffle, required bool isPlayerQueue});
  bool interceptQueueRewrite(PartyQueueRewrite rewrite);

  /// the current item ended.
  bool interceptAutoAdvance();

  void onLocalIndexChanged(int index);
}
