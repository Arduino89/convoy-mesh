import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:convoy_mesh/ledger/lab_history.dart';
import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/ledger/synthetic_replica.dart';
import 'package:flutter_test/flutter_test.dart';

const group = 'synth-group';
const aId = 'synth-A', bId = 'synth-B', cId = 'synth-C', dId = 'synth-D';
const members = {aId, bId, cId, dId};
int zero() => 0;

SyntheticLedgerReplica replica(
  String id, {
  int Function() now = zero,
  int capacity = 512,
  int lease = 1800000,
  Set<String> allowed = members,
}) => SyntheticLedgerReplica(
  group: group,
  member: id,
  members: allowed,
  nowMs: now,
  leaseMs: lease,
  pointsPerAuthor: capacity,
);

LedgerPoint point(
  String author,
  int id, {
  String incarnation = 'synth-run1',
  int segment = 0,
  int state = 0,
  int lat = 0,
}) => LedgerPoint(
  key: LedgerPointKey(
    stream: LedgerStreamId(originId: author, incarnationId: incarnation),
    pointId: id,
  ),
  segmentId: segment,
  timeOffsetMs: (id - 1) * 5000,
  latE7: lat,
  lonE7: 0,
  accuracyDm: 0,
  state: state,
);

(ReplicaContact, ReplicaContact) connect(
  SyntheticLedgerReplica left,
  SyntheticLedgerReplica right, {
  Set<String> authors = members,
}) {
  final link = SyntheticLedgerLink(group, left.member, right.member, authors);
  return (left.attach(link)!, right.attach(link)!);
}

void disconnect((ReplicaContact, ReplicaContact) pair) {
  pair.$1.close();
  pair.$2.close();
}

// Immediate delivery, one complete page per round.
int pull(ReplicaContact from, ReplicaContact to, {int limit = 10240}) {
  var inserted = 0;
  for (var i = 0; i < limit; i++) {
    final offer = from.nextOffer();
    if (offer == null) break;
    final want = to.receiveOffer(offer)!;
    final data = from.receiveWant(want)!;
    if (want.keys.isNotEmpty) {
      inserted += to
          .receiveData(data)!
          .where((r) => r == ReplicaInsert.inserted)
          .length;
    }
  }
  return inserted;
}

// Independent queued adapter with manual delivery and JSON sizing. The
// sizing representation is a fixture, not a radio codec.
class QueuedDirection {
  QueuedDirection(this.from, this.to);
  final ReplicaContact from;
  final ReplicaContact to;
  final queue = Queue<ReplicaFrame>();
  int controlBytes = 0, dataBytes = 0, useful = 0;
  int offers = 0;
  int? firstUsefulOffer;
  final progress = <int>[];

  List<Object> keyFields(LedgerPointKey k) => [
    k.stream.originId,
    k.stream.incarnationId,
    k.pointId,
  ];

  void send(ReplicaFrame frame) {
    final fields = switch (frame) {
      ReplicaOffer() => [
        'offer',
        frame.page,
        for (final e in frame.entries.entries)
          [...keyFields(e.key), e.value.toString()],
      ],
      ReplicaWant() => ['want', frame.page, ...frame.keys.map(keyFields)],
      ReplicaData() => [
        'data',
        frame.page,
        for (final p in frame.points)
          [...keyFields(p.key), p.segmentId, p.timeOffsetMs, p.state],
      ],
    };
    final bytes = utf8.encode(jsonEncode(fields)).length;
    if (frame is ReplicaData) {
      dataBytes += bytes;
    } else {
      controlBytes += bytes;
    }
    queue.add(frame);
  }

  bool offer() {
    final offer = from.nextOffer();
    if (offer == null) return false;
    offers++;
    expect(offer.entries.length, lessThanOrEqualTo(ReplicaContact.pageSize));
    send(offer);
    return true;
  }

  void step() {
    switch (queue.removeFirst()) {
      case final ReplicaOffer offer:
        final want = to.receiveOffer(offer);
        if (want != null) send(want);
      case final ReplicaWant want:
        final data = from.receiveWant(want);
        if (data != null && want.keys.isNotEmpty) send(data);
      case final ReplicaData data:
        final applied = to.receiveData(data);
        useful +=
            applied?.where((r) => r == ReplicaInsert.inserted).length ?? 0;
        if (useful > 0) firstUsefulOffer ??= offers;
        progress.add(useful);
    }
  }

  void drain() {
    while (offer()) {
      while (queue.isNotEmpty) {
        step();
      }
    }
  }
}

void encounter(
  SyntheticLedgerReplica left,
  SyntheticLedgerReplica right, {
  bool queued = false,
}) {
  final pair = connect(left, right);
  if (queued) {
    QueuedDirection(pair.$1, pair.$2).drain();
    QueuedDirection(pair.$2, pair.$1).drain();
  } else {
    pull(pair.$1, pair.$2);
    pull(pair.$2, pair.$1);
  }
  disconnect(pair);
}

void main() {
  for (final reversed in [false, true]) {
    test(
      'A/B/C and D converge after independent encounters, reverse=$reversed',
      () {
        final a = replica(aId),
            b = replica(bId),
            c = replica(cId),
            d = replica(dId);
        final a1 = point(aId, 1), b1 = point(bId, 1), c1 = point(cId, 1);
        final a4 = point(aId, 4, segment: 1), b2 = point(bId, 2);
        final c3 = point(cId, 3, segment: 2), d1 = point(dId, 1);
        for (final (node, p) in [(a, a1), (b, b1), (c, c1)]) {
          expect(node.append(p), ReplicaInsert.inserted);
        }
        encounter(a, b);
        encounter(a, c, queued: true);
        encounter(b, c);
        expect(
          [a, b, c].map((r) => r.history.toSet()),
          everyElement({a1, b1, c1}),
        );

        a.append(a4);
        b.append(b2);
        c.append(c3);
        expect(b.history, isNot(contains(c3)));
        expect(c.history, isNot(contains(b2)));
        final bc = connect(b, c);
        pull(bc.$1, bc.$2);
        QueuedDirection(bc.$2, bc.$1).drain();
        expect(b.directPeers, {cId});
        expect(b.history, containsAll([a1, c3]));
        expect(b.history, isNot(contains(a4)));
        disconnect(bc);
        expect(a.history, isNot(contains(c3)));

        if (reversed) {
          encounter(c, a);
          encounter(a, b, queued: true);
        } else {
          encounter(b, a, queued: true);
          expect(a.history, contains(c3));
          expect(c.history, isNot(contains(a4)));
          encounter(a, c);
        }
        final firstUnion = {a1, b1, c1, a4, b2, c3};
        expect(
          [a, b, c].map((r) => r.history.toSet()),
          everyElement(firstUnion),
        );
        expect(a.history.where((p) => p.originId == cId), [c1, c3]);
        expect(a.history.where((p) => p.originId == aId), [a1, a4]);
        expect(a.directPeers, isEmpty);

        d.append(d1);
        encounter(d, c, queued: true);
        encounter(c, b);
        encounter(b, a, queued: true);
        expect(
          [a, b, c, d].map((r) => r.history.toSet()),
          everyElement({...firstUnion, d1}),
        );
      },
    );
  }

  test(
    'partial DATA resumes via another carrier and rejects stale or replayed frames',
    () {
      final a = replica(aId), b = replica(bId), c = replica(cId);
      final trail = [for (var i = 1; i <= 21; i++) point(aId, i)];
      trail.forEach(a.append);
      encounter(a, c);
      final ab = connect(a, b);
      final radio = QueuedDirection(ab.$1, ab.$2);
      expect(radio.offer(), isTrue);
      radio.step();
      radio.step();
      final delivered = radio.queue.first as ReplicaData;
      radio.step();
      expect(b.history, trail.take(8));
      expect(ab.$2.receiveData(delivered), isNull);
      expect(radio.offer(), isTrue);
      radio.step();
      radio.step();
      final delayed = radio.queue.first as ReplicaData;
      disconnect(ab);
      expect(b.attach(ab.$2.link), isNull);
      expect(ab.$2.receiveData(delayed), isNull);
      final cb = connect(c, b);
      expect(cb.$2.receiveData(delayed), isNull);
      final resume = QueuedDirection(cb.$1, cb.$2)..drain();
      expect(resume.useful, 13);
      expect(b.history, trail);
    },
  );

  test(
    'compare known IDs by content, quarantine conflict and retain valid gaps',
    () {
      final a = replica(aId), b = replica(bId), c = replica(cId);
      final original = point(aId, 1);
      a.append(original);
      a.append(point(aId, 5, segment: 2));
      encounter(a, b);
      final resetWriter = replica(aId);
      resetWriter.append(point(aId, 1, state: 1));
      encounter(c, resetWriter);
      final cb = connect(c, b);
      final request = cb.$2.receiveOffer(cb.$1.nextOffer()!)!;
      expect(request.keys, [original.key]);
      final data = cb.$1.receiveWant(request)!;
      expect(cb.$2.receiveData(data), [ReplicaInsert.conflict]);
      expect(cb.$2.receiveData(data), isNull);
      disconnect(cb);
      encounter(c, b);
      expect(b.conflicts, {original.key});
      expect(b.history, [point(aId, 5, segment: 2)]);
    },
  );

  test(
    'scope, revocation, lease and Stop reject unauthorized or late data',
    () {
      var now = 0;
      final a = replica(aId), b = replica(bId, now: () => now, lease: 100);
      final c = replica(cId);
      expect(
        b.attach(SyntheticLedgerLink('synth-other', aId, bId, members)),
        isNull,
      );
      expect(
        b.attach(SyntheticLedgerLink(group, 'synth-unknown', bId, members)),
        isNull,
      );
      expect(
        b.attach(
          SyntheticLedgerLink(group, cId, bId, {...members, 'synth-unknown'}),
        ),
        isNull,
      );
      final unrelated = replica(cId, allowed: {cId, bId});
      expect(
        unrelated.attach(SyntheticLedgerLink(group, bId, cId, members)),
        isNull,
      );
      expect(b.append(point(aId, 1)), ReplicaInsert.rejected);
      expect(b.append(point(bId, 1, lat: 1)), ReplicaInsert.rejected);
      a.append(point(aId, 1));
      encounter(a, c);
      encounter(a, b);
      a.append(point(aId, 2));
      encounter(a, c);
      final cb = connect(c, b);
      final want = cb.$2.receiveOffer(cb.$1.nextOffer()!)!;
      b.revoke(aId);
      final late = cb.$1.receiveWant(want)!;
      expect(cb.$2.receiveData(late), isNull);
      expect(b.history, isEmpty);
      expect(b.attach(SyntheticLedgerLink(group, cId, bId, members)), isNull);
      expect(
        b.attach(SyntheticLedgerLink(group, aId, bId, {bId, cId})),
        isNull,
      );
      cb.$1.close();

      c.append(point(cId, 1));
      final scoped = connect(c, b, authors: {bId, cId});
      final offer = scoped.$1.nextOffer()!;
      expect(offer.entries.keys.map((k) => k.stream.originId), [cId]);
      final data = scoped.$1.receiveWant(scoped.$2.receiveOffer(offer)!)!;
      expect(scoped.$2.receiveData(data), [ReplicaInsert.inserted]);
      b.stop();
      expect(b.history, isEmpty);
      expect(b.directPeers, isEmpty);
      expect(scoped.$2.receiveData(data), isNull);
      expect(b.attach(SyntheticLedgerLink(group, cId, bId, {cId})), isNull);
      scoped.$1.close();

      final timed = replica(bId, now: () => now, lease: 100);
      final timedLink = connect(c, timed, authors: {cId});
      final pending = timedLink.$1.nextOffer()!;
      now = 100;
      expect(timedLink.$2.receiveOffer(pending), isNull);
      expect(timed.expired, isTrue);
      expect(timed.history, isEmpty);
    },
  );

  test('author cap across incarnations and fair useful pages', () {
    final a = replica(aId), b = replica(bId, capacity: 2), c = replica(cId);
    for (var i = 1; i <= 9; i++) {
      a.append(point(aId, 1, incarnation: 'synth-run$i'));
    }
    c.append(point(cId, 1));
    encounter(a, c);
    final ab = connect(a, b);
    final first = ab.$1.nextOffer()!;
    expect(first.entries.keys.single.stream.originId, aId);
    final want = ab.$2.receiveOffer(first)!;
    expect(ab.$1.nextOffer(), isNull);
    expect(ab.$2.receiveData(ab.$1.receiveWant(want)!), [
      ReplicaInsert.inserted,
    ]);
    final second = ab.$1.nextOffer()!;
    expect(second.entries.keys.single.stream.originId, cId);
    final control = ab.$2.receiveOffer(second)!;
    expect(ab.$2.receiveData(ab.$1.receiveWant(control)!), [
      ReplicaInsert.inserted,
    ]);
    expect(pull(ab.$1, ab.$2), 1);
    expect(b.history.where((p) => p.originId == aId).length, 2);
    expect(b.fullAuthors, {aId});
  });

  test('relayed history cannot replace or refresh direct LP35 live', () {
    var now = 1000;
    final local = LabPositionHistory(
      origin: bId,
      random: Random(1),
      nowMs: () => now,
    );
    final source = LabPositionHistory(
      origin: aId,
      random: Random(2),
      nowMs: () => now,
    );
    final direct = LabHistorySync(local, author: aId, nowMs: () => now)
      ..attach();
    final sender = LabHistorySync(source, author: bId, nowMs: () => now)
      ..attach();
    expect(
      source.add(latitude: 0, longitude: 0, accuracyM: 1, ageMs: 200),
      isTrue,
    );
    final liveFrame = sender.nextFrame()!;
    expect(direct.receive(liveFrame), isTrue);
    final fix = direct.livePoint;
    expect(direct.liveAgeMs, 200);
    direct.detach();

    final a = replica(aId), b = replica(bId), c = replica(cId);
    a.append(point(aId, 1));
    a.append(point(aId, 600, segment: 8));
    encounter(a, c);
    final cb = connect(c, b);
    now += 18000;
    QueuedDirection(cb.$1, cb.$2).drain();
    expect(b.directPeers, {cId});
    expect(b.history.last.key.pointId, 600);
    expect(direct.livePoint, fix);
    expect(direct.liveAgeMs, 18200);
    direct.attach();
    expect(direct.receive(liveFrame), isFalse);
    expect(direct.liveAgeMs, 18200);
  });

  test('one-page reconnects can starve a delta behind the shared prefix', () {
    final a = replica(aId), b = replica(bId);
    for (var id = 1; id <= 8; id++) {
      a.append(point(aId, id));
    }
    encounter(a, b);
    final missing = point(aId, 9);
    a.append(missing);
    for (var i = 0; i < 3; i++) {
      final contact = connect(a, b);
      expect(pull(contact.$1, contact.$2, limit: 1), 0);
      disconnect(contact);
    }
    expect(b.history, isNot(contains(missing)));
    encounter(a, b, queued: true);
    expect(b.history, contains(missing));
  });

  test('measure three authors with 90 percent overlap and bounded pages', () {
    final a = replica(aId),
        b = replica(bId),
        c = replica(cId),
        d = replica(dId);
    for (final node in [a, b, c]) {
      for (var id = 1; id <= 324; id++) {
        node.append(point(node.member, id));
      }
      encounter(node, d);
      for (var id = 325; id <= 360; id++) {
        node.append(point(node.member, id));
      }
    }
    encounter(a, b);
    encounter(a, c);
    final ad = connect(a, d);
    final delta = QueuedDirection(ad.$1, ad.$2)..drain();
    expect(delta.useful, 108);
    expect(d.history.length, 1080);
    expect(delta.progress.first, greaterThan(0));
    expect(delta.progress.last, 108);
    expect(delta.progress.length, lessThan(20));
    // The test runner records the fixture metrics in its expanded report.
    // ignore: avoid_print
    print(
      'P1 fixture 90% overlap: control=${delta.controlBytes} B, '
      'data=${delta.dataBytes} B, first=${delta.progress.first} at offer '
      '${delta.firstUsefulOffer}/${delta.offers}, '
      'DATA pages=${delta.progress.length}, inserted=${delta.useful}',
    );
  });
}
