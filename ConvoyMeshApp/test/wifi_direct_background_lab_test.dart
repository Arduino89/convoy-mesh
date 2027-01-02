import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:convoy_mesh/ledger/lab_history.dart';
import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/pages/map_page.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_models.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_page.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_pairing.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_synthetic_ledger.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'wifi_direct_offline_lab_test.dart'
    show FakeWifiDirectPlatformBridge, PairedInMemorySocketTransport;

class _BackgroundBridge extends FakeWifiDirectPlatformBridge
    implements WifiDirectBackgroundBridge {
  @override
  Future<bool> startBackgroundLab(String id) async {
    sessionId = id;
    return true;
  }
}

class _CleanupBlockingBridge extends _GroupBridge {
  _CleanupBlockingBridge() : super(73);

  @override
  Future<bool> startBackgroundLab(String id) async =>
      throw PlatformException(code: 'P2P_CLEANUP_IN_PROGRESS');
}

class _GroupBridge extends _BackgroundBridge implements WifiDirectGroupBridge {
  _GroupBridge(this.identity, {this.keyReady});
  final int identity;
  final Future<void>? keyReady;
  String? announcedRoom;
  int agreements = 0;

  @override
  Future<void> discoverGroupPeers({
    required String sessionId,
    String? declaredName,
    String? hostCode,
  }) async {
    announcedRoom = hostCode;
    await discoverPeers(sessionId: sessionId, declaredName: declaredName);
  }

  @override
  Future<Uint8List> createInviteKey(String sessionId, String attempt) async {
    await keyReady;
    return Uint8List.fromList(List.filled(92, identity));
  }

  @override
  Future<Uint8List> deriveInviteKey(
    String sessionId,
    String attempt,
    Uint8List remoteKey,
  ) async {
    agreements++;
    const codec = StandardMethodCodec();
    final secret = Uint8List.fromList(
      List.filled(32, identity + remoteKey.first),
    );
    final reply = codec.encodeSuccessEnvelope(secret).asUnmodifiableView();
    return codec.decodeEnvelope(reply) as Uint8List;
  }
}

class _MultiGroupBridge extends _GroupBridge
    implements WifiDirectGroupOwnerBridge, WifiDirectLabCipherBridge {
  _MultiGroupBridge(super.identity);
  int createCalls = 0;
  int openedProofs = 0;
  Completer<void>? sealHold;
  int sealsStarted = 0;
  bool alterNextPosition = false;
  Completer<void>? openPositionHold;
  int positionOpensStarted = 0;
  Duration positionOpenDelay = Duration.zero;

  // Controller test double. Android's actual AES-GCM is exercised separately
  // by Kotlin and by the MethodChannel smoke harness.
  @override
  Future<Uint8List> labAead(
    String id,
    Uint8List key,
    Uint8List payload, {
    required bool encrypt,
  }) async {
    if (id != sessionId) throw StateError('Inactive session');
    final mac = Hmac(sha256, key);
    if (encrypt) {
      sealsStarted++;
      await sealHold?.future;
      final sealed = Uint8List.fromList([
        ...List.filled(12, 0),
        ...payload,
        ...mac.convert(payload).bytes.take(16),
      ]);
      if (alterNextPosition && payload.length > 2) {
        alterNextPosition = false;
        sealed[sealed.length - 1] ^= 1;
      }
      return sealed;
    }
    final clear = payload.sublist(12, payload.length - 16);
    if (clear.length > 2) {
      positionOpensStarted++;
      await openPositionHold?.future;
      if (positionOpenDelay > Duration.zero) {
        await Future<void>.delayed(positionOpenDelay);
      }
    }
    final tag = mac.convert(clear).bytes.take(16).toList();
    for (var i = 0; i < tag.length; i++) {
      if (tag[i] != payload[payload.length - 16 + i]) {
        throw const FormatException('Test envelope modified');
      }
    }
    if (clear.length == 2) openedProofs++;
    return clear;
  }

  @override
  Future<void> createOwnerGroup(
    String sessionId,
    String room,
    String? declaredName,
  ) async {
    expect(this.sessionId, sessionId);
    expect(room, '07');
    createCalls++;
  }
}

class _P4Socket extends TcpWifiDirectSocketTransport {
  static const experimentCode = 'aabb1122000011112222333344445555';
  int sent = 0;
  int received = 0;
  bool lostData = false;
  bool leakedCode = false;
  bool dropData = false;

  @override
  Future<void> connectAsClient({
    required String host,
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) => super.connectAsClient(
    host: host,
    port: port,
    onSocketOpen: onSocketOpen,
    onLineReceived: (line) {
      leakedCode |= line.contains(experimentCode);
      if (line.contains(':LABP3:')) received++;
      return onLineReceived(line);
    },
    onSocketDisconnected: onSocketDisconnected,
    onSocketError: onSocketError,
  );

  @override
  Future<void> sendJsonLine(String line) async {
    leakedCode |= line.contains(experimentCode);
    if (line.contains(':LABP3:')) {
      sent++;
      if (dropData && line.contains(':LABP3:1:F:') && line.contains(':["D",')) {
        dropData = false;
        lostData = true;
        throw StateError('Test drops DATA before the socket write');
      }
    }
    await super.sendJsonLine(line);
  }
}

class _LocationOwnerBridge extends _MultiGroupBridge
    implements WifiDirectLabLocationBridge {
  _LocationOwnerBridge() : super(12);
  Completer<bool>? promotion;
  int enableCalls = 0;
  int locationSettingsOpens = 0;

  @override
  Future<void> openLocationSettings() async => locationSettingsOpens++;

  @override
  Future<bool> enableLabLocation(String id) async {
    expect(id, sessionId);
    enableCalls++;
    return await promotion?.future ?? true;
  }
}

class _LeaseGpsPlatform extends GeolocatorPlatform {
  _LeaseGpsPlatform({this.statusEvents = const Stream.empty()});

  final Stream<ServiceStatus> statusEvents;
  int starts = 0;
  int cancels = 0;
  Duration? interval;
  bool serviceEnabled = true;
  VoidCallback? onPositionCancel;
  late var positions = _newPositionStream();
  StreamController<Position> _newPositionStream() =>
      StreamController<Position>.broadcast(
        sync: true,
        onCancel: () {
          cancels++;
          onPositionCancel?.call();
        },
      );

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Stream<ServiceStatus> getServiceStatusStream() => statusEvents;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    starts++;
    interval = (locationSettings as AndroidSettings).intervalDuration;
    if (positions.isClosed) positions = _newPositionStream();
    return positions.stream;
  }

  void fix({
    DateTime? measuredAt,
    double latitude = 0,
    double longitude = 0,
    double accuracy = 3,
  }) => positions.add(
    Position(
      latitude: latitude,
      longitude: longitude,
      timestamp: measuredAt ?? DateTime.now(),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ),
  );
}

class _LeaseGpsSensors extends SensorsPlatform {
  _LeaseGpsSensors({this.events = const Stream.empty()});

  final Stream<UserAccelerometerEvent> events;

  @override
  Stream<UserAccelerometerEvent> userAccelerometerEventStream({
    Duration samplingPeriod = SensorInterval.normalInterval,
  }) => events;
}

Future<void> _until(bool Function() ready, String description) async {
  final clock = Stopwatch()..start();
  while (!ready() && clock.elapsed < const Duration(seconds: 16)) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  expect(ready(), isTrue, reason: description);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (shared, close) in [
    (false, true),
    (true, false),
    (false, false),
  ]) {
    test(
      'LAB reopens the native GPS stream after ${close ? 'closure' : 'error'} in ${shared ? 'sharing' : 'preview'}',
      () async {
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const permissions = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        messenger.setMockMethodCallHandler(
          permissions,
          (call) async => call.method == 'requestPermissions'
              ? {for (final value in call.arguments as List) value: 1}
              : 1,
        );
        final oldGps = GeolocatorPlatform.instance;
        final oldSensors = SensorsPlatform.instance;
        final gps = _LeaseGpsPlatform();
        GeolocatorPlatform.instance = gps;
        SensorsPlatform.instance = _LeaseGpsSensors();
        final bridge = _LocationOwnerBridge();
        var elapsed = 0;
        DateTime now() =>
            DateTime.utc(2026, 12, 4).add(Duration(milliseconds: elapsed));
        final location = LocationFusionService.forTest(now: now);
        final owner = WifiDirectLabController(
          platform: bridge,
          locationService: location,
          nowUtc: now,
          elapsedMsProvider: () => elapsed,
          positionTransportEnabled: true,
        );
        addTearDown(() async {
          await owner.stopAll();
          owner.dispose();
          location.dispose();
          await bridge.dispose();
          await gps.positions.close();
          GeolocatorPlatform.instance = oldGps;
          SensorsPlatform.instance = oldSensors;
          messenger.setMockMethodCallHandler(permissions, null);
        });

        expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
        await owner.setPersonalPositionPreview(true);
        if (shared) await owner.setPositionSharing(true);
        expect(gps.starts, 1);
        if (close) {
          await gps.positions.close();
        } else {
          gps.positions.addError(StateError('GPS disconnected'));
        }
        expect(owner.positionProviderInterrupted, isTrue);
        if (!shared && !close) {
          await Future.wait([
            owner.retryPositionProvider(),
            owner.retryPositionProvider(),
          ]);
          // The retry opened a native stream, but the error stays visible
          // until that stream delivers a sample. Another retry must reuse it.
          await owner.retryPositionProvider();
          expect(gps.starts, 2);
          expect(owner.positionProviderInterrupted, isTrue);
          gps.fix(measuredAt: now(), latitude: 44, longitude: 10);
          expect(owner.positionProviderInterrupted, isFalse);
          expect(owner.positionHistoryCount, 0);
          expect(bridge.enableCalls, 0);
          gps.positions.addError(StateError('GPS disconnected again'));
        }
        if (shared) await owner.setPositionSharing(false);
        final beforeShare = gps.starts;
        await owner.setPositionSharing(true);
        expect(
          gps.starts,
          beforeShare + 1,
          reason: 'A Dart listener is not proof of a working GPS stream',
        );
        expect(owner.positionProviderInterrupted, isTrue);
        for (final ms in [3000, 8000, 13000]) {
          elapsed = ms;
          gps.fix(measuredAt: now(), latitude: 45, longitude: 10);
        }
        expect(owner.sharedPosition?.point.latE7, 450000000);
        expect(owner.sharesPosition, isTrue);
        expect(owner.positionProviderInterrupted, isFalse);
        if (shared) {
          await gps.positions.close();
          expect(owner.positionProviderInterrupted, isTrue);
          await owner.retryPositionProvider();
          expect(
            bridge.enableCalls,
            2,
            reason: 'Retry keeps the current consent',
          );
          expect(owner.sharesPosition, isTrue);
          for (final ms in [18000, 23000, 28000]) {
            elapsed = ms;
            gps.fix(measuredAt: now(), latitude: 45, longitude: 10);
          }
          expect(
            owner.personalPositionTrack.map((point) => point.key.pointId),
            [1, 3],
          );
          expect(owner.sharedPosition?.point.timeOffsetMs, 28000);
          expect(owner.positionProviderInterrupted, isFalse);
        }
      },
    );
  }

  for (final (label, silent) in [('silent', true), ('invalid', false)]) {
    test(
      'LAB distinguishes $label GPS and preserves group and consent',
      () async {
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const permissions = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        var permitted = true;
        Completer<int>? pendingPermission;
        final permissionStarted = Completer<void>();
        messenger.setMockMethodCallHandler(permissions, (call) async {
          if (pendingPermission case final pending?) {
            permissionStarted.complete();
            return pending.future;
          }
          final status = permitted ? 1 : 0;
          return call.method == 'requestPermissions'
              ? {for (final value in call.arguments as List) value: status}
              : status;
        });
        final oldGps = GeolocatorPlatform.instance;
        final oldSensors = SensorsPlatform.instance;
        final gps = _LeaseGpsPlatform();
        GeolocatorPlatform.instance = gps;
        SensorsPlatform.instance = _LeaseGpsSensors();
        final bridge = _LocationOwnerBridge();
        var elapsed = 0;
        DateTime now() =>
            DateTime.utc(2026, 12, 4).add(Duration(milliseconds: elapsed));
        final location = LocationFusionService.forTest(now: now);
        final owner = WifiDirectLabController(
          platform: bridge,
          locationService: location,
          nowUtc: now,
          elapsedMsProvider: () => elapsed,
          positionTransportEnabled: true,
        );
        addTearDown(() async {
          await owner.stopAll();
          owner.dispose();
          location.dispose();
          await bridge.dispose();
          await gps.positions.close();
          GeolocatorPlatform.instance = oldGps;
          SensorsPlatform.instance = oldSensors;
          messenger.setMockMethodCallHandler(permissions, null);
        });

        expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
        final groupId = bridge.sessionId;
        await owner.setPositionSharing(true);
        await owner.retryPositionProvider();
        expect(gps.starts, 1, reason: 'Normal acquisition never retries');
        expect(location.hasActivePositionStream, isTrue);
        expect(owner.positionProviderInterrupted, isFalse);
        for (elapsed = 3000; elapsed < 30000; elapsed += 4500) {
          if (!silent) gps.fix(measuredAt: now(), latitude: 100, longitude: 10);
        }
        elapsed = 31000;
        expect(owner.sharedPosition, isNull);
        await Future.wait([
          owner.retryPositionProvider(),
          owner.retryPositionProvider(),
        ]);
        expect(
          gps.starts,
          silent ? 2 : 1,
          reason: 'Only silence requires reopening',
        );
        expect(bridge.sessionId, groupId);
        expect(bridge.enableCalls, 1);
        expect(owner.sharesPosition, isTrue);
        expect(owner.positionHistoryCount, 0);
        if (silent) {
          // Use the cadence actually submitted to Android. The same three
          // stationary coordinates arrive with their real, unaltered timestamps.
          final intervalMs = gps.interval!.inMilliseconds;
          final firstFix = elapsed + 1000;
          for (var index = 0; index < 3; index++) {
            elapsed = firstFix + index * intervalMs;
            gps.fix(measuredAt: now(), latitude: 45, longitude: 10);
            expect(owner.sharedPosition != null, index == 2);
          }
          expect(elapsed - firstFix, 9000);
          expect(
            owner.personalPositionTrack.map((point) => point.key.pointId),
            [1],
          );
          elapsed += 31000;
          pendingPermission = Completer<int>();
          final retry = owner.retryPositionProvider();
          await permissionStarted.future;
          final stopping = owner.stopAll();
          pendingPermission.complete(1);
          pendingPermission = null;
          await Future.wait([retry, stopping]);
          gps.fix(measuredAt: now(), latitude: 45, longitude: 10);
          expect(gps.starts, 2, reason: 'Stop invalidates a retry waiting on Android');
          expect(owner.sharedPosition, isNull);
          expect(owner.positionHistoryCount, 0);
          expect(owner.localPosition, isNull);
        } else {
          // Simulate Android toggling prerequisites while Settings is open,
          // without delivering a native status stream event to Flutter.
          gps.serviceEnabled = false;
          await location.onActivityResumed();
          expect(location.hasActivePositionStream, isFalse);
          gps.serviceEnabled = true;
          await location.onActivityResumed();
          expect(gps.starts, 2);
          permitted = false;
          await location.onActivityResumed();
          expect(location.hasActivePositionStream, isFalse);
          permitted = true;
          await location.onActivityResumed();
          expect(gps.starts, 3);
          expect(bridge.enableCalls, 1);
        }
      },
    );
  }

  test('LAB bounds native GPS calls that never reply', () async {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
    final nativeReads = <Completer<int>>[];
    var stall = false;
    var entered = Completer<void>();
    messenger.setMockMethodCallHandler(permissions, (call) async {
      if (stall) {
        final reply = Completer<int>();
        nativeReads.add(reply);
        entered.complete();
        return reply.future;
      }
      return call.method == 'requestPermissions'
          ? {for (final value in call.arguments as List) value: 1}
          : 1;
    });
    final oldGps = GeolocatorPlatform.instance;
    final oldSensors = SensorsPlatform.instance;
    final gps = _LeaseGpsPlatform();
    GeolocatorPlatform.instance = gps;
    SensorsPlatform.instance = _LeaseGpsSensors();
    final bridge = _LocationOwnerBridge();
    final location = LocationFusionService.forTest(now: DateTime.now);
    final owner = WifiDirectLabController(
      platform: bridge, locationService: location, positionTransportEnabled: true,
    );
    addTearDown(() async {
      for (final reply in nativeReads) {
        if (!reply.isCompleted) reply.complete(1);
      }
      await owner.stopAll();
      owner.dispose();
      location.dispose();
      await bridge.dispose();
      await gps.positions.close();
      GeolocatorPlatform.instance = oldGps;
      SensorsPlatform.instance = oldSensors;
      messenger.setMockMethodCallHandler(permissions, null);
    });
    expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
    await owner.setPositionSharing(true);
    expect(owner.sharesPosition, isTrue);
    final group = bridge.sessionId;
    gps.positions.addError(StateError('GPS interrupted'));
    stall = true;
    final first = owner.retryPositionProvider();
    await entered.future.timeout(const Duration(seconds: 1));
    expect(owner.gpsHealth, LabGpsHealth.recovering);
    final lifecycleResume = location.onActivityResumed();
    await owner.retryPositionProvider();
    expect(nativeReads, hasLength(1));
    expect(await first.then((_) => true).timeout(const Duration(seconds: 4), onTimeout: () => false),
        isTrue, reason: 'Missing permission reply must not stall recovery');
    await lifecycleResume;
    expect(owner.gpsHealth, LabGpsHealth.interrupted);
    expect(owner.sharesPosition, isTrue);
    expect(bridge.sessionId, group);
    expect(bridge.enableCalls, 1);

    entered = Completer<void>();
    final second = owner.retryPositionProvider();
    await entered.future.timeout(const Duration(seconds: 1));
    final stop = owner.stopAll();
    expect(await stop.then((_) => true).timeout(const Duration(seconds: 4), onTimeout: () => false),
        isTrue, reason: 'Stop must complete while Android is still pending');
    await second;
    for (final reply in nativeReads) {
      expect(reply.isCompleted, isFalse);
      reply.complete(1);
    }
    await Future<void>.delayed(Duration.zero);
    gps.fix(latitude: 45, longitude: 10);
    expect(gps.starts, 1);
    expect(owner.gpsHealth, LabGpsHealth.idle);
    expect(owner.sharedPosition, isNull);
  });

  for (final receiving in [false, true]) {
    testWidgets('LAB expires passive GPS at ${receiving ? 45 : 30} seconds', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
      const system = MethodChannel('convoy_mesh/system');
      messenger.setMockMethodCallHandler(permissions, (_) async => 1);
      messenger.setMockMethodCallHandler(system, (_) async => 1);
      final oldGps = GeolocatorPlatform.instance;
      final oldSensors = SensorsPlatform.instance;
      final gps = _LeaseGpsPlatform();
      GeolocatorPlatform.instance = gps;
      SensorsPlatform.instance = _LeaseGpsSensors();
      final bridge = _LocationOwnerBridge();
      var elapsed = 0;
      DateTime now() => DateTime.utc(2026, 12, 4).add(Duration(milliseconds: elapsed));
      final location = LocationFusionService.forTest(now: now);
      final owner = WifiDirectLabController(
        platform: bridge, locationService: location, nowUtc: now,
        elapsedMsProvider: () => elapsed, positionTransportEnabled: true,
      );
      Future<void> advance(int seconds) async {
        elapsed += seconds * 1000;
        await tester.pump(Duration(seconds: seconds));
      }
      try {
        expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
        await tester.pumpWidget(MaterialApp(home: MapPage(wifiLab: owner)));
        await tester.pump();
        expect(gps.starts, 1);
        await advance(26);
        if (receiving) gps.fix(measuredAt: now(), latitude: 45, longitude: 10);
        await advance(3);
        expect(owner.previewsPersonalPosition, isTrue);
        await advance(1);
        expect(owner.previewsPersonalPosition, receiving);
        if (receiving) {
          await advance(14);
          expect(owner.previewsPersonalPosition, isTrue);
          await advance(1);
          expect(owner.previewsPersonalPosition, isFalse);
        }
        for (var turn = 0; turn < 100 && gps.cancels == 0; turn++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await tester.pump();
        }
        expect(gps.cancels, 1);
        expect(bridge.enableCalls, 0);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        var stopped = false;
        final stopping = owner.stopAll().whenComplete(() => stopped = true);
        for (var turn = 0; turn < 100 && !stopped; turn++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await tester.pump();
        }
        expect(stopped, isTrue);
        await stopping;
        owner.dispose();
        location.dispose();
        await bridge.dispose();
        await gps.positions.close();
        GeolocatorPlatform.instance = oldGps;
        SensorsPlatform.instance = oldSensors;
        messenger.setMockMethodCallHandler(permissions, null);
        messenger.setMockMethodCallHandler(system, null);
      }
    });
  }

  testWidgets('personal map retains GPS and publishes only post-consent fixes', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    const system = MethodChannel('convoy_mesh/system');
    messenger.setMockMethodCallHandler(system, (_) async => 1);
    messenger.setMockMethodCallHandler(permissions, (call) async {
      if (call.method == 'requestPermissions') {
        return {for (final value in call.arguments as List) value: 1};
      }
      expect(call.method, 'checkPermissionStatus');
      return 1;
    });
    final oldGps = GeolocatorPlatform.instance;
    final oldSensors = SensorsPlatform.instance;
    final statuses = StreamController<ServiceStatus>.broadcast(sync: true);
    final acceleration = StreamController<UserAccelerometerEvent>.broadcast(
      sync: true,
    );
    final gps = _LeaseGpsPlatform(statusEvents: statuses.stream);
    GeolocatorPlatform.instance = gps;
    SensorsPlatform.instance = _LeaseGpsSensors(events: acceleration.stream);
    final bridge = _LocationOwnerBridge();
    final epoch = DateTime.utc(2026, 12, 4);
    var ms = -3000;
    var warmupMs = 0;
    DateTime now() => epoch.add(Duration(milliseconds: ms + warmupMs));
    final diagnosticDirectory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('convoy-render-test-'),
    ))!;
    final diagnostics = BetaDiagnostics(
      validatedInternet: () async => false,
      now: now,
    );
    await tester.runAsync(() async {
      await diagnostics.initialize(directory: diagnosticDirectory);
      expect(diagnostics.enable('synthetic-a', upload: false), isTrue);
    });
    ms = 0;
    final service = LocationFusionService.forTest(now: now);
    final owner = WifiDirectLabController(
      platform: bridge,
      locationService: service,
      diagnostics: diagnostics,
      positionTransportEnabled: true,
      nowUtc: now,
      elapsedMsProvider: () => ms + warmupMs,
    );
    // Platform cancellation and file writes complete on the real I/O loop.
    // Pump fake-clock continuations while giving disk work a bounded real wait.
    Future<void> settleIo(Future<void> operation) async {
      var complete = false;
      final settled = operation.whenComplete(() => complete = true);
      for (var turn = 0; turn < 400 && !complete; turn++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(
        complete,
        isTrue,
        reason: 'Location lifecycle operation completed',
      );
      await settled;
    }

    try {
      await owner.startGroup(organizer: true, room: '07');
      await tester.pumpWidget(MaterialApp(home: MapPage(wifiLab: owner)));
      await tester.pump();
      expect(gps.starts, 1, reason: 'Opening the map warms GPS before the tap');
      final recover = find.byKey(const Key('wifi-gps-recovery'));
      expect(tester.widget<TextButton>(recover).onPressed, isNull);
      warmupMs = 26000;
      await tester.pump(const Duration(seconds: 26));
      gps.fix(measuredAt: now(), latitude: 45, longitude: 10);
      warmupMs = 31000;
      await tester.pump(const Duration(seconds: 5));
      expect(owner.previewsPersonalPosition, isTrue,
          reason: 'A recent admissible acquisition continues beyond 30 seconds');
      expect(bridge.enableCalls, 0);
      await tester.tap(find.text('Mostra la mia posizione'));
      await tester.pump();
      expect(
        owner.previewsPersonalPosition,
        isTrue,
        reason: owner.positionPreviewError,
      );
      expect(gps.starts, 1, reason: owner.positionPreviewError);
      void sample(
        int time, {
        double lat = 45,
        double lon = 10,
        double accuracy = 3,
      }) {
        ms = time;
        gps.fix(
          measuredAt: now(),
          latitude: lat,
          longitude: lon,
          accuracy: accuracy,
        );
      }

      for (final time in [0, 5100, 10500]) {
        sample(time);
      }
      await tester.pump();
      final privateFix = owner.localPosition;
      expect(privateFix?.lat, 45);
      expect(
        find.text('Condivisione disattivata · GPS solo su questo telefono'),
        findsOneWidget,
      );
      expect(
        find.text('Io (solo locale) · Posizione disponibile'),
        findsOneWidget,
      );
      expect(owner.positionHistoryCount, 0);
      expect(owner.exportJsonl(), isNot(contains('marker_submitted')));

      final consentSwitch = find.widgetWithText(
        SwitchListTile, 'Condividi la posizione con il gruppo',
      );
      bridge.promotion = Completer<bool>()..complete(false);
      await tester.tap(consentSwitch);
      await tester.pump();
      expect(owner.localPosition, same(privateFix));
      expect(owner.previewsPersonalPosition, isTrue);
      expect(owner.positionShareError, isNotNull);
      expect(gps.starts, 1);
      expect(gps.cancels, 0);

      final promotion = bridge.promotion = Completer<bool>();
      await tester.tap(consentSwitch);
      await tester.pump();
      sample(15900);
      await tester.pump();
      final duringPromotion = owner.localPosition;
      promotion.complete(true);
      await tester.pump();
      expect(owner.localPosition, same(duringPromotion));
      expect(
        find.text('Condivisione attiva · in attesa di un nuovo fix'),
        findsOneWidget,
      );
      expect(owner.sharedPosition, isNull);
      // Delayed data still belongs to the old, private side of the grant.
      gps.fix(
        measuredAt: now().subtract(const Duration(milliseconds: 100)),
        latitude: 45,
        longitude: 10,
      );
      gps.fix(
        measuredAt: now().add(const Duration(milliseconds: 1000)),
        latitude: 45,
        longitude: 10,
      );
      expect(owner.positionHistoryCount, 0);

      for (final time in [18000, 22200, 27700]) {
        sample(time, lat: 45.00002);
      }
      await tester.pump();
      expect(owner.personalPositionTrack.single.latE7, 450000200);
      await tester.pump();
      final stages = owner.logs
          .where((event) => event.kind == WifiDirectLabEventKind.positionTiming)
          .map((event) => event.data['stage']);
      expect(
        stages,
        containsAllInOrder([
          'share_requested',
          'provider_reused',
          'first_sample',
          'first_valid_fix',
          'marker_submitted',
          'marker_visible',
        ]),
      );
      expect(gps.starts, 1);
      expect(gps.cancels, 0);

      sample(32800, lat: 45.00006, accuracy: 140);
      sample(37900, lat: 45.00002);
      expect(owner.sharedPosition?.point.timeOffsetMs, 37900 + warmupMs,
          reason: 'A supported stationary fix still refreshes the live marker');
      expect(owner.personalPositionTrack, hasLength(1),
          reason: 'Stationary refresh is not a trail vertex');
      for (final time in [43000, 48300, 53900, 59200, 64900]) {
        sample(time, lat: 45.00002, lon: 10 + (time - 27700) / 70000000);
      }
      await tester.pump();
      expect(owner.personalPositionTrack.length, greaterThan(2));
      expect(owner.personalPositionTrack[1].key.pointId,
          greaterThan(owner.personalPositionTrack.first.key.pointId + 1),
          reason: 'Resumed walking never bridges the live-only interval');
      expect(find.byType(PolylineLayer), findsOneWidget);
      Future<Map<String, dynamic>> latestShape() async {
        final export = (await tester.runAsync(diagnostics.exportJsonl))!;
        final rows = export
            .split('\n')
            .skip(1)
            .map((line) => jsonDecode(line) as Map);
        return (rows.lastWhere(
                  (row) => row['event'] == 'cm_diag_track_shape',
                )['properties']
                as Map)
            .cast<String, dynamic>();
      }

      final visible = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
      final shape = await latestShape();
      expect(shape['self_segments'], visible.polylines.length);
      expect(
        shape['self_vertices'],
        visible.polylines.fold<int>(
          0,
          (total, line) => total + line.points.length,
        ),
      );
      expect(shape['self_segments_omitted'], 0);
      final gpsExport = (await tester.runAsync(diagnostics.exportJsonl))!;
      final poorFix = gpsExport
          .split('\n')
          .skip(1)
          .map((line) => jsonDecode(line)['properties'] as Map)
          .where((row) => row['raw_lat'] == 45.00006)
          .toList();
      expect(
        poorFix,
        hasLength(1),
        reason: 'One raw GPS record per shared callback',
      );
      expect(poorFix.single['decision'], 'poor_accuracy');
      expect(poorFix.single['motion_score'], isA<num>());
      expect(poorFix.single['coordinate_age_ms'], greaterThan(0));
      expect(poorFix.single, isNot(contains('passes_outdoor_min_step')));

      await tester.runAsync(() async {
        expect(await diagnostics.revoke(), isTrue);
        expect(diagnostics.enable('synthetic-b', upload: false), isTrue);
      });
      await tester.tap(consentSwitch);
      await tester.pump();
      expect(owner.sharesPosition, isFalse);
      expect(owner.previewsPersonalPosition, isTrue);
      expect(gps.cancels, 0);
      expect(owner.positionShareError, isNull);
      final retained = owner.personalPositionTrack;
      sample(70000, lat: 45.00003, lon: 10.0006);
      await tester.pump();
      expect(owner.personalPositionTrack, retained);
      final newTesterShape = await latestShape();
      expect(newTesterShape['tester_id'], 'synthetic-b');
      expect(newTesterShape['self_geometry'], isEmpty);
      expect(newTesterShape['self_segments_omitted'], greaterThan(0));

      gps.positions.addError(const LocationServiceDisabledException());
      await tester.pump();
      await tester.tap(find.text('Impostazioni Posizione'));
      await tester.pump();
      expect(bridge.locationSettingsOpens, 1);
      await settleIo(
        owner.onAppLifecycleStateChanged(AppLifecycleState.paused),
      );
      expect(gps.cancels, 1);
      await settleIo(
        owner.onAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      expect(owner.previewsPersonalPosition, isTrue);
      expect(gps.starts, 2);
      final hiddenRelease = Completer<void>();
      gps.onPositionCancel = hiddenRelease.complete;
      await tester.pumpWidget(
        MaterialApp(home: MapPage(wifiLab: owner, wifiMapVisible: false)),
      );
      await tester.pump();
      expect(owner.previewsPersonalPosition, isFalse);
      await settleIo(hiddenRelease.future);
      gps.onPositionCancel = null;
      expect(gps.cancels, 2);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settleIo(owner.stopAll());
      await settleIo(diagnostics.flush());
      await tester.runAsync(() async {
        await diagnostics.revoke();
        diagnostics.dispose();
        await diagnosticDirectory.delete(recursive: true);
      });
      owner.dispose();
      service.dispose();
      await settleIo(
        Future.wait<void>([
          bridge.dispose(),
          gps.positions.close(),
          statuses.close(),
          acceleration.close(),
        ]),
      );
      GeolocatorPlatform.instance = oldGps;
      SensorsPlatform.instance = oldSensors;
      messenger.setMockMethodCallHandler(permissions, null);
      messenger.setMockMethodCallHandler(system, null);
    }
  });

  for (final skewMs in [0, 500, 2000, 2500]) {
    test(
      'LAB archive and listeners with source clock ahead by ${skewMs}ms',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const permissions = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        messenger.setMockMethodCallHandler(permissions, (call) async {
          if (call.method == 'requestPermissions') {
            return {for (final value in call.arguments as List) value: 1};
          }
          expect(call.method, 'checkPermissionStatus');
          return 1;
        });
        final previousPlatform = GeolocatorPlatform.instance;
        final previousSensors = SensorsPlatform.instance;
        final gps = _LeaseGpsPlatform();
        GeolocatorPlatform.instance = gps;
        SensorsPlatform.instance = _LeaseGpsSensors();
        final bridge = _LocationOwnerBridge();
        final location = LocationFusionService.instance;
        var wall = DateTime.now().toUtc();
        var elapsed = 0;
        final owner = WifiDirectLabController(
          platform: bridge,
          positionTransportEnabled: true,
          nowUtc: () => wall,
          elapsedMsProvider: () => elapsed,
        );
        addTearDown(() async {
          await owner.stopAll();
          owner.dispose();
          await location.disposeService();
          await bridge.dispose();
          await gps.positions.close();
          GeolocatorPlatform.instance = previousPlatform;
          SensorsPlatform.instance = previousSensors;
          messenger.setMockMethodCallHandler(permissions, null);
        });
        expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
        if (skewMs == 0) {
          await owner.setPersonalPositionPreview(true);
          for (final seconds in [10, 5, 0]) {
            gps.fix(
              measuredAt: wall.subtract(Duration(seconds: seconds)),
              latitude: 3.7654321,
              longitude: 4.8765432,
            );
          }
          await Future<void>.delayed(Duration.zero);
          expect(owner.localPosition?.lat, 3.7654321);
          expect(owner.sharesPosition, isFalse);
          expect(owner.personalPositionTrack, isEmpty);
          expect(owner.positionHistoryCount, 0);
          expect(
            bridge.enableCalls,
            0,
            reason: 'Privacy preview stays foreground-only',
          );
          await owner.onAppLifecycleStateChanged(AppLifecycleState.inactive);
          expect(owner.previewsPersonalPosition, isTrue);
          await owner.onAppLifecycleStateChanged(AppLifecycleState.paused);
          expect(gps.positions.hasListener, isFalse);
          expect(owner.localPosition, isNull);
          expect(owner.isBackgroundLab, isTrue);
          expect(owner.exportJsonl(), isNot(contains('3.7654321')));
        }
        wall = DateTime.now().toUtc().subtract(const Duration(seconds: 14));
        await owner.setPositionSharing(true);
        int? lastNotifiedCount;
        owner.addListener(() => lastNotifiedCount = owner.positionHistoryCount);
        elapsed = 10000;
        final finalMeasure = DateTime.now().toUtc().add(
          Duration(milliseconds: skewMs),
        );
        wall = finalMeasure.subtract(Duration(milliseconds: skewMs));
        for (final seconds in [10, 5, 0]) {
          gps.fix(
            measuredAt: finalMeasure.subtract(Duration(seconds: seconds)),
            latitude: 4.7654321,
            longitude: 5.8765432,
          );
        }
        await Future<void>.delayed(Duration.zero);

        if (skewMs > 2000) {
          expect(owner.positionHistoryCount, 0);
          expect(owner.localPosition, isNull);
          expect(
            owner.logs.any((e) => e.data['reason'] == 'future_skew'),
            isTrue,
          );
        } else {
          expect(location.last!.measurementAt, finalMeasure);
          expect(owner.positionHistoryCount, 1);
          expect(
            lastNotifiedCount,
            1,
            reason: 'publish the archive update without another event',
          );
          expect(owner.localPosition?.measurementAt, finalMeasure);
          expect(owner.localPositionAgeMs, 0);
          wall = wall.subtract(const Duration(hours: 1));
          elapsed += 15001;
          expect(owner.localPositionAgeMs, 15001);
        }
        final stages = owner.logs
            .where((e) => e.kind == WifiDirectLabEventKind.positionTiming)
            .map((e) => e.data['stage']);
        expect(
          stages,
          containsAllInOrder([
            'share_requested',
            'provider_started',
            'first_sample',
            skewMs > 2000 ? 'fix_dropped' : 'first_valid_fix',
          ]),
        );
        for (final sensitive in [
          '4.7654321',
          '5.8765432',
          '47654321',
          '58765432',
        ]) {
          expect(owner.exportJsonl(), isNot(contains(sensitive)));
        }
        if (skewMs == 0 || skewMs == 500) {
          if (skewMs == 0) {
            gps.positions.addError(
              MissingPluginException('private exception detail'),
            );
          } else {
            // Complete the test driver while the consent lease is still active.
            await gps.positions.close();
          }
          await Future<void>.delayed(Duration.zero);
          expect(owner.positionProviderInterrupted, isTrue);
          expect(
            owner.logs.any(
              (e) =>
                  e.data['stage'] == 'provider_issue' &&
                  e.data['reason'] ==
                      (skewMs == 0 ? 'channelMissing' : 'streamClosed'),
            ),
            isTrue,
          );
          expect(
            owner.exportJsonl(),
            isNot(contains('private exception detail')),
          );
        }
      },
    );
  }

  test(
    'Stop holds the session ID through native timeout and retries before a new group',
    () async {
      final bridge = _GroupBridge(37);
      final owner = WifiDirectLabController(platform: bridge);
      addTearDown(() async {
        await owner.stopAll();
        owner.dispose();
        await bridge.dispose();
      });
      expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
      final oldId = bridge.sessionId;
      final release = Completer<void>();
      bridge.stopReply = release;
      final stopping = owner.stopAll();
      expect(owner.stopAll(), same(stopping));
      expect(await owner.startGroup(organizer: true, room: '07'), isFalse);
      await _until(
        () => bridge.stopCalls == 1,
        'native stop is awaiting release',
      );
      release.completeError(StateError('simulated native BUSY/timeout'));
      await stopping;
      expect(owner.stopIncomplete, isTrue);
      expect(await owner.startGroup(organizer: true, room: '07'), isFalse);
      bridge.stopReply = null;
      await owner.stopAll();
      expect(owner.stopIncomplete, isFalse);
      expect(bridge.stopCalls, 2);
      expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
      expect(bridge.sessionId, isNot(oldId));
      bridge.emit({'type': 'notification_stop_requested', 'session_id': oldId});
      await Future<void>.delayed(Duration.zero);
      expect(owner.isBackgroundLab, isTrue);
    },
  );

  for (final organizer in [true, false]) {
    test('P4 detach waits for native release, retries and starts a fresh role from $organizer', () async {
      final bridge = _MultiGroupBridge(37);
      final host = WifiDirectLabController(platform: bridge, positionTransportEnabled: true);
      addTearDown(() async {
        bridge.stopReply = null;
        await host.stopAll();
        host.dispose();
        await bridge.dispose();
      });
      const code = 'aabb1122000011112222333344445555';
      expect(host.startSyntheticLedger(slot: LabLedgerSlot.b, code: code), isTrue);
      expect(host.appendSyntheticLedger(), isTrue);
      expect(await host.startGroup(organizer: organizer, room: '07'), isTrue);
      expect(host.canSharePosition, isFalse);
      final old = bridge.sessionId;
      expect(await host.startGroup(organizer: !organizer, room: '08'), isFalse);
      final release = Completer<void>();
      bridge.stopReply = release;
      final detaching = host.detachSyntheticRadio();
      await _until(() => bridge.stopCalls == 1, 'native cleanup started');
      expect(await host.startGroup(organizer: !organizer, room: '08'), isFalse);
      expect(host.appendSyntheticLedger(breakBefore: true), isTrue);
      release.completeError(StateError('simulated native timeout'));
      expect(await detaching, isFalse);
      expect(host.stopIncomplete, isTrue);
      expect(await host.startGroup(organizer: !organizer, room: '08'), isFalse);

      bridge.stopReply = null;
      expect(await host.detachSyntheticRadio(), isTrue);
      expect(host.stopIncomplete, isFalse);
      expect(host.inviteRoom, isNull);
      expect(host.hasTrustedPeer, isFalse);
      expect(await host.startGroup(organizer: !organizer, room: '07'), isTrue);
      expect(bridge.createCalls, 1);
      expect(bridge.sessionId, isNot(old));
      bridge.emit({'type': 'notification_stop_requested', 'session_id': old});
      await Future<void>.delayed(Duration.zero);
      expect(host.syntheticLedgerHistory.map((p) => p.key.pointId), [1, 3]);
    });
  }

  testWidgets('P4 pilot UI requires an opt-in and exposes sample, gap and Stop',
      (tester) async {
    final bridge = _MultiGroupBridge(37);
    final controller = WifiDirectLabController(platform: bridge);
    addTearDown(() async {
      controller.dispose();
      await bridge.dispose();
    });
    await tester.pumpWidget(MaterialApp(
      home: WifiDirectLabPage(controller: controller, integratedMode: true),
    ));
    await tester.pumpAndSettle();
    expect(controller.syntheticLedgerSlot, isNull);
    final start = find.byKey(const Key('wfd_p3_start'));
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('wfd_p3_confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.byKey(const Key('wfd_p3_slot')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Genera codice da condividere offline'));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(controller.syntheticLedgerSlot, LabLedgerSlot.a);
    for (final id in ['wfd_p3_add', 'wfd_p3_gap']) {
      final action = find.byKey(Key(id));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
    }
    expect(controller.syntheticLedgerHistory.map((p) => (p.key.pointId, p.segmentId)),
      [(1, 0), (3, 1)]);
    final stop = find.byKey(const Key('wfd_p3_stop'));
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(controller.syntheticLedgerSlot, isNull);
  });

  test('P4 three replicas hand off through a new owner and recover lost DATA',
      () async {
    final radios = List.generate(4, (i) => _MultiGroupBridge(i + 41));
    final sockets = List.generate(4, (_) => _P4Socket());
    final peers = List.generate(4, (i) => WifiDirectLabController(
      platform: radios[i], socketTransport: sockets[i], labPort: 0,
      positionTransportEnabled: true,
    ));
    addTearDown(() async {
      for (final peer in peers) {
        await peer.stopAll();
        peer.dispose();
      }
      for (final radio in radios) {
        await radio.dispose();
      }
    });

    Future<void> startOwner(int host) async {
      expect(await peers[host].startGroup(organizer: true, room: '07'), isTrue);
      radios[host].emit({
        'type': 'group_formed', 'role': 'group_owner',
        'group_owner_host': '127.0.0.1', 'port': 0,
      });
      await _until(() => peers[host].groupListeningPort != null, 'owner ready');
    }

    Future<void> join(int host, int guest) async {
      final client = peers[guest];
      final owner = peers[host];
      expect(await client.startGroup(organizer: false, room: '07'), isTrue);
      radios[guest].emit({
        'type': 'peers_updated',
        'peers': [
          {'peer_id': 'peer-01', 'status': 'available', 'group_hint': '07'},
        ],
      });
      await _until(() => client.groupCandidates.isNotEmpty, 'discovered group');
      expect(await client.requestConnect(peerId: 'peer-01', userConsented: true),
        isTrue);
      radios[guest].emit({
        'type': 'group_formed', 'role': 'client',
        'group_owner_host': '127.0.0.1', 'port': owner.groupListeningPort,
      });
      await _until(() => owner.inviteVerification != null &&
          client.inviteVerification != null, 'fresh visual codes for $host/$guest');
      expect(owner.inviteVerification, client.inviteVerification);
      client.approveGroupPeer();
      expect(client.isSocketOpen, isFalse);
      owner.approveGroupPeer();
      await _until(() => client.isSocketOpen, 'bilateral verification completed');
    }

    final (a, b, c, legacy) = (peers[0], peers[1], peers[2], peers[3]);
    for (var i = 0; i < 3; i++) {
      expect(peers[i].startSyntheticLedger(
        slot: LabLedgerSlot.values[i], code: _P4Socket.experimentCode,
      ), isTrue);
      expect(await peers[i].requestDiscovery(), isFalse);
      expect(peers[i].canStartBackgroundLab, isFalse);
      expect(peers[i].appendSyntheticLedger(), isTrue);
    }
    final expected = <LedgerPoint>{
      for (final peer in [a, b, c]) peer.syntheticLedgerHistory.single,
    };
    bool matches(WifiDirectLabController peer, Set<LedgerPoint> points) {
      final history = peer.syntheticLedgerHistory;
      return history.length == points.length && history.every(points.contains);
    }
    void addPoint(WifiDirectLabController peer, String author, {bool gap = false}) {
      expect(peer.appendSyntheticLedger(breakBefore: gap), isTrue);
      final point = peer.syntheticLedgerHistory.singleWhere((point) =>
        point.key.stream.originId == author && point.key.pointId > 1);
      expect(point.key.pointId, gap ? 3 : 2);
      expect(point.segmentId, gap ? 1 : 0);
      expect((point.latE7, point.lonE7, point.accuracyDm), (0, 0, 0));
      expected.add(point);
    }

    await startOwner(0);
    await join(0, 1);
    await join(0, 2);
    await _until(() => [a, b, c].every((peer) => matches(peer, expected)),
      'initial three-way union');
    expect(a.syntheticLedgerContacts.keys, unorderedEquals([LabLedgerSlot.b, LabLedgerSlot.c]));
    expect(await a.detachSyntheticRadio(), isTrue);
    await _until(() => b.canStartGroup && c.canStartGroup,
      'owner detach closes both old links and releases both client leases');
    expect([a, b, c].every((peer) => matches(peer, expected)), isTrue);
    await startOwner(0);
    await join(0, 1);
    await join(0, 2);
    expect(c.canSharePosition, isFalse);
    expect(await c.detachSyntheticRadio(), isTrue);
    expect(c.syntheticLedgerContacts, isEmpty);
    await _until(() => a.groupCounts == (2, 2) &&
      !a.syntheticLedgerContacts.containsKey(LabLedgerSlot.c),
      'graceful detach retires the old peer while the group remains active');
    addPoint(c, 'synth-c', gap: true);
    addPoint(a, 'synth-a');
    addPoint(b, 'synth-b');
    final withoutC = expected.where((p) => p.segmentId == 0).toSet();
    await _until(() => matches(a, withoutC) && matches(b, withoutC),
      'A and B exchange new points while C is away');

    expect(await b.detachSyntheticRadio(), isTrue);
    // A remains on the original group and never participates in B–C pairing.
    await startOwner(1);
    sockets[2].dropData = true;
    await join(1, 2);
    await _until(() => sockets[2].lostData && !c.isSocketOpen, 'DATA write lost');
    expect(b.syntheticLedgerHistory.any((point) => point.segmentId == 1), isFalse);
    expect(c.syntheticLedgerHistory.any((point) => point.segmentId == 1), isTrue);
    expect(await c.detachSyntheticRadio(), isTrue);
    expect(await b.detachSyntheticRadio(), isTrue);
    await startOwner(1);
    await join(1, 2);
    await _until(() => matches(b, expected) && matches(c, expected),
      'fresh vector recovers missing DATA and gives C the absent A delta');
    expect(c.syntheticLedgerContacts.keys.toSet(), {LabLedgerSlot.b});
    expect(c.syntheticLedgerContacts[LabLedgerSlot.b], {'synth-a', 'synth-b', 'synth-c', 'synth-d'});
    expect(matches(a, withoutC), isTrue);
    final revokedNumber = b.groupMembers.single.number;

    expect(await a.detachSyntheticRadio(), isTrue);
    await join(1, 0);
    await _until(() => matches(a, expected), 'B relays C delta back to A');
    expect([for (final peer in [a, b, c]) peer.syntheticLedgerConflicts], [0, 0, 0]);

    await b.removeGroupMember(revokedNumber);
    await _until(() => c.syntheticLedgerSlot == null, 'authenticated revocation ends C experiment');
    expect(b.syntheticLedgerHistory.any((p) => p.key.stream.originId == 'synth-c'), isFalse);
    expect(b.syntheticLedgerContacts, isEmpty);
    await join(1, 3);
    expect(await legacy.sendSingleProbe(userConsented: true), isTrue);
    await _until(() => legacy.acksConfirmedCount == 1, 'opt-out keeps bilateral ACK');
    expect((sockets[3].sent, sockets[3].received), (0, 0));
    expect(legacy.syntheticLedgerHistory, isEmpty);
    expect(sockets.any((socket) => socket.leakedCode), isFalse);
    expect(peers.any((peer) => peer.exportJsonl().contains(_P4Socket.experimentCode)), isFalse);
    expect(await b.detachSyntheticRadio(), isTrue);
    await _until(() => !legacy.isBackgroundLab, 'owner detach notifies the legacy client');
    expect(a.syntheticLedgerSlot, LabLedgerSlot.a);
    expect(b.syntheticLedgerSlot, LabLedgerSlot.b);
    await b.stopAll();
    expect(b.syntheticLedgerHistory, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));

  for (final action in ['Stop', 'notification', 'lease', 'lifecycle']) {
    test('P4 $action wins while radio release is pending', () async {
      final bridge = _MultiGroupBridge(38);
      var now = 0;
      final host = WifiDirectLabController(
        platform: bridge,
        elapsedMsProvider: () => now,
        syntheticLedgerLease: const Duration(milliseconds: 100),
      );
      addTearDown(() async {
        bridge.stopReply = null;
        await host.stopAll();
        host.dispose();
        await bridge.dispose();
      });
      expect(host.startSyntheticLedger(
        slot: LabLedgerSlot.a, code: 'aabb1122000011112222333344445555',
      ), isTrue);
      expect(host.appendSyntheticLedger(), isTrue);
      expect(await host.startGroup(organizer: false, room: '07'), isTrue);
      final release = Completer<void>();
      bridge.stopReply = release;
      final pending = host.detachSyntheticRadio();
      await _until(() => bridge.stopCalls == 1, 'native release is pending');
      switch (action) {
        case 'Stop':
          unawaited(host.stopAll());
        case 'notification':
          bridge.emit({'type': 'notification_stop_requested'});
        case 'lease':
          now = 100;
          await Future<void>.delayed(const Duration(milliseconds: 110));
        case 'lifecycle':
          unawaited(host.onAppLifecycleStateChanged(AppLifecycleState.detached));
      }
      await _until(() => host.syntheticLedgerSlot == null, 'experiment invalidated');
      expect(host.syntheticLedgerHistory, isEmpty);
      expect(host.appendSyntheticLedger(), isFalse);
      expect(await host.startGroup(organizer: true, room: '08'), isFalse);
      release.complete();
      expect(await pending, isFalse);
      expect(host.isBackgroundLab, isFalse);
      expect(host.syntheticLedgerSlot, isNull);
    });
  }

  test('native cleanup in progress has a dedicated start error', () async {
    final bridge = _CleanupBlockingBridge();
    final owner = WifiDirectLabController(platform: bridge);
    addTearDown(() async {
      owner.dispose();
      await bridge.dispose();
    });
    expect(await owner.startGroup(organizer: true, room: '07'), isFalse);
    expect(owner.lastError, contains('P2P_CLEANUP_IN_PROGRESS'));
    expect(owner.lastError, isNot(contains('Notifiche')));
    expect(owner.canStartGroup, isTrue);
  });

  for (final reason in [
    'notification_stop',
    'background_session_expired',
    'p2p_group_lost',
  ]) {
    test(
      'native terminal $reason releases the GPS lease and restores Outdoor',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const permissions = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        messenger.setMockMethodCallHandler(permissions, (call) async {
          if (call.method == 'requestPermissions') {
            return {for (final value in call.arguments as List) value: 1};
          }
          expect(call.method, 'checkPermissionStatus');
          return 1;
        });
        final previousPlatform = GeolocatorPlatform.instance;
        final previousSensors = SensorsPlatform.instance;
        final gps = _LeaseGpsPlatform();
        GeolocatorPlatform.instance = gps;
        SensorsPlatform.instance = _LeaseGpsSensors();
        final bridge = _LocationOwnerBridge();
        final location = LocationFusionService.instance;
        final owner = WifiDirectLabController(
          platform: bridge,
          positionTransportEnabled: true,
        );
        addTearDown(() async {
          await owner.stopAll();
          owner.dispose();
          await location.disposeService();
          await bridge.dispose();
          await gps.positions.close();
          GeolocatorPlatform.instance = previousPlatform;
          SensorsPlatform.instance = previousSensors;
          messenger.setMockMethodCallHandler(permissions, null);
        });

        expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
        await owner.setPositionSharing(true);
        expect(owner.sharesPosition, isTrue);
        expect(gps.starts, 1);
        expect(location.isRecordingTrack, isFalse);
        gps.fix();
        expect(location.last!.rawLat, 0);

        bridge.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
        await _until(
          () => owner.logs.any((e) => e.data['reason'] == 'p2p_group_lost'),
          'ordinary radio loss was handled',
        );
        expect(owner.sharesPosition, isTrue);
        expect(gps.positions.hasListener, isTrue);
        expect(gps.cancels, 0);

        final session = bridge.sessionId;
        bridge.emit({
          'type': 'p2p_disconnected',
          'reason': reason,
          'session_ended': true,
        });
        await _until(
          () => !owner.isBackgroundLab && !owner.radioOperationPending,
          'native terminal cleanup finished',
        );
        expect(owner.sharesPosition, isFalse);
        expect(gps.positions.hasListener, isFalse);
        expect(gps.cancels, 1);
        expect(location.last?.rawLat, isNull);
        bridge.emit({
          'type': 'p2p_disconnected',
          'reason': reason,
          'session_ended': true,
          'session_id': session,
        });
        await owner.stopAll();
        expect(gps.cancels, 1);

        await location.startOuting();
        expect(location.isRecordingTrack, isTrue);
        gps.fix();
        expect(location.last!.rawLat, 0);
        await location.disposeService();
        // Normal Outdoor keeps its cached raw diagnostic fix on stop.
        expect(location.last!.rawLat, 0);
        expect(gps.cancels, 2);

        if (reason == 'notification_stop') {
          expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
          final promotion = Completer<bool>();
          bridge.promotion = promotion;
          final enabling = owner.setPositionSharing(true);
          await _until(
            () => bridge.enableCalls == 2,
            'enable is pending in Android',
          );
          final disabling = owner.setPositionSharing(false);
          promotion.complete(true);
          await Future.wait([enabling, disabling]);
          expect(owner.sharesPosition, isFalse);
          expect(
            gps.starts,
            2,
            reason: 'Obsolete permission completion cannot start GPS',
          );
          expect(owner.isBackgroundLab, isTrue);
        }
      },
    );
  }

  test(
    'two authenticated clients share the Android owner and recover independently',
    () async {
      final bridges = List.generate(3, (index) => _MultiGroupBridge(index + 7));
      final (ownerBridge, firstBridge, secondBridge) = (
        bridges[0],
        bridges[1],
        bridges[2],
      );
      final workspace = await Directory.systemTemp.createTemp(
        'convoy-three-test-',
      );
      // This ordinary integration test uses a real loopback HTTP server.
      final previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousHttpOverrides);
      final ingress = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => ingress.close(force: true));
      final delivered = <Map>[];
      const token = 'phc_synthetic_local_only_do_not_use_remotely';
      ingress.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(body['token'], token);
        delivered.addAll((body['batch'] as List).cast<Map>());
        request.response.write('{"status":1}');
        await request.response.close();
      });
      var online = false;
      Future<bool> validated() async => online;
      final diagnostics = <int, BetaDiagnostics>{};
      for (final bridge in bridges) {
        final directory = Directory('${workspace.path}/${bridge.identity}');
        final cloud = identical(bridge, secondBridge);
        final collector = BetaDiagnostics(
          validatedInternet: validated,
          send: BetaDiagnostics.configuredSender(
            enabled: cloud,
            paused: false,
            token: token,
            validatedInternet: validated,
            loopback: Uri.parse('http://127.0.0.1:${ingress.port}/batch/'),
          ),
        );
        await collector.initialize(directory: directory);
        expect(collector.enable('synthetic-peer', upload: cloud), isTrue);
        diagnostics[bridge.identity] = collector;
      }
      addTearDown(() async {
        for (final collector in diagnostics.values) {
          await collector.revoke();
          collector.dispose();
        }
        await workspace.delete(recursive: true);
      });
      Future<Set<String>> groups(_MultiGroupBridge bridge) async {
        final export = await diagnostics[bridge.identity]!.exportJsonl();
        return {
          for (final line in export.split('\n').skip(1))
            if ((jsonDecode(line)['properties'] as Map)['group_corr_id']
                case final String id)
              id,
        };
      }

      final positionArchives = <int, LabPositionHistory>{};
      final peers = bridges
          .map(
            (bridge) => WifiDirectLabController(
              platform: bridge,
              groupDisplayName: bridge == ownerBridge ? 'Guida-A40' : 'Convoy-A40',
              diagnostics: diagnostics[bridge.identity],
              groupJoinQueueTimeout: const Duration(seconds: 3),
              positionTransportEnabled: true,
              positionHistoryFactory: (origin, nowMs) {
                final history = LabPositionHistory(
                  origin: origin,
                  random: Random(bridge.identity),
                  nowMs: nowMs,
                );
                positionArchives[bridge.identity] = history;
                return history;
              },
            ),
          )
          .toList();
      final (owner, first, second) = (peers[0], peers[1], peers[2]);
      addTearDown(() async {
        for (final peer in peers) {
          await peer.stopAll();
          peer.dispose();
        }
        for (final bridge in bridges) {
          await bridge.dispose();
        }
      });

      void announce(_MultiGroupBridge bridge) => bridge.emit({
        'type': 'peers_updated',
        'peers': [
          {'peer_id': 'peer-01', 'status': 'available', 'group_hint': '07'},
        ],
      });
      Future<void> openOwner() async {
        ownerBridge.emit({
          'type': 'group_formed',
          'role': 'group_owner',
          'group_owner_host': '127.0.0.1',
          'port': 0,
        });
        await _until(() => owner.groupListeningPort != null, 'listener ready');
      }

      void connectSocket(_MultiGroupBridge bridge) => bridge.emit({
        'type': 'group_formed',
        'role': 'client',
        'group_owner_host': '127.0.0.1',
        'port': owner.groupListeningPort,
      });
      Future<void> beginJoin(
        WifiDirectLabController peer,
        _MultiGroupBridge bridge,
      ) async {
        expect(await peer.startGroup(organizer: false, room: '07'), isTrue);
        announce(bridge);
        await _until(
          () => peer.groupCandidates.isNotEmpty,
          'new client finds organizer',
        );
        expect(
          await peer.requestConnect(peerId: 'peer-01', userConsented: true),
          isTrue,
        );
        connectSocket(bridge);
      }

      Future<void> approveJoin(WifiDirectLabController peer) async {
        await _until(
          () =>
              owner.inviteVerification != null &&
              peer.inviteVerification != null,
          'independent visual code',
        );
        expect(owner.inviteVerification, peer.inviteVerification);
        peer.approveGroupPeer();
        expect(peer.isSocketOpen, isFalse);
        owner.approveGroupPeer();
        await _until(() => peer.isSocketOpen, 'both approvals required');
      }

      Future<void> join(
        WifiDirectLabController peer,
        _MultiGroupBridge bridge,
      ) async {
        await beginJoin(peer, bridge);
        await approveJoin(peer);
      }

      expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
      expect(ownerBridge.createCalls, 1);
      await openOwner();
      expect(owner.groupCounts, (1, 1));
      expect(owner.backgroundStatus, contains('in attesa di partecipanti'));
      await beginJoin(second, secondBridge);
      await _until(
        () => owner.inviteVerification != null,
        'first request active',
      );
      await beginJoin(first, firstBridge);
      await _until(
        () =>
            owner.hasWaitingJoin &&
            first.backgroundStatus.contains('Richiesta in attesa'),
        'second request waits on its original socket',
      );
      expect(first.inviteVerification, isNull);
      final rejected = owner.groupMembers.single.number;
      await owner.removeGroupMember(rejected);
      await _until(
        () => second.groupEndMessage?.contains('rifiutato') == true,
        'the first client receives the voluntary rejection',
      );
      expect(second.lastError, isNull);
      await approveJoin(first);
      // This is the proof checkpoint, with location sharing still off.
      final groupId = (await groups(ownerBridge)).single;
      expect(await groups(firstBridge), {groupId});
      int rounds(WifiDirectLabController peer) => peer.logs
          .where((entry) => entry.data['state'] == 'synthetic_roundtrip')
          .length;
      await _until(() => rounds(first) == 1, 'AEAD through the controller');
      expect(ownerBridge.openedProofs, 1);
      final firstPositions = positionArchives[firstBridge.identity]!;
      expect(
        firstPositions.add(
          latitude: 6.5432109,
          longitude: 7.6543210,
          accuracyM: 4,
          ageMs: 15000,
        ),
        isTrue,
      );
      // Wait until it is strictly too old to offer as live, then enable offers.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      firstPositions.sharing = true;
      await _until(
        () => owner.groupPositions.single.historyCount == 1,
        'encrypted history with no live fix',
      );
      expect(owner.groupPositions.single.lat, isNull);
      expect(
        owner.logs.any(
          (e) =>
              e.data['stage'] == 'first_history_received' &&
              e.data['has_live'] == false,
        ),
        isTrue,
      );
      expect(
        firstPositions.add(
          latitude: 1.2345678,
          longitude: 2.3456789,
          accuracyM: 4,
          ageMs: 0,
        ),
        isTrue,
      );
      await _until(
        () =>
            owner.groupPositions.single.lat == 1.2345678 &&
            owner.remoteHistoryCount == 2,
        'encrypted live and history through the controller',
      );
      final timings = owner.logs.where(
        (e) => e.kind == WifiDirectLabEventKind.positionTiming,
      );
      expect(
        timings.map((e) => e.data['stage']),
        containsAllInOrder(['first_history_received', 'first_live_received']),
      );
      expect(
        first.logs.any((e) => e.data['stage'] == 'first_live_sent'),
        isTrue,
      );
      for (final sensitive in [
        '1.2345678',
        '2.3456789',
        '12345678',
        '23456789',
        '6.5432109',
        '7.654321',
        '65432109',
        '76543210',
      ]) {
        expect(owner.exportJsonl(), isNot(contains(sensitive)));
        expect(first.exportJsonl(), isNot(contains(sensitive)));
      }
      for (final row in timings) {
        expect(
          row.data.keys,
          everyElement(
            isIn(['stage', 'has_live', 'live_age_ms', 'participant']),
          ),
        );
      }

      expect(firstBridge.connectCalls, 1);
      expect(owner.hasWaitingJoin, isFalse);
      await _until(() => first.groupCounts == (2, 2), 'authenticated roster');
      final firstNumber = owner.groupMembers
          .singleWhere((peer) => peer.authorized)
          .number;
      expect(owner.peerPositionTrack(firstNumber), hasLength(2));
      final ownerPositions = positionArchives[ownerBridge.identity]!;
      for (final age in [5000, 0]) {
        expect(
          ownerPositions.add(
            latitude: 8.1234567,
            longitude: 9.7654321 + age / 1000000,
            accuracyM: 4,
            ageMs: age,
          ),
          isTrue,
        );
      }
      expect(first.peerPositionTrack(0), isEmpty);
      ownerPositions.sharing = true;
      await _until(
        () => first.peerPositionTrack(0).length == 2,
        'owner track is delivered on the reverse authorized link',
      );
      expect(first.peerPositionTrack(firstNumber), isEmpty);
      LabHistoryStats? historyOf(int number) => owner.ledgerLinkStats
          .where((link) => link.$1 == number)
          .firstOrNull
          ?.$2;
      await _until(
        () => historyOf(firstNumber)?.phase == LabHistoryPhase.converged,
        'initial authorized inventory',
      );

      // Both authorized archives advertise a legitimate burst while each
      // platform decrypt is slow but continues to make progress.
      ownerBridge.positionOpenDelay = const Duration(milliseconds: 350);
      firstBridge.positionOpenDelay = const Duration(milliseconds: 350);
      for (var index = 0; index < 16; index++) {
        for (final (archive, latitude) in [
          (firstPositions, 11.0),
          (ownerPositions, 12.0),
        ]) {
          expect(
            archive.add(
              latitude: latitude,
              longitude: index / 1000,
              accuracyM: 4,
              ageMs: 0,
            ),
            isTrue,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      await _until(
        () =>
            owner.peerPositionTrack(firstNumber).length == 18 &&
                first.peerPositionTrack(0).length == 18 ||
            owner.logs.any(
              (e) => e.data['reason'] == 'position_frame_rejected',
            ) ||
            first.logs.any(
              (e) => e.data['reason'] == 'position_frame_rejected',
            ),
        'valid bidirectional history burst must complete',
      );
      expect(
        [
          ...owner.logs,
          ...first.logs,
        ].where((entry) => entry.data['reason'] == 'position_frame_rejected'),
        isEmpty,
        reason:
            'Slow but progressing AEAD must not disconnect authorized peers',
      );
      expect(owner.peerPositionTrack(firstNumber), hasLength(18));
      expect(first.peerPositionTrack(0), hasLength(18));
      expect(rounds(first), 1);
      ownerBridge.positionOpenDelay = Duration.zero;
      firstBridge.positionOpenDelay = Duration.zero;

      final badSocket = await Socket.connect(
        '127.0.0.1',
        owner.groupListeningPort!,
      );
      final badClosed = Completer<void>();
      badSocket.listen((_) {}, onDone: () => badClosed.complete());
      badSocket.write(
        'LAB31:node-000000ff\nLH32:I:${'0' * 32}:${'A' * 86}==\n',
      );
      await badClosed.future.timeout(const Duration(seconds: 5));
      badSocket.destroy();
      expect(first.isSocketOpen, isTrue);
      expect(owner.groupCounts, (2, 2));
      expect(owner.ledgerLinkStats.length, 1);
      firstBridge.alterNextPosition = true;
      expect(
        firstPositions.add(
          latitude: 1.2345679,
          longitude: 2.3456789,
          accuracyM: 4,
          ageMs: 0,
        ),
        isTrue,
      );
      await _until(
        () => owner.logs.any(
          (event) => event.data['reason'] == 'position_open_rejected',
        ),
        'valid outer HMAC but altered AEAD closes socket',
      );
      await _until(
        () => first.isSocketOpen && rounds(first) >= 2,
        'an AEAD failure requires fresh peer proof',
      );

      final heldOpen = Completer<void>();
      ownerBridge.openPositionHold = heldOpen;
      final openCount = ownerBridge.positionOpensStarted;
      try {
        for (var i = 0; i < 12 && first.isSocketOpen; i++) {
          firstPositions.add(
            latitude: i / 10000,
            longitude: 0,
            accuracyM: 4,
            ageMs: 0,
          );
          await Future<void>.delayed(const Duration(milliseconds: 75));
        }
        await _until(
          () => owner.logs.any(
            (e) => e.data['reason'] == 'position_open_timeout',
          ),
          'stalled decrypt closes the authorized socket',
        );
        expect(
          ownerBridge.positionOpensStarted,
          openCount + 1,
          reason: 'One open runs at a time, including during a permanent stall',
        );
      } finally {
        ownerBridge.openPositionHold = null;
        heldOpen.complete();
      }
      await _until(
        () => first.isSocketOpen && rounds(first) >= 3,
        'peer recovers after a decrypt timeout',
      );

      expect(await groups(firstBridge), {groupId});
      await join(second, secondBridge);
      expect(await groups(secondBridge), {groupId});
      final ownerExport = await diagnostics[ownerBridge.identity]!
          .exportJsonl();
      final ownerEvents = ownerExport
          .split('\n')
          .skip(1)
          .map((line) => (jsonDecode(line)['properties'] as Map))
          .toList();
      final proofs = ownerEvents
          .where((row) => row['state'] == 'background_peer_verified')
          .toList();
      expect(proofs.length, 2, reason: 'One event per peer proof at the owner');
      expect(proofs.map((row) => row['peer_slot']).toSet(), hasLength(2));
      expect(
        ownerEvents.any((row) => row['reason'] == 'lp35_rejected'),
        isFalse,
        reason: 'Valid LP35 requests do not change counters or imply rejection',
      );
      await _until(
        () => first.groupCounts == (3, 3) && second.groupCounts == (3, 3),
        'two sockets online',
      );
      await _until(() => owner.groupPositions.length == 2 &&
          owner.groupPositions.every((peer) => peer.name == 'Convoy-A40') &&
          first.groupPositions.single.name == 'Guida-A40' &&
          second.groupPositions.single.name == 'Guida-A40',
          'authenticated display names stay on their individual links');
      expect(owner.groupPositions.map((peer) => peer.number).toSet(), hasLength(2));
      expect(owner.exportJsonl(), isNot(contains('Convoy-A40')));
      expect(ownerExport, isNot(contains('Convoy-A40')));
      final secondAgreements = secondBridge.agreements;
      final secondNumber = owner.groupMembers
          .singleWhere((peer) => peer.authorized && peer.number != firstNumber)
          .number;
      for (final number in [firstNumber, secondNumber]) {
        expect(await owner.sendGroupProbe(number), isTrue);
      }
      expect(await first.sendSingleProbe(userConsented: true), isTrue);
      expect(await second.sendSingleProbe(userConsented: true), isTrue);
      await _until(
        () =>
            owner.groupMembers
                .where((peer) => peer.authorized)
                .every((peer) => (peer.quality?.confirmed ?? 0) >= 1) &&
            first.acksConfirmedCount >= 1 &&
            second.acksConfirmedCount >= 1,
        'bidirectional ACKs for both slots',
      );

      for (final peer in peers) {
        await peer.onAppLifecycleStateChanged(AppLifecycleState.paused);
      }
      final paused = owner.logs.lastWhere(
        (event) => event.data['state'] == 'paused',
      );
      expect(paused.data['listener_ready'], isTrue);
      expect(paused.data['authenticated_clients'], 2);
      expect(paused.data['connected_clients'], 2);
      expect(paused.data.containsKey('socket_open'), isFalse);
      final beforeWifiOff = (await diagnostics[ownerBridge.identity]!.exportJsonl())
          .trim().split('\n').length - 1;
      firstBridge.environment = firstBridge.environment.copyWith(
        wifiEnabled: false,
        p2pStateEnabled: false,
      );
      firstBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': false,
        'wifi_enabled': false,
      });
      await _until(() => owner.groupCounts == (3, 2), 'one client offline');
      final outageEvents = (await diagnostics[ownerBridge.identity]!.exportJsonl())
          .split('\n')
          .skip(beforeWifiOff + 1)
          .map((line) => (jsonDecode(line)['properties'] as Map))
          .where((row) => row['peer_slot'] == firstNumber)
          .toList();
      final socketLosses = outageEvents.where((row) => row['source'] == 'socket');
      final streamErrors = outageEvents.where(
        (row) => row['state'] == 'error' && row['reason'] == 'SOCKET_STREAM_ERROR',
      );
      // The stream error callback can close the established link before EOF.
      // Accept that path only with its raw error on the same connection.
      expect(socketLosses, contains(predicate<Map>((row) {
        return const {
          'remote_socket_closed', 'socket_stream_error', 'ledger_write_failed',
          'position_seal_failed', 'peer_proof_send_failed',
        }.contains(row['reason']) ||
            (row['reason'] == 'socket_setup_failed' && streamErrors.any(
              (error) => (error['seq_no'] as int) < (row['seq_no'] as int),
            ));
      }, 'socket loss for the established client')));
      final beforeOutage = owner.peerPositionTrack(firstNumber).length;
      expect(beforeOutage, greaterThan(1));
      expect(
        firstPositions.add(
          latitude: 7.1122334,
          longitude: 6.1122334,
          accuracyM: 4,
          ageMs: 0,
        ),
        isTrue,
      );
      expect(
        owner
            .peerPositionTrack(firstNumber)
            .any((point) => point.latE7 == 71122334),
        isFalse,
      );
      expect(first.addSyntheticObservations(), 120);
      expect(owner.addSyntheticObservations(), 120);
      expect(first.ledgerLocalCount, greaterThanOrEqualTo(120));
      await _until(
        () => first.ledgerLocalCount! > 120,
        'periodic observations continue with the client radio disabled',
      );
      final priorAcks = second.acksConfirmedCount;
      expect(await second.sendSingleProbe(userConsented: true), isTrue);
      await _until(
        () => second.acksConfirmedCount > priorAcks,
        'other client continues',
      );
      firstBridge.environment = firstBridge.environment.copyWith(
        wifiEnabled: true,
        p2pStateEnabled: true,
      );
      firstBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': true,
        'wifi_enabled': true,
      });
      await _until(
        () => firstBridge.discoverCalls >= 2,
        'client searches again',
      );
      announce(firstBridge);
      await _until(
        () => firstBridge.connectCalls == 2,
        'rejoin the same owner alias',
      );
      connectSocket(firstBridge);
      await _until(
        () => owner.groupCounts == (3, 3) && first.isSocketOpen,
        'individual socket restored',
      );
      expect(firstBridge.agreements, 1);
      await _until(
        () =>
            owner
                .peerPositionTrack(firstNumber)
                .where((point) => point.latE7 == 71122334)
                .length ==
            1,
        'retrieve the fix recorded while disconnected without a duplicate',
      );
      expect(
        second.peerPositionTrack(0).every((point) => point.latE7 != 71122334),
        isTrue,
      );
      await _until(
        () => rounds(first) >= 2,
        'AEAD is re-established after reconnect',
      );
      expect(owner.groupPositions.singleWhere((peer) => peer.number == firstNumber).name,
          'Convoy-A40');
      expect(first.groupPositions.single.name, 'Guida-A40');

      expect(secondBridge.agreements, secondAgreements);
      await _until(
        () => historyOf(firstNumber)?.phase == LabHistoryPhase.syncing,
        'first client has a history backlog',
      );
      final firstAcksDuringRecovery = first.acksConfirmedCount;
      final secondAcksDuringRecovery = second.acksConfirmedCount;
      expect(await first.sendSingleProbe(userConsented: true), isTrue);
      expect(await second.sendSingleProbe(userConsented: true), isTrue);
      await _until(
        () =>
            first.acksConfirmedCount > firstAcksDuringRecovery &&
            second.acksConfirmedCount > secondAcksDuringRecovery,
        'live ACKs on both sockets during history recovery',
      );
      expect(historyOf(firstNumber)?.phase, LabHistoryPhase.syncing);
      await _until(
        () =>
            (historyOf(firstNumber)?.recovered ?? 0) >= 120 &&
            historyOf(firstNumber)?.phase == LabHistoryPhase.converged &&
            (historyOf(secondNumber)?.phase == LabHistoryPhase.converged) &&
            (first.ledgerLinkStats.single.$2.recovered) >= 120 &&
            (second.ledgerLinkStats.single.$2.recovered) >= 120,
        'all authenticated authors recover independently',
      );
      expect(historyOf(firstNumber)?.conflicts, 0);
      final recoveryExport = await diagnostics[ownerBridge.identity]!
          .exportJsonl();
      final recoveryEvents = recoveryExport
          .split('\n')
          .skip(1)
          .map((line) => jsonDecode(line)['properties'] as Map)
          .toList();
      final clientRecovery = await diagnostics[firstBridge.identity]!
          .exportJsonl();
      final clientRecoveryEvents = clientRecovery
          .split('\n')
          .skip(1)
          .map((line) => jsonDecode(line)['properties'] as Map);
      expect(
        clientRecoveryEvents.firstWhere(
          (row) => row['state'] == 'group_formed' && row['peer_slot'] == null,
        ),
        isNotNull,
      );
      expect(
        clientRecoveryEvents.singleWhere(
          (row) => row['state'] == 'paused',
        )['peer_slot'],
        isNull,
      );
      expect(
        clientRecoveryEvents.singleWhere(
          (row) => row['state'] == 'background_peer_verified',
        )['peer_slot'],
        0,
      );
      expect(
        clientRecoveryEvents.any(
          (row) =>
              row['reason'] == 'wifi_disabled' &&
              row['source'] == 'android_p2p',
        ),
        isTrue,
      );
      expect(
        recoveryEvents.where(
          (row) =>
              row['protocol'] == 'LP35' &&
              (row['rx_requests'] as int? ?? 0) > 0,
        ),
        isNotEmpty,
        reason: 'The real LP35 Q traffic contributes to per-link counters',
      );
      expect(
        recoveryEvents.where((row) => row['reason'] == 'lp35_rejected'),
        isEmpty,
      );
      final ledgerEvents = owner.logs.where(
        (entry) => entry.kind.wireName == 'ledger_sync',
      );
      expect(
        ledgerEvents.any((entry) => entry.data['state'] == 'interrupted'),
        isTrue,
      );
      expect(
        ledgerEvents.any(
          (entry) =>
              entry.data['state'] == 'backlog' &&
              (entry.data['missing'] as int) >= 120,
        ),
        isTrue,
      );
      expect(
        ledgerEvents.any(
          (entry) =>
              entry.data['state'] == 'converged' &&
              (entry.data['recovered'] as int) >= 120,
        ),
        isTrue,
      );
      final probe = await Socket.connect(
        '127.0.0.1',
        owner.groupListeningPort!,
      );
      try {
        probe.writeln('LAB31:node-000000ff');
        expect(
          await probe
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .first
              .timeout(const Duration(seconds: 5)),
          contains('LAB33_FULL'),
        );
      } finally {
        probe.destroy();
      }
      expect(historyOf(secondNumber)?.recovered, lessThan(20));

      ownerBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': false,
        'wifi_enabled': false,
      });
      firstBridge.emit({
        'type': 'p2p_disconnected',
        'reason': 'p2p_group_lost',
      });
      secondBridge.emit({
        'type': 'p2p_disconnected',
        'reason': 'p2p_group_lost',
      });
      await _until(
        () => owner.groupListeningPort == null && owner.groupCounts == (3, 1),
        'radio loss preserves both members',
      );
      ownerBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': true,
        'wifi_enabled': true,
      });
      await _until(
        () => ownerBridge.createCalls == 2,
        'organizer recreates the Android group',
      );
      await openOwner();
      connectSocket(firstBridge);
      connectSocket(secondBridge);
      await _until(
        () =>
            owner.groupCounts == (3, 3) &&
            first.isSocketOpen &&
            second.isSocketOpen,
        'both members reauthenticate',
      );

      firstBridge.emit({'type': 'notification_stop_requested'});
      await _until(
        () => !first.isBackgroundLab && !first.radioOperationPending,
        'notification requests voluntary leave',
      );
      await _until(
        () =>
            owner.groupCounts == (2, 2) &&
            owner.groupMembers.any((p) => p.status == 'Uscito dal gruppo'),
        'voluntary exit leaves the other member online',
      );
      expect(second.isSocketOpen, isTrue);
      expect(owner.peerPositionTrack(firstNumber), isEmpty);
      final heldSeal = Completer<void>();
      firstBridge.sealHold = heldSeal;
      final sealsBefore = firstBridge.sealsStarted;
      final roundsBefore = rounds(first);
      await join(first, firstBridge);
      await _until(
        () => firstBridge.sealsStarted > sealsBefore,
        'seal is pending at revocation',
      );
      await _until(
        () => owner.groupCounts == (3, 3),
        'new approval after leaving',
      );
      final rejoined = owner.groupMembers.firstWhere(
        (member) => member.authorized && member.number != secondNumber,
      );
      ownerPositions.sharing = true;
      await owner.removeGroupMember(rejoined.number);
      expect(ownerPositions.sharing, isTrue);
      expect(owner.peerPositionTrack(rejoined.number), isEmpty);
      await _until(
        () =>
            !first.isBackgroundLab &&
            first.groupEndMessage!.contains('revocato'),
        'authenticated revocation reaches the selected client',
      );
      heldSeal.complete();
      firstBridge.sealHold = null;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rounds(first), roundsBefore);
      expect(owner.groupCounts, (2, 2));
      expect(second.isSocketOpen, isTrue);
      expect(owner.addSyntheticObservations(512), greaterThan(0));
      expect(owner.ledgerLocalCount, 512);
      expect(owner.addSyntheticObservations(), 0);
      expect(
        owner.logs.where((entry) => entry.data['state'] == 'archive_saturated'),
        hasLength(1),
      );
      expect(
        delivered,
        isEmpty,
        reason: 'No Internet validated during the LAB',
      );
      online = true;
      await _until(
        () => delivered.isNotEmpty && second.isBackgroundLab,
        'the normal LAB tick drains after Internet validation',
      );
      ownerBridge.emit({'type': 'notification_stop_requested'});
      await _until(
        () => second.groupEndMessage != null && !second.isBackgroundLab,
        'explicit group termination',
      );
      await _until(
        () => ownerBridge.stopCalls == 1 && !owner.radioOperationPending,
        'organizer finishes notification cleanup',
      );
      final secondCollector = diagnostics[secondBridge.identity]!;
      await _until(
        () =>
            delivered.any((row) => row['properties']['final'] == true) &&
            secondCollector.pending == 0,
        'the normal LAB Stop drains the consented offline journal automatically',
      );
      final exported = (await secondCollector.exportJsonl())
          .split('\n')
          .skip(1)
          .map((row) => jsonDecode(row))
          .toList();
      expect(delivered, exported);
      expect(
        delivered.any((row) => row['properties']['final'] == true),
        isTrue,
      );
      online = false;
      expect(owner.groupListeningPort, isNull);
      for (final peer in peers) {
        expect(peer.ledgerLocalCount, isNull);
        expect(peer.ledgerLinkStats, isEmpty);
        expect(peer.personalPositionTrack, isEmpty);
        expect(peer.peerPositionTrack(0), isEmpty);
      }

      expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
      await openOwner();
      await beginJoin(first, firstBridge);
      await _until(() => owner.inviteVerification != null, 'active request');
      await beginJoin(second, secondBridge);
      await _until(() => owner.hasWaitingJoin, 'queue before timeout');
      await _until(
        () => second.groupEndMessage?.contains('scaduto') == true,
        'queued guest sees a timeout',
      );
      expect(owner.hasWaitingJoin, isFalse);
      expect(owner.inviteVerification, first.inviteVerification);
      await beginJoin(second, secondBridge);
      await _until(() => owner.hasWaitingJoin, 'another request can queue');
      await approveJoin(first);
      await _until(
        () => !owner.hasWaitingJoin,
        'first approval advances the queue',
      );
      expect(second.isSocketOpen, isFalse);
      final agreements = firstBridge.agreements;
      firstBridge.emit({
        'type': 'p2p_disconnected',
        'reason': 'p2p_group_lost',
      });
      await _until(() => owner.groupCounts == (2, 1), 'first socket offline');
      connectSocket(firstBridge);
      await _until(
        () => owner.groupCounts == (2, 2),
        'authorized peer bypasses pending approval',
      );
      expect(firstBridge.agreements, agreements);
      final heldAtStop = Completer<void>();
      final beforeStopRoundtrips = rounds(second);
      final beforeStopSeals = secondBridge.sealsStarted;
      secondBridge.sealHold = heldAtStop;
      await approveJoin(second);
      expect(owner.groupCounts, (3, 3));
      await _until(
        () => secondBridge.sealsStarted > beforeStopSeals,
        'seal is pending at Stop',
      );
      await owner.stopAll();
      heldAtStop.complete();
      secondBridge.sealHold = null;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rounds(second), beforeStopRoundtrips);
      await _until(
        () => !first.isBackgroundLab && !second.isBackgroundLab,
        'end group',
      );

      expect(await owner.startGroup(organizer: true, room: '07'), isTrue);
      await openOwner();
      await beginJoin(first, firstBridge);
      await _until(
        () => owner.inviteVerification != null,
        'active before Stop',
      );
      await beginJoin(second, secondBridge);
      await _until(() => owner.hasWaitingJoin, 'queued before Stop');
      await owner.stopAll();
      await _until(
        () => !first.isBackgroundLab && !second.isBackgroundLab,
        'Stop closes both pending sockets',
      );
      expect(owner.hasWaitingJoin, isFalse);
      expect(owner.groupListeningPort, isNull);
    },
    timeout: const Timeout(Duration(seconds: 55)),
  );

  test(
    'LAB proof rejects wrong codes, reflection, replay and modified data',
    () {
      final code = WifiDirectLabPairing.newCode();
      WifiDirectLabPairing owner() =>
          WifiDirectLabPairing(code, owner: true, localNode: 'node-00000001');
      WifiDirectLabPairing client([String? other]) => WifiDirectLabPairing(
        other ?? code,
        owner: false,
        localNode: 'node-00000002',
      );
      final group = owner();
      final peer = client();
      expect(() => group.deriveAeadKey(outgoing: true), throwsStateError);
      final groupProof = group.receive(peer.hello).reply!;
      final peerProof = peer.receive(group.hello).reply!;
      expect(() => group.receive(groupProof), throwsFormatException);
      group.receive(peerProof);
      peer.receive(groupProof);
      expect(
        group.deriveAeadKey(outgoing: true),
        peer.deriveAeadKey(outgoing: false),
      );
      expect(
        group.deriveAeadKey(outgoing: false),
        peer.deriveAeadKey(outgoing: true),
      );
      expect(
        group.deriveAeadKey(outgoing: true),
        isNot(group.deriveAeadKey(outgoing: false)),
      );

      final message = group.seal('synthetic probe');
      expect(() => peer.receive('${message}changed'), throwsFormatException);
      expect(peer.receive(message).payload, 'synthetic probe');
      expect(() => peer.receive(message), throwsFormatException);

      final nextGroup = owner();
      final nextPeer = client();
      final nextGroupProof = nextGroup.receive(nextPeer.hello).reply!;
      final nextPeerProof = nextPeer.receive(nextGroup.hello).reply!;
      expect(() => nextGroup.receive(peerProof), throwsFormatException);
      nextGroup.receive(nextPeerProof);
      nextPeer.receive(nextGroupProof);
      expect(
        nextGroup.deriveAeadKey(outgoing: true),
        isNot(group.deriveAeadKey(outgoing: true)),
      );
      expect(() => nextPeer.receive(message), throwsFormatException);

      final stranger = client(WifiDirectLabPairing.newCode());
      final anotherGroup = owner();
      anotherGroup.receive(stranger.hello);
      final strangerProof = stranger.receive(anotherGroup.hello).reply!;
      expect(() => anotherGroup.receive(strangerProof), throwsFormatException);
      expect(() => anotherGroup.seal('synthetic probe'), throwsStateError);
    },
  );

  test('background TCP probes, same-peer radio recovery and Stop', () async {
    final a = _BackgroundBridge();
    final b = _BackgroundBridge();
    final tcpA = TcpWifiDirectSocketTransport();
    final tcpB = TcpWifiDirectSocketTransport();
    final owner = WifiDirectLabController(platform: a, socketTransport: tcpA);
    final client = WifiDirectLabController(platform: b, socketTransport: tcpB);
    addTearDown(() async {
      owner.dispose();
      client.dispose();
      await a.dispose();
      await b.dispose();
    });

    final code = WifiDirectLabPairing.newCode();
    expect(await owner.startBackgroundLab(code), isTrue);
    expect(await client.startBackgroundLab(code), isTrue);
    await owner.requestDiscovery();
    await client.requestDiscovery();

    void peers(_BackgroundBridge bridge, String alias) => bridge.emit({
      'type': 'peers_updated',
      'peers': [
        {'peer_id': alias, 'status': 'available'},
      ],
    });
    peers(a, 'peer-01');
    await _until(() => owner.peers.isNotEmpty, 'first Android discovery');
    expect(
      await owner.requestConnect(peerId: 'peer-01', userConsented: true),
      isTrue,
    );

    Future<void> formGroup() async {
      a.emit({
        'type': 'group_formed',
        'role': 'group_owner',
        'group_owner_host': '127.0.0.1',
        'port': 0,
      });
      await _until(() => tcpA.boundPort != null, 'owner listens on loopback');
      b.emit({
        'type': 'group_formed',
        'role': 'client',
        'group_owner_host': '127.0.0.1',
        'port': tcpA.boundPort,
      });
      await _until(
        () => owner.isSocketOpen && client.isSocketOpen,
        'peer proof accepted',
      );
    }

    await formGroup();
    await owner.onAppLifecycleStateChanged(AppLifecycleState.paused);
    await client.onAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(
      await owner.sendProbeBatch(
        userConsented: true,
        count: 5,
        interval: Duration.zero,
      ),
      5,
    );
    await _until(
      () => owner.acksConfirmedCount >= 5,
      'verified ACKs while hidden',
    );
    expect(owner.quality.label, 'Stabile');
    expect(owner.quality.ackPercentage, 100);

    a.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
    b.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
    await _until(
      () => a.discoverCalls >= 2 && b.discoverCalls >= 2,
      'recovery scans on both peers',
    );
    peers(a, 'peer-02');
    await _until(
      () => a.discoverCalls >= 3,
      'initiator searches again instead of choosing another alias',
    );
    expect(a.connectCalls, 1);
    expect(b.connectCalls, 0);
    peers(a, 'peer-01');
    await _until(
      () => a.connectCalls == 2,
      'initiator reuses the previously approved alias',
    );
    expect(a.lastConnectedPeerId, 'peer-01');
    expect(b.connectCalls, 0);
    await formGroup();
    expect(await client.sendSingleProbe(userConsented: true), isTrue);
    await _until(
      () => client.acksConfirmedCount > 0,
      'application delivery after recovery',
    );
    expect(owner.quality.interruptions, 1);
    expect(owner.exportJsonl(), isNot(contains(code)));
    expect(owner.exportJsonl(), isNot(contains('L1A:')));

    final oldId = a.sessionId;
    a.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
    await _until(
      () => !owner.isGroupFormed,
      'second outage starts before Stop',
    );
    await owner.stopAll();
    b.emit({
      'type': 'p2p_disconnected',
      'reason': 'notification_stop',
      'session_ended': true,
    });
    await _until(
      () => !client.isBackgroundLab,
      'notification Stop ends the passive side',
    );
    final discoveryCount = a.discoverCalls;
    a.emit({
      'type': 'group_formed',
      'role': 'group_owner',
      'session_id': oldId,
    });
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(a.discoverCalls, discoveryCount);
    expect(owner.isSocketOpen, isFalse);
    expect(client.isSocketOpen, isFalse);
    expect(owner.isBackgroundLab, isFalse);
  }, timeout: const Timeout(Duration(seconds: 38)));
  for (final organizerOwnsGroup in [true, false]) {
    test(
      'group join, Wi-Fi toggle and authenticated leave (organizer is Android owner: $organizerOwnsGroup)',
      () async {
        final ready = Completer<void>();
        final hostBridge = _GroupBridge(5, keyReady: ready.future);
        final guestBridge = _GroupBridge(7);
        final tcpHost = TcpWifiDirectSocketTransport();
        final tcpGuest = TcpWifiDirectSocketTransport();
        final host = WifiDirectLabController(
          platform: hostBridge,
          socketTransport: tcpHost,
        );
        final guest = WifiDirectLabController(
          platform: guestBridge,
          socketTransport: tcpGuest,
        );
        addTearDown(() async {
          if (!ready.isCompleted) ready.complete();
          host.dispose();
          guest.dispose();
          await hostBridge.dispose();
          await guestBridge.dispose();
        });

        expect(await host.startGroup(organizer: true, room: '07'), isTrue);
        expect(await guest.startGroup(organizer: false, room: '07'), isTrue);
        expect(hostBridge.announcedRoom, '07');
        expect(guestBridge.announcedRoom, isNull);
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-01', 'status': 'available', 'group_hint': '07'},
            {'peer_id': 'peer-02', 'status': 'available', 'group_hint': '08'},
            {'peer_id': 'peer-03', 'status': 'available', 'group_hint': '07'},
          ],
        });
        await _until(
          () => guest.groupCandidates.length == 2,
          'both matching invites stay visible',
        );
        expect(
          await guest.requestConnect(peerId: 'peer-02', userConsented: true),
          isFalse,
        );
        expect(guestBridge.connectCalls, 0);
        expect(
          await guest.requestConnect(peerId: 'peer-01', userConsented: true),
          isTrue,
        );

        Future<void> formGroup() async {
          final (nativeOwner, client, server) = organizerOwnsGroup
              ? (hostBridge, guestBridge, tcpHost)
              : (guestBridge, hostBridge, tcpGuest);
          nativeOwner.emit({
            'type': 'group_formed',
            'role': 'group_owner',
            'group_owner_host': '127.0.0.1',
            'port': 0,
          });
          await _until(
            () => server.boundPort != null,
            'Android owner is listening',
          );
          client.emit({
            'type': 'group_formed',
            'role': 'client',
            'group_owner_host': '127.0.0.1',
            'port': server.boundPort,
          });
        }

        await formGroup();
        await _until(
          () => tcpHost.isSocketOpen && tcpGuest.isSocketOpen,
          'tentative TCP is open before Android returns the organizer key',
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(host.inviteVerification, isNull);
        expect(guest.inviteVerification, isNull);
        ready.complete();
        await _until(
          () =>
              host.inviteVerification != null &&
              guest.inviteVerification != null,
          'both devices can compare the invite',
        );
        expect(host.inviteVerification, guest.inviteVerification);
        final verification = host.inviteVerification!;
        guest.approveGroupPeer();
        expect(host.hasTrustedPeer, isFalse);
        expect(await guest.sendSingleProbe(userConsented: true), isFalse);
        host.approveGroupPeer();
        await _until(
          () => host.isSocketOpen && guest.isSocketOpen,
          'both approvals unlock the protocol',
        );
        expect(await guest.sendSingleProbe(userConsented: true), isTrue);
        await _until(
          () => guest.acksConfirmedCount == 1,
          'first authenticated probe is acknowledged',
        );
        expect(host.exportJsonl(), isNot(contains(verification)));
        expect(host.exportJsonl(), isNot(contains('group_hint')));

        await host.onAppLifecycleStateChanged(AppLifecycleState.paused);
        await guest.onAppLifecycleStateChanged(AppLifecycleState.paused);
        guestBridge.environment = guestBridge.environment.copyWith(
          wifiEnabled: false,
          p2pStateEnabled: false,
        );
        guestBridge.emit({
          'type': 'p2p_state_changed',
          'enabled': false,
          'wifi_enabled': false,
        });
        guestBridge.emit({
          'type': 'p2p_disconnected',
          'reason': 'p2p_channel_disconnected',
        });
        if (!organizerOwnsGroup) {
          hostBridge.emit({
            'type': 'p2p_disconnected',
            'reason': 'p2p_group_lost',
          });
        }
        await _until(
          () => guest.backgroundStatus == 'Scollegato · in attesa del Wi-Fi',
          'Wi-Fi off keeps the authorized guest waiting',
        );
        expect(guest.hasTrustedPeer, isTrue);
        expect(guestBridge.stopCalls, 0);
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(guestBridge.discoverCalls, 1);
        guestBridge.environment = guestBridge.environment.copyWith(
          wifiEnabled: true,
          p2pStateEnabled: true,
        );
        // In the other role, simulate Android missing the enable callback and
        // let the periodic environment snapshot notice the restored radio.
        if (organizerOwnsGroup) {
          guestBridge.emit({
            'type': 'p2p_state_changed',
            'enabled': true,
            'wifi_enabled': true,
          });
        }
        await _until(
          () => guestBridge.discoverCalls >= 2,
          'automatic discovery after Wi-Fi on',
        );
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-02', 'status': 'available'},
          ],
        });
        await _until(
          () => guestBridge.discoverCalls >= 3 && !guest.radioOperationPending,
          'a different alias is never selected',
        );
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-02', 'status': 'available'},
          ],
        });
        await _until(
          () => guest.peers.any((peer) => peer.peerId == 'peer-02'),
          'the alternative peer is visible before a manual request',
        );
        expect(guest.hasTrustedPeer, isTrue);
        // The current LAB protects the old radio lease even when the user
        // explicitly selects another peer or tries to start as organizer.
        expect(
          await guest.requestConnect(peerId: 'peer-02', userConsented: true),
          isFalse,
        );
        expect(await guest.startGroup(organizer: true, room: '07'), isFalse);
        expect(guestBridge.connectCalls, 1);
        guestBridge.emit({
          'type': 'peers_updated',
          'peers': [
            {'peer_id': 'peer-01', 'status': 'available'},
          ],
        });
        await _until(
          () => guestBridge.connectCalls == 2,
          'previously authorized peer is reused',
        );
        expect(hostBridge.connectCalls, 0);
        await formGroup();
        await _until(
          () => host.isSocketOpen && guest.isSocketOpen,
          'same peer is authenticated again',
        );
        expect(hostBridge.agreements, 1);
        expect(guestBridge.agreements, 1);
        final priorAcks = host.acksConfirmedCount;
        expect(await host.sendSingleProbe(userConsented: true), isTrue);
        await _until(
          () => host.acksConfirmedCount > priorAcks,
          'probe acknowledged in the other direction',
        );

        await host.stopAll();
        await _until(
          () => guest.logs.any((entry) => entry.data['source'] == 'peer_stop'),
          'verified leave stops the other participant',
        );
        expect(guest.isBackgroundLab, isFalse);
        expect(guest.peerLeftGroup, isTrue);
      },
    );
  }

  test(
    'a premature invite frame closes the group without exporting its contents',
    () async {
      final bridge = _GroupBridge(5);
      final tcp = TcpWifiDirectSocketTransport();
      final controller = WifiDirectLabController(
        platform: bridge,
        socketTransport: tcp,
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.dispose();
      });
      expect(await controller.startGroup(organizer: true, room: '07'), isTrue);
      bridge.emit({
        'type': 'group_formed',
        'role': 'group_owner',
        'group_owner_host': '127.0.0.1',
        'port': 0,
      });
      await _until(() => tcp.boundPort != null, 'Android owner is listening');
      final unapproved = await Socket.connect('127.0.0.1', tcp.boundPort!);
      addTearDown(unapproved.destroy);
      unapproved.listen((_) {});
      unapproved.write('G1R:unapproved_fixture_payload\n');
      await _until(
        () => controller.logs.any(
          (entry) => entry.data['reason'] == 'group_invite_frame_order',
        ),
        'out-of-order frame is explicitly rejected',
      );
      expect(controller.isBackgroundLab, isFalse);
      expect(controller.hasTrustedPeer, isFalse);
      expect(controller.probesSentCount, 0);
      expect(
        controller.exportJsonl(),
        isNot(contains('unapproved_fixture_payload')),
      );
    },
  );

  testWidgets('long outage keeps a bounded cadence and Stop cancels it', (
    tester,
  ) async {
    final hostBridge = _GroupBridge(5);
    final guestBridge = _GroupBridge(7);
    final (hostSocket, guestSocket) =
        PairedInMemorySocketTransport.createPair();
    hostSocket.deferWrites = true;
    guestSocket.deferWrites = true;
    final host = WifiDirectLabController(
      platform: hostBridge,
      socketTransport: hostSocket,
    );
    final guest = WifiDirectLabController(
      platform: guestBridge,
      socketTransport: guestSocket,
    );
    try {
      expect(await host.startGroup(organizer: true, room: '07'), isTrue);
      expect(await guest.startGroup(organizer: false, room: '07'), isTrue);
      hostBridge.emit({
        'type': 'group_formed',
        'role': 'group_owner',
        'group_owner_host': '127.0.0.1',
      });
      guestBridge.emit({
        'type': 'group_formed',
        'role': 'client',
        'group_owner_host': '127.0.0.1',
      });
      await tester.pump();
      expect(host.inviteVerification, isNotNull);
      expect(host.inviteVerification, guest.inviteVerification);
      host.approveGroupPeer();
      guest.approveGroupPeer();
      await tester.pump();
      expect(host.hasTrustedPeer, isTrue);
      expect(guest.hasTrustedPeer, isTrue);
      for (final bridge in [hostBridge, guestBridge]) {
        bridge.emit({'type': 'p2p_disconnected', 'reason': 'p2p_group_lost'});
      }
      await tester.pump();

      Iterable<Object?> delays() => host.logs
          .where(
            (event) => event.data['state'] == 'background_recovery_scheduled',
          )
          .map((event) => event.data['delay_seconds']);
      const initial = [2, 4, 8, 16, 30, 30];
      for (final seconds in initial) {
        await tester.pump(Duration(seconds: seconds));
      }
      expect(delays(), [...initial, 60]);
      final scans = hostBridge.discoverCalls;
      await tester.pump(const Duration(seconds: 59));
      expect(hostBridge.discoverCalls, scans);
      await tester.pump(const Duration(seconds: 1));
      expect(hostBridge.discoverCalls, scans + 1);
      expect(hostBridge.announcedRoom, isNull);
      expect(host.hasTrustedPeer, isTrue);
      expect(hostBridge.connectCalls, 0);

      hostBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': false,
        'wifi_enabled': false,
      });
      await tester.pump();
      expect(host.hasTrustedPeer, isTrue);
      await host.stopAll();
      hostBridge.emit({
        'type': 'p2p_state_changed',
        'enabled': true,
        'wifi_enabled': true,
      });
      await guest.stopAll();
      await tester.pump(const Duration(seconds: 60));
      expect(hostBridge.discoverCalls, scans + 1);
      expect(host.isBackgroundLab, isFalse);
    } finally {
      host.dispose();
      guest.dispose();
      await hostBridge.dispose();
      await guestBridge.dispose();
    }
  });
}
