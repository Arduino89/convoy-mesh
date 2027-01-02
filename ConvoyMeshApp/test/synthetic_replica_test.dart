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
  timeOffsetMs: ((id - 1) % 512) * 5000,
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
  int wanted = 0;
  int offers = 0;
  int? firstUsefulOffer;
  final progress = <int>[];

  List<Object> keyFields(LedgerPointKey k) => [
    k.stream.originId,
    k.stream.incarnationId,
    k.pointId,
  ];

  String bitmap(LedgerInventoryPage page) {
    final bytes = List.filled(page.pageSize ~/ 8, 0);
    for (final id in page.presentPointIds) {
      final i = id - page.startPointId;
      bytes[i ~/ 8] |= 1 << (i % 8);
    }
    return base64Encode(bytes);
  }

  void send(ReplicaFrame frame) {
    final fields = switch (frame) {
      ReplicaPossession() => [
        'have',
        frame.page,
        frame.author,
        frame.full,
        if (frame.auditAfter case final after?) ['after', ...keyFields(after)],
        for (final w in frame.windows)
          [
            w.page.stream.incarnationId,
            w.page.startPointId,
            bitmap(w.page),
            w.digest.toString(),
          ],
      ],
      ReplicaOffer() => [
        'offer',
        frame.page,
        if (frame.auditThrough case final through?)
          ['through', ...keyFields(through)],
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

  bool offer({bool delta = false}) {
    final offer = delta ? from.nextDeltaOffer() : from.nextOffer();
    if (offer == null) return false;
    offers++;
    expect(offer.entries.length, lessThanOrEqualTo(ReplicaContact.pageSize));
    send(offer);
    return true;
  }

  void step() {
    switch (queue.removeFirst()) {
      case final ReplicaPossession have:
        expect(from.receivePossession(have), isTrue);
      case final ReplicaOffer offer:
        final want = to.receiveOffer(offer);
        if (want != null) send(want);
      case final ReplicaWant want:
        wanted += want.keys.length;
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

  void announce(String author) {
    send(to.possession(author)!);
    step();
  }

  void drain({bool delta = false, int budget = 10240}) {
    for (var i = 0; i < budget && offer(delta: delta); i++) {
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
  bool delta = false,
}) {
  final pair = connect(left, right);
  if (delta) {
    for (final direction in [
      QueuedDirection(pair.$1, pair.$2),
      QueuedDirection(pair.$2, pair.$1),
    ]) {
      for (final author in direction.from.link.authors) {
        direction.announce(author);
        direction.drain(delta: true);
      }
    }
  } else if (queued) {
    QueuedDirection(pair.$1, pair.$2).drain();
    QueuedDirection(pair.$2, pair.$1).drain();
  } else {
    pull(pair.$1, pair.$2);
    pull(pair.$2, pair.$1);
  }
  disconnect(pair);
}

void main() {
  for (final (reversed, delta) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    test(
      'A/B/C and D converge after independent encounters, reverse=$reversed, HAVE=$delta',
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
        encounter(a, b, delta: delta);
        encounter(a, c, queued: true, delta: delta);
        encounter(b, c, delta: delta);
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
        if (delta) {
          (QueuedDirection(bc.$1, bc.$2)..announce(bId)).drain(delta: true);
          (QueuedDirection(bc.$2, bc.$1)..announce(cId)).drain(delta: true);
        } else {
          pull(bc.$1, bc.$2);
          QueuedDirection(bc.$2, bc.$1).drain();
        }
        expect(b.directPeers, {cId});
        expect(b.history, containsAll([a1, c3]));
        expect(b.history, isNot(contains(a4)));
        disconnect(bc);
        expect(a.history, isNot(contains(c3)));

        if (reversed) {
          encounter(c, a, delta: delta);
          encounter(a, b, queued: true, delta: delta);
        } else {
          encounter(b, a, queued: true, delta: delta);
          expect(a.history, contains(c3));
          expect(c.history, isNot(contains(a4)));
          encounter(a, c, delta: delta);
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
        encounter(d, c, queued: true, delta: delta);
        encounter(c, b, delta: delta);
        encounter(b, a, queued: true, delta: delta);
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
      final late = cb.$1.receiveWant(want)!;
      b.revoke(aId);
      expect(cb.$1.active, isFalse);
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

  test(
    'canonical digest covers identity, coordinates and accuracy without admitting GPS',
    () {
      final original = point(aId, 17);
      LedgerPoint coordinate(int lat, int lon, int accuracy) => LedgerPoint(
        key: original.key,
        segmentId: original.segmentId,
        timeOffsetMs: original.timeOffsetMs,
        latE7: lat,
        lonE7: lon,
        accuracyDm: accuracy,
        state: original.state,
      );
      final candidates = [
        original,
        point(aId, 18),
        point(bId, 17),
        point(aId, 17, incarnation: 'synth-other'),
        point(aId, 17, segment: 1),
        point(aId, 17, state: 1),
        coordinate(1, 0, 0),
        coordinate(0, 1, 0),
        coordinate(0, 0, 1),
      ];
      expect(
        candidates.map(syntheticPointDigest).toSet().length,
        candidates.length,
      );
      final node = replica(aId);
      for (final p in candidates.skip(6)) {
        expect(node.append(p), ReplicaInsert.rejected);
      }
      expect(node.history, isEmpty);
    },
  );

  test(
    'exact conflict evidence propagates in one-way contacts and still applies at cap',
    () {
      final a = replica(aId), b = replica(bId, capacity: 1);
      final c = replica(cId), d = replica(dId);
      final p = point(aId, 1);
      a.append(p);
      encounter(a, b);
      encounter(a, d);
      final other = replica(aId);
      other.append(point(aId, 1, state: 1));
      other.append(point(aId, 5));
      encounter(other, c);

      final cb = connect(c, b);
      final first = QueuedDirection(cb.$1, cb.$2)..announce(aId);
      first.drain(delta: true);
      expect(b.conflicts, {p.key});
      expect(b.history, isEmpty);
      expect(first.progress, [0]);
      disconnect(cb);
      // The carrier had only one variant. It receives the exact pair later.
      final bc = connect(b, c);
      final onward = QueuedDirection(bc.$1, bc.$2)..announce(aId);
      onward.drain(delta: true);
      expect(c.conflicts, {p.key});
      disconnect(bc);
      final cd = connect(c, d);
      final finalHop = QueuedDirection(cd.$1, cd.$2)..announce(aId);
      finalHop.drain(delta: true);
      expect(d.conflicts, {p.key});
      expect(d.history, [point(aId, 5)]);
    },
  );

  test(
    'five saturated replicas can retain different explicit subsets across incarnations',
    () {
      final ids = {aId, bId, cId, dId, 'synth-E', 'synth-F'};
      final source = replica(aId, allowed: ids);
      final observations = [
        point(aId, 1),
        point(aId, 2),
        point(aId, 1, incarnation: 'synth-two'),
        point(aId, 2, incarnation: 'synth-two'),
      ];
      observations.forEach(source.append);
      final receivers = [
        for (final id in ids.skip(1)) replica(id, allowed: ids, capacity: 2),
      ];
      for (var index = 0; index < receivers.length; index++) {
        final node = receivers[index];
        final seed = replica(aId, allowed: ids);
        seed.append(observations[index % 4]);
        seed.append(observations[(index + 1) % 4]);
        final seedLink = connect(seed, node, authors: ids);
        pull(seedLink.$1, seedLink.$2);
        disconnect(seedLink);
        expect(node.fullAuthors, {aId});
        for (var retry = 0; retry < 3; retry++) {
          final link = connect(source, node, authors: ids);
          final delta = QueuedDirection(link.$1, link.$2)..announce(aId);
          delta.drain(delta: true);
          expect(delta.dataBytes, 0);
          disconnect(link);
        }
      }
      expect(
        receivers
            .map((r) => r.history.map((p) => p.key).join(','))
            .toSet()
            .length,
        4,
      );
    },
  );

  test(
    'conflict evidence at cap composes deterministically across three merge orders',
    () {
      final results = <String>{};
      for (final order in [
        [0, 1, 2],
        [1, 2, 0],
        [2, 0, 1],
      ]) {
        final b = replica(bId, capacity: 1);
        for (final state in order) {
          final a = replica(aId)..append(point(aId, 1, state: state));
          encounter(a, b);
        }
        final c = replica(cId);
        final bc = connect(b, c);
        final offer = bc.$1.nextOffer()!;
        results.add(offer.entries.values.single.toString());
        final want = bc.$2.receiveOffer(offer)!;
        final evidence = bc.$1.receiveWant(want)!;
        expect(evidence.points.map((p) => p.state), [0, 1]);
        expect(bc.$2.receiveData(evidence), [
          ReplicaInsert.inserted,
          ReplicaInsert.conflict,
        ]);
        expect(bc.$2.receiveData(evidence), isNull);
        expect(b.history, isEmpty);
        expect(b.conflicts, {point(aId, 1).key});
      }
      expect(results.length, 1);
    },
  );

  test(
    'fresh authorized intersection continues after one side learns a revocation',
    () {
      final a = replica(aId), b = replica(bId), c = replica(cId);
      a.append(point(aId, 1));
      c.append(point(cId, 1));
      encounter(a, c);
      final stale = connect(c, b);
      final late = stale.$1.nextOffer()!;
      b.revoke(aId);
      expect(stale.$2.receiveOffer(late), isNull);
      stale.$1.close();
      expect(SyntheticLedgerLink.negotiate(a, b), isNull);
      final fresh = SyntheticLedgerLink.negotiate(c, b)!;
      expect(fresh.authors, {bId, cId, dId});
      final cb = (c.attach(fresh)!, b.attach(fresh)!);
      expect(cb.$1.possession(aId), isNull);
      final direction = QueuedDirection(cb.$1, cb.$2)..announce(cId);
      direction.drain(delta: true);
      expect(b.history, [point(cId, 1)]);
    },
  );

  test(
    'central and sparse gaps progress on one-page contacts with alternating carriers',
    () {
      final a = replica(aId),
          b = replica(bId),
          c = replica(cId),
          d = replica(dId);
      const high = 0x7ffffffe;
      final all = [
        for (var id = 1; id <= 65; id++) point(aId, id),
        point(aId, high),
      ];
      final gaps = {for (var id = 27; id <= 35; id++) id, 63, high};
      all.forEach(a.append);
      encounter(a, c);
      encounter(a, d);
      final known = replica(aId);
      all.where((p) => !gaps.contains(p.key.pointId)).forEach(known.append);
      encounter(known, b);
      for (final (peer, useful) in [(c, 8), (d, 3)]) {
        final pair = connect(peer, b);
        final radio = QueuedDirection(pair.$1, pair.$2)..announce(aId);
        radio.drain(delta: true, budget: 1);
        expect(radio.useful, useful);
        disconnect(pair);
      }
      expect(b.history, all);
    },
  );

  test(
    'later append and relay extend an open contact, old hole leads and timeout retires it',
    () {
      var now = 0;
      final a = replica(aId, now: () => now), b = replica(bId);
      final c = replica(cId);
      final ab = connect(a, b);
      final direction = QueuedDirection(ab.$1, ab.$2)
        ..announce(aId)
        ..announce(cId);
      direction.drain(delta: true);
      expect(direction.useful, 0);
      for (var i = 1; i <= 16; i++) {
        a.append(point(aId, i));
      }
      c.append(point(cId, 1));
      encounter(c, a);
      direction.drain(delta: true, budget: 1);
      expect(
        b.history.map((p) => p.key.pointId),
        Iterable<int>.generate(8, (i) => i + 1),
      );
      for (var i = 17; i <= 24; i++) {
        a.append(point(aId, i));
      }
      direction.drain(delta: true);
      expect(b.history.length, 25);
      a.append(point(aId, 25));
      final delayed = ab.$1.nextDeltaOffer()!;
      now += 10;
      expect(ab.$1.expirePending(10), isTrue);
      expect(ab.$2.active, isFalse);
      final fresh = connect(a, b);
      expect(fresh.$2.receiveOffer(delayed), isNull);
      final resumed = QueuedDirection(fresh.$1, fresh.$2)..announce(aId);
      resumed.drain(delta: true);
      expect(resumed.useful, 1);
    },
  );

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
    final copy = replica(dId);
    for (final node in [a, b, c]) {
      final loader = replica(node.member);
      for (var id = 1; id <= 324; id++) {
        loader.append(point(node.member, id));
      }
      encounter(loader, copy);
    }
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
    disconnect(ad);
    final dc = connect(a, copy);
    final p2 = QueuedDirection(dc.$1, dc.$2);
    for (final author in [aId, bId, cId]) {
      p2.announce(author);
      p2.drain(delta: true);
    }
    expect(p2.useful, 108);
    expect(copy.history, d.history);
    expect(p2.firstUsefulOffer, 1);
    expect(p2.controlBytes, lessThan(delta.controlBytes));
    // ignore: avoid_print
    print(
      'P2 fixture 90%: control=${p2.controlBytes} B, DATA=${p2.dataBytes} B, '
      'first=${p2.progress.first} at offer ${p2.firstUsefulOffer}/${p2.offers}, '
      'DATA pages=${p2.progress.length}, inserted=${p2.useful}',
    );
    disconnect(dc);
    final quiescent = connect(a, copy);
    final quiet = QueuedDirection(quiescent.$1, quiescent.$2);
    for (final author in [aId, bId, cId]) {
      quiet.announce(author);
      quiet.drain(delta: true);
    }
    expect(quiet.offers, 0);
    expect(quiet.dataBytes, 0);
    // ignore: avoid_print
    print(
      'P2 fixture 100%: control=${quiet.controlBytes} B, DATA=0 B, offers=0',
    );
  });
  test(
    'concurrent carriers stay bounded and sparse inventory preserves 50 incarnations',
    () {
      final a = replica(aId), b = replica(bId), c = replica(cId);
      final observations = [
        for (var i = 0; i < 50; i++)
          point(aId, i == 49 ? 0x7ffffffe : i + 1, incarnation: 'synth-run$i'),
      ];
      observations.forEach(a.append);
      encounter(a, c);
      final ab = connect(a, b), cb = connect(c, b);
      final direct = QueuedDirection(ab.$1, ab.$2)..announce(aId);
      final carried = QueuedDirection(cb.$1, cb.$2)..announce(aId);
      expect(direct.offer(delta: true), isTrue);
      expect(carried.offer(delta: true), isTrue);
      direct.step();
      carried.step();
      direct.step();
      carried.step();
      expect((direct.queue.single as ReplicaData).points.length, 8);
      expect((carried.queue.single as ReplicaData).points.length, 8);
      direct.step();
      carried.step();
      expect(direct.useful + carried.useful, 8);
      disconnect(ab);
      carried.drain(delta: true);
      expect(b.history.toSet(), observations.toSet());
    },
  );

  test('20 by 512 with high overlap and mixed dense and sparse IDs', () {
    final authors = {for (var index = 0; index < 20; index++) 'synth-p$index'};
    final sender = replica('synth-p0', allowed: authors);
    final baseline = replica('synth-p1', allowed: authors);
    final receiver = replica('synth-p1', allowed: authors);
    final expected = <LedgerPoint>{};
    for (final (index, author) in authors.indexed) {
      final full = replica(author, allowed: authors);
      final subset = replica(author, allowed: authors);
      for (var id = 1; id <= 512; id++) {
        final record = point(author, index.isEven ? id : 17 * id);
        full.append(record);
        expected.add(record);
        if (id < 250 || id > 253) subset.append(record);
      }
      if (author == sender.member) {
        full.history.forEach(sender.append);
      } else {
        final link = connect(full, sender, authors: authors);
        pull(link.$1, link.$2);
        disconnect(link);
      }
      for (final target in [baseline, receiver]) {
        if (author == target.member) {
          subset.history.forEach(target.append);
        } else {
          final link = connect(subset, target, authors: authors);
          pull(link.$1, link.$2);
          disconnect(link);
        }
      }
    }
    final old = connect(sender, baseline, authors: authors);
    final p1 = QueuedDirection(old.$1, old.$2)..drain();
    disconnect(old);
    final contact = connect(sender, receiver, authors: authors);
    final p2 = QueuedDirection(contact.$1, contact.$2);
    for (final author in authors) {
      p2.announce(author);
      p2.drain(delta: true);
    }
    expect(receiver.history.toSet(), expected);
    expect(baseline.history.toSet(), expected);
    expect(p1.useful, 80);
    expect(p2.useful, p1.useful);
    expect(p2.firstUsefulOffer, 1);
    expect(p2.controlBytes, lessThan(p1.controlBytes));
    // ignore: avoid_print
    print(
      '20×512 mixed: P1 control=${p1.controlBytes} B, DATA=${p1.dataBytes} B, '
      'first offer=${p1.firstUsefulOffer}/${p1.offers}; P2 control=${p2.controlBytes} B, '
      'DATA=${p2.dataBytes} B, first offer=${p2.firstUsefulOffer}/${p2.offers}, '
      'inserted=${p2.useful}',
    );
  });
  test(
    'an offer with different digest cannot quarantine without full evidence',
    () {
      final a = replica(aId)..append(point(aId, 1, state: 1));
      final b = replica(bId);
      final old = replica(aId)..append(point(aId, 1));
      encounter(old, b);
      final link = connect(a, b);
      expect(link.$1.receivePossession(link.$2.possession(aId)!), isTrue);
      final want = link.$2.receiveOffer(link.$1.nextDeltaOffer()!)!;
      expect(want.keys, [point(aId, 1).key]);
      expect(b.conflicts, isEmpty);
      a.append(point(aId, 1, state: 2)); // The advertised digest is now stale.
      final stale = link.$1.receiveWant(want)!;
      expect(stale.points, isEmpty);
      expect(link.$2.receiveData(stale), isEmpty);
      expect(b.conflicts, isEmpty);
      final radio = QueuedDirection(link.$1, link.$2)..drain(delta: true);
      expect(radio.progress, [0]);
      expect(b.conflicts, {point(aId, 1).key});
    },
  );
  for (final capacity in [512, 11]) {
    test(
      'partial intersection audit reaches #10 across short contacts at cap=$capacity',
      () {
        final a = replica(aId),
            b = replica(bId, capacity: capacity),
            c = replica(cId);
        for (var id = 1; id <= 10; id++) {
          a.append(point(aId, id));
        }
        encounter(a, c);
        final variant = replica(aId);
        for (var id = 1; id <= 11; id++) {
          variant.append(point(aId, id, state: id == 10 ? 1 : 0));
        }
        encounter(variant, b);

        for (final carrier in [a, c, a]) {
          final binding = connect(carrier, b);
          final direction = QueuedDirection(binding.$1, binding.$2)
            ..announce(aId);
          direction.drain(delta: true, budget: 1);
          expect(direction.useful, 0);
          disconnect(binding);
        }

        expect(b.conflicts, {point(aId, 10).key});
        expect(b.history, contains(point(aId, 11)));
        expect(b.history, hasLength(10));
      },
    );
  }
  test(
    'an unverifiable window with an equal intersection requests no DATA',
    () {
      final carrier = replica(aId), recipient = replica(bId, capacity: 11);
      final larger = replica(aId);
      for (var id = 1; id <= 11; id++) {
        larger.append(point(aId, id));
        if (id <= 10) carrier.append(point(aId, id));
      }
      encounter(larger, recipient, delta: true);
      for (var attempt = 0; attempt < 2; attempt++) {
        final pair = connect(carrier, recipient);
        final exchange = QueuedDirection(pair.$1, pair.$2)..announce(aId);
        exchange.drain(delta: true, budget: 1);
        expect(exchange.offers, 1);
        expect(exchange.wanted, 0);
        expect(exchange.dataBytes, 0);
        disconnect(pair);
      }
      expect(recipient.conflicts, isEmpty);
      expect(recipient.history, larger.history);
    },
  );

  test(
    'recipient rotates incomplete HAVE across short contacts and repeated announcements',
    () {
      final a = replica(aId),
          b = replica(bId),
          c = replica(cId),
          d = replica(dId);
      final oldGap = point(dId, 1);
      d.append(oldGap);
      d.append(point(dId, 2));
      encounter(d, a, delta: true);
      encounter(d, c, delta: true);
      b.append(point(bId, 1));
      for (var turn = 0; turn < 4; turn++) {
        a.append(point(aId, turn + 1));
        encounter(a, c, delta: true);
        final donor = turn.isEven ? a : c;
        final binding = connect(donor, b);
        final have = binding.$2.nextPossession()!;
        expect(have.author, [aId, bId, cId, dId][turn]);
        expect(binding.$1.receivePossession(have), isTrue);
        expect(binding.$1.receivePossession(have), isFalse);
        final radio = QueuedDirection(binding.$1, binding.$2)
          ..drain(delta: true, budget: 1);
        expect(radio.offers, lessThanOrEqualTo(1));
        disconnect(binding);
      }
      expect(b.history, contains(oldGap));
    },
  );

  test(
    'losing DATA after WANT expires both ends and rebind requests the same delta',
    () {
      var now = 0;
      final a = replica(aId, now: () => now), b = replica(bId, now: () => now);
      final c = replica(cId);
      final pending = point(aId, 1);
      a.append(pending);
      encounter(a, c, delta: true);
      final old = connect(a, b);
      final have = old.$2.possession(aId)!;
      expect(old.$1.receivePossession(have), isTrue);
      final offer = old.$1.nextDeltaOffer()!;
      final want = old.$2.receiveOffer(offer)!;
      final data = old.$1.receiveWant(want)!;
      expect(data.points, [pending]);
      expect(b.history, isEmpty);
      now = 10;
      expect(old.$2.expirePending(10), isTrue);
      expect(old.$1.active, isFalse);
      expect(old.$2.receiveData(data), isNull);
      expect(old.$1.receiveWant(want), isNull);
      final fresh = connect(c, b);
      expect(fresh.$2.receiveOffer(offer), isNull);
      expect(fresh.$2.receiveData(data), isNull);
      expect(fresh.$1.receivePossession(have), isFalse);
      final retry = QueuedDirection(fresh.$1, fresh.$2)..announce(aId);
      retry.drain(delta: true, budget: 1);
      expect(b.history, [pending]);
      expect(retry.wanted, 1);
    },
  );
}
