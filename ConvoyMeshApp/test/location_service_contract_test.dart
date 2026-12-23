import 'dart:async';

import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/location/outing_gps_diagnostics.dart';
import 'package:convoy_mesh/main.dart' show AppShell;
import 'package:convoy_mesh/services/diagnostic_capture_bridge.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart' show AppLifecycleState, MaterialApp, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Exercises the real service, estimator and track writer. Only the platform
/// input and wall clock are substituted. This does not validate Android GNSS,
/// sensors, foreground-service survival or physical walking.
class _LocationPlatform extends GeolocatorPlatform {
  final positions = StreamController<Position>.broadcast(sync: true);
  final statuses = StreamController<ServiceStatus>.broadcast(sync: true);
  final requestedSettings = <LocationSettings>[];
  bool serviceEnabled = true;
  Future<bool> Function()? readServiceEnabled;

  @override
  Future<bool> isLocationServiceEnabled() async =>
      readServiceEnabled?.call() ?? serviceEnabled;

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

class _Harness {
  static final epoch = DateTime.utc(2026, 1, 1);
  DateTime now = epoch;
  final platform = _LocationPlatform();
  final sensors = _SilentSensors();
  late final LocationFusionService service = LocationFusionService.forTest(
    now: () => now,
  );

  void receive(
    int sourceSeconds,
    double eastMeters, {
    int? receivedSeconds,
    double accuracy = 3,
    double speed = 0,
    double speedAccuracy = 0,
  }) {
    now = epoch.add(Duration(seconds: receivedSeconds ?? sourceSeconds));
    platform.positions.add(
      Position(
        latitude: 0,
        longitude: eastMeters / 111195,
        timestamp: epoch.add(Duration(seconds: sourceSeconds)),
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: speed,
        speedAccuracy: speedAccuracy,
      ),
    );
  }

  Future<void> quietImu() async {
    for (var i = 0; i < 6; i++) {
      sensors.events.add(UserAccelerometerEvent(0, 0, 0, DateTime.now()));
    }
    await Future<void>.delayed(Duration.zero);
  }

  void walk({required int from, required int until, double origin = 0}) {
    for (var second = from; second <= until; second += 5) {
      receive(second, origin + (second - from) * 1.4);
    }
  }

  Future<void> close() async {
    await service.disposeService();
    service.dispose();
    await platform.positions.close();
    await platform.statuses.close();
    await sensors.events.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const permissionChannel = MethodChannel(
    'flutter.baseflow.com/permissions/methods',
  );

  void contractTest(String name, Future<void> Function(_Harness harness) body) {
    test(name, () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final originalPlatform = GeolocatorPlatform.instance;
      final originalSensors = SensorsPlatform.instance;
      final harness = _Harness();
      GeolocatorPlatform.instance = harness.platform;
      SensorsPlatform.instance = harness.sensors;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async {
        expect(call.method, 'checkPermissionStatus');
        return 1; // PermissionStatus.granted.
      });
      // Tests may supply quiet IMU; otherwise actual GPS-only fallback is used.
      try {
        await body(harness);
      } finally {
        DiagnosticRecorder.instance.stop(reason: 'test_cleanup');
        await harness.close();
        GeolocatorPlatform.instance = originalPlatform;
        SensorsPlatform.instance = originalSensors;
        messenger.setMockMethodCallHandler(permissionChannel, null);
      }
    });
  }

  testWidgets('Outdoor first grant warms one foreground stream, without recording', (tester) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(appName: 'Convoy', packageName: 'example',
        version: '0.7.7-outdoor', buildNumber: '50', buildSignature: '');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final messenger = tester.binding.defaultBinaryMessenger;
    final platform = _LocationPlatform(), sensors = _SilentSensors();
    final original = GeolocatorPlatform.instance;
    final originalSensors = SensorsPlatform.instance;
    GeolocatorPlatform.instance = platform;
    SensorsPlatform.instance = sensors;
    final location = LocationFusionService.instance;
    var grants = 0;
    const system = MethodChannel('convoy_mesh/system');
    messenger.setMockMethodCallHandler(system,
        (call) async => call.method == 'getDeviceCapabilities' ? {'sdkInt': 35} : null);
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method != 'requestPermissions') return grants;
      expect(call.arguments, [5]);
      grants++;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      return {5: 1};
    });
    Timer? bridge;
    runZoned(() => DiagnosticCaptureBridge.instance.attach(),
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, duration, callback) =>
              bridge = parent.createPeriodicTimer(zone, duration, callback),
        ));
    try {
      await tester.pumpWidget(const MaterialApp(
        home: AppShell(wifiDirectIntegrated: true, sharedOuting: true),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(grants, 1);
      expect(platform.requestedSettings, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(platform.requestedSettings, hasLength(1));
      expect(location.hasActivePositionStream, isTrue);
      expect(location.isRecordingTrack, isFalse);
      expect(location.liveOutingFix, isNull);
      expect(platform.positions.hasListener, isTrue);
      await tester.pump(LocationFusionService.foregroundWarmupLimit);
      expect(location.hasActivePositionStream, isFalse);
      // Flush the fake platform's subscription cancellations and their
      // widget-side continuations. Check actual listeners, not just flags.
      for (var i = 0; i < 4 && platform.positions.hasListener; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
      expect(platform.positions.hasListener, isFalse);
      expect(platform.statuses.hasListener, isFalse);
      expect(sensors.events.hasListener, isFalse);
      expect(platform.requestedSettings, hasLength(1));
      expect(grants, 1);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      bridge?.cancel();
      messenger.setMockMethodCallHandler(permissionChannel, null);
      messenger.setMockMethodCallHandler(system, null);
      GeolocatorPlatform.instance = original;
      SensorsPlatform.instance = originalSensors;
      await platform.positions.close();
      await platform.statuses.close();
      await sensors.events.close();
    }
  });

  contractTest('foreground warmup checks permission and service without a prompt', (h) async {
    h.platform.serviceEnabled = false;
    await h.service.warmUpForeground(stillAllowed: () => true);
    expect(h.platform.requestedSettings, isEmpty);
    h.platform.serviceEnabled = true;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      expect(call.method, 'checkPermissionStatus');
      return 0;
    });
    await h.service.warmUpForeground(stillAllowed: () => true);
    expect(h.platform.requestedSettings, isEmpty);
  });

  contractTest('foreground warmup keeps a fresh local fix and promotes one provider', (h) async {
    await h.service.warmUpForeground(stillAllowed: () => false);
    expect(h.platform.requestedSettings, isEmpty);
    await h.service.warmUpForeground(stillAllowed: () => true);
    for (final second in [1, 6, 11]) {
      h.receive(second, 0);
    }
    final ready = h.service.last!;
    expect(ready.hasFreshFixAt(h.now), isTrue);
    expect(h.service.trackPoints, isEmpty);
    await h.service.startOuting();
    expect(h.service.last!.measurementAt, ready.measurementAt);
    expect(h.platform.requestedSettings, hasLength(1));
    expect(h.service.trackPoints, isEmpty);
  });

  contractTest('P9 observes only active outings, including a reused preview', (h) async {
    final events = <OutingProviderEvent>[];
    final readings = <OutingGpsReading>[];
    h.service
      ..onP9Provider = events.add
      ..onP9Fix = readings.add;
    await h.service.startPreview();
    for (final second in [1, 6, 11]) {
      h.receive(second, 0);
    }
    expect(events, isEmpty);
    expect(readings, isEmpty);
    await h.service.startOuting();
    expect(events, [OutingProviderEvent.reused]);
    h.receive(11, 0, receivedSeconds: 12);
    expect(readings.single.rejected, isTrue);
    expect(readings.single.ageMs, 1000);
    expect(readings.single.fresh, isTrue);
    expect(readings.single.usable, isFalse);
    h.receive(16, 0);
    expect(readings.last.usable, isTrue);
    await h.service.finishOuting(keepPreview: true);
    h.receive(21, 0);
    expect(readings, hasLength(2));
  });

  contractTest('P9 distinguishes coarse support, rejected fixes and motion decisions', (h) async {
    final events = <OutingProviderEvent>[];
    final readings = <OutingGpsReading>[];
    h.service
      ..onP9Provider = events.add
      ..onP9Fix = readings.add;
    await h.service.startOuting();
    expect(events, [OutingProviderEvent.requested]);
    for (final t in [1, 6, 11]) {
      h.receive(t, 0, accuracy: 65);
    }
    expect(readings.last.fresh && readings.last.coarse, isTrue);
    expect(readings.last.usable, isFalse);
    for (final t in [16, 21, 26, 31, 36, 41]) {
      h.receive(t, 1);
    }
    expect(readings.last.usable, isTrue);
    expect(readings.any((r) => r.advance), isFalse);
    h.receive(46, 500);
    expect(readings.last.rejected, isTrue);
    for (var t = 51; t <= 96; t += 5) {
      h.receive(t, 1 + (t - 51) * 0.3, speed: 0.3, speedAccuracy: 0.05);
    }
    expect(readings.any((r) => r.advance && !r.fallback), isTrue);
    h.walk(from: 101, until: 166, origin: 16);
    expect(readings.any((r) => r.advance && r.fallback), isTrue);
    h.platform.positions.addError(PlatformException(code: 'no-native-error-text'));
    expect(events.last, OutingProviderEvent.unavailable);
  });

  contractTest('running GPS resubscribes only for a recreated Activity', (
    h,
  ) async {
    const channel = MethodChannel('convoy_mesh/system');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var generation = 1;
    messenger.setMockMethodCallHandler(channel, (_) async => generation);
    try {
      await h.service.startPreview(privateLab: true);
      expect(h.platform.requestedSettings, hasLength(1));
      await h.service.onActivityResumed();
      expect(h.platform.requestedSettings, hasLength(1));
      generation++;
      await Future.wait([
        h.service.onActivityResumed(),
        h.service.onActivityResumed(),
      ]);
      expect(h.platform.requestedSettings, hasLength(2));
      h.receive(1, 0);
      expect(h.service.last?.rawLat, 0);
      await h.service.disposeService();
      generation++;
      await h.service.onActivityResumed();
      expect(h.platform.requestedSettings, hasLength(2));
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  contractTest('P9 cannot read a fix without location permission', (h) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(permissionChannel, (_) async => 0);
    await h.service.startOuting();
    h.receive(5, 0);
    expect(h.service.liveOutingFix, isNull);
    expect(h.platform.requestedSettings, isEmpty);
  });

  for (final (initial, refined) in [(65.0, 4.0), (55.0, 45.0)]) {
    contractTest('weak $initial m start recovers on a precise cluster at the same spot', (h) async {
      await h.service.startOuting();
      for (final t in [1, 6, 11]) {
        h.receive(t, 0, accuracy: initial);
      }
      final anchor = h.service.last!.coordinateAt;
      expect(h.service.liveOutingFix, isNull);
      h.receive(16, 1, accuracy: refined);
      expect(h.service.liveOutingFix, isNull, reason: 'One reading is insufficient.');
      for (final t in [21, 26, 31, 36, 41]) {
        h.receive(t, 1, accuracy: refined);
      }
      expect(h.service.liveOutingFix, isNotNull);
      expect(h.service.liveOutingFix!.accuracyM, inInclusiveRange(refined + 0.99, 50));
      expect(h.service.liveOutingFix!.ts, h.now);
      expect(h.service.last!.coordinateAt, anchor);
      expect(h.service.last!.lon, closeTo(0, 1e-8));
      expect(h.service.trackPoints, isEmpty);
      expect(h.service.outingLedgerStatus!.count, 0);
    });
  }

  for (final resume in [false, true]) {
    contractTest('preview denied then granted, resume=$resume, uses a single provider', (h) async {
      var authorized = false;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissionChannel, (call) async {
        expect(call.method, 'checkPermissionStatus');
        return authorized ? 1 : 0;
      });
      await h.service.startPreview();
      expect(h.platform.requestedSettings, isEmpty);
      authorized = true;
      if (resume) {
        await h.service.onActivityResumed();
        expect(h.platform.requestedSettings, hasLength(1));
      }
      await h.service.startOuting();
      expect(h.platform.requestedSettings, hasLength(1));
      for (final t in [1, 6, 11]) { h.receive(t, 0); }
      expect(h.service.liveOutingFix!.ts, h.now);
      expect(h.service.trackPoints, isEmpty);
    });
  }

  contractTest('P9 stationary support advances without manufacturing history', (h) async {
    TrackPoint? live() => h.service.liveOutingFix;
    await h.service.startPreview();
    for (final second in [1, 6, 11]) {
      h.receive(second, 0);
    }
    expect(live(), isNull);
    await h.service.startOuting();
    for (var second = 16; second <= 106; second += 5) {
      h.receive(second, 0);
      expect(live()!.ts, h.now);
    }
    expect(h.service.trackPoints, isEmpty);
    expect(h.service.outingLedgerStatus!.count, 0);
    final supported = live()!.ts;
    h.receive(107, 1000);
    expect(live()!.ts, supported);
    h.receive(108, 0, receivedSeconds: 130);
    h.receive(131, 0, accuracy: 200);
    expect(live(), isNull);
    await h.service.finishOuting(keepPreview: true);
    h.receive(136, 0);
    expect(live(), isNull);
    expect(h.platform.requestedSettings, hasLength(1));
  });

  contractTest('P5 records accepted outing history on the existing provider', (h) async {
    final forwarded = <(LedgerPoint, DateTime)>[];
    h.service.onAcceptedOutingPoint = (point, measuredAt) => forwarded.add((point, measuredAt));
    await h.service.startPreview();
    h.walk(from: 1, until: 26);
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    expect(h.service.outingLedgerStatus, isNull);
    expect(forwarded, isEmpty);
    await h.service.startOuting();
    expect(h.service.outingLedgerStatus,
      (count: 0, full: false, rejected: 0, active: true));
    expect(h.platform.requestedSettings, hasLength(1));
    h.receive(25, 30, receivedSeconds: 27);
    expect(h.service.outingLedgerStatus!.count, 0);
    h.walk(from: 31, until: 76, origin: 42);
    final points = h.service.outingLedgerSegments!.expand((run) => run).toList();
    final trail = h.service.trackPoints;
    expect(points, isNotEmpty);
    expect(points, hasLength(trail.length));
    expect(forwarded, hasLength(points.length));
    for (final (i, point) in points.indexed) {
      expect(point.key.pointId, i + 1);
      expect(point.timeOffsetMs, trail[i].ts.difference(
        _Harness.epoch.add(const Duration(seconds: 26)),
      ).inMilliseconds);
      expect(point.lonE7, (trail[i].lon * 1e7).round());
      expect(point.segmentId, trail[i].segment);
      expect(forwarded[i], (point, trail[i].ts));
    }

    h.service.clearTrack();
    expect(h.service.outingLedgerStatus!.count, 0);
    h.walk(from: 81, until: 111, origin: 112);
    final afterClear = h.service.outingLedgerSegments!.expand((run) => run).first;
    expect(afterClear.stream, points.first.stream);
    expect(afterClear.key.pointId, greaterThan(points.last.key.pointId));

    final frozen = h.service.trackPoints;
    final forwardedBeforeStop = forwarded.length;
    await h.service.finishOuting(keepPreview: true);
    h.walk(from: 116, until: 141, origin: 161);
    expect(h.service.trackPoints, frozen);
    expect(forwarded, hasLength(forwardedBeforeStop));
    expect(h.service.outingLedgerStatus?.active, isFalse);
    expect(h.service.outingLedgerSegments!.expand((run) => run), hasLength(frozen.length));
    await h.service.startOuting();
    h.walk(from: 146, until: 176, origin: 203);
    final next = h.service.outingLedgerSegments!.expand((run) => run).first;
    expect(next.stream, isNot(points.first.stream));
    expect(next.key.pointId, 1);
    expect(h.platform.requestedSettings, hasLength(1));
    final closing = h.service.disposeService();
    h.receive(181, 250);
    await closing;
    expect(h.service.outingLedgerStatus?.active, isFalse);
    expect(h.service.outingLedgerSegments!.expand((run) => run).first, next);
  });

  contractTest('P6 commits only consented outing points and restores a cleared boundary',
      (h) async {
    const channel = MethodChannel('convoy_mesh/outing_archive');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final entries = <Uint8List>[];
    final committed = <Uint8List>[];
    final blocked = Completer<void>();
    var pending = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final data = call.arguments is Map ? (call.arguments as Map)['data'] as Uint8List : null;
      switch (call.method) {
        case 'begin':
          entries.add(data!);
          committed.add(data);
          return 1;
        case 'append':
          expect((call.arguments as Map)['scope'], 1);
          entries.add(data!);
          if (pending) await blocked.future;
          committed.add(data);
          return (call.arguments as Map)['sequence'];
        case 'latest':
          return {'scope': 1, 'entries': [...committed]};
        default:
          fail('Unexpected archive method');
      }
    });
    final restarted = LocationFusionService.forTest(now: () => h.now);
    addTearDown(() {
      restarted.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await h.service.startPreview();
    h.walk(from: 1, until: 26);
    expect(entries, isEmpty);
    await h.service.startOuting(keepArchive: true);
    h.walk(from: 31, until: 76, origin: 42);
    final count = h.service.outingLedgerStatus!.count;
    expect(count, greaterThan(1));
    await Future<void>.delayed(Duration.zero);
    expect(committed, hasLength(1));
    expect(h.service.outingArchiveSaving, isTrue);
    await restarted.restoreOutingArchive();
    expect(restarted.outingLedgerStatus?.count, 0,
      reason: 'A pending native write cannot be restored as a commit');
    await h.service.finishOuting(keepPreview: true);
    h.walk(from: 81, until: 101, origin: 112);
    expect(h.service.outingLedgerStatus?.count, count);
    pending = false;
    blocked.complete();
    await Future<void>.delayed(Duration.zero);
    expect(h.service.outingArchiveSaving, isFalse);
    expect(committed, hasLength(count + 1));

    h.service.clearTrack();
    await Future<void>.delayed(Duration.zero);
    expect(h.service.outingLedgerStatus?.count, 0);
    final postClear = LocationFusionService.forTest(now: () => h.now);
    addTearDown(postClear.dispose);
    await postClear.restoreOutingArchive();
    expect(postClear.outingLedgerStatus?.count, 0);
    expect(postClear.isRecordingTrack, isFalse);
    expect(committed, hasLength(count + 2));
  });

  contractTest('resume and an enabled broadcast reuse an in-flight recovery', (
    h,
  ) async {
    await h.service.startPreview();
    h.platform.positions.addError(StateError('Provider disconnected'));
    expect(h.service.hasActivePositionStream, isFalse);
    await h.service.onActivityResumed();
    expect(h.service.hasActivePositionStream, isTrue);
    expect(h.service.positionProviderIssue, LocationProviderIssue.streamError);
    h.platform.statuses.add(ServiceStatus.enabled);
    await h.service.onActivityResumed();
    expect(h.platform.requestedSettings, hasLength(2));
    h.receive(1, 0);
    expect(h.service.positionProviderIssue, isNull);
  });

  contractTest('GPS can reopen while the previous provider is being released', (
    h,
  ) async {
    await h.service.startPreview();
    await Future.wait([h.service.disposeService(), h.service.startPreview()]);
    expect(h.platform.requestedSettings, hasLength(2));
    h.receive(1, 0);
    expect(h.service.last?.rawLat, 0);
  });

  contractTest('a second stop cancels a start queued during provider release', (
    h,
  ) async {
    await h.service.startPreview();
    final firstStop = h.service.disposeService();
    final queuedStart = h.service.startPreview();
    final queuedOuting = h.service.startOuting();
    await Future.wait([
      firstStop,
      queuedStart,
      queuedOuting,
      h.service.disposeService(),
    ]);
    expect(h.platform.requestedSettings, hasLength(1));
    expect(h.service.last?.gpsDecision, 'stopped');
    await h.service.startPreview();
    expect(h.platform.requestedSettings, hasLength(2));
  });

  contractTest('a running private preview cannot be reused by Outdoor', (
    h,
  ) async {
    final samples = <Duration>[];
    await h.service.startPreview(
      privateLab: true,
      onLabSample: (sample) => samples.add(sample.age),
    );
    await expectLater(h.service.startPreview(), throwsStateError);
    await expectLater(h.service.startOuting(), throwsStateError);
    h.receive(1, 0);
    expect(samples, [Duration.zero]);
    expect(h.service.trackPoints, isEmpty);
    expect(h.platform.requestedSettings, hasLength(1));
  });

  contractTest('a rejected LAB start leaves the Outdoor outing intact', (
    h,
  ) async {
    final recorder = DiagnosticRecorder.instance;
    recorder.start(deviceId: 123, deviceName: 'Synthetic service test');
    await h.service.startOuting();
    await expectLater(
      h.service.startPreview(
        privateLab: true,
        onLabSample: (_) => fail('LAB received an Outdoor sample'),
      ),
      throwsStateError,
    );
    h.walk(from: 5, until: 60);
    expect(h.service.trackPoints, isNotEmpty);
    expect(h.platform.requestedSettings, hasLength(1));
    recorder.stop(reason: 'synthetic_complete');
    expect(recorder.lastContent, contains('"raw_lat":0.0'));
  });

  contractTest(
    'resume recovers a re-enabled location service without a broadcast',
    (h) async {
      await h.service.startOuting();
      h.platform.serviceEnabled = false;
      h.platform.positions.addError(const LocationServiceDisabledException());
      await h.service.onActivityResumed();
      expect(h.service.last?.serviceEnabled, isFalse);
      expect(h.platform.requestedSettings, hasLength(1));
      h.platform.serviceEnabled = true;
      await h.service.onActivityResumed();
      expect(h.platform.requestedSettings, hasLength(2));
      h.receive(1, 0);
      expect(h.service.last?.rawLat, 0);
      expect(h.service.last?.serviceEnabled, isTrue);
      expect(h.service.isRecordingTrack, isTrue);
    },
  );

  contractTest('a resume query cannot override a newer location off event', (
    h,
  ) async {
    await h.service.startPreview();
    h.platform.positions.addError(const LocationServiceDisabledException());
    final queried = Completer<void>();
    final result = Completer<bool>();
    h.platform.readServiceEnabled = () {
      queried.complete();
      return result.future;
    };
    final resume = h.service.onActivityResumed();
    await queried.future;
    h.platform.statuses.add(ServiceStatus.disabled);
    result.complete(true);
    await resume;
    expect(h.platform.requestedSettings, hasLength(1));
    expect(h.service.last?.serviceEnabled, isFalse);
    expect(h.service.last?.gpsDecision, 'location_off');
  });

  contractTest('location disabled on the GPS stream is an off state', (
    h,
  ) async {
    final issues = <LocationProviderIssue?>[];
    await h.service.startPreview(
      privateLab: true,
      onLabProviderIssue: issues.add,
    );
    h.platform.positions.addError(const LocationServiceDisabledException());
    expect(h.service.last?.serviceEnabled, isFalse);
    expect(h.service.last?.gpsDecision, 'location_off');
    expect(issues, isEmpty);
    h.platform.statuses.add(ServiceStatus.enabled);
    await Future<void>.delayed(Duration.zero);
    expect(h.platform.requestedSettings, hasLength(2));
    h.receive(1, 0);
    expect(h.service.last?.rawLat, 0);
    expect(h.service.last?.serviceEnabled, isTrue);
  });

  contractTest(
    'a failing provider has only one repair for concurrent resumes',
    (h) async {
      await h.service.startPreview();
      h.platform.positions.addError(StateError('provider reset'));
      await Future.wait([
        h.service.onActivityResumed(),
        h.service.onActivityResumed(),
      ]);
      expect(h.platform.requestedSettings, hasLength(2));
      h.receive(1, 0);
      expect(h.service.last?.rawLat, 0);
    },
  );

  contractTest(
    'preview uses unchanged Android request and never writes a trail',
    (h) async {
      await h.service.startPreview();
      final settings = h.platform.requestedSettings.single as AndroidSettings;
      expect(settings.accuracy, LocationAccuracy.best);
      expect(settings.intervalDuration, const Duration(seconds: 5));
      expect(settings.distanceFilter, 0);
      expect(settings.forceLocationManager, isFalse);
      h.receive(0, 0);
      h.receive(5, 7);
      expect(
        h.service.last!.lat,
        isNull,
        reason: 'Unconfirmed input must not become a preview fix.',
      );
      h.walk(from: 10, until: 80, origin: 14);
      expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
      expect(h.service.last!.lon, greaterThan(80 / 111195));
      expect(h.service.isRecordingTrack, isFalse);
      expect(h.service.trackPoints, isEmpty);
    },
  );

  contractTest('warm preview promotion keeps provider and source fix', (
    h,
  ) async {
    await h.service.startPreview();
    h.walk(from: 0, until: 60);
    final before = h.service.last!;
    expect(before.hasFreshFixAt(h.now), isTrue);
    expect(h.service.trackPoints, isEmpty);
    final boundary = _Harness.epoch.add(const Duration(seconds: 65));
    h.now = boundary;
    try {
      await h.service.startOuting();
    } catch (e) {
      fail('GPS_WARM_PROMOTION: $e');
    }
    expect(
      h.platform.requestedSettings,
      hasLength(1),
      reason: 'GPS_WARM_PROMOTION: provider must not restart',
    );
    expect(
      identical(h.service.last, before),
      isTrue,
      reason: 'GPS_WARM_PROMOTION: no new or restamped fix',
    );
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    expect(h.service.isRecordingTrack, isTrue);
    expect(h.service.trackPoints, isEmpty);
    h.receive(62, 86.8, receivedSeconds: 66);
    expect(
      h.service.trackPoints,
      isEmpty,
      reason: 'Delayed pre-outing position must not enter the new trail',
    );
    h.walk(from: 70, until: 105, origin: 98);
    expect(h.service.trackPoints, isNotEmpty);
    expect(h.service.trackPoints.every((p) => p.ts.isAfter(boundary)), isTrue);
    expect(h.platform.requestedSettings, hasLength(1));
  });

  contractTest('promotion of a stale preview cannot manufacture freshness', (
    h,
  ) async {
    await h.service.startPreview();
    for (final s in [0, 5, 10]) {
      h.receive(s, 0);
    }
    final measured = h.service.last!.measurementAt;
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    h.now = _Harness.epoch.add(const Duration(seconds: 80));
    await h.service.startOuting();
    expect(h.service.last!.measurementAt, measured);
    expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
    expect(h.service.trackPoints, isEmpty);
    h.receive(12, 50, receivedSeconds: 81);
    expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
    expect(h.service.trackPoints, isEmpty);
    for (final s in [85, 90, 95]) {
      h.receive(s, 100);
    }
    expect(h.service.last!.gpsDecision, 'reacquired');
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    expect(h.service.trackPoints, isEmpty);
    expect(h.platform.requestedSettings, hasLength(1));
  });

  contractTest(
    'outing waits for in-flight preview start without a second stream',
    (h) async {
      final preview = h.service.startPreview();
      final outing = h.service.startOuting();
      await Future.wait([preview, outing]);
      expect(h.service.isRecordingTrack, isTrue);
      expect(h.platform.requestedSettings, hasLength(1));
      expect(h.service.last!.lat, isNull);
      expect(h.service.trackPoints, isEmpty);
    },
  );

  contractTest('warm outing stop preserves preview, frozen trail and fix', (
    h,
  ) async {
    await h.service.startOuting();
    h.walk(from: 0, until: 75);
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    final before = h.service.last!;
    final oldTrail = h.service.trackPoints;
    expect(oldTrail, isNotEmpty);
    final oldLast = oldTrail.last.ts;
    expect(h.platform.requestedSettings, hasLength(1));

    await h.service.finishOuting(keepPreview: true);
    expect(
      h.service.isRecordingTrack,
      isFalse,
      reason: 'WARM_STOP_NO_TRACK: an outing stop must close history',
    );
    expect(
      identical(before, h.service.last),
      isTrue,
      reason: 'WARM_STOP_GPS_RESTART: preview must keep source fix and filter',
    );
    expect(
      h.service.last!.hasFreshFixAt(h.now),
      isTrue,
      reason: 'WARM_STOP_GPS_RESTART: no GPS re-acquisition',
    );
    expect(h.platform.requestedSettings, hasLength(1));
    h.walk(from: 80, until: 120, origin: 112);
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    expect(
      h.service.trackPoints,
      hasLength(oldTrail.length),
      reason: 'WARM_STOP_NO_TRACK: preview points cannot extend outing',
    );
    expect(h.service.trackPoints.last.ts, oldLast);

    await h.service.startOuting();
    expect(
      h.platform.requestedSettings,
      hasLength(1),
      reason: 'Warm next outing must reuse preview',
    );
    expect(
      h.service.trackPoints,
      isEmpty,
      reason: 'New outing cannot inherit previous outing history',
    );
    h.walk(from: 125, until: 185, origin: 175);
    expect(h.service.trackPoints, isNotEmpty);
    expect(
      h.service.trackPoints.every(
        (p) => p.ts.isAfter(_Harness.epoch.add(const Duration(seconds: 120))),
      ),
      isTrue,
    );
  });

  contractTest('outing stop off-map fully releases foreground GPS preview', (
    h,
  ) async {
    await h.service.startOuting();
    h.walk(from: 0, until: 30);
    final supported = h.service.last!.measurementAt;
    await h.service.finishOuting(keepPreview: false);
    expect(h.service.isRecordingTrack, isFalse);
    expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
    h.receive(35, 999);
    expect(h.service.last!.measurementAt, supported);
    expect(h.platform.requestedSettings, hasLength(1));
    await h.service.startPreview();
    expect(
      h.platform.requestedSettings,
      hasLength(2),
      reason: 'Off-map stop should require an explicit new preview request',
    );
    expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
  });

  contractTest('stopping Test log alone preserves active GPS and trail', (
    h,
  ) async {
    await h.service.startOuting();
    h.walk(from: 0, until: 45);
    final previous = h.service.last!;
    final oldTrailCount = h.service.trackPoints.length;
    final recorder = DiagnosticRecorder.instance;
    recorder.start(deviceId: 12345, deviceName: 'Synthetic test');
    recorder.stop(reason: 'manual_stop');
    expect(h.service.isRecordingTrack, isTrue);
    expect(h.service.last!.measurementAt, previous.measurementAt);
    h.walk(from: 50, until: 100, origin: 70);
    expect(h.platform.requestedSettings, hasLength(1));
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    expect(h.service.trackPoints.length, greaterThan(oldTrailCount));
  });

  contractTest('cold restart resets estimator and previous outing trail', (
    h,
  ) async {
    await h.service.startPreview();
    h.walk(from: 0, until: 60);
    await h.service.disposeService();
    await h.service.startOuting();
    expect(h.service.last!.lat, isNull);
    expect(h.service.isRecordingTrack, isTrue);
    h.receive(65, 1000);
    h.receive(70, 1007);
    expect(h.service.trackPoints, isEmpty);
    h.walk(from: 75, until: 145, origin: 1014);
    expect(h.service.trackPoints, isNotEmpty);
    expect(h.service.trackPoints.every((p) => p.lon > 1000 / 111195), isTrue);
    await h.service.disposeService();
    await h.service.startOuting();
    expect(h.service.trackPoints, isEmpty);
    expect(h.service.last!.lat, isNull);
  });

  contractTest('stationary speed contradicts coherent drift on map and trail', (h) async {
    await h.service.startOuting();
    final forwarded = <DateTime>[];
    h.service.onAcceptedOutingPoint = (_, time) => forwarded.add(time);
    for (var second = 0; second <= 60; second += 5) {
      await h.quietImu();
      final distance = second < 10 ? 0.0 : (second - 10) * 0.7;
      h.receive(second, distance, accuracy: 5, speed: 0.02, speedAccuracy: 0.08);
      if (second >= 10) {
        expect(h.service.last!.lon! * 111195, closeTo(0, 0.05));
        if (h.service.liveOutingFix case final live?) {
          expect(live.lon * 111195, closeTo(0, 0.05));
        }
      }
    }
    expect(h.service.trackPoints, isEmpty);
    expect(forwarded, isEmpty);
    expect(h.service.liveOutingFix, isNull, reason: 'Unsupported anchor must age out.');
  });

  for (final sustained in [false, true]) {
    contractTest('low speed without displacement, sustained=$sustained, keeps a still map', (h) async {
      await h.service.startOuting();
      final forwarded = <DateTime>[];
      h.service.onAcceptedOutingPoint = (_, time) => forwarded.add(time);
      for (var i = 0; i <= 36; i++) {
        await h.quietImu();
        final spurious = i > 2 && (sustained || i % 9 == 4 || i % 9 == 5);
        final noise = i < 3 ? 0.0 : (i.isOdd ? 2.0 : -2.0);
        h.receive(i * 5, noise, accuracy: 6, speed: spurious ? 0.2 : 0.02, speedAccuracy: 0.07);
        if (i >= 2) {
          expect(h.service.liveOutingFix!.lon * 111195, closeTo(0, 0.05), reason: 'fix $i');
        }
      }
      expect(h.service.trackPoints, isEmpty);
      expect(forwarded, isEmpty);
    });
  }

  for (final speed in [0.15, 0.3]) {
    for (final quality in [0.0, 0.05]) {
      contractTest('slow ${speed}m/s, speed uncertainty $quality, no IMU, stays live', (h) async {
        await h.service.startOuting();
        final forwarded = <DateTime>[];
        h.service.onAcceptedOutingPoint = (_, time) => forwarded.add(time);
        for (var second = 0; second <= 130; second += 5) {
          final distance = second < 10 ? 0.0 : (second - 10) * speed;
          h.receive(second, distance, accuracy: 10,
              speed: second <= 10 || quality == 0 ? 0 : speed, speedAccuracy: quality);
        }
        expect(h.service.liveOutingFix, isNotNull);
        expect(h.service.liveOutingFix!.lon * 111195, closeTo(120 * speed, 2));
        expect(h.service.trackPoints.length, greaterThanOrEqualTo(2));
        expect(forwarded, isNotEmpty);
        expect(h.service.trackPoints.last.lon * 111195, closeTo(120 * speed, 6));
      });
    }
  }

  contractTest('slow ten-second GPS callbacks reach the map and outing ledger', (h) async {
    await h.service.startOuting();
    final forwarded = <DateTime>[];
    h.service.onAcceptedOutingPoint = (_, time) => forwarded.add(time);
    for (var t = 0; t <= 40; t += 10) {
      h.receive(t, 0, accuracy: 10);
    }
    expect(h.service.trackPoints, isEmpty);
    for (var t = 50; t <= 160; t += 10) {
      h.receive(t, 0.15 * (t - 40), accuracy: 10);
    }
    expect(h.service.liveOutingFix!.lon * 111195, closeTo(18, 2));
    expect(h.service.trackPoints.length, greaterThanOrEqualTo(2));
    expect(forwarded, h.service.trackPoints.map((p) => p.ts));
    await h.service.finishOuting(keepPreview: false);
    expect(h.service.liveOutingFix, isNull);
  });

  contractTest('ordinary GPS walk records with a reliable quiet IMU', (
    h,
  ) async {
    await h.service.startOuting();
    await h.quietImu();
    for (final second in [0, 5, 10, 15]) {
      h.receive(second, 0, accuracy: 5);
    }
    expect(h.service.last!.motionReliable, isTrue);
    expect(h.service.last!.isMoving, isFalse);
    expect(h.service.trackPoints, isEmpty);
    for (var second = 20; second <= 90; second += 5) {
      await h.quietImu();
      h.receive(second, (second - 15) * 1.2, accuracy: 5);
    }
    expect(h.service.last!.gpsDecision, 'gps_motion');
    expect(h.service.last!.motionReliable, isTrue);
    expect(h.service.last!.isMoving, isFalse);
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
    expect(h.service.trackPoints.length, greaterThanOrEqualTo(3));
    expect(h.service.trackPoints.last.lon, greaterThan(75 / 111195));
    expect(h.service.trackPoints.last.ts, h.now);
  });

  contractTest('quiet IMU and an isolated GPS jump do not write a trail', (
    h,
  ) async {
    await h.service.startOuting();
    await h.quietImu();
    for (final second in [0, 5, 10]) {
      h.receive(second, 0, accuracy: 5);
    }
    final supported = h.service.last!.measurementAt;
    h.receive(15, 20, accuracy: 5);
    expect(h.service.last!.motionReliable, isTrue);
    expect(h.service.last!.isMoving, isFalse);
    expect(h.service.last!.measurementAt, supported);
    for (var second = 20; second <= 90; second += 5) {
      await h.quietImu();
      h.receive(second, 0, accuracy: 5);
    }
    expect(h.service.trackPoints, isEmpty);
    expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
  });

  contractTest(
    'UI age tick and delayed input cannot refresh source freshness',
    (h) async {
      await h.service.startOuting();
      h.receive(0, 0);
      h.receive(5, 0);
      h.receive(10, 0);
      expect(h.service.last!.hasFreshFixAt(h.now), isTrue);
      final coordinateAt = h.service.last!.coordinateAt;
      final measurementAt = h.service.last!.measurementAt;
      h.now = _Harness.epoch.add(const Duration(seconds: 30));
      await h.service.stream
          .firstWhere((fix) => fix.gpsDecision == 'waiting_for_fresh_fix')
          .timeout(const Duration(seconds: 5));
      expect(h.service.last!.gpsDecision, 'waiting_for_fresh_fix');
      expect(h.service.last!.ts, h.now);
      expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
      expect(h.service.last!.measurementAt, measurementAt);
      expect(h.service.last!.coordinateAt, coordinateAt);
      h.receive(12, 50, receivedSeconds: 31);
      expect(h.service.last!.gpsDecision, 'stale_or_future_fix');
      expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
      expect(h.service.last!.measurementAt, measurementAt);
      expect(h.service.trackPoints, isEmpty);
    },
  );

  contractTest('long-gap reacquisition starts a separate real track segment', (
    h,
  ) async {
    await h.service.startOuting();
    h.walk(from: 0, until: 45);
    expect(h.service.trackPoints, isNotEmpty);
    final before = h.service.trackPoints;
    final oldSegment = before.last.segment;
    h.receive(110, 1000);
    expect(h.service.last!.gpsDecision, 'reacquiring');
    h.receive(115, 1000);
    expect(h.service.last!.gpsDecision, 'reacquiring');
    h.receive(120, 1000);
    expect(h.service.last!.gpsDecision, 'reacquired');
    expect(
      h.service.trackPoints,
      hasLength(before.length),
      reason: 'The reacquisition itself must not add a connecting point.',
    );
    h.walk(from: 125, until: 180, origin: 1007);
    final after = h.service.trackPoints.skip(before.length).toList();
    expect(after, isNotEmpty);
    expect(after.every((p) => p.segment == oldSegment + 1), isTrue);
    expect(
      h.service.outingLedgerSegments!.map((run) => run.first.segmentId),
      [oldSegment, oldSegment + 1],
    );
    expect(
      after.every(
        (p) => p.ts.isAfter(_Harness.epoch.add(const Duration(seconds: 120))),
      ),
      isTrue,
    );
  });

  contractTest('stopping location preserves an independently active Test log', (
    h,
  ) async {
    final recorder = DiagnosticRecorder.instance;
    recorder.start(deviceId: 123, deviceName: 'Synthetic service test');
    final sessionId = recorder.sessionId;
    await h.service.startOuting();
    h.walk(from: 0, until: 30);
    final lastMeasurement = h.service.last!.measurementAt;
    await h.service.disposeService();
    expect(recorder.isActive, isTrue);
    expect(recorder.sessionId, sessionId);
    expect(h.service.isRecordingTrack, isFalse);
    expect(h.service.last!.hasFreshFixAt(h.now), isFalse);
    h.receive(35, 1000);
    expect(
      h.service.last!.measurementAt,
      lastMeasurement,
      reason: 'A cancelled position stream must not deliver a late fix.',
    );
    await h.service.startPreview();
    expect(recorder.isActive, isTrue);
    recorder.addMarker('After stopping location');
    recorder.stop(reason: 'synthetic_complete');
    expect(recorder.lastContent, contains('After stopping location'));
  });
}
