import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'detailed_diagnostic_upload.dart';
import 'diagnostic_recorder.dart';

enum BetaDiagnosticEvent {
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
    Future<bool> Function(
      List<Map<String, Object?>> rows,
      bool Function() permitted,
    );

/// Private v2 storage. Legacy exports and uploads have their own format,
/// identity and consent. The upload channel is disabled by default.
class BetaDiagnostics extends ChangeNotifier {
  BetaDiagnostics({
    required Future<bool> Function() validatedInternet,
    BetaDiagnosticSend? send,
    DateTime Function()? now,
    this.maxRows = 2500,
  }) : assert(maxRows > 0 && maxRows <= 2500),
       _validatedInternet = validatedInternet,
       _send = send,
       _now = now ?? DateTime.now;

  static const _system = MethodChannel('convoy_mesh/system');
  static const _cloudEnabled = bool.fromEnvironment('CONVOY_DIAG_AUTO_CLOUD');
  static const _token = String.fromEnvironment('CONVOY_POSTHOG_PROJECT_TOKEN');
  static Future<bool> _androidInternetValidated() async =>
      await _system.invokeMethod<bool>('diagnosticInternetValidated') == true;

  static final instance = BetaDiagnostics(
    validatedInternet: _androidInternetValidated,
    send:
        _cloudEnabled &&
            DetailedDiagnosticUploadSender.configured &&
            !DetailedDiagnosticUploadSender.temporarilyDisabled
        ? (rows, permitted) => DetailedDiagnosticUploadSender.sendBetaBatch(
            rows,
            _token,
            permitted,
            _androidInternetValidated,
          )
        : null,
  );

  static final _testerFormat = RegExp(r'^[a-z0-9_-]{2,24}$');
  static final _safeLabel = RegExp(r'^[a-zA-Z0-9_+-]{1,48}$');
  static final _uuidFormat = RegExp(
    r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  );
  static const retention = Duration(days: 7);
  static const _batchSize = 25;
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
  bool _uploadConsent = false;
  bool _revocationPending = false;
  bool _storageError = false;
  bool _loading = false;
  int _revision = 0;
  int _storedRevision = 0;
  int _dropped = 0;
  int _savedDropCount = 0;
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
  final _rows = <(int, Map<String, Object?>)>[];
  Future<void>? _persisting;
  bool _syncing = false;
  bool _everDispatched = false;
  Timer? _timer;
  final _retry = Stopwatch();

  bool get available => _directory != null && _installation != null;
  bool get collecting =>
      _generation != null && !_storageError && !_revocationPending;
  bool get canUpload => _send != null;
  String? get captureGeneration => _generation;
  bool coversPositionAt(DateTime at) =>
      collecting && _consentSince != null && at.isAfter(_consentSince!);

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
          _uploadConsent = saved['upload'] == true;
          _expire();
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

  Future<void> _restore(String generation) async {
    final file = _stateFile(generation);
    if (!await file.exists()) return;
    if (await file.length() > 11 * 1024 * 1024) {
      throw const FormatException('Diagnostic spool limit');
    }
    final saved = jsonDecode(await file.readAsString()) as Map;
    _acked = saved['acked'] as int;
    _nextIndex = saved['next'] as int;
    _dropped = saved['dropped'] as int;
    _savedDropCount = _dropped;
    for (final item in saved['rows'] as List) {
      final row = item as List;
      _rows.add((row[0] as int, (row[1] as Map).cast<String, Object?>()));
    }
    // A prior dispatch may have completed even if the acknowledgement did
    // not make it to disk.
    _everDispatched = saved['dispatch_attempted'] == true;
  }

  Future<void> _removeInactiveFiles() async {
    await for (final entry in _directory!.list()) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (name.length < 36 || !_uuidFormat.hasMatch(name.substring(0, 36))) {
        continue;
      }
      if (name == '$_generation.json') continue;
      await entry.delete();
    }
  }

  bool enable(String tester, {required bool upload}) {
    tester = tester.trim().toLowerCase();
    if (!available ||
        _loading ||
        _revocationPending ||
        _generation != null ||
        _storageError ||
        !_testerFormat.hasMatch(tester) ||
        (upload && !canUpload)) {
      return false;
    }
    try {
      final generation = _uuid();
      final since = _now().toUtc();
      _authority({
        'generation': generation,
        'tester': tester,
        'upload': upload,
        'started_utc': since.toIso8601String(),
      });
      _generation = generation;
      _consentSince = since;
      _tester = tester;
      _distinct = opaqueId(_installation!, tester);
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

  Future<bool> revoke() async {
    if (!available || _revocationPending) return false;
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
    _distinct = null;
    _consentSince = null;
    _uploadConsent = false;
    _session = null;
    _elapsed.stop();
    _rows.clear();
    _nextIndex = 0;
    _acked = -1;
    _dropped = 0;
    _savedDropCount = 0;
    _revision = 0;
    _storedRevision = 0;
    _retry.stop();
    _attempt = 0;
    try {
      await _persisting;
      await _removeInactiveFiles();
      _storageError = false;
    } catch (_) {
      _storageError = true;
    } finally {
      _revocationPending = false;
      notifyListeners();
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
          'dropped_unsent': _dropped - _savedDropCount,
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
    if (!collecting || _transport != 'wifi_direct') return;
    try {
      final values = await _system.invokeMapMethod<String, bool>(
        'diagnosticPowerState',
      );
      if (values == null ||
          !collecting ||
          _generation != generation ||
          _session != session) {
        return;
      }
      record(BetaDiagnosticEvent.lifecycle, {'state': state, ...values});
    } on PlatformException {
      // Android state is optional evidence.
    } on MissingPluginException {
      // Pure Dart tests and older integrations have no Android system bridge.
    }
  }

  void _expire() {
    final cutoff = _now().subtract(retention);
    while (_rows.isNotEmpty &&
        DateTime.parse(
          _rows.first.$2['timestamp']! as String,
        ).isBefore(cutoff)) {
      _evict();
    }
  }

  void _evict() {
    final row = _rows.removeAt(0);
    if (row.$1 > _acked) _dropped++;
    _revision++;
  }

  void startSession({required String transport, required String role}) {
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
    _savedDropCount = _dropped;
    _append(BetaDiagnosticEvent.sessionStart, const {});
  }

  void associateGroup(String ownerNode) {
    _group = groupId(ownerNode);
  }

  void endSession() {
    if (_session != null && collecting) {
      _append(BetaDiagnosticEvent.sessionSummary, {
        'final': true,
        'total_seq_events': _seq + 1,
        'dropped_unsent': _dropped - _savedDropCount,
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
    if (!collecting) return;
    if (_session == null) _begin();
    _append(event, fields);
  }

  void _append(BetaDiagnosticEvent event, Map<String, Object?> fields) {
    final properties = <String, Object?>{
      r'$process_person_profile': false,
      r'$geoip_disable': true,
      'schema_version': 2,
      'diag_channel': 'private_beta_auto',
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
      'role': _role,
      if (_group != null) 'group_corr_id': _group,
      'elapsed_ms': _elapsed.elapsedMilliseconds,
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
    // Bound a single point/shape report independently of the row count.
    // Large shapes retain their counts and explicitly report elision.
    if (jsonEncode(eventRow).length > 4096) {
      properties.remove('self_geometry');
      properties['shape_elided'] = true;
    }
    while (_rows.length >= maxRows) {
      _evict();
    }
    _identityChain = sha256
        .convert(
          utf8.encode(
            '$_identityChain|${eventRow['uuid']}|${eventRow['timestamp']}',
          ),
        )
        .toString();
    _rows.add((_nextIndex++, eventRow));
    _revision++;
  }

  static const _allowlist = {
    BetaDiagnosticEvent.sessionSummary: {
      'final',
      'total_seq_events',
      'dropped_unsent',
      'prior_identity_sha256',
    },
    BetaDiagnosticEvent.lifecycle: {
      'state',
      'reason',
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
      'passes_outdoor_min_step',
      'publication',
      'point_id',
    },
    BetaDiagnosticEvent.trackShape: {
      'self_geometry',
      'self_segments',
      'self_segments_omitted',
      'self_vertices',
      'self_processed',
      'remote_segments',
      'remote_vertices',
      'remote_processed',
    },
  };

  Future<void> flush() async {
    while (_persisting != null) {
      await _persisting!;
    }
    if (!collecting || _revision == _storedRevision) return;
    final generation = _generation!;
    final revision = _revision;
    final temp = _file('$generation.tmp');
    final snapshot = jsonEncode({
      'rows': [
        for (final row in _rows) [row.$1, row.$2],
      ],
      'next': _nextIndex,
      'acked': _acked,
      'dropped': _dropped,
      'dispatch_attempted': _everDispatched,
    });
    final writing = () async {
      try {
        await temp.writeAsString(snapshot, flush: true);
        if (_generation != generation || _revocationPending) return;
        await temp.rename(_stateFile(generation).path);
        if (_generation == generation) _storedRevision = revision;
      } catch (_) {
        _storageError = true;
      }
    }();
    _persisting = writing;
    await writing;
    if (identical(_persisting, writing)) _persisting = null;
    notifyListeners();
  }

  Future<void> sync() async {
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
        (_retry.isRunning &&
            _retry.elapsed < Duration(seconds: 5 << _attempt))) {
      return;
    }
    _syncing = true;
    try {
      if (!await _validatedInternet() || !permitted()) return;
      final batch = _rows
          .where((row) => row.$1 > _acked)
          .take(_batchSize)
          .toList();
      if (batch.isEmpty) return;
      _everDispatched = true;
      _revision++;
      await flush();
      if (!permitted() || !await _validatedInternet() || !permitted()) return;
      if (await sender(batch.map((row) => row.$2).toList(), permitted)) {
        if (!permitted()) return;
        _acked = batch.last.$1;
        _revision++;
        _retry.stop();
        _attempt = 0;
        await flush();
        return;
      }
      if (!permitted()) return;
    } catch (_) {
      if (!permitted()) return;
    } finally {
      _syncing = false;
    }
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
    for (final (_, row) in _rows) {
      final properties = row['properties']! as Map;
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
          'acked_through': _acked,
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
