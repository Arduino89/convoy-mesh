import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../location/outing_gps_diagnostics.dart';
import '../services/beta_diagnostics.dart';
import '../services/location_fusion_service.dart' show TrackPoint;
import '../wifi_direct_lab/wifi_direct_group_onboarding.dart';
import '../wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'ledger_foundation.dart';

const sharedOutingEnabled = bool.fromEnvironment('CONVOY_SHARED_OUTING');

enum SharedOutingStart { create, join, resume }

/// Randomizes both roles and start times. Devices without a link take short
/// opportunities, then back off. An authenticated contact never runs discovery.
class SharedOutingRetry {
  SharedOutingRetry([Random? random]) : _random = random ?? Random.secure();
  final Random _random;
  int _misses = 0;
  bool hostNext() => _random.nextBool();

  Duration nextDelay() {
    final base = 2 << min(_misses++, 3);
    return Duration(seconds: base + _random.nextInt(base ~/ 2 + 1));
  }

  // Count cleanup against the pause. Never schedule before it succeeds.
  Duration _trioRest(_TrioTurn next, int spentMs) {
    // Jitter by at most 1 s per cycle. A wider range can align the
    // two offers after only a few cycles of independent retries.
    // In the repeating cycle, even after losing one TXT the next scan
    // starts within 35 nominal seconds including one scan (16), offer plus
    // variable rest (16 to 17), and two 1 s pauses. Excludes radio lag.
    final budget = next.step == _PrivateStep.searchAgain
        ? _TrioTurn.scanMs - next.offerMs + _random.nextInt(2) * 1000
        : 1000;
    return Duration(milliseconds: budget - spentMs.clamp(0, budget));
  }

  void linked() => _misses = 0;
}

/// A quiet contact can yield early. Repeated encounters with the same peer
/// lengthen the lease when no other member has been found.
class SharedOutingRotation {
  String? _lastPeer;
  int _leaseScale = 1;

  void linked(String peer) {
    _leaseScale = peer == _lastPeer ? min(4, _leaseScale * 2) : 1;
    _lastPeer = peer;
  }

  // With one peer of a trio still connected, allow the missing client to
  // rejoin before a bounded search. Keep the earlier search for larger groups.
  bool shouldYield(int members, int contactMs,
          {required bool idle, int present = 0}) =>
      present < members - 1 &&
      members > 2 &&
      (contactMs >= 300000 * _leaseScale ||
          idle && !(members == 3 && present == 1) && contactMs >= 180000 * _leaseScale);
}

// One cycle for a lost member of a verified trio. Start at different
// steps according to the last authenticated roles. Two separate searches
// per offer give a missed advertisement another chance, even if neither
// peer learned about the loss.
enum _PrivateStep {
  search,
  searchAgain,
  offer;

  bool get host => this == offer;
  _PrivateStep get next => switch (this) {
    offer => search,
    search => searchAgain,
    searchAgain => offer,
  };
}

// Only the first, guided turn shares one deadline across its sessions.
class _TrioTurn {
  const _TrioTurn(this.step, {this.until, this.shortOffer = false});

  final _PrivateStep step;
  final int? until;
  final bool shortOffer;
  static const scanMs = 16000;

  // With identical durations, a staggered loss can leave both clients
  // offering and listening together. Keep the two 16 s searches, but
  // let the successor listen later and make a shorter offer.
  int get offerMs => shortOffer ? 8000 : 12000;
  _TrioTurn get next => _TrioTurn(step.next, shortOffer: shortOffer);
}

/// Owns the contact and projection of the native shared replica. The shell
/// owns GPS and the existing foreground runtime. No shared callback starts
/// either service or starts a permission prompt in the background.
class SharedOutingController extends ChangeNotifier {
  SharedOutingController({
    MethodChannel channel = const MethodChannel('convoy_mesh/shared_outing'),
    MethodChannelWifiDirectPlatformBridge? platform,
    WifiDirectSocketTransport? socket,
    SharedOutingRetry? retry,
    int Function()? elapsedMillis,
    this.diagnostics,
    this.readLiveFix,
    required this.runtimePulse,
  }) : _channel = channel,
       _platform = platform ?? MethodChannelWifiDirectPlatformBridge(),
       _listener = socket == null
           ? WifiDirectGroupListener(maxLineBytes: 21900)
           : null,
       _socket =
           socket ??
           (TcpWifiDirectSocketTransport(
             maxLineBytes: 21900,
             clientMaxAttempts: 3,
           )..pairedOnly = true),
       _retry = retry ?? SharedOutingRetry(),
       _elapsedMillis = elapsedMillis;

  final P9Diagnostics? diagnostics;
  final TrackPoint? Function()? readLiveFix;
  void _sample({bool end = false}) {
    final d = diagnostics;
    if (d == null) return;
    if (d.recording) {
      final ages = connected
          ? directs.values.map((fix) => fix['ageMs'] as int)
          : const <int>[];
      final age = ages.firstOrNull;
      d.gauge(P9Metric.linked, connected ? 1 : 0);
      d.gauge(P9Metric.peersNow, connected ? present : 0);
      d.gauge(P9Metric.directNow, ages.length);
      d.gauge(P9Metric.freshNow, ages.where((a) => a ~/ 1000 <= 15).length);
      d.gauge(P9Metric.rxAgeMs, connected ? _elapsed - _lastRx : -1);
      d.gauge(P9Metric.directAgeMs, age ?? -1);
      d.gauge(P9Metric.directFresh, age != null && age ~/ 1000 <= 15 ? 1 : 0);
      d.gauge(P9Metric.syncIdle, _syncIdle ? 1 : 0);
      d.gauge(P9Metric.stored, stored);
      d.gauge(P9Metric.verified, verified);
      d.gauge(P9Metric.projected, trails.length);
      d.gauge(
        P9Metric.vertices,
        trails.values.fold<int>(0, (n, line) => n + line.length ~/ 3),
      );
    }
    d.window(_elapsed, _scope, end: end);
  }

  final MethodChannel _channel;
  final MethodChannelWifiDirectPlatformBridge _platform;
  final WifiDirectSocketTransport _socket;
  final WifiDirectGroupListener? _listener;
  final _clients = <int, WifiDirectIncomingSocket>{};
  (WifiDirectIncomingSocket, String)? _waitingClient;
  final _lastFrame = <int, int>{};
  Set<int> _verified = {};
  Set<String> _peers = {};
  int get present => _peers.length;
  Iterable<String> get presentPeers => _peers.where((id) => !owns(id));
  Map<String, String> _participantNames = const {};
  Map<String, String> get participantNames => _participantNames;
  String? _displayName;
  String? get displayName => _displayName;

  static String? checkedName(String? value) {
    final name = value?.trim();
    if (name == null || name.isEmpty || name.length > 20 || name.runes.length > 10 ||
        RegExp(r'[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069\ufffd]').hasMatch(name)) {
      return null;
    }
    return name;
  }

  // Labels cannot confer access. A duplicate nickname gets a short
  // per-outing suffix, independent of socket order and radio ownership.
  String participantLabel(String author) {
    final name = participantNames[author];
    final ids = {...participantNames.keys, ...presentPeers, ...trails.keys};
    var length = 4;
    while (length < author.length && ids.any((id) =>
        id != author && id.startsWith(author.substring(0, length)))) {
      length = min(length + 4, author.length);
    }
    final short = author.substring(0, min(length, author.length)).toUpperCase();
    if (name == null) return short;
    final duplicate = displayName?.toLowerCase() == name.toLowerCase() ||
        participantNames.entries.any((e) =>
            e.key != author && e.value.toLowerCase() == name.toLowerCase());
    return duplicate ? '$name ($short)' : name;
  }
  final SharedOutingRetry _retry;
  final Future<void> Function() runtimePulse;
  final _clock = Stopwatch()..start();
  final int Function()? _elapsedMillis;
  int get _elapsed => _elapsedMillis?.call() ?? _clock.elapsedMilliseconds;
  final _rotation = SharedOutingRotation();
  static const _port = 41072;
  static const _pulseMs = 5000;
  static const _scanMs = _TrioTurn.scanMs;
  static const _minimumLegMs = 12000;
  // A 2 s list can straddle two searches. Leave more than twice that
  // on offer, yet time for a second list before the pair's deadline.
  static const _swapMs = 4250;
  static const _probe = Duration(milliseconds: _pulseMs ~/ 2);
  static const _windowExpired = 'Finestra Wi-Fi Direct terminata';
  static const _silentLinkMs = 30000;
  // The other client can first notice a silent relay on the next heartbeat.
  // Cover that skew plus one tick for jitter, once, on verified trio loss.
  static const _detectionMs = _silentLinkMs + _pulseMs;
  static const _rendezvousMs = _detectionMs + _pulseMs;

  Future<void> _tail = Future.value();
  Completer<void>? _pendingIo;
  bool _ending = false;
  StreamSubscription<Map<String, Object?>>? _events;
  Timer? _radioTimer, _runtimeTimer, _viewTimer, _deliveryTimer;
  bool _withdrawalPending = false;
  Completer<void>? _leaving;
  bool deliveringWithdrawal = false;
  void Function()? onWithdrawalContactEnded;
  String? _generation, _radio, _hint, _scope, _own, _match, _room;
  bool _host = false, _admission = false, _dialing = false;
  bool _extraInvite = false;
  Timer? _clientInvite;
  bool _requestedByPeer = false;
  int _inviteAttempt = 0;
  bool _inviteFailed = false;
  bool _discoveryReady = false, _socketArmed = false;
  int _leaseStartedAt = 0, _windowEnds = 0;
  bool _mayRetryBusy = false;
  int _serial = 0, _members = 0, _lastRx = 0, _connectedAt = 0;
  int _scanningSince = -1;
  bool _disposed = false, _member = false, _mayInvite = false;
  bool _projectionVisible = false;
  bool connected = false, approved = false;
  bool _syncIdle = false;
  // Outing history only. A change of radio owner can preserve the trio.
  bool _hadTrio = false;
  final _fixes = <String, (Map<String, Object?>, int)>{};
  Map<String, Map<String, Object?>> get directs {
    final now = _elapsed;
    return {
      for (final e in _fixes.entries)
        if (now - e.value.$2 >= 0 && now - e.value.$2 <= 30000)
          e.key: {...e.value.$1, 'ageMs': now - e.value.$2},
    };
  }

  Map<String, Object?>? get direct => directs.values.firstOrNull;

  void clearDirect() {
    if (_fixes.isEmpty) return;
    _fixes.clear();
    _notify();
  }

  int _radioStart = 0;
  String lastFailure = '';
  String _phase = 'radio';
  // Local offsets for this radio attempt only. Never feed these to P9Diagnostics.
  int? matchMs, groupMs, socketMs, sasMs, confirmMs, linkMs;
  int? get authMs =>
      linkMs != null && socketMs != null ? linkMs! - socketMs! : null;
  int firstFixMs = -1, maxIntervalMs = 0;
  final _lastUpdate = <String, int>{};
  bool _pulseQueued = false;
  Timer? _liveTimer;

  int rotations = 0;
  String? _cleanupId;
  // Only a lost, verified contact can recheck a failed release automatically.
  String? _verifiedReleaseId;
  bool? _relayOwnerNext;
  int? _relayGapUntil, _innerRxAt;
  Duration? _relayCheck;
  _TrioTurn? _trioTurn;
  // Only for the private attempt selected by a verified relay loss.
  // Never infer that a larger roster is a trio on resume or rotation.
  bool _relayRendezvous = false;
  bool? get _recentRelayRole =>
      _relayGapUntil == null || _elapsed < _relayGapUntil!
          ? _relayOwnerNext
          : null;
  bool get radioReleased => _cleanupId == null && _radio == null;
  String? sas;
  String status = 'Registro locale';
  int scans = 0, scanMs = 0, attempts = 0, framesIn = 0, framesOut = 0;
  int bytesIn = 0, bytesOut = 0, stored = 0, verified = 0;
  int ramAck = 0, diskAck = 0;
  int? _lostAt, lastRecoveryMs;
  int _authorityRevision = -1;
  Map<String, String> revocable = {};
  Map<String, int> _wantedViews = {};
  final Map<String, int> _views = {};
  final Map<String, Int64List> trails = {};

  bool get active => _generation != null;
  bool get _canContactMembers =>
      _member && _members >= 2 && _hint != null && !deliveringWithdrawal;
  bool get _knownGroup => _canContactMembers && _members <= 3;
  bool get _privateRecovery =>
      _match == _hint &&
      (_knownGroup || _relayRendezvous && _canContactMembers);
  bool get _canStageClient => _members >= 3 && _privateRecovery;
  bool get _recoveringGroup =>
      _verifiedReleaseId != null && _privateRecovery;
  bool get canRetryRelease =>
      active &&
      _recoveringGroup &&
      _radioTimer == null &&
      _cleanupId == _verifiedReleaseId;
  bool get canInvite =>
      active && _mayInvite && !inviting && !_recoveringGroup &&
      (!connected ||
          present == 1 && _hint != null && _verified.length == 1 &&
              (!_host || _clients.length == 1 && _verified.contains(_clients.keys.single)));
  bool get canResume => !active && _member;
  bool get canDeliverWithdrawal =>
      !active && _withdrawalPending && _members > 0;
  bool get privateMap => active || _scope != null;
  bool owns(String author) => author == _own;
  bool get awaitingInvite => active && _scope == null;
  bool get canRetryJoin => awaitingInvite && !(_admission && _dialing);
  String get _linkedStatus {
    if (_inviteFailed && present == 1) {
      return 'Invito non confermato · collegamento attivo';
    }
    final who = present > 1 ? '$present membri presenti' : 'Membro presente';
    return _syncIdle
        ? '$who · scambio corrente completato'
        : '$who · sincronizzazione in corso';
  }
  bool get inviting =>
      active && (_clientInvite != null || _host && (_extraInvite || _admission && !connected));
  bool get viaRadioOwner => _clientInvite != null;
  bool get requestedByPeer => _requestedByPeer && _extraInvite;
  String? get room => inviting ? _room : null;

  void beginDiagnostics() => diagnostics?.begin(_elapsed);
  void observeGpsProvider(OutingProviderEvent event) =>
      diagnostics?.provider(_elapsed, event);
  void observeGps(OutingGpsReading reading) =>
      diagnostics?.gps(_elapsed, reading);

  void failedStartup() {
    diagnostics?.count(P9Metric.startError);
    if (!active) diagnostics?.window(_elapsed, null, end: true);
  }

  Future<bool> requestPermission() async {
    diagnostics?.mark('environment', 'call');
    final env = await _platform.requestRequiredPermission();
    if (env.sdkInt > 0 && env.sdkInt <= 255) {
      diagnostics?.mark('androidApi', 'received', env.sdkInt);
    }
    diagnostics?.mark('environment', 'received',
        (env.requiredRuntimePermissionGranted ? 1 : 0) |
        (env.wifiDirectFeatureSupported ? 2 : 0) |
        (env.wifiP2pServiceAvailable ? 4 : 0) |
        (env.wifiEnabled ? 8 : 0) | (env.locationServiceEnabled ? 16 : 0) |
        (env.p2pStateEnabled ? 32 : 0) | (env.fineLocationPermissionGranted ? 64 : 0) |
        (env.nearbyWifiPermissionGranted ? 128 : 0));
    return env.requiredRuntimePermissionGranted &&
        env.wifiDirectFeatureSupported &&
        env.wifiP2pServiceAvailable;
  }

  Future<void> restore() => _queue(() async {
    await _apply(await _call('latest'));
  });

  void setProjectionVisible(bool visible) {
    if (_projectionVisible == visible) return;
    _projectionVisible = visible;
    if (visible) {
      _scheduleViews();
    } else {
      _viewTimer?.cancel();
      _viewTimer = null;
    }
  }

  Future<void> start(SharedOutingStart mode, int flags, {String? room, String? displayName}) async {
    if (active) return;
    if (mode == SharedOutingStart.join &&
        !WifiDirectGroupOnboarding.validRoom(room ?? '')) {
      throw ArgumentError('Codice di ingresso non valido');
    }
    _hadTrio = false;
    diagnostics?.begin(_elapsed);
    diagnostics?.mark('mode', mode.name);
    _retry.linked();
    _lostAt = lastRecoveryMs = null;
    final run = _generation =
        'outing-${DateTime.now().microsecondsSinceEpoch}-${++_serial}';
    try {
      final result = await _queue(
        () => _call(
          'start',
          generation: run,
          args: {
            'mode': mode.name,
            'flags': flags,
            if (checkedName(displayName) case final name?) 'displayName': name,
          },
        ),
      );
      if (run != _generation) return;
      deliveringWithdrawal =
          mode == SharedOutingStart.resume &&
          result['withdrawalPending'] == true;
      if (deliveringWithdrawal) {
        _deliveryTimer = Timer(
          const Duration(seconds: 60),
          () => _endWithdrawalContact(run),
        );
      }
      await _apply(result);
      _events ??= _platform.events.listen(
        _onRadioEvent,
        onError: (Object _) => _lost('Eventi Wi-Fi Direct non disponibili'),
      );
      _runtimeTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        // Pulse is independent of ready socket writes and SQLite.
        unawaited(runtimePulse());
        _sample();
      });
      if (mode == SharedOutingStart.join) {
        _beginLater(
          Duration.zero,
          host: false,
          code: 'inv-$room',
          admission: true,
        );
      } else {
        _resumeKnown(
          Duration.zero,
          host: mode == SharedOutingStart.resume && _knownGroup && _members == 2
              ? result['pairOwner'] as bool?
              : null,
        );
      }
    } catch (_) {
      diagnostics?.count(P9Metric.startError);
      await stop();
      rethrow;
    }
  }

  Future<void> retryRelease() {
    // A stale tap must not become a fresh retry when an in-flight check fails.
    if (!canRetryRelease) return Future.value();
    final id = _verifiedReleaseId;
    return _queue(() async {
      if (!canRetryRelease || id != _verifiedReleaseId) return;
      _resumeKnown(
        Duration.zero,
        host: _host,
        afterRelay: _relayRendezvous,
        turn: _trioTurn,
      );
      _notify();
    });
  }

  Future<void> invite() => _queue(() async {
    if (!canInvite) return;
    final id = _radio;
    if (connected) {
      if (id == null || !_current(id)) return;
      if (_host) {
        await _inviteAlongside(id);
      } else {
        // Only the current owner can change the DNS-SD advertisement.
        // An older owner may ignore this request. Never fall back to a split.
        _inviteFailed = false;
        diagnostics?.mark('invite', 'requested');
        _watchClientInvite(id, const Duration(seconds: 5));
        await _onContactCommand('inviteControl', id);
      }
      return;
    }
    await _releaseContact();
    if (!canInvite) return;
    _beginLater(
      Duration.zero,
      host: true,
      code: 'inv-${WifiDirectGroupOnboarding.roomCode()}',
      admission: true,
    );
  });

  void _watchClientInvite(String id, Duration duration) {
    _clientInvite?.cancel();
    _clientInvite = Timer(duration, () {
      if (!_current(id)) return;
      _forgetClientInvite();
      _reportInviteFailure();
      _notify();
    });
    _notify();
  }

  void _forgetClientInvite() {
    _clientInvite?.cancel();
    _clientInvite = null;
    if (!_host) _room = null;
  }

  void _reportInviteFailure() {
    diagnostics?.mark('invite', 'failed');
    _inviteFailed = true;
    lastFailure = 'Invito non confermato';
    status = _linkedStatus;
  }

  Future<void> _inviteSignal(String id, String signal) async {
    if (!connected || !_current(id) || _leaving != null) return;
    if (_host && signal == 'request') {
      if (canInvite) {
        _requestedByPeer = true;
        await _inviteAlongside(id);
      }
      if (_current(id) && _extraInvite && _room != null) {
        _requestedByPeer = true;
        await _onContactCommand('inviteControl', id, args: {'code': _room});
      }
    } else if (_clientInvite != null) {
      if (signal == 'closed') {
        _forgetClientInvite();
        _reportInviteFailure();
        _notify();
      } else if (present == 1 && _room == null &&
          WifiDirectGroupOnboarding.validRoom(signal)) {
        diagnostics?.mark('invite', 'received');
        _room = signal;
        _watchClientInvite(id, const Duration(seconds: 60));
      }
    }
  }

  // Two DNS-SD actions, each with two 1.5 s callbacks and a 350 ms retry.
  // Bound the channel as well, even if Android never returns the result.
  static const _advertisementLimit = Duration(seconds: 8);

  // Reuse a verified owner's remaining slot. Only the DNS-SD announcement
  // changes. Neither the existing socket nor its consent is transferred.
  Future<void> _inviteAlongside(String id) async {
    diagnostics?.mark('invite', 'owner', _requestedByPeer ? 1 : 0);
    final code = WifiDirectGroupOnboarding.roomCode();
    _inviteFailed = false;
    diagnostics?.count(P9Metric.admissionAttempt);
    sasMs = confirmMs = null;
    approved = false;
    _extraInvite = true;
    _windowEnds = _elapsed + 60000;
    _notify();
    var ready = false;
    try {
      ready = await _platform
          .openSharedInvite(id, _hint!, 'inv-$code')
          .timeout(_advertisementLimit);
    } on PlatformException {
      diagnostics?.count(P9Metric.radioError);
    } catch (_) {
      _lost('Apertura dell’invito da confermare', id: id);
      return;
    }
    if (!_current(id)) return;
    if (!ready || _elapsed >= _windowEnds) {
      _reportInviteFailure();
      await _retireExtraInvite(id);
      return;
    }
    _room = code;
    diagnostics?.count(P9Metric.inviteKept);
    status = 'Invito aperto · collegamento attivo';
    _radioTimer?.cancel();
    _radioTimer = Timer(Duration(milliseconds: _windowEnds - _elapsed), () {
      unawaited(
        _queue(() async {
          if (!_current(id) || !_extraInvite || _room != code) return;
          diagnostics?.count(P9Metric.timeout);
          final pending = _clients.keys.where((s) => !_verified.contains(s));
          if (pending.isNotEmpty) {
            await _drop(id, pending.first, 'Finestra Wi-Fi Direct terminata');
          } else {
            await _retireExtraInvite(id);
          }
        }),
      );
    });
    _notify();
  }

  Future<void> _retireExtraInvite(String id) async {
    if (!_current(id) || !_extraInvite) return;
    // A public offer can end at the window deadline or when the pending
    // socket closes first. Only two verified slots prove a successful join.
    if (_room != null && _verified.length < 2) {
      _reportInviteFailure();
    }
    final informPeer = _requestedByPeer;
    _requestedByPeer = false;
    _radioTimer?.cancel();
    _radioTimer = null;
    _room = null;
    _extraInvite = approved = false;
    if (connected) status = _linkedStatus;
    _notify();
    try {
      if (await _platform
          .closeSharedInvite(id, hint: _hint)
          .timeout(_advertisementLimit)) {
        if (informPeer && connected) await _onContactCommand('inviteControl', id);
        return;
      }
    } catch (_) {
      diagnostics?.count(P9Metric.radioError);
    }
    _lost('Chiusura dell’invito da confermare', id: id);
  }

  Future<void> retryJoin(String room) => _queue(() async {
    if (!canRetryJoin ||
        !WifiDirectGroupOnboarding.validRoom(room) ||
        (_admission && _match == 'inv-$room')) {
      return;
    }
    await _releaseContact();
    if (awaitingInvite) {
      _beginLater(
        Duration.zero,
        host: false,
        code: 'inv-$room',
        admission: true,
      );
    }
  });

  Future<void> approve() {
    final shown = sas;
    final id = _radio;
    return _queue(() async {
      if (shown == null ||
          shown != sas ||
          approved ||
          id == null ||
          !_current(id) ||
          _extraInvite && _elapsed >= _windowEnds) {
        return;
      }
      diagnostics?.count(P9Metric.confirmed);
      confirmMs = _elapsed - _radioStart;
      if (sasMs != null) {
        diagnostics?.gauge(P9Metric.localConfirmMs, confirmMs! - sasMs!);
      }
      approved = true;
      _notify();
      await _onContactCommand('approve', id);
    });
  }

  Future<void> revoke(String ticket) => _queue(() async {
    if (active && revocable.containsKey(ticket)) {
      await _apply(
        await _call('revoke', args: {'ticket': ticket}),
        radio: _radio,
      );
    }
  });

  Future<void> withdraw() async {
    final run = _generation;
    if (run == null || _leaving != null) return;
    Timer? deadline;
    var committed = false;
    try {
      await _queue(() async {
        if (run != _generation || !_member) return;
        final id = _radio;
        final result = await _call('withdraw');
        committed = true;
        diagnostics?.count(P9Metric.withdrawn);
        if (run != _generation) return;
        if (id != null &&
            _current(id) &&
            result['withdrawalPending'] == true &&
            (result['frames'] as List?)?.isNotEmpty == true) {
          // P9 already removed our membership. Use only the existing
          // sockets and allow the receipt to enter the serial queue.
          _leaving = Completer<void>();
          _liveTimer?.cancel();
          _radioTimer?.cancel();
          _room = null;
          deadline = Timer(const Duration(seconds: 2), _interruptContact);
        }
        await _apply(result, radio: id);
      });
      await _leaving?.future;
    } finally {
      deadline?.cancel();
      if (committed) _leaving = null;
      if (committed && run == _generation) await stop();
    }
  }

  void capture(LedgerPoint point, DateTime measuredAt) {
    final run = _generation;
    if (run == null || !_member) return;
    unawaited(
      _queue(() async {
        if (_generation != run || !_member) return;
        try {
          diagnostics?.count(P9Metric.captured);
          await _apply(
            await _call(
              'capture',
              args: {
                'segment': point.segmentId + 1,
                'sourceId': point.key.pointId,
                'time': measuredAt.millisecondsSinceEpoch,
                'latitude': point.latE7,
                'longitude': point.lonE7,
                'accuracy': point.accuracyDm.clamp(0, 65535),
              },
            ),
            radio: _radio,
          );
        } on PlatformException {
          diagnostics?.count(P9Metric.captureError);
          status = 'Registro condiviso non aggiornato';
          _notify();
        }
      }),
    );
  }

  void _endWithdrawalContact(String run) {
    if (_generation != run || !deliveringWithdrawal) return;
    _deliveryTimer?.cancel();
    unawaited(
      stop().whenComplete(() {
        if (!_disposed) onWithdrawalContactEnded?.call();
      }),
    );
  }

  Future<void> stop() async {
    final run = _generation;
    if (run == null) return;
    _generation =
        null; // Reject late GPS, socket events and writes immediately.
    _participantNames = const {};
    _displayName = null;
    _runtimeTimer?.cancel();
    _liveTimer?.cancel();
    _radioTimer?.cancel();
    _deliveryTimer?.cancel();
    deliveringWithdrawal = false;
    _interruptContact();
    final close = _socket.close();
    try {
      await _queue(() async {
        await close;
        await _releaseContact();
        await _apply(await _call('finish', generation: run));
        status = radioReleased
            ? 'Uscita terminata'
            : 'Attendo il rilascio del gruppo Wi-Fi Direct';
      });
    } on PlatformException {
      _wantedViews = {};
      _views.clear();
      trails.clear();
      diagnostics?.count(P9Metric.finishError);
      status = 'Verifica chiusura del registro';
    } finally {
      _sample(end: true);
      _notify();
    }
  }

  void _resumeKnown(
    Duration delay, {
    bool? host,
    bool afterRelay = false,
    _TrioTurn? turn,
  }) {
    final code = _hint;
    if (!active || code == null || _members < (deliveringWithdrawal ? 1 : 2)) {
      status = active && _scope == null
          ? 'In attesa di una nuova richiesta'
          : 'Registro locale · apri un invito per aggiungere partecipanti';
      _notify();
      return;
    }
    _beginLater(
      delay,
      host: host ?? _retry.hostNext(),
      code: code,
      admission: false,
      afterRelay: afterRelay,
      turn: turn,
    );
  }

  void _beginLater(
    Duration delay, {
    required bool host,
    required String code,
    required bool admission,
    int? retryUntil,
    Duration? checkRelayFor,
    _TrioTurn? turn,
    bool afterRelay = false,
  }) {
    _radioTimer?.cancel();
    _host = host;
    _admission = admission;
    _relayCheck = checkRelayFor;
    _trioTurn = turn;
    _relayRendezvous = afterRelay && _members > 3;
    _match = code;
    _dialing = _discoveryReady = _socketArmed = false;
    final run = _generation;
    final releaseId = _verifiedReleaseId;
    final deadline = retryUntil ?? turn?.until;
    late final Timer scheduled;
    bool current() => active && run == _generation && _radioTimer == scheduled;
    _radioTimer = scheduled = Timer(
      delay,
      () => unawaited(
        _queue(() async {
          if (!current() || releaseId != null && releaseId != _cleanupId) {
            return;
          }
          await _confirmCleanup();
          if (!current()) return;
          if (releaseId != null && !_recoveringGroup) {
            _verifiedReleaseId = null;
            if (radioReleased) status = 'Registro locale';
            _notify();
            return;
          }
          if (_cleanupId != null || deadline != null && _elapsed >= deadline) {
            _radioTimer = null;
            _admission = false;
            if (_cleanupId == null) status = _windowExpired;
            if (_cleanupId == null && !admission && _privateRecovery) {
              _resumeKnown(_retry.nextDelay());
            }
            _notify();
            return;
          }
          _verifiedReleaseId = null;
          final id = _radio = '${_generation!}-${++_serial}';
          _radioStart = _elapsed;
          matchMs = groupMs = socketMs = sasMs = confirmMs = linkMs = null;
          _phase = 'avvio radio';
          diagnostics?.contactStarted();
          diagnostics?.attempt(id, host: host);
          _platform.observeSharedRadio = diagnostics?.tracing ?? false;
          diagnostics?.count(P9Metric.radioStart);
          if (admission) diagnostics?.count(P9Metric.admissionAttempt);
          _mayRetryBusy = retryUntil == null && (admission || _privateRecovery);
          // Split only one clean, verified trio recovery. Never extend a
          // BUSY retry or insert a handoff after an uncertain release.
          final lost = _lostAt;
          if (afterRelay && _members == 3 && _knownGroup &&
              lost != null && releaseId == null && deadline == null) {
            // Reserve the last scan even if the first search never saw
            // an announcement. Charge startup beyond one heartbeat to
            // the first leg, reserving at least 12 s for the next one.
            final budget = (lost + _pulseMs + _rendezvousMs - _radioStart)
                .clamp(_minimumLegMs + _scanMs, _rendezvousMs);
            final step = turn?.step ??
                (host ? _PrivateStep.offer : _PrivateStep.searchAgain);
            _trioTurn = _TrioTurn(
              step,
              until: _radioStart + budget,
              shortOffer: step == _PrivateStep.offer,
            );
            // When the scanner takes over, cover a late peer's swap
            // and keep a final 12 s search in the same budget.
            // A silent successor instead offers first, then listens.
            final first = switch (turn?.step) {
              _PrivateStep.searchAgain => budget - _minimumLegMs,
              _PrivateStep.offer => _swapMs,
              // Reserve two independent searches after a prompt offer.
              _ when host && budget == _rendezvousMs => budget - 2 * _minimumLegMs,
              _ => budget - _scanMs,
            };
            _windowEnds = _radioStart + first;
          } else {
            final windowMs = checkRelayFor?.inMilliseconds ??
                switch ((admission, afterRelay, host)) {
                  (true, _, _) => 60000,
                  (_, true, _) => _rendezvousMs,
                  // Preserve a full 16 s discovery on every repeat.
                  // A 12 s search could miss every slow list indefinitely.
                  (_, _, true) when turn != null => turn.offerMs,
                  (_, _, true) => 32000,
                  _ => _scanMs,
                };
            _windowEnds = deadline ?? _radioStart + windowMs;
            // Keep the original deadline. Divide the remainder once,
            // only if each new scan has at least two heartbeat periods.
            if (retryUntil == null && turn?.until != null && !host &&
                _windowEnds - _radioStart >= 4 * _pulseMs) {
              _windowEnds = _radioStart + (_windowEnds - _radioStart) ~/ 2;
            }
          }
          status = admission
              ? (host ? 'Preparazione dell’invito' : 'Ricerca dell’invito')
              : 'Ricerca dei membri ammessi';
          _notify();
          try {
            diagnostics?.mark('radio', 'call');
            if (!await _platform.startSharedOutingRadio(id)) {
              throw PlatformException(code: 'RADIO_NOT_READY');
            }
            if (!_current(id)) return;
            diagnostics?.mark('radio', 'ready');
            _phase = host ? 'annuncio' : 'ricerca';
            _contactDeadline(
              id,
              Duration(milliseconds: _windowEnds - _elapsed),
              reason: _windowExpired,
            );
            if (host) {
              attempts++;
              diagnostics?.count(P9Metric.create);
              unawaited(_negotiate(id));
            } else {
              diagnostics?.count(P9Metric.discover);
              scans++;
              _scanningSince = _elapsed;
              await _contactIo(
                _platform.discoverGroupPeers(
                  sessionId: id,
                  declaredName: null,
                  hostCode: code,
                ),
              );
              _discoveryReady = _current(id);
              diagnostics?.mark('discovery', _discoveryReady ? 'ready' : 'interrupted');
            }
          } catch (error) {
            if (_current(id)) await _radioFailure(error);
          }
        }),
      ),
    );
  }

  // ActionListener acknowledges a request, independently of connection info.
  // Never hold the serial queue (including Stop) waiting for that callback.
  Future<void> _negotiate(String id, {String? peer}) async {
    try {
      if (peer == null) {
        await _platform.createOwnerGroup(id, _match!, null);
      } else {
        await _platform.connectPeer(
          sessionId: id,
          peerId: peer,
          userConsented: true,
        );
      }
    } catch (error) {
      await _queue(() async {
        if (_current(id) && !_socketArmed) await _radioFailure(error);
      });
    }
  }

  Future<void> _radioFailure(Object error) {
    final code = error is PlatformException ? error.code : null;
    diagnostics?.mark('radio', switch (code) {
      'PERMISSION_DENIED' => 'denied',
      'WIFI_DISABLED' => 'disabled',
      'WIFI_DIRECT_UNSUPPORTED' => 'unavailable',
      'LOCATION_SERVICES_DISABLED_P2P' => 'blocked',
      _ => 'failed',
    });
    final busy =
        error is PlatformException &&
        error.details == 2 && // WifiP2pManager.BUSY
        (code == 'P2P_CREATE_GROUP_FAILED' || code == 'CONNECT_PEER_FAILED_2');
    final message = switch (code) {
      'WIFI_DISABLED' => 'Attiva il Wi-Fi e riprova',
      'LOCATION_SERVICES_DISABLED_P2P' => 'Attiva Posizione e riprova',
      'PERMISSION_DENIED' => 'Verifica i permessi Wi-Fi Direct',
      'OUTING_RUNTIME_REQUIRED' => 'Uscita terminata',
      'WIFI_DIRECT_UNSUPPORTED' => 'Wi-Fi Direct non supportato',
      'P2P_CLEANUP_IN_PROGRESS' => 'Android deve ancora rilasciare il gruppo',
      'P2P_OPERATION_IN_PROGRESS' => 'Wi-Fi Direct già in uso',
      'P2P_HOST_NOT_ADVERTISED' => 'Annuncio non disponibile',
      _ when busy => 'Wi-Fi Direct occupato',
      _ =>
        _dialing ? 'Connessione non riuscita' : 'Wi-Fi Direct non disponibile',
    };
    return _retryAfter(
      message,
      failure: _dialing ? P9Metric.connectError : P9Metric.radioError,
      retryBusy: busy && _mayRetryBusy,
    );
  }

  void _onRadioEvent(Map<String, Object?> event) {
    if (event['type'] == 'p9_observation') {
      diagnostics?.native(event);
      return;
    }
    final id = _radio;
    if (id == null || event['session_id'] != id || !_current(id)) return;
    if (event['type'] == 'p2p_disconnected') {
      _lost('Collegamento interrotto', id: id);
      return;
    }
    if (event['type'] == 'p2p_state_changed' && event['enabled'] == false) {
      _lost('Wi-Fi Direct disattivato', id: id);
      return;
    }
    unawaited(
      _queue(() async {
        if (!_current(id)) return;
        switch (event['type']) {
          case 'peers_updated':
            if (_host ||
                _dialing ||
                !_discoveryReady ||
                event['peers'] is! List) {
              diagnostics?.mark('peers', 'ignored', _host ? 1 : _dialing ? 2 : !_discoveryReady ? 3 : 4);
              return;
            }
            final peers = event['peers']! as List;
            for (final peer in peers) {
              if (peer is! Map ||
                  peer['group_hint'] != _match ||
                  peer['peer_id'] is! String) {
                continue;
              }
              diagnostics?.mark('peers', 'match', peers.length);
              _phase = 'negoziazione';
              _dialing = true;
              matchMs = _elapsed - _radioStart;
              diagnostics?.gauge(P9Metric.matchMs, matchMs!);
              _stopScanClock();
              status = 'Connessione in corso · controlla le richieste Android';
              _notify();
              if (!_admission) {
                _contactDeadline(id, const Duration(seconds: 22));
              }
              attempts++;
              diagnostics?.count(P9Metric.dial);
              unawaited(_negotiate(id, peer: peer['peer_id'] as String));
              return;
            }
            diagnostics?.mark('peers', 'noMatch', peers.length);
          case 'group_formed':
            if (_socketArmed || (!_host && !_dialing)) {
              diagnostics?.mark('socket', 'ignored', _socketArmed ? 1 : 2);
              return;
            }
            final addr = event['group_owner_host'];
            if (addr is! String ||
                InternetAddress.tryParse(addr) == null ||
                event['role'] != (_host ? 'group_owner' : 'client')) {
              diagnostics?.mark('socket', addr is! String || InternetAddress.tryParse(addr) == null
                  ? 'noAddress' : 'wrongRole');
              return;
            }
            _stopScanClock();
            groupMs = _elapsed - _radioStart;
            diagnostics?.count(P9Metric.formed);
            _phase = 'socket';
            _socketArmed = true;
            diagnostics?.mark('socket', 'call');
            final transport = _socket;
            if (_host && _listener != null) {
              try {
                await _listener.listen(
                  addr,
                  _port,
                  (client, first) => _accept(id, client, first),
                  () => _lost('Listener chiuso', id: id),
                );
                diagnostics?.mark('socket', 'ready');
              } catch (_) {
                diagnostics?.mark('socket', 'failed');
                if (_current(id)) await _retryAfter('Listener non disponibile');
                return;
              }
            } else if (_host) {
              if (transport is TcpWifiDirectSocketTransport) {
                transport.pairedOwnerAddress = addr;
              }
              await transport.startGroupOwnerServer(
                port: _port,
                onSocketOpen: (_) => _opened(id),
                onLineReceived: (line) => _line(id, line),
                onSocketDisconnected: (reason) => _lost(reason, id: id),
                onSocketError: (code, _) => _lost(code, id: id),
              );
            } else {
              await _contactIo(
                transport.connectAsClient(
                  host: addr,
                  port: _port,
                  onSocketOpen: (_) => _opened(id),
                  onLineReceived: (line) => _line(id, line),
                  onSocketDisconnected: (reason) => _lost(reason, id: id),
                  onSocketError: (code, _) => _lost(code, id: id),
                ),
              );
            }
            if (_current(id) && inviting) {
              _room = _match!.substring('inv-'.length);
              status = 'Invito aperto';
              _notify();
            }
        }
      }),
    );
  }

  // Keep the listener on the P2P address. Two clients can reach a new
  // relay together. Stage one commitment under the first link's deadline,
  // without opening another P9 session until the first is authenticated.
  bool _accept(String id, WifiDirectIncomingSocket client, String first) {
    if (!_current(id) ||
        _leaving != null ||
        _clients.length >= 2 ||
        _waitingClient != null ||
        (_extraInvite && (_room == null || _elapsed >= _windowEnds)) ||
        (_clients.isNotEmpty && (_admission || deliveringWithdrawal))) {
      return false;
    }
    try {
      final commit = base64Decode(first);
      if (commit.length != 33 || commit.first != 1) return false;
    } on FormatException {
      return false;
    }
    if (_clients.isNotEmpty && !connected) {
      if (!_canStageClient) return false;
      _waitingClient = (client, first);
      void reject() {
        if (!identical(_waitingClient?.$1, client)) return;
        _waitingClient = null;
        unawaited(client.close());
      }

      client.bind(
        line: (_) => reject(),
        disconnected: (_) => reject(),
        failed: (_, _) => reject(),
      );
      return true;
    }
    final slot = _clients.containsKey(0) ? 1 : 0;
    _clients[slot] = client;
    _lastFrame[slot] = _elapsed;
    void lost(String reason) => unawaited(
      _queue(() async {
        if (_current(id) && identical(_clients[slot], client)) {
          await _drop(id, slot, reason);
        }
      }),
    );
    client.bind(
      line: (line) => _line(id, line, slot, client),
      disconnected: lost,
      failed: (code, _) => lost(code),
    );
    _opened(id, slot, client);
    unawaited(_line(id, first, slot, client));
    return true;
  }

  Future<void> _drop(String id, int slot, String reason) async {
    if (_leaving != null) {
      await _clients.remove(slot)?.close();
      if (_clients.isEmpty) _interruptContact();
      return;
    }
    if (_clients.length < 2 || !_verified.any((s) => s != slot)) {
      await _retryAfter(reason);
      return;
    }
    if (reason == 'Collegamento scaduto' ||
        reason == 'Collegamento rifiutato') {
      lastFailure = 'secondo socket · $reason';
    }
    _lastFrame.remove(slot);
    await _clients.remove(slot)?.close();
    await _onContactCommand('drop', id, args: {'slot': slot});
    await _retireExtraInvite(id);
  }

  void _opened(String id, [int slot = 0, WifiDirectIncomingSocket? client]) =>
      unawaited(
        _queue(() async {
          if (!_current(id)) return;
          if (client != null && !identical(client, _clients[slot])) return;
          if (!connected) {
            _phase = 'autenticazione';
            socketMs = _elapsed - _radioStart;
          }
          if (!_admission && !connected) {
            _contactDeadline(id, const Duration(seconds: 12));
          }
          _lastRx = _elapsed;
          diagnostics?.count(P9Metric.socketOpen);
          status = 'Verifica del collegamento';
          await _onContactCommand(
            'open',
            id,
            args: {
              'slot': slot,
              'host': _host,
              'admission': _admission || _extraInvite,
            },
          );
        }),
      );

  Future<void> _line(
    String id,
    String line, [
    int slot = 0,
    WifiDirectIncomingSocket? client,
  ]) => _queue(() async {
    if (client != null && !identical(client, _clients[slot])) return;
    if (!_current(id)) return;
    if (_extraInvite && !_verified.contains(slot) && _elapsed >= _windowEnds) {
      await _drop(id, slot, 'Finestra Wi-Fi Direct terminata');
      return;
    }
    try {
      if (line.length > 21900) {
        throw const FormatException('Frame troppo grande');
      }
      final frame = base64Decode(line);
      diagnostics?.count(P9Metric.rx);
      framesIn++;
      bytesIn += line.length + 1;
      // Native code consumes this estimate only on an authenticated pulse.
      final fix = connected && _member && !deliveringWithdrawal
          ? readLiveFix?.call()
          : null;
      await _onContactCommand(
        'receive',
        id,
        args: {
          'frame': frame,
          'slot': slot,
          if (fix != null) ...{
            'time': fix.ts.millisecondsSinceEpoch,
            'segment': fix.segment + 1,
            'latitude': (fix.lat * 1e7).round(),
            'longitude': (fix.lon * 1e7).round(),
            'accuracy': (fix.accuracyM * 10).round(),
          },
        },
      );
      if (_current(id) &&
          (client == null || identical(client, _clients[slot]))) {
        if (client != null && _verified.contains(slot)) {
          _lastFrame[slot] = _elapsed;
        }
        if (client == null || _verified.contains(slot)) _lastRx = _elapsed;
      }
    } catch (_) {
      if (_current(id)) await _drop(id, slot, 'Collegamento rifiutato');
    }
  });

  // A platform error may arrive after P9 has already prepared a frame.
  // Only a successful cancellation on the same native contact proves
  // nothing was sent or reserved. Apply and socket errors stay fatal.
  Future<Map<String, Object?>?> _inviteCommand(
    String id,
    Map<String, Object?> args, {
    bool retryClose = true,
  }) async {
    final attempt = ++_inviteAttempt;
    const limit = Duration(seconds: 4);
    try {
      return await _call('inviteControl', contact: id, args: {
        ...args,
        'attempt': attempt,
      }).timeout(limit);
    } on PlatformException {
      if (!_current(id) || _leaving != null) return null;
      final cancelled = await _call('cancelInviteControl', contact: id, args: {
        'attempt': attempt,
      }).timeout(limit);
      if (cancelled['unsent'] != true) rethrow;
      if (!_current(id) || _leaving != null) return null;
      if (!_host) {
        _forgetClientInvite();
        _reportInviteFailure();
        _notify();
      } else if (args['code'] != null) {
        // The requester never received the code. Withdraw it now.
        _reportInviteFailure();
        await _retireExtraInvite(id);
      } else if (retryClose) {
        // Private advertisement already restored. Retry the notice once.
        return _inviteCommand(id, args, retryClose: false);
      }
      return null;
    }
  }

  Future<void> _onContactCommand(
    String method,
    String id, {
    Map<String, Object?> args = const {},
  }) async {
    if (!_current(id) || _leaving != null && method != 'receive') return;
    try {
      final result = method == 'inviteControl'
          ? await _inviteCommand(id, args)
          : await _call(method, contact: id, args: args);
      if (result == null) return;
      // Only local completion matters after we have sent the notice. In-flight
      // requests must not trigger more writes or reopen an admission.
      if (_leaving != null && result['withdrawalPending'] != false) return;
      if (_current(id)) await _apply(result, radio: id);
    } catch (error) {
      if (!_current(id)) return;
      if (method == 'receive' && _clients.length == 2) {
        await _drop(id, args['slot'] as int, 'Collegamento rifiutato');
      } else {
        // The inner deadline can fire one heartbeat before Dart's
        // outer timeout. Still close the entire failed contact.
        await _retryAfter(
          'Collegamento rifiutato',
          lastPulse: method == 'pulse' && error is PlatformException &&
              error.code == 'SHARED_OUTING_PULSE_FAILED' &&
              _elapsed - _lastRx >= _silentLinkMs - _pulseMs,
        );
      }
    }
  }

  // Only after the three members have actually met. The surviving socket
  // must still be verified and pass the normal silence checks on every tick.
  bool get _keepTrioPair =>
      _hadTrio && _knownGroup && _members == 3 && present == 1 &&
      _verified.length == 1 && _leaving == null && !_withdrawalPending;

  Future<void> _heartbeat() async {
    if (!active || !connected || _radio == null) return;
    final now = _elapsed;
    for (final entry in _lastFrame.entries.toList()) {
      // Reading the SAS may take longer than the ordinary link handshake.
      // The public invitation still ends after at most one minute.
      if (_extraInvite && !_verified.contains(entry.key) && sas != null) {
        continue;
      }
      if (now - entry.value >=
          (_verified.contains(entry.key) ? _silentLinkMs : 12000)) {
        await _drop(_radio!, entry.key, 'Collegamento scaduto');
        return;
      }
    }
    if (now - _lastRx >= _silentLinkMs) {
      await _retryAfter('Collegamento scaduto');
    } else if (!_keepTrioPair &&
        _rotation.shouldYield(_members, now - _leaseStartedAt,
            idle: _syncIdle, present: present)) {
      rotations++;
      await _retryAfter('Ricerca degli altri membri');
    } else {
      await _onContactCommand('pulse', _radio!);
      if (connected && _fixes.isNotEmpty) _notify();
    }
  }

  bool _current(String id) => active && !_ending && _radio == id;

  // Only one I/O runs on the serial queue. Stop or a definitive group loss
  // must be able to reach cleanup even when a TCP flush never completes.
  Future<void> _contactIo(Future<void> operation, {Duration? timeout}) async {
    final cancel = _pendingIo = Completer<void>();
    try {
      final result = Future.any([operation, cancel.future]);
      await (timeout == null ? result : result.timeout(timeout));
    } finally {
      _pendingIo = null;
    }
  }

  void _interruptContact() {
    _ending = true;
    final leaving = _leaving;
    if (leaving != null && !leaving.isCompleted) leaving.complete();
    final pending = _pendingIo;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  void _contactDeadline(
    String id,
    Duration duration, {
    String reason = 'Collegamento in attesa',
  }) {
    _radioTimer?.cancel();
    late final Timer deadline;
    _radioTimer = deadline = Timer(duration, () {
      if (!connected && _radioTimer == deadline) _lost(reason, id: id);
    });
  }

  void _lost(String reason, {String? id}) {
    final contact = id ?? _radio;
    if (contact == null || !_current(contact)) return;
    _interruptContact();
    if (_leaving != null) return;
    unawaited(
      _queue(() async {
        if (active && _radio == contact) await _retryAfter(reason);
      }),
    );
  }

  // On relay loss the two clients were both scanners. Use their verified
  // inner link's roles once instead.
  bool? _recoveryRole(P9Metric cause, bool? relayRole) {
    // Stop + fresh admission can leave four tickets for three radios.
    // A recent, authenticated inner link still identifies the two peers.
    // Never infer a pair from a larger roster or change scheduled rotation.
    if (_canContactMembers && cause != P9Metric.rotation && relayRole != null) {
      return relayRole;
    }
    if (!_knownGroup) return null;
    if (cause == P9Metric.rotation) {
      // Only one lease may have expired. Its verified partner sees a
      // socket loss and keeps its role. Match it for this first private
      // attempt, leaving a slot for the missing member as usual.
      return connected && _members == 3 && present == 1 ? _host : null;
    }
    if (!connected) return null;
    if (_members == 2 || present == 1) return _host;
    // A returning relay looks for the new group formed by its clients.
    if (_host && present == 2) return false;
    return null;
  }

  Future<void> _retryAfter(
    String reason, {
    P9Metric? failure,
    bool retryBusy = false,
    bool lastPulse = false,
  }) async {
    if (_leaving != null) {
      _interruptContact();
      return;
    }
    final cause =
        failure ??
        switch (reason) {
          'Collegamento interrotto' => P9Metric.disconnected,
          'Wi-Fi Direct disattivato' => P9Metric.disabled,
          'Ricerca degli altri membri' => P9Metric.rotation,
          _windowExpired ||
          'Collegamento in attesa' ||
          'Collegamento scaduto' => P9Metric.timeout,
          'Collegamento rifiutato' ||
          'Autorizzazione terminata' => P9Metric.rejected,
          _ => P9Metric.socketLost,
        };
    final check = _canContactMembers && _match == _hint ? _relayCheck : null;
    final checked = check != null;
    final emptyCheck = checked && !_dialing && cause == P9Metric.timeout;
    if (!emptyCheck && cause != P9Metric.rotation) {
      lastFailure = '$_phase · ${failure == null ? cause.name : reason}';
    }
    if (emptyCheck) diagnostics?.mark('discovery', 'timed_out');
    if (!emptyCheck) diagnostics?.count(cause);
    final run = _generation;
    // The old relay has no inner role. Two verified sockets prove it
    // should look for the survivors too. Only an exact trio keeps cycling.
    final linkLost = cause == P9Metric.disconnected ||
        cause == P9Metric.socketLost ||
        cause == P9Metric.timeout;
    final returningRelay = linkLost && _members >= 3 && connected &&
        _host && present == 2 && _verified.length == 2;
    final role = returningRelay && _members > 3 ? false : _recentRelayRole;
    final recoveryHost = checked ? true : _recoveryRole(cause, role);
    final afterRelay = _members >= 3 &&
        recoveryHost != null && (checked || role != null);
    if (role != null && recoveryHost != null) {
      diagnostics?.count(P9Metric.relayRecovery);
    }
    // The other client may already be listening. Allow for one heartbeat
    // between its loss and our observation. Probe before offering.
    final gap = _relayGapUntil, inner = _innerRxAt;
    const lead = _scanMs - _pulseMs;
    // A missing FIN can leave both peers "present". Only traffic from
    // the outer link *after* the inner went quiet suggests a head start.
    // With equal silence the scanner must still listen first.
    final observedGap = _members == 3 && gap != null &&
        _elapsed - (gap - _detectionMs) >= lead;
    final lateScanner = role == false && recoveryHost == false &&
        _members == 3 &&
        (observedGap ||
            inner != null && _elapsed - inner < _detectionMs &&
                _lastRx - inner >= lead);
    // If both links went quiet, either client may be first to notice.
    // Use complementary roles, then swap early enough to meet even
    // when the other client has already changed sides.
    final silent = !lateScanner && role != null && recoveryHost == role &&
        _members == 3 && present == 2 && _elapsed - _lastRx >= lead;
    // Once the role expires, listen first regardless of the previous
    // role. The peer may still be in the last heartbeat of its turn.
    final tail = recoveryHost == false && _members == 3 && gap != null &&
        _elapsed >= gap && _elapsed - gap < _pulseMs;
    final checkRelay =
        (role == true && recoveryHost == true || lateScanner || silent || tail) &&
        connected && _members >= 3 && (linkLost || silent && lastPulse);
    final turn = _trioTurn;
    final emptyTurn = turn != null && !checked && _knownGroup && _members == 3 &&
        !_admission && _match == _hint && !connected && _clients.isEmpty &&
        _waitingClient == null && _verified.isEmpty && !_dialing &&
        socketMs == null && reason == _windowExpired;
    // A fast private rejoin may find both sockets occupied while the
    // owner is still detecting the lost one. Never evict a live guest.
    // Wait out that single detection cycle, then require a fresh TXT.
    final lost = _lostAt;
    final earlyClose = (turn != null || checked) &&
        reason == 'remote_socket_closed' && _dialing && socketMs != null &&
        !connected && _verified.isEmpty && !_admission && _privateRecovery &&
        _members == 3 && lost != null && _elapsed - lost < _detectionMs;
    final wasAdmission = _admission;
    final retryWindow = retryBusy && (wasAdmission || _privateRecovery);
    final wasRendezvous = _relayRendezvous;
    if (!checked && (connected || recoveryHost != null)) {
      final now = _lostAt = _elapsed;
      if (now - _connectedAt >= 45000) _retry.linked();
    }
    await _releaseContact();
    if (!active || run != _generation) return;
    if (!radioReleased) {
      // Reuse the normal reconnect delay for one stopAll on the same ID.
      // A second failure leaves only the explicit release action.
      if (emptyTurn ||
          recoveryHost != null &&
              (_knownGroup || afterRelay && _canContactMembers)) {
        _verifiedReleaseId = _cleanupId;
        // A failed handoff abandons the old deadline. Only a confirmed
        // release can start a fresh private scan, also on explicit retry.
        _resumeKnown(
          _retry.nextDelay(),
          host: recoveryHost ?? false,
          afterRelay: afterRelay,
          turn: emptyTurn ? const _TrioTurn(_PrivateStep.search) : null,
        );
      }
      _notify();
      return;
    }
    if (retryWindow && _elapsed < _windowEnds) {
      diagnostics?.count(P9Metric.retry);
      diagnostics?.count(P9Metric.busyRetry);
      _beginLater(
        Duration.zero,
        host: _host,
        code: _match!,
        admission: wasAdmission,
        retryUntil: _windowEnds,
        checkRelayFor: check,
        turn: turn,
        afterRelay: wasRendezvous,
      );
      return;
    }
    if (emptyCheck) {
      _resumeKnown(Duration.zero, host: true, afterRelay: afterRelay, turn: turn);
      return;
    }
    final hint = _hint;
    if (hint == null || _members < (deliveringWithdrawal ? 1 : 2)) {
      status = _scope == null && failure == null
          ? 'Richiesta chiusa · riprova con un invito aperto'
          : reason;
      _notify();
      return;
    }
    status = 'Registro locale · riconnessione in attesa';
    _notify();
    diagnostics?.count(P9Metric.retry);
    if (earlyClose) {
      _resumeKnown(
        Duration(milliseconds: max(0, lost + _detectionMs - _elapsed)),
        host: false,
        turn: const _TrioTurn(_PrivateStep.searchAgain),
      );
      return;
    }
    if (emptyTurn) {
      final end = turn.until;
      if (end != null && _windowEnds < end && _elapsed < end) {
        _resumeKnown(Duration.zero, host: false, turn: turn);
      } else {
        final next = turn.next;
        _resumeKnown(
          _retry._trioRest(next, _elapsed - _windowEnds),
          host: next.step.host,
          turn: next,
        );
      }
      return;
    }
    final delay = _retry.nextDelay();
    if (checkRelay && silent && recoveryHost == true) {
      _resumeKnown(
        Duration.zero,
        host: true,
        afterRelay: true,
        turn: const _TrioTurn(_PrivateStep.offer),
      );
    } else if (checkRelay) {
      diagnostics?.count(P9Metric.relayCheck);
      // Both a verified head start and joint silence call for the
      // same scanner probe. When the role expired, first wait normally.
      final temporary = lateScanner || silent || tail;
      final listen = tail
          ? Duration(milliseconds: max(1, _swapMs - delay.inMilliseconds))
          : temporary || observedGap ? _probe : delay;
      _beginLater(
        tail ? delay : Duration.zero,
        host: false,
        code: hint,
        admission: false,
        checkRelayFor: listen,
        turn: temporary ? const _TrioTurn(_PrivateStep.searchAgain) : null,
      );
    } else {
      // A returning relay starts with the same 16 s scan as before.
      // Only after verified trio loss, bound its next gaps as well.
      _resumeKnown(
        delay,
        host: recoveryHost,
        afterRelay: afterRelay,
        turn: returningRelay && _members == 3 && _knownGroup
            ? const _TrioTurn(_PrivateStep.searchAgain)
            : null,
      );
    }
  }

  void _stopScanClock() {
    if (_scanningSince < 0) return;
    scanMs += _elapsed - _scanningSince;
    _scanningSince = -1;
  }

  Future<void> _releaseContact() async {
    final id = _radio;
    _relayOwnerNext = null;
    _relayGapUntil = _innerRxAt = null;
    _relayCheck = null;
    _trioTurn = null;
    _relayRendezvous = false;
    _verifiedReleaseId = null;
    _radio = null;
    _ending = false;
    _radioTimer?.cancel();
    _radioTimer = null;
    _stopScanClock();
    if (connected) diagnostics?.count(P9Metric.linkDown);
    connected = approved = _admission = _extraInvite = false;
    _inviteFailed = false;
    _forgetClientInvite();
    _requestedByPeer = false;
    _liveTimer?.cancel();
    _fixes.clear();
    _lastUpdate.clear();
    _peers.clear();
    _verified.clear();
    _lastFrame.clear();
    final clients = [..._clients.values, ?_waitingClient?.$1];
    _waitingClient = null;
    _clients.clear();
    await _listener?.close();
    await Future.wait(clients.map((client) => client.close()));
    _syncIdle = false;
    _room = sas = null;
    await _socket.close();
    if (id == null) return;
    await _call(
      'closeLink',
      contact: id,
    ).onError<PlatformException>((_, _) => {});
    _cleanupId ??= id;
    await _confirmCleanup();
  }

  Future<bool> confirmRadioReleased() => _queue(() async {
    if (active) return false;
    await _confirmCleanup();
    return radioReleased;
  });

  Future<void> _confirmCleanup() async {
    final id = _cleanupId;
    if (id == null) return;
    try {
      diagnostics?.mark('release', 'call');
      await _platform.stopAll(sessionId: id, reason: 'shared_contact_closed');
      diagnostics?.count(P9Metric.cleanup);
      _cleanupId = null;
    } catch (_) {
      diagnostics?.count(P9Metric.cleanupPending);
      status = 'Android deve ancora rilasciare il gruppo';
    }
  }

  Future<T> _queue<T>(Future<T> Function() action) {
    final operation = _tail.then((_) => action());
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }

  Future<Map<String, Object?>> _call(
    String method, {
    String? generation,
    String? contact,
    Map<String, Object?> args = const {},
  }) async =>
      await _channel.invokeMapMethod<String, Object?>(method, {
        'generation': generation ?? _generation,
        'contact': contact,
        ...args,
      }) ??
      {};

  Future<void> _apply(Map<String, Object?> result, {String? radio}) async {
    var releaseAfterReceipt = false;
    final scope = result['scope'] as String?;
    if (scope != _scope || result['hint'] != _hint) {
      _hadTrio = false;
      _relayOwnerNext = null;
      _relayGapUntil = _innerRxAt = null;
      _trioTurn = null;
      _relayRendezvous = false;
    }
    var transitioned =
        scope != _scope ||
        _member != (result['member'] == true) ||
        _mayInvite != (result['invite'] == true);
    if (scope != _scope) {
      trails.clear();
      _views.clear();
      _scope = scope;
    }
    _own = result['own'] as String?;
    _hint = result['hint'] as String?;
    _member = result['member'] == true;
    if (_withdrawalPending &&
        result['withdrawalPending'] == false &&
        (_leaving != null || deliveringWithdrawal) &&
        radio != null &&
        _current(radio)) {
      diagnostics?.count(P9Metric.withdrawalConfirmed);
    }
    _withdrawalPending = result['withdrawalPending'] == true;
    // Keep names through a temporary radio gap only while this authority
    // still recognises both members. Never recover them from stored trails.
    final names = <String, String>{};
    if (active && _member && _scope != null && !_withdrawalPending) {
      for (final entry in (result['names'] as Map? ?? const {}).entries) {
        if (entry.key is! String || entry.key == _own || entry.value is! String) continue;
        if (checkedName(entry.value as String) case final name?) {
          names[entry.key as String] = name;
        }
      }
    }
    final local = active && !_withdrawalPending && (_member || _scope == null)
        ? checkedName(result['displayName'] as String?) : null;
    if (!mapEquals(names, _participantNames) || local != _displayName) {
      _participantNames = Map.unmodifiable(names);
      _displayName = local;
      transitioned = true;
    }
    _mayInvite = result['invite'] == true;
    final previousMembers = _members;
    _members = result['members'] as int? ?? 0;
    if (!_member || _members != 3) _hadTrio = false;
    stored = result['stored'] as int? ?? 0;
    verified = result['verified'] as int? ?? 0;
    ramAck = result['volatileAck'] as int? ?? ramAck;
    diskAck = result['durableAck'] as int? ?? diskAck;
    revocable = (result['revocable'] as Map?)?.cast<String, String>() ?? {};
    if (radio != null && _current(radio)) {
      diagnostics?.observeLink(result);
      if (sas == null && result['sas'] != null) {
        sasMs = _elapsed - _radioStart;
        diagnostics?.count(P9Metric.sasShown);
      }
      final wasConnected = connected;
      connected = result['connected'] == true;
      final idle = result['idle'] == true;
      if (_syncIdle != idle) transitioned = true;
      _syncIdle = idle;
      final peers = (result['peers'] as List?)?.cast<String>().toSet() ?? {};
      if (!setEquals(_peers, peers)) transitioned = true;
      final now = _elapsed;
      if (connected && present == 2 && peers.length == 1) {
        diagnostics?.count(P9Metric.peerDrop);
        // The relay can see one radio drop before the other. Keep the
        // already authenticated role for at most one loss detection cycle.
        // More pulses from the same relay must not renew this deadline.
        if (_relayOwnerNext != null) _relayGapUntil = now + _detectionMs;
      }
      // The signed roster can grow before the new inner link authenticates.
      // Time spent with the old roster is not time searching for a new member.
      // Retain the same protection for the pair left after a trio splits.
      if (connected &&
          (_members > previousMembers ||
              _members == 3 && present == 2 && peers.length == 1)) {
        _leaseStartedAt = now;
      }
      final fullTrio = connected && _knownGroup && _members == 3 && peers.length == 2;
      if (fullTrio) _hadTrio = true;
      if (fullTrio && present < 2) {
        diagnostics?.count(P9Metric.trioUp);
        if (_host) diagnostics?.count(P9Metric.relayUp);
        // A complete, authenticated triangle resolves previous misses, even
        // when a second relay disappears within the usual 45 s grace period.
        _retry.linked();
      }
      _peers = peers;
      if (present > 1) _inviteFailed = false;
      // On success the bridge sends the signed admission before the close
      // notice. The new inner link can still be authenticating at that point.
      if (_clientInvite != null &&
          (!connected || present != 1 || !_mayInvite || _members > previousMembers)) {
        _forgetClientInvite();
        transitioned = true;
      }
      final priorSlots = _verified;
      _verified = (result['verifiedSlots'] as List?)?.cast<int>().toSet() ?? {};
      // On signed withdrawal the outer and inner links close in the same
      // reply. Keep the last role only until this generation is released.
      if (connected) {
        final client = !_host && _members >= 3 && _verified.contains(0);
        if (client && present == 2) {
          _relayOwnerNext = result['relayOwnerNext'] as bool?;
          final age = result['innerAgeMs'];
          _innerRxAt = _relayOwnerNext == false && _members == 3 &&
                  age is int && age >= 0
              ? now - age
              : null;
          _relayGapUntil = null;
        } else if (!client || present != 1 || _relayGapUntil == null) {
          _relayOwnerNext = null;
          _relayGapUntil = _innerRxAt = null;
        }
      }
      for (final slot in _verified.difference(priorSlots)) {
        if (_clients.containsKey(slot)) _lastFrame[slot] = now;
      }
      // The bridge clears the SAS once both sides consent. Start the
      // pending slot's 12 s verification then, without charging the time
      // spent comparing it or extending the original invitation window.
      if (_extraInvite && approved && sas != null && result['sas'] == null) {
        for (final slot in _clients.keys) {
          if (!_verified.contains(slot)) _lastFrame[slot] = now;
        }
      }
      if (connected && !wasConnected) {
        _relayCheck = null;
        _trioTurn = null;
        linkMs = now - _radioStart;
        firstFixMs = -1;
        maxIntervalMs = 0;
      }
      final seen = <String>{};
      for (final raw in (result['directs'] as List? ?? [result['direct']])) {
        if (raw is! Map || !connected) continue;
        final position = Map<String, Object?>.of(raw.cast<String, Object?>());
        final age = position.remove('ageMs') as int;
        final author = position['author'] as String;
        if (age < 0 || age > 30000) continue;
        seen.add(author);
        final old = _fixes[author];
        if (old != null && mapEquals(old.$1, position)) {
          _fixes[author] = (position, min(old.$2, now - age));
          continue;
        }
        _fixes[author] = (position, now - age);
        if (firstFixMs < 0) {
          firstFixMs = wasConnected ? now - _connectedAt : 0;
          diagnostics?.gauge(P9Metric.firstDirectMs, firstFixMs);
        }
        final prior = _lastUpdate[author];
        if (prior != null) maxIntervalMs = max(maxIntervalMs, now - prior);
        _lastUpdate[author] = now;
        transitioned = true;
        diagnostics?.count(P9Metric.directUpdates);
      }
      if (_fixes.keys.any((key) => !seen.contains(key))) transitioned = true;
      _fixes.removeWhere((key, _) => !seen.contains(key));
      sas = result['sas'] as String?;
      if (connected && !wasConnected) {
        final now = _elapsed;
        diagnostics?.count(P9Metric.linkUp);
        if (_admission) _recordAdmission();
        if (_lostAt != null) {
          diagnostics?.gauge(P9Metric.recoveryMs, now - _lostAt!);
        }
        _lastRx = _connectedAt = _leaseStartedAt = now;
        _phase = 'sessione';
        final run = _generation;
        _liveTimer?.cancel();
        _liveTimer = Timer.periodic(const Duration(milliseconds: _pulseMs), (_) {
          if (!connected || _pulseQueued || run != _generation) return;
          _pulseQueued = true;
          unawaited(
            _queue(_heartbeat).whenComplete(() => _pulseQueued = false),
          );
        });

        if (result['peer'] case final String peer) _rotation.linked(peer);
        final lost = _lostAt;
        if (lost != null) lastRecoveryMs = now - lost;
        _lostAt = null;
        _radioTimer?.cancel();
        _room = null;
        status = 'Membro verificato · presenza sul collegamento';
        transitioned = true;
      } else if (!connected && wasConnected) {
        diagnostics?.count(P9Metric.linkDown);
        status = 'Autorizzazione del collegamento terminata';
      }
      if (connected) status = _linkedStatus;
      if (_leaving != null) {
        status = 'Consenso ritirato · attendo la ricevuta';
        if (!_withdrawalPending) _interruptContact();
      } else if ((!deliveringWithdrawal && !_member && _scope != null) ||
          (wasConnected && !connected)) {
        // Only the native receipt for a verified and committed withdrawal
        // may outlive this link. Other authority losses still cancel now.
        releaseAfterReceipt = _member && result['withdrawalReceipt'] == true;
        if (!releaseAfterReceipt) _lost('Autorizzazione terminata', id: radio);
      }
    }
    final expected = (result['authors'] as Map?)?.cast<String, int>() ?? {};
    final authorityRevision = result['authorityRevision'] as int? ?? -1;
    final policyChanged = _authorityRevision != authorityRevision;
    _authorityRevision = authorityRevision;
    if (!mapEquals(expected, _wantedViews) || policyChanged) {
      _wantedViews = expected;
      // Hide a stale projection immediately on policy changes. Coalesce
      // native-to-Dart copies under bursts; rebuild each author only once.
      trails.removeWhere(
        (author, _) =>
            !expected.containsKey(author) ||
            policyChanged && expected[author] != _views[author],
      );
      _scheduleViews();
      transitioned = transitioned || _projectionVisible;
    }
    if (deliveringWithdrawal && !_withdrawalPending && active) {
      final run = _generation!;
      scheduleMicrotask(() => _endWithdrawalContact(run));
    }
    if (transitioned || sas != null) _notify();
    if (radio != null && _current(radio)) {
      final frames = result['frames'] as List? ?? const [];
      final slots = result['slots'] as List?;
      int? failedSlot;
      for (var i = 0; i < frames.length; i++) {
        final frame = frames[i];
        if (!_current(radio)) break;
        final slot = _host && _listener != null ? slots![i] as int : null;
        if (slot != null && slot == failedSlot) continue;
        final transport = slot == null ? _socket : _clients[slot]!;
        final line = base64Encode(frame as Uint8List);
        try {
          await _contactIo(
            transport.sendJsonLine(line),
            timeout: const Duration(seconds: 4),
          );
        } catch (_) {
          if (!_current(radio)) return;
          if (_leaving != null &&
              (slot == null || _clients.length < 2 || failedSlot != null)) {
            // The local change is durable. An unreachable peer leaves an
            // undelivered notice for explicit retry after this outing.
            _interruptContact();
            return;
          }
          if (slot == null || _clients.length < 2) rethrow;
          // A relay write can fail on the other socket. Finish the surviving
          // stream in order before asking P9 for its drop notification.
          if (failedSlot != null) {
            await _retryAfter('Socket interrotti');
            return;
          }
          failedSlot = slot;
          continue;
        }
        if (!_current(radio)) return;
        diagnostics?.count(P9Metric.tx);
        framesOut++;
        bytesOut += line.length + 1;
      }
      if (failedSlot != null) {
        if (_current(radio)) {
          await _drop(radio, failedSlot, 'Socket interrotto');
        }
        return;
      }
      if (releaseAfterReceipt) {
        _lost('Autorizzazione terminata', id: radio);
        return;
      }
      if (_leaving != null) return;
      final waiting = _waitingClient;
      if (waiting != null && connected) {
        _waitingClient = null;
        if (!_canStageClient || !_accept(radio, waiting.$1, waiting.$2)) {
          await waiting.$1.close();
        }
      }
      if (_extraInvite && _verified.length == 2) {
        _recordAdmission();
        await _retireExtraInvite(radio);
      }
      if (transitioned && connected && _host && _admission) {
        _admission = false;
        if (!await _platform.closeSharedInvite(radio, hint: _hint)) {
          _lost('Chiusura dell’invito da confermare', id: radio);
        }
      }
      // Flush all previous encrypted frames before sending a control reply.
      if (result['inviteSignal'] case final String signal) {
        await _inviteSignal(radio, signal);
      }
    }
  }

  void _recordAdmission() {
    diagnostics?.count(P9Metric.admitted);
    if (confirmMs != null) {
      diagnostics?.gauge(
        P9Metric.postConfirmMs,
        _elapsed - _radioStart - confirmMs!,
      );
    }
  }

  void _scheduleViews() {
    if (!_projectionVisible || _disposed) return;
    _viewTimer ??= Timer(const Duration(milliseconds: 350), () {
      _viewTimer = null;
      unawaited(_queue(_refreshViews));
    });
  }

  Future<void> _refreshViews() async {
    if (!_projectionVisible) return;
    final scope = _scope;
    final expected = Map<String, int>.of(_wantedViews);
    for (final author in expected.keys) {
      if (!_projectionVisible || _disposed) return;
      if (_views[author] == expected[author] && trails.containsKey(author)) {
        continue;
      }
      try {
        final points = await _channel.invokeMethod<Int64List>('view', {
          'author': author,
        });
        if (_projectionVisible &&
            !_disposed &&
            scope == _scope &&
            points != null &&
            _wantedViews[author] == expected[author]) {
          trails[author] = points;
          _views[author] = expected[author]!;
        }
      } on PlatformException {
        diagnostics?.count(P9Metric.viewError);
        trails.remove(author);
      }
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _viewTimer?.cancel();
    unawaited(_events?.cancel());
    unawaited(stop());
    super.dispose();
  }
}
