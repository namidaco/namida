// all party logic by claude
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' show Colors;

import 'package:mdns_dart/mdns_dart.dart';
import 'package:namico_subscription_manager/core/enum.dart';
import 'package:namico_subscription_manager/namico_subscription_manager.dart';
import 'package:namida_party_relay/namida_party_relay.dart' show PartyRelayServer, PartyRelayConfig;
import 'package:youtipie/class/stream_info_item/stream_info_item.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/party/party_connection.dart';
import 'package:namida/controller/party/party_host.dart';
import 'package:namida/controller/party/party_player_binder.dart';
import 'package:namida/controller/party/party_protocol.dart';
import 'package:namida/controller/party/party_state.dart';
import 'package:namida/controller/platform/lan_service_discovery/lan_service_discovery.dart';
import 'package:namida/controller/platform/namida_channel/namida_channel.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/playlist_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';

part 'party_lan_discovery.dart';

class PartyController implements PartyConnectionListener, PartyHostDelegate, PartyBinderDelegate, PartyStateListener {
  static final inst = PartyController._();
  PartyController._();

  static final defaultServer = Uri.parse('https://party.namida.app');

  /// the relay the user last created a room on, [defaultServer] otherwise.
  static Uri get preferredServer {
    final stored = settings.party.serverUrl.value;
    if (stored == null || stored.isEmpty) return defaultServer;
    final uri = Uri.tryParse(stored);
    return uri != null && uri.hasScheme ? uri : defaultServer;
  }

  static const _inviteHost = 'namida.app';
  static const _invitePath = '/party';
  static const _inviteScheme = 'namida';
  static const _lanRelayPort = 62311;
  static const _inviteSchemeHost = 'party';

  /// the listing is only built when a device on the network asks for it, so it can always be fresh.
  static const _lanRelayConfig = PartyRelayConfig(maxRoomsTotal: 1, directoryRefreshInterval: Duration.zero);

  /// true from the moment a room is being joined until it is left.
  final isActive = false.obs;
  final status = PartyConnectionStatus.closed.obs;
  final isListening = true.obs;

  /// the party queue holds both local & youtube items for this device.
  final forcesMixedQueue = false.obs;

  final syncState = PartySyncState.idle.obs;

  /// bumped on every reaction, the ui reads [lastReaction].
  final reactionTick = 0.obs;
  (int, String)? lastReaction;

  /// what played in the last party, in order. kept after leaving so it can be saved.
  List<PartyEntry> get playedHistory => _playedHistory;
  final _playedHistory = <PartyEntry>[];

  String get playedRoomName => _playedRoomName;
  String _playedRoomName = '';

  // -- bumped when the matching part of [state] changes
  final infoTick = 0.obs;
  final queueTick = 0.obs;
  final anchorTick = 0.obs;
  final membersTick = 0.obs;
  final chatTick = 0.obs;
  final requestsTick = 0.obs;

  PartyState get state => _state;
  Uri? get server => _server;
  String? get code => _code;
  int get myN => _myN;
  int get hostN => _hostN;
  bool get hostOnline => _hostOnline;
  int get maxMembers => _maxMembers;
  PartyRoomOpts? get opts => _opts;
  List<PartyBan> get bans => _bans;
  Iterable<PartyJoinRequest> get joinRequests => _joinRequests.values;
  PartyPlayerBinder? get binder => _binder;

  @override
  bool get isHost => _myN != 0 && _myN == _hostN;

  @override
  PartyMember? get me => _state.members[_myN];

  PartyState _state = PartyState();
  PartyConnection? _connection;
  PartyRelayServer? _lanRelay;

  /// what others use to reach the room, differs from [_server] when we host the relay ourselves.
  Uri? _inviteServer;

  bool get isLanParty => _lanRelay != null;
  _PartyLanAdvertiser? _lanAdvertiser;
  PartyHost? _host;
  PartyPlayerBinder? _binder;

  Uri? _server;
  String? _code;
  String _pendingRoomName = '';
  bool _seedWithPlayerQueue = false;
  bool _pendingPublic = false;
  Timer? _summaryTimer;
  int _lastSummaryMS = 0;
  String? _sentSummaryName;
  String? _sentSummaryTitle;
  String? _sentSummaryArtist;
  int _myN = 0;
  int _hostN = 0;
  bool _hostOnline = false;
  int _maxMembers = 0;
  PartyRoomOpts? _opts;
  List<PartyBan> _bans = const [];
  bool _synced = false;
  bool _isNewRoom = false;
  bool _didHandOver = false;
  bool _missedBroadcast = false;
  final _relayMembers = <int, String>{};
  final _joinRequests = <String, PartyJoinRequest>{};
  int _lastDeniedNoticeMS = 0;

  // ------------------------------------------------------------ invites

  String? get inviteLink {
    final server = _inviteServer ?? _server;
    final code = _code;
    if (server == null || code == null) return null;
    return Uri(
      scheme: 'https',
      host: _inviteHost,
      path: _invitePath,
      queryParameters: {
        if (server != defaultServer) 's': server.toString(),
        'c': code,
      },
    ).toString();
  }

  /// ready to share, mentions what is playing when there is something.
  String? get inviteText {
    final link = inviteLink;
    if (link == null) return null;
    final entry = _state.currentEntry;
    if (entry == null || entry.title.isEmpty) return link;
    final track = entry.artist.isEmpty ? entry.title : '${entry.title} - ${entry.artist}';
    return '${lang.partyInviteTextListeningTo(name: track)}\n$link';
  }

  /// accepts an invite link or a bare room code.
  static PartyInvite? parseInvite(String text) {
    text = text.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri != null && ((uri.host == _inviteHost && uri.path == _invitePath) || (uri.scheme == _inviteScheme && uri.host == _inviteSchemeHost))) {
      final code = uri.queryParameters['c'];
      if (code == null || code.isEmpty) return null;
      final s = uri.queryParameters['s'];
      final server = s == null ? defaultServer : Uri.tryParse(s);
      if (server == null || !server.hasScheme) return null;
      return PartyInvite(server, code.toUpperCase());
    }
    final code = parseRoomCode(text);
    if (code != null) return PartyInvite(defaultServer, code);
    return null;
  }

  static final _roomCodeRegex = RegExp(r'^[A-Z2-9]{8}$');
  static final _portRegex = RegExp(r'^\d{1,5}$');

  /// uppercased, null when [text] isn't a room code. also reads what [formatRoomCode] shows.
  static String? parseRoomCode(String text) {
    final code = text.trim().replaceAll(' ', '').toUpperCase();
    return _roomCodeRegex.hasMatch(code) ? code : null;
  }

  static const _roomCodeLength = 8;

  /// two groups, easier to read out.
  static String formatRoomCode(String code) {
    if (code.length != _roomCodeLength) return code;
    const middle = _roomCodeLength ~/ 2;
    final firstHalf = code.substring(0, middle);
    final secondHalf = code.substring(middle);
    return '$firstHalf $secondHalf';
  }

  /// a local host's ip typed instead of an invite, with an optional port. the code is asked separately.
  static Uri? parseServerAddress(String text) {
    text = text.trim();
    final address = InternetAddress.tryParse(text);
    if (address != null) return Uri(scheme: 'http', host: address.address, port: _lanRelayPort);
    final colon = text.lastIndexOf(':');
    if (colon <= 0) return null;
    final portText = text.substring(colon + 1);
    if (!_portRegex.hasMatch(portText)) return null;
    final port = int.parse(portText);
    if (port == 0 || port > 65535) return null;
    var host = text.substring(0, colon);
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
      if (!host.contains(':')) return null;
    } else if (host.contains(':')) {
      return null;
    }
    final ip = InternetAddress.tryParse(host);
    if (ip == null) return null;
    return Uri(scheme: 'http', host: ip.address, port: port);
  }

  // ------------------------------------------------------------ remembered rooms

  static const _maxRecentRooms = 8;

  /// newest first, stale ones dropped.
  static List<PartyRoomMemory> recentRooms() {
    final rooms = <PartyRoomMemory>[];
    for (final map in settings.party.recentRooms.value) {
      final room = PartyRoomMemory.fromMap(map);
      if (room != null && !room.isStale) rooms.add(room);
    }
    return rooms;
  }

  static void _rememberRoom(PartyRoomMemory room) {
    settings.party.recentRooms.update((stored) {
      stored.removeWhere((e) => e['c'] == room.code && e['s'] == room.server.toString());
      stored.insert(0, room.toMap());
      stored.removeWhere((e) {
        final stored = PartyRoomMemory.fromMap(e);
        return stored == null || stored.isStale;
      });
      if (stored.length > _maxRecentRooms) stored.removeRange(_maxRecentRooms, stored.length);
    });
  }

  static void forgetRoom(PartyRoomMemory room) {
    settings.party.recentRooms.update((stored) => stored.removeWhere((e) => e['c'] == room.code && e['s'] == room.server.toString()));
  }

  /// see [_join].
  Future<String?> rejoin(PartyRoomMemory room, {required bool listening}) {
    return _join(
      server: room.server,
      code: room.code,
      token: room.token,
      password: null,
      listening: listening,
    );
  }

  /// closes a room we host from outside of it, used to free a slot when the rooms limit is hit.
  static Future<bool> closeRemoteRoom(PartyRoomMemory room) async {
    final token = room.token;
    if (token == null || !room.hosted) return false;
    final closed = await _RoomCloser(room, token).run();
    if (closed) forgetRoom(room);
    return closed;
  }

  // ------------------------------------------------------------ create / join / leave

  static const kAlreadyInPartyError = 'already_in_party';
  static const kBadPasswordError = 'bad_password';

  bool _isStarting = false;
  Future<void>? _previousSessionEnding;

  /// one party at a time. returns a relay error code on failure.
  Future<String?> _startSession(Future<String?> Function() start) async {
    if (isActive.value || _isStarting) return kAlreadyInPartyError;
    _isStarting = true;
    try {
      await _previousSessionEnding;
      return await start();
    } finally {
      _isStarting = false;
    }
  }

  /// returns a relay error code on failure.
  Future<String?> createRoom({
    Uri? server,
    required String roomName,
    required bool listening,
    bool approval = false,
    bool isPublic = false,
    String? password,
    String? serverPassword,
    bool seedWithPlayerQueue = true,
  }) {
    return _startSession(() async {
      final relayServer = server ?? defaultServer;
      final name = await SyncUtils.currentDeviceName;
      final deviceId = await SyncUtils.currentDeviceId;
      final isNamidaServer = relayServer == defaultServer;

      Future<Map<String, dynamic>> postRoom(Map<String, dynamic>? auth) {
        return _postJson(relayServer.resolve('/v1/rooms'), {
          'pv': kPartyVersion,
          'name': _displayName(name),
          'did': deviceId,
          'auth': auth,
          'opts': {'approval': approval, 'password': password, 'public': isPublic},
        });
      }

      Map<String, dynamic> response;
      try {
        final auth = serverPassword != null ? {'kind': 'password', 'password': serverPassword} : await _membershipProof(canBeFree: isNamidaServer);
        response = await postRoom(auth);
        final isCouponRefused = auth?['kind'] == 'supabase' && response['error'] == 'membership_invalid';
        if (isCouponRefused && isNamidaServer) {
          final patreonProof = await _patreonProof();
          if (patreonProof != null) response = await postRoom(patreonProof);
        }
      } catch (e, st) {
        logger.error('party create failed', e: e, st: st);
        return 'unreachable';
      }
      final error = response['error'];
      if (error != null) {
        // -- the relay can change its limits anytime
        _serverInfoCache.remove(relayServer.toString());
        final isRefused = error == 'membership_required' || error == 'membership_invalid';
        if (isRefused && isNamidaServer) {
          final access = await createAccess(relayServer);
          if (access?.freeRoomLimits != null) return kFreeRoomSignInError;
        }
        return error.toString();
      }
      final code = response['code'];
      final token = response['token'];
      if (code is! String || token is! String) return 'unreachable';

      final serverToRemember = relayServer == defaultServer ? null : relayServer.toString();
      if (settings.party.serverUrl.value != serverToRemember) {
        settings.party.serverUrl.save(serverToRemember);
      }

      _pendingRoomName = roomName.trim().isEmpty ? _displayName(name) : roomName.trim();
      _seedWithPlayerQueue = seedWithPlayerQueue;
      _pendingPublic = isPublic;
      await _connect(
        server: relayServer,
        code: code,
        token: token,
        password: null,
        listening: listening,
        isNewRoom: true,
      );
      return null;
    });
  }

  /// hosts the relay on this device, for parties over the local network (or a forwarded port).
  Future<String?> createLanRoom({
    required String roomName,
    required bool listening,
    bool approval = false,
    bool isPublic = false,
    String? password,
    bool seedWithPlayerQueue = true,
  }) {
    return _startSession(() async {
      final name = await SyncUtils.currentDeviceName;
      final deviceId = await SyncUtils.currentDeviceId;
      final PartyRelayServer relay;
      try {
        relay = await PartyRelayServer.start(
          port: _lanRelayPort,
          config: _lanRelayConfig,
        ).catchError((_) => PartyRelayServer.start(config: _lanRelayConfig));
      } catch (e, st) {
        logger.error('party lan relay failed to start', e: e, st: st);
        return 'unreachable';
      }
      final created = relay.createRoom(
        name: _displayName(name),
        did: deviceId,
        pv: kPartyVersion,
        approval: approval,
        password: password,
        public: isPublic,
      );
      final lanAddress = (await SyncUtils.getPreferredInterface())?.addresses.firstOrNull?.address;

      _pendingRoomName = roomName.trim().isEmpty ? _displayName(name) : roomName.trim();
      _seedWithPlayerQueue = seedWithPlayerQueue;
      _pendingPublic = isPublic;
      await _connect(
        server: Uri(scheme: 'http', host: '127.0.0.1', port: relay.port),
        code: created.code,
        token: created.token,
        password: null,
        listening: listening,
        isNewRoom: true,
        lanRelay: relay,
        inviteServer: lanAddress == null ? null : Uri(scheme: 'http', host: lanAddress, port: relay.port),
      );
      return null;
    });
  }

  /// see [_join].
  Future<String?> joinRoom({required Uri server, required String code, String? password, required bool listening}) {
    return _join(
      server: server,
      code: code,
      token: null,
      password: password,
      listening: listening,
    );
  }

  Completer<String?>? _joinCompleter;

  /// completes once the room lets us in or we leave before that, with a relay error code if it refused us.
  Future<String?> _join({
    required Uri server,
    required String code,
    required String? token,
    required String? password,
    required bool listening,
  }) async {
    final joinCompleter = Completer<String?>();
    final startError = await _startSession(() async {
      _joinCompleter = joinCompleter;
      _seedWithPlayerQueue = false;
      await _connect(
        server: server,
        code: code,
        token: token,
        password: password,
        listening: listening,
        isNewRoom: false,
      );
      return null;
    });
    if (startError != null) return startError;
    return joinCompleter.future;
  }

  void _completeJoin([String? error]) {
    _joinCompleter?.completeIfWasnt(error);
    _joinCompleter = null;
  }

  /// [isNewRoom] means we just created it, so there is no state anywhere yet.
  Future<void> _connect({
    required Uri server,
    required String code,
    required String? token,
    required String? password,
    required bool listening,
    required bool isNewRoom,
    PartyRelayServer? lanRelay,
    Uri? inviteServer,
  }) async {
    final name = await SyncUtils.currentDeviceName;
    final deviceId = await SyncUtils.currentDeviceId;
    _resetSession();
    _isNewRoom = isNewRoom;
    _lanRelay = lanRelay;
    _inviteServer = inviteServer;
    _server = server;
    _code = code;
    isListening.value = listening;
    isActive.value = true;
    for (final key in _ownCrossfadeKeys) {
      key.addListener(_pushOwnCrossfade);
    }
    final wsUri = server.replace(scheme: server.scheme == 'https' ? 'wss' : 'ws', path: '/v1/room/$code');
    final connection = PartyConnection(
      roomUri: wsUri,
      partyVersion: kPartyVersion,
      name: _displayName(name),
      deviceId: deviceId,
      listener: this,
      token: token,
      password: password,
    );
    _connection = connection;
    await connection.connect();
  }

  Future<void> leave({bool closeRoom = false}) async {
    final connection = _connection;
    if (connection == null) return;
    // -- our own relay dies with us, so the room is gone for everyone either way
    final isLan = isLanParty;
    final isClosingRoom = (closeRoom || isLan) && isHost;
    final isRoomGone = isClosingRoom || isLan;
    final memory = _currentRoomMemory();
    // -- before the session ends, the lobby reads the rooms once it shows
    if (memory != null && isRoomGone) forgetRoom(memory);
    var isCloseSent = false;
    if (isClosingRoom) isCloseSent = connection.closeRoom();
    await connection.leave();
    await _endSession();
    if (memory == null) return;
    // -- the close never left while reconnecting
    if (isClosingRoom && !isCloseSent && !isLan) unawaited(closeRemoteRoom(memory));
  }

  Future<void> _endSession() {
    final ending = _cleanup();
    _previousSessionEnding = ending;
    return ending;
  }

  /// state is reset before [isActive] drops, so a party started right after never sees this one's leftovers.
  Future<void> _cleanup() async {
    _connection = null;
    _completeJoin();
    _summaryTimer?.cancel();
    _summaryTimer = null;
    _lastSummaryMS = 0;
    _sentSummaryName = null;
    _sentSummaryTitle = null;
    _sentSummaryArtist = null;
    _pendingPublic = false;
    for (final key in _ownCrossfadeKeys) {
      key.removeListener(_pushOwnCrossfade);
    }
    _host?.dispose();
    _host = null;
    final binder = _binder;
    _binder = null;
    _lanAdvertiser?.stop();
    _lanAdvertiser = null;
    final lanRelay = _lanRelay;
    _lanRelay = null;
    _resetSession();
    isActive.value = false;
    status.value = .closed;
    await binder?.unbind(restoreQueue: true);
    await lanRelay?.close();
  }

  void _resetSession() {
    _state = PartyState()..listener = this;
    syncState.value = .idle;
    _myN = 0;
    _hostN = 0;
    _hostOnline = false;
    _maxMembers = 0;
    _opts = null;
    _bans = const [];
    _synced = false;
    _syncRetryTimer?.cancel();
    _syncRetryTimer = null;
    _isNewRoom = false;
    _didHandOver = false;
    _missedBroadcast = false;
    _relayMembers.clear();
    _joinRequests.clear();
    _server = null;
    _inviteServer = null;
    _code = null;
    _bumpAll();
  }

  void _bumpAll() {
    infoTick.value++;
    queueTick.value++;
    anchorTick.value++;
    membersTick.value++;
    chatTick.value++;
    requestsTick.value++;
  }

  static String _displayName(String name) {
    name = name.trim();
    if (name.isEmpty) return 'Namida';
    return _cappedText(name, 32);
  }

  static String _cappedText(String text, int maxLength) => text.length > maxLength ? text.substring(0, maxLength) : text;

  /// [canBeFree] allows a patreon login without a membership.
  Future<Map<String, dynamic>?> _membershipProof({required bool canBeFree}) async {
    final membership = YoutubeAccountController.membership;
    final patreonMS = membership.userMembershipTypePatreon.value;
    final hasPatreon = patreonMS != null && patreonMS.index >= MembershipType.cutie.index;
    final isPatreonHighest = hasPatreon && patreonMS == membership.userMembershipTypeGlobal.value;
    if (isPatreonHighest) {
      final patreonProof = await _patreonProof();
      if (patreonProof != null) return patreonProof;
    }
    final couponProof = await _couponProof();
    if (couponProof != null) return couponProof;
    final canUsePatreon = hasPatreon || canBeFree;
    return canUsePatreon && !isPatreonHighest ? await _patreonProof() : null;
  }

  static Future<Map<String, dynamic>?> _patreonProof() async {
    final token = await NamicoSubscriptionManager.patreon.getValidToken();
    if (token == null) return null;
    return {'kind': 'patreon', 'token': token.accessToken};
  }

  static Future<Map<String, dynamic>?> _couponProof() async {
    final membership = YoutubeAccountController.membership;
    final sub = membership.userSupabaseSub.value ?? await NamicoSubscriptionManager.supabase.getUserSubInCache();
    final id = sub?.uuid;
    final email = sub?.email;
    if (id == null || email == null) return null;
    final deviceId = await NamidaDeviceInfo.fetchDeviceId();
    if (deviceId == null) return null;
    return {'kind': 'supabase', 'id': id, 'email': email, 'deviceId': deviceId, 'os': Platform.operatingSystem};
  }

  static Future<Map<String, dynamic>?> _getJson(Uri uri, {Duration connectionTimeout = const Duration(seconds: 15)}) async {
    final client = HttpClient()..connectionTimeout = connectionTimeout;
    try {
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final text = await response.transform(utf8.decoder).join();
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> _postJson(Uri uri, Map<String, dynamic> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(const Duration(seconds: 30));
      final text = await response.transform(utf8.decoder).join();
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  // ------------------------------------------------------------ directory

  static const _summaryMinIntervalMS = 20000;
  static const _summaryNameMaxLength = 48;
  static const _summaryTextMaxLength = 80;
  static final _serverInfoCache = <String, Map<String, dynamic>>{};

  /// `/v1/info` of [server], null when it could not be reached.
  /// only a reply is cached, so an outage never sticks for the session.
  static Future<Map<String, dynamic>?> serverInfo(Uri server) async {
    final key = server.toString();
    final known = _serverInfoCache[key];
    if (known != null) return known;
    try {
      final info = await _getJson(server.resolve('/v1/info'));
      if (info != null) _serverInfoCache[key] = info;
      return info;
    } catch (_) {
      return null;
    }
  }

  /// whether [server] serves a public room listing, null when it could not be reached.
  static Future<bool?> supportsDirectory(Uri server) async {
    final info = await serverInfo(server);
    return info == null ? null : info['directory'] == true;
  }

  /// null when [server] could not be reached.
  static Future<PartyCreateAccess?> createAccess(Uri server) async {
    final info = await serverInfo(server);
    return info == null ? null : PartyCreateAccess.fromInfo(info);
  }

  /// the room slots are full, not a membership problem, it is fixed by closing a room.
  static const kRoomsLimitError = 'rooms_limit';

  /// a free room is possible, but there is no valid patreon login.
  static const kFreeRoomSignInError = 'free_room_sign_in';

  /// errors that signing in or a higher membership fixes.
  static bool isMembershipError(String code) => switch (code) {
    'membership_required' || 'membership_invalid' || 'free_rooms_full' || kFreeRoomSignInError => true,
    _ => false,
  };

  /// null when the listing could not be fetched.
  static Future<PartyRoomsPage?> listRooms({Uri? server, String? after, int limit = 25}) {
    final listServer = server ?? defaultServer;
    return _fetchRooms(listServer, isLocal: false, after: after, limit: limit);
  }

  /// public rooms hosted by devices on the local network.
  static Future<List<PartyPublicRoom>> discoverLanRooms() => _PartyLanScanner.scan();

  static Future<PartyRoomsPage?> _fetchRooms(
    Uri server, {
    required bool isLocal,
    String? after,
    int limit = 25,
    Duration connectionTimeout = const Duration(seconds: 15),
  }) async {
    // -- rooms of real people
    if (kScreenshotsMode) return const PartyRoomsPage([], null);
    try {
      final uri = server
          .resolve('/v1/rooms')
          .replace(
            queryParameters: {
              'limit': '$limit',
              'after': ?after,
            },
          );
      final map = await _getJson(uri, connectionTimeout: connectionTimeout);
      final rooms = map?['rooms'];
      if (rooms is! List) return null;
      final hidden = settings.party.hiddenOwners.value;
      final parsed = <PartyPublicRoom>[];
      for (final raw in rooms) {
        final room = PartyPublicRoom.fromMap(raw, server: server, isLocal: isLocal);
        if (room != null && !hidden.contains(room.ownerId)) parsed.add(room);
      }
      return PartyRoomsPage(parsed, map!['next'] as String?);
    } catch (e, st) {
      logger.error('party rooms listing failed', e: e, st: st);
      return null;
    }
  }

  PartyRoomMemory? _currentRoomMemory() {
    final server = _inviteServer ?? _server;
    final code = _code;
    if (server == null || code == null) return null;
    return PartyRoomMemory(
      code: code,
      server: server,
      token: _connection?.token,
      name: _state.roomName,
      hosted: isHost,
      atMS: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _rememberCurrentRoom() {
    final memory = _currentRoomMemory();
    if (memory != null) _rememberRoom(memory);
  }

  /// saves what played into a local playlist, a youtube one, or both. returns how many entries landed.
  Future<int> saveHistoryAsPlaylist(String name) async {
    final entries = _playedHistory;
    if (entries.isEmpty) return 0;
    final localIndex = await SyncPathResolver.localCoreIndex();
    final tracks = <Track>[];
    final videoIds = <String>[];
    for (final entry in entries) {
      final ytId = entry.ytId;
      if (ytId != null) {
        videoIds.add(ytId);
        continue;
      }
      final local = localIndex[entry.fingerprint];
      if (local != null) {
        tracks.add(local);
        continue;
      }
      final fallback = entry.fallbackYtId;
      if (fallback != null) videoIds.add(fallback);
    }
    if (tracks.isNotEmpty) await PlaylistController.inst.addNewPlaylist(name, tracks: tracks);
    if (videoIds.isNotEmpty) YoutubePlaylistController.inst.addNewPlaylist(name, videoIds: videoIds);
    return tracks.length + videoIds.length;
  }

  void _recordPlayed() {
    final entry = _state.currentEntry;
    if (entry == null || _playedHistory.lastOrNull?.id == entry.id) return;
    if (_playedHistory.length >= PartyLimits.maxEntries) _playedHistory.removeAt(0);
    _playedHistory.add(entry);
    _playedRoomName = _state.roomName;
  }

  void _pushSummary({bool force = false}) {
    if (_host == null || _opts?.isPublic != true) return;
    // -- the relay refuses longer ones instead of cutting them
    final name = _cappedText(_state.roomName, _summaryNameMaxLength);
    // -- without it the summary only changes with the room itself, which is a handful of pushes per party
    final entry = settings.party.sharePlaying.value ? _state.currentEntry : null;
    final fullTitle = entry?.title ?? '';
    final fullArtist = entry?.artist ?? '';
    final title = _cappedText(fullTitle, _summaryTextMaxLength);
    final artist = _cappedText(fullArtist, _summaryTextMaxLength);
    if (!force && name == _sentSummaryName && title == _sentSummaryTitle && artist == _sentSummaryArtist) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final elapsed = now - _lastSummaryMS;
    if (elapsed < _summaryMinIntervalMS) {
      // -- the relay refreshes the listing on its own schedule, sending faster only burns rate budget
      _summaryTimer ??= Timer(Duration(milliseconds: _summaryMinIntervalMS - elapsed), () {
        _summaryTimer = null;
        _pushSummary();
      });
      return;
    }
    _summaryTimer?.cancel();
    _summaryTimer = null;
    _lastSummaryMS = now;
    _sentSummaryName = name;
    _sentSummaryTitle = title;
    _sentSummaryArtist = artist;
    _connection?.sendSummary(name: name, title: title, artist: artist);
  }

  /// devices on the local network can find a public room on our own relay, only while it stays public.
  void _updateLanAdvertising() {
    final lanRelay = _lanRelay;
    final code = _code;
    final shouldAdvertise = lanRelay != null && code != null && _opts?.isPublic == true;
    if (shouldAdvertise) {
      _lanAdvertiser ??= _PartyLanAdvertiser.start(port: lanRelay.port, code: code);
    } else {
      _lanAdvertiser?.stop();
      _lanAdvertiser = null;
    }
  }

  // ------------------------------------------------------------ member actions

  @override
  void sendCommand(PartyMsg command) {
    _binder?.onOwnCommand(command.type);
    final host = _host;
    if (host != null) {
      host.onCommand(_myN, command);
      return;
    }
    if (!_hostOnline) return;
    _connection?.sendData(PartyRoute.toHost, command.encode());
  }

  void sendChat(String text) => sendCommand(PartyMsg.chat(text));
  void sendReaction(String emoji) => sendCommand(PartyMsg.react(emoji));
  void kick(int n, {bool ban = false}) => sendCommand(PartyMsg.kick(n, ban: ban));
  void setRole(int n, PartyRole role) => sendCommand(PartyMsg.role(n, role));
  void setPermissions(PartyPermissions perms) {
    sendCommand(PartyMsg.perms(perms));
    settings.party.guestPermissions.save(perms.toBits());
  }

  void unban(String banId) => _connection?.unban(banId);
  void transferHost(int n) => _connection?.transferHost(n);
  void setSharePlaying(bool share) {
    if (settings.party.sharePlaying.value == share) return;
    settings.party.sharePlaying.save(share);
    _pushSummary(force: true);
  }

  void setRoomOpts({bool? approval, bool? locked, bool? isPublic, String? password, bool clearPassword = false}) {
    _connection?.setOpts(
      approval: approval,
      locked: locked,
      isPublic: isPublic,
      password: password,
      clearPassword: clearPassword,
    );
  }

  void answerJoinRequest(String requestId, bool accept) {
    final isSent = _connection?.approve(requestId, accept) ?? false;
    // -- the relay sends the request again once we are back
    if (!isSent) return;
    if (_joinRequests.remove(requestId) != null) requestsTick.value++;
  }

  void answerAllJoinRequests(bool accept) {
    _joinRequests.removeWhere((requestId, _) => _connection?.approve(requestId, accept) ?? false);
    requestsTick.value++;
  }

  Future<void> setListening(bool listening) async {
    if (isListening.value == listening) return;
    isListening.value = listening;
    sendCommand(PartyMsg.listening(listening));
    await _ensureBinder();
    _binder?.setListening(listening);
  }

  /// the player follows the party for the whole stay, listening only decides whether it makes sound.
  Future<void> _ensureBinder() async {
    if (_binder != null) return;
    final binder = PartyPlayerBinder(_state, this);
    _binder = binder;
    await binder.bind(listening: isListening.value);
    // -- the ui shows what plays here for each entry
    queueTick.value++;
  }

  // ------------------------------------------------------------ PartyBinderDelegate

  @override
  int nowMS() => _connection?.nowMS() ?? DateTime.now().millisecondsSinceEpoch;

  @override
  void notifyDenied(PartyDenyReason reason, {String? details}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastDeniedNoticeMS < 2000) return;
    _lastDeniedNoticeMS = now;
    snackyy(
      icon: Broken.warning_2,
      title: lang.partyListeningParty,
      message: switch (reason) {
        PartyDenyReason.permission => lang.partyNoPermission,
        PartyDenyReason.queueFull => lang.partyQueueFull,
        PartyDenyReason.invalid => lang.partyInvalidAction,
      },
      top: false,
      isError: true,
    );
  }

  @override
  void onForcesMixedQueueChanged(bool forcesMixedQueue) => this.forcesMixedQueue.value = forcesMixedQueue;

  // ------------------------------------------------------------ PartyConnectionListener

  @override
  void onStatus(PartyConnectionStatus status) => this.status.value = status;

  @override
  void onWelcome(PartyWelcome welcome) {
    final isFirstWelcome = _myN == 0;
    if (isFirstWelcome) _playedHistory.clear();
    _myN = welcome.n;
    _hostN = welcome.hostN;
    _hostOnline = welcome.hostOnline;
    _maxMembers = welcome.maxMembers;
    _opts = welcome.opts;
    _updateLanAdvertising();
    _relayMembers
      ..clear()
      ..addAll(welcome.members);
    // -- the relay sends both again to whoever is host
    _clearHostOnlyState();
    infoTick.value++;
    _completeJoin();

    if (isHost) {
      _becomeHost(isFirstWelcome: _host == null);
    } else {
      _host?.dispose();
      _host = null;
      _synced = false;
      if (_hostOnline) _requestSync(PartyMsg.hello(listening: isListening.value));
    }
    _rememberCurrentRoom();
    _ensureBinder();
    if (isHost) {
      if (_pendingPublic && !welcome.opts.isPublic && welcome.opts.canBePublic) {
        _connection?.setOpts(isPublic: true);
      } else {
        _pushSummary(force: true);
      }
    }
  }

  void _becomeHost({required bool isFirstWelcome}) {
    final existing = _host;
    if (existing != null) {
      // -- we reconnected, what we changed meanwhile never left & members came and went
      if (_missedBroadcast) {
        _missedBroadcast = false;
        existing.broadcastSnapshot();
      }
      for (final n in _state.members.keys.toList()) {
        // -- how they left was missed, so no role is kept for them
        if (!_relayMembers.containsKey(n)) existing.onMemberLeft(n, lost: false);
      }
      for (final e in _relayMembers.entries) {
        if (!_state.members.containsKey(e.key)) existing.onMemberJoined(e.key, e.value);
      }
      existing.pushSuccessors();
      return;
    }
    if (_state.epoch == 0 && !_isNewRoom && _handOverToMember()) return;
    _synced = true;
    final crossfadeMS = Player.inst.getOwnCrossfadeMS();
    if (_state.epoch == 0) {
      final repeat = PartyRepeat(mode: settings.player.repeatMode.value, times: Player.inst.numberOfRepeats.value);
      final permissionsBits = settings.party.guestPermissions.value;
      final opts = _opts;
      final isPublicRoom = opts != null && (opts.isPublic || (_pendingPublic && opts.canBePublic));
      _host = PartyHost.create(
        state: _state,
        selfN: _myN,
        selfName: _relayMembers[_myN] ?? '',
        roomName: _pendingRoomName,
        listening: isListening.value,
        repeat: repeat,
        crossfadeMS: crossfadeMS,
        perms: permissionsBits == null ? PartyPermissions(add: !isPublicRoom) : PartyPermissions.fromBits(permissionsBits),
        delegate: this,
      );
      for (final e in _relayMembers.entries) {
        if (e.key != _myN) _host!.onMemberJoined(e.key, e.value);
      }
      if (_seedWithPlayerQueue) _seedQueueFromPlayer();
    } else {
      _host = PartyHost.takeOver(
        state: _state,
        selfN: _myN,
        connected: Map.of(_relayMembers),
        crossfadeMS: crossfadeMS,
        delegate: this,
      );
      if (!isFirstWelcome) {
        snackyy(
          icon: Broken.crown_1,
          title: lang.partyListeningParty,
          message: lang.partyYouAreHostNow,
          top: false,
        );
      }
    }
  }

  /// host without the room state (rejoined as host, or promoted before our snapshot) while others hold it.
  /// starting over would wipe it for everyone. only once, in case they have nothing either.
  bool _handOverToMember() {
    if (_didHandOver) return false;
    int? target;
    for (final n in _relayMembers.keys) {
      if (n != _myN && (target == null || n < target)) target = n;
    }
    if (target == null) return false;
    _didHandOver = true;
    _connection?.transferHost(target);
    return true;
  }

  void _seedQueueFromPlayer() {
    _seedWithPlayerQueue = false;
    final player = Player.inst;
    final queue = player.currentQueue.value;
    if (queue.isEmpty) return;
    final drafts = queue.take(PartyLimits.maxEntries).map(PartyPlayerBinder.entryOf).toList();
    sendCommand(
      PartyMsg.setQueue(
        drafts,
        index: player.currentIndex.value.clampInt(0, drafts.length - 1),
        positionMS: player.nowPlayingPosition.value,
        playing: player.playWhenReady.value,
      ),
    );
  }

  /// what [Player.getOwnCrossfadeMS] reads.
  static final _ownCrossfadeKeys = <SettingsKey>[settings.player.enableCrossFade, settings.player.enableGaplessPlayback, settings.player.crossFadeAutoTriggerSeconds];

  void _pushOwnCrossfade() {
    final host = _host;
    if (host == null) return;
    final crossfadeMS = Player.inst.getOwnCrossfadeMS();
    host.setCrossfade(crossfadeMS);
  }

  void _clearHostOnlyState() {
    _bans = const [];
    if (_joinRequests.isEmpty) return;
    _joinRequests.clear();
    requestsTick.value++;
  }

  @override
  void onMemberJoined(int n, String name) {
    _relayMembers[n] = name;
    _host?.onMemberJoined(n, name);
  }

  @override
  void onMemberLeft(int n, String reason) {
    _relayMembers.remove(n);
    _host?.onMemberLeft(n, lost: reason == 'lost');
  }

  @override
  void onHostChanged(int n, bool online) {
    final wasHost = isHost;
    _hostN = n;
    _hostOnline = online;
    infoTick.value++;
    if (isHost != wasHost) _rememberCurrentRoom();
    if (isHost) {
      if (!wasHost) _becomeHost(isFirstWelcome: false);
      return;
    }
    if (wasHost) {
      _host?.dispose();
      _host = null;
      _clearHostOnlyState();
    }
    // -- a host came back or took over while we were waiting for a snapshot
    if (online && !_synced) _requestSync(PartyMsg.hello(listening: isListening.value));
  }

  @override
  void onOpts(PartyRoomOpts opts) {
    final wasPublic = _opts?.isPublic;
    _opts = opts;
    _updateLanAdvertising();
    infoTick.value++;
    if (opts.isPublic && wasPublic != true) _pushSummary(force: true);
  }

  @override
  void onJoinRequest(String requestId, String name, String deviceId) {
    final request = PartyJoinRequest(requestId, name, deviceId);
    _joinRequests[requestId] = request;
    requestsTick.value++;
    if (!_isPartyPageVisible()) _notifyJoinRequest(request);
  }

  static bool _isPartyPageVisible() {
    if (NamidaNavigator.inst.currentRoute?.route != RouteType.PAGE_party) return false;
    if (Dimensions.inst.miniplayerIsWideScreen) return true;
    final miniplayerController = MiniPlayerController.inst;
    final isYTPlayerExpanded = miniplayerController.ytMiniplayerKey.currentState?.isExpanded == true;
    return miniplayerController.isMinimized && !isYTPlayerExpanded;
  }

  SnackbarController? _joinRequestSnackbar;

  void _notifyJoinRequest(PartyJoinRequest request) {
    _joinRequestSnackbar?.close();
    _joinRequestSnackbar = snackyy(
      icon: Broken.user_add,
      title: lang.partyJoinRequests,
      message: request.name,
      displayDuration: SnackDisplayDuration.tutorial,
      button: SnackbarButton(
        text: lang.accept,
        function: () => answerJoinRequest(request.id, true),
      ),
    );
  }

  @override
  void onJoinRequestGone(String requestId) {
    if (_joinRequests.remove(requestId) != null) requestsTick.value++;
  }

  @override
  void onBans(List<PartyBan> bans) {
    _bans = bans;
    infoTick.value++;
  }

  @override
  void onData(int route, int senderN, Uint8List payload) {
    final PartyMsg msg;
    try {
      msg = PartyMsg.decode(payload);
    } catch (_) {
      return;
    }
    if (route == PartyRoute.toHost) {
      _host?.onCommand(senderN, msg);
      return;
    }
    if (senderN != _hostN || isHost || msg.type.isCommand) return;
    _onEvent(msg);
  }

  void _onEvent(PartyMsg event) {
    if (event.type == PartyMsgType.denied) {
      final reason = event.data['r'];
      notifyDenied(reason is int && reason < PartyDenyReason.values.length ? PartyDenyReason.values[reason] : .invalid);
      return;
    }
    final isSnapshot = event.type == PartyMsgType.snapshot;
    if (!_synced && !isSnapshot && !_state.isLoading) return;
    final previousRoomName = _state.roomName;
    if (_state.apply(event)) {
      _synced = true;
      if (isSnapshot) {
        // -- chat & the room name only come with snapshots
        chatTick.value++;
        if (_state.roomName != previousRoomName) _rememberCurrentRoom();
      }
      return;
    }
    if (!_synced) return;
    _synced = false;
    _requestSync(const PartyMsg.sync());
  }

  static const _syncRetryBaseMS = 5000;
  static const _syncRetryMaxMS = 30000;
  Timer? _syncRetryTimer;
  int _syncRetries = 0;

  /// keeps asking until a snapshot lands, one dropped frame would otherwise leave us stuck.
  void _requestSync(PartyMsg request, {bool isRetry = false}) {
    if (!isRetry) _syncRetries = 0;
    final payload = request.encode();
    _connection?.sendData(PartyRoute.toHost, payload);
    final delayMS = (_syncRetryBaseMS << _syncRetries).withMaximum(_syncRetryMaxMS);
    if (delayMS < _syncRetryMaxMS) _syncRetries++;
    _syncRetryTimer?.cancel();
    _syncRetryTimer = Timer(Duration(milliseconds: delayMS), () {
      _syncRetryTimer = null;
      final isSynced = _synced && !_state.isLoading;
      if (isSynced || isHost || !_hostOnline) return;
      _requestSync(const PartyMsg.sync(), isRetry: true);
    });
  }

  @override
  void onRelayError(String code) {
    if (code == 'rate_limited') notifyDenied(.invalid);
  }

  @override
  void onFatal(String code, Map<String, dynamic> details) {
    final wasActive = isActive.value;
    final wasJoining = _joinCompleter != null;
    if (_isGoneForGood(code)) {
      final memory = _currentRoomMemory();
      if (memory != null) forgetRoom(memory);
    }
    _completeJoin(code);
    _endSession();
    if (!wasActive || wasJoining) return;
    snackyy(
      icon: Broken.warning_2,
      title: lang.partyListeningParty,
      message: fatalMessage(code),
      borderColor: Colors.red.withOpacityExt(0.4),
      isError: true,
    );
  }

  /// the room can never be reached again, unlike a kick or a wrong password.
  static bool _isGoneForGood(String code) => code == 'not_found' || code == 'closed' || code == 'banned';

  static String fatalMessage(String code) {
    return switch (code) {
      'closed' => lang.partyClosed,
      'kicked' => lang.partyKicked,
      'banned' => lang.partyBanned,
      'version_mismatch' => lang.versionMismatchMakeSureBothAppsAreOnTheSameVersion,
      'not_found' => lang.partyNotFound,
      'full' => lang.partyFull,
      kBadPasswordError => lang.partyWrongPassword,
      'rejected' => lang.partyJoinRejected,
      'locked' => lang.partyLocked,
      'host_offline' => lang.partyHostOffline,
      'membership_required' || 'membership_invalid' => lang.partyMembershipRequired(name: MembershipType.cutie.name),
      kFreeRoomSignInError => lang.membershipSignInToPatreonAccount,
      'free_rooms_full' => lang.membershipFreeLimited(name: MembershipType.cutie.name),
      'rooms_limit' => lang.partyRoomsLimit,
      'unreachable' || 'upstream' || 'timeout' => lang.partyUnreachable,
      _ => code,
    };
  }

  // ------------------------------------------------------------ PartyHostDelegate

  @override
  void broadcast(PartyMsg event) {
    final payload = event.encode();
    final isSent = _connection?.sendData(PartyRoute.broadcast, payload) ?? false;
    if (!isSent) _missedBroadcast = true;
  }

  @override
  void sendTo(int n, PartyMsg event) {
    if (n == _myN) {
      _onLocalHostReply(event);
      return;
    }
    _connection?.sendData(PartyRoute.toMember, event.encode(), n: n);
  }

  void _onLocalHostReply(PartyMsg event) {
    if (event.type != PartyMsgType.denied) return;
    final reason = event.data['r'] as int;
    notifyDenied(PartyDenyReason.values[reason]);
  }

  @override
  void relayKick(int n, {required bool ban}) => _connection?.kick(n, ban: ban);

  @override
  void relaySuccessors(List<int> ns) => _connection?.setSuccessors(ns);

  final _fallbackQueue = Queue<PartyEntry>();
  bool _resolvingFallbacks = false;

  @override
  void resolveFallback(PartyEntry entry) {
    _fallbackQueue.add(entry);
    if (_resolvingFallbacks) return;
    _resolvingFallbacks = true;
    _drainFallbacks();
  }

  Future<void> _drainFallbacks() async {
    try {
      while (_fallbackQueue.isNotEmpty) {
        final host = _host;
        if (host == null) break;
        final entry = _fallbackQueue.removeFirst();
        if (_state.entryById(entry.id) == null) continue;
        final ytId = await _searchYoutubeMatch(entry);
        // -- the room moved on to another host or another party while searching
        if (!identical(_host, host)) break;
        if (ytId != null) host.setFallback(entry.id, ytId, approximate: true);
      }
    } finally {
      _fallbackQueue.clear();
      _resolvingFallbacks = false;
    }
  }

  /// a match is only offered when its length is close enough, a wrong song is worse than none.
  static int _matchToleranceSeconds(int wantedSeconds) {
    final relative = (wantedSeconds * 0.12).round();
    return relative < 8 ? 8 : relative;
  }

  static Future<String?> _searchYoutubeMatch(PartyEntry entry) async {
    final artist = entry.artist == UnknownTags.ARTIST ? '' : entry.artist;
    final query = '$artist ${entry.title}'.trim();
    final wantedSeconds = entry.durationMS ~/ 1000;
    // -- without a length there is nothing to check a candidate against
    if (query.isEmpty || wantedSeconds <= 0) return null;
    try {
      final result = await YoutubeInfoController.search.search(query, peopleAlsoWatched: false);
      if (result == null) return null;
      final tolerance = _matchToleranceSeconds(wantedSeconds);
      String? bestId;
      var bestDiff = tolerance + 1;
      for (final chunk in result.items) {
        for (final item in chunk.items) {
          if (item is! StreamInfoItem || item.isActuallyShortContent == true) continue;
          final seconds = item.durSeconds;
          if (seconds == null) continue;
          final diff = (seconds - wantedSeconds).abs();
          if (diff < bestDiff) {
            bestDiff = diff;
            bestId = item.id;
          }
        }
      }
      return bestId;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ PartyStateListener

  @override
  void onQueueSet() {
    queueTick.value++;
    anchorTick.value++;
    _pushSummary();
    _binder?.onQueueSet();
  }

  @override
  void onEntriesAdded(int index, List<PartyEntry> entries) {
    queueTick.value++;
    _binder?.onEntriesAdded(index, entries);
  }

  @override
  void onEntriesRemoved(List<int> ids) {
    queueTick.value++;
    _binder?.onEntriesRemoved(ids);
  }

  @override
  void onEntryMoved(int fromIndex, int toIndex) {
    queueTick.value++;
    _binder?.onEntryMoved(fromIndex, toIndex);
  }

  @override
  void onEntriesMoved(int index, List<PartyEntry> entries) {
    queueTick.value++;
    _binder?.onEntriesMoved(index, entries);
  }

  @override
  void onEntryMetaChanged(PartyEntry entry, {required bool fallbackChanged}) {
    queueTick.value++;
    _binder?.onEntryMetaChanged(entry, fallbackChanged: fallbackChanged);
  }

  @override
  void onAnchorChanged() {
    anchorTick.value++;
    _recordPlayed();
    _pushSummary();
    _binder?.onAnchorChanged();
  }

  @override
  void onRepeatChanged() => _binder?.onRepeatChanged();

  @override
  void onMembersChanged() => membersTick.value++;

  @override
  void onPermsChanged() => infoTick.value++;

  @override
  void onChat(PartyChatMessage message) => chatTick.value++;

  @override
  void onReaction(int n, String emoji) {
    lastReaction = (n, emoji);
    reactionTick.value++;
  }

  @override
  void onSyncStateChanged(PartySyncState state) => syncState.value = state;
}

/// one shot connection that closes a room we host, without joining it properly.
class _RoomCloser implements PartyConnectionListener {
  final PartyRoomMemory room;
  final String token;

  _RoomCloser(this.room, this.token);

  final _done = Completer<bool>();
  PartyConnection? _connection;

  Future<bool> run() async {
    final wsUri = room.server.replace(scheme: room.server.scheme == 'https' ? 'wss' : 'ws', path: '/v1/room/${room.code}');
    final connection = PartyConnection(
      roomUri: wsUri,
      partyVersion: kPartyVersion,
      name: 'namida',
      deviceId: await SyncUtils.currentDeviceId,
      listener: this,
      token: token,
    );
    _connection = connection;
    connection.connect();
    return _done.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        _finish(false);
        return false;
      },
    );
  }

  void _finish(bool closed) {
    if (_done.isCompleted) return;
    _connection?.dispose();
    _done.complete(closed);
  }

  @override
  void onWelcome(PartyWelcome welcome) {
    if (welcome.n != welcome.hostN) return _finish(false); // -- not ours anymore
    _connection?.closeRoom();
    _finish(true);
  }

  @override
  void onFatal(String code, Map<String, dynamic> details) => _finish(code == 'not_found');

  @override
  void onStatus(PartyConnectionStatus status) {}
  @override
  void onMemberJoined(int n, String name) {}
  @override
  void onMemberLeft(int n, String reason) {}
  @override
  void onHostChanged(int n, bool online) {}
  @override
  void onOpts(PartyRoomOpts opts) {}
  @override
  void onJoinRequest(String requestId, String name, String deviceId) {}
  @override
  void onJoinRequestGone(String requestId) {}
  @override
  void onBans(List<PartyBan> bans) {}
  @override
  void onData(int route, int senderN, Uint8List payload) {}
  @override
  void onRelayError(String code) {}
}

class PartyJoinRequest {
  final String id;
  final String name;
  final String deviceId;
  const PartyJoinRequest(this.id, this.name, this.deviceId);
}

/// a room this device was in, kept so it can be rejoined or closed later.
class PartyRoomMemory {
  final String code;
  final Uri server;
  final String? token;
  final String name;
  final bool hosted;
  final int atMS;

  const PartyRoomMemory({
    required this.code,
    required this.server,
    required this.token,
    required this.name,
    required this.hosted,
    required this.atMS,
  });

  /// rooms die on their own after a day, a stale entry would only fail to reconnect.
  static const _maxAgeMS = 24 * 60 * 60 * 1000;

  bool get isStale => DateTime.now().millisecondsSinceEpoch - atMS > _maxAgeMS;

  static PartyRoomMemory? fromMap(Map<String, dynamic> map) {
    final code = map['c'];
    final server = Uri.tryParse(map['s'] as String? ?? '');
    if (code is! String || server == null || !server.hasScheme) return null;
    return PartyRoomMemory(
      code: code,
      server: server,
      token: map['t'] as String?,
      name: map['n'] as String? ?? '',
      hosted: map['h'] == true,
      atMS: map['at'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
    'c': code,
    's': server.toString(),
    't': ?token,
    'n': name,
    'h': hosted,
    'at': atMS,
  };
}

class PartyInvite {
  final Uri server;
  final String code;
  const PartyInvite(this.server, this.code);
}
