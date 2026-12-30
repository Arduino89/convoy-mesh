// Host-only probe. Run in isolation on the stated +54 or +55 tree, with stock
// TestWidgetsFlutterBinding HTTP blocking. Never set HttpOverrides.global.
// No Android, emulator, permission dialog, physical GNSS or network involved.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/main.dart';
import 'package:convoy_mesh/services/convoy_mesh_service.dart';
import 'package:convoy_mesh/services/diagnostic_capture_bridge.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart' as ble;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wifi_direct_offline_lab_test.dart' show FakeWifiDirectPlatformBridge, PairedInMemorySocketTransport;

class _Ble extends ble.ReactiveBlePlatform {
  @override
  Future<void> initialize() async {}
  @override
  Stream<ble.BleStatus> get bleStatusStream => const Stream.empty();
}

class _LocationPlatform extends GeolocatorPlatform {
  final positions = StreamController<Position>.broadcast(sync: true);
  final statuses = StreamController<ServiceStatus>.broadcast(sync: true);
  final requestedSettings = <LocationSettings>[];
  bool serviceEnabled = true;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Stream<ServiceStatus> getServiceStatusStream() => statuses.stream;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    requestedSettings.add(locationSettings!);
    return positions.stream;
  }
}

class _SilentSensors extends SensorsPlatform {
  final events = StreamController<UserAccelerometerEvent>.broadcast();

  @override
  Stream<UserAccelerometerEvent> userAccelerometerEventStream({
    Duration samplingPeriod = SensorInterval.normalInterval,
  }) => events.stream;
}

void main() {
  const baseline = bool.fromEnvironment('BASELINE_54');
  const burst = bool.fromEnvironment('PREVIEW_BURST');
  testWidgets('LAB Home resume Nearby Test log Map synthetic preview (burst=$burst)', (tester) async {
    final originalGps = GeolocatorPlatform.instance;
    final originalImu = SensorsPlatform.instance;
    final originalBle = ble.ReactiveBlePlatform.instance;
    final gps = _LocationPlatform();
    final imu = _SilentSensors();
    GeolocatorPlatform.instance = gps;
    SensorsPlatform.instance = imu;
    ble.ReactiveBlePlatform.instance = _Ble();
    // Match the fonts and design used by outdoor_home_test.dart.
    await tester.runAsync(() async {
      for (final entry in {
        'Manrope': [400, 600, 800],
        'Fraunces': [500, 700],
        'JetBrainsMono': [500, 700],
      }.entries) {
        final loader = FontLoader(entry.key);
        for (final w in entry.value) {
          loader.addFont(rootBundle.load('assets/fonts/${entry.key}-$w.ttf'));
        }
        await loader.load();
      }
      final sdk = Platform.environment['FLUTTER_ROOT'];
      if (sdk != null) {
        final roboto = FontLoader('Roboto');
        for (final face in ['Regular', 'Medium', 'Bold']) {
          final bytes = await File('$sdk/bin/cache/artifacts/material_fonts/Roboto-$face.ttf').readAsBytes();
          roboto.addFont(Future.value(ByteData.sublistView(bytes)));
        }
        await roboto.load();
      }
      final icons = FontLoader('MaterialIcons');
      icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    });
    // Reconstruct from the UI coordinates. Assert hits, not the AVD model.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.reset);
    final directory = Directory.current.createTempSync('.preview-');
    addTearDown(() => directory.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({'my_name': 'Test', 'my_id': 42});
    PackageInfo.setMockInitialValues(
      appName: 'Convoy',
      packageName: 'com.example.convoy_mesh.outdoor',
      version: '0.7.7-outdoor',
      buildNumber: baseline ? '54' : '55',
      buildSignature: '',
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('convoy_mesh/system'),
      (call) async => call.method == 'getDeviceCapabilities'
          ? {'sdkInt': 35}
          : call.method == 'getDiagnosticDirectory'
          ? directory.path
          : null,
    );
    final requests = <List<Object?>>[];
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/permissions/methods'), (
      call,
    ) async {
      if (call.method != 'requestPermissions') return 1;
      requests.add(List<Object?>.of(call.arguments as List));
      return {for (final value in call.arguments as List) value: 1};
    });
    final bridge = FakeWifiDirectPlatformBridge();
    bridge.environment = bridge.environment.copyWith(sdkInt: 35, locationServiceEnabled: false);
    Timer? timer;
    runZoned(
      () => DiagnosticCaptureBridge.instance.attach(),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (s, parent, zone, duration, callback) {
          timer = parent.createPeriodicTimer(zone, duration, callback);
          return timer!;
        },
      ),
    );
    final recorder = DiagnosticRecorder.instance;
    final loc = LocationFusionService.instance;
    final mesh = ConvoyMeshService.instance;
    // Subscription cancellation and real file I/O complete outside FakeAsync.
    // Yield and pump both loops, leaving the normal recorder timer in control.
    Future<void> wait([int milliseconds = 600]) async {
      for (int i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
        await tester.pump();
      }
      await tester.pump();
      await tester.pump(Duration(milliseconds: milliseconds));
      await tester.pump();
    }

    Future<void> tap(Finder f, double x, double y) async {
      final target = f.hitTestable().first;
      expect(target, findsOneWidget, reason: 'tapped element');

      expect(tester.getRect(target).contains(Offset(x, y)), isTrue);
      await tester.tapAt(Offset(x, y));
      await wait();
    }

    Future<void> tab(String name, double x) => tap(find.bySemanticsLabel(name), x, 581);
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildConvoyTheme(DesignPresets.outdoorPremium),
          home: AppShell(
            wifiDirectIntegrated: true,
            sharedOuting: true,
            wifiLabControllerFactory: () => WifiDirectLabController(
              platform: bridge,
              socketTransport: PairedInMemorySocketTransport.createPair().$1,
              positionTransportEnabled: true,
            ),
          ),
        ),
      );
      await wait(3000);

      expect(loc.hasActivePositionStream, true);
      expect(recorder.isPersistent, true);
      await tab('Test log', 257);
      gps.serviceEnabled = false;
      gps.statuses.add(ServiceStatus.disabled);
      await wait();
      await tap(find.byKey(const Key('diag-open-wifi-lab-btn')), 248, 52);
      await wait(3000);

      expect(find.text('Convoy Wi-Fi Direct LAB'), findsOneWidget);
      expect(gps.positions.hasListener, false);
      gps.serviceEnabled = true;
      bridge.environment = bridge.environment.copyWith(locationServiceEnabled: true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await wait(2000);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait();
      await tap(find.byKey(const Key('wfd_return_to_outdoor')), 28, 52);
      await wait(3000);

      expect(find.text('Attendo modalità Vicini'), findsOneWidget);
      await tab('Radar BLE', 62);
      await tap(find.text('Attiva Vicini Bluetooth'), 160, 110);
      await tab('Test log', 257);
      expect(mesh.isRunning, true);
      await tap(find.text('Avvia registrazione diagnostica • max 4 min'), 160, 428);
      await wait(2000);
      expect(recorder.isActive, true);
      await tab('Mappa', 160);
      final locate = find.bySemanticsLabel('Posizione non agganciata • tocca per localizzarti');
      expect(locate, findsOneWidget);
      final previous = gps.requestedSettings.length;
      expect(tester.getCenter(locate), const Offset(101, 392));
      expect(gps.positions.hasListener, false);
      final grantsBefore = requests.length;
      await tap(locate, 101, 392);
      expect(requests.length, grantsBefore + 1);
      expect(requests.last, [5]);
      expect(gps.requestedSettings.length, previous + 1);
      expect(gps.positions.hasListener, true);
      // App singleton uses DateTime.now(), not the widget clock. Four
      // provider callbacks, spaced by 5s or compressed within <8s.
      final stamps = <DateTime>[];
      for (int i = 0; i < 4; i++) {
        stamps.add(DateTime.now());
        gps.positions.add(
          Position(
            latitude: 45,
            longitude: 10,
            timestamp: stamps.last,
            accuracy: 3,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 0,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
            isMocked: true,
          ),
        );
        for (int tick = 0; tick < 5; tick++) {
          if (!burst) await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
          await wait(1000);
        }
      }
      final span = stamps.last.difference(stamps.first);
      expect(
        span,
        burst ? lessThan(const Duration(seconds: 8)) : greaterThanOrEqualTo(const Duration(seconds: 15)),
      );
      expect(recorder.isActive, true);
      expect(recorder.storageError, isNull);
      final file = directory.listSync().whereType<File>().singleWhere(
        (e) => e.path.endsWith('.jsonl') && e.path.contains('convoy-test-'),
      );
      final rows = LineSplitter.split(file.readAsStringSync()).map((e) => jsonDecode(e) as Map).toList();
      final fixes = rows
          .where((r) => r['category'] == 'gps' && r['event'] == 'fix')
          .map((r) => r['data'])
          .toList();
      expect(rows.where((r) => r['category'] == 'gps' && r['event'] == 'position_request'), hasLength(1));
      expect(fixes.length, 4);
      final start = rows.singleWhere((r) => r['category'] == 'session' && r['event'] == 'start')['data'];
      expect(start['app_version'], baseline ? '0.7.7-outdoor+54' : '0.7.7-outdoor+55');
      expect(
        start['build_commit'],
        baseline ? '0211d69415c87ea210d38f5401e336541ff8e6f4' : '7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa',
      );
      expect(rows.any((r) => r['category'] == 'session' && r['event'] == 'stop'), false);
      final snapshots = rows
          .where((r) => r['category'] == 'runtime' && r['event'] == 'snapshot')
          .map((r) => r['data'])
          .toList();
      expect(snapshots, isNotEmpty);
      expect(
        snapshots.every(
          (r) =>
              r['outing_active'] == false && r['foreground_service'] == false && r['local_trail_points'] == 0,
        ),
        true,
      );

      expect(fixes.map((r) => r['fresh']), burst ? [false, false, false, false] : [false, false, true, true]);
      expect(
        fixes.map((r) => r['decision']).take(3),
        burst ? ['acquiring', 'acquiring', 'acquiring'] : ['acquiring', 'acquiring', 'acquired'],
      );
      expect(
        fixes.every(
          (r) => r['record_track'] == false && r['track_added'] == false && r['track_points_total'] == 0,
        ),
        true,
      );
      debugPrint(
        'preview: burst=$burst requests=1 fixes=4 fresh=${fixes.where((r) => r['fresh'] == true).length} no-track active-read',
      );
    } finally {
      timer?.cancel();
      recorder.stop();
      await tester.pumpWidget(const SizedBox.shrink());

      await mesh.disposeService();

      final done = loc.disposeService();
      await wait(1000);
      await done;

      await gps.positions.close();
      await gps.statuses.close();
      await imu.events.close();
      GeolocatorPlatform.instance = originalGps;
      SensorsPlatform.instance = originalImu;
      ble.ReactiveBlePlatform.instance = originalBle;
    }
  });
}
