import 'dart:typed_data';

import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_group_onboarding.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

WifiDirectGroupOnboarding _peer(bool organizer, {String room = '07'}) =>
    WifiDirectGroupOnboarding(
      organizer: organizer,
      room: room,
      publicKey: Uint8List.fromList(List.filled(92, organizer ? 1 : 2)),
      derive: (_) async => Uint8List.fromList(List.filled(32, 3)),
    );

void main() {
  test(
    'the Android method response can back the shared secret with read-only bytes',
    () async {
      const codec = StandardMethodCodec();
      final reply = codec
          .encodeSuccessEnvelope(Uint8List.fromList(List.filled(32, 3)))
          .asUnmodifiableView();
      final shared = codec.decodeEnvelope(reply) as Uint8List;
      expect(() => shared[0] = 0, throwsUnsupportedError);
      final host = WifiDirectGroupOnboarding(
        organizer: true,
        room: '07',
        publicKey: Uint8List.fromList(List.filled(92, 1)),
        derive: (_) async => shared,
      );
      final guest = _peer(false);
      final hostReveal = (await host.receive(guest.hello))!;
      final guestReveal = (await guest.receive(host.hello))!;
      await host.receive(guestReveal);
      await guest.receive(hostReveal);
      expect(host.verification, guest.verification);
    },
  );

  test(
    'two visible confirmations are needed; the room code grants no access',
    () async {
      final host = _peer(true);
      final guest = _peer(false);
      expect(host.approve(), isNull);
      final guestReveal = (await guest.receive(host.hello))!;
      final hostReveal = (await host.receive(guest.hello))!;
      await host.receive(guestReveal);
      await guest.receive(hostReveal);
      expect(host.verification, matches(r'^[0-9]{6}$'));
      expect(host.verification, guest.verification);
      final guestApproval = guest.approve()!;
      await host.receive(guestApproval);
      expect(host.approvedSecret, isNull);
      expect(guest.approvedSecret, isNull);
      final hostApproval = host.approve()!;
      await guest.receive(hostApproval);
      expect(host.approvedSecret, matches(r'^[0-9a-f]{32}$'));
      expect(guest.approvedSecret, host.approvedSecret);
      expect(host.approvedSecret, isNot('07'));
      await expectLater(host.receive(guestApproval), throwsFormatException);
    },
  );

  test('wrong room, reflection and changed reveal fail closed', () async {
    final host = _peer(true);
    final wrongRoom = _peer(false, room: '08');
    await expectLater(host.receive(host.hello), throwsFormatException);
    await host.receive(wrongRoom.hello);
    await expectLater(
      host.receive((await wrongRoom.receive(host.hello))!),
      throwsFormatException,
    );
    final guest = _peer(false);
    final secondHost = _peer(true);
    await secondHost.receive(guest.hello);
    final reveal = (await guest.receive(secondHost.hello))!;
    await expectLater(secondHost.receive('${reveal}x'), throwsFormatException);
    expect(secondHost.approvedSecret, isNull);
    expect(WifiDirectGroupOnboarding.validRoom('07'), isTrue);
    for (final invalid in ['7', '007', ' 7', '7\n', '١٢']) {
      expect(WifiDirectGroupOnboarding.validRoom(invalid), isFalse);
    }
  });
}
