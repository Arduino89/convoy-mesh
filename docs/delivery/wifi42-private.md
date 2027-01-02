# Convoy Mesh — consegna delle beta private

Questo documento conserva il contratto Lean Delivery già operativo e il riferimento storico +42. Per la versione corrente partire da [CONTINUITY.md](../../CONTINUITY.md#status). La procedura aggiunta qui sotto è un pilota locale autorizzato da Cama il 30 dicembre 2026, da valutare dopo la prova completa sulla +55.

## Pilota +55 — flusso unico dal sorgente alla consegna privata

**PILOTA, non norma definitiva.** Si prova questo flusso con la +55 già autorizzata; diventa riferimento stabile solo dopo la consegna verificata e il bilancio del pilota.
Questa sezione precede lo storico +42. Si riusano CLI, workflow, checkpoint, PR #10 e Site privato esistenti.
La scheda della versione è [docs/outdoor-55/README.md](../outdoor-55/README.md); CONTINUITY rimanda alla scheda e indica soltanto stato, sorgente corrente e prossimo gate.
Il mandato vigente copre i passaggi autorizzati e le correzioni pertinenti: nessun nuovo consenso conversazionale per ogni scambio Codex–Work.

### Il passaggio da rendere esplicito

La request contiene già `source_sha`, ma non certifica che il sorgente integrato sia stato consegnato, provato con la suite completa e revisionato.
Il produttore consegna quindi un **commit eseguibile recuperabile da GitHub**, distinto da HEAD documentale e dal commit del rapporto.
Patch e banchi rimangono prove e strumenti di riproduzione; prima della review finale il loro risultato è già presente nel commit eseguibile.
L'app +46 eventualmente presente nel ramo documentale non è il sorgente della beta: la Candidate compila il checkout esplicito `candidate-source`.
Si usano campi nella scheda della versione, senza estendere gli schemi JSON o aggiungere registri, workflow o servizi.

### Fasi, ingressi e uscite

| Fase | Ingresso e lavoro | Uscita richiesta prima di proseguire |
|---|---|---|
| 1. Codex: consegna eseguibile | Base reale, mandato e rilievi; integrazione completa, versione/package/profilo fissati. | SHA sorgente, alberi, delta e ricevuta delle prove nella scheda. |
| 2. Preparazione prima della Candidate | Sullo stesso sorgente eseguire **tutta la suite Flutter** e analyzer già previsti dal workflow, oltre alle regressioni pertinenti e verifiche Kotlin disponibili. | Comandi, ambiente, SHA e risultati effettivi. Limiti Kotlin/Android espliciti. Questo avviene **prima di chiedere l'approvazione Candidate**; la build Release resta nella pipeline. |
| 3. CM_Work1 autentica | Stesso sorgente e rapporto. Review del delta, riuso delle prove pregresse applicabili, controlli nuovi per i rischi cambiati. | Verdetto depositato con SHA/perimetro, prove eseguite o riusate e limiti. Un rilievo nel mandato torna a Codex e poi a Work sul solo delta pertinente. |
| 4. Candidate | Verdetto ammissibile, sorgente/ambiente fermi, baseline disponibile. Preparare la request con `prepare-candidate`, eseguire il preflight e controllare il JSON fuori dal percorso che attiva il workflow. | Dopo il push: run/tentativo e **due job verdi**, ricevuta e unico artefatto `candidate_tested` valido. Non distribuibile. |
| 5. Firma e upgrade | Ricevuta reale, commento personale generato con `print-approval`, baseline +54 validata. Usare `prepare-delivery --operation sign-and-upgrade`. | Firma del candidato esatto, checkpoint `signed_unvalidated`, quindi upgrade API35 riuscito e `validated_distributable` custodito con provenienza. |
| 6. Promozione privata | Stesso artefatto validato e commento; request `deliver-sites` con hash APK firmata e run/tentativo esatti. Verifica audience, lease fresco vincolato al run. | `SOURCE_PREPARED`, SHA Git privato e baseline conservata. Firma e upgrade restano separati da Sites. |
| 7. Deploy e rilettura | Sorgente privata preparata, deploy nativo sul Site esistente e audience owner-only confermata. | Deployment riuscito e `HTTP_VERIFIED` per +55 e +54; metadati, dimensioni e SHA-256 dei byte consegnati coincidono con le ricevute fidate. |
| 8. Chiusura del pilota | Catena completa, link privato utilizzabile dal proprietario, esiti e scostamenti registrati. | Ricevuta finale nella scheda e bilancio misurabile. Soltanto ora il flusso può essere consolidato come regola. |

Se la chat autentica CM_Work1 non è accessibile, la fase 3 resta bloccata: preparare un solo pacchetto completo per il ripristino dell'accesso.
Una revisione locale di supporto non assume il nome o il verdetto di Work. Nessun PASS è dedotto dal solo successo del produttore.
Ogni modifica successiva conserva un nuovo SHA e un delta esplicito; si aggiornano prove e review pertinenti prima della request successiva.
Il push dei file request è un trigger: si pubblicano solo richieste complete e controllate, non bozze.
Per +55 si può custodire `docs/outdoor-55/candidate-request.prepared.json`, inerte rispetto al workflow Candidate che osserva solo `.github/convoy-beta-candidate-request.json`.
La scheda indica percorso e SHA-256 della richiesta preparata, distinguendola da quella attiva e dal commit di controllo.
Solo dopo il verdetto ammissibile Work sul medesimo sorgente e il preflight, copiarne i byte invariati nel percorso attivo; se cambiano sorgente o prerequisiti, rigenerare e registrare il nuovo hash.
Questo file è l'input preparato della versione, non una seconda autorizzazione. La richiesta di firma si prepara soltanto dalla ricevuta Candidate reale.

### Scheda per versione: campi minimi

| Gruppo | Campi essenziali in `docs/outdoor-55/README.md` |
|---|---|
| Stato e mandato | Decisione autorizzante, fase corrente, blocco reale, prossimo passo e riferimento temporale delle osservazioni. |
| Sorgente | `source_sha` eseguibile; tree repository/app; versione, package, profilo; base reale e delta; SHA del rapporto distinto dal sorgente. |
| Prove e review | Comandi, ambiente e risultati associati al sorgente; suite completa e analyzer; regressioni; limiti; verdetto autentico Work, SHA valutato e prove pregresse riusate. |
| Baseline | Versione/source; run/tentativo e artifact; SHA-256, byte e certificato dell'APK firmata. |
| Candidate | Request preparata/percorso/hash e request attiva/commit di controllo, distinti da `source_sha`; run/tentativo, job, artifact e ricevuta; hash APK CI, payload e ciphertext distinti dal digest ZIP. |
| Firma e upgrade | ID commento personale; run/tentativo; checkpoint disponibili e scadenze; package/versione, byte, SHA-256 APK firmata e certificato; esito API35 e ricevuta validated. |
| Consegna | Run/tentativo di promozione, SHA Git privato, Site/versione/deployment, audience, URL stabile, esito readback +55/+54 e negazione accesso anonimo. |
| Bilancio | Tentativi falliti e causa/correzione; checkpoint riusato; conteggio reale build/firme/gesti owner; limiti residui e prossimo gate. Nessun token o dump privato. |

La scheda collega le prove già esistenti, senza copiarne i log. CONTINUITY non diventa un secondo registro di rilascio.
Il rapporto Codex riporta lo stato reale delle prove: host, Gradle/Kotlin, emulatore e telefoni sono evidenze diverse.
La suite completa della preparazione non sostituisce quella della Candidate; serve a intercettare incoerenze ordinarie prima del gesto protetto.

### Recupero dal checkpoint effettivamente ottenuto

| Stato osservato | Ripresa consentita dal contratto esistente |
|---|---|
| Candidate fallita, nessun candidato ammissibile | Conservare il fallimento, correggere la causa, verificare il delta e avviare la nuova Candidate necessaria. Non inventare una ricevuta. |
| Candidate valida, richiesta di firma incompleta | Correggere e verificare la request usando la medesima ricevuta; conservare candidato e approvazione personale ancora corrispondenti. |
| `signed_unvalidated` custodito, upgrade fallito | `upgrade-only` sul run/tentativo e sull'APK firmata del checkpoint, quando i gate lo ammettono. Nessuna nuova firma o build. |
| `validated_distributable` disponibile, Sites non pronto | Conservare il checkpoint e riprendere `deliver-sites` con credenziale fresca e riferimenti esatti. |
| `SOURCE_PREPARED`, manca deploy o HTTP | Riprendere deploy/rilettura dalla stessa sorgente; evitare un altro push se la ricevuta è già promossa. |
| Artifact assente/scaduto, baseline divergente o identità errata | Arresto del passaggio; applicare solo il recupero già previsto dal contratto, dopo verifica della baseline. Nessuna sostituzione implicita. |

La ripetizione automatica dell'emulatore resta quella esistente, una sola volta su perdita ADB dimostrata; un errore applicativo conserva il rosso.
Ogni recupero usa il run **e il tentativo** verificati. Il CLI non importa automaticamente `candidate_attempt` dalla ricevuta: specificarlo.
Il ripristino della vecchia APK conservata non promette downgrade in-place; prima di una disinstallazione necessaria si conserva quanto esportabile.

### Gesti personali ridotti a quelli necessari

Nel percorso ordinario attuale sono previsti **quattro gesti GitHub**:

1. Approvare l'ambiente della Candidate pronta.
2. Pubblicare personalmente nella PR #10 la riga esatta prodotta da `print-approval` dalla ricevuta reale.
3. Approvare un solo run `sign-and-upgrade` per ottenere firma e validazione insieme.
4. Approvare il run separato `deliver-sites` dopo che il lease fresco è disponibile.

Il commento deve essere di `Arduino89`, personale (`performed_via_github_app` presente e nullo), con source e payload esatti; si riusa nella consegna.
`deliver_sites` resta `false`: il CLI richiede l'operazione separata e non offre una combinazione firma+Sites da attivare qui.
Verificare accesso al Site prima, ma creare il lease solo per il run di consegna effettivo, con validità residua oltre 150 secondi prima dell'approvazione.
Se il connettore non fornisce la credenziale compatibile col trasporto già previsto, risolvere il blocco prima di spendere quel gesto owner.
Eventuali approvazioni native dello strumento Sites e il ripristino di accesso a Work restano espliciti; non si promette di eliminarli.
Contare anche i gesti aggiuntivi realmente richiesti e la loro causa; nessun nuovo ambiente, segreto o bypass nel pilota.

### Quando il pilota può dirsi concluso

- La scheda dimostra una catena continua: sorgente consegnato/provato → review autentica → Candidate → firma/upgrade → byte distribuiti.
- Il sorgente della Candidate corrisponde alla consegna revisionata; ogni delta successivo è esplicito e verificato, con zero ricostruzioni implicite dopo la review.
- La +55 firmata supera l'upgrade +54→+55 API35 e conserva identità/firma previste; ricevute e checkpoint sono recuperabili.
- Il Site owner-only distribuisce la stessa APK validata: readback autenticato, conteggio, byte e hash corretti; +54 verificata e conservata; anonimo negato sui contenuti protetti.
- Si riportano numeri reali di tentativi, build Release, firme permanenti e gesti owner; il percorso finale riusa una sola APK candidata fino alla consegna.
- Gli scostamenti sono chiusi o diventano un blocco esplicito. Un run verde, un `SOURCE_PREPARED` o un link da solo non chiudono il pilota.
- La ricevuta finale distingue la consegna software da RF/GPS e ingestione P1 reali, che rimangono da verificare sui telefoni.

### Punto di partenza +55 del pilota

Il run `52829872032/1` sul sorgente `10d36cbd6c4c1c69fb075f6f48cc5c43f9d93f75` è fallito nel test statico: nessuna APK prodotta; il fallimento e il gesto owner già sostenuto restano visibili nel bilancio.
La correzione Codex conosciuta è `7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa`, solo test. Verificare la consegna finale prima di fissare il prossimo `source_sha`; manca il nuovo verdetto autentico CM_Work1.
La baseline è la +54 validata nel run `52461198139/1`, artifact `18121011113`, APK `bf29f8b5077e9a7be2e7e70ded3ce78b1283d6825b72bbb7d380496f0d5bf020`, 60.907.944 byte.
Finché la review autentica non è conclusa, preparazione completabile e pilota aperto; nessuna nuova Candidate approvata o consegna +55 dichiarata.

## Riferimento storico +42 — collaudo privato

Il profilo Release `private-42` usa il package `com.example.convoy_mesh.outdoor` e la firma permanente. Il selettore **Avvia uscita** offre Outdoor con BLE e Uscita condivisa offline. Il flag P9 è attivo in questo profilo, spento nel default generale. La condivisione richiede una scelta esplicita. La diagnostica è raccolta ed esportata soltanto in locale. La cancellazione PostHog precedente resta PENDING.

La +42 è disponibile sul sito privato. Il run protetto ha verificato firma permanente, aggiornamento in-place da +41 su Android 35, consenso locale e blocco egress. Le due pagine di download hanno superato la rilettura autenticata dei frammenti. [Scarica +42](https://convoy-outdoor-beta-23.arduino89.chatgpt.site) · [Scarica la +41 di riferimento](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/beta41/index.html) · [Verdetto e impronte](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7651375781)

## Firma e aggiornamento

La CI ordinaria (`48713085293/1`, job `149740935077`, sorgente `3912b6781467cc5b0ead907c8cab5064f0428fa4`) verifica in Release con chiave di CI 389 test Flutter, analyzer, build `private-42`, test Kotlin JVM, identità APK e smoke MethodChannel API 35 con ritiro del consenso, conservando inalterato l’esito `failure` dovuto unicamente alla perdita ADB nello smoke Outdoor. La prova complementare isolata (`48721537522/1`, job `149768868212`, workflow `3bda0740ec49bd5937cf7bb9cf27c8bff367470c`, artefatto `16491935016`) ricompila lo stesso sorgente e profilo con le stesse cache Gradle revisionate e completa su API 35 lo smoke Outdoor Release (entrambe le modalità disponibili, avvio condivisa solo su scelta esplicita, singolo provider GPS, ciclo Home/schermo spento e Stop), registrando l’APK di recovery `f433b697cea6e45778f2a10067040a170e3a8cf574743a213f280e24429ed6ff` (ricompilazione distinta, non identica byte-per-byte alla CI originaria né all’APK firmato finale) e l’impronta payload `36303269f7d5d0538c415c7490c2c3216b5e4cfabfe31064c0ac621a81e20c5c`.

La firma permanente parte solo dopo il commento personale di `Arduino89` nella PR #10 con la riga esatta `CM42-P9-PRIVATE-APK APPROVO +42 CLOUD OFF 3912b6781467cc5b0ead907c8cab5064f0428fa4`. Il file `.github/convoy-wifi42-signing-request.json` e `tools/wifi42_delivery_gate.sh` vincolano entrambi i run (`48713085293/1` e `48721537522/1`), i rispettivi job e step, gli artefatti non scaduti, la ricevuta di recovery e l’hash payload. Prima della firma, il workflow protetto verifica che il payload dell’input compilato coincida con `36303269f7d5d0538c415c7490c2c3216b5e4cfabfe31064c0ac621a81e20c5c`; dopo `apksigner`, `tools/apk_payload_sha256.py --verify-signed` verifica che siano cambiati soltanto firma e contenitore (invarianza di elenco entry non-firma, metodo di compressione, dimensioni, CRC e SHA-256), affiancando `zipalign -c -P 16 4`, `aapt` (package, versionCode `42`, ABI, assenza di `debuggable`) e `ConvoyApkCertificate` poiché il solo hash payload non autentica il blocco firma v2/v3 né l’allineamento ELF. L’approvazione umana dell’ambiente `convoy-beta-signing` e il rinnovo del lease cifrato a vita breve `.github/convoy-wifi42-delivery.json` per la sorgente Sites privata restano passaggi distinti. La ricevuta `signed-42-receipt.json` attesta la doppia evidenza, il payload, l’APK firmato esatto, la persistenza sintetica, il consenso locale, il blocco IPv4/IPv6 e il rifiuto del downgrade in-place su API 35. [Mandato +42](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7600161789) · [Continuità](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7615136256)

La +41 ha dimensione 59.842.984 B e SHA-256 `58c3f9940d2f56a3156b71bfc8500e626e3819044f54efdd52d14a7cb0b05c54`. La procedura di consegna verifica ricevuta, parti e firma e, al momento della promozione della +42, conserva pagina (`/beta41/index.html`), ricevuta e download +41 separati nello stesso sito privato. [Ricevuta +41](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7499819513)

Se serve tornare al comportamento precedente, usare **Avvia uscita Outdoor** sulla +42 per continuare in BLE mantenendo dati e installazione. Per reinstallare la versione +41 dopo un downgrade rifiutato, conservare prima i dati esportabili con **Esporta diagnostica privata**. La disinstallazione può rimuovere dati locali e chiavi dell’app. L’esportazione diagnostica è un file per consultazione e il ripristino dell’archivio cifrato dopo disinstallazione resta da verificare. La scelta di reinstallare è manuale e va fatta solo quando l’archivio locale è stato valutato.

## Contratto Lean Delivery per le prossime beta (+43 e successive)

### Profilo P9 EU dalla +44

Per la +44 usare esclusivamente `prepare-candidate --version 44 --source <SHA> --profile private-p9-eu-330212` dopo la review e l’autorizzazione operativa. La modalità è `p9-eu-330212`. Il profilo va sempre indicato. Restano disponibili `private-p9-cloud-off` e `private-ble-cloud-off`. Il default ordinario rimane OFF. L’[eccezione privata](../diagnostic-study-contract.md#decisione-proprietario--eccezione-cloud-per-beta-private-dal-13-dicembre-2026) vale anche per le successive beta equivalenti fino a revoca o variazione materiale.

Il job Candidate richiede l’ambiente esistente `convoy-beta-signing` anche per i profili OFF. Solo lo step di build EU richiede `CONVOY_LAB_POSTHOG_TOKEN`, di sola ingestione ed estraibile dall’APK. Le beta private equivalenti riusano il secret delle +39/+40/+41. Token assente, malformato o sintetico blocca la build. Se disponibile, il riferimento indipendente `CONVOY_EU_330212_TOKEN_SHA256` deve essere valido e coincidere. Senza riferimento resta il rischio di destinazione errata se il token è cambiato. Il formato e l’endpoint EU non provano il progetto attuale. Nessuna chiave di firma o decifratura nella Candidate. Nessun inserimento dopo i test.

Usare `print-approval` sulla ricevuta. La dicitura EU è `CLOUD P9 EU 330212`. Testare il payload unico e conservare la +43 come baseline (run `49089248745/1`, artifact `16665868388`). L’upgrade API 35 richiede il segnale EU con consenso sintetico rimasto locale e blocco IPv4/IPv6. Non dimostra ricezione cloud. Firma, validazione e promozione restano separate.

### Scelta architetturale e Principio 11 (livello minimo sufficiente)

Per eliminare le quattro ricompilazioni protette, la scrittura ad hoc di workflow/script numerati a ogni versione e la perdita del binario firmato o validato su errori ADB o scadenza del lease Sites, la pipeline evolve riusando esclusivamente i componenti già presenti nel repository (`tools/wifi40_release_build.sh`, `tools/apk_payload_sha256.py`, `tools/ConvoyApkCertificate.java`, `tools/android_wifi23_signed_upgrade.sh`, il recupero AVD su perdita ADB, la busta `openssl cms -encrypt -binary -aes-256-gcm` del checkpoint `+23` e la promozione atomica con rollback di `tools/wifi39_private_delivery.sh`), senza nuovi servizi, nuovi segreti o modifiche al codice applicativo:

1. **Sviluppo snello e compilazione Release unica (`convoy-beta-candidate.yml`):** durante lo sviluppo ordinario si usano test Dart/Kotlin mirati e build Debug (`tools/convoy_lean_delivery.sh dev-check`), mantenendo esplicita la differenza di runtime tra Debug/JIT (`debuggable=true`, asserzioni attive) e Release/AOT universale (`arm64-v8a`, `armeabi-v7a`, `x86_64`, `debuggable=false`). Al checkpoint di rilascio, il candidato Release viene compilato **una sola volta** nel job Candidate protetto, provato su due runner API 35 paralleli (smoke Outdoor Release dopo `gradlew --stop` e smoke MethodChannel isolato, ciascuno con un solo recupero su perdita ADB dimostrata e arresto immediato su errori applicativi o d'identità) e sigillato con il certificato pubblico X.509 esistente `docs/delivery/convoy-transport-recipient.pem` (`DER SHA-256 = 7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921`, la cui chiave privata `CONVOY_WIFI23_RECIPIENT_PEM` risiede esclusivamente in `convoy-beta-signing`). Il workflow protetto firma **lo stesso binario già testato**, senza installare Flutter/Gradle né ricompilare.
2. **Tre checkpoint protetti distinguibili, custoditi e riprendibili (`convoy-beta-delivery.yml`):**
   - `candidate_tested` (`convoy-beta<N>-candidate-encrypted`, retention 30 giorni, `distributable: false`): binario CI verificato e cifrato, non firmato con chiave permanente.
   - `signed_unvalidated` (`convoy-beta<N>-signed-preupgrade-encrypted`, retention 14 giorni, `distributable: false`): firmato con il certificato permanente `dd058e99…`, verificato per invarianza di payload/contenitore (`--verify-signed`, `zipalign -c -P 16 4`, `ConvoyApkCertificate`) e caricato cifrato **prima** di avviare l'emulatore. Consente di riprendere il solo test `upgrade-only` senza ricompilare né riaccedere a `CONVOY_KEYSTORE_BASE64`, ed è categoricamente rifiutato dalla fase di pubblicazione.
   - `validated_distributable` (`convoy-beta<N>-validated-encrypted` + ricevuta in chiaro `convoy-beta<N>-signed-provenance`, retention 90 giorni, `distributable: true`, `upgrade_verified: true`): sigillato **prima** del trasferimento al sito privato dopo il PASS dell'aggiornamento in-place su Android 35 (UID, permessi, preferenze, consenso locale, blocco egress IPv4/IPv6 e rifiuto downgrade). Serve inoltre automaticamente come baseline cifrata `+(N-1)` per la beta successiva, eliminando la dipendenza da un lease Sites vivo durante firma e upgrade.
3. **Custodia, scadenze, preflight e fallback deterministici:**
   - **Preflight rapido:** ogni fase verifica in pochi secondi schema JSON, corrispondenza `pubspec.yaml`, commento personale `Arduino89` (`performed_via_github_app == null`) vincolato a `CONVOY-BETA APPROVO +<N> <PROFILO> CLOUD <OFF oppure P9 EU 330212> <SOURCE_SHA> PAYLOAD <PAYLOAD_SHA256>` (anti-replay su versione, profilo, sorgente e payload), disponibilità non scaduta degli artifact/baseline richiesti e validità temporale del certificato di trasporto.
   - **Retention baseline e bootstrap `+42 → +43`:** gli artifact GitHub Actions non sono archivio permanente (limite 90 giorni; inoltre la `+42` è stata consegnata prima della custodia `validated-encrypted`). Quando l'artifact `convoy-beta<base>-validated-encrypted` è assente o scaduto, `tools/convoy_lean_delivery.sh seal-baseline` cifra localmente la baseline firmata verificata verso `7f4441ae…` in frammenti `<20 MB` caricabili su un ref Git di custodia (`base_source: "git-ref"`, solo ciphertext `AES-256-GCM` pinnato per commit e SHA-256, zero APK in chiaro nel repository pubblico); il recupero da `sites` resta terzo fallback esplicito.
   - **Scadenza certificato X.509 di trasporto:** `convoy-transport-recipient.pem` (`RSA-3072`) scade il `2027-01-07T15:05:25Z`; il preflight emette avviso sotto i 14 giorni residui e fallisce chiuso sotto le 24 ore, prima di avviare build o emulatori, segnalando la rotazione coordinata del certificato pubblico e di `CONVOY_WIFI23_RECIPIENT_PEM`.
4. **Isolamento del limite esterno ChatGPT Sites e operatività senza crediti AI:** Cama può generare le richieste JSON, verificare l'impronta della riga di approvazione e avviare `CANDIDATE`, `SIGN` e `UPGRADE` con il solo comando deterministico `tools/convoy_lean_delivery.sh` e l'approvazione GitHub, senza invocare alcun LLM. L'unica dipendenza esterna non automatizzabile fuori da ChatGPT resta il token OAuth effimero per `git.chatgpt-team.site`: essa viene confinata alla sola operazione `deliver-sites` (~20 s), ripetibile autonomamente a partire da `convoy-beta<N>-validated-encrypted` senza toccare build, keystore o emulatore, aggiornando la pagina HTML solo dopo la verifica remota di tutti i frammenti e preservando `/beta<N-1>/index.html`.
5. **Nota separata sulle approvazioni (proposta non operativa):** la governance attuale (commento personale su PR #10 + approvazione umana `convoy-beta-signing`) resta integralmente attiva. Dopo il gate Candidate, con `sign-and-upgrade` indipendente da Sites, il percorso ordinario richiede già una sola approvazione environment per ottenere il binario firmato e validato (più una seconda per il run separato di promozione Git). Qualora Cama desiderasse in futuro evitare la seconda approvazione per la sola promozione `deliver-sites`, basterebbe un environment dedicato ai soli secret di trasporto (`CONVOY_WIFI23_RECIPIENT_PEM`, senza `CONVOY_KEYSTORE_*`): tale separazione non viene attivata in questa revisione e resta subordinata a decisione esplicita del proprietario.

## Collaudo dopo la consegna

1. Iniziare nel P4 sintetico. Passare a prove brevi su due o tre telefoni consenzienti e usarne un quarto per la delega. Verificare ingresso volontario con SAS, creatore assente dal collegamento, separazione e rientro di un membro noto, schermo spento, differenza tra posizione fresca e storico, ritiro effettuato in isolamento e poi consegnato esplicitamente, e Stop.
2. Confrontare +41 BLE e P9 sugli stessi telefoni, a parità di GPS, ruoli e condizioni. Dopo le prove brevi, ripetere a schermo spento per 4–8 ore. Registrare rientri riusciti, tempo di primo rientro, scansioni e rotazioni, traffico, wakelock e consumo. Controllare anche la finestra estesa di 12 minuti a coppia inattiva o 20 con traffico quando ricompare ripetutamente lo stesso membro.
3. Il ritiro consegnato certifica il commit di un membro raggiunto. Per propagarsi agli altri servono altri incontri. Lo storico resta cifrato e filtrato dal consenso. Il collaudo riguarda l’uso in montagna, mentre l’app non è uno strumento di soccorso certificato. [Contratto P9](../../experiments/wifi_direct_offline_lab/README.md#ledger-p9-per-il-collaudo-privato)

### Revisione +43 · checkpoint separati

Si riusano custodia, workflow e profilo di Gemini. La promozione Git è sempre separata da firma e upgrade per non invalidare una prova Android per indisponibilità di Sites. Il suo successo vale solo come SOURCE_PREPARED. Per dichiarare DELIVERED occorrono deploy privato, controllo di accesso e ricevuta HTTP indipendente su entrambe le versioni.

- Tenere `deliver_sites: false`. Dopo un upgrade fallito, `upgrade-only` richiede gli step di firma e custodia riusciti nello stesso tentativo indicato in ricevuta. Solo un run di validazione verde con prove Android e custodia ammette `--operation deliver-sites`. L'approvazione environment resta necessaria per ogni run. Nessun trigger durante la preparazione.
- Se il trasferimento si interrompe, ripetere solo `deliver-sites` dal medesimo checkpoint con lease fresco. Se main privato ha ancora la baseline, ristagiare le parti e promuovere solo dopo readback. Se ha già la stessa ricevuta, ricontrollare entrambe le versioni senza commit. Divergenza o parti corrotte bloccano la procedura. Se manca solo deploy o verifica HTTP, riprendere da quella fase senza ripetere il push.
- Solo dopo il deploy privato approvato e la verifica dell'audience, passare via pipe sicura in memoria il token HTTP del sito a `python3 tools/convoy_site_readback.py signed-N-receipt.json` usando la ricevuta validata fidata. Conservare output HTTP_VERIFIED, SHA Git privato e ID deployment. Root, pagine, ricevute, script e ogni parte devono rifiutare l'accesso anonimo (401/403). Readback autenticato, conteggio, dimensioni e SHA-256 per entrambe le versioni sono obbligatori. Credenziale scaduta, redirect esterno o verifica incompleta lasciano HOLD.
- Bootstrap +42 fattibile dal readback autenticato già provato nel run 48950604006/2 e nel successivo controllo live. Ricostruire in area privata temporanea gli otto frammenti da beta42-48950604006-2, verificare 60.416.424 byte, digest e certificato fissati sopra, usare `seal-baseline` e custodire solo CMS e manifest nel commit dedicato su Arduino89/convoy-mesh. Il gate usa l'URL HTTPS canonico anche in un repository Git vuoto. Nessun nuovo upload manuale in chiaro.
- Il certificato di trasporto scade il 7 gennaio 2027. Prima di quella data, con mandato separato, inventariare checkpoint e scadenze, conservare protetta la vecchia capacità di decifrazione, verificare i digest, risigillare sotto il nuovo destinatario e provare il recupero confrontando payload, firma e provenienza prima di dismettere il precedente. Conservare la correlazione delle ricevute e le copie cifrate entro retention. I 90 giorni da soli non garantiscono recuperabilità.
