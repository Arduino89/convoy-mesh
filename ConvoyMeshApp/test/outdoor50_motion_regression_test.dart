import 'dart:math';

import 'package:convoy_mesh/location/pedestrian_position_estimator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime.utc(2026, 12, 23);
  const metres = 111195.0;

  test('missing or uncertain speed is not a stationary reading', () {
    for (final (speed, error) in [
      (0.0, 0.0),
      (0.0, -1.0),
      (0.0, 1.0),
      (0.0, double.nan),
      (double.nan, 0.1),
      (-1.0, 0.1),
      (12.0, 0.1),
      (0.15, 0.3),
    ]) {
      expect(
        GpsObservation(
          0,
          0,
          5,
          start,
          speedMps: speed,
          speedAccuracyMps: error,
        ).motionFromSpeed,
        isNull,
      );
    }
  });

  test('sustained handling and noisy fixes cannot draw a static trail', () {
    for (final noise in [3.0, 7.0]) {
      for (var seed = 0; seed < 30; seed++) {
        final random = Random(12345 + seed);
        final estimator = PedestrianPositionEstimator();
        for (var i = 0; i <= 60; i++) {
          final at = start.add(Duration(seconds: i * 5));
          double jitter() =>
              i < 3 ? 0 : noise * (2 * random.nextDouble() - 1) / metres;
          final result = estimator.add(
            GpsObservation(jitter(), jitter(), max(5, noise * 1.5), at),
            receivedAt: at,
            moving: i > 2,
            motionReliable: true,
          );
          expect(result.addToTrack, isFalse, reason: 'seed=$seed i=$i');
          if (i >= 2) {
            expect(result.lat, closeTo(0, 1e-8));
            expect(result.lon, closeTo(0, 1e-8));
            expect(result.isFreshAt(at), isTrue);
          }
        }
      }
    }
  });

  test('conflicting speed ages the marker through repeated reacquisition', () {
    final estimator = PedestrianPositionEstimator();
    for (var i = 0; i <= 75; i++) {
      final at = start.add(Duration(seconds: i * 5));
      final result = estimator.add(
        GpsObservation(
          max(0, i - 2) * 3.5 / metres,
          0,
          5,
          at,
          speedMps: 0.02,
          speedAccuracyMps: 0.08,
        ),
        receivedAt: at,
        moving: true,
        motionReliable: true,
      );
      if (i < 2) continue;
      expect(result.lat, closeTo(0, 1e-8));
      expect(result.addToTrack, isFalse);
      if (i > 10) expect(result.isFreshAt(at), isFalse);
    }
    // A real gap followed by stable new support can establish a new segment.
    for (var i = 0; i < 3; i++) {
      final at = start.add(Duration(seconds: 500 + i * 5));
      final result = estimator.add(
        GpsObservation(
          500 / metres,
          0,
          4,
          at,
          speedMps: 0.02,
          speedAccuracyMps: 0.08,
        ),
        receivedAt: at,
        moving: false,
        motionReliable: true,
      );
      expect(result.addToTrack, isFalse);
      if (i == 2) {
        expect(result.decision, 'reacquired');
        expect(result.lat! * metres, closeTo(500, 0.1));
      }
    }
  });

  test('very slow movement survives noise without IMU or reported speed', () {
    for (final speed in [0.15, 0.3]) {
      for (var seed = 0; seed < 30; seed++) {
        final random = Random(12345 + seed);
        final estimator = PedestrianPositionEstimator();
        var candidates = 0;
        for (var i = 0; i <= 26; i++) {
          final at = start.add(Duration(seconds: i * 5));
          double noise() => i < 3 ? 0.0 : 1.5 * (2 * random.nextDouble() - 1);
          final north = max(i - 2, 0) * 5 * speed + noise();
          final result = estimator.add(
            GpsObservation(north / metres, noise() / metres, 10, at),
            receivedAt: at,
            moving: false,
            motionReliable: false,
          );
          if (result.addToTrack) candidates++;
          if (i == 26) expect(result.isFreshAt(at), isTrue);
        }
        expect(candidates, greaterThan(0), reason: 'speed=$speed seed=$seed');
      }
    }
  });
}
