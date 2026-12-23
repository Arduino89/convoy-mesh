import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:sensors_plus/sensors_plus.dart';
import '../ledger/ledger_foundation.dart';
import '../ledger/outing_archive.dart';
import '../ledger/outing_ledger.dart';
import '../location/fused_location.dart';
import '../location/gps_pedestrian_filter.dart';
import '../location/outing_gps_diagnostics.dart';
import '../location/pedestrian_motion_classifier.dart';
import '../location/pedestrian_position_estimator.dart';
import 'diagnostic_recorder.dart';

class TrackPoint {
  final double lat, lon, accuracyM;
  final DateTime ts;
  final int segment;
  TrackPoint({required this.lat, required this.lon, required this.ts,
    required this.accuracyM, this.segment = 0});
}

enum LocationProviderIssue { channelMissing, streamError, streamClosed }

typedef LabGpsSample = ({
  double motionScore,
  PositionEstimate preview,
  GpsObservation observation,
  Duration age,
  bool moving,
  bool motionReliable,
});

class LocationFusionService extends ChangeNotifier with WidgetsBindingObserver {
  LocationFusionService._() : _now = DateTime.now;
  @visibleForTesting
  LocationFusionService.forTest({required DateTime Function() now}) : _now = now;
  static final instance = LocationFusionService._();
  final DateTime Function() _now;
  final _ctrl = StreamController<FusedLocation>.broadcast();
  Stream<FusedLocation> get stream => _ctrl.stream;
  FusedLocation? _last;
  FusedLocation? get last => _last;
  final List<TrackPoint> _track = [];
  List<TrackPoint> get trackPoints => List.unmodifiable(_track);
  OutingLedger? _outingLedger;
  ValueChanged<OutingProviderEvent>? onP9Provider;
  ValueChanged<OutingGpsReading>? onP9Fix;
  void Function(LedgerPoint, DateTime)? onAcceptedOutingPoint;
  OutingArchive? _outingArchive;
  int _historyRevision = 0;
  bool outingArchiveRestoreFailed = false;
  bool get outingArchiveFailed => _outingArchive?.failed ?? outingArchiveRestoreFailed;
  bool get outingArchiveSaving => _outingArchive?.saving ?? false;
  bool get hasOutingArchive => _outingArchive != null;
  ({int count, bool full, int rejected, bool active})? get outingLedgerStatus {
    final ledger = _outingLedger;
    return ledger == null ? null : (
      count: ledger.count, full: ledger.full, rejected: ledger.rejected,
      active: isRecordingTrack,
    );
  }
  List<List<LedgerPoint>>? get outingLedgerSegments => _outingLedger?.segments;
  DateTime? get outingLedgerLastMeasurement => _outingLedger?.lastMeasuredAt;

  Future<void> restoreOutingArchive() async {
    if (_outingLedger != null) return;
    final revision = _historyRevision;
    try {
      final restored = await OutingArchive.restore(notifyListeners);
      if (revision != _historyRevision || _outingLedger != null || restored == null) return;
      _outingLedger = restored.ledger;
      _outingArchive = restored.archive;
    } catch (_) {
      if (revision != _historyRevision) return;
      outingArchiveRestoreFailed = true;
    }
    notifyListeners();
  }
  PedestrianPositionEstimator _estimator = PedestrianPositionEstimator();
  final PedestrianMotionClassifier _motion = PedestrianMotionClassifier();
  GpsObservation? _raw;
  Future<void>? _startFuture;
  Future<bool>? _resumeOperation;
  Future<void>? _disposeOperation;
  Future<void> _positionOp = Future.value();
  StreamSubscription<ServiceStatus>? _serviceSub;
  StreamSubscription<Position>? _posSub;
  bool _positionStreamEnded = false;
  StreamSubscription<UserAccelerometerEvent>? _motionSub;
  Timer? _ageTimer;
  int? _activityGeneration;
  LocationProviderIssue? _providerIssue;
  bool _running = false, _hasPerm = false, _serviceEnabled = false;
  bool _recordTrack = false;
  DateTime? _outingStartedAt;
  int _generation = 0, _positionGeneration = 0, _segment = 0;
  int _stopGeneration = 0;
  int _serviceStatusRevision = 0;
  final Stopwatch _clock = Stopwatch()..start();
  static const int updateSeconds = 5;
  static const labUpdateInterval = Duration(milliseconds: 4500);
  static const int trackRetentionMinutes = 90;
  bool get _motionReliable => _motion.isReliableAt(_clock.elapsed);
  bool get isRecordingTrack => _running && _recordTrack;
  bool get hasActivePositionStream => _running && _hasPerm &&
      _serviceEnabled && _posSub != null && !_positionStreamEnded;
  // Read only the filtered estimate supported during this outing. An
  // unchanged anchor can have new support without becoming a trail vertex.
  TrackPoint? get liveOutingFix {
    final fix = _last;
    final boundary = _outingStartedAt;
    if (!isRecordingTrack || !hasActivePositionStream || boundary == null ||
        fix == null || !fix.hasFreshFixAt(_now()) ||
        !fix.measurementAt!.isAfter(boundary) ||
        fix.accuracyM! > PedestrianPositionEstimator.maxOutingAccuracyM) {
      return null;
    }
    return TrackPoint(lat: fix.lat!, lon: fix.lon!, ts: fix.measurementAt!,
        accuracyM: fix.accuracyM!, segment: _segment);
  }

  LocationProviderIssue? get positionProviderIssue => _providerIssue;

  static const foregroundWarmupLimit = Duration(seconds: 30);
  Timer? _warmupExpiry;
  bool _passivePreview = false;

  /// Best-effort foreground preacquisition. Uses existing permission only.
  Future<void> warmUpForeground({required bool Function() stillAllowed}) async {
    final stop = _stopGeneration;
    if (_running || _disposeOperation != null ||
        !(await ph.Permission.locationWhenInUse.status).isGranted ||
        !await Geolocator.isLocationServiceEnabled() ||
        !stillAllowed() || stop != _stopGeneration || _running ||
        _disposeOperation != null) {
      return;
    }
    _passivePreview = true;
    _warmupExpiry = Timer(foregroundWarmupLimit, () {
      if (_passivePreview) unawaited(disposeService());
    });
    try {
      await _start(recordTrack: false, resetTrack: false);
    } catch (_) {
      if (_passivePreview && stop == _stopGeneration) await disposeService();
      rethrow;
    }
  }

  void _claimWarmup() {
    _warmupExpiry?.cancel();
    _warmupExpiry = null;
    _passivePreview = false;
  }

  Future<void> startPreview({
    bool privateLab = false,
    VoidCallback? onLabProviderStarted,
    ValueChanged<LocationProviderIssue?>? onLabProviderIssue,
    ValueChanged<LabGpsSample>? onLabSample,
  }) async {
    if (_disposeOperation case final stopping?) {
      final stop = _stopGeneration;
      await stopping;
      if (stop != _stopGeneration) return;
    }
    if (_running && _privateLab != privateLab) {
      throw StateError('Arresta la localizzazione corrente prima di cambiare modalità.');
    }
    if (!_running && privateLab) {
      _privateLab = true;
      _onLabProviderStarted = onLabProviderStarted;
      _onLabProviderIssue = onLabProviderIssue;
      _onLabSample = onLabSample;
    }
    _claimWarmup();
    return _start(recordTrack: false, resetTrack: false);
  }

  bool _privateLab = false;
  VoidCallback? _onLabProviderStarted;
  ValueChanged<LocationProviderIssue?>? _onLabProviderIssue;
  ValueChanged<LabGpsSample>? _onLabSample;

  Future<void> startOuting({bool resetTrack = true, bool keepArchive = false}) async {
    if (_disposeOperation case final stopping?) {
      final stop = _stopGeneration;
      await stopping;
      if (stop != _stopGeneration) return;
    }
    if (_privateLab) {
      throw StateError('Arresta la localizzazione corrente prima di cambiare modalità.');
    }
    _claimWarmup();
    return _start(recordTrack: true, resetTrack: resetTrack, keepArchive: keepArchive);
  }

  /// Compatibility alias for older callers: a generic start means an outing.
  Future<void> start() => startOuting();

  Future<void> _start({
    required bool recordTrack, required bool resetTrack, bool keepArchive = false,
  }) {
    if (_running) {
      if (_recordTrack == recordTrack) return _startFuture ?? Future.value();
      if (recordTrack) return _promotePreview(resetTrack: resetTrack, keepArchive: keepArchive);
      return Future.error(StateError('Arresta la localizzazione corrente prima di cambiare modalità.'));
    }
    _recordTrack = recordTrack;
    _outingStartedAt = recordTrack ? _now().toUtc() : null;
    if (_outingStartedAt case final boundary?) {
      _beginHistory(boundary, keepArchive: keepArchive);
    }
    if (resetTrack) {
      _track.clear();
      _segment = 0;
    }
    return _startFuture ??= _startInternal();
  }

  void _beginHistory(DateTime boundary, {required bool keepArchive}) {
    _historyRevision++;
    final ledger = _outingLedger = OutingLedger(boundary);
    _outingArchive = keepArchive ? OutingArchive.start(ledger, notifyListeners) : null;
    outingArchiveRestoreFailed = false;
  }

  Future<void> _promotePreview({required bool resetTrack, required bool keepArchive}) async {
    final epoch = _generation;
    // Permission/provider startup may still be in flight.
    final startup = _startFuture;
    if (startup != null) await startup;
    // Permission may have been granted by the outing dialog without an
    // Activity restart. Reuse a healthy preview and repair only a missing one.
    final reuse = hasActivePositionStream;
    if (_running && epoch == _generation && !reuse) {
      await onActivityResumed();
    }
    if (!_running || epoch != _generation) {
      throw StateError('Anteprima GPS interrotta durante l’avvio dell’uscita.');
    }
    if (_recordTrack) return;
    // Preserve the actual provider subscription, estimator and motion evidence.
    // Do not emit a synthetic fix or change its source timestamp.
    final boundary = _now().toUtc();
    _outingStartedAt = boundary;
    _beginHistory(boundary, keepArchive: keepArchive);
    if (resetTrack) {
      _track.clear();
      _segment = 0;
    }
    _segment++;
    _recordTrack = true;
    onP9Provider?.call(!hasActivePositionStream
        ? OutingProviderEvent.unavailable
        : reuse ? OutingProviderEvent.reused : OutingProviderEvent.requested);
    final current = _last;
    final fresh = current?.hasFreshFixAt(boundary) ?? false;
    DiagnosticRecorder.instance.record('gps', 'mode_transition', data: {
      'reason': 'preview_to_outing',
      'outing_started_utc': boundary.toIso8601String(),
      'supported_ts_utc': current?.measurementAt?.toUtc().toIso8601String(),
      'fresh': fresh,
      'gps_ready': fresh && current?.gpsState == GpsUiState.ok,
      'record_track': true,
    });
    notifyListeners();
  }

  Future<int?> _readActivityGeneration() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await const MethodChannel('convoy_mesh/system')
          .invokeMethod<int>('locationActivityGeneration');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(onActivityResumed());
  }

  Future<void> onActivityResumed() async {
    if (!_running) return;
    await (_resumeOperation ?? _runProviderResume(_generation));
  }

  /// Repair the current LAB subscription. False indicates an Android timeout.
  Future<bool> restartLabPositionStream({required bool Function() stillAllowed}) async {
    if (!_running || !_privateLab) return true;
    final epoch = _generation;
    await _resumeOperation;
    if (!_running || epoch != _generation || !stillAllowed()) return true;
    return _runProviderResume(epoch, labRestartAllowed: stillAllowed);
  }

  Future<bool> _runProviderResume(int epoch, {bool Function()? labRestartAllowed}) {
    final operation = _resumeProvider(epoch, labRestartAllowed: labRestartAllowed);
    _resumeOperation = operation;
    return operation.whenComplete(() {
      if (identical(_resumeOperation, operation)) _resumeOperation = null;
    });
  }

  // These are Android state queries, not a GPS acquisition deadline. Time
  // out the reads themselves so an unanswered reply cannot resume the flow.
  static const _labStateReadTimeout = Duration(seconds: 3);

  Future<bool> _resumeProvider(int epoch, {bool Function()? labRestartAllowed}) async {
    try {
      await _startFuture;
    } catch (_) {
      return true; // A failed startup is reported by the caller that owns it.
    }
    bool current() => _running && epoch == _generation && labRestartAllowed?.call() != false;
    if (!current()) return true;
    final isLab = _privateLab;
    Future<T> readState<T>(Future<T> request) =>
        isLab ? request.timeout(_labStateReadTimeout) : request;
    final revision = _serviceStatusRevision;
    try {
      final generation = await readState(_readActivityGeneration());
      if (!current()) return true;
      final reattached = generation != null && generation != _activityGeneration;
      var prerequisitesChanged = false;
      if (isLab || !_hasPerm || !_serviceEnabled || _positionStreamEnded) {
        final permission = (await readState(ph.Permission.locationWhenInUse.status)).isGranted;
        if (!current()) return true;
        final enabled = await readState(Geolocator.isLocationServiceEnabled());
        if (!current()) return true;
        prerequisitesChanged = _hasPerm != permission;
        _hasPerm = permission;
        // A service event received during the query is newer than its snapshot.
        if (revision == _serviceStatusRevision) {
          prerequisitesChanged |= _serviceEnabled != enabled;
          _serviceEnabled = enabled;
        }
      }
      _activityGeneration = generation ?? _activityGeneration;
      final replace = reattached || labRestartAllowed != null || isLab && prerequisitesChanged;
      if (replace || prerequisitesChanged || !hasActivePositionStream && _hasPerm && _serviceEnabled) {
        await _reconcilePositionStream(onlyIfMissing: !replace, stillAllowed: labRestartAllowed);
      }
    } on TimeoutException {
      // A missed lifecycle query alone does not close an existing provider.
      return false;
    } catch (error) {
      if (current() && revision == _serviceStatusRevision) _onPositionError(error);
    }
    return true;
  }

  void _onPositionError(Object error, {bool duringStartup = false}) {
    _positionStreamEnded = true;
    if (_recordTrack) onP9Provider?.call(OutingProviderEvent.unavailable);
    if (error is LocationServiceDisabledException) {
      _serviceStatusRevision++;
      _serviceEnabled = false;
      _reportProviderIssue(null);
      _emit(_estimator.snapshot('location_off'));
      return;
    }
    if (!_privateLab && !_passivePreview) {
      DiagnosticRecorder.instance.record('gps', duringStartup ? 'stream_start_error' : 'stream_error',
          data: {'error': error.toString()});
    }
    _reportProviderIssue(error is MissingPluginException
        ? LocationProviderIssue.channelMissing : LocationProviderIssue.streamError);
  }

  void _reportProviderIssue(LocationProviderIssue? issue) {
    if (_providerIssue == issue) return;
    _providerIssue = issue;
    _onLabProviderIssue?.call(issue);
    if (issue != null) _emit(_estimator.snapshot('gps_error'));
  }

  Future<void> _startInternal() async {
    _running = true;
    WidgetsBinding.instance.addObserver(this);
    final epoch = ++_generation;
    _segment++;
    _estimator = PedestrianPositionEstimator();
    _raw = null;
    final generation = await _readActivityGeneration();
    if (!_running || epoch != _generation) return;
    _activityGeneration = generation;
    final hasPermission = (await ph.Permission.locationWhenInUse.status).isGranted;
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!_running || epoch != _generation) return;
    _hasPerm = hasPermission;
    _serviceEnabled = serviceEnabled;
    _startMotion();
    _serviceSub = Geolocator.getServiceStatusStream().listen((status) {
      if (!_running || epoch != _generation) return;
      _serviceStatusRevision++;
      _serviceEnabled = status == ServiceStatus.enabled;
      DiagnosticRecorder.instance.record('gps', 'service_status',
          data: {'enabled': _serviceEnabled, 'permission': _hasPerm});
      unawaited(_reconcilePositionStream(onlyIfMissing: _serviceEnabled));
    }, onError: (Object e) {
      DiagnosticRecorder.instance.record('gps', 'service_status_error', data: {'error': e.toString()});
    });
    await _reconcilePositionStream();
    if (!_running || epoch != _generation) return;
    _ageTimer?.cancel();
    _ageTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_running && _providerIssue == null && _last != null && !_last!.hasFreshFixAt(_now())) {
        _emit(_estimator.snapshot('waiting_for_fresh_fix'));
      }
    });
  }

  void _startMotion() {
    _motion.reset();
    _motionSub = userAccelerometerEventStream().listen((event) {
      if (!_running) return;
      final magnitude = sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
      final update = _motion.addSample(magnitude, _clock.elapsed);
      if (update.changed) {
        DiagnosticRecorder.instance.record('motion', 'state_change', data: {
          'moving': update.moving,
          'score': update.score,
          'reliable': _motionReliable,
          'reason': update.reason,
        });
      }
    }, onError: (Object e) {
      _motion.reset();
      DiagnosticRecorder.instance.record('motion', 'sensor_error', data: {'error': e.toString()});
    });
  }

  Future<void> _reconcilePositionStream({
    bool onlyIfMissing = false,
    bool Function()? stillAllowed,
  }) {
    final epoch = _generation;
    _positionOp = _positionOp.then((_) async {
      if (!_running || epoch != _generation || stillAllowed?.call() == false ||
          (onlyIfMissing && hasActivePositionStream)) {
        return;
      }
      final streamEpoch = ++_positionGeneration;
      await _posSub?.cancel();
      _posSub = null;
      if (!_running || epoch != _generation || stillAllowed?.call() == false) return;
      if (!_hasPerm || !_serviceEnabled) {
        if (_recordTrack) onP9Provider?.call(OutingProviderEvent.unavailable);
        _reportProviderIssue(null);
        _emit(_estimator.snapshot(!_hasPerm ? 'permission_denied' : 'location_off'));
        return;
      }
      final settings = AndroidSettings(
        accuracy: LocationAccuracy.best,
        intervalDuration: _privateLab ? labUpdateInterval : const Duration(seconds: updateSeconds),
        distanceFilter: 0,
      );
      DiagnosticRecorder.instance.record('gps', 'position_request', data: {
        'record_track': _recordTrack,
      });
      bool current() => _running && epoch == _generation && streamEpoch == _positionGeneration;
      if (_onLabProviderStarted case final callback?) callback();
      if (!current()) return;
      _emit(_estimator.snapshot('acquiring'));
      if (!current()) return;
      _positionStreamEnded = false;
      if (_recordTrack) onP9Provider?.call(OutingProviderEvent.requested);
      _posSub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (position) {
          if (!current()) return;
          _reportProviderIssue(null);
          _onPosition(position);
        },
        onError: (Object error) {
          if (current()) _onPositionError(error);
        },
        onDone: () {
          if (current()) {
            _positionStreamEnded = true;
            if (_recordTrack) onP9Provider?.call(OutingProviderEvent.unavailable);
            _reportProviderIssue(LocationProviderIssue.streamClosed);
          }
        },
        cancelOnError: true,
      );
    }).catchError((Object error) {
      if (_running && epoch == _generation) _onPositionError(error, duringStartup: true);
    });
    return _positionOp;
  }

  void _onPosition(Position position) {
    final received = _now().toUtc();
    final observation = GpsObservation(
      position.latitude,
      position.longitude,
      position.accuracy,
      position.timestamp.toUtc(),
      speedMps: position.speed,
      speedAccuracyMps: position.speedAccuracy,
    );
    _raw = observation;
    final result = _estimator.add(
      observation,
      receivedAt: received,
      moving: _motion.moving,
      motionReliable: _motionReliable,
    );
    _onLabSample?.call((
      preview: result,
      motionScore: _motion.score,
      observation: observation, age: received.difference(observation.at),
      moving: _motion.moving,
      motionReliable: _motionReliable,
    ));
    if (result.decision == 'reacquired') _segment++;
    var added = false;
    final boundary = _outingStartedAt;
    // Delayed pre-outing fixes can still be legitimate estimator input, but
    // never become outing history (nor create a point with a pre-outing time).
    if (_recordTrack && boundary != null &&
        observation.at.isAfter(boundary) &&
        result.supportedAt?.isAfter(boundary) == true &&
        result.coordinateAt?.isAfter(boundary) == true &&
        result.addToTrack && result.isFreshAt(received) && result.lat != null &&
        result.lon != null && result.accuracyM != null) {
      final previous = _track.isEmpty ? null : _track.last;
      final distance = previous == null || previous.segment != _segment
          ? double.infinity
          : PedestrianGpsFilter.distanceMeters(
              previous.lat,
              previous.lon,
              result.lat!,
              result.lon!,
            );
      if (distance >= minStepForTrack(result.accuracyM!)) {
        final point = TrackPoint(
          lat: result.lat!,
          lon: result.lon!,
          ts: result.supportedAt!,
          accuracyM: result.accuracyM!,
          segment: _segment,
        );
        _track.add(point);
        if (_hasPerm && _serviceEnabled) {
          final ledger = _outingLedger;
          final recorded = ledger?.appendAccepted(
            measuredAt: point.ts,
            latitude: point.lat,
            longitude: point.lon,
            accuracyM: point.accuracyM,
            segment: point.segment,
          );
          if (recorded == true) {
            final accepted = ledger!.latest!;
            _outingArchive?.append(accepted);
            onAcceptedOutingPoint?.call(accepted, point.ts);
          }
        }
        added = true;
      }
    }
    _track.removeWhere((p) =>
        received.difference(p.ts) > const Duration(minutes: trackRetentionMinutes));
    if (!_privateLab && !_passivePreview) {
      DiagnosticRecorder.instance.record('gps', 'fix', data: {
        'source_ts_utc': observation.at.toIso8601String(),
        'received_ts_utc': received.toIso8601String(),
        'coordinate_ts_utc': result.coordinateAt?.toUtc().toIso8601String(),
        'supported_ts_utc': result.supportedAt?.toUtc().toIso8601String(),
        'raw_lat': observation.lat,
        'raw_lon': observation.lon,
        'raw_accuracy_m': observation.accuracyM,
        'display_lat': result.lat,
        'display_lon': result.lon,
        'accuracy_m': result.accuracyM,
        'decision': result.decision,
        'fresh': result.isFreshAt(received),
        'gps_ready': _running && _hasPerm && _serviceEnabled &&
            result.isFreshAt(received) &&
            PedestrianGpsFilter.barsForAccuracy(result.accuracyM) >= 2,
        'track_added': added,
        'track_points_total': _track.length,
        'record_track': _recordTrack,
        'moving': _motion.moving,
        'motion_reliable': _motionReliable,
        'motion_score': _motion.score,
      });
    }
    _emit(result);
    // Eligibility depends on the new filtered fix and this outing's boundary.
    // A fresh anchor may still be too coarse or predate the outing.
    if (_recordTrack && onP9Fix != null) {
      final fresh = result.isFreshAt(received);
      onP9Fix!((
        ageMs: received.difference(observation.at).inMilliseconds,
        fresh: fresh,
        usable: liveOutingFix != null,
        coarse: result.decision == 'poor_accuracy' ||
            fresh && (result.accuracyM ?? 0) > PedestrianPositionEstimator.maxOutingAccuracyM,
        rejected: const {
          'invalid_fix', 'stale_or_future_fix', 'out_of_order_fix',
          'rejected_jump', 'stationary_outlier',
        }.contains(result.decision),
        reanchored: result.decision == 'reacquired' ||
            result.decision == 'reanchored_better_cluster',
        advance: result.addToTrack,
        fallback: result.addToTrack && !result.motionCorroborated,
      ));
    }
  }

  void _emit(PositionEstimate result) {
    final now = _now();
    final fresh = _running && _hasPerm && _serviceEnabled && result.isFreshAt(now);
    final acc = result.accuracyM;
    final bars = fresh ? PedestrianGpsFilter.barsForAccuracy(acc) : 0;
    final quality = !fresh || acc == null
        ? 0
        : PedestrianGpsFilter.qualityScore(
            accuracyM: acc,
            isMoving: _motion.moving,
            motionScore: _motion.score,
            motionReliable: _motionReliable,
          );
    _last = FusedLocation(
      lat: result.lat,
      lon: result.lon,
      accuracyM: acc,
      rawLat: _raw?.lat,
      rawLon: _raw?.lon,
      rawAccuracyM: _raw?.accuracyM,
      hasPermission: _hasPerm,
      serviceEnabled: _serviceEnabled && _running,
      gpsState: !_running || !_hasPerm || !_serviceEnabled
          ? GpsUiState.off
          : fresh && bars >= 2
              ? GpsUiState.ok
              : GpsUiState.searching,
      gpsBars: bars,
      gpsQuality: quality,
      ts: now,
      measurementAt: result.supportedAt,
      coordinateAt: result.coordinateAt,
      isMoving: _motion.moving,
      motionReliable: _motionReliable,
      motionScore: _motion.score,
      gpsDecision: result.decision,
      gpsReason: result.decision,
    );
    _ctrl.add(_last!);
    notifyListeners();
  }

  void clearTrack() {
    _historyRevision++;
    _track.clear();
    _outingLedger?.clear();
    _outingArchive?.clear();
    notifyListeners();
  }

  /// End the outing without restarting an already-running provider only when
  /// the visible foreground map explicitly retains ownership of GPS preview.
  /// Otherwise stop GPS as before (Nearby/Test log do not acquire it).
  Future<void> finishOuting({bool keepPreview = false}) {
    if (!keepPreview || !_running) return disposeService();
    if (!_recordTrack) return Future.value();
    _recordTrack = false; // Synchronous cutoff: no subsequent fix enters trail.
    _outingStartedAt = null;
    final now = _now().toUtc();
    final supported = _last?.measurementAt?.toUtc();
    final fresh = _last?.hasFreshFixAt(now) ?? false;
    DiagnosticRecorder.instance.record('gps', 'mode_transition', data: {
      'reason': 'outing_to_preview',
      'supported_ts_utc': supported?.toIso8601String(),
      'fresh': fresh,
      'gps_ready': fresh && _last?.gpsState == GpsUiState.ok,
      'record_track': false,
    });
    // Keep the original estimator/source timestamp, position subscription and
    // frozen outing trail. No manufactured position or extra GPS request.
    notifyListeners();
    return Future.value();
  }

  Future<void> disposeService() {
    // Even a coalesced stop supersedes starts waiting for this release.
    _stopGeneration++;
    _claimWarmup();
    if (_disposeOperation case final existing?) return existing;
    final operation = _releaseProvider();
    _disposeOperation = operation;
    return operation.whenComplete(() => _disposeOperation = null);
  }

  Future<void> _releaseProvider() async {
    _running = false;
    WidgetsBinding.instance.removeObserver(this);
    _resumeOperation = null;
    _onLabProviderStarted = null;
    _onLabProviderIssue = null;
    _activityGeneration = null;
    _providerIssue = null;
    _onLabSample = null;
    _generation++;
    _positionGeneration++;
    _ageTimer?.cancel();
    _ageTimer = null;
    await _serviceSub?.cancel();
    _serviceSub = null;
    await _motionSub?.cancel();
    _motionSub = null;
    await _positionOp;
    await _posSub?.cancel();
    _posSub = null;
    _positionStreamEnded = false;
    _motion.reset();
    _recordTrack = false;
    _outingStartedAt = null;
    _startFuture = null;
    if (_privateLab) {
      _estimator = PedestrianPositionEstimator();
      _raw = null;
    }
    _privateLab = false;
    _emit(_estimator.snapshot('stopped'));
  }

  static double minStepForTrack(double accuracyM) =>
      PedestrianGpsFilter.minStepForTrack(accuracyM);
}
