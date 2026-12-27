import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../location/outing_gps_diagnostics.dart';
import 'detailed_diagnostic_upload.dart';
import 'manual_ping_service.dart';
import 'diagnostic_recorder.dart';

part 'p9_diagnostics.dart';

enum BetaDiagnosticEvent {
  p9Window('p9_window'),
  sessionStart('session_start'),
  sessionSummary('session_summary'),
  lifecycle('lifecycle'),
  radioEvent('radio_event'),
  gpsSample('gps_sample'),
  trackShape('track_shape'),
  linkWindow('link_window');

  const BetaDiagnosticEvent(this.wireName);
  final String wireName;
}

typedef BetaDiagnosticSend =
    Future<BetaBatchResult> Function(
      List<Map<String, Object?>> rows,
      bool Function() permitted,
    );

typedef _DiagnosticRow = (int, Map<String, Object?>, String);

typedef _DiagnosticLoss = ({int capacity, int expired, int rejected});

enum _LossKind { capacity, expired, rejected }

/// Private v2 storage. Legacy exports and uploads have their own format,
/// identity and consent. The upload channel is disabled by default.
class BetaDiagnostics extends ChangeNotifier {
  BetaDiagnostics({
    required Future<bool> Function() validatedInternet,
    BetaDiagnosticSend? send,
    DateTime Function()? now,
    this.maxRows = defaultMaxRows,
    this.p9Only = false,
  }) : assert(maxRows > 0 && maxRows <= defaultMaxRows),
       _validatedInternet = validatedInternet,
       _send = send,
       _now = now ?? DateTime.now;

  static const _system = MethodChannel('convoy_mesh/system');
  final bool p9Only;
  static const _euProfile = bool.fromEnvironment('CONVOY_P9_EU_330212');
  static const _cloudEnabled = bool.fromEnvironment('CONVOY_DIAG_AUTO_CLOUD');
  static const _token = String.fromEnvironment('CONVOY_DIAG_BETA_TOKEN');
  static Future<bool> _androidInternetValidated() async =>
      await _system.invokeMethod<bool>('diagnosticInternetValidated') == true;

  static final instance = BetaDiagnostics(
    p9Only: true,
    validatedInternet: _androidInternetValidated,
    send: configuredSender(
      enabled: _euProfile && _cloudEnabled && !ManualPingService.isConfigured,
      paused: DetailedDiagnosticUploadSender.temporarilyDisabled,
      token: _token,
      validatedInternet: _androidInternetValidated,
    ),
  );

  @visibleForTesting
  static BetaDiagnosticSend? configuredSender({
    required bool enabled,
    required bool paused,
    required String token,
    required Future<bool> Function() validatedInternet,
    Uri? loopback,
  }) {
    if (!enabled ||
        paused ||
        !ManualPingService.validProjectToken(token) ||
        (loopback == null && token.startsWith('phc_synthetic_'))) {
      return null;
    }
    return (rows, permitted) => DetailedDiagnosticUploadSender.sendBetaBatch(
      rows,
      token,
      permitted,
      validatedInternet,
      loopback: loopback,
    );
  }

  static final _testerFormat = RegExp(r'^[a-z0-9_-]{2,24}$');
  static final _safeLabel = RegExp(r'^[a-zA-Z0-9_+-]{1,48}$');
  static final _uuidFormat = RegExp(
    r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  );
  static const retention = Duration(days: 7);
  static const defaultMaxRows = 16000;
  static const _maxBytes = 16 * 1024 * 1024;
  static const _slabRows = 256;
  static const _batchSize = 100;
  static const _maxRequestsPerDrain = 12;
  final int maxRows;
  final Future<bool> Function() _validatedInternet;
  final BetaDiagnosticSend? _send;
  final DateTime Function() _now;
  Directory? _directory;
  String? _installation;
  String? _installationTag;
  String? _generation;
  String? _tester;
  String? _distinct;
  DateTime? _consentSince;
  // +52 authorization covers counters only. A tester must explicitly
  // select a safe alias for v2. Never derive it from a peer or profile.
  String? _traceAlias;
  String? get traceAlias => _traceAlias;
  int _accepted = 0;
  int get accepted => _accepted;
  DateTime? _lastSent;
  DateTime? get lastSent => _lastSent;
  BetaBatchResult? _lastResult;
  BetaBatchResult? get lastResult => _lastResult;
  bool _offline = false;
  bool get offline => _offline;
  static bool validAlias(String value) =>
      RegExp(r'^[A-Za-z][A-Za-z _-]{1,23}$').hasMatch(value) &&
      !value.toLowerCase().startsWith('phc_') &&
      !RegExp(r'^[a-fA-F]{12,}$').hasMatch(value);

  bool _p9Consent = false;
  bool _uploadConsent = false;
  bool _revocationPending = false;
  bool _storageError = false;
  bool _loading = false;
  int _revision = 0;
  int _storedRevision = 0;
  int _dropped = 0;
  final _lossBySession = <String, _DiagnosticLoss>{};
  bool _lossDetailsPartial = false;
  bool _partialWriteRecovered = false;
  int _bytesRetained = 0;
  int _bytesWritten = 0;
  int _rejected = 0;
  BetaBatchResult? _sendPaused;
  int _attempt = 0;
  int _acked = -1;
  int _nextIndex = 0;
  int _seq = 0;
  int _lastManifestAt = 0;
  String? _session;
  String _transport = 'local_only';
  String _role = 'standalone';
  String? _group;
  final _elapsed = Stopwatch();
  String _identityChain = '';
  final _rows = ListQueue<_DiagnosticRow>();
  final _unflushed = ListQueue<_DiagnosticRow>();
  final _slabs = <int>{};
  final _trackCounts = <int?, String>{};
  List<List<int>> _geometry = const [];
  Future<void>? _persisting;
  bool _syncing = false;
  bool _everDispatched = false;
  Timer? _timer;
  final _retry = Stopwatch();

  bool get wifiSession => _transport == 'wifi_direct';
  String? get tester => _tester;
  int get rejected => _rejected;
  BetaBatchResult? get sendPaused => _sendPaused;
  @visibleForTesting
  int get bytesWritten => _bytesWritten;

  bool get available => _directory != null && _installation != null;
  bool get collecting =>
      _generation != null && !_storageError && !_revocationPending;
  bool get canUpload => _send != null;
  String? get captureGeneration => _generation;
  bool coversPositionAt(DateTime at) =>
      collecting && _consentSince != null && at.isAfter(_consentSince!);

  bool get _dedicated => p9Only && _uploadConsent;
  bool get p9Allowed => collecting && _p9Consent && (!_dedicated || canUpload);
  bool get uploadAllowed => _uploadConsent;
  bool get storageError => _storageError;
  bool get requestMayHaveBeenSent => _everDispatched;
  int get retained => _rows.length;
  int get pending => _rows.where((row) => row.$1 > _acked).length;
  int get dropped => _dropped;

  static String opaqueId(String installation, String tester) => Hmac(
    sha256,
    utf8.encode(installation),
  ).convert(utf8.encode('convoy-beta-diag-v2:$tester')).toString();

  // Existing authenticated, per-group LAB owner ID. The input is randomized
  // on every group start and never exported in clear by this collector.
  static String groupId(String ownerNode) =>
      sha256.convert(utf8.encode('convoy-diag-group-v2:$ownerNode')).toString();

  static String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = 0x40 | (bytes[6] & 15);
    bytes[8] = 0x80 | (bytes[8] & 63);
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  File _file(String name) => File('${_directory!.path}/$name');
  File _stateFile(String generation) => _file('$generation.json');

  // Authority changes run synchronously and never race asynchronous spool
  // writes. If a temp authority file survives a crash, startup stays closed.
  void _authority(Map<String, Object?> data) {
    final temp = _file('consent.tmp');
    temp.writeAsStringSync(jsonEncode(data), flush: true);
    temp.renameSync(_file('consent.json').path);
  }

  Future<void> initialize({Directory? directory}) async {
    if (_loading || available) return;
    _loading = true;
    try {
      final path =
          directory?.path ??
          await _system.invokeMethod<String>('getDiagnosticDirectory');
      if (path == null) {
        return;
      }
      _directory = await Directory('$path/beta-v2').create(recursive: true);
      final installation = _file('installation');
      if (!installation.existsSync()) {
        final temp = _file('installation.tmp');
        temp.writeAsStringSync(_uuid(), flush: true);
        temp.renameSync(installation.path);
      }
      final id = installation.readAsStringSync();
      if (!_uuidFormat.hasMatch(id)) {
        throw const FormatException('Installation');
      }
      _installation = id;
      _installationTag = sha256
          .convert(utf8.encode('convoy-beta-installation:$id'))
          .toString();
      final consentFile = _file('consent.json');
      if (consentFile.existsSync() && !_file('consent.tmp').existsSync()) {
        final saved = jsonDecode(consentFile.readAsStringSync()) as Map;
        final tester = saved['tester'];
        final generation = saved['generation'];
        if (tester is String &&
            _testerFormat.hasMatch(tester) &&
            generation is String &&
            _uuidFormat.hasMatch(generation)) {
          final since = DateTime.parse(saved['started_utc'] as String);
          await _restore(generation);
          _consentSince = since;
          _tester = tester;
          _distinct = opaqueId(id, tester);
          _generation = generation;
          _p9Consent = saved['p9_counters'] == true;
          // Never interpret legacy Wi-Fi upload authority as P9 consent.
          _uploadConsent = p9Only
              ? _p9Consent &&
                    saved['p9_eu_330212_v1'] == true &&
                    saved['upload'] == false
              : saved['upload'] == true;
          final alias = saved['radio_alias_v2'];
          if (_dedicated &&
              _p9Consent &&
              alias is String &&
              validAlias(alias)) {
            _traceAlias = alias;
          }
          _expire();
          // A prior process may have committed the tombstone before deleting
          // the last slab or a boundary from an older checkpoint.
          if (_slabs.any(
            (slab) => _slabIsObsolete(
              slab,
              _rows.isEmpty ? _nextIndex : _rows.first.$1,
              _rows.isEmpty,
            ),
          )) {
            _revision++;
          }
          await flush();
          _arm();
        }
      }
      await _removeInactiveFiles();
      if (collecting) unawaited(sync());
    } catch (_) {
      _generation = null;
      _storageError = true;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Map<String, Object?> _properties(_DiagnosticRow row) =>
      (row.$2['properties']! as Map).cast<String, Object?>();

  _DiagnosticRow _decodeRow(String line) {
    final parts = jsonDecode(line) as List;
    return (parts[0] as int, (parts[1] as Map).cast<String, Object?>(), line);
  }

  Future<void> _restore(String generation) async {
    final state = _stateFile(generation);
    var first = 0;
    List? legacyRows;
    if (await state.exists()) {
      if (await state.length() > 11 * 1024 * 1024) {
        throw const FormatException('Diagnostic checkpoint limit');
      }
      final saved = jsonDecode(await state.readAsString()) as Map;
      first = saved['first'] as int? ?? 0;
      _acked = (saved['resolved'] ?? saved['acked']) as int;
      _nextIndex = saved['next'] as int;
      _dropped = saved['dropped'] as int;
      _rejected = saved['rejected'] as int? ?? 0;
      _accepted = saved['accepted_v2'] as int? ?? 0;
      _lastSent = DateTime.tryParse(saved['sent_utc'] as String? ?? '');
      _lastResult = BetaBatchResult.values
          .where((r) => r.name == saved['last_result'])
          .firstOrNull;
      _everDispatched = saved['dispatch_attempted'] == true;
      _partialWriteRecovered = saved['partial_write_recovered'] == true;
      _lossDetailsPartial = saved['loss_details_partial'] == true;
      final pause = saved['send_paused'];
      if (pause == BetaBatchResult.quota.name) {
        _sendPaused = BetaBatchResult.quota;
      }
      if (pause == BetaBatchResult.credentials.name) {
        _sendPaused = BetaBatchResult.credentials;
      }
      for (final entry in (saved['session_loss'] as Map? ?? {}).entries) {
        final counts = entry.value as List;
        _lossBySession[entry.key as String] = (
          capacity: counts[0] as int,
          expired: counts[1] as int,
          rejected: counts[2] as int,
        );
      }
      legacyRows = saved['rows'] as List?;
    }

    final recovered = SplayTreeMap<int, _DiagnosticRow>();
    final indexed = <int, File>{};
    await for (final entry in _directory!.list()) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (!name.startsWith('$generation.') || !name.endsWith('.jsonl')) {
        continue;
      }
      final slab = int.tryParse(name.split('.')[1]);
      if (slab != null && slab >= 0) indexed[slab] = entry;
    }
    for (final entry in indexed.entries) {
      final slab = entry.key;
      final file = entry.value;
      if (await file.length() > _slabRows * 4200 || indexed.length > 128) {
        throw const FormatException('Diagnostic journal limit');
      }
      _slabs.add(slab);
      final text = await file.readAsString();
      final end = text.lastIndexOf('\n') + 1;
      if (end != text.length) {
        // A crash mid-append can leave one torn line. Earlier complete
        // records retain their immutable envelopes and are still readable.
        final handle = await file.open(mode: FileMode.append);
        try {
          await handle.truncate(utf8.encode(text.substring(0, end)).length);
          await handle.flush();
        } finally {
          await handle.close();
        }
        _partialWriteRecovered = true;
        _revision++;
      }
      for (final line in text.substring(0, end).split('\n')) {
        if (line.isEmpty) continue;
        final row = _decodeRow(line);
        if (row.$1 ~/ _slabRows != slab ||
            recovered.containsKey(row.$1) ||
            _properties(row)['consent_gen'] != generation) {
          throw const FormatException('Diagnostic journal order or generation');
        }
        if (row.$1 >= first) recovered[row.$1] = row;
      }
    }
    // One-time migration of the earlier +39 checkpoint, preserving UUIDs.
    for (final item in legacyRows ?? const []) {
      final row = _decodeRow(jsonEncode(item));
      if (row.$1 < first || recovered.containsKey(row.$1)) continue;
      if (_properties(row)['consent_gen'] != generation) {
        throw const FormatException('Diagnostic legacy generation');
      }
      recovered[row.$1] = row;
      _unflushed.add(row);
    }
    if (legacyRows != null) {
      if (_dropped != 0) _lossDetailsPartial = true;
      _revision++;
    }
    for (final row in recovered.values) {
      _nextIndex = max(_nextIndex, row.$1 + 1);
      _rows.add(row);
      _bytesRetained += row.$3.length + 1;
    }
    _trim();
  }

  Future<void> _removeInactiveFiles() async {
    await for (final entry in _directory!.list()) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (name.length < 36 || !_uuidFormat.hasMatch(name.substring(0, 36))) {
        continue;
      }
      if (name == '$_generation.json' ||
          name.startsWith('$_generation.') && name.endsWith('.jsonl')) {
        continue;
      }
      await entry.delete();
    }
  }

  bool enable(
    String tester, {
    required bool upload,
    bool p9Counters = false,
    bool p9Eu = false,
    String? radioAlias,
  }) {
    tester = tester.trim().toLowerCase();
    if (!available ||
        _loading ||
        _revocationPending ||
        _generation != null ||
        _storageError ||
        !_testerFormat.hasMatch(tester) ||
        (p9Only && upload && (!p9Counters || !p9Eu)) ||
        (p9Eu && (!p9Only || !upload)) ||
        (radioAlias != null && (!p9Eu || !validAlias(radioAlias))) ||
        (upload && !canUpload)) {
      return false;
    }
    try {
      final generation = _uuid();
      final since = _now().toUtc();
      _authority({
        'generation': generation,
        'tester': tester,
        'upload': upload && !p9Eu,
        if (p9Eu) 'p9_eu_330212_v1': true,
        if (radioAlias != null) 'radio_alias_v2': radioAlias,
        'p9_counters': p9Counters,
        'started_utc': since.toIso8601String(),
      });
      _generation = generation;
      _consentSince = since;
      _tester = tester;
      _traceAlias = radioAlias;
      _distinct = opaqueId(_installation!, tester);
      _p9Consent = p9Counters;
      _uploadConsent = upload;
      _everDispatched = false;
      _arm();
      notifyListeners();
      return true;
    } catch (_) {
      _storageError = true;
      notifyListeners();
      return false;
    }
  }

  /// Extend only an existing EU consent, and only for future sessions.
  /// Existing queued events and UUIDs are left intact.
  bool get canExtend =>
      _dedicated &&
      collecting &&
      canUpload &&
      _traceAlias == null &&
      _session == null &&
      !_loading;
  bool extendWithAlias(String alias) {
    if (!canExtend || !validAlias(alias)) return false;
    try {
      final saved = jsonDecode(_file('consent.json').readAsStringSync()) as Map;
      if (saved['generation'] != _generation ||
          saved['p9_eu_330212_v1'] != true) {
        return false;
      }
      _authority({...saved.cast<String, Object?>(), 'radio_alias_v2': alias});
      _traceAlias = alias;
      notifyListeners();
      return true;
    } catch (_) {
      _storageError = true;
      notifyListeners();
      return false;
    }
  }

  Future<bool> revoke() async {
    if (_directory == null || _loading || _revocationPending) return false;
    _revocationPending = true;
    _timer?.cancel();
    // In-memory gate closes before any await, including a request in DNS/TLS.
    try {
      _authority({'generation': null});
    } catch (_) {
      _storageError = true;
      _revocationPending = false;
      notifyListeners();
      return false;
    }
    _generation = null;
    _tester = null;
    _traceAlias = null;
    _lastSent = null;
    _lastResult = null;
    _offline = false;
    _accepted = 0;
    _distinct = null;
    _consentSince = null;
    if (_transport == 'wifi_direct_p9') {
      _transport = 'local_only';
      _group = null;
      _role = 'standalone';
    }
    _p9Consent = false;
    _uploadConsent = false;
    _session = null;
    _elapsed.stop();
    _rows.clear();
    _unflushed.clear();
    _slabs.clear();
    _lossBySession.clear();
    _trackCounts.clear();
    _geometry = const [];
    _lossDetailsPartial = false;
    _partialWriteRecovered = false;
    _bytesRetained = 0;
    _nextIndex = 0;
    _acked = -1;
    _dropped = 0;
    _rejected = 0;
    _sendPaused = null;
    _revision = 0;
    _storedRevision = 0;
    _retry.stop();
    _attempt = 0;
    try {
      await _persisting;
      await _removeInactiveFiles();
      if (_installation == null) {
        final installation = _file('installation');
        if (await installation.exists()) await installation.delete();
      }
      _storageError = false;
    } catch (_) {
      _storageError = true;
    } finally {
      _revocationPending = false;
      notifyListeners();
    }
    if (!_storageError && !available) {
      await initialize(directory: _directory!.parent);
    }
    return !_storageError;
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) async {
      _expire();
      if (_session != null &&
          _elapsed.elapsedMilliseconds - _lastManifestAt >= 60000) {
        _append(BetaDiagnosticEvent.sessionSummary, {
          'final': false,
          'total_seq_events': _seq + 1,
          'dropped_unsent': _sessionUnsentLoss,
          'prior_identity_sha256': _identityChain,
        });
        _lastManifestAt = _elapsed.elapsedMilliseconds;
      }
      await flush();
      await sync();
    });
  }

  Future<void> observeAndroidState(String state) async {
    final generation = _generation;
    final session = _session;
    if (!collecting || (!wifiSession && _transport != 'wifi_direct_p9')) return;
    try {
      final values = await _system
          .invokeMapMethod<String, bool>('diagnosticPowerState')
          .timeout(const Duration(milliseconds: 750));
      if (values == null ||
          !collecting ||
          _generation != generation ||
          _session != session) {
        return;
      }
      record(BetaDiagnosticEvent.lifecycle, {'state': state, ...values});
    } catch (_) {
      // Android state is optional evidence, including absent test bridges.
    }
  }

  int get _sessionUnsentLoss {
    final loss = _lossBySession[_session];
    return loss == null ? 0 : loss.capacity + loss.expired;
  }

  void _expire() {
    final cutoff = _now().subtract(retention);
    while (_rows.isNotEmpty &&
        DateTime.parse(
          _rows.first.$2['timestamp']! as String,
        ).isBefore(cutoff)) {
      _evict(_LossKind.expired);
    }
  }

  void _addLoss(_DiagnosticRow row, _LossKind kind) {
    final id = _properties(row)['session_id']! as String;
    if (kind == _LossKind.rejected) {
      _rejected++;
    } else {
      _dropped++;
    }
    if (_lossBySession.length >= 512 && !_lossBySession.containsKey(id)) {
      _lossBySession.remove(_lossBySession.keys.first);
      _lossDetailsPartial = true;
    }
    final loss = _lossBySession[id] ?? (capacity: 0, expired: 0, rejected: 0);
    _lossBySession[id] = (
      capacity: loss.capacity + (kind == _LossKind.capacity ? 1 : 0),
      expired: loss.expired + (kind == _LossKind.expired ? 1 : 0),
      rejected: loss.rejected + (kind == _LossKind.rejected ? 1 : 0),
    );
  }

  void _evict(_LossKind kind) {
    final row = _rows.removeFirst();
    _bytesRetained -= row.$3.length + 1;
    if (_unflushed.isNotEmpty && _unflushed.first.$1 == row.$1) {
      _unflushed.removeFirst();
    }
    if (row.$1 > _acked) _addLoss(row, kind);
    _revision++;
  }

  void _trim() {
    while (_rows.length > maxRows || _bytesRetained > _maxBytes) {
      _evict(_LossKind.capacity);
    }
  }

  void startSession({required String transport, required String role}) {
    if (_dedicated && (transport != 'wifi_direct_p9' || !canUpload)) return;
    endSession();
    _transport = transport;
    _role = role;
    _group = null;
    if (collecting) _begin();
  }

  void _begin() {
    _session = _uuid();
    _elapsed
      ..reset()
      ..start();
    _seq = 0;
    _lastManifestAt = 0;
    _identityChain = '';
    _trackCounts.clear();
    _geometry = const [];
    _append(BetaDiagnosticEvent.sessionStart, const {});
    if (wifiSession) unawaited(observeAndroidState('session_start'));
  }

  void associateGroup(String ownerNode) {
    _group = groupId(ownerNode);
  }

  void endSession() {
    if (_session != null && collecting) {
      _append(BetaDiagnosticEvent.sessionSummary, {
        'final': true,
        'total_seq_events': _seq + 1,
        'dropped_unsent': _sessionUnsentLoss,
        'prior_identity_sha256': _identityChain,
      });
    }
    _session = null;
    _group = null;
    _elapsed.stop();
    _role = 'standalone';
    _transport = 'local_only';
    unawaited(flush().then((_) => sync()));
  }

  /// Call sites must construct observations explicitly; raw diagnostic logs
  /// from the LAB or legacy collector never cross this boundary.
  void record(BetaDiagnosticEvent event, Map<String, Object?> fields) {
    if (_dedicated ||
        !collecting ||
        _transport == 'wifi_direct_p9' &&
            event != BetaDiagnosticEvent.lifecycle) {
      return;
    }
    if (_session == null) _begin();
    _append(event, fields);
  }

  /// Renderer deltas retain only the changed suffix of the consented local
  /// vertices. Remote tracks supply counts keyed by a local connection slot.
  void recordTrack({
    required int? peerSlot,
    required List<List<int>> selfGeometry,
    required Map<String, int> counts,
  }) {
    if (_dedicated || !collecting || _transport == 'wifi_direct_p9') return;
    if (_session == null) _begin();
    final signature = jsonEncode(counts);
    final countsChanged = _trackCounts[peerSlot] != signature;
    _trackCounts[peerSlot] = signature;
    if (peerSlot != null) {
      if (countsChanged) {
        _append(BetaDiagnosticEvent.trackShape, {
          ...counts,
          'peer_slot': peerSlot,
        });
      }
      return;
    }

    var prefix = 0;
    while (prefix < _geometry.length &&
        prefix < selfGeometry.length &&
        listEquals(_geometry[prefix], selfGeometry[prefix])) {
      prefix++;
    }
    final changed = prefix != _geometry.length || prefix != selfGeometry.length;
    if (!countsChanged && !changed) return;
    _geometry = selfGeometry;
    final selfCounts = {
      'self_processed': counts['processed'],
      'self_vertices': counts['vertices'],
      'self_segments': counts['segments'],
      'self_segments_omitted': counts['segments_omitted'],
      for (final entry in counts.entries)
        if (entry.key.startsWith('cut_') || entry.key == 'skip_identical')
          entry.key: entry.value,
    };
    if (!changed) {
      _append(BetaDiagnosticEvent.trackShape, {
        ...selfCounts,
        if (prefix == 0) ...{
          'geometry_prefix': 0,
          'self_geometry': <List<int>>[],
        },
      });
      return;
    }
    do {
      final end = min(prefix + 64, selfGeometry.length);
      _append(BetaDiagnosticEvent.trackShape, {
        ...selfCounts,
        'geometry_prefix': prefix,
        'self_geometry': selfGeometry.sublist(prefix, end),
      });
      prefix = end;
    } while (prefix < selfGeometry.length);
  }

  void _append(
    BetaDiagnosticEvent event,
    Map<String, Object?> fields, {
    List<List<Object>>? trace,
    int omitted = 0,
  }) {
    if (_dedicated && (_transport != 'wifi_direct_p9' || !canUpload)) return;
    final properties = <String, Object?>{
      r'$process_person_profile': false,
      r'$geoip_disable': true,
      'schema_version': 2,
      'diag_channel': 'private_beta_auto',
      if (_transport == 'wifi_direct_p9')
        'protocol_version': 9
      else
        'tester_id': _tester,
      'distinct_id': _distinct,
      'consent_gen': _generation,
      'session_id': _session,
      'seq_no': _seq++,
      'app_version': DiagnosticRecorder.appVersion,
      'version_code': int.tryParse(
        DiagnosticRecorder.appVersion.split('+').last,
      ),
      'installation_id': _installationTag,
      'build_commit': DiagnosticRecorder.buildCommit,
      'transport': _transport,
      if (!_dedicated) 'role': _role,
      if (_group != null) 'group_corr_id': _group,
      'elapsed_ms': _elapsed.elapsedMilliseconds,
      if (_dedicated &&
          _traceAlias != null &&
          event == BetaDiagnosticEvent.p9Window) ...{
        'tester_alias': _traceAlias,
        if (trace != null && trace.isNotEmpty) 'radio_trace_v2': trace,
        if (omitted > 0) 'trace_omitted': omitted,
      },
    };
    for (final entry in fields.entries) {
      if (!(_allowlist[event]?.contains(entry.key) ?? false)) continue;
      final value = entry.value;
      if (value is bool ||
          value is num && value.isFinite ||
          value is String &&
              (_safeLabel.hasMatch(value) ||
                  entry.key == 'prior_identity_sha256' && value.length == 64) ||
          entry.key == 'self_geometry' && value is List<List<int>>) {
        properties[entry.key] = value is List<List<int>>
            ? List.unmodifiable(
                value.map((line) => List<int>.unmodifiable(line)),
              )
            : value;
      }
    }
    final eventRow = <String, Object?>{
      'event': 'cm_diag_${event.wireName}',
      'uuid': _uuid(),
      'timestamp': _now().toUtc().toIso8601String(),
      'properties': properties,
    };
    _identityChain = sha256
        .convert(
          utf8.encode(
            '$_identityChain|${eventRow['uuid']}|${eventRow['timestamp']}',
          ),
        )
        .toString();
    final index = _nextIndex++;
    final line = jsonEncode([index, eventRow]);
    final row = (index, eventRow, line);
    _rows.add(row);
    _unflushed.add(row);
    _bytesRetained += line.length + 1;
    _trim();
  }

  static final _allowlist = {
    BetaDiagnosticEvent.p9Window: P9Metric.values.map((e) => e.name).toSet(),
    BetaDiagnosticEvent.sessionSummary: {
      'final',
      'total_seq_events',
      'dropped_unsent',
      'prior_identity_sha256',
    },
    BetaDiagnosticEvent.lifecycle: {
      'state',
      'reason',
      'peer_slot',
      'client_count',
      'source',
      'outage_ms',
      'sdk',
      'wifi_enabled',
      'location_enabled',
      'internet_validated',
      'screen_interactive',
      'power_save',
      'battery_exempt',
    },
    BetaDiagnosticEvent.radioEvent: {
      'reason',
      'protocol',
      'peer_slot',
      'direction',
      'service_ms',
      'pending_reads',
      'queue_limit',
      'chunk_lines',
      'chunk_bytes',
      'outage_ms',
    },
    BetaDiagnosticEvent.linkWindow: {
      'protocol',
      'peer_slot',
      'tx_frames',
      'rx_frames',
      'rx_requests',
      'open_max_ms',
      'seal_max_ms',
      'chunk_max_lines',
      'pending_max',
      'online',
      'rtt_ms',
      'available',
      'missing',
      'recovered',
      'duplicates',
      'conflicts',
      'sync_ms',
      'local_count',
      'local_gap_slots',
      'phase',
    },
    BetaDiagnosticEvent.gpsSample: {
      'mode',
      'age_ms',
      'raw_lat',
      'raw_lon',
      'raw_accuracy',
      'coordinate_age_ms',
      'display_lat',
      'display_lon',
      'display_accuracy',
      'decision',
      'acquisition_branch',
      'motion_reliable',
      'moving',
      'add_to_track',
      'motion_score',
      'publication',
      'point_id',
    },
    BetaDiagnosticEvent.trackShape: {
      'self_geometry',
      'self_segments',
      'self_segments_omitted',
      'self_vertices',
      'self_processed',
      'geometry_prefix',
      'peer_slot',
      'segments',
      'vertices',
      'processed',
      'segments_omitted',
      'cut_accuracy',
      'cut_stream',
      'cut_id_gap',
      'cut_time',
      'cut_longitude',
      'skip_identical',
    },
  };

  bool _slabIsObsolete(int slab, int first, bool empty) {
    final boundary = first ~/ _slabRows;
    return slab < boundary || (empty && slab == boundary);
  }

  Future<void> flush() async {
    while (_persisting != null) {
      await _persisting!;
    }
    if (!collecting || (_unflushed.isEmpty && _revision == _storedRevision)) {
      return;
    }
    final generation = _generation!;
    final revision = _revision;
    final rows = _unflushed.toList();
    final empty = _rows.isEmpty;
    final first = empty ? _nextIndex : _rows.first.$1;
    final checkpoint = revision == _storedRevision
        ? null
        : jsonEncode({
            'first': first,
            'next': _nextIndex,
            'resolved': _acked,
            'dropped': _dropped,
            'rejected': _rejected,
            'session_loss': {
              for (final entry in _lossBySession.entries)
                entry.key: [
                  entry.value.capacity,
                  entry.value.expired,
                  entry.value.rejected,
                ],
            },
            'loss_details_partial': _lossDetailsPartial,
            'partial_write_recovered': _partialWriteRecovered,
            'dispatch_attempted': _everDispatched,
            'send_paused': _sendPaused?.name,
            'accepted_v2': _accepted,
            'sent_utc': _lastSent?.toIso8601String(),
            'last_result': _lastResult?.name,
          });
    final writing = () async {
      try {
        bool current() => _generation == generation && !_revocationPending;
        var index = 0;
        while (index < rows.length && current()) {
          final slab = rows[index].$1 ~/ _slabRows;
          final buffer = StringBuffer();
          do {
            buffer.writeln(rows[index++].$3);
          } while (index < rows.length && rows[index].$1 ~/ _slabRows == slab);
          final data = buffer.toString();
          await _file(
            '$generation.$slab.jsonl',
          ).writeAsString(data, mode: FileMode.append, flush: true);
          if (!current()) return;
          _slabs.add(slab);
          _bytesWritten += data.length;
        }
        if (!current()) return;
        if (checkpoint != null) {
          final temp = _file('$generation.tmp');
          await temp.writeAsString(checkpoint, flush: true);
          if (!current()) return;
          await temp.rename(_stateFile(generation).path);
          if (!current()) return;
          _storedRevision = revision;
          _bytesWritten += checkpoint.length;
        }
        if (rows.isNotEmpty) {
          while (_unflushed.isNotEmpty && _unflushed.first.$1 <= rows.last.$1) {
            _unflushed.removeFirst();
          }
        }
        for (final slab
            in _slabs
                .where((slab) => _slabIsObsolete(slab, first, empty))
                .toList()) {
          if (!current()) return;
          await _file('$generation.$slab.jsonl').delete();
          if (!current()) return;
          _slabs.remove(slab);
        }
      } catch (_) {
        _storageError = true;
      }
    }();
    _persisting = writing;
    await writing;
    if (identical(_persisting, writing)) _persisting = null;
    notifyListeners();
  }

  // Check recovered rows too. Reject unknown fields rather than rewriting
  // an already queued UUID. Lifecycle transitions are counted in P9 windows.
  bool _admissibleP9(_DiagnosticRow row) {
    final event = row.$2;
    final props = _properties(row);
    final allowed = switch (event['event']) {
      'cm_diag_session_start' => const <String>{},
      'cm_diag_session_summary' =>
        _allowlist[BetaDiagnosticEvent.sessionSummary]!,
      'cm_diag_p9_window' => _allowlist[BetaDiagnosticEvent.p9Window]!,
      _ => null,
    };
    const meta = {
      r'$process_person_profile',
      r'$geoip_disable',
      'schema_version',
      'diag_channel',
      'protocol_version',
      'distinct_id',
      'consent_gen',
      'session_id',
      'seq_no',
      'app_version',
      'version_code',
      'installation_id',
      'build_commit',
      'transport',
      'group_corr_id',
      'elapsed_ms',
    };
    final traced =
        event['event'] == 'cm_diag_p9_window' &&
        _traceAlias != null &&
        props['tester_alias'] == _traceAlias;
    return allowed != null &&
        event.keys.every(
          const {'event', 'properties', 'timestamp', 'uuid'}.contains,
        ) &&
        props['transport'] == 'wifi_direct_p9' &&
        props['protocol_version'] == 9 &&
        props['consent_gen'] == _generation &&
        props['distinct_id'] == _distinct &&
        props['installation_id'] == _installationTag &&
        props[r'$geoip_disable'] == true &&
        props[r'$process_person_profile'] == false &&
        props.entries.every(
          (e) =>
              meta.contains(e.key) ||
              traced &&
                  (e.key == 'tester_alias' ||
                      e.key == 'radio_trace_v2' &&
                          P9Diagnostics.validTrace(e.value) ||
                      e.key == 'trace_omitted' && e.value is int) ||
              allowed.contains(e.key) &&
                  (e.value is int ||
                      e.value is bool ||
                      e.key == 'prior_identity_sha256' &&
                          RegExp(r'^[a-f0-9]{64}$').hasMatch('${e.value}')),
        );
  }

  Future<void> sync({bool retryPaused = false}) async {
    final generation = _generation;
    final sender = _send;
    bool permitted() =>
        collecting &&
        _uploadConsent &&
        generation == _generation &&
        sender != null;
    if (!permitted() ||
        sender == null ||
        _syncing ||
        (!_retryAllowed(retryPaused)) ||
        (_sendPaused != null && !retryPaused)) {
      return;
    }
    _syncing = true;
    try {
      if (_rows.isEmpty || _rows.last.$1 <= _acked) return;
      final online = await _validatedInternet();
      if (!permitted()) return;
      if (_offline == online) {
        _offline = !online;
        notifyListeners();
      }
      if (!online) return;
      var limit = _batchSize;
      for (
        var attempt = 0;
        attempt < _maxRequestsPerDrain && permitted();
        attempt++
      ) {
        final batch = _rows
            .where((row) => row.$1 > _acked)
            .take(limit)
            .toList();
        if (batch.isEmpty) return;
        if (_dedicated && !batch.every(_admissibleP9)) {
          _storageError = true;
          notifyListeners();
          return;
        }
        if (!_everDispatched) {
          _everDispatched = true;
          _revision++;
        }
        await flush();
        if (!permitted() || !await _validatedInternet() || !permitted()) return;
        final result = await sender(
          batch.map((row) => row.$2).toList(),
          permitted,
        );
        if (!permitted()) return;
        _lastResult = result;
        _revision++;
        switch (result) {
          case BetaBatchResult.retry:
            _backoff();
            return;
          case BetaBatchResult.credentials:
          case BetaBatchResult.quota:
            _sendPaused = result;
            _revision++;
            await flush();
            return;
          case BetaBatchResult.tooLarge:
          case BetaBatchResult.rejected:
            if (batch.length > 1) {
              limit = (batch.length + 1) ~/ 2;
              continue;
            }
            if (result == BetaBatchResult.tooLarge) {
              // A proxy can reject even a small legal request. Preserve it.
              _backoff();
              return;
            }
            if (_rows.isNotEmpty && batch.single.$1 >= _rows.first.$1) {
              _addLoss(batch.single, _LossKind.rejected);
            }
          case BetaBatchResult.accepted:
            _accepted += batch.length;
            _lastSent = _now().toUtc();
            break;
        }
        _acked = batch.last.$1;
        _sendPaused = null;
        _retry.stop();
        _attempt = 0;
        _revision++;
        limit = _batchSize;
        await flush();
      }
    } catch (_) {
      if (permitted()) {
        _lastResult = BetaBatchResult.retry;
        _revision++;
        _backoff();
      }
    } finally {
      _syncing = false;
      if (permitted() && _revision != _storedRevision) await flush();
    }
  }

  bool _retryAllowed(bool manual) =>
      manual ||
      !_retry.isRunning ||
      _retry.elapsed >= Duration(seconds: 5 << _attempt);

  void _backoff() {
    _attempt = min(_attempt + 1, 4);
    _retry
      ..reset()
      ..start();
  }

  Future<String> exportJsonl() async {
    _expire();
    await flush();
    if (!collecting) return '';
    final sessions = <String>{};
    final ended = <String>{};
    for (final row in _rows) {
      final properties = _properties(row);
      final id = properties['session_id']! as String;
      sessions.add(id);
      if (properties['final'] == true) ended.add(id);
    }
    return [
      jsonEncode({
        'manifest': {
          'retained': retained,
          'pending': pending,
          'dropped_unsent': dropped,
          'open_session': _session,
          'sessions_without_final': sessions.difference(ended).toList(),
          'resolved_through': _acked,
          'accepted_v2': _accepted,
          'sent_utc': _lastSent?.toIso8601String(),
          'last_result': _lastResult?.name,
          'rejected': _rejected,
          'send_paused': _sendPaused?.name,
          'partial_write_recovered': _partialWriteRecovered,
          'loss_details_partial': _lossDetailsPartial,
          'session_loss': {
            for (final entry in _lossBySession.entries)
              entry.key: {
                'evicted_unsent': entry.value.capacity,
                'expired_unsent': entry.value.expired,
                'rejected': entry.value.rejected,
              },
          },
        },
      }),
      ..._rows.map((row) => jsonEncode(row.$2)),
    ].join('\n');
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
