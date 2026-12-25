SELECT toInt(properties.version_code) AS version, toDate(timestamp) AS dayUTC,
 count() AS windows, uniqExact(uuid) AS uniqWindows, uniqExact(properties.session_id) AS sessions,
 countIf(toInt(properties.linked)=1) AS linkedWindows,
 max(toInt(properties.peersNow)) AS maxPeers, max(toInt(properties.freshNow)) AS maxFresh,
 countIf(toInt(properties.peersNow)=2) AS pairVisible,
 countIf(toInt(properties.peersNow)=2 AND toInt(properties.freshNow)=0) AS pairNoFresh,
 countIf(toInt(properties.linked)=1 AND toInt(properties.rx)>0 AND toInt(properties.freshNow)=0) AS linkedRxNoFresh,
 countIf(toInt(properties.gpsFresh)>0) AS gpsFreshWindows, sum(toInt(properties.trioUp)) AS trioCount
FROM events
WHERE event='cm_diag_p9_window' AND timestamp>=toDateTime('2026-12-21 00:00:00') AND timestamp<toDateTime('2026-12-25 01:24:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND (toInt(properties.version_code)=49 OR (toInt(properties.version_code)=50 AND properties.build_commit='70b32aedc891a67dfd83f768bcec9360deb6869f'))
GROUP BY version,dayUTC ORDER BY version,dayUTC LIMIT 20
