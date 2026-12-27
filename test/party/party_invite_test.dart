import 'package:flutter_test/flutter_test.dart';

import 'package:namida/controller/party/party_controller.dart';

void main() {
  group('parseInvite', () {
    test('invite links and bare codes', () {
      final web = PartyController.parseInvite('https://namida.app/party?c=j8aa8ul4');
      expect(web?.server, PartyController.defaultServer);
      expect(web?.code, 'J8AA8UL4');

      final lan = PartyController.parseInvite('https://namida.app/party?s=http%3A%2F%2F192.168.10.101%3A62311&c=J8AA8UL4');
      expect(lan?.server.toString(), 'http://192.168.10.101:62311');
      expect(lan?.code, 'J8AA8UL4');

      final scheme = PartyController.parseInvite('namida://party?c=J8AA8UL4');
      expect(scheme?.code, 'J8AA8UL4');

      final bare = PartyController.parseInvite('  j8aa8ul4 ');
      expect(bare?.server, PartyController.defaultServer);
      expect(bare?.code, 'J8AA8UL4');
    });

    test('addresses and junk are not invites, deep links keep ignoring them', () {
      for (final text in ['', '192.168.10.101', '192.168.10.101:62311', 'J8AA8UL', 'J8AA8UL0', 'song.mp3', r'C:\Music\a.mp3', 'https://namida.app/party']) {
        expect(PartyController.parseInvite(text), isNull, reason: text);
      }
    });
  });

  test('parseRoomCode', () {
    expect(PartyController.parseRoomCode('j8aa8ul4'), 'J8AA8UL4');
    expect(PartyController.parseRoomCode(' J8AA8UL4\n'), 'J8AA8UL4');
    expect(PartyController.parseRoomCode('j8aa 8ul4'), 'J8AA8UL4');
    for (final text in ['', 'J8AA8UL', 'J8AA8UL44', 'J8AA8UL0', 'J8AA-UL4']) {
      expect(PartyController.parseRoomCode(text), isNull, reason: text);
    }
  });

  test('formatRoomCode', () {
    expect(PartyController.formatRoomCode('J8AA8UL4'), 'J8AA 8UL4');
    expect(PartyController.formatRoomCode('J8A'), 'J8A');
    expect(PartyController.formatRoomCode(''), '');
    expect(PartyController.parseInvite(PartyController.formatRoomCode('J8AA8UL4'))?.code, 'J8AA8UL4');
  });

  group('parseServerAddress', () {
    test('ips with and without a port', () {
      final cases = {
        '192.168.10.101': 'http://192.168.10.101:62311',
        ' 10.0.0.2 ': 'http://10.0.0.2:62311',
        '192.168.10.101:5000': 'http://192.168.10.101:5000',
        '192.168.10.101:80': 'http://192.168.10.101',
        '[::1]:65535': 'http://[::1]:65535',
        '::1': 'http://[::1]:62311',
        'fe80::1': 'http://[fe80::1]:62311',
        '[fe80::1]:5000': 'http://[fe80::1]:5000',
      };
      for (final MapEntry(key: text, value: expected) in cases.entries) {
        expect(PartyController.parseServerAddress(text)?.toString(), expected, reason: text);
      }
    });

    test('anything else is rejected', () {
      final rejected = [
        '', 'J8AA8UL4', 'mypc.local', 'mypc.local:62311', '192.168.10.101:abc', //
        '192.168.10.101:62311/party', 'http://192.168.10.101:62311', 'https://namida.app/party?c=J8AA8UL4',
        'song.mp3', r'C:\Music\a.mp3',
        '192.168.1.2:0', '192.168.1.2:65536', '192.168.1.2:99999', '192.168.1.2:5000?bad', '192.168.1.2:5000#room', '192.168.1.2:+80',
        '[192.168.1.2]:80', '[::1]:0', '[::1]:65536', '[::1]:123?bad', '[::1]:123#bad',
      ];
      for (final text in rejected) {
        expect(PartyController.parseServerAddress(text), isNull, reason: text);
      }
    });
  });
}
