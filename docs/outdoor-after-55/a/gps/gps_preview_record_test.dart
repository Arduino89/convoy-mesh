import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

// Same platform boundaries as location_service_contract_test.dart. Only the
// source and reception clocks are synthetic. Recording and file I/O are real.
class _Provider extends GeolocatorPlatform {
  bool enabled = true;
  int requests = 0;
  final positions = StreamController<Position>.broadcast(sync: true);
  final statuses = StreamController<ServiceStatus>.broadcast(sync: true);
  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => statuses.stream;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    final s = locationSettings as AndroidSettings;
    expect(s.accuracy, LocationAccuracy.best);
    expect(s.intervalDuration, const Duration(seconds: 5));
    expect(s.distanceFilter, 0);
    requests++;
    return positions.stream;
  }
}

class _Silent extends SensorsPlatform {
  @override
  Stream<UserAccelerometerEvent> userAccelerometerEventStream({
    Duration samplingPeriod = SensorInterval.normalInterval,
  }) => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime.utc(2026, 1, 1);
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');

  void scenario(
    String name,
    Future<void> Function(
      _Provider p,
      void Function(int second, {int lag}) inject,
      List<Map<String, dynamic>> Function(String event) rows,
      LocationFusionService service,
    )
    exercise,
  ) {
    test(name, () async {
      final original = GeolocatorPlatform.instance;
      final sensors = SensorsPlatform.instance;
      final p = _Provider();
      GeolocatorPlatform.instance = p;
      SensorsPlatform.instance = _Silent();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissions, (call) async {
        expect(call.method, 'checkPermissionStatus');
        return 1;
      });
      var now = start;
      final service = LocationFusionService.forTest(now: () => now);
      final recorder = DiagnosticRecorder.instance;
      final dir = await Directory.systemTemp.createTemp('preview-record-');
      try {
        await recorder.initialize(directory: dir);
        recorder.start(deviceId: 1, deviceName: 'synthetic');
        await recorder.flush();
        final file = File('${dir.path}/${recorder.lastFileName}');
        List<Map<String, dynamic>> rows(String event) => file
            .readAsLinesSync()
            .map((line) => jsonDecode(line) as Map<String, dynamic>)
            .where((r) => r['category'] == 'gps' && r['event'] == event)
            .map((r) => r['data'] as Map<String, dynamic>)
            .toList();
        void inject(int second, {int lag = 0}) {
          now = start.add(Duration(seconds: second));
          p.positions.add(
            Position(
              latitude: 0,
              longitude: 0,
              accuracy: 3,
              timestamp: now.subtract(Duration(seconds: lag)),
              altitude: 0,
              altitudeAccuracy: 0,
              heading: 0,
              headingAccuracy: 0,
              speed: 0,
              speedAccuracy: 0,
            ),
          );
        }

        await exercise(p, inject, rows, service);
        await recorder.flush();
        expect(rows('position_request'), hasLength(p.requests));
        expect(recorder.isActive, isTrue);
        expect(recorder.droppedEvents, 0);
        expect(recorder.storageError, isNull);
        expect(service.trackPoints, isEmpty);
        for (final data in rows('fix')) {
          expect(data['record_track'], false);
          expect(data['track_added'], false);
          expect(data['track_points_total'], 0);
        }
      } finally {
        recorder.stop();
        await recorder.flush();
        await service.disposeService();
        service.dispose();
        await p.statuses.close();
        await p.positions.close();
        GeolocatorPlatform.instance = original;
        SensorsPlatform.instance = sensors;
        messenger.setMockMethodCallHandler(permissions, null);
        await dir.delete(recursive: true);
      }
    });
  }

  final recorder = DiagnosticRecorder.instance;
  scenario('four deliveries, third acquires, warm handoff uses one request', (
    p,
    inject,
    rows,
    service,
  ) async {
    await service.startPreview();
    expect(p.requests, 1);
    inject(0);
    inject(5);
    await recorder.flush();
    expect(rows('fix').map((r) => r['fresh']), [false, false]);
    inject(10);
    // Same synchronous turn, before the next recorder timer or explicit flush.
    expect(
      service.last!.hasFreshFixAt(start.add(const Duration(seconds: 10))),
      true,
    );
    expect(rows('fix'), hasLength(2));
    await recorder.flush();
    expect(rows('fix').map((r) => r['fresh']), [false, false, true]);
    inject(15);
    await recorder.flush();
    final preview = rows('fix');
    expect(preview.map((r) => r['fresh']), [false, false, true, true]);
    await service.startOuting();
    await recorder.flush();
    final promotion = rows('mode_transition').single;
    expect(promotion['reason'], 'preview_to_outing');
    expect(promotion['fresh'], true);
    expect(promotion['gps_ready'], true);
    expect(rows('fix').last['fresh'], true);
    expect(p.requests, 1);
    // Optional synthetic-only input for the host smoke replay. Export an
    // allowlist, never the source JSONL, identifiers, times or coordinates.
    if (Platform.environment['GPS_PROOF'] case final path?) {
      const keys = [
        'fresh',
        'gps_ready',
        'decision',
        'record_track',
        'track_added',
        'track_points_total',
      ];
      final out = await File(path).create(exclusive: true);
      await out.writeAsString(
        jsonEncode([
          for (final data in preview)
            {
              'category': 'gps',
              'event': 'fix',
              'data': {for (final k in keys) k: data[k]},
            },
        ]),
        flush: true,
      );
    }
  });

  scenario('late enable leaves two of four, only a new sample can complete', (
    p,
    inject,
    rows,
    service,
  ) async {
    p.enabled = false;
    await service.startPreview();
    inject(0);
    inject(5);
    expect(p.requests, 0);
    p.enabled = true;
    p.statuses.add(ServiceStatus.enabled);
    await Future<void>.delayed(Duration.zero);
    expect(p.requests, 1);
    inject(10);
    inject(15);
    await recorder.flush();
    expect(rows('fix').map((r) => r['decision']), ['acquiring', 'acquiring']);
    expect(rows('fix').map((r) => r['fresh']), [false, false]);
    // Waiting and flushing without another delivery cannot mint a fresh fix.
    await recorder.flush();
    expect(rows('fix').length, 2);
    inject(20);
    await recorder.flush();
    expect(rows('fix').last['fresh'], true);
  });

  scenario('provider requested without deliveries yields no fix', (
    p,
    inject,
    rows,
    service,
  ) async {
    await service.startPreview();
    await recorder.flush();
    expect(rows('position_request'), hasLength(1));
    expect(rows('fix'), isEmpty);
  });

  scenario('four expired deliveries are recorded but never fresh', (
    p,
    inject,
    rows,
    service,
  ) async {
    await service.startPreview();
    for (final second in [0, 5, 10, 15]) {
      inject(second, lag: 16);
    }
    await recorder.flush();
    expect(rows('fix'), hasLength(4));
    for (final row in rows('fix')) {
      expect(row['decision'], 'stale_or_future_fix');
      expect(row['fresh'], false);
    }
  });

  scenario('stationary acquisition requires three observations spanning 8s', (
    p,
    inject,
    rows,
    service,
  ) async {
    await service.startPreview();
    for (final second in [0, 4, 7, 8]) {
      inject(second);
    }
    await recorder.flush();
    expect(rows('fix').map((r) => r['fresh']), [false, false, false, true]);
  });
}
