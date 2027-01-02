# Convoy Outdoor +56 · beta privata

**+56 firmata, aggiornata dalla +55 su API 35 e scaricabile dal sito privato.** [Mandato e GO di Cama](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8302634724) · [Percorso Lean](../delivery/wifi42-private.md) · [Continuità](../../CONTINUITY.md#status).

**Limite noto R2.** Quando manca l'ultimo punto disponibile, lo sfondo online precedente può comparire brevemente. La presenza dello sfondo non indica che la posizione sia aggiornata. Beta privata non certificata per soccorso. [CM_Work1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8302510713) ha giudicato il rischio accettabile per questa beta. Resta [RED tecnico](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8294304525) durante `getNextFrame()`, distinto dall'istanziazione del codec provata più avanti. I 17/33 ms del banco non fissano una durata massima sui telefoni. Riaprire se l'effetto persiste, si ripresenta con un nuovo punto o dopo OFF/Stop, confonde posizioni o tracce o lascia richieste attive. Registrare build, dispositivo e sequenza senza coordinate. B6 OPEN · RF_UNVERIFIED · P1_FIELD_NOT_CERTIFIED.

## Consegna privata · 2 gennaio 2027

[Scarica Outdoor +56](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/) · [Riferimento +55](https://convoy-outdoor-beta-23.arduino89.chatgpt.site/beta55/index.html) · [Ricevuta originale validata](signed-56-receipt.json) · [Prove di firma e upgrade](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8303161512).

**Convoy-Outdoor-Beta-56.apk** · `com.example.convoy_mesh.outdoor` · `0.7.7-outdoor+56` · 59.187.624 byte · SHA-256 `55649f918adb04954d78c6019341cc322df8cc4f4c93db28faaedf8a8b24b93a`. Aggiornare in posto dalla +55. Conservare i dati sul telefono. Il downgrade è stato respinto sul banco.

| Passaggio | Risultato verificato |
| --- | --- |
| [Firma e upgrade 53274108047/1](https://github.com/Arduino89/convoy-mesh/actions/runs/53274108047/job/164981380152) | [Request +56](https://github.com/Arduino89/convoy-mesh/commit/2cab628b1fe2343890c23b86c201a4b831ec66ad) con SHA-256 `e89d175a04db2ec8ad1f83e3a0915a500ace5db27fbf88a8aafa704fdc3022ea`. Stesso payload della Candidate e stesso certificato permanente della +55. Upgrade in posto +55→+56 su emulatore Android 35 al primo tentativo, blocco downgrade ed egress verificati. |
| Custodia | `signed_unvalidated` [18454989472](https://github.com/Arduino89/convoy-mesh/actions/runs/53274108047/artifacts/18454989472), `validated_distributable` [18456457232](https://github.com/Arduino89/convoy-mesh/actions/runs/53274108047/artifacts/18456457232) e provenienza [18456258011](https://github.com/Arduino89/convoy-mesh/actions/runs/53274108047/artifacts/18456258011). Due ZIP cifrati e ricevute verificati. SHA-256 del JSON validato `bcedde694f63a8140990ea8feb2c050d59203e8e7b27166d80456bb9fa83f435`. |
| [Promozione 53274786685/1](https://github.com/Arduino89/convoy-mesh/actions/runs/53274786685/job/164983580135) | [Request separata](https://github.com/Arduino89/convoy-mesh/commit/7300722ba5a531b1be4f4d52a400cf83d516b5df) con SHA-256 `8da48fd94870cc91b9e3a668b249bb45775ee331ae7cf51fd86cdc135794aaee`. Permesso temporaneo cifrato per questa esecuzione e tentativo, con oltre 150 secondi residui al controllo. `SOURCE_PREPARED` uguale alla HEAD Git privata `38cddf84c973af031bce4d6f489c66219ba73f05`. Nessuna seconda firma o ricompilazione. |
| Sites v34 | `appgdep_6b38bbccb3e88191b813b2286731bfc4` riuscito alle 08:57 UTC, sorgente privata confermata. Accesso invariato, solo proprietario, revisione 1. Come per v33, servite tre beta consecutive (+56, +55, +54), intero storico conservato in Git. Archivio di 37 file, 181.401.600 byte. Riprodotto `sha256:bc3ca609e579e97c204cca673529e388d0dd481eb5a58daaafd7d20f67760522` con USTAR in ordine lessicografico sugli stessi file, modo 0644 e mtime 0. |

**HTTP_VERIFIED alle 08:59 UTC.** [Lettore del progetto](../../tools/convoy_site_readback.py) sul sito attivo, con la ricevuta validata +56 e quella +55. Le 38 letture anonime hanno restituito 401, le corrispondenti 38 autenticate hanno restituito 200. I 36 file serviti coincidono con l'archivio verificato. Controllati anche la radice e il worker `?v=56`. Ulteriore controllo dei tre `download.js?v=…` indicati nelle pagine, byte identici e accesso anonimo negato. Per ciascuna APK sono stati ricomposti otto frammenti HTTP. Dimensioni e SHA-256 coincidono con le ricevute per +56, +55 e +54. Verificati anche gli otto hash individuali del worker +56.

**Controprova host.** Eseguiti `apk-download-worker.js` e `download.js` +56 in Node 24.22.3 con eventi, DOM e fetch simulati sui file verificati. Stream e Blob hanno prodotto il nome, la lunghezza e lo SHA-256 attesi. Alterando in memoria un byte di `part-04`, il worker ha interrotto lo stream e il pulsante alternativo ha bloccato il salvataggio. Nessuna prova del browser o dell'installazione su telefono fisico.

**Bilancio Lean.** Tre esecuzioni GitHub, tutte al tentativo 1, una compilazione Release, una firma permanente, un aggiornamento su emulatore e un deploy privato. Quattro interventi tecnici del proprietario, di cui tre approvazioni di ambiente e un [commento personale](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8303009877). Requisito di almeno 24 ore residue sul certificato di trasporto rispettato. Prima di un futuro uso ricontrollare la scadenza del 7 gennaio 2027 alle 15:05:25 UTC. Nessuna modifica dell'app o dei workflow per questa consegna.

**Prossimo gate.** Collaudo su telefoni reali con aggiornamento in posto, riaggancio del gruppo, attendibilità GPS, mappa e bussola. Tenere distinto il limite R2 dal comportamento delle posizioni. Le prove API 35 non certificano la radio, il GPS o i dispositivi dei tester.

## Candidate +56 · una build Release

[Preparazione](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8302798175) · [Ricevuta sulla PR](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8303004619) · [JSON originale del runner](candidate-56-receipt.json).

- Scheda pre-Candidate `cecc40958861caba6bf673665d7813c7b58aa4ea`. La [request attivata](https://github.com/Arduino89/convoy-mesh/blob/5a2ebc0a1e237ca6a95e11d326081587830beb5d/.github/convoy-beta-candidate-request.json) in `5a2ebc0a1e237ca6a95e11d326081587830beb5d` coincide con i byte preparati per +56.
- [Run 53272564970/1](https://github.com/Arduino89/convoy-mesh/actions/runs/53272564970) riuscita. Arduino89 ha approvato l'ambiente per la Candidate. [Invito MethodChannel](https://github.com/Arduino89/convoy-mesh/actions/runs/53272564970/job/164976455468) e [Release](https://github.com/Arduino89/convoy-mesh/actions/runs/53272564970/job/164976455746) API 35 superati al primo tentativo. Test Flutter, analyzer, build universale, Kotlin, smoke, verifica e sigillo superati. Nessun recupero ADB.
- [Artifact 18454794256](https://github.com/Arduino89/convoy-mesh/actions/runs/53272564970/artifacts/18454794256) fino al 1 febbraio 2027 08:43:12 UTC. ZIP scaricato e verificato, 59.150.046 byte, SHA-256 `630aa9a08cff667fd417185f3e3c672acb3db633295b190845ba8a62e8957f73`. CMS `48b9645d248a345a30eee8cdb5e7933dbc84556c1c582cd75961bd36effe96a8` e ricevuta `e2e1d17dfa11cddb4e2750ee447eb27b6f2ba485ec4f51aad2b9a5229205b014` verificati sull'archivio. Anche per +55 ZIP e CMS verificati. La ricevuta del sito coincide con la +55 validata e la lettura anonima è negata.
- La ricevuta dichiara APK CI di 59.148.161 byte, SHA-256 `be5c6082c46b95bd160ad93935dfb03c66668d84eb8fe390c86bfc7e91f709e2`, payload `88254a1efe4992daf21283939bdce613f9d9606d991dd8a0717c320de769133a`. Lo stato `candidate_tested` precede la firma permanente, l'upgrade e la distribuzione. [Commento personale Arduino89](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8303009877) pubblicato il 2 gennaio alle 08:44 UTC e verificato. L'autore, la PR, l'assenza di un'app intermediaria e la riga di `print-approval` corrispondono. La firma ha riutilizzato 53272564970/1 senza ricompilare.

## Sorgente e verifiche pre-Candidate

- [Sorgente eseguibile `f864b6ed8df42d16bf477b9372adb303dbff9f9e`](https://github.com/Arduino89/convoy-mesh/commit/f864b6ed8df42d16bf477b9372adb303dbff9f9e), recuperato da origin. Albero `4c2a715b03a11e8e30ee3561ca133e7a06cd0c97`, app `55e92dc1284460da5e6804c90e06b65f33ed864b`. Padre unico `965a058f609c9519c81311ba188a5915076ef333` valutato da Work. Solo `ConvoyMeshApp/pubspec.yaml`, +1/−1, `0.7.7-outdoor+55` → `0.7.7-outdoor+56`. Confronto byte per byte effettuato. Blob pubspec `81f13e3537d46794b0c94da92efdfcaa73c3c7f4` e lock `88ade33cd6fad2015149fd22e06eeca49128874a`. Package `com.example.convoy_mesh.outdoor`, profilo `private-p9-eu-330212`.
- Controllo iniziale `462d4a8a6924897e909d1dcf409347d9a2acef94`, app +46 esclusa. Riuso dei workflow e dell'helper `tools/convoy_lean_delivery.sh`, blob `67b7871055dac817bca4f971321f45103f32e0cf`. Nessuna modifica applicativa, di pipeline o di accesso.
- Flutter 3.47.4 (`9584c6713b`), Dart 3.13.3, Linux host, dipendenze in cache. `flutter pub get --offline --enforce-lockfile` e `flutter test --no-pub --reporter compact` superati, **603/603**. `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` exit 0, 0 errori, 5 warning `unnecessary_non_null_assertion` in `gps_pedestrian_filter.dart` e 15 info. Checkout pulito dopo i controlli.
- `verify.py` verifica la catena fino al genitore. Da radice eseguibile, `python3 -IB "$CONTROL/docs/outdoor-after-55/a/check_control.py" "$CONTROL"` verifica i flag di build e il selettore di upgrade +55/+56, 7/7 sia sul sorgente sia sul controllo. Sintassi Bash verificata. Android `9b57c3797112a29cebaeef743723b04f0618873f` identico a `be266cc3`. Riuso circoscritto dei [57 JVM e 12 Stop](bench.txt), senza attribuire una nuova esecuzione nativa al bump. Nessuna prova fisica.
- Preparazione separata con `bash tools/convoy_lean_delivery.sh prepare-candidate --version 56 --source f864b6ed8df42d16bf477b9372adb303dbff9f9e --profile private-p9-eu-330212 --out "$OUT/candidate56.json"`. SHA-256 `c11c39c84e8841f9f2da4f41e4ef8d033a05046b35872eff673deaa8bbdb0a08`. `CANDIDATE_SOURCE_DIR="$SOURCE" CONVOY_VERIFY_REMOTE_CACHES=true bash tools/convoy_lean_delivery.sh preflight-candidate "$OUT/candidate56.json"` exit 0. ID, chiavi, versioni, ref, unicità e dimensioni delle cache Gradle `11723945211` e wrapper `10891421612` confermati. Certificato DER `7f4441ae6dea4a2821c8b03d41ddcdad8bf19d7b543352155048fab39bb95921`, scadenza 7 gennaio 2027 15:05:25 UTC. Avviso sotto i 14 giorni. Ricontrollare almeno 86.400 secondi residui a ogni uso.
- [Baseline +55](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8246301088) `e4c0c1180edacc68e1e7bb5b409873008a500a7d`, [firma e upgrade 52907348547/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52907348547), artifact validato `18307441694` disponibile fino al 31 marzo 2027 05:16:50 UTC. APK 61.252.008 byte, SHA-256 `9f7f2f347aad686594ea12f372fe797b423df0f773b4f2894259efc928f944e8`, certificato `dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965`. Sites v33, solo proprietario. Conservare +55 e provare `adb install -r` senza cancellare dati. Nessuna garanzia di downgrade in posto.
- GitHub richiede Arduino89 per `convoy-beta-signing`. Occorrono entrambi i job Candidate, prova API 35 Release, artifact cifrato e ricevuta reale prima della riga personale generata da `print-approval`. Solo dopo si procede a firma e upgrade e poi alla consegna separata con verifica HTTP. Nessun riuso di request o approvazione +55.

## Storico del sorgente revisionato prima del cambio versione

**Consegna del secondo delta B2.** Sorgente completo [`965a058f609c9519c81311ba188a5915076ef333`](https://github.com/Arduino89/convoy-mesh/commit/965a058f609c9519c81311ba188a5915076ef333), con genitore unico `c50fb625abb7c25a83e3a329372c20ca170a6b0a`. [Mandato correttivo](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8293536814) · [Review precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8293500266) · [Piano](plan.md) · [Prove](bench.txt) · [Continuità](../../CONTINUITY.md#status).

Il sorgente parte dalla [Outdoor +55 consegnata](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8246301088). Conserva versione `0.7.7-outdoor+55`, package `com.example.convoy_mesh.outdoor` e lockfile. Non è stato prodotto un pacchetto da installare. La +55 privata rimane invariata. B6 OPEN · RF_UNVERIFIED.

## Sequenza verificata

Ogni riga è un commit completo con la precedente come unico genitore. Il recupero diretto dell'ultimo SHA da GitHub in un repository vuoto ha restituito l'intera sequenza. [Verifica dei genitori, alberi e perimetro](verify.py). Albero finale `94c6c46a3561fd4706a8d59f281161124e8cf1c3`, sottostruttura `ConvoyMeshApp` `64612380dee5221885839559dc075b64ead91068`.

| Fase | Commit eseguibile | Oggetto della verifica |
|---|---|---|
| Base | [`e4c0c1180edacc68e1e7bb5b409873008a500a7d`](https://github.com/Arduino89/convoy-mesh/commit/e4c0c1180edacc68e1e7bb5b409873008a500a7d) | +55 effettiva |
| A | [`2a36938527f50eb472b7f7cb2481da97bfd88546`](https://github.com/Arduino89/convoy-mesh/commit/2a36938527f50eb472b7f7cb2481da97bfd88546) | Rimozione del percorso LAB, riuso P9, banchi separati |
| A completa | [`d7aefab081e1ec225068091a4adad2163f82298f`](https://github.com/Arduino89/convoy-mesh/commit/d7aefab081e1ec225068091a4adad2163f82298f) | Recupero dei tre controlli TCP senza ulteriori cambi produttivi |
| B1 | [`bb5fb09d8230fcd8e393830900fc1a5f47334b7b`](https://github.com/Arduino89/convoy-mesh/commit/bb5fb09d8230fcd8e393830900fc1a5f47334b7b) | Tracce, autori e legenda |
| B2 | [`87ff722f3031da770e4f86069b722cc02e4a30a5`](https://github.com/Arduino89/convoy-mesh/commit/87ff722f3031da770e4f86069b722cc02e4a30a5) | Scelta cartografica e accesso alla rete |
| B3 | [`be266cc32d920e586efa0e5477b1a44b0530f6cd`](https://github.com/Arduino89/convoy-mesh/commit/be266cc32d920e586efa0e5477b1a44b0530f6cd) | Bussola, controlli con schermo ruotato, integrazione con B2 |
| B2 dopo HOLD | [`c50fb625abb7c25a83e3a329372c20ca170a6b0a`](https://github.com/Arduino89/convoy-mesh/commit/c50fb625abb7c25a83e3a329372c20ca170a6b0a) | Perdita del centro nella stessa uscita e attivazione con un solo interruttore |
| B2 secondo HOLD | [`965a058f609c9519c81311ba188a5915076ef333`](https://github.com/Arduino89/convoy-mesh/commit/965a058f609c9519c81311ba188a5915076ef333) | Scadenze, centro, gesti e decodifica tardiva |

Il ramo `experiment/wifi-direct-offline-lab-20261121` della PR #10 è il ramo di controllo. L'app lì è ancora la +46 con albero `cd65d6d34287ab3bac2c300baaff99018f91db5e`. Il mandato indicava `ee6e6da`. Prima di A il ramo era avanzato a `8115d7b2989334d86af936d02c7690df515dd05a` con le precisazioni dell'owner. Il checkpoint A sul ramo è `d41bff8a35f2d8b8c75d21be6e83435e50d995ec`. B aggiunge al controllo la documentazione delle prove e aggiorna CONTINUITY. Nessuna riscrittura di storia, nuova PR, modifica YAML o richiesta a GitHub Actions.

Alla [consegna precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8287762222) è seguito il checkpoint di controllo `ab946897237466d45fc74262a0c41728bebf50fa`. La correzione riguarda solo la mappa. Le verifiche di A, B1 e B3 restano circoscritte alle parti invariate.

## Secondo HOLD B2 · scadenza senza notifica e immagini tardive

[Consegna precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8290440241) · [Controprove CM_Work1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8293500266) · [Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8293536814). La HEAD documentale è passata da `e5929b34` a `0ee303913b017602b54c35ab1a068257f82a7f6e` con il checkpoint del secondo HOLD. Le prove usano solo il sorgente eseguibile. [Banco e log essenziali](bench.txt) · [Comandi di riproduzione](#riproduzione-del-solo-delta-b2).

| Caso sintetico | `c50fb625` | `965a058f` |
|---|---|---|
| Mappa nascosta in AppShell, stesso gruppo, A di 28 s scade, arriva solo B, poi Mappa e ON | 8° E, 1 apertura, 8 tessere A, 0 B | **13° E, 1 apertura, 0 A, 12 B** |
| Stesso percorso con perdita esplicita e ON senza posizioni | 0 aperture, 0 tessere | 0 e 0. Dopo B solo tessere di B. Al rientro senza punti 0 e 0 aggiuntivi |
| Controller reale, A di 29 s, clock iniettato, vuoto senza notifica | centro a 8° | centro a 13°, stesso esito se un duplicato anticipa la scadenza di 1 ms |
| 8 decoder di A sospesi dopo la consegna dei byte, poi scadenza o sostituzione con B | 8 immagini A a opacità positiva, nessuna chiusura | **0 immagini A, 1 chiusura**. Con B 8 richieste sulla nuova sessione |
| ON iniziato con A, rilascio dopo la scadenza, anche con B già arrivato | ON | OFF, 0 aperture. Un nuovo tocco è possibile |

**Causa e correzione.** Il getter P9 calcola l'età sul tempo monotono locale. Il passaggio da 30.000 a 30.001 ms può avvenire senza messaggi. Se al primo aggiornamento successivo esiste già B, l'uscita e la lista corrente da sole non rivelano il vuoto. Ora la mappa conserva la scadenza dell'ultimo riferimento diretto, usa un solo timer per la scadenza più vicina e ricontrolla il riferimento precedente prima di sostituirlo. Funziona anche con scheda nascosta o timer in ritardo. Alla perdita revoca centro, spostamenti, gesto ON incompleto e sessione delle tessere. ON già scelto rimane in attesa. OFF resta efficace. Un altro punto valido, un marker storico o un tratto continuo preservano la navigazione. Nessuna modifica al calcolo GPS o alla storia.

**Delta del controller.** `watchMapDirect` legge il medesimo orologio P9. La soglia inclusiva è condivisa e invariata. Un duplicato di età maggiore può anticipare l'istante di scadenza già calcolato da P9. La prima correzione lasciava il centro a 8° anche con il solo passaggio da 28.999 a 29.000 ms. Ora quel caso notifica gli osservatori senza contare una nuova posizione. Il resto della logica P9, inclusi radio e ammissione, è invariato. La suite del controller è stata rieseguita.

**Decoder e cache.** Il banco trattiene `instantiateImageCodecWithSize` dopo il controllo dei byte, poi usa il decoder reale Flutter. A è un PNG 2×2, B usa il fallback trasparente 1×1. Il test conta i `RawImage` con opacità positiva sotto il `TileLayer` montato e verifica le chiusure per sessione. Ora il provider ricontrolla la sessione al ritorno del codec e libera quello scaduto. Il controllo vale anche quando il decoder precede il timer e non arriva B. Un 2×2 già mostrato in tempo può restare nella cache Flutter. La stessa chiave lo restituisce senza altre richieste, con **zero** immagini A nel nuovo livello. Nessuno svuotamento globale della cache. La prova non misura la cache HTTP Android.

**Esiti sul figlio.** 63/63 mappa, decodifica, bussola e tracce, 158/158 controller condiviso, 2/2 AppShell. Analisi dei sei file e del banco senza rilievi. Inclusi `open` e `state` pendenti, pan e rotazione con cambio autore, spostamento in coda, due scadenze successive, rinnovo tempestivo e gesti. Riuso delle prove storiche sulle sole parti invariate di A, B1, B3, BLE, diagnostica e schermata principale. Le suite complete precedenti restano attribuite ai rispettivi SHA. Nessun telefono, API 35, GPS o RF fisici, rete reale, OSM o PostHog. Il verdetto spetta a CM_Work1.

## Storico del primo HOLD B2 · da `be266cc3` a `c50fb625`

Il [rilievo di Work](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8289250385) si riproduce sul genitore `be266cc3`. La scheda Mappa resta montata mentre è nascosta. In assenza di GPS proprio, un solo punto diretto può centrare la camera e poi sparire. Il controller aveva già tolto il punto. `_focused` restava vero e `watchMapScope` continuava correttamente a riconoscere la stessa uscita. Al primo ON la camera memorizzata bastava a chiedere tessere per l'area scomparsa.

| Prova su Flutter host | Genitore | Correzione |
|---|---|---|
| Caso minimo in `map_privacy_test.dart` e percorso da `AppShell()`, primo ON senza marker, cerchi né linee | 1 apertura, 8 tessere | **0 aperture, 0 tessere** e attesa visibile |
| Provider attivo, perdita e rotazione | da 8 a 16 richieste | da 8 a 8, livello rimosso |
| Perdita e nuovo punto prima del prossimo fotogramma | camera ferma a 8° E | 13° E, nuova sessione, tutte le tessere nella nuova area |
| Decodifica della tessera di controllo, della risposta in ritardo e di un nuovo tentativo sul vecchio provider | larghezze 2, 2, 2 px | 2, 1, 1 px, con fallback trasparente per gli ultimi due casi |
| Nuovo punto a 13° E, pausa, rientro, secondo ON nell'uscita ancora attiva | prova interrotta al primo errore | 1 apertura, 12 tessere, 1 chiusura. Al rientro 0 aperture e 0 tessere aggiuntive |

Le misure sono chiamate al canale Android simulato. Il conteggio delle tessere valide dipende dalla finestra del banco. Il controllo positivo richiede richieste nella nuova area e accerta zoom e coordinate. Gli zeri sono vincolanti. [Log ridotto e diff per file](bench.txt).

- `MapPage` distingue centro assente, spostamento accodato e centro applicato. Alla perdita annulla anche lo spostamento in coda, azzera il precedente centraggio e usa la chiusura esistente per annullare timer, apertura e provider. Decide sui riferimenti effettivamente rappresentati prima di costruire il livello. In P9 intercetta anche un vuoto fra due notifiche nello stesso fotogramma e una scadenza prima del successivo aggiornamento, ai controlli di apertura, rete e consegna.
- La scelta ON vale per la visita. In assenza di punti compare **In attesa di una posizione**. La mappa riparte dopo lo spostamento sul nuovo riferimento. Con un marcatore o una linea ancora visibili restano validi pan e zoom. Una posizione non fresca resta indicata come tale. Due campioni propri separati da un buco non creano una linea. Regole GPS e proiezione delle tracce invariate.
- **Cartografia online** è spenta all'ingresso. Un solo tocco nei due stili, con `Offline · OSM via Internet` sul comando, senza finestra di conferma. L'attribuzione resta visibile con le tessere. Stop, nuova uscita, cambio scheda e perdita del primo piano revocano la scelta. Un tocco iniziato nella visita precedente non abilita la nuova. Un gesto di spegnimento in corso rimane efficace anche se sparisce l'ultimo punto. La prova della copertura con un'altra schermata ora usa la legenda, con gli stessi controlli di rilascio del sensore.

**Eseguito su `c50fb625`.** 49/49 test dei quattro file di mappa e interfaccia, 6/6 casi selezionati su controller, componenti, ingresso e storico, 1/1 percorso aggiuntivo [AppShell](b2/entry_test.dart). Analisi Dart senza rilievi nei sei file e nel banco aggiuntivo. Il render separato con il banco visivo esistente cambia solo la riga sotto l'interruttore nei due esempi, con legenda identica. Le tre immagini più sotto documentano il genitore.

**Riuso delimitato.** I 571/571 Flutter sono l'esito del genitore. Valgono come storico solo per superfici immutate. I 57/57 JVM e i 12/12 Stop riguardano il codice Android invariato. Le 10/10 immagini riguardano home e scelte di ingresso invariate. Nessuna nuova attestazione generale, AOT o di campo. Nessun dispositivo, API 35, cache HTTP reale, rete P2P/cellulare o servizio remoto sotto prova. La revoca non ritira dati eventualmente già trasmessi. B6 OPEN · RF_UNVERIFIED · P1 NOT_CERTIFIED. La +55 privata resta invariata.

## A · ritiro del laboratorio

[Inventario, scelte di riuso e prove della fase A](a/README.md). Il Test log poteva attivare un proprietario radio separato, con mappa e servizio propri. Mantenere attiva quella sessione impediva l'avvio ordinario. La creazione normale non apriva il LAB. Il coinvolgimento del LAB nella prova sul campo resta indimostrato.

Rimossi l'accesso, il controller sperimentale, il servizio dedicato, la discovery indipendente e il flag nel runtime. Il trasporto, il codice stanza, la barriera permesso/foreground e l'adattatore nativo servono ancora al gruppo. I nomi di compatibilità rimasti sono censiti in A. Le prove sintetiche restano disponibili fuori da `lib` e dal percorso Release. La schermata principale conserva le azioni Crea, Richiedi ingresso e Riprendi della stessa uscita Wi-Fi e l'alternativa BLE. Il Test log conserva diagnostica privata e controllo preliminare P1. I due helper di controllo modificati in A selezionano flag e prova UI secondo il sorgente e la versione. Restano in vigore i gate di firma e upgrade.

## B1 · significato delle tracce

[Osservazione di campo](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8283368223) e [audit precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8283522259) sono stati riusati senza interrogare PostHog. Le finestre P9 attestano attività del gruppo sui due telefoni. Non identificano la scheda effettivamente aperta né l'autore di ogni linea vista sul display.

- In +55 l'AppShell usa `MapPage` quando il LAB è inattivo. Con `privateMap` usa la proiezione P9. `isDotted: !own` tratteggiava tutti i tratti dell'altro partecipante anche a fix fresco. Spiega lo stile descritto da Cama New in quella vista. L'alternativa BLE distingue invece i punti `recovered`. La mappa separata del LAB disegnava linee continue.
- Su Franui il predicato P9 con autore proprio restituisce linea continua. Il materiale disponibile non consente di scegliere fra layer, interpretazione del colore, associazione dell'autore o discontinuità visive. **Causa individuale aperta**. I contatori `breaks` misurano la proiezione e non dimostrano un numero di perdite GNSS. Nessuna correzione a identità, radio, filtri GPS o protocollo su questa ipotesi.
- `SharedOutingBridge.view` espone adiacenza e identità. Non trasporta provenienza live/storica per arco. In entrambi gli stili, per Wi-Fi il colore identifica l'autore nella vista e la linea unisce solo punti adiacenti. Un'interruzione resta vuota. La legenda riporta Io e gli altri nomi. Il marker storico si distingue dal fix diretto con età. Il tratteggio resta per gli archi con punti recuperati via HISTORY BLE. Nessuno snap o riempimento di vuoti.

[Cinque rossi](b1/before.txt) sulle asserzioni di B1 applicate ad A. Risultato verde con entrambi gli autori, anche con lo stesso prefisso, entrambe le prospettive e gli stili, assenza/ritorno del contatto, confine da 256 punti. [Banco Kotlin](b1/projection.sh) con le repliche reali in memoria, bridge e codec su Android simulato. Ricezione arretrata, ripristino e nuovi punti verificati su entrambi i lati. ID mancante, tempo esattamente a 30 s, 30 s più 1 ms e nuovo segmento danno le [adiacenze attese](b1/result.txt).

| Tracce offline | Legenda | Orientamento simulato |
|---|---|---|
| [![Tracce](b3/tracks.png)](b3/tracks.png) | [![Legenda](b3/legend.png)](b3/legend.png) | [![Bussola](b3/compass.png)](b3/compass.png) |

Viste del genitore `be266cc3` generate dai widget effettivi con due tracciati sintetici, una lacuna intenzionale e una lettura magnetica simulata di 74°. L'etichetta segue il punto senza ruotare con la mappa. Il comando indica come tornare al Nord. [Script](b3/preview.sh) e [impronte dei render](b3/preview.sha256).

## B2 · accesso alle tessere e comportamento attuale

Una [prova uguale su B1 e B3](b2/choice.sh) ha verificato il controllo in una sessione privata. Prima era disabilitato nello stile classico e assente in Outdoor. Ora è attivo come comando e spento come stato in entrambi. Nel vecchio percorso fuori dalla sessione privata, persino con la scheda nascosta e senza posizione, [compariva un TileLayer](b2/before.txt). Il finto client Flutter ha respinto 35 richieste. Nessuna chiamata a OpenStreetMap dal banco.

- La mappa parte offline anche nel percorso BLE. L'attivazione volontaria vale per la visita corrente. La parte decorativa è locale. Il provider riceve l'indirizzo IP e le tessere richieste per l'area inquadrata. Il traffico può usare dati mobili. Il comando resta reversibile e il collegamento al copyright rimane sulla mappa attiva.
- `SharedOutingController.watchMapScope` distingue generazione, uscita e attività. Una finestra sovrapposta sospende lo sfondo, con una nuova verifica al ritorno. Nessun identificativo di gruppo viene passato alla rete. Il codice Android delle tessere è invariato.
- Solo rete validata. Le tessere usano il DNS e i socket della singola rete selezionata. Con Wi-Fi locale è ammessa la rete cellulare già disponibile e validata. Nessuna accensione dei dati mobili, associazione dell'intero processo o richiesta di una seconda rete. Senza default, in caso di captive portal o con VPN non validata si rinuncia allo sfondo. Il client verifica nuovamente il permesso prima di DNS, invio e consegna della risposta, annulla le chiamate quando si chiude e osserva le perdite di rete. Una richiesta già trasmessa non può essere ritirata. Con la scelta attiva, un centro applicato e la mappa visibile, la rete viene ricontrollata ogni 4 secondi.
- GET HTTPS a `tile.openstreetmap.org` su indici validi agli zoom 0–19. Attribuzione visibile e collegamento al copyright. User-Agent dedicato, cache HTTP 16 MiB, nessun redirect o download di aree, `panBuffer=0`. Il fallimento delle tessere lascia visibili le informazioni locali. I due esempi storici in `lib/map` non sono importati da main. Il template diretto è assente dal codice Flutter AOT controllato.

[Android host](b2/network.sh) usa il codice compilato, OkHttp e connettività simulata. Su 12 richieste solo le due ammesse raggiungono il DNS finto, una via mobile con Wi-Fi locale e una via Wi-Fi. Zero socket e zero risoluzioni reali. [Risultato](b2/result.txt). I widget ricevono tessere sintetiche o errori deterministici. Sono coperti anche attesa del primo punto, indirizzamento della camera, mancato consenso, cambio rete, stop, ritorno dalla scheda e indisponibilità del provider. Non è dimostrata la qualità dei dati mobili su un telefono con Wi-Fi Direct attivo.

## B3 · direzione del telefono

Il Nord segue la rotazione effettiva della mappa anche dopo un gesto manuale. **Segui orientamento** attiva solo sulla scheda visibile il vettore di rotazione Android con riferimento magnetico. In mancanza si prova il vettore geomagnetico. Il vettore per giochi non dà un riferimento al Nord. Le API native forniscono orientamento, qualità e tempo già correlati. Nessun nuovo pacchetto, permesso, flusso di posizione o evento cloud.

La stima proietta il bordo superiore dello schermo nei quattro orientamenti. Tiene conto di inclinazione, accuratezza Android, errore angolare quando presente e tempo monotono. Scarta vettori non validi, campioni ripetuti o più vecchi di un secondo, qualità sotto media, errore noto oltre 0,44 rad e inclinazione oltre 60° rispetto al piano con schermo verso l'alto. Richiede quattro letture coerenti con media circolare e filtra variazioni inferiori a 1°. Sono soglie di cautela, senza garanzia di precisione. Durante il seguito restano disponibili pan e zoom. Etichette dritte, nessun cambiamento ai fix.

**Nord in alto** disattiva il seguito. Il segnale assente, instabile o poco attendibile non conserva una direzione ingannevole. Messaggi specifici indicano calibrazione, postura, instabilità o sensore indisponibile. Tre secondi senza aggiornamenti fanno cessare l'ascolto. In pausa, su cambio scheda, copertura modale, cambio uscita o Stop il sensore viene sganciato. Per riattivarlo serve un nuovo tocco.

La direzione è magnetica e approssimata, indipendente dal percorso GPS. Nessuna correzione di declinazione. Distanza e direzione verso i partecipanti, opzionali, sono state omesse per evitare di suggerire precisione in assenza di due fix freschi comparabili. Restano indicatori di età e incertezza.

[Prova nativa del canale](b3/compass.sh) con codec Flutter, sensore e display simulati. Tre registrazioni e tre rimozioni. Verificati mancato sensore, rifiuto, revoca, riavvio e callback tardivo. [Esito](b3/result.txt). Nei widget a 640×320 con spazio riservato ai comandi esistenti, l'aggiunta degli strumenti lasciava [68 px di overflow nello stile classico e attribuzione coperta in Outdoor](b3/compact-before.txt). In presenza di poco spazio verticale e larghezza sufficiente si riusano lateralmente i controlli mappa. La stessa prova verifica ora l'attribuzione raggiungibile, lo spegnimento delle tessere durante la rotazione, il mantenimento della posizione e il ritorno al Nord. La disattivazione della disposizione laterale in una copia temporanea riproduce entrambi i fallimenti. Nessun cambio al selettore o alla navigazione della home.

## Riferimento storico A–B3 su `be266cc3`

La tabella segue il [mandato iniziale](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8285493212) e descrive la consegna precedente al rilievo su B2. Le selezioni mirate si sovrappongono alla suite completa. Tutti i dati dei banchi sono sintetici. Nessuna osservazione su telefoni in questa fase.

| Verifica | Esito |
|---|---|
| Flutter 3.47.4 / Dart 3.13.3 sul contenuto finale | **571/571**. Selezione integrata di mappa, BLE HISTORY, consensi, layout e bussola 68/68. Il test BLE in `trail_catchup_test.dart` controlla sei trattini sul tratto recuperato e nessun raccordo fra segmenti. |
| Analisi | Nove file del controllo mappa senza rilievi. Globalmente zero errori, cinque warning nel filtro pedonale e quindici info. I 13 file segnalati sono invariati dalla base consegnata. |
| Grafica principale | [10/10 PNG](a/home.sha256) identici byte per byte alla +55 sullo stesso host, incluse home 320×640 e 390×844, selettore, Crea e Richiedi ingresso in entrambi gli stili. Riprendi verificato tramite codice del pannello invariato e prove di flusso. |
| Kotlin | 57/57 JUnit su JVM con API Android 36. Compilazione host anche della copia CI strumentata di invito. Le 12 prove native di Stop in [A](a/stop/result.txt) restano valide per lo stesso adattatore. Controllo degli helper di versione superato su sorgente e controllo. |
| Anteprima GPS sullo SHA finale | 5/5 casi provider, 2/2 widget con recorder reale su file temporaneo. Sequenza Test log, Home, Vicini, Test log, Mappa. Il mirino resta a (101,392) sul banco. Un'unica richiesta per sequenza, 4 fix, 2 freschi se distanziati e zero nel burst. Nessuna traccia. Con ADB simulato 3 controlli positivi e 8 negativi attesi. Nessuna modifica a `fix.fresh`. |
| Dimensioni, identico profilo AOT ARM64 privato cloud-off | `app.so` da 11 301 664 a 10 415 904 byte in A, poi 10 131 008 in B3. Delta totale −1 170 656 byte, −10,36%. `.class` Kotlin main da 94 a 81 poi 97 per i due adattatori, 720 642 → 638 409 → 711 096 byte prima di DEX/R8. Saldo sotto lib e Kotlin main −9 080 righe. Nessuna stima del peso APK o della batteria. |

**Da verificare dopo la review e solo ai gate autorizzati.** La Cloud attuale non ha emulatore Android né KVM. Mancano Gradle con packaging, API 35 reale o emulata, prova di upgrade, radio fra telefoni, schermo spento su OEM, cambio rete reale con Wi-Fi Direct, resa della cartografia da server, calibrazione e disturbi magnetici. I test host coprono logica e confini simulati. Non certificano RF, GNSS, comportamento VPN degli OEM o precisione sul campo. Nessun download reale di tessere, dato di campo aggiuntivo, invio PostHog, Candidate, firma, pubblicazione, merge o spesa. La replica fra due telefoni della causa individuale riferita da Franui rimane una domanda aperta.

## Riproduzione del solo delta B2

Bash con Flutter 3.47.4, Dart 3.13.3, SDK in `FLUTTER_ROOT` e dipendenze in cache. `CONTROL` è il percorso assoluto del checkout documentale aggiornato. Eseguire dal clone con accesso al repository. I due worktree temporanei restano in `$OUT` per l'ispezione. Sul genitore si sovrappongono soltanto i tre test del figlio. Il banco esterno è identico su entrambi.

```bash
set -euo pipefail
P="$CONTROL/docs/outdoor-after-55"
S=965a058f609c9519c81311ba188a5915076ef333
B=c50fb625abb7c25a83e3a329372c20ca170a6b0a
OUT=$(mktemp -d)
git fetch --no-tags origin "$S"
python3 -IB "$P/verify.py"
git diff --binary --full-index --no-ext-diff --no-color "$B" "$S" | sha256sum
export FLUTTER_SUPPRESS_ANALYTICS=true
for rev in "$B" "$S"; do
  git worktree add --detach "$OUT/$rev" "$rev"
  (cd "$OUT/$rev/ConvoyMeshApp" && flutter --no-version-check pub get --offline --enforce-lockfile)
  cp "$P/b2/entry_test.dart" "$OUT/$rev/ConvoyMeshApp/test/b2_entry_test.dart"
done
cp "$OUT/$S/ConvoyMeshApp/test/"{map_privacy_test,map_decode_test,shared_outing_controller_test}.dart "$OUT/$B/ConvoyMeshApp/test/"
entry() {
  flutter --no-version-check test --no-pub -r expanded \
    --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true --dart-define=CONVOY_SHARED_OUTING=true \
    --dart-define=FLUTTER_SDK_ROOT="$FLUTTER_ROOT" --dart-define=B2_SILENT_EXPIRY="$1" \
    test/b2_entry_test.dart
}
red() {
  local name=$1
  shift
  if "$@" >"$OUT/$name" 2>&1; then echo "Atteso errore in $name"; exit 1; fi
}
(
  cd "$OUT/$B/ConvoyMeshApp"
  red entry-red entry true
  grep -F 'after ON center=8.0 open=1 A=8 B=0' "$OUT/entry-red"
  grep -F 'Actual: <8.0>' "$OUT/entry-red"
  red r1-red flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart \
    --name 'Map reacquires|Map respects a shortened'
  test "$(grep -Fc 'Actual: <8.0>' "$OUT/r1-red")" = 2
  red r2-red flutter --no-version-check test --no-pub -r expanded test/map_decode_test.dart
  grep -F 'B2 expired pending=8 cached=2 A=8 B=0 closed=0' "$OUT/r2-red"
  grep -F 'B2 replaced pending=8 cached=2 A=8 B=0 closed=0' "$OUT/r2-red"
  red r3-red flutter --no-version-check test --no-pub -r expanded test/map_privacy_test.dart \
    --plain-name 'silent expiry during a real gesture • ON'
  test "$(grep -Fc 'Actual: <true>' "$OUT/r3-red")" = 2
)
(
  cd "$OUT/$S/ConvoyMeshApp"
  dart analyze --fatal-infos lib/pages/{map_page,online_basemap}.dart lib/ledger/shared_outing_controller.dart \
    test/{map_privacy_test,map_decode_test,shared_outing_controller_test,b2_entry_test}.dart
  flutter --no-version-check test --no-pub -r expanded test/map_privacy_test.dart test/map_decode_test.dart \
    test/map_compass_test.dart test/shared_trail_map_test.dart
  flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart
  entry true | tee "$OUT/app-true"
  entry false | tee "$OUT/app-false"
  grep -F 'after ON center=13.0 open=1 A=0 B=' "$OUT/app-true"
  grep -F 'B2 empty after ON: open=0 tile=0' "$OUT/app-false"
)
```

Il [banco](b2/entry_test.dart) parte da `AppShell()` e attraversa **Avvia uscita**, **Richiedi ingresso**, **Invia richiesta**, **Conferma partecipante** e **Mappa**. Usa un socket in memoria e canali simulati, senza posizione propria. Nel caso silenzioso attende sul cronometro del controller che A scompaia senza un altro fotogramma, poi introduce B come unico punto nell'uscita invariata. Verifica che tutte le richieste siano in B, con quantità positiva. I conteggi esatti dei rossi si riferiscono alla finestra predefinita del banco.

[Riproduzione del primo HOLD](https://github.com/Arduino89/convoy-mesh/blob/e5929b34aa428fb6091441dfdf7a9d98e144ea6e/docs/outdoor-after-55/README.md#riproduzione-del-solo-delta-b2) · [Riproduzione storica A–B3](https://github.com/Arduino89/convoy-mesh/blob/88024f006dda23566e3e73637cb9862e6002b22e/docs/outdoor-after-55/README.md#riproduzione).

## Governo e passaggio di consegne

Il manifest Enterprise punta al repository applicativo. La sua cronologia centrale si ferma a una versione precedente. Nessun registro locale `file_registry.json` o `FILE_REGISTRY.md` nei checkout. Per questo incarico la base, il mandato e il registro di consegna sono espliciti in PR #10 e nel CONTINUITY operativo. Il produttore ha scritto i commit sorgente e la documentazione della PR. Le immagini e i log derivano dai banchi indicati. [Esito schema 4](outcome.json) e [controllo del resoconto](sweep.json) senza modifica centrale.

Il [verdetto sul delta B2](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8294304525) conferma R1 e R3. Per R2 vale il limite documentato in apertura.
