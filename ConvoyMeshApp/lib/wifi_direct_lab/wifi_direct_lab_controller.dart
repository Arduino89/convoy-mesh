import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../location/fused_location.dart';
import '../location/pedestrian_position_estimator.dart';
import '../services/beta_diagnostics.dart';
import '../services/location_fusion_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ledger/lab_history.dart';
import '../ledger/ledger_foundation.dart';
import '../ledger/synthetic_replica.dart' show ReplicaInsert;
import 'wifi_direct_lab_models.dart';
import 'wifi_direct_group_onboarding.dart';
import 'wifi_direct_lab_pairing.dart';
import 'wifi_direct_lab_transport.dart';
import 'wifi_direct_synthetic_ledger.dart';

part 'wifi_direct_lab_group_host.dart';

typedef WifiDirectGroupPosition = ({
  int number,
  String? name,
  bool connected,
  double? lat,
  double? lon,
  double? accuracy,
  int? ageMs,
  int historyCount,
});

enum LabGpsHealth {
  idle,
  acquiring,
  ready,
  permission,
  locationOff,
  interrupted,
  silent,
  unusable,
  recovering,
}

enum _PositionStage {
  mapOpened('map_opened'),
  shareRequested('share_requested'),
  providerStarted('provider_started'),
  providerReused('provider_reused'),
  providerIssue('provider_issue'),
  firstCallback('first_callback'),
  firstSample('first_sample'),
  gpsHealth('gps_health'),
  recoveryRequested('recovery_requested'),
  recoveryResult('recovery_result'),
  firstValidFix('first_valid_fix'),
  fixDropped('fix_dropped'),
  firstLiveSent('first_live_sent'),
  firstLiveReceived('first_live_received'),
  firstHistoryReceived('first_history_received'),
  markerSubmitted('marker_submitted'),
  markerVisible('marker_visible');

  const _PositionStage(this.wireName);
  final String wireName;
}

class _LabPositionPublication {
  _LabPositionPublication(DateTime authorizedAt)
      : sourceCutoff = authorizedAt.add(PedestrianPositionEstimator.maxFutureSkew);

  final DateTime sourceCutoff;
  PedestrianPositionEstimator estimator = PedestrianPositionEstimator();
  final reportedDrops = <_PositionDrop>{};
  final reportedIssues = <LocationProviderIssue>{};
  bool providerReported = false;
  bool callbackReported = false;
  bool hasFix = false;
  int samples = 0;
}

enum _PositionDrop {
  sourceCutoff('source_cutoff'),
  futureSkew('future_skew'),
  stale('stale'),
  invalidFix('invalid_fix'),
  outOfOrder('out_of_order'),
  poorAccuracy('poor_accuracy'),
  motionFilter('motion_filter'),
  historyRejected('history_rejected');

  const _PositionDrop(this.wireName);
  final String wireName;
}

/// State and protocol controller for the isolated Wi-Fi Direct Offline Lab
/// (First Gate).
///
/// Enforces:
/// - Bluetooth OFF and Wi-Fi Direct feature/permission preflight.
/// - Local user consent before connecting to a peer or sending synthetic probes.
/// -Strict separation between system events (`discover_requested`, `peer_seen`,
///  `connect_requested`, `group_formed`), transport events (`socket_open`,
///  `disconnect`), and application proof (`probe_sent`, `probe_received`,
///  `ack_received`).
/// - 20-probe bidirectional exchange with exact `(seq, nonce)` ACK matching
///   (`0` false confirmations) and receiver deduplication across reconnects.
/// - Immediate cleanup of sockets, P2P group, and native receiver on `Stop`,
///   page disposal, or app backgrounding without an explicit LAB lease.
class WifiDirectLabController extends ChangeNotifier {
  WifiDirectLabController({
    WifiDirectPlatformBridge? platform,
    WifiDirectSocketTransport? socketTransport,
    DateTime Function()? nowUtc,
    int Function()? elapsedMsProvider,
    LocationFusionService? locationService,
    Random? random,
    String? groupDisplayName,
    bool observePlatform = true,
    Duration groupJoinQueueTimeout = _WifiDirectLabGroupHost.queueTimeout,
    this.positionHistoryFactory,
    this.diagnostics,
    this.positionTransportEnabled = const bool.fromEnvironment('CONVOY_WIFI_DIRECT_POSITIONS'),
    this.syntheticLedgerLease = const Duration(minutes: 30),
    this.labPort = TcpWifiDirectSocketTransport.defaultLabPort,
  })  : _platform = platform ?? MethodChannelWifiDirectPlatformBridge(),
        _socket = socketTransport ?? TcpWifiDirectSocketTransport(),
        _groupJoinQueueTimeout = groupJoinQueueTimeout,
        _location = locationService ?? LocationFusionService.instance,
        _nowUtc = nowUtc ?? (() => DateTime.now().toUtc()),
        _random = random ?? Random.secure(),
        _configuredGroupName = _validatedGroupName(groupDisplayName) {
    _stopwatch.start();
    _elapsedMs = elapsedMsProvider ?? (() => _stopwatch.elapsedMilliseconds);
    _sessionId = _buildSessionId();
    _localNodeId = WifiDirectSyntheticFrame.generateSyntheticNodeId(_random);
    if (observePlatform) {
      _platformEventSub = _platform.events.listen(
        _handlePlatformEvent,
        onError: (Object error) {
          _record(
            WifiDirectLabEventKind.error,
            layer: WifiDirectEvidenceLayer.system,
            data: <String, Object?>{
              'stage': 'platform_event_stream',
              'code': 'PLATFORM_STREAM_ERROR',
              'message': error.toString(),
            },
          );
        },
      );
    }
  }

  static const int defaultProbeBatchSize = 20;

  final WifiDirectPlatformBridge _platform;
  final WifiDirectSocketTransport _socket;
  final LocationFusionService _location;
  final DateTime Function() _nowUtc;
  final Stopwatch _stopwatch = Stopwatch();
  late final int Function() _elapsedMs;
  final Random _random;
  final int labPort;
  final bool positionTransportEnabled;
  @visibleForTesting
  final Duration syntheticLedgerLease;
  WifiDirectSyntheticLedger? _syntheticExperiment;
  Timer? _syntheticExpiry;
  Timer? _syntheticTick;
  String? _syntheticDetachingId;
  bool _syntheticRadio = false;
  WifiDirectLabController? _syntheticHost;
  LabLedgerSlot? _syntheticApprovedSlot;
  LabLedgerSlot? _syntheticMemberSlot;
  WifiDirectLedgerEncounter? _syntheticEncounter;
  int _nextSyntheticHave = 0;
  bool _syntheticTurn = false;

  WifiDirectSyntheticLedger? get _radioSyntheticExperiment =>
      (_syntheticHost ?? this)._activeSyntheticExperiment;

  WifiDirectSyntheticLedger? get _activeSyntheticExperiment {
    final experiment = _syntheticExperiment;
    return experiment?.active == true ? experiment : null;
  }

  LabLedgerSlot? get syntheticLedgerSlot => _activeSyntheticExperiment?.slot;
  int get syntheticLedgerConflicts => _activeSyntheticExperiment?.conflicts ?? 0;
  bool get syntheticLedgerFull => _activeSyntheticExperiment?.localFull ?? false;
  Map<LabLedgerSlot, Set<String>> get syntheticLedgerContacts =>
      _activeSyntheticExperiment?.contacts ?? const {};
  List<LedgerPoint> get syntheticLedgerHistory =>
      _activeSyntheticExperiment?.syntheticHistory ?? const [];
  bool get canStartSyntheticLedger => !_disposed &&
      _platform is WifiDirectGroupOwnerBridge &&
      canStartGroup && _syntheticExperiment == null;
  bool get canDetachSyntheticRadio => !_disposed &&
      _activeSyntheticExperiment != null &&
      _stopOperation == null &&
      (_radioSessionId != null || _syntheticDetachingId != null);

  bool startSyntheticLedger({required LabLedgerSlot slot, required String code}) {
    if (!canStartSyntheticLedger) return false;
    final experiment = WifiDirectSyntheticLedger.start(
      optedIn: true, slot: slot, code: code, nowMs: _elapsedMs,
      leaseMs: syntheticLedgerLease.inMilliseconds,
    );
    if (experiment == null) return false;
    _advertisedName = null;
    _syntheticExperiment = experiment;
    _syntheticTick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (identical(_activeSyntheticExperiment, experiment)) appendSyntheticLedger();
    });
    _syntheticExpiry = Timer(syntheticLedgerLease, () {
      if (identical(_syntheticExperiment, experiment)) {
        unawaited(_requestStop('synthetic_lease_expired'));
      }
    });
    _notify();
    return true;
  }

  bool appendSyntheticLedger({bool breakBefore = false}) {
    final added = _activeSyntheticExperiment?.append(breakBefore: breakBefore) ==
        ReplicaInsert.inserted;
    if (added) _notify();
    return added;
  }

  Future<bool> detachSyntheticRadio() async {
    if (!canDetachSyntheticRadio) return false;
    final experiment = _activeSyntheticExperiment;
    await _requestStop('synthetic_radio_detach', keepSynthetic: true);
    return !stopIncomplete && identical(_activeSyntheticExperiment, experiment);
  }

  void _stopSyntheticExperiment() {
    _syntheticTick?.cancel();
    _syntheticTick = null;
    _syntheticExpiry?.cancel();
    _syntheticExpiry = null;
    _syntheticExperiment?.stop();
    _syntheticExperiment = null;
  }
  final BetaDiagnostics? diagnostics;
  int? _hostedDiagnosticSlot;
  int get _diagnosticPeerSlot => _hostedDiagnosticSlot ?? 0;
  int? _lastDiagnosticLinkWindow;
  String? _diagnosticRadioGeneration;
  int _diagnosticTx = 0, _diagnosticRx = 0;
  int _diagnosticRxSlowest = 0, _diagnosticTxSlowest = 0;
  int _diagnosticChunkMax = 0, _diagnosticPendingMax = 0;
  int _diagnosticRequests = 0;
  String? _diagnosticPointGeneration;
  final _diagnosticPointIds = <int>{};
  @visibleForTesting
  final LabPositionHistory Function(String origin, int Function() nowMs)?
      positionHistoryFactory;
  LabPositionHistory? _positionLocal;
  final String? _configuredGroupName;
  String? _localGroupName, _remoteGroupName;

  static String? _validatedGroupName(String? value) {
    final name = value?.trim();
    if (name == null || name.isEmpty || utf8.encode(name).length > 64 ||
        RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]').hasMatch(name)) {
      return null;
    }
    return name;
  }
  LabHistorySync? _positionSync;
  StreamSubscription<FusedLocation>? _positionSubscription;
  Future<void> _positionOperation = Future.value();
  ({FusedLocation fix, int observedMs, int ageMs})? _localPosition;
  bool? _positionServiceAvailable;
  bool _personalPositionPreview = false;
  Timer? _passivePositionExpiry;
  bool _resumePreviewAfterSettings = false;
  int _positionAcquisition = 0;
  _LabPositionPublication? _positionPublication;
  int _positionTimingCount = 0;
  bool _positionMapOpened = false;
  final _positionMarkerMilestones = <(int, _PositionStage)>{};

  FusedLocation? get localPosition => _localPosition?.fix;
  int? get localPositionAgeMs {
    final point = _localPosition;
    return point == null ? null : point.ageMs + _elapsedMs() - point.observedMs;
  }

  bool? get positionServiceAvailable => _positionServiceAvailable;
  bool get positionProviderInterrupted =>
      _positionSubscription != null && _location.positionProviderIssue != null;

  // Six missed nominal callbacks, beyond the age of a live fix, allow an
  // explicit retry. The same grace applies after reopening.
  static const _gpsSilenceMs = 30000;
  Timer? _gpsWatch;
  int? _gpsStartedMs, _gpsCallbackMs, _gpsAcquiringMs;
  bool _gpsPermissionDenied = false;
  bool _gpsRecovering = false;
  bool _gpsRestarting = false;
  bool _gpsAwaitingSample = false;
  LabGpsHealth _gpsHealth = LabGpsHealth.idle;
  LabGpsHealth get gpsHealth => _gpsHealth;
  String? _gpsRecoveryResult;
  String? get gpsRecoveryResult => switch (_gpsHealth) {
    LabGpsHealth.acquiring || LabGpsHealth.interrupted || LabGpsHealth.silent =>
      _gpsRecoveryResult,
    _ => null,
  };

  void _updateGpsHealth() {
    final now = _elapsedMs();
    final started = _gpsStartedMs;
    final oldEnough = started != null && now - started >= _gpsSilenceMs;
    final quiet = started != null && now - (_gpsCallbackMs ?? started) >= _gpsSilenceMs;
    if (_gpsRecovering && !_gpsRestarting && (quiet || _positionServiceAvailable == false)) {
      _completeGpsRecovery(quiet ? 'retry_silent' : 'retry_unavailable');
    }
    final freshAge = sharesPosition ? sharedPosition?.ageMs : localPositionAgeMs;
    final health = switch (_positionServiceAvailable) {
      _ when _gpsPermissionDenied => LabGpsHealth.permission,
      _ when _positionSubscription == null => LabGpsHealth.idle,
      false => LabGpsHealth.locationOff,
      _ when _gpsRecovering || _gpsRestarting => LabGpsHealth.recovering,
      _ when positionProviderInterrupted => LabGpsHealth.interrupted,
      _ when quiet => LabGpsHealth.silent,
      _ when freshAge != null && freshAge <= LabPositionHistory.maxAgeMs =>
        LabGpsHealth.ready,
      _ when oldEnough => LabGpsHealth.unusable,
      _ => LabGpsHealth.acquiring,
    };
    if (health == _gpsHealth) return;
    _gpsHealth = health;
    if (health == LabGpsHealth.ready) _gpsRecoveryResult = null;
    if (health == LabGpsHealth.silent || health == LabGpsHealth.unusable ||
        health == LabGpsHealth.locationOff || health == LabGpsHealth.permission) {
      _recordPositionTiming(_PositionStage.gpsHealth, statusReason: health.name);
    }
    _notify();
  }

  void _completeGpsRecovery(String reason) {
    if (!_gpsRecovering) return;
    _gpsRecovering = _gpsAwaitingSample = false;
    _gpsRecoveryResult = switch (reason) {
      'retry_callback' => 'Flusso ripreso · verifica della posizione',
      'retry_silent' => 'Il GPS non ha risposto al ripristino',
      'retry_timeout' => 'Android non ha risposto al ripristino',
      _ => 'GPS non disponibile dopo il ripristino',
    };
    _recordPositionTiming(_PositionStage.recoveryResult, statusReason: reason);
  }

  Future<void> retryPositionProvider() {
    _updateGpsHealth();
    final id = _radioSessionId;
    final local = _positionLocal;
    if (id == null || local == null || positionShareBusy || _gpsRecovering || _gpsRestarting ||
        (_gpsHealth != LabGpsHealth.interrupted && _gpsHealth != LabGpsHealth.silent) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return Future.value();
    }
    final epoch = local.consentEpoch;
    final acquisition = _positionAcquisition;
    bool current() => _isRadioSessionCurrent(id) &&
        identical(local, _positionLocal) && local.consentEpoch == epoch;
    _gpsRecovering = _gpsRestarting = true;
    _gpsRecoveryResult = null;
    _recordPositionTiming(_PositionStage.recoveryRequested, statusReason: _gpsHealth.name);
    _updateGpsHealth();
    _positionOperation = _positionOperation.then((_) async {
      if (!current()) return;
      try {
        if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
          _completeGpsRecovery('retry_unavailable');
          return;
        }
        final replied = await _location.restartLabPositionStream(stillAllowed: () =>
            _isRadioSessionCurrent(id) && _positionAcquisition == acquisition);
        if (!replied && current()) _completeGpsRecovery('retry_timeout');
      } finally {
        if (current()) {
          _gpsRestarting = false;
          _updateGpsHealth();
        }
      }
    });
    return _positionOperation;
  }

  bool get canSharePosition => _positionLocal != null && _platform is WifiDirectLabLocationBridge;
  bool get sharesPosition => _positionLocal?.sharing ?? false;
  bool get previewsPersonalPosition => _personalPositionPreview && !sharesPosition;
  bool get keepsPersonalPositionPreview =>
      previewsPersonalPosition && _passivePositionExpiry == null;
  ({LedgerPoint point, int ageMs})? get sharedPosition {
    final local = _positionLocal;
    final latest = local?.latest;
    if (_positionPublication?.hasFix != true || local == null || latest == null) return null;
    return (point: latest, ageMs: local.nowMs() - latest.timeOffsetMs);
  }
  List<LedgerPoint> get personalPositionTrack => _positionLocal?.trackPoints ?? const [];
  List<LedgerPoint> peerPositionTrack(int number) {
    final host = _groupHost;
    if (host == null) {
      return number == 0 && hasTrustedPeer
          ? _positionSync?.positionTrackPoints ?? const []
          : const [];
    }
    for (final peer in host._peers.values) {
      if (peer.number == number && peer.controller.hasTrustedPeer) {
        return peer.controller._positionSync?.positionTrackPoints ?? const [];
      }
    }
    return const [];
  }
  int get positionHistoryCount => _positionLocal?.count ?? 0;
  bool get positionHistoryFull => _positionLocal?.historyFull ?? false;
  int get remoteHistoryCount {
    final host = _groupHost;
    if (host == null) return _positionSync?.stats.recovered ?? 0;
    return host._peers.values.fold(0, (total, peer) =>
        total + (peer.controller._positionSync?.stats.recovered ?? 0));
  }
  String? positionShareError;
  String? positionPreviewError;
  bool positionShareBusy = false;
  List<WifiDirectGroupPosition> get groupPositions {
    final host = _groupHost;
    if (host == null) return [if (hasTrustedPeer) _positionFor(0)];
    return [
      for (final peer in host._peers.values)
        if (peer.controller.hasTrustedPeer) peer.controller._positionFor(peer.number),
    ];
  }

  WifiDirectGroupPosition _positionFor(int number) {
    final point = _positionSync?.livePoint;
    return (
      number: number, name: _remoteGroupName, connected: isSocketOpen,
      lat: point == null ? null : point.latE7 / 10000000,
      lon: point == null ? null : point.lonE7 / 10000000,
      accuracy: point == null ? null : point.accuracyDm / 10,
      ageMs: _positionSync?.liveAgeMs,
      historyCount: _positionSync?.stats.recovered ?? 0,
    );
  }

  void recordPositionMapOpened() {
    if (!canSharePosition || _positionMapOpened) return;
    _positionMapOpened = true;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(_startPosition(share: false, passive: true));
    }
    _recordPositionTiming(_PositionStage.mapOpened);
  }

  void recordPositionMarker(int? peerNumber, {required bool visible, required bool grouped}) {
    if (!canSharePosition || _positionTimingCount >= 64 ||
        (peerNumber == null && sharedPosition == null)) {
      return;
    }
    final target = peerNumber ?? -1;
    if (_positionMarkerMilestones.add((target, _PositionStage.markerSubmitted))) {
      _recordPositionTiming(_PositionStage.markerSubmitted, self: peerNumber == null, participant: peerNumber);
    }
    if (visible && _positionMarkerMilestones.add((target, _PositionStage.markerVisible))) {
      _recordPositionTiming(_PositionStage.markerVisible, self: peerNumber == null,
          participant: peerNumber, grouped: grouped);
    }
  }

  void _recordPositionTiming(
    _PositionStage stage, {
    _PositionDrop? reason,
    LocationProviderIssue? providerIssue,
    String? statusReason,
    Duration? sampleAge,
    double? accuracyM,
    int? samples,
    bool? self,
    int? participant,
    bool? grouped,
    bool? hasLive,
    int? liveAgeMs,
    bool notify = false,
  }) {
    _record(WifiDirectLabEventKind.positionTiming, notify: notify, data: {
      'stage': stage.wireName,
      if (reason != null) 'reason': reason.wireName,
      if (providerIssue != null) 'reason': providerIssue.name,
      if (statusReason != null) 'reason': statusReason,
      if (sampleAge != null) 'sample_age_ms': sampleAge.inMilliseconds.clamp(-60000, 60000),
      if (accuracyM != null && accuracyM.isFinite && accuracyM > 0)
        'accuracy_bucket': accuracyM <= 15 ? 'up_to_15' : accuracyM <= 35 ? 'up_to_35' :
            accuracyM <= 120 ? 'up_to_120' : 'over_120',
      if (samples != null) 'samples': samples,
      if (self != null) 'target': self ? 'self' : 'peer',
      if (participant != null) 'participant': participant,
      if (grouped != null) 'grouped': grouped,
      if (hasLive != null) 'has_live': hasLive,
      if (liveAgeMs != null) 'live_age_ms': liveAgeMs,
    });
  }

  Future<void> setPositionSharing(bool enabled) {
    if (enabled) return _startPosition(share: true);
    final local = _positionLocal;
    if (local != null && _personalPositionPreview && _positionSubscription != null) {
      // Revoke synchronously, including any encrypted write still in flight.
      ++local.consentEpoch;
      local.sharing = false;
      local.markDiscontinuity();
      _positionPublication = null;
      positionShareBusy = false;
      _gpsRecovering = _gpsRestarting = _gpsAwaitingSample = false;
      _gpsRecoveryResult = null;
      _updateGpsHealth();
      positionShareError = null;
      _notify();
      return _positionOperation;
    }
    return _haltPositionSharing();
  }

  Future<void> setPersonalPositionPreview(bool enabled) {
    _resumePreviewAfterSettings = false;
    _passivePositionExpiry?.cancel();
    _passivePositionExpiry = null;
    return enabled ? _startPosition(share: false) : _suspendPersonalPreview();
  }

  Future<void> _suspendPersonalPreview() {
    _passivePositionExpiry?.cancel();
    _passivePositionExpiry = null;
    if (!_personalPositionPreview) return Future.value();
    if (!sharesPosition) return _haltPositionSharing();
    // A subsequently disabled share may retain GPS only on the visible map.
    _personalPositionPreview = false;
    return Future.value();
  }

  static Future<bool> waitForPermissionForeground() async {
    final binding = WidgetsBinding.instance;
    if (binding.lifecycleState == AppLifecycleState.resumed) return true;
    if (binding.lifecycleState != AppLifecycleState.inactive) return false;
    // Some permission dialogs return their result before Android resumes us.
    final resumed = Completer<bool>();
    final listener = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.inactive && !resumed.isCompleted) {
          resumed.complete(state == AppLifecycleState.resumed);
        }
      },
    );
    try {
      return await resumed.future.timeout(const Duration(seconds: 2), onTimeout: () => false);
    } finally {
      listener.dispose();
    }
  }

  Future<void> _startPosition({required bool share, bool passive = false}) {
    final local = _positionLocal;
    final id = _radioSessionId;
    final bridge = _platform;
    if (local == null || id == null || bridge is! WifiDirectLabLocationBridge ||
        positionShareBusy || _gpsRestarting || sharesPosition || (!share && _personalPositionPreview)) {
      return Future.value();
    }
    final reuse = _positionSubscription != null;
    final epoch = ++local.consentEpoch;
    bool current() => _isRadioSessionCurrent(id) && identical(local, _positionLocal) &&
        local.consentEpoch == epoch;
    positionShareBusy = true;
    _gpsRecovering = _gpsAwaitingSample = false;
    _gpsRecoveryResult = null;
    _gpsPermissionDenied = false;
    if (!share) _personalPositionPreview = true;
    if (passive) {
      _passivePositionExpiry = Timer(LocationFusionService.foregroundWarmupLimit,
          () {
        final last = _gpsAcquiringMs;
        // A responding provider still acquiring at the original 30 s
        // deadline may finish within the existing reacquisition horizon.
        if (last != null && _localPosition == null &&
            _elapsedMs() - last < LabPositionHistory.maxAgeMs) {
          _passivePositionExpiry = Timer(
            PedestrianPositionEstimator.reacquireAfter -
                LocationFusionService.foregroundWarmupLimit,
            () => unawaited(_suspendPersonalPreview()),
          );
        } else {
          unawaited(_suspendPersonalPreview());
        }
      });
    }
    positionShareError = null;
    positionPreviewError = null;
    if (share) _recordPositionTiming(_PositionStage.shareRequested);
    _positionOperation = _positionOperation.then((_) async {
      final error = share
          ? 'Consenti Posizione precisa e riprova con l’app aperta.'
          : 'Consenti Posizione e riprova dalla mappa.';
      void denied(String message) {
        if (share) {
          positionShareError = message;
        } else {
          _personalPositionPreview = false;
          positionPreviewError = message;
        }
      }

      try {
        if (!current()) return;
        final permission = reuse || passive
            ? await ph.Permission.locationWhenInUse.status
            : await ph.Permission.locationWhenInUse.request();
        if (!current()) return;
        if (!permission.isGranted || !await waitForPermissionForeground()) {
          if (current()) {
            _gpsPermissionDenied = !permission.isGranted && !passive;
            _updateGpsHealth();
            if (passive) {
              _personalPositionPreview = false;
            } else {
              denied(error);
            }
          }
          return;
        }
        if (!current()) return;
        if (share) {
          final promoted = await (bridge as WifiDirectLabLocationBridge).enableLabLocation(id);
          if (!current()) return;
          if (!promoted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
            denied(error);
            return;
          }
          // Retain provider and local estimate. Only fresh observations owned by
          // this grant can enter its estimator, including delayed callbacks.
          final publication = _positionPublication = _LabPositionPublication(_nowUtc());
          local.markDiscontinuity();
          local.sharing = true;
          if (_passivePositionExpiry != null) {
            _passivePositionExpiry!.cancel();
            _passivePositionExpiry = null;
            _personalPositionPreview = false;
          }
          if (reuse) {
            await _location.onActivityResumed();
            if (current() && !publication.providerReported && _location.hasActivePositionStream) {
              publication.providerReported = true;
              _recordPositionTiming(_PositionStage.providerReused);
            }
          }
        }
        if (!reuse) await _startPositionProvider(local, id);
      } catch (_) {
        if (current()) {
          if (!reuse) {
            local.sharing = false;
            _positionPublication = null;
            ++_positionAcquisition;
            final subscription = _positionSubscription;
            _positionSubscription = null;
            _gpsWatch?.cancel();
            _gpsWatch = null;
            _updateGpsHealth();
            _localPosition = null;
            _positionServiceAvailable = null;
            try {
              await subscription?.cancel();
            } finally {
              await _location.disposeService();
            }
          }
          if (current()) denied('Acquisizione GPS LAB non disponibile.');
        }
      } finally {
        if (current()) {
          positionShareBusy = false;
          _notify();
        }
      }
    });
    _notify();
    return _positionOperation;
  }

  Future<void> _startPositionProvider(LabPositionHistory local, String id) {
    final location = _location;
    final acquisition = ++_positionAcquisition;
    final providerStartedAt = _nowUtc();
    bool current() => _isRadioSessionCurrent(id) && identical(local, _positionLocal) &&
        _positionAcquisition == acquisition;
    DateTime? lastDisplayed;

    _positionSubscription = location.stream.listen((fix) {
      if (!current()) return;
      final available = fix.hasPermission && fix.serviceEnabled;
      var changed = _positionServiceAvailable != available;
      _positionServiceAvailable = available;
      _gpsPermissionDenied = !fix.hasPermission;
      if (changed && !available) _interruptPositionPublication(local);
      final measured = fix.measurementAt;
      if (available && measured != null && fix.lat != null && fix.lon != null &&
          fix.accuracyM != null && (lastDisplayed == null || measured.isAfter(lastDisplayed!))) {
        final age = _nowUtc().difference(measured);
        if (age >= -PedestrianPositionEstimator.maxFutureSkew &&
            age <= PedestrianPositionEstimator.maxAge) {
          lastDisplayed = measured;
          _localPosition = (fix: fix, observedMs: _elapsedMs(), ageMs: max(0, age.inMilliseconds));
          changed = true;
        }
      }
      _updateGpsHealth();
      if (changed) _notify();
    });
    _gpsWatch?.cancel();
    _gpsWatch = Timer.periodic(const Duration(seconds: 2), (_) => _updateGpsHealth());
    return location.startPreview(
      privateLab: true,
      onLabProviderStarted: () {
        if (!current()) return;
        if (_gpsRecovering) {
          _gpsAwaitingSample = true;
          _interruptPositionPublication(local);
        }
        _gpsStartedMs = _elapsedMs();
        _gpsCallbackMs = _gpsAcquiringMs = null;
        final publication = _positionPublication;
        if (publication == null || publication.providerReported) return;
        publication.providerReported = true;
        _recordPositionTiming(_PositionStage.providerStarted);
      },
      onLabProviderIssue: (issue) {
        if (!current()) return;
        final publication = _positionPublication;
        if (issue != null) {
          if (publication == null) {
            _recordPositionTiming(_PositionStage.providerIssue, providerIssue: issue);
          } else {
            _interruptPositionPublication(local);
            if (publication.reportedIssues.add(issue)) {
              _recordPositionTiming(_PositionStage.providerIssue, providerIssue: issue);
            }
          }
        }
        _updateGpsHealth();
        _notify();
      },
      onLabSample: (sample) {
        if (!current()) return;
        final firstCallback = _gpsCallbackMs == null;
        _gpsCallbackMs = _elapsedMs();
        if (_passivePositionExpiry != null && sample.preview.decision == 'acquiring') {
          _gpsAcquiringMs = _gpsCallbackMs;
        }
        if (_gpsAwaitingSample) _completeGpsRecovery('retry_callback');
        final publication = _positionPublication;
        if (firstCallback || publication != null && !publication.callbackReported) {
          publication?.callbackReported = true;
          _recordPositionTiming(_PositionStage.firstCallback, sampleAge: sample.age);
        }
        if (publication != null && local.sharing) {
          _acceptSharedObservation(local, publication, sample);
        } else if (_passivePositionExpiry == null) {
          _observeDiagnosticGps(sample, sample.preview,
              mode: 'preview', inputsAfter: providerStartedAt);
        }
      },
    );
  }

  void _interruptPositionPublication(LabPositionHistory local) {
    if (_positionPublication case final publication?) {
      publication.estimator = PedestrianPositionEstimator();
      local.markDiscontinuity();
    }
  }

  void _acceptSharedObservation(
    LabPositionHistory local,
    _LabPositionPublication publication,
    LabGpsSample sample,
  ) {
    final observation = sample.observation;
    // Include the accepted source-clock skew in the consent boundary so that
    // a delayed pre-consent fix dated slightly ahead cannot seed this filter.
    if (!observation.at.isAfter(publication.sourceCutoff)) {
      if (publication.reportedDrops.add(_PositionDrop.sourceCutoff)) {
        _recordPositionTiming(_PositionStage.fixDropped, reason: _PositionDrop.sourceCutoff);
      }
      _observeDiagnosticGps(sample, null, mode: 'shared', inputsAfter: publication.sourceCutoff, publication: 'source_cutoff');
      return;
    }
    final now = _nowUtc();
    final age = now.difference(observation.at);
    if (++publication.samples == 1) {
      _recordPositionTiming(_PositionStage.firstSample, sampleAge: age, accuracyM: observation.accuracyM);
    }
    final estimate = publication.estimator.add(
      observation, receivedAt: now, moving: sample.moving, motionReliable: sample.motionReliable,
    );
    void recordDrop(_PositionDrop reason) {
      if (publication.reportedDrops.add(reason)) {
        _recordPositionTiming(_PositionStage.fixDropped, reason: reason, sampleAge: age);
      }
    }

    final drop = switch (estimate.decision) {
      'invalid_fix' => _PositionDrop.invalidFix,
      'stale_or_future_fix' => age.isNegative ? _PositionDrop.futureSkew : _PositionDrop.stale,
      'out_of_order_fix' => _PositionDrop.outOfOrder,
      'poor_accuracy' => _PositionDrop.poorAccuracy,
      'rejected_jump' || 'stationary_outlier' => _PositionDrop.motionFilter,
      _ => null,
    };
    if (drop != null) {
      _observeDiagnosticGps(sample, estimate, mode: 'shared', inputsAfter: publication.sourceCutoff, publication: drop.wireName);
      recordDrop(drop);
      return;
    }
    if (estimate.decision == 'reacquired') local.markDiscontinuity();
    final ageMs = max(0, age.inMilliseconds);
    if (estimate.supportedAt != observation.at || estimate.lat == null ||
        estimate.lon == null || estimate.accuracyM == null || !local.isSampleDue(ageMs)) {
      _observeDiagnosticGps(sample, estimate, mode: 'shared', inputsAfter: publication.sourceCutoff, publication: 'not_due_or_unsupported');
      return;
    }
    final archive = estimate.addToTrack ||
        estimate.decision == 'acquired' || estimate.decision == 'reacquired';
    if (!local.add(archive: archive, latitude: estimate.lat!, longitude: estimate.lon!,
        accuracyM: estimate.accuracyM!, ageMs: ageMs)) {
      _observeDiagnosticGps(sample, estimate, mode: 'shared', inputsAfter: publication.sourceCutoff, publication: 'history_rejected');
      recordDrop(_PositionDrop.historyRejected);
      return;
    }
    if (diagnostics?.collecting == true) {
      final latestId = local.latestArchivedId;
      _observeDiagnosticGps(sample, estimate, mode: 'shared', inputsAfter: publication.sourceCutoff,
          publication: !archive ? 'live_only' : latestId == null ? 'archive_full' : 'stored',
          pointId: latestId);
    }
    if (!publication.hasFix) {
      publication.hasFix = true;
      _recordPositionTiming(_PositionStage.firstValidFix, sampleAge: age,
          accuracyM: estimate.accuracyM, samples: publication.samples);
    }
    _notify();
  }

  void _observeDiagnosticGps(
    LabGpsSample sample,
    PositionEstimate? estimate, {
    required String mode,
    required DateTime inputsAfter,
    String? publication,
    int? pointId,
  }) {
    final sink = diagnostics;
    if (sink == null || !sink.collecting) return;
    final observation = sample.observation;
    // Keep fixes queued before opt-in and estimates derived from earlier inputs
    // out of a new tester's export. Allow a full estimator window to turn over.
    final rawAllowed = sink.coversPositionAt(observation.at.subtract(
        PedestrianPositionEstimator.maxFutureSkew));
    final coordinateAt = estimate?.coordinateAt;
    final displayAllowed = rawAllowed && coordinateAt != null &&
        sink.coversPositionAt(coordinateAt.subtract(PedestrianPositionEstimator.maxFutureSkew)) &&
        (sink.coversPositionAt(inputsAfter) ||
            sink.coversPositionAt(observation.at.subtract(
                PedestrianPositionEstimator.windowAge + PedestrianPositionEstimator.maxFutureSkew)));
    if (!rawAllowed) return;
    if (pointId != null && displayAllowed && pointId <= LabSyntheticHistory.capacity) {
      if (_diagnosticPointGeneration != sink.captureGeneration) {
        _diagnosticPointGeneration = sink.captureGeneration;
        _diagnosticPointIds.clear();
      }
      _diagnosticPointIds.add(pointId);
    }
    sink.record(BetaDiagnosticEvent.gpsSample, {
      'mode': mode,
      'age_ms': sample.age.inMilliseconds,
      'raw_lat': observation.lat,
      'raw_lon': observation.lon,
      'raw_accuracy': observation.accuracyM,
      if (displayAllowed) ...{
        'coordinate_age_ms': _nowUtc().difference(coordinateAt).inMilliseconds,
        'display_lat': estimate?.lat,
        'display_lon': estimate?.lon,
        'display_accuracy': estimate?.accuracyM,
      },
      'decision': estimate?.decision,
      'acquisition_branch': estimate?.acquisitionBranch,
      'moving': sample.moving,
      'motion_reliable': sample.motionReliable,
      'motion_score': sample.motionScore,
      'add_to_track': estimate?.addToTrack,
      'publication': publication,
      if (displayAllowed) 'point_id': pointId,
    });
  }

  bool capturedDiagnosticPoint(int id) =>
      diagnostics?.collecting == true &&
      diagnostics!.captureGeneration == _diagnosticPointGeneration &&
      _diagnosticPointIds.contains(id);

  Future<void> _haltPositionSharing() {
    // Hosted links borrow the archive; only the session controller owns GPS.
    if (_inboundPeerNode != null) return _positionOperation;
    final local = _positionLocal;
    final subscription = _positionSubscription;
    final usedGps = local?.sharing == true || _personalPositionPreview ||
        positionShareBusy || subscription != null;
    final hadError = positionShareError != null || positionPreviewError != null;
    if (local != null) {
      ++local.consentEpoch;
      if (local.sharing) local.markDiscontinuity();
      local.sharing = false;
    }
    ++_positionAcquisition;
    _positionPublication = null;
    positionShareError = null;
    positionPreviewError = null;
    positionShareBusy = false;
    _personalPositionPreview = false;
    _localPosition = null;
    _positionServiceAvailable = null;
    _positionSubscription = null;
    _gpsWatch?.cancel();
    _gpsWatch = null;
    _gpsStartedMs = _gpsCallbackMs = _gpsAcquiringMs = null;
    _gpsPermissionDenied = _gpsRecovering = _gpsRestarting = _gpsAwaitingSample = false;
    _gpsHealth = LabGpsHealth.idle;
    _gpsRecoveryResult = null;
    if (!usedGps) {
      if (hadError) _notify();
      return _positionOperation;
    }
    _positionOperation = _positionOperation.then((_) async {
      try {
        await subscription?.cancel();
      } finally {
        await _location.disposeService();
      }
    });
    _notify();
    return _positionOperation;
  }
  final Duration _groupJoinQueueTimeout;

  StreamSubscription<Map<String, Object?>>? _platformEventSub;
  late String _sessionId;
  late String _localNodeId;

  WifiDirectEnvironmentStatus _environment = const WifiDirectEnvironmentStatus();
  final Map<String, WifiDirectSyntheticPeer> _peers =
      <String, WifiDirectSyntheticPeer>{};
  final List<WifiDirectLabLogEntry> _logs = <WifiDirectLabLogEntry>[];
  final Map<int, WifiDirectSentProbeRecord> _sentProbes =
      <int, WifiDirectSentProbeRecord>{};
  // Maps "$remoteNodeId:$seq" -> nonce for deduplication across link recovery.
  final Map<String, String> _deliveredProbesByRemote = <String, String>{};

  bool _isDiscovering = false;
  bool _isConnecting = false;
  bool _isGroupFormed = false;
  bool _isSocketOpen = false;
  bool _isSendingBatch = false;
  bool _disposed = false;
  static int _nextRadioSession = 0;
  String? _radioSessionId;
  int _radioEpoch = 0;
  int _stopsInProgress = 0;
  bool _discoveryPending = false;
  String? _advertisedName;
  bool _nameSettingPending = false;
  Future<void>? _stopOperation;
  String? _pendingNativeStop;
  bool get stopIncomplete => _pendingNativeStop != null;

  String? _backgroundCode;
  String? _inviteRoom;
  bool _organizer = false;
  WifiDirectGroupOnboarding? _invite;
  void Function()? _startApprovedTransport;
  bool _startingBackground = false;
  String? _trustedNode;
  String? _trustedPeerAlias;
  WifiDirectLabPairing? _pairing;
  Timer? _labTick;
  LabSyntheticHistory? _ledgerLocal;
  LabHistorySync? _ledgerSync;
  Timer? _ledgerTick;
  bool _ledgerWritePending = false;
  bool _ledgerBulkReported = false;
  bool _ledgerFirstSync = true;
  bool _waitingForJoin = false;
  Timer? _proofDeadline;
  Timer? _recovery;
  Timer? _connectDeadline;
  Future<void>? _socketCleanup;
  bool _groupSocketArmed = false;
  int _socketGeneration = 0;
  String _ownerHost = '';
  int _recoveryStep = 0;
  bool _probeTickPending = false;
  bool _waitingForWifi = false;
  bool _peerLeftGroup = false;
  _WifiDirectLabGroupHost? _groupHost;
  String? _inboundPeerNode;
  String? _groupEndMessage;
  (int, int)? _receivedGroupCounts;
  bool _groupStartPending = false;
  int? _pairedAt;
  int? _latestAck;
  int? _lossStarted;
  int _losses = 0;
  int _connectedMs = 0;
  int? _connectedSince;
  int? _backgroundStarted;
  static const _recoveryDelays = [2, 4, 8, 16, 30, 30];
  static const _ackTimeoutMs = 4000;

  bool get isBackgroundLab => _backgroundCode != null || _inviteRoom != null;
  bool get canStartGroup => _platform is WifiDirectGroupBridge && _canStartRadioLab;
  String? get inviteRoom => _inviteRoom;
  bool get isOrganizer => _organizer;
  String? get inviteVerification => _groupHost?.pending?.inviteVerification ?? _invite?.verification;
  bool get inviteLocallyApproved => _groupHost?.pending?.inviteLocallyApproved ?? _invite?.locallyApproved ?? false;
  bool get hasTrustedPeer => _trustedNode != null || (_groupHost?.hasTrustedPeer ?? false);
  bool get peerLeftGroup => _peerLeftGroup;
  String? get groupEndMessage => _groupEndMessage;
  bool get hasWaitingJoin => _groupHost?.hasWaitingJoin ?? false;
  bool get managesGroup => _groupHost != null;
  int? get groupListeningPort => _groupHost?.listener.port;
  List<WifiDirectLabMember> get groupMembers => _groupHost?.members ?? const [];
  (int, int)? get groupCounts => _groupHost?.counts ?? _receivedGroupCounts;
  Future<void> removeGroupMember(int number) async => _groupHost?.remove(number);
  Future<bool> sendGroupProbe(int number) async => await _groupHost?.sendProbe(number) ?? false;
  int? get ledgerLocalCount => _ledgerLocal?.count;
  List<(int?, LabHistoryStats)> get ledgerLinkStats {
    final group = _groupHost;
    if (group != null) return group.historyStats;
    final stats = _ledgerSync?.stats;
    return [if (stats != null) (null, stats)];
  }

  int addSyntheticObservations([int count = 120]) {
    final local = _ledgerLocal;
    if (local == null) return 0;
    final before = local.count;
    final added = local.generate(count.clamp(0, LabSyntheticHistory.capacity));
    if (before < LabSyntheticHistory.capacity &&
        local.count == LabSyntheticHistory.capacity) {
      _record(WifiDirectLabEventKind.ledgerSync, data: {
        'state': 'archive_saturated',
        'local_generated': local.count,
      });
    } else if (added > 0) {
      _notify();
    }
    return added;
  }

  bool get _modernGroup => _inviteRoom != null && _platform is WifiDirectGroupOwnerBridge;
  List<WifiDirectSyntheticPeer> get groupCandidates => [
    if (!_organizer && _inviteRoom != null)
      for (final peer in peers)
        if (peer.groupHint == _inviteRoom && peer.status == 'available') peer,
  ];

  Future<bool> startGroup({required bool organizer, required String room}) async {
    if (!canStartGroup || !WifiDirectGroupOnboarding.validRoom(room)) return false;
    final started = await _startBackground(room: room, organizer: organizer);
    if (started && organizer && _modernGroup) {
      _groupHost = _WifiDirectLabGroupHost(this);
      await _createOwnedGroup();
    } else if (started) {
      await requestDiscovery();
    }
    return started;
  }

  void approveGroupPeer() {
    if (_groupHost case final group?) {
      group.pending?.approveGroupPeer();
      return;
    }
    final frame = _invite?.approve();
    if (frame == null) return;
    _sendProof(frame, _socketGeneration);
    _startApprovedTransport?.call();
    _notify();
  }
  bool get _canStartRadioLab =>
      _platform is WifiDirectBackgroundBridge && _radioSessionId == null && !radioOperationPending;
  bool get canStartBackgroundLab => _canStartRadioLab && _activeSyntheticExperiment == null;
  String get backgroundStatus {
    if (!isBackgroundLab) return 'Solo in primo piano';
    if (_waitingForWifi) return 'Scollegato · in attesa del Wi-Fi';
    if (_groupHost != null) {
      if (!_isGroupFormed) return 'Preparazione del gruppo Wi-Fi Direct';
      if (groupListeningPort == null) return 'Gruppo Android formato · listener in preparazione';
      final (_, online) = _groupHost!.counts;
      return online == 1
          ? 'Gruppo pronto · in attesa di partecipanti'
          : 'Gruppo attivo anche a schermo spento';
    }
    if (_waitingForJoin) return 'Richiesta in attesa · un altro ingresso è in corso';
    if (isSocketOpen) return 'Peer autorizzato, attivo anche a schermo spento';
    if (_trustedNode == null) return 'In attesa di autorizzare il peer';
    if (_inviteRoom == null && _recoveryStep >= _recoveryDelays.length &&
        _recovery == null && !_isConnecting) {
      return 'Tentativi automatici esauriti';
    }
    return _recoveryStep > _recoveryDelays.length
        ? 'Fuori portata · ricerca periodica'
        : 'Collegamento interrotto, ripresa in corso';
  }

  WifiDirectLabQuality get quality {
    final now = _elapsedMs();
    final connectedSince = _connectedSince;
    final from = max(now - 60000, connectedSince ?? 0);
    final recent = _sentProbes.values.where((probe) =>
        probe.lastSentElapsedMs >= from).toList(growable: false);
    final rtts = recent.map((probe) => probe.localRttMs).whereType<int>().toList()..sort();
    final timeouts = recent.where((probe) =>
        !probe.ackConfirmed && now - probe.lastSentElapsedMs >= _ackTimeoutMs).length;
    final retries = recent.fold(0, (int count, probe) => count + probe.attempts - 1);
    return WifiDirectLabQuality(
      connected: isSocketOpen,
      confirmed: rtts.length,
      timeouts: timeouts,
      retries: retries,
      medianRttMs: rtts.isEmpty ? null : rtts[(rtts.length - 1) ~/ 2],
      lastAckAgeMs: _latestAck == null || _latestAck! < (connectedSince ?? 0)
          ? null
          : now - _latestAck!,
      connectedMs: _connectedMs + (_connectedSince == null ? 0 : now - _connectedSince!),
      interruptions: _losses,
    );
  }

  Future<bool> startBackgroundLab(String enteredCode) async {
    final code = enteredCode.trim().toLowerCase();
    if (!canStartBackgroundLab) return false;
    if (!WifiDirectLabPairing.isCode(code)) {
      _recordError(stage: 'background_lab', code: 'LAB_CODE_REQUIRED',
          message: 'Inserisci il codice LAB generato di 32 caratteri.');
      return false;
    }
    return _startBackground(code: code);
  }

  Future<bool> _startBackground({String? code, String? room, bool organizer = false}) async {
    final bridge = _platform;
    if (bridge is! WifiDirectBackgroundBridge || !_canStartRadioLab) return false;
    _startingBackground = true;
    final id = _newRadioSession();
    _radioSessionId = id;
    _notify();
    try {
      await refreshEnvironment();
      if (!_isRadioSessionCurrent(id)) return false;
      final blocker = _checkPreflightCodeAndMessage();
      if (blocker != null) {
        _recordError(stage: 'background_lab', code: blocker.$1, message: blocker.$2);
        _radioSessionId = null;
        return false;
      }
      final started = await (bridge as WifiDirectBackgroundBridge).startBackgroundLab(id);
      if (!_isRadioSessionCurrent(id)) return false;
      if (!started) throw StateError('Servizio LAB non disponibile');
      _backgroundCode = code;
      _inviteRoom = room;
      _syntheticRadio = _activeSyntheticExperiment != null;
      _localGroupName = room == null || _syntheticRadio ? null : _configuredGroupName;
      _organizer = organizer;
      _localNodeId = WifiDirectSyntheticFrame.generateSyntheticNodeId(_random);
      if (_modernGroup) {
        if (!_syntheticRadio) {
          diagnostics?.startSession(
            transport: 'wifi_direct', role: organizer ? 'group_owner' : 'client',
          );
          if (organizer) diagnostics?.associateGroup(_localNodeId);
        }
        _ledgerLocal = LabSyntheticHistory(origin: _localNodeId, random: Random.secure());
        if (positionTransportEnabled && !_syntheticRadio) {
          _diagnosticPointIds.clear();
          _positionTimingCount = 0;
          _positionMapOpened = false;
          _positionMarkerMilestones.clear();
          final startedAt = _elapsedMs();
          int nowMs() => _elapsedMs() - startedAt;
          _positionLocal = positionHistoryFactory?.call(_localNodeId, nowMs) ??
              LabPositionHistory(origin: _localNodeId, random: Random.secure(), nowMs: nowMs);
        }
      }
      _backgroundStarted = _elapsedMs();
      _peerLeftGroup = false;
      _groupEndMessage = null;
      _receivedGroupCounts = null;
      _sentProbes.clear();
      _deliveredProbesByRemote.clear();
      _resetQuality();
      _labTick = Timer.periodic(const Duration(seconds: 5), (_) {
        addSyntheticObservations(1);
        unawaited(_sampleBackground());
      });
      _record(WifiDirectLabEventKind.lifecycle, data: {'state': 'background_lab_started'});
      return true;
    } on PlatformException catch (error) {
      if (_isRadioSessionCurrent(id) && error.code == 'P2P_CLEANUP_IN_PROGRESS') {
        _radioSessionId = null;
        _recordError(stage: 'background_lab', code: error.code,
            message: 'Android sta ancora chiudendo la sessione Wi-Fi Direct precedente. Riprova tra poco.');
        return false;
      }
      return await _reportBackgroundStartFailure(id);
    } catch (_) {
      return await _reportBackgroundStartFailure(id);
    } finally {
      if (_isRadioSessionCurrent(id) || _radioSessionId == null) {
        _startingBackground = false;
        _notify();
      }
    }
  }

  Future<bool> _reportBackgroundStartFailure(String id) async {
    if (_isRadioSessionCurrent(id)) {
      await stopAll(reason: 'background_start_failed');
      if (!stopIncomplete) {
        _recordError(stage: 'background_lab', code: 'LAB_START_FAILED',
            message: 'Riapri il LAB in primo piano e verifica il permesso Notifiche.');
      }
    }
    return false;
  }

  String _newRadioSession() =>
      '${DateTime.now().microsecondsSinceEpoch}-${++_nextRadioSession}';

  void _resetQuality() {
    _pairedAt = null;
    _latestAck = null;
    _lossStarted = null;
    _losses = 0;
    _connectedMs = 0;
    _connectedSince = null;
  }

  Future<void> _sampleBackground() async {
    if (_probeTickPending || !isBackgroundLab) return;
    if (_waitingForWifi) {
      final epoch = _radioEpoch;
      _probeTickPending = true;
      try {
        final status = await refreshEnvironment();
        if (_isRadioEpochCurrent(epoch) && _waitingForWifi &&
            status.wifiEnabled && status.p2pStateEnabled) {
          _resumeAfterWifi();
        }
      } finally {
        if (_isRadioEpochCurrent(epoch)) _probeTickPending = false;
      }
      return;
    }
    final now = _elapsedMs();
    if (!managesGroup && !hasTrustedPeer && now - _backgroundStarted! >= 120000) {
      await stopAll(reason: 'pairing_deadline');
      return;
    }
    if (!isSocketOpen) {
      _notify();
      return;
    }
    final lastResponse = max(_pairedAt ?? 0, _latestAck ?? 0);
    if (now - lastResponse >= 20000) {
      await _dropBackgroundSocket('probe_ack_deadline');
      return;
    }
    if (_isSendingBatch) return;
    final epoch = _radioEpoch;
    _probeTickPending = true;
    try {
      await sendSingleProbe(userConsented: true);
      if (!_isRadioEpochCurrent(epoch) || !isBackgroundLab) return;
      final sample = quality;
      _record(WifiDirectLabEventKind.linkQuality, data: sample.toLog());
      final sink = diagnostics;
      if (sink != null && sink.collecting &&
          _elapsedMs() - (_lastDiagnosticLinkWindow ?? -15000) >= 15000) {
        _lastDiagnosticLinkWindow = _elapsedMs();
        _resetDiagnosticRadioIfConsentChanged(sink.captureGeneration);
        for (final (protocol, sync) in [('LP35', _positionSync), ('LH32', _ledgerSync)]) {
          if (sync == null) continue;
          final stats = sync.stats;
          sink.record(BetaDiagnosticEvent.linkWindow, {
            'protocol': protocol,
            'peer_slot': _diagnosticPeerSlot,
            'online': true,
            if (protocol == 'LP35') ...{
              'tx_frames': _diagnosticTx,
              'rx_frames': _diagnosticRx,
              'rx_requests': _diagnosticRequests,
              'open_max_ms': _diagnosticRxSlowest,
              'seal_max_ms': _diagnosticTxSlowest,
              'chunk_max_lines': _diagnosticChunkMax,
              'pending_max': _diagnosticPendingMax,
            },
            'rtt_ms': sample.medianRttMs,
            'available': stats.available,
            'missing': stats.missing,
            'recovered': stats.recovered,
            'duplicates': stats.duplicates,
            'conflicts': stats.conflicts,
            'sync_ms': stats.elapsedMs,
            'local_count': sync.local.count,
            if (protocol == 'LP35' && _positionLocal != null)
              'local_gap_slots': _positionLocal!.gapSlots,
            'phase': stats.phase.name,
          });
        }
        _clearDiagnosticRadioWindow();
      }
    } finally {
      if (_isRadioEpochCurrent(epoch)) _probeTickPending = false;
    }
  }

  void _clearDiagnosticRadioWindow() {
    _diagnosticTx = _diagnosticRx = _diagnosticRequests = 0;
    _diagnosticTxSlowest = _diagnosticRxSlowest = 0;
    _diagnosticChunkMax = _diagnosticPendingMax = 0;
  }

  void _resetDiagnosticRadioIfConsentChanged(String? generation) {
    if (_diagnosticRadioGeneration == generation) return;
    _diagnosticRadioGeneration = generation;
    _clearDiagnosticRadioWindow();
  }

  bool get sharesConvoyName => _advertisedName != null;
  bool get radioOperationPending =>
      _startingBackground || _discoveryPending || _nameSettingPending || _stopsInProgress > 0 || _stopOperation != null || stopIncomplete;

  bool _isRadioEpochCurrent(int epoch) => !_disposed && _radioEpoch == epoch;

  bool _isRadioSessionCurrent(String sessionId) =>
      !_disposed && _radioSessionId == sessionId;
  String? _selectedPeerId;
  String? _lastError;
  WifiDirectGroupRole _groupRole = WifiDirectGroupRole.none;
  int _activePort = TcpWifiDirectSocketTransport.defaultLabPort;
  int _nextSeq = 1;
  int _batchEpoch = 0;

  int _uniqueProbesDelivered = 0;
  int _duplicateProbesSuppressed = 0;
  int _falseAcksRejected = 0;
  int _duplicateAcksIgnored = 0;
  int _invalidFramesRejected = 0;
  int _acksSentCount = 0;

  String get sessionId => _sessionId;
  String get localNodeId => _localNodeId;
  WifiDirectEnvironmentStatus get environment => _environment;
  List<WifiDirectSyntheticPeer> get peers =>
      _peers.values.toList(growable: false);
  List<WifiDirectLabLogEntry> get logs => List.unmodifiable(_logs);
  List<WifiDirectSentProbeRecord> get sentProbes =>
      _sentProbes.values.toList(growable: false);

  bool get isDiscovering => _isDiscovering;
  bool get isConnecting => _isConnecting;
  bool get isGroupFormed => _isGroupFormed;
  bool get isSocketOpen => _isSocketOpen && _socket.isSocketOpen;
  bool get isSendingBatch => _isSendingBatch;
  String? get selectedPeerId => _selectedPeerId;
  String? get lastError => _lastError;
  WifiDirectGroupRole get groupRole => _groupRole;
  int get activePort => _activePort;

  int get probesSentCount => _sentProbes.length;
  int get acksConfirmedCount =>
      _sentProbes.values.where((p) => p.ackConfirmed).length;
  int get unconfirmedProbesCount =>
      _sentProbes.values.where((p) => !p.ackConfirmed).length;
  int get uniqueProbesDelivered => _uniqueProbesDelivered;
  int get duplicateProbesSuppressed => _duplicateProbesSuppressed;
  int get falseAcksRejected => _falseAcksRejected;
  int get duplicateAcksIgnored => _duplicateAcksIgnored;
  int get invalidFramesRejected => _invalidFramesRejected;
  int get acksSentCount => _acksSentCount;

  List<int> get confirmedRttsMs => _sentProbes.values
      .where((p) => p.ackConfirmed && p.localRttMs != null)
      .map((p) => p.localRttMs!)
      .toList(growable: false);

  int? get minRttMs {
    final rtts = confirmedRttsMs;
    if (rtts.isEmpty) return null;
    return rtts.reduce(min);
  }

  int? get maxRttMs {
    final rtts = confirmedRttsMs;
    if (rtts.isEmpty) return null;
    return rtts.reduce(max);
  }

  double? get meanRttMs {
    final rtts = confirmedRttsMs;
    if (rtts.isEmpty) return null;
    final sum = rtts.fold<int>(0, (acc, v) => acc + v);
    return sum / rtts.length;
  }

  String _buildSessionId() {
    final stamp =
        _nowUtc().toIso8601String().replaceAll(RegExp(r'[^0-9TZ]'), '');
    final suffix = List.generate(
      3,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'WFD-$stamp-$suffix';
  }

  Future<WifiDirectEnvironmentStatus> refreshEnvironment() async {
    final epoch = _radioEpoch;
    try {
      final status = await _platform.getEnvironmentStatus();
      if (!_isRadioEpochCurrent(epoch)) return _environment;
      _environment = status;
      _notify();
    } catch (e) {
      if (!_isRadioEpochCurrent(epoch)) return _environment;
      _recordError(
        stage: 'environment_check',
        code: 'ENVIRONMENT_CHECK_FAILED',
        message: e.toString(),
      );
    }
    return _environment;
  }

  Future<WifiDirectEnvironmentStatus> requestPermission() async {
    try {
      _environment = await _platform.requestRequiredPermission();
      if (!_environment.requiredRuntimePermissionGranted) {
        _recordError(
          stage: 'permission_request',
          code: 'PERMISSION_DENIED',
          message:
              'Permesso runtime ${_environment.requiredPermissionName} negato dall’utente.',
        );
      } else {
        _lastError = null;
      }
      _notify();
    } catch (e) {
      _recordError(
        stage: 'permission_request',
        code: 'PERMISSION_REQUEST_ERROR',
        message: e.toString(),
      );
    }
    return _environment;
  }

  Future<void> openWifiSettings() => _platform.openWifiSettings();
  Future<void> openBluetoothSettings() => _platform.openBluetoothSettings();
  Future<void> openLocationSettings({bool resumePersonalPreview = false}) async {
    _resumePreviewAfterSettings = resumePersonalPreview && previewsPersonalPosition;
    try {
      await _platform.openLocationSettings();
    } catch (_) {
      _resumePreviewAfterSettings = false;
      rethrow;
    }
  }
  Future<void> openAppSettings() => _platform.openAppSettings();

  Future<void> setShareConvoyName(bool enabled) async {
    if (_activeSyntheticExperiment != null) return;
    if (_disposed || radioOperationPending || _isConnecting) return;
    final epoch = _radioEpoch;
    _nameSettingPending = true;
    _notify();
    try {
      final name = enabled
          ? WifiDirectSyntheticPeer.cleanDeclaredName(
              (await SharedPreferences.getInstance()).getString('my_name'))
          : null;
      if (!_isRadioEpochCurrent(epoch)) return;
      if (enabled && name == null) {
        _recordError(
          stage: 'name_advertisement',
          code: 'NO_SHAREABLE_CONVOY_NAME',
          message: 'Imposta un nome Convoy con lettere, numeri, spazi, trattini o apostrofi.',
        );
        return;
      }
      _advertisedName = name;
      final sessionId = _radioSessionId;
      if (sessionId != null) {
        await _platform.advertiseConvoyName(
          sessionId: sessionId,
          declaredName: name,
        );
      }
    } catch (_) {
      if (!_isRadioEpochCurrent(epoch)) return;
      _advertisedName = null;
      _recordError(
        stage: 'name_advertisement',
        code: 'NAME_ADVERTISEMENT_UNAVAILABLE',
        message: 'Annuncio del nome non disponibile.',
      );
    } finally {
      if (_isRadioEpochCurrent(epoch)) {
        _nameSettingPending = false;
        _notify();
      }
    }
  }

  /// Step 1: Request Wi-Fi Direct peer discovery.
  ///
  /// Fails closed (with an explicit `error` event and zero BLE fallback) if
  /// Bluetooth is enabled, Wi-Fi is off, Wi-Fi Direct is unsupported, or the
  /// required permission is missing.
  Future<bool> requestDiscovery() async {
    if (_disposed || radioOperationPending || _waitingForWifi) return false;
    if (_activeSyntheticExperiment != null && _inviteRoom == null) return false;
    if (_isConnecting || _isGroupFormed) {
      _recordError(
        stage: 'discover_preflight',
        code: 'P2P_CONNECTION_ACTIVE',
        message: 'Connessione Wi-Fi Direct in corso: attendere oppure usare Stop prima di cercare altri peer.',
      );
      return false;
    }
    final epoch = _radioEpoch;
    _discoveryPending = true;
    _notify();
    try {
      return await _discoverInEpoch(epoch);
    } finally {
      if (_isRadioEpochCurrent(epoch)) {
        _discoveryPending = false;
        _notify();
      }
    }
  }

  Future<bool> _discoverInEpoch(int epoch) async {
    await refreshEnvironment();
    if (!_isRadioEpochCurrent(epoch)) return false;
    _record(
      WifiDirectLabEventKind.discoverRequested,
      layer: WifiDirectEvidenceLayer.system,
      data: <String, Object?>{
        'bluetooth_off': _environment.isBluetoothOffClean,
        'wifi_enabled': _environment.wifiEnabled,
        'internet_absent': _environment.isOfflineClean,
        'permission_granted': _environment.requiredRuntimePermissionGranted,
        'location_enabled': _environment.locationServiceEnabled,
      },
    );

    final preflightFailure = _checkPreflightCodeAndMessage();
    if (preflightFailure != null) {
      _isDiscovering = false;
      _recordError(
        stage: 'discover_preflight',
        code: preflightFailure.$1,
        message: preflightFailure.$2,
      );
      return false;
    }

    if (!_isRadioEpochCurrent(epoch)) return false;
    final sessionId = _radioSessionId ??= _newRadioSession();
    try {
      final bridge = _platform;
      if (_inviteRoom != null && bridge is WifiDirectGroupBridge) {
        await (bridge as WifiDirectGroupBridge).discoverGroupPeers(
          sessionId: sessionId, declaredName: _advertisedName,
          hostCode: _organizer && _trustedNode == null ? _inviteRoom : null,
        );
      } else {
        await bridge.discoverPeers(sessionId: sessionId, declaredName: _advertisedName);
      }
      if (!_isRadioEpochCurrent(epoch) || !_isRadioSessionCurrent(sessionId)) return false;
      _isDiscovering = true;
      _lastError = null;
      _notify();
      return true;
    } catch (e) {
      if (!_isRadioEpochCurrent(epoch) || !_isRadioSessionCurrent(sessionId)) return false;
      _isDiscovering = false;
      _recordError(
        stage: 'discover_peers',
        code: 'DISCOVER_PEERS_FAILED',
        message: e.toString(),
      );
      return false;
    }
  }

  /// Reports an explicit `no_peers` error when a discovery window completes
  /// with zero peers observed.
  void reportNoPeersObserved() {
    if (_peers.isNotEmpty) return;
    _recordError(
      stage: 'discover_peers',
      code: 'NO_PEERS_FOUND',
      message:
          'Nessun peer Wi-Fi Direct rilevato. Verificare che anche l’altro telefono sia in scoperta con Wi-Fi attivo.',
    );
  }

  /// Step 2: Request P2P connection to an explicitly selected synthetic peer.
  ///
  /// Never auto-connects to unknown devices; [userConsented] must be `true`.
  Future<bool> requestConnect({
    required String peerId,
    required bool userConsented,
    bool automatic = false,
  }) async {
    if (_disposed || radioOperationPending || _waitingForWifi) return false;
    if (!userConsented) {
      _recordError(
        stage: 'connect_preflight',
        code: 'CONSENT_REQUIRED',
        message:
            'Consenso locale richiesto per avviare la connessione al peer $peerId.',
      );
      return false;
    }
    if (!WifiDirectSyntheticPeer.validSyntheticPeerId.hasMatch(peerId)) {
      _recordError(
        stage: 'connect_preflight',
        code: 'INVALID_SYNTHETIC_PEER_ID',
        message: 'ID peer non sintetico o non valido: $peerId',
      );
      return false;
    }
    if (!_peers.containsKey(peerId)) {
      _recordError(
        stage: 'connect_preflight',
        code: 'PEER_NOT_FOUND',
        message: 'Peer $peerId non presente nell’elenco scoperto.',
      );
      return false;
    }

    if (_inviteRoom != null && _trustedNode == null &&
        !groupCandidates.any((peer) => peer.peerId == peerId)) {
      return false;
    }
    if (isBackgroundLab && _trustedNode != null && peerId != _trustedPeerAlias) {
      return false;
    }
    final sessionId = _radioSessionId;
    if (sessionId == null) return false;
    final epoch = _radioEpoch;
    await refreshEnvironment();
    if (!_isRadioEpochCurrent(epoch) || !_isRadioSessionCurrent(sessionId) ||
        radioOperationPending || !_peers.containsKey(peerId)) {
      return false;
    }
    final preflightFailure = _checkPreflightCodeAndMessage();
    if (preflightFailure != null) {
      _recordError(
        stage: 'connect_preflight',
        code: preflightFailure.$1,
        message: preflightFailure.$2,
      );
      return false;
    }

    // The environment check is asynchronous: recheck here to prevent two
    // taps from starting concurrent P2P negotiations with the same radio.
    if (_isConnecting || _isGroupFormed) {
      _recordError(
        stage: 'connect_preflight',
        code: 'P2P_CONNECTION_ACTIVE',
        message: 'Una richiesta Wi-Fi Direct è già in corso. Attendere oppure usare Stop prima di riprovare.',
      );
      return false;
    }
    _selectedPeerId = peerId;
    _isConnecting = true;
    _record(
      WifiDirectLabEventKind.connectRequested,
      layer: WifiDirectEvidenceLayer.system,
      data: <String, Object?>{
        'peer_id': peerId,
        'user_consented': true,
        'automatic': automatic,
      },
    );

    if (!_isRadioSessionCurrent(sessionId)) return false;
    try {
      await _platform.connectPeer(
        sessionId: sessionId,
        peerId: peerId,
        userConsented: true,
      );
      if (!_isRadioEpochCurrent(epoch) || !_isRadioSessionCurrent(sessionId)) return false;
      _lastError = null;
      if (isBackgroundLab && _isConnecting) {
        _connectDeadline?.cancel();
        _connectDeadline = Timer(const Duration(seconds: 30), () {
          if (_isRadioSessionCurrent(sessionId) && _isConnecting) {
            unawaited(stopAll(reason: 'android_negotiation_deadline'));
          }
        });
      }
      _notify();
      return true;
    } catch (e) {
      if (!_isRadioEpochCurrent(epoch) || !_isRadioSessionCurrent(sessionId)) return false;
      _isConnecting = false;
      _recordError(
        stage: 'connect_peer',
        code: 'CONNECT_PEER_FAILED',
        message: e.toString(),
      );
      return false;
    }
  }

  /// Step 3: Send a single synthetic probe over the open Wi-Fi Direct socket.
  Future<bool> sendSingleProbe({
    required bool userConsented,
    String syntheticState = WifiDirectSyntheticFrame.defaultSyntheticState,
  }) async {
    if (!userConsented) {
      _recordError(
        stage: 'send_probe',
        code: 'CONSENT_REQUIRED',
        message: 'Consenso locale richiesto prima di inviare probe sintetici.',
      );
      return false;
    }
    if (!isSocketOpen) {
      _recordError(
        stage: 'send_probe',
        code: 'SOCKET_NOT_OPEN',
        message:
            'Impossibile inviare probe: socket TCP Wi-Fi Direct non aperto.',
      );
      return false;
    }
    if (_environment.bluetoothEnabled) {
      _recordError(
        stage: 'send_probe',
        code: 'BLUETOOTH_MUST_BE_OFF',
        message:
            'Bluetooth attivo: spegnere il Bluetooth prima di inviare probe Wi-Fi Direct.',
      );
      return false;
    }

    final seq = _nextSeq++;
    final nonce = WifiDirectSyntheticFrame.generateNonce(_random);
    final nowElapsed = _elapsedMs();
    final frame = WifiDirectSyntheticFrame.probe(
      senderNodeId: _localNodeId,
      seq: seq,
      nonce: nonce,
      sentElapsedMs: nowElapsed,
      syntheticState: syntheticState,
    );

    final record = WifiDirectSentProbeRecord(
      seq: seq,
      nonce: nonce,
      syntheticState: syntheticState,
      firstSentElapsedMs: nowElapsed,
      lastSentElapsedMs: nowElapsed,
    );
    _sentProbes[seq] = record;

    try {
      await _sendFrame(frame);
      _record(
        WifiDirectLabEventKind.probeSent,
        layer: WifiDirectEvidenceLayer.application,
        data: <String, Object?>{
          'seq': seq,
          'nonce': nonce,
          'synthetic_state': syntheticState,
          'attempt': 1,
          'retransmit': false,
        },
      );
      return true;
    } catch (e) {
      _sentProbes.remove(seq);
      _recordError(
        stage: 'send_probe',
        code: 'SOCKET_SEND_FAILED',
        message: 'Errore invio probe seq=$seq: $e',
        layer: WifiDirectEvidenceLayer.transport,
      );
      return false;
    }
  }

  /// Step 3b: Send the standard 20-probe synthetic batch over the open socket.
  Future<int> sendProbeBatch({
    required bool userConsented,
    int count = defaultProbeBatchSize,
    Duration interval = const Duration(milliseconds: 40),
  }) async {
    if (!userConsented) {
      _recordError(
        stage: 'send_probe_batch',
        code: 'CONSENT_REQUIRED',
        message:
            'Consenso locale richiesto per avviare la sequenza di $count probe sintetici.',
      );
      return 0;
    }
    if (count < 1 || count > 200) {
      throw ArgumentError.value(count, 'count', 'Must be between 1 and 200');
    }
    if (!isSocketOpen) {
      _recordError(
        stage: 'send_probe_batch',
        code: 'SOCKET_NOT_OPEN',
        message:
            'Impossibile avviare i $count probe: socket TCP Wi-Fi Direct non aperto.',
      );
      return 0;
    }

    final myEpoch = ++_batchEpoch;
    _isSendingBatch = true;
    _notify();
    var sentInBatch = 0;

    try {
      for (var i = 0; i < count; i++) {
        if (myEpoch != _batchEpoch || !isSocketOpen || _disposed) {
          break;
        }
        final ok = await sendSingleProbe(userConsented: true);
        if (!ok) {
          break;
        }
        sentInBatch++;
        if (i + 1 < count && interval > Duration.zero) {
          await Future<void>.delayed(interval);
        }
      }
    } finally {
      if (myEpoch == _batchEpoch) {
        _isSendingBatch = false;
        _notify();
      }
    }
    return sentInBatch;
  }

  /// Step 4: After link loss and reconnection, retransmit unconfirmed probes
  /// with their original `(seq, nonce)` (so the receiver deduplicates already
  /// delivered probes while re-ACKing lost confirmations) and complete any
  /// remaining probes up to [targetTotalProbes].
  Future<int> resumeAfterReconnect({
    required bool userConsented,
    int targetTotalProbes = defaultProbeBatchSize,
    int? maxRetransmissions,
    Duration interval = const Duration(milliseconds: 40),
  }) async {
    if (!userConsented) {
      _recordError(
        stage: 'resume_probes',
        code: 'CONSENT_REQUIRED',
        message: 'Consenso locale richiesto per riprendere i probe dopo la riconnessione.',
      );
      return 0;
    }
    if (!isSocketOpen) {
      _recordError(
        stage: 'resume_probes',
        code: 'SOCKET_NOT_OPEN',
        message: 'Socket TCP non aperto: attendere socket_open prima della ripresa.',
      );
      return 0;
    }

    final myEpoch = ++_batchEpoch;
    _isSendingBatch = true;
    _notify();
    var transmitted = 0;

    try {
      final unacked = _sentProbes.values
          .where((p) => !p.ackConfirmed)
          .toList(growable: false)
        ..sort((a, b) => a.seq.compareTo(b.seq));

      final toRetry = maxRetransmissions == null
          ? unacked
          : unacked.reversed.where((record) => record.attempts < 3).take(maxRetransmissions);
      for (final record in toRetry) {
        if (myEpoch != _batchEpoch || !isSocketOpen || _disposed) break;
        final nowElapsed = _elapsedMs();
        record.lastSentElapsedMs = nowElapsed;
        record.attempts += 1;
        final frame = WifiDirectSyntheticFrame.probe(
          senderNodeId: _localNodeId,
          seq: record.seq,
          nonce: record.nonce,
          sentElapsedMs: nowElapsed,
          syntheticState: record.syntheticState,
        );
        try {
          await _sendFrame(frame);
          transmitted++;
          _record(
            WifiDirectLabEventKind.probeSent,
            layer: WifiDirectEvidenceLayer.application,
            data: <String, Object?>{
              'seq': record.seq,
              'nonce': record.nonce,
              'synthetic_state': record.syntheticState,
              'attempt': record.attempts,
              'retransmit': true,
            },
          );
        } catch (e) {
          _recordError(
            stage: 'retransmit_probe',
            code: 'SOCKET_SEND_FAILED',
            message: 'Errore ritrasmissione seq=${record.seq}: $e',
            layer: WifiDirectEvidenceLayer.transport,
          );
          break;
        }
        if (interval > Duration.zero) {
          await Future<void>.delayed(interval);
        }
      }

      while (_sentProbes.length < targetTotalProbes &&
          myEpoch == _batchEpoch &&
          isSocketOpen &&
          !_disposed) {
        final ok = await sendSingleProbe(userConsented: true);
        if (!ok) break;
        transmitted++;
        if (_sentProbes.length < targetTotalProbes && interval > Duration.zero) {
          await Future<void>.delayed(interval);
        }
      }
    } finally {
      if (myEpoch == _batchEpoch) {
        _isSendingBatch = false;
        _notify();
      }
    }
    return transmitted;
  }

  /// Step 5: Stop discovery, close TCP sockets, tear down Wi-Fi Direct group,
  /// and unregister native receivers.
  Future<void> stopAll({String reason = 'manual_stop'}) => _requestStop(reason);

  Future<void> _requestStop(
    String reason, {bool fromAndroid = false, bool keepSynthetic = false}
  ) {
    if (_disposed) return Future.value();
    final preserve = keepSynthetic && _activeSyntheticExperiment != null;
    // A real Stop wins synchronously, including while native cleanup is held.
    if (!preserve) _stopSyntheticExperiment();
    if (preserve) _syntheticDetachingId ??= _radioSessionId ?? _pendingNativeStop;
    if (_stopOperation case final stopping?) return stopping;
    final completion = Completer<void>();
    _stopOperation = completion.future;
    completion.complete(_terminate(reason, fromAndroid: fromAndroid).whenComplete(() {
      _stopOperation = null;
      _notify();
    }));
    return completion.future;
  }

  Future<void> _terminate(String reason, {required bool fromAndroid}) async {
    final retry = _pendingNativeStop;
    if (retry != null) {
      await _stopNative(retry, reason);
      return;
    }
    _peerLeftGroup = reason == 'peer_ended_group';
    _groupEndMessage = switch (reason) {
      'group_ended_by_organizer' => 'L’organizzatore ha terminato il gruppo.',
      'authorization_revoked' => 'L’organizzatore ha revocato l’autorizzazione.',
      'group_join_full' => 'Il gruppo è pieno.',
      'group_join_rejected' => 'L’organizzatore ha rifiutato l’ingresso.',
      'group_join_timeout' || 'group_invite_deadline' => 'Tempo di attesa per l’ingresso scaduto.',
      _ => null,
    };
    final proof = _pairing;
    final departure = switch (reason) {
      'manual_stop' || 'notification_stop' || 'synthetic_radio_detach' => 'LAB28_LEAVE',
      'group_ended_by_organizer' when _inboundPeerNode != null => 'LAB31_GROUP_ENDED',
      'authorization_revoked' when _inboundPeerNode != null => 'LAB31_REVOKED',
      _ => null,
    };
    final leave = departure != null && _inviteRoom != null && isSocketOpen && proof?.verified == true
        ? proof!.seal(departure)
        : null;
    final group = _groupHost;
    final stopDiagnostics = _modernGroup && _inboundPeerNode == null && !_syntheticRadio;
    final stateBeforeStop = _radioLogState;
    _groupHost = null;
    _stopsInProgress++;
    final gpsCleanup = _haltPositionSharing();
    _resumePreviewAfterSettings = false;
    final sessionId = _invalidateRadioSession();
    if (sessionId != null && sessionId == _syntheticDetachingId) {
      _ownerHost = '';
      _activePort = labPort;
      _sentProbes.clear();
      _deliveredProbesByRemote.clear();
      _resetQuality();
    }
    _batchEpoch++;
    _isSendingBatch = false;
    final hadActiveResources =
        sessionId != null || _isDiscovering || _isConnecting || _isGroupFormed || _isSocketOpen || _socket.isSocketOpen;

    _isDiscovering = false;
    _isConnecting = false;
    _isGroupFormed = false;
    _isSocketOpen = false;
    _groupRole = WifiDirectGroupRole.none;
    _selectedPeerId = null;
    _peers.clear();
    void recordDisconnect() {
      _record(
        WifiDirectLabEventKind.disconnect,
        layer: fromAndroid ? WifiDirectEvidenceLayer.system : WifiDirectEvidenceLayer.transport,
        data: <String, Object?>{
          'reason': reason,
          'source': fromAndroid ? 'android_p2p' : reason == 'peer_ended_group' ? 'peer_stop' : 'local_stop',
          if (fromAndroid) 'cleanup_pending': true,
          if (stopIncomplete) 'cleanup_confirmed': false,
          ...stateBeforeStop,
          'probes_sent': probesSentCount,
          'acks_confirmed': acksConfirmedCount,
          'unconfirmed_probes': unconfirmedProbesCount,
        },
      );
    }
    final cleanup = _releaseRadio(sessionId, reason, leave: leave, group: group);
    if (fromAndroid && hadActiveResources) {
      recordDisconnect();
    } else {
      _notify();
    }

    try {
      await Future.wait([cleanup, gpsCleanup]);
    } finally {
      _stopsInProgress--;
    }

    if (!fromAndroid && hadActiveResources) recordDisconnect();
    if (stopDiagnostics) diagnostics?.endSession();
    _syntheticRadio = false;
  }

  Map<String, Object?> get _radioLogState => {
    'discovering': _isDiscovering,
    'connecting': _isConnecting,
    'group_formed': _isGroupFormed,
    if (_groupHost case final host?) ...{
      'listener_ready': host.listener.port != null,
      'authenticated_clients': host.counts.$1 - 1,
      'connected_clients': host.counts.$2 - 1,
    } else 'socket_open': _isSocketOpen,
  };

  /// Losing window focus to an Android system dialog keeps the LAB session.
  /// Hidden, paused and detached indicate that its route is no longer visible.
  Future<void> onAppLifecycleStateChanged(AppLifecycleState state) async {
    if ((isBackgroundLab || _activeSyntheticExperiment != null) &&
        (state == AppLifecycleState.hidden || state == AppLifecycleState.paused)) {
      await _suspendPersonalPreview();
      _record(WifiDirectLabEventKind.lifecycle, data: {
        'state': state.name, 'background_lab': true, ..._radioLogState,
      });
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      await stopAll(reason: 'app_backgrounded_${state.name}');
    } else if (state == AppLifecycleState.inactive && _radioSessionId != null) {
      _record(WifiDirectLabEventKind.lifecycle, data: {
        'state': state.name,
        ..._radioLogState,
      });
    } else if (state == AppLifecycleState.resumed) {
      if (_resumePreviewAfterSettings) {
        await setPersonalPositionPreview(true);
      }
      await refreshEnvironment();
    }
  }

  String exportJsonl() =>
      _logs.isEmpty ? '' : '${_logs.map((e) => e.toJsonLine()).join('\n')}\n';

  String? _invalidateRadioSession() {
    final sessionId = _radioSessionId;
    _radioSessionId = null;
    _backgroundCode = null;
    _inviteRoom = null;
    _invite = null;
    _startApprovedTransport = null;
    _organizer = false;
    _startingBackground = false;
    _trustedNode = null;
    _remoteGroupName = _localGroupName = null;
    _passivePositionExpiry?.cancel();
    _passivePositionExpiry = null;
    _trustedPeerAlias = null;
    _pairing = null;
    _detachLedger();
    _syntheticMemberSlot = null;
    _ledgerSync = null;
    _ledgerLocal = null;
    _positionSync?.detach();
    _positionSync = null;
    _positionLocal = null;
    _labTick?.cancel();
    _proofDeadline?.cancel();
    _waitingForJoin = false;
    _connectDeadline?.cancel();
    _recovery?.cancel();
    _recovery = null;
    _recoveryStep = 0;
    _groupStartPending = false;
    _receivedGroupCounts = null;
    _probeTickPending = false;
    _waitingForWifi = false;
    _groupSocketArmed = false;
    _socketGeneration++;
    _closeQualityInterval();
    _advertisedName = null;
    _radioEpoch++;
    _discoveryPending = false;
    _nameSettingPending = false;
    return sessionId;
  }

  void _handlePlatformEvent(Map<String, Object?> event) {
    final sessionId = event['session_id'];
    if (sessionId is! String) return;
    final type = event['type'] as String?;
    if (!_isRadioSessionCurrent(sessionId)) {
      if (sessionId == _syntheticDetachingId &&
          (type == 'notification_stop_requested' ||
           (type == 'p2p_disconnected' && event['session_ended'] == true &&
             const {'notification_stop', 'background_session_expired'}.contains(event['reason'])))) {
        unawaited(_requestStop('notification_stop', fromAndroid: true));
      }
      return;
    }
    switch (type) {
      case 'p2p_state_changed':
        final enabled = event['enabled'] == true;
        final wifiEnabled = event['wifi_enabled'];
        _environment = _environment.copyWith(
          p2pStateEnabled: enabled,
          wifiEnabled: wifiEnabled is bool ? wifiEnabled : null,
        );
        if (!enabled && (hasTrustedPeer || managesGroup) && isBackgroundLab) {
          if (!_waitingForWifi) {
            _waitingForWifi = true;
            _resetRadioOperations();
            unawaited(_recoverAfterGroupLoss(
              wifiEnabled == false ? 'wifi_disabled' : 'wifi_p2p_disabled',
            ));
          }
        } else if (!enabled) {
          _recordError(
            stage: 'p2p_state',
            code: 'WIFI_P2P_DISABLED',
            message: 'Wi-Fi Direct disabilitato a livello di sistema.',
          );
          unawaited(_closeTransportOnDisconnect('wifi_p2p_disabled'));
        } else if (_waitingForWifi) {
          _resumeAfterWifi();
        } else {
          _notify();
        }
        break;

      case 'peers_updated':
        if (_waitingForWifi) break;
        final rawPeers = event['peers'];
        final now = _elapsedMs();
        final seenIds = <String>{};
        if (rawPeers is List) {
          for (final item in rawPeers) {
            if (item is Map) {
              final peerId = item['peer_id']?.toString() ?? '';
              final status = item['status']?.toString() ?? 'available';
              if (!WifiDirectSyntheticPeer.validSyntheticPeerId.hasMatch(peerId)) {
                continue;
              }
              seenIds.add(peerId);
              final existing = _peers[peerId];
              final isNewOrChanged = existing == null || existing.status != status;
              _peers[peerId] = WifiDirectSyntheticPeer(
                peerId: peerId,
                status: status,
                firstSeenElapsedMs: existing?.firstSeenElapsedMs ?? now,
                lastSeenElapsedMs: now,
                groupHint: item['group_hint'] is String && WifiDirectGroupOnboarding.validRoom(item['group_hint'] as String)
                    ? item['group_hint'] as String
                    : null,
                declaredName: _syntheticRadio ? null : WifiDirectSyntheticPeer.cleanDeclaredName(
                  item['declared_name'] is String ? item['declared_name'] as String : null,
                ),
              );
              if (isNewOrChanged) {
                _record(
                  WifiDirectLabEventKind.peerSeen,
                  layer: WifiDirectEvidenceLayer.system,
                  data: <String, Object?>{
                    'peer_id': peerId,
                    'status': status,
                    'peer_count': rawPeers.length,
                  },
                );
              }
            }
          }
        }
        _peers.removeWhere((id, _) => !seenIds.contains(id));
        _notify();
        break;

      case 'group_formed':
        if (_waitingForWifi) break;
        final role = WifiDirectGroupRole.fromWire(event['role']?.toString());
        final clientCount = (event['client_count'] as num?)?.toInt() ?? 0;
        final ownerHost = event['group_owner_host']?.toString().trim() ?? '';
        final port = (event['port'] as num?)?.toInt() ?? labPort;
        _connectDeadline?.cancel();
        _isConnecting = false;
        if (isBackgroundLab && _isGroupFormed && _groupRole == role && _ownerHost == ownerHost) break;
        _isGroupFormed = true;
        _groupSocketArmed = false;
        _ownerHost = ownerHost;
        _recovery?.cancel();
        _recovery = null;
        _groupRole = role;
        _activePort = port;

        // Log group_formed WITHOUT storing IP/MAC/SSID in the diagnostic log.
        _record(
          WifiDirectLabEventKind.groupFormed,
          layer: WifiDirectEvidenceLayer.system,
          data: <String, Object?>{
            'role': role.wireName,
            'client_count': clientCount,
            if (_selectedPeerId != null) 'peer_id': _selectedPeerId,
          },
        );
        unawaited(_openSocketForGroup(sessionId: sessionId, role: role, ownerHost: ownerHost, port: port));
        break;

      case 'notification_stop_requested':
        unawaited(_requestStop('notification_stop'));
        break;

      case 'p2p_disconnected':
        final reason = event['reason']?.toString() ?? 'p2p_disconnected';
        if (isBackgroundLab && (hasTrustedPeer || managesGroup) &&
            (reason == 'p2p_group_lost' || reason == 'p2p_channel_disconnected') &&
            event['session_ended'] != true) {
          if (reason == 'p2p_channel_disconnected') _resetRadioOperations();
          if (!_waitingForWifi) unawaited(_recoverAfterGroupLoss(reason));
        } else {
          unawaited(_closeTransportOnDisconnect(reason));
        }
        break;

      case 'dns_sd_status':
        final stage = event['stage'];
        final outcome = event['outcome'];
        const stages = {'clear_advertisement', 'advertisement', 'remove_advertisement', 'clear_request',
          'add_request', 'query', 'txt', 'peer_mapping'};
        const outcomes = {'accepted', 'rejected', 'unavailable', 'received', 'mapped', 'retrying', 'timed_out'};
        const mappings = {'mapped', 'unchanged', 'waiting_peer', 'label_absent', 'invalid_label', 'other_domain'};
        if (!stages.contains(stage) || !outcomes.contains(outcome)) break;
        _record(WifiDirectLabEventKind.dnsSdStatus, data: {
          'stage': stage,
          'outcome': outcome,
          if (mappings.contains(event['mapping'])) 'mapping': event['mapping'],
          for (final key in ['android_code', 'txt_received', 'domain_matched', 'peer_mapped'])
            if (event[key] is int) key: event[key],
        });
        break;

      case 'native_error':
        final stage = event['stage']?.toString() ?? 'native';
        final code = event['code']?.toString() ?? 'NATIVE_ERROR';
        final msg = event['message']?.toString() ?? 'Errore nativo Wi-Fi Direct';
        _recordError(stage: stage, code: code, message: msg);
        break;
    }
  }

  Future<void> _openSocketForGroup({
    required String sessionId,
    required WifiDirectGroupRole role,
    required String ownerHost,
    required int port,
  }) async {
    if (!_isRadioSessionCurrent(sessionId) || !_isGroupFormed || _groupSocketArmed) return;
    _groupSocketArmed = true;
    if (_groupHost case final group?) {
      await group.open(sessionId, role, ownerHost, port);
      return;
    }
    final generation = ++_socketGeneration;
    final tcp = switch (_socket) {
      final TcpWifiDirectSocketTransport tcp => tcp,
      final _HostedLabTransport hosted => hosted.incoming,
      _ => null,
    };
    if (tcp != null) tcp.observeReadPressure = diagnostics != null;
    void observePosition(String direction, {
      String? reason, int? pending, int? serviceMs, bool request = false,
    }) {
      final sink = diagnostics;
      if (sink == null || !sink.collecting) return;
      _resetDiagnosticRadioIfConsentChanged(sink.captureGeneration);
      if (reason == null) {
        if (direction == 'rx') {
          _diagnosticRx++;
          if (request) _diagnosticRequests++;
          _diagnosticRxSlowest = max(_diagnosticRxSlowest, serviceMs ?? 0);
          _diagnosticPendingMax = max(_diagnosticPendingMax, pending ?? 0);
          _diagnosticChunkMax = max(_diagnosticChunkMax, tcp?.receivedChunkLines ?? 0);
        } else {
          _diagnosticTx++;
          _diagnosticTxSlowest = max(_diagnosticTxSlowest, serviceMs ?? 0);
        }
        return;
      }
      sink.record(BetaDiagnosticEvent.radioEvent, {
        'protocol': 'LP35', 'direction': direction,
        'peer_slot': _diagnosticPeerSlot,
        'reason': reason, 'pending_reads': pending, 'queue_limit': 8,
        'service_ms': serviceMs,
        if (direction == 'rx' && tcp != null) ...{
          'chunk_bytes': tcp.receivedChunkBytes,
          'chunk_lines': tcp.receivedChunkLines,
        },
      });
    }
    bool current() => _isRadioSessionCurrent(sessionId) && _isGroupFormed &&
        generation == _socketGeneration;
    Future<void> pendingInvite = Future<void>.value();
    int queuedInviteLines = 0;
    void startTransport(String code) {
        final proof = WifiDirectLabPairing(code,
            owner: role == WifiDirectGroupRole.groupOwner, localNode: _localNodeId,
            initiated: _selectedPeerId != null);
        _pairing = proof;
        _proofDeadline?.cancel();
        _proofDeadline = Timer(const Duration(seconds: 6), () {
          if (current() && !isSocketOpen) {
            unawaited(_dropBackgroundSocket('peer_proof_deadline'));
          }
        });
        _sendProof(proof.hello, generation);
    }
    void finishInvite() {
      if (!current()) return;
      final secret = _invite?.approvedSecret;
      if (secret == null || _backgroundCode != null) return;
      _syntheticApprovedSlot = _invite?.approvedLedgerSlot;
      _invite = null;
      _startApprovedTransport = null;
      _backgroundCode = secret;
      startTransport(secret);
    }
    void setInviteDeadline(Duration duration) {
      _proofDeadline?.cancel();
      _proofDeadline = Timer(duration, () {
        if (current() && _backgroundCode == null) {
          unawaited(_dropBackgroundSocket('group_invite_deadline'));
        }
      });
    }

    var waitAnnounced = false;
    void opened(int activePort) {
      if (!current()) return;
      _activePort = activePort;
      if (_modernGroup && !_organizer) _sendProof('LAB31:$_localNodeId', generation);
      final room = _inviteRoom;
      final code = _backgroundCode;
      if (code != null) {
        startTransport(code);
      } else if (room != null) {
        final bridge = _platform as WifiDirectGroupBridge;
        final attempt = '${_inboundPeerNode ?? _localNodeId}:$generation';
        _startApprovedTransport = finishInvite;
        setInviteDeadline(_WifiDirectLabGroupHost.inviteTimeout);
        pendingInvite = () async {
          try {
            final publicKey = await bridge.createInviteKey(sessionId, attempt);
            if (!current()) return;
            final invite = WifiDirectGroupOnboarding(
              organizer: _organizer, room: room, publicKey: publicKey,
              syntheticLedger: _radioSyntheticExperiment,
              derive: (remote) => bridge.deriveInviteKey(sessionId, attempt, remote),
            );
            _invite = invite;
            _sendProof(invite.hello, generation);
          } catch (_) {
            if (current()) await _dropBackgroundSocket('group_invite_key_failed');
          }
        }();
      } else {
        _markSocketOpen(role);
      }
    }
    // One fixed synthetic exchange per verified socket. There is deliberately
    // no position input or application-data API in this candidate.
    const aeadPrefix = 'LAB34:';
    // 12-byte nonce, 2-byte proof and 16-byte tag, in base64url.
    const aeadEnvelopeChars = 40;
    final cipher = _platform;
    var aeadReceived = false;
    var aeadVerified = false;
    var aeadRequested = false;
    Future<void> sendSyntheticAead(WifiDirectLabPairing proof, int kind) async {
      if (cipher is! WifiDirectLabCipherBridge || !current() || !proof.verified) return;
      final key = proof.deriveAeadKey(outgoing: true);
      try {
        final envelope = await (cipher as WifiDirectLabCipherBridge).labAead(
          sessionId, key, Uint8List.fromList([0x34, kind]), encrypt: true,
        );
        if (current()) {
          await _socket.sendJsonLine(proof.seal('$aeadPrefix${base64Url.encode(envelope)}'));
        }
      } catch (_) {
        if (current()) {
          _record(WifiDirectLabEventKind.channelProtection,
              data: {'state': 'synthetic_seal_failed'});
        }
      } finally {
        key.fillRange(0, key.length, 0);
      }
    }

    Future<void> receiveSyntheticAead(WifiDirectLabPairing proof, String payload) async {
      if (!_modernGroup || cipher is! WifiDirectLabCipherBridge ||
          aeadReceived || (!_organizer && !aeadRequested) ||
          payload.length != aeadPrefix.length + aeadEnvelopeChars) {
        return;
      }
      aeadReceived = true;
      final key = proof.deriveAeadKey(outgoing: false);
      try {
        final clear = await (cipher as WifiDirectLabCipherBridge).labAead(
          sessionId, key, base64Url.decode(payload.substring(aeadPrefix.length)), encrypt: false,
        );
        if (!current()) return;
        if (clear.length != 2 || clear[0] != 0x34 || clear[1] != (_organizer ? 1 : 2)) {
          throw const FormatException('Prova sintetica non valida');
        }
        aeadVerified = true;
        _record(WifiDirectLabEventKind.channelProtection,
            data: {'state': _organizer ? 'synthetic_opened' : 'synthetic_roundtrip'});
        if (_organizer) await sendSyntheticAead(proof, 2);
        if (current() && _positionSync != null) {
          _sendProof(proof.seal('LAB35_READY'), generation);
          _sendProof(proof.seal('LAB40_NAMES'), generation);
        }
      } catch (_) {
        if (current()) {
          _record(WifiDirectLabEventKind.channelProtection,
              data: {'state': 'synthetic_open_rejected'});
        }
      } finally {
        key.fillRange(0, key.length, 0);
      }
    }
    const positionPrefix = 'LAB35:';
    const namePrefix = 'LAB40_NAME:';
    var remotePositionReady = false;
    var remoteSupportsNames = false;
    var sentName = false;
    var receivedName = false;
    var positionWritePending = false;
    var pendingPositionReads = 0;
    int? lastTimedLiveEpoch;
    var timedLiveReceive = false;
    var timedHistoryReceive = false;
    Future<void> positionReads = Future.value();

    void pumpPosition(WifiDirectLabPairing proof) {
      final local = _positionLocal;
      if (!current() || local == null || !remotePositionReady ||
          !aeadVerified || positionWritePending || cipher is! WifiDirectLabCipherBridge) {
        return;
      }
      final name = _localGroupName;
      final sendName = remoteSupportsNames && !sentName && name != null;
      final clear = sendName
          ? '$namePrefix$name'
          : _positionSync?.nextFrame(offerLocal: local.sharing);
      if (clear == null) return;
      final epoch = local.consentEpoch;
      positionWritePending = true;
      unawaited(() async {
        final key = proof.deriveAeadKey(outgoing: true);
        final bytes = Uint8List.fromList(utf8.encode(clear));
        try {
          final started = _elapsedMs();
          final encrypted = await (cipher as WifiDirectLabCipherBridge).labAead(
            sessionId, key, bytes, encrypt: true,
          );
          if (current() && local.consentEpoch == epoch) {
            final sealMs = _elapsedMs() - started;
            await _socket.sendJsonLine(proof.seal('$positionPrefix${base64Url.encode(encrypted)}'));
            if (current() && local.consentEpoch == epoch) {
              if (sendName) {
                sentName = true;
              } else {
                observePosition('tx', serviceMs: sealMs);
              }
            }
            if (current() && local.consentEpoch == epoch && lastTimedLiveEpoch != epoch &&
                clear.startsWith('${LabHistorySync.positionPrefix}L:')) {
              lastTimedLiveEpoch = epoch;
              _recordPositionTiming(_PositionStage.firstLiveSent,
                  liveAgeMs: int.parse(clear.substring(clear.lastIndexOf(':') + 1)),
                  notify: _inboundPeerNode != null);
            }
          }
        } catch (_) {
          if (current()) {
            observePosition('tx', reason: 'seal_or_write_failed');
            await _dropBackgroundSocket('position_seal_failed');
          }
        } finally {
          bytes.fillRange(0, bytes.length, 0);
          key.fillRange(0, key.length, 0);
          positionWritePending = false;
        }
      }());
    }

    FutureOr<void> queuePosition(WifiDirectLabPairing proof, String payload) {
      if (_positionSync == null || cipher is! WifiDirectLabCipherBridge) return null;
      if (!remotePositionReady || !aeadVerified || pendingPositionReads >= 8 ||
          payload.length > positionPrefix.length + 208 ||
          payload.length < positionPrefix.length + 40) {
        observePosition('rx', pending: pendingPositionReads, reason:
            !remotePositionReady ? 'not_ready' :
            !aeadVerified ? 'aead_unverified' :
            pendingPositionReads >= 8 ? 'queue_overflow' :
            payload.length > positionPrefix.length + 208 ? 'payload_too_long' : 'payload_too_short');
        unawaited(_dropBackgroundSocket('position_frame_rejected'));
        return null;
      }
      pendingPositionReads++;
      positionReads = positionReads.then((_) async {
        if (!current()) return;
        final key = proof.deriveAeadKey(outgoing: false);
        final started = _elapsedMs();
        var failure = 'aead_or_envelope_invalid';
        try {
          final clear = await (cipher as WifiDirectLabCipherBridge).labAead(
            sessionId, key, base64Url.decode(payload.substring(positionPrefix.length)),
            encrypt: false,
          ).timeout(const Duration(seconds: 3));
          if (!current()) return;
          failure = 'position_payload_invalid';
          final frame = utf8.decode(clear);
          if (frame.startsWith(namePrefix) && remoteSupportsNames && !receivedName) {
            receivedName = true;
            _remoteGroupName = _validatedGroupName(frame.substring(namePrefix.length));
            _notify();
            return;
          }
          if (!frame.startsWith(LabHistorySync.positionPrefix)) {
            throw const FormatException('Position payload');
          }
          final sync = _positionSync;
          if (sync == null) return;
          if (frame.length > LabHistorySync.frameLimit) {
            observePosition('rx', reason: 'position_frame_too_long', pending: pendingPositionReads);
            return;
          }
          final changed = sync.receive(frame);
          observePosition('rx', pending: pendingPositionReads, serviceMs: _elapsedMs() - started,
              request: frame.startsWith('${LabHistorySync.positionPrefix}Q:'));
          if (!changed) return;
          if (!timedLiveReceive && frame.startsWith('${LabHistorySync.positionPrefix}L:')) {
            timedLiveReceive = true;
            _recordPositionTiming(_PositionStage.firstLiveReceived, liveAgeMs: sync.liveAgeMs);
          } else if (!timedHistoryReceive && frame.startsWith('${LabHistorySync.positionPrefix}R:')) {
            timedHistoryReceive = true;
            _recordPositionTiming(_PositionStage.firstHistoryReceived, hasLive: sync.livePoint != null);
          }
          _notify();
        } on TimeoutException {
          if (current()) {
            observePosition('rx', reason: 'open_timeout', pending: pendingPositionReads,
                serviceMs: _elapsedMs() - started);
            await _dropBackgroundSocket('position_open_timeout');
          }
        } catch (_) {
          if (current()) {
            observePosition('rx', reason: failure, pending: pendingPositionReads,
                serviceMs: _elapsedMs() - started);
            await _dropBackgroundSocket('position_open_rejected');
          }
        } finally {
          key.fillRange(0, key.length, 0);
        }
      }).whenComplete(() => pendingPositionReads--);
      return positionReads;
    }

    FutureOr<void> receiveProtected(String line) {
      if (!current()) return null;
      final proof = _pairing;
      if (!isBackgroundLab) {
        _handleIncomingJsonLine(line);
        return null;
      }
      if (proof == null) return null;
      try {
        final wasVerified = proof.verified;
        final message = proof.receive(line);
        if (message.reply != null) _sendProof(message.reply!, generation);
        if (!wasVerified && proof.verified) {
          if (_trustedNode != null && _trustedNode != proof.remoteNode) {
            throw const FormatException('Peer LAB diverso');
          }
          if (_inboundPeerNode != null && _inboundPeerNode != proof.remoteNode) {
            throw const FormatException('Identità LAB diversa dall’invito');
          }
          final recovered = _trustedNode != null;
          _trustedNode = proof.remoteNode;
          if (_modernGroup && !_organizer && !_syntheticRadio) {
            diagnostics?.associateGroup(_trustedNode!);
          }
          if (!recovered && (!proof.remoteInitiated ||
              _localNodeId.compareTo(proof.remoteNode!) < 0)) {
            _trustedPeerAlias = _selectedPeerId;
          }
          _pairedAt = _elapsedMs();
          _proofDeadline?.cancel();
          _recoveryStep = 0;
          _markSocketOpen(role);
          if (_positionLocal case final local?) {
            final positions = _positionSync ??= LabHistorySync(
              local, author: _trustedNode!, nowMs: _elapsedMs,
            );
            positions.attach();
          }
          if (_syntheticApprovedSlot case final slot?) {
            _syntheticEncounter = _radioSyntheticExperiment?.attach(
              expectedPeer: slot, pairing: proof, peerP3OptInConfirmed: true,
            );
            _nextSyntheticHave = 0;
            _syntheticTurn = false;
          }
          _attachLedger(proof, generation, onTick: () => pumpPosition(proof));
          if (_modernGroup && !_organizer && cipher is WifiDirectLabCipherBridge) {
            aeadRequested = true;
            unawaited(sendSyntheticAead(proof, 1));
          }
          final lostAt = _lossStarted;
          _lossStarted = null;
          _record(WifiDirectLabEventKind.lifecycle, data: {
            'state': recovered ? 'background_peer_recovered' : 'background_peer_verified',
            if (lostAt != null) 'outage_ms': _elapsedMs() - lostAt,
          });
          if (recovered) {
            unawaited(resumeAfterReconnect(userConsented: true,
              targetTotalProbes: 0, maxRetransmissions: 3));
          }
        }
        if (message.payload == 'LAB28_LEAVE' && _inviteRoom != null) {
          unawaited(_requestStop('peer_ended_group', keepSynthetic: true));
        } else if (_modernGroup && !_organizer && _receiveGroupNotice(message.payload)) {
          return null;
        } else if (message.payload != null) {
          final payload = message.payload!;
          if (payload.startsWith(WifiDirectLedgerEncounter.prefix)) {
            final encounter = _syntheticEncounter;
            if (encounter != null) {
              if (!encounter.receiveVerifiedPayload(proof, payload)) {
                unawaited(_dropBackgroundSocket('synthetic_ledger_rejected'));
              } else {
                if (encounter.peerVerified) _syntheticMemberSlot = encounter.peer;
                (_syntheticHost ?? this)._notify();
              }
            }
          } else if (payload == 'LAB35_READY') {
            remotePositionReady = true;
          } else if (payload == 'LAB40_NAMES') {
            if (remotePositionReady) remoteSupportsNames = true;
          } else if (payload.startsWith(positionPrefix)) {
            return queuePosition(proof, payload);
          } else if (payload.startsWith(aeadPrefix)) {
            if (proof.verified) unawaited(receiveSyntheticAead(proof, payload));
          } else if (payload.startsWith(LabHistorySync.prefix)) {
            if (proof.verified) _receiveLedgerFrame(payload);
          } else {
            _handleIncomingJsonLine(payload);
          }
        }
      } on FormatException {
        if (!_syntheticRadio) {
          diagnostics?.record(BetaDiagnosticEvent.radioEvent, {
            'protocol': 'HMAC', 'reason': 'proof_rejected', 'peer_slot': _diagnosticPeerSlot,
          });
        }
        unawaited(_dropBackgroundSocket('peer_proof_rejected'));
      }
      return null;
    }
    FutureOr<void> receive(String line) {
      if (!current()) return null;
      if (_modernGroup && !_organizer && _backgroundCode == null) {
        switch (line) {
          case 'LAB33_WAIT':
            if (!waitAnnounced && _invite?.verification == null) {
              waitAnnounced = true;
              _waitingForJoin = true;
              setInviteDeadline(_WifiDirectLabGroupHost.queueTimeout +
                  _WifiDirectLabGroupHost.inviteTimeout);
              _record(WifiDirectLabEventKind.lifecycle, data: {
                'state': 'group_join_waiting',
              });
            }
            return null;
          case 'LAB33_FULL':
          case 'LAB33_REJECTED':
          case 'LAB33_TIMEOUT':
            unawaited(stopAll(reason: 'group_join_${line.substring(6).toLowerCase()}'));
            return null;
        }
        if (_waitingForJoin && line.startsWith('G1C:')) {
          _waitingForJoin = false;
          setInviteDeadline(_WifiDirectLabGroupHost.inviteTimeout);
          _notify();
        }
      }
      if (_inviteRoom == null || (_backgroundCode != null && queuedInviteLines == 0)) {
        return receiveProtected(line);
      }
      if (queuedInviteLines >= 8) {
        unawaited(_dropBackgroundSocket('group_invite_too_many_frames'));
        return null;
      }
      queuedInviteLines++;
      pendingInvite = pendingInvite.then((_) async {
        try {
          if (!current()) return;
          if (_backgroundCode != null) {
            await receiveProtected(line);
            return;
          }
          final invite = _invite!;
          final reply = await invite.receive(line);
          if (!current()) return;
          if (reply != null) _sendProof(reply, generation);
          finishInvite();
          _notify();
        } on WifiDirectInviteException catch (error) {
          if (current()) {
            await _dropBackgroundSocket('group_invite_${error.failure.wireName}');
          }
        } catch (_) {
          if (current()) await _dropBackgroundSocket('group_invite_internal');
        } finally {
          queuedInviteLines--;
        }
      });
      return null;
    }
    void disconnected(String reason) {
      if (!current()) return;
      if (isBackgroundLab) {
        unawaited(_dropBackgroundSocket(reason));
      } else {
        unawaited(_handleSocketClosed(reason));
      }
    }
    void failed(String code, String message) {
      if (!current()) return;
      _recordError(stage: 'socket_${role.wireName}', code: code,
          message: isBackgroundLab ? 'Connessione TCP Wi-Fi Direct non disponibile.' : message,
          layer: WifiDirectEvidenceLayer.transport);
      if (isBackgroundLab) unawaited(_dropBackgroundSocket('socket_setup_failed'));
    }

    final transport = _socket;
    if (transport is TcpWifiDirectSocketTransport) {
      transport.pairedOnly = isBackgroundLab;
      transport.pairedOwnerAddress = isBackgroundLab ? ownerHost : null;
    }
    if (role == WifiDirectGroupRole.groupOwner) {
      if (isBackgroundLab && ownerHost.isEmpty) {
        failed('P2P_OWNER_ADDRESS_MISSING', 'Indirizzo Wi-Fi Direct non disponibile.');
        return;
      }
      await _socket.startGroupOwnerServer(port: port, onSocketOpen: opened,
          onLineReceived: receive, onSocketDisconnected: disconnected, onSocketError: failed);
    } else if (role == WifiDirectGroupRole.client) {
      await _socket.connectAsClient(host: ownerHost, port: port, onSocketOpen: opened,
          onLineReceived: receive, onSocketDisconnected: disconnected, onSocketError: failed);
    }
  }

  void _receiveLedgerFrame(String frame) {
    final sync = _ledgerSync;
    if (sync == null) return;
    final before = sync.stats;
    if (!sync.receive(frame)) return;
    final after = sync.stats;
    if (after.conflicts != before.conflicts &&
        (after.conflicts == 1 || after.conflicts % 16 == 0)) {
      _recordLedgerState('conflict', after);
    } else if (!_ledgerBulkReported && after.missing >= LabHistorySync.batchSize) {
      _ledgerBulkReported = true;
      _recordLedgerState('backlog', after);
    } else if (after.phase == LabHistoryPhase.converged &&
        (_ledgerFirstSync || _ledgerBulkReported)) {
      _ledgerFirstSync = false;
      _ledgerBulkReported = false;
      _recordLedgerState('converged', after);
    } else {
      _notify();
    }
  }

  void _recordLedgerState(String state, LabHistoryStats sample) {
    _record(WifiDirectLabEventKind.ledgerSync, data: {
      'state': state,
      'local_generated': _ledgerLocal?.count ?? 0,
      'remote_available': sample.available,
      'missing': sample.missing,
      'recovered': sample.recovered,
      'duplicates': sample.duplicates,
      'conflicts': sample.conflicts,
      'sync_ms': sample.elapsedMs,
    });
  }

  void _attachLedger(WifiDirectLabPairing proof, int generation, {VoidCallback? onTick}) {
    final local = _ledgerLocal;
    final author = proof.remoteNode;
    if (!proof.verified || local == null || author == null) return;
    final sync = _ledgerSync ??= LabHistorySync(local, author: author, nowMs: _elapsedMs);
    sync.attach();
    _ledgerFirstSync = true;
    _ledgerTick = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (generation != _socketGeneration || _ledgerWritePending || _isSendingBatch) return;
      onTick?.call();
      final experiment = _syntheticEncounter;
      _syntheticTurn = !_syntheticTurn;
      if (experiment != null && _syntheticTurn) {
        final now = _elapsedMs();
        if (now >= _nextSyntheticHave && experiment.announceNextAuthor()) {
          _nextSyntheticHave = now + 1000;
        }
        final line = experiment.nextLine();
        if (!experiment.active) {
          unawaited(_dropBackgroundSocket('synthetic_ledger_expired'));
          return;
        }
        if (line != null) {
          unawaited(_sendLedgerFrame(proof, generation, line, sealed: true));
          return;
        }
      }
      final frame = sync.nextFrame();
      if (frame != null) unawaited(_sendLedgerFrame(proof, generation, frame));
    });
    _recordLedgerState('attached', sync.stats);
  }

  Future<void> _sendLedgerFrame(
    WifiDirectLabPairing proof, int generation, String frame, {bool sealed = false}
  ) async {
    _ledgerWritePending = true;
    try {
      await _socket.sendJsonLine(sealed ? frame : proof.seal(frame));
    } catch (_) {
      if (generation == _socketGeneration) await _dropBackgroundSocket('ledger_write_failed');
    } finally {
      if (generation == _socketGeneration) _ledgerWritePending = false;
    }
  }

  void _detachLedger() {
    _syntheticEncounter?.disconnect();
    _syntheticEncounter = null;
    _syntheticApprovedSlot = null;
    _ledgerTick?.cancel();
    _ledgerTick = null;
    _ledgerWritePending = false;
    final sync = _ledgerSync;
    if (sync != null) {
      final stats = sync.stats;
      sync.detach();
      if (stats.phase != LabHistoryPhase.offline) {
        _recordLedgerState('interrupted', stats);
      }
    }
    _ledgerBulkReported = false;
  }

  void _sendProof(String line, int generation) {
    unawaited(_socket.sendJsonLine(line).catchError((Object _) async {
      if (generation == _socketGeneration && isBackgroundLab) {
        await _dropBackgroundSocket('peer_proof_send_failed');
      }
    }));
  }

  Future<void> _sendFrame(WifiDirectSyntheticFrame frame) async {
    final line = frame.toJsonLine();
    final proof = _pairing;
    if (isBackgroundLab && (proof == null || !isSocketOpen)) {
      throw StateError('Peer LAB non autorizzato');
    }
    await _socket.sendJsonLine(proof?.seal(line.trimRight()) ?? line);
  }

  void _markSocketOpen(WifiDirectGroupRole role) {
    _isSocketOpen = true;
    _connectedSince = _elapsedMs();
    _lastError = null;
    _record(WifiDirectLabEventKind.socketOpen, data: {
      'role': role.wireName, 'port': _activePort, 'transport': 'tcp_p2p',
      if (isBackgroundLab) 'peer_verified': true,
    });
  }

  void _closeQualityInterval() {
    if (_connectedSince != null) _connectedMs += _elapsedMs() - _connectedSince!;
    _connectedSince = null;
  }

  Future<void> _dropBackgroundSocket(String reason) async {
    final id = _radioSessionId;
    if (id == null || !isBackgroundLab || !_groupSocketArmed) return;
    if (_inviteRoom != null && _trustedNode == null) {
      await stopAll(reason: reason);
      if (reason != 'group_invite_deadline') {
        _recordError(stage: 'group_invite', code: 'INVITE_CLOSED',
            message: 'Ingresso interrotto. Controlla il gruppo e riprova.');
      }
      return;
    }
    _groupSocketArmed = false;
    _socketGeneration++;
    _pairing = null;
    _detachLedger();
    _positionSync?.detach();
    _receivedGroupCounts = null;
    _proofDeadline?.cancel();
    if (_trustedNode != null && _lossStarted == null) {
      _lossStarted = _elapsedMs();
      _losses++;
    }
    final cleanup = _closeSocket();
    try {
      if (_isSocketOpen) {
        await _handleSocketClosed(reason);
      } else {
        _record(WifiDirectLabEventKind.disconnect, data: {
          'reason': reason, 'source': 'socket',
        });
      }
    } finally {
      await cleanup;
      if (_isRadioSessionCurrent(id)) _scheduleRecovery(id);
    }
  }

  Future<void> _recoverAfterGroupLoss(String reason) async {
    final id = _radioSessionId;
    final epoch = _radioEpoch;
    if (id == null) return;
    _isGroupFormed = false;
    _isConnecting = false;
    _isDiscovering = false;
    _connectDeadline?.cancel();
    _recovery?.cancel();
    _recovery = null;
    _peers.clear();
    final group = _groupHost;
    final cleanup = group != null ? group.suspend() : _dropBackgroundSocket(reason);
    if (group != null) _groupSocketArmed = false;
    _record(WifiDirectLabEventKind.disconnect, layer: WifiDirectEvidenceLayer.system,
        data: {'reason': reason, 'source': 'android_p2p'});
    await cleanup;
    if (_isRadioEpochCurrent(epoch) && _isRadioSessionCurrent(id)) _scheduleRecovery(id);
  }

  void _resetRadioOperations() {
    _radioEpoch++;
    _discoveryPending = false;
    _nameSettingPending = false;
    _probeTickPending = false;
    _groupStartPending = false;
  }

  void _resumeAfterWifi() {
    final id = _radioSessionId;
    if (id == null || !_waitingForWifi) return;
    _waitingForWifi = false;
    _recoveryStep = 0;
    _record(WifiDirectLabEventKind.lifecycle, data: {'state': 'wifi_p2p_reenabled'});
    _scheduleRecovery(id);
  }

  void _scheduleRecovery(String id) {
    if (_inboundPeerNode != null || !isBackgroundLab || _waitingForWifi || _recovery != null ||
        (_inviteRoom == null && _recoveryStep >= _recoveryDelays.length)) {
      return;
    }
    // Until the first proof succeeds, only reopen TCP inside an existing group.
    if (!_isGroupFormed && !hasTrustedPeer && !managesGroup) return;
    final seconds = _recoveryStep < _recoveryDelays.length
        ? _recoveryDelays[_recoveryStep]
        : 60;
    _recoveryStep++;
    _recovery = Timer(Duration(seconds: seconds), () {
      _recovery = null;
      if (_isRadioSessionCurrent(id) && isBackgroundLab) {
        unawaited(_tryRecovery(id));
      }
    });
    _record(WifiDirectLabEventKind.lifecycle, data: {
      'state': 'background_recovery_scheduled', 'attempt': _recoveryStep, 'delay_seconds': seconds,
    });
  }

  Future<void> _tryRecovery(String id) async {
    if (_waitingForWifi || isSocketOpen || _isConnecting) return;
    final epoch = _radioEpoch;
    if (_isGroupFormed) {
      await _openSocketForGroup(sessionId: id, role: _groupRole, ownerHost: _ownerHost,
          port: _activePort);
      return;
    }
    if (managesGroup) {
      await _createOwnedGroup();
      return;
    }
    // The original initiator alone may reconnect, and only to the same
    // session-scoped Android alias. The application proof is required again.
    final alias = _trustedPeerAlias;
    if (_isDiscovering && alias != null && _peers[alias]?.status == 'available') {
      if (await requestConnect(peerId: alias, userConsented: true, automatic: true)) return;
    } else if (!_discoveryPending && (!_isDiscovering || alias != null || _recoveryStep > _recoveryDelays.length)) {
      await requestDiscovery();
    }
    if (_isRadioEpochCurrent(epoch) && _isRadioSessionCurrent(id) && !_isGroupFormed) {
      _scheduleRecovery(id);
      _notify();
    }
  }

  void _handleIncomingJsonLine(String rawLine) {
    if (_disposed) return;
    WifiDirectSyntheticFrame frame;
    try {
      frame = WifiDirectSyntheticFrame.parseJsonLine(rawLine);
    } catch (e) {
      _invalidFramesRejected++;
      _recordError(
        stage: 'frame_parse',
        code: 'INVALID_SYNTHETIC_FRAME',
        message: 'Frame sintetico non valido.',
        layer: WifiDirectEvidenceLayer.application,
      );
      return;
    }

    if (_pairing != null && frame.senderNodeId != _pairing!.remoteNode) {
      unawaited(_dropBackgroundSocket('peer_node_mismatch'));
      return;
    }
    if (frame.type == WifiDirectFrameType.probe) {
      _handleIncomingProbe(frame);
    } else if (frame.type == WifiDirectFrameType.ack) {
      _handleIncomingAck(frame);
    }
  }

  void _handleIncomingProbe(WifiDirectSyntheticFrame probe) {
    if (probe.senderNodeId == _localNodeId) {
      _invalidFramesRejected++;
      _recordError(
        stage: 'probe_rx',
        code: 'SELF_PROBE_REJECTED',
        message: 'Ricevuto probe con lo stesso localNodeId',
        layer: WifiDirectEvidenceLayer.application,
      );
      return;
    }

    final dedupKey = '${probe.senderNodeId}:${probe.seq}';
    final existingNonce = _deliveredProbesByRemote[dedupKey];
    var isDuplicate = false;

    if (existingNonce != null) {
      if (existingNonce != probe.nonce) {
        _invalidFramesRejected++;
        _recordError(
          stage: 'probe_rx',
          code: 'CONFLICTING_SEQ_NONCE',
          message:
              'Ricevuto probe seq=${probe.seq} da ${probe.senderNodeId} con nonce differente dal precedente',
          layer: WifiDirectEvidenceLayer.application,
        );
        return;
      }
      isDuplicate = true;
      _duplicateProbesSuppressed++;
    } else {
      _deliveredProbesByRemote[dedupKey] = probe.nonce;
      _uniqueProbesDelivered++;
    }

    _record(
      WifiDirectLabEventKind.probeReceived,
      layer: WifiDirectEvidenceLayer.application,
      data: <String, Object?>{
        'remote_node': probe.senderNodeId,
        'seq': probe.seq,
        'nonce': probe.nonce,
        'synthetic_state':
            probe.syntheticState ?? WifiDirectSyntheticFrame.defaultSyntheticState,
        'duplicate': isDuplicate,
        'unique_delivered_total': _uniqueProbesDelivered,
        'duplicates_suppressed_total': _duplicateProbesSuppressed,
      },
    );

    // Always reply with the matching ACK (even for a duplicate retransmission
    // after link recovery, so the sender can complete its ACK state without
    // duplicating delivery on the receiver).
    final ackFrame = WifiDirectSyntheticFrame.ack(
      senderNodeId: _localNodeId,
      ackForSenderNodeId: probe.senderNodeId,
      seq: probe.seq,
      nonce: probe.nonce,
      rxElapsedMs: _elapsedMs(),
    );
    unawaited(
      _sendFrame(ackFrame).then((_) {
        _acksSentCount++;
        _notify();
      }).catchError((Object e) {
        _recordError(
          stage: 'send_ack',
          code: 'ACK_SEND_FAILED',
          message: 'Errore invio ACK per seq=${probe.seq}: $e',
          layer: WifiDirectEvidenceLayer.transport,
        );
      }),
    );
  }

  void _handleIncomingAck(WifiDirectSyntheticFrame ack) {
    if (ack.ackForSenderNodeId != _localNodeId) {
      _falseAcksRejected++;
      _recordError(
        stage: 'ack_rx',
        code: 'ACK_TARGET_MISMATCH',
        message:
            'ACK destinato a ${ack.ackForSenderNodeId} anziché $_localNodeId (seq=${ack.seq})',
        layer: WifiDirectEvidenceLayer.application,
      );
      return;
    }

    final sent = _sentProbes[ack.seq];
    if (sent == null) {
      _falseAcksRejected++;
      _recordError(
        stage: 'ack_rx',
        code: 'ACK_UNKNOWN_SEQ',
        message: 'ACK ricevuto per seq=${ack.seq} mai inviato',
        layer: WifiDirectEvidenceLayer.application,
      );
      return;
    }

    if (sent.nonce != ack.nonce) {
      _falseAcksRejected++;
      _recordError(
        stage: 'ack_rx',
        code: 'ACK_NONCE_MISMATCH',
        message: 'ACK ricevuto per seq=${ack.seq} con nonce non corrispondente',
        layer: WifiDirectEvidenceLayer.application,
      );
      return;
    }

    if (sent.ackConfirmed) {
      _duplicateAcksIgnored++;
      _notify();
      return;
    }

    final nowElapsed = _elapsedMs();
    final rtt = max(0, nowElapsed - sent.lastSentElapsedMs);
    sent.ackConfirmed = true;
    sent.ackReceivedElapsedMs = nowElapsed;
    _latestAck = nowElapsed;
    sent.localRttMs = rtt;

    _record(
      WifiDirectLabEventKind.ackReceived,
      layer: WifiDirectEvidenceLayer.application,
      data: <String, Object?>{
        'remote_node': ack.senderNodeId,
        'seq': ack.seq,
        'nonce': ack.nonce,
        'local_rtt_ms': rtt,
        'attempt': sent.attempts,
        'confirmed_total': acksConfirmedCount,
        'unconfirmed_total': unconfirmedProbesCount,
      },
    );
  }

  Future<void> _handleSocketClosed(String reason) async {
    if (_disposed) return;
    _batchEpoch++;
    _isSendingBatch = false;
    final wasOpen = _isSocketOpen;
    final stateBeforeClose = _radioLogState;
    _isSocketOpen = false;
    _closeQualityInterval();
    if (!isBackgroundLab) _groupSocketArmed = false;
    if (wasOpen) {
      _record(
        WifiDirectLabEventKind.disconnect,
        layer: WifiDirectEvidenceLayer.transport,
        data: <String, Object?>{
          'reason': reason,
          'source': 'socket',
          ...stateBeforeClose,
          'probes_sent': probesSentCount,
          'acks_confirmed': acksConfirmedCount,
          'unconfirmed_probes': unconfirmedProbesCount,
        },
      );
    } else {
      _notify();
    }
  }

  Future<void> _closeTransportOnDisconnect(String reason) =>
      _requestStop(reason, fromAndroid: true, keepSynthetic: const {
        'p2p_group_lost', 'p2p_channel_disconnected', 'p2p_disconnected',
        'wifi_disabled', 'wifi_p2p_disabled',
      }.contains(reason));

  Future<void> _releaseRadio(String? sessionId, String reason, {String? leave, _WifiDirectLabGroupHost? group}) async {
    try {
      if (group != null) {
        await group.close(notifyPeers: const {
          'manual_stop', 'notification_stop', 'synthetic_radio_detach',
        }.contains(reason));
      }
      if (leave != null) {
        try {
          await _socket.sendJsonLine(leave).timeout(const Duration(milliseconds: 250));
        } catch (_) {
          // A terminal message is best effort. Always release the session.
        }
      }
    } finally {
      try {
        await _closeSocket(graceful: leave != null);
      } finally {
        if (_inboundPeerNode == null) await _stopNative(sessionId, reason);
      }
    }
  }

  Future<void> _stopNative(String? sessionId, String reason) async {
    try {
      await _platform.stopAll(sessionId: sessionId, reason: reason);
      if (sessionId == _syntheticDetachingId) _syntheticDetachingId = null;
      _pendingNativeStop = null;
      if (_lastError?.startsWith('[P2P_CLEANUP_INCOMPLETE]') == true) _lastError = null;
    } catch (_) {
      _pendingNativeStop = sessionId;
      _recordError(stage: 'stop', code: 'P2P_CLEANUP_INCOMPLETE',
          message: 'Chiusura Wi-Fi Direct non confermata da Android. Premi Stop per riprovare.');
    }
  }

  Future<void> _closeSocket({bool graceful = false}) async {
    final closing = _socketCleanup ??= _socket.close(graceful: graceful);
    try {
      await closing;
    } finally {
      if (identical(_socketCleanup, closing)) _socketCleanup = null;
    }
  }

  (String, String)? _checkPreflightCodeAndMessage() {
    if (!_environment.wifiDirectFeatureSupported ||
        !_environment.wifiP2pServiceAvailable) {
      return (
        'WIFI_DIRECT_UNSUPPORTED',
        'Wi-Fi Direct non supportato dal dispositivo (PackageManager).'
      );
    }
    if (!_environment.manifestPermissionsOk) {
      return (
        'MANIFEST_PERMISSIONS_MISSING',
        'Permessi AndroidManifest Wi-Fi Direct mancanti.'
      );
    }
    if (_environment.bluetoothEnabled) {
      return (
        'BLUETOOTH_MUST_BE_OFF',
        'Bluetooth attivo: spegnere il Bluetooth prima di usare il laboratorio Wi-Fi Direct.'
      );
    }
    if (!_environment.wifiEnabled || !_environment.p2pStateEnabled) {
      return (
        'WIFI_DISABLED',
        'Wi-Fi spento o P2P disabilitato: attivare il Wi-Fi (senza connessione Internet).'
      );
    }
    if (!_environment.requiredRuntimePermissionGranted) {
      return (
        'PERMISSION_DENIED',
        'Permesso runtime ${_environment.requiredPermissionName} non concesso.'
      );
    }
    if (!_environment.locationServiceEnabled) {
      return (
        'LOCATION_SERVICES_DISABLED_P2P',
        'Attiva Posizione nelle impostazioni Android per la scoperta Wi-Fi Direct.'
      );
    }
    if (_environment.foregroundServiceRunning) {
      return (
        'FOREGROUND_SERVICE_ACTIVE',
        'Il servizio dell’uscita Outdoor è attivo. Termina l’uscita prima di avviare il LAB.'
      );
    }
    return null;
  }

  void _recordError({
    required String stage,
    required String code,
    required String message,
    WifiDirectEvidenceLayer layer = WifiDirectEvidenceLayer.system,
  }) {
    _lastError = '[$code] $message';
    _record(
      WifiDirectLabEventKind.error,
      layer: layer,
      data: <String, Object?>{
        'stage': stage,
        'code': code,
        'message': message,
      },
    );
  }

  void _record(
    WifiDirectLabEventKind kind, {
    WifiDirectEvidenceLayer? layer,
    Map<String, Object?> data = const {},
    bool notify = true,
  }) {
    if (_disposed) return;
    if (_inboundPeerNode == null && diagnostics?.wifiSession == true) {
      _observeLabEvent(kind, data);
    }
    if (kind == WifiDirectLabEventKind.positionTiming) {
      if (_positionTimingCount >= 64) return;
      _positionTimingCount++;
    }
    final entry = WifiDirectLabLogEntry(
      index: _logs.length,
      sessionId: _sessionId,
      localNodeId: _localNodeId,
      kind: kind,
      layer: layer ?? kind.defaultLayer,
      elapsedMs: _elapsedMs(),
      timestampUtcIso: _nowUtc().toIso8601String(),
      data: data,
    );
    _logs.add(entry);
    if (notify) _notify();
  }

  // Hosted lifecycle rows arrive here through the owner’s log forwarding.
  // Per-frame counters and link windows stay on the individual connection.
  void _observeLabEvent(WifiDirectLabEventKind kind, Map<String, Object?> data) {
    final sink = diagnostics;
    if (_syntheticRadio || sink == null || !sink.collecting) return;
    final state = switch (kind) {
      WifiDirectLabEventKind.lifecycle => data['state'],
      WifiDirectLabEventKind.positionTiming => data['stage'],
      WifiDirectLabEventKind.disconnect => 'disconnect',
      WifiDirectLabEventKind.groupFormed => 'group_formed',
      WifiDirectLabEventKind.channelProtection => data['state'],
      WifiDirectLabEventKind.error => 'error',
      _ => null,
    };
    if (state is! String) return;
    final reason = kind == WifiDirectLabEventKind.error ? data['code'] : data['reason'];
    final describesLink = kind == WifiDirectLabEventKind.channelProtection ||
        (kind == WifiDirectLabEventKind.disconnect && data['source'] == 'socket') ||
        (kind == WifiDirectLabEventKind.lifecycle &&
            (state == 'background_peer_verified' || state == 'background_peer_recovered')) ||
        (kind == WifiDirectLabEventKind.positionTiming &&
            const {'first_live_sent', 'first_live_received', 'first_history_received'}.contains(state)) ||
        (kind == WifiDirectLabEventKind.error && data['stage'] is String &&
            (data['stage'] as String).startsWith('socket_'));
    sink.record(BetaDiagnosticEvent.lifecycle, {
      'state': state,
      'outage_ms': data['outage_ms'],
      'wifi_enabled': _environment.wifiEnabled,
      'location_enabled': _environment.locationServiceEnabled,
      'sdk': _environment.sdkInt,
      'internet_validated': _environment.internetValidated,
      'source': switch (data['source']) {
        'android_p2p' => 'android_p2p',
        'socket' => 'socket',
        'local_stop' => 'local_stop',
        'peer_stop' => 'peer_stop',
        _ => null,
      },
      'peer_slot': data['participant'] ??
          (!_organizer && describesLink ? 0 : null),
      if (kind == WifiDirectLabEventKind.groupFormed) 'client_count': data['client_count'],
      if (reason != null) 'reason': _diagnosticReasons.contains(reason) ? reason : 'other',
    });
  }

  static const _diagnosticReasons = {
    'silent', 'unusable', 'permission', 'locationOff', 'interrupted',
    'retry_callback', 'retry_silent', 'retry_unavailable', 'retry_timeout', 'source_cutoff',
    'position_open_timeout', 'position_frame_rejected', 'position_open_rejected',
    'position_seal_failed', 'probe_ack_deadline', 'remote_socket_closed',
    'manual_stop', 'authorization_revoked', 'p2p_group_lost', 'p2p_disconnected',
    'p2p_channel_disconnected', 'group_radio_lost', 'wifi_disabled', 'wifi_p2p_disabled',
    'peer_proof_rejected', 'peer_proof_deadline', 'peer_node_mismatch', 'peer_proof_send_failed',
    'socket_stream_error', 'socket_line_handler_failed', 'socket_setup_failed',
    'ledger_write_failed', 'peer_ended_group', 'group_ended_by_organizer',
    'notification_stop', 'background_session_expired', 'activity_detached',
    'app_backgrounded_hidden', 'app_backgrounded_paused', 'app_backgrounded_detached',
    'group_invite_deadline', 'group_invite_key_failed', 'group_invite_too_many_frames',
    'group_invite_internal', 'group_join_timeout', 'group_join_full', 'group_join_rejected',
    'android_negotiation_deadline', 'background_start_failed', 'pairing_deadline',
    'channelMissing', 'streamError', 'streamClosed', 'future_skew', 'stale',
    'invalid_fix', 'out_of_order', 'poor_accuracy', 'motion_filter', 'history_rejected',
    'CLIENT_CONNECT_FAILED', 'P2P_CLEANUP_INCOMPLETE', 'P2P_CLEANUP_IN_PROGRESS',
    'SOCKET_FRAME_TOO_LARGE', 'SOCKET_UTF8_INVALID', 'SOCKET_LINE_HANDLER_FAILED',
    'SOCKET_STREAM_ERROR', 'SOCKET_SEND_FAILED', 'SOCKET_NOT_OPEN',
    'SERVER_SOCKET_ERROR', 'SERVER_BIND_FAILED', 'P2P_OWNER_ADDRESS_MISSING',
    'INVALID_GROUP_OWNER_ENDPOINT', 'GROUP_PEER_SOCKET_MISSING', 'ACK_SEND_FAILED',
    'PLATFORM_STREAM_ERROR', 'WIFI_P2P_DISABLED', 'P2P_HOST_UNAVAILABLE',
    'PERMISSION_DENIED', 'CONNECT_PEER_FAILED', 'DISCOVER_PEERS_FAILED', 'INVITE_CLOSED',
    'INVALID_SYNTHETIC_FRAME', 'SELF_PROBE_REJECTED', 'CONFLICTING_SEQ_NONCE',
    'ACK_TARGET_MISMATCH', 'ACK_UNKNOWN_SEQ', 'ACK_NONCE_MISMATCH',
  };

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stopSyntheticExperiment();
    if (_inboundPeerNode == null && _modernGroup && !_syntheticRadio) diagnostics?.endSession();
    _disposed = true;
    _batchEpoch++;
    _platformEventSub?.cancel();
    _platformEventSub = null;
    final group = _groupHost;
    _groupHost = null;
    unawaited(_haltPositionSharing());
    final sessionId = _invalidateRadioSession() ?? _pendingNativeStop;
    if (group != null) unawaited(group.close());
    unawaited(_closeSocket());
    if (sessionId != null && _inboundPeerNode == null) {
      unawaited(_platform.stopAll(sessionId: sessionId, reason: 'controller_disposed').catchError((Object _) {}));
    }
    super.dispose();
  }
}
