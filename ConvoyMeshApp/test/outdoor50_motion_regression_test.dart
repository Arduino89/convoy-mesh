import 'dart:math';

import 'package:convoy_mesh/location/pedestrian_position_estimator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime.utc(2026, 12, 23);
  const metres = 111195.0;

  test('a minute at 0.15 m/s is visible without a speed or IMU reading', () {
    var started = 0;
    for (var seed = 0; seed < 50; seed++) {
      final random = Random(5555 + seed);
      final estimator = PedestrianPositionEstimator();
      var recorded = false;
      for (var ms = 0; ms <= 100000; ms += 3500 + random.nextInt(3001)) {
        final at = start.add(Duration(milliseconds: ms));
        double jitter() => 1.2 * (2 * random.nextDouble() - 1);
        final north = max(0, ms - 40000) * 0.00015;
        final result = estimator.add(
          GpsObservation(
            (north + jitter()) / metres,
            jitter() / metres,
            10,
            at,
          ),
          receivedAt: at,
          moving: false,
          motionReliable: false,
        );
        if (ms < 40000) expect(result.addToTrack, isFalse);
        if (result.addToTrack) {
          expect(result.isFreshAt(at), isTrue);
          recorded = true;
        }
      }
      if (recorded) started++;
    }
    expect(started, greaterThanOrEqualTo(40));
  });

  for (final interval in [6900, 8000, 10000]) {
    test('GPS-only walk survives a ${interval}ms provider cadence', () {
      final estimator = PedestrianPositionEstimator();
      var steps = 0;
      for (var i = 0; i <= 23; i++) {
        final at = start.add(Duration(milliseconds: i * interval));
        final metresEast = max(0, i - 4) * interval * 0.0012;
        final longitude = ((179.9999 + metresEast / metres + 540) % 360) - 180;
        final result = estimator.add(
          GpsObservation(0, longitude, 10, at),
          receivedAt: at,
          moving: false,
          motionReliable: false,
        );
        if (i <= 4) expect(result.addToTrack, isFalse);
        if (result.addToTrack) steps++;
        if (i >= 9) {
          expect(result.isFreshAt(at), isTrue);
          expect(result.lon, closeTo(longitude, 8 / metres));
        }
        expect(estimator.retainedObservationCount, lessThanOrEqualTo(26));
      }
      expect(steps, greaterThanOrEqualTo(12));
    });
  }

  for (final (interval, speed) in [
    (10000, 0.15),
    (10000, 0.30),
    (10000, 0.45),
    (10000, 1.2),
    (5000, 0.6),
  ]) {
    test(
      'irregular ${interval}ms delivery at ${speed}m/s does not lose the walk',
      () {
        for (var seed = 0; seed < 12; seed++) {
          final random = Random(661100 + seed);
          final estimator = PedestrianPositionEstimator();
          final heading = random.nextDouble() * 2 * pi;
          var steps = 0;
          for (
            var ms = 0;
            ms <= 211000;
            ms += interval - 400 + random.nextInt(801)
          ) {
            final at = start.add(Duration(milliseconds: ms));
            final length = max(0.0, ms / 1000 - 45) * speed;
            double noise() => 1.2 * (2 * random.nextDouble() - 1);
            final result = estimator.add(
              GpsObservation(
                (length * cos(heading) + noise()) / metres,
                (length * sin(heading) + noise()) / metres,
                10,
                at,
              ),
              receivedAt: at,
              moving: false,
              motionReliable: false,
            );
            if (ms > 45000) expect(result.isFreshAt(at), isTrue);
            if (result.addToTrack) steps++;
            if (ms >= 201000) {
              final dx = result.lat! * metres - length * cos(heading);
              final dy = result.lon! * metres - length * sin(heading);
              expect(
                sqrt(dx * dx + dy * dy),
                lessThan(12),
                reason: 'seed=$seed',
              );
            }
          }
          expect(steps, greaterThan(0));
        }
      },
    );
  }

  test('older motion evidence does not bridge an unsupported gap', () {
    final estimator = PedestrianPositionEstimator();
    for (final second in [0, 7, 14, 21, 28, 35, 42, 63, 70]) {
      final at = start.add(Duration(seconds: second));
      final north = max(0, second - 28) * 0.3;
      final result = estimator.add(
        GpsObservation(north / metres, 0, 10, at),
        receivedAt: at,
        moving: false,
        motionReliable: false,
      );
      expect(result.addToTrack, isFalse);
      if (second == 42) {
        expect(result.isFreshAt(at.add(const Duration(seconds: 16))), isFalse);
      }
    }
  });

  test(
    'older fixes cannot start a location or extend a stopped phone trail',
    () {
      for (var seed = 0; seed < 30; seed++) {
        final estimator = PedestrianPositionEstimator();
        final random = Random(seed + 6163);
        double noise() => 3 * (2 * random.nextDouble() - 1) / metres;
        for (final second in [
          0,
          15,
          30,
          40,
          50,
          60,
          70,
          80,
          90,
          100,
          110,
          120,
        ]) {
          final at = start.add(Duration(seconds: second));
          final result = estimator.add(
            GpsObservation(noise(), noise(), 10, at),
            receivedAt: at,
            moving: false,
            motionReliable: false,
          );
          if (second <= 30) expect(result.lat, isNull);
          if (second >= 50) expect(result.isFreshAt(at), isTrue);
          expect(result.addToTrack, isFalse);
        }
      }
    },
  );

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
