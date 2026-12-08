import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'ledger_foundation.dart';

part 'synthetic_replica_wire.dart';

enum ReplicaInsert { inserted, duplicate, conflict, unavailable, rejected }

/// An encounter binding supplied by a trusted *simulated* transport. Allocate
/// one per connection and pass it to both endpoints. Never reuse it on rejoin.
final class SyntheticLedgerLink {
  SyntheticLedgerLink(this.group, this.first, this.second, Set<String> authors)
    : authors = Set.unmodifiable(authors) {
    if (authors.length > 20) throw ArgumentError('Synthetic author bounds');
  }

  /// Models the verified intersection on a single simulated encounter.
  static SyntheticLedgerLink? negotiate(
    SyntheticLedgerReplica first,
    SyntheticLedgerReplica second,
  ) {
    if (!first.active ||
        !second.active ||
        first.group != second.group ||
        first.member == second.member ||
        !first._allows(second.member) ||
        !second._allows(first.member)) {
      return null;
    }
    return SyntheticLedgerLink(first.group, first.member, second.member, {
      for (final author in first._members)
        if (first._allows(author) && second._allows(author)) author,
    });
  }

  final String group;
  final String first;
  final String second;
  final Set<String> authors;
  final _endpoints = <ReplicaContact>[];
  bool _retired = false;

  void retire() {
    _retired = true;
    for (final contact in _endpoints) {
      contact._detach();
    }
    _endpoints.clear();
  }

  String? _peerOf(String member) => member == first
      ? second
      : member == second
      ? first
      : null;
}

sealed class ReplicaFrame {
  ReplicaFrame._(ReplicaContact contact, this.page, {bool incoming = false})
    : link = contact.link,
      sender = incoming ? contact.peer : contact.replica.member;
  final SyntheticLedgerLink link;
  final String sender;
  final int page;
}

final class ReplicaOffer extends ReplicaFrame {
  ReplicaOffer._(
    super.contact,
    super.page,
    Map<LedgerPointKey, Digest> entries, {
    this.auditThrough,
    super.incoming,
  }) : entries = Map.unmodifiable(entries),
       super._();
  final Map<LedgerPointKey, Digest> entries;
  final LedgerPointKey? auditThrough;
}

final class ReplicaWant extends ReplicaFrame {
  ReplicaWant._(
    super.contact,
    super.page,
    Iterable<LedgerPointKey> keys, {
    super.incoming,
  }) : keys = List.unmodifiable(keys),
       super._();
  final List<LedgerPointKey> keys;
}

final class ReplicaData extends ReplicaFrame {
  ReplicaData._(
    super.contact,
    super.page,
    Iterable<LedgerPoint> points, {
    super.incoming,
  }) : points = List.unmodifiable(points),
       super._();
  final List<LedgerPoint> points;
}

/// A process-local, synthetic history replica. No live position, presence
/// projection, persistent ACK, real identifier or coordinate enters this path.
final class SyntheticLedgerReplica {
  SyntheticLedgerReplica({
    required this.group,
    required this.member,
    required Set<String> members,
    required this.nowMs,
    required int leaseMs,
    this.pointsPerAuthor = 512,
  }) : _members = Set.unmodifiable(members),
       _expiresAt = nowMs() + leaseMs {
    if (!_label.hasMatch(group) ||
        !members.contains(member) ||
        members.length > 20 ||
        members.any((id) => !_label.hasMatch(id)) ||
        leaseMs < 1 ||
        pointsPerAuthor < 1 ||
        pointsPerAuthor > 512) {
      throw ArgumentError('Synthetic replica bounds');
    }
  }

  static final _label = RegExp(r'^synth-[a-zA-Z0-9_-]{1,32}$');
  static const maxContacts = 4;
  final String group;
  final String member;
  final Set<String> _members;
  final int Function() nowMs;
  final int _expiresAt;
  final int pointsPerAuthor;
  final _revoked = <String>{};
  final _contacts = <String, ReplicaContact>{};
  var _ledger = ReferenceLedger();
  final _counts = <String, int>{};
  final _fullAuthors = <String>{};
  final _conflicts = <LedgerPointKey, LedgerConflict>{};
  final _versions = <LedgerPointKey, Digest>{};
  final _auditAfter = <String, LedgerPointKey>{};
  String? _lastAnnounced;

  /// Full means we can still inspect an existing key, but cannot admit new ones.
  bool _isFull(String author) => (_counts[author] ?? 0) >= pointsPerAuthor;

  List<LedgerPoint> _evidence(LedgerPointKey key) {
    final conflict = _conflicts[key];
    return conflict == null
        ? [_ledger.pointFor(key)!]
        : [conflict.existing, conflict.incoming];
  }

  bool _stopped = false;

  bool get expired => nowMs() >= _expiresAt;
  bool get active {
    if (!_stopped && expired) stop();
    return !_stopped;
  }

  List<LedgerPoint> get history => active
      ? List.unmodifiable(
          _ledger.points.where((p) => !_conflicts.containsKey(p.key)),
        )
      : const [];
  Set<LedgerPointKey> get conflicts =>
      active ? Set.unmodifiable(_conflicts.keys) : const {};
  Set<String> get fullAuthors =>
      active ? Set.unmodifiable(_fullAuthors) : const {};
  Set<String> get directPeers =>
      active ? Set.unmodifiable(_contacts.keys) : const {};

  bool _allows(String id) => _members.contains(id) && !_revoked.contains(id);

  ReplicaContact? attach(SyntheticLedgerLink link) {
    final peer = link._peerOf(member);
    if (!active ||
        link.group != group ||
        peer == null ||
        peer == member ||
        !_allows(peer) ||
        !link.authors.every(_allows) ||
        _contacts.containsKey(peer) ||
        _contacts.length >= maxContacts ||
        link._retired) {
      return null;
    }
    final contact = ReplicaContact._(this, link, peer);
    link._endpoints.add(contact);
    return _contacts[peer] = contact;
  }

  ReplicaInsert append(LedgerPoint observation) =>
      observation.originId == member
      ? _insert(observation)
      : ReplicaInsert.rejected;

  ReplicaInsert _insert(LedgerPoint point) {
    if (!active || !_allows(point.originId) || !_valid(point)) {
      return ReplicaInsert.rejected;
    }
    final existing = _ledger.pointFor(point.key);
    if (existing != null) {
      final retained = _evidence(point.key);
      if (retained.contains(point)) return ReplicaInsert.duplicate;
      // Keep at most two canonical versions, even at capacity. The pair is
      // evidence, not a winner. Union-and-truncate commutes for one identity.
      final ordered = [...retained, point]
        ..sort((a, b) => _canonicalPoint(a).compareTo(_canonicalPoint(b)));
      final pair = ordered.take(2).toList();
      _conflicts[point.key] = LedgerConflict(
        existing: pair[0],
        incoming: pair[1],
      );
      _versions[point.key] = _evidenceDigest(pair);
      return ReplicaInsert.conflict;
    }
    final count = _counts[point.originId] ?? 0;
    if (count >= pointsPerAuthor) {
      _fullAuthors.add(point.originId);
      return ReplicaInsert.unavailable;
    }
    _ledger.insert(point);
    _versions[point.key] = _evidenceDigest([point]);
    _counts[point.originId] = count + 1;
    if (_isFull(point.originId)) _fullAuthors.add(point.originId);
    return ReplicaInsert.inserted;
  }

  bool _valid(LedgerPoint p) =>
      _label.hasMatch(p.stream.incarnationId) &&
      p.key.pointId > 0 &&
      p.key.pointId <= 0x7fffffff &&
      p.segmentId >= 0 &&
      p.segmentId <= 0x7fffffff &&
      p.timeOffsetMs >= 0 &&
      p.timeOffsetMs <= 0x7fffffff &&
      p.latE7 == 0 &&
      p.lonE7 == 0 &&
      p.accuracyDm == 0 &&
      p.state >= 0 &&
      p.state <= 3;

  /// Applies a known local revocation. Retires encounters so outstanding pages
  /// from any carrier cannot expose or reintroduce the withdrawn author.
  void revoke(String author) {
    if (!active || !_allows(author)) return;
    if (author == member) {
      stop();
      return;
    }
    _revoked.add(author);
    _closeContacts();
    _ledger = ReferenceLedger()
      ..merge(_ledger.points.where((p) => p.originId != author));
    _counts.remove(author);
    _fullAuthors.remove(author);
    _conflicts.removeWhere((key, _) => key.stream.originId == author);
    _versions.removeWhere((key, _) => key.stream.originId == author);
    _auditAfter.remove(author);
  }

  void _closeContacts() {
    for (final contact in _contacts.values.toList()) {
      contact.close();
    }
  }

  void stop() {
    _stopped = true;
    _closeContacts();
    _ledger = ReferenceLedger();
    _counts.clear();
    _fullAuthors.clear();
    _conflicts.clear();
    _versions.clear();
    _auditAfter.clear();
    _lastAnnounced = null;
  }
}

String _canonicalPoint(LedgerPoint p) => jsonEncode([
  p.originId,
  p.stream.incarnationId,
  p.key.pointId,
  p.segmentId,
  p.timeOffsetMs,
  p.latE7,
  p.lonE7,
  p.accuracyDm,
  p.state,
]);

/// Content checking only. This is neither an origin signature nor evidence
/// of a conflict: quarantine requires two valid full records.
Digest syntheticPointDigest(LedgerPoint point) =>
    sha256.convert(utf8.encode(_canonicalPoint(point)));

Digest _evidenceDigest(List<LedgerPoint> evidence) => evidence.length == 1
    ? syntheticPointDigest(evidence.single)
    : _digestList(evidence.map(syntheticPointDigest));

Digest _digestList(Iterable<Digest> ordered) =>
    sha256.convert(ordered.expand((d) => d.bytes).toList());

/// One author's exact inventory, with an ordered digest per sparse window.
final class ReplicaPossession extends ReplicaFrame {
  ReplicaPossession._(
    super.contact,
    super.page,
    this.author,
    this.full,
    this.auditAfter,
    Iterable<({LedgerInventoryPage page, Digest digest})> windows, {
    super.incoming,
  }) : windows = List.unmodifiable(windows),
       super._();

  final String author;
  final bool full;
  final LedgerPointKey? auditAfter;
  final List<({LedgerInventoryPage page, Digest digest})> windows;
}

/// One bounded OFFER/WANT/DATA exchange in flight per direction. A
/// transport hands frames to the matching contact. After interrupted progress
/// reconnect with a fresh binding and inventory; already stored data is reused.
final class ReplicaContact {
  ReplicaContact._(this.replica, this.link, this.peer) {
    final byStream = <LedgerStreamId, List<LedgerPoint>>{};
    for (final point in replica._ledger.points) {
      if (link.authors.contains(point.originId)) {
        byStream.putIfAbsent(point.stream, () => []).add(point);
      }
    }
    for (final entry in byStream.entries) {
      final stream = entry.key;
      final points = entry.value;
      for (var start = 0; start < points.length; start += pageSize) {
        final page = points
            .skip(start)
            .take(pageSize)
            .map((p) => p.key)
            .toList();
        final token = '${_pages.length}';
        _pages[token] = page;
        _schedule.add(
          LedgerWorkItem(
            originId: stream.originId,
            incarnationId: stream.incarnationId,
            token: token,
            costBytes: page.length * 36,
          ),
        );
      }
    }
  }

  static const pageSize = 8;
  final SyntheticLedgerReplica replica;
  final SyntheticLedgerLink link;
  final String peer;
  var _schedule = AuthorFirstFairQueue();
  final _pages = <String, List<LedgerPointKey>>{};
  ReplicaOffer? _offered;
  // Suppress attempts only on this binding. The receiver's HAVE defines what
  // was actually retained, and this map is never carried into a new encounter.
  final _attempted = <LedgerPointKey, Digest>{};
  final _known = <String, ReplicaPossession>{};
  Map<LedgerPointKey, Digest> _wanted = {};
  int _lastIncoming = 0;
  int _nextOutgoing = 0;
  int _inventoryRound = 0;
  String? _lastAnnounced;
  int _authorTurn = 0;
  int? _outgoingSince;
  int? _incomingSince;
  LedgerPointKey? _pendingAudit;

  bool get active => replica.active && identical(replica._contacts[peer], this);
  bool _accept(ReplicaFrame frame) =>
      active && identical(frame.link, link) && frame.sender == peer;

  void close() => link.retire();

  void _detach() {
    if (identical(replica._contacts[peer], this)) {
      replica._contacts.remove(peer);
    }
    _schedule = AuthorFirstFairQueue();
    _pages.clear();
    _attempted.clear();
    _known.clear();
    _offered = null;
    _wanted = {};
    _outgoingSince = _incomingSince = null;
    _pendingAudit = null;
  }

  ReplicaOffer? nextOffer() {
    if (!active || _offered != null) return null;
    while (true) {
      final item = _schedule.takeNext();
      if (item == null) return null;
      final entries = <LedgerPointKey, Digest>{};
      for (final key in _pages.remove(item.token)!) {
        entries[key] = replica._versions[key]!;
      }
      if (entries.isNotEmpty) {
        _outgoingSince = replica.nowMs();
        return _offered = ReplicaOffer._(this, ++_nextOutgoing, entries);
      }
    }
  }

  static const _window = 256;

  /// Carry rotation across short encounters, then advance independently on
  /// each active binding so concurrent peers all see every scoped author.
  ReplicaPossession? nextPossession() {
    if (!active || link.authors.isEmpty) return null;
    final authors = link.authors.toList()..sort();
    final last = _lastAnnounced ?? replica._lastAnnounced;
    final author = last == null
        ? authors.first
        : authors.firstWhere(
            (id) => id.compareTo(last) > 0,
            orElse: () => authors.first,
          );
    return possession(author);
  }

  ReplicaPossession? possession(String author) {
    if (!active || !link.authors.contains(author)) return null;
    final windows = <(LedgerStreamId, int), List<int>>{};
    for (final point in replica._ledger.pointsForOrigin(author)) {
      final id = point.key.pointId;
      windows
          .putIfAbsent((point.stream, id ~/ _window * _window), () => [])
          .add(id);
    }
    _lastAnnounced = replica._lastAnnounced = author;
    return ReplicaPossession._(
      this,
      ++_inventoryRound,
      author,
      replica._isFull(author),
      replica._auditAfter[author],
      [
        for (final entry in windows.entries)
          (
            page: LedgerInventoryPage(
              stream: entry.key.$1,
              startPointId: entry.key.$2,
              pageSize: _window,
              presentPointIds: entry.value,
            ),
            digest: _digestList(
              entry.value.map(
                (id) =>
                    replica._versions[LedgerPointKey(
                      stream: entry.key.$1,
                      pointId: id,
                    )]!,
              ),
            ),
          ),
      ],
    );
  }

  bool receivePossession(ReplicaPossession frame) {
    if (!_accept(frame) ||
        !link.authors.contains(frame.author) ||
        frame.page <= (_known[frame.author]?.page ?? 0)) {
      return false;
    }
    _known[frame.author] = frame;
    _attempted.removeWhere((key, _) => key.stream.originId == frame.author);
    return true;
  }

  /// Pull one useful page for an author with an exact possession snapshot.
  /// A mismatching digest schedules full evidence comparison, never quarantine.
  /// No global manifest is needed. Already announced authors rotate by page.
  ReplicaOffer? nextDeltaOffer() {
    if (!active || _offered != null) return null;
    final authors = _known.keys.toList();
    for (var i = 0; i < authors.length; i++) {
      final author = authors[_authorTurn % authors.length];
      _authorTurn++;
      final offer = _deltaFor(_known[author]!);
      if (offer != null) return offer;
    }
    return null;
  }

  ReplicaOffer? _deltaFor(ReplicaPossession known) {
    final author = known.author;
    final present = <LedgerPointKey>{};
    final equal = <LedgerPointKey>{};
    for (final window in known.windows) {
      final keys = window.page.presentPointIds
          .map((id) => LedgerPointKey(stream: window.page.stream, pointId: id))
          .toList();
      present.addAll(keys);
      if (keys.every(replica._versions.containsKey) &&
          _digestList(keys.map((key) => replica._versions[key]!)) ==
              window.digest) {
        equal.addAll(keys);
      }
    }
    final missing = <LedgerPointKey>[];
    final compare = <LedgerPointKey>[];
    for (final point in replica._ledger.pointsForOrigin(author)) {
      final key = point.key;
      if (equal.contains(key) || _attempted[key] == replica._versions[key]) {
        continue;
      }
      if (present.contains(key)) {
        compare.add(key);
      } else if (!known.full) {
        missing.add(key);
      }
    }
    // If a whole-window digest cannot be checked, compare only its actual
    // intersection. Rotate that exact scan using recipient-owned progress,
    // also when a different carrier only overlaps part of the window.
    final after = known.auditAfter;
    if (after != null) {
      final split = compare.indexWhere((key) => key.compareTo(after) > 0);
      if (split > 0) {
        final prefix = compare.sublist(0, split);
        compare.removeRange(0, split);
        compare.addAll(prefix);
      }
    }
    // Reserve room for old discrepancies even if new points keep arriving.
    final additions = missing.take(pageSize ~/ 2).toList();
    final audits = compare.take(pageSize - additions.length).toList();
    final selected = [...audits, ...missing.take(pageSize - audits.length)];
    if (selected.isEmpty) return null;
    _outgoingSince = replica.nowMs();
    return _offered = ReplicaOffer._(this, ++_nextOutgoing, {
      for (final key in selected) key: replica._versions[key]!,
    }, auditThrough: audits.lastOrNull);
  }

  /// End a stalled encounter. Late frames must not migrate to a fresh binding.
  bool expirePending(int timeoutMs) {
    if (timeoutMs < 1) throw ArgumentError.value(timeoutMs);
    if (!active || (_outgoingSince == null && _incomingSince == null)) {
      return false;
    }
    final now = replica.nowMs();
    if ((_outgoingSince != null && now - _outgoingSince! >= timeoutMs) ||
        (_incomingSince != null && now - _incomingSince! >= timeoutMs)) {
      close();
      return true;
    }
    return false;
  }

  ReplicaWant? receiveOffer(ReplicaOffer offer) {
    if (!_accept(offer) || offer.page <= _lastIncoming || _wanted.isNotEmpty) {
      return null;
    }
    _lastIncoming = offer.page;
    final reserved = <String, int>{};
    _wanted = {};
    for (final entry in offer.entries.entries) {
      final key = entry.key;
      if (!_shouldRequest(key, entry.value)) continue;
      if (!replica._versions.containsKey(key)) {
        final author = key.stream.originId;
        final count = (reserved[author] ?? 0) + 1;
        if ((replica._counts[author] ?? 0) + count > replica.pointsPerAuthor) {
          continue;
        }
        reserved[author] = count;
      }
      _wanted[key] = entry.value;
    }
    final audit = offer.auditThrough;
    _pendingAudit =
        audit != null &&
            offer.entries.containsKey(audit) &&
            link.authors.contains(audit.stream.originId) &&
            replica._versions.containsKey(audit)
        ? audit
        : null;
    if (_wanted.isEmpty) {
      _confirmAudit();
    } else {
      _incomingSince = replica.nowMs();
    }
    return ReplicaWant._(this, offer.page, _wanted.keys);
  }

  void _confirmAudit() {
    if (_pendingAudit case final key?) {
      replica._auditAfter[key.stream.originId] = key;
    }
    _pendingAudit = null;
  }

  bool _shouldRequest(LedgerPointKey key, Digest offered) {
    if (!link.authors.contains(key.stream.originId)) return false;
    final existing = replica._versions[key];
    if (existing == null && replica._isFull(key.stream.originId)) {
      replica._fullAuthors.add(key.stream.originId);
      return false;
    }
    return existing != offered;
  }

  ReplicaData? receiveWant(ReplicaWant want) {
    final offer = _offered;
    if (!_accept(want) ||
        offer == null ||
        want.page != offer.page ||
        !want.keys.every(offer.entries.containsKey)) {
      return null;
    }
    _offered = null;
    _outgoingSince = null;
    _attempted.addAll(offer.entries);
    return ReplicaData._(this, want.page, [
      for (final key in want.keys)
        if (replica._versions[key] == offer.entries[key])
          ...replica._evidence(key),
    ]);
  }

  /// Frame-level acceptance only. A null result is a rejected or stale frame.
  /// Partial accepted pages remain additive; there is no durable delivery ACK.
  List<ReplicaInsert>? receiveData(ReplicaData data) {
    if (!_accept(data) ||
        data.page != _lastIncoming ||
        _wanted.isEmpty ||
        data.points.length > pageSize * 2) {
      return null;
    }
    final evidence = <LedgerPointKey, List<LedgerPoint>>{};
    for (final point in data.points) {
      if (!link.authors.contains(point.originId) || !replica._valid(point)) {
        return null;
      }
      evidence.putIfAbsent(point.key, () => []).add(point);
    }
    for (final entry in evidence.entries) {
      final records = entry.value;
      if (records.length > 2 ||
          records.toSet().length != records.length ||
          _wanted[entry.key] != _evidenceDigest(records)) {
        return null;
      }
    }
    final complete = _wanted.keys.every(evidence.containsKey);
    _wanted = {};
    _incomingSince = null;
    final result = [for (final point in data.points) replica._insert(point)];
    if (complete) {
      _confirmAudit();
    } else {
      _pendingAudit = null;
    }
    return result;
  }
}
