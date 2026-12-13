part of 'beta_diagnostics.dart';

// Fixed vocabulary. Neither frame data nor native error strings enter a row.
enum P9Metric {
  start,
  stop,
  startError,
  permissionDenied,
  finishError,
  withdrawn,
  background,
  resumed,
  radioStart,
  discover,
  create,
  dial,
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
  admitted,
  linked,
  linkUp,
  linkDown,
  recoveryMs,
  rx,
  tx,
  rxAgeMs,
  gps,
  gpsFresh,
  gpsAgeMs,
  captured,
  captureError,
  directUpdates,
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
      _last.clear();
    }
  }
}
