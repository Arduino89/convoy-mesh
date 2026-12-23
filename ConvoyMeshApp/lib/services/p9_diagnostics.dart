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
      beta._append(BetaDiagnosticEvent.p9Window, data);
      if (end) beta.endSession();
    }
    if (manual.isActive &&
        (_manualId == manual.sessionId ||
            _manualId == null && _session == null)) {
      manual.record('p9', 'window', data: data);
    }
    _manualId = manual.isActive ? manual.sessionId : null;
    _bucket.clear();
    _since = end ? null : now;
    if (end) {
      _session = _manualId = null;
      _providerAt = null;
      _sampleSeen = _usableSeen = false;
      _last.clear();
    }
  }
}
