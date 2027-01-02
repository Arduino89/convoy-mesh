// Host-only B2 probe for the actual AppShell and controller. No native
// network, radio, sensors, permission grants or external sockets.
// Copy next to render_design_previews_test.dart in a disposable source checkout.
import 'dart:async';
import 'dart:io';

import 'package:convoy_mesh/main.dart';
import 'package:convoy_mesh/pages/map_page.dart';
import 'package:convoy_mesh/services/diagnostic_capture_bridge.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'render_design_previews_test.dart' show loadPreviewFonts;

class _NoFix extends GeolocatorPlatform {
  final fixes = StreamController<Position>.broadcast(sync: true);
  final status = StreamController<ServiceStatus>.broadcast(sync: true);
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => status.stream;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      fixes.stream;
}

class _Still extends SensorsPlatform {
  final events = StreamController<UserAccelerometerEvent>.broadcast(sync: true);
  @override
  Stream<UserAccelerometerEvent> userAccelerometerEventStream({
    Duration samplingPeriod = SensorInterval.normalInterval,
  }) => events.stream;
}

class _Wire implements Socket {
  final packets = StreamController<Uint8List>();
  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => packets.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  bool setOption(SocketOption option, bool enabled) => true;
  @override
  void destroy() => packets.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('B2 AppShell / request entry / confirmation / map / resume', (
    t,
  ) async {
    await t.runAsync(loadPreviewFonts);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 918);
    addTearDown(t.view.reset);
    final gps = GeolocatorPlatform.instance;
    final imu = SensorsPlatform.instance;
    final noFix = _NoFix();
    final still = _Still();
    GeolocatorPlatform.instance = noFix;
    SensorsPlatform.instance = still;
    addTearDown(() {
      GeolocatorPlatform.instance = gps;
      SensorsPlatform.instance = imu;
    });
    SharedPreferences.setMockInitialValues({'my_name': 'Tester'});
    PackageInfo.setMockInitialValues(
      appName: 'Convoy',
      packageName: 'test',
      version: '0.7.7-outdoor',
      buildNumber: '55',
      buildSignature: '',
    );
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final m = t.binding.defaultBinaryMessenger;
    void mock(String channel, Future<Object?> Function(MethodCall) f) {
      m.setMockMethodCallHandler(MethodChannel(channel), f);
    }

    mock(
      'convoy_mesh/system',
      (c) async => switch (c.method) {
        'getDeviceCapabilities' => {'sdkInt': 35},
        'startForegroundRuntime' ||
        'runtimePulse' ||
        'isForegroundRuntimeRunning' ||
        'stopForegroundRuntime' => true,
        _ => null,
      },
    );
    final permissions = <Object?>[];
    mock('flutter.baseflow.com/permissions/methods', (c) async {
      if (c.method != 'requestPermissions') return 1;
      final list = c.arguments as List;
      permissions.addAll(list);
      return {for (final p in list) p: 1};
    });
    late MockStreamHandlerEventSink radio;
    m.setMockStreamHandler(
      const EventChannel('convoy_mesh/wifi_direct_lab_events'),
      MockStreamHandler.inline(
        onListen: (_, s) {
          radio = s;
        },
      ),
    );
    mock('convoy_mesh/wifi_direct_lab', (c) async {
      switch (c.method) {
        case 'requestRequiredPermission':
          return {
            'requiredRuntimePermissionGranted': true,
            'wifiDirectFeatureSupported': true,
            'wifiP2pServiceAvailable': true,
          };
        case 'startSharedOutingRadio':
        case 'stopAll':
          return true;
        case 'discoverPeers':
          radio.success({
            'type': 'peers_updated',
            'session_id': c.arguments['sessionId'],
            'peers': [
              {'peer_id': 'fake', 'group_hint': 'inv-31'},
            ],
          });
          return {};
        case 'connectPeer':
          radio.success({
            'type': 'group_formed',
            'session_id': c.arguments['sessionId'],
            'role': 'client',
            'group_owner_host': '127.0.0.1',
          });
          return {};
        default:
          return null;
      }
    });
    const silent = bool.fromEnvironment('B2_SILENT_EXPIRY');
    int? lon = 80000000;
    final calls = <String>[];
    mock('convoy_mesh/shared_outing', (c) async {
      calls.add(c.method);
      if (c.method == 'open') return {'sas': '1234'};
      if (['approve', 'receive', 'pulse'].contains(c.method)) {
        return {
          'scope': 'test',
          'member': true,
          'members': 2,
          'connected': true,
          'hint': 'aaaaaaaaaaaaaaaa',
          'peers': ['aaaa1111'],
          if (lon != null)
            'direct': {
              'author': 'aaaa1111',
              'ageMs': silent && lon == 80000000 ? 28000 : 1000,
              'accuracy': 50,
              'latitude': 420000000,
              'longitude': lon,
            },
        };
      }
      return {};
    });
    final tiles = <Map>[];
    var opens = 0, closes = 0;
    mock('convoy_mesh/outdoor_basemap', (c) async {
      if (c.method == 'tile') {
        tiles.add(c.arguments as Map);
        return TileProvider.transparentImage;
      }
      if (c.method == 'close') {
        closes++;
        return null;
      }
      if (c.method == 'open') opens++;
      return 'wifi';
    });
    final wire = _Wire();
    Timer? bridge;
    runZoned(
      () => DiagnosticCaptureBridge.instance.attach(),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (s, parent, zone, d, f) {
          bridge = parent.createPeriodicTimer(zone, d, f);
          return bridge!;
        },
      ),
    );
    // The searching GPS icon animates continuously on the visible tab.
    Future<void> frames() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      for (int i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> tap(String label) async {
      final hit = find.text(label).hitTestable();
      expect(hit, findsOneWidget, reason: label);
      await t.tap(hit.first);
      await frames();
    }

    try {
      await IOOverrides.runZoned(
        () async {
          await t.pumpWidget(const MaterialApp(home: AppShell()));
          await frames();
          expect(
            t.widget<AppShell>(find.byType(AppShell)).sharedOuting,
            isTrue,
          );
          expect(
            t.widget<AppShell>(find.byType(AppShell)).wifiDirectIntegrated,
            isTrue,
          );
          await tap('Avvia uscita');
          await tap('Richiedi ingresso');
          await t.enterText(find.byType(TextField), '31');
          await frames();
          await tap('Invia richiesta');
          await tap('Uscita condivisa offline');
          await t.ensureVisible(find.text('Conferma partecipante'));
          await frames();
          await tap('Conferma partecipante');
          final hidden = find.byType(MapPage, skipOffstage: false);
          expect(TickerMode.valuesOf(t.element(hidden)).enabled, isFalse);
          final outing = t.widget<MapPage>(hidden).sharedOuting!;
          final same = outing.watchMapScope();
          expect(outing.directs, hasLength(1));
          final map = t
              .widget<FlutterMap>(find.byType(FlutterMap, skipOffstage: false))
              .mapController!;
          expect(map.camera.center.longitude, closeTo(8, 1e-6));
          Future<void> receive(int? value) async {
            lon = value;
            wire.packets.add(Uint8List.fromList('AQ==\n'.codeUnits));
            await frames();
            expect(outing.connected && same(), isTrue);
          }

          if (silent) {
            // The real controller uses a Stopwatch. Let A age past 30 s
            // without a frame, heartbeat, empty reply or change of outing.
            final before = calls.length;
            await t.runAsync(() async {
              final wait = Stopwatch()..start();
              while (outing.directs.isNotEmpty && wait.elapsed.inSeconds < 4) {
                await Future<void>.delayed(const Duration(milliseconds: 20));
              }
            });
            expect(calls, hasLength(before));
          } else {
            await receive(null);
          }
          expect(outing.directs, isEmpty);
          expect(outing.trails, isEmpty);
          expect(outing.connected && same(), isTrue);
          if (silent) {
            await receive(130000000);
            expect(outing.directs.values.single['longitude'], 130000000);
            expect(outing.trails, isEmpty);
            expect(TickerMode.valuesOf(t.element(hidden)).enabled, isFalse);
          }
          final prompts = permissions.length;
          await tap('Mappa');
          expect(TickerMode.valuesOf(t.element(hidden)).enabled, isTrue);
          for (final type in [
            if (!silent) CircleLayer,
            if (!silent) MarkerLayer,
            PolylineLayer,
            TileLayer,
          ]) {
            expect(find.byType(type), findsNothing);
          }
          expect([opens, tiles.length], [0, 0]);
          Future<void> activate() async {
            expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
            await t.tap(find.byType(Switch).hitTestable());
            await frames();
            if (const bool.fromEnvironment('B2_BASE_WITH_CONFIRMATION')) {
              await tap('Attiva');
            } else {
              expect(find.byType(AlertDialog), findsNothing);
            }
            expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
          }

          await activate();
          if (silent) {
            int near(int x) =>
                tiles.where((v) => ((v['x'] as int) - x).abs() <= 5).length;
            debugPrint(
              'B2 silent A→empty→B: before ON=0/0 after ON center=${map.camera.center.longitude} '
              'open=$opens A=${near(17112)} B=${near(17567)}',
            );
            expect(find.byType(CircleLayer), findsOneWidget);
          } else {
            debugPrint('B2 empty after ON: open=$opens tile=${tiles.length}');
            expect([opens, tiles.length], [0, 0]);
            expect(find.text('In attesa di una posizione'), findsWidgets);
            await receive(130000000);
          }
          expect(map.camera.center.longitude, closeTo(13, 1e-6));
          expect(opens, 1);
          expect(tiles, isNotEmpty);
          expect(tiles.map((v) => v['z']), everyElement(15));
          expect(tiles.map((v) => v['x']), everyElement(closeTo(17567, 5)));
          expect(tiles.map((v) => v['y']), everyElement(closeTo(12164, 5)));
          final count = tiles.length;
          for (final s in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            t.binding.handleAppLifecycleStateChanged(s);
            await t.pump();
          }
          await frames();
          expect(outing.connected && same(), isTrue);
          expect(outing.directs, isEmpty);
          expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
          await activate();
          expect([opens, tiles.length, closes], [1, count, 1]);
          expect(permissions.length, prompts);
          debugPrint(
            'B2 13E: open=1 tile=$count close=1 / resume and ON: extra open=0 tile=0 prompts=0',
          );
          await tap('Uscita attiva • Termina uscita');
          expect(outing.active, isFalse);
          expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
          expect(
            calls,
            containsAllInOrder([
              'start',
              'open',
              'approve',
              if (!silent) 'receive',
              'receive',
              'finish',
            ]),
          );
          expect(t.takeException(), isNull);
        },
        socketConnect: (
          host,
          port, {
          sourceAddress,
          sourcePort = 0,
          timeout,
        }) async => wire,
      );
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      bridge?.cancel();
      // Stop on a visible map deliberately retains the foreground GPS preview.
      final done = LocationFusionService.instance.disposeService();
      await frames();
      await done;
      await noFix.fixes.close();
      await noFix.status.close();
      await still.events.close();
    }
  });
}
