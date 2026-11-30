import 'dart:async';
import 'dart:io';

import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_pairing.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'wifi_direct_offline_lab_test.dart'
    show FakeWifiDirectPlatformBridge, PairedInMemorySocketTransport;

class _BackgroundBridge extends FakeWifiDirectPlatformBridge
    implements WifiDirectBackgroundBridge {
  @override
  Future<bool> startBackgroundLab(String id) async {
    sessionId = id;
    return true;
  }
}

class _GroupBridge extends _BackgroundBridge implements WifiDirectGroupBridge {
  _GroupBridge(this.identity, {this.keyReady});
  final int identity;
  final Future<void>? keyReady;
  String? announcedRoom;
  int agreements = 0;

  @override
  Future<void> discoverGroupPeers({
    required String sessionId,
    String? declaredName,
    String? hostCode,
  }) async {
    announcedRoom = hostCode;
    await discoverPeers(sessionId: sessionId, declaredName: declaredName);
  }

  @override
  Future<Uint8List> createInviteKey(String sessionId, String attempt) async {
    await keyReady;
    return Uint8List.fromList(List.filled(92, identity));
  }

  @override
  Future<Uint8List> deriveInviteKey(
    String sessionId,
    String attempt,
    Uint8List remoteKey,
  ) async {
    agreements++;
    const codec = StandardMethodCodec();
    final secret = Uint8List.fromList(
      List.filled(32, identity + remoteKey.first),
    );
    final reply = codec.encodeSuccessEnvelope(secret).asUnmodifiableView();
    return codec.decodeEnvelope(reply) as Uint8List;
  }
}

Future<void> _until(bool Function() ready, String description) async {
  final clock = Stopwatch()..start();
  while (!ready() && clock.elapsed < const Duration(seconds: 16)) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  expect(ready(), isTrue, reason: description);
}

void main() {
  test(
    'LAB proof rejects wrong codes, reflection, replay and modified data',
    () {
      final code = WifiDirectLabPairing.newCode();
      WifiDirectLabPairing owner() =>
          WifiDirectLabPairing(code, owner: true, localNode: 'node-00000001');
      WifiDirectLabPairing client([String? other]) => WifiDirectLabPairing(
        other ?? code,
        owner: false,
        localNode: 'node-00000002',
      );
      final group = owner();
      final peer = client();
      final groupProof = group.receive(peer.hello).reply!;
      final peerProof = peer.receive(group.hello).reply!;
      expect(() => group.receive(groupProof), throwsFormatException);
      group.receive(peerProof);
      peer.receive(groupProof);

      final message = group.seal('synthetic probe');
      expect(() => peer.receive('${message}changed'), throwsFormatException);
      expect(peer.receive(message).payload, 'synthetic probe');
      expect(() => peer.receive(message), throwsFormatException);

      final nextGroup = owner();
      final nextPeer = client();
      final nextGroupProof = nextGroup.receive(nextPeer.hello).reply!;
      final nextPeerProof = nextPeer.receive(nextGroup.hello).reply!;
      expect(() => nextGroup.receive(peerProof), throwsFormatException);
      nextGroup.receive(nextPeerProof);
      nextPeer.receive(nextGroupProof);
      expect(() => nextPeer.receive(message), throwsFormatException);

      final stranger = client(WifiDirectLabPairing.newCode());
      final anotherGroup = owner();
      anotherGroup.receive(stranger.hello);
      final strangerProof = stranger.receive(anotherGroup.hello).reply!;
      expect(() => anotherGroup.receive(strangerProof), throwsFormatException);
      expect(() => anotherGroup.seal('synthetic probe'), throwsStateError);
    },
  );

  test('background TCP probes, same-peer radio recovery and Stop', () async {
    final a = _BackgroundBridge();
    final b = _BackgroundBridge();
    final tcpA = TcpWifiDirectSocketTransport();
    final tcpB = TcpWifiDirectSocketTransport();
    final owner = WifiDirectLabController(platform: a, socketTransport: tcpA);
    final client = WifiDirectLabController(platform: b, socketTransport: tcpB);
    addTearDown(() async {
      owner.dispose();
      client.dispose();
      await a.dispose();
      await b.dispose();
    });

    final code = WifiDirectLabPairing.newCode();
    expect(await owner.startBackgroundLab(code), isTrue);
    expect(await client.startBackgroundLab(code), isTrue);
    await owner.requestDiscovery();
    await client.requestDiscovery();

    void peers(_BackgroundBridge bridge, String alias) => bridge.emit({
      'type': 'peers_updated',
      'peers': [
        {'peer_id': alias, 'status': 'available'},
      ],
    });
    peers(a, 'peer-01');
    await _until(() => owner.peers.isNotEmpty, 'first Android discovery');
    expect(
      await owner.requestConnect(peerId: 'peer-01', userConsented: true),
      isTrue,
    );

    Future<void> formGroup() async {
      a.emit({
        'type': 'group_formed',
        'role': 'group_owner',
        'group_owner_host': '127.0.0.1',
        'port': 0,
      });
      await _until(() => tcpA.boundPort != null, 'owner listens on loopback');
      b.emit({
        'type': 'group_formed',
        'role': 'client',
        'group_owner_host': '127.0.0.1',
        'port': tcpA.boundPort,
      });
      await _until(
        () => owner.isSocketOpen && client.isSocketOpen,
        'peer proof accepted',
      );
    }

    await formGroup();
    await owner.onAppLifecycleStateChanged(AppLifecycleState.paused);
    await client.onAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(
      await owner.sendProbeBatch(
        userConsented: true,
        count: 5,
        interval: Duration.zero,
      ),
      5,
    );
    await _until(
      () => owner.acksConfirmedCount >= 5,
      'verified ACKs while hidden',
    );
    expect(owner.quality.label, 'Stabile');
    expect(owner.quality.ackPercentage, 100);

    a.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
    b.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
    await _until(
      () => a.discoverCalls >= 2 && b.discoverCalls >= 2,
      'recovery scans on both peers',
    );
    peers(a, 'peer-02');
    await _until(
      () => a.discoverCalls >= 3,
      'initiator searches again instead of choosing another alias',
    );
    expect(a.connectCalls, 1);
    expect(b.connectCalls, 0);
    peers(a, 'peer-01');
    await _until(
      () => a.connectCalls == 2,
      'initiator reuses the previously approved alias',
    );
    expect(a.lastConnectedPeerId, 'peer-01');
    expect(b.connectCalls, 0);
    await formGroup();
    expect(await client.sendSingleProbe(userConsented: true), isTrue);
    await _until(
      () => client.acksConfirmedCount > 0,
      'application delivery after recovery',
    );
    expect(owner.quality.interruptions, 1);
    expect(owner.exportJsonl(), isNot(contains(code)));
    expect(owner.exportJsonl(), isNot(contains('L1A:')));

    final oldId = a.sessionId;
    a.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
    await _until(
      () => !owner.isGroupFormed,
      'second outage starts before Stop',
    );
    await owner.stopAll();
    b.emit({
      'type': 'p2p_disconnected',
      'reason': 'notification_stop',
      'session_ended': true,
    });
    await _until(
      () => !client.isBackgroundLab,
      'notification Stop ends the passive side',
    );
    final discoveryCount = a.discoverCalls;
    a.emit({
      'type': 'group_formed',
      'role': 'group_owner',
      'session_id': oldId,
    });
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(a.discoverCalls, discoveryCount);
    expect(owner.isSocketOpen, isFalse);
    expect(client.isSocketOpen, isFalse);
    expect(owner.isBackgroundLab, isFalse);
  }, timeout: const Timeout(Duration(seconds: 38)));
  for (final organizerOwnsGroup in [true, false]) {
    test(
      'group join, Wi-Fi toggle and authenticated leave (organizer is Android owner: $organizerOwnsGroup)',
      () async {
        final ready = Completer<void>();
        final hostBridge = _GroupBridge(5, keyReady: ready.future);
        final guestBridge = _GroupBridge(7);
        final tcpHost = TcpWifiDirectSocketTransport();
        final tcpGuest = TcpWifiDirectSocketTransport();
        final host = WifiDirectLabController(
          platform: hostBridge,
          socketTransport: tcpHost,
        );
        final guest = WifiDirectLabController(
          platform: guestBridge,
          socketTransport: tcpGuest,
        );
        addTearDown(() async {
          if (!ready.isCompleted) ready.complete();
          host.dispose();
          guest.dispose();
          await hostBridge.dispose();
          await guestBridge.dispose();
        });

        expect(await host.startGroup(organizer: true, room: '07'), isTrue);
        expect(await guest.startGroup(organizer: false, room: '07'), isTrue);
        expect(hostBridge.announcedRoom, '07');
        expect(guestBridge.announcedRoom, isNull);
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-01', 'status': 'available', 'group_hint': '07'},
            {'peer_id': 'peer-02', 'status': 'available', 'group_hint': '08'},
            {'peer_id': 'peer-03', 'status': 'available', 'group_hint': '07'},
          ],
        });
        await _until(
          () => guest.groupCandidates.length == 2,
          'both matching invites stay visible',
        );
        expect(
          await guest.requestConnect(peerId: 'peer-02', userConsented: true),
          isFalse,
        );
        expect(guestBridge.connectCalls, 0);
        expect(
          await guest.requestConnect(peerId: 'peer-01', userConsented: true),
          isTrue,
        );

        Future<void> formGroup() async {
          final (nativeOwner, client, server) = organizerOwnsGroup
              ? (hostBridge, guestBridge, tcpHost)
              : (guestBridge, hostBridge, tcpGuest);
          nativeOwner.emit({
            'type': 'group_formed',
            'role': 'group_owner',
            'group_owner_host': '127.0.0.1',
            'port': 0,
          });
          await _until(
            () => server.boundPort != null,
            'Android owner is listening',
          );
          client.emit({
            'type': 'group_formed',
            'role': 'client',
            'group_owner_host': '127.0.0.1',
            'port': server.boundPort,
          });
        }

        await formGroup();
        await _until(
          () => tcpHost.isSocketOpen && tcpGuest.isSocketOpen,
          'tentative TCP is open before Android returns the organizer key',
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(host.inviteVerification, isNull);
        expect(guest.inviteVerification, isNull);
        ready.complete();
        await _until(
          () =>
              host.inviteVerification != null &&
              guest.inviteVerification != null,
          'both devices can compare the invite',
        );
        expect(host.inviteVerification, guest.inviteVerification);
        final verification = host.inviteVerification!;
        guest.approveGroupPeer();
        expect(host.hasTrustedPeer, isFalse);
        expect(await guest.sendSingleProbe(userConsented: true), isFalse);
        host.approveGroupPeer();
        await _until(
          () => host.isSocketOpen && guest.isSocketOpen,
          'both approvals unlock the protocol',
        );
        expect(await guest.sendSingleProbe(userConsented: true), isTrue);
        await _until(
          () => guest.acksConfirmedCount == 1,
          'first authenticated probe is acknowledged',
        );
        expect(host.exportJsonl(), isNot(contains(verification)));
        expect(host.exportJsonl(), isNot(contains('group_hint')));

        await host.onAppLifecycleStateChanged(AppLifecycleState.paused);
        await guest.onAppLifecycleStateChanged(AppLifecycleState.paused);
        guestBridge.environment = guestBridge.environment.copyWith(
          wifiEnabled: false,
          p2pStateEnabled: false,
        );
        guestBridge.emit({
          'type': 'p2p_state_changed',
          'enabled': false,
          'wifi_enabled': false,
        });
        guestBridge.emit({
          'type': 'p2p_disconnected',
          'reason': 'p2p_channel_disconnected',
        });
        if (!organizerOwnsGroup) {
          hostBridge.emit({
            'type': 'p2p_disconnected',
            'reason': 'p2p_group_lost',
          });
        }
        await _until(
          () => guest.backgroundStatus == 'Scollegato · in attesa del Wi-Fi',
          'Wi-Fi off keeps the authorized guest waiting',
        );
        expect(guest.hasTrustedPeer, isTrue);
        expect(guestBridge.stopCalls, 0);
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(guestBridge.discoverCalls, 1);
        guestBridge.environment = guestBridge.environment.copyWith(
          wifiEnabled: true,
          p2pStateEnabled: true,
        );
        // In the other role, simulate Android missing the enable callback and
        // let the periodic environment snapshot notice the restored radio.
        if (organizerOwnsGroup) {
          guestBridge.emit({
            'type': 'p2p_state_changed',
            'enabled': true,
            'wifi_enabled': true,
          });
        }
        await _until(
          () => guestBridge.discoverCalls >= 2,
          'automatic discovery after Wi-Fi on',
        );
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-02', 'status': 'available'},
          ],
        });
        await _until(
          () => guestBridge.discoverCalls >= 3,
          'a different alias is never selected',
        );
        expect(guestBridge.connectCalls, 1);
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-01', 'status': 'available'},
          ],
        });
        await _until(
          () => guestBridge.connectCalls == 2,
          'previously authorized peer is reused',
        );
        expect(hostBridge.connectCalls, 0);
        await formGroup();
        await _until(
          () => host.isSocketOpen && guest.isSocketOpen,
          'same peer is authenticated again',
        );
        expect(hostBridge.agreements, 1);
        expect(guestBridge.agreements, 1);
        final priorAcks = host.acksConfirmedCount;
        expect(await host.sendSingleProbe(userConsented: true), isTrue);
        await _until(
          () => host.acksConfirmedCount > priorAcks,
          'probe acknowledged in the other direction',
        );

        await host.stopAll();
        await _until(
          () => guest.logs.any((entry) => entry.data['source'] == 'peer_stop'),
          'verified leave stops the other participant',
        );
        expect(guest.isBackgroundLab, isFalse);
        expect(guest.peerLeftGroup, isTrue);
      },
    );
  }

  test(
    'a premature invite frame closes the group without exporting its contents',
    () async {
      final bridge = _GroupBridge(5);
      final tcp = TcpWifiDirectSocketTransport();
      final controller = WifiDirectLabController(
        platform: bridge,
        socketTransport: tcp,
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.dispose();
      });
      expect(await controller.startGroup(organizer: true, room: '07'), isTrue);
      bridge.emit({
        'type': 'group_formed',
        'role': 'group_owner',
        'group_owner_host': '127.0.0.1',
        'port': 0,
      });
      await _until(() => tcp.boundPort != null, 'Android owner is listening');
      final unapproved = await Socket.connect('127.0.0.1', tcp.boundPort!);
      addTearDown(unapproved.destroy);
      unapproved.listen((_) {});
      unapproved.write('G1R:unapproved_fixture_payload\n');
      await _until(
        () => controller.logs.any(
          (entry) => entry.data['reason'] == 'group_invite_frame_order',
        ),
        'out-of-order frame is explicitly rejected',
      );
      expect(controller.isBackgroundLab, isFalse);
      expect(controller.hasTrustedPeer, isFalse);
      expect(controller.probesSentCount, 0);
      expect(
        controller.exportJsonl(),
        isNot(contains('unapproved_fixture_payload')),
      );
    },
  );

  testWidgets('long outage keeps a bounded cadence and Stop cancels it', (
    tester,
  ) async {
    final hostBridge = _GroupBridge(5);
    final guestBridge = _GroupBridge(7);
    final (hostSocket, guestSocket) =
        PairedInMemorySocketTransport.createPair();
    hostSocket.deferWrites = true;
    guestSocket.deferWrites = true;
    final host = WifiDirectLabController(
      platform: hostBridge,
      socketTransport: hostSocket,
    );
    final guest = WifiDirectLabController(
      platform: guestBridge,
      socketTransport: guestSocket,
    );
    try {
      expect(await host.startGroup(organizer: true, room: '07'), isTrue);
      expect(await guest.startGroup(organizer: false, room: '07'), isTrue);
      hostBridge.emit({
        'type': 'group_formed',
        'role': 'group_owner',
        'group_owner_host': '127.0.0.1',
      });
      guestBridge.emit({
        'type': 'group_formed',
        'role': 'client',
        'group_owner_host': '127.0.0.1',
      });
      await tester.pump();
      expect(host.inviteVerification, isNotNull);
      expect(host.inviteVerification, guest.inviteVerification);
      host.approveGroupPeer();
      guest.approveGroupPeer();
      await tester.pump();
      expect(host.hasTrustedPeer, isTrue);
      expect(guest.hasTrustedPeer, isTrue);
      for (final bridge in [hostBridge, guestBridge]) {
        bridge.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
      }
      await tester.pump();

      Iterable<Object?> delays() => host.logs
          .where(
            (event) => event.data['state'] == 'background_recovery_scheduled',
          )
          .map((event) => event.data['delay_seconds']);
      const initial = [2, 4, 8, 16, 30, 30];
      for (final seconds in initial) {
        await tester.pump(Duration(seconds: seconds));
      }
      expect(delays(), [...initial, 60]);
      final scans = hostBridge.discoverCalls;
      await tester.pump(const Duration(seconds: 59));
      expect(hostBridge.discoverCalls, scans);
      await tester.pump(const Duration(seconds: 1));
      expect(hostBridge.discoverCalls, scans + 1);
      expect(hostBridge.announcedRoom, isNull);
      expect(host.hasTrustedPeer, isTrue);
      expect(hostBridge.connectCalls, 0);

      hostBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': false,
        'wifi_enabled': false,
      });
      await tester.pump();
      expect(host.hasTrustedPeer, isTrue);
      await host.stopAll();
      hostBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': true,
        'wifi_enabled': true,
      });
      await guest.stopAll();
      await tester.pump(const Duration(seconds: 60));
      expect(hostBridge.discoverCalls, scans + 1);
      expect(host.isBackgroundLab, isFalse);
    } finally {
      host.dispose();
      guest.dispose();
      await hostBridge.dispose();
      await guestBridge.dispose();
    }
  });
}
