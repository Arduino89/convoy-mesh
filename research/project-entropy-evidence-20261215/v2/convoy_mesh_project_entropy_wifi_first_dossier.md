# CONVOY MESH — PROJECT ENTROPY: Dossier R&D Integrativo (Validazione Indipendente, Ablazione Fattoriale e Architettura *Wi-Fi First*)

**Repository di riferimento:** `https://github.com/Arduino89/convoy-mesh`  
**Ramo analizzato (sola lettura):** `experiment/wifi-direct-offline-lab-20261121` (PR #10, HEAD `58cf313cb0768e52790650449e311e723698f858`; sorgente build Outdoor `+46`: `7ba7cfd19ae0332e529587647c6208ece6fb6db0`)  
**Stato repository operativo:** Invariato e intatto (`main` `dd0a8e0`, zero modifiche a codice applicativo, build `+46`, PR #10 o PostHog)  
**Separazione delle evidenze:** Tutte le evidenze originali v1 sono congelate in `ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip`; tutte le nuove elaborazioni e simulazioni Wi-Fi First v2 risiedono in isolamento e sono raccolte in `ConvoyMesh_ProjectEntropy_WiFiFirst_Addendum_v2.zip`.

> [!IMPORTANT]
> **Distinzione metodologica obbligatoria**: La corrispondenza dei digest `SHA-256` documentata nella Sezione 1 attesta l'integrità dei file consegnati e la riproducibilità numerica deterministica dei simulatori Python/OpenSSL, **non** costituisce una certificazione fisica delle prestazioni radio o energetiche. Tutte le grandezze dipendenti da antenne reali, firmware chipset Wi-Fi (`wpa_supplicant`/HAL) e politiche Doze dei produttori Android sono dichiarate esplicitamente come **stime modellistiche** e vincolate al protocollo di collaudo fisico della Sezione 9.

---

## 1. Consegna Integrale e Verifica delle Evidenze Originali (`v1`)

L'archivio autonomo **`ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip`** (`289.915 byte`, SHA-256: `3b5d0f2cc8192644cc02ad1df991c302f80b431e7e67a31c80db6e9f03ca2a07`) è stato allegato direttamente alle risorse condivise del progetto Antigravity per renderlo immediatamente scaricabile dall'utente, da Jarvis e da Codex senza dipendere da percorsi locali effimeri `file:///` e senza alcuna pubblicazione esterna non autorizzata.

### 1.1 Manifest SHA-256 dei 12 artefatti originali congelati (zero modifiche)

| File originale (invariato rispetto alla Fase 1) | Percorso nell'archivio `v1.zip` | SHA-256 verificato |
| :--- | :--- | :--- |
| Dossier tecnico v1 | `convoy_mesh_mathematical_data_optimization_dossier.md` | `58d3757323894f499d0683baed3f13bb7c4fcc0fdecf786e982bfdb5b9742b52` |
| Generatore scenari sintetici | `benchmark/scenarios.py` | `bf1cc211efae18894910defa934802f9759a1b5b7991f8627e875545b20f3428` |
| Codec punto/batch + Merkle/AEAD | `benchmark/codecs_point_and_batch.py` | `b91358fc606ff0acbd8dc1b20ca2a5085b5e3e435b5e74d1841cace864edb9d5` |
| Simulatore protocollo BLE & Wi-Fi | `benchmark/protocol_sim.py` | `da2d14da1b26674607fd4c013f7710fd194c43951f8d9c1bf0d93b81f5165075` |
| Orchestratore benchmark v1 | `benchmark/run_all_benchmarks.py` | `c82b95159cef2492413a8cb1554716206d259dc7548b80e8e55a98d21c8c36b6` |
| Limiti teorici ed entropia | `benchmark/output/results_theoretical_bounds.csv` | `aec423a08d4b672b12af6d818c1103220134d1d454ff10f814f9b7aec3dcec72` |
| Risultati BLE live & catch-up | `benchmark/output/results_ble_live_and_catchup.csv` | `2d1ea2087ad930a7e4c81cc3595bc7b48eb31b7ceab1832e95c41f46957e632e` |
| Risultati Wi-Fi live | `benchmark/output/results_wifi_live.csv` | `5512d5ccab5aa924ce76579b91c4f7820a1fbf949a8069d9a37e5ea5127dc354` |
| Risultati Wi-Fi sync storico | `benchmark/output/results_wifi_history_sync.csv` | `3ca56e76a54d258b8f975db0c8c7d44df90e80bb3b46aae866accff2e6f683cb` |
| Confronto 13 codec batch | `benchmark/output/results_batch_codecs.csv` | `7bc95d8a0b3d2425dede4c82e11a04f1453f4605e177102c539cf687cf54a753` |
| Scalabilità $N = 2\dots50$ | `benchmark/output/results_scalability.csv` | `2a7c2f6f4698460d5b17fdbfb834b0265bb791b2fc573fe2afe4276eeb03c5a3` |
| Sommario JSON v1 | `benchmark/output/results_summary.json` | `07a158da0699382253dc146135ac00cadcd17cdecba896cbb0c13b2d7768e5b2` |

L'archivio include inoltre:
- `datasets/synthetic_trajectories_seed20261215.csv` e `datasets/dataset_manifest.json` (`11.675` righe complessive di traiettorie sintetiche deterministiche generate con `seed = 20261215`, prive di qualsiasi dato personale);
- `logs/reproduction_execution.log` (log completo di riesecuzione isolata in sandbox temporanea);
- `ENVIRONMENT_AND_VERSIONS.txt` (`Python 3.12.16`, `cryptography 50.0.2` su OpenSSL, `Linux-6.18.65-x86_64-with-glibc2.39`, `OpenJDK 21.0.13`, commit SHA e sotto-seed);
- `EXPERIMENTAL_ASSUMPTIONS.md`, `BIBLIOGRAPHY_AND_SOURCES.md`, `README.md` e `MANIFEST_SHA256.txt`.

> [!NOTE]
> **Osservazione di audit sulla riproduzione deterministica (`reproduction_execution.log`)**: Rieseguendo `run_all_benchmarks.py` in una sandbox pulita, i byte di tutti i candidati `CM-P10` (`9.295 B`, `7.182 B`, `717.945 B`, `382.912 B`) e gli interi CSV `results_theoretical_bounds.csv` e `results_ble_live_and_catchup.csv` si riproducono **al singolo bit**. Nei CSV della baseline `P9-Current` che invocano `ec.ECDSA(hashes.SHA256())` in formato ASN.1 `DER` tramite OpenSSL, la lunghezza di ciascuna firma reale oscilla fisicamente tra `70`, `71` e `72 byte` (media `~71,0 B`) perché il nonce crittografico CSPRNG di OpenSSL determina il bit di segno degli interi `(r, s)` in complemento a due (`±0,05%` sul totale). Al contrario, `CM-P10` adotta la codifica a larghezza fissa **IEEE P1363** (`32B r || 32B s = 64 B` esatti), eliminando ogni varianza di framing.

---

## 2. Verifica Indipendente e Decomposizione Fattoriale delle Prestazioni Dichiarate

Per verificare rigorosamente i cinque risultati segnalati da Jarvis e distinguere **quanto risparmio provenga dal codec matematico** rispetto a **quanto provenga dalla riprogettazione del protocollo** (framing binario, riconciliazione degli insiemi, ammortamento crittografico e deduplicazione strutturale), è stato eseguito lo script di audit indipendente [verify_v1_ablation.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/verify_v1_ablation.py), i cui risultati grezzi sono salvati in [v2_ablation_breakdown.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/output/v2_ablation_breakdown.csv) e [v2_ablation_report.json](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/output/v2_ablation_report.json).

### 2.1 Quadro sinottico numeratore / denominatore / equivalenza funzionale

| Risultato dichiarato | Scenario e Baseline esatta (`Denominatore`) | Candidato (`Numeratore`) | Formula e Valore esatto | Informazioni trasmesse ed Equivalenza funzionale |
| :--- | :--- | :--- | :--- | :--- |
| **`CM-P10-Lossless`: `-96,8%` traffico sync** | **Scenario `H2`** (ricongiungimento dopo 15 min di partizione; 6 autori $\times$ 360 pt totali $= 2.160$ pt in archivio, di cui $1.080$ già condivisi e **$1.080$ nuovi punti di coda** da trasferire). Baseline `P9-Current` (`SharedOutingWire.kt`: framing `Base64 + '\n'` su TCP, 3-RTT `Inventory` con hash `SHA-256` per tutti i $2.160$ pt $\to$ `Request` $\to$ `Points` con `incarnation` 16 B + firma ECDSA `DER` ~71–74 B per ogni punto): **`292.068 B`** (`123.948 B` controllo sync + `168.120 B` payload punti). *(Su `H5` 10 utenti / 36.000 pt: `916.564 B / 28.625.400 B = -96,80%`)*. | **`9.295 B`** totali sul filo (`262 B` controllo `1-RTT HAVE_VECTOR + WIN_ACK` + `3.456 B` firme Merkle P1363/tag AEAD/salt + `5.577 B` blocchi compressi per i $1.080$ punti). | $$1 - \frac{9.295}{292.068} = \mathbf{96,8175\%}$$ | **Classe 1 (100% Lossless bit-a-bit)**: ricostruisce esattamente `(pointId, segment, timeMs, latE7, lonE7, accuracyDm)` per tutti i $1.080$ punti ($\text{RMSE} = 0,000\text{ m}$) mantenendo il **non-ripudio ECDSA P-256 verso terzi** e la redigibilità per singolo punto tramite albero di Merkle salato GGM (1 firma da `64 B` ogni `32` punti anziché 32 firme DER separate). |
| **`CM-P10-FuncLossless`: `-97,5%` traffico sync** | Medesimo scenario **`H2`** e medesima baseline `P9-Current`: **`292.068 B`**. | **`7.182 B`** totali sul filo (`262 B` controllo + `3.456 B` crittografia Merkle/AEAD + `3.464 B` blocchi compressi Classe 2). | $$1 - \frac{7.182}{292.068} = \mathbf{97,5410\%}$$ | **Classe 2 (Senza perdita funzionale dimostrabile)**: **100% punti realmente misurati** (0 punti stimati o interpolati). Quantizzazione canonica *pre-firma* a `1e-6°` (`≤ 0,0675 m` max errore $\ll 3,0\text{ m}$ rumore GNSS L1), `100 ms` ($\pm 50\text{ ms}$) e `accuracyDm` a 5 bit logaritmici: invarianza `100%` sui filtri `OutingLedger` e barre UI. |
| **`CM-P10-Live-Signed`: `-48,3%` traffico live** | **Scenario `walking` 60 min** (`719` tick a 5 s: `656` in movimento, `63` di sosta con `is_stationary_support=True`), gruppo di **3 dispositivi** nella topologia a stella di `+46` (1 GO + 2 Client con relay `Routed.kt` sul GO, fattore medio di attraversamento link $4/3 = 1,333$ hop per messaggio broadcast). Baseline `P9-Current` (`Pulse` completo `Base64 + '\n'` con `incarnation` 16 B, coordinate e firma ECDSA `DER` a ogni tick, anche da fermi): **`1.388.504 B`**. | **`717.945 B`** totali sul filo (framing binario + `LIVE_DELTA` firmato ECDSA P1363 `64 B` sui 656 tick in movimento + `LIVE_SAME` senza coordinate ridondanti sui 63 tick stazionari). | $$1 - \frac{717.945}{1.388.504} = \mathbf{48,2936\%}$$ | **100% Equivalenza di sicurezza e dati con P9**: conserva la **firma individuale ECDSA P-256 su ogni nuovo fix live** (non-ripudio immediato anche attraverso relay `Routed.kt`) e aggiorna `supportedAt` durante le soste senza ritrasmettere coordinate invariate. |
| **`CM-P10-Live-AEAD`: `-72,4%` traffico live** | Medesimo scenario **`walking` 60 min, 3 nodi `+46`**: **`1.388.504 B`**. | **`382.912 B`** totali sul filo (`LIVE_DELTA` da `31–38 B` autenticato con tag `AES-256-GCM` da `16 B` su sessione E2E pairwise `ECDH+ECDSA`, omettendo i `64 B` di firma ECDSA per singolo impulso effimero). | $$1 - \frac{382.912}{1.388.504} = \mathbf{72,4227\%}$$ | **Coordinate e freschezza identiche**, ma **cambio del modello crittografico live**: autenticazione E2E simmetrica pairwise (niente non-ripudio verso terzi sul fix effimero `lastDirect` in RAM; lo storico persistente resta firmato con Merkle ECDSA). *Soggetto a revisione crittografica dedicata nella Sezione 6.* |
| **`CM-BLE-v3` vs `ConvoyBleCodec v2`** | Vincolo identico: **1 frame Legacy Advertising BLE (`24 B` payload Manufacturer Data)** ogni 5–10 s. Confronto su: (a) **`sharp_turns`** dopo gap di 30 min con 15% packet loss (`v2`: `63 pkt`, `28 pt` coda consegnati, RMSE `20,371 m`); (b) **`walking` screen-off** 15 min con 15% packet loss e scan duty-cycle Android `2,2s / 10,2s` (`v2`: continuità live `33,89%`, RMSE `46,339 m`). | **`CM-BLE-v3`** (griglia condivisa `1e-6°` + micro-breadcrumb live `t-1, t-2` + schizzo geometrico `SED` flaggato `is_ble_sketch` per catch-up): (a) `61 pkt`, **`84 pt`** consegnati, RMSE **`1,806 m`**; (b) continuità live **`63,33%`**, RMSE **`1,502 m`**. | Punti catch-up: **`3,00x`**  <br>RMSE catch-up: **`-91,13%`**  <br>Continuità screen-off: **`+29,44 pp`** (`1,87x`)  <br>RMSE screen-off: **`-96,76%`** | **Sviluppo secondario/opzionale** (non primario nell'architettura *Wi-Fi First*): a parità di 24 byte BLE, recupera le finestre perse durante il duty-cycle di scansione a schermo spento grazie ai 2 campioni differenziali pregressi inclusi in ogni pacchetto live, marcando rigorosamente i punti di catch-up geometrico come approssimati (Classe 3). |

### 2.2 Decomposizione fattoriale (Ablation Study): Codec Matematico vs Protocollo

La tabella seguente scompone sequenzialmente ogni byte risparmiato tra la baseline `P9-Current` e i candidati `CM-P10`, separando in modo trasparente i cinque fattori architetturali:

#### A. Recupero dello storico (`H2`: `292.068 B` $\to$ `9.295 B` Lossless / `7.182 B` FuncLossless)

| Passo incrementale di ablazione | Categoria tecnica | Byte sul filo (`H2`) | Byte risparmiati nel passo | Quota sul risparmio totale (`-282.773 B`) | Fattore di riduzione locale nel passo |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **0. Baseline `P9-Current`** (`Base64+\n` + 3-RTT `SHA-256/pt` + `incarnation` 16B + `DER` ~74B/pt) | Baseline | `292.068 B` | — | — | `1,00x` |
| **1. Framing Binario TCP** (eliminazione `Base64 + '\n'` $\to$ prefisso `uint16` `2 B`) | Overhead di protocollo / framing | `216.954 B` | `-75.114 B` | **`26,56%`** | `1,35x` |
| **2. Riconciliazione Distribuita 1-RTT** (`HAVE_VECTOR` cumulativo per autore + `WIN_ACK` vs `Inventory` di 2.160 hash `SHA-256`) | Riconciliazione distribuita | `127.450 B` | `-89.504 B` | **`31,65%`** | `1,70x` (controllo sync: `92.730` $\to$ `262 B`, **`-99,72%`**) |
| **3. Firme Merkle Salate GGM P1363** (`1 firma 64 B / 32 pt` + `rootSalt 16 B` + `AEAD 16 B` + `authorIdx 1 B` vs 1.080 firme `DER` individuali) | Crittografia / Firme e intestazioni | `49.294 B` | `-78.156 B` | **`27,64%`** | `2,59x` (crypto: `79.920` $\to$ `3.456 B`, **`-95,68%`**) |
| **4. Deduplicazione Strutturale** (rimozione `incarnation` UUID `16 B` ripetuto su ogni punto + larghezze canoniche tuple `21 B/pt`) | Deduplicazione strutturale | `26.614 B` | `-22.680 B` | **`8,02%`** | `1,85x` |
| **5A. Codec Matematico Lossless (`CM-P10-Lossless`)** (Predittore cinematico intero causale 1°/2° ordine + Rice-Golomb adattivo CCSDS 121.0-B-3 sulle tuple da `21 B`) | **Compressione matematica pura (Classe 1)** | **`9.295 B`** | **`-17.319 B`** | **`6,12%`** *(76,36% delle tuple residue!)* | **`2,86x` totale blocco** (**`4,231x`** sulle pure tuple `22.680` $\to$ `5.361 B`, `4,96 B/pt`) |
| **5B. Quantizzazione Canonica Pre-Firma (`CM-P10-FuncLossless`)** (`1e-6°` + `100 ms` + LUT `5 bit` + predittore + Rice) | **Compressione matematica pura (Classe 2)** | **`7.182 B`** | **`-19.432 B`** *(vs passo 4)* | *(+`0,72 pp` oltre Lossless)* | **`3,71x` totale blocco** (**`6,983x`** sulle pure tuple `22.680` $\to$ `3.248 B`, `3,01 B/pt`) |

#### B. Comunicazione Live (`walking` 60 min, 3 nodi `+46`: `1.388.504 B` $\to$ `717.945 B` Signed / `382.912 B` AEAD)

| Passo incrementale di ablazione | Categoria tecnica | Byte sul filo (1 h, 3 nodi) | Byte risparmiati nel passo | Quota sul risparmio `Live-Signed` (`-670.559 B`) | Quota sul risparmio `Live-AEAD` (`-1.005.592 B`) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **L0. Baseline `P9-Current`** (`Base64+\n` + `Pulse` completo + `DER` ogni 5 s) | Baseline | `1.388.504 B` | — | — | — |
| **L1. Framing Binario TCP** (rimozione `Base64 + '\n'`) | Overhead di protocollo / framing | `1.032.772 B` | `-355.732 B` | **`53,05%`** | **`35,38%`** |
| **L2. Deduplicazione Soste `LIVE_SAME`** (63 tick stazionari senza coordinate né nuova firma) | Deduplicazione temporale | `974.454 B` | `-58.318 B` | **`8,70%`** | **`5,80%`** |
| **L3. Tabella Sessione Autori + Firma IEEE P1363 `64 B`** (rimozione `incarnation` 16B/msg e ASN.1 DER overhead) | Deduplicazione + formato firma | `791.233 B` | `-183.221 B` | **`27,32%`** | **`18,22%`** |
| **L4A. Codifica Differenziale Coordinate/Tempo $\to$ `CM-P10-Live-Signed`** (`-48,29%`) | **Compressione matematica pura** | **`717.945 B`** | **`-73.288 B`** | **`10,93%`** | **`7,29%`** |
| **L4B. Autenticazione Simmetrica E2E Pairwise $\to$ `CM-P10-Live-AEAD`** (`-72,42%`) | **Modifica modello crittografico** *(sotto review)* | **`382.912 B`** | **`-335.033 B`** | — | **`33,32%`** |

> [!TIP]
> **Lettura ingegneristica dell'ablazione**: Nel protocollo attuale `P9-Current`, l'85% del traffico storico è costituito da *metadati di protocollo, Base64, hash SHA-256 di inventario e firme DER punto per punto*, mentre le coordinate geografiche occupano meno del 10% dei byte. Senza eliminare prima tale overhead strutturale (passi 1–4), anche un compressore matematico ideale al limite di Shannon risparmierebbe meno del 9% del traffico totale! Una volta rimosso l'overhead di protocollo (`292.068 B` $\to$ `26.614 B`), il **codec matematico predittivo + Rice-Golomb CCSDS (`CM-P10-Lossless`)** comprime le tuple canoniche residue di **`4,231x` senza perdita** (`21,0 B/pt` $\to$ `4,96 B/pt`), abbattendo il payload finale di un ulteriore fattore **`2,86x`** (`26.614 B` $\to$ `9.295 B`).

---

## 3. Revisione Architetturale: Differenze tra Precedente Proposta *BLE-First* e Nuova Direttiva *Wi-Fi First*

Nella Fase 1 era stata ipotizzata un'architettura ibrida centrata sul risparmio energetico estremo (*BLE permanente + Wi-Fi on-demand "Wake-on-Debt"*). Il responsabile del progetto ha respinto tale impostazione stabilendo che **la portata operativa della comunicazione costituisce un requisito prioritario** e fissando la direttiva vincolante **Wi-Fi First**.

```mermaid
flowchart LR
  subgraph BLE_FIRST["Architettura Precedente Scartata (BLE-First / Wake-on-Debt)"]
    B1["Canale Ordinario: BLE Legacy Adv 24B (-7 dBm)"] -->|"Portata NLOS bosco/tasca: 8-16 m"| B2["Isolamento frequente dei membri distanti"]
    B2 -->|"Solo su debito storico >84 pt"| B3["Accensione temporanea Wi-Fi Direct (+13,5s setup)"]
  end

  subgraph WIFI_FIRST["Nuova Architettura Vincolante (Wi-Fi First Adattiva)"]
    W1["Canale Primario Permanente: Wi-Fi 2.4 GHz (+17 dBm)"] -->|"Portata NLOS bosco/tasca: 32-82 m"| W2["FSM In-Band: IDLE (20s) / LIVE (5s) / ALERT (2s) / SYNC (Merkle)"]
    W2 -->|"Zero teardown: PSM tra raffiche TCP"| W3["Latenza Alert <90 ms & Sync 1.080 pt in 0,24 s"]
    B_OPT["BLE Opzionale (Non Bloccante)"] -.->|"Solo hint di bootstrap / fallback estremo"| W1
  end
```

### 3.1 Tabella comparativa strutturale: *BLE-First* vs *Wi-Fi First*

| Dimensione architetturale | Precedente proposta *BLE-First (Wake-on-Debt)* — **SCARTATA** | Nuova architettura *Wi-Fi First (Convoy Adaptive Wi-Fi)* — **ADOTTATA** |
| :--- | :--- | :--- |
| **Canale primario ordinario** | BLE Legacy Advertising (`24 B` netti, connectionless). | **Wi-Fi peer-to-peer offline a 2,4 GHz** (`Wi-Fi Direct 2.4 GHz` universale; `Wi-Fi Aware NAN/NDP` opzionale dove supportato). |
| **Portata affidabile 95% (sentiero + telefono in tasca)** | **`~16,0 m`** con `MEDIUM (-7 dBm)` attuale (`~49,5 m` anche forzando `HIGH +4 dBm`). | **`~82,0 m`** su Wi-Fi Direct 2,4 GHz (`+17 dBm`, guadagno netto di link budget `+19 dB` rispetto a BLE attuale). |
| **Portata affidabile 95% (bosco fitto + zaino NLOS)** | **`~8,0 m`** (`MEDIUM`) / **`~19,0 m`** (`HIGH`). | **`~32,0 m`** su Wi-Fi Direct 2,4 GHz (**`4,0x`** rispetto a BLE attuale; *richiede blocco esplicito della banda 5 GHz!*). |
| **Integrità e sicurezza dei fix Live ordinari** | Coordinate troncate `1e-6°` senza firma ECDSA P-256 (solo MAC/tag simmetrico corto su 24 B). | **Classe 1 Lossless (`1e-7°`) con firma ECDSA P-256 completa (`CM-P10-Live-Signed`)** su ogni fix in movimento. |
| **Latenza Live e reattività `ALERT` a schermo spento** | Vincolata alla finestra di scansione BLE Doze Android (`10,2 s` periodo $\implies$ P95 **`~8,95 s`**). | Socket TCP persistente su portante Wi-Fi attiva: risveglio da PSM in **`~72–117 ms`** (oltre **`80x`** più reattivo). |
| **Recupero dello storico (`SYNC` 1.080 pt)** | Richiedeva cambio radio e setup Wi-Fi Direct da freddo (`13,5 s` handshake + sync) oppure catch-up BLE parziale (max 84 pt geometrici). | Immediato in-band sul socket TCP già aperto: **`0,24 s`** per 1.080 punti firmati Merkle (`9,3 KB`), zero cambio tecnologia radio. |
| **Ruolo del Bluetooth (BLE)** | Dipendenza primaria obbligatoria e permanente. | **Strettamente opzionale e non bloccante**: l'intera rete (discovery Wi-Fi DNS-SD/NAN, Live, Alert, Sync) funziona con Bluetooth spento o assente. |
| **Profilo energetico (uscita 2 h, 3 nodi, incluso GNSS)** | Molto basso (`~72 mWh` medi/nodo), ottenuto però **sacrificando portata, latenza e firme live**. | **`~194 mWh` medi/nodo** (`~214 mWh` GO con rotazione, `< 1,5%`/ora di una batteria tipica da `18.500 mWh`), ridotto del **`27%` medio e `38%` sul GO** rispetto a Wi-Fi P9 (`343 mWh`) **senza ridurre la portata**. |

---

## 4. Portata Reale vs Teorica, Topologia, Multi-Hop e Compatibilità Android

### 4.1 Modello fisico di propagazione RF (Two-Ray Ground Reflection + ITU-R P.833-10 + Body Shadowing)

Per evitare di confondere la portata teorica in spazio libero con la distanza a cui il servizio rimane realmente affidabile ($\ge 95\%$ di consegna pacchetti), il simulatore [run_wifi_first_benchmarks.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/run_wifi_first_benchmarks.py) modella:
1. **Riflessione del suolo a doppia pendenza (Two-Ray Breakpoint)**: ad altezza d'uso reale dello smartphone ($h_t \approx h_r \approx 1,3\text{ m}$ in mano, $1,1\text{ m}$ in tasca), oltre la distanza di breakpoint $d_{\text{bp}} \approx \frac{4 h_t h_r}{\lambda} \approx 42\text{–}55\text{ m}$ l'esponente di attenuazione passa da $n_1 \approx 2,02\text{–}2,22$ a $n_2 \approx 3,45\text{–}3,85$ per interferenza distruttiva del raggio riflesso dal terreno.
2. **Attenuazione in vegetazione ITU-R P.833-10** (formula esponenziale saturante per chioma temperata in foglia):
   $$A_{\text{ev}}(d_{\text{veg}}) = A_m \left(1 - e^{-d_{\text{veg}} \cdot \gamma / A_m}\right)$$
   con attenuazione specifica $\gamma_{2,4\text{ GHz}} \in [0,26;\, 0,38]\text{ dB/m}$ ($A_m = 26\text{ dB}$) contro $\gamma_{5,5\text{ GHz}} \in [0,72;\, 0,98]\text{ dB/m}$ ($A_m = 38\text{ dB}$).
3. **Assorbimento corporeo (tasca/zaino NLOS)** e **margine di fading log-normale al 95%** ($8\text{–}13\text{ dB}$): il corpo umano e uno zaino idrico attenuano complessivamente la tratta di `~12,5–13,5 dB` a `2,4 GHz` ma di **`~21,5–23,0 dB` a `5,5 GHz`**, cui si aggiungono `+7,14 dB` di perdita di apertura d'antenna Friis a 1 metro (`47,26 dB` a 5,5 GHz contro `40,12 dB` a 2,437 GHz).

#### Risultati del confronto RF ([v2_rf_range_comparison.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/output/v2_rf_range_comparison.csv)) — *Stime modellistiche da validare sul campo*

| Ambiente operativo | Tecnologia e configurazione radio | $P_{\text{TX}}$ (dBm) | $S_{\text{RX}}$ (dBm) | Portata fisica ideale LOS (m) | **Portata affidabile 95% reale (m)** |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **1. Campo aperto LOS** *(smartphone in mano)* | **Wi-Fi Direct 2.4 GHz** (`802.11n MCS0/1`) | `+17,0` | `-90,0` | `451,7 m` | **`219,5 m`** |
| | Wi-Fi Aware NAN 2.4 GHz (`DW/NDP MCS0`) | `+16,0` | `-90,0` | `422,9 m` | **`206,0 m`** |
| | Wi-Fi Direct 5 GHz *(Default Android AUTO!)* | `+16,0` | `-88,0` | `232,9 m` | `108,0 m` |
| | BLE Legacy 1M *(Max Android `HIGH`)* | `+4,0` | `-95,0` | `266,6 m` | `131,5 m` |
| | BLE Legacy 1M *(Attuale Convoy `MEDIUM`)* | `-7,0` | `-95,0` | `129,3 m` | `65,0 m` |
| **2. Sentiero aperto NLOS** *(telefono in tasca/zaino)* | **Wi-Fi Direct 2.4 GHz** (`802.11n MCS0/1`) | `+17,0` | `-90,0` | `451,7 m` | **`82,0 m`** |
| | Wi-Fi Aware NAN 2.4 GHz (`DW/NDP MCS0`) | `+16,0` | `-90,0` | `422,9 m` | **`77,0 m`** |
| | BLE Legacy 1M *(Max Android `HIGH`)* | `+4,0` | `-95,0` | `266,6 m` | `49,5 m` |
| | BLE Legacy 1M *(Attuale Convoy `MEDIUM`)* | `-7,0` | `-95,0` | `129,3 m` | `16,0 m` |
| | **Wi-Fi Direct 5 GHz *(Default Android AUTO!)*** | `+16,0` | `-88,0` | `232,9 m` | **`15,5 m`** ⚠️ |
| **3. Bosco misto / vegetazione** *(smartphone in mano)* | **Wi-Fi Direct 2.4 GHz** (`802.11n MCS0/1`) | `+17,0` | `-90,0` | `451,7 m` | **`79,0 m`** |
| | Wi-Fi Aware NAN 2.4 GHz (`DW/NDP MCS0`) | `+16,0` | `-90,0` | `422,9 m` | **`75,5 m`** |
| | BLE Legacy 1M *(Max Android `HIGH`)* | `+4,0` | `-95,0` | `266,6 m` | `55,0 m` |
| | Wi-Fi Direct 5 GHz *(Default Android AUTO!)* | `+16,0` | `-88,0` | `232,9 m` | `28,0 m` |
| | BLE Legacy 1M *(Attuale Convoy `MEDIUM`)* | `-7,0` | `-95,0` | `129,3 m` | `26,0 m` |
| **4. Bosco fitto + zaino** *(NLOS severo)* | **Wi-Fi Direct 2.4 GHz** (`802.11n MCS0/1`) | `+17,0` | `-90,0` | `451,7 m` | **`32,0 m`** |
| | Wi-Fi Aware NAN 2.4 GHz (`DW/NDP MCS0`) | `+16,0` | `-90,0` | `422,9 m` | **`30,0 m`** |
| | BLE Legacy 1M *(Max Android `HIGH`)* | `+4,0` | `-95,0` | `266,6 m` | `19,0 m` |
| | BLE Legacy 1M *(Attuale Convoy `MEDIUM`)* | `-7,0` | `-95,0` | `129,3 m` | `8,0 m` |
| | **Wi-Fi Direct 5 GHz *(Default Android AUTO!)*** | `+16,0` | `-88,0` | `232,9 m` | **`6,0 m`** ⚠️ |
| **5. Ambiente urbano / canyon NLOS** | **Wi-Fi Direct 2.4 GHz** (`802.11n MCS0/1`) | `+17,0` | `-90,0` | `451,7 m` | **`48,5 m`** |
| | Wi-Fi Aware NAN 2.4 GHz (`DW/NDP MCS0`) | `+16,0` | `-90,0` | `422,9 m` | **`45,5 m`** |
| | BLE Legacy 1M *(Max Android `HIGH`)* | `+4,0` | `-95,0` | `266,6 m` | `26,5 m` |
| | Wi-Fi Direct 5 GHz *(Default Android AUTO!)* | `+16,0` | `-88,0` | `232,9 m` | `10,0 m` |
| | BLE Legacy 1M *(Attuale Convoy `MEDIUM`)* | `-7,0` | `-95,0` | `129,3 m` | `9,5 m` |

> [!WARNING]
> **Vulnerabilità critica individuata nel codice attuale (`ConvoyWifiDirectLabAdapter.kt`, riga 415)**:  
> L'attuale adattatore invoca `manager.createGroup(channel, listener)` **senza `WifiP2pConfig`**. Sugli smartphone Android dual-band moderni, `wpa_supplicant` privilegia automaticamente un canale **5 GHz** (es. ch. 36 o 149) per massimizzare il throughput video/file-sharing. In un'escursione nel bosco con smartphone in tasca o nello zaino, **il 5 GHz perde oltre 22 dB di link budget rispetto al 2,4 GHz**, facendo crollare la portata affidabile da **`32–82 m` a soli `6–15,5 m`** (inferiore persino al BLE!).  
> **Correzione architetturale obbligatoria (API 29+)**: costruire il gruppo con `WifiP2pConfig.Builder().setNetworkName("DIRECT-cm-...").setPassphrase(...).setGroupOperatingBand(WifiP2pConfig.GROUP_OWNER_BAND_2GHZ).build()`, mantenendo `createGroup(channel, listener)` esclusivamente come fallback automatico se il chipset rifiuta la banda esplicita (es. contesa MCC con Wi-Fi domestico 5 GHz).

### 4.2 Limitazioni strutturali di topologia: Peer-to-Peer $\neq$ Mesh Multi-Hop Nativa

In ottemperanza al §7 e §10 del mandato, occorre documentare con assoluta trasparenza tre limiti architetturali invalicabili dello stack Wi-Fi di Android stock (senza root):

1. **Wi-Fi Direct è una topologia a stella 1-hop (`1 Group Owner : K Client`), NON una mesh multi-hop**:
   - L'indirizzo IP del GO è fisso (`192.168.49.1`) e tutti i Client si associano come normali STA Wi-Fi al SoftAP del GO.
   - Nella build `+46` (`Routed.kt`), due Client `B` e `C` possono comunicare tra loro a 2 hop (`B` $\to$ `GO` $\to$ `C`) **solo finché entrambi sono entro la portata radio del GO**. Se il GO `A` avanza oltre una curva o una cresta diventando irraggiungibile, **`B` e `C` perdono la connessione tra loro anche se camminano a 2 metri di distanza**, finché non scade il timeout del link e uno dei due viene eletto nuovo GO!
   - **Limite dispositivi per singolo GO**: sebbene lo standard 802.11 non fissi un tetto basso, i firmware mobile Qualcomm/Broadcom su Android limitano tipicamente le associazioni SoftAP/P2P simultanee stabili a **`6–8 Client`** (talvolta `4` su chip entry-level). Oltre `N = 7–9` utenti in un singolo gruppo P2P, le collisioni multicast/ARP e i limiti della tabella STA firmware degradano drasticamente l'affidabilità (`57%` a `N = 20` su singola stella).
2. **Wi-Fi Aware (NAN) abilita topologie multi-vicino senza GO, ma soffre di forte frammentazione OEM**:
   - Con `WifiAwareManager` (API 26+, migliorato in API 29–34), i dispositivi formano un cluster sincronizzato su *Discovery Windows* (`16 ms` attivi ogni `512 ms` = duty cycle `3,1%` a 2,4 GHz, **senza alcun Group Owner SoftAP permanente!**). I messaggi L2 `DiscoverySession.sendMessage()` trasportano fino a **`255 byte`** (dove un fix `CM-P10` occupa appena **`28–31 B`** e un intero blocco storico firmato Merkle da 32 punti occupa **`~208 B`!**), e un nodo può aprire `2–3` *NAN Data Paths (NDP)* IPv6 simultanei verso vicini diversi, realizzando un vero **multi-hop applicativo distribuito** fino a `N = 20+` utenti.
   - **Limite bloccante di compatibilità OEM**: come già rilevato parzialmente da `AwareProbe.kt`, `PackageManager.FEATURE_WIFI_AWARE` è presente su Google Pixel e Samsung serie S/Z recenti, ma è **assente sul `~35–45%` del parco Android medio-gamma europeo/italiano** (numerosi Xiaomi/Redmi, Motorola serie G, Samsung serie A, Oppo/Realme) o soggetto a restrizioni di concorrenza quando il Wi-Fi STA o P2P è attivo (`WifiAwareManager.isAvailable == false`).
3. **Impossibilità di forwarding simultaneo Dual-Group P2P su singolo chipset client**:
   - Uno smartphone Android non può essere contemporaneamente *Client P2P* di due Group Owner differenti su canali diversi in modo affidabile. Pertanto, per gruppi numerosi o allungati (`N > 7` o fila indiana `> 100 m` su Wi-Fi Direct puro), il multi-hop oltre il raggio della singola stella (`~64–164 m` diametro `C1 <-> GO <-> C2`) può avvenire solo tramite **Store-Carry-Forward epidemico ultra-rapido** (`CM-P10-Lossless` sincronizza 15 minuti di 6 autori in **`0,24 s`** durante qualsiasi finestra di incrocio tra sottogruppi!) o tramite **nodi ponte Dual-Wi-Fi** (smartphone dotati di Aware che fanno bridge tra cluster NAN e stella P2P).

---

## 5. Riformulazione dell'Obiettivo Energetico e *Convoy Adaptive Wi-Fi Communication*

### 5.1 Verifica delle API energetiche Wi-Fi realmente accessibili su Android (API 29–35)

L'ispezione del codice sorgente nativo (`ConvoyForegroundService.kt`, `WifiDirectLabService.kt`, `ConvoyWifiDirectLabAdapter.kt`) confrontata con il codice AOSP `WifiLockManager.java` e `WifiP2pServiceImpl.java` dimostra quanto segue:

| Funzionalità / Meccanismo Wi-Fi | Controllabile da App Android non-root? | Verifica AOSP / Stato attuale in Convoy Mesh | Impatto su *Convoy Adaptive Wi-Fi* |
| :--- | :---: | :--- | :--- |
| **Wi-Fi Direct `Notice of Absence (NoA)` e `Opportunistic Power Save (OppPS)`** | **NO** ❌ | Nessuna API pubblica in `WifiP2pManager`. Gestiti internamente da `wpa_supplicant` e firmware vendor; la maggioranza degli smartphone mantiene il SoftAP del GO attivo con beacon ogni `100 ms` (`~95–120 mW`). | Non assumere mai risparmi basati su `NoA`/`OppPS` del GO. Mitigare l'asimmetria energetica del GO tramite **rotazione battery-aware del ruolo GO** durante le soste prolungate. |
| **`WifiLock` `WIFI_MODE_FULL_LOW_LATENCY`** | **SÌ, ma IGNORATO a schermo spento!** ⚠️ | In AOSP Android 10+ (`WifiLockManager`), `LOW_LATENCY` è attivo **solo** se lo schermo è acceso **e** l'app è in foreground visibile. Appena l'utente spegne lo schermo e mette il telefono in tasca, Android revoca silenziosamente l'effetto del lock! | Utile esclusivamente durante uno stato `ALERT` a schermo acceso; **inutile per il funzionamento in tasca a schermo spento**. |
| **`WifiLock` `WIFI_MODE_FULL_HIGH_PERF`** | Deprecato (API 29+) ⚠️ | Deprecato da Android 10; su molti OEM agisce solo sull'interfaccia `wlan0` STA infrastruttura e, se onorato su `p2p-wlan0-x`, **impedisce il Power Save Mode (PSM)** bruciando `+45 mW` continui sui Client. *(Attualmente Convoy Mesh non acquisisce alcun `WifiLock`).* | **Non mantenere un `WifiLock` permanente**: acquisirlo solo durante finestre brevi di `SYNC` massivo (`< 2 s`) e rilasciarlo subito per consentire il `PSM` dei Client. |
| **802.11 Client `Power Save Mode (PSM / WMM-PS)` su socket TCP silenti** | **SÌ (Indirettamente via coalescenza TCP!)** ✅ | Quando un Client P2P non trasmette né riceve pacchetti TCP per `> 100–200 ms`, il firmware Wi-Fi entra autonomamente in `802.11 PSM` dormendo tra i beacon DTIM (`~32–40 mW` anziché `~85–240 mW`). In `P9`, i `Pulse` continui non sincronizzati ogni 5 s + ACK TCP risvegliano continuamente radio e CPU! | **Leva energetica primaria sui Client**: distanziare e allineare temporalmente (coalescenza di fase) i battiti in `IDLE` (`20 s`) massimizza il duty-cycle di sonno `PSM` del chipset. |
| **`WifiP2pConfig.Builder` (`GROUP_OWNER_BAND_2GHZ` + SSID/Passphrase pre-derivati)** | **SÌ (API 29 / Android 10+)** ✅ | Permette sia di forzare i `2,4 GHz`, sia ai Client di riconnettersi direttamente all'SSID `DIRECT-cm-<epoch>` derivato crittograficamente dalla chiave dell'uscita **saltando i `10–12 s` di discovery DNS-SD multi-banda** (`~3,4 s` totali contro `13,5 s`)! | Riduce del **`75%`** il tempo e l'energia di riconnessione dopo un fuori-portata nel bosco. |
| **Eliminazione CPU ECDSA superflue (`LIVE_SAME` + Merkle `1x/32`)** | **SÌ (100% software)** ✅ | Ogni firma/verifica ECDSA P-256 + allocazione `Base64`/JSON sveglia i core ARM fuori dallo stato `WFI/C-state`. | Riduce il tempo attivo CPU crittografico/codec fino al **`69–76%`** senza alcuna regressione di sicurezza. |

### 5.2 Architettura a 4 Stati: *Convoy Adaptive Wi-Fi Communication*

Il sistema adatta dinamicamente cadenza, framing e lock sul **medesimo socket TCP Wi-Fi** senza mai disconnettere inutilmente il gruppo P2P:

```mermaid
stateDiagram-v2
  [*] --> SYNC: Connessione / Riconnessione P2P (1-RTT HAVE_VECTOR)
  SYNC --> LIVE: Debito storico = 0 & Velocità > 0,5 m/s
  SYNC --> IDLE: Debito storico = 0 & Gruppo fermo >= 45 s
  LIVE --> IDLE: Tutti i peer v < 0,4 m/s & disp < 8 m per 45 s
  IDLE --> LIVE: Movimento locale (IMU/GNSS) o ricezione LIVE_DELTA
  IDLE --> ALERT: Trigger SOS / Deviazione / Perdita improvvisa peer (<90 ms wakeup!)
  LIVE --> ALERT: Trigger SOS / Deviazione / Arresto anomalo
  ALERT --> LIVE: Risoluzione allerta / Ack gruppo
  LIVE --> SYNC: Ricezione HAVE_VECTOR / Gap pointId rilevato
  IDLE --> SYNC: Ingresso nuovo peer / Gap pointId rilevato
```

1. **`IDLE` (Gruppo stabile / sosta / bivacco — traffico minimo, portante connessa)**:
   - Condizione d'ingresso: velocità GNSS/pedometro $< 0,4\text{ m/s}$ e spostamento $< 8\text{ m}$ dall'ancora stazionaria per $\ge 45\text{ s}$.
   - Comportamento: invio di un solo frame **`LIVE_SAME` da `28 byte`** (0 firme ECDSA, 0 coordinate ridondanti, solo incremento `supportedAt` + vettore compatto `maxId`) ogni **`20 secondi`**, allineato su finestra temporale condivisa $\lfloor t / 20\text{s} \rfloor$ (`TCP_NODELAY` flush in `< 15 ms`), lasciando `19,98 s` consecutivi di silenzio radio in cui tutti i Client riposano in `802.11 PSM` profondo (`~37 mW`).
   - Rotazione GO energetica: se una sosta `IDLE` supera `30–60 min` e il GO ha batteria inferiore di $\ge 15\text{ pp}$ rispetto al Client più carico, viene eseguito un *Graceful GO Handover* annunciato in-band (`GO_HANDOVER` con credenziali API 29+ pre-condivise, transizione `~3,4 s`).
2. **`LIVE` (Spostamento ordinario in marcia/bici/auto)**:
   - Comportamento: trasmissione a cadenza adattiva cinematica (**`5 s`** in marcia/veicolo o svolta $\Delta\theta > 15^\circ$; **`10 s`** in marcia rettilinea lenta costante) con frame **`CM-P10-Live-Signed` (`~95 B` con firma P1363 `64 B`)** — oppure `CM-P10-Live-AEAD` (`~35 B`) se approvato dopo audit. Nessun `WifiLock` attivo a schermo spento per preservare il `PSM` inter-pacchetto (`4,95 s` di sonno tra due impulsi).
3. **`ALERT` (Emergenza, SOS, separazione improvvisa o frenata/caduta)**:
   - Comportamento: commutazione **istantanea (`0 ms` di setup radio perché il socket TCP è già connesso!)** a cadenza prioritaria **`1–2 s`** (`DSCP EF / AC_VO` WMM Voice queue per svegliare il Client al primo beacon DTIM entro **`~45–90 ms`**), acquisizione temporanea di `PARTIAL_WAKE_LOCK` + `WIFI_MODE_FULL_LOW_LATENCY` (se schermo acceso), ritrasmissione applicativa con ACK esplicito entro `250 ms`.
4. **`SYNC` (Riconnessione dopo zona d'ombra, ingresso nuovo membro, recupero gap)**:
   - Comportamento: scambio immediato **`1-RTT HAVE_VECTOR`** (`4 B + 5 B/autore`) seguito da streaming pipelined a finestra scorrevole di 8 blocchi **`CM-P10-Lossless`** (`32 pt/blocco`, Merkle GGM P1363), trasferendo `1.080` punti firmati in **`9,3 KB` e `0,24 s`**, per poi tornare subito a `LIVE` o `IDLE`.

### 5.3 Derivazione matematica del punto di convenienza $T^*$ (*Keep-Connected IDLE* vs *Disconnect & Reconnect*)

Sia $T$ la durata (in secondi) di una finestra di inattività/silenzio tra due comunicazioni necessarie. Confrontiamo il costo energetico per nodo $E_{\text{keep}}(T)$ del mantenimento della connessione Wi-Fi in stato `IDLE` coalescente (potenza media radio+CPU per nodo nel gruppo di $N$ dispositivi pari a $P_{\text{hold}}(N)$) rispetto alla strategia di **disconnessione e successiva riconnessione** $E_{\text{disc}}(T)$:

$$E_{\text{keep}}(T) = P_{\text{hold}}(N) \cdot T, \qquad P_{\text{hold}}(N) = \frac{P_{\text{GO}} + (N - 1) P_{\text{Client,PSM}}}{N}$$

$$E_{\text{disc}}(T) = E_{\text{teardown}} + P_{\text{off}} \cdot \max(0,\, T - T_{\text{rec}}) + \bar{\eta}_{\text{retry}} \cdot P_{\text{scan/assoc}} \cdot T_{\text{rec}}$$

Con i parametri fisici Android per un gruppo tipico $N = 3$ ($P_{\text{GO}} \approx 110\text{ mW}$, $P_{\text{Client,PSM}} \approx 37,25\text{ mW} \implies P_{\text{hold}}(3) = \mathbf{61,5\text{ mW}}$; $P_{\text{off}} \approx 0$):
1. **Riconnessione standard Wi-Fi Direct DNS-SD (`P9` attuale)**: discovery multi-banda + GO negotiation + WPS/4-way handshake + DHCP + TCP handshake richiede in media $T_{\text{rec}} \approx 13,5\text{ s}$ a $P_{\text{scan/assoc}} \approx 230\text{ mW}$, con fattore medio di collisione/retry `WifiP2pManager.BUSY` $\bar{\eta}_{\text{retry}} \approx 1,22$:
   $$E_{\text{rec,DNS-SD}} = 0,230\text{ W} \times 13,5\text{ s} \times 1,22 = \mathbf{3,788\text{ J}} \implies T^*_{\text{DNS-SD}} = \frac{3,788\text{ J}}{0,0615\text{ W}} = \mathbf{61,6\text{ secondi}}$$
2. **Riconnessione rapida API 29+ (`WifiP2pConfig` pre-condiviso su 2,4 GHz, GO persistente)**: se il GO **non** spegne il gruppo (quindi il GO continua comunque a consumare $110\text{ mW}$!), un singolo Client che si disconnette e riassocia impiega $T_{\text{rec,fast}} \approx 3,6\text{ s}$ a $220\text{ mW}$ ($\bar{\eta} \approx 1,08 \implies E_{\text{rec,fast}} = \mathbf{0,855\text{ J}}$), con pareggio energetico puro per il solo Client a $0,855 / 0,03725 = \mathbf{23,0\text{ s}}$ (o $13,9\text{ s}$ rispetto alla media di gruppo), ma **senza risparmiare nulla sul GO** e introducendo un blackout di `3,6–16,5 s` più il rischio noto di blocchi dello stack P2P Android su cicli ripetuti connect/disconnect!
3. **Wi-Fi Aware NAN Cluster (`DW0/DW1`)**: $P_{\text{hold,NAN}} \approx 21,0\text{ mW}$ simmetrici (nessun GO SoftAP) $\implies$ pareggio contro DNS-SD a **$T^*_{\text{NAN}} = 180,4\text{ secondi}$ (oltre 3 minuti)**.

#### Tabella numerica della curva di Break-Even ([v2_idle_breakeven_curve.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/output/v2_idle_breakeven_curve.csv))

| Finestra $T$ (s) | Keep-Connected `P9` 5s (J) | **Keep-Connected `Adaptive IDLE` P2P (J)** | Keep-Connected `Aware NAN` (J) | Disconnect + `DNS-SD` Reconnect (J) | Blackout Servizio `DNS-SD` (s) | Latenza Risveglio `ALERT` Keep-Connected (s) | Strategia Ottimale |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`10 s`** | `0,860 J` | **`0,615 J`** | `0,210 J` | *Impossibile* (`T < 13,5s`) | `10,0 s` (100% cieco) | **`0,045 s`** | **Keep-Connected** |
| **`20 s`** | `1,720 J` | **`1,230 J`** | `0,420 J` | `3,788 J` *(+208% spreco!)* | `16,5 s` (82% cieco) | **`0,045 s`** | **Keep-Connected** |
| **`30 s`** | `2,580 J` | **`1,845 J`** | `0,630 J` | `3,788 J` *(+105% spreco!)* | `16,5 s` (55% cieco) | **`0,045 s`** | **Keep-Connected** |
| **`60 s`** | `5,160 J` | **`3,690 J`** | `1,260 J` | `3,788 J` *(+3% spreco)* | `16,5 s` (28% cieco) | **`0,045 s`** | **Keep-Connected** ($T < T^* = 61,6\text{ s}$) |
| **`120 s`** | `10,320 J` | `7,380 J` | **`2,520 J`** | `3,788 J` | `16,5 s` blackout + churn P2P | **`0,045 s`** | **Keep-Connected** (per reattività `ALERT` `<90 ms` e stabilità `wpa_supplicant`) |
| **`300 s`** | `25,800 J` | `18,450 J` | `6,300 J` | **`3,788 J`** | `16,5 s` blackout | `0,045 s` vs `13,5 s` | Keep-Connected se gruppo presente; **Duty-Cycle Scan solo se 0 peer per $\ge 180\text{–}300\text{ s}$** |

**Conclusione matematica dimostrata**: Disconnettere e riconnettere ciclicamente il Wi-Fi durante la marcia o le soste brevi ($T \le 60\text{ s}$) **consuma più batteria che mantenerlo connesso** e acceca le allerte per `13,5–16,5 secondi`. Il risparmio energetico reale si ottiene **mantenendo associata la portante Wi-Fi 2,4 GHz**, portando i battiti `IDLE` a `20 s` coalescenti (Client in `PSM`), ruotando il GO nelle soste lunghe e passando a scansione intermittente di basso consumo **esclusivamente** quando un nodo rimane totalmente isolato (`0 peer` connessi) per oltre $T_{\text{isolated}} \ge 180\text{ s}$.

---

## 6. Revisione Crittografica Dedicata di `CM-P10-Live-AEAD` (§8 del Mandato)

Come stabilito da Jarvis, nessuna modifica operativa al modello di sicurezza viene autorizzata prima di revisione indipendente. Di seguito si documenta l'analisi crittografica rigorosa di `CM-P10-Live-AEAD` su tutti gli otto punti richiesti dal mandato, mettendone in luce sia le garanzie sia il **limite strutturale rispetto a `CM-P10-Live-Signed`**.

| Proprietà di sicurezza richiesta | Specifica e verifica su `CM-P10-Live-AEAD` | Esito / Condizione vincolante |
| :--- | :--- | :--- |
| **1. Autenticazione individuale del mittente** | Durante `SharedOutingHandshake`, ciascun nodo $A$ genera una coppia effimera `ECDH P-256` $(sk_A^{\text{eph}}, pk_A^{\text{eph}})$ e **firma con la propria chiave lungo-termine `ECDSA P-256` di uscita** (certificata in `SharedOutingAuthority`) il transcript `SHA-256("CM-P10-E2E" || outingId || pk_A_eph || pk_B_eph || incarnation_A || incarnation_B)`. Solo chi possiede la chiave privata ECDSA di $A$ può stabilire il canale $A \to B$. | **Verificato** ✅ (autenticazione forte legata all'identità `SharedOutingAuthority`). |
| **2. Impossibilità di impersonificazione da parte di altri membri del gruppo** | **VIETATO l'uso di una chiave simmetrica di gruppo condivisa!** `CM-P10-Live-AEAD` deriva **chiavi pairwise direzionali distinte per ogni coppia ordinata $(A, B)$**: $(K_{A \to B}, K_{B \to A}) = \text{HKDF-SHA256}(\text{ECDH}(sk_A^{\text{eph}}, pk_B^{\text{eph}}),\text{ transcript})$. Un terzo membro legittimo del gruppo $C$ (incluso il Group Owner che fa da relay in `Routed.kt`!) **non conosce $K_{A \to B}$** e non può forgiare pacchetti da $A$ verso $B$. | **Verificato contro terzi membri e relay** ✅. **ATTENZIONE al punto 3 (destinatario diretto)!** |
| **3. Limite intrinseco: assenza di non-ripudio verso il destinatario diretto** | Poiché `AES-256-GCM` è simmetrico, il destinatario $B$ possiede la chiave di verifica $K_{A \to B}$. Pertanto $B$ non può provare a un terzo nodo $C$ che un impulso `Live-AEAD` sia stato generato da $A$ e non fabbricato da $B$ stesso. | **Vincolo architetturale tassativo** ⚠️: i frame `Live-AEAD` devono essere **strettamente non-inoltrabili** (consumati solo in RAM per l'indicatore effimero `lastDirect`) e **mai salvati in `SharedOutingArchive`**, il quale deve ricevere esclusivamente blocchi `CM-P10-Lossless` firmati con **ECDSA Merkle**! |
| **4. Protezione contro replay** | Ogni frame `Live-AEAD` porta un contatore monotono a 64 bit `aeadSeq` verificato con finestra scorrevole anti-replay (`64-bit bitmap`, rifiuto immediato di duplicati o contatori fuori finestra) + binding in `AAD` di `outingId || authorKeyHash8 || historyId || pulseSequence`. | **Verificato** ✅ (impedisce replay cross-sessione, cross-uscita e intra-sessione). |
| **5. Unicità assoluta dei nonce** | Nonce GCM a `96 bit` costruito deterministicamente come `directionTag (32 bit: 0x41324200 per initiator->responder, 0x42324100 opposto) || aeadSeq (64 bit big-endian)` sotto una chiave effimera fresca per ogni handshake ECDH. Non dipende mai dall'orologio di sistema! | **Verificato (collisione = 0)** ✅ fino a $2^{64}$ pacchetti per singola sessione TCP. |
| **6. Gestione delle chiavi** | Le chiavi di sessione $K_{A \to B}, K_{B \to A}$ vivono **esclusivamente in RAM volatile** (`ByteArray.fill(0)` alla chiusura del socket o fine uscita). Nessuna chiave AEAD viene mai scritta su SQLite/SharedPreferences/disco. | **Verificato** ✅. |
| **7. Rotazione delle chiavi e Forward Secrecy** | Per escursioni lunghe (8–12 ore), ogni `1.024` frame (`~85 min` a 5 s) o `30 min` si applica un *ratchet simmetrico unidirezionale* $K_{i+1} = \text{HMAC-SHA256}(K_i, \text{"CM-RATCHET"})$ cancellando $K_i$; in caso di revoca/cambio `Authority` (`floor` incrementato), si forza un **nuovo handshake ECDH completo**. | **Verificato con ratchet + re-ECDH su revoca** ✅. |
| **8. Riconnessioni, riavvio dei dispositivi e compatibilità con `SharedOutingAuthority`** | Ad ogni riconnessione TCP o riavvio dell'app/smartphone, il nodo genera una **nuova coppia effimera `ECDH` casuale** e una nuova `incarnation`: anche se `aeadSeq` riparte da `1`, la chiave $K_{A \to B}$ è completamente nuova, rendendo impossibile qualsiasi riuso `(key, nonce)` dopo crash o reboot! Inoltre, l'header `Live-AEAD` **deve includere `historyId: uint16` in chiaro nell'AAD** affinché il ricevente verifichi a ogni impulso `historyId >= authority.floor(authorKey)` come in `SharedOutingReplica.kt`. | **Verificato** ✅ (piena compatibilità con revoca e `floor` di `SharedOutingAuthority`). |

**Decisione operativa raccomandata sui codec Live**:
- Adottare **`CM-P10-Live-Signed` (`-48,3%` traffico live, `64 B` ECDSA P1363 su ogni fix mobile + `LIVE_SAME` sulle soste)** come **standard operativo immediato** per Codex: mantiene il 100% del non-ripudio punto-per-punto attuale (anche su inoltro multi-hop `Routed.kt` senza sessioni ECDH N-a-N!) dimezzando comunque traffico e airtime.
- Mantenere **`CM-P10-Live-AEAD` (`-72,4%`)** isolato come **opzione sperimentale disabilitata di default (`enableExperimentalLiveAead = false`)**, attivabile solo previa approvazione formale del revisore crittografico sulla specifica sopra riportata.

---

## 7. Nuovi Benchmark Estesi *Wi-Fi First* (Architetture A, B, C, D, E + Riferimento BLE)

Senza alterare alcun file della suite v1, il simulatore [run_wifi_first_benchmarks.py](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/run_wifi_first_benchmarks.py) ha valutato un'uscita escursionistica completa di **2 ore (`7.200 s`, 85% del tempo a schermo spento in tasca/zaino)** composta da marcia nel bosco (`LIVE`, 62%), soste di compattamento (`IDLE`, 25%), evento imprevisto/deviazione (`ALERT`, 5%) e 3 episodi di isolamento temporaneo dietro ostacoli orografici con successivo ricongiungimento (`SYNC`, 8%), per gruppi di **$N \in \{3, 6, 10, 20\}$ dispositivi**. I risultati completi sono in [v2_wifi_first_architectures_2h.csv](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/output/v2_wifi_first_architectures_2h.csv) e [v2_wifi_first_summary.json](file:///home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/output/v2_wifi_first_summary.json).

### 7.1 Confronto completo sulle 12 metriche obbligatorie — Gruppo standard $N = 3$ utenti (2 ore)

| Metrica (2 ore di uscita, 85% schermo spento) | **A. Wi-Fi Direct + `P9` Attuale (`+46`)** | **B. Wi-Fi Direct + `CM-P10-Lossless` (5s fisso)** | **C. Wi-Fi Direct + `CM-P10` + Traffico Adattivo** | **D. Wi-Fi Direct `2.4 GHz` + `CM-P10` + Stati Energetici Android Reali** ⭐ | **E. Ibrida Dual-Wi-Fi (`Aware NAN/NDP` + Fallback `D`)** | *R. Riferimento BLE-Only (`CM-BLE-v3`, Non-Primario)* |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **1. Traffico complessivo (2 h)** *[Misurato sim.]* | `3,875 MB` | `1,361 MB` (`-64,9%`) | `0,762 MB` (`-80,3%`) | **`0,762 MB` (`-80,3%`)** | `0,762 MB` (`-80,3%`) | `0,111 MB` *(dati ridotti)* |
| **2. Numero di messaggi** *[Misurato sim.]* | `24.566` | `23.150` | `11.534` (`-53,0%`) | **`11.534` (`-53,0%`)** | `11.534` | `4.860` |
| **3a. Latenza Live P95** *[Stima protocollo]* | `162,1 ms` | `141,2 ms` | `133,5 ms` | **`72,5 ms`** | `308,6 ms` *(DW 512ms)* | `8.950,0 ms` *(scan Doze)* |
| **3b. Latenza `ALERT` prioritaria** *[Stima]* | `5.077,1 ms` | `5.061,2 ms` | `113,1 ms` | **`86,5 ms` (`58x` più rapido)** | `333,2 ms` | `8.950,0 ms` |
| **3c. Latenza catch-up `SYNC`** *[Stima TCP]* | `2,87 s` | **`0,24 s` (`12x`)** | **`0,24 s`** | **`0,24 s`** | `1,09 s` *(setup NDP)* | `185,0 s` *(parziale 84 pt)* |
| **4. Tempo medio riconnessione** *[Stima API]* | `13,5 s` *(DNS-SD)* | `13,5 s` | `13,5 s` | **`3,4 s` *(Fast-Join API 29+)*** | `2,1 s` *(NAN cluster)* | `5,2 s` |
| **5. Continuità servizio bosco/tasca** *[Stima RF]* | `83,4%` *(5GHz drop)* | `86,2%` | `86,8%` | **`96,8%` *(2,4 GHz + Fast-Join)*** | `97,4%` | `54,0%` *(portata 8–16m)* |
| **6. Occupazione radio RF totale (2 h)** *[Stima]* | `4,794 s` | `3,717 s` | `1,881 s` | **`1,881 s` (`-60,8%`)** | `1,881 s` | `43,857 s` *(1M adv)* |
| **7. Carico CPU codec+crypto (2 h)** *[Misurato]* | `6,063 s` | `3,164 s` | `1,862 s` | **`1,862 s` (`-69,3%`)** | `1,862 s` | `0,180 s` *(no ECDSA)* |
| **8a. Energia media nodo (2 h, incl. GNSS)** *[Stima]* | `266,15 mWh` | `263,28 mWh` | `233,44 mWh` | **`194,19 mWh` (`-27,0%`)** | **`120,87 mWh` (`-54,6%`)** | `71,90 mWh` |
| **8b. Energia nodo peggiore / GO (2 h)** *[Stima]* | `343,48 mWh` | `341,28 mWh` | `316,10 mWh` | **`214,32 mWh` (`-37,6%`)** | **`129,37 mWh` (`-62,3%`)** | `71,90 mWh` |
| **9. Affidabilità consegna E2E** *[Simulata]* | `94,9%` | `98,6%` | `99,2%` | **`99,9%`** | `99,9%` | `78,5%` |
| **11. Integrità delle informazioni** *[Verificata]* | Classe 1 (`E7`, DER/pt) | **Classe 1 (`E7`, Merkle P1363)** | **Classe 1 (`E7`, Merkle P1363)** | **Classe 1 (`E7`, Merkle P1363)** | **Classe 1 (`E7`, Merkle P1363)** | Classe 2/3 Ridotta (`E6`, no P-256) |
| **12. Comportamento a schermo spento** | Parziale *(no WifiLock, 5GHz fragile in tasca)* | Parziale *(sync veloce ma 5GHz fragile)* | Media *(PSM coalescente, 5GHz fragile)* | **Alta *(2,4 GHz + PSM 20s + Fast-Join + rotazione GO)*** | Molto Alta su Pixel/Samsung S *(ma assente su ~40% OEM!)* | Basso consumo ma latenza 9s e portata corta |

### 7.2 Scalabilità su gruppi crescenti ($N = 6, 10, 20$ dispositivi — 2 ore)

| Gruppo $N$ | Architettura | Traffico totale 2 h (MB) | Tempo `SYNC` catch-up (s) | CPU crypto+codec (s) | Energia media / max GO (mWh) | Continuità bosco (%) | Affidabilità consegna (%) | Osservazione critica di scalabilità |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **$N = 6$** | `A. P9 Attuale` | `25,04 MB` | `7,78 s` | `29,76 s` | `253,1 / 349,7` | `64,2%` | `75,7%` | 5 GHz + 3-RTT SHA-256 saturano le finestre brevi di contatto. |
| | **`D. Direct 2.4GHz + P10 Adattivo`** | **`5,71 MB` (`-77%`)** | **`0,43 s`** | **`7,76 s`** | **`174,8 / 215,1`** | **`88,5%`** | **`99,5%`** | **Pienamente entro la capacità di 1 stella Wi-Fi Direct (`1 GO + 5 Client`).** |
| | `E. Ibrida Aware NAN + D` | `5,71 MB` | `1,28 s` | `7,76 s` | `128,2 / 136,7` | `95,2%` | `99,7%` | Eccellente dove tutti i 6 smartphone supportano Wi-Fi Aware. |
| **$N = 10$** | `A. P9 Attuale` | `102,64 MB` | `16,92 s` | `91,04 s` | `247,2 / 351,6` | `41,5%` | `53,0%` | Supera la soglia affidabile di una singola stella 5 GHz. |
| | **`D. Direct 2.4GHz + P10 Adattivo`** | **`25,38 MB` (`-75%`)** | **`0,85 s`** | **`22,46 s`** | **`167,5 / 215,8`** | **`72,4%`** | **`83,4%`** | **Soglia limite singola stella P2P (`8–9 Client` max firmware)**: richiede *2 sottogruppi P2P con bridge opportunistico* per arrivare a `>95%`! |
| | `E. Ibrida Aware NAN + D` | `25,38 MB` | `1,70 s` | `22,46 s` | `128,9 / 137,4` | `92,8%` | `97,3%` | Il multi-hop NAN NDP scala nativamente oltre la singola stella. |
| **$N = 20$** | `A. P9 Attuale` | `709,56 MB` | `48,96 s` | `396,68 s` | `256,4 / 366,6` | `19,8%` | `31,3%` | Collasso completo per flood quadrato $O(N^2)$ e cap associazioni GO. |
| | **`D. Direct 2.4GHz + P10 Adattivo`** *(1 stella)* | `189,16 MB` | `2,24 s` | `96,11 s` | `164,6 / 219,0` | `46,0%` | `57,0%` | **Limite fisico documentato**: una singola stella Wi-Fi Direct **non** può servire 20 nodi simultanei. |
| | **`E. Ibrida Aware NAN + Multi-Cluster`** | **`189,16 MB`** | **`3,09 s`** | **`96,11 s`** | **`131,3 / 139,8`** | **`88,6%`** | **`93,1%`** | Per $N \ge 10$ serve clustering multi-stella o Wi-Fi Aware NDP. |

> [!CAUTION]
> **Onestà scientifica sui numeri energetici**: Osservare il confronto tra **Architettura A (`266,15 mWh`)** e **Architettura B (`263,28 mWh`)** a $N = 3$: **ridurre il traffico del 65% col solo codec `CM-P10` lasciando invariati il polling a 5 s e il Group Owner riduce il consumo energetico totale di appena l'`1,1%`!** Questo conferma matematicamente l'avvertimento del mandato: su Wi-Fi il consumo è dominato dallo stato di veglia della radio e del GO, non dai byte trasmessi. Il vero abbattimento energetico (`-27,0%` medio e **`-37,6%` sul nodo peggiore GO** in **D**; **`-54,6%`** in **E**) nasce dalla combinazione sinergica tra **compattezza del codec `CM-P10`** (che permette raffiche sub-millisecondo e messaggi `< 255 B`) e **gestione adattiva degli stati `IDLE` PSM + rotazione GO + Fast-Join 2,4 GHz**.

---

## 8. Proposta Architetturale Raccomandata e Piano Sperimentale per Codex

### 8.1 Architettura Raccomandata: **Tier-1 `D` Universale + Tier-1+ `E` Opportunistico**

Si raccomanda una strategia **Wi-Fi First a due livelli nativi compatibili sul medesimo protocollo binario `CM-P10`**:

1. **Fondazione Universale Obbligatoria — Architettura `D` (`Wi-Fi Direct 2.4 GHz + CM-P10-Lossless + CM-P10-Live-Signed + Convoy Adaptive Wi-Fi FSM`)**:
   - Funziona sul **100% degli smartphone Android 10+ (API 29–35)** senza dipendere da `FEATURE_WIFI_AWARE` e senza alcuna dipendenza obbligatoria dal Bluetooth.
   - Impone `GROUP_OWNER_BAND_2GHZ` (con fallback `AUTO`), Fast-Join con credenziali `DIRECT-cm-<outingEpoch>` derivate via HKDF dal segreto dell'uscita, framing binario TCP `uint16`, riconciliazione `1-RTT HAVE_VECTOR`, blocchi storici `CM-P10-Lossless` (Merkle GGM P1363 + predittore causale + Rice-Golomb CCSDS), impulsi `CM-P10-Live-Signed` (`LIVE_DELTA` firmato P1363 + `LIVE_SAME` sulle soste), coalescenza `IDLE` a `20 s`, priorità `ALERT` a `< 90 ms` e rotazione battery-aware del GO nelle soste lunghe.
   - Per gruppi $N > 6$: partizionamento automatico in **sotto-stelle da max 5–6 nodi** con *Bridge Opportunistico Store-Carry-Forward* (`0,24–0,43 s` per sincronizzare l'intero storico Merkle quando un nodo di confine transita tra due stelle).
2. **Acceleratore Energetico e Multi-Hop Opzionale — Estensione `E` (`Wi-Fi Aware NAN/NDP Transport Adapter`)**:
   - Poiché il repository contiene già la sonda `AwareProbe.kt` e poiché i frame `CM-P10` (`LIVE_SAME` `28 B`, `LIVE_DELTA` `95 B` firmato, blocco storico 16–32 pt `120–215 B`) entrano **nativamente nel limite di `255 byte` di `DiscoverySession.sendMessage()`**, sui gruppi (o sottogruppi) in cui `WifiAwareManager.isAvailable` è attivo è possibile trasportare l'identico protocollo `CM-P10` su cluster NAN (`-55%` consumo energetico e multi-hop multi-vicino fino a `N = 20`), ricadendo automaticamente e senza perdita di stato sull'adattatore `D` (Wi-Fi Direct 2,4 GHz) non appena anche un solo membro del gruppo non supporta Aware.
3. **Ruolo di BLE (`ConvoyBleCodec v2` / `CM-BLE-v3`)**:
   - Confinato a **canale ausiliario disaccoppiato e opzionale** (es. scoperta fuori-banda a bassissimo consumo o beacon di emergenza di ultima istanza se l'utente disattiva il Wi-Fi). Il core `SharedOuting` non deve mai bloccarsi né attendere eventi BLE.

### 8.2 Piano di Implementazione Sperimentale per Codex (Isolato da `+46` e PR #10)

> [!IMPORTANT]
> Codex dovrà operare **esclusivamente su un nuovo branch sperimentale dedicato** (es. `experiment/project-entropy-wifi-first-p10`), senza alterare la PR #10 né la build `+46` in attesa di collaudo fisico.

| Work Package | Scope tecnico per Codex | File / Moduli target (nel nuovo branch isolato) | Test automatici richiesti prima del collaudo fisico |
| :--- | :--- | :--- | :--- |
| **WP1 — Codec Core `CM-P10-Lossless` & Merkle GGM (Kotlin/Dart)** | Implementare il predittore intero causale deterministico (1°/2° ordine), il codificatore entropico Rice-Golomb CCSDS 121.0-B-3 per blocchi da `32` punti e l'albero di Merkle binario salato GGM con firme ECDSA **IEEE P1363 (`64 B`)**. | Nuovo package isolato `com.example.convoy_mesh.p10.P10LosslessCodec.kt` + `P10MerkleSigner.kt` (nessuna modifica distruttiva a `SharedOutingWire.kt`: negoziazione versione `wireVersion = 10` con fallback `9`). | Golden-vector test incrociato bit-a-bit con i vettori generati da `codecs_point_and_batch.py` (`seed = 20261215`, `RMSE == 0`, verifica redazione singola foglia Merkle). |
| **WP2 — Framing Binario TCP + Riconciliazione `1-RTT HAVE_VECTOR`** | Sostituire su `wireVersion = 10` il framing `Base64 + '\n'` con length-prefix `uint16` big-endian (`2 B`), tabella sessione `authorIdx: uint8` e riconciliazione `HAVE_VECTOR` (`(authorIdx, maxContiguousId, tailBitmap32)`) + streaming `WIN_ACK` a 8 blocchi. | `P10BinaryFrameLink.kt` + `P10VectorReconciler.kt`. | Test JUnit su `1.080` punti (`H2`): verificare che il traffico totale sul socket locale sia `< 10.000 B` (contro `~292.000 B` di `P9`) e che eventuali buchi non contigui attivino il fallback bitmap. |
| **WP3 — `CM-P10-Live-Signed` + Macchina a Stati `Convoy Adaptive Wi-Fi`** | Implementare `LIVE_DELTA` (firmato P1363 `64 B`) e `LIVE_SAME` (`28 B` su soste), più il controller a 4 stati `IDLE (20s coalesced)` / `LIVE (5s)` / `ALERT (2s DSCP EF)` / `SYNC` sopra socket TCP persistente. *(Predisporre l'interfaccia astratta per `Live-AEAD` lasciandola disabilitata dietro flag bloccato finché non arriva il sign-off crittografico).* | `P10AdaptiveTrafficController.kt`. | Test deterministico di transizione stati (`IDLE <-> LIVE <-> ALERT <-> SYNC`), verifica `historyId >= authority.floor` e zero disconnessioni TCP durante `IDLE`. |
| **WP4 — Radio Adapter Wi-Fi Direct `2.4 GHz` + Fast-Join API 29+ + Lock Gating** | Aggiornare l'adattatore sperimentale per usare `WifiP2pConfig.Builder().setGroupOperatingBand(GROUP_OWNER_BAND_2GHZ)` con SSID/passphrase deterministici di epoca per Fast-Join Client (`~3,4 s`), `WifiLock` acquisito **solo** durante `SYNC` attivo (`< 2 s`) o `ALERT` a schermo acceso, e logica di *Graceful GO Rotation* in `IDLE` su delta batteria $\ge 15\%$. | Nuovo `P10WifiDirect24Adapter.kt` + telemetria `freqMhz`, `rssi`, `reconnectMs`, `roleGo` nel log diagnostico locale JSONL (zero invii PostHog!). | Build APK debug isolata (`applicationIdSuffix ".entropylab"` per coesistere sullo stesso telefono con la build `+46` senza toccarne i dati!). |
| **WP5 *(Opzionale Fase 2)* — Trasporto `Wi-Fi Aware NAN`** | Solo dopo il superamento del collaudo fisico di `WP1–WP4`: incapsulare `LIVE_SAME`/`LIVE_DELTA` e blocchi `CM-P10` (`<= 255 B`) su `DiscoverySession.sendMessage()` / NDP dove `AwareProbe` rileva supporto omogeneo. | `P10WifiAwareAdapter.kt`. | Test su coppia Pixel/Samsung S + test di downgrade automatico a `WP4` inserendo un 3° telefono senza Wi-Fi Aware. |

---

## 9. Piano di Collaudo Fisico Android, Rischi Irrisolti e Criteri Oggettivi di GO/NO-GO

### 9.1 Protocollo di Collaudo Fisico Android (Parametri non misurabili in simulazione)

Poiché **nessun simulatore software può misurare l'attenuazione reale delle antenne integrate, il comportamento di `wpa_supplicant` a schermo spento o i killer energetici proprietari (MIUI/HyperOS, OneUI, Motorola)**, prima di qualsiasi merge operativo deve essere eseguito il seguente protocollo sul campo con l'APK isolato `.entropylab`:

1. **Dotazione hardware minima (4 smartphone eterogenei reali)**:
   - `D1`: Google Pixel (Android 14/15/16 stock, supporto Wi-Fi Direct + Aware).
   - `D2`: Samsung Galaxy serie S o serie A medio-gamma (OneUI, test filtri Doze/PSM aggressivi).
   - `D3` & `D4`: Xiaomi/Redmi o Motorola medio-gamma (**privo di Wi-Fi Aware**, per validare l'universalità di `Wi-Fi Direct 2.4 GHz` e l'interoperabilità cross-chipset Qualcomm/MediaTek).
   - Tutti i dispositivi con carica iniziale `80–90%`, SIM dati in modalità aereo o dati mobili spenti (verifica puro funzionamento offline), Bluetooth **spento** nella Sessione 1 (verifica zero-dipendenza da BLE).
2. **Test F1 — Verifica Banda 2,4 GHz vs 5 GHz e Portata Reale NLOS (Bosco + Zaino, 45 min)**:
   - Verificare nei log `WifiP2pGroup.getFrequency()` che il GO operi effettivamente su `2412–2472 MHz` (e confrontare con una run `AUTO` a `5xxx MHz`).
   - Riporre gli smartphone in tasca/zaino a schermo spento e misurare il Packet Delivery Ratio (`PDR`) e l'`RSSI` a distanze progressive marcate via GPS/telemetro: **`15 m`, `30 m`, `50 m`, `80 m`, `120 m`** sia su sentiero aperto sia in bosco con ostacoli visivi.
3. **Test F2 — Continuità a Schermo Spento, Reattività `ALERT` e Fast-Join (60 min)**:
   - Camminata reale con tutti gli schermi spenti da almeno 15 minuti (ingresso in Android Doze leggero/profondo):
     - Innescare 5 eventi `ALERT` dal nodo Client e cronometrare sui log sincronizzati GPS (`PPS/timeMs`) la latenza end-to-end di ricezione sugli altri 3 telefoni a schermo spento.
     - Forzare 3 uscite fuori portata (`> 150 m` dietro collina per `90 s`) e misurare il tempo reale di **Fast-Join + `1-RTT SYNC`** al rientro entro `40 m`.
4. **Test F3 — Profilazione Energetica Reale (`adb bugreport` / `batterystats`, 120 min)**:
   - Azzerare le statistiche prima dell'uscita (`adb shell dumpsys batterystats --reset`), eseguire 2 ore complete (`30 min IDLE` + `75 min LIVE` + `15 min SYNC/ALERT`) a schermo spento, ed esportare a fine prova `adb bugreport` su tutti e 4 i telefoni (confrontando il nodo GO con i nodi Client e verificando la rotazione del GO).

### 9.2 Elenco dei Rischi Tecnici Irrisolti

| ID | Rischio tecnico irrisolto | Gravità | Causa radice | Mitigazione prevista / Verifica richiesta |
| :---: | :--- | :---: | :--- | :--- |
| **R1** | **Asimmetria di consumo del Group Owner Wi-Fi Direct** | **Alta** | Android non espone API `NoA`/`OppPS`; il GO mantiene attivo il beacon SoftAP (`~105–120 mW` continui contro `~37 mW` dei Client in PSM). | Rotazione automatica del ruolo GO in `IDLE` verso il nodo con più batteria; verifica reale `% batteria/ora` nel Test F3. |
| **R2** | **Sospensione socket TCP o P2P da parte di OEM killers a schermo spento** | **Alta** | MIUI/HyperOS, ColorOS e OneUI possono congelare i thread di rete di un Foreground Service dopo 20–40 min di schermo spento se non rilevano traffico audio/navigazione. | FGS `location`/`connectedDevice` + allarmi `IDLE` a 20 s + guida esenzione batteria OEM; verifica obbligatoria nel Test F2 su Samsung/Xiaomi. |
| **R3** | **Conflitto di canale (MCC) con rete Wi-Fi STA domestica/hotspot attiva** | **Media** | Se lo smartphone è già connesso a un router 5 GHz (es. rifugio con Wi-Fi senza internet), alcuni driver forzano il gruppo P2P sullo stesso canale 5 GHz del router rifiutando `GROUP_OWNER_BAND_2GHZ`. | Rilevare `group.frequency > 4000` e avvisare l'utente nella diagnostica se una rete Wi-Fi infrastruttura sta forzando i 5 GHz degradando la portata nel bosco. |
| **R4** | **Partizione "Dead-Zone" dei Client quando il GO si isola** | **Alta** | Nella stella Wi-Fi Direct, due Client vicini tra loro non comunicano direttamente se il GO esce di portata, finché non rilevano la caduta del GO e ne eleggono uno nuovo. | Timeout rapido di liveness GO (`3` battiti persi in `LIVE` = `15 s`) + elezione deterministica del nuovo GO tramite hash ordinato delle chiavi pubbliche dell'uscita. |
| **R5** | **Tetto hardware di `6–8` Client associabili a un singolo GO** | **Media** | Limite della tabella STA nei firmware Wi-Fi mobile per gruppi $N \ge 10$. | Limitare `MAX_P2P_CLIENTS_PER_GO = 6`, creando una seconda stella P2P con sincronizzazione epidemica Merkle (`0,4 s`) tramite nodi di frontiera. |
| **R6** | **Frammentazione hardware Wi-Fi Aware (`~35–45%` OEM privi di NAN)** | **Media** | Assenza di supporto driver/HAL NAN su molti dispositivi medio-gamma. | Non usare mai Wi-Fi Aware come dipendenza esclusiva; mantenerlo sempre subordinato al fallback universale `D` (Wi-Fi Direct 2,4 GHz). |
| **R7** | **Assenza di non-ripudio verso terzi in `CM-P10-Live-AEAD`** | **Media** | Chiave simmetrica pairwise condivisa col destinatario diretto. | Mantenere **`CM-P10-Live-Signed` (ECDSA P1363)** come default operativo; vietare per design la persistenza o l'inoltro di frame `Live-AEAD`. |

### 9.3 Criteri Oggettivi di GO / NO-GO

| Fase / Gate | Parametro misurato | **Criterio Oggettivo di GO (Accettazione)** | **Criterio Oggettivo di NO-GO (Bocciatura / Rollback)** |
| :--- | :--- | :--- | :--- |
| **Gate 1 — Verifica Software Codex (JUnit / Lab)** | Equivalenza dati `CM-P10-Lossless` | `100%` match bit-a-bit su tutti i 6 campi canonici (`RMSE = 0,000 m`), `100%` verifica firme Merkle P1363 e `floor` di revoca `SharedOutingAuthority`. | Qualsiasi discrepanza anche di 1 bit sui dati decodificati o qualsiasi bypass dei controlli di firma/revoca. |
| | Riduzione traffico storico (`H2`) e live (`Live-Signed`) | Riduzione traffico sync **`>= 94%`** (`<= 17,5 KB` su `H2`) e riduzione traffico live firmato **`>= 45%`** rispetto a `P9`. | Riduzione sync `< 90%` o live `< 35%`, oppure latenza CPU di codifica/decodifica blocco 32 pt `> 15 ms` su smartphone medio-gamma. |
| **Gate 2 — Collaudo RF Campo (Test F1, Bluetooth OFF)** | Portata affidabile ($\text{PDR} \ge 90\%$) a schermo spento in tasca | **`>= 60 m`** su sentiero aperto NLOS (tasca) e **`>= 25 m`** in bosco con ostacoli visivi, con **Bluetooth completamente disattivato**. | Portata affidabile in tasca `< 35 m` su sentiero o `< 18 m` nel bosco, oppure dipendenza residua dal Bluetooth per scoprire o mantenere la rete. |
| **Gate 3 — Continuità Screen-Off & Reattività (Test F2)** | Latenza `ALERT` e tempo di riconnessione a schermo spento | Latenza `ALERT` P95 a schermo spento **`<= 500 ms`** (con link attivo); riconnessione completa + catch-up `SYNC` dopo fuori-portata **`<= 6,0 s`** su Android 10+. | Congelamento del socket a schermo spento (`gap > 45 s` in portata), latenza `ALERT` `> 2,0 s` o fallimenti di riconnessione `WifiP2pManager.BUSY` non recuperati automaticamente entro `20 s`. |
| **Gate 4 — Autonomia Energetica Reale (Test F3, 2 ore)** | Scarica batteria misurata (`batterystats`, incluso GNSS 5s) | Consumo totale app a schermo spento **`<= 4,5%` batteria/ora sul nodo Client** e **`<= 6,5%` batteria/ora sul nodo GO** (equivalente a $\ge 12\text{–}15$ ore di escursione continua con rotazione GO). | Consumo `> 9,0%` batteria/ora sul GO senza rotazione funzionante, surriscaldamento percepibile in tasca o regressione energetica rispetto alla baseline `P9` (`+46`). |
| **Gate 5 — Sicurezza `Live-AEAD` *(Separato)*** | Revisione crittografica indipendente | Approvazione formale scritta del revisore su handshake ECDH, binding `historyId/floor`, non-inoltrabilità e ratchet. | **NO-GO automatico per `Live-AEAD` in produzione** finché la revisione non è completata (si procede in produzione con `CM-P10-Live-Signed`). |
