import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:permission_handler/permission_handler.dart' as ph;

import 'ble/ble_page.dart';
import 'design/design_controller.dart';
import 'design/design_theme.dart';
import 'design/design_tokens.dart';
import 'design/shared_group.dart';
import 'design/shell/designed_app_shell.dart';
import 'ledger/outing_archive.dart';
import 'ledger/shared_outing_controller.dart';
import 'ledger/shared_outing_panel.dart';
import 'pages/diagnostic_page.dart';
import 'pages/map_page.dart';
import 'services/app_lifecycle_coordinator.dart';
import 'services/background_runtime_service.dart';
import 'services/convoy_mesh_service.dart';
import 'services/diagnostic_capture_bridge.dart';
import 'services/beta_diagnostics.dart';
import 'services/diagnostic_recorder.dart';
import 'services/location_fusion_service.dart';
import 'wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'wifi_direct_lab/wifi_direct_lab_page.dart';

/// Compile-time flag isolating the Wi-Fi Direct Offline Lab from Outdoor +20.
/// When true, `AppShell._boot`, `ConvoyMeshService.startNearby()`, and
/// `BackgroundRuntimeService` are never mounted or started.
const bool kConvoyWifiDirectLab =
    bool.fromEnvironment('CONVOY_WIFI_DIRECT_LAB');

/// Integrate the synthetic-only LAB inside the existing Outdoor application.
/// This flag is enabled solely on the isolated Wi-Fi experiment branch.
const bool kConvoyWifiDirectIntegrated =
    bool.fromEnvironment('CONVOY_WIFI_DIRECT_LAB_INTEGRATED');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    kConvoyWifiDirectLab
        ? const WifiDirectOfflineLabApp()
        : const ConvoyMeshApp(),
  );
}

class ConvoyMeshApp extends StatelessWidget {
  const ConvoyMeshApp({super.key});

  @override
  Widget build(BuildContext context) {
    final design = DesignDirectionController.instance;
    return AnimatedBuilder(
      animation: design,
      builder: (context, _) {
        final tokens = design.activeTokens;
        final theme = tokens == null
            ? ThemeData(
                colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey),
                useMaterial3: true,
              )
            : buildConvoyTheme(tokens);
        return MaterialApp(
          title: 'Convoy Mesh',
          debugShowCheckedModeBanner: false,
          theme: theme,
          themeAnimationDuration: Duration.zero,
          home: const AppShell(),
        );
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.wifiDirectIntegrated = kConvoyWifiDirectIntegrated,
    this.wifiLabControllerFactory,
    this.sharedOuting = sharedOutingEnabled,
  });

  final bool wifiDirectIntegrated;
  final bool sharedOuting;
  final WifiDirectLabController Function()? wifiLabControllerFactory;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  final _runtime = BackgroundRuntimeService.instance;
  final _mesh = ConvoyMeshService.instance;
  int _index = 0;
  bool _busy = false;
  bool _wifiLabActive = false;
  bool _wifiLabSwitching = false;
  bool _wifiLabRouteOpen = false;
  bool _usingShared = false;
  bool _nearbyChosen = false;
  SharedOutingController? _shared;
  WifiDirectLabController? _wifiLab;
  ({bool canSharePosition, String status})? _retainedLabView;

  ({bool canSharePosition, String status}) _labView(WifiDirectLabController controller) => (
    canSharePosition: controller.canSharePosition,
    status: controller.canSharePosition ? controller.backgroundStatus : 'BLE e GPS sospesi',
  );
  Future<void>? _nearbyStartup;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DiagnosticCaptureBridge.instance.attach();
    _runtime.addListener(_changed);
    if (widget.sharedOuting) {
      _shared = SharedOutingController(runtimePulse: _runtime.pulse,
          readLiveFix: () => LocationFusionService.instance.liveOutingFix,
          diagnostics: P9Diagnostics(BetaDiagnostics.instance, DiagnosticRecorder.instance))
        ..onWithdrawalContactEnded = () {
          unawaited(_stopOuting());
        }
        ..addListener(_changed);
    }
    _runtime.onUnlock = () async {
      if (!_usingShared) await _mesh.refreshNow(reason: 'screen_unlocked');
    };
    _runtime.onStopped = () async {
      AppLifecycleCoordinator.instance.runtimeActive = false;
      if (_usingShared) {
        await _finishSharedOuting();
      } else {
        await _mesh.stopOuting();
      }
      // Diagnostic recording is independent from outing lifetime. Keep it
      // running so one test can span Nearby -> Outing -> Nearby transitions.
      await DiagnosticRecorder.instance.flush();
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _ensureNearby();
      } else {
        await _mesh.disposeService();
      }
      if (mounted) setState(() => _error = _runtime.lastError);
    };
    unawaited(_boot());
  }

  void _changed() {
    if (mounted) {
      _updateSharedProjection();
      setState(() {});
    }
  }

  void _updateSharedProjection([AppLifecycleState? state]) {
    _shared?.setProjectionVisible(
      (_index == 1 || (_usingShared && _index == 0 && DesignDirectionController.instance.activeTokens != null)) && !_wifiLabActive && !_wifiLabSwitching &&
      (_usingShared || !_runtime.isRunning) &&
      (state ?? WidgetsBinding.instance.lifecycleState) == AppLifecycleState.resumed,
    );
  }

  void _selectPage(int index) {
    setState(() => _index = index);
    _updateSharedProjection();
  }

  Future<void> _boot() async {
    unawaited(DesignDirectionController.instance.load());
    await DiagnosticRecorder.loadInstalledVersion();
    if (widget.wifiDirectIntegrated && const bool.fromEnvironment('CONVOY_WIFI_DIRECT_POSITIONS')) {
      unawaited(BetaDiagnostics.instance.initialize());
    }
    await DiagnosticRecorder.instance.initialize();
    final shared = _shared;
    if (shared != null && !shared.active) {
      unawaited(_mesh.sharedNamePreference().then<void>((_) {}, onError: (Object _) {}));
      unawaited(shared.restore().catchError((Object _) {}));
    }
    if (outingArchiveEnabled) {
      unawaited(LocationFusionService.instance.restoreOutingArchive());
    }
    // On first use the warm-up used to check before Android granted access
    // and never start. Wait for the existing prompt and foreground return.
    if (shared != null && !_nearbyChosen && mounted && !_busy &&
        !_usingShared && !_wifiLabActive && !_wifiLabSwitching &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      try {
        await _runtime.refreshCapabilities();
        if (mounted && !_busy && !_usingShared && !_nearbyChosen &&
            !_wifiLabActive && !_wifiLabSwitching &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          final grant = await ph.Permission.locationWhenInUse.request();
          if (!grant.isGranted ||
              !await WifiDirectLabController.waitForPermissionForeground()) {
            return;
          }
        }
      } on PlatformException {
        // Explicit map/outing actions check permission again.
        return;
      }
    }
    if (widget.wifiDirectIntegrated && mounted) {
      unawaited(LocationFusionService.instance.warmUpForeground(
        stillAllowed: () => mounted && !_busy && !_runtime.isRunning &&
            !_wifiLabActive && !_wifiLabSwitching && !_usingShared &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      ).catchError((Object _) {}));
    }
    if (mounted) await _ensureNearby();
  }

  /// Foreground lobby: nearby people are visible as soon as both apps are open.
  /// It advertises identity/presence only; GPS/background begin with an outing.
  Future<void> _ensureNearby({bool afterLab = false}) async {
    // A P9 user can stay on Wi-Fi for the entire session, including resume.
    if (_shared != null && !_nearbyChosen) return;
    // Resume/permission callbacks must never restart BLE during a Wi-Fi LAB.
    if (_usingShared || _wifiLabActive || (_wifiLabSwitching && !afterLab)) return;
    try {
      final shared = _shared;
      if (shared != null && !shared.radioReleased && !await shared.confirmRadioReleased()) {
        if (mounted) setState(() => _error = 'Android deve ancora rilasciare Wi-Fi Direct.');
        return;
      }
      await _runtime.refreshCapabilities();
      final sdk = _runtime.sdkInt ?? 31;
      if (sdk >= 31) {
        final permissions = await [
          ph.Permission.bluetoothScan,
          ph.Permission.bluetoothConnect,
          ph.Permission.bluetoothAdvertise,
        ].request();
        if (permissions.values.any((v) => !v.isGranted)) {
          throw StateError('Concedi il permesso Dispositivi vicini.');
        }
      }

      // Convoy deliberately uses BLE observations as proximity/location
      // evidence, so the manifest does not claim neverForLocation. Request the
      // matching location permission even in Nearby; this does NOT start GPS
      // tracking or the foreground service. It also makes clean installs behave
      // like devices that previously granted location through an outing.
      final location = await ph.Permission.locationWhenInUse.request();
      if (!location.isGranted) {
        throw StateError(
          'Concedi il permesso Posizione per trovare dispositivi Convoy vicini. '
          'In modalità Vicini non viene avviato il tracking GPS continuo.',
        );
      }

      if (!mounted || _usingShared || _wifiLabActive || (_wifiLabSwitching && !afterLab) ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      if (!_mesh.isRunning) {
        final startup = _nearbyStartup ??= _mesh.startNearby();
        try {
          await startup;
        } finally {
          if (identical(_nearbyStartup, startup)) _nearbyStartup = null;
        }
      }
      if (!mounted || _usingShared || _wifiLabActive || (_wifiLabSwitching && !afterLab)) return;
      await _mesh.refreshNow(reason: 'app_open_nearby');
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  // The shell owns the foreground session and the BLE/GPS exclusion, even
  // when the LAB route is popped and the user is browsing another tab.
  Future<void> _openWifiLab() async {
    if (!widget.wifiDirectIntegrated || _wifiLabRouteOpen || _wifiLabSwitching || _busy ||
        (_wifiLab == null && _index != 2)) {
      return;
    }
    if (_usingShared) return;
    if (_runtime.isRunning || DiagnosticRecorder.instance.isActive) {
      setState(() => _error =
          'Termina uscita e registrazione Test log prima del Wi-Fi Direct LAB.');
      return;
    }
    final shared = _shared;
    if (shared != null && !shared.radioReleased && !await shared.confirmRadioReleased()) return;
    if (!mounted) return;
    if (_wifiLab == null) {
      setState(() {
        _wifiLabSwitching = true;
        _error = null;
      });
      try {
        // A Nearby startup which has already passed its guard must settle
        // before releasing resources and arming the Wi-Fi session.
        await _nearbyStartup?.catchError((Object _) {});
        await _mesh.disposeService();
        await LocationFusionService.instance.disposeService();
        if (!mounted) return;
        if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
            _runtime.isRunning || DiagnosticRecorder.instance.isActive) {
          return;
        }
        final factory = widget.wifiLabControllerFactory;
        final name = factory == null
            ? await _mesh.storedDisplayName().onError<Exception>((_, _) => null)
            : null;
        if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
        _wifiLab = factory?.call() ?? WifiDirectLabController(
          groupDisplayName: name,
          diagnostics: const bool.fromEnvironment('CONVOY_WIFI_DIRECT_POSITIONS')
              ? BetaDiagnostics.instance : null,
        );
        _wifiLab!.addListener(_wifiLabChanged);
        _wifiLabActive = true;
      } catch (_) {
        if (mounted) setState(() => _error = 'Impossibile preparare il Wi-Fi Direct LAB.');
      } finally {
        if (mounted) {
          setState(() => _wifiLabSwitching = false);
          if (!_wifiLabActive && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
            unawaited(_ensureNearby());
          }
        }
      }
    }
    final controller = _wifiLab;
    if (!mounted || controller == null) return;
    setState(() => _wifiLabRouteOpen = true);
    var retain = false;
    try {
      final route = MaterialPageRoute<bool>(
        builder: (_) => WifiDirectLabPage(
          controller: controller,
          integratedMode: true,
          shellOwnsSession: true,
        ),
        settings: const RouteSettings(name: '/wifi-direct-lab'),
      );
      await Navigator.of(context).push(route);
      retain = controller.isBackgroundLab || controller.isGroupFormed;
      if (retain && mounted && identical(_wifiLab, controller) && controller.canSharePosition) {
        setState(() => _index = 1);
      }
      // Keep navigation and controller disposal guarded until the popped
      // route unmounts. The retained map can render under the transition.
      await route.completed;
    } finally {
      _wifiLabRouteOpen = false;
      if (mounted && identical(_wifiLab, controller)) {
        if (retain && (controller.isGroupFormed || controller.isBackgroundLab)) {
          setState(() {
            _retainedLabView = _labView(controller);
          });
        } else {
          await _endWifiLab('return_to_outdoor');
        }
      }
    }
  }

  void _wifiLabChanged() {
    final controller = _wifiLab;
    if (!mounted || controller == null || _wifiLabRouteOpen || _wifiLabSwitching) return;
    if (controller.stopIncomplete) {
      setState(() {});
      return;
    }
    if (controller.radioOperationPending) return;
    if (!controller.isGroupFormed && !controller.isBackgroundLab) {
      unawaited(_endWifiLab('retained_group_ended'));
      return;
    }
    final view = _labView(controller);
    if (view != _retainedLabView) setState(() => _retainedLabView = view);
  }

  Future<void> _endWifiLab(String reason) async {
    final controller = _wifiLab;
    if (controller == null || _wifiLabSwitching) return;
    setState(() => _wifiLabSwitching = true);
    try {
      await controller.stopAll(reason: reason);
      if (!mounted || controller.stopIncomplete) return;
      controller.removeListener(_wifiLabChanged);
      controller.dispose();
      setState(() {
        _wifiLab = null;
        _retainedLabView = null;
        _wifiLabActive = false;
      });
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _ensureNearby(afterLab: true);
      }
    } finally {
      if (mounted) setState(() => _wifiLabSwitching = false);
    }
  }

  Future<void> _startOuting([SharedOutingStart? shortcut]) async {
    if (_busy || _wifiLabActive || _wifiLabSwitching || _runtime.isRunning) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final shared = _shared;
      if (shared != null) {
        final profile = await _mesh.sharedNamePreference()
            .onError<Exception>((_, _) => (name: null, visible: null));
        if (!mounted) return;
        final name = SharedOutingController.checkedName(profile.name);
        final choice = await chooseOuting(context,
          shortcut: shortcut,
          displayName: name,
          nameVisible: profile.visible,
          canResume: shared.canResume,
          canDeliverWithdrawal: shared.canDeliverWithdrawal,
        );
        if (!mounted || choice == null) return;
        if (choice.mode != null) {
          if (name != null && !(shared.canDeliverWithdrawal && choice.mode == SharedOutingStart.resume)) {
            await _mesh.rememberSharedNameVisibility(choice.displayName != null)
                .onError<Exception>((_, _) {});
            if (!mounted) return;
          }
          await _startSharedOuting(shared, choice);
          return;
        }
      }
      _nearbyChosen = true; // Explicit BLE outing.
      await _ensureNearby();
      final location = await ph.Permission.locationWhenInUse.request();
      if (!location.isGranted) {
        throw StateError('Concedi il permesso Posizione nelle impostazioni app.');
      }
      final sdk = _runtime.sdkInt ?? 31;
      if (sdk >= 31) {
        final permissions = await [
          ph.Permission.bluetoothScan,
          ph.Permission.bluetoothConnect,
          ph.Permission.bluetoothAdvertise,
        ].request();
        if (permissions.values.any((v) => !v.isGranted)) {
          throw StateError('Concedi il permesso Dispositivi vicini.');
        }
      }
      if (sdk >= 33) await ph.Permission.notification.request();
      var keepArchive = false;
      if (outingArchiveEnabled && mounted) {
        keepArchive = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Conservare questa uscita?'),
            content: const Text(
              'Puoi conservare la tua traccia in un archivio cifrato su questo telefono '
              'anche dopo Termina uscita. La sincronizzazione del registro è disattivata.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Solo per questa sessione'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Conserva sul telefono'),
              ),
            ],
          ),
        ) ?? false;
      }
      if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        throw StateError('Torna in Convoy Mesh e premi Avvia uscita.');
      }

      // Promote an existing foreground GPS preview without restarting its
      // provider/filter. LocationFusionService starts a new trail at promotion.
      await _mesh.startOuting(keepArchive: keepArchive);
      await _runtime.start();
      if (!_runtime.isRunning) {
        throw StateError(_runtime.lastError ?? 'Runtime non attivo');
      }
      AppLifecycleCoordinator.instance.runtimeActive = true;
      await _mesh.refreshNow(reason: 'outing_started');
    } catch (e) {
      AppLifecycleCoordinator.instance.runtimeActive = false;
      if (_usingShared) {
        _shared?.failedStartup();
        await _finishSharedOuting();
      } else {
        await _mesh.stopOuting();
      }
      await _runtime.stop();
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startSharedOuting(SharedOutingController shared, SharedOutingChoice choice) async {
    _usingShared = true; // Guard resume callbacks before any permission dialog.
    shared.beginDiagnostics();
    final loc = LocationFusionService.instance;
    await _nearbyStartup?.catchError((Object _) {});
    await _mesh.disposeService();
    final location = await ph.Permission.locationWhenInUse.request();
    if (!location.isGranted) {
      shared.diagnostics?.count(P9Metric.permissionDenied);
      throw StateError('Concedi il permesso Posizione.');
    }
    if (!await shared.requestPermission()) {
      shared.diagnostics?.count(P9Metric.radioError);
      throw StateError('Wi-Fi Direct non disponibile o permesso Dispositivi vicini non concesso.');
    }
    if ((_runtime.sdkInt ?? 33) >= 33) await ph.Permission.notification.request();
    if (!await WifiDirectLabController.waitForPermissionForeground() ||
        !mounted || !_usingShared || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      throw StateError('Torna in Convoy Mesh per avviare l’uscita.');
    }
    await _runtime.start();
    if (!_runtime.isRunning) throw StateError(_runtime.lastError ?? 'Runtime non attivo');
    await shared.start(choice.mode!, choice.flags, room: choice.room, displayName: choice.displayName);
    if (!_runtime.isRunning || !_usingShared || !mounted || shared.deliveringWithdrawal) return;
    loc.onP9Fix = (age, fresh) {
      shared.diagnostics?.count(P9Metric.gps);
      if (fresh) shared.diagnostics?.count(P9Metric.gpsFresh);
      shared.diagnostics?.gauge(P9Metric.gpsAgeMs, age);
    };
    loc.onAcceptedOutingPoint = shared.capture;
    await loc.startOuting();
  }

  Future<void> _finishSharedOuting({bool keepGpsPreview = false}) async {
    final loc = LocationFusionService.instance;
    loc.onP9Fix = null;
    loc.onAcceptedOutingPoint = null;
    await _shared?.stop();
    await loc.finishOuting(keepPreview: keepGpsPreview);
    _usingShared = false;
  }

  Future<void> _withdrawSharedConsent() async {
    if (_busy || !_usingShared) return;
    try {
      await _shared?.withdraw();
    } catch (_) {
      if (mounted) setState(() => _error = 'Ritiro del consenso da riprovare.');
      return;
    }
    await _stopOuting();
  }

  Future<void> _stopOuting() async {
    if (_busy || _wifiLabActive || _wifiLabSwitching) return;
    setState(() => _busy = true);
    AppLifecycleCoordinator.instance.runtimeActive = false;
    // Do not stop an active diagnostic session when the outing ends.
    // The user owns the test session explicitly from the Test log page.
    await DiagnosticRecorder.instance.flush();
    // Only a visible, foreground map owns GPS preview after Outing.
    // Nearby and Test log never silently start continuous GPS tracking.
    final keepMapPreview = _index == 1 &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_usingShared) {
      await _finishSharedOuting(keepGpsPreview: keepMapPreview);
    } else {
      await _mesh.stopOuting(keepGpsPreview: keepMapPreview);
    }
    await _runtime.stop();
    // Deliberately keep foreground nearby discovery alive.
    await _ensureNearby();
    if (mounted) setState(() => _busy = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _shared?.clearDirect();
    _updateSharedProjection(state);
    unawaited(AppLifecycleCoordinator.instance.onStateChanged(state));
    if (widget.wifiDirectIntegrated && const bool.fromEnvironment('CONVOY_WIFI_DIRECT_POSITIONS')) {
      final diagnostics = BetaDiagnostics.instance;
      if (_usingShared && (state == AppLifecycleState.resumed || state == AppLifecycleState.paused)) {
        _shared?.diagnostics?.count(state == AppLifecycleState.resumed ? P9Metric.resumed : P9Metric.background);
      }
      final power = diagnostics.observeAndroidState(state.name);
      if (state == AppLifecycleState.resumed) unawaited(diagnostics.sync());
      if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
        unawaited(power.then((_) => diagnostics.flush()));
      }
    }
    if (_wifiLabActive || _wifiLabSwitching) {
      final controller = _wifiLab;
      final background = state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused || state == AppLifecycleState.detached;
      if (controller != null && !_wifiLabSwitching) {
        if (background && !_wifiLabRouteOpen && !controller.isBackgroundLab) {
          unawaited(_endWifiLab('app_backgrounded_${state.name}'));
        } else {
          unawaited(controller.onAppLifecycleStateChanged(state));
        }
      }
      if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
        unawaited(DiagnosticRecorder.instance.flush());
      }
      return;
    }
    if (state == AppLifecycleState.resumed && !_runtime.isRunning && !_usingShared) {
      unawaited(_ensureNearby());
    }
    if ((state == AppLifecycleState.hidden || state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) && !_runtime.isRunning && !_usingShared) {
      // Nearby + map GPS preview are foreground-only. No outing means no
      // background BLE/GPS cost and no foreground service.
      unawaited(LocationFusionService.instance.disposeService());
      unawaited(_mesh.disposeService());
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(DiagnosticRecorder.instance.flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _runtime.removeListener(_changed);
    _runtime.onUnlock = null;
    _runtime.onStopped = null;
    _wifiLab?.removeListener(_wifiLabChanged);
    _wifiLab?.dispose();
    if (_usingShared) LocationFusionService.instance.onAcceptedOutingPoint = null;
    _shared?.removeListener(_changed);
    _shared?.dispose();
    AppLifecycleCoordinator.instance.dispose();
    super.dispose();
  }

  Widget _pausedLiveTab(String title) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('Per usare BLE o GPS, ferma il Wi-Fi Direct LAB.'),
      ),
    ),
  );

  Widget _outingActions(ConvoyDesignTokens? t) {
    final style = t?.body(13, weight: FontWeight.w800);
    Widget action(String label, SharedOutingStart mode) => Expanded(
      child: FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          textStyle: style,
        ),
        onPressed: _busy ? null : () => _startOuting(mode),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            action('Crea gruppo Wi-Fi', SharedOutingStart.create),
            const SizedBox(width: 8),
            action('Richiedi ingresso', SharedOutingStart.join),
          ],
        ),
        if (!_nearbyChosen)
          TextButton.icon(
            icon: const Icon(Icons.bluetooth, size: 18),
            label: const Text('Attiva Vicini Bluetooth'),
            onPressed: _busy ? null : () {
              setState(() => _nearbyChosen = true);
              unawaited(_ensureNearby());
            },
          )
        else
          const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ConvoyDesignTokens.maybeOf(context);
    final shared = _shared;
    return Scaffold(
      body: Column(
        children: [
          if (_usingShared && shared != null && tokens!=null && _index!=0)
            AnimatedBuilder(animation:shared,builder:(context,_)=>shared.sas==null && shared.room==null && !shared.awaitingInvite
              ? const SizedBox.shrink()
              : SafeArea(bottom:false,child:ListTile(
                  leading:const Icon(Icons.verified_user_outlined),
                  title:Text(shared.sas!=null?'Verifica visiva':'Invito al gruppo'),
                  trailing:const Icon(Icons.chevron_right),onTap:()=>_selectPage(0)))),
          if (_usingShared && shared != null && tokens==null)
            SafeArea(
              bottom: false,
              child: SharedOutingPanel(outing: shared, onWithdraw: _withdrawSharedConsent),
            ),
          if (_wifiLabActive && !_wifiLabRouteOpen)
            SafeArea(
              bottom: false,
              child: Material(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: ListTile(
                  title: const Text('Wi-Fi Direct LAB attivo'),
                  subtitle: Text(_wifiLab?.stopIncomplete == true
                      ? 'Chiusura Wi-Fi Direct da confermare · premi Stop per riprovare'
                      : _retainedLabView?.status ?? 'BLE e GPS sospesi'),
                  onTap: _openWifiLab,
                  trailing: TextButton(
                    key: const Key('wfd_retained_stop'),
                    onPressed: _wifiLabSwitching ? null : () => _endWifiLab('manual_stop'),
                    child: Text(_wifiLab?.isBackgroundLab == true && _wifiLab?.isOrganizer == false
                        ? 'Lascia il gruppo' : 'Stop LAB'),
                  ),
                ),
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _index,
              // Keep available tabs mounted and mute their hidden animations.
              // During the LAB, replace the radio-owning tabs with placeholders.
              children: [
                TickerMode(
                  enabled: _index == 0,
                  child: _wifiLabActive || _wifiLabSwitching
                      ? _pausedLiveTab('Radar BLE')
                      : _usingShared
                          ? tokens!=null && shared!=null
                              ? SharedGroup(outing:shared,onWithdraw:_withdrawSharedConsent,tokens:tokens)
                              : Center(child: SingleChildScrollView(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(children: [
                                    const Text('Uscita condivisa · Wi-Fi Direct'),
                                    if (shared != null) SharedParticipants(shared),
                                  ]),
                                ))
                          : BlePage(
                              outingActions: shared != null && !_runtime.isRunning
                                  ? _outingActions(tokens)
                                  : null,
                            ),
                ),
                TickerMode(
                  enabled: _index == 1,
                  child: _wifiLabActive || _wifiLabSwitching
                      ? _wifiLab?.canSharePosition == true
                          ? MapPage(
                              key: const Key('wifi_position_map'),
                              wifiLab: _wifiLab,
                              wifiMapVisible: _index == 1 && !_wifiLabRouteOpen,
                            )
                          : _pausedLiveTab('Mappa')
                      : MapPage(sharedOuting: _usingShared || !_runtime.isRunning ? shared : null),
                ),
                TickerMode(
                  enabled: _index == 2,
                  child: DiagnosticPage(
                    allowRecording: !_wifiLabActive && !_wifiLabSwitching,
                    onOpenWifiDirectLab:
                        widget.wifiDirectIntegrated ? _openWifiLab : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: tokens != null
          ? DesignedBottomDock(
              tokens: tokens,
              selectedIndex: _index,
              onSelectIndex: _selectPage,
              sharedMode: _usingShared,
              outingActive: _runtime.isRunning,
              busy: _busy || _wifiLabActive || _wifiLabSwitching,
              error: _error,
              onToggleOuting: _runtime.isRunning ? _stopOuting : _startOuting,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy || _wifiLabActive || _wifiLabSwitching
                          ? null
                          : _runtime.isRunning
                              ? _stopOuting
                              : _startOuting,
                      icon: Icon(
                        _runtime.isRunning
                            ? Icons.stop_circle_outlined
                            : Icons.play_circle_outline,
                      ),
                      label: Text(
                        _busy
                            ? 'Preparazione…'
                            : _runtime.isRunning
                                ? 'Uscita attiva • Termina uscita'
                                : 'Avvia uscita',
                      ),
                    ),
                  ),
                ),
                NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: _selectPage,
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.radar), label: 'Radar BLE'),
                    NavigationDestination(icon: Icon(Icons.map), label: 'Mappa'),
                    NavigationDestination(icon: Icon(Icons.bug_report_outlined), label: 'Test log'),
                  ],
                ),
              ],
            ),
    );
  }
}
