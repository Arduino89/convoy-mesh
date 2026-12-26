-- PostHog EU 330212 · query HogQL in sola lettura, eseguire un blocco alla volta.
-- UTC. Finestre di osservazione comuni, non un ordinamento causale tra dispositivi.
-- slotN è un ordinale locale per primo evento. Non rappresenta un telefono.
-- Q1
SELECT count() AS n, count(DISTINCT uuid) AS uniqueRows, count(DISTINCT (properties.session_id,properties.seq_no)) AS pairs, count(DISTINCT properties.session_id) AS sessions, sum(toInt(properties.rotation)) AS nRotations, sum(toInt(properties.linkDown)) AS nDown,max(toInt(properties.windowMs)) AS maxSpan FROM events WHERE event='cm_diag_p9_window'
 AND timestamp>=toDateTime('2026-12-25 23:50:00') AND timestamp<toDateTime('2026-12-26 00:12:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND toInt(properties.version_code)=51 AND properties.build_commit='067da528eb19fe2573b96caf14731cbe1f169609';

-- Q2
SELECT slotN, multiIf(t<235, '1-start',t<315,'2-trio',t<714,'3-wait',t<759,'4-reentry', '5-final') AS phase, count() AS n,
 countIf(peersNow=2 AND freshNow=2) AS full, countIf(peersNow=1 AND freshNow=1) AS one,
 countIf(peersNow=1 AND freshNow=0) AS gap, countIf(peersNow=1 AND freshNow=0 AND rx>0 AND tx>0) AS gapBoth,
 countIf(peersNow=0 AND coalesce(stop,0)=0) AS zero, countIf(peersNow=0 AND coalesce(stop,0)=0 AND gpsFresh>0) AS zeroGps,
 sum(coalesce(linkUp,0)) AS nlinkUp,
 sum(coalesce(admitted,0)) AS nadmitted,
 sum(coalesce(trioUp,0)) AS ntrioUp,
 sum(coalesce(relayUp,0)) AS nrelayUp,
 sum(coalesce(rotation,0)) AS nrotation,
 sum(coalesce(linkDown,0)) AS nlinkDown,
 sum(coalesce(peerDrop,0)) AS npeerDrop,
 sum(coalesce(socketLost,0)) AS nsocketLost,
 sum(coalesce(rejected,0)) AS nrejected,
 sum(coalesce(timeout,0)) AS ntimeout,
 sum(coalesce(inviteKept,0)) AS ninviteKept,
 sum(coalesce(admissionAttempt,0)) AS nadmissionAttempt,
 sum(coalesce(confirmed,0)) AS nconfirmed,
 sum(coalesce(sasShown,0)) AS nsasShown,
 sum(coalesce(create,0)) AS ncreate,
 sum(coalesce(dial,0)) AS ndial,
 sum(coalesce(discover,0)) AS ndiscover,
 sum(coalesce(socketOpen,0)) AS nsocketOpen,
 sum(coalesce(stop,0)) AS nstop
FROM (SELECT dense_rank() OVER (ORDER BY began) AS slotN, dateDiff('second',toDateTime('2026-12-25 23:55:00'),ts) AS t,
 m0 AS peersNow, m1 AS freshNow, m2 AS directNow, m3 AS gpsFresh, m4 AS gpsRejected, m5 AS gpsAgeMs, m6 AS directAgeMs, m7 AS rxAgeMs, m8 AS rx, m9 AS tx, m10 AS linkUp, m11 AS admitted, m12 AS trioUp, m13 AS relayUp, m14 AS linkDown, m15 AS peerDrop, m16 AS socketLost, m17 AS rejected, m18 AS timeout, m19 AS inviteKept, m20 AS admissionAttempt, m21 AS confirmed, m22 AS sasShown, m23 AS create, m24 AS dial, m25 AS discover, m26 AS socketOpen, m27 AS start, m28 AS stop, m29 AS retry, m30 AS rotation, m31 AS resumed, m32 AS elapsed_ms, m33 AS directUpdates
FROM (SELECT min(timestamp) OVER (PARTITION BY properties.session_id) AS began, timestamp AS ts,
 toInt(properties.peersNow) AS m0,
 toInt(properties.freshNow) AS m1,
 toInt(properties.directNow) AS m2,
 toInt(properties.gpsFresh) AS m3,
 toInt(properties.gpsRejected) AS m4,
 toInt(properties.gpsAgeMs) AS m5,
 toInt(properties.directAgeMs) AS m6,
 toInt(properties.rxAgeMs) AS m7,
 toInt(properties.rx) AS m8,
 toInt(properties.tx) AS m9,
 toInt(properties.linkUp) AS m10,
 toInt(properties.admitted) AS m11,
 toInt(properties.trioUp) AS m12,
 toInt(properties.relayUp) AS m13,
 toInt(properties.linkDown) AS m14,
 toInt(properties.peerDrop) AS m15,
 toInt(properties.socketLost) AS m16,
 toInt(properties.rejected) AS m17,
 toInt(properties.timeout) AS m18,
 toInt(properties.inviteKept) AS m19,
 toInt(properties.admissionAttempt) AS m20,
 toInt(properties.confirmed) AS m21,
 toInt(properties.sasShown) AS m22,
 toInt(properties.create) AS m23,
 toInt(properties.dial) AS m24,
 toInt(properties.discover) AS m25,
 toInt(properties.socketOpen) AS m26,
 toInt(properties.start) AS m27,
 toInt(properties.stop) AS m28,
 toInt(properties.retry) AS m29,
 toInt(properties.rotation) AS m30,
 toInt(properties.resumed) AS m31,
 toInt(properties.elapsed_ms) AS m32,
 toInt(properties.directUpdates) AS m33
FROM events WHERE event='cm_diag_p9_window'
 AND timestamp>=toDateTime('2026-12-25 23:50:00') AND timestamp<toDateTime('2026-12-26 00:12:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND toInt(properties.version_code)=51 AND properties.build_commit='067da528eb19fe2573b96caf14731cbe1f169609')) GROUP BY slotN, phase ORDER BY slotN, phase;

-- Q3
SELECT slotN,
 minIf(elapsed_ms, peerDrop>0) AS firstDropMs,
 minIf(elapsed_ms, rotation>0) AS rotationAtMs,
 countIf(rotation>0 AND linkDown>0 AND retry>0 AND discover>0 AND rx>0 AND tx>0) AS sameWindow,
 countIf(t>=315 AND t<714 AND peersNow=1 AND freshNow=0 AND directNow=0 AND rx>0 AND tx>0) AS gapNoSample,
 countIf(t>=315 AND t<714 AND peersNow=1 AND gpsRejected>0 AND coalesce(gpsFresh,0)=0) AS onlyRejectedWindows,
 countIf(t>=714 AND admitted>0 AND peersNow=2 AND freshNow=0 AND directNow=1) AS twoNotFresh,
 maxIf(directAgeMs,t>=714 AND admitted>0 AND peersNow=2) AS directAge,
 countIf(t>=714 AND admitted>0 AND peersNow=1 AND freshNow=1) AS briefLive,
 minIf(elapsed_ms,t>=714 AND linkDown>0) AS lastDownMs,
 minIf(elapsed_ms,t>=714 AND stop>0) AS stoppedMs,
 countIf(t>=759 AND coalesce(stop,0)=0 AND peersNow=0 AND gpsFresh>0 AND gpsAgeMs<=200 AND coalesce(rx,0)=0 AND directNow=0) AS finalGap,
 countIf(t>=759 AND (dial>0 OR socketOpen>0 OR linkUp>0)) AS lateDialOrLink
FROM (SELECT dense_rank() OVER (ORDER BY began) AS slotN, dateDiff('second',toDateTime('2026-12-25 23:55:00'),ts) AS t,
 m0 AS peersNow, m1 AS freshNow, m2 AS directNow, m3 AS gpsFresh, m4 AS gpsRejected, m5 AS gpsAgeMs, m6 AS directAgeMs, m7 AS rxAgeMs, m8 AS rx, m9 AS tx, m10 AS linkUp, m11 AS admitted, m12 AS trioUp, m13 AS relayUp, m14 AS linkDown, m15 AS peerDrop, m16 AS socketLost, m17 AS rejected, m18 AS timeout, m19 AS inviteKept, m20 AS admissionAttempt, m21 AS confirmed, m22 AS sasShown, m23 AS create, m24 AS dial, m25 AS discover, m26 AS socketOpen, m27 AS start, m28 AS stop, m29 AS retry, m30 AS rotation, m31 AS resumed, m32 AS elapsed_ms, m33 AS directUpdates
FROM (SELECT min(timestamp) OVER (PARTITION BY properties.session_id) AS began, timestamp AS ts,
 toInt(properties.peersNow) AS m0,
 toInt(properties.freshNow) AS m1,
 toInt(properties.directNow) AS m2,
 toInt(properties.gpsFresh) AS m3,
 toInt(properties.gpsRejected) AS m4,
 toInt(properties.gpsAgeMs) AS m5,
 toInt(properties.directAgeMs) AS m6,
 toInt(properties.rxAgeMs) AS m7,
 toInt(properties.rx) AS m8,
 toInt(properties.tx) AS m9,
 toInt(properties.linkUp) AS m10,
 toInt(properties.admitted) AS m11,
 toInt(properties.trioUp) AS m12,
 toInt(properties.relayUp) AS m13,
 toInt(properties.linkDown) AS m14,
 toInt(properties.peerDrop) AS m15,
 toInt(properties.socketLost) AS m16,
 toInt(properties.rejected) AS m17,
 toInt(properties.timeout) AS m18,
 toInt(properties.inviteKept) AS m19,
 toInt(properties.admissionAttempt) AS m20,
 toInt(properties.confirmed) AS m21,
 toInt(properties.sasShown) AS m22,
 toInt(properties.create) AS m23,
 toInt(properties.dial) AS m24,
 toInt(properties.discover) AS m25,
 toInt(properties.socketOpen) AS m26,
 toInt(properties.start) AS m27,
 toInt(properties.stop) AS m28,
 toInt(properties.retry) AS m29,
 toInt(properties.rotation) AS m30,
 toInt(properties.resumed) AS m31,
 toInt(properties.elapsed_ms) AS m32,
 toInt(properties.directUpdates) AS m33
FROM events WHERE event='cm_diag_p9_window'
 AND timestamp>=toDateTime('2026-12-25 23:50:00') AND timestamp<toDateTime('2026-12-26 00:12:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND toInt(properties.version_code)=51 AND properties.build_commit='067da528eb19fe2573b96caf14731cbe1f169609')) GROUP BY slotN ORDER BY slotN;

-- Q4
SELECT slotN, count() AS windows,
 sum(coalesce(m0,0)) AS nradioStart,
 sum(coalesce(m1,0)) AS ndiscover,
 sum(coalesce(m2,0)) AS ncreate,
 sum(coalesce(m3,0)) AS nformed,
 sum(coalesce(m4,0)) AS ndial,
 sum(coalesce(m5,0)) AS nsocketOpen,
 sum(coalesce(m6,0)) AS nrx,
 sum(coalesce(m7,0)) AS ntx,
 sum(coalesce(m8,0)) AS nlinkUp,
 sum(coalesce(m9,0)) AS nretry,
 sum(coalesce(m10,0)) AS ntimeout,
 sum(coalesce(m12,0)) AS nradioError,
 sum(coalesce(m15,0)) AS ndisabled,
 sum(coalesce(m16,0)) AS nrejected,
 sum(coalesce(m18,0)) AS nstop
FROM (SELECT dense_rank() OVER (ORDER BY began) AS slotN, *
 FROM (SELECT min(timestamp) OVER (PARTITION BY properties.session_id) AS began,
 dateDiff('second',toDateTime('2026-12-25 23:55:00'), timestamp) AS t,
 toInt(properties.radioStart) AS m0,
 toInt(properties.discover) AS m1,
 toInt(properties.create) AS m2,
 toInt(properties.formed) AS m3,
 toInt(properties.dial) AS m4,
 toInt(properties.socketOpen) AS m5,
 toInt(properties.rx) AS m6,
 toInt(properties.tx) AS m7,
 toInt(properties.linkUp) AS m8,
 toInt(properties.retry) AS m9,
 toInt(properties.timeout) AS m10,
 toInt(properties.radioError) AS m12,
 toInt(properties.disabled) AS m15,
 toInt(properties.rejected) AS m16,
 toInt(properties.stop) AS m18
 FROM events WHERE event='cm_diag_p9_window'
 AND timestamp>=toDateTime('2026-12-25 23:50:00') AND timestamp<toDateTime('2026-12-26 00:12:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND toInt(properties.version_code)=51 AND properties.build_commit='067da528eb19fe2573b96caf14731cbe1f169609'))
WHERE t>=759 GROUP BY slotN ORDER BY slotN;

-- Q5
SELECT slotN, count() AS windows,
 max(localConfirmMs) AS compareMs, max(postConfirmMs) AS afterCompareMs,
 countIf(confirmed>0 AND admitted>0) AS both,
 countIf(rotation>0 AND linkDown>0 AND retry>0) AS rotateAndRetry,
 countIf(socketLost>0 AND dial>0 AND socketOpen>0 AND create>0) AS dialThenCreateBin,
 countIf(rejected>0 AND linkDown>0) AS rejectedDown,
 countIf(linkDown>0 AND timeout>0) AS timeoutDown,
 countIf(linkDown>0 AND discover>0) AS searchDown,
 sum(coalesce(dial,0)) AS dialN, sum(coalesce(socketOpen,0)) AS openN,
 countIf(admitted>0 AND trioUp>0 AND peersNow=2 AND freshNow=0) AS admittedNoFresh
FROM (SELECT dense_rank() OVER (ORDER BY began) AS slotN, *
 FROM (SELECT min(timestamp) OVER (PARTITION BY properties.session_id) AS began,
 dateDiff('second',toDateTime('2026-12-25 23:55:00'), timestamp) AS t,
 toInt(properties.localConfirmMs) AS localConfirmMs,
 toInt(properties.postConfirmMs) AS postConfirmMs,
 toInt(properties.sasShown) AS sasShown,
 toInt(properties.confirmed) AS confirmed,
 toInt(properties.admitted) AS admitted,
 toInt(properties.trioUp) AS trioUp,
 toInt(properties.rotation) AS rotation,
 toInt(properties.socketLost) AS socketLost,
 toInt(properties.rejected) AS rejected,
 toInt(properties.linkDown) AS linkDown,
 toInt(properties.peerDrop) AS peerDrop,
 toInt(properties.timeout) AS timeout,
 toInt(properties.gpsFresh) AS gpsFresh,
 toInt(properties.discover) AS discover,
 toInt(properties.create) AS create,
 toInt(properties.formed) AS formed,
 toInt(properties.dial) AS dial,
 toInt(properties.socketOpen) AS socketOpen,
 toInt(properties.rx) AS rx,
 toInt(properties.tx) AS tx,
 toInt(properties.admissionAttempt) AS admissionAttempt,
 toInt(properties.inviteKept) AS inviteKept,
 toInt(properties.retry) AS retry,
 toInt(properties.peersNow) AS peersNow,
 toInt(properties.freshNow) AS freshNow
 FROM events WHERE event='cm_diag_p9_window'
 AND timestamp>=toDateTime('2026-12-25 23:50:00') AND timestamp<toDateTime('2026-12-26 00:12:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND toInt(properties.version_code)=51 AND properties.build_commit='067da528eb19fe2573b96caf14731cbe1f169609'))
WHERE t>=714 AND t<=759 GROUP BY slotN ORDER BY slotN;
