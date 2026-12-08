import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'ledger_foundation.dart';

enum ReplicaInsert { inserted, duplicate, conflict, unavailable, rejected }

/// An encounter binding supplied by a trusted *simulated* transport. Allocate
/// one per connection and pass it to both endpoints. Never reuse it on rejoin.
final class SyntheticLedgerLink {
  SyntheticLedgerLink(this.group, this.first, this.second, Set<String> authors)
    : authors = Set.unmodifiable(authors) {
    if (authors.length > 20) throw ArgumentError('Synthetic author bounds');
  }

  final String group;
  final String first;
  final String second;
  final Set<String> authors;
  final _attached = <String>{};

  String? _peerOf(String member) => member == first
      ? second
      : member == second
      ? first
      : null;
}

sealed class ReplicaFrame {
  ReplicaFrame._(ReplicaContact contact, this.page)
    : link = contact.link,
      sender = contact.replica.member;
  final SyntheticLedgerLink link;
  final String sender;
  final int page;
}

final class ReplicaOffer extends ReplicaFrame {
  ReplicaOffer._(super.contact, super.page, Map<LedgerPointKey, Digest> entries)
    : entries = Map.unmodifiable(entries),
      super._();
  final Map<LedgerPointKey, Digest> entries;
}

final class ReplicaWant extends ReplicaFrame {
  ReplicaWant._(super.contact, super.page, Iterable<LedgerPointKey> keys)
    : keys = List.unmodifiable(keys),
      super._();
  final List<LedgerPointKey> keys;
}

final class ReplicaData extends ReplicaFrame {
  ReplicaData._(super.contact, super.page, Iterable<LedgerPoint> points)
    : points = List.unmodifiable(points),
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
  final _conflicts = <LedgerPointKey>{};
  bool _stopped = false;

  bool get expired => nowMs() >= _expiresAt;
  bool get active {
    if (!_stopped && expired) stop();
    return !_stopped;
  }

  List<LedgerPoint> get history => active
      ? List.unmodifiable(
          _ledger.points.where((p) => !_conflicts.contains(p.key)),
        )
      : const [];
  Set<LedgerPointKey> get conflicts =>
      active ? Set.unmodifiable(_conflicts) : const {};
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
        !link._attached.add(member)) {
      return null;
    }
    return _contacts[peer] = ReplicaContact._(this, link, peer);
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
      if (existing == point) return ReplicaInsert.duplicate;
      if (_conflicts.add(point.key)) _ledger.insert(point);
      return ReplicaInsert.conflict;
    }
    final count = _counts[point.originId] ?? 0;
    if (count >= pointsPerAuthor) {
      _fullAuthors.add(point.originId);
      return ReplicaInsert.unavailable;
    }
    _ledger.insert(point);
    _counts[point.originId] = count + 1;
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
    _conflicts.removeWhere((key) => key.stream.originId == author);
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
  }
}

Digest _digest(LedgerPoint point) => sha256.convert(
  utf8.encode('${point.segmentId}:${point.timeOffsetMs}:${point.state}'),
);

/// One bounded OFFER/WANT/DATA exchange in flight per direction. A
/// transport hands frames to the matching contact. After interrupted progress
/// reconnect with a fresh binding and inventory; already stored data is reused.
final class ReplicaContact {
  ReplicaContact._(this.replica, this.link, this.peer) {
    final byStream = <LedgerStreamId, List<LedgerPoint>>{};
    for (final point in replica.history) {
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
  Map<LedgerPointKey, Digest> _wanted = {};
  int _lastIncoming = 0;
  int _nextOutgoing = 0;

  bool get active => replica.active && identical(replica._contacts[peer], this);
  bool _accept(ReplicaFrame frame) =>
      active && identical(frame.link, link) && frame.sender == peer;

  void close() {
    if (identical(replica._contacts[peer], this)) {
      replica._contacts.remove(peer);
    }
    _schedule = AuthorFirstFairQueue();
    _pages.clear();
    _offered = null;
    _wanted = {};
  }

  ReplicaOffer? nextOffer() {
    if (!active || _offered != null) return null;
    while (true) {
      final item = _schedule.takeNext();
      if (item == null) return null;
      final entries = <LedgerPointKey, Digest>{};
      for (final key in _pages.remove(item.token)!) {
        if (!replica._conflicts.contains(key)) {
          entries[key] = _digest(replica._ledger.pointFor(key)!);
        }
      }
      if (entries.isNotEmpty) {
        return _offered = ReplicaOffer._(this, ++_nextOutgoing, entries);
      }
    }
  }

  ReplicaWant? receiveOffer(ReplicaOffer offer) {
    if (!_accept(offer) || offer.page <= _lastIncoming || _wanted.isNotEmpty) {
      return null;
    }
    _lastIncoming = offer.page;
    _wanted = {
      for (final entry in offer.entries.entries)
        if (_shouldRequest(entry.key, entry.value)) entry.key: entry.value,
    };
    return ReplicaWant._(this, offer.page, _wanted.keys);
  }

  bool _shouldRequest(LedgerPointKey key, Digest offered) {
    if (!link.authors.contains(key.stream.originId) ||
        replica._conflicts.contains(key)) {
      return false;
    }
    final existing = replica._ledger.pointFor(key);
    return existing == null || _digest(existing) != offered;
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
    return ReplicaData._(this, want.page, [
      for (final key in want.keys)
        if (!replica._conflicts.contains(key)) replica._ledger.pointFor(key)!,
    ]);
  }

  /// Frame-level acceptance only. A null result is a rejected or stale frame.
  /// Partial accepted pages remain additive; there is no durable delivery ACK.
  List<ReplicaInsert>? receiveData(ReplicaData data) {
    if (!_accept(data) ||
        data.page != _lastIncoming ||
        _wanted.isEmpty ||
        !data.points.every(
          (p) =>
              link.authors.contains(p.originId) &&
              replica._valid(p) &&
              _wanted[p.key] == _digest(p),
        )) {
      return null;
    }
    _wanted = {};
    return [for (final point in data.points) replica._insert(point)];
  }
}
