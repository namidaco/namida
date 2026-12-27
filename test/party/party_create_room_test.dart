// by claude
@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:namico_subscription_manager/class/patreon_token_result.dart';
import 'package:namico_subscription_manager/class/supabase_sub.dart';
import 'package:namico_subscription_manager/namico_subscription_manager.dart';

import 'package:namida/controller/party/party_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';

/// answers `/v1/info` and `/v1/rooms` in place of every relay.
class _FakeRelay extends HttpOverrides {
  final HttpServer _server;
  final sentAuths = <Map?>[];
  bool hasFreeRooms = true;
  String Function(Map? auth) onCreate = (auth) => 'membership_required';

  _FakeRelay._(this._server) {
    _server.listen(_answer);
  }

  static Future<_FakeRelay> start() async => _FakeRelay._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  Future<void> _answer(HttpRequest request) async {
    final Map<String, dynamic> reply;
    if (request.uri.path == '/v1/info') {
      reply = {
        'membership': true,
        if (hasFreeRooms) 'free': {'max': 10, 'lifetime': 21600000},
      };
    } else {
      final body = jsonDecode(await utf8.decodeStream(request)) as Map;
      final auth = body['auth'] as Map?;
      sentAuths.add(auth);
      reply = {'error': onCreate(auth)};
    }
    request.response.write(jsonEncode(reply));
    await request.response.close();
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)..connectionFactory = (uri, proxyHost, proxyPort) => Socket.startConnect(_server.address, _server.port);
  }

  Future<void> close() => _server.close(force: true);
}

void main() {
  final membership = YoutubeAccountController.membership;
  late final Directory directory;
  late _FakeRelay relay;

  Future<String?> createRoom({Uri? server}) {
    return PartyController.inst.createRoom(
      server: server,
      roomName: 'room',
      listening: false,
    );
  }

  Future<void> signInToPatreon() {
    final token = PatreonTokenResult(
      accessToken: 'token',
      refreshToken: 'refresh',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
    return NamicoSubscriptionManager.cacheManager.updatePatreonToken(token);
  }

  final endedCoupon = SupabaseSub(
    uuid: 'id',
    usd: null,
    customType: null,
    name: null,
    email: 'a@b.c',
    availableTill: DateTime(2020),
    days: 1,
    claimed: true,
    lastChecked: DateTime(2020),
  );

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    DeviceInfoPlusWindowsPlugin.registerWith();
    directory = Directory.systemTemp.createTempSync('namida_party_create');
    AppDirs.USER_DATA = '${directory.path}${Platform.pathSeparator}';
    settings.sync.customDeviceName.save('device');
    await NamicoSubscriptionManager.initialize(
      dataDirectory: directory.path,
      encryptionKey: 'key',
      isNewKey: false,
    );
  });

  tearDownAll(() async {
    await NamicoSubscriptionManager.cacheBox.close();
    try {
      directory.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    relay = await _FakeRelay.start();
    HttpOverrides.global = relay;
  });

  tearDown(() async {
    HttpOverrides.global = null;
    membership.userSupabaseSub.value = null;
    await NamicoSubscriptionManager.cacheManager.deletePatreonCache();
    await relay.close();
  });

  test('not signed in', () async {
    expect(await createRoom(), PartyController.kFreeRoomSignInError);
    expect(relay.sentAuths, [null]);
  });

  test('not signed in, free rooms off', () async {
    relay.hasFreeRooms = false;
    expect(await createRoom(), 'membership_required');
  });

  test('patreon login without a membership', () async {
    await signInToPatreon();
    relay.onCreate = (auth) => 'free_rooms_full';
    expect(await createRoom(), 'free_rooms_full');
    expect(relay.sentAuths, [
      {'kind': 'patreon', 'token': 'token'},
    ]);
  });

  test('custom server never gets a login without a membership', () async {
    await signInToPatreon();
    final server = Uri.parse('https://custom.test');
    expect(await createRoom(server: server), 'membership_required');
    expect(relay.sentAuths, [null]);
  });

  test('ended coupon with a patreon login', () async {
    await signInToPatreon();
    membership.userSupabaseSub.value = endedCoupon;
    relay.onCreate = (auth) => auth?['kind'] == 'supabase' ? 'membership_invalid' : 'free_rooms_full';
    expect(await createRoom(), 'free_rooms_full');
    expect(relay.sentAuths.map((e) => e?['kind']), ['supabase', 'patreon']);
  });

  test('ended coupon without a patreon login', () async {
    membership.userSupabaseSub.value = endedCoupon;
    relay.onCreate = (auth) => 'membership_invalid';
    expect(await createRoom(), PartyController.kFreeRoomSignInError);
    expect(relay.sentAuths.length, 1);
  });
}
