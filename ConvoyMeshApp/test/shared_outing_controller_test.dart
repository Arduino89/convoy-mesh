import 'dart:async';
import 'dart:math';

import 'package:convoy_mesh/ledger/outing_ledger.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Radio extends MethodChannelWifiDirectPlatformBridge {
  final callbacks = StreamController<Map<String, Object?>>.broadcast();
  final acquired = <String>[];
  final released = <String>[];
  final advertised = <String>[];
  int scans = 0;
  bool blockCleanup = false;

  @override
  Stream<Map<String, Object?>> get events => callbacks.stream;

  @override
  Future<bool> startSharedOutingRadio(String sessionId) async {
    acquired.add(sessionId);
    return true;
  }

  @override
  Future<void> createOwnerGroup(
    String sessionId,
    String room,
    String? declaredName,
  ) async {
    advertised.add(room);
    callbacks.add({
      'type': 'group_formed',
      'session_id': sessionId,
      'role': 'group_owner',
      'group_owner_host': '192.168.49.1',
    });
  }

  @override
  Future<bool> closeSharedInvite(String sessionId) async => true;

  @override
  Future<void> discoverGroupPeers({
    required String sessionId,
    String? declaredName,
    String? hostCode,
  }) async {
    scans++;
  }

  @override
  Future<void> stopAll({required String? sessionId, String reason = ''}) async {
    if (blockCleanup) throw PlatformException(code: 'P2P_CLEANUP_INCOMPLETE');
    released.add(sessionId!);
  }
}

class _Socket extends TcpWifiDirectSocketTransport {
  final sent = <String>[];

  @override
  Future<void> startGroupOwnerServer({
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) async => onSocketOpen(port);

  @override
  Future<void> sendJsonLine(String jsonLine) async => sent.add(jsonLine);
}

void main() {
  test('default build keeps the shared outing option disabled', () {
    expect(sharedOutingEnabled, isFalse);
  });

  test('known contact backoff stays bounded and resets after recovery', () {
    final retry = SharedOutingRetry(Random(845));
    final delays = List.generate(14, (_) => retry.nextDelay().inSeconds);
    expect(delays.take(8), everyElement(inInclusiveRange(2, 96)));
    expect(delays.first, inInclusiveRange(2, 3));
    expect(delays.skip(6), everyElement(inInclusiveRange(64, 96)));
    expect({for (var i = 0; i < 15; i++) retry.hostNext()}, {true, false});
    retry.linked();
    expect(retry.nextDelay().inSeconds, inInclusiveRange(2, 3));
  });

  testWidgets(
    'a solo outing waits for a voluntary invite and drops late frames on Stop',
    (tester) async {
      const channel = MethodChannel('shared-outing-test');
      final radio = _Radio();
      final socket = _Socket();
      final opening = Completer<Map<String, Object?>>();
      final methods = <String>[];
      Map<String, Object?>? accepted;
      const member = {
        'scope': 'synthetic',
        'member': true,
        'members': 1,
        'invite': true,
      };
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        methods.add(call.method);
        if (call.method == 'capture') {
          accepted = Map<String, Object?>.from(call.arguments as Map);
        }
        if (call.method == 'open') return opening.future;
        return member;
      });
      final controller = SharedOutingController(
        channel: channel,
        platform: radio,
        socket: socket,
        runtimePulse: () async {},
      );
      await controller.start(SharedOutingStart.create, 1);
      await tester.pump(const Duration(seconds: 15));
      expect(radio.acquired, isEmpty);
      expect(radio.scans, 0);

      final start = DateTime.utc(2026, 1, 1);
      final ledger = OutingLedger(start);
      final at = start.add(const Duration(seconds: 5));
      expect(
        ledger.appendAccepted(
          measuredAt: at,
          latitude: 0.00001,
          longitude: 0.00002,
          accuracyM: 4,
          segment: 1,
        ),
        isTrue,
      );
      controller.capture(ledger.latest!, at);
      await tester.pump();
      expect(accepted, containsPair('longitude', 200));
      expect(accepted, containsPair('time', at.millisecondsSinceEpoch));

      await controller.invite();
      await tester.pump(const Duration(milliseconds: 1));
      expect(methods, contains('open'));
      expect(radio.advertised.single, matches(RegExp(r'^inv-[0-9]{2}$')));
      expect(radio.scans, 0);

      radio.blockCleanup = true;
      final stop = controller.stop();
      opening.complete({
        ...member,
        'frames': [
          Uint8List.fromList([1, 2, 3]),
        ],
      });
      await stop;
      await tester.pump();
      expect(socket.sent, isEmpty);
      expect(controller.active, isFalse);
      expect(controller.radioReleased, isFalse);
      expect(methods, contains('finish'));
      radio.blockCleanup = false;
      expect(await controller.confirmRadioReleased(), isTrue);
      expect(radio.released, radio.acquired);
      controller.dispose();
      await radio.callbacks.close();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    },
  );
}
