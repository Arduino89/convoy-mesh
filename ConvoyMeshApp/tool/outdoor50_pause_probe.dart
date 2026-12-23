// Synthetic data only. Run with `dart tool/outdoor50_pause_probe.dart 81200`.
// Each walk starts at t=20 s, turns at 110 s and stops at 175 s. The zero
// pace control never moves. 78 callbacks arrive every 3.5 to 6.5 seconds.
// Output: counts of traces and nearest-rank percentiles. Start times are
// seconds from t=20 (999 means no point). For the control, tracks and writes
// cover the whole run. For walks, only steps while moving count. Late
// points start at t=190. Maximum error is over fresh estimates, in metres.
// No platform services, device data, diagnostic recorder or network access.
import 'dart:io';
import 'dart:math';

import 'package:convoy_mesh/location/pedestrian_position_estimator.dart';
import 'package:convoy_mesh/location/gps_pedestrian_filter.dart';

double distance(double x, double y) => sqrt(x * x + y * y);

void main(List<String> args) {
  final start = DateTime.utc(2026, 1, 1);
  final seed0 = args.isEmpty ? 81200 : int.parse(args.first);
  stdout.writeln(
    "mps,signal,tracksOf100,writes50,start50,start95,maxError95,endError95,afterStop,late95,stale",
  );
  for (final pace in [0.0, 0.15, 0.30, 1.2]) {
    for (final signal in [
      'normal',
      'double',
      'erratic',
      'unavailable',
      'biased',
      'held',
      'sparse',
    ]) {
      // Each row describes 100 independent synthetic traces.
      int tracks = 0, after = 0, stale = 0;
      final counts = <int>[],
          starts = <int>[],
          late = <int>[],
          maxErr = <double>[],
          endErr = <double>[];
      for (int seed = seed0; seed < seed0 + 100; seed++) {
        final jitter = Random(seed);
        final estimator = PedestrianPositionEstimator();
        final speedNoise = Random(seed + 8100);
        int ms = 0, accepted = 0, first = 999, extra = 0;
        double maxFreshError = 0, err = 0;
        double? px, py;
        bool fresh = false;
        for (int i = 0; i < 78; i++) {
          final at = start.add(Duration(milliseconds: ms));
          final t = ms / 1000;
          final walk = pace > 0 && t >= 20 && t < 175;
          final noise = pace == 0 ? 3.0 : 1.2;
          final x = (t - 20).clamp(0, 90) * pace,
              y = (t - 110).clamp(0, 65) * pace;
          final north = x + noise * (jitter.nextDouble() * 2 - 1),
              east = y + noise * (jitter.nextDouble() * 2 - 1);
          var speed = walk ? pace : 0.02, uncertainty = 0.07;
          if (!walk) {
            if (signal == 'double' && (i % 17 == 9 || i % 17 == 10)) {
              speed = 0.2;
            }
            if (signal == 'erratic' && speedNoise.nextDouble() < 0.20) {
              speed = 0.2;
            }
            if (signal == 'biased') speed = 0.2;
          }
          if (signal == 'unavailable' ||
              signal == 'held' ||
              signal == 'sparse' && speedNoise.nextDouble() < 0.45) {
            speed = 0;
            uncertainty = 0;
          }
          final p = estimator.add(
            GpsObservation(
              north / 111195,
              east / 111195,
              pace == 0 ? 6.0 : 10.0,
              at,
              speedMps: speed,
              speedAccuracyMps: uncertainty,
            ),
            receivedAt: at,
            moving: signal == 'held' || !walk && i % 10 < 3,
            motionReliable: true,
          );
          if (p.lat != null) {
            // The service also requires a minimum spacing between track points.
            final ox = p.lat! * 111195, oy = p.lon! * 111195;
            fresh = p.isFreshAt(at);
            err = distance(ox - x, oy - y);
            if (fresh) maxFreshError = max(maxFreshError, err);
            if (p.addToTrack &&
                (px == null ||
                    distance(px - ox, py! - oy) >=
                        PedestrianGpsFilter.minStepForTrack(p.accuracyM!))) {
              if (walk || pace == 0) {
                accepted++;
                first = min(first, t.floor() - 20);
              }
              if (t >= 190) extra++;
              px = ox;
              py = oy;
            }
          }
          ms += 3500 + jitter.nextInt(3001);
        }
        if (accepted > 0) tracks++;
        if (extra > 0) after++;
        if (!fresh) stale++;
        counts.add(accepted);
        starts.add(first);
        late.add(extra);
        maxErr.add(maxFreshError);
        endErr.add(err);
      }
      for (final values in [counts, starts, late, maxErr, endErr]) {
        values.sort();
      }
      stdout.writeln(
        '$pace,$signal,$tracks,${counts[49]},${starts[49]},${starts[94]},${maxErr[94].toStringAsFixed(1)},${endErr[94].toStringAsFixed(1)},$after,${late[94]},$stale',
      );
    }
  }
}
