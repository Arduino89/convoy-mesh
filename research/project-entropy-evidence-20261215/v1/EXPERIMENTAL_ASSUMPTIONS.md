# Elenco delle Assunzioni Sperimentali (Project Entropy — Ricerca v1)

> **Avvertenza metodologica**: La corrispondenza dei digest SHA-256 certifica esclusivamente l'integrità dei file e la riproducibilità deterministica del simulatore numerico, **non** sostituisce il collaudo radio ed energetico su smartphone Android fisici.

## 1. Assunzioni sui Dati di Traiettoria e GNSS
1. **Assenza di tracce personali reali**: Non essendo autorizzato né presente nel repository alcun dataset GPS di utenti reali, tutte le traiettorie (`stationary`, `walking`, `cycling`, `driving`, `sharp_turns_stops`, `noisy_urban_gps`) sono generate sinteticamente tramite cinematica Gauss-Markov 2D con passo nominale $\Delta t = 5\,000\text{ ms}$ (allineato a `LocationFusionService` / `SharedOutingController`).
2. **Modello di errore GNSS**: Il rumore di misura è modellato come processo autoregressivo `AR(1)` ($\rho = 0,72$ ordinario; $\rho = 0,84$ con multipath impulsivo `5%` fino a $18\text{–}45\text{ m}$ nello scenario `noisy_urban_gps`), coerente con ricevitori GNSS L1 di smartphone in movimento.
3. **Quantizzazione nativa dell'app**: Le coordinate della baseline seguono la rappresentazione intera dell'applicazione (`latE7 = round(lat * 1e7)`, `lonE7 = round(lon * 1e7)`, risoluzione equatoriale $\approx 1,11\text{ cm}$; `accuracyDm = round(acc_m * 10)`).

## 2. Assunzioni sul Canale BLE (`ConvoyBleCodec v2` vs `CM-BLE-v3`)
1. **Vincolo PDU Legacy**: Payload Manufacturer Specific Data vincolato a `24 byte` netti (`27 B` AD structure + `2 B` Company ID `0xFFFF` entro i `31 B` Legacy Advertising BLE 4.x/5.x per massima compatibilità Android).
2. **Cadenza e duty cycle**: Cadenza di advertising allineata a `BleTxScheduler` (`5 s` in movimento, `10 s` stazionario) e duty-cycle di scansione a schermo spento (`2,2 s` attivo ogni `10,2 s` su filtri Samsung/Android 14+ Doze).
3. **Canale di perdita**: Modello Gilbert-Elliott a 2 stati tarato sui tassi medi di perdita pacchetto (`0%`, `15%`, `35%`, `60%`) per simulare fading correlato a raffiche, non semplice perdita i.i.d. bernoulliana.

## 3. Assunzioni sul Canale Wi-Fi Direct e Protocollo `SharedOutingWire` (Baseline P9 `+46`)
1. **Framing esatto del codice sorgente**: La baseline P9 replica fedelmente `SharedOutingWire.kt` e `SharedOutingLink.kt` del commit `58cf313` / `+46` (`7ba7cfd`): messaggi binari codificati in `Base64.NO_WRAP + '\n'` su socket TCP (`127.0.0.1` / `192.168.49.1:8988`), con overhead deterministico $\approx 4/3$ (+33,3%).
2. **Crittografia reale**: Tutte le firme ECDSA P-256 (`DER` 70–72 B in P9; `IEEE P1363` 64 B in P10), gli alberi di Merkle salati GGM e le cifrature `AES-256-GCM` sono eseguiti realmente tramite libreria `cryptography` (OpenSSL), senza mock crittografici.
3. **Topologia Live `+46`**: Nella sessione live Wi-Fi a 3 nodi si assume la topologia reale di Wi-Fi Direct (1 Group Owner + 2 Client connessi a stella; i messaggi tra i due Client transitano attraverso il relay `Routed.kt` sul GO, con fattore medio di attraversamento link pari a $1,33\text{ hop}$).
4. **Riconciliazione P9**: Il recupero storico P9 replica i 3 round-trip `Inventory` (hash `SHA-256` troncati/completi per punto) $\to$ `Request` $\to$ `Points` (ciascun punto accompagnato da `incarnation` UUID 16 B, `authorKey` X.509/SPKI o indice, e firma ECDSA DER individuale).

## 4. Assunzioni sul Modello Energetico Analitico
1. **Stime analitiche vs misure hardware**: I valori di potenza (`BLE TX/Scan ~5,1 mW` medi, `Wi-Fi Direct GO ~110 mW`, `Wi-Fi Client PSM ~37–55 mW`, `Wi-Fi TX/RX attivo ~240–280 mW`, `GNSS 5 s ~28 mW`, `CPU ARM attiva ~180 mW`) sono **stime parametriche di letteratura** derivate da profili Android `power_profile.xml` e letteratura accademica su chipset Qualcomm/Broadcom.
2. **Separazione byte vs energia**: Come imposto dal mandato (§7), il risparmio di byte non viene mai convertito linearmente in risparmio batteria: su Wi-Fi il consumo di mantenimento del beacon SoftAP del Group Owner domina rispetto ai millisecondi di airtime dei dati. Tutte le stime energetiche richiedono validazione fisica tramite `adb bugreport` / ` dumpsys batterystats` su smartphone reali.
