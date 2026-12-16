# Dossier Tecnico R&D — Ottimizzazione Matematica e Teorico-Informazionale del Protocollo Convoy Mesh

**Data:** 15 dicembre 2026  
**Riferimento repository verificato:** `Arduino89/convoy-mesh`, ramo operativo attivo `experiment/wifi-direct-offline-lab-20261121` ([PR #10](https://github.com/Arduino89/convoy-mesh/pull/10), HEAD verificato `58cf313cb0768e52790650449e311e723698f858`, candidato Outdoor `+46` `7ba7cfd`, beta distribuita `+45` `dc298a3`, sonda isolata Aware LAB 2 `a400df0`)  
**Stato dell'applicazione operativa:** **100% invariata** (nessuna modifica a checkout operativo `/home/antigravity/Arduino89/convoy-mesh`, build, workflow, chiavi o infrastrutture PostHog; suite di simulazione completamente isolata in `/home/antigravity/convoy-mesh-rd-lab/benchmark/`).

> [!IMPORTANT]
> **Sintesi Esecutiva e Risposta alla Domanda Scientifica Centrale**  
> **Sì:** trasmettendo una rappresentazione matematica differenziale-cinematica nel dominio intero accoppiata a codifica entropica adattiva di Golomb-Rice (derivata dallo standard spaziale **CCSDS 121.0-B-3**), autenticazione multi-punto mediante **alberi di Merkle salati GGM** (1 firma ECDSA P-256 ogni 32 punti con multiproof logaritmici a conoscenza zero per il `floor` privacy) e riconciliazione d'insieme **1-RTT `HAVE_VECTOR` + Bitmap**, è possibile ridurre il traffico storico Wi-Fi Direct Ledger P9 del **94,5% – 96,8% in modalità strettamente lossless bit-per-bit (Classe 1: da 155,6 B/punto in `DATA` e 270,4 B/punto con inventario a 8,50 B/punto totali)** e del **95,8% – 97,5% in modalità funzionalmente lossless (Classe 2: 6,49 B/punto, errore massimo 6,75 cm $\ll 3,0\text{ m}$ di soglia fisica GNSS, 100% punti misurati autentici)**, abbattendo la latenza di sincronizzazione da **8,8–29,1 s a 0,37–1,36 s (-95%)** e il carico CPU crittografico di verifica del **96,9% (30×)**.  
> Sul canale **BLE Legacy Advertising (vincolo rigido 24 byte = 192 bit)**, la codifica a radice mista **`CM-BLE-v3`** impacchetta **3 punti storici per pacchetto** (preservando le rotture di `segment`, oggi perse), **2 delta storici auto-riparanti (FEC)** dentro ogni pacchetto `POS` live (dimezzando le lacune live anche sotto throttling Android a schermo spento al 5% di duty cycle) e una conferma selettiva **`BITMAP_ACK` a 64 pacchetti**, riducendo i pacchetti di catch-up a parità di punti del **76,8%** (o triplicando a **84 punti SED** la copertura nello stesso tempo, riducendo l'errore geometrico RMSE da **20,4–46,3 m a 1,5–1,8 m**).  
> **Avvertenza energetica fondamentale:** la sola riduzione dei byte riduce di appena lo **0,1% – 0,4%** il consumo orario totale se il Group Owner Wi-Fi Direct (~118 mW idle) o lo scanner BLE `LOW_LATENCY` foreground (~24 mW) restano accesi al 100% del tempo. Il vero guadagno energetico (**55% – 70% stimato sulla componente radio**) nasce dal fatto che comprimere di **31× – 41×** il recupero storico riduce il contatto Wi-Fi Direct a **< 0,5 s**, abilitando un'architettura **duty-cycled burst-and-sleep** (presenza continua su BLE a basso consumo + risveglio opportunistico Wi-Fi Direct sub-secondo).

---

## 1. Analisi Verificata dell'Architettura Attuale

L'ispezione del repository dimostra che `main` (`dd0a8e0`, luglio 2026, v0.3) è una base storica superata. Lo sviluppo effettivo risiede sul ramo `experiment/wifi-direct-offline-lab-20261121` ([PR #10](https://github.com/Arduino89/convoy-mesh/pull/10), [CONTINUITY.md](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/CONTINUITY.md), [README.md](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/README.md)), che integra due stack di trasporto offline distinti più una sonda sperimentale Wi-Fi Aware:

### 1.1 Stack A — Protocollo Outdoor BLE Advertising (`ConvoyBleCodec` v2)
Implementato in [convoy_ble_codec.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/ble/convoy_ble_codec.dart), [convoy_mesh_service.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/services/convoy_mesh_service.dart), [ble_tx_scheduler.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/ble/ble_tx_scheduler.dart), [ConvoyBleAdvertiser.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyBleAdvertiser.kt) e [ConvoyBleScanner.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyBleScanner.kt).

* **Vincolo fisico e MAC BLE:** utilizza Legacy Advertising non-connectable (`ADVERTISE_MODE_BALANCED` ~250 ms, `ADVERTISE_TX_POWER_MEDIUM`). Il PDU Legacy ha un tetto rigido di **31 byte**: 3 B di AD Flags + 4 B di intestazione Manufacturer Specific Data (`Company ID = 0x0C0A`) lasciano **esattamente 24 byte (192 bit)** massimi per il payload Convoy (`require(payload.size <= 24)` in [ConvoyBleAdvertiser.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyBleAdvertiser.kt#L38)). A livello fisico 1M PHY, ogni evento di advertising aggiunge 23 B di framing Link Layer per canale su 3 canali primari (37, 38, 39) = **135–141 B sull'aria per evento** (~1,1 ms TX ripetuto 4 volte/s).
* **Struttura attuale dei pacchetti (max 24 B):**
  * **Header fisso da 10 B (80 bit = 41,7%–100% del payload applicativo):** `magic "CM"` (`0x43 0x4D`, 2 B), `version` (`0x02`, 1 B), `flags` (1 B, 4 bit inutilizzati), `userId` (`uint32 LE`, 4 B), `seq` (`uint16 LE`, 2 B).
  * `PING`: **10 B** (100% header). Inviato ogni 5 s in assenza di fix GPS fresco.
  * `NAME`: **11–23 B** (`10 B hdr + 1 B len + ≤12 B UTF-8`, troncato a 10 rune in `ConvoyMeshService`). Inviato ogni 30 s, **sottraendo uno slot al `POS` live** perché nome e coordinate non entrano insieme nei 24 B.
  * `POS` (live): **22 B** (`10 B hdr + 4 B latE7 + 4 B lonE7 + 2 B accuracyDm + 1 B tag 0xA3 + 1 B fixAgeSeconds`). Restano 2 B inutilizzati. TTL radio adattato alla freschezza residua (`15 - 2 - fixAge` s).
  * `HISTORY` (recupero): **22 B** (`10 B hdr + 10 B fix + 2 B historyAgeSeconds`), **1 solo punto per pacchetto**.
  * `HISTORY_ACK`: **16 B** (`10 B hdr + 4 B ackTargetUserId + 2 B ackHistorySeq`), **1 solo punto confermato per singolo destinatario per pacchetto**.
* **Cadenza, storico e limiti strutturali BLE:**
  * Tick scheduler a 1 s: priorità assoluta a `POS`/`NAME`/`PING` ogni 5 s; `HISTORY` e `HISTORY_ACK` si alternano negli slot liberi con passo minimo di 2 s ciascuno, retry a 4 s, massimo 4 tentativi.
  * Al rientro dopo disconnessione (`30 s < gap ≤ 90 min`), `selectHistoryCatchupPoints` ([convoy_mesh_service.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/services/convoy_mesh_service.dart#L949-L972)) seleziona al massimo **28 punti mediante sottocampionamento uniforme per indice** (ignorando la geometria delle curve e sprecando campioni vicino alle soste) e **perde completamente l'informazione di `segment`**, impedendo al ricevente di distinguere con certezza un segmento continuo da un buco GPS interno.
  * A **schermo spento**, Android riduce la scansione BLE anche sotto Foreground Service a un duty cycle ~5% (`finestra ≈ 512 ms` ogni `10,24 s`): poiché ogni `HISTORY` resta in aria solo 2 s prima di essere sovrascritto dal successivo, la probabilità di intersezione per singolo tentativo crolla a ~24,5%.

### 1.2 Stack B — Protocollo Wi-Fi Direct Shared Outing: Ledger P9 (`+45` / `+46`)
Implementato in [SharedOutingWire.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingWire.kt), [SharedOutingLink.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingLink.kt), [SharedOutingReplica.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingReplica.kt), [SharedOutingAuthority.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingAuthority.kt), [SharedOutingRoom.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingRoom.kt) e [shared_outing_controller.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/ledger/shared_outing_controller.dart).

* **Trasporto e cifratura:** socket TCP (porta `41072`) sul gruppo Wi-Fi Direct; in `+46` il Group Owner accetta fino a 2 client simultanei e instrada un tunnel P9 end-to-end cifrato fra i due client (`tunnel = 16`, +22 B binari per salto). Cifratura di sessione **AES-256-GCM** con ECDH P-256 effimero commit/reveal, verifica SAS a 6 cifre all'ammissione, chiavi direzionali e **nonce implicito a 12 B** (ottima scelta già presente).
* **Inefficienza #1 — Codifica testuale Base64 su stream TCP binario:** in [shared_outing_controller.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/ledger/shared_outing_controller.dart#L989), ogni frame binario cifrato viene convertito in **ASCII Base64 terminato da `\n`**, gonfiando **tutto** il traffico di **+33,33% (+1 B)** senza alcun beneficio su un socket TCP 8-bit clean.
* **Inefficienza #2 — Struttura ridondante e firma ECDSA DER per singolo punto (`116 B` binari / `155,6 B` Base64):** in [SharedOutingReplica.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingReplica.kt#L26-L43), ciascun `SharedOutingPoint` trasmette:
  * `incarnation` (**16 B** UUID ripetuto identico su tutti i 32 punti della pagina!);
  * `id` (**4 B** `int32`, contiguo nel 99,9% dei casi), `segment` (**4 B** `int32`, quasi sempre costante), `timeMs` (**8 B** `int64` epoch ms assoluto anziché $\Delta t \approx 5000\text{ ms}$);
  * `latE7` (**4 B** `int32`), `lonE7` (**4 B** `int32`), `accuracyDm` (**2 B** `uint16`);
  * `signature` (**2 B lunghezza + 70–72 B firma ECDSA P-256 ASN.1 DER = 72–74 B**, pari al **63,8% dell'intero punto**!). Nella sonda `SharedOutingLoadProbe` del repository (20 autori × 8 ore = 109.440 punti altrui), la sola verifica di 109.440 firme ECDSA richiede **~136 secondi di CPU su OpenJDK 21 desktop** (equivalenti a oltre 40–90 s di core ARM attivo su smartphone).
* **Inefficienza #3 — Protocollo di inventario a 3 RTT con digest SHA-256 per singolo ID:** in [SharedOutingLink.kt](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingLink.kt#L334-L415), per ogni pagina da 32 punti in cui manca anche un solo punto:
  1. `summary` (74 B chiari → **125 B** Base64, con `author` da 32 B ripetuto a ogni frame per un gruppo di massimo 20 membri!);
  2. `listRequest` (**25 B** Base64);
  3. `inventory` (`34 + 32 × 36 B = 1.186 B` chiari → **1.605 B** Base64: invia 32 hash SHA-256 da 32 B solo per gestire il caso patologico di equivocazione bizantina dello stesso ID!);
  4. `want` (ri-trasmette indietro i medesimi `k × 36 B` → fino a **1.605 B** Base64!);
  5. `data` (fino a **5.021 B** Base64) + `ack` (**29 B** Base64).  
  **Totale per pagina nuova da 32 punti:** **8.410 B sul cavo (262,8 B/punto)** di cui **3.389 B (40,3%) di puro controllo** e **3 RTT completi sequenziali** (una sola pagina `pendingOffer` in volo per direzione!). Con il 15% di lacune sparse su 10 autori, l'overhead di sincronizzazione esplode al **71,2%** del traffico totale.
* **Inefficienza #4 — Pulse live stazionario (`pulse` + `live` ogni 5 s):** dalla `+45`, anche quando l'utente è fermo allo stesso ancoraggio filtrato, ogni 5 s il telefono genera un nuovo ID effimero `++liveId`, calcola una **nuova firma ECDSA P-256 da 72 B** e ritrasmette l'intero record da **142 B binari (193 B Base64)** su ogni link attivo solo per aggiornare `sourceAge`.

### 1.3 Acquisizione GNSS e Separazione Misurato vs Stimato
In [location_fusion_service.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/services/location_fusion_service.dart) e [pedestrian_position_estimator.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/location/pedestrian_position_estimator.dart):
* Cadenza richiesta: **5 s** (`4,5 s` in LAB). Freschezza live: **≤ 15 s** (scadenza hard P9: **RTT ≤ 5 s**, **età totale ≤ 30 s**).
* Il writer storico ammette solo punti con `accuracyM ≤ 50 m` (80 m in BLE) e passo spaziale `distance ≥ minStepForTrack(acc) = max(4.0 m, 0.40 * acc)` ([gps_pedestrian_filter.dart](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/ConvoyMeshApp/lib/location/gps_pedestrian_filter.dart#L269-L271)). Durante le soste (`anchored`) non vengono scritti vertici fittizi nella traccia. Nessuna posizione provvisoria o interpolata viene mai spacciata per misura GNSS reale.

### 1.4 Tabella Sintetica Campi Indispensabili vs Ridondanti/Ricostruibili

| Campo / Struttura | Dimensione Attuale (P9 / BLE) | Natura Informazionale | Azione Matematica Dimostrata |
|---|---|---|---|
| Framing Base64 + `\n` su TCP | +33,3% su tutto P9 | **100% ridondante** (TCP è 8-bit clean) | Sostituire con prefisso binario `uint16` (`2 B`): **-25,0% immediato su tutti i byte wire**. |
| `author` SHA-256 per frame P9 | 32 B (256 bit) | **Ridondante nel contatto** (`maxMembers = 20`) | Indice canonico `0..19` derivato dall'`authority.bundle` già concordato (`1 B`, 5 bit): **-31 B/frame**. |
| `incarnation` UUID per punto P9 | 16 B × 32 pt = 512 B/pag | **Costante intra-processo** | Tabella d'incarnazione per blocco/sessione (`1 B` indice): **-511 B/pagina (-99,8%)**. |
| Firma ECDSA DER per punto P9 | 74 B × 32 pt = 2.368 B/pag | **Sovra-autenticato** | P1363 raw (`64 B`) + **Albero di Merkle salato GGM su blocco da 32 pt**: **64 B + 16 B seed = 80 B/pagina (-96,6%)**. |
| `inventory` + `want` SHA-256/pt | fino a 2.406 B bin / pag | **Ridondante al 99,99%** (serve solo su conflitti ID) | `HAVE_VECTOR` 1-RTT (`contigPrefixId` + `tailBitmap64` + flag `disputed`): **da 3.210 B B64 a ~21 B/autore (-99%)**. |
| `id` (4 B) e `segment` (4 B) | 8 B/punto | **Monotono / costante a tratti** | Flag di blocco a 2 bit (`allContigId`, `allSameSeg`) + Rice sui rari salti: **~0,07 bit/punto**. |
| `timeMs` (`int64` epoch ms) | 8 B/punto (64 bit) | **Quasi-periodico** ($\Delta t \approx 5000 \pm 60\text{ ms}$) | Ancora di blocco + residuo $\Delta t - 5000$ in Golomb-Rice: **~9,5 bit/pt (lossless 1 ms)** o **~3,1 bit/pt (100 ms)**. |
| `latE7`, `lonE7` (`2 × int32`) | 8 B/punto (64 bit) | **Correlato cinematicamente + ~8,8 bit rumore termico** | Predittore causale $\Delta^1/\Delta^2$ + Golomb-Rice: **~24 bit/pt (E7 lossless)** o **~16,5 bit/pt (E6 11 cm)**. |
| `accuracyDm` (`uint16`) | 2 B/punto (16 bit) | **Lento e sovra-risolto** (soglie discrete UI/filtro) | $\Delta\text{acc}$ Rice (**~4,8 bit/pt lossless**) o LUT logaritmica 5-bit esatta sulle soglie (**~2,1 bit/pt**). |
| BLE Magic `"CM"` + `ver` + `flags` + `0xA3` | 6 B su 24 B (25%) | **Parzialmente ridondante** col Company ID `0x0C0A` | Header compatto a 56 bit (`1 B guard + 3b type + 13b seq + 32b userId`) + Mixed-Radix senza tag `0xA3`. |

---

## 2. Limite Teorico di Compressione Raggiungibile

### 2.1 Formulazione Teorico-Informazionale e Rumore Fisico GNSS
Sia $X_t = (\text{id}_t, s_t, \tau_t, \phi_t, \lambda_t, a_t)$ la tupla canonica emessa al passo $t$. Per la regola della catena di Shannon, su un blocco di $B$ punti di un autore dato il contesto condiviso $\mathcal{C}$ (`scope`, `authority`, `incarnation`):

$$H(X_{1:B} \mid \mathcal{C}) = H(X_1 \mid \mathcal{C}) + \sum_{t=2}^{B} H(X_t \mid X_{1:t-1}, \mathcal{C})$$

Un risultato fisico cruciale governa la geolocalizzazione GNSS su smartphone: l'errore di misura $\epsilon_t \sim \mathcal{N}(0, \sigma_{\text{GNSS}}^2)$ ha deviazione standard $\sigma_{\text{GNSS}} \in [3,0\text{ m}, 15,0\text{ m}]$, mentre la griglia `E7` ($10^{-7}\text{ gradi} \approx 1,11\text{ cm}$) ha passo di quantizzazione $\delta_{E7} \approx 0,0111\text{ m}$. L'entropia differenziale discretizzata della sola componente di rumore bianco gaussiano per coordinata è:

$$H_{\text{noise}}(\delta) \approx \frac{1}{2}\log_2\!\left(\frac{2\pi e \,\sigma_{\text{noise}}^2}{\delta^2}\right)$$

Per una componente incoerente anche modesta $\sigma_{\text{noise}} \approx 1,2\text{ m}$ ($\approx 108$ unità `E7`), gli ultimi **$\approx 8,8$ bit di ciascuna coordinata `E7` ($\approx 17,6$ bit/punto) e gli ultimi $\approx 6,6$ bit del timestamp al millisecondo ($\sigma_j \approx 42\text{ ms}$) sono entropia fisica incomprimibile (rumore termico/multipath e jitter di scheduling OS)**, priva di significato geodetico o funzionale.

### 2.2 Distinzione Rigorosa delle Tre Classi di Compressione e Pavimento Crittografico
Nel protocollo multi-hop P9/P10 ogni pagina da $B=32$ punti richiede un tag AEAD da 128 bit ($4,0\text{ bit/pt}$) e una prova crittografica d'origine non falsificabile da relay intermedi (firma ECDSA P-256 a 512 bit = $16,0\text{ bit/pt}$), fissando un **pavimento crittografico incomprimibile di $20,0\text{ bit/punto}$ ($2,50\text{ B/punto}$)** per $B=32$.

1. **Classe 1 — Compressione Strettamente Lossless ($D = 0$ bit-per-bit sulla tupla canonica `E7` / `1 ms`):**
   * Limite di Shannon sorgente $H_{\text{Class 1}}$ (misurato con stimatore parametrico di Laplace anti-bias su 7 regimi cinematici in [`results_theoretical_bounds.csv`](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_theoretical_bounds.csv)): **`38,2 – 41,4 bit/punto`** in movimento ordinario (`walking`, `sharp_turns`, `bicycle`, `automobile`), **`13,9 bit/punto`** da fermo, **`49,1 bit/punto`** con GPS molto rumoroso.
   * Limite teorico totale incluso pavimento crittografico ($B=32$): **`58,2 – 61,4 bit/punto` (`7,28 – 7,68 B/punto`)**.
   * **Risultato raggiunto da `CM-P10-Lossless` (`C7`):** **`65,4 – 68,6 bit/punto` (`8,17 – 8,57 B/punto`)**, a soli **~8,1 bit/punto (`1,01 B/pt`, inclusi 4 bit/pt di seme privacy GGM e header di frame)** dall'ottimo teorico assoluto!
2. **Classe 2 — Compressione con Perdita Numerica ma Senza Perdita Funzionale Dimostrabile ($D_{\text{func}} = 0$, 100% punti misurati):**
   * Quantizzazione canonica **pre-firma** a `E6` ($10^{-6}\text{ gradi}$: errore massimo planimetrico nel caso peggiore $\epsilon_{\max} = \frac{1}{2}\sqrt{0,1112^2 + 0,0766^2} = \mathbf{0,0675\text{ m} = 6,75\text{ cm}}$ a $46,5^\circ\text{N}$, ossia **$< 2,25\%$** del pavimento minimo di incertezza GNSS di $3,0\text{ m}$ e **$< 1,7\%$** del passo minimo traccia di $4,0\text{ m}$), tempo a **`100 ms`** ($|\Delta \tau| \le 50\text{ ms} = 0,17\%$ della finestra live di $30\text{ s}$) e accuratezza su **LUT monotona ceiling-safe a 32 livelli (5 bit)** che conserva **esattamente** tutte le soglie decisionali del codice Convoy (`5,0 m`, `10,0 m`, `15,0 m`, `25,0 m`, `50,0 m`, `80,0 m`, `100,0 m`, `120,0 m`).
   * Limite teorico sorgente $H_{\text{Class 2}}$: **`22,1 – 25,3 bit/punto`** (`+20,0 b/pt` crypto = **`42,1 – 45,3 bit/punto` = `5,26 – 5,66 B/punto`**).
   * **Risultato raggiunto da `CM-P10-FuncLossless` (`C9`):** **`49,5 – 52,9 bit/punto` (`6,19 – 6,61 B/punto`)** — **24,0× più compatto di `DATA` P9** con **zero punti sintetici o stimati**.
3. **Classe 3 — Semplificazione Spazio-Temporale e Ricostruzione Cinematica ($D_{\text{SED}} \le \tau$, punti omessi marcati `isEstimated = true`):**
   * Trasmette solo i vertici misurati indispensabili a mantenere la *Synchronized Euclidean Distance* entro $\tau = 2,0\text{ m}$ (e deriva temporale uniforme $\le 1,0\text{ s}$); il ricevente ricostruisce gli stati intermedi marcandoli **obbligatoriamente** con `state = ESTIMATED` (tratteggio/stile distinto, mai confusi con misure GNSS).
   * Limite teorico sorgente $R(D \le 2\text{ m})$: **`12,2 – 20,1 bit/punto`** in movimento (**`32,2 – 40,1 bit/pt`** con crypto su pagine da 32 punti originali, o **`22 – 28 bit/pt`** impacchettando 32 ancore sopravvissute per blocco Merkle).

---

## 3. Tecnologie Investigate, Fonti Scientifiche e Tecniche Scartate

Ogni famiglia richiesta dal mandato è stata analizzata matematicamente, confrontata con la letteratura scientifica/industriale e sottoposta a verifica sperimentale in [`codecs_point_and_batch.py`](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/codecs_point_and_batch.py) e [`protocol_sim.py`](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/protocol_sim.py).

### 3.1 Tecniche Adottate e Fonti di Riferimento
1. **Predizione Cinematica Causale a Commutazione di Regime ($\Delta^1 / \Delta^2$) [ Robotica / Navigazione / Videogiochi Multiplayer ]:**
   * *Fonti:* IEEE Std 1278.1-2012 (*Distributed Interactive Simulation — Dead Reckoning DRM RVW/FPB*); Y. Bernier, *"Latency Compensating Methods in Client/Server In-game Protocol Design and Optimization"* (Valve Source Engine).
   * *Risultato matematico originale:* un predittore lineare a velocità costante $\hat{x}_t = x_{t-1} + \lfloor\frac{\Delta t_t}{\Delta t_{t-1}}(x_{t-1}-x_{t-2})\rceil$ abbatte l'entropia in bici/auto di **5,6–6,9 bit/punto**, ma in sosta o sotto rumore bianco $x_t = x_0 + \epsilon_t$ **triplica la varianza del residuo** ($\text{Var}(\epsilon_t - 2\epsilon_{t-1} + \epsilon_{t-2}) = 6\sigma^2$ contro $\text{Var}(\epsilon_t - \epsilon_{t-1}) = 2\sigma^2$, aggiungendo $+1,58\text{ bit/punto}$!). Il nostro **predittore causale velocity-gated** commuta automaticamente tra $\Delta^2$ e $\Delta^1$ verificando $\|\Delta x_{t-1}\| > 1,35 \cdot a_{t-1}$ sui soli campioni già decodificati (**0 bit di segnalazione sul cavo**, reversibilità intera esatta).
2. **Codifica Entropica Adattiva di Golomb-Rice a Escape Limitato [ Telemetria Aerospaziale / Satellitare ]:**
   * *Fonti:* **CCSDS 121.0-B-3** (*Lossless Data Compression*, Blue Book, NASA/ESA, 2020); R. G. Gallager & D. C. Van Voorhis, *"Optimal source codes for geometrically distributed integer alphabets"*, IEEE Trans. Inf. Theory, 1975.
   * *Perché batte Huffman e rANS sui blocchi da 32 punti:* i residui di predizione GNSS seguono una distribuzione laplaciana bilatera discreta, per la quale i codici di Golomb-Rice (dopo mappatura ZigZag) sono **ottimali**, richiedono **0 tabelle in RAM**, soli **3–5 bit di parametro $k$ per blocco** e un escape limitato (`MAX_RICE_Q = 24`) che impedisce qualsiasi esplosione unaria su outlier GPS improvvisi.
3. **Alberi di Merkle Salati con Derivazione GGM e Multiproof di Suffisso [ Crittografia Applicata / Sistemi Distribuiti ]:**
   * *Fonti:* R. C. Merkle (CRYPTO 1987); O. Goldreich, S. Goldwasser, S. Micali, *"How to Construct Random Functions"*, JACM 1986; RFC 6962 (*Certificate Transparency Merkle Audit Proofs*); curve ellittiche **SEC1 v2.0** (compressione algebrica del punto $(x, \text{sign}(y))$ su `secp256r1`: chiave pubblica da **91 B SPKI → 33 B**, **-63,7%**) e **IEEE Std 1363** (firma ECDSA `(r || s)` da **74 B DER → 64 B**, Compatibile con Android Keystore).
   * *Perché risolve sicurezza, CPU e privacy del `floor`:* firmando la radice di un albero binario di profondità 5 ($B=32$), una pagina completa richiede **0 hash fratelli** e **1 sola verifica ECDSA anziché 32 (-96,9% CPU)**. Quando un nuovo membro entra senza consenso allo storico pregresso (`id >= floor`), il mittente invia solo il suffisso `[floor..32]` accompagnato da **al massimo $\lceil\log_2 32\rceil = 5$ hash fratelli sinistri**; poiché ogni foglia $i$ è accecata con un sale a 128 bit $\text{HMAC}(\text{seed}, i)_{0..15}$ rivelato solo per le foglie autorizzate, gli hash fratelli pre-`floor` sono **crittograficamente indistinguibili da stringhe casuali** (impossibile fare brute-force sulle coordinate pre-ammissione!).
4. **Riconciliazione d'Insieme 1-RTT (`HAVE_VECTOR` + Bitmap + Riparazione a Blocco Intero) [ Reti DTN / Local-First Sync ]:**
   * *Fonti:* A. Meyer, *"Range-Based Set Reconciliation"*, IEEE SRDS 2023 (`arXiv:2212.13567`); D. Hoyte, *Negentropy Protocol*; P. Elias (1974) & R. M. Fano (1971), *Elias-Fano quasi-succinct monotone encoding*.
   * *Scoperta chiave:* poiché un intero blocco compresso da 32 punti in `CM-P10` pesa appena **160–210 B** (meno di **7 hash SHA-256 da 32 B**!), su lacune sparse conviene identificare i punti mancanti in 1 RTT con un `HAVE_VECTOR` compatto (`21 B/autore`) + bitmap compatta (`64 B/autore` per 512 ID) e trasmettere direttamente il blocco compresso completo (che il ricevente verifica con 0 hash di multiproof!), ricorrendo a RBSR / digest brevi a 64 bit **esclusivamente** quando il bit locale `hasDisputedVariant == 1`.
5. **Bit-Packing a Radice Mista + Finestra Rolling FEC + Semplificazione SED [ Comunicazioni Marittime AIS / LoRa / Sensori IoT ]:**
   * *Fonti:* **ITU-R M.1371-6** (*AIS VHF 168-bit single-slot position report*); **Meshtastic** LoRa Position Protobuf (`precision_bits` & Smart Broadcast); J. Muckell et al., *"Compression of trajectory data: a comprehensive evaluation and new approach (SQUISH-E)"*, GeoInformatica, 2014; N. Meratnia & R. A. de By (EDBT 2004, *Synchronized Euclidean Distance*).

### 3.2 Tecniche Scartate con Motivazione Matematica e Controprova Sperimentale

> [!WARNING]
> **Non confondere una formula apparentemente compatta con una reale riduzione di bit.** Le cinque tecniche seguenti sono state implementate, eseguite sullo stesso dataset e **scartate** sulla base di controesempi matematici e misure riproducibili.

| Tecnica Investigata | Costo Misurato (`walking` / `car`) | Motivo Matematico e Sperimentale dello Scarto |
|---|---|---|
| **1. Curve di Hilbert ($H_{32}$) e Morton (Z-Order) 1D** (`C4`, `C5`) | `74,9 – 81,5 bit/pt` (**+10,2% / +19,3%** peggio di `CM-P10-Lossless` `68,0 – 68,6 b/pt`) | Una biiezione $2\text{D} \leftrightarrow 1\text{D}$ conserva l'entropia congiunta $H(X,Y)=H(h)$, **distrugge la linearità vettoriale della velocità 2D** (rendendo impossibile la predizione cinematica $\Delta^2$) e introduce salti discontinui fino a $2^{2k}$ bit quando una passeggiata di 11 cm attraversa una frontiera di quadrante diadico. +55% carico CPU. **Scartata.** |
| **2. Compressione Serie Temporali Float64 XOR (Gorilla / Chimp)** (`C3`) | `134,1 – 143,1 bit/pt` (**+97%**, quasi 2× peggio di `CM-P10-Lossless`) | *Pelkonen et al., VLDB 2015*: ottima su metriche decimali con molti zeri finali di mantissa IEEE-754, ma disastrosa su coordinate geografiche `float64` (`lat/1e7`), i cui 35–38 bit meno significativi di mantissa non sono mai nulli (`trailing_zeros ≈ 0`). **Scartata.** |
| **3. Dizionari Generici LZ77 / Deflate (`zlib -9` / Zstd su micro-blocchi)** (`C2`) | `143,5 – 150,9 bit/pt` (**2,11×** più grande di `CM-P10-Lossless`; **espande** i pacchetti singoli) | LZ77 opera su byte allineati e non cattura né i riporti aritmetici tra byte di interi a 32/64 bit né la cinematica 2D; su blocchi da 32 punti l'overhead dell'albero dinamico di Huffman domina. **Scartata.** |
| **4. Curve di Bézier Cubiche / Polinomi / Curve Algebriche Piane** (`C11`) | `46,2 – 51,8 bit/pt`, ma **errore max `33,2 m` (`walking`), `133,6 m` (`sudden_stops`), `412,2 m` (`car`)** | Poiché `LocationFusionService` omette già i punti durante le soste (`minStepForTrack`), una parametrizzazione polinomiale uniforme per indice soffre di oscillazioni di Runge/overshoot alle discontinuità di velocità e trasforma l'81% delle misure reali in stime sintetiche, risparmiando solo ~5 bit/pt rispetto a `C9` (che ha errore `0,067 m` e 100% punti misurati!). Le curve algebriche implicite $P(x,y)=0$ mancano inoltre di parametrizzazione temporale e sono mal condizionate. **Scartata.** |
| **5. Sistema di Riferimento Relativo a un Altro Utente / Capogruppo** (`Exp. 6`) | Risparmio ideale: soli **`2,55 bit/pt`** (`26,89` vs `29,45 b/pt`), ma **19,7% punti indecodificabili** con 20% loss del leader e **100% collasso su `withdraw()`** | I telefoni Android campionano il GPS su fasi asincrone (`0..4,9 s`) e hanno rumore multipath indipendente ($\text{Var}(X^{(u)}-X^{(v)}) = 2\sigma^2$). L'accoppiamento inter-autore viola l'indipendenza alla perdita pacchetti e rende indecodificabile la traccia di B se A revoca il consenso o non è sincronizzato. **Scartata.** |
| **6. rANS Statico Multi-Prior su Micro-Blocchi da 32 pt** (`C8`) | `72,1 bit/pt` (**+6,0% più grande** e **2,5× più lento** di Golomb-Rice `C7` `68,0 b/pt`) | *Duda, 2013*: su $N \to \infty$ rANS guadagna ~0,06 bit/simbolo su Rice, ma su pagine atomiche da 32 punti lo svuotamento dello stato finale a 32 bit per ciascuno dei 4 flussi (`4 × 4 B + header = 24 B = +6,0 bit/pt`) supera il guadagno entropico! Valido solo per archivi monolitici offline ($B \ge 512$), **scartato per i frame radio da 32 punti a favore di CCSDS Golomb-Rice**. |

---

## 4. Risultati Riproducibili dei Benchmark

La suite sperimentale è completamente isolata dal codice dell'app in `/home/antigravity/convoy-mesh-rd-lab/benchmark/`:
* Generatore cinematico e canale RF: [scenarios.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/scenarios.py) (7 scenari: `stationary`, `walking`, `sharp_turns`, `sudden_stops`, `bicycle`, `automobile`, `noisy_gps`, più convoglio multi-utente asincrono a 10 escursionisti; *nota: nel repository Git non esistono tracce GPS personali reali per preciso vincolo del contratto privacy [diagnostic-study-contract.md](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/docs/diagnostic-study-contract.md)*).
* Implementazione bit-exact round-trip dei 13 codec + crittografia OpenSSL P-256 / Merkle GGM / AES-256-GCM: [codecs_point_and_batch.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/codecs_point_and_batch.py).
* Simulatore discreto BLE (foreground + screen-off 5% duty, canale bursty Gilbert-Elliott) e Wi-Fi Direct P9/P10 (live + riconciliazione H1–H5 + scalabilità 3..50 + modello energetico): [protocol_sim.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/protocol_sim.py) e [run_all_benchmarks.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/run_all_benchmarks.py).

**Comando di riproduzione esatta (`SEED = 20261215`, tempo di esecuzione ~7,5 s su Python 3.12):**
```bash
python3 -B /home/antigravity/convoy-mesh-rd-lab/benchmark/run_all_benchmarks.py
```

**Impronte SHA-256 degli artefatti CSV generati ([results_summary.json](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_summary.json)):**
* [results_theoretical_bounds.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_theoretical_bounds.csv): `aec423a08d4b672b12af6d818c1103220134d1d454ff10f814f9b7aec3dcec72`
* [results_batch_codecs.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_batch_codecs.csv): `7bc95d8a0b3d2425dede4c82e11a04f1453f4605e177102c539cf687cf54a753`
* [results_ble_live_and_catchup.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_ble_live_and_catchup.csv): `2d1ea2087ad930a7e4c81cc3595bc7b48eb31b7ceab1832e95c41f46957e632e`
* [results_wifi_live.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_wifi_live.csv): `5512d5ccab5aa924ce76579b91c4f7820a1fbf949a8069d9a37e5ea5127dc354`
* [results_wifi_history_sync.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_wifi_history_sync.csv): `3ca56e76a54d258b8f975db0c8c7d44df90e80bb3b46aae866accff2e6f683cb`
* [results_scalability.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_scalability.csv): `2a7c2f6f4698460d5b17fdbfb834b0265bb791b2fc573fe2afe4276eeb03c5a3`

### 4.1 Prestazioni Misurate dei Codec di Blocco (Pagine da 32 Punti, Cifrate AES-256-GCM e Firmate ECDSA P-256)
*Valori **misurati [M]** su stream binari reali codificati, cifrati, decifrati, verificati crittograficamente e decodificati bit-a-bit:*

| Codec (Pagina 32 pt + AEAD + Firma P-256) | Classe | `stationary` (b/pt) | `walking` 60m (b/pt) | `sharp_turns` (b/pt) | `sudden_stops` (b/pt) | `bicycle` 21 km/h (b/pt) | `automobile` 85 km/h (b/pt) | `noisy_gps` (b/pt) | Errore Max Geo / Tempo (`walking`) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| **Limite Teorico Shannon + Crypto Floor** | Classe 1 | *33,9* | *59,8* | *58,2* | *61,4* | *58,2* | *60,4* | *69,1* | `0,000 m` / `0 ms` [Teorico] |
| **Limite Teorico Rate-Distortion + Crypto** | Classe 2 | *24,3* | *43,6* | *42,1* | *45,3* | *42,1* | *44,5* | *51,1* | `≤0,068 m` / `≤50 ms` [Teorico] |
| `0A. P9-Current` (Base64 + 74B DER/pt) | Classe 1 | 1.245,6 | **1.244,4** | 1.244,1 | 1.244,2 | 1.244,4 | 1.244,4 | 1.245,6 | `0,000 m` / `0 ms` (94.111 B) |
| `0B. P9-Binary-Only` (No Base64) | Classe 1 | 934,0 | **933,0** | 933,6 | 933,7 | 933,4 | 933,6 | 934,6 | `0,000 m` / `0 ms` (70.557 B) |
| `C1. StructDedup + P1363 64B/pt` | Classe 1 | 698,1 | **697,5** | 697,6 | 698,1 | 697,6 | 697,9 | 698,2 | `0,000 m` / `0 ms` (52.752 B) |
| `C2. Zlib-L9 + SaltedMerkle` | Classe 1 | 97,5 | **143,5** | 142,6 | 148,4 | 147,4 | 150,9 | 149,3 | `0,000 m` / `0 ms` (10.850 B) |
| `C3. Gorilla-Float64-XOR + Merkle` | Classe 1 | 53,0 | **134,1** | 130,8 | 136,3 | 135,5 | 139,9 | 143,1 | `0,000 m` / `0 ms` (10.139 B) |
| `C6. Delta1 + LEB128-Varint + Merkle` | Classe 1 | 80,6 | **93,9** | 93,5 | 96,4 | 94,2 | 99,2 | 103,7 | `0,000 m` / `0 ms` (7.102 B) |
| `C4. Hilbert-1D + Rice + Merkle` | Classe 1 | 49,2 | **74,9** | 74,2 | 78,2 | 76,9 | 81,2 | 87,0 | `0,000 m` / `0 ms` (5.666 B) |
| `C8. CM-P10-rANS-Lossless` | Classe 1 | 53,9 | **72,1** | 71,9 | 73,0 | 70,7 | 73,4 | 85,7 | `0,000 m` / `0 ms` (5.452 B) |
| **`C7. CM-P10-Lossless (Kinematic+Rice)`** | **Classe 1** | **47,9** | **68,0** | **66,9** | **68,1** | **65,4** | **68,6** | **80,5** | **`0,000 m` / `0 ms` (5.141 B, -94,5%)** |
| **`C9. CM-P10-FuncLossless (E6+100ms+Rice)`** | **Classe 2** | **38,0** | **51,9** | **51,0** | **52,3** | **49,5** | **52,9** | **62,5** | **`0,0675 m` / `50 ms` (3.925 B, -95,8%)** |
| `C11. Cubic-Bezier-Spline` (Scartata) | Classe 3 | 41,7 | 46,2 | 46,3 | 51,5 | 48,2 | 51,8 | 51,2 | `33,24 m` / `37.898 ms` (*overshoot*) |
| **`C12. SED-2.0m + KinematicDR` (Flag Est.)** | **Classe 3** | **33,5** | **48,1** | **47,5** | **47,1** | **48,4** | **54,6** | **62,7** | **`1,992 m` / `270 ms` (3.635 B, Flagged)** |

### 4.2 Separazione Live vs Recupero Storico su Wi-Fi Direct (`P9 +46` vs `CM-P10`)

#### A. Comunicazione Live (3 telefoni in topologia `+46`, 1,33 salti medi, tick ogni 5 s)
* **Utenti fermi (30 min, 360 tick):** `P9-Current` trasmette **695.218 B wire** (`1,18 MB` MAC) ed esegue **4.320 operazioni ECDSA** (`1.178 ms` CPU ARM stimata). `CM-P10` con messaggio `liveSame` (`28 B` wire di conferma supporto fresco sull'ancora invariata) scende a **183.883 B (-73,6%)** e **0–9 operazioni ECDSA (-99,8% CPU)**.
* **Trekking in movimento (60 min, 719 tick):** `P9-Current` trasmette **1.388.504 B wire** (`8.628` op. ECDSA). `CM-P10-Live-Signed` (con firma P1363 64 B su ogni punto mobile, riusata verso tutti i peer) scende a **717.945 B (-48,3%)**; `CM-P10-Live-AEAD` (sfruttando l'autenticazione end-to-end del canale `SharedOutingCipher` per la sola vista effimera in RAM `lastDirect`) scende a **382.912 B (-72,4%)** con latenza p95 ridotta da `59,1 ms` a `37,2 ms`.

#### B. Recupero dello Storico e Riconciliazione Multi-Autore (`H1` – `H5`)

| Scenario di Riconciliazione Storica | Protocollo | Byte Controllo Sync | Byte `DATA` | Byte Totali Wire | Riduzione Wire | RTT Necessari | Latenza Sync (60 ms/RTT) | Verifiche ECDSA (CPU ARM) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| **H1. Rientro già sincronizzato** (`3×360` pt, 0 mancanti) | `P9-Current` | 5.400 B | 0 B | **5.400 B** | — | 36 | 2,17 s | 0 (0 ms) |
| | **`CM-P10` (C7/C9)** | **105 B** | **0 B** | **105 B** | **-98,1% (51×)** | **1** | **0,06 s** | **0 (0 ms)** |
| **H2. Partizione 15 min** (`6×360` pt, 1.080 nuovi in coda) | `P9-Current` | 123.948 B (42%) | 168.120 B | **292.068 B** | — | 144 | 8,78 s | 1.080 (388 ms) |
| | **`CM-P10-Lossless`** | **262 B (2,8%)** | **9.033 B** | **9.295 B** | **-96,8% (31×)** | **6** | **0,37 s** | **36 (12,9 ms)** |
| | **`CM-P10-FuncLossless`** | **262 B (3,6%)** | **6.920 B** | **7.182 B** | **-97,5% (41×)** | **6** | **0,37 s** | **36 (12,9 ms)** |
| **H3. Lacune sparse 15%** (`10×512` pt, 768 mancanti multi-relay) | `P9-Current` | 334.880 B (**71%**) | 135.200 B | **470.080 B** | — | 480 | 29,09 s | 768 (276 ms) |
| | **`CM-P10-FuncLossless`** | **1.392 B (4,1%)** | **32.480 B** | **33.872 B** | **-92,8% (14×)** | **22** | **1,36 s** | **160 (57,4 ms)** |
| **H4. Nuovo ingresso con `floor` privacy** (`6×400` pt, `id ≥ 251`) | `P9-Current` | 98.790 B | 140.100 B | **238.890 B** | — | 90 | 5,51 s | 900 (323 ms) |
| | **`CM-P10-FuncLossless`** | **239 B** | **7.110 B** | **7.349 B** | **-96,9% (32×)** | **5** | **0,31 s** | **30 (10,8 ms)** |
| **H5. Stress Test 8 ore × 20 autori** (`109.440` pt remoti) | `P9-Current` | 11,59 MB | 17,04 MB | **28,63 MB** | — | 10.260 | **628,0 s** | 109.440 (**39,3 s**) |
| | **`CM-P10-Lossless`** | **10,3 kB** | **906,3 kB** | **0,917 MB** | **-96,8% (31×)** | **429** | **26,6 s** | **3.420 (1,23 s)** |
| | **`CM-P10-FuncLossless`** | **10,3 kB** | **694,3 kB** | **0,705 MB** | **-97,5% (41×)** | **429** | **26,5 s** | **3.420 (1,23 s)** |

### 4.3 Prestazioni Live e Catch-up su BLE Legacy Advertising (Tetto Rigido ≤ 24 B)
Dal confronto in [`results_ble_live_and_catchup.csv`](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/output/results_ble_live_and_catchup.csv) e nella verifica Iso-28:
* **Auto-riparazione Live sotto perdita pacchetti (0 pacchetti extra):** grazie ai 2 delta storici (`-5 s`, `-10 s`) inclusi in ogni `POS_ROLLING` da 24 B, con il **35% di packet loss bursty** la continuità della traccia live ricevuta sale dal **67,2% (`BLE-v2`) al 90,0% (`CM-BLE-v3`)**; a **schermo spento (duty cycle scan Android 5%) + 15% loss**, la continuità live quasi raddoppia dal **33,9% al 63,3%**.
* **Catch-up post-disconnessione in modalità Iso-28 (28 punti recuperati):** su `walking` e `sudden_stops` (`160` punti di buco), `CM-BLE-v3` impiega **13–15 pacchetti totali (`296–332 B`) contro 56 pacchetti (`1.064 B`) di `BLE-v2` (-73%/-76% pacchetti, convergenza 4× più rapida)**, riducendo contemporaneamente il Max SED da **57,0 m a 4,79 m** su `sudden_stops` grazie alla selezione SED al posto del sottocampionamento cieco uniforme.
* **Catch-up post-disconnessione in modalità Alta Fedeltà (84 punti SED nello stesso budget temporale):**
  * Su **tornanti stretti (`sharp_turns`, 40 inversioni, 15% loss)**: con **61 pacchetti** (contro 63 di `BLE-v2`), `CM-BLE-v3` consegna **84 punti SED (3×)** preservando i segmenti, abbattendo l'errore RMSE della traccia da **20,37 m a 1,81 m (11,3× più preciso)** e il Max SED da **52,59 m a 3,78 m**.
  * A **schermo spento (`walking_15m_screenoff_15loss`)**: `BLE-v2` consegna appena 15 punti su 160 (`RMSE = 46,34 m`, `Max = 182,7 m`); `CM-BLE-v3` (con dwell adattivo a 4 s sui retry + `BITMAP_ACK` a 64 pacchetti) consegna **75 punti (`RMSE = 1,50 m`, `Max = 8,06 m`, precisione 30,9× superiore)**.
  * Su **rientro di gruppo a 6 telefoni (`group6_rejoin`, 45 min)**: `CM-BLE-v3` riduce i pacchetti totali del **27,9% (`271` vs `376`)** eliminando la tempesta di `HISTORY_ACK` singoli (`76,1%` del traffico in `BLE-v2`) e triplicando i punti consegnati (`84` vs `28`, `RMSE 2,09 m` vs `8,65 m`).


---

## 5. Tabella Comparativa Completa (14 Metriche Obbligatorie + Profilo Energetico)

Legenda stato dell'evidenza: **`[M]`** = Misurazione reale sul codice/codec eseguito (byte esatti, pacchetti, errori geodetici/temporali, RAM `tracemalloc`, tempo OpenSSL/Python); **`[S]`** = Stima teorico-modellistica da parametri PHY/MAC IEEE 802.11 / Bluetooth Core 5.x e datasheet energetici mobile; **`[H]`** = Richiede validazione su smartphone Android fisici.

### 5.1 Confronto Stack Wi-Fi Direct (Caso Riferimento: `H2` Partizione 15 min, 6 Autori, 1.080 Nuovi Punti + Live 60 min a 3 Nodi `+46`)

| # | Metrica Obbligatoria | `P9-Current (+46)` (Baseline Attuale) | `CM-P10-Lossless` (`C7` — Classe 1) | `CM-P10-FuncLossless` (`C9` — Classe 2) | `CM-P10-Adaptive-SED` (`C12` — Classe 3) |
|---:|---|---|---|---|---|
| 1 | **Byte effettivi trasmessi (Sync H2 / Live 1h)** `[M]` | Sync: **292.068 B** (`DATA`: 168.120 B) · Live: **1,39 MB** | Sync: **9.295 B (-96,8%)** · Live Signed: **718 kB (-48,3%)** | Sync: **7.182 B (-97,5%)** · Live AEAD: **383 kB (-72,4%)** | Sync: **~6.650 B (-97,7%)** (o **~4,3 kB** a 32 ancore/pag) |
| 2 | **Numero di pacchetti/frame (Sync H2 / Live 1h)** `[M]` | Sync: **288 frame** (~238 seg. TCP) · Live: **11.475** | Sync: **42 frame (-85,4%)** · Live: **11.475** | Sync: **42 frame (-85,4%)** · Live: **11.475** | Sync: **28–42 frame** · Live adattivo: **~4.200–11.475** |
| 3 | **Overhead delle intestazioni + framing + crypto** `[M]` | `DATA`: **83,2%** (Base64 +33%, DER 74 B/pt, UUID 16 B/pt) · Live: **96,5%** | `DATA` blocco 32: **37,2%** (`101 B` su `~272 B`: 100% utile a AEAD+Merkle) | `DATA` blocco 32: **48,6%** (`101 B` crypto su `~208 B` totali!) | `DATA` blocco 32 ancore: **~49%** |
| 4 | **Overhead di sincronizzazione (Sync H2 / H3 sparsi)** `[M]` | H2: **123.948 B (42,4%)** · H3: **334.880 B (71,2%)** | H2: **262 B (2,8%)** · H3: **1.392 B (3,2%)** | H2: **262 B (3,6%)** · H3: **1.392 B (4,1%)** | H2: **262 B (<4%)** |
| 5 | **Ritrasmissioni e conferme (ACK)** `[M]` | 1 `ack` (29 B) ogni singola pagina (stop-and-wait, 1 pag in volo) | 1 `WIN_ACK` binario (23 B) ogni **8 blocchi in pipeline** | 1 `WIN_ACK` binario (23 B) ogni **8 blocchi in pipeline** | 1 `WIN_ACK` binario (23 B) ogni **8 blocchi** |
| 6 | **Tempo stimato occupazione radio (Airtime RF)** `[S]` | Sync H2: **137,7 ms** · Sync 8h×20 (`H5`): **12.415 ms** | Sync H2: **8,98 ms (-93,5%)** · H5: **844 ms (-93,2%)** | Sync H2: **8,27 ms (-94,0%)** · H5: **774 ms (-93,8%)** | Sync H2: **~7,6 ms (-94,5%)** |
| 7 | **Latenza (Sync H2 @ 60 ms/RTT · Live p95)** `[S]` | Sync H2: **8,78 s** (144 RTT) · H3: **29,1 s** · Live: **59,1 ms** | Sync H2: **0,37 s (6 RTT, 23,8×)** · H3: **1,36 s** · Live: **47,4 ms** | Sync H2: **0,37 s (23,8×)** · H3: **1,36 s** · Live: **37,2 ms** | Sync H2: **0,31–0,37 s** |
| 8 | **Precisione geografica e temporale** `[M]` | `0,000 m` / `0 ms` (100% misurati `E7` / `1 ms`) | **`0,000 m` / `0 ms` (100% lossless bit-a-bit!)** | **Max `0,0675 m` (`RMSE 0,039 m`) / `≤50 ms` (100% misurati!)** | Ancore `≤0,068 m` + intermedi `≤2,00 m` / `≤270 ms` (**marcati `ESTIMATED`**) |
| 9 | **Carico computazionale (Sync H2 / Stress 8h×20 H5)** `[M/S]` | Codec+Crypto: ~190 µs/pt Py · H5 ARM: **39,27 s** (109.440 ECDSA) | ~67,8 µs/pt Py (**2,8× più veloce**) · H5 ARM: **1,23 s (-96,9%)** | ~65,1 µs/pt Py (**2,9× più veloce**) · H5 ARM: **1,23 s (-96,9%)** | ~130 µs/pt enc (SED) / ~30 µs/pt dec · H5 ARM: **< 1,0 s** |
| 10 | **Memoria RAM necessaria (Codec + Replica 20×8h)** `[M]` | Buffer pagina ~32 KiB · Replica H5: **~26,3 MiB** (probe JVM 297 MiB RSS) | Buffer streaming **< 28 KiB** · Replica colonnare H5: **~9,9 MiB (-62%)** | Buffer **< 28 KiB** · Replica colonnare H5: **~9,9 MiB (-62%)** | Buffer **< 36 KiB** · Replica: **~6,5 MiB** |
| 11 | **Resilienza alla perdita pacchetti / errori** `[M]` | Pagina atomica 32 pt; nessuna propagazione tra pagine | **Identica o superiore:** ogni blocco da 32 pt ha ancora propria; 0 propagazione inter-blocco | **Ogni blocco da 32 pt è auto-contenuto:** perdita blocco $k$ → 0 errore su $k+1$ | Auto-contenuto per blocco; nessuna deriva illimitata |
| 12 | **Scalabilità (1h @ $N=20$ nodi: Live + Gossip)** `[S]` | **406,0 MB/h** aggregati (`885.240` ECDSA/h; satura in fila a 20) | **184,5 MB/h (-54,6%)** (Storico: da **85,3 MB a 2,77 MB, -96,8%!**) | **132,1 MB/h (-67,5%)** (Storico: **2,12 MB, -97,5%!**; `10.640` ECDSA/h) | **< 75 MB/h** con cadenza live adattiva |
| 13 | **Complessità di implementazione** | Già presente (~3.200 LOC Kotlin/Dart P9) | **Media** (~420 LOC Kotlin pure: BitStream, Predictor, Rice, Merkle, Vector) | **Media** (~450 LOC Kotlin + LUT 32 accuratezza pre-firma) | **Medio-Alta** (~600 LOC + flag `isEstimated` in UI/SQLite) |
| 14 | **Compatibilità col protocollo esistente** | Nativo v9 (`writeByte(9)` in `SharedOutingHandshake`) | **Negoziazione pulita 1 byte (`v=10` con fallback `v=9`)**; SQLite compatibile! | Richiede **`v=10` canonico** (la firma copre la foglia `E6`/`100ms`); non mescolabile nello stesso `scope` v9 | Richiede estensione schema vista/UI per distinguere vertici `ESTIMATED` |

### 5.2 Confronto Stack BLE Legacy Advertising (≤ 24 Byte, 192 Bit)

| # | Metrica Obbligatoria | `ConvoyBleCodec v2` (Baseline Attuale) | `CM-BLE-v3` Modalità Iso-28 (Catch-up Rapido) | `CM-BLE-v3` Modalità Alta Fedeltà (84 Punti SED) |
|---:|---|---|---|---|
| 1 | **Byte payload / Byte PHY aria (Walking 15m, 15% loss)** `[M]` | `1.218 B` app / `64.008 B` PHY (28 pt consegnati) | **`~365 B` app (-70,0%)** / `~21.500 B` PHY (28 pt consegnati) | `1.239 B` app / `77.472 B` PHY (**84 pt consegnati = 3×!**) |
| 2 | **Numero pacchetti (`HISTORY` + `ACK`)** `[M]` | `35 + 28 = 63` pacchetti (a 6 peer: **376 pacchetti**) | **`12 + 3 = 15` pacchetti (-76,2%)** | `35 + 19 = 54` pacchetti (a 6 peer: **271 pacchetti, -27,9%**) |
| 3 | **Overhead intestazioni / Overhead ACK** `[M]` | Header: **51,7%** (`10 B`/pkt) · ACK: **36,8%** (**76,1%** a 6 peer!) | Header: **31,1%** (`7 B`/pkt) · ACK: **~18%** (`BITMAP_ACK` 64-pkt) | Header: **30,5%** (`7 B`/pkt) · ACK: **32,2%** |
| 4 | **Latenza di convergenza catch-up** `[M]` | **90,0 s** foreground · **267 s** screen-off (solo 15 pt ricevuti!) | **~22,0 s (-75,6%, 4,1× più rapido!)** | **88,0 s** foreground (84 pt) · **260 s** screen-off (**75 pt = 5×!**) |
| 5 | **Precisione traccia recuperata (RMSE / Max SED)** `[M]` | Tornanti: **`20,37 m / 52,59 m`** · Screen-off: **`46,34 m / 182,7 m`** · Soste: Max **`57,0 m`** | Walking: **`2,35 m / 4,67 m`** · Soste: **`2,21 m / 4,79 m` (11,9× meglio!)** | Tornanti: **`1,81 m / 3,78 m` (11,3× meglio!)** · Screen-off: **`1,50 m / 8,06 m` (30,9×!)** |
| 6 | **Continuità Live auto-riparata (35% loss / Screen-off)** `[M]` | Foreground 35% loss: **67,2%** · Screen-off 15% loss: **33,9%** | **90,0%** foreground (+22,8 pt%) · **63,3%** screen-off (**quasi 2×**, 0 pkt extra!) | **90,0%** foreground · **63,3%** screen-off |
| 7 | **Conservazione rotture di `segment`** `[M]` | **NO** (perse sul cavo in `ConvoyBleCodec` v2) | **SÌ** (1 bit `segBreak` esplicito per ogni delta) | **SÌ** (1 bit `segBreak` esplicito per ogni delta) |

### 5.3 Analisi Energetica Multi-Sottosistema: Perché Meno Byte ≠ Automaticamente Meno Batteria

Come imposto dal §7 del mandato, separiamo rigorosamente i costi continui di piattaforma dai costi proporzionali ai bit trasmessi (`[S]` stime modellistiche su batteria 3,85 V, da validare `[H]` via `batterystats` / Monsoon):

1. **Sottosistema GNSS (5 s continui):** `~36 mW` medi costanti (`~36 mWh/ora` per telefono), **indipendente** dal codec radio.
2. **Wi-Fi Direct Sempre Attivo (P9/+46 attuale):** il mantenimento del gruppo P2P assorbe `~118 mW` sul Group Owner (beacon + listen continuo) e `~62 mW` sui Client (`~81 mW` medi/nodo = `~81 mWh/ora`), mentre i frame TX/RX + ECDSA CPU su 3 nodi pesano appena `~0,24 mWh/ora` per nodo! Di conseguenza, su un collegamento Wi-Fi Direct tenuto **sempre acceso**, tagliare i byte del 95% riduce il consumo totale del singolo smartphone di **meno dello 0,3%** (pur evitando il picco termico/CPU di **~39 s di core ARM al 100%** durante i grandi catch-up da 8 ore!).
3. **BLE Sempre in Scansione:** `SCAN_MODE_LOW_LATENCY` in foreground (~100% RX duty) assorbe `~24 mW`, mentre a schermo spento Android lo riduce a ~5% duty (`~1,6 mW`), e l'advertising `BALANCED` a `-7 dBm` costa `~0,17 mW`.
4. **Come sbloccare un reale risparmio energetico del 55%–70% sulla radio (`[S]` ipotesi architetturale ad alto impatto per `[H]`):** poiché `CM-P10` comprime una sincronizzazione storica di 15 minuti per 6 autori da **8,78 s (292 kB) a 0,37 s (7,2 kB)**, Wi-Fi Direct **non deve più restare acceso continuativamente**! Mantenendo la presenza live su **`CM-BLE-v3`** (`~2–4 mW` a schermo spento con auto-riparazione rolling FEC) e accendendo Wi-Fi Direct solo per **micro-contatti opportunistici di 3–5 secondi** quando `CM-BLE-v3` rileva un debito storico multi-hop, la potenza media radio per nodo scende da **`~81 mW` a `~12–18 mW` (-78% potenza radio, ~35–45% risparmio energetico complessivo dell'app incluso GNSS)**.

---

## 6. Classifica delle Soluzioni Più Promettenti

| Posizione | Soluzione | Classe | Vantaggio Dimostrato `[M]` | Vantaggio Ipotizzato `[S]` | Prova Fisica Richiesta `[H]` | Verdetto |
|---:|---|---|---|---|---|---|
| **1° ( ex aequo — Wi-Fi Direct Default Raccomandato)** | **`CM-P10-Lossless` (`C7`)**: Framing Binario + Predittore Causale $\Delta^1/\Delta^2$ + CCSDS Golomb-Rice + Merkle Salato GGM + `HAVE_VECTOR` 1-RTT + `liveSame` | **Classe 1 (100% Lossless)** | **-94,5% byte `DATA`**, **-96,8% byte sync storico totale**, **-96,9% verifiche ECDSA**, **0,000 m / 0 ms errore**, compatibilità totale con i punti `E7` in SQLite e zero ambiguità misurato/stimato. | Latenza catch-up 24× inferiore su RTT Wi-Fi reali; eliminazione picco CPU su catch-up 20×8h. | Throughput e RTT su 3 telefoni Android API 35 offline; latenza firma Android Keystore per blocco. | **ADOTTARE COME BASELINE WI-FI P10** (zero compromessi numerici o funzionali). |
| **1° (ex aequo — BLE 24B Default Raccomandato)** | **`CM-BLE-v3`**: Mixed-Radix 192-bit (`POS_ROLLING` +2 delta FEC, `HIST_PACK3` con `segBreak`, `BITMAP_ACK` 64-pkt, selezione SED + dwell 4s retry) | **Classe 2 (`E6` 6,8 cm, 1 s)** | **-76% pacchetti** a parità di 28 punti, oppure **3× punti (84 pt)** e **11×–31× minor errore geometrico** nello stesso tempo; **+23–29 pt% continuità live** sotto loss/screen-off; preserva `segment`. | Maggiore probabilità di ricezione sotto scan throttling OEM (Samsung/Xiaomi/Pixel) a schermo spento. | Collaudo a 2–3 telefoni con schermo spento in cammino, misura ricezione su cicli scan da 10,24 s. | **ADOTTARE PER CANALE BLE** (rispetta il limite fisso di 24 B). |
| **3° (Massima Efficienza Wi-Fi / Aware)** | **`CM-P10-FuncLossless` (`C9`)**: Quantizzazione Canonica Pre-Firma (`E6` 11 cm + `100 ms` + LUT 5-bit soglie esatte) + `C7` + `liveDelta` AEAD | **Classe 2 (0% perdita funzionale, 100% misurati)** | **-95,8% byte `DATA` (`6,49 B/pt`)**, **-97,5% sync storico (`40,7×`)**, **-72,4% traffico live**, invarianti barre/filtri 100% preservati (`maxErr = 6,75 cm`). | Riduzione del 67,5% del traffico totale a 20 nodi su Wi-Fi Aware / circuiti multi-hop. | Verifica assenza di effetti collaterali sulla UI mappa Segnavia a zoom massimo. | **OPZIONE AD ALTA DENSITÀ (`v=10` profilo compatto)** per gruppi ≥ 6–20 utenti. |
| **4° (Architettura Energetica Ibrida)** | **Wake-on-Debt BLE → Wi-Fi Direct Burst**: `CM-BLE-v3` continuo + burst `CM-P10` sub-secondo | **Ibrida Classe 1/2** | Il payload storico di 15m×6 autori (`7,2–9,3 kB`) viene trasferito in `< 10 ms` di airtime puro (`0,37 s` con 6 RTT). | **-55% / -70% consumo radio** rispetto a Wi-Fi Direct P2P sempre acceso (dipende dal tempo di formazione gruppo Android: 4–15 s). | Misura tempi reali di aggancio DNS-SD/P2P e mAh via `batterystats` su 2–4 ore a schermo spento. | **SPERIMENTARE DOPO IL GATE DUAL BLE + WI-FI** previsto in roadmap PR #10. |
| **5° (Fallback Congestione Estrema)** | **`CM-P10-Adaptive-SED` (`C12`)**: Semplificazione 4D SED ($\tau = 2,0\text{ m}$) con ricostruzione marcata `isEstimated = true` | **Classe 3 (Stima esplicita)** | Ulteriore riduzione a **~28–34 bit/pt** impacchettando 32 ancore per blocco; errore rigorosamente limitato a `≤ 2,0 m` e `≤ 270 ms`. | Utile solo su file indiane >14 salti o bridge congestionati (`shortbusy` a 20 telefoni). | Verifica UX del rendering distinto (marker/tratto stimato vs misurato) per evitare false certezze in montagna. | **RISERVARE SOLO A PROFILO DI EMERGENZA BANDA** (su 32 pt ordinari `C9` è già a 51,9 b/pt con 0 stime!). |

---

## 7. Rischi, Casi Limite e Compromessi

1. **Invariante di Quantizzazione Pre-Firma (Rischio Critico Crittografico):** in P9/P10 la firma dell'autore copre i campi canonici del punto. Se si adottasse `CM-P10-FuncLossless` (`C9`) quantizzando `latE7 → latE6` *durante* l'inoltro invece che all'atto della cattura (`capture()`), la firma ECDSA dell'autore originale risulterebbe invalida sul terzo nodo! **Mitigazione:** in Classe 1 (`C7`) i campi restano `E7`/`1 ms` invariati; se si abilita Classe 2 (`C9`), la tupla canonica dell'uscita `v=10-compact` nasce già quantizzata prima della firma alla fonte.
2. **Granularità del Blocco Merkle su Interruzione Brusca o Coda Parziale:** l'autore produce 1 punto ogni ~5 s (32 punti = ~160 s di cammino). Se il contatto cade a metà generazione (es. l'autore ha emesso solo 7 punti nell'ultimo blocco aperto), attendere 32 punti introdurrebbe 125 s di ritardo storico! **Mitigazione:** `build_salted_merkle_tree` supporta blocchi parziali $1 \le k \le 32$ (completati deterministicamente con foglie `EMPTY` fino alla potenza di 2 successiva). Alla chiusura dell'incontro o su richiesta tail, l'autore firma un **blocco tail effimero** per i $k < 32$ punti residui, poi sostituito dal blocco definitivo sigillato a quota 32 (senza cambiare i `pointId`).
3. **Controesempio Geometrico sui Tornanti Periodici ($K < N_{\text{tornanti}}$ in BLE):** come dimostrato nel nostro test su 40 tornanti stretti con budget forzato a $K=28 < 40$, una divisione top-down globale (tipo Douglas-Peucker) può privilegiare gli estremi esterni trascurando inversioni interne. **Mitigazione:** grazie al packing a 3 punti/pacchetto, `CM-BLE-v3` alza la capienza standard da 28 a **84 punti** (superando largamente il numero di tornanti in una finestra di recupero) e, quando i punti candidati superano 84, utilizza una coda di priorità locale bottom-up (**SQUISH-E**, complessità $O(M \log K)$) anziché lo split top-down globale.
4. **Limite RTT Multi-Hop a 14–20 Telefoni in Fila (`RTT > 5 s`):** come già evidenziato in [experiments/wifi_direct_offline_lab/research/README.md](file:///home/antigravity/convoy-mesh-rd-lab/repo-snapshot/experiments/wifi_direct_offline_lab/research/README.md#L46), la compressione dei byte riduce la congestione di canale e il tempo di serializzazione/verifica CPU, ma **non elimina la latenza di scheduling MAC per salto** (~60–180 ms/hop): oltre 14 salti in linea retta, il vincolo `maxLiveRoundTripMs = 5.000 ms` scarta comunque i pacchetti `live` (mentre la replica storica `CM-P10` converge in **26,5 s anziché 628 s**).
5. **Latenza Hardware di Android Keystore:** Android Keystore esegue `SHA256withECDSA` in TEE/StrongBox (~3–12 ms per firma). Passare da 1 firma ogni punto a **1 firma ogni 32 punti** riduce di **32×** le chiamate IPC verso `keystore2`, riducendo drasticamente il rischio di contesa sul thread seriale di `SharedOutingBridge`.

---

## 8. Proposta di Architettura Matematica Ottimizzata (`CM-P10` + `CM-BLE-v3`)

### 8.1 Pipeline Matematica End-to-End di `CM-P10` (Wi-Fi Direct / Wi-Fi Aware)

```mermaid
flowchart LR
    A["Punto GNSS Ammesso (id, seg, t, lat, lon, acc)"] --> B["Predittore Causale Velocity-Gated (Delta1 / Delta2, 0 bit extra)"]
    B --> C["Mappatura ZigZag + Codifica Adattiva CCSDS Golomb-Rice (Escape Q=24)"]
    A --> D["Foglie Accecate HMAC-GGM (16 B Sale/Foglia) -> Albero di Merkle Depth-5"]
    D --> E["1 Firma Hardware Keystore ECDSA P-256 IEEE P1363 (64 B / 32 Punti)"]
    C --> F["Busta Binaria AEAD AES-256-GCM (Prefisso uint16 + Tag 16 B, No Base64)"]
    E --> F
```

#### Specifica Binaria del Blocco Dati `CM-P10` (`DATA_BLOCK`, Tipo `0x1B` Lossless / `0x1D` FuncLossless)
* **Framing esterno TCP:** `uint16 BE frameLen` (`2 B`) + `0x03` (`1 B` encrypted) + `Ciphertext` + `AES-GCM Tag` (`16 B`).
* **Intestazione interna `DATA_BLOCK` (`83 B` fissi per 1..32 punti):**
  * `msgType` (`1 B`), `authorIdx` (`1 B`, indice `0..19` nell'`authority` canonica), `incarnationIdx_and_count` (`1 B`: `3 bit incIdx | 5 bit count-1`), `blockSaltSeed16` (`16 B`, omesso e sostituito da `multiproofMask + siblingHashes + disclosedSalts` solo sul singolo blocco tagliato da un `floor` privacy!), `ecdsaSigP1363` (`64 B`).
* **Corpo Bit-Packed (`~85–110 B` in Classe 2, `~140–170 B` in Classe 1 per 32 punti):**
  * Ancora Punto 0 (`141 bit` in Classe 1; `124 bit` in Classe 2) + 2 flag da 1 bit (`allContigId`, `allSameSeg`) + 4 sotto-blocchi Golomb-Rice adattivi (`res_t`, `res_lat`, `res_lon`, `res_acc`, con selettore $k_i$ a 3–5 bit ciascuno ed escape a `Q = 24`).

#### Flusso di Riconciliazione d'Insieme 1-RTT e Live Stazionario (`CM-P10`)

```mermaid
sequenceDiagram
    participant A as Replica A (Mittente)
    participant B as Replica B (Ricevente)
    Note over A,B: Canale SharedOutingCipher v10 autenticato (Chiavi Pubbliche SEC1 33 B, No Base64)
    B->>A: HAVE_VECTOR (1 frame: per ogni autore [authorIdx, contigPrefixId, tailBase, tailBitmap64, hash8])
    alt Nessuna differenza (100% sincronizzati)
        A->>B: SYNC_CLEAN (23 B wire totali, 1 RTT = ~60 ms vs 36 RTT P9!)
    else Punti mancanti in coda o lacune sparse
        A->>B: Pipeline fino a 8 x DATA_BLOCK (32 pt compressi + 1 firma Merkle P1363/blocco)
        B->>A: WIN_ACK (conferma cumulativa RAM + SQLite durable per 8 blocchi)
    end
    loop Tick Live ogni 5 s
        B->>A: PULSE (seq32 — 24 B wire)
        alt Utente A fermo (ancora invariata con nuovo supporto GNSS fresco)
            A->>B: LIVE_SAME (seq32, sourceAge10ms, accDm — 28 B wire, 0 firme ECDSA!)
        else Utente A in movimento
            A->>B: LIVE_DELTA (seq32, sourceAge10ms, dLat, dLon, acc — 31 B AEAD o 95 B P1363)
        end
    end
```

### 8.2 Specifica Bit-a-Bit di `CM-BLE-v3` (Entro i 24 Byte = 192 Bit del Legacy Advertising)
* **Header Comune (`56 bit = 7 B`):** `magicGuard = 0x4E` (`8 bit`, distinto da `"CM"` `0x43 0x4D` così i parser v2 scartano senza falsi positivi), `pktType` (`3 bit`), `seq13` (`13 bit`), `userId32` (`32 bit`).
* **`POS_ROLLING` (`pktType = 2`, `191 bit = 24 B`):**
  * Header (`56 b`) + Fix Live `E6` (`latE6` `28 b`, `lonE6` `29 b`, `fixAge_s` `5 b`, `acc5b` `5 b` = `67 b`) + **2 Delta Storici Rolling** (`2 × [valid 1b, segBreak 1b, dt_s 6b (1..64s), dLatE6 9b (±28m), dLonE6 9b (±20m)] = 52 b`) + **Mini-ACK Piggybacked** (`peerHash8 + packSeq8 = 16 b`).
* **`HIST_PACK3` (`pktType = 3`, `190 bit = 24 B`) e `HIST_PACK2_WIDE` (`pktType = 4`, `174 bit = 22 B`):**
  * `HIST_PACK3`: Header (`56 b`) + Ancora 0 (`latE6 28b, lonE6 29b, age_s 13b [fino a 136 min!], acc4b 4b = 74 b`) + 2 Delta (`2 × [valid 1b, segBreak 1b, dt_s 8b (1..256s), dLatE6 10b (±57m), dLonE6 10b] = 60 b`). Se un passo supera ±57 m (bici/lunga corda SED), commuta automaticamente su `HIST_PACK2_WIDE` (passo fino a **±910 m** e `dt` fino a **4.096 s**).
* **`BITMAP_ACK64` (`pktType = 5`, `165 bit = 21 B`):**
  * Header (`56 b`) + `targetUserId32` (`32 b`) + `basePackSeq13` (`13 b`) + `ackBitmap64` (`64 b`): conferma selettivamente in **un solo pacchetto** fino a 64 pacchetti `HIST_PACK` (**fino a 192 punti storici!**).

---

## 9. Combinazione Adattiva di Algoritmi (Motore Ibrido Multi-Regime)

La soluzione ottimale non applica un singolo algoritmo statico, ma una **macchina a stati deterministica a tre livelli di adattamento**:

1. **Adattamento Cinematico Istantaneo a Zero Bit (Intra-Blocco):**
   * *Fermo (`is_stationary_support`)*: sul live Wi-Fi emette `LIVE_SAME` (`28 B`, 0 ECDSA); sullo storico non scrive vertici ridondanti.
   * *Passo lento / Bosco rumoroso (`step ≤ 1,35 · acc`)*: il predittore causale usa automaticamente **$\Delta^1$** + Golomb-Rice ($k$ piccolo per coordinate o $k$ medio per canyon), evitando la triplicazione del rumore bianco ($6\sigma^2$).
   * *Cammino regolare, Bici, Auto (`step > 1,35 · acc`)*: il predittore commuta automaticamente su **$\Delta^2$ normalizzato nel tempo** + Golomb-Rice (con escape `Q=24` che assorbe istantaneamente frenate brusche o svolte a 90° senza mai superare +68 bit sul singolo punto anomalo).
2. **Adattamento di Precisione / Banda sul Canale Wi-Fi (`CM-P10`):**
   * *Normale ($N \le 10$, link sano)*: **Classe 1 (`CM-P10-Lossless`, ~8,5 B/pt)** — fedeltà bit-per-bit assoluta.
   * *Gruppo numeroso ($N > 10$) o contatto breve*: **Classe 2 (`CM-P10-FuncLossless`, ~6,5 B/pt)** se concordata alla creazione dell'uscita.
   * *Saturazione di coda / Ponte multi-hop lento (`RTT > 1,5 s` o backlog > 500 pt)*: invio prioritario delle sole ancore **Classe 3 (`SED-2,0m` SQUISH-E)** marcate con bit di completezza parziale, seguito dal riempimento asincrono dei vertici residui quando il canale torna `idle`.
3. **Adattamento BLE Foreground / Screen-Off:**
   * Primo invio di `HIST_PACK3` con dwell standard di **2 s** (convergenza rapida a schermi accesi); dal primo retry non confermato, estensione automatica del dwell a **4,0 s** + coalescenza `BITMAP_ACK64` ogni 4 s, triplicando la probabilità di intercettare la finestra di scansione Android da `512 ms / 10,24 s` a schermo spento.

---

## 10. Piano di Implementazione Sperimentale Affidabile a Codex

In conformità con la governance Enterprise / Jarvis (Principio 11: riuso di Keystore, SQLite, `SharedOutingAuthority`, `PedestrianPositionEstimator` e isolamento tramite flag di compilazione spenti di default), il lavoro esecutivo per Codex è suddiviso in **4 incrementi atomici verificabili offline senza toccare la beta `+45`/`+46` distribuita né attivare run PostHog o firme protette**:

1. **Fase 1 — Codec Puro e Golden Vectors Cross-Language (Zero I/O, Zero Android Runtime):**
   * Creare `SharedOutingP10Codec.kt` (Kotlin JVM puro: `BitWriter`/`BitReader`, predittore causale intero, Golomb-Rice con escape `Q=24`, albero di Merkle salato GGM + multiproof di suffisso per `floor`, conversione DER ↔ IEEE P1363 su `java.security.Signature`) e `convoy_ble_v3_codec.dart` (Dart puro: `POS_ROLLING`, `HIST_PACK3`/`WIDE`, `BITMAP_ACK64`, selettore SQUISH-E/SED con conservazione `segment`).
   * Esportare 500 test vector deterministici JSON da [`codecs_point_and_batch.py`](file:///home/antigravity/convoy-mesh-rd-lab/benchmark/codecs_point_and_batch.py) e verificare in JUnit + `flutter test` + property-based fuzzing (10.000 input casuali inclusi antipodi, antimeridiano $\pm 180^\circ$, salti d'orologio, `accuracy = 0..65535` e `floor` su tutti gli indici `0..32`).
2. **Fase 2 — Framing Binario e Riconciliazione 1-RTT dieto Feature Flag `CONVOY_P10_WIRE_LAB=false`:**
   * Negoziare versione `10` nel primo byte di `SharedOutingHandshake` (con fallback trasparente a `9` se il peer annuncia `9`), abilitando framing binario `uint16` sul socket TCP al posto di `base64Encode` + `\n`.
   * Integrare `HAVE_VECTOR`, pipeline a finestra di 8 `DATA_BLOCK`, `WIN_ACK` e `LIVE_SAME` in una classe isolata o ramo protetto di `SharedOutingLink`, riutilizzando invariati `SharedOutingAuthority`, `SharedOutingArchive` (che continua a salvare i punti verificati con la stessa semantica transazionale SQLite) e `SharedOutingRoom`.
3. **Fase 3 — Canale `CM-BLE-v3` dietro Feature Flag `CONVOY_BLE_V3_LAB=false`:**
   * Integrare in `ConvoyBleCodec` il riconoscimento dual-magic (`0x43 0x4D` per ricezione v2 legacy + `0x4E` per TX/RX v3 quando il flag LAB è attivo) e sostituire in `ConvoyMeshService` la coda `HISTORY` 1-punto/1-ACK con `HIST_PACK3`, selezione SED/SQUISH-E con conservazione `segment`, auto-riparazione `POS_ROLLING` e `BITMAP_ACK64`.
4. **Fase 4 — Benchmark Loopback JVM/Flutter + Collaudo Fisico A/B su 3 Telefoni:**
   * Eseguire `SharedOutingIntegrationTest`, `SharedOutingLoadProbe` (misurando la discesa da ~136 s a < 6 s su JVM per 109.440 punti!) e smoke API 35 con blocco egress IPv4/IPv6. Solo dopo review statica indipendente di Jarvis e decisione di Cama, procedere a una Candidate privata di confronto A/B sui tre telefoni fisici.

---

## 11. Criteri Oggettivi di Accettazione o Bocciatura della Soluzione (Gate GO / NO-GO)

La soluzione proposta dovrà essere **accettata** solo se supera simultaneamente tutti i seguenti criteri quantitativi verificabili; il fallimento anche di un solo invariante di sicurezza/privacy o precisione comporta la **bocciatura o il ritorno al baseline P9 / BLE-v2**:

| Categoria | Criterio Oggettivo di Accettazione (**GO**) | Condizione di Bocciatura Immediata (**NO-GO**) |
|---|---|---|
| **1. Invarianti di Sicurezza, Privacy e Verità del Dato** | 100% dei punti alterati, fuori `scope`, revocati o sotto `floor` respinti prima dell'inserimento; **0 byte** di coordinate pre-`floor` deducibili dai sibling hash di Merkle (foglie salate GGM); in Classe 1/2 **0 punti stimati**; in eventuale Classe 3 **100% dei punti interpolati marcati `isEstimated = true`** e mai inoltrati come misure. | Qualsiasi accettazione di punto non autorizzato, leak deterministico pre-`floor`, confusione tra posizione stimata e misurata, o propagazione d'errore oltre il singolo blocco perso. |
| **2. Compressione Storico Wi-Fi Direct (`CM-P10`)** | Riduzione byte wire totali di sincronizzazione (controllo + `DATA`) **≥ 90%** su append in coda (`H2`) e **≥ 85%** su lacune sparse 15% (`H3`) rispetto a P9; re-incontro a stato invariato (`H1`) **≤ 250 B** e **1 RTT**. | Riduzione totale inferiore al 75% o espansione > +15% rispetto a P9 nel caso patologico peggiore (1 singolo punto isolato per autore). |
| **3. Compressione e CPU Live Wi-Fi Direct** | Riduzione byte live **≥ 65%** in sosta (`LIVE_SAME`, **0 firme ECDSA/tick**) e **≥ 40%** in movimento rispetto a P9 `+46`; età monotona + RTT completo ≤ 5 s / 30 s rigorosamente invariati. | Qualsiasi rinnovo fittizio della freschezza di un fix vecchio senza nuovo supporto GNSS reale del provider. |
| **4. CPU e Memoria su Smartphone / JVM** | Tempo di verifica su `SharedOutingLoadProbe` (109.440 punti su JVM) ridotto di **almeno 15×** (target **< 9 s** contro i 136 s attuali); working set del codec **≤ 64 KiB**; zero regressioni ANR o blocchi sul thread UI. | Incremento della RAM di picco della replica o latenza di firma Keystore per blocco > 50 ms su hardware target. |
| **5. Efficienza e Resilienza BLE (`CM-BLE-v3`)** | Tutti i payload rigorosamente **≤ 24 byte**; a parità di 28 punti, riduzione pacchetti catch-up **≥ 65%**; a parità di finestra temporale, RMSE SED su percorsi curvi/soste migliorato di **≥ 4×** con **100% conservazione rotture di `segment`** e continuità live a 35% loss migliorata di **≥ +15 punti %**. | Qualsiasi pacchetto > 24 B (`AdvertiseCallback` error), deadlock della coda ACK o regressione di portata/scoperta rispetto a `BLE-v2`. |
| **6. Collaudo Fisico A/B su Telefoni Android (`[H]`)** | Su 3 telefoni fisici nello stesso percorso, ruolo, schermo spento e durata: completamento sincronizzazione post-isolamento in **< 2 s** dal socket autenticato (contro > 8–20 s), zero crash/perdite SQLite e consumo energetico misurato (`batterystats`) non superiore nella modalità sempre accesa e inferiore di **≥ 35%** nella modalità ibrida duty-cycled. | Incremento misurato del drain batteria a parità di servizio o instabilità nella rinegoziazione dei socket Android P2P. |
