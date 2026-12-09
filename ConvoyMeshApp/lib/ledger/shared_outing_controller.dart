import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
    final base = 2 << min(_misses++, 5);
    return Duration(seconds: base + _random.nextInt(base ~/ 2 + 1));
  }

  void linked() => _misses = 0;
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
    required this.runtimePulse,
  }) : _channel = channel,
       _platform = platform ?? MethodChannelWifiDirectPlatformBridge(),
       _socket =
           socket ??
           (TcpWifiDirectSocketTransport(
             maxLineBytes: 21900,
             clientMaxAttempts: 3,
           )..pairedOnly = true),
       _retry = retry ?? SharedOutingRetry();

  final MethodChannel _channel;
  final MethodChannelWifiDirectPlatformBridge _platform;
  final WifiDirectSocketTransport _socket;
  final SharedOutingRetry _retry;
  final Future<void> Function() runtimePulse;
  final _clock = Stopwatch()..start();
  static const _port = 41072;

  Future<void> _tail = Future.value();
  StreamSubscription<Map<String, Object?>>? _events;
  Timer? _radioTimer, _runtimeTimer, _viewTimer;
  String? _generation, _radio, _hint, _scope, _own, _match, _room;
  bool _host = false, _admission = false, _dialing = false;
  bool _discoveryReady = false, _socketArmed = false;
  int _serial = 0, _members = 0, _lastRx = 0, _lastTx = 0, _connectedAt = 0;
  int _scanningSince = -1;
  bool _disposed = false, _member = false, _mayInvite = false;
  bool _projectionVisible = false;
  bool connected = false, approved = false;
  bool _syncIdle = false;
  Map<String, Object?>? direct;
  String? _cleanupId;
  bool get radioReleased => _cleanupId == null && _radio == null;
  String? sas;
  String status = 'Registro locale';
  int scans = 0, scanMs = 0, attempts = 0, framesIn = 0, framesOut = 0;
  int bytesIn = 0, bytesOut = 0, stored = 0, verified = 0;
  int ramAck = 0, diskAck = 0, lastRecoveryMs = 0;
  int? _lostAt;
  int _authorityRevision = -1;
  Map<String, String> revocable = {};
  Map<String, int> _wantedViews = {};
  final Map<String, int> _views = {};
  final Map<String, Int64List> trails = {};

  bool get active => _generation != null;
  bool get canInvite => active && _mayInvite;
  bool get canResume => !active && _member;
  bool get privateMap => active || _scope != null;
  bool owns(String author) => author == _own;
  bool get awaitingInvite => active && _scope == null;
  String? get room => _admission && _host ? _room : null;

  Future<bool> requestPermission() async {
    final env = await _platform.requestRequiredPermission();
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

  Future<void> start(SharedOutingStart mode, int flags, {String? room}) async {
    if (active) return;
    if (mode == SharedOutingStart.join &&
        !WifiDirectGroupOnboarding.validRoom(room ?? '')) {
      throw ArgumentError('Codice di ingresso non valido');
    }
    final run = _generation =
        'outing-${DateTime.now().microsecondsSinceEpoch}-${++_serial}';
    try {
      final result = await _queue(
        () => _call(
          'start',
          generation: run,
          args: {'mode': mode.name, 'flags': flags},
        ),
      );
      if (run != _generation) return;
      await _apply(result);
      _events ??= _platform.events.listen(
        _onRadioEvent,
        onError: (Object _) => _lost('Eventi Wi-Fi Direct non disponibili'),
      );
      _runtimeTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        // Pulse is independent of ready socket writes and SQLite.
        unawaited(runtimePulse());
        unawaited(_queue(_heartbeat));
      });
      if (mode == SharedOutingStart.join) {
        _beginLater(
          Duration.zero,
          host: false,
          code: 'inv-$room',
          admission: true,
        );
      } else {
        _resumeKnown(Duration.zero);
      }
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> invite() => _queue(() async {
    if (!canInvite) return;
    await _releaseContact();
    if (!canInvite) return;
    _room = WifiDirectGroupOnboarding.roomCode();
    _beginLater(
      Duration.zero,
      host: true,
      code: 'inv-${_room!}',
      admission: true,
    );
  });

  Future<void> retryJoin(String room) => _queue(() async {
    if (!awaitingInvite || !WifiDirectGroupOnboarding.validRoom(room)) return;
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

  Future<void> approve() => _queue(() async {
    if (sas == null || approved || _radio == null || !active) return;
    approved = true;
    _notify();
    await _onContactCommand('approve', _radio!);
  });

  Future<void> revoke(String ticket) => _queue(() async {
    if (active && revocable.containsKey(ticket)) {
      await _apply(
        await _call('revoke', args: {'ticket': ticket}),
        radio: _radio,
      );
    }
  });

  Future<void> withdraw() async {
    await _queue(() async {
      if (active && _member) {
        await _apply(await _call('withdraw'), radio: _radio);
      }
    });
    await stop();
  }

  void capture(LedgerPoint point, DateTime measuredAt) {
    final run = _generation;
    if (run == null || !_member) return;
    unawaited(
      _queue(() async {
        if (_generation != run || !_member) return;
        try {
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
          status = 'Registro condiviso non aggiornato';
          _notify();
        }
      }),
    );
  }

  Future<void> stop() async {
    final run = _generation;
    if (run == null) return;
    _generation =
        null; // Reject late GPS, socket events and writes immediately.
    _runtimeTimer?.cancel();
    _radioTimer?.cancel();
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
      status = 'Verifica chiusura del registro';
    } finally {
      _notify();
    }
  }

  void _resumeKnown(Duration delay) {
    final code = _hint;
    if (!active || code == null || _members < 2) {
      status = active && _scope == null
          ? 'In attesa di una nuova richiesta'
          : 'Registro locale · apri un invito per aggiungere partecipanti';
      _notify();
      return;
    }
    _beginLater(delay, host: _retry.hostNext(), code: code, admission: false);
  }

  void _beginLater(
    Duration delay, {
    required bool host,
    required String code,
    required bool admission,
  }) {
    _radioTimer?.cancel();
    _radioTimer = Timer(
      delay,
      () => unawaited(
        _queue(() async {
          if (!active) return;
          final id = _radio = '${_generation!}-${++_serial}';
          _host = host;
          _admission = admission;
          _match = code;
          _dialing = _discoveryReady = _socketArmed = false;
          status = admission
              ? (host ? 'Invito aperto' : 'Ricerca dell’invito')
              : 'Ricerca dei membri ammessi';
          _notify();
          try {
            await _confirmCleanup();
            if (_cleanupId != null ||
                !await _platform.startSharedOutingRadio(id)) {
              throw PlatformException(code: 'RADIO_NOT_READY');
            }
            if (!_current(id)) return;
            _radioTimer = Timer(
              Duration(seconds: admission ? 60 : (host ? 14 : 9)),
              () => _lost('Finestra Wi-Fi Direct terminata', id: id),
            );
            if (host) {
              attempts++;
              await _platform.createOwnerGroup(id, code, null);
            } else {
              scans++;
              _scanningSince = _clock.elapsedMilliseconds;
              await _platform.discoverGroupPeers(
                sessionId: id,
                declaredName: null,
                hostCode: code,
              );
              _discoveryReady = true;
            }
          } catch (_) {
            if (_current(id)) await _retryAfter('Wi-Fi Direct in attesa');
          }
        }),
      ),
    );
  }

  void _onRadioEvent(Map<String, Object?> event) {
    final id = _radio;
    if (id == null || event['session_id'] != id || !_current(id)) return;
    unawaited(
      _queue(() async {
        if (!_current(id)) return;
        switch (event['type']) {
          case 'peers_updated':
            if (_host ||
                _dialing ||
                !_discoveryReady ||
                event['peers'] is! List) {
              return;
            }
            final peers = event['peers']! as List;
            for (final peer in peers) {
              if (peer is! Map ||
                  peer['group_hint'] != _match ||
                  peer['peer_id'] is! String) {
                continue;
              }
              _dialing = true;
              _stopScanClock();
              if (!_admission) {
                _contactDeadline(id, const Duration(seconds: 22));
              }
              attempts++;
              try {
                await _platform.connectPeer(
                  sessionId: id,
                  peerId: peer['peer_id'] as String,
                  userConsented: true,
                );
              } catch (_) {
                await _retryAfter('Connessione Wi-Fi Direct in attesa');
              }
              return;
            }
          case 'group_formed':
            if (_socketArmed) return;
            final addr = event['group_owner_host'];
            if (addr is! String ||
                InternetAddress.tryParse(addr) == null ||
                (event['role'] == 'group_owner') != _host) {
              return;
            }
            _stopScanClock();
            _socketArmed = true;
            final transport = _socket;
            if (_host) {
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
              await transport.connectAsClient(
                host: addr,
                port: _port,
                onSocketOpen: (_) => _opened(id),
                onLineReceived: (line) => _line(id, line),
                onSocketDisconnected: (reason) => _lost(reason, id: id),
                onSocketError: (code, _) => _lost(code, id: id),
              );
            }
          case 'p2p_disconnected':
            await _retryAfter('Collegamento interrotto');
          case 'p2p_state_changed':
            if (event['enabled'] == false) {
              await _retryAfter('Wi-Fi Direct disattivato');
            }
        }
      }),
    );
  }

  void _opened(String id) => unawaited(
    _queue(() async {
      if (!_current(id)) return;
      if (!_admission) _contactDeadline(id, const Duration(seconds: 12));
      _lastRx = _lastTx = _clock.elapsedMilliseconds;
      status = 'Verifica del collegamento';
      await _onContactCommand(
        'open',
        id,
        args: {'host': _host, 'admission': _admission},
      );
    }),
  );

  Future<void> _line(String id, String line) => _queue(() async {
    if (!_current(id)) return;
    try {
      if (line.length > 21900) {
        throw const FormatException('Frame troppo grande');
      }
      final frame = base64Decode(line);
      framesIn++;
      bytesIn += line.length + 1;
      await _onContactCommand('receive', id, args: {'frame': frame});
      if (_current(id)) _lastRx = _clock.elapsedMilliseconds;
    } catch (_) {
      if (_current(id)) await _retryAfter('Collegamento rifiutato');
    }
  });

  Future<void> _onContactCommand(
    String method,
    String id, {
    Map<String, Object?> args = const {},
  }) async {
    if (!_current(id)) return;
    try {
      final result = await _call(method, contact: id, args: args);
      if (_current(id)) await _apply(result, radio: id);
    } catch (_) {
      if (_current(id)) await _retryAfter('Collegamento rifiutato');
    }
  }

  Future<void> _heartbeat() async {
    if (!active || !connected || _radio == null) return;
    final now = _clock.elapsedMilliseconds;
    if (now - _lastRx >= 105000) {
      await _retryAfter('Collegamento scaduto');
    } else if (_members > 2 &&
        _syncIdle &&
        now - _connectedAt >= 180000 &&
        now - _lastTx >= 2000) {
      // A quiet pair yields a bounded opportunity to other known members.
      await _retryAfter('Ricerca degli altri membri');
    } else if (now - _lastTx >= 42000) {
      await _onContactCommand('pulse', _radio!);
    }
  }

  bool _current(String id) => active && _radio == id;

  void _contactDeadline(String id, Duration duration) {
    _radioTimer?.cancel();
    _radioTimer = Timer(
      duration,
      () => _lost('Collegamento in attesa', id: id),
    );
  }

  void _lost(String reason, {String? id}) {
    final contact = id ?? _radio;
    if (contact == null) return;
    unawaited(
      _queue(() async {
        if (_current(contact)) await _retryAfter(reason);
      }),
    );
  }

  Future<void> _retryAfter(String reason) async {
    if (connected) {
      final now = _lostAt = _clock.elapsedMilliseconds;
      if (now - _connectedAt >= 45000) _retry.linked();
    }
    await _releaseContact();
    if (!active) return;
    final hint = _hint;
    if (hint == null || _members < 2) {
      status = _scope == null
          ? 'Richiesta chiusa · riprova con un invito aperto'
          : reason;
      _notify();
      return;
    }
    status = 'Registro locale · riconnessione in attesa';
    _notify();
    _resumeKnown(_retry.nextDelay());
  }

  void _stopScanClock() {
    if (_scanningSince < 0) return;
    scanMs += _clock.elapsedMilliseconds - _scanningSince;
    _scanningSince = -1;
  }

  Future<void> _releaseContact() async {
    final id = _radio;
    _radio = null;
    _radioTimer?.cancel();
    _stopScanClock();
    connected = approved = _admission = false;
    direct = null;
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
      await _platform.stopAll(sessionId: id, reason: 'shared_contact_closed');
      _cleanupId = null;
    } catch (_) {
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
    final scope = result['scope'] as String?;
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
    _mayInvite = result['invite'] == true;
    _members = result['members'] as int? ?? 0;
    stored = result['stored'] as int? ?? 0;
    verified = result['verified'] as int? ?? 0;
    ramAck = result['volatileAck'] as int? ?? ramAck;
    diskAck = result['durableAck'] as int? ?? diskAck;
    revocable = (result['revocable'] as Map?)?.cast<String, String>() ?? {};
    if (radio != null && _current(radio)) {
      final wasConnected = connected;
      connected = result['connected'] == true;
      final idle = result['idle'] == true;
      if (_syncIdle != idle) transitioned = true;
      _syncIdle = idle;
      final position = (result['direct'] as Map?)?.cast<String, Object?>();
      if (!mapEquals(direct, position)) transitioned = true;
      direct = position;
      sas = result['sas'] as String?;
      if (connected && !wasConnected) {
        final now = _clock.elapsedMilliseconds;
        _connectedAt = now;
        final lost = _lostAt;
        if (lost != null) lastRecoveryMs = now - lost;
        _lostAt = null;
        _radioTimer?.cancel();
        _room = null;
        status = 'Membro verificato · presenza sul collegamento';
        transitioned = true;
      } else if (!connected && wasConnected) {
        status = 'Autorizzazione del collegamento terminata';
      }
      if (connected) {
        status = idle
            ? 'Membro presente · scambio corrente completato'
            : 'Membro presente · sincronizzazione in corso';
      }
      if ((!_member && _scope != null) || (wasConnected && !connected)) {
        _lost('Autorizzazione terminata', id: radio);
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
    if (transitioned || sas != null) _notify();
    if (radio != null && _current(radio)) {
      for (final frame in (result['frames'] as List? ?? const [])) {
        if (!_current(radio)) break;
        final line = base64Encode(frame as Uint8List);
        await _socket.sendJsonLine(line).timeout(const Duration(seconds: 4));
        framesOut++;
        bytesOut += line.length + 1;
        _lastTx = _clock.elapsedMilliseconds;
      }
      if (transitioned && connected && _host && _admission) {
        _admission = false;
        if (!await _platform.closeSharedInvite(radio)) {
          _lost('Chiusura dell’invito da confermare', id: radio);
        }
      }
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
