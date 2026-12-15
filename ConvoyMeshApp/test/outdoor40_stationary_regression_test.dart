import 'package:convoy_mesh/location/pedestrian_position_estimator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stationary jitter with intermittent phone handling adds no trail', () {
    final estimator = PedestrianPositionEstimator();
    final start = DateTime.utc(2026, 12, 6);
    final offsets = [0.0, 3.0, 1.0, 6.0, -2.0, 4.0, 0.0, 5.0, -4.0];
    final intervals = [4, 6, 10, 5, 7];
    var seconds = 0;
    PositionEstimate? last;
    final motion = <int>[];
    for (var i = 0; i < 36; i++) {
      seconds += intervals[i % intervals.length];
      final t = start.add(Duration(seconds: seconds));
      last = estimator.add(
        GpsObservation(45, 10 + offsets[i % offsets.length] / 78627,
            8 + (i % 7).toDouble(), t),
        receivedAt: t,
        moving: i % 4 == 2,
        motionReliable: true,
      );
      if (last.addToTrack) motion.add(i);
    }
    expect(last!.isFreshAt(start.add(Duration(seconds: seconds))), isTrue);
    expect(motion, isEmpty);
  });
}
