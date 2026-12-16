# Convoy Mesh — Project Entropy: Archivio Evidenze R&D Originale (v1)

Questo archivio (`ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip`) contiene **integralmente e senza alcuna alterazione** tutti gli artefatti originali prodotti durante la Fase 1 della ricerca *Convoy Mesh Mathematical Data Optimization*, corredati dai dataset sintetici esportati, dal log di riproduzione indipendente, dalle versioni dell'ambiente, dalle assunzioni sperimentali, dalla bibliografia e dal manifest crittografico `MANIFEST_SHA256.txt`.

## Contenuto dell'Archivio

1. **Dossier Tecnico Originale (v1 — invariato)**
   - `convoy_mesh_mathematical_data_optimization_dossier.md`
2. **Codice Sorgente Completo dei Simulatori (v1 — invariato)**
   - `benchmark/scenarios.py` — Generatore deterministico (`seed = 20261215`) degli scenari cinematici e dei profili di errore GNSS `AR(1)`.
   - `benchmark/codecs_point_and_batch.py` — Implementazione completa e round-trip test della baseline `P9-Current` (`SharedOutingWire` Base64 + ECDSA DER), di `ConvoyBleCodec v2`, di `CM-BLE-v3` e delle 12 famiglie di codec batch/matematici (`C1`–`C12`, inclusi `C7 CM-P10-Lossless` con albero di Merkle salato GGM e Rice-Golomb CCSDS 121.0-B-3, e `C9 CM-P10-FuncLossless`).
   - `benchmark/protocol_sim.py` — Simulatore di protocollo per comunicazione Live e recupero storico su BLE (canale Gilbert-Elliott, duty-cycle schermo spento) e Wi-Fi Direct TCP (`3-RTT SHA-256` P9 vs `1-RTT HAVE_VECTOR` P10, `Live-Signed` vs `Live-AEAD`, scalabilità `N = 2..50`).
   - `benchmark/run_all_benchmarks.py` — Orchestratore completo della suite di benchmark v1.
3. **Risultati Grezzi Originali (v1 — invariati)**
   - `benchmark/output/results_theoretical_bounds.csv`
   - `benchmark/output/results_ble_live_and_catchup.csv`
   - `benchmark/output/results_wifi_live.csv`
   - `benchmark/output/results_wifi_history_sync.csv`
   - `benchmark/output/results_batch_codecs.csv`
   - `benchmark/output/results_scalability.csv`
   - `benchmark/output/results_summary.json`
4. **Dataset Sintetici e Documentazione di Riproducibilità**
   - `datasets/synthetic_trajectories_seed20261215.csv` — Dump integrale delle traiettorie sintetiche generate col seed `20261215` (zero dati personali).
   - `datasets/dataset_manifest.json` — Metadati e struttura degli scenari sintetici.
   - `logs/reproduction_execution.log` — Log di riesecuzione isolata con verifica bit-a-bit degli hash CSV.
   - `ENVIRONMENT_AND_VERSIONS.txt` — Versioni interpreti/librerie, commit SHA del repository analizzato (`58cf313cb0768e52790650449e311e723698f858`, PR #10; `+46` `7ba7cfd19ae0332e529587647c6208ece6fb6db0`) e seed.
   - `EXPERIMENTAL_ASSUMPTIONS.md` — Elenco completo delle assunzioni sperimentali e distinzione tra misure reali e modelli analitici.
   - `BIBLIOGRAPHY_AND_SOURCES.md` — Fonti scientifiche e specifiche tecniche di riferimento.
   - `MANIFEST_SHA256.txt` — Digest SHA-256 di tutti i file inclusi nell'archivio.

## Istruzioni di Verifica e Riproduzione Integrale

### 1. Verifica di integrità dei file (`SHA-256`)
Dalla radice dell'archivio estratto:
```bash
sha256sum -c MANIFEST_SHA256.txt
```

### 2. Requisiti software
- Python `>= 3.10` (testato su `Python 3.12.16`)
- Pacchetto Python `cryptography` (testato su `cryptography 50.0.2`, per ECDSA P-256, ECDH e AES-256-GCM reali):
```bash
pip install cryptography
```
*(Nessuna altra dipendenza esterna è richiesta: il simulatore usa esclusivamente la libreria standard Python + `cryptography`).*

### 3. Riesecuzione completa dei benchmark (~7,5 secondi)
Per non sovrascrivere i risultati originali congelati in `benchmark/output/`, copiare la cartella `benchmark/` in una directory di lavoro temporanea ed eseguire:
```bash
cp -r benchmark /tmp/convoy_entropy_repro
python3 -B /tmp/convoy_entropy_repro/run_all_benchmarks.py
```
Tutti i byte trasmessi, rapporti di compressione, pacchetti, latenze stimate, RMSE ed errori massimi in `/tmp/convoy_entropy_repro/output/*.csv` risulteranno **identici al bit** ai file originali (le sole colonne `encode_us_per_pt`, `decode_us_per_pt` in `results_batch_codecs.csv` e `elapsed_s` in `results_summary.json` riflettono il tempo reale di clock della CPU ospite).
