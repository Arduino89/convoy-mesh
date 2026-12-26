import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/ledger/outing_ledger.dart';
import 'package:convoy_mesh/ledger/synthetic_replica.dart';
import 'package:flutter_test/flutter_test.dart';

final _start = DateTime.utc(2026, 1, 1);

bool _accept(OutingLedger ledger, int second, {int segment = 1}) =>
    ledger.appendAccepted(
      measuredAt: _start.add(Duration(seconds: second)),
      latitude: 0.00001,
      longitude: 0.00002,
      accuracyM: 4,
      segment: segment,
    );

void main() {
  test('local history rejects pre-outing and repeated measurement times', () {
    final ledger = OutingLedger(_start);
    expect(_accept(ledger, 0), isFalse);
    expect(_accept(ledger, 5), isTrue);
    expect(_accept(ledger, 5), isFalse);
    expect(_accept(ledger, 4), isFalse);
    expect(_accept(ledger, 10), isTrue);
    expect(_accept(ledger, 15, segment: 2), isTrue);
    expect(_accept(ledger, 55, segment: 2), isTrue);
    expect(
      ledger.segments.map((run) => run.map((point) => point.key.pointId)),
      [
        [1, 2],
        [3],
        [4],
      ],
    );
    expect(OutingLedger(_start).outingId, isNot(ledger.outingId));
  });

  test(
    'a rejected new observation leaves a visible gap at its exact place',
    () {
      final ledger = OutingLedger(_start);
      expect(_accept(ledger, 5), isTrue);
      expect(
        ledger.appendAccepted(
          measuredAt: _start.add(const Duration(seconds: 10)),
          latitude: double.nan,
          longitude: 0,
          accuracyM: 4,
          segment: 1,
        ),
        isFalse,
      );
      expect(_accept(ledger, 15), isTrue);
      expect(ledger.rejected, 1);
      expect(ledger.segments.map((run) => run.single.key.pointId), [1, 3]);
    },
  );

  test('archive restoration rejects malformed or replayed points', () {
    final ledger = OutingLedger(_start);
    const point = [1, 1, 1, 5000, 100, 200, 40];
    final restored = OutingLedger.restore(ledger.archiveHeader, [point]);
    expect(restored.outingId, ledger.outingId);
    expect(restored.stream, ledger.stream);
    expect(restored.latest!.lonE7, 200);
    expect(
      () => OutingLedger.restore(ledger.archiveHeader, [point, point]),
      throwsFormatException,
    );
    expect(
      () => OutingLedger.restore(ledger.archiveHeader, [
        point,
        [1, 2, 1, 6000, 0, 1800000001, 40],
      ]),
      throwsFormatException,
    );
    final erasedView = OutingLedger.restore(ledger.archiveHeader, [
      point,
      [0],
    ]);
    expect(erasedView.count, 0);
    expect(_accept(erasedView, 10), isTrue);
    expect(erasedView.latest!.key.pointId, 2);
  });

  test('track geometry requires continuous identity, time and segment', () {
    const stream = LedgerStreamId(originId: 'local', incarnationId: 'first');
    LedgerPoint point(
      int id,
      int offset, {
      LedgerStreamId writer = stream,
      int segment = 1,
      int lon = 100,
    }) => LedgerPoint(
      key: LedgerPointKey(stream: writer, pointId: id),
      segmentId: segment,
      timeOffsetMs: offset,
      latE7: 100,
      lonE7: lon,
      accuracyDm: 40,
      state: 0,
    );
    final first = point(1, 5000);
    expect(canJoinOutingPoints(first, point(2, 10000)), isTrue);
    expect(canJoinOutingPoints(first, point(3, 10000)), isFalse);
    expect(canJoinOutingPoints(first, point(2, 10000, segment: 2)), isFalse);
    expect(canJoinOutingPoints(first, point(2, 36000)), isFalse);
    expect(canJoinOutingPoints(first, point(2, 5000)), isFalse);
    for (final other in const [
      LedgerStreamId(originId: 'another', incarnationId: 'first'),
      LedgerStreamId(originId: 'local', incarnationId: 'another'),
    ]) {
      expect(
        canJoinOutingPoints(first, point(2, 10000, writer: other)),
        isFalse,
      );
    }
    expect(
      canJoinOutingPoints(
        point(1, 5000, lon: -1790000000),
        point(2, 10000, lon: 1790000000),
      ),
      isFalse,
    );
  });

  test('the synthetic path refuses a coordinate even with synthetic IDs', () {
    const writer = LedgerStreamId(
      originId: 'synth-a',
      incarnationId: 'synth-x',
    );
    final ledger = OutingLedger(_start);
    expect(_accept(ledger, 5), isTrue);
    final captured = ledger.segments.single.single;
    final replica = SyntheticLedgerReplica(
      group: 'synth-g',
      member: writer.originId,
      members: {writer.originId},
      nowMs: () => 0,
      leaseMs: 1000,
    );
    for (final (lat, lon, accuracy) in [
      (captured.latE7, 0, 0),
      (0, captured.lonE7, 0),
      (0, 0, captured.accuracyDm),
    ]) {
      expect(
        replica.append(
          LedgerPoint(
            key: const LedgerPointKey(stream: writer, pointId: 1),
            segmentId: 1,
            timeOffsetMs: captured.timeOffsetMs,
            latE7: lat,
            lonE7: lon,
            accuracyDm: accuracy,
            state: 0,
          ),
        ),
        ReplicaInsert.rejected,
      );
    }
    expect(replica.history, isEmpty);
  });

  test('proposed eight-hour budget across 3, 15 and 20 local producers', () {
    final ledgers = List.generate(20, (_) => OutingLedger(_start));
    for (final ledger in ledgers) {
      for (var i = 1; i <= OutingLedger.capacity; i++) {
        if (!_accept(ledger, i * 5)) fail('lost record $i inside the bound');
      }
      expect(ledger.full, isTrue);
      expect(_accept(ledger, (OutingLedger.capacity + 1) * 5), isFalse);
      expect(ledger.count, OutingLedger.capacity);
    }
    expect(ledgers.map((ledger) => ledger.stream).toSet(), hasLength(20));
    for (final (writers, total) in [(3, 17280), (15, 86400), (20, 115200)]) {
      expect(
        ledgers.take(writers).fold(0, (n, ledger) => n + ledger.count),
        total,
      );
    }
  });
}
