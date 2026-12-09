import 'dart:math';

import 'ledger_foundation.dart';

/// Local history for one ordinary outing. Its only writer is the existing
/// accepted-track path. It has no peer ingest, wire codec or persistent store.
final class OutingLedger {
  OutingLedger(this._startedAt)
    : outingId = _newId(),
      stream = LedgerStreamId(originId: _newId(), incarnationId: _newId());

  // 8 hours at the existing five-second requested cadence. This is a RAM
  // bound for the local integration, independent of future retention policy.
  static const capacity = 5760;
  static const maxLineGapMs = 30000;
  static final _random = Random.secure();

  static String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  final DateTime _startedAt;
  final String outingId;
  final LedgerStreamId stream;
  ReferenceLedger _ledger = ReferenceLedger();
  int _nextPointId = 1;
  int _lastOffsetMs = 0;
  List<List<LedgerPoint>>? _segments;

  int get count => _ledger.length;
  bool get full => count >= capacity;

  bool appendAccepted({
    required DateTime measuredAt,
    required double latitude,
    required double longitude,
    required double accuracyM,
    required int segment,
  }) {
    final offset = measuredAt.difference(_startedAt).inMilliseconds;
    if (full ||
        offset <= _lastOffsetMs ||
        segment < 0 ||
        !latitude.isFinite ||
        latitude.abs() > 90 ||
        !longitude.isFinite ||
        longitude.abs() > 180 ||
        !accuracyM.isFinite ||
        accuracyM < 0 ||
        accuracyM > 500) {
      return false;
    }
    _ledger.insert(
      LedgerPoint(
        key: LedgerPointKey(stream: stream, pointId: _nextPointId++),
        segmentId: segment,
        timeOffsetMs: offset,
        latE7: (latitude * 1e7).round(),
        lonE7: (longitude * 1e7).round(),
        accuracyDm: (accuracyM * 10).round(),
        state: 0,
      ),
    );
    _lastOffsetMs = offset;
    _segments = null;
    return true;
  }

  /// Follow the existing explicit clear action without reusing point keys.
  void clear() {
    _ledger = ReferenceLedger();
    _segments = null;
  }

  List<List<LedgerPoint>> get segments => _segments ??= _buildSegments();

  List<List<LedgerPoint>> _buildSegments() {
    final runs = <List<LedgerPoint>>[];
    LedgerPoint? previous;
    for (final point in _ledger.points) {
      if (previous == null || !canJoinOutingPoints(previous, point)) {
        runs.add([]);
      }
      runs.last.add(point);
      previous = point;
    }
    return List.unmodifiable(runs.map(List<LedgerPoint>.unmodifiable));
  }
}

bool canJoinOutingPoints(LedgerPoint previous, LedgerPoint point) {
  final gap = point.timeOffsetMs - previous.timeOffsetMs;
  return point.stream == previous.stream &&
      point.key.pointId == previous.key.pointId + 1 &&
      point.segmentId == previous.segmentId &&
      gap > 0 &&
      gap <= OutingLedger.maxLineGapMs &&
      (point.lonE7 - previous.lonE7).abs() <= 1800000000;
}
