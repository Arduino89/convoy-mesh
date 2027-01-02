import 'dart:async';
import 'dart:convert';

import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/ledger/synthetic_replica.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_pairing.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_synthetic_ledger.dart';
import 'package:flutter_test/flutter_test.dart';

const experiment = 'aabb1122000011112222333344445555';
const pairCode = '11112222333344445555666677778888';
const a = LabLedgerSlot.a,
    b = LabLedgerSlot.b,
    c = LabLedgerSlot.c,
    d = LabLedgerSlot.d;
int zero() => 0;

WifiDirectSyntheticLedger lab(
  LabLedgerSlot slot, {
  int Function() now = zero,
  int lease = 1800000,
}) => WifiDirectSyntheticLedger.start(
  optedIn: true,
  slot: slot,
  code: experiment,
  nowMs: now,
  leaseMs: lease,
)!;

(WifiDirectLabPairing, WifiDirectLabPairing) verified() {
  final left = WifiDirectLabPairing(
    pairCode,
    owner: true,
    localNode: 'node-00000001',
  );
  final right = WifiDirectLabPairing(
    pairCode,
    owner: false,
    localNode: 'node-00000002',
  );
  final leftReply = left.receive(right.hello).reply!;
  final rightReply = right.receive(left.hello).reply!;
  left.receive(rightReply);
  right.receive(leftReply);
  return (left, right);
}

final class FixtureLink {
  FixtureLink(WifiDirectSyntheticLedger left, WifiDirectSyntheticLedger right)
    : pairing = verified() {
    $left = left.attach(
      expectedPeer: right.slot,
      pairing: pairing.$1,
      peerP3OptInConfirmed: true,
    )!;
    $right = right.attach(
      expectedPeer: left.slot,
      pairing: pairing.$2,
      peerP3OptInConfirmed: true,
    )!;
  }

  final (WifiDirectLabPairing, WifiDirectLabPairing) pairing;
  late final WifiDirectLedgerEncounter $left, $right;
  int lines = 0;
  int longest = 0;

  void track(String line) {
    lines++;
    if (line.length > longest) longest = line.length;
    expect(line.length, lessThanOrEqualTo(WifiDirectLedgerEncounter.wireLimit));
  }

  void pump() {
    for (var turn = 0; turn < 2000; turn++) {
      final one = $left.nextLine();
      if (one != null) {
        track(one);
        expect($right.receiveLine(one), isTrue);
      }
      final two = $right.nextLine();
      if (two != null) {
        track(two);
        expect($left.receiveLine(two), isTrue);
      }
      if (one == null && two == null) return;
    }
    fail('Synthetic exchange did not quiesce');
  }

  void round() {
    expect($left.announceNextAuthor(), isTrue);
    expect($right.announceNextAuthor(), isTrue);
    pump();
  }

  void sync() {
    pump();
    expect($left.ready && $right.ready, isTrue);
    for (final _ in LabLedgerSlot.values) {
      round();
    }
  }

  void disconnect() {
    $left.disconnect();
    $right.disconnect();
  }
}

Set<LedgerPoint> values(WifiDirectSyntheticLedger node) =>
    node.syntheticHistory.toSet();

void main() {
  test(
    'independent verified links move A/B/C/D history without the old owner',
    () {
      final alice = lab(a), bob = lab(b), carol = lab(c), dan = lab(d);
      for (final node in [alice, bob, carol]) {
        expect(node.append(), ReplicaInsert.inserted);
      }
      (FixtureLink(alice, bob)..sync()).disconnect();
      (FixtureLink(alice, carol)..sync()).disconnect();
      (FixtureLink(bob, carol)..sync()).disconnect();
      final baseline = values(alice);
      expect(baseline, hasLength(3));
      expect(values(bob), baseline);
      expect(values(carol), baseline);

      bob.append(breakBefore: true);
      for (var i = 0; i < 12; i++) {
        carol.append();
      }
      final bc = FixtureLink(carol, bob)..sync();
      expect(
        bc.longest,
        greaterThan(400),
      ); // At least one real fragmented frame.
      expect(values(bob), values(carol));
      expect(values(alice), baseline);
      expect(
        bob.syntheticHistory
            .where((p) => p.originId == 'synth-b')
            .map((p) => (p.key.pointId, p.segmentId)),
        [(1, 0), (3, 1)],
      );
      bc.disconnect();
      (FixtureLink(bob, alice)..sync()).disconnect();
      (FixtureLink(carol, alice)..sync()).disconnect();
      dan.append();
      (FixtureLink(dan, carol)..sync()).disconnect();
      (FixtureLink(carol, bob)..sync()).disconnect();
      (FixtureLink(bob, alice)..sync()).disconnect();
      expect(values(alice), hasLength(17));
      for (final node in [bob, carol, dan]) {
        expect(values(node), values(alice));
        expect(
          node.syntheticHistory.every(
            (p) => p.latE7 == 0 && p.lonE7 == 0 && p.accuracyDm == 0,
          ),
          isTrue,
        );
      }
    },
  );

  test(
    'previous fragments cannot reopen an encounter or restore stopped data',
    () {
      var now = 0;
      final alice = lab(a, now: () => now, lease: 60000);
      final bob = lab(b, now: () => now, lease: 60000);
      for (var i = 0; i < 17; i++) {
        alice.append();
      }
      final first = FixtureLink(alice, bob)..pump();
      expect(first.$right.announceNextAuthor(), isTrue);
      expect(first.$left.receiveLine(first.$right.nextLine()!), isTrue);
      final partial = first.$left.nextLine()!;
      expect(partial.length, greaterThan(400));
      expect(first.$right.receiveLine(partial), isTrue);
      expect(bob.syntheticHistory, isEmpty);
      final late = first.$left.nextLine()!;
      now += 10000;
      expect(first.$right.nextLine(), isNull);
      expect(first.$right.active, isFalse);
      first.$left.disconnect();
      expect(first.$right.receiveLine(late), isFalse);
      expect(
        bob.attach(
          expectedPeer: a,
          pairing: first.pairing.$2,
          peerP3OptInConfirmed: true,
        ),
        isNull,
      );

      final next = FixtureLink(alice, bob)..sync();
      expect(values(bob), values(alice));
      expect(next.$right.receiveLine(late), isFalse);
      expect(next.$right.active, isFalse);
      expect(values(bob), hasLength(17));
      bob.stop();
      expect(bob.syntheticHistory, isEmpty);
      expect(bob.append(), ReplicaInsert.rejected);
      now = 60000;
      expect(alice.syntheticHistory, isEmpty);
      expect(alice.active, isFalse);
    },
  );

  test(
    'opt-in, compatible version, authorization and asymmetric revocation are enforced',
    () {
      expect(
        WifiDirectSyntheticLedger.start(slot: a, code: experiment, nowMs: zero),
        isNull,
      );
      final alice = lab(a), bob = lab(b), carol = lab(c);
      final unverified = WifiDirectLabPairing(
        pairCode,
        owner: true,
        localNode: 'node-00000001',
      );
      expect(
        alice.attach(
          expectedPeer: b,
          pairing: unverified,
          peerP3OptInConfirmed: true,
        ),
        isNull,
      );
      final verifiedPair = verified();
      expect(alice.attach(expectedPeer: b, pairing: verifiedPair.$1), isNull);
      final incompatible = FixtureLink(alice, bob);
      expect(
        incompatible.$right.receiveLine(
          incompatible.pairing.$1.seal('LABP3:2:BAD'),
        ),
        isFalse,
      );
      expect(incompatible.$right.active, isFalse);
      // The existing pairing remains verified. A P3 error is not a bilateral Stop.
      expect(incompatible.pairing.$2.verified, isTrue);
      incompatible.disconnect();

      alice.append();
      (FixtureLink(alice, carol)..sync()).disconnect();
      bob.revoke(a);
      expect(
        bob.attach(
          expectedPeer: a,
          pairing: verified().$1,
          peerP3OptInConfirmed: true,
        ),
        isNull,
      );
      carol.append();
      final scoped = FixtureLink(carol, bob)..sync();
      expect(bob.syntheticHistory.map((p) => p.originId), ['synth-c']);
      expect(scoped.$left.ready && scoped.$right.ready, isTrue);
      bob.revoke(c);
      expect(scoped.$right.ready, isFalse);
      expect(bob.syntheticHistory, isEmpty);
    },
  );

  test(
    'malformed fragments, decoder bounds, unauthorized fields and replay fail closed',
    () {
      final alice = lab(a), bob = lab(b);
      for (final malformed in [
        'LABP3:1:F:1:1:2:[]',
        'LABP3:1:F:1:0:17:[]',
        'LABP3:1:F:1:0:1:[[[[[[]]]]]]',
        'LABP3:1:F:1:0:1:["D",1,[["synth-unknown","synth-id",1],0,0,0]]',
        'LABP3:1:F:1:0:1:["D",1,[["synth-a","synth-id",1],0,0,0,123]]',
        'LABP3:1:F:1:0:1:["H",1,"synth-a",false,null,["synth-r",0,"bad","bad"]]',
        'LABP3:1:F:1:0:1:["W",1,["synth-a","synth-r",1],["synth-a","synth-r",1]]',
      ]) {
        final pair = FixtureLink(alice, bob)..pump();
        expect(
          pair.$right.receiveLine(pair.pairing.$1.seal(malformed)),
          isFalse,
          reason: malformed,
        );
        expect(pair.$right.active, isFalse);
        expect(bob.syntheticHistory, isEmpty);
        pair.disconnect();
      }
      final oversized = FixtureLink(alice, bob)..pump();
      expect(
        oversized.$right.receiveLine(
          oversized.pairing.$1.seal('LABP3:1:${'x' * 600}'),
        ),
        isFalse,
      );
      oversized.disconnect();
      final replay = FixtureLink(alice, bob)..pump();
      expect(replay.$left.announceNextAuthor(), isTrue);
      final line = replay.$left.nextLine()!;
      expect(replay.$right.receiveLine(line), isTrue);
      expect(replay.$right.receiveLine(line), isFalse);
      expect(replay.$right.ready, isFalse);
    },
  );

  test('a fresh encounter cannot replace the writer pinned to a synthetic slot', () {
    final alice = lab(a), bob = lab(b), impostor = lab(b);
    bob.append();
    final first = FixtureLink(alice, bob)..sync();
    expect(values(alice), values(bob));
    expect(alice.attach(
      expectedPeer: b, pairing: verified().$1, peerP3OptInConfirmed: true,
    ), isNull);
    first.disconnect();

    final conflicting = FixtureLink(alice, impostor);
    expect(conflicting.$left.receiveLine(conflicting.$right.nextLine()!), isFalse);
    expect(values(alice), values(bob));
    conflicting.disconnect();
    final returning = FixtureLink(alice, bob)..sync();
    expect(returning.$left.ready, isTrue);
  });

  test(
    'HMAC-protected P3 frames pass over the existing TCP line transport',
    () async {
      final alice = lab(a), bob = lab(b);
      for (var i = 0; i < 18; i++) {
        alice.append();
      }
      final pair = FixtureLink(alice, bob);
      final server = TcpWifiDirectSocketTransport(defaultBindHost: '127.0.0.1')
        ..pairedOnly = true;
      final client = TcpWifiDirectSocketTransport(clientMaxAttempts: 1)
        ..pairedOnly = true;
      addTearDown(() async {
        await client.close();
        await server.close();
      });
      final accepted = Completer<void>();
      final sentFromServer = StreamController<bool>();
      final sentFromClient = StreamController<bool>();
      // Listen before connecting to keep callbacks and delivered frames ordered.
      final rxServer = StreamIterator(sentFromServer.stream);
      final rxClient = StreamIterator(sentFromClient.stream);
      addTearDown(rxServer.cancel);
      addTearDown(rxClient.cancel);
      final errors = <String>[];
      void error(String code, String message) => errors.add(code);
      await server.startGroupOwnerServer(
        port: 0,
        onSocketOpen: (_) => accepted.complete(),
        onLineReceived: (line) {
          pair.track(line);
          sentFromClient.add(pair.$left.receiveLine(line));
        },
        onSocketDisconnected: (_) => pair.$left.disconnect(),
        onSocketError: error,
      );
      await client.connectAsClient(
        host: '127.0.0.1',
        port: server.boundPort!,
        onSocketOpen: (_) {},
        onLineReceived: (line) {
          pair.track(line);
          sentFromServer.add(pair.$right.receiveLine(line));
        },
        onSocketDisconnected: (_) => pair.$right.disconnect(),
        onSocketError: error,
      );
      await accepted.future.timeout(const Duration(seconds: 3));

      Future<bool> send(
        TcpWifiDirectSocketTransport socket,
        String? line,
        StreamIterator<bool> rx,
      ) async {
        if (line == null) return false;
        await socket.sendJsonLine(line);
        expect(await rx.moveNext().timeout(const Duration(seconds: 3)), isTrue);
        expect(rx.current, isTrue);
        return true;
      }

      Future<void> pumpTcp() async {
        for (var i = 0; i < 200; i++) {
          final outgoing = await send(server, pair.$left.nextLine(), rxServer);
          final incoming = await send(client, pair.$right.nextLine(), rxClient);
          if (!outgoing && !incoming) return;
        }
        fail('TCP exchange did not quiesce');
      }

      await pumpTcp();
      expect(pair.$right.announceNextAuthor(), isTrue);
      await pumpTcp();
      expect(errors, isEmpty);
      expect(pair.longest, greaterThan(400));
      expect(bob.syntheticHistory, alice.syntheticHistory);
    },
  );

  test(
    'codec preserves sparse IDs while rejecting an oversized logical message',
    () {
      const member = 'synth-a', other = 'synth-b';
      const group = 'synth-test';
      final a = SyntheticLedgerReplica(
        group: group,
        member: member,
        members: {member, other},
        nowMs: zero,
        leaseMs: 1000,
        pointsPerAuthor: 32,
      );
      final b = SyntheticLedgerReplica(
        group: group,
        member: other,
        members: {member, other},
        nowMs: zero,
        leaseMs: 1000,
        pointsPerAuthor: 32,
      );
      final tx = a.attach(
        SyntheticLedgerLink(group, member, other, {member, other}),
      )!;
      final rx = b.attach(
        SyntheticLedgerLink(group, other, member, {member, other}),
      )!;
      for (final id in [1, 1024, 0x7ffffffe]) {
        expect(
          a.append(
            LedgerPoint(
              key: LedgerPointKey(
                stream: const LedgerStreamId(
                  originId: member,
                  incarnationId: 'synth-0000111122223333',
                ),
                pointId: id,
              ),
              segmentId: 2,
              timeOffsetMs: 100,
              latE7: 0,
              lonE7: 0,
              accuracyDm: 0,
              state: 0,
            ),
          ),
          ReplicaInsert.inserted,
        );
      }
      final wire = SyntheticReplicaWire.encode(tx, tx.possession(member)!);
      final frame = SyntheticReplicaWire.decode(rx, wire) as ReplicaPossession;
      expect(frame.windows.expand((w) => w.page.presentPointIds), [
        1,
        1024,
        0x7ffffffe,
      ]);
      expect(
        () => SyntheticReplicaWire.decode(
          rx,
          'x' * (SyntheticReplicaWire.messageLimit + 1),
        ),
        throwsFormatException,
      );
      final damaged = jsonDecode(wire) as List<dynamic>;
      damaged.add(damaged.last);
      expect(
        () => SyntheticReplicaWire.decode(rx, jsonEncode(damaged)),
        throwsFormatException,
      );
    },
  );
  test(
    'an open P3 encounter offers appended records without another pairing',
    () {
      final alice = lab(a), bob = lab(b);
      final pair = FixtureLink(alice, bob)..sync();
      expect(bob.syntheticHistory, isEmpty);
      alice.append(breakBefore: true);
      for (final _ in LabLedgerSlot.values) {
        pair.round();
      }
      expect(bob.syntheticHistory, alice.syntheticHistory);
      expect(bob.syntheticHistory.single.key.pointId, 2);
      expect(pair.$left.ready && pair.$right.ready, isTrue);
      expect(pair.$left.nextLine(), isNull);
      expect(pair.$right.nextLine(), isNull);
    },
  );
}
