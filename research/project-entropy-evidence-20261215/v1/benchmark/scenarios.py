#!/usr/bin/env python3
"""
Isolated, reproducible trajectory & channel scenario generator for Convoy Mesh R&D.
Faithfully implements Convoy Mesh's actual GNSS filtering rules (PedestrianPositionEstimator
+ minStepForTrack) alongside multi-modal kinematic scenarios (stationary, walking, bicycle,
automobile, sharp turns, sudden stops, noisy canyon GPS) without touching operational code.
"""

from __future__ import annotations
import math
import random
from dataclasses import dataclass
from typing import List, Tuple

EARTH_R = 6_371_000.0
METERS_PER_DEG_LAT = 111_194.92664455874

# Base origin in the Italian Dolomites (46.5400° N, 12.1350° E)
ORIGIN_LAT = 46.5400000
ORIGIN_LON = 12.1350000
EPOCH_MS = 1_797_326_400_000  # 2026-12-15T12:00:00Z


def distance_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    dlat = math.radians(lat2 - lat1)
    dlon = math.radians(lon2 - lon1)
    a = (
        math.sin(dlat / 2.0) ** 2
        + math.cos(math.radians(lat1))
        * math.cos(math.radians(lat2))
        * math.sin(dlon / 2.0) ** 2
    )
    return 2.0 * EARTH_R * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))


def enu_to_latlon(north_m: float, east_m: float, ref_lat: float = ORIGIN_LAT, ref_lon: float = ORIGIN_LON) -> Tuple[float, float]:
    lat = ref_lat + north_m / METERS_PER_DEG_LAT
    meters_per_deg_lon = METERS_PER_DEG_LAT * math.cos(math.radians(ref_lat))
    lon = ref_lon + east_m / meters_per_deg_lon
    return lat, lon


def min_step_for_track(accuracy_m: float) -> float:
    """Exact match to PedestrianGpsFilter.minStepForTrack in Convoy Mesh."""
    return max(4.0, accuracy_m * 0.40)


@dataclass(frozen=True)
class CanonicalPoint:
    """Matches SharedOutingPoint / LedgerPoint canonical fields."""
    point_id: int
    segment: int
    time_ms: int
    lat_e7: int
    lon_e7: int
    accuracy_dm: int
    truth_lat: float
    truth_lon: float
    is_stationary_support: bool = False

    @property
    def lat(self) -> float:
        return self.lat_e7 / 1e7

    @property
    def lon(self) -> float:
        return self.lon_e7 / 1e7

    @property
    def accuracy_m(self) -> float:
        return self.accuracy_dm / 10.0


@dataclass
class ScenarioDataset:
    name: str
    description: str
    duration_s: int
    live_ticks: List[CanonicalPoint]      # Every 5s live GNSS observation (for live pulse/BLE POS)
    track_points: List[CanonicalPoint]    # Admitted historical trail vertices (for P9 DATA / BLE HISTORY)


def _generate_kinematic_trace(
    name: str,
    description: str,
    duration_s: int,
    seed: int,
    mode: str,
    apply_pedestrian_spacing: bool = True,
) -> ScenarioDataset:
    """
    Generates realistic correlated GNSS + IMU trajectories:
    - Gauss-Markov first-order correlated multipath bias (tau = 25s) + white thermal noise
    - Android OS timer jitter (~ N(0, 45 ms), occasional 150-400 ms wake delays)
    - Exact segment break tracking on GNSS dropouts (>45s)
    """
    rng = random.Random(seed)
    north = 0.0
    east = 0.0
    heading = 0.45  # radians
    bias_n = 0.0
    bias_e = 0.0

    t_ms = EPOCH_MS
    end_ms = EPOCH_MS + duration_s * 1000

    live_ticks: List[CanonicalPoint] = []
    track_points: List[CanonicalPoint] = []

    segment = 1
    next_track_id = 1
    next_live_id = 1

    anchor_lat_e7 = None
    anchor_lon_e7 = None
    last_track_lat = None
    last_track_lon = None
    last_track_seg = -1

    step_idx = 0
    while t_ms <= end_ms:
        elapsed_s = (t_ms - EPOCH_MS) / 1000.0
        dt = 5.0 if step_idx > 0 else 0.0

        # Determine true kinematics and GNSS environment by scenario mode
        dropout = False
        outlier_m = 0.0
        if mode == "stationary":
            speed = 0.0
            base_acc = 5.5 + 1.8 * math.sin(elapsed_s / 70.0)
        elif mode == "walking":
            # Hiker: 1.35 m/s with occasional 40s rest pauses every 9 minutes & gentle trail winding
            in_pause = (int(elapsed_s) % 540) in range(240, 285)
            speed = 0.0 if in_pause else (1.35 + 0.20 * math.sin(elapsed_s / 45.0))
            heading += 0.04 * math.sin(elapsed_s / 30.0) * (1.0 if not in_pause else 0.0)
            base_acc = 4.8 + 2.2 * abs(math.sin(elapsed_s / 95.0))
        elif mode == "sharp_turns":
            speed = 1.45
            # 90-degree or 150-degree switchback every 45 seconds
            if step_idx > 0 and step_idx % 9 == 0:
                heading += math.pi * (0.55 if (step_idx // 9) % 2 == 0 else -0.82)
            base_acc = 4.5 + rng.uniform(0.0, 2.0)
        elif mode == "sudden_stops":
            # Brisk walk/jog 2.8 m/s -> abrupt stop for 75s -> brisk resume with 60 deg turn
            cycle = int(elapsed_s) % 180
            if cycle < 90:
                speed = 2.8
            else:
                speed = 0.0
            if cycle == 0 and step_idx > 0:
                heading += 1.05
            base_acc = 4.2 + rng.uniform(0.0, 1.8)
        elif mode == "bicycle":
            # Mountain/gravel bike: 5.8 m/s (~21 km/h), winding descent/climb + brief stop
            in_pause = (int(elapsed_s) % 600) in range(480, 520)
            speed = 0.0 if in_pause else (5.8 + 1.6 * math.sin(elapsed_s / 40.0))
            heading += 0.09 * math.cos(elapsed_s / 22.0) * (1.0 if not in_pause else 0.0)
            base_acc = 4.0 + rng.uniform(0.0, 2.5)
        elif mode == "automobile":
            # Convoy vehicle: 14 to 24 m/s (50-86 km/h), curves + traffic stop
            cycle = int(elapsed_s) % 450
            if cycle in range(380, 425):
                speed = 0.0
            else:
                speed = 18.5 + 5.5 * math.sin(elapsed_s / 55.0)
                heading += 0.06 * math.sin(elapsed_s / 28.0)
            base_acc = 3.8 + rng.uniform(0.0, 2.0)
        elif mode == "noisy_gps":
            # Dense forest / canyon: slow walk 1.15 m/s, sigma 12-32m, 55s tunnel dropout, multipath spikes
            if int(elapsed_s) in range(600, 665):
                dropout = True
            speed = 1.15 if int(elapsed_s) % 400 < 340 else 0.0
            heading += 0.05 * math.sin(elapsed_s / 35.0)
            base_acc = rng.uniform(11.0, 32.0)
            if rng.random() < 0.06:
                outlier_m = rng.uniform(35.0, 85.0)
        else:
            raise ValueError(f"Unknown mode: {mode}")

        north += speed * dt * math.cos(heading)
        east += speed * dt * math.sin(heading)

        if dropout:
            # Advance clock across tunnel/canopy loss; next valid fix triggers segment++
            t_ms += 5000 + int(rng.gauss(0, 60))
            if anchor_lat_e7 is not None:
                segment += 1
                anchor_lat_e7 = None
            step_idx += 1
            continue

        # Correlated Gauss-Markov multipath + white thermal error
        alpha = math.exp(-5.0 / 25.0)
        sigma = base_acc * 0.42
        bias_n = alpha * bias_n + math.sqrt(1.0 - alpha * alpha) * rng.gauss(0.0, sigma)
        bias_e = alpha * bias_e + math.sqrt(1.0 - alpha * alpha) * rng.gauss(0.0, sigma)
        err_n = bias_n + rng.gauss(0.0, base_acc * 0.22)
        err_e = bias_e + rng.gauss(0.0, base_acc * 0.22)
        if outlier_m > 0.0:
            ang = rng.uniform(0.0, 2.0 * math.pi)
            err_n += outlier_m * math.cos(ang)
            err_e += outlier_m * math.sin(ang)

        truth_lat, truth_lon = enu_to_latlon(north, east)
        obs_lat, obs_lon = enu_to_latlon(north + err_n, east + err_e)
        acc_m = max(3.0, min(48.0, base_acc + abs(rng.gauss(0.0, 0.8))))
        acc_dm = int(round(acc_m * 10.0))

        # Apply Convoy Mesh's stationary anchor holding vs moving blend behavior:
        # When truly stationary (IMU moving == False) and within accuracy radius,
        # PedestrianPositionEstimator holds the stationary anchor coordinates while
        # refreshing supportedAt and adjusting accuracy!
        is_stationary_hold = False
        if speed == 0.0 and anchor_lat_e7 is not None and outlier_m == 0.0:
            disp = distance_meters(anchor_lat_e7 / 1e7, anchor_lon_e7 / 1e7, obs_lat, obs_lon)
            if disp <= max(12.0, acc_m * 1.8):
                disp_lat_e7 = anchor_lat_e7
                disp_lon_e7 = anchor_lon_e7
                acc_dm = min(500, int(round((acc_m + disp * 0.5) * 10.0)))
                is_stationary_hold = True
            else:
                disp_lat_e7 = int(round(obs_lat * 1e7))
                disp_lon_e7 = int(round(obs_lon * 1e7))
                anchor_lat_e7, anchor_lon_e7 = disp_lat_e7, disp_lon_e7
        else:
            if anchor_lat_e7 is not None and speed > 0.0:
                gain = 0.85 if acc_m <= 10.0 else (0.65 if acc_m <= 25.0 else 0.45)
                blended_lat = (anchor_lat_e7 / 1e7) + gain * (obs_lat - (anchor_lat_e7 / 1e7))
                blended_lon = (anchor_lon_e7 / 1e7) + gain * (obs_lon - (anchor_lon_e7 / 1e7))
                disp_lat_e7 = int(round(blended_lat * 1e7))
                disp_lon_e7 = int(round(blended_lon * 1e7))
            else:
                disp_lat_e7 = int(round(obs_lat * 1e7))
                disp_lon_e7 = int(round(obs_lon * 1e7))
            anchor_lat_e7, anchor_lon_e7 = disp_lat_e7, disp_lon_e7

        live_pt = CanonicalPoint(
            point_id=next_live_id,
            segment=segment,
            time_ms=t_ms,
            lat_e7=disp_lat_e7,
            lon_e7=disp_lon_e7,
            accuracy_dm=acc_dm,
            truth_lat=truth_lat,
            truth_lon=truth_lon,
            is_stationary_support=is_stationary_hold,
        )
        live_ticks.append(live_pt)
        next_live_id += 1

        # Track writer gate (LocationFusionService._onPosition: !stationary_hold & distance >= minStepForTrack)
        if not is_stationary_hold:
            cur_lat = disp_lat_e7 / 1e7
            cur_lon = disp_lon_e7 / 1e7
            if (
                last_track_lat is None
                or last_track_seg != segment
                or not apply_pedestrian_spacing
                or distance_meters(last_track_lat, last_track_lon, cur_lat, cur_lon) >= min_step_for_track(acc_dm / 10.0)
            ):
                track_pt = CanonicalPoint(
                    point_id=next_track_id,
                    segment=segment,
                    time_ms=t_ms,
                    lat_e7=disp_lat_e7,
                    lon_e7=disp_lon_e7,
                    accuracy_dm=acc_dm,
                    truth_lat=truth_lat,
                    truth_lon=truth_lon,
                    is_stationary_support=False,
                )
                track_points.append(track_pt)
                next_track_id += 1
                last_track_lat = cur_lat
                last_track_lon = cur_lon
                last_track_seg = segment

        # Realistic Android 5s callback cadence + OS scheduling jitter
        jitter_ms = int(round(rng.gauss(0.0, 42.0)))
        if rng.random() < 0.04:
            jitter_ms += rng.randint(120, 380)
        t_ms += max(1000, 5000 + jitter_ms)
        step_idx += 1

    return ScenarioDataset(
        name=name,
        description=description,
        duration_s=duration_s,
        live_ticks=live_ticks,
        track_points=track_points,
    )


def generate_convoy_group_traces(num_users: int = 10, duration_s: int = 1800, seed: int = 20261215) -> List[List[CanonicalPoint]]:
    """
    Generates a correlated hiking convoy of N users walking along the same mountain trail
    with realistic inter-person spacing (3-35 m), asynchronous GPS sampling phases (0..4.9s offset),
    and independent per-handset GNSS multipath noise.
    """
    rng = random.Random(seed)
    # Generate reference trail centerline at 1 Hz
    center_n = [0.0]
    center_e = [0.0]
    heading = 0.6
    for s in range(1, duration_s + 120):
        in_pause = (s % 600) in range(250, 290)
        spd = 0.0 if in_pause else (1.35 + 0.15 * math.sin(s / 50.0))
        heading += 0.035 * math.sin(s / 28.0) * (0.0 if in_pause else 1.0)
        center_n.append(center_n[-1] + spd * math.cos(heading))
        center_e.append(center_e[-1] + spd * math.sin(heading))

    group_tracks: List[List[CanonicalPoint]] = []
    for u in range(num_users):
        u_rng = random.Random(seed + 1009 * (u + 1))
        phase_ms = u_rng.randint(0, 4900)          # Asynchronous handset GPS clock phase!
        lag_s = u * 4                              # Hikers spaced ~5.4m apart in single file
        lateral_m = u_rng.uniform(-1.8, 1.8)
        t_ms = EPOCH_MS + phase_ms
        pts: List[CanonicalPoint] = []
        pid = 1
        last_lat = None
        last_lon = None
        while t_ms <= EPOCH_MS + duration_s * 1000:
            sec_idx = max(0, min(len(center_n) - 1, int((t_ms - EPOCH_MS) / 1000.0) - lag_s))
            n = center_n[sec_idx] + lateral_m + u_rng.gauss(0.0, 2.6)
            e = center_e[sec_idx] - lateral_m + u_rng.gauss(0.0, 2.6)
            tlat, tlon = enu_to_latlon(center_n[sec_idx], center_e[sec_idx])
            olat, olon = enu_to_latlon(n, e)
            acc_dm = int(round(max(3.2, min(25.0, 5.2 + abs(u_rng.gauss(0.0, 1.8)))) * 10.0))
            if last_lat is None or distance_meters(last_lat, last_lon, olat, olon) >= min_step_for_track(acc_dm / 10.0):
                pts.append(
                    CanonicalPoint(
                        point_id=pid,
                        segment=1,
                        time_ms=t_ms,
                        lat_e7=int(round(olat * 1e7)),
                        lon_e7=int(round(olon * 1e7)),
                        accuracy_dm=acc_dm,
                        truth_lat=tlat,
                        truth_lon=tlon,
                    )
                )
                pid += 1
                last_lat, last_lon = olat, olon
            t_ms += 5000 + int(round(u_rng.gauss(0.0, 40.0)))
        group_tracks.append(pts)
    return group_tracks


def build_standard_scenarios(seed: int = 20261215) -> List[ScenarioDataset]:
    return [
        _generate_kinematic_trace("stationary", "Utente fermo (30 min, jitter + deriva multipath)", 1800, seed + 1, "stationary"),
        _generate_kinematic_trace("walking", "Trekking alpino (60 min, 1.35 m/s, curve dolci e soste)", 3600, seed + 2, "walking"),
        _generate_kinematic_trace("sharp_turns", "Tornanti stretti e cambi improvvisi direzione (30 min)", 1800, seed + 3, "sharp_turns"),
        _generate_kinematic_trace("sudden_stops", "Marcia veloce e arresti improvvisi (30 min)", 1800, seed + 4, "sudden_stops"),
        _generate_kinematic_trace("bicycle", "Bicicletta MTB/Gravel (45 min, ~21 km/h)", 2700, seed + 5, "bicycle"),
        _generate_kinematic_trace("automobile", "Automobile in convoglio (45 min, 50-86 km/h)", 2700, seed + 6, "automobile"),
        _generate_kinematic_trace("noisy_gps", "GPS rumoroso bosco/canyon + perdita fix 65s (40 min)", 2400, seed + 7, "noisy_gps"),
    ]
