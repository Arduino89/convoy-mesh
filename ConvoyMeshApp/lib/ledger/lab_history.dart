import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'ledger_foundation.dart';

/// A bounded author history for one LAB lease. All fields are synthetic.
class LabSyntheticHistory {
  LabSyntheticHistory({required String origin, required Random random})
    : stream = LedgerStreamId(
        originId: origin,
        incarnationId: List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join(),
      );

  static const capacity = 512;
  final LedgerStreamId stream;
  final _points = ReferenceLedger();
  final _inventory = Uint8List(capacity ~/ 8);

  int get count => _points.length;

  void _append(LedgerPoint point) {
    final offset = point.key.pointId - 1;
    _points.insert(point);
    _inventory[offset ~/ 8] |= 1 << (offset % 8);
  }

  int generate(int quantity) {
    final previous = count;
    final end = min(previous + quantity, capacity);
    for (var id = previous + 1; id <= end; id++) {
      _append(_point(stream, id, id % 4));
    }
    return count - previous;
  }
}

/// Uses the same bounded archive and inventory as the synthetic LAB.
class LabPositionHistory extends LabSyntheticHistory {
  LabPositionHistory({
    required super.origin,
    required super.random,
    required this.nowMs,
  });

  static const maxAgeMs = 15000;
  static const _samplePeriodMs = 4500;
  static const _earlySampleGraceMs = 250;
  static const maxTrackGapMs = 30000;
  static const maxTrackAccuracyDm = 500;
  static const _maxOffsetMs = 30 * 60 * 1000;
  static const _maxLiveId = 2048;

  final int Function() nowMs;
  bool sharing = false;
  int consentEpoch = 0;
  LedgerPoint? _latest;
  int? _nextSampleAtMs;
  bool _breakBeforeNext = false;
  bool _breakBeforeArchive = false;
  int _archiveSlotsUsed = 0;
  int? _latestArchivedId;

  List<LedgerPoint> get trackPoints => _points.points;
  LedgerPoint? get latest => _latest;
  int? get latestArchivedId => _latestArchivedId;
  int get gapSlots => _archiveSlotsUsed - count;
  bool get historyFull => _archiveSlotsUsed == LabSyntheticHistory.capacity;

  bool isSampleDue(int ageMs) {
    final next = _nextSampleAtMs;
    return next == null || nowMs() - ageMs >= next - _earlySampleGraceMs;
  }

  // An unadvertised ID breaks a track even for LP35 peers. It never becomes a
  // requested record, so reconnect and inventory handling stay compatible.
  void markDiscontinuity() => _breakBeforeNext = _latest != null;

  bool add({
    required double latitude,
    required double longitude,
    required double accuracyM,
    required int ageMs,
    bool archive = true,
  }) {
    if (!latitude.isFinite ||
        latitude.abs() > 90 ||
        !longitude.isFinite ||
        longitude.abs() > 180 ||
        !accuracyM.isFinite ||
        accuracyM <= 0 ||
        accuracyM > 1000 ||
        ageMs < 0 ||
        ageMs > maxAgeMs) {
      return false;
    }
    final measured = nowMs() - ageMs;
    final previous = _latest;
    // Existing LP35 receivers already treat IDs above inventory capacity
    // as live-only. Start there and keep this sequence monotonic.
    final id = (previous?.key.pointId ?? LabSyntheticHistory.capacity) + 1;
    if (measured < -maxAgeMs ||
        measured > _maxOffsetMs ||
        id > _maxLiveId ||
        (previous != null && measured <= previous.timeOffsetMs)) {
      return false;
    }
    final point = LedgerPoint(
      key: LedgerPointKey(stream: stream, pointId: id),
      segmentId: 0,
      timeOffsetMs: measured,
      latE7: (latitude * 10000000).round(),
      lonE7: (longitude * 10000000).round(),
      accuracyDm: max(1, (accuracyM * 10).round()),
      state: 0,
    );
    _latest = point;
    _latestArchivedId = null;
    _breakBeforeArchive |= _breakBeforeNext || (!archive && count != 0);
    // Keep an early fix on the existing schedule. Charging the advance to
    // the next deadline bounds the average rate, including near the threshold.
    // A long gap starts a fresh schedule without accumulating burst credit.
    _nextSampleAtMs =
        max(measured, _nextSampleAtMs ?? measured) + _samplePeriodMs;
    _breakBeforeNext = false;
    if (archive && !historyFull) {
      final archiveId = _archiveSlotsUsed + (_breakBeforeArchive ? 2 : 1);
      _archiveSlotsUsed = min(archiveId, LabSyntheticHistory.capacity);
      if (archiveId <= LabSyntheticHistory.capacity) {
        _append(
          LedgerPoint(
            key: LedgerPointKey(stream: stream, pointId: archiveId),
            segmentId: point.segmentId,
            timeOffsetMs: point.timeOffsetMs,
            latE7: point.latE7,
            lonE7: point.lonE7,
            accuracyDm: point.accuracyDm,
            state: point.state,
          ),
        );
        _latestArchivedId = archiveId;
      }
      _breakBeforeArchive = false;
    }
    return true;
  }
}

LedgerPoint _point(LedgerStreamId stream, int id, int state) => LedgerPoint(
  key: LedgerPointKey(stream: stream, pointId: id),
  segmentId: 0,
  timeOffsetMs: (id - 1) * 5000,
  latE7: 0,
  lonE7: 0,
  accuracyDm: 0,
  state: state,
);

enum LabHistoryPhase { offline, waiting, syncing, converged }

typedef LabHistoryStats = ({
  int available,
  int missing,
  int recovered,
  int duplicates,
  int conflicts,
  LabHistoryPhase phase,
  int elapsedMs,
});

/// Inventory and pull protocol for one already authenticated author.
/// The transport supplies the author, a monotonic clock, and frame pacing.
class LabHistorySync {
  LabHistorySync(this.local, {required this.author, required this.nowMs});

  static const prefix = 'LH32:';
  static const positionPrefix = 'LP35:';
  String get _prefix => local is LabPositionHistory ? positionPrefix : prefix;
  int _lastLiveSent = 0;
  ({LedgerPoint point, int ageAtReceiptMs, int receivedAtMs})? _live;

  LedgerPoint? get livePoint => _live?.point;
  int? get liveAgeMs {
    final value = _live;
    return value == null
        ? null
        : value.ageAtReceiptMs + nowMs() - value.receivedAtMs;
  }

  static const batchSize = 8;
  static const frameLimit = 128;
  static const _retryMs = 2000;
  static final _incarnation = RegExp(r'^[0-9a-f]{32}$');

  final LabSyntheticHistory local;
  final String author;
  final int Function() nowMs;
  final _remote = ReferenceLedger();
  // Legacy senders share the live and archive ID ranges. Retain their live
  // values only to detect inconsistent history replies, never for geometry.
  final _legacyLivePoints = <int, LedgerPoint>{};
  final _requests = <int>{};
  final _replies = <int>[];
  final _available = <int>{};
  final _missing = <int>{};
  LedgerStreamId? _remoteStream;
  int _duplicates = 0;
  int _lastAdvertised = -1;
  int _requestedAt = 0;
  int _startedAt = 0;
  int _elapsed = 0;
  bool _online = false;
  bool _hasInventory = false;

  LabHistoryStats get stats => (
    available: _available.length,
    missing: _missing.length,
    recovered: _remote.length,
    duplicates: _duplicates,
    conflicts: _conflictedIds.length,
    phase: !_online
        ? LabHistoryPhase.offline
        : !_hasInventory
        ? LabHistoryPhase.waiting
        : _missing.isEmpty
        ? LabHistoryPhase.converged
        : LabHistoryPhase.syncing,
    elapsedMs: _online && (!_hasInventory || _missing.isNotEmpty)
        ? nowMs() - _startedAt
        : _elapsed,
  );

  void attach() {
    _online = true;
    _hasInventory = false;
    _lastAdvertised = -1;
    _lastLiveSent = 0;
    _startedAt = nowMs();
    _elapsed = 0;
  }

  void detach() {
    _elapsed = stats.elapsedMs;
    _online = false;
    _requests.clear();
    _replies.clear();
  }

  LedgerPoint? record(int id) {
    final stream = _remoteStream;
    return stream == null
        ? null
        : _remote.pointFor(LedgerPointKey(stream: stream, pointId: id));
  }

  List<LedgerPoint> get positionTrackPoints => [
    for (final point in _remote.points)
      if (!_conflictedIds.contains(point.key.pointId)) point,
  ]..sort((a, b) => a.key.compareTo(b.key));

  String? nextFrame({bool offerLocal = true}) {
    if (!_online) return null;
    final incarnation = local.stream.incarnationId;
    final positions = local;
    if (offerLocal &&
        positions is LabPositionHistory &&
        !positions._breakBeforeNext) {
      final latest = positions._latest;
      if (latest != null) {
        final age = positions.nowMs() - latest.timeOffsetMs;
        if (latest.key.pointId > _lastLiveSent &&
            age <= LabPositionHistory.maxAgeMs) {
          _lastLiveSent = latest.key.pointId;
          return '${_prefix}L:$incarnation:${latest.key.pointId}:${_positionBody(latest)}:$age';
        }
      }
    }
    if (offerLocal &&
        (_lastAdvertised == -1 ||
            ((_hasInventory || positions is LabPositionHistory) &&
                _lastAdvertised != local.count))) {
      _lastAdvertised = local.count;
      return '${_prefix}I:$incarnation:${base64Encode(local._inventory)}';
    }
    if (offerLocal && _replies.isNotEmpty) {
      final id = _replies.removeAt(0);
      final point = local._points.pointFor(
        LedgerPointKey(stream: local.stream, pointId: id),
      )!;
      final body = positions is LabPositionHistory
          ? _positionBody(point)
          : point.state;
      return '${_prefix}R:$incarnation:$id:$body';
    }
    if (!_hasInventory || _missing.isEmpty) return null;
    if (_requests.isNotEmpty && nowMs() - _requestedAt < _retryMs) return null;
    _requests
      ..clear()
      ..addAll(_missing.take(batchSize));
    _requestedAt = nowMs();
    return '${_prefix}Q:${_remoteStream!.incarnationId}:${_requests.join(',')}';
  }

  String _positionBody(LedgerPoint point) =>
      '${point.timeOffsetMs}:${point.latE7}:${point.lonE7}:${point.accuracyDm}';

  bool _receivePosition(String kind, String incarnation, List<String> fields) {
    final live = kind == 'L';
    if (fields.length != (live ? 8 : 7)) {
      throw const FormatException('Position fields');
    }
    final values = fields.skip(2).map(int.tryParse).toList();
    if (values.contains(null)) throw const FormatException('Position values');
    final [id, time, lat, lon, accuracy, ...tail] = values.cast<int>();
    if (id < 1 ||
        id >
            (live
                ? LabPositionHistory._maxLiveId
                : LabSyntheticHistory.capacity) ||
        time < -LabPositionHistory.maxAgeMs ||
        time > LabPositionHistory._maxOffsetMs ||
        lat.abs() > 900000000 ||
        lon.abs() > 1800000000 ||
        accuracy < 1 ||
        accuracy > 10000 ||
        (live &&
            (tail.single < 0 || tail.single > LabPositionHistory.maxAgeMs))) {
      throw const FormatException('Position bounds');
    }
    if (_remoteStream != null && _remoteStream!.incarnationId != incarnation) {
      throw const FormatException('Position incarnation');
    }
    if (!live && !_available.contains(id) && record(id) == null) return false;
    _remoteStream ??= LedgerStreamId(
      originId: author,
      incarnationId: incarnation,
    );
    final point = LedgerPoint(
      key: LedgerPointKey(stream: _remoteStream!, pointId: id),
      segmentId: 0,
      timeOffsetMs: time,
      latE7: lat,
      lonE7: lon,
      accuracyDm: accuracy,
      state: 0,
    );
    final seenLive =
        _legacyLivePoints[id] ??
        (_live?.point.key == point.key ? _live!.point : null);
    if (seenLive != null && seenLive != point) {
      throw const FormatException('Position conflict');
    }
    if (!live) {
      _legacyLivePoints.remove(id);
      return _insertRemote(point);
    }
    final existing = record(id);
    if (existing != null && existing != point) {
      throw const FormatException('Position conflict');
    }
    // A replay of the latest ID, including on a fresh socket, cannot reset age.
    if (_live != null && id <= _live!.point.key.pointId) return false;
    if (existing == null && id <= LabSyntheticHistory.capacity) {
      _legacyLivePoints[id] = point;
    }
    _live = (point: point, ageAtReceiptMs: tail.single, receivedAtMs: nowMs());
    return true;
  }

  /// Returns whether the accepted frame changed diagnostic counters.
  bool receive(String frame) {
    if (!_online || frame.length > frameLimit || !frame.startsWith(_prefix)) {
      return false;
    }
    final fields = frame.substring(_prefix.length).split(':');
    final gps = local is LabPositionHistory;
    if (fields.length < 3 || !_incarnation.hasMatch(fields[1])) {
      if (gps) throw const FormatException('Position header');
      return false;
    }
    final incarnation = fields[1];
    if (gps) {
      switch (fields[0]) {
        case 'L':
        case 'R':
          return _receivePosition(fields[0], incarnation, fields);
        case 'I':
          if (fields.length == 3 && _receiveInventory(incarnation, fields[2])) {
            return true;
          }
          throw const FormatException('Position inventory');
        case 'Q':
          if (fields.length != 3 ||
              incarnation != local.stream.incarnationId ||
              !_receiveRequest(fields[2])) {
            throw const FormatException('Position request');
          }
          return false;
        default:
          throw const FormatException('Position kind');
      }
    }
    switch (fields[0]) {
      case 'I' when fields.length == 3:
        return _receiveInventory(incarnation, fields[2]);
      case 'Q'
          when fields.length == 3 && incarnation == local.stream.incarnationId:
        _receiveRequest(fields[2]);
      case 'R'
          when _hasInventory &&
              fields.length == 4 &&
              incarnation == _remoteStream?.incarnationId:
        return _receiveRecord(fields[2], fields[3]);
    }
    return false;
  }

  bool _receiveInventory(String incarnation, String encoded) {
    if (_remoteStream != null && _remoteStream!.incarnationId != incarnation) {
      return false;
    }
    if (encoded.length != 88) return false;
    final Uint8List inventory;
    try {
      inventory = base64Decode(encoded);
    } on FormatException {
      return false;
    }
    if (inventory.length != LabSyntheticHistory.capacity ~/ 8) return false;
    final wasConverged = _hasInventory && _missing.isEmpty;
    _remoteStream ??= LedgerStreamId(
      originId: author,
      incarnationId: incarnation,
    );
    _hasInventory = true;
    _available.clear();
    _missing.clear();
    for (var id = 1; id <= LabSyntheticHistory.capacity; id++) {
      if ((inventory[(id - 1) ~/ 8] & (1 << ((id - 1) % 8))) == 0) continue;
      _available.add(id);
      if (record(id) == null) _missing.add(id);
    }
    _requests.retainAll(_missing);
    if (wasConverged && _missing.isNotEmpty) _startedAt = nowMs();
    if (_missing.isEmpty && !wasConverged) _elapsed = nowMs() - _startedAt;
    return true;
  }

  bool _receiveRequest(String body) {
    final ids = body.split(',');
    if (ids.length > batchSize) return false;
    final parsed = ids.map(_parseId).toSet();
    if (parsed.contains(null) || parsed.length != ids.length) return false;
    if (_replies.isEmpty) {
      _replies.addAll(
        parsed.cast<int>().where(
          (id) => local._points.containsKey(
            LedgerPointKey(stream: local.stream, pointId: id),
          ),
        ),
      );
    }
    return true;
  }

  bool _receiveRecord(String rawId, String rawState) {
    final id = _parseId(rawId);
    final state = int.tryParse(rawState);
    if (id == null ||
        state == null ||
        state < 0 ||
        state > 3 ||
        '$state' != rawState) {
      return false;
    }
    final existing = record(id);
    if (existing == null && !_available.contains(id)) return false;
    return _insertRemote(_point(_remoteStream!, id, state));
  }

  bool _insertRemote(LedgerPoint incoming) {
    final id = incoming.key.pointId;
    final existing = record(id);
    if (existing == incoming) {
      _duplicates = min(_duplicates + 1, 0x7fffffff);
    } else if (existing != null) {
      // Keep the first conflicting variant per identity. Replays cannot grow the archive.
      if (!_conflictedIds.add(id)) return false;
      _remote.insert(incoming);
    } else {
      _remote.insert(incoming);
      _requests.remove(id);
      if (_missing.remove(id) && _missing.isEmpty) {
        _elapsed = nowMs() - _startedAt;
      }
    }
    return true;
  }

  final _conflictedIds = <int>{};

  static int? _parseId(String raw) {
    final id = int.tryParse(raw);
    return id != null &&
            id >= 1 &&
            id <= LabSyntheticHistory.capacity &&
            '$id' == raw
        ? id
        : null;
  }
}
