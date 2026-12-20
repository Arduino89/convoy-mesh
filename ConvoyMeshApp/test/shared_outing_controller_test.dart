import 'dart:async';
import 'dart:convert';
import 'dart:io' show Socket;

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart' show TrackPoint;
import 'package:convoy_mesh/services/diagnostic_recorder.dart';

import 'dart:math';
import 'dart:typed_data' show Int64List;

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
  final dialed = <String>[];
  String hostAddress = '192.168.49.1';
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
      'group_owner_host': hostAddress,
    });
  }

  @override
  Future<bool> closeSharedInvite(String sessionId, {String? hint}) async => true;

  @override
  Future<void> discoverGroupPeers({
    required String sessionId,
    String? declaredName,
    String? hostCode,
  }) async {
    scans++;
  }

  @override
  Future<void> connectPeer({
    required String sessionId,
    required String peerId,
    required bool userConsented,
  }) async {
    if (!userConsented) throw StateError('Missing prior scope consent');
    dialed.add(peerId);
    callbacks.add({
      'type': 'group_formed',
      'session_id': sessionId,
      'role': 'client',
      'group_owner_host': hostAddress,
    });
  }

  @override
  Future<void> stopAll({required String? sessionId, String reason = ''}) async {
    if (blockCleanup) throw PlatformException(code: 'P2P_CLEANUP_INCOMPLETE');
    released.add(sessionId!);
  }
}

class _Socket extends TcpWifiDirectSocketTransport {
  final sent = <String>[];
  FutureOr<void> Function(String)? peerLine;

  @override
  Future<void> startGroupOwnerServer({
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) async => onSocketOpen(port);

  @override
  Future<void> connectAsClient({
    required String host,
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) async {
    peerLine = onLineReceived;
    onSocketOpen(port);
  }

  @override
  Future<void> sendJsonLine(String jsonLine) async => sent.add(jsonLine);
}

class _ListenFirst extends SharedOutingRetry {
  @override
  bool hostNext() => false;
}

void main() {
  for (final members in [3, 4]) {
    test('$members members, two active sockets survive excess clients and reuse a freed slot', () async {
      const channel = MethodChannel('shared-loopback');
      final radio = _Radio()..hostAddress = '127.0.0.1';
      final active = <int>{};
      final controller = SharedOutingController(channel: channel, platform: radio, runtimePulse: () async {});
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final slot = call.arguments['slot'] as int?;
        if (call.method == 'receive') active.add(slot!);
        if (call.method == 'drop') active.remove(slot);
        if (call.method == 'closeLink') active.clear();
        return {
          'scope': 'test', 'member': true, 'members': members, 'invite': true,
          'hint': 'aaaaaaaaaaaaaaaa',
          'connected': active.isNotEmpty, 'verifiedSlots': active.toList(),
          'peers': [for (final i in active) 'peer$i'],
          'directs': [for (final i in active) {'author': 'peer$i', 'id': 42, 'ageMs': 50}],
          if (call.method == 'receive') ...{
            'slots': [slot],
            'frames': [Uint8List.fromList([slot!])],
          },
        };
      });
      final clients = <TcpWifiDirectSocketTransport>[];
      final replies = <Completer<String>>[];
      final commit = base64Encode([1, ...List.filled(32, 0)]);
      addTearDown(() async {
        for (final client in clients) { await client.close(); }
        await controller.stop();
        controller.dispose();
        await radio.callbacks.close();
        messenger.setMockMethodCallHandler(channel, null);
      });
      Future<void> until(bool Function() ready) async {
        for (var n = 0; n < 200 && !ready(); n++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ready(), isTrue);
      }
      await controller.start(SharedOutingStart.create, 1);
      await controller.invite();
      await until(() => radio.advertised.isNotEmpty);
      for (final expected in [0, 1, 0]) {
        final socket = TcpWifiDirectSocketTransport();
        clients.add(socket);
        final index = replies.length;
        replies.add(Completer<String>());
        await socket.connectAsClient(
          host: '127.0.0.1', port: 41072,
          onSocketOpen: (_) {},
          onLineReceived: (line) => replies[index].complete(line),
          onSocketDisconnected: (_) {},
          onSocketError: (code, _) => fail('$code ${controller.status}'),
        );
        await socket.sendJsonLine(commit);
        final line = await replies[index].future.timeout(const Duration(seconds: 3));
        expect(base64Decode(line), [expected]);
        if (clients.length == 2) {
          expect(controller.directs.keys, unorderedEquals(['peer0', 'peer1']));
          // The extra socket sends a well-shaped first frame. Admission must
          // stop before the native bridge sees a third slot.
          for (var attempt = 0; attempt < (members == 4 ? 3 : 0); attempt++) {
            final extra = await Socket.connect('127.0.0.1', 41072);
            try {
              extra.writeln(commit);
              await extra.flush();
              expect(await extra.isEmpty.timeout(const Duration(seconds: 3)), isTrue);
            } finally {
              extra.destroy();
            }
          }
          expect(active, {0, 1});
          for (var i = 0; i < 2; i++) {
            replies[i] = Completer<String>();
            await clients[i].sendJsonLine('Ag==');
            final echo = await replies[i].future.timeout(const Duration(seconds: 3));
            expect(base64Decode(echo), [i]);
          }
          expect(radio.released, isEmpty);
          await clients.first.close();
          await until(() => controller.present == 1);
          expect(controller.directs.keys, ['peer1']);
          expect(radio.released, isEmpty);
        }
      }
      expect(controller.present, 2);
      await controller.stop();
      expect(controller.directs, isEmpty);
      expect(radio.released, radio.acquired);
    });
  }

  test('default build keeps the shared outing option disabled', () {
    expect(sharedOutingEnabled, isFalse);
  });

  test('known contact backoff stays bounded and resets after recovery', () {
    final retry = SharedOutingRetry(Random(845));
    final delays = List.generate(14, (_) => retry.nextDelay().inSeconds);
    expect(delays.take(8), everyElement(inInclusiveRange(2, 96)));
    expect(delays.first, inInclusiveRange(2, 3));
    expect(delays.skip(6), everyElement(inInclusiveRange(16, 24)));
    expect({for (var i = 0; i < 15; i++) retry.hostNext()}, {true, false});
    retry.linked();
    expect(retry.nextDelay().inSeconds, inInclusiveRange(2, 3));
  });

  testWidgets(
    'hidden maps defer geometry copies until the projection is visible',
    (tester) async {
      const channel = MethodChannel('shared-outing-view-test');
      const author = 'synthetic-author';
      var revision = 1;
      var viewRequests = 0;
      final controller = SharedOutingController(
        channel: channel,
        runtimePulse: () async {},
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'view') {
          viewRequests++;
          return Int64List.fromList([0, revision, 0]);
        }
        return {
          'scope': 'synthetic',
          'authors': {author: revision},
        };
      });
      await controller.restore();
      await tester.pump(const Duration(seconds: 2));
      expect(viewRequests, 0);
      controller.setProjectionVisible(true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(viewRequests, 1);
      expect(controller.trails[author], [0, 1, 0]);
      controller.setProjectionVisible(false);
      revision++;
      await controller.restore();
      await tester.pump(const Duration(seconds: 2));
      expect(viewRequests, 1);
      controller.setProjectionVisible(true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(viewRequests, 2);
      expect(controller.trails[author], [0, 2, 0]);
      controller.dispose();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    },
  );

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
      expect(accepted, containsPair('sourceId', 1));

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

  testWidgets(
    'known members reconnect with a matching hint and need no new admission',
    (tester) async {
      const channel = MethodChannel('shared-outing-recovery-test');
      const hint = '0011223344556677';
      const member = {
        'scope': 'synthetic',
        'member': true,
        'members': 2,
        'hint': hint,
      };
      final radio = _Radio();
      final socket = _Socket();
      var reads = 0;
      final controller = SharedOutingController(
        channel: channel,
        platform: radio,
        socket: socket,
        readLiveFix: () {
          reads++;
          return TrackPoint(lat: 0.001, lon: -0.002, accuracyM: 4, segment: 1,
              ts: DateTime.fromMillisecondsSinceEpoch(123456));
        },
        retry: _ListenFirst(),
        runtimePulse: () async {},
      );
      bool? usedAdmission;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'open') {
          usedAdmission = call.arguments['admission'] as bool?;
        }
        if (call.method == 'receive') {
          expect(call.arguments['time'], 123456);
          expect(call.arguments['latitude'], 10000);
          expect(call.arguments['longitude'], -20000);
          expect(call.arguments['accuracy'], 40);
          expect(call.arguments['sourceId'], isNull);
          return {...member, 'connected': true, 'idle': true};
        }
        if (call.method == 'open' || call.method == 'pulse') {
          return {...member, 'connected': true, 'idle': true};
        }
        return member;
      });
      await controller.start(SharedOutingStart.resume, 0);
      await tester.pump(const Duration(milliseconds: 1));
      final original = radio.acquired.single;
      radio.callbacks.add({
        'type': 'peers_updated',
        'session_id': original,
        'peers': [
          {'peer_id': 'peer-01', 'group_hint': 'nonscoped'},
          {'peer_id': 'peer-02', 'group_hint': hint},
        ],
      });
      await tester.pump(const Duration(milliseconds: 1));
      expect(radio.dialed, ['peer-02']);
      expect(usedAdmission, isFalse);
      expect(controller.connected, isTrue, reason: controller.status);
      expect(controller.sas, isNull);
      expect(reads, 0);
      await socket.peerLine!('AQ==');
      expect(reads, 1);
      for (var n = 0; n < 3; n++) {
        await tester.pump(const Duration(seconds: 15));
        await socket.peerLine!('AQ==');
      }
      expect(radio.scans, 1);
      radio.callbacks.add({'type': 'p2p_disconnected', 'session_id': original});
      await tester.pump();
      expect(controller.connected, isFalse);
      await socket.peerLine!('AQ==');
      expect(reads, 4);
      await tester.pump(const Duration(seconds: 4));
      expect(radio.acquired, hasLength(2));
      expect(radio.released, [original]);
      expect(radio.scans, 2);
      radio.callbacks.add({
        'type': 'peers_updated', 'session_id': radio.acquired.last,
        'peers': [{'peer_id': 'peer-03', 'group_hint': hint}],
      });
      await tester.pump(const Duration(milliseconds: 1));
      expect(radio.dialed, ['peer-02', 'peer-03']);
      expect(controller.connected, isTrue);
      expect(usedAdmission, isFalse);
      await controller.stop();
      controller.dispose();
      await radio.callbacks.close();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    },
  );

  testWidgets(
    'P9 admission failure, SAS, Stop and rejoin emit only coded evidence',
    (tester) async {
      const channel = MethodChannel('p9-diagnostic-test');
      final manual = DiagnosticRecorder.forTest()
        ..start(deviceId: 1, deviceName: 'fixture');
      final beta = BetaDiagnostics(validatedInternet: () async => false);
      final radio = _Radio();
      final controller = SharedOutingController(
        channel: channel,
        platform: radio,
        socket: _Socket(),
        runtimePulse: () async {},
        diagnostics: P9Diagnostics(beta, manual),
      );
      const host = {
        'scope': 'synthetic',
        'member': true,
        'members': 1,
        'invite': true,
      };
      var fail = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'open') {
          if (fail) throw PlatformException(code: 'not-for-export');
          return {...host, 'sas': '471239'};
        }
        if (call.method == 'approve') return {...host, 'connected': true};
        return host;
      });
      await controller.start(SharedOutingStart.create, 0);
      await controller.invite();
      await tester.pump(const Duration(milliseconds: 5));
      expect(controller.connected, false);
      fail = false;
      await controller.invite();
      await tester.pump(const Duration(milliseconds: 5));
      await controller.approve();
      expect(controller.connected, true);
      await controller.stop();
      await controller.stop();
      await controller.start(SharedOutingStart.resume, 0);
      await controller.stop();
      manual.stop();
      final rows = LineSplitter.split(manual.lastContent!)
          .map(jsonDecode)
          .where((r) => r['category'] == 'p9')
          .map((r) => r['data'])
          .toList();
      expect(rows, hasLength(2));
      for (final key in [
        'rejected',
        'sasShown',
        'confirmed',
        'admitted',
        'stop',
      ]) {
        expect(rows.first[key], 1, reason: key);
      }
      expect(rows.last['stop'], 1);
      expect(rows.last.containsKey('admitted'), false);
      expect(
        jsonEncode(rows),
        isNot(matches('471239|synthetic|not-for-export|inv-')),
      );
      controller.dispose();
      await radio.callbacks.close();
      beta.dispose();
      manual.dispose();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    },
  );

  test('a healthy pair in a trio skips early rotation but still searches', () {
    final rotation = SharedOutingRotation()..linked('peer-B');
    bool yields(int members, int present, int ms) =>
        rotation.shouldYield(members, ms, idle: true, present: present);
    expect(yields(3, 1, 180000), isFalse);
    expect(yields(3, 1, 299999), isFalse);
    expect(yields(3, 1, 300000), isTrue);
    expect(yields(3, 2, 3600000), isFalse);
    expect(yields(4, 2, 180000), isTrue);
  });

  test('two members keep the link and repeated meetings lengthen rotation', () {
    final rotation = SharedOutingRotation()..linked('peer-B');
    expect(rotation.shouldYield(2, 3600000, idle: true), isFalse);
    expect(rotation.shouldYield(3, 180000, idle: true), isTrue);
    expect(rotation.shouldYield(3, 299999, idle: false), isFalse);
    expect(rotation.shouldYield(3, 300000, idle: false), isTrue);
    rotation.linked('peer-B');
    expect(rotation.shouldYield(3, 300000, idle: false), isFalse);
    expect(rotation.shouldYield(3, 600000, idle: false), isTrue);
    rotation.linked('peer-C');
    expect(rotation.shouldYield(3, 300000, idle: false), isTrue);
  });

  testWidgets('a busy verified pair yields a third-member opportunity', (
    tester,
  ) async {
    const channel = MethodChannel('shared-outing-rotation-test');
    const hint = '0011223344556677';
    const member = {
      'scope': 'synthetic',
      'member': true,
      'members': 3,
      'hint': hint,
    };
    final radio = _Radio();
    final socket = _Socket();
    final manual = DiagnosticRecorder.forTest()
      ..start(deviceId: 1, deviceName: 'fixture');
    final beta = BetaDiagnostics(validatedInternet: () async => false);
    var elapsed = 0;
    var pulses = 0;
    final controller = SharedOutingController(
      channel: channel,
      platform: radio,
      socket: socket,
      retry: _ListenFirst(),
      diagnostics: P9Diagnostics(beta, manual),
      elapsedMillis: () => elapsed,
      runtimePulse: () async {},
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'pulse') pulses++;
      if (['open', 'pulse', 'receive'].contains(call.method)) {
        return {
          ...member,
          'connected': true,
          'peer': 'peer-B',
          'offers': 2,
          'requested': 7,
          'received': pulses >= 9 ? 7 : 0,
          'volatileAck': 4,
          'durableAck': 3,
          'idle': false,
          'direct': {
            'author': 'peer-B',
            'id': 1,
            'latitude': 0,
            'longitude': 0,
            'accuracy': 20,
            'ageMs': 0,
          },
        };
      }
      return member;
    });
    await controller.start(SharedOutingStart.resume, 0);
    await tester.pump(const Duration(milliseconds: 1));
    final original = radio.acquired.single;
    radio.callbacks.add({
      'type': 'peers_updated',
      'session_id': original,
      'peers': [
        {'peer_id': 'peer-02', 'group_hint': hint},
      ],
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(controller.connected, isTrue);
    expect(controller.direct?['ageMs'], 0);
    for (var tick = 1; tick <= 60; tick++) {
      elapsed = tick * 5000;
      await socket.peerLine!('AQ==');
      await tester.pump(const Duration(seconds: 5));
      if (tick == 7) expect(controller.direct, isNull);
    }
    expect(pulses, 59);
    expect(controller.rotations, 1);
    expect(radio.released, [original]);
    await tester.pump(const Duration(seconds: 4));
    expect(radio.scans, 2);
    await controller.stop();
    await controller.stop();
    manual.stop();
    final rows = LineSplitter.split(manual.lastContent!)
        .map((e) => jsonDecode(e) as Map)
        .where((r) => r['category'] == 'p9')
        .map((r) => r['data'] as Map)
        .toList();
    // The four-minute manual limit remains independent of the five-minute outing.
    expect(rows.length, 15);
    expect(rows.any((r) => r.containsKey('rotation')), isFalse);
    expect(rows.first['directFresh'], 1);
    expect(rows[1]['directFresh'], 0);
    expect(rows[1]['linked'], 1);
    expect(rows[2]['directAgeMs'], -1);
    expect(rows.first['requested'], 7);
    expect(rows[3]['received'], 7);
    for (final key in ['offers', 'volatileAck', 'durableAck']) {
      expect(rows.where((r) => r.containsKey(key)), hasLength(1));
    }
    expect(jsonEncode(rows), isNot(contains('peer-B')));
    expect(beta.retained, 0);
    beta.dispose();
    manual.dispose();
    controller.dispose();
    await radio.callbacks.close();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    );
  });

  testWidgets('an isolated withdrawal resumes as one bounded contact window', (
    tester,
  ) async {
    const channel = MethodChannel('shared-outing-withdrawal-window-test');
    final radio = _Radio();
    final methods = <String>[];
    final controller = SharedOutingController(
      channel: channel,
      platform: radio,
      socket: _Socket(),
      retry: _ListenFirst(),
      runtimePulse: () async {},
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      methods.add(call.method);
      return {
        'scope': 'synthetic',
        'members': 1,
        'hint': '0011223344556677',
        'withdrawalPending': true,
      };
    });
    await controller.restore();
    expect(controller.canDeliverWithdrawal, isTrue);
    expect(controller.canResume, isFalse);
    await controller.start(SharedOutingStart.resume, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(controller.deliveringWithdrawal, isTrue);
    expect(radio.scans, 1);
    expect(controller.connected || controller.canInvite, isFalse);
    await tester.pump(const Duration(seconds: 60));
    await tester.pump();
    expect(controller.active, isFalse);
    expect(controller.canDeliverWithdrawal, isTrue);
    expect(radio.released, radio.acquired);
    expect(methods, contains('finish'));
    expect(methods, isNot(contains('capture')));
    controller.dispose();
    await radio.callbacks.close();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    );
  });
}
