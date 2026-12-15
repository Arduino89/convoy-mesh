import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'ledger_foundation.dart';
import 'outing_ledger.dart';

const outingArchiveEnabled = bool.fromEnvironment('CONVOY_OUTING_ARCHIVE');

/// Per-outing writer for the local encrypted journal. The platform serializes
/// SQLite transactions off the UI thread. A response means a local commit only.
final class OutingArchive {
  OutingArchive._(this._onChange);

  static const _channel = MethodChannel('convoy_mesh/outing_archive');
  static const _maxPending = 32;
  static const _writeTimeout = Duration(seconds: 8);
  final void Function() _onChange;
  int? _scope;
  int _nextSequence = 1;
  Future<void> _tail = Future.value();
  int _pending = 0;
  bool _failed = false;
  bool _saturated = false;
  bool get failed => _failed || _saturated;
  bool get saving => _pending != 0;

  static OutingArchive start(OutingLedger ledger, void Function() onChange) {
    final archive = OutingArchive._(onChange);
    archive._enqueue(() async {
      archive._scope = await _channel
          .invokeMethod<int>('begin', {'data': _encode(ledger.archiveHeader)})
          .timeout(_writeTimeout);
      if (archive._scope == null) throw StateError('Missing archive scope');
    });
    return archive;
  }

  static Future<({OutingLedger ledger, OutingArchive archive})?> restore(
    void Function() onChange,
  ) async {
    final reply = await _channel.invokeMapMethod<String, Object?>('latest');
    if (reply == null) return null;
    final scope = reply['scope'];
    final entries = reply['entries'];
    if (scope is! int ||
        scope < 1 ||
        scope > 20 ||
        entries is! List ||
        entries.isEmpty ||
        entries.length > 6001) {
      throw const FormatException('Archive response');
    }
    Object? decode(Object? entry) {
      if (entry is! Uint8List || entry.isEmpty || entry.length > 256) {
        throw const FormatException('Archive entry');
      }
      return jsonDecode(utf8.decode(entry));
    }

    final header = decode(entries.first);
    if (header is! List) throw const FormatException('Archive header');
    return (
      ledger: OutingLedger.restore(
        header.cast<Object?>(),
        entries.skip(1).map(decode),
      ),
      archive: OutingArchive._(onChange)
        .._scope = scope
        .._nextSequence = entries.length,
    );
  }

  void append(LedgerPoint point) => _write([
    1,
    point.key.pointId,
    point.segmentId,
    point.timeOffsetMs,
    point.latE7,
    point.lonE7,
    point.accuracyDm,
  ]);
  void clear() => _write(const [0]);

  void _write(List<int> event) {
    final data = _encode(event);
    _enqueue(() async {
      final sequence = _nextSequence;
      Future<int?> commit() => _channel
          .invokeMethod<int>('append', {
            'scope': _scope,
            'sequence': sequence,
            'data': data,
          })
          .timeout(_writeTimeout);
      int? receipt;
      try {
        receipt = await commit();
      } on TimeoutException {
        // A timeout cannot tell whether SQLite already committed.
        receipt = await commit();
      }
      if (receipt != sequence) throw StateError('Wrong archive receipt');
      _nextSequence++;
    });
  }

  void _enqueue(Future<void> Function() operation) {
    if (failed) return;
    if (_pending == _maxPending) {
      _saturated = true;
      _onChange();
      return;
    }
    _pending++;
    _tail = _tail.then((_) async {
      try {
        if (!_failed) await operation();
      } catch (_) {
        _failed = true;
      } finally {
        _pending--;
        _onChange();
      }
    });
  }

  static Uint8List _encode(Object event) =>
      Uint8List.fromList(utf8.encode(jsonEncode(event)));
}
