# Convoy Mesh — Project Entropy: Addendum Integrativo Wi-Fi First (v2)

Questo archivio (`ConvoyMesh_ProjectEntropy_WiFiFirst_Addendum_v2.zip`) è mantenuto **rigorosamente separato** dall'archivio delle evidenze originali `ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip` e raccoglie tutte le nuove elaborazioni del Mandato R&D Integrativo *Wi-Fi First*.

## Contenuto

- `convoy_mesh_project_entropy_wifi_first_dossier.md` — Dossier tecnico integrativo completo (verifica prestazioni v1, ablazione fattoriale, differenze BLE-First vs Wi-Fi-First, propagazione RF ITU-R P.833-10 + two-ray breakpoint, audit API energetiche Android e break-even matematico $T^*$, revisione crittografica `CM-P10-Live-AEAD`, benchmark estesi A–E su 2 ore, architettura raccomandata, piano sperimentale Codex, protocollo di collaudo fisico Android, rischi irrisolti e criteri GO/NO-GO).
- `benchmark_v2_wifi_first/verify_v1_ablation.py` — Script indipendente di verifica integrità SHA-256 v1 e decomposizione fattoriale passo-passo (`96,8%`, `97,5%`, `72,4%`, `48,3%`, `CM-BLE-v3`).
- `benchmark_v2_wifi_first/run_wifi_first_benchmarks.py` — Simulatore isolato per le architetture Wi-Fi First `A`, `B`, `C`, `D`, `E` + riferimento comparativo `R (BLE)`, modello RF ITU-R P.833-10 e curva matematica di pareggio energetico $T^*$.
- `benchmark_v2_wifi_first/output/v2_ablation_breakdown.csv` e `v2_ablation_report.json`
- `benchmark_v2_wifi_first/output/v2_rf_range_comparison.csv`
- `benchmark_v2_wifi_first/output/v2_idle_breakeven_curve.csv`
- `benchmark_v2_wifi_first/output/v2_wifi_first_architectures_2h.csv` e `v2_wifi_first_summary.json`
- `MANIFEST_V2_SHA256.txt`

## Istruzioni di Riproduzione

1. Estrarre `ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip` e `ConvoyMesh_ProjectEntropy_WiFiFirst_Addendum_v2.zip` in due sottocartelle adiacenti (oppure impostare `V1_DIR` verso la cartella `benchmark/` estratta da `v1.zip`).
2. Verificare i digest SHA-256:
```bash
sha256sum -c MANIFEST_V2_SHA256.txt
```
3. Eseguire gli script v2 (`Python >= 3.10` + `pip install cryptography`):
```bash
python3 -B benchmark_v2_wifi_first/verify_v1_ablation.py
python3 -B benchmark_v2_wifi_first/run_wifi_first_benchmarks.py
```
