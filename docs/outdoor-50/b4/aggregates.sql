SELECT version, if(accepts>0, 'admitted', 'noAdmission') AS outcome, count() AS sessions, sum(n) AS windows,
 sum(s0) AS xadmissionAttempt,
 sum(s1) AS xcreate,
 sum(s2) AS xdiscover,
 sum(s3) AS xdial,
 sum(s4) AS xformed,
 sum(s5) AS xsocketOpen,
 sum(s6) AS xsasShown,
 sum(s7) AS xconfirmed,
 sum(accepts) AS xadmitted,
 sum(s9) AS xtimeout,
 sum(s10) AS xradioError,
 sum(s11) AS xconnectError,
 sum(s12) AS xstartError,
 sum(s13) AS xpermissionDenied,
 sum(s14) AS xrejected,
 sum(s15) AS xbusyRetry,
 sum(s16) AS xcleanupPending,
 sum(s17) AS xlinkUp
FROM (
 SELECT toInt(properties.version_code) AS version, properties.session_id AS localSession, count() AS n,
 sum(toInt(properties.admissionAttempt)) AS s0,
 sum(toInt(properties.create)) AS s1,
 sum(toInt(properties.discover)) AS s2,
 sum(toInt(properties.dial)) AS s3,
 sum(toInt(properties.formed)) AS s4,
 sum(toInt(properties.socketOpen)) AS s5,
 sum(toInt(properties.sasShown)) AS s6,
 sum(toInt(properties.confirmed)) AS s7,
 sum(toInt(properties.admitted)) AS accepts,
 sum(toInt(properties.timeout)) AS s9,
 sum(toInt(properties.radioError)) AS s10,
 sum(toInt(properties.connectError)) AS s11,
 sum(toInt(properties.startError)) AS s12,
 sum(toInt(properties.permissionDenied)) AS s13,
 sum(toInt(properties.rejected)) AS s14,
 sum(toInt(properties.busyRetry)) AS s15,
 sum(toInt(properties.cleanupPending)) AS s16,
 sum(toInt(properties.linkUp)) AS s17
 FROM events WHERE event='cm_diag_p9_window' AND timestamp>=toDateTime('2026-12-21 00:00:00') AND timestamp<toDateTime('2026-12-25 01:24:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND (toInt(properties.version_code)=49 OR (toInt(properties.version_code)=50 AND properties.build_commit='70b32aedc891a67dfd83f768bcec9360deb6869f'))
 GROUP BY version,localSession
) GROUP BY version,outcome ORDER BY version,outcome LIMIT 8;

SELECT multiIf(ct>0 AND ds>0,'both',ct>0,'creator',ds>0,'scanner','other') AS role, if(ad>0,'admitted','noAdmission') AS outcome,
 count() AS sessions, sum(att), sum(ct),sum(ds),sum(dl),sum(fm),sum(so),sum(sh),sum(ok),sum(ad),sum(tout),sum(ms)
FROM (SELECT properties.session_id AS localSession,
 sum(toInt(properties.admissionAttempt)) AS att,
 sum(toInt(properties.create)) AS ct,
 sum(toInt(properties.discover)) AS ds,
 sum(toInt(properties.dial)) AS dl,
 sum(toInt(properties.formed)) AS fm,
 sum(toInt(properties.socketOpen)) AS so,
 sum(toInt(properties.sasShown)) AS sh,
 sum(toInt(properties.confirmed)) AS ok,
 sum(toInt(properties.admitted)) AS ad,
 sum(toInt(properties.timeout)) AS tout,
 sum(toInt(properties.windowMs)) AS ms
 FROM events WHERE event='cm_diag_p9_window' AND timestamp>=toDateTime('2026-12-21 00:00:00') AND timestamp<toDateTime('2026-12-25 01:24:00')
 AND properties.transport='wifi_direct_p9' AND toInt(properties.protocol_version)=9
 AND toInt(properties.version_code)=50 AND properties.build_commit='70b32aedc891a67dfd83f768bcec9360deb6869f'
 GROUP BY localSession) GROUP BY role,outcome ORDER BY outcome,role LIMIT 8;
