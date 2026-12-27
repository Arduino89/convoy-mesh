import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, Socket;

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart' show TrackPoint;
import 'package:convoy_mesh/services/diagnostic_recorder.dart';

import 'dart:math';
import 'dart:typed_data' show Int64List;

import 'package:convoy_mesh/ledger/outing_ledger.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/ledger/shared_outing_panel.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:flutter/material.dart' show MaterialApp, Scaffold;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Radio extends MethodChannelWifiDirectPlatformBridge {
  final callbacks = StreamController<Map<String, Object?>>.broadcast();
  final acquired = <String>[];
  final released = <String>[];
  final advertised = <String>[];
  final extraInvites = <(String, String, String)>[];
  final retiredInvites = <String?>[];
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
  Future<bool> openSharedInvite(String sessionId, String hint, String room) async {
    extraInvites.add((sessionId, hint, room));
    return true;
  }

  @override
  Future<bool> closeSharedInvite(String sessionId, {String? hint}) async {
    retiredInvites.add(hint);
    return true;
  }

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
  void Function(String)? disconnected;
  final sent = <String>[];
  Completer<void>? writeReply;
  FutureOr<void> Function(String)? peerLine;

  @override
  Future<void> startGroupOwnerServer({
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
  Future<void> connectAsClient({
    required String host,
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) async {
    disconnected = onSocketDisconnected;
    peerLine = onLineReceived;
    onSocketOpen(port);
  }

  @override
  Future<void> sendJsonLine(String jsonLine) async {
    sent.add(jsonLine);
    await writeReply?.future;
  }
}

class _HostFirst extends SharedOutingRetry {
  @override
  bool hostNext() => true;
}

class _ListenFirst extends SharedOutingRetry {
  @override
  bool hostNext() => false;
}

class _ConflictingRetry extends SharedOutingRetry {
  _ConflictingRetry(this.first);

  final bool first;
  var rolls = 0;

  @override
  bool hostNext() => rolls++ == 0 ? first : !first;
}

// Android can deliver connection info independently of ActionListener replies.
class _PendingRadio extends _Radio {
  Completer<void>? discoverReply;
  @override
  Future<void> discoverGroupPeers({
    required String sessionId,
    String? declaredName,
    String? hostCode,
  }) async {
    scans++;
    await discoverReply?.future;
  }

  Completer<void>? dialReply;
  Completer<void>? createReply;
  Completer<void>? stopReply;
  final stopRequests = <String>[];
  String? preflightError;
  int busyCreates = 0;

  @override
  Future<bool> startSharedOutingRadio(String sessionId) async {
    final error = preflightError;
    if (error != null) {
      throw PlatformException(code: error, message: 'not-for-export');
    }
    return super.startSharedOutingRadio(sessionId);
  }

  @override
  Future<void> createOwnerGroup(String sessionId, String room, String? declaredName) async {
    advertised.add(room);
    if (busyCreates > 0) {
      busyCreates--;
      throw PlatformException(code: 'P2P_CREATE_GROUP_FAILED', details: 2);
    }
    await createReply?.future;
  }

  @override
  Future<void> connectPeer({
    required String sessionId,
    required String peerId,
    required bool userConsented,
  }) async {
    if (!userConsented) throw StateError('Missing prior scope consent');
    dialed.add(peerId);
    await dialReply?.future;
  }

  @override
  Future<void> stopAll({required String? sessionId, String reason = ''}) async {
    stopRequests.add(sessionId!);
    await stopReply?.future;
    await super.stopAll(sessionId: sessionId, reason: reason);
  }

  void group(String role, {String? session}) => callbacks.add({
    'type': 'group_formed',
    'session_id': session ?? acquired.last,
    'role': role,
    'group_owner_host': hostAddress,
  });

  void match() => callbacks.add({
    'type': 'peers_updated',
    'session_id': acquired.last,
    'peers': [
      {'peer_id': 'other', 'group_hint': 'inv-30'},
      {'peer_id': 'first', 'group_hint': 'inv-31'},
      {'peer_id': 'second', 'group_hint': 'inv-31'},
    ],
  });
}

void main() {
  group('P9 pairing', () {
    const channel = MethodChannel('shared-pairing');
    late _PendingRadio radio;
    late _Socket socket;
    late SharedOutingController outing;
    late List<String> calls;
    late bool owner;
    var fullSocket = false;
    var failPulse = false;
    Map<String, Object?>? onApprove, onReceive, onStart, onWithdraw, onFinish;
    Map<String, Object?>? onControl;
    late int now;
    void pairing(String name, Future<void> Function(WidgetTester) run, {int? seed}) {
      testWidgets(name, (tester) async {
        now = 0;
        owner = false;
        fullSocket = failPulse = false;
        onApprove = onReceive = onStart = onWithdraw = onFinish = null;
        onControl = null;
        calls = [];
        radio = _PendingRadio();
        socket = _Socket();
        outing = SharedOutingController(
          channel: channel,
          platform: radio,
          socket: socket,
          retry: seed == null ? _HostFirst() : SharedOutingRetry(Random(seed)),
          elapsedMillis: () => now,
          runtimePulse: () async {},
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            calls.add(call.method);
            if (failPulse && call.method == 'pulse') {
              throw PlatformException(code: 'SHARED_OUTING_PULSE_FAILED');
            }
            if (call.method == 'open' && call.arguments['admission'] == false &&
                fullSocket) {
              return {
                'scope': 'test', 'member': true, 'members': 3,
                'hint': 'aaaaaaaaaaaaaaaa',
              };
            }
            return {
              if (owner || call.method == 'approve') ...{
                'scope': 'test',
                'member': true,
                'members': call.method == 'approve' ? 2 : 1,
                if (call.method == 'approve') 'hint': 'aaaaaaaaaaaaaaaa',
                'invite': owner,
              },
              if (call.method == 'open') 'sas': 'synthetic',
              if (call.method == 'open' && socket.writeReply != null) 'frames': [Uint8List(1)],
              if (call.method == 'approve') 'connected': true,
              if (call.method == 'approve') ...?onApprove,
              if (call.method == 'receive') ...?onReceive,
              if (call.method == 'inviteControl' || call.method == 'pulse') ...?onControl,
              if (call.method == 'start') ...?onStart,
              if (call.method == 'withdraw') ...?onWithdraw,
              if (call.method == 'finish') ...?onFinish,
            };
          },
        );
        try {
          await run(tester);
        } finally {
          await outing.stop();
          outing.dispose();
          await radio.callbacks.close();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        }
      });
    }

    pairing('names follow current membership, not socket order, fixes or another outing', (tester) async {
      await outing.start(SharedOutingStart.join, 0, room: '31', displayName: 'Lù 🥾');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      radio.group('client');
      await tester.pump();
      expect(outing.participantNames, isEmpty);
      onApprove = {
        'peers': ['aaaa1111', 'aaaa2222'], 'members': 3,
        'names': {'aaaa2222': 'Ari', 'aaaa1111': 'ari'},
        'displayName': 'Lù 🥾',
      };
      await outing.approve();
      expect(outing.presentPeers, ['aaaa1111', 'aaaa2222']);
      expect(outing.status, startsWith('2 membri presenti'));
      expect(outing.directs, isEmpty);
      expect(outing.displayName, 'Lù 🥾');
      expect(outing.participantLabel('aaaa1111'), 'ari (AAAA1111)');
      expect(outing.participantLabel('aaaa2222'), 'Ari (AAAA2222)');
      onReceive = {
        ...onApprove!, 'connected': true, 'member': true, 'scope': 'test',
        'peers': ['aaaa2222', 'aaaa1111'],
      };
      await socket.peerLine!('AQI=');
      await tester.pump();
      expect(outing.participantLabel('aaaa1111'), 'ari (AAAA1111)');
      onReceive = {
        ...onReceive!, 'peers': ['aaaa2222'], 'members': 2,
        'names': {'aaaa2222': 'Ari'}, 'authorityRevision': 2,
      };
      await socket.peerLine!('AQI=');
      await tester.pump();
      expect(outing.participantNames, {'aaaa2222': 'Ari'});
      expect(outing.status, startsWith('Membro presente'));
      expect(outing.participantLabel('aaaa2222'), 'Ari');
      await outing.stop();
      expect(outing.participantNames, isEmpty);
      expect(outing.displayName, isNull);
      await outing.start(SharedOutingStart.create, 0);
      expect(outing.participantNames, isEmpty);
    });

    pairing('a requester gets an outcome even if the close notice is missing', (tester) async {
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      radio.group('client');
      await tester.pump();
      final pair = <String, Object?>{
        'scope': 'test', 'member': true, 'members': 2, 'invite': true,
        'hint': 'aaaaaaaaaaaaaaaa', 'connected': true, 'verifiedSlots': [0],
        'peers': ['owner'],
      };
      onApprove = onControl = pair;
      await outing.approve();
      await outing.invite();
      onReceive = {...pair, 'inviteSignal': '31'};
      await socket.peerLine!('AQ==');
      await tester.pump();
      expect(outing.room, isNotNull);
      await tester.pump(const Duration(milliseconds: 59999));
      expect(outing.inviting, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(outing.room, isNull);
      expect(outing.canInvite, isTrue);
      expect(outing.status, startsWith('Invito non confermato'));
      // The bridge may open and complete a later invitation itself.
      onReceive = {...pair, 'members': 3, 'peers': ['owner', 'other']};
      await socket.peerLine!('AQ==');
      await tester.pump();
      expect(outing.present, 2);
      onReceive = {...pair, 'members': 3};
      await socket.peerLine!('AQ==');
      await tester.pump();
      expect(outing.present, 1);
      expect(outing.status, isNot(contains('Invito non')));
      expect(radio.released, isEmpty);
    });

    pairing('invite is visible only after owner is ready and survives double taps', (tester) async {
      owner = true;
      await outing.start(SharedOutingStart.create, 0);
      await outing.invite();
      await tester.pump(Duration.zero);
      expect(radio.advertised, hasLength(1));
      expect(outing.room, isNull);
      radio.group('client');
      await tester.pump();
      expect(outing.room, isNull);
      await outing.invite();
      await tester.pump(Duration.zero);
      radio.group('group_owner');
      radio.group('group_owner');
      await tester.pump();
      expect('inv-${outing.room}', radio.advertised.single);
      expect(outing.sas, isNotNull);
      await outing.invite();
      await tester.pump(Duration.zero);
      expect(radio.acquired, hasLength(1));
      expect(calls.where((m) => m == 'open'), hasLength(1));
      expect(outing.approved, isFalse);
      await outing.stop();
    });

    pairing('no socket before matching discovery, no second dial during SAS', (tester) async {
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.group('client');
      await tester.pump();
      expect(calls, isNot(contains('open')));
      now = 1200;
      radio.match();
      radio.match();
      await tester.pump();
      expect(radio.dialed, ['first']);
      radio.group('unknown');
      radio.group('group_owner');
      await tester.pump();
      expect(calls, isNot(contains('open')));
      now = 3100;
      radio.group('client');
      await tester.pump();
      expect(outing.sas, isNotNull);
      expect(outing.confirmMs, isNull);
      expect(outing.linkMs, isNull);
      await outing.retryJoin('31');
      await outing.retryJoin('30');
      await tester.pump(Duration.zero);
      expect(radio.scans, 1);
      expect(outing.connected, isFalse);
      now = 8400;
      await outing.approve();
      expect(outing.connected, isTrue);
      expect(
        [
          outing.matchMs,
          outing.groupMs,
          outing.socketMs,
          outing.sasMs,
          outing.confirmMs,
          outing.linkMs,
        ],
        [1200, 3100, 3100, 3100, 8400, 8400],
      );
      expect(outing.authMs, 5300);
      await outing.stop();
    });

    pairing('Stop releases a pending Android connect before its reply', (tester) async {
      radio.dialReply = Completer();
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      expect(radio.dialed, ['first']);
      final old = radio.acquired.single;
      final stop = outing.stop();
      await tester.pump();
      final stopped = radio.released.contains(old);
      radio.dialReply!.completeError(PlatformException(code: 'CONNECT_CANCELLED'));
      await stop;
      expect(stopped, isTrue);
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.group('client', session: old);
      await tester.pump();
      expect(calls, isNot(contains('open')));
      expect(radio.released, [old]);
      await outing.stop();
    });

    pairing('formed client proceeds despite missing and then late action reply', (tester) async {
      radio.dialReply = Completer();
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      expect(radio.dialed, ['first']);
      radio.group('client');
      await tester.pump();
      final reachedSas = outing.sas != null;
      radio.dialReply!.completeError(PlatformException(code: 'CONNECT_PEER_FAILED_2', details: 2));
      await tester.pump();
      expect(reachedSas, isTrue);
      expect(outing.sas, isNotNull);
      expect(radio.released, isEmpty);
      await outing.stop();
    });

    pairing('BUSY retries once, only after confirmed release, with same invitation', (
      tester,
    ) async {
      owner = true;
      radio.busyCreates = 2;
      radio.stopReply = Completer();
      await outing.start(SharedOutingStart.create, 0);
      await outing.invite();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(seconds: 1));
      expect(radio.acquired, hasLength(1));
      expect(outing.room, isNull);
      radio.stopReply!.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 65));
      expect(radio.acquired.toSet(), hasLength(2));
      expect(radio.advertised.toSet(), hasLength(1));
      expect(radio.released, radio.acquired);
      expect(outing.room, isNull);
      await outing.stop();
    });

    pairing('Stop cancels pending owner creation and ignores a late group', (tester) async {
      owner = true;
      radio.createReply = Completer();
      await outing.start(SharedOutingStart.create, 0);
      await Future.wait([outing.invite(), outing.invite()]);
      await tester.pump(Duration.zero);
      final old = radio.acquired.single;
      final stop = outing.stop();
      await tester.pump();
      final stopped = radio.released.contains(old);
      radio.createReply!.complete();
      radio.group('group_owner', session: old);
      await stop;
      expect(stopped, isTrue);
      expect(outing.room, isNull);
      expect(calls, isNot(contains('open')));
    });

    pairing('blocked cleanup prevents automatic BUSY retry or lease overlap', (tester) async {
      owner = true;
      radio.busyCreates = 1;
      radio.blockCleanup = true;
      await outing.start(SharedOutingStart.create, 0);
      await outing.invite();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(seconds: 65));
      expect(outing.radioReleased, isFalse);
      await outing.invite();
      await tester.pump(Duration.zero);
      expect(radio.acquired, hasLength(1));
      expect(outing.room, isNull);
      radio.blockCleanup = false;
      await outing.invite();
      await tester.pump(Duration.zero);
      expect(radio.released, [radio.acquired.first]);
      expect(radio.acquired, hasLength(2));
    });

    Future<String> loseVerifiedPair(WidgetTester tester) async {
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      radio.group('client');
      await tester.pump();
      await outing.approve();
      expect(outing.connected, isTrue);
      final id = radio.acquired.single;
      radio.blockCleanup = true;
      radio.callbacks.add({'type': 'p2p_disconnected', 'session_id': id});
      await tester.pump();
      expect(radio.stopRequests, [id]);
      expect(outing.connected || outing.radioReleased, isFalse);
      return id;
    }

    pairing('R49-1 rechecks the old ID once before the same client resumes', (tester) async {
      final id = await loseVerifiedPair(tester);
      radio.blockCleanup = false;
      radio.stopReply = Completer();
      await tester.pump(const Duration(seconds: 1));
      expect(radio.stopRequests, [id]);
      await tester.pump(const Duration(seconds: 3));
      final beforeReply = List.of(radio.acquired);
      radio.stopReply!.complete();
      await tester.pump();
      expect(radio.stopRequests, [id, id]);
      expect(beforeReply, [id]);
      expect(radio.released, [id]);
      expect(radio.acquired.toSet(), hasLength(2));
      expect(radio.scans, 2);
      expect(radio.advertised, isEmpty);
      expect(calls.where((method) => method == 'start'), hasLength(1));
    });

    pairing('R49-1 stops retrying and allows a member to retry without an invite', (tester) async {
      final id = await loseVerifiedPair(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SharedOutingPanel(outing: outing, onWithdraw: outing.withdraw),
          ),
        ),
      );
      final retry = find.text('Riprova rilascio');
      expect(retry, findsNothing);
      await tester.pump(const Duration(minutes: 2));
      expect(radio.stopRequests, [id, id]);
      expect(retry.hitTestable(), findsOneWidget);
      expect(outing.canInvite || outing.canRetryJoin, isFalse);
      radio.stopReply = Completer();
      await Future.wait([outing.retryRelease(), outing.retryRelease()]);
      await tester.pump(Duration.zero);
      final staleTap = outing.retryRelease();
      radio.stopReply!.complete();
      await staleTap;
      await tester.pump(const Duration(minutes: 2));
      expect(radio.stopRequests, [id, id, id]);
      expect(radio.acquired, [id]);
      expect(outing.canRetryRelease, isTrue);
      radio.blockCleanup = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(radio.released, [id]);
      expect(radio.acquired, hasLength(2));
      expect(radio.scans, 2);
      expect(radio.advertised, isEmpty);
      expect(outing.room, isNull);
    });

    pairing('R49-1 Stop cancels a scheduled release recheck', (tester) async {
      final id = await loseVerifiedPair(tester);
      await outing.stop();
      await tester.pump(const Duration(minutes: 1));
      expect(radio.stopRequests, [id]);
      expect(radio.acquired, [id]);
      expect(outing.active || outing.canRetryRelease || outing.radioReleased, isFalse);
    });

    pairing('R49-1 Stop invalidates an in-flight release confirmation', (tester) async {
      final id = await loseVerifiedPair(tester);
      radio.blockCleanup = false;
      radio.stopReply = Completer();
      await tester.pump(const Duration(seconds: 4));
      final stopped = outing.stop();
      radio.stopReply!.complete();
      await stopped;
      await tester.pump(const Duration(minutes: 1));
      expect(radio.stopRequests, [id, id]);
      expect(radio.acquired, [id]);
      expect(outing.radioReleased, isTrue);
      expect(outing.active || outing.canRetryRelease, isFalse);
    });

    pairing('BUSY on dial needs a fresh match and does not renew the time limit', (tester) async {
      radio.dialReply = Completer();
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      final first = radio.acquired.single;
      radio.match();
      await tester.pump();
      now = 59000;
      await tester.pump(const Duration(seconds: 59));
      radio.dialReply!.completeError(PlatformException(code: 'CONNECT_PEER_FAILED_2', details: 2));
      await tester.pump();
      await tester.pump(Duration.zero);
      expect(radio.released, [first]);
      expect(radio.scans, 2);
      radio.group('client', session: first);
      radio.group('client');
      await tester.pump();
      expect(calls, isNot(contains('open')));
      expect(radio.dialed, hasLength(1));
      now = 60000;
      await tester.pump(const Duration(seconds: 1));
      expect(radio.released, radio.acquired);
      expect(outing.radioReleased, isTrue);
    });

    pairing('an expired discovery cannot hold the queue or revive via late callbacks', (
      tester,
    ) async {
      radio.discoverReply = Completer();
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      now = 60000;
      await tester.pump(const Duration(seconds: 60));
      final released = outing.radioReleased;
      radio.discoverReply!.complete();
      await tester.pump();
      expect(released, isTrue);
      expect(radio.dialed, isEmpty);
      expect(radio.released, radio.acquired);
    });

    pairing('lost action callback cannot block the admission deadline', (tester) async {
      radio.dialReply = Completer();
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      now = 60000;
      await tester.pump(const Duration(seconds: 60));
      final released = outing.radioReleased;
      radio.dialReply!.complete();
      await tester.pump();
      expect(released, isTrue);
      expect(radio.released, radio.acquired);
      expect(radio.scans, 1);
    });

    for (final stop in [true, false]) {
      pairing('${stop ? "Stop" : "group loss"} retires a pending TCP write immediately', (
        tester,
      ) async {
        owner = true;
        socket.writeReply = Completer();
        await outing.start(SharedOutingStart.create, 0);
        await outing.invite();
        await tester.pump(Duration.zero);
        radio.group('group_owner');
        await tester.pump();
        expect(socket.sent, hasLength(1));
        Future<void>? stopped;
        if (stop) {
          stopped = outing.stop();
        } else {
          radio.callbacks.add({'type': 'p2p_disconnected', 'session_id': radio.acquired.single});
        }
        await tester.pump();
        final released = radio.released.isNotEmpty;
        socket.writeReply!.complete();
        await tester.pump();
        await stopped;
        expect(released, isTrue);
        expect(radio.released, radio.acquired);
        expect(outing.framesOut, 0);
        expect(outing.room, isNull);
      });
    }

    pairing('a verified pair reuses complementary roles once before random backoff', (
      tester,
    ) async {
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      radio.group('client');
      await tester.pump();
      await outing.approve();
      expect(outing.connected, isTrue);
      radio.callbacks.add({'type': 'p2p_disconnected', 'session_id': radio.acquired.single});
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(radio.scans, 2);
      expect(radio.advertised, isEmpty);
      await tester.pump(const Duration(seconds: 16));
      await tester.pump(const Duration(seconds: 7));
      expect(radio.advertised, hasLength(1));
    });

    Map<String, Object?> trio(bool role) => {
      'members': 3,
      'verifiedSlots': [0],
      'relayOwnerNext': role,
      'own': 'local',
      'peers': ['owner', 'other'],
      'peer': 'owner',
    };

    for (final nextHost in [true, false]) {
      pairing('lost verified trio chooses complementary role $nextHost after cleanup', (tester) async {
        onApprove = trio(nextHost);
        final old = await loseVerifiedPair(tester);
        expect(radio.acquired, [old]);
        radio.blockCleanup = false;
        await tester.pump(const Duration(seconds: 4));
        expect(radio.stopRequests, [old, old]);
        expect(radio.scans, nextHost ? 1 : 2);
        expect(radio.advertised, nextHost ? ['aaaaaaaaaaaaaaaa'] : isEmpty);
        expect(outing.sas, isNull);
        expect(outing.directs, isEmpty);
        await outing.stop();
        await tester.pump(const Duration(minutes: 2));
        expect(radio.acquired, hasLength(2));
      });
    }

    Future<void> joinedTrio(WidgetTester tester, {bool successor = true}) async {
      onApprove = trio(successor);
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      radio.match();
      await tester.pump();
      radio.group('client');
      await tester.pump();
      await outing.approve();
      expect(outing.present, 2);
    }

    Future<void> loseOuter(WidgetTester tester) async {
      radio.callbacks.add({
        'type': 'p2p_disconnected', 'session_id': radio.acquired.single,
      });
      await tester.pump();
      await tester.pump(Duration.zero);
    }

    for (final outcome in ['receipt', 'missing', 'send error', 'blocked', 'stop']) {
      pairing('live withdrawal finishes safely with $outcome', (tester) async {
        await joinedTrio(tester);
        const pending = {
          'scope': 'test', 'member': false, 'members': 2,
          'withdrawalPending': true, 'hint': 'aaaaaaaaaaaaaaaa',
        };
        onWithdraw = {...pending, 'frames': [Uint8List.fromList([7])]};
        onFinish = pending;
        if (outcome == 'blocked' || outcome == 'send error') {
          socket.writeReply = Completer();
        }
        final done = outing.withdraw();
        await tester.pump();
        expect(outing.connected, isFalse);
        expect(outing.directs, isEmpty);
        expect(outing.canInvite, isFalse);
        expect(outing.participantNames, isEmpty);
        expect(socket.sent, [base64Encode([7])]);
        expect(radio.released, isEmpty);
        if (outcome == 'receipt') {
          onReceive = {...pending, 'frames': [Uint8List.fromList([9])]};
          await socket.peerLine!(base64Encode([6]));
          await tester.pump();
          expect(socket.sent, [base64Encode([7])]);
          expect(radio.released, isEmpty);
          onReceive = onFinish = {...pending, 'withdrawalPending': false};
          await socket.peerLine!(base64Encode([8]));
        } else if (outcome == 'stop') {
          await outing.stop();
        } else if (outcome == 'send error') {
          socket.writeReply!.completeError(StateError('unreachable'));
        } else {
          await tester.pump(const Duration(milliseconds: 1999));
          expect(radio.released, isEmpty);
          await tester.pump(const Duration(milliseconds: 1));
        }
        await tester.pump();
        await done;
        if (outcome == 'blocked') socket.writeReply!.complete();
        await tester.pump(const Duration(seconds: 70));
        expect(outing.active, isFalse);
        expect(outing.canDeliverWithdrawal, outcome != 'receipt');
        expect(calls.where((method) => method == 'finish'), hasLength(1));
        expect(calls, isNot(contains('pulse')));
        expect(radio.stopRequests, [radio.acquired.single]);
        expect(radio.released, radio.acquired);
      });
    }

    for (final receipt in [true, false]) {
      pairing('only a committed withdrawal can flush a last receipt ($receipt)', (tester) async {
        await joinedTrio(tester);
        onReceive = {
          'scope': 'test', 'member': true, 'members': 2,
          'hint': 'aaaaaaaaaaaaaaaa', 'connected': false,
          'withdrawalReceipt': receipt, 'frames': [Uint8List.fromList([8])],
        };
        await socket.peerLine!(base64Encode([7]));
        await tester.pump();
        expect(socket.sent, receipt ? [base64Encode([8])] : isEmpty);
        expect(radio.released, radio.acquired);
        expect(outing.connected, isFalse);
      });
    }

    pairing('isolated successor checks for the intact group during backoff', (tester) async {
      await joinedTrio(tester);
      await loseOuter(tester);
      expect(radio.scans, 2);
      expect(radio.advertised, isEmpty);
      radio.callbacks.add({
        'type': 'peers_updated', 'session_id': radio.acquired.last,
        'peers': [{'peer_id': 'still-here', 'group_hint': 'aaaaaaaaaaaaaaaa'}],
      });
      await tester.pump();
      expect(radio.dialed.last, 'still-here');
      await tester.pump(const Duration(seconds: 5));
      expect(radio.advertised, isEmpty);
      expect(radio.acquired, hasLength(2));
    });

    for (final elapsed in [800, 17000, 34999, 35001]) {
      pairing('sequential loss uses only a recent verified relay role ($elapsed ms)', (tester) async {
        await joinedTrio(tester);
        onReceive = {
          'scope': 'test', 'member': true, 'members': 3,
          'hint': 'aaaaaaaaaaaaaaaa', 'peers': ['owner'],
          'connected': true, 'verifiedSlots': [0],
        };
        await socket.peerLine!(base64Encode([1]));
        await tester.pump();
        expect(outing.present, 1);
        now = elapsed;
        // Repeated reports from the remaining link must not extend the role.
        await socket.peerLine!(base64Encode([1]));
        await tester.pump();
        await loseOuter(tester);
        await tester.pump(const Duration(seconds: 4));
        await tester.pump(Duration.zero);
        expect(radio.scans, 2);
        if (elapsed < 35000) {
          expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
          expect(radio.released, radio.acquired.take(2));
        } else {
          expect(radio.advertised, isEmpty);
          expect(radio.acquired, hasLength(2));
        }
      });
    }

    pairing('Stop cancels the private check without promoting a new owner', (tester) async {
      await joinedTrio(tester);
      await loseOuter(tester);
      expect(radio.scans, 2);
      await outing.stop();
      await tester.pump(const Duration(seconds: 35));
      expect(radio.released, radio.acquired);
      expect(radio.advertised, isEmpty);
    });

    for (final successor in [false, true]) {
      pairing('a verified relay loss covers a silent peer once ($successor)', (tester) async {
        onApprove = trio(successor);
        final old = await loseVerifiedPair(tester);
        radio.blockCleanup = false;
        // Start measuring on the exact 2 s or 3 s jitter boundary.
        await tester.pump(const Duration(seconds: 2));
        if (radio.acquired.length == 1) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(radio.stopRequests, [old, old]);
        final recovering = radio.acquired.last;
        await tester.pump(const Duration(milliseconds: 39999));
        expect(radio.acquired, [old, recovering]);
        expect(radio.released, [old]);
        expect(radio.advertised, successor ? ['aaaaaaaaaaaaaaaa'] : isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        expect(radio.released, [old, recovering]);
        await tester.pump(const Duration(seconds: 7));
        expect(radio.acquired, hasLength(3));
        // The next randomized host must use its normal 32-second deadline.
        await tester.pump(const Duration(seconds: 32));
        expect(radio.released, radio.acquired);
      });
    }

    Future<void> tick(WidgetTester tester, int millis) async {
      now += millis;
      await tester.pump(Duration(milliseconds: millis));
      await tester.pump(Duration.zero);
    }

    const survivor = {
      'own': 'local', 'scope': 'test', 'member': true, 'members': 3,
      'hint': 'aaaaaaaaaaaaaaaa', 'connected': true, 'idle': true,
      'verifiedSlots': [0], 'peers': ['owner'],
    };

    for (final silent in [false, true]) {
      pairing('B6.1 live trio pair survives three leases, then loss (silent=$silent)', (tester) async {
        await joinedTrio(tester, successor: silent);
        final id = radio.acquired.single;
        // These are P9 observations, deliberately without any GPS support.
        onReceive = onControl = {...survivor, 'idle': silent};
        for (var i = 0; i < 180; i++) {
          await socket.peerLine!('AQ==');
          await tick(tester, 5000);
          expect(outing.presentPeers, ['owner'],
              reason: 'elapsed=$now rotations=${outing.rotations}');
          expect(radio.released, isEmpty);
        }
        expect(outing.directs, isEmpty);
        expect(outing.rotations, 0);
        expect(calls.where((m) => m == 'pulse'), hasLength(180));
        expect(radio.acquired, [id]);
        if (silent) {
          // Local pulses cannot buy the remote peer a new lease.
          await socket.peerLine!('AQ==');
          now += 29999;
          await tester.pump(const Duration(seconds: 5));
          expect(radio.released, isEmpty);
          now++;
          await tester.pump(const Duration(seconds: 5));
        } else {
          await loseOuter(tester);
        }
        expect(outing.connected, isFalse);
        expect(outing.rotations, 0);
        expect(radio.released, [id]);
        await tick(tester, 4000);
        expect(radio.acquired, hasLength(2));
        expect(radio.scans, 2);
        await outing.stop();
        await tick(tester, 60000);
        expect(radio.released, radio.acquired);
        expect(radio.acquired, hasLength(2));
      });
    }

    for (final cause in ['missing slot', 'fourth member', 'new scope']) {
      pairing('B6.1 keeps ordinary rotation for $cause', (tester) async {
        await joinedTrio(tester);
        onReceive = onControl = {
          ...survivor,
          if (cause == 'missing slot') 'verifiedSlots': <int>[],
          if (cause == 'fourth member') 'members': 4,
          if (cause == 'new scope') 'scope': 'different',
        };
        await socket.peerLine!('AQ==');
        final due = cause == 'fourth member' ? 180000 : 300000;
        now = due - 1;
        await socket.peerLine!('AQ==');
        await tester.pump(const Duration(seconds: 5));
        expect(radio.released, isEmpty);
        now++;
        await tester.pump(const Duration(seconds: 5));
        expect(outing.rotations, 1);
        expect(radio.released, radio.acquired);
      });
    }

    Future<void> lostTrio(WidgetTester tester, bool successor) async {
      await joinedTrio(tester, successor: successor);
      await loseOuter(tester);
      await tick(tester, 2000);
      if (successor ? radio.advertised.isEmpty : radio.scans == 1) {
        await tick(tester, 1000);
      }
      expect(radio.scans, 2);
      expect(radio.advertised, successor ? ['aaaaaaaaaaaaaaaa'] : isEmpty);
      expect(outing.radioReleased, false);
    }

    void privateList(String session, String peer, {String hint = 'aaaaaaaaaaaaaaaa'}) {
      radio.callbacks.add({
        'type': 'peers_updated', 'session_id': session,
        'peers': [{'peer_id': peer, 'group_hint': hint}],
      });
    }

    for (final (seed, back) in [
      (1, 42000), (1, 44500), (42, 92500), (99991, 95000),
    ]) {
      pairing('B6 one missed announcement after the guided turn ($seed, $back)', (tester) async {
        await lostTrio(tester, false);
        await tick(tester, 24000);
        await tick(tester, 16000);
        expect(radio.scans, 3);
        expect(outing.radioReleased, true);
        // A return can occur within a search as well as right after it.
        // Lose the first available TXT, then delay the next list by 7 s.
        const lag = 7000;
        String? active;
        Future<void> advance() async {
          final previous = radio.scans;
          await tick(tester, 500);
          if (radio.scans != previous) active = radio.acquired.last;
          if (radio.released.contains(active)) active = null;
        }
        while (now < back) {
          await advance();
        }
        expect(now, back);
        if (seed == 1) {
          expect(radio.advertised, back == 42000 ? isEmpty : ['aaaaaaaaaaaaaaaa']);
        }
        final listening = <String>{if (active != null) active!};
        while (now + lag < back + 45000 && listening.length < 2) {
          await advance();
          if (active != null) listening.add(active!);
        }
        expect(listening, hasLength(2));
        expect(radio.released, contains(listening.first));
        await tick(tester, lag);
        expect(now - back, lessThan(45000));
        expect(radio.released, isNot(contains(listening.last)));
        privateList(listening.first, 'stale');
        privateList(listening.last, 'retry');
        await tester.pump();
        expect(radio.dialed, ['first', 'retry']);
        expect(outing.sas, isNull);
      }, seed: seed);
    }

    // Reproduce two independent recovery timelines. Both devices must
    // keep the same session through an actual 2.5 s list delay.
    for (final successor in [false, true]) {
      for (final delayedLoss in [true, false]) {
        final shift = delayedLoss && successor ? 13000 : 0;
        final seed = delayedLoss ? 3 : (successor ? 10016 : 10029);
        final title = delayedLoss ? '13 s split' : '206.5 s apart';
        pairing('B6 complementary roles after $title (successor=$successor)', (tester) async {
          // A staggered loss with the same draws, then simultaneous
          // loss with different draws. Neither sees the other leave.
          await lostTrio(tester, successor);
          var lastSearch = radio.acquired.last;
          final offerAt = delayedLoss ? 95000 : 237000;
          while (now + shift < offerAt) {
            final previous = radio.scans;
            await tick(tester, 500);
            if (previous != radio.scans) lastSearch = radio.acquired.last;
          }
          expect(now + shift, offerAt);
          final session = radio.acquired.last;
          expect(outing.radioReleased, false);
          await tick(tester, 2500);
          expect(outing.radioReleased, false);
          expect(radio.acquired.last, session);
          expect(outing.sas, isNull);
          if (successor == delayedLoss) {
            expect(session, lastSearch);
            privateList(session, 'survivor');
            await tester.pump();
            expect(radio.dialed, ['first', 'survivor']);
          } else {
            expect(session, isNot(lastSearch));
            expect(radio.advertised.last, 'aaaaaaaaaaaaaaaa');
            expect(radio.released, contains(lastSearch));
            expect(radio.dialed, ['first']);
          }
        }, seed: seed);
      }
    }

    pairing('B6 keeps a slow list usable on a later search', (tester) async {
      await lostTrio(tester, false);
      await tick(tester, 24000);
      await tick(tester, 16000);
      expect(outing.radioReleased, true);
      // Wait for the next private search after an empty offer.
      for (var i = 0; i < 24 && radio.scans == 3; i++) {
        await tick(tester, 1000);
      }
      expect(radio.scans, 4);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      final listening = radio.acquired.last;
      await tick(tester, 12250);
      privateList(listening, 'slow');
      await tester.pump();
      expect(radio.dialed, ['first', 'slow']);
      expect(outing.sas, isNull);
    });

    for (final successor in [false, true]) {
      pairing('B6 stale list cannot dial in a fresh search (offer=$successor)', (tester) async {
        await lostTrio(tester, successor);
        final oldScan = radio.acquired[1];
        final first = radio.acquired.last;
        await tick(tester, successor ? 15999 : 23999);
        expect(radio.released, isNot(contains(first)));
        await tick(tester, 1);
        expect(radio.released.last, first);
        expect(radio.scans, 3);
        final fresh = radio.acquired.last;
        expect(fresh, isNot(oldScan));
        await tick(tester, 7000);
        privateList(oldScan, 'retired');
        privateList(fresh, 'foreign', hint: 'bbbbbbbbbbbbbbbb');
        radio.group('client', session: oldScan);
        await tester.pump();
        expect(radio.dialed, ['first']);
        expect(outing.sas, isNull);
        privateList(fresh, 'current');
        privateList(fresh, 'again');
        await tester.pump();
        expect(radio.dialed, ['first', 'current']);
        // The private negotiation now owns its original 22 s deadline.
        await tick(tester, 9000);
        expect(radio.released, isNot(contains(fresh)));
      });

      pairing('B6 keeps the 40 s budget and rests between turns (offer=$successor)', (tester) async {
        await lostTrio(tester, successor);
        await tick(tester, successor ? 16000 : 24000);
        if (successor) {
          final firstSearch = radio.acquired.last;
          await tick(tester, 11999);
          expect(outing.radioReleased, false);
          await tick(tester, 1);
          expect(radio.released.last, firstSearch);
          expect(radio.scans, 4);
        }
        final last = radio.acquired.last;
        await tick(tester, successor ? 11999 : 15999);
        expect(outing.radioReleased, false);
        await tick(tester, 1);
        expect(radio.released.last, last);
        expect(outing.radioReleased, true);
        // A whole missed search must leave time for another one,
        // even on the third round. Only the longer pause has jitter.
        final cycle = successor
            ? [(1, false, 16), (8, false, 16), (1, true, 8)]
            : [(1, true, 12), (1, false, 16), (4, false, 16)];
        for (final (pause, host, length) in [...cycle, ...cycle, ...cycle]) {
          final offers = radio.advertised.length, scans = radio.scans;
          await tick(tester, pause * 1000 - 1);
          expect(outing.radioReleased, true);
          for (final ms in [1, if (pause != 1) 1000]) {
            await tick(tester, ms);
            if (!outing.radioReleased) break;
          }
          expect(outing.radioReleased, false);
          expect(radio.advertised.length - offers, host ? 1 : 0);
          expect(radio.scans - scans, host ? 0 : 1);
          await tick(tester, length * 1000 - 1);
          expect(outing.radioReleased, false);
          await tick(tester, 1);
          expect(outing.radioReleased, true);
        }
        final starts = radio.acquired.length;
        await outing.stop();
        await tick(tester, 90000);
        expect(radio.released, radio.acquired);
        expect(radio.acquired, hasLength(starts));
      });

      pairing('B6 unconfirmed release cannot open another session (offer=$successor)', (tester) async {
        await lostTrio(tester, successor);
        final attempts = radio.acquired.length;
        final id = radio.acquired.last;
        radio.blockCleanup = true;
        await tick(tester, successor ? 16000 : 24000);
        await tick(tester, 7000);
        await tick(tester, 60000);
        expect(radio.acquired, hasLength(attempts));
        expect(radio.stopRequests.where((s) => s == id), hasLength(2));
        expect(outing.canRetryRelease, true);
        privateList(id, 'closed');
        await tester.pump();
        expect(radio.dialed, ['first']);
        radio.blockCleanup = false;
        await outing.retryRelease();
        await tester.pump(Duration.zero);
        expect(radio.released.last, id);
        expect(radio.acquired, hasLength(attempts + 1));
        expect(radio.scans, 3);
        expect(outing.sas, isNull);
      });
    }

    pairing('B6 delayed release consumes time from the original turn', (tester) async {
      await lostTrio(tester, true);
      final count = radio.acquired.length;
      radio.stopReply = Completer<void>();
      await tick(tester, 24000);
      await tick(tester, 3000);
      expect(radio.acquired, hasLength(count));
      radio.stopReply!.complete();
      await tester.pump();
      await tester.pump(Duration.zero);
      expect(radio.scans, 3);
      await tick(tester, 12999);
      expect(outing.radioReleased, false);
      await tick(tester, 1);
      expect(outing.radioReleased, true);
    });

    pairing('B6 successor bounds its probe after a confirmed gap', (tester) async {
      await joinedTrio(tester, successor: true);
      onReceive = {
        'scope': 'test', 'member': true, 'members': 3,
        'hint': 'aaaaaaaaaaaaaaaa', 'peers': ['owner'],
        'connected': true, 'verifiedSlots': [0],
      };
      await socket.peerLine!('AQ==');
      await tester.pump();
      expect(outing.present, 1);
      now = 21900;
      await loseOuter(tester);
      expect(radio.scans, 2);
      await tick(tester, 2499);
      expect(radio.advertised, isEmpty);
      await tick(tester, 1);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      expect(radio.released, radio.acquired.take(2));
      expect(outing.sas, isNull);
    });

    for (final previous in [true, false]) {
      for (final gap in [35000, 35500, 39999, 40000, 300000]) {
        pairing('B6 expired roles use the same search ($previous, $gap ms)', (tester) async {
          await joinedTrio(tester, successor: previous);
          onReceive = {
            'scope': 'test', 'member': true, 'members': 3,
            'hint': 'aaaaaaaaaaaaaaaa', 'peers': ['owner'],
            'connected': true, 'verifiedSlots': [0],
          };
          await socket.peerLine!('AQ==');
          await tester.pump();
          expect(outing.present, 1);
          now = gap;
          await socket.peerLine!('AQ==');
          await tester.pump();
          await loseOuter(tester);
          expect(radio.scans, 1);
          for (var i = 0; i < 5; i++) {
            expect(radio.advertised, isEmpty);
            await tick(tester, 1000);
          }
          expect(radio.scans, 2);
          expect(radio.advertised, gap < 40000 ? ['aaaaaaaaaaaaaaaa'] : isEmpty);
          expect(outing.sas, isNull);
        });
      }
    }

    for (final successor in [false, true]) {
      for (final age in [24999, 25000, 29908, 29999]) {
        pairing('B6 failed pulse on a silent trio ($successor, $age ms)', (tester) async {
          await joinedTrio(tester, successor: successor);
          failPulse = true;
          now = age;
          await tester.pump(const Duration(seconds: 5));
          await tester.pump(Duration.zero);
          expect(calls, contains('pulse'));
          expect(outing.connected, false);
          expect(outing.present, 0);
          expect(outing.directs, isEmpty);
          expect(outing.sas, isNull);
          expect(radio.released, contains(radio.acquired.first));
          if (age < 25000) {
            await tick(tester, 1000);
            expect(radio.acquired, hasLength(1));
            return;
          }
          if (successor) {
            expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
          } else {
            await tick(tester, 1000);
            expect(radio.scans, 2);
            expect(radio.advertised, isEmpty);
            await tick(tester, 3000);
            expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
          }
          expect(radio.dialed, ['first']);
        });
      }
    }

    for (final silent in [10999, 11000, 15400, 30000]) {
      pairing('B6 complementary start after silent loss ($silent ms)', (tester) async {
        await joinedTrio(tester);
        now = silent;
        await loseOuter(tester);
        if (silent < 11000) {
          expect(radio.scans, 2);
          expect(radio.advertised, isEmpty);
          return;
        }
        expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
        expect(radio.scans, 1);
        await tick(tester, 4249);
        expect(radio.scans, 1);
        await tick(tester, 1);
        expect(radio.scans, 2);
        expect(radio.released, radio.acquired.take(2));
        await tick(tester, 17875);
        expect(radio.scans, 3);
        await tick(tester, 17874);
        expect(outing.radioReleased, false);
        await tick(tester, 1);
        expect(outing.radioReleased, true);
        expect(outing.sas, isNull);
      });
    }

    for (final silent in [10999, 11000, 15000, 15400, 15999, 16000, 24000, 31000, 34999]) {
      pairing('B6 stagger after complete relay silence ($silent ms)', (tester) async {
        await joinedTrio(tester, successor: false);
        now = silent;
        await loseOuter(tester);
        expect(radio.scans, silent < 11000 ? 1 : 2);
        await tick(tester, 2499);
        expect(radio.advertised, isEmpty);
        await tick(tester, 1);
        expect(radio.advertised, silent < 11000 ? isEmpty : ['aaaaaaaaaaaaaaaa']);
        await tick(tester, 1500);
        expect(radio.scans, 2);
        expect(radio.advertised, silent < 11000 ? isEmpty : ['aaaaaaaaaaaaaaaa']);
        expect(outing.sas, isNull);
      });
    }

    pairing('B6 late announcement spans a staggered silent swap', (tester) async {
      await joinedTrio(tester, successor: false);
      now = 11000;
      await loseOuter(tester);
      expect(radio.scans, 2);
      await tick(tester, 2500);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      // A peer that learned of the same loss 24 s later can spend 4.25 s
      // offering before it listens. Its list can take a further 2 s.
      await tick(tester, 27999);
      expect(outing.radioReleased, false);
      expect(radio.scans, 2);
      await tick(tester, 1);
      expect(radio.scans, 3);
      await tick(tester, 11999);
      expect(outing.radioReleased, false);
      await tick(tester, 1);
      expect(outing.radioReleased, true);
    });

    pairing('B6 listening after silence yields to a visible relay', (tester) async {
      await joinedTrio(tester, successor: false);
      now = 31000;
      await loseOuter(tester);
      await tick(tester, 2499);
      final scan = radio.acquired.last;
      privateList(scan, 'ready');
      await tester.pump();
      expect(radio.dialed, ['first', 'ready']);
      await tick(tester, 5000);
      expect(radio.released, isNot(contains(scan)));
      expect(radio.advertised, isEmpty);
    });

    for (final (successor, probe, stop) in [
      (true, false, false), (true, true, false),
      (false, false, false), (false, false, true),
    ]) {
      pairing('B6 full socket retry owner=$successor probe=$probe stop=$stop', (tester) async {
        await joinedTrio(tester, successor: successor);
        await loseOuter(tester);
        if (!probe) {
          for (var i = 0; i < (successor ? 20 : 4); i++) {
            await tick(tester, 1000);
          }
        }
        final full = radio.acquired.last;
        fullSocket = true;
        final hosts = radio.advertised.length;
        final count = radio.scans;
        privateList(full, 'full');
        await tester.pump();
        expect(radio.dialed, ['first', 'full']);
        radio.group('client');
        await tester.pump();
        expect(outing.connected, false);
        expect(outing.sas, isNull);
        expect(outing.socketMs, isNotNull);
        socket.disconnected!('remote_socket_closed');
        await tester.pump();
        expect(radio.released.last, full);
        if (stop) await outing.stop();
        await tick(tester, 34999 - now);
        expect(radio.scans, count);
        expect(radio.advertised, hasLength(hosts));
        await tick(tester, 1);
        expect(radio.advertised, hasLength(hosts));
        expect(radio.scans, count + (stop ? 0 : 1));
        privateList(full, 'stale');
        await tester.pump();
        expect(radio.dialed, ['first', 'full']);
        if (!stop) {
          privateList(radio.acquired.last, 'vacant');
          await tester.pump();
          expect(radio.dialed, ['first', 'full', 'vacant']);
        }
      });
    }

    for (final gapMs in [10999, 11000, 15700, 20000, 31200, 34999, 35000]) {
      pairing('B6 probe only during a verified scanner gap ($gapMs ms)', (tester) async {
        await joinedTrio(tester, successor: false);
        onReceive = {
          'scope': 'test', 'member': true, 'members': 3,
          'hint': 'aaaaaaaaaaaaaaaa', 'peers': ['owner'],
          'connected': true, 'verifiedSlots': [0],
        };
        await socket.peerLine!(base64Encode([1]));
        await tester.pump();
        expect(outing.present, 1);
        now = gapMs;
        await loseOuter(tester);
        if (gapMs < 11000 || gapMs >= 35000) {
          expect(radio.scans, 1);
          await tick(tester, 3000);
          expect(radio.scans, 2);
          expect(radio.advertised, isEmpty);
          return;
        }
        expect(radio.scans, 2);
        await tick(tester, 2000);
        expect(radio.advertised, isEmpty);
        await tick(tester, 500);
        expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
        // This temporary offer does not turn us into the successor.
        await tick(tester, 24000);
        expect(radio.scans, 2);
        await tick(tester, 4000);
        expect(radio.scans, 3);
        await tick(tester, 12000);
        expect(outing.radioReleased, true);
        await tick(tester, 4000);
        expect(radio.advertised, List.filled(2, 'aaaaaaaaaaaaaaaa'));
      });
    }

    for (final (age, wait, refresh, probe) in [
      (10999, 0, false, false),
      (11000, 0, false, true),
      (24000, 2000, false, true),
      (25000, 10000, false, false),
      (24000, 0, true, false),
      (0, 10999, false, false),
      (0, 26000, false, true),
    ]) {
      pairing('B6 quiet inner link, age=$age wait=$wait refresh=$refresh', (tester) async {
        await joinedTrio(tester, successor: false);
        Future<void> receive(int innerAge) async {
          onReceive = {
            ...trio(false),
            'scope': 'test', 'member': true, 'connected': true,
            'hint': 'aaaaaaaaaaaaaaaa', 'innerAgeMs': innerAge,
          };
          await socket.peerLine!(base64Encode([1]));
          await tester.pump();
          expect(outing.present, 2);
          expect(outing.directs, isEmpty);
        }

        now = 26000;
        await receive(age);
        if (refresh) await receive(0);
        now += wait;
        await loseOuter(tester);
        // The scanner listens first both when the outer link outlived
        // its peer and when notification of both losses was delayed.
        expect(radio.scans, probe ? 2 : 1);
        await tick(tester, 3000);
        expect(radio.advertised, probe ? ['aaaaaaaaaaaaaaaa'] : isEmpty);
        expect(outing.sas, isNull);
      });
    }

    for (final (members, slots) in [(3, 2), (3, 1), (4, 2)]) {
      pairing('B6 former relay, members=$members slots=$slots', (tester) async {
        owner = true;
        onApprove = {
          'members': members,
          'verifiedSlots': [0, if (slots == 2) 1],
          'peers': ['left', 'right'],
          'peer': 'left',
        };
        await outing.start(SharedOutingStart.create, 0);
        await outing.invite();
        await tester.pump(Duration.zero);
        radio.group('group_owner');
        await tester.pump();
        await outing.approve();
        expect(outing.present, 2);
        await loseOuter(tester);
        // Start measuring at the actual scan, including a 2 s draw.
        await tick(tester, 2000);
        if (radio.scans == 0) await tick(tester, 1000);
        expect(radio.scans, 1);
        await tick(tester, 16000);
        if (slots < 2 || members == 3) {
          expect(outing.radioReleased, true);
          if (slots < 2) return;
          await tick(tester, 999);
          expect(outing.radioReleased, true);
          await tick(tester, 1);
          expect(radio.scans, 1);
          expect(radio.advertised.last, 'aaaaaaaaaaaaaaaa');
          expect(radio.advertised, hasLength(2));
          await tick(tester, 11999);
          expect(outing.radioReleased, false);
          await tick(tester, 1);
          expect(outing.radioReleased, true);
          await tick(tester, 999);
          expect(outing.radioReleased, true);
          await tick(tester, 1);
          expect(radio.scans, 2);
          await tick(tester, 15999);
          expect(outing.radioReleased, false);
          await tick(tester, 1);
        } else {
          expect(outing.radioReleased, false);
          await tick(tester, 24000);
          expect(radio.scans, 1);
          expect(radio.advertised, hasLength(1));
        }
        expect(outing.radioReleased, true);
        expect(outing.sas, isNull);
      });
    }

    pairing('B6 one transient cleanup error rechecks the old id before discovery', (tester) async {
      await lostTrio(tester, true);
      final count = radio.acquired.length;
      final id = radio.acquired.last;
      radio.blockCleanup = true;
      await tick(tester, 16000);
      expect(radio.acquired, hasLength(count));
      expect(radio.stopRequests.where((s) => s == id), hasLength(1));
      expect(radio.stopRequests.last, id);
      radio.blockCleanup = false;
      await tick(tester, 7000);
      expect(radio.stopRequests.where((s) => s == id), hasLength(2));
      expect(radio.released.last, id);
      expect(radio.acquired, hasLength(count + 1));
      expect(radio.scans, 3);
      expect(outing.canRetryRelease, false);
      privateList(id, 'closed');
      privateList(radio.acquired.last, 'current');
      await tester.pump();
      expect(radio.dialed, ['first', 'current']);
    });

    pairing('B6 Stop during release cancels the rest of the turn', (tester) async {
      await lostTrio(tester, false);
      final count = radio.acquired.length;
      radio.stopReply = Completer<void>();
      await tick(tester, 24000);
      final stopped = outing.stop();
      privateList(radio.acquired.last, 'closed');
      radio.stopReply!.complete();
      await tester.pump();
      await stopped;
      await tick(tester, 90000);
      expect(radio.acquired, hasLength(count));
      expect(radio.released, radio.acquired);
      expect(radio.dialed, ['first']);
      expect(outing.active, false);
    });

    pairing('B6 BUSY retries the same offer once without adding time', (tester) async {
      await joinedTrio(tester);
      radio.busyCreates = 1;
      await loseOuter(tester);
      await tick(tester, 2000);
      if (radio.advertised.isEmpty) await tick(tester, 1000);
      expect(radio.advertised, List.filled(2, 'aaaaaaaaaaaaaaaa'));
      expect(radio.released, radio.acquired.take(3));
      await tick(tester, 24000);
      expect(radio.scans, 3);
      final tail = radio.acquired.last;
      await tick(tester, 16000);
      expect(radio.released.last, tail);
      expect(radio.advertised, hasLength(2));
    });

    pairing('B6 release consumes backoff before the next offer', (tester) async {
      await lostTrio(tester, false);
      await tick(tester, 24000);
      radio.stopReply = Completer<void>();
      await tick(tester, 16000);
      final old = radio.acquired.last;
      await tick(tester, 4500);
      expect(radio.acquired.last, old);
      expect(radio.advertised, isEmpty);
      radio.stopReply!.complete();
      await tester.pump();
      await tick(tester, 1500);
      expect(radio.released.last, old);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      expect(radio.acquired.last, isNot(old));
    });

    pairing('B6 two slow releases do not add two full delays to the probe', (tester) async {
      await joinedTrio(tester);
      radio.stopReply = Completer<void>();
      await loseOuter(tester);
      await tick(tester, 4500);
      expect(radio.scans, 1);
      radio.stopReply!.complete();
      await tester.pump();
      await tester.pump(Duration.zero);
      expect(radio.scans, 2);
      final probe = radio.acquired.last;
      radio.stopReply = Completer<void>();
      await tick(tester, 3000);
      await tick(tester, 4500);
      expect(radio.advertised, isEmpty);
      radio.stopReply!.complete();
      await tester.pump();
      await tester.pump(Duration.zero);
      expect(radio.released.last, probe);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      await tick(tester, 17000);
      expect(radio.scans, 3);
      expect(outing.sas, isNull);
    });

    pairing('B6 withdrawal during a pause cannot revive private recovery', (tester) async {
      await lostTrio(tester, false);
      await tick(tester, 24000);
      await tick(tester, 16000);
      expect(outing.radioReleased, true);
      final starts = radio.acquired.length;
      onWithdraw = onFinish = {
        'scope': 'test', 'member': false, 'members': 2,
        'withdrawalPending': true, 'hint': 'aaaaaaaaaaaaaaaa',
      };
      await outing.withdraw();
      await tick(tester, 90000);
      expect(outing.active, false);
      expect(outing.canDeliverWithdrawal, true);
      expect(radio.acquired, hasLength(starts));
      expect(radio.released, radio.acquired);
      expect(radio.advertised, isEmpty);
    });

    pairing('a changed private hint cancels the previous successor role', (tester) async {
      await joinedTrio(tester);
      onReceive = {
        'scope': 'test', 'member': true, 'members': 3,
        'hint': 'bbbbbbbbbbbbbbbb', 'peers': ['owner'],
        'connected': true, 'verifiedSlots': [0],
      };
      await socket.peerLine!(base64Encode([1]));
      await tester.pump();
      await loseOuter(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(radio.scans, 2);
      expect(radio.acquired, hasLength(2));
      expect(radio.advertised, isEmpty);
    });

    pairing('R49-1 blocks promotion if the private scan does not release', (tester) async {
      await joinedTrio(tester);
      await loseOuter(tester);
      final check = radio.acquired.last;
      radio.blockCleanup = true;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(minutes: 1));
      expect(outing.canRetryRelease, isTrue);
      expect(radio.stopRequests, [radio.acquired.first, check, check]);
      expect(radio.acquired, hasLength(2));
      expect(radio.advertised, isEmpty);
      radio.blockCleanup = false;
      await outing.retryRelease();
      await tester.pump(Duration.zero);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      expect(radio.released, radio.acquired.take(2));
    });

    pairing('late discovery for the previous relay cannot interrupt promotion', (tester) async {
      await joinedTrio(tester);
      radio.discoverReply = Completer();
      await loseOuter(tester);
      final check = radio.acquired.last;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(Duration.zero);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      radio.discoverReply!.complete();
      radio.callbacks.add({
        'type': 'peers_updated', 'session_id': check,
        'peers': [{'peer_id': 'expired', 'group_hint': 'aaaaaaaaaaaaaaaa'}],
      });
      await tester.pump();
      expect(radio.dialed, isNot(contains('expired')));
      expect(radio.acquired, hasLength(3));
    });

    for (final withdrawal in [true, false]) {
      pairing('inner role expires after a client gap, survives relay withdrawal=$withdrawal', (tester) async {
        onApprove = trio(!withdrawal);
        await outing.start(SharedOutingStart.join, 0, room: '31');
        await tester.pump(Duration.zero);
        radio.match();
        await tester.pump();
        radio.group('client');
        await tester.pump();
        await outing.approve();
        onReceive = {
          'scope': 'test', 'member': true, 'members': withdrawal ? 2 : 3,
          'hint': 'aaaaaaaaaaaaaaaa',
          'peers': [if (!withdrawal) 'owner'],
          'connected': !withdrawal,
          'verifiedSlots': [if (!withdrawal) 0],
        };
        await socket.peerLine!(base64Encode([1]));
        await tester.pump();
        if (!withdrawal) {
          expect(outing.present, 1);
          expect(outing.connected, isTrue);
          now += 35001;
          radio.callbacks.add({'type': 'p2p_disconnected', 'session_id': radio.acquired.single});
          await tester.pump();
        }
        await tester.pump(const Duration(seconds: 4));
        expect(radio.scans, 2);
        expect(radio.advertised, isEmpty);
        expect(radio.acquired, hasLength(2));
      });
    }

    pairing('two restored members use the scoped role for the initial rendezvous only', (tester) async {
      onStart = {
        'scope': 'test', 'member': true, 'members': 2,
        'hint': 'aaaaaaaaaaaaaaaa', 'pairOwner': false,
      };
      await outing.start(SharedOutingStart.resume, 0);
      await tester.pump(Duration.zero);
      expect(radio.scans, 1);
      expect(radio.advertised, isEmpty);
      await tester.pump(const Duration(seconds: 16));
      await tester.pump(const Duration(seconds: 4));
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
      expect(outing.room, isNull);
    });

    pairing('one BUSY retry keeps the known role, hint and private admission', (tester) async {
      onApprove = trio(true);
      await loseVerifiedPair(tester);
      radio.blockCleanup = false;
      radio.busyCreates = 2;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      expect(radio.advertised, ['aaaaaaaaaaaaaaaa', 'aaaaaaaaaaaaaaaa']);
      expect(radio.acquired, hasLength(3));
      expect(radio.released, radio.acquired);
      expect(outing.room, isNull);
      expect(outing.inviting, isFalse);
    });

    for (final members in [4, 20]) {
      pairing('B2 $members tickets without a live role keep ordinary backoff', (tester) async {
        onStart = {
          'scope': 'test', 'member': true, 'members': members,
          'hint': 'aaaaaaaaaaaaaaaa',
        };
        radio.busyCreates = 2;
        await outing.start(SharedOutingStart.resume, 0);
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        await tester.pump(const Duration(seconds: 1));
        expect(radio.acquired, hasLength(1));
        expect(radio.released, radio.acquired);
        expect(radio.advertised, ['aaaaaaaaaaaaaaaa']);
        expect(outing.room, isNull);
        expect(outing.canRetryRelease, isFalse);
      });

      pairing('B2 $members tickets, verified successor gets just one BUSY retry', (tester) async {
        onApprove = {...trio(true), 'members': members};
        final old = await loseVerifiedPair(tester);
        radio.blockCleanup = false;
        radio.busyCreates = 3;
        await tester.pump(const Duration(seconds: 4));
        await tester.pump(Duration.zero);
        await tester.pump(Duration.zero);
        expect(radio.stopRequests.take(2), [old, old]);
        expect(radio.advertised, ['aaaaaaaaaaaaaaaa', 'aaaaaaaaaaaaaaaa']);
        expect(radio.acquired, hasLength(3));
        expect(radio.released, radio.acquired);
        expect(outing.inviting, isFalse);
        await tester.pump(const Duration(seconds: 7));
        await tester.pump(Duration.zero);
        expect(radio.acquired, hasLength(4));
        expect(radio.released, radio.acquired);
      });
    }

    pairing('preflight failure is actionable and local, next invitation works', (tester) async {
      radio.preflightError = 'WIFI_DISABLED';
      await outing.start(SharedOutingStart.join, 0, room: '31');
      await tester.pump(Duration.zero);
      expect(outing.status, contains('Attiva il Wi-Fi'));
      expect(outing.lastFailure, isNot(contains('not-for-export')));
      expect(radio.scans, 0);
      radio.preflightError = null;
      await outing.retryJoin('31');
      await tester.pump(Duration.zero);
      expect(radio.scans, 1);
      await outing.stop();
    });
  });

  for (final stop in [false, true]) {
    test('simultaneous known clients wait for authentication, Stop=$stop', () async {
      const channel = MethodChannel('shared-simultaneous');
      const limit = Duration(seconds: 3);
      final radio = _Radio()..hostAddress = '127.0.0.1';
      final controller = SharedOutingController(
        channel: channel,
        platform: radio,
        retry: _HostFirst(),
        runtimePulse: () async {},
      );
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final opened = <int>[];
      final first = Completer<void>(), second = Completer<void>(), verify = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        final slot = call.arguments['slot'] as int?;
        if (call.method == 'open') opened.add(slot!);
        if (call.method == 'receive') {
          if (slot == 0) {
            first.complete();
            await verify.future;
          } else {
            second.complete();
          }
        }
        return {
          'scope': 'test', 'member': true, 'members': 3,
          'hint': 'aaaaaaaaaaaaaaaa',
          'connected': verify.isCompleted,
          'verifiedSlots': [if (verify.isCompleted) 0],
          'peers': [if (verify.isCompleted) 'p0'],
        };
      });
      final clients = <Socket>[];
      addTearDown(() async {
        if (!verify.isCompleted) verify.complete();
        for (final socket in clients) { socket.destroy(); }
        await controller.stop();
        controller.dispose();
        await radio.callbacks.close();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await controller.start(SharedOutingStart.resume, 1);
      final setup = Stopwatch()..start();
      for (var n = 0; n < 200 && controller.groupMs == null; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(controller.groupMs, isNotNull);
      // groupMs precedes the asynchronous listener bind. While active this
      // query is read-only and queued behind the whole group_formed handler.
      final remaining = const Duration(seconds: 2) - setup.elapsed;
      expect(remaining, greaterThan(Duration.zero));
      expect(await controller.confirmRadioReleased().timeout(remaining), isFalse);
      Future<Socket> connect() async {
        final s = await Socket.connect('127.0.0.1', 41072, timeout: limit);
        clients.add(s);
        s.writeln(base64Encode([1, ...List.filled(32, 0)]));
        await s.flush();
        return s;
      }
      await connect();
      await first.future.timeout(limit);
      final waiting = await connect();
      final excess = await connect();
      expect(await excess.isEmpty.timeout(limit), isTrue);
      expect(opened, [0]);
      expect(controller.connected, isFalse);
      final stopping = stop ? controller.stop() : null;
      verify.complete();
      if (stop) {
        await stopping!.timeout(limit);
        expect(await waiting.isEmpty.timeout(limit), isTrue);
        expect(opened, [0]);
        expect(radio.released, radio.acquired);
      } else {
        await second.future.timeout(limit);
        expect(opened, [0, 1]);
        expect(controller.connected, isTrue);
      }
    });
  }

  for (final members in [2, 3, 4]) {
    test('$members members, two active sockets survive excess clients and reuse a freed slot', () async {
      const channel = MethodChannel('shared-loopback');
      final radio = _Radio()..hostAddress = '127.0.0.1';
      final active = <int>{};
      final admissions = <bool>[];
      final forwarding = Completer<void>();
      Completer<void>? releaseForward;
      final controller = SharedOutingController(channel: channel, platform: radio, runtimePulse: () async {});
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final slot = call.arguments['slot'] as int?;
        if (call.method == 'open') admissions.add(call.arguments['admission'] as bool);
        if (call.method == 'receive') active.add(slot!);
        if (call.method == 'drop') active.remove(slot);
        if (call.method == 'closeLink') active.clear();
        final relay = call.method == 'receive' && slot == 1 && releaseForward != null;
        if (relay) {
          forwarding.complete();
          await releaseForward.future;
        }
        return {
          'scope': 'test', 'member': true, 'members': max(members, active.length + 1), 'invite': true,
          'hint': 'aaaaaaaaaaaaaaaa',
          'connected': active.isNotEmpty, 'verifiedSlots': active.toList(),
          'peers': [for (final i in active) 'peer$i'],
          'directs': [for (final i in active) {'author': 'peer$i', 'id': 42, 'ageMs': 50}],
          if (call.method == 'receive') ...{
            'slots': [if (relay) 0, slot],
            'frames': [if (relay) Uint8List(1), Uint8List.fromList([slot!])],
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
        if (members == 2 && clients.length == 1) {
          await until(() => !controller.inviting && radio.retiredInvites.isNotEmpty);
          await controller.invite();
          await controller.invite();
          expect(radio.extraInvites.single,
              (radio.acquired.single, 'aaaaaaaaaaaaaaaa', 'inv-${controller.room}'));
          expect(controller.connected && controller.inviting, isTrue);
          expect(radio.released, isEmpty);
          expect(controller.present, 1);
        }
        if (clients.length == 2) {
          if (members == 2) {
            await until(() => radio.retiredInvites.length == 2);
            expect(controller.room, isNull);
            expect(radio.retiredInvites, ['aaaaaaaaaaaaaaaa', 'aaaaaaaaaaaaaaaa']);
          }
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
      expect(admissions, [true, members == 2, false]);
      if (members == 3) {
        // Hold a reply from slot 1 until the destination has received FIN.
        // The sender must still receive its own frame in the same batch.
        const limit = Duration(seconds: 3);
        await clients.last.close();
        await until(() => controller.present == 1);
        final leaving = await Socket.connect('127.0.0.1', 41072);
        final lines = StreamIterator(
          utf8.decoder.bind(leaving).transform(const LineSplitter()),
        );
        try {
          leaving.writeln(commit);
          await leaving.flush();
          expect(await lines.moveNext().timeout(limit), isTrue);
          expect(base64Decode(lines.current), [0]);
          releaseForward = Completer<void>();
          replies[1] = Completer<String>();
          await clients[1].sendJsonLine('Ag==');
          await forwarding.future.timeout(limit);
          await leaving.close();
          expect(await lines.moveNext().timeout(limit), isFalse);
        } finally {
          releaseForward?.complete();
          leaving.destroy();
        }
        expect(base64Decode(await replies[1].future.timeout(limit)), [1]);
        await until(() => controller.present == 1);
        expect(controller.directs.keys, ['peer1']);
        expect(radio.released, isEmpty);
      }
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

  testWidgets('P9 traces a completed empty scan before Stop without a dial', (tester) async {
    const channel = MethodChannel('p9-offline-scan');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => <String, Object?>{});
    const permissions = MethodChannel('convoy_mesh/wifi_direct_lab');
    messenger.setMockMethodCallHandler(permissions, (call) async {
      expect(call.method, 'requestRequiredPermission');
      return {
        'sdkInt': 35, 'requiredRuntimePermissionGranted': true,
        'wifiDirectFeatureSupported': true, 'wifiP2pServiceAvailable': true,
        'wifiEnabled': true, 'p2pStateEnabled': false,
        'locationServiceEnabled': true, 'nearbyWifiPermissionGranted': true,
        'model': 'do-not-collect', 'manufacturer': 'do-not-collect',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync();
      final beta = BetaDiagnostics(
        p9Only: true, validatedInternet: () async => false,
        send: (_, _) async => throw StateError('offline'),
      );
      final manual = DiagnosticRecorder.forTest();
      final radio = _Radio();
      final outing = SharedOutingController(
        channel: channel, platform: radio, socket: _Socket(),
        runtimePulse: () async {}, diagnostics: P9Diagnostics(beta, manual),
      );
      try {
        await beta.initialize(directory: dir);
        expect(beta.enable('bench', upload: true, p9Counters: true,
            p9Eu: true, radioAlias: 'Test West'), isTrue);
        outing.beginDiagnostics();
        expect(await outing.requestPermission(), isTrue);
        await outing.start(SharedOutingStart.join, 0, room: '31');
        for (var n = 0; radio.scans == 0 && n < 100; n++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(radio.observeSharedRadio, isTrue);
        final id = radio.acquired.single;
        radio.callbacks.add({
          'type': 'p9_observation', 'session_id': id,
          'stage': 'requestPeers', 'outcome': 'received',
          'native_ms': 100, 'duration_ms': 4, 'call': 3, 'value': 0,
        });
        radio.callbacks.add({'type': 'peers_updated', 'session_id': id, 'peers': []});
        await Future<void>.delayed(Duration.zero);
        await outing.stop();
        expect(radio.dialed, isEmpty);
        expect(radio.released, [id]);
        await beta.flush();
        final export = await beta.exportJsonl();
        expect(export, isNot(contains('inv-31')));
        expect(export, isNot(contains(id)));
        final props = LineSplitter.split(export).map(jsonDecode)
            .singleWhere((r) => r['event'] == 'cm_diag_p9_window')['properties'];
        expect(props['tester_alias'], 'Test West');
        expect(props['dial'], isNull);
        expect(export, isNot(contains('do-not-collect')));
        final rows = props['radio_trace_v2'] as List;
        expect(rows.singleWhere((r) => r[3] == 'androidApi')[5], 35);
        expect(rows.singleWhere((r) => r[3] == 'environment' && r[4] == 'received')[5], 159);
        expect(rows.map((r) => '${r[2]}/${r[3]}/${r[4]}'), containsAllInOrder([
          '1/attempt/client', '1/discovery/ready', '1/requestPeers/received',
          '1/peers/noMatch', '1/release/call', '1/cleanup/received', '1/stop/received',
        ]));
      } finally {
        await outing.stop();
        outing.dispose();
        await radio.callbacks.close();
        await beta.revoke();
        beta.dispose();
        manual.dispose();
        dir.deleteSync(recursive: true);
      }
    });
    messenger.setMockMethodCallHandler(channel, null);
  });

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
      final trio = {
        ...host,
        'members': 3,
        'hint': 'aaaaaaaaaaaaaaaa',
        'connected': true,
        'peers': ['aaaa1111', 'aaaa2222'],
        'names': {'aaaa1111': 'PrivateName'},
        'directs': [
          {'author': 'aaaa1111', 'ageMs': 18000},
          {'author': 'aaaa2222', 'ageMs': 10},
        ],
      };
      var fail = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'open') {
          if (fail) throw PlatformException(code: 'not-for-export');
          return {...host, 'sas': '471239'};
        }
        if (call.method == 'approve' || call.method == 'pulse') return trio;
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
      await tester.pump(const Duration(seconds: 15));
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
      expect(rows, hasLength(3));
      expect(rows.first['admissionAttempt'], 2);
      expect(rows.first['localConfirmMs'], isNonNegative);
      expect(rows.first['postConfirmMs'], isNonNegative);
      expect(rows.first['peersNow'], 2);
      expect(rows.first['freshNow'], 1);
      expect(rows.first['directNow'], 2);
      expect(rows.first['firstDirectMs'], 0);
      expect(rows.first['trioUp'], 1);
      expect(rows.first['relayUp'], 1);
      expect(rows[1]['trioUp'], isNull);
      expect(rows[1]['peersNow'], 0);
      expect(rows[1]['freshNow'], 0);
      expect(rows[1]['directNow'], 0);
      expect(rows[1]['stop'], 1);
      for (final key in [
        'rejected',
        'sasShown',
        'confirmed',
        'admitted',
      ]) {
        expect(rows.first[key], 1, reason: key);
      }
      expect(rows.last['stop'], 1);
      expect(rows.last.containsKey('admitted'), false);
      for (final row in rows) {
        expect((row as Map).keys, everyElement(isIn(P9Metric.values.map((m) => m.name))));
      }
      expect(
        jsonEncode(rows),
        isNot(matches('471239|synthetic|not-for-export|inv-|PrivateName|aaaa1111')),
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

  // The client processes the new signed roster before the inner link to
  // its new peer is authenticated. Model that one transition in isolation.
  for (final (before, age, due) in [(2, 310000, 300000), (3, 190000, 180000)]) {
    testWidgets('roster growth from $before starts one bounded search lease', (
      tester,
    ) async {
      const channel = MethodChannel('shared-outing-roster-lease');
      const hint = '0011223344556677';
      final radio = _Radio();
      final socket = _Socket();
      var elapsed = 0, members = before;
      final controller = SharedOutingController(
        channel: channel,
        platform: radio,
        socket: socket,
        retry: _ListenFirst(),
        elapsedMillis: () => elapsed,
        runtimePulse: () async {},
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        return {
          'scope': 'synthetic',
          'member': true,
          'members': members,
          'hint': hint,
          // Further policy revisions are not further admissions.
          'authorityRevision': elapsed,
          if (['open', 'pulse', 'receive'].contains(call.method)) ...{
            'connected': true,
            'peer': 'peer-B',
            'peers': ['peer-B', if (members == 4 && elapsed > age) 'peer-C'],
            'verifiedSlots': [0],
            'idle': true,
          },
        };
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
      expect(controller.present, 1);
      Future<void> tick(int now) async {
        elapsed = now;
        await socket.peerLine!('AQ==');
        await tester.pump(const Duration(seconds: 5));
      }

      members++;
      await tick(age);
      expect(controller.rotations, 0);
      expect(controller.present, 1);
      await tick(age + due - 1);
      expect(controller.present, before - 1);
      expect(radio.released, isEmpty);
      await tick(age + due);
      expect(controller.rotations, 1);
      expect(radio.released, [original]);
      await controller.stop();
      controller.dispose();
      await radio.callbacks.close();
    });
  }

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

  for (final host in [false, true]) {
    testWidgets('trio lease expires on just one side (owner=$host)', (
      tester,
    ) async {
      const channel = MethodChannel('shared-outing-asymmetric-lease');
      const hint = '0011223344556677';
      const member = {
        'scope': 'synthetic',
        'member': true,
        'members': 3,
        'hint': hint,
      };
      final retry = _ConflictingRetry(host);
      final radio = _Radio();
      final socket = _Socket();
      var elapsed = 0;
      final controller = SharedOutingController(
        channel: channel,
        platform: radio,
        socket: socket,
        retry: retry,
        elapsedMillis: () => elapsed,
        runtimePulse: () async {},
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (['open', 'pulse', 'receive'].contains(call.method)) {
          return {
            ...member,
            'connected': true,
            'peer': 'peer-B',
            'peers': ['peer-B'],
            'verifiedSlots': [0],
            'idle': true,
          };
        }
        return member;
      });
      await controller.start(SharedOutingStart.resume, 0);
      await tester.pump(const Duration(milliseconds: 1));
      final original = radio.acquired.single;
      if (!host) {
        radio.callbacks.add({
          'type': 'peers_updated',
          'session_id': original,
          'peers': [
            {'peer_id': 'peer-02', 'group_hint': hint},
          ],
        });
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(controller.connected, isTrue);
      expect(controller.present, 1);
      // The peer is still within its own lease. It sees a lost socket
      // and retries in its current role. Do not select the same role.
      for (var tick = 1; tick <= 60; tick++) {
        elapsed = tick * 5000;
        await socket.peerLine!('AQ==');
        await tester.pump(const Duration(seconds: 5));
      }
      expect(controller.rotations, 1);
      expect(radio.released, [original]);
      await tester.pump(const Duration(seconds: 4));
      expect(radio.acquired, hasLength(2));
      expect(radio.scans, host ? 0 : 2);
      expect(radio.advertised, host ? [hint, hint] : isEmpty);
      expect(retry.rolls, 1);
      await controller.stop();
      expect(radio.released, radio.acquired);
      controller.dispose();
    });
  }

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
