part of 'beta_diagnostics.dart';

// Fixed vocabulary. Neither frame data nor native error strings enter a row.
enum P9Metric {
  start,
  stop,
  startError,
  permissionDenied,
  finishError,
  withdrawn,
  withdrawalConfirmed,
  background,
  resumed,
  radioStart,
  admissionAttempt,
  inviteKept,
  busyRetry,
  discover,
  create,
  dial,
  matchMs,
  formed,
  socketOpen,
  socketLost,
  timeout,
  disconnected,
  disabled,
  radioError,
  connectError,
  rejected,
  retry,
  cleanup,
  cleanupPending,
  rotation,
  sasShown,
  confirmed,
  localConfirmMs,
  postConfirmMs,
  admitted,
  linked,
  linkUp,
  linkDown,
  peersNow,
  trioUp,
  relayUp,
  relayRecovery,
  relayCheck,
  peerDrop,
  recoveryMs,
  rx,
  tx,
  rxAgeMs,
  gps,
  gpsFresh,
  gpsAgeMs,
  gpsRequested,
  gpsReused,
  gpsUnavailable,
  gpsFirstSampleMs,
  gpsFirstUsableMs,
  gpsCoarse,
  gpsRejected,
  gpsReanchor,
  gpsAdvance,
  gpsAdvanceFallback,
  captured,
  captureError,
  directUpdates,
  firstDirectMs,
  directNow,
  freshNow,
  directAgeMs,
  directFresh,
  syncIdle,
  offers,
  requested,
  received,
  sent,
  volatileAck,
  durableAck,
  stored,
  verified,
  projected,
  vertices,
  breaks,
  viewError,
  windowMs,
}

/// One bounded bucket per existing 15s pulse, plus a final partial window.
/// The manual recorder owns its own consent and never feeds the v2 queue.
class P9Diagnostics {
  P9Diagnostics(this.beta, this.manual);
  final BetaDiagnostics beta;
  final DiagnosticRecorder manual;
  final _bucket = <P9Metric, int>{};
  final _last = <P9Metric, int>{};
  String? _session;
  String? _manualId;
  int? _since;
  int? _providerAt;
  bool _sampleSeen = false, _usableSeen = false;
  bool get _enabled =>
      _session != null &&
      beta.collecting &&
      beta._session == _session &&
      beta._transport == 'wifi_direct_p9';
  bool get recording => _since != null && (_enabled || manual.isActive);

  // One bounded timeline per existing 15 s window, never sent to the
  // manual recorder. A session number replaces the internal radio handle.
  final _trace = <List<Object>>[];
  int _omitted = 0;
  int _attempt = 0;
  String? _contact;
  bool get tracing => _enabled && beta._dedicated && beta.traceAlias != null;

  static const _nativeStages = {
    'state',
    'peersChanged',
    'dnsListener',
    'dnsService',
    'dnsTxt',
    'query',
    'add_request',
    'advertisement',
    'remove_advertisement',
    'requestPeers',
    'connectionInfo',
    'createGroup',
    'connect',
    'removeGroup',
    'cleanupCheck',
  };
  static const _results = {
    'call',
    'accepted',
    'rejected',
    'exception',
    'unavailable',
    'denied',
    'timed_out',
    'busyRetry',
    'stale',
    'blocked',
    'received',
    'filtered',
    'absent',
    'noAddress',
    'wrongRole',
    'owner',
    'client',
    'enabled',
    'disabled',
    'unknown',
    'otherDomain',
    'missing',
    'different',
    'match',
    'present',
    'late',
    'truncated',
    'ignored',
    'noMatch',
    'ready',
    'interrupted',
    'create',
    'join',
    'resume',
    'requested',
    'reused',
    'failed',
  };
  static final _steps = {
    ..._nativeStages,
    'intent',
    'locationPermission',
    'mode',
    'attempt',
    'environment',
    'androidApi',
    'discovery',
    'peers',
    'provider',
    'fix',
    'radio',
    'release',
    'socket',
    'invite',
    ..._milestones.map((m) => m.name),
  };
  static const _milestones = {
    P9Metric.startError,
    P9Metric.permissionDenied,
    P9Metric.radioError,
    P9Metric.background,
    P9Metric.resumed,
    P9Metric.stop,
    P9Metric.create,
    P9Metric.discover,
    P9Metric.formed,
    P9Metric.dial,
    P9Metric.socketOpen,
    P9Metric.socketLost,
    P9Metric.connectError,
    P9Metric.timeout,
    P9Metric.rotation,
    P9Metric.retry,
    P9Metric.disconnected,
    P9Metric.disabled,
    P9Metric.cleanup,
    P9Metric.cleanupPending,
    P9Metric.sasShown,
    P9Metric.confirmed,
    P9Metric.admitted,
    P9Metric.linkUp,
    P9Metric.linkDown,
    P9Metric.inviteKept,
    P9Metric.withdrawn,
    P9Metric.withdrawalConfirmed,
    P9Metric.rejected,
    P9Metric.admissionAttempt,
    P9Metric.busyRetry,
  };

  static bool validTrace(Object? rows) =>
      rows is List &&
      rows.length <= 80 &&
      rows.every(
        (r) =>
            r is List &&
            r.length == 9 &&
            r[0] is int &&
            r[1] is int &&
            r[2] is int &&
            _steps.contains(r[3]) &&
            _results.contains(r[4]) &&
            r.skip(5).every((v) => v is int && v >= -1 && v <= 0x7fffffff),
      );

  void attempt(String contact, {required bool host}) {
    if (!tracing) return;
    _contact = contact;
    _attempt++;
    mark('attempt', host ? 'owner' : 'client');
  }

  void native(Map<String, Object?> event) {
    if (!tracing || _contact == null) return;
    if (event['session_id'] != _contact) {
      // The next attempt closes the observation interval. Never shift a
      // callback to it. Only account for the gap in the current window.
      _omitted++;
      return;
    }
    final step = event['stage'], result = event['outcome'];
    if (step is! String ||
        !_nativeStages.contains(step) ||
        result is! String ||
        !_results.contains(result)) {
      return;
    }
    final values = [
      for (final k in ['value', 'call', 'native_ms', 'duration_ms']) event[k],
    ];
    if (values.any((v) => v is! int || v < -1 || v > 0x7fffffff)) return;
    _record(step, result, values.cast<int>());
  }

  void mark(String step, String result, [int value = -1]) {
    if (tracing && _steps.contains(step) && _results.contains(result)) {
      _record(step, result, [value.clamp(-1, 0x7fffffff), 0, -1, -1]);
    }
  }

  void _record(String step, String result, List<int> values) {
    // Bound a noisy scan, but leave room for the original deadline, a
    // delayed callback and release. A gap must never look like silence.
    final limit = result == 'truncated'
        ? 80
        : switch (step) {
            'fix' ||
            'dnsTxt' ||
            'dnsService' ||
            'peersChanged' ||
            'peers' => 64,
            'requestPeers'
                when result == 'call' ||
                    result == 'received' ||
                    result == 'filtered' =>
              64,
            'attempt' ||
            'cleanup' ||
            'cleanupPending' ||
            'retry' ||
            'stop' => 80,
            _ => 76,
          };
    if (_trace.length >= limit) {
      _omitted++;
      return;
    }
    _trace.add([
      beta._now().toUtc().millisecondsSinceEpoch,
      beta._elapsed.elapsedMilliseconds,
      _attempt,
      step,
      result,
      ...values,
    ]);
  }

  void begin(int now) {
    if (_since != null) return;
    _since = now;
    _manualId = manual.isActive ? manual.sessionId : null;
    if (beta.p9Allowed) {
      beta.startSession(transport: 'wifi_direct_p9', role: 'participant');
      _session = beta._session;
    }
    count(P9Metric.start);
  }

  void count(P9Metric key, [int delta = 1]) {
    if (!recording) return;
    if (_milestones.contains(key)) mark(key.name, 'received');
    _bucket[key] = ((_bucket[key] ?? 0) + delta).clamp(0, 0x7fffffff);
  }

  void gauge(P9Metric key, int value) {
    if (recording) _bucket[key] = value.clamp(-1, 0x7fffffff);
  }

  void contactStarted() => _last.clear();

  // First request or promotion within this outing. This is not hardware
  // time-to-first-fix. Keep the baseline across buckets and stream repairs.
  void provider(int now, OutingProviderEvent event) {
    if (!recording) return;
    mark('provider', event.name);
    if (event == OutingProviderEvent.unavailable) {
      count(P9Metric.gpsUnavailable);
      return;
    }
    _providerAt ??= now;
    count(
      event == OutingProviderEvent.reused
          ? P9Metric.gpsReused
          : P9Metric.gpsRequested,
    );
  }

  void gps(int now, OutingGpsReading reading) {
    if (!recording) return;
    // Age is measured at receipt. Freshness and usability refer to the
    // estimator, not necessarily this observation. No spatial values.
    if (tracing) {
      // For fixes only, the call-id slot is a mask. A rejected observation
      // can coincide with a fresh estimator and must not hide that fact.
      final flags =
          (reading.fresh ? 1 : 0) |
          (reading.usable ? 2 : 0) |
          (reading.coarse ? 4 : 0) |
          (reading.rejected ? 8 : 0) |
          (reading.reanchored ? 16 : 0) |
          (reading.advance ? 32 : 0) |
          (reading.fallback ? 64 : 0);
      _record('fix', 'received', [
        reading.ageMs.clamp(-1, 0x7fffffff),
        flags,
        -1,
        -1,
      ]);
    }
    count(P9Metric.gps);
    gauge(P9Metric.gpsAgeMs, reading.ageMs);
    if (reading.fresh) count(P9Metric.gpsFresh);
    if (reading.coarse) count(P9Metric.gpsCoarse);
    if (reading.rejected) count(P9Metric.gpsRejected);
    if (reading.reanchored) count(P9Metric.gpsReanchor);
    if (reading.advance) {
      count(P9Metric.gpsAdvance);
      if (reading.fallback) count(P9Metric.gpsAdvanceFallback);
    }
    final start = _providerAt;
    if (start == null) return;
    if (!_sampleSeen) {
      gauge(P9Metric.gpsFirstSampleMs, now - start);
      _sampleSeen = true;
    }
    if (!_usableSeen && reading.usable) {
      gauge(P9Metric.gpsFirstUsableMs, now - start);
      _usableSeen = true;
    }
  }

  void observeLink(Map<String, Object?> result) {
    if (!recording) return;
    for (final key in const [
      P9Metric.offers,
      P9Metric.requested,
      P9Metric.received,
      P9Metric.sent,
      P9Metric.volatileAck,
      P9Metric.durableAck,
    ]) {
      final value = result[key.name];
      if (value is! int) continue;
      final delta = value - (_last[key] ?? 0);
      if (delta > 0) count(key, delta);
      _last[key] = value;
    }
  }

  void window(int now, String? scope, {bool end = false}) {
    final since = _since;
    if (since == null) return;
    if (end) count(P9Metric.stop);
    gauge(P9Metric.windowMs, now - since);
    final data = {for (final e in _bucket.entries) e.key.name: e.value};
    if (_enabled) {
      if (scope != null && RegExp(r'^[0-9a-f]{32}$').hasMatch(scope)) {
        beta.associateGroup('p9:$scope');
      }
      beta._append(
        BetaDiagnosticEvent.p9Window,
        data,
        trace: List.of(_trace),
        omitted: _omitted,
      );
      if (end) beta.endSession();
    }
    if (manual.isActive &&
        (_manualId == manual.sessionId ||
            _manualId == null && _session == null)) {
      manual.record('p9', 'window', data: data);
    }
    _manualId = manual.isActive ? manual.sessionId : null;
    _trace.clear();
    _omitted = 0;
    _bucket.clear();
    _since = end ? null : now;
    if (end) {
      _session = _manualId = _contact = null;
      _attempt = 0;
      _providerAt = null;
      _sampleSeen = _usableSeen = false;
      _last.clear();
    }
  }
}
