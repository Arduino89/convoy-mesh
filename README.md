# Convoy Mesh

App Android/Flutter per camminate e trekking di gruppo in aree con scarsa connettività: scambio offline di posizioni GNSS via BLE e sperimentazione Wi-Fi Direct. Nessun adattamento alle strade o ipotesi automobilistica. Non è uno strumento di soccorso certificato.

## Stato operativo — 2 gennaio 2027

**[Outdoor +56 è la beta privata corrente](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/)**. [Scheda di rilascio e ricevute](docs/outdoor-after-55/README.md) · [Prossimo gate](CONTINUITY.md#status). Aggiornamento dalla +55 verificato su emulatore Android 35. Aggiornare senza disinstallare o cancellare i dati. La +55 e la +54 rimangono disponibili sul sito privato.

**Limite noto R2.** Alla scadenza dell’ultimo punto GPS può ricomparire brevemente lo sfondo online precedente. Lo sfondo da solo non indica una posizione aggiornata. Restano da verificare radio e GPS sui telefoni reali.

### Checkpoint precedente — 31 dicembre 2026

**Outdoor +54 pubblicata privatamente, ma collaudo fisico P0 NON superato.** [Consegna firmata/HTTP verificata](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8177995985) · [diagnosi PostHog EU del test a tre telefoni e del recupero](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8193970402) · [CONTINUITY.md](CONTINUITY.md).

[La +55 è conservata come riferimento](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/beta55/index.html). Il riaggancio dei telefoni e il comportamento GPS richiedono ancora evidenza fisica. La +53 e la +52 restano conservate. Evitare disinstallazioni, downgrade o cancellazioni dei dati.

**B6 OPEN / RF_UNVERIFIED / +55 Candidate PASS.** [Candidate EU 52857040052/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52857040052) e [scheda di rilascio](docs/outdoor-55/README.md). Commento personale verificato. [Firma e upgrade 52907348547/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52907348547) PASS. [Consegna privata 52910737941/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52910737941) PASS. [PASS_SCOPED CM_Work1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8235563392) sul solo delta Stop. La prima Candidate si è fermata prima della build Release. [Delta sul solo test e prove host](docs/outdoor-55/stop/README.md). [Cama ha autorizzato il percorso completo +55](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8232854730) con compilazione, firma, upgrade e consegna privata subordinati ai gate. La +55 è installabile. È disponibile la [proposta integrata P1 EU](docs/outdoor-54/b6/dns-close/README.md) con controllo preliminare in sola lettura, acquisizione limitata e verifica delle due ricevute. Le [prove sul banco](docs/outdoor-54/b6/dns-close/bench.txt) riguardano il sorgente +54 con i delta documentati. Queste modifiche non sono installate sui telefoni.

La [revisione indipendente CM_Work1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8231973796) è conclusa con **PASS_SCOPED sul banco**. Il prossimo gate è indicato in [CONTINUITY.md](CONTINUITY.md#status). Per l’eventuale ciclo successivo usare la [sequenza unica aggiornata](docs/outdoor-54/b6/dns-close/field.md) e il [controllo EU per installazione e prova](docs/outdoor-54/b6/dns-close/readback.md). La sola lettura locale o l’ACK del sender non attestano la riuscita del collaudo.

**Pilota del flusso APK +55.** La [scheda unica di rilascio](docs/outdoor-55/README.md) raccoglie sorgente eseguibile, prove, review, baseline e richiesta preparata. Seguire la [procedura pilota](docs/delivery/wifi42-private.md#pilota-55--flusso-unico-dal-sorgente-alla-consegna-privata); consegna verificata, adozione stabile da valutare.

### Checkpoint precedente — 28 dicembre 2026

**Outdoor +53 · beta diagnostica privata consegnata e verificata.** [Download autenticato](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/) · [ricevuta finale](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8146935361) · [CONTINUITY.md](CONTINUITY.md), unica mappa di ripartenza sul ramo operativo `experiment/wifi-direct-offline-lab-20261121`, PR #10 ancora draft/non integrata.

Sorgente app compilato `fb091f1dfff0c23c3a8d374b8b1130d51eca7cf5`; package `com.example.convoy_mesh.outdoor`, `0.7.7-outdoor+53`, 60.907.944 byte, SHA-256 `e7e678e6f09701c409702d450bbcef09bf89d861fc09426a13ce1503c05587e9`. Firma permanente invariata. Upgrade **+52→+53 in-place su API35 emulato PASS**: installare sopra +52 senza disinstallare o cancellare dati. [+52 di riferimento](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/beta52/index.html) conservata; il downgrade in-place resta rifiutato.

La +53 estende la diagnostica Android e l'associazione esplicita degli alias tester con consenso informato, profilo PostHog EU autorizzato. **B6 ancora aperta: prima connessione a tre telefoni e ingestione PostHog EU +53 confermate; riaggancio automatico dopo Wi-Fi OFF e ricostituzione del trio dopo schermo bloccato falliti.** [Evidenza e prossimo gate nella PR #10](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8158673039). **P0 corretto sul sorgente +53 e verificato in [GitHub Actions 52371094850/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52371094850) (161 Flutter, 42 Kotlin, regressioni red→green); [readback indipendente PASS_SCOPED](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8163258382)**. **Cama ha autorizzato soltanto la Candidate +54**, generata dall'[esatto confronto +53 corretto](https://github.com/Arduino89/convoy-mesh/commit/3c72a3405588a3ce249d135f7591c708b7ea7eff) come [sorgente +54 versione-only](https://github.com/Arduino89/convoy-mesh/commit/0211d69415c87ea210d38f5401e336541ff8e6f4), non dalla base +46. [Workflow Candidate 52390837587/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52390837587) **SUCCESS**: Flutter/Kotlin/API35 superati, [archivio cifrato #18091066643](https://github.com/Arduino89/convoy-mesh/actions/runs/52390837587/artifacts/18091066643) verificato indipendentemente ([ricevuta PR #10](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8175474755)). +54 **firmata e validata per l'upgrade da +53 su Android 35**: [run protetta 52461198139/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52461198139) SUCCESS; [ricevuta con verifica indipendente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8176852916). APK owner firmata e conservata cifrata; versionCode 54, SHA-256 `bf29f8b5077e9a7be2e7e70ded3ce78b1283d6825b72bbb7d380496f0d5bf020`. **Consegna privata +54 autorizzata senza ulteriori OK conversazionali**: [conferma dell'autorizzazione continuativa di Cama](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8177019768). [Run `deliver-sites` 52466439012](https://github.com/Arduino89/convoy-mesh/actions/runs/52466439012) **WAITING** per lease Sites fresco e approvazione tecnica GitHub; [istruzioni di completamento nella PR #10](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8177042682). Serve Work con capacità Sites prima del clic; **+54 non ancora LIVE**. +53 privata e +52 conservata; RF/OEM/schermo spento da provare sui telefoni. [Protocollo di campo +53](https://github.com/Arduino89/convoy-mesh/blob/fb091f1dfff0c23c3a8d374b8b1130d51eca7cf5/docs/outdoor-53/campo.md).

Le sezioni archiviate sotto descrivono i rispettivi checkpoint storici; non identificano la beta corrente.

### Archivio +42 — 12 dicembre 2026

**Outdoor +42 — beta privata P9 firmata e consegnata; pipeline Lean Delivery preparata per le prossime beta (+43+); prossimo gate: collaudo fisico sui telefoni.**

- Ramo operativo: `experiment/wifi-direct-offline-lab-20261121`, [PR #10](https://github.com/Arduino89/convoy-mesh/pull/10) aperta, draft, non integrata. Ripartire da [CONTINUITY.md](CONTINUITY.md), non da `main` o dalle versioni storiche sottostanti.
- Sorgente compilato `+42`: [`3912b67`](https://github.com/Arduino89/convoy-mesh/commit/3912b6781467cc5b0ead907c8cab5064f0428fa4). Doppia evidenza CI Release `private-42` ([CI `48713085293/1`](https://github.com/Arduino89/convoy-mesh/actions/runs/48713085293/job/149740935077) + [recovery Outdoor API 35 `48721537522/1`](https://github.com/Arduino89/convoy-mesh/actions/runs/48721537522/job/149768868212)): 389 test Flutter, analisi con 22 rilievi informativi preesistenti, test Kotlin JVM, smoke MethodChannel API 35 e smoke Outdoor Release API 35.
- [Run protetto `48950604006/2`](https://github.com/Arduino89/convoy-mesh/actions/runs/48950604006/job/150613920304): firma permanente (`dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965`), invarianza payload (`36303269f7d5d0538c415c7490c2c3216b5e4cfabfe31064c0ac621a81e20c5c`) e aggiornamento in-place `+41 → +42` verificati su Android 35 con UID, permessi, consenso locale, blocco egress IPv4/IPv6 e rifiuto downgrade. [Verdetto e ricevuta +42](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7651375781).
- Telemetria cloud / PostHog: **OFF** nella `+42` e nella `+43` (cancellazione sintetica precedente ancora **PENDING**; diagnostica raccolta ed esportata solo localmente).

### Download e aggiornamento

Usare esclusivamente il [canale privato Outdoor autenticato](https://convoy-outdoor-beta-23.arduino89.chatgpt.site), verificando versione/build e [verdetto +42](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7651375781). Package `com.example.convoy_mesh.outdoor`, `0.7.7-outdoor+42` (`versionCode` 42), Release universale firmata (`arm64-v8a`, `armeabi-v7a`, `x86_64`), `60.416.424` byte, SHA-256 `fc6507a2eb6193e24eb5424892beb70e67526edda0690e2923b7670f5246025a`. La [+41 di riferimento](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/beta41/index.html) (`59.842.984` byte, SHA-256 `58c3f9940d2f56a3156b71bfc8500e626e3819044f54efdd52d14a7cb0b05c54`) resta conservata separatamente; Android rifiuta il downgrade in-place, quindi non disinstallare né cancellare dati senza decisione esplicita ed esportazione preventiva dei log desiderati.

Il link pubblico `experimental-latest` riguarda il precedente esperimento pedonale, **non** la beta Outdoor corrente. Nessuna nuova build, firma o pubblicazione è attivata dagli aggiornamenti documentali o dai template inerti Lean Delivery.

### Contratti e prossimi passi

- [CONTINUITY.md](CONTINUITY.md): mappa di ripartenza e registro unico delle prove correnti.
- [Contratto consegna +42, collaudo P9 e Lean Delivery (+43+)](docs/delivery/wifi42-private.md): modalità d'uso Outdoor BLE / Uscita condivisa P9 su scelta esplicita, rollback e pipeline snella a compilazione unica (`tools/convoy_lean_delivery.sh`, `.github/workflows/convoy-beta-candidate.yml`, `.github/workflows/convoy-beta-delivery.yml`).
- [Contratto Wi-Fi Direct LAB e Ledger P9](experiments/wifi_direct_offline_lab/README.md): protocollo, consenso, ammissione SAS, revoca/ritiro e limiti sperimentali.
- [Contratto diagnostico](docs/diagnostic-study-contract.md): raccolta locale, privacy e vincoli dati. Le tracce reali e i log con coordinate restano privati.
- Gate immediato: collaudo fisico della `+42` sui telefoni consenzienti (ingresso SAS, separazione/rientro, schermo spento, confronto autonomia/portata con `+41` BLE, consegna del ritiro) e revisione indipendente Jarvis della pipeline Lean Delivery.

## Archivio storico — fino al 21 novembre 2026

Le sezioni seguenti sono conservate integralmente per ricostruire decisioni, prove e istruzioni delle rispettive versioni. Non sono istruzioni operative per la +40: eventuali diciture “current”, “pending”, link pubblici o indicazioni di installazione si riferiscono al loro checkpoint originario. Per lo stato attuale prevalgono le fonti sopra.

<details>
<summary>Espandi README storico (esperimento pedonale, diagnostica, firma iniziale e Outdoor +20)</summary>

**Ramo Wi-Fi Direct LAB separato (2026-11-21):** [contratto e gate sperimentale](experiments/wifi_direct_offline_lab/README.md). Esperimento con Bluetooth spento, senza Internet, scambio sintetico e ACK fra due Android. Da implementare e provare; nessun effetto sulla +20 firmata, nessuna prova telefono né rete mesh dichiarata.

Android/Flutter for **walking and hiking groups in low-connectivity areas**: offline BLE exchanges and GNSS coordinates. No vehicle assumptions or road snapping. Not a replacement for mountain-safety precautions.

## Download on both phones

[Download the current experimental APK](https://github.com/Arduino89/convoy-mesh/releases/download/experimental-latest/Convoy-Mesh-Experimental.apk) — fixed public link; no GitHub account required. [Version and instructions](https://github.com/Arduino89/convoy-mesh/releases/tag/experimental-latest).

The filename/link remain the same when a reviewed candidate is promoted. Versioned prereleases retain earlier APKs; check the actual version/build inside the app. This is an experimental distribution channel, not a stable release. Android still requires confirmation to install. The current debug signing limitation below remains: a fixed download URL does not guarantee future in-place upgrade compatibility.

Publication reuses native GitHub Releases and the already-verified CI artifact, without rebuilding or signing it again. `.github/workflows/experimental-download.yml` publishes only the explicit run/source/checksum approved in that file; ordinary application builds do not automatically become downloads. After review, update those three values on the existing experiment branch. The workflow checks both successful Android jobs, exact source/hash/package/signature provenance, archives the version, updates `experimental-latest`, and downloads the published asset to recheck its hash. Only the rolling distribution tag may move. This branch-local push workflow does not depend on merging into main.

## Permanent beta signing — prepared, not active (20 November 2026)

Cama requested normal Android in-place updates for every subsequent delivered beta, without repeated uninstall or data loss. Keep the current Outdoor application ID `com.example.convoy_mesh.outdoor`, use a dedicated owner-controlled stable signing key for this beta line, and increment `versionCode` on each delivered candidate (first stable-signed candidate >=18). Reuse Android APK signing and the existing GitHub Actions/approved artifact distribution, not a custom updater or new paid service. Separate the beta signing identity from any future public-store release identity until the permanent package/Play App Signing decision is made; never silently switch the beta package or key.

**First transition:** previous +16 and +17 CI debug certificates differ; the previous private signing keys were not retained by the workflow. Investigate recovery before assuming an in-place migration is possible. Without the installed APK's original private key or a valid supported signing lineage, Android will reject a newly signed update. Export wanted diagnostic logs and custom settings before any necessary one-time uninstall; or preserve the existing app and agree a separate package migration. Never delete app data or uninstall on a user's behalf.

**Provisioning and gate:** the owner generates or controls the dedicated keystore and retains an encrypted offline backup, passwords separate. Never send the key/password in chat, repository, public artifacts or logs. Use restricted GitHub Actions secret storage and an owner-approved signing step on reviewed source; pin the expected *public* signing certificate SHA-256, reject absent/mismatched keys (no debug fallback for delivery), sign only the exact authorized artifact, and record final package/version/hash/certificate/run. Prefer isolating key access from build/test code and unreviewed agent writes. Do not expose a long-lived production signing key to debug/test workflows. Codex/Work or equivalent executable environment plus independent review must validate the signing and update gate.

**Required evidence before first durable beta handoff:** two successively numbered APKs signed by the same intended key, verified using apksigner; install the first on Android, create synthetic identity/settings/diagnostic data, update using Android package installation without uninstall, and assert version, data and permissions remain intact. Negative controls: wrong cert, missing signing configuration, and wrong package rejected; downgrade not distributed. Verify reusable artifacts and signature proof. No changes to BLE/GPS/PostHog/runtime behavior, no merge or public release; the existing `experimental-latest` link targets the pedestrian experiment and must not silently switch to Outdoor. Use explicitly approved private beta handoff. This is a plan, not evidence of a working long-lived key.

**20 November preparation:** candidate +18 changes only binary version metadata (no Dart, radio, GPS, map, PostHog or design changes); corrected stale emulator version expectation without weakening assertions. Normal CI artifact is still a DEBUG candidate, not a signed beta delivery. Added `tools/sign_outdoor_beta.sh` for owner-operated signing of an exact reviewed candidate on a trusted SDK machine; verifies source hash, package, version, APK alignment and pinned public certificate, and fails without producing a deliverable on mismatch. No long-lived key has been generated or uploaded. Owner-controlled provisioning and an actual upgrade proof remain required before activating an automated signing job or distributing +18. The earlier +17 can still be used for the independent consented telemetry test.

**Owner provisioning update:** owner reports creating the PKCS12 key and entering two environment secrets. Pinned public SHA-256 `dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965`. Dedicated branch-only workflow `.github/workflows/outdoor-beta-signing.yml` uses environment `convoy-beta-signing` (owner must verify required reviewers and branch restrictions), signs only exact successful +18/+19 inputs, tests update in a separate secret-free emulator job, then exposes a final +19 artifact only on success. Still pending actual approval, secret access, certificate verification, upgrade gate and independent review. Never publish the beta via the old release link.

## Current work

### Roadmap Convoy offline

Dopo la verifica dello scambio posizioni Wi-Fi Direct, il prodotto dovrà supportare messaggi offline al gruppo, a un destinatario o a più partecipanti selezionati. Un messaggio potrà restare in attesa quando il destinatario è irraggiungibile e riprendere su un percorso autorizzato. Gli stati di attesa, invio e consegna saranno distinti per destinatario. Identità, autorizzazioni, deduplicazione e recupero esistenti sono candidati al riuso. La riservatezza dei destinatari selezionati e l’eventuale inoltro tra partecipanti richiedono un progetto successivo. La topologia Wi-Fi Direct del LAB oggi collega ciascun client al capogruppo.


**Outgoing GPS warm handoff candidate +20 (2026-11-21).** Consent-based +19 PostHog log (21 retained/21 sent, 0 exclusions and drops, 21 seconds) confirms an Outing stop at elapsed 14.141 s, runtime FGS stopped 14.308 s and a fresh preview provider request at 16.083 s; the later fix remained acquiring before Test log stop. This is expected in previous code: `ConvoyMeshService.stopOuting` unconditionally disposes GPS. The separate Test log stop only stops diagnostics and has no GPS disposal code. Choice: reuse current GPS service/map page, minimal state ownership change. When Termina uscita is pressed while Map is visible and app resumed, demote Outing to foreground-only GPS preview without new provider, track points, or FGS; preserve original measurement time and frozen trail. When off Map or background, stop GPS as before. 3 regression cases and a signed-beta version +20; emulator verifies actual new GPS callback after stop, no request/FGS/trail. Initial acquisition speed remains unproven by this ~21 s partial-outing log; no changes to GPS filter thresholds/cadence or BLE. CI and review pending. +19 signed remains recommended until +20 signed by same owner key and verified with in-place update; no public release or auto-upload.


**Warm GPS handoff candidate +19 (20 November 2026).** Field report on +17: pressing Avvia uscita loses the previously acquired GPS indicator. Static cause confirmed: AppShell explicitly disposed preview and LocationFusionService reset the estimator. Preserve provider/filter and original timestamps on promotion; establish a separate outing history boundary. Added GPS request/ready/promotion diagnostic markers and tests, baseline counterproof, and emulator assertions. Cold acquisition still requires three consistent fixes over >=8 seconds with the existing five-second request cadence; thresholds unchanged and actual first-fix delay not yet established. New CI, independent review, and physical A/B test are pending. +18 signing-only candidate retained separately; permanent signing remains inactive. No release or new real data transfer.

**Outdoor LAB frontend (draft [PR #9](https://github.com/Arduino89/convoy-mesh/pull/9), `experiment/frontend-design-studio`):** residual correction `a91ff715ae13bd0525f8bfdeb4b023bad1817597` passed [run #44514378831](https://github.com/Arduino89/convoy-mesh/actions/runs/44514378831), 210 tests, three expected baseline failures, APK build and emulator. New closed-beta candidate **0.7.7-outdoor+17** restores explicit PostHog EU upload on owner direction (2026-11-19), retaining per-send own/peer consent, exact preview, no auto-send or retry. It adds terminal transfer totals and an isolated seven-event synthetic cloud test. **New CI and exact readback pending**; retention/deletion not verified, no public release or fixed-download change. See [continuity](CONTINUITY.md) and [diagnostic contract](docs/diagnostic-study-contract.md).

**Diagnostic beta candidate on this branch:** `0.7.7-diaglab+15`, draft [PR #8](https://github.com/Arduino89/convoy-mesh/pull/8); executable source `7557bd21df41a91275e4c40ff25c4ebc3afc1cbc`. [Run #43740328846](https://github.com/Arduino89/convoy-mesh/actions/runs/43740328846) attempt 1 **SUCCESS** in Flutter tests, analyze, debug APK build and Android emulator screen-off smoke. **Scope deliberately small, Radar BLE only:** BLE status names localized with subtle green/red tint, status tap routing (app permissions/Bluetooth/location settings or explanation; ready => short SnackBar); active scanning has #4 concentric pulse waves (inactive => static); local and peer names slightly emphasized; long Nearby/RSSI/GPS caveat moved behind help `?`, keeping a compact mode/GPS freshness line visible. No BLE/GPS behavior or other page modified. `+14` tester-context diagnostics stay intact; see [study contract](docs/diagnostic-study-contract.md) and [continuity](CONTINUITY.md). **No merge or public release**. Private handoff APK identity: `com.example.convoy_mesh.diaglab`, versionCode 15, versionName `0.7.7-diaglab`, **164427847 bytes**, SHA-256 `129dc9c776dc23ff3ec2e6a6d4648080e9a3971bb5068e6fd157b43a968a5fa9`; source artifact `convoy-mesh-debug-apk` (id 14172416652). APK v2 debug cert SHA-256 `498f41d9740526d4dfa64a7cb09849e7e2c7047d75a595401c187b08c8c7bb85` differs from +13: no in-place update guaranteed; **export local logs before any uninstall**. Real handset appearance/permission settings still to be verified. Cloud personal-data deletion/retention remains an independent blocker for broader data collection.

**Underlying pedestrian baseline:** **0.7.7-exp1+9**, [draft PR #4](https://github.com/Arduino89/convoy-mesh/pull/4), branch `experiment/pedestrian-acquisition-v1`. Based on PR #1 application line `c3ef471754d7e1a4b3cf2558e5c2fadbb9d4f0a7`, not old main or PR #3 ledger. **No merge.**

**149/149 CI tests pass**. The unchanged application baseline plus the same 34 shared regressions passes 122 and fails 19; all 107 original tests pass. [Android run #121](https://github.com/Arduino89/convoy-mesh/actions/runs/37198612027), attempt 1, passed both build and API35 emulator jobs, including signature/package checks and fresh trail growth while asleep. The exact APK bytes and signature have also been independently verified. Ready for the requested experimental two-phone trial; physical validation remains pending.

Read [CONTINUITY](CONTINUITY.md), [implementation, measured limits and field protocol](docs/pedestrian-exp1.md), and [synthetic comparison CSV](docs/pedestrian-exp1-results.csv).

### Verified APK checkpoint — 4 October 2026

- Executable source: `9ca9107f229af91354116278c9970b39d0a4e81e`; run #121 / `37198612027`, attempt 1, **success**. Later documentation commits do not change the APK's build stamp.
- Delivered filename: `Convoy-Mesh-0.7.7-exp1-9-9ca9107.apk`; **164,372,655 bytes**. SHA-256 verified across all transport parts, reconstructed APK and emulator input: `9737bf12b116a4321f0e7a54f9b09b1d0e13ff0c95e682aba3ba0d9b793dba11`. Original artifact `convoy-mesh-debug-apk` / `11302051883`.
- Verified APK v2 debug signature; certificate SHA-256 `cb1d666bfbeadb5ae3cf4b191470505f2f2fa5f985a8bda5bd7ad3fe95efb118`. Package/version/label correct; minSDK **24**, arm64-v8a / armeabi-v7a / x86_64 included. Independent local verification also recomputed signed content and checked the RSA signature.
- Screen-on control: four trail points. After verified Android sleep: **14 new GPS fixes and 14 fresh trail points**, source span **69.01 s**, raw net movement **86.52 m**, mean **1.25 m/s**. Counts increased 14 -> 28 GPS and 4 -> 18 trail; wakefulness was `Asleep` at both boundaries. Resume and independent Test log after outing stop passed.
- Run #120's zero-trail failure was reproduced without Android lifecycle: its ~0.44 m/s GPS-only stimulus with quiet IMU stayed below the existing motion gate. Corrected only the smoke stimulus and added two service regressions; production thresholds unchanged. Very slow walking remains a measured limitation.
- Next: the three physical sessions in the existing protocol. No merge, production release or real-device accuracy claim.

### Previous candidate preserved

The `fix/v0.4-stability` branch / PR #1 remains unchanged. Previous executable **0.7.6+8**: source `3e056f88ab44a4fbb9989058a9191e2bebc3cba4`, run #105 `34701227901`, APK SHA-256 `6fd9baa63e41e62259ac8d11db9993b034605625c91be478b3f51ee594fbc3f8`. Automated gates passed; physical hardening remained pending. Its APK artifact has expired: retain existing copies/installs. It is not newly downloadable or signature-comparable here.

### Experimental changes

- Acquire a supported moving endpoint without requiring a stationary cluster; no provisional coordinates sent to peers or recorded.
- Retain at most 26 source-time bins over 25 s; select motion evidence by time, preserving bounded short-gap support.
- Require GPS corroboration for large innovations even when IMU says moving.
- Test the actual service's preview/outing ownership, freshness and track segments with an injected test clock.

Provider, requested **5-second** updates, IMU classifier, BLE/HISTORY and renderer are unchanged. Slow GPS-only walking, tight curves and coherent drift retain measured limitations. No new fusion library, ledger, GATT/CoC or cosmetic animation.

## Install and retain rollback

Install as **Convoy Mesh Exp**, package `com.example.convoy_mesh.pedestrianexp1`, version **0.7.7-exp1+9**. This is a separate app, not an in-place update: previous app/data remain installed. Grant permissions and set names again; use only one Convoy app at a time per phone.

Do not uninstall the previous app merely to try this candidate. To return, end the experimental outing and reopen the previous app. Uninstalling deletes local data: export wanted logs first. Debug signing keys are not retained between CI builds, so future in-place updates cannot be assumed compatible. Keep the exact delivered APK and compare version/build stamps on both phones.

Test log can start in Nearby, span an Outing and remain active after **Termina uscita**. End/export it explicitly; each recording is capped at four minutes. Logs contain coordinates and remain private. The three sessions in the protocol each fit that limit.

## Architecture and nonclaims

Nearby uses native Android BLE without continuous GNSS/FGS. Map preview does not own outing history. Outing adds GNSS/trail and the foreground owner. Radio presence and source-coordinate freshness are separate; heartbeat does not refresh old coordinates. POS TTL respects remaining fix freshness. Bounded HISTORY ACK/retry never overwrites live peer position.

No guaranteed metre-level positioning, radio range, lossless HISTORY, receiver-declared missing ranges, process-loss outing reconstruction, guaranteed force-stop survival, authenticated groups, general multi-hop mesh, downloaded offline basemap or production signing policy.

## Validation

Use Flutter **3.47.4**, matching the previous CI SDK:

```sh
cd ConvoyMeshApp
flutter pub get --enforce-lockfile
flutter test --no-pub --coverage --reporter expanded
flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings
dart run tool/pedestrian_candidate_probe.dart candidate
ORG_GRADLE_PROJECT_convoyExperimental=true flutter build apk --debug --no-pub --dart-define=BUILD_COMMIT=local-review
```

CI verifies exact source, tests/analyzer, APK signature/package/version/minSDK/ABI and API35 preview/screen-off/resume/Test-log behavior. APK transport parts are downloads of the same bytes, not additional candidates. Emulator checks do not prove physical GNSS/BLE, OEM Doze or battery endurance. Analyzer retains the existing nonfatal warning/info policy.

Private logs can be replayed locally with `dart run tool/replay_diagnostics.dart /private/path/test.jsonl`; never commit them. Smoother output alone does not prove absolute accuracy.

## Main components

- `ConvoyMeshApp/lib/location/pedestrian_position_estimator.dart`: bounded estimator.
- `ConvoyMeshApp/lib/services/location_fusion_service.dart`: provider lifecycle, preview/outing and track writer.
- `ConvoyMeshApp/lib/location/pedestrian_motion_classifier.dart`: unchanged motion evidence.
- `ConvoyMeshApp/lib/services/convoy_mesh_service.dart`, `lib/ble/convoy_ble_codec.dart`: unchanged radio protocol.
- `ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/`: native ownership/BLE.
- `ConvoyMeshApp/lib/services/diagnostic_recorder.dart`: local logs and version/build stamp.
- `ConvoyMeshApp/test/`, `tools/android_smoke.sh`, `.github/workflows/android-debug.yml`: automated evidence.

Work only in `Arduino89/convoy-mesh`. Do not touch Cama-Enterprise, Sagre, NUC/Bridge or shared-worker state.

</details>
