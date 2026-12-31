// by claude
@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:namida_party_relay/namida_party_relay.dart';

import 'package:namida/class/lang.dart';
import 'package:namida/controller/party/party_connection.dart';
import 'package:namida/controller/party/party_controller.dart';
import 'package:namida/controller/party/party_protocol.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/pages/party_page.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';

class _Guest implements PartyConnectionListener {
  final String name;
  _Guest(this.name);

  late final PartyConnection connection;
  bool isAccepted = false;
  String? fatal;

  bool get isWaiting => !isAccepted && fatal == null;

  void join(int port, String code) {
    connection = PartyConnection(
      roomUri: Uri.parse('ws://127.0.0.1:$port/v1/room/$code'),
      partyVersion: kPartyVersion,
      name: name,
      deviceId: 'did-$name',
      listener: this,
    );
    connection.connect();
  }

  @override
  void onWelcome(PartyWelcome welcome) => isAccepted = true;
  @override
  void onFatal(String code, Map<String, dynamic> details) => fatal = code;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  final controller = PartyController.inst;
  late final Directory directory;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    DeviceInfoPlusWindowsPlugin.registerWith();
    directory = Directory.systemTemp.createTempSync('namida_party_requests');
    AppDirs.USER_DATA = '${directory.path}${Platform.pathSeparator}';
    settings.sync.customDeviceName.save('host');
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
  });

  tearDownAll(() {
    try {
      directory.deleteSync(recursive: true);
    } catch (_) {} // -- settings writes can still hold the files
  });

  testWidgets('join requests card and sheet', (tester) async {
    HttpOverrides.global = null;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400.0, 800.0);
    addTearDown(tester.view.reset);

    // -- the bottom padding reads the player, which isn't there in tests
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      if ('${details.exception}'.contains('_audioHandler')) return;
      onError?.call(details);
    };

    Future<void> wait(int durationMS) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: durationMS)));
      await tester.pump();
    }

    late final PartyRelayServer relay;
    await tester.runAsync(() async {
      relay = await PartyRelayServer.start(address: '127.0.0.1');
      final error = await controller.createRoom(
        server: Uri(scheme: 'http', host: '127.0.0.1', port: relay.port),
        roomName: 'room',
        listening: false,
        approval: true,
        serverPassword: '-',
        seedWithPlayerQueue: false,
      );
      expect(error, null);
    });

    final theme = AppThemes.inst.getAppTheme(null, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: namida.rootNavigatorKey,
        theme: theme,
        home: NTheme(
          data: theme,
          child: const Material(
            child: NamidaPartyPage(),
          ),
        ),
      ),
    );
    await wait(300);

    Future<_Guest> addGuest(String name) async {
      final guest = _Guest(name);
      final expectedCount = controller.joinRequests.length + 1;
      await tester.runAsync(() async {
        guest.join(relay.port, controller.code!);
        final deadline = DateTime.now().add(const Duration(seconds: 8));
        while (controller.joinRequests.length < expectedCount) {
          if (DateTime.now().isAfter(deadline)) fail('$name never got to the host');
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pump();
      return guest;
    }

    Finder tileOf(String name) => find.widgetWithText(CustomListTile, name);
    Finder acceptOf(String name) => find.descendant(of: tileOf(name), matching: find.text(lang.accept));
    Iterable<String> waitingNames() => controller.joinRequests.map((e) => e.name);

    final alice = await addGuest('Alice');
    await wait(500);

    // -- a single request has nothing to list
    await tester.tap(find.text('Alice'));
    await wait(50);
    await tester.pumpAndSettle();
    expect(find.text('${lang.accept} (1)'), findsNothing);

    final bob = await addGuest('Bob');
    final carl = await addGuest('Carl');
    expect(find.text('${lang.partyJoinRequests} (3)'), findsOneWidget);
    expect(find.text('Bob'), findsNothing);

    // -- double tap on the card
    await wait(500);
    final cardAccept = tester.getCenter(acceptOf('Alice'));
    await tester.tapAt(cardAccept);
    await tester.pump();
    expect(find.text('Bob'), findsOneWidget);
    await tester.tapAt(cardAccept);
    await wait(200);
    expect(alice.isAccepted, true);
    expect(bob.isWaiting, true);
    expect(waitingNames(), ['Bob', 'Carl']);

    // -- the first one leaves while being tapped
    await wait(500);
    final gesture = await tester.startGesture(cardAccept);
    await tester.runAsync(() async => bob.connection.dispose());
    await wait(200);
    expect(waitingNames(), ['Carl']);
    await gesture.up();
    await wait(200);
    expect(carl.isWaiting, true);

    final dan = await addGuest('Dan');
    final eve = await addGuest('Eve');
    await tester.tap(find.text('Carl'));
    await wait(50);
    await tester.pumpAndSettle();
    expect(find.text('${lang.accept} (3)'), findsOneWidget);
    expect(tileOf('Eve'), findsOneWidget);

    // -- double tap in the sheet, the rows above come down
    await wait(500);
    final eveAccept = tester.getCenter(acceptOf('Eve'));
    await tester.tapAt(eveAccept);
    await tester.pump();
    expect(tester.getCenter(acceptOf('Dan')), eveAccept);
    await tester.tapAt(eveAccept);
    await wait(200);
    expect(eve.isAccepted, true);
    expect(dan.isWaiting, true);

    // -- a new one pushes the rows up
    final danAccept = tester.getCenter(acceptOf('Dan'));
    final finn = await addGuest('Finn');
    expect(tester.getCenter(acceptOf('Finn')), danAccept);
    await tester.tapAt(danAccept);
    await wait(200);
    expect(finn.isWaiting, true);

    // -- a later tap works
    await wait(500);
    await tester.tap(find.descendant(of: tileOf('Dan'), matching: find.byType(NamidaIconButton)));
    await wait(200);
    expect(dan.fatal, 'rejected');
    expect(waitingNames(), ['Carl', 'Finn']);

    await tester.tap(find.text('${lang.accept} (2)'));
    await wait(200);
    await tester.pumpAndSettle();
    expect(carl.isAccepted, true);
    expect(finn.isAccepted, true);
    expect(find.text(lang.partyJoinRequests), findsNothing);

    // -- reject all
    final gina = await addGuest('Gina');
    final hugo = await addGuest('Hugo');
    await tester.tap(find.text('Gina'));
    await wait(50);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${lang.reject} (2)'));
    await wait(200);
    await tester.pumpAndSettle();
    expect(gina.fatal, 'rejected');
    expect(hugo.fatal, 'rejected');
    expect(find.text(lang.partyJoinRequests), findsNothing);

    await tester.runAsync(() async {
      for (final guest in [alice, carl, eve, finn]) {
        guest.connection.dispose();
      }
      controller.leave();
      await relay.close();
    });
    await tester.pumpWidget(const SizedBox());
    FlutterError.onError = onError;
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
