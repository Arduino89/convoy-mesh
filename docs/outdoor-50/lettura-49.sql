-- PostHog EU 330212, HogQL in sola lettura, progetto in UTC.
-- Le fasi distinguono le finestre precedenti allo Stop, lo Stop,
-- le due finestre delle perdite socket e le successive.
-- I conteggi per fase di sessioni e installazioni non sono additivi.
-- NULL indica che nessuna riga della fase espone la misura.
SELECT
  if(timestamp < toDateTime('2026-12-22 15:38:26'), '1',
    if(timestamp < toDateTime('2026-12-22 15:38:37'), '2',
      if(timestamp < toDateTime('2026-12-22 15:38:43'), '3', '4'))) AS fase,
  min(timestamp) AS inizio, max(timestamp) AS fine,
  count() AS finestre, uniqExact(uuid) AS finestre_distinte,
  uniqExact(properties.session_id) AS sessioni,
  uniqExact(properties.installation_id) AS installazioni,
  sum(toInt(properties.stop)) AS arresti,
  sum(toInt(properties.socketLost)) AS socket_persi,
  sum(toInt(properties.discover)) AS ricerche,
  sum(toInt(properties.create)) AS creazioni,
  sum(toInt(properties.dial)) AS chiamate,
  sum(toInt(properties.linkUp)) AS connessioni,
  sum(toInt(properties.rx)) AS ricezioni,
  sum(toInt(properties.formed)) AS gruppi_formati,
  sum(toInt(properties.timeout)) AS scadenze
FROM events
WHERE event = 'cm_diag_p9_window'
  AND timestamp >= toDateTime('2026-12-21 00:00:00')
  AND timestamp < toDateTime('2026-12-24 00:00:00')
  AND properties.transport = 'wifi_direct_p9'
  AND toInt(properties.version_code) = 49
  AND toInt(properties.protocol_version) = 9
GROUP BY fase
ORDER BY fase
