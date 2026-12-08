part of 'synthetic_replica.dart';

/// Codec for the opt-in lab pilot. Its smaller per-author limit bounds one
/// sparse inventory frame independently of the size of the generic ledger.
abstract final class SyntheticReplicaWire {
  static const authorLimit = 32;
  static const messageLimit = 6144;
  static const _maxInt = 0x7fffffff;

  static String encode(ReplicaContact contact, ReplicaFrame frame) {
    if (!contact.active ||
        !identical(frame.link, contact.link) ||
        frame.sender != contact.replica.member ||
        (frame is ReplicaData && !frame.points.every(contact.replica._valid))) {
      throw const FormatException('Synthetic frame binding');
    }
    final encoded = jsonEncode(switch (frame) {
      ReplicaPossession() => [
        'H',
        frame.page,
        frame.author,
        frame.full,
        _optionalKey(frame.auditAfter),
        for (final window in frame.windows)
          [
            window.page.stream.incarnationId,
            window.page.startPointId,
            _bitmap(window.page),
            _digestText(window.digest),
          ],
      ],
      ReplicaOffer() => [
        'O',
        frame.page,
        _optionalKey(frame.auditThrough),
        for (final e in frame.entries.entries)
          [_key(e.key), _digestText(e.value)],
      ],
      ReplicaWant() => ['W', frame.page, ...frame.keys.map(_key)],
      ReplicaData() => [
        'D',
        frame.page,
        for (final p in frame.points)
          [_key(p.key), p.segmentId, p.timeOffsetMs, p.state],
      ],
    });
    // The encoder and decoder apply the same scope, shape and value limits.
    _decode(contact, encoded);
    return encoded;
  }

  /// Call only after transport authentication and experiment negotiation.
  static ReplicaFrame decode(ReplicaContact contact, String encoded) {
    if (!contact.active) {
      throw const FormatException('Inactive synthetic binding');
    }
    return _decode(contact, encoded);
  }

  static ReplicaFrame _decode(ReplicaContact contact, String encoded) {
    if (encoded.isEmpty ||
        encoded.length > messageLimit ||
        encoded.codeUnits.any((byte) => byte < 32 || byte > 126)) {
      throw const FormatException('Synthetic message bounds');
    }
    var depth = 0;
    for (final byte in encoded.codeUnits) {
      if (byte == 91) depth++;
      if (byte == 93) depth--;
      if (depth > 4 || depth < 0 || byte == 123 || byte == 125) {
        throw const FormatException('Synthetic message nesting');
      }
    }
    final row = _list(jsonDecode(encoded), 2, authorLimit + 5);
    final round = _integer(row[1], 1, _maxInt);
    return switch (row[0]) {
      'H' => _readHave(contact, round, row),
      'O' => _readOffer(contact, round, row),
      'W' => _readWant(contact, round, row),
      'D' => _readData(contact, round, row),
      _ => throw const FormatException('Synthetic frame kind'),
    };
  }

  static List<Object> _key(LedgerPointKey key) => [
    key.stream.originId,
    key.stream.incarnationId,
    key.pointId,
  ];

  static List<Object>? _optionalKey(LedgerPointKey? key) =>
      key == null ? null : _key(key);

  static String _digestText(Digest digest) => base64Url.encode(digest.bytes);

  static String _bitmap(LedgerInventoryPage page) {
    final bitmap = List.filled(32, 0);
    for (final point in page.presentPointIds) {
      final offset = point - page.startPointId;
      bitmap[offset ~/ 8] |= 1 << (offset % 8);
    }
    return base64Url.encode(bitmap);
  }

  static LedgerPointKey _readKey(ReplicaContact contact, Object? value) {
    final row = _list(value, 3, 3);
    return LedgerPointKey(
      stream: LedgerStreamId(
        originId: _author(contact, row[0]),
        incarnationId: _incarnation(row[1]),
      ),
      pointId: _integer(row[2], 1, _maxInt),
    );
  }

  static String _label(Object? value) {
    if (value is String && SyntheticLedgerReplica._label.hasMatch(value)) {
      return value;
    }
    throw const FormatException('Synthetic label');
  }

  static final _incarnationPattern = RegExp(r'^synth-[0-9a-f]{16}$');

  static String _incarnation(Object? value) {
    if (value is String && _incarnationPattern.hasMatch(value)) return value;
    throw const FormatException('Synthetic experiment incarnation');
  }

  static String _author(ReplicaContact contact, Object? value) {
    final label = _label(value);
    if (!contact.link.authors.contains(label)) {
      throw const FormatException('Synthetic author scope');
    }
    return label;
  }

  static int _integer(Object? value, int min, int max) {
    if (value is int && value >= min && value <= max) return value;
    throw const FormatException('Synthetic integer');
  }

  static List<dynamic> _list(Object? value, int min, int max) {
    if (value is List && value.length >= min && value.length <= max) {
      return value;
    }
    throw const FormatException('Synthetic list');
  }

  static List<int> _bytes(Object? value) {
    if (value is! String || value.length != 44) {
      throw const FormatException('Synthetic bytes');
    }
    final bytes = base64Url.decode(value);
    if (bytes.length != 32 || base64Url.encode(bytes) != value) {
      throw const FormatException('Synthetic bytes');
    }
    return bytes;
  }

  static ReplicaPossession _readHave(
    ReplicaContact contact,
    int round,
    List<dynamic> row,
  ) {
    _list(row, 5, authorLimit + 5);
    final author = _author(contact, row[2]);
    final full = row[3];
    if (full is! bool) throw const FormatException('Synthetic capacity');
    final after = row[4] == null ? null : _readKey(contact, row[4]);
    if (after != null && after.stream.originId != author) {
      throw const FormatException('Synthetic audit scope');
    }
    final windows = <({LedgerInventoryPage page, Digest digest})>[];
    final seen = <(LedgerStreamId, int)>{};
    var points = 0;
    for (final encoded in row.skip(5)) {
      final window = _list(encoded, 4, 4);
      final stream = LedgerStreamId(
        originId: author,
        incarnationId: _incarnation(window[0]),
      );
      final start = _integer(window[1], 0, _maxInt - 255);
      final bitmap = _bytes(window[2]);
      final ids = [
        for (var i = 0; i < 256; i++)
          if ((bitmap[i ~/ 8] & (1 << (i % 8))) != 0) start + i,
      ];
      points += ids.length;
      if (start % 256 != 0 ||
          !seen.add((stream, start)) ||
          ids.isEmpty ||
          ids.first == 0 ||
          points > authorLimit) {
        throw const FormatException('Synthetic inventory');
      }
      windows.add((
        page: LedgerInventoryPage(
          stream: stream,
          startPointId: start,
          pageSize: 256,
          presentPointIds: ids,
        ),
        digest: Digest(_bytes(window[3])),
      ));
    }
    if (full != (points == authorLimit)) {
      throw const FormatException('Synthetic inventory capacity');
    }
    return ReplicaPossession._(
      contact,
      round,
      author,
      full,
      after,
      windows,
      incoming: true,
    );
  }

  static ReplicaOffer _readOffer(
    ReplicaContact contact,
    int round,
    List<dynamic> row,
  ) {
    _list(row, 4, 3 + ReplicaContact.pageSize);
    final audit = row[2] == null ? null : _readKey(contact, row[2]);
    final entries = <LedgerPointKey, Digest>{};
    for (final value in row.skip(3)) {
      final entry = _list(value, 2, 2);
      final key = _readKey(contact, entry[0]);
      if (entries.containsKey(key)) {
        throw const FormatException('Synthetic duplicate key');
      }
      entries[key] = Digest(_bytes(entry[1]));
    }
    if (audit != null && !entries.containsKey(audit)) {
      throw const FormatException('Synthetic audit key');
    }
    return ReplicaOffer._(
      contact,
      round,
      entries,
      auditThrough: audit,
      incoming: true,
    );
  }

  static ReplicaWant _readWant(
    ReplicaContact contact,
    int round,
    List<dynamic> row,
  ) {
    _list(row, 2, 2 + ReplicaContact.pageSize);
    final keys = row.skip(2).map((value) => _readKey(contact, value)).toList();
    if (keys.toSet().length != keys.length) {
      throw const FormatException('Synthetic duplicate key');
    }
    return ReplicaWant._(contact, round, keys, incoming: true);
  }

  static ReplicaData _readData(
    ReplicaContact contact,
    int round,
    List<dynamic> row,
  ) {
    _list(row, 2, 2 + ReplicaContact.pageSize * 2);
    final points = <LedgerPoint>[];
    for (final value in row.skip(2)) {
      final point = _list(value, 4, 4);
      points.add(
        LedgerPoint(
          key: _readKey(contact, point[0]),
          segmentId: _integer(point[1], 0, _maxInt),
          timeOffsetMs: _integer(point[2], 0, _maxInt),
          latE7: 0,
          lonE7: 0,
          accuracyDm: 0,
          state: _integer(point[3], 0, 3),
        ),
      );
    }
    return ReplicaData._(contact, round, points, incoming: true);
  }
}
