import 'dart:math';

import 'ledger_foundation.dart';

/// Local history for one ordinary outing. Only the accepted-track path writes
/// new records. Restoration is limited to the authenticated local archive.
final class OutingLedger {
  OutingLedger(this._startedAt)
    : outingId = _newId(),
      stream = LedgerStreamId(originId: _newId(), incarnationId: _newId());

  OutingLedger._restored(this._startedAt, this.outingId, this.stream);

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
  bool _breakBeforeNext = false;
  int rejected = 0;
  List<List<LedgerPoint>>? _segments;

  int get count => _ledger.length;
  bool get full => count >= capacity;
  LedgerPoint? get latest => _ledger.pointFor(
    LedgerPointKey(stream: stream, pointId: _nextPointId - 1),
  );
  DateTime? get lastMeasuredAt =>
      count == 0 ? null : _startedAt.add(Duration(milliseconds: _lastOffsetMs));

  bool appendAccepted({
    required DateTime measuredAt,
    required double latitude,
    required double longitude,
    required double accuracyM,
    required int segment,
  }) {
    final offset = measuredAt.difference(_startedAt).inMilliseconds;
    if (full || offset <= _lastOffsetMs) {
      rejected++;
      return false;
    }
    if (segment < 0 ||
        !latitude.isFinite ||
        latitude.abs() > 90 ||
        !longitude.isFinite ||
        longitude.abs() > 180 ||
        !accuracyM.isFinite ||
        accuracyM < 0 ||
        accuracyM > 500) {
      rejected++;
      _breakBeforeNext = true;
      return false;
    }
    if (_breakBeforeNext) _nextPointId++;
    _breakBeforeNext = false;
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
    rejected = 0;
    _segments = null;
  }

  List<Object> get archiveHeader => [
    1,
    outingId,
    stream.originId,
    stream.incarnationId,
    _startedAt.millisecondsSinceEpoch,
  ];

  /// Replay committed events in order. A malformed record rejects the whole
  /// view rather than losing part of its identity or reconnecting a gap.
  static OutingLedger restore(List<Object?> header, Iterable<Object?> records) {
    final OutingLedger ledger;
    switch (header) {
      case [
            1,
            final String id,
            final String owner,
            final String incarnation,
            final int epoch,
          ]
          when [id, owner, incarnation].every(_validId.hasMatch):
        ledger = OutingLedger._restored(
          DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true),
          id,
          LedgerStreamId(originId: owner, incarnationId: incarnation),
        );
      default:
        throw const FormatException('Archive header');
    }
    for (final record in records) {
      switch (record) {
        case [0]:
          ledger.clear();
        case [
              1,
              final int id,
              final int segment,
              final int offset,
              final int lat,
              final int lon,
              final int accuracy,
            ]
            when !ledger.full &&
                id >= ledger._nextPointId &&
                segment >= 0 &&
                offset > ledger._lastOffsetMs &&
                lat.abs() <= 900000000 &&
                lon.abs() <= 1800000000 &&
                accuracy >= 0 &&
                accuracy <= 5000:
          ledger._ledger.insert(
            LedgerPoint(
              key: LedgerPointKey(stream: ledger.stream, pointId: id),
              segmentId: segment,
              timeOffsetMs: offset,
              latE7: lat,
              lonE7: lon,
              accuracyDm: accuracy,
              state: 0,
            ),
          );
          ledger._nextPointId = id + 1;
          ledger._lastOffsetMs = offset;
        default:
          throw const FormatException('Archive record');
      }
    }
    return ledger;
  }

  static final _validId = RegExp(r'^[0-9a-f]{32}$');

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
