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

  int generate(int quantity) {
    final previous = count;
    final end = min(previous + quantity, capacity);
    for (var id = previous + 1; id <= end; id++) {
      _points.insert(_point(stream, id, id % 4));
      _inventory[(id - 1) ~/ 8] |= 1 << ((id - 1) % 8);
    }
    return count - previous;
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
  static const batchSize = 8;
  static const frameLimit = 128;
  static const _retryMs = 2000;
  static final _incarnation = RegExp(r'^[0-9a-f]{32}$');

  final LabSyntheticHistory local;
  final String author;
  final int Function() nowMs;
  final _remote = ReferenceLedger();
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

  String? nextFrame() {
    if (!_online) return null;
    final incarnation = local.stream.incarnationId;
    if (_lastAdvertised == -1 ||
        (_hasInventory && _lastAdvertised != local.count)) {
      _lastAdvertised = local.count;
      return '${prefix}I:$incarnation:${base64Encode(local._inventory)}';
    }
    if (_replies.isNotEmpty) {
      final id = _replies.removeAt(0);
      final point = local._points.pointFor(
        LedgerPointKey(stream: local.stream, pointId: id),
      )!;
      return '${prefix}R:$incarnation:$id:${point.state}';
    }
    if (!_hasInventory || _missing.isEmpty) return null;
    if (_requests.isNotEmpty && nowMs() - _requestedAt < _retryMs) return null;
    _requests
      ..clear()
      ..addAll(_missing.take(batchSize));
    _requestedAt = nowMs();
    return '${prefix}Q:${_remoteStream!.incarnationId}:${_requests.join(',')}';
  }

  /// Returns whether the accepted frame changed diagnostic counters.
  bool receive(String frame) {
    if (!_online || frame.length > frameLimit || !frame.startsWith(prefix)) {
      return false;
    }
    final fields = frame.substring(prefix.length).split(':');
    if (fields.length < 3 || !_incarnation.hasMatch(fields[1])) return false;
    final incarnation = fields[1];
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

  void _receiveRequest(String body) {
    final ids = body.split(',');
    if (ids.length > batchSize || _replies.isNotEmpty) return;
    final parsed = ids.map(_parseId).toSet();
    if (parsed.contains(null) || parsed.length != ids.length) return;
    _replies.addAll(parsed.cast<int>().where((id) => id <= local.count));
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
    final incoming = _point(_remoteStream!, id, state);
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
