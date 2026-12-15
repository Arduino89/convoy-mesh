import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'wifi_direct_synthetic_ledger.dart';

enum WifiDirectInviteFailure {
  commitment('commitment'),
  reveal('reveal'),
  keyAgreement('key_agreement'),
  approval('approval'),
  frameOrder('frame_order');

  const WifiDirectInviteFailure(this.wireName);
  final String wireName;
}

class WifiDirectInviteException extends FormatException {
  const WifiDirectInviteException(this.failure)
    : super('Invito LAB non valido');

  final WifiDirectInviteFailure failure;
}

/// Pairing on a tentative TCP link. The short room code is public. Both people
/// compare a separate verifier before the existing authenticated transport starts.
class WifiDirectGroupOnboarding {
  WifiDirectGroupOnboarding({
    required this.organizer,
    required this.room,
    required Uint8List publicKey,
    required this.derive,
    this.syntheticLedger,
  }) {
    final random = Random.secure();
    final nonce = List.generate(24, (_) => random.nextInt(256));
    final binding = '$room:$_role:${base64UrlEncode(publicKey)}';
    final advertised = syntheticLedger?.inviteNonce(nonce, binding) ?? nonce;
    _local = '$binding:${base64UrlEncode(advertised)}';
  }

  static String roomCode() =>
      Random.secure().nextInt(100).toString().padLeft(2, '0');
  static final _roomPattern = RegExp(r'^[0-9]{2}$');
  static bool validRoom(String room) => _roomPattern.hasMatch(room);
  static final _digestPattern = RegExp(r'^[a-f0-9]{64}$');

  final bool organizer;
  final String room;
  final Future<Uint8List> Function(Uint8List) derive;
  final WifiDirectSyntheticLedger? syntheticLedger;
  LabLedgerSlot? _peerLedgerSlot;
  late final String _local;
  String? _remoteCommit;
  String get _role => organizer ? 'H' : 'J';
  String get _otherRole => organizer ? 'J' : 'H';
  String? verification;
  Hmac? _key;
  bool _localApproved = false;
  bool _remoteApproved = false;

  String _commit(String message) =>
      sha256.convert(utf8.encode('convoy-invite-v1:$message')).toString();
  String get hello => 'G1C:${_commit(_local)}';

  Future<String?> receive(String line) async {
    if (line.length > 360) {
      throw const WifiDirectInviteException(WifiDirectInviteFailure.frameOrder);
    }
    if (_remoteCommit == null && line.startsWith('G1C:')) {
      final commit = line.substring(4);
      if (!_digestPattern.hasMatch(commit) || commit == _commit(_local)) {
        throw const WifiDirectInviteException(
          WifiDirectInviteFailure.commitment,
        );
      }
      _remoteCommit = commit;
      return 'G1R:$_local';
    }
    if (_remoteCommit != null && _key == null && line.startsWith('G1R:')) {
      final reveal = line.substring(4);
      final parts = reveal.split(':');
      if (parts.length != 4 ||
          parts[0] != room ||
          parts[1] != _otherRole ||
          !_equal(_remoteCommit!, _commit(reveal))) {
        throw const WifiDirectInviteException(WifiDirectInviteFailure.reveal);
      }
      final Uint8List remoteKey;
      final Uint8List remoteNonce;
      try {
        remoteKey = base64Url.decode(parts[2]);
        remoteNonce = base64Url.decode(parts[3]);
        if (remoteKey.length < 60 ||
            remoteKey.length > 160 ||
            remoteNonce.length != 24) {
          throw const FormatException();
        }
      } on FormatException {
        throw const WifiDirectInviteException(WifiDirectInviteFailure.reveal);
      }
      final Uint8List shared;
      try {
        // Method-channel replies are read-only. Only erase bytes owned here.
        shared = Uint8List.fromList(await derive(remoteKey));
      } catch (_) {
        throw const WifiDirectInviteException(
          WifiDirectInviteFailure.keyAgreement,
        );
      }
      try {
        if (shared.length != 32) {
          throw const WifiDirectInviteException(
            WifiDirectInviteFailure.keyAgreement,
          );
        }
        final transcript = organizer ? '$_local|$reveal' : '$reveal|$_local';
        final salt = sha256
            .convert(utf8.encode('convoy-invite-v1:$transcript'))
            .bytes;
        final extract = Hmac(sha256, salt).convert(shared);
        _key = Hmac(sha256, extract.bytes);
        final digits = _tag('comparison').substring(0, 8);
        verification = (int.parse(digits, radix: 16) % 1000000)
            .toString()
            .padLeft(6, '0');
        _peerLedgerSlot = syntheticLedger?.invitePeer(
          remoteNonce,
          '$room:$_otherRole:${parts[2]}',
        );
      } finally {
        shared.fillRange(0, shared.length, 0);
      }
      return null;
    }
    if (_key != null && !_remoteApproved && line.startsWith('G1A:')) {
      if (!_equal(line.substring(4), _tag('approval:$_otherRole'))) {
        throw const WifiDirectInviteException(WifiDirectInviteFailure.approval);
      }
      _remoteApproved = true;
      return null;
    }
    throw const WifiDirectInviteException(WifiDirectInviteFailure.frameOrder);
  }

  String? approve() {
    if (_key == null || _localApproved) return null;
    _localApproved = true;
    return 'G1A:${_tag('approval:$_role')}';
  }

  bool get locallyApproved => _localApproved;
  String? get approvedSecret => _localApproved && _remoteApproved
      ? _tag('transport').substring(0, 32)
      : null;
  LabLedgerSlot? get approvedLedgerSlot =>
      _localApproved && _remoteApproved ? _peerLedgerSlot : null;

  String _tag(String context) =>
      _key!.convert(utf8.encode('convoy-invite-v1:$context\u0001')).toString();

  bool _equal(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
