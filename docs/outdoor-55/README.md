# Outdoor +55 — scheda di rilascio del pilota

**PASS_SCOPED GPS preview · terza Candidate PASS · firma e upgrade PASS** sul solo sorgente [`e4c0c1180edacc68e1e7bb5b409873008a500a7d`](https://github.com/Arduino89/convoy-mesh/commit/e4c0c1180edacc68e1e7bb5b409873008a500a7d). Il ramo di controllo resta +46. La [richiesta preparata](candidate-request.prepared.json) è attiva nella [Candidate EU 52857040052/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52857040052). Il secondo tentativo 52846406386/1 resta fallito. La +55 è disponibile privatamente. [Stato](../../CONTINUITY.md#status) · [Procedura pilota](../delivery/wifi42-private.md#pilota-55--flusso-unico-dal-sorgente-alla-consegna-privata).

## Mandato e risultato atteso

Cama ha chiesto il 30 dicembre 2026 di definire un flusso ripetibile, provarlo sulla nuova APK e valutarne soltanto dopo l'adozione stabile. Il [GO per il percorso completo +55](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8232854730) copre già compilazione, firma permanente, upgrade +54→+55 e consegna sul Site privato esistente, subordinati ai gate. Si riusa il [mandato unico di correzione e review](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8229173011), senza nuovi incarichi per ogni scambio pertinente.

Il pilota termina con la stessa APK candidata, firmata una sola volta nel percorso riuscito, verificata in aggiornamento e riletta dal download privato. Fino a quel momento non certifica un flusso completo e non diventa una nuova regola del progetto.

## 1. Sorgente del secondo tentativo prima della correzione GPS

| Elemento | Identità verificata |
|---|---|
| Repository / PR / ramo di controllo | `Arduino89/convoy-mesh` · [PR #10](https://github.com/Arduino89/convoy-mesh/pull/10), draft · `experiment/wifi-direct-offline-lab-20261121` |
| Sorgente storico del secondo tentativo | [`7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa`](https://github.com/Arduino89/convoy-mesh/commit/7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa) |
| Albero repository / app inclusi test | `f3df1cb7a18129a1182ebc7a7328aa0ab8fbc2c9` / `6b9cd5a5c96e64719b1081484f7f7578126db375` |
| Versione / package | `0.7.7-outdoor+55` / `com.example.convoy_mesh.outdoor` |
| Profilo / modalità cloud | `private-p9-eu-330212` / `p9-eu-330212` |
| Base reale già distribuita | +54, sorgente `0211d69415c87ea210d38f5401e336541ff8e6f4` |
| Integrazione B6/R1/R2/P1 revisionata | Albero `4a2e42e9c89414073e5344fa1a5a32084789aabd`, materializzato nel commit `cb4b5eb78a805d22359b3f3132c7a91826db7bf3` |
| Incremento versione | `10d36cbd6c4c1c69fb075f6f48cc5c43f9d93f75`, solo `pubspec.yaml` +54→+55 rispetto al sorgente integrato |
| Delta Stop | Da `10d36cbd…` a `7a3e1f78…`: solo `test/wifi_direct_android_sequence_test.dart`, +31/−9; nessun file produttivo cambiato |
| Rapporto Codex / commit documentale | [Consegna](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8234429914) / `d32abb9ea2b402366398312b4b319edbda0d8fed` |
| Controllo GitHub osservato all'avvio del pilota | HEAD `5573297ff33297178ee262749dc9a75dc1cdc151`; non è lo SHA da compilare |

Il sorgente completo e i suoi file sono recuperabili da GitHub per lo SHA indicato. Codex ne ha attestato anche il recupero Git nel proprio ambiente; Jarvis ha letto commit, alberi e diff via API. Non occorre applicare nuovamente le sei patch. Non è stato creato un nuovo ramo o tag di rilascio; nessun ramo con HEAD esattamente `7a3e1f78…` è emerso dalla verifica dedicata. Prima della Candidate il checkout esatto deve riuscire e passare il controllo del workflow.

Il ramo di controllo contiene ancora un'app documentale **+46**: il workflow usa `source_sha` dalla request e compila `candidate-source`. README, rapporto e HEAD del ramo non sostituiscono questo riferimento. Le sole modifiche documentali al pilota non cambiano il sorgente applicativo.

## 2. Prove disponibili e review

| Prova | Risultato e limite |
|---|---|
| Review indipendente integrazione B6/R1/R2/P1 | [CM_Work1, PASS_SCOPED](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8231973796). Prove Python/SQLite e revisione statica dell'app; limiti dichiarati conservati. |
| Riproduzione e correzione del test Stop | Codex ha riprodotto il rosso precedente e ottenuto 6/6 nel file; sei controprove di mutazione rifiutate. [Rapporto e comandi](stop/README.md), [ricevuta](stop/bench.txt). |
| Suite Flutter completa sul sorgente corretto | **587/587**, produttore, Flutter 3.47.4 / Dart 3.13.3. La suite non è stata rieseguita da Jarvis. |
| Analyzer del produttore | Exit 0 con il comando previsto dalla Candidate; 5 warning e 16 info in altri file. Il successivo exit 1 del logout della shell è separato dall'esito del comando e documentato nel rapporto. |
| Banco nativo del produttore | **12/12** Kotlin/JVM, adapter compilato con SDK 36 e API/manager/timer Android simulati; non prova telefoni o test Gradle della futura Candidate. |
| Integrità del pacchetto di prova | Jarvis ha verificato il delta GitHub e le impronte di rapporto, patch, controlli, probe e runner contro `bench.txt`; nessuna nuova attestazione runtime. |
| Review del solo nuovo delta Stop | [PASS_SCOPED CM_Work1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8235563392) su `7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa`. Verificati log, diff, asserzioni e tracce. Le prove Flutter e Kotlin restano del produttore. |

Il test verifica sul testo Kotlin l’ordine delle chiamate, il listener condizionale e il requisito di conferma dell’assenza del gruppo. La review ha riusato il verdetto precedente sul codice produttivo invariato.

### Delta GPS preview del produttore · review separata

[`e4c0c1180edacc68e1e7bb5b409873008a500a7d`](https://github.com/Arduino89/convoy-mesh/commit/e4c0c1180edacc68e1e7bb5b409873008a500a7d) deriva da `7a3e1f78…`. Cambia solo `tools/android_smoke.sh` (+48/−0). Albero `3400cfe827c377e3d456cfe9784581857e4a5f6d`, app identica `6b9cd5a5c96e64719b1081484f7f7578126db375`. [Rapporto](gps/README.md) · [Patch](gps/preview.patch) · [Esiti](gps/bench.txt) · [Replay](gps/replay.sh).

Il controesempio host della richiesta tardiva passa sincronizzando i quattro invii con la richiesta di preview registrata. `fix.fresh` e promozione restano invariati. [Il controllo isolato API 35](https://github.com/Arduino89/convoy-mesh/actions/runs/52850625930/job/163607069111) ha superato il prefisso **sul genitore**. La causa esatta della Candidate fallita resta indeterminata.

[Preparazione separata del banco e dell'input inattivo](https://github.com/Arduino89/convoy-mesh/commit/9ab5b86e82ebdd2c5dc194b5cbe4955e8be670d8) per `e4c0c118…`, SHA-256 dell'input `786cd5b311d3b63fcaf8e19c6cf99fae06049762cb7749817084d99d397c3617`. Il deposito della patch non modifica né attiva alcuna request. La sezione seguente documenta la richiesta storica del secondo tentativo.

### Verifica indipendente CM_Work1 · PASS_SCOPED GPS preview

[API35 52853652880/1 · job 163617311711](https://github.com/Arduino89/convoy-mesh/actions/runs/52853652880/job/163617311711) · SUCCESS. Controllo `cceabc0de95808d0758ecbdf9de5aa19ad0e7435`. Preflight sulla request preparata e checkout del figlio, app invariata. Un solo APK temporaneo `private-p9-cloud-off`, uscita di rete bloccata, tre emulatori puliti e separati. Percorso fino all’asserzione preview inclusi LAB, Home/resume, Vicini, Test log e Mappa. Posizione e permesso preciso attivi, quattro comandi accettati per prova.

| Script e condizione | Richieste | Fix | Freschi / pronti | Esito del prefisso |
|---|---:|---:|---:|---|
| Figlio ordinario | 1 | 4 | 2 / 2 | PASS |
| Genitore con tap ritardato di 7 s | 1 | 2 | 0 / 0 | FAIL atteso sulla stessa asserzione |
| Figlio con identico ritardo | 1 | 4 | 2 / 2 | PASS |

Il ritardo è introdotto dal banco sulla consegna del tap. Dimostra la gara fra invii e richiesta. Il JSONL storico manca e impedisce l’attribuzione retrospettiva. [Prima verifica del figlio](https://github.com/Arduino89/convoy-mesh/actions/runs/52852300899/job/163612720676) fallita prima dei due riscontri LAB, zero invii. Nel banco successivo controllati avvio e disponibilità del gestore permessi, con esiti distinti. Nessun log grezzo o APK archiviato. Il profilo EU e il seguito dello smoke restano al prossimo gate.

[Prove Codex](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8236559232) riusate. Work ha verificato applicazione e inversione byte per byte, 7+11 esiti del replay shell con fixture sintetiche e altri 14 casi controllati, di cui 13 negativi. I test Flutter restano del produttore.

## 3. Ingresso Candidate del secondo tentativo

La [request preparata per il secondo tentativo](https://github.com/Arduino89/convoy-mesh/blob/b82b593b3b3900f003a167f4cca64cd71ab12aea/docs/outdoor-55/candidate-request.prepared.json) conteneva il sorgente `7a3e1f78…` e riusava profilo, destinatario e cache già previsti. SHA-256 dei suoi byte:

`0498c906dfced7b9995eb7be6bba48059dd04921bf509252eb5dcee87d447f23`

Il preflight canonico locale è riuscito. Questo controllo non attesta la disponibilità delle cache remote, il checkout del runner o una build. Il certificato pubblico di trasporto è valido al controllo e scade il **7 gennaio 2027, ore 16:05:25 CET**; il gate esige almeno 24 ore residue. Le dipendenze devono superare anche il preflight remoto della Candidate.

La request **attiva** in `.github/convoy-beta-candidate-request.json` ha ricevuto allora il file preparato, byte per byte, source `7a3e1f78…` e blob `54004fb43d24c982a2d552601d425b664add60b8`. Il [commit di controllo `b82b593b`](https://github.com/Arduino89/convoy-mesh/commit/b82b593b3b3900f003a167f4cca64cd71ab12aea) cambia soltanto `source_sha` e ha avviato [Candidate `52846406386/1`](https://github.com/Arduino89/convoy-mesh/actions/runs/52846406386). Esito definitivo: job Invite API35 [163592743868](https://github.com/Arduino89/convoy-mesh/actions/runs/52846406386) SUCCESS; job Release [163592743498](https://github.com/Arduino89/convoy-mesh/actions/runs/52846406386/job/163592743498) FAILURE dopo suite Flutter, analisi, build universale e Kotlin superati. Lo smoke Android ha fallito per assenza di fix GPS provider fresco nel preview, **non** per perdita ADB confermata; classificatore di recovery FAIL chiuso, nessun recupero automatico, sigillo e upload saltati. **Zero artefatti Candidate +55** e nessuna ricevuta. [Diagnosi e mandato circoscritto](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8235933718). Il vecchio run resta FAILURE.

Non viene predisposta una richiesta di firma con hash inventati: `print-approval` e `prepare-delivery` useranno la ricevuta Candidate effettivamente prodotta. Il commento personale richiesto dal gate si riusa nelle fasi successive quando source, versione, profilo e payload coincidono.

## 4. Baseline +54 già pronta

| Elemento | Valore |
|---|---|
| Run / tentativo / artifact validato | [`52461198139/1`](https://github.com/Arduino89/convoy-mesh/actions/runs/52461198139) / `18121011113`, `convoy-beta54-validated-encrypted` |
| Custodia | Artifact disponibile, scadenza dichiarata `2027-03-29T06:03:19Z`; `base_source: artifact`, `base_version_code: 54` |
| APK firmata | 60.907.944 byte, SHA-256 `bf29f8b5077e9a7be2e7e70ded3ce78b1283d6825b72bbb7d380496f0d5bf020` |
| Certificato permanente | `dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965` |
| Busta cifrata | SHA-256 `cfc8011ef5ba49df6381e061681c28a90fa344a9d4244f38c983d31acc3000e6`, verificato sul contenuto scaricato contro `signed-54-receipt.json` |

Si riusa questa baseline per l'upgrade senza recuperarla dal Site e senza disinstallare l'app. Disponibilità e identità si ricontrollano all'uso. La retention dell'artifact non estende la validità del certificato di trasporto.

## 5. Tentativo precedente e avanzamento del pilota

Il [run `52829872032/1`](https://github.com/Arduino89/convoy-mesh/actions/runs/52829872032), controllo `2dac9a3cf5b3d4ca85f3d6f40b0068c0f9842bf0` e sorgente `10d36cbd…`, rimane **FAILURE**: job Release `163536572869`, 586/587 test, fermato prima della build; job Invite API35 `163536573380` riuscito. **Zero artifact, zero APK Release, zero firme permanenti.** Il solo job Invite non certifica la Candidate. Il gesto owner già richiesto per questo tentativo resta uno scostamento del pilota: la preparazione con suite completa deve precedere il prossimo gesto Candidate.

| Fase sulla sorgente corretta | Stato |
|---|---|
| Sorgente completo, prove del produttore, request e baseline ordinati | Preparati; riferimenti verificati |
| Review indipendente del delta | [PASS_SCOPED CM_Work1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8235563392) |
| Review GPS `e4c0c118…` | PASS_SCOPED · [API35 52853652880/1 · job 163617311711](https://github.com/Arduino89/convoy-mesh/actions/runs/52853652880/job/163617311711) |
| Seconda Candidate | [Run 52846406386/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52846406386) FAILURE: Release smoke GPS preview senza fix fresco; Invite SUCCESS, nessun artifact né ricevuta |
| Terza Candidate | [Candidate EU 52857040052/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52857040052) PASS · ricevuta verificata |
| Firma e upgrade +54→+55 API35 | [Firma e upgrade 52907348547/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52907348547) · PASS |
| Promozione privata, deploy e HTTP della +55 | PASS |
| Esito completo del pilota | Consegna verificata, adozione da valutare |

I [controlli preliminari del pilota](preparation-checks.json) includono il preflight locale riuscito sulla request preparata e il rifiuto del vecchio run fallito con il predicato già presente in `gate-delivery`. Quest'ultimo ha restituito `false`, exit 1, usando i dati reali del run; non è l'esecuzione dell'intero gate. Il controllo negativo con un checkout reale +46 non è stato eseguito: il confronto HEAD/versione è presente nel workflow e resta da osservare sul checkout della nuova Candidate. Ogni esito riguarda soltanto la verifica dichiarata; non sostituisce un job o una ricevuta reale.

Alla ripresa, compilare queste righe con riferimenti effettivi: Candidate run/attempt/job/artifact e hash; ID commento personale; run firma/upgrade e APK firmata con dimensioni/certificato; run di promozione, commit privato, deployment, audience e readback +55/+54. Riportare conteggio reale di tentativi, build, firme e gesti personali. Non copiare token, lease in chiaro o log privati.

## 6. Perimetro e prossimo passo

### Terzo tentativo · PASS

[Candidate EU 52857040052/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52857040052) · controllo [`e53430353114acfa94d2018d3bb18e5c69971620`](https://github.com/Arduino89/convoy-mesh/commit/e53430353114acfa94d2018d3bb18e5c69971620) · sorgente `e4c0c1180edacc68e1e7bb5b409873008a500a7d`. [Release](https://github.com/Arduino89/convoy-mesh/actions/runs/52857040052/job/163628848238) e [Invite](https://github.com/Arduino89/convoy-mesh/actions/runs/52857040052/job/163628848892) SUCCESS al primo tentativo, nessun recupero. Suite Flutter, analyzer, build, Kotlin e smoke API35 riusciti. Una richiesta prima degli invii, quattro fix, due freschi e pronti. Promozione a Uscita senza traccia anticipata, ritorno a Mappa e Stop P9 superati.

| Riscontro | Valore |
|---|---|
| Artifact cifrato | `18284399614` · `convoy-beta55-candidate-encrypted` · 61.215.434 byte |
| SHA-256 ZIP verificato | `6fc40b4bdf681c22d9c5f390ffdcd15461bb504ca16bb0ee5e2d76b1083c984d` |
| SHA-256 CMS verificato | `62f034504f6f15d398dbdbc5d2a2d6c8fa39a012cc382aafa0b19f325e39c901` |
| APK Release da ricevuta | 61.213.549 byte · `326352e584f01a7546f9657683c30778edbc3590a878fe6772d6beccf2f52e45` |
| Payload da ricevuta | `ddc879f29759aa47bec7cfb9e3c573b68282748d0a33b8447a84983dc73331a4` |
| Identità | `com.example.convoy_mesh.outdoor` · `0.7.7-outdoor+55` · `private-p9-eu-330212` |

Ricevuta `candidate_tested` verificata contro la request. Cifrato verificato senza decrittazione locale. APK non firmata dal titolare, upgrade non verificato, distribuzione vietata.

### Firma e upgrade · 31 dicembre 2026

[Approvazione personale Arduino89](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8245059450) verificata con `print-approval`. Archivio Candidate e baseline +54 scaricati e ricontrollati contro i digest GitHub e le rispettive ricevute CMS. Certificato di trasporto valido oltre 24 ore. Accesso Site verificato per il solo proprietario.

[Firma e upgrade 52907348547/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52907348547) · [request](https://github.com/Arduino89/convoy-mesh/commit/526e76f9ad601be0d297c4df0bcdab95ad9e83de) `sign-and-upgrade` sullo stesso payload, con baseline +54 validata `18121011113` del run `52461198139/1`. All’avvio GitHub richiede la revisione personale dell’ambiente `convoy-beta-signing`. Nessuna consegna in questo run.

**PASS** · [Job 163796221662](https://github.com/Arduino89/convoy-mesh/actions/runs/52907348547/job/163796221662) al primo tentativo. Firma permanente una volta. Aggiornamento in-place API35, avvio, permessi, preferenze e diagnostica sintetica conservati. Downgrade respinto. Uscita condivisa solo su scelta esplicita e Stop verificato. Egress bloccato.

| Prova | Valore |
|---|---|
| Custodia prima dell’upgrade / validata | `18307511701` / `18307441694` |
| APK firmata +55 | 61.252.008 byte · `9f7f2f347aad686594ea12f372fe797b423df0f773b4f2894259efc928f944e8` |
| Certificato | `dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965` |
| CMS validato | `6e18e84f86c0a1c10585829400f708dd901764faa150da6637bb7e425596b4d5` |

Verificati digest dei due ZIP e dei cifrati, ricevuta `validated_distributable`, payload identico alla Candidate e riferimento alla +54. [Consegna privata 52910737941/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52910737941) avviata dal [trigger](https://github.com/Arduino89/convoy-mesh/commit/da51d461bfbdaa24a5a0fdb73ba24eb7fc7b2d65) per la sola promozione. Accesso Site riservato al proprietario.

## Outdoor +55 · consegna privata verificata · 31 dicembre 2026

[Convoy Outdoor](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/) · Sites v33 · `appgdep_6b35f3a0484c819185b606a56f3bbbf0` SUCCEEDED · accesso al solo proprietario. [Consegna 52910737941/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52910737941) PASS, sorgente privata `56a050c635677614a1795e8333e54abfcbcd1ab3` uguale a SOURCE_PREPARED.

Sorgente app `e4c0c1180edacc68e1e7bb5b409873008a500a7d`, `com.example.convoy_mesh.outdoor` 0.7.7-outdoor+55, Candidate 52857040052/1, firma e upgrade API35 52907348547/1, artifact validato 18307441694. 61.252.008 byte, SHA-256 `9f7f2f347aad686594ea12f372fe797b423df0f773b4f2894259efc928f944e8`. Firma permanente unica. Nessuna ricompilazione per la consegna.

L’archivio completo superava il limite di caricamento. Due tentativi remoti hanno dato errore Cloudflare 500. Il pacchetto pubblicato contiene solo +55, +54 e +53 dallo stesso commit. Storico Git intatto. HTTP autenticato su tre versioni, 33 file identici (24 parti APK, ricevute, script e worker). Le tre pagine canoniche contengono integralmente l’HTML originale con 1.114 byte aggiuntivi ciascuna. Le richieste anonime hanno restituito 401. Verificata la ricomposizione e corrispondenza dei digest delle tre APK.

Pilota completato fino alla consegna. Per le prossime versioni conviene limitare il pacchetto alle tre beta servite e conservare lo storico in Git. Adozione stabile da valutare. Prossimo gate su tre telefoni con aggiornamento in posto, riaggancio, uscita di un partecipante, freschezza GPS e verifica delle ricevute PostHog EU per ciascun telefono. B6 OPEN / RF_UNVERIFIED.

**B6 OPEN / RF_UNVERIFIED.** La consegna software non certifica radio, GPS o ingestione/rilettura delle nuove ricevute P1 sui telefoni. Restano separati consenso, raccolta locale, invio, ACK e dati realmente presenti su PostHog. Il test fisico userà il [protocollo già definito](../outdoor-54/b6/dns-close/field.md) e il [lettore EU](../outdoor-54/b6/dns-close/readback.md); nessun test duplicato introdotto dal pilota.

### Contesto e riuso

Consultati i riferimenti centrali Enterprise su `main` al commit `c474402c0cde18133ed4d1226e7186fbf2371748`: AGENTS, indice delle fonti, principi, operating model, continuità, Pattern Registry, Quick Index/nota sulle prove CI e note pertinenti su identità, scritture GitHub e recupero dei checkpoint. Consultazione diretta dei canonici, non esecuzione del resolver Enterprise. La routing memory resta consultiva.

Primo livello sufficiente del Principio 11: **riuso della capacità esistente**. Si compongono contratto Lean Delivery, CLI, workflow, request e prove già disponibili; si aggiungono soltanto questa scheda per versione e l'input preparato, senza nuovo registro globale, servizio, script o meccanismo di approvazione. La conclusione richiesta comprende una release reale: esige le prove eseguibili fino ai byte distribuiti (EP-004/EP-009). Si applicano identità delle fonti, caso sentinella della +46 e del run fallito, recupero limitato e autorità esatta (EP-001/003/005/007/010). Il caso rimane locale e in prova; nessuna promozione automatica a norma Enterprise.
