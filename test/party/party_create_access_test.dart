import 'package:flutter_test/flutter_test.dart';

import 'package:namida/controller/party/party_connection.dart';
import 'package:namida/controller/party/party_controller.dart';

void main() {
  group('create access', () {
    test('free rooms', () {
      final access = PartyCreateAccess.fromInfo({
        'membership': true,
        'free': {'max': 10, 'lifetime': 21600000},
      });
      expect(access.needsMembership, true);
      expect(access.freeRoomLimits?.maxMembers, 10);
      expect('${access.freeRoomLimits?.lifetimeHours}', '6');
    });

    test('half an hour', () {
      final access = PartyCreateAccess.fromInfo({
        'membership': true,
        'free': {'max': 10, 'lifetime': 1800000},
      });
      expect('${access.freeRoomLimits?.lifetimeHours}', '0.5');
    });

    test('no free rooms', () {
      final access = PartyCreateAccess.fromInfo({'membership': true});
      expect(access.needsMembership, true);
      expect(access.freeRoomLimits, null);
    });

    test('self-hosted', () {
      final access = PartyCreateAccess.fromInfo({'membership': false});
      expect(access.needsMembership, false);
      expect(access.freeRoomLimits, null);
    });
  });

  group('room opts', () {
    test('unlisted only', () {
      final opts = PartyRoomOpts.fromMap({'public': false, 'canBePublic': false});
      expect(opts.isPublic, false);
      expect(opts.canBePublic, false);
    });

    test('older relays', () {
      final opts = PartyRoomOpts.fromMap({'public': true});
      expect(opts.isPublic, true);
      expect(opts.canBePublic, true);
    });
  });

  test('errors with a membership button', () {
    const codes = ['membership_required', 'membership_invalid', 'free_rooms_full', PartyController.kFreeRoomSignInError];
    for (final code in codes) {
      expect(PartyController.isMembershipError(code), true, reason: code);
    }
    for (final code in ['email_unverified', 'blocked', PartyController.kRoomsLimitError, 'unreachable']) {
      expect(PartyController.isMembershipError(code), false, reason: code);
    }
  });
}
