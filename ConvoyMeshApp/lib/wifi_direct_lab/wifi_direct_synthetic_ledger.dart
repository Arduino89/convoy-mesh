import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../ledger/ledger_foundation.dart';
import '../ledger/synthetic_replica.dart';
import 'wifi_direct_lab_models.dart';
import 'wifi_direct_lab_pairing.dart';

enum LabLedgerSlot { a, b, c, d }

String _author(LabLedgerSlot slot) => 'synth-${slot.name}';
int _mask(Iterable<LabLedgerSlot> slots) =>
    slots.fold(0, (mask, slot) => mask | (1 << slot.index));

/// Explicit opt-in for one in-memory experiment, independent of any socket.
/// Only this synthetic generator can write local records.
final class WifiDirectSyntheticLedger {
  WifiDirectSyntheticLedger._(this.slot, this._code, this.nowMs, int leaseMs)
    : _replica = SyntheticLedgerReplica(
        group: 'synth-$_code',
        member: _author(slot),
        members: LabLedgerSlot.values.map(_author).toSet(),
        nowMs: nowMs,
        leaseMs: leaseMs,
        pointsPerAuthor: SyntheticReplicaWire.authorLimit,
      ),
      _stream = LedgerStreamId(
        originId: _author(slot),
        incarnationId:
            'synth-${WifiDirectLabPairing.newCode().substring(0, 16)}',
      );

  static WifiDirectSyntheticLedger? start({
    bool optedIn = false,
    required LabLedgerSlot slot,
    required String code,
    required int Function() nowMs,
    int leaseMs = 30 * 60 * 1000,
  }) {
    if (!optedIn ||
        !WifiDirectLabPairing.isCode(code) ||
        leaseMs < 1 ||
        leaseMs > 30 * 60 * 1000) {
      return null;
    }
    return WifiDirectSyntheticLedger._(slot, code, nowMs, leaseMs);
  }

  final LabLedgerSlot slot;
  final String _code;
  final int Function() nowMs;
  final SyntheticLedgerReplica _replica;
  final LedgerStreamId _stream;
  final _revoked = <LabLedgerSlot>{};
  final _writers = <String, String>{};
  final _encounters = <LabLedgerSlot, WifiDirectLedgerEncounter>{};
  final _usedProof = Expando<bool>();
  int _last = 0;
  int _segment = 0;

  bool get active {
    if (_replica.active) return true;
    _closeEncounters();
    return false;
  }

  List<LedgerPoint> get syntheticHistory =>
      active ? _replica.history : const [];
  int get conflicts => active ? _replica.conflicts.length : 0;
  bool get localFull => active && _replica.fullAuthors.contains(_author(slot));
  Map<LabLedgerSlot, Set<String>> get contacts => {
    if (active)
      for (final entry in _encounters.entries)
        if (entry.value.ready) entry.key: entry.value._contact!.link.authors,
  };

  /// Carry capability in the existing opaque 24-byte invite nonce.
  /// P3 keeps 128 fresh random bits. The tag is tied to this invite key/role.
  List<int> inviteNonce(List<int> nonce, String binding) => [
    ...nonce.take(16),
    ..._inviteTag(nonce.take(16), binding, slot),
  ];

  LabLedgerSlot? invitePeer(List<int> nonce, String binding) {
    if (!active || nonce.length != 24) return null;
    for (final member in _eligible) {
      final tag = _inviteTag(nonce.take(16), binding, member);
      var diff = 0;
      for (var i = 0; i < tag.length; i++) {
        diff |= tag[i] ^ nonce[16 + i];
      }
      if (diff == 0) return member;
    }
    return null;
  }

  List<int> _inviteTag(
    Iterable<int> random,
    String binding,
    LabLedgerSlot member,
  ) => Hmac(sha256, ascii.encode(_code))
      .convert([
        ...utf8.encode('Convoy P3 invite v1:$binding:${member.index}:'),
        ...random,
      ])
      .bytes
      .take(8)
      .toList();

  ReplicaInsert append({bool breakBefore = false}) {
    if (!active) return ReplicaInsert.rejected;
    final id = _last + (breakBefore ? 2 : 1);
    final segment = _segment + (breakBefore ? 1 : 0);
    final result = _replica.append(
      LedgerPoint(
        key: LedgerPointKey(stream: _stream, pointId: id),
        segmentId: segment,
        timeOffsetMs: id * 5000,
        latE7: 0,
        lonE7: 0,
        accuracyDm: 0,
        state: id % 4,
      ),
    );
    if (result == ReplicaInsert.inserted) {
      _last = id;
      _segment = segment;
    }
    return result;
  }

  Iterable<LabLedgerSlot> get _eligible =>
      LabLedgerSlot.values.where((member) => !_revoked.contains(member));

  /// The calling LAB must have explicitly identified a P3 test peer on an
  /// authorized socket. Unknown/legacy capability gets no P3 traffic.
  WifiDirectLedgerEncounter? attach({
    required LabLedgerSlot expectedPeer,
    required WifiDirectLabPairing pairing,
    bool peerP3OptInConfirmed = false,
  }) {
    if (!active ||
        !peerP3OptInConfirmed ||
        !pairing.verified ||
        pairing.remoteNode == null ||
        expectedPeer == slot ||
        _revoked.contains(expectedPeer) ||
        _encounters.containsKey(expectedPeer) ||
        _usedProof[pairing] == true) {
      return null;
    }
    _usedProof[pairing] = true;
    return _encounters[expectedPeer] = WifiDirectLedgerEncounter._(
      this,
      expectedPeer,
      pairing,
    );
  }

  void _closeEncounters() {
    for (final encounter in _encounters.values.toList()) {
      encounter.disconnect();
    }
  }

  void revoke(LabLedgerSlot author) {
    _revoked.add(author);
    _writers.remove(_author(author));
    _closeEncounters();
    _replica.revoke(_author(author));
  }

  void stop() {
    _closeEncounters();
    _replica.stop();
    _writers.clear();
  }
}

/// One verified LAB pairing per explicitly opted-in synthetic encounter.
final class WifiDirectLedgerEncounter {
  WifiDirectLedgerEncounter._(this.experiment, this.peer, this._proof)
    : _openedAt = experiment.nowMs();

  static const prefix = 'LABP3:';
  static const _hello = '${prefix}1:H:';
  static const _fragment = '${prefix}1:F:';
  static const _chunk = 384;
  static const wireLimit = WifiDirectSyntheticFrame.maxWireBytes + 70;
  static const _timeoutMs = 10000;
  static final _fragmentHeader = RegExp(
    r'^([0-9]{1,9}):([0-9]{1,2}):([0-9]{1,2}):(.+)$',
  );

  final WifiDirectSyntheticLedger experiment;
  final LabLedgerSlot peer;
  final WifiDirectLabPairing _proof;
  final int _openedAt;
  bool _helloSent = false;
  ReplicaContact? _contact;
  ReplicaPossession? _announcement;
  ReplicaWant? _wantReply;
  ReplicaData? _dataReply;
  String? _out;
  int _outOffset = 0;
  int _outNumber = 0;
  final _in = StringBuffer();
  int _inNumber = 0;
  int _inPart = 0;
  int _inCount = 0;
  int? _inStartedAt;

  bool get active =>
      experiment.active &&
      _proof.verified &&
      identical(experiment._encounters[peer], this);
  bool get peerVerified => active && _contact?.active == true;
  bool get ready => _helloSent && peerVerified;

  void disconnect() {
    if (identical(experiment._encounters[peer], this)) {
      experiment._encounters.remove(peer);
    }
    _contact?.close();
    _contact = null;
    _announcement = null;
    _wantReply = null;
    _dataReply = null;
    _out = null;
    _in.clear();
    _inStartedAt = null;
  }

  bool _current() {
    if (!active) return false;
    final now = experiment.nowMs();
    final pending = _inStartedAt;
    if ((_contact == null && now - _openedAt >= _timeoutMs) ||
        (pending != null && now - pending >= _timeoutMs) ||
        _contact?.expirePending(_timeoutMs) == true) {
      disconnect();
      return false;
    }
    return true;
  }

  /// A pacing tick can advertise a single author. No manifest or backlog is
  /// queued, and a pending reply always has precedence.
  bool announceNextAuthor() {
    if (!_current() || !ready || _announcement != null) return false;
    _announcement = _contact!.nextPossession();
    return _announcement != null;
  }

  /// Use an existing authenticated socket's sendJsonLine with this result.
  /// A failed write retires this encounter. Serialize calls with the LAB pump.
  String? nextLine() {
    if (!_current()) return null;
    if (!_helloSent) {
      _helloSent = true;
      return _proof.seal(
        '$_hello${jsonEncode([_helloTag(outgoing: true), experiment.slot.index, peer.index, _mask(experiment._eligible), experiment._stream.incarnationId])}',
      );
    }
    final contact = _contact;
    if (contact == null) return null;
    if (_out == null) {
      final frame = _nextFrame(contact);
      if (frame == null) return null;
      try {
        _out = SyntheticReplicaWire.encode(contact, frame);
      } on FormatException {
        disconnect();
        return null;
      }
      _outOffset = 0;
      _outNumber++;
    }
    final message = _out!;
    if (_outNumber > 999999999) {
      disconnect();
      return null;
    }
    final count = (message.length + _chunk - 1) ~/ _chunk;
    final part = _outOffset ~/ _chunk;
    final end = (_outOffset + _chunk).clamp(0, message.length);
    final line = _proof.seal(
      '$_fragment$_outNumber:$part:$count:${message.substring(_outOffset, end)}',
    );
    _outOffset = end;
    if (end == message.length) _out = null;
    return line;
  }

  ReplicaFrame? _nextFrame(ReplicaContact contact) {
    if (_dataReply case final data?) {
      _dataReply = null;
      return data;
    }
    if (_wantReply case final want?) {
      _wantReply = null;
      return want;
    }
    if (_announcement case final have?) {
      _announcement = null;
      return have;
    }
    return contact.nextDeltaOffer();
  }

  /// Consume an authenticated line once, through the existing LAB pairing.
  /// The isolated adapter does not handle or route bilateral LAB traffic.
  bool receiveLine(String line) {
    if (!_current()) return false;
    if (line.length > wireLimit || line.codeUnits.any((byte) => byte > 127)) {
      disconnect();
      return false;
    }
    try {
      final payload = _proof.receive(line).payload;
      return payload != null && receiveVerifiedPayload(_proof, payload);
    } on FormatException {
      disconnect();
      return false;
    }
  }

  /// The controller passes only payload already accepted by pairing.receive.
  bool receiveVerifiedPayload(WifiDirectLabPairing proof, String payload) {
    if (!identical(proof, _proof) ||
        !_current() ||
        !payload.startsWith(prefix)) {
      return false;
    }
    try {
      if (payload.length > wireLimit - 69 ||
          payload.codeUnits.any((byte) => byte > 127)) {
        throw const FormatException('Synthetic frame limit');
      }
      if (payload.startsWith(_hello)) {
        _receiveHello(payload.substring(_hello.length));
      } else if (ready && payload.startsWith(_fragment)) {
        _receiveFragment(payload.substring(_fragment.length));
      } else {
        throw const FormatException('Synthetic protocol version or state');
      }
      return true;
    } on FormatException {
      disconnect();
      return false;
    }
  }

  String _helloTag({required bool outgoing}) {
    final key = _proof.deriveAeadKey(outgoing: outgoing);
    try {
      return Hmac(
        sha256,
        ascii.encode(experiment._code),
      ).convert(key).toString().substring(0, 32);
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  void _receiveHello(String encoded) {
    // Limit JSON shape before decode.
    if (_contact != null ||
        encoded.length > 96 ||
        !RegExp(
          r'^\["[a-f0-9]{32}",[0-3],[0-3],(?:[1-9]|1[0-5]),"synth-[a-f0-9]{16}"\]$',
        ).hasMatch(encoded)) {
      throw const FormatException('Synthetic hello');
    }
    final [tag, from, to, mask, writer] =
        (jsonDecode(encoded) as List<dynamic>);
    if (tag != _helloTag(outgoing: false) ||
        from != peer.index ||
        to != experiment.slot.index ||
        (mask as int) & (1 << peer.index) == 0) {
      throw const FormatException('Synthetic hello scope');
    }
    final author = _author(peer);
    final known = experiment._writers[author];
    if (known != null && known != writer) {
      throw const FormatException('Synthetic slot collision');
    }
    final authors = {
      for (final slot in experiment._eligible)
        if (mask & (1 << slot.index) != 0) _author(slot),
    };
    final link = SyntheticLedgerLink(
      experiment._replica.group,
      _author(experiment.slot),
      _author(peer),
      authors,
    );
    _contact = experiment._replica.attach(link);
    if (_contact == null) {
      throw const FormatException('Synthetic contact refused');
    }
    experiment._writers[author] = writer as String;
  }

  void _receiveFragment(String encoded) {
    final parts = _fragmentHeader.firstMatch(encoded);
    if (parts == null) throw const FormatException('Synthetic fragment header');
    final serial = int.parse(parts[1]!);
    final part = int.parse(parts[2]!);
    final count = int.parse(parts[3]!);
    final bytes = parts[4]!;
    if (serial != _inNumber + 1 ||
        part != _inPart ||
        count < 1 ||
        count > SyntheticReplicaWire.messageLimit ~/ _chunk ||
        part >= count ||
        (_inPart > 0 && count != _inCount) ||
        bytes.length > _chunk ||
        (part < count - 1 && bytes.length != _chunk) ||
        _in.length + bytes.length > SyntheticReplicaWire.messageLimit) {
      throw const FormatException('Synthetic fragmented message');
    }
    if (_inPart == 0) {
      _inCount = count;
      _inStartedAt = experiment.nowMs();
    }
    _in.write(bytes);
    _inPart++;
    if (_inPart == _inCount) {
      final frame = SyntheticReplicaWire.decode(_contact!, _in.toString());
      _in.clear();
      _inNumber = serial;
      _inPart = _inCount = 0;
      _inStartedAt = null;
      _receiveFrame(frame);
    }
  }

  void _receiveFrame(ReplicaFrame frame) {
    final contact = _contact!;
    switch (frame) {
      case final ReplicaPossession have:
        if (!contact.receivePossession(have)) {
          throw const FormatException('Synthetic HAVE');
        }
      case final ReplicaOffer offer:
        final want = contact.receiveOffer(offer);
        if (want == null || _wantReply != null) {
          throw const FormatException('Synthetic OFFER');
        }
        _wantReply = want;
      case final ReplicaWant want:
        final data = contact.receiveWant(want);
        if (data == null) throw const FormatException('Synthetic WANT');
        if (want.keys.isNotEmpty) {
          if (_dataReply != null) {
            throw const FormatException('Synthetic reply queue');
          }
          _dataReply = data;
        }
      case final ReplicaData data:
        final authors = <String, String>{};
        for (final point in data.points) {
          final author = point.originId;
          final writer = point.stream.incarnationId;
          final known = authors[author] ?? experiment._writers[author];
          if (known != null && known != writer ||
              author == _author(experiment.slot) &&
                  writer != experiment._stream.incarnationId) {
            throw const FormatException('Synthetic slot collision');
          }
          authors[author] = writer;
        }
        final accepted = contact.receiveData(data);
        if (accepted == null) throw const FormatException('Synthetic DATA');
        for (var i = 0; i < accepted.length; i++) {
          if (accepted[i] == ReplicaInsert.inserted) {
            final point = data.points[i];
            experiment._writers[point.originId] = point.stream.incarnationId;
          }
        }
    }
  }
}
