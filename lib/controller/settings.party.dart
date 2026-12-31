part of 'settings_controller.dart';

class _PartySettings extends _SettingsKeysWriter {
  _PartySettings._internal();

  /// relay the user last created a room on, null means the default one.
  late final serverUrl = _key<String?>('serverUrl', null);
  late final createName = _key<String?>('createName', null);
  late final createPublic = _key('createPublic', false);
  late final createApproval = _key('createApproval', false);
  late final createWithQueue = _key('createWithQueue', true);
  late final hostOnThisDevice = _key('hostOnThisDevice', false);

  /// public rooms also show the current title & artist. off keeps the listing to room level info only.
  late final sharePlaying = _key('sharePlaying', false);
  late final listenOnThisDevice = _key('listenOnThisDevice', true);

  /// [PartyPermissions] bits the user last picked, null keeps the default ones.
  late final guestPermissions = _key<int?>('guestPermissions', null);

  /// plain text, every emoji is one reaction, kaomojis are separated by spaces or emojis.
  late final reactions = _key('reactions', _kDefaultReactions);

  /// `hid` of room owners whose public rooms are hidden while browsing.
  late final hiddenOwners = _keySet<String>('hiddenOwners', const {});

  /// rooms this device created or joined recently, newest first. see [PartyRoomMemory].
  late final recentRooms = _keyList<Map<String, dynamic>>('recentRooms', const []);

  static const _kDefaultReactions = '🔥❤️😴🎉👍😮';

  String get defaultReactions => _kDefaultReactions;

  static final _emojiRegex = RegExp(r'[\u{1F000}-\u{1FAFF}\u{FE0F}\u{20E3}]', unicode: true);
  static final _kaomojiRegex = RegExp(r'[\p{L}\p{P}^]', unicode: true);

  List<String> reactionsList() {
    final list = <String>[];
    var text = '';
    void addText() {
      _kaomojiRegex.hasMatch(text) ? list.add(text) : list.addAll(text.characters);
      text = '';
    }

    // -- grapheme clusters, an emoji is rarely a single code unit
    for (final character in reactions.value.characters) {
      final isEmoji = _emojiRegex.hasMatch(character);
      if (!isEmoji && character.trim().isNotEmpty) {
        text += character;
        continue;
      }
      addText();
      if (isEmoji) list.add(character);
    }
    addText();
    return list.isEmpty ? _kDefaultReactions.characters.toList() : list;
  }

  /// returns the new hidden state.
  bool toggleHiddenOwner(String hid) {
    final hidden = !hiddenOwners.value.contains(hid);
    hiddenOwners.update((owners) => hidden ? owners.add(hid) : owners.remove(hid));
    return hidden;
  }

  @override
  Set<String> get sensitiveKeys => const {'hiddenOwners', 'recentRooms'};

  @override
  String get filePath => AppPaths.SETTINGS_PARTY;
}
