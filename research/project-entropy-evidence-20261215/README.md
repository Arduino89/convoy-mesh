# Project Entropy — consegna evidenze R&D (Gemini / Antigravity)

Ref isolato: `research/project-entropy-evidence-20261215` (ramo creato da `main` `dd0a8e0`; nessuna modifica a `main`, al ramo della PR #10, a `CONTINUITY.md`, alla build operativa, a LAB2 o a PostHog).

Questa cartella contiene **solo ricerca e simulazione isolata**. Non è codice dell'app, non è un'autorizzazione implementativa e non costituisce revisione indipendente: tutti gli artefatti sono stati prodotti e rieseguiti solo da Gemini.

## Contenuto

| Percorso | Contenuto |
| --- | --- |
| `archives/ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip` | Archivio originale v1, 289915 B, SHA-256 `3b5d0f2cc8192644cc02ad1df991c302f80b431e7e67a31c80db6e9f03ca2a07` |
| `archives/ConvoyMesh_ProjectEntropy_WiFiFirst_Addendum_v2.zip` | Addendum originale v2 Wi-Fi First, 53120 B, SHA-256 `c411d24ebce7a93629cdf5e057de2f381fe8458a24aa86315cfa739fefb3c353` |
| `v1/` | Contenuto estratto byte per byte dallo ZIP v1 (dossier originale, simulatori, CSV/JSON grezzi, dataset sintetico, log, ambiente, assunzioni, bibliografia, `MANIFEST_SHA256.txt`) |
| `v2/` | Contenuto estratto byte per byte dallo ZIP v2 (dossier Wi-Fi First, script ablazione e simulatore v2, CSV/JSON grezzi, `MANIFEST_V2_SHA256.txt`) |
| `MANIFEST_DELIVERY_SHA256.txt` | Digest di ogni file della cartella (eccetto se stesso) |

File principali leggibili come testo:

- Dossier v1: `v1/convoy_mesh_mathematical_data_optimization_dossier.md`
- Dossier v2: `v2/convoy_mesh_project_entropy_wifi_first_dossier.md`
- Simulatori v1: `v1/benchmark/{scenarios,codecs_point_and_batch,protocol_sim,run_all_benchmarks}.py`
- Risultati v1: `v1/benchmark/output/*.csv`, `v1/benchmark/output/results_summary.json`
- Script v2: `v2/benchmark_v2_wifi_first/{verify_v1_ablation,run_wifi_first_benchmarks}.py`
- Risultati v2: `v2/benchmark_v2_wifi_first/output/*.csv|*.json`

## Mappa dei link `file:///` presenti nei dossier originali

I dossier sono conservati invariati (digest originali), quindi contengono ancora link all'ambiente remoto. Corrispondenza:

| Link nei dossier | Percorso in questa cartella |
| --- | --- |
| `/home/antigravity/convoy-mesh-rd-lab/benchmark/…` | `v1/benchmark/…` |
| `/home/antigravity/convoy-mesh-rd-lab/benchmark_v2_wifi_first/…` | `v2/benchmark_v2_wifi_first/…` |
| `…/brain/…/convoy_mesh_mathematical_data_optimization_dossier.md` | `v1/convoy_mesh_mathematical_data_optimization_dossier.md` |
| `…/brain/…/convoy_mesh_project_entropy_wifi_first_dossier.md` | `v2/convoy_mesh_project_entropy_wifi_first_dossier.md` |
| `/home/antigravity/convoy-mesh-rd-lab/repo-snapshot/…` | stesso percorso relativo nel commit `58cf313` del ramo `experiment/wifi-direct-offline-lab-20261121` |

## Verifica

```bash
cd research/project-entropy-evidence-20261215
sha256sum -c MANIFEST_DELIVERY_SHA256.txt
sha256sum archives/*.zip
(cd v1 && sha256sum -c MANIFEST_SHA256.txt)
(cd v2 && sha256sum -c MANIFEST_V2_SHA256.txt)
```

## Riproduzione (Python ≥ 3.10, `pip install cryptography`; testato con Python 3.12.16, cryptography 50.0.2)

```bash
W=$(mktemp -d); cp -r v1/. v2/. "$W"/; cd "$W"
python3 -B benchmark/run_all_benchmarks.py            # v1, ~7 s
python3 -B benchmark_v2_wifi_first/verify_v1_ablation.py
python3 -B benchmark_v2_wifi_first/run_wifi_first_benchmarks.py
```

Esiti attesi e limiti di determinismo, verificati da Gemini al momento della consegna:

- v1: `results_theoretical_bounds.csv` e `results_ble_live_and_catchup.csv` identici al bit. I byte dei candidati CM-P10 (9295, 7182, 717945, 382912) sono identici. Le righe della baseline P9 con firme ECDSA DER reali variano di pochi byte, perché la lunghezza DER è 70–72 B a seconda del nonce OpenSSL. Le colonne di tempo CPU (`encode_us_per_pt`, `decode_us_per_pt`, `elapsed_s`) dipendono dall'host. Vedi `v1/logs/reproduction_execution.log`.
- v2: `v2_rf_range_comparison.csv`, `v2_idle_breakeven_curve.csv` e `v2_ablation_breakdown.csv` sono deterministici. In `v2_wifi_first_architectures_2h.csv` la colonna `cpu_crypto_codec_s_2h` misura ECDSA sull'host, quindi oscilla di qualche % e trascina di ±0,01 mWh le energie.

## Natura delle evidenze (da leggere prima dei numeri)

- I dati sono sintetici (`seed 20261215`, origine fittizia nelle Dolomiti). Nessuna traccia reale o dato personale.
- Byte e pacchetti dei codec derivano da codifica e decodifica reali, con firme e AEAD reali via OpenSSL.
- Portata RF, energia, continuità, latenza radio e affidabilità delle architetture v2 A–E sono **stime parametriche**. In particolare continuità, numero di cadute, potenze per stato e affidabilità sono parametri di input impostati nello script, non risultati misurati. Non vanno citati come prestazioni dimostrate. L'audit funzionale successivo, pubblicato nello stesso ref, ne discute la coerenza.
- Le quote di ablazione v2 sono un'attribuzione sequenziale. Cambiando l'ordine dei passi cambiano le quote, mentre restano invariati totale e numeratore/denominatore.
- Le fonti Enterprise (AGENTS.md, source_of_truth_index, principles, operating_model, project_continuity_protocol) non erano accessibili da questo ambiente.

## Controllo pubblicazione

Prima del push sono stati eseguiti controlli automatici, senza alcun riscontro: chiavi PEM, token GitHub/AWS/PostHog, password, indirizzi email. Le chiavi crittografiche dei benchmark sono effimere e generate in RAM, mai serializzate. Nessuna credenziale, keystore, APK, log privato o dato di utenti reali. L'unico metadato ambientale è il percorso della VM remota (`/home/antigravity/...`).
