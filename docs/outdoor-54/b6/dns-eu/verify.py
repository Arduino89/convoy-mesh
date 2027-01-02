"""Offline v1 readback. Input: one bounded JSON array of normalized sender envelopes.

python3 verify.py BUILD_COMMIT APP_VERSION+CODE EXPECTED_TRIAL < session-pair.json
An incomplete readback exits 1. This is a completeness check, not an RF verdict.
"""
import datetime
import hashlib
import json
import re
import sys
from collections import defaultdict

START, SUMMARY, WINDOW, TURN = (
    "cm_diag_session_start", "cm_diag_session_summary", "cm_diag_p9_window", "cm_diag_p1_turn"
)
HEX = r"[0-9a-f]{64}"
UUID = r"[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"
META = set("""$process_person_profile $geoip_disable schema_version diag_channel protocol_version
              distinct_id consent_gen session_id seq_no app_version version_code installation_id
              build_commit transport elapsed_ms p1_schema""".split())
MANIFEST = {"final", "total_seq_events", "dropped_unsent", "prior_identity_sha256"}
COVER = {"p1_trial_id", "p1_turns", "p1_partial"}


def p1(names):
    return {"p1_" + key for key in names.split()}


TURN_KEYS = p1("""turn owner up down begin end adv query txt_in txt_ok gap listeners state final_state
                  local requests stop_scan cancel remove absent closed""")
TURN_KEYS |= p1("""query_calls query_ms adv_ms up_ms down_ms svc_in svc_ok txt_session_inactive
                txt_revision_stale txt_discovery_off txt_group_formed txt_unknown txt_sent txt_sink
                txt_budget txt_off kept omitted late remove_ack remove_rejected remove_timeout
                present checks channel_lost""")
WINDOW_KEYS = set("""trace_omitted start stop startError permissionDenied finishError withdrawn
    withdrawalConfirmed background resumed radioStart admissionAttempt inviteKept busyRetry discover
    create dial matchMs formed socketOpen socketLost timeout disconnected disabled radioError
    connectError rejected retry cleanup cleanupPending rotation sasShown confirmed localConfirmMs
    postConfirmMs admitted linked linkUp linkDown peersNow trioUp relayUp relayRecovery relayCheck
    peerDrop recoveryMs rx tx rxAgeMs gps gpsFresh gpsAgeMs gpsRequested gpsReused gpsUnavailable
    gpsFirstSampleMs gpsFirstUsableMs gpsCoarse gpsRejected gpsReanchor gpsAdvance gpsAdvanceFallback
    captured captureError directUpdates firstDirectMs directNow freshNow directAgeMs directFresh
    syncIdle offers requested received sent volatileAck durableAck stored verified
    projected vertices breaks viewError windowMs""".split())


def require(ok):
    if not ok:
        raise ValueError()


def integer(n, low=0, high=2**31 - 1):
    require(type(n) is int and low <= n <= high)
    return n


def utc(value):
    # Reconstruct the sender's UTC representation. Lost precision fails the chain.
    require(re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}"
                         r"(?:\.[0-9]{1,6})?(?:Z|[+-][0-9]{2}:[0-9]{2})", value))
    dt = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(dt.tzinfo is not None)
    precision = "microseconds" if dt.microsecond % 1000 else "milliseconds"
    return dt.astimezone(datetime.timezone.utc).isoformat(timespec=precision).replace("+00:00", "Z")


def check_turn(p, keys, attempts):
    require(keys == TURN_KEYS | COVER)
    for k in keys - COVER:
        interval = k.endswith("_ms") or k in ("p1_begin", "p1_end")
        integer(p[k], -1 if k in ("p1_txt_in", "p1_svc_in") else 0, 240000 if interval else 65535)
    require(p["p1_turn"] == len(attempts) + 1 and p["p1_owner"] in (0, 1))
    require(p["p1_late"] == 0)  # Cannot attribute a late callback to the observed interval.
    require(p["p1_begin"] <= p["p1_end"])
    require(not attempts or attempts[-1]["p1_end"] <= p["p1_begin"])
    require(p["p1_final_state"] in (1, 2) and p["p1_state"] in (0, 1, 2))
    require(p["p1_remove"] and p["p1_checks"] and p["p1_absent"] and p["p1_closed"])
    require(p["p1_txt_ok"] == p["p1_txt_sent"] == p["p1_kept"])
    require(p["p1_query_calls"] >= p["p1_query"] and p["p1_listeners"] <= 480)
    if p["p1_owner"]:
        require(p["p1_adv"] > 0)
    else:
        require(p["p1_listeners"] == 1 and p["p1_query"] == 1 and p["p1_state"])
    if p["p1_listeners"]:
        counts = p1("txt_ok txt_session_inactive txt_revision_stale txt_discovery_off txt_group_formed")
        require(p["p1_txt_in"] == sum(p[k] for k in counts))
        require(p["p1_svc_in"] >= p["p1_svc_ok"])
    else:
        require(p["p1_txt_in"] == p["p1_svc_in"] == -1 and not (p["p1_txt_ok"] or p["p1_svc_ok"]))
    for key in p1("gap omitted txt_unknown channel_lost txt_sink txt_budget txt_off"):
        require(p.get(key, 0) == 0)
    for key in p1("local requests stop_scan cancel"):
        require(p[key] and not (p[key] & ~0x070F))  # outcomes or timeouts, never pending


def session(rows, build, version):
    rows.sort(key=lambda e: integer(e["properties"]["seq_no"]))
    first, last = rows[0]["properties"], rows[-1]["properties"]
    require(rows[0]["event"] == START and rows[-1]["event"] == SUMMARY)
    require(last["final"] is True and re.fullmatch(HEX, last["p1_trial_id"]))
    turns = integer(last["p1_turns"], 2, 12)
    require(re.fullmatch(HEX, first["installation_id"]) and re.fullmatch(UUID, first["session_id"]))
    require(re.fullmatch(UUID, first["consent_gen"]) and re.fullmatch(HEX, first["distinct_id"]))
    common = {**{k: first[k] for k in ("installation_id", "session_id", "consent_gen", "distinct_id")},
              "diag_channel": "private_beta_auto", "schema_version": 2, "p1_schema": 1,
              "transport": "wifi_direct_p9", "protocol_version": 9, "$geoip_disable": True,
              "$process_person_profile": False, "build_commit": build, "app_version": version,
              "version_code": int(version.split("+")[-1])}
    chain, elapsed = "", 0
    windows, attempts = [], []
    for seq, row in enumerate(rows):
        event, p = row["event"], row["properties"]
        # Server-side ingestion may consume the two routing flags. Never fill them in.
        require(all(type(p[k]) is type(v) and p[k] == v for k, v in common.items()
                    if not k.startswith("$") or k in p))
        require(p["seq_no"] == seq)
        elapsed = integer(p["elapsed_ms"], elapsed)
        keys = set(p) - META
        if event == START:
            require(seq == 0 and not keys)
        elif event == WINDOW:
            require(keys <= WINDOW_KEYS and not attempts)
            for key in keys:
                integer(p[key], -1)
            require(p["trace_omitted"] == 0 and p.get("startError", 0) == 0)
            windows.append(p)
        elif event == TURN:
            check_turn(p, keys, attempts)
            attempts.append(p)
        elif event == SUMMARY:
            final = seq == len(rows) - 1
            require(p["final"] is final and keys == (MANIFEST | COVER if final else MANIFEST))
            require(integer(p["total_seq_events"]) == seq + 1 and integer(p["dropped_unsent"]) == 0)
            require(p["prior_identity_sha256"] == chain)
        else:
            raise ValueError()
        if event == TURN or seq == len(rows) - 1:
            require(p["p1_trial_id"] == last["p1_trial_id"] and p["p1_partial"] is False)
            require(integer(p["p1_turns"]) == turns)
        chain = hashlib.sha256(f"{chain}|{row['uuid']}|{utc(row['timestamp'])}".encode()).hexdigest()

    require(len(attempts) == turns and windows)
    for k in ("start", "stop"):
        require(sum(integer(p.get(k, 0)) for p in windows) == 1)
    require(windows[0].get("start") == 1 and windows[-1].get("stop") == 1)
    for k, key in (("linkUp", "p1_up"), ("linkDown", "p1_down")):
        require(sum(integer(p.get(k, 0)) for p in windows) == sum(t[key] for t in attempts))
    control = next(i for i, t in enumerate(attempts) if t["p1_up"])
    positive = attempts[control]
    require(positive["p1_down"] and (positive["p1_owner"] or positive["p1_txt_ok"]))
    later_roles = {t["p1_owner"] for t in attempts[control+1:]}
    return last["p1_trial_id"], positive["p1_owner"], later_roles


def verify(events, build, version, trial):
    require(re.fullmatch(r"[a-f0-9]{40}", build))
    require(re.fullmatch(r"[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}-outdoor\+[1-9][0-9]{0,6}", version))
    require(isinstance(events, list) and 1 <= len(events) <= 8192)
    sessions, seen = defaultdict(list), {}
    for row in events:
        require(set(row) == {"uuid", "timestamp", "event", "properties"})
        uid = row["uuid"]
        require(re.fullmatch(UUID, uid))
        encoded = json.dumps(row, sort_keys=True, allow_nan=False)
        if uid in seen:
            require(seen[uid] == encoded)
            continue
        seen[uid] = encoded
        p = row["properties"]
        sessions[p["installation_id"], p["session_id"]].append(row)
    require(len(sessions) == 2 and all(len(set(ids)) == 2 for ids in zip(*sessions)))
    (tag, role, later), (other, second, recovery) = (session(s, build, version) for s in sessions.values())
    require(tag == other and tag == trial)
    # Complementary evidence in the same trial cannot prove overlapping RF.
    require(role != second and any(1 - r in recovery for r in later))


def unique(pairs):
    data = dict(pairs)
    require(len(data) == len(pairs))
    return data


if __name__ == "__main__":
    try:
        raw = sys.stdin.buffer.read(4 * 1024 * 1024 + 1)
        require(len(raw) <= 4 * 1024 * 1024)
        verify(json.loads(raw, object_pairs_hook=unique), *sys.argv[1:])
    except (ValueError, KeyError, TypeError, IndexError, AttributeError, StopIteration, RecursionError, OverflowError):
        print("INCONCLUSIVE/RETRY_DIAG")
        sys.exit(1)
    print("EVIDENCE_COMPLETE")
