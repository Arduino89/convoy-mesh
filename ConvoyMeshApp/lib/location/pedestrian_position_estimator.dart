import 'dart:math';
import 'gps_pedestrian_filter.dart';

class GpsObservation {
  const GpsObservation(
    this.lat,
    this.lon,
    this.accuracyM,
    this.at, {
    this.speedMps = 0,
    this.speedAccuracyMps = 0,
  });
  final double lat, lon, accuracyM;
  final DateTime at;
  final double speedMps, speedAccuracyMps;

  // Android supplies zero uncertainty by default if the field is missing.
  // Treat missing, unreliable or non-pedestrian velocity as unknown.
  bool? get motionFromSpeed {
    if (!speedMps.isFinite ||
        !speedAccuracyMps.isFinite ||
        speedMps < 0 ||
        speedMps > 4.2 ||
        speedAccuracyMps <= 0 ||
        speedAccuracyMps > 0.35) {
      return null;
    }
    if (speedMps <= 0.08 && speedAccuracyMps <= 0.2) return false;
    if (speedMps >= 0.12 && speedMps - speedAccuracyMps >= 0.05) return true;
    return null;
  }
}

/// Accuracy describes the displayed estimate, never a different rejected fix.
class PositionEstimate {
  const PositionEstimate({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.coordinateAt,
    required this.supportedAt,
    required this.decision,
    required this.addToTrack,
    this.motionCorroborated = false,
    this.acquisitionBranch,
  });

  final double? lat, lon, accuracyM;
  final DateTime? coordinateAt, supportedAt;
  final String decision;
  final String? acquisitionBranch;
  final bool addToTrack;
  final bool motionCorroborated;

  bool isFreshAt(DateTime now) {
    final t = supportedAt;
    if (lat == null || lon == null || t == null) return false;
    final age = now.difference(t);
    return !age.isNegative && age <= PedestrianPositionEstimator.maxAge;
  }
}

/// Small bounded estimator, not a claim of survey-grade accuracy.
/// Reuses the existing geodesic helper; no GNSS/IMU double integration.
class PedestrianPositionEstimator {
  static const maxAge = Duration(seconds: 15);
  static const maxFutureSkew = Duration(seconds: 2);
  static const maxOutingAccuracyM = 50.0;
  static const windowAge = Duration(seconds: 25);
  static const _motionAge = Duration(seconds: 55);
  static const _maxObservations = 26;
  static const _slowSpeedMps = 0.5;
  // Original five fixes at the requested 5 s cadence covered 20 s. Preserve
  // that motion horizon, while allowing faster/uneven delivery within it.
  static const walkingEvidenceAge = Duration(seconds: 20);
  static const reacquireAfter = Duration(seconds: 45);

  final List<GpsObservation> _history = [];
  List<GpsObservation> _window = [];
  GpsObservation? _anchor;
  DateTime? _supportedAt, _lastInputAt;
  double? _displayAccuracy;
  DateTime? _lastWalking;

  /// Up to 26 observations. Only motion can use the older part of the buffer.
  /// Exposed for bounded-memory diagnostics; not a confidence score.
  int get retainedObservationCount => _history.length;

  PositionEstimate snapshot(String decision) => PositionEstimate(
    lat: _anchor?.lat,
    lon: _anchor?.lon,
    accuracyM: _displayAccuracy,
    coordinateAt: _anchor?.at,
    supportedAt: _supportedAt,
    decision: decision,
    addToTrack: false,
  );

  PositionEstimate add(
    GpsObservation sample, {
    required DateTime receivedAt,
    required bool moving,
    required bool motionReliable,
  }) {
    if (!sample.lat.isFinite ||
        !sample.lon.isFinite ||
        sample.lat.abs() > 90 ||
        sample.lon.abs() > 180 ||
        !sample.accuracyM.isFinite ||
        sample.accuracyM <= 0) {
      return snapshot('invalid_fix');
    }

    final age = receivedAt.difference(sample.at);
    if (age > maxAge || age < -maxFutureSkew) {
      return snapshot('stale_or_future_fix');
    }
    if (_lastInputAt != null && !sample.at.isAfter(_lastInputAt!)) {
      return snapshot('out_of_order_fix');
    }
    _lastInputAt = sample.at;
    if (sample.accuracyM > 120) return snapshot('poor_accuracy');

    final anchor = _anchor;
    final gap = _supportedAt == null
        ? null
        : sample.at.difference(_supportedAt!);
    final reacquiring = anchor != null && gap != null && gap > reacquireAfter;

    if (anchor != null && !reacquiring) {
      final dt = max(
        0.1,
        sample.at.difference(_supportedAt ?? anchor.at).inMilliseconds / 1000,
      );
      final excess = max(
        0.0,
        _distance(anchor, sample) -
            max(anchor.accuracyM, _displayAccuracy ?? 0) -
            sample.accuracyM,
      );
      if (excess > max(20.0, 4.2 * dt + 10)) {
        return snapshot('rejected_jump');
      }
    }

    _remember(sample);

    final continuing =
        _lastWalking != null && sample.at.difference(_lastWalking!) <= maxAge;
    final speedMotion = _speedAgreement(continuing);
    if (anchor == null || reacquiring) {
      // Continuous drift can outlast the support timeout. Conflicting
      // stationary speed still requires the new cluster to settle.
      if (speedMotion == false &&
          reacquiring &&
          _distance(_window.first, sample) > sample.accuracyM.clamp(4.0, 8.0)) {
        return snapshot('reacquiring');
      }
      // A static spatial cluster is not a prerequisite for a walking start.
      // Prefer the current supported endpoint to a lagging cluster centroid.
      final moving = speedMotion == false ? null : _movingAcquisition();
      final consensus = moving ?? _consensus();
      if (consensus == null) {
        return snapshot(anchor == null ? 'acquiring' : 'reacquiring');
      }
      return _accept(
        consensus,
        sample.at,
        anchor == null ? 'acquired' : 'reacquired',
        false,
        acquisitionBranch: moving == null
            ? 'static_consensus'
            : 'moving_acquisition',
      );
    }

    final displacement = _distance(anchor, sample);
    final supportedDisplacement =
        displacement <= max(12.0, anchor.accuracyM + sample.accuracyM);
    // At a very slow pace allow for the longer departure window. Retain
    // the local displacement bound while already walking.
    final speedStep =
        speedMotion == true &&
        displacement >= 0.3 &&
        displacement <=
            (!continuing && sample.speedMps < _slowSpeedMps
                ? min(12.0, sample.speedMps * windowAge.inSeconds + 4)
                : sample.speedMps * 10 + 3);
    final imuStep =
        motionReliable &&
        moving &&
        _resolvedStep(anchor, displacement, continuing);
    final walking =
        speedMotion != false &&
        (supportedDisplacement && (speedStep || imuStep) ||
            _hasWalkingEvidence(anchor, continuing));
    if (!walking) {
      final consensus = _consensus();
      // One allegedly accurate outlier never moves a stationary anchor.
      if (consensus != null &&
          consensus.accuracyM <= anchor.accuracyM * 0.70 &&
          _distance(anchor, consensus) >= 2) {
        return _accept(
          consensus,
          sample.at,
          'reanchored_better_cluster',
          false,
        );
      }

      final d = displacement;
      if (!supportedDisplacement) {
        return snapshot('stationary_outlier');
      }

      // The first coarse lock may already be in the right place. Waiting
      // for a 2 m shift would keep the old uncertainty (and P9 unavailable)
      // indefinitely. Bound a refinement at the original coordinates by
      // both the consensus and the newest measurement, including offsets.
      if (consensus != null) {
        final radius = max(
          consensus.accuracyM + _distance(anchor, consensus),
          sample.accuracyM + d,
        );
        if (radius <= anchor.accuracyM * 0.70 ||
            anchor.accuracyM > maxOutingAccuracyM &&
                radius <= maxOutingAccuracyM) {
          _anchor = GpsObservation(anchor.lat, anchor.lon, radius, anchor.at);
          _displayAccuracy = radius;
          _supportedAt = sample.at;
          return snapshot('refined_accuracy');
        }
      }

      // A recent observation supports the held point, but its uncertainty must
      // cover the displacement; we do NOT assign the raw accuracy to the anchor.
      _displayAccuracy = max(anchor.accuracyM, sample.accuracyM + d);
      _supportedAt = sample.at;
      return snapshot(motionReliable ? 'anchored' : 'anchored_gps_only');
    }

    // IMU-assisted nearby motion, or distributed GPS motion evidence.
    // A light accuracy-dependent blend limits jitter without long walking lag.
    final gain = sample.accuracyM <= 10
        ? 0.85
        : sample.accuracyM <= 25
        ? 0.65
        : 0.45;
    final lat = anchor.lat + gain * (sample.lat - anchor.lat);
    // Shortest longitude delta also handles crossing the dateline.
    final deltaLon = ((sample.lon - anchor.lon + 540) % 360) - 180;
    final lon = ((anchor.lon + gain * deltaLon + 540) % 360) - 180;
    final displayed = GpsObservation(
      lat,
      lon,
      max(
        sample.accuracyM,
        sample.accuracyM +
            _distance(
              GpsObservation(lat, lon, sample.accuracyM, sample.at),
              sample,
            ),
      ),
      sample.at,
    );
    return _accept(
      displayed,
      sample.at,
      motionReliable && moving ? 'walking' : 'gps_motion',
      true,
      motionCorroborated: speedMotion == true,
    );
  }

  void _remember(GpsObservation sample) {
    int second(GpsObservation p) => p.at.millisecondsSinceEpoch ~/ 1000;
    _history.removeWhere((p) => sample.at.difference(p.at) > _motionAge);
    if (_history.isNotEmpty && second(_history.last) == second(sample)) {
      _history.last = sample;
    } else {
      _history.add(sample);
      if (_history.length > _maxObservations) {
        // Keep both ends. Drop the most closely surrounded interior fix,
        // preferring the older one on a tie. Use complete time bins so dense
        // callbacks cannot keep evicting the immediately preceding second.
        int span(int i) => second(_history[i + 1]) - second(_history[i - 1]);
        var index = 1;
        for (var i = 2; i < _history.length - 1; i++) {
          if (span(i) < span(index)) index = i;
        }
        _history.removeAt(index);
      }
    }
    // Acquisition, speed checks and static consensus still see at most 25 s.
    _window = _history
        .where((p) => sample.at.difference(p.at) <= windowAge)
        .toList();
  }

  // Require independent source times. An inconclusive speed check keeps
  // the ordinary GPS/IMU path available.
  bool? _speedAgreement(bool continuing) {
    final latest = _window.last;
    final signal = latest.motionFromSpeed;
    if (signal == null) return null;
    if (signal && latest.speedMps < _slowSpeedMps) {
      return _slowSpeedProgress(latest, continuing) ? true : null;
    }
    for (final p in _window.reversed.skip(1)) {
      final gap = latest.at.difference(p.at);
      if (gap > maxAge || p.motionFromSpeed != signal) return null;
      if (gap >= const Duration(seconds: 2)) return signal;
    }
    return null;
  }

  // Two low positive speeds can be a burst of noise at rest. Check several
  // source times, then compare the reported speed with the actual fixes.
  bool _slowSpeedProgress(GpsObservation latest, bool continuing) {
    final anchor = _anchor;
    if (anchor == null) return false;
    var first = latest;
    var count = 1;
    var wasStill = false;
    for (final p in _window.reversed.skip(1)) {
      final motion = p.motionFromSpeed;
      if (motion == false) {
        wasStill = true;
        break;
      }
      if (motion == true) {
        first = p;
        count++;
      }
    }
    final span = latest.at.difference(first.at).inMilliseconds / 1000;
    if (count < 3 || span < 12) return false;
    final net = _distance(first, latest);
    if (net < 1 || (net - latest.speedMps * span).abs() > 3) return false;
    final points = _timeSpacedPoints(
      5,
      observations: _window.sublist(_window.indexOf(first)),
    );
    // A transition from a measured stop supports an earlier departure.
    // With continuously positive speed, demand a distinct new cluster.
    if (!continuing) {
      final radius = wasStill ? 1.0 : 4.0;
      final distance = _distance(anchor, latest);
      for (final p in points.reversed.take(wasStill ? 2 : 3)) {
        if (_distance(p, anchor) < radius ||
            _distance(p, latest) >= max(2.5, distance)) {
          return false;
        }
      }
    }
    // At the start every interval must be plausible. Once walking, an
    // isolated noisy interval should not suppress the next good steps.
    final from = continuing ? points.length - 1 : 1;
    for (var i = from; i < points.length; i++) {
      final dt =
          points[i].at.difference(points[i - 1].at).inMilliseconds / 1000;
      if (_distance(points[i - 1], points[i]) > latest.speedMps * dt + 2.5) {
        return false;
      }
    }
    return true;
  }

  // A handled phone can report sustained acceleration without translation.
  // Respond to a resolvable first step from a tight origin, then check the
  // direction of the latest steps instead of trusting an IMU flag alone.
  bool _resolvedStep(GpsObservation anchor, double distance, bool continuing) {
    final sample = _window.last;
    final radius = max(anchor.accuracyM, sample.accuracyM);
    if (_window.length < 3) return false;
    if (!continuing) {
      if (radius <= 6 &&
          distance >= radius &&
          _window.length >= 4 &&
          _steadyCourse(
            _timeSpacedPoints(4, horizon: const Duration(seconds: 15)),
          )) {
        return true;
      }
      return radius <= 6 &&
          distance + 0.5 >= radius &&
          distance <= 8 &&
          _window.reversed
              .skip(1)
              .take(3)
              .every((p) => _distance(p, anchor) <= 1.0);
    }
    final points = _timeSpacedPoints(3, horizon: const Duration(seconds: 10));
    final path =
        _distance(points.first, points[1]) + _distance(points[1], sample);
    return path >= 2 && _distance(points.first, sample) >= path * 0.85;
  }

  // Weak absolute precision can coexist with consistent relative progress.
  // All intervals must carry similar speeds and point the same way.
  bool _steadyCourse(List<GpsObservation> points) {
    final span =
        points.last.at.difference(points.first.at).inMilliseconds / 1000;
    if (span < 12 || span > reacquireAfter.inSeconds) return false;
    final net = _distance(points.first, points.last);
    if (net < 1.8 || net < span * 0.1) return false;
    var path = 0.0;
    for (var i = 1; i < points.length; i++) {
      final dt =
          points[i].at.difference(points[i - 1].at).inMilliseconds / 1000;
      final step = _distance(points[i - 1], points[i]);
      final expected = net * dt / span;
      if (dt <= 0 ||
          step > dt * 4.2 ||
          step < expected * 0.6 ||
          step > expected * 1.5) {
        return false;
      }
      path += step;
    }
    return net >= path * 0.97;
  }

  bool _hasWalkingEvidence(GpsObservation anchor, bool continuing) {
    if (_history.length < 5) return false;
    // Five fixes at a 7–10 s cadence cannot fit in 25 s. Preserve the same
    // five actual observations and all motion checks. Never bridge a dropout.
    final points = _window.length >= 5
        ? _timeSpacedPoints(5, horizon: walkingEvidenceAge)
        : _history.sublist(_history.length - 5);
    final span = points.last.at.difference(points.first.at);
    if (span < const Duration(seconds: 15) || span > reacquireAfter) {
      return false;
    }
    for (var i = 1; i < points.length; i++) {
      if (points[i].at.difference(points[i - 1].at) > maxAge) return false;
    }
    final accs = points.map((p) => p.accuracyM).toList()..sort();
    final net = _distance(points.first, points.last);
    if (net < max(10.0, accs[2] * 1.5)) {
      return _slowProgress(points, anchor, continuing, net, accs[2]);
    }
    // A broad oscillation can span two accuracy radii briefly. When the
    // fixes are coarse, require the departure to survive a second reading.
    if (!continuing &&
        accs[2] > 6 &&
        points.skip(3).any((p) => _distance(anchor, p) < accs[2] * 2)) {
      return false;
    }

    // Net/path alone accepts a stationary cluster plus ONE distant endpoint:
    // the jump (or the return from it as the window slides) dominates the path.
    // Keep those observations available for consensus/reacquisition, but do not
    // let an isolated jump override a still/unknown IMU and create a false trail.
    // GPS-only motion needs material forward progress in at least 3 of the 4
    // intervals, with no interval accounting for most of the travelled path.
    final minProgress = max(0.5, net * 0.10);
    var path = 0.0;
    var largestStep = 0.0;
    var progressingSteps = 0;
    for (var i = 1; i < points.length; i++) {
      final previous = points[i - 1];
      final current = points[i];
      final step = _distance(previous, current);
      path += step;
      largestStep = max(largestStep, step);
      final progress =
          _distance(previous, points.last) - _distance(current, points.last);
      if (progress >= minProgress) progressingSteps++;
    }
    return progressingSteps >= 3 &&
        path > 0 &&
        largestStep <= path * 0.50 &&
        net / path >= 0.85;
  }

  // A 0.15 m/s walk covers only 9 m in a minute. Look for a steady departure
  // even when that is less than the reported accuracy. Fit both axes to time
  // in local metres. The fit is evidence only, never a displayed position.
  bool _sustainedDeparture(GpsObservation anchor) {
    final points = _timeSpacedPoints(11, observations: _history);
    final n = points.length;
    final duration = points.last.at.difference(points.first.at);
    if (n < 6 || duration < const Duration(seconds: 40)) return false;
    const scale = 6371000.0 * pi / 180;
    final longitudeScale = scale * cos(anchor.lat * pi / 180);
    var time = 0.0, east = 0.0, north = 0.0;
    var time2 = 0.0, radius2 = 0.0, timeEast = 0.0, timeNorth = 0.0;
    var previous = points.first;
    for (final p in points) {
      if (p.accuracyM > 20 || p.at.difference(previous.at) > maxAge) {
        return false;
      }
      previous = p;
      final t = p.at.difference(points.first.at).inMilliseconds / 1000;
      final x = (((p.lon - anchor.lon + 540) % 360) - 180) * longitudeScale;
      final y = (p.lat - anchor.lat) * scale;
      time += t;
      east += x;
      north += y;
      time2 += t * t;
      radius2 += x * x + y * y;
      timeEast += t * x;
      timeNorth += t * y;
    }
    final variance = time2 - time * time / n;
    final spread = radius2 - (east * east + north * north) / n;
    if (variance <= 0 || spread <= 0) return false;
    final vx = (timeEast - time * east / n) / variance;
    final vy = (timeNorth - time * north / n) / variance;
    final speed = sqrt(vx * vx + vy * vy);
    final explained = speed * speed * variance;
    // Require a slow trend explaining at least 84% of the spread, and a
    // small absolute mean squared residual even on a long baseline.
    if (speed <= 0.1 ||
        speed >= 0.42 ||
        explained < 0.84 * spread ||
        (spread - explained) / n > 1.25) {
      return false;
    }
    // The path must pass near the held origin and end well ahead of it.
    final along = (vx * east + vy * north) / (n * speed);
    final across = (vy * east - vx * north).abs() / (n * speed);
    final last = duration.inMilliseconds / 1000;
    return across <= 1.5 && along + (last - time / n) * speed >= 6.5;
  }

  // At a very slow pace adjacent 5 s displacements can be smaller than
  // the noise. Require a departure supported by three separate fixes,
  // then compare the two ends of the window, not individual footfalls.
  bool _slowProgress(
    List<GpsObservation> points,
    GpsObservation anchor,
    bool continuing,
    double net,
    double accuracy,
  ) {
    if (accuracy > 35 || net < 1.8) return false;
    final steady = _steadyCourse(points);
    if (!continuing) {
      final departure = steady && net <= 8.0
          ? 3.0
          : _sustainedDeparture(anchor)
          ? 4.5
          : accuracy.clamp(5.5, 10.0);
      if (points.skip(2).any((p) => _distance(anchor, p) < departure)) {
        return false;
      }
      if (_distance(anchor, points.last) <
          _distance(anchor, points.first) + 1.0) {
        return false;
      }
    }
    if (steady) return true;
    if (accuracy > 20) return false;
    final span = points.last.at.difference(points.first.at);
    final spread = continuing ? max(3.5, net * 0.55) : 3.8;
    // At 0.6 m/s a single noisy step can exceed 3.8 m. Scale the step
    // limit when fixes are sparse or the departure is already well outside
    // the anchor. Keep the tighter check for nearby fluctuations.
    final scaleByTime =
        span > windowAge ||
        _distance(anchor, points.last) >= max(15.0, accuracy * 1.5);
    for (var i = 1; i < points.length; i++) {
      final dt = points[i].at.difference(points[i - 1].at);
      final limit = scaleByTime
          ? max(spread, net * dt.inMilliseconds / span.inMilliseconds + 2.5)
          : spread;
      if (_distance(points[i - 1], points[i]) > limit) return false;
    }
    final start = points.first;
    final end = points.last;
    return _distance(start, points[3]) > _distance(start, points[1]) &&
        _distance(end, points[1]) > _distance(end, points[3]) &&
        _distance(points[1], points[3]) >= 0.7;
  }

  /// Select actual observations near equally spaced source times, including
  /// both endpoints. No interpolation or synthetic position enters the filter.
  List<GpsObservation> _timeSpacedPoints(
    int count, {
    Duration? horizon,
    List<GpsObservation>? observations,
  }) {
    final source = observations ?? _window;
    final recent = horizon == null
        ? source
        : source
              .where((p) => source.last.at.difference(p.at) <= horizon)
              .toList();
    // Prefer the nominal 20 s motion span. If a delivery gap leaves fewer
    // samples, retain evidence from the bounded 25 s window instead of waiting
    // for five entirely new callbacks. Acquisition supplies its own support.
    final evidence = recent.length >= count ? recent : source;
    if (evidence.length <= count) return [...evidence];
    final start = evidence.first.at.microsecondsSinceEpoch;
    final span = evidence.last.at.microsecondsSinceEpoch - start;
    final points = <GpsObservation>[evidence.first];
    var previousIndex = 0;
    for (var i = 1; i < count - 1; i++) {
      final target = start + span * i / (count - 1);
      var best = previousIndex + 1;
      final lastAllowed = evidence.length - (count - i);
      for (var j = best + 1; j <= lastAllowed; j++) {
        if ((evidence[j].at.microsecondsSinceEpoch - target).abs() <
            (evidence[best].at.microsecondsSinceEpoch - target).abs()) {
          best = j;
        }
      }
      points.add(evidence[best]);
      previousIndex = best;
    }
    points.add(evidence.last);
    return points;
  }

  GpsObservation? _movingAcquisition() {
    if (_window.length < 3 ||
        _window.last.at.difference(_window.first.at) <
            const Duration(seconds: 8)) {
      return null;
    }
    final latest = _window.last;
    // Do not cherry-pick three apparently coherent fixes from a contradictory
    // window. A strict majority of retained time bins must be reachable from
    // the endpoint at pedestrian speed, including its immediate predecessor.
    // No accuracy allowance here: noisy starts may use static consensus or
    // wait for more support. This is a plausibility gate, not proof of truth.
    final support = _window.where((p) {
      final dt =
          latest.at.difference(p.at).inMicroseconds /
          Duration.microsecondsPerSecond;
      return _distance(p, latest) <= 4.2 * dt;
    }).toList();
    if (support.length < 3 ||
        support.length * 2 <= _window.length ||
        !support.contains(_window[_window.length - 2]) ||
        support.last.at.difference(support.first.at) <
            const Duration(seconds: 8)) {
      return null;
    }
    final points = _timeSpacedPoints(3, observations: support);
    final firstStep = _distance(points[0], points[1]);
    final secondStep = _distance(points[1], points[2]);
    final path = firstStep + secondStep;
    final net = _distance(points.first, points.last);
    // A plausible path is evidence for availability, not absolute accuracy.
    // Reject a singleton jump/return: both intervals must contribute, and the
    // endpoint must progress. Keep the existing pedestrian speed bound.
    if (path < 1.0 || net < path * 0.85) {
      return null;
    }
    final speeds = <double>[];
    for (var i = 1; i < points.length; i++) {
      final dt =
          points[i].at.difference(points[i - 1].at).inMicroseconds /
          Duration.microsecondsPerSecond;
      final speed = _distance(points[i - 1], points[i]) / dt;
      if (dt <= 0 || speed > 4.2) {
        return null;
      }
      speeds.add(speed);
    }
    // Compare rates rather than fractions of travelled distance: equally
    // plausible 1 s + 9 s intervals must not look like one dominant jump.
    if (min(speeds[0], speeds[1]) < max(speeds[0], speeds[1]) * 0.20) {
      return null;
    }
    return points.last;
  }

  PositionEstimate _accept(
    GpsObservation point,
    DateTime support,
    String decision,
    bool track, {
    String? acquisitionBranch,
    bool motionCorroborated = false,
  }) {
    _anchor = point;
    _displayAccuracy = point.accuracyM;
    _supportedAt = support;
    _lastWalking = track ? support : null;

    return PositionEstimate(
      lat: point.lat,
      lon: point.lon,
      accuracyM: point.accuracyM,
      coordinateAt: point.at,
      supportedAt: support,
      decision: decision,
      addToTrack: track && point.accuracyM <= maxOutingAccuracyM,
      motionCorroborated: motionCorroborated,
      acquisitionBranch: acquisitionBranch,
    );
  }

  GpsObservation? _consensus() {
    if (_window.length < 3 ||
        _window.last.at.difference(_window.first.at) <
            const Duration(seconds: 8)) {
      return null;
    }

    // Spatial medoid first: a singleton claiming 1 m cannot dominate the centre.
    final sorted = [..._window]
      ..sort(
        (a, b) => _window
            .fold<double>(0, (s, p) => s + _distance(a, p))
            .compareTo(_window.fold<double>(0, (s, p) => s + _distance(b, p))),
      );
    final medoid = sorted.first;
    final accs = _window.map((p) => p.accuracyM).toList()..sort();
    final radius = max(6.0, min(35.0, accs[accs.length ~/ 2] * 1.5));
    final inliers = _window
        .where((p) => _distance(p, medoid) <= radius)
        .toList();
    if (inliers.length < 3 ||
        inliers.length * 2 <= _window.length ||
        !inliers.contains(_window.last)) {
      return null;
    }

    double weights = 0, lat = 0, lonDelta = 0;
    for (final p in inliers) {
      final weight = 1 / pow(p.accuracyM.clamp(3.0, 30.0), 2);
      weights += weight;
      lat += weight * p.lat;
      lonDelta += weight * (((p.lon - medoid.lon + 540) % 360) - 180);
    }

    final centre = GpsObservation(
      lat / weights,
      ((medoid.lon + lonDelta / weights + 540) % 360) - 180,
      medoid.accuracyM,
      _window.last.at,
    );
    final radii =
        inliers.map((p) => p.accuracyM + _distance(p, centre)).toList()..sort();

    // No sqrt(n) optimism: phone fixes are correlated and may share a bias.
    return GpsObservation(
      centre.lat,
      centre.lon,
      radii[radii.length ~/ 2],
      centre.at,
    );
  }

  static double _distance(GpsObservation a, GpsObservation b) =>
      PedestrianGpsFilter.distanceMeters(a.lat, a.lon, b.lat, b.lon);
}
