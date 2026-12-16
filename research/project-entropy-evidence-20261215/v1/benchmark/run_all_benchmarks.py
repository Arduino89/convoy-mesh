#!/usr/bin/env python3
"""
Master reproducible R&D benchmark runner for Convoy Mesh Mathematical Data Optimization.
Executes all theoretical entropy bounds, 13 batch/point codecs across 7 kinematic modes,
BLE live & catch-up under bursty loss and Android screen-off scan throttling,
Wi-Fi Direct P9 vs CM-P10 live & set-reconciliation, inter-user shared frame counterexample,
and 3..50 user scalability & smartphone energy models.

Usage:
    python3 -B run_all_benchmarks.py
"""

from __future__ import annotations
import csv
import hashlib
import json
import os
import time
from dataclasses import asdict
from pathlib import Path
from typing import Dict, List

from codecs_point_and_batch import (
    compute_theoretical_bounds,
    evaluate_all_batch_codecs,
)
from protocol_sim import (
    evaluate_group_scalability,
    evaluate_inter_user_group_frame,
    simulate_ble_catchup_and_live,
    simulate_wifi_history_reconciliation,
    simulate_wifi_live_session,
)
from scenarios import build_standard_scenarios

OUT_DIR = Path(__file__).resolve().parent / "output"


def write_csv(path: Path, rows: List[Dict[str, object]]) -> str:
    if not rows:
        return ""
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    t_start = time.perf_counter()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    scenarios = build_standard_scenarios(seed=20261215)
    scen_map = {s.name: s for s in scenarios}

    # 1. Theoretical Shannon & Rate-Distortion Bounds across all scenarios
    bounds_rows: List[Dict[str, object]] = []
    for s in scenarios:
        pts = s.track_points if len(s.track_points) >= 10 else s.live_ticks
        b = compute_theoretical_bounds(pts)
        bounds_rows.append({
            "scenario": s.name,
            "description": s.description,
            "live_samples": len(s.live_ticks),
            "track_vertices": len(s.track_points),
            **{k: round(v, 3) for k, v in b.items()},
        })

    # 2. All 13 Batch Codecs across all dynamic track scenarios (+ stationary live ticks as stress test)
    codec_rows: List[Dict[str, object]] = []
    for s in scenarios:
        pts = s.track_points if len(s.track_points) >= 32 else s.live_ticks
        metrics = evaluate_all_batch_codecs(pts, batch_size=32)
        for m in metrics:
            d = asdict(m)
            codec_rows.append({
                "scenario": s.name,
                **{k: (round(v, 4) if isinstance(v, float) else v) for k, v in d.items()},
            })

    # 3. BLE Live Self-Healing & Historical Catch-up across loss rates, screen-off, turns, noisy GPS, multi-peer
    ble_rows: List[Dict[str, object]] = []
    ble_configs = [
        ("walking_15m_fg_0loss", scen_map["walking"].track_points[:160], scen_map["walking"].live_ticks[:180], 0.00, False, 2),
        ("walking_15m_fg_15loss", scen_map["walking"].track_points[:160], scen_map["walking"].live_ticks[:180], 0.15, False, 2),
        ("walking_15m_fg_35loss", scen_map["walking"].track_points[:160], scen_map["walking"].live_ticks[:180], 0.35, False, 2),
        ("walking_15m_screenoff_15loss", scen_map["walking"].track_points[:160], scen_map["walking"].live_ticks[:180], 0.15, True, 2),
        ("sharp_turns_30m_fg_15loss", scen_map["sharp_turns"].track_points, scen_map["sharp_turns"].live_ticks, 0.15, False, 2),
        ("noisy_gps_dropout_fg_20loss", scen_map["noisy_gps"].track_points[:180], scen_map["noisy_gps"].live_ticks[:180], 0.20, False, 2),
        ("group6_rejoin_45m_fg_15loss", scen_map["walking"].track_points[:420], scen_map["walking"].live_ticks[:360], 0.15, False, 6),
    ]
    for label, gap_pts, live_pts, loss, scr_off, n_peers in ble_configs:
        r2, r3 = simulate_ble_catchup_and_live(gap_pts, live_pts, label, loss, scr_off, n_peers)
        for r in (r2, r3):
            ble_rows.append({k: (round(v, 3) if isinstance(v, float) else v) for k, v in asdict(r).items()})

    # 4. Wi-Fi Direct Live Presence & Fix Exchange across Stationary, Walking, Bicycle, Automobile
    wifi_live_rows: List[Dict[str, object]] = []
    for s_name in ("stationary", "walking", "sudden_stops", "bicycle", "automobile"):
        for r in simulate_wifi_live_session(scen_map[s_name].live_ticks, s_name, num_peers=3, avg_hops=1.33):
            wifi_live_rows.append({k: (round(v, 3) if isinstance(v, float) else v) for k, v in asdict(r).items()})

    # 5. Wi-Fi Direct Multi-Author Historical Set Reconciliation (H1..H5)
    wifi_hist_rows: List[Dict[str, object]] = []
    for r in simulate_wifi_history_reconciliation(scen_map["walking"].track_points):
        wifi_hist_rows.append({k: (round(v, 3) if isinstance(v, float) else v) for k, v in asdict(r).items()})

    # 6. Inter-User Shared Group Reference Frame Counterexample
    group_frame_eval = {
        k: (round(v, 3) if isinstance(v, float) else v)
        for k, v in evaluate_inter_user_group_frame().items()
    }

    # 7. Group Scalability (N = 3, 6, 10, 20, 50)
    scale_rows = [
        {k: (round(v, 3) if isinstance(v, float) else v) for k, v in row.items()}
        for row in evaluate_group_scalability(scen_map["walking"].live_ticks, scen_map["walking"].track_points)
    ]

    digests = {
        "results_theoretical_bounds.csv": write_csv(OUT_DIR / "results_theoretical_bounds.csv", bounds_rows),
        "results_batch_codecs.csv": write_csv(OUT_DIR / "results_batch_codecs.csv", codec_rows),
        "results_ble_live_and_catchup.csv": write_csv(OUT_DIR / "results_ble_live_and_catchup.csv", ble_rows),
        "results_wifi_live.csv": write_csv(OUT_DIR / "results_wifi_live.csv", wifi_live_rows),
        "results_wifi_history_sync.csv": write_csv(OUT_DIR / "results_wifi_history_sync.csv", wifi_hist_rows),
        "results_scalability.csv": write_csv(OUT_DIR / "results_scalability.csv", scale_rows),
    }

    summary = {
        "benchmark_seed": 20261215,
        "elapsed_wall_seconds": round(time.perf_counter() - t_start, 3),
        "csv_sha256": digests,
        "theoretical_bounds": bounds_rows,
        "inter_user_group_frame_experiment": group_frame_eval,
        "wifi_history_reconciliation": wifi_hist_rows,
        "scalability": scale_rows,
    }
    (OUT_DIR / "results_summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    print(f"=== BENCHMARK SUITE COMPLETED IN {summary['elapsed_wall_seconds']} s ===")
    print("Output SHA-256 digests:")
    for fname, sha in digests.items():
        print(f"  {fname:38s}: {sha}")


if __name__ == "__main__":
    main()
