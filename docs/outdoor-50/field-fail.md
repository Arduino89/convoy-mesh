# Outdoor +50 · riscontro sul campo del 24 dicembre 2026

**FIELD_FAIL · promozione sospesa · RF_UNVERIFIED**. [Mandato di Cama](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8025681372). La beta privata già consegnata resta disponibile. Il ramo tecnico parte dal sorgente distribuito `70b32aedc891a67dfd83f768bcec9360deb6869f`, senza cambio di versione. Il codice in prova non è nell'APK distribuito. Riferimento precedente `b292a7e79a1246bf8bde92a3204d24f366152966`. All'avvio PR #10 draft su `8604cadacbf8d7bf03b07d23b62c853dbd5e978b`, ultime esecuzioni concluse. README rimanda al registro operativo, il suo riquadro +46 è storico.

## Esiti e decisione

| Sentinella del 23 dicembre | Riproduzione e limite della conclusione |
|---|---|
| Pairing difficile dopo aggiornamento | **Aperta**. Su 70b32ae e su 44de036 passano 3/3 casi ciascuno, ripresa +49, nuova uscita sopra +49 e partenza vuota. Ripresa della coppia in 252 e 253 ms al banco. Il mancato pairing dei telefoni non è riprodotto. HOLD su migrazione e radio OEM. Nessuna cancellazione di dati consigliata. |
| Terzo verificato senza diretti | **Sintomo riprodotto sotto condizioni controllate, causa sul campo aperta**. Su entrambe le versioni A e B possono avere C fresco mentre C riceve frame e vede due iscritti senza alcun diretto. Succede sia con due sorgenti senza supporto live, conservando due storici distinti, sia con due consensi di condivisione assenti. Nel primo caso ripristinare il supporto riporta 6/6 in 4 919 ms sul delta. Nel secondo le direzioni vietate devono restare vuote. Nessuna prova per attribuire una delle condizioni ai tester o per allentare il consenso. |
| Invito che stacca i superstiti | **Riprodotta e corretta al banco**. Con tre iscritti e uno slot libero due tap su due interrompono la coppia sulla base, sia dal client BCA sia dall'host CAB. Nella serie finale 10/10 tap mantengono la coppia, 5/5 dal client e 5/5 dal ponte. Nuovo ingresso verificato e sei direzioni aggiornate in tutti e dieci. Rimane da provare il cambio di annuncio su radio Android. |
| Ulteriore perdita del ponte dopo rientro | **Riprodotta e corretta al banco**. Al primo delta 2/3 recuperi spontanei e 0/1 nel caso deterministico. Al secondo delta 3/3 e 1/1 con gli stessi limiti. |

Il [CSV](field-cases.csv) conserva 62 esecuzioni di confronto, comprese le bocciature di prodotto. Sulla base 5 casi conformi agli esiti attesi e 2 interruzioni su 7. Sul primo delta 26 passaggi, 4 controlli respinti come previsto e 2 recuperi falliti su 32. Sul sorgente finale **21/21 scenari conformi e 2/2 controlli negativi respinti per il motivo richiesto**. Le tre serie hanno composizioni diverse. Sono riproduzioni tecniche, senza valore di stima statistica dell'affidabilità. I casi che si aspettano assenza di dati non vengono contati come consegne.

### Matrice finale su 44de036

Ordini ABC, BCA e CAB rispettivamente in 15, 3 e 3 scenari conformi. Ogni casella completa richiede lo stesso autore autenticato, il campione atteso su entrambe le coordinate, il nome esatto e la freschezza P9. La mappa deve rendere il marker nella vista, con nome, semantica di diretto fresco e posizione corretti. Un controllo dati durante la sospensione della proiezione non ha un render simultaneo. Al ripristino il banco verifica di nuovo tutti i marker.

| Controllo nel trio | A→B | A→C | B→A | B→C | C→A | C→B |
|---|---:|---:|---:|---:|---:|---:|
| Primo aggiornamento autorizzato e mappa | 20/20 | 20/20 | 20/20 | 20/20 | 20/20 | 20/20 |
| Secondo movimento ordinario e mappa | 18/18 | 18/18 | 18/18 | 18/18 | 18/18 | 18/18 |
| Nuova ammissione dopo Stop e mappa | 10/10 | 10/10 | 10/10 | 10/10 | 10/10 | 10/10 |
| Dopo perdita temporanea e mappa | 3/3 | 3/3 | 3/3 | 3/3 | 3/3 | 3/3 |
| Ritorno della proiezione o del supporto e mappa | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 |
| Totale dati accettati e proiettati | 54/54 | 54/54 | 54/54 | 54/54 | 54/54 | 54/54 |
| Di cui marker verificati | 53/53 | 53/53 | 53/53 | 53/53 | 53/53 | 53/53 |

Sono osservazioni successive degli stessi scenari. Altre 8/8 verifiche UI a due coprono entrambi i versi dopo uscita del fondatore o del ponte, ritiro, revoca e cambio di ponte dopo rientro. Il controllo negativo **missing** sottrae il tempo del campione solo su A→C. Scatta il blocco su C per campione assente anche con 32 frame in più sul ricevente. **stale** congela il tempo sulla stessa direzione. La UI distingue un diretto vecchio e uno fresco e la matrice si ferma su A→C. Entrambi i processi Flutter escono con codice 1. Non è stato alterato nessun frame ricevuto per produrre questi esiti.

### Tempi al banco

Millisecondi trascorsi, osservati nella serie finale. Per perdita e riaggancio, il tempo del nuovo aggiornamento si misura dal ripristino del contatto. Le transizioni non comprendono l'interazione di una persona.

| Fase | Esiti | Intervallo o caso peggiore |
|---|---:|---|
| Prima matrice a sei / movimento ordinario | 20/20 e 18/18 | 4 458–5 276 / 3 688–4 310. Mediane 4 803 e 4 041,5. |
| Tap fino al codice / coppia aggiornata durante invito | 10/10 | 78–419 / 4 160–4 662. Il massimo per il codice è nel caso con richieste concorrenti. |
| Riammesso il terzo / nuova matrice | 10/10 | 459–601 / 4 710–4 923. |
| Rifiuto e scadenza | 1/1 ciascuno | Aggiornamenti della coppia in 4 599 e 4 569. Scadenza osservata a 60 097 dalla richiesta, inclusa chiusura, entro 62 000. |
| Perdita temporanea / nuova matrice | 3/3 | 2 196–3 557 / 4 935–5 015. Nessuna nuova conferma SAS. |
| Fondatore ormai client / nuovo ponte in uscita | 1/1 ciascuno | Coppia presente dopo 12 / 2 306, successivi aggiornamenti dopo 4 802 / 5 068. |
| Ponte in uscita dopo Stop e nuova ammissione | 4/4 | Coppia in 2 060–3 229, aggiornamenti in altri 5 004–5 153. |
| Ritiro e revoca | 1/1 ciascuno | Entrambe le direzioni residue aggiornate entro altri 4 306 dopo rimozione. |

**Regressioni.** Flutter 484/484 sul primo e sul secondo delta. Analisi statica finale senza errori, rimangono i 5 warning e 16 info della base. Sul Kotlin del primo delta, invariato nel secondo, JUnit 45/45, smoke adapter 25/25, integrazione mirata P9 10/10. Le selezioni si sovrappongono. Smoke precedente budget, trio, base-withdraw-create e single-1 superato. Ripetuti anche sul secondo delta gli ultimi tre casi e il banco GPS con tre servizi reali e input sintetici, 16 controlli da fermo, 0 punti archiviati durante la sosta e 10,36 m di cammino sintetico. Non è stata rieseguita l'intera vecchia serie di 36 scenari. Nessuno di questi conteggi esclude il fallimento fisico.

## Che cosa ha misurato la consegna

[Review precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8008099889) e [ricevuta di distribuzione](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8009806592). Riletti i job conclusi con successo via GitHub API. Nessuna nuova esecuzione richiesta.

| Evidenza storica | Portata |
|---|---|
| [51433960297/1 · 158933840588](https://github.com/Arduino89/convoy-mesh/actions/runs/51433960297/job/158933840588) | Compilazione Release, Flutter, Kotlin, smoke Outdoor API 35. |
| [51433960297/1 · 158933841372](https://github.com/Arduino89/convoy-mesh/actions/runs/51433960297/job/158933841372) | MethodChannel su emulatore API 35, incluso riaggancio GPS/Activity e journal. |
| [51438802861/1 · 158950481242](https://github.com/Arduino89/convoy-mesh/actions/runs/51438802861/job/158950481242) | Firma e installazione in-place. Artifact 17707888501. |
| [51442279856/1 · 158962440100](https://github.com/Arduino89/convoy-mesh/actions/runs/51442279856/job/158962440100) | Promozione privata con riuso artifact. APK 60 907 944 byte, SHA-256 `8289c92f674ea635e921037b1f719bafe6c6a78ad108cba04070290773261980`. |

### Lettura EU 330212

Solo SELECT su `events`, evento `cm_diag_p9_window`, versione 50 e `properties.build_commit` uguale all'intero SHA distribuito. Filtro UTC dalle 21:53 incluse alle 22:11 escluse del 23 dicembre. Estremi osservati 21:53:43.634 e 22:10:37.549 UTC. Nessuna estrazione di valori identificativi. Conteggi con count, uniqExact, sum, max e countIf sulle proprietà convertite a intero.

| Misura | Risultato |
|---|---|
| Finestre / UUID distinti / sessioni / tag installazione distinti | 65 / 65 / 10 / 4. Il cambio di installazione impedisce di dedurre il numero di telefoni. |
| admissionAttempt / timeout / linkUp / linkDown | 14 / 6 / 4 / 4. Sono contatori locali. Sommarli non conta gli incontri unici. |
| formed / socketOpen / sasShown / confirmed / admitted | 12 / 4 / 4 / 4 / 4. Nessuna correlazione per direzione. |
| Massimo peersNow / freshNow, finestre linked=1, finestre gpsFresh positivo | 1 / 1, 15, 59. |
| Una finestra linked=1, rx=9, freshNow=0 | peersNow=1, directNow=0, directAgeMs=−1, rxAgeMs=1899, gpsFresh=3. Non risultava un diretto all’istante del campionamento. Il GPS è quello locale. |
| Finestre 22:00:27.466 e 22:07:20.661 | In entrambe admissionAttempt=create=linkDown=1, peersNow=freshNow=0. Rispettivamente 2 e 4 ricezioni. Proprietà stop assente. |

I contatori sono cumulati nella finestra, gli indicatori descrivono l'istante di campionamento. I campi assenti, inclusi alcuni contatori di trio, non sono osservazioni di zero. Non sono ricostruibili né la sequenza interna né la topologia né il terzo telefono. Nessuna attribuzione dei due episodi a un ruolo determinato. Le finestre non collegano l'esito del pairing a un aggiornamento o a una reinstallazione. Non ci sono prove per cancellare dati o modificare il provider GPS.

## Percorso osservabile e origine del taglio

1. In `ConvoyMeshApp/lib/main.dart`, scelta da `ledger/shared_outing_panel.dart`, nome e consenso passano a `SharedOutingController.start`. Il consenso all'inoltro è esplicito, lo storico pregresso è separato. `design/shared_group.dart` collega «Inserisci un nuovo partecipante» a `invite`. Nella +50 distribuita la guardia alle [righe 384–405](https://github.com/Arduino89/convoy-mesh/blob/70b32aedc891a67dfd83f768bcec9360deb6869f/ConvoyMeshApp/lib/ledger/shared_outing_controller.dart#L384-L405) mantiene il contatto solo se host con due iscritti e uno slot verificato. Altrimenti `_releaseContact` spegne listener e socket prima del nuovo annuncio.
2. Stop esegue `finish` e rende inattiva la replica locale. Non revoca il certificato presso gli altri partecipanti. Restano quindi tre iscritti e solo due presenti. Anche `SharedOutingRoom.open` imponeva due iscritti per ammettere su uno slot libero. Cambiare soltanto Dart avrebbe lasciato un secondo rifiuto. Dal client il vecchio percorso chiudeva la coppia anche con due iscritti. La chiusura è ripetibile e compatibile con le due finestre. Non è possibile collegare questi passaggi ai singoli eventi sul campo.
3. Il delta [4b3d285](https://github.com/Arduino89/convoy-mesh/commit/4b3d285ceae6fdcb357ca8a3a552b774d4ab601f) verifica **posto radio libero e diritto corrente**. A posti occupati nessun rimpiazzo distruttivo. Il limite di 20 chiavi e la politica di ammissione restano nell'autorità P9. Il proprietario cambia solo l'annuncio DNS-SD con `openSharedInvite`. Dal client, un controllo autenticato sull'attuale collegamento esterno chiede al ponte temporaneo di aprire l'invito. Lo schermo del client mostra il codice e indica chi deve verificare. Solo il ponte effettivo e il nuovo partecipante confrontano il SAS e confermano ciascuno sul proprio telefono. L'invito non concede adesione automatica, né trasferisce diritti o autorizzazioni passate.
4. Dettaglio da riesaminare per compatibilità. `SharedOutingBridge` inoltra il comando alla stanza attiva. Un byte nel tunnel P9 esistente, con tag riservato Int.MAX_VALUE separato dagli epoch di inoltro, esprime richiesta (−1), codice decimale (0…99) o chiusura (−2). Il destinatario della risposta è legato al link richiedente. Per ispezione del codice il vecchio host ignora la richiesta corta. Non è stato eseguito un trio con versioni miste. Mancata conferma entro 5 s indica invito non confermato e lascia in piedi la coppia. L'autorità sull'ammissione rimane sul ponte, finestra massima 60 s. Il ponte può cambiare senza cambiare fondatore. Nessun formato di archivio, firma di adesione, dato GPS o telemetria modificato.
5. Il listener TCP accetta al massimo due contatti. `SharedOutingLink` verifica il peer, P9 autorizza la sua appartenenza. `SharedOutingRoom` può quindi inoltrare fra client i frame del secondo canale autenticato. `_line` conta rx **prima** che il codice nativo accetti il campione. `liveOutingFix` richiede supporto fresco, stream e accuratezza. `liveSample` richiede anche nuova osservazione dopo autenticazione, policy, sequenza, età e limite RTT. `reply.directs` contiene le posizioni accettate. `_apply` elimina gli autori assenti e conserva l'età. `MapPage` associa nome, marker e stato fresco alla chiave dell'autore. Le tracce storiche sono separate. La mancanza di supporto live, il mancato consenso e l'assenza del secondo peer producono sintomi diversi. Il campo non permette di scegliere fra queste cause.

## Perché il verde precedente non intercettava la prova

| Prova utile conservata | Limite emerso |
|---|---|
| 484 Flutter | In `shared_outing_controller_test.dart` alcune risposte al canale costruiscono peers, verifiedSlots e diretti con età fissa. Il test di socket incrementa gli slot già al receive simulato. `segnavia_test.dart` disegna un controller predisposto. Mancava il percorso dal tap reale al marker dell'altro partecipante dopo Stop. |
| 45 JUnit | I test di integrazione `triangle` e `Contact` eseguono realmente protocollo, policy e frame in memoria. Assegnano ruoli e consegne. Non attraversano il cambio dell'annuncio in Dart né la mappa. |
| [36 scenari TCP](banco-radio.csv) | Controller, codec, adapter, sessioni e socket erano reali. Diverse prove già verificavano due peer e nomi. Al primo ingresso il terzo era invitato dal ponte con due iscritti, senza reinvito da entrambi i superstiti. La fixture radio riusava coordinate costanti con tempo nuovo e archivio senza ripristino dei punti. [La prova GPS separata](../outdoor-50.md#tre-servizi-gps-collegati-ai-contatti-p9) variava posizioni ma non asseriva tutta la matrice UI durante queste transizioni. |
| Android API 35 | `tool/wifi_direct_android_invite_smoke.dart` controlla anche journal, revoca del consenso, GPS e ricreazione Activity. `tools/android_wifi23_signed_upgrade.sh` controlla install -r, UID, permessi, dati sintetici, avvio, blocco egress e downgrade. Nessun pairing dopo ripristino di un vero gruppo a tre, nessuna radio Wi-Fi Direct fisica. |

## Secondo difetto emerso dal gate

Dopo Stop del terzo e nuovo ingresso con conferma bilaterale esistono quattro identità nell'autorità e tre radio attive. Il primo delta ha protetto l'invito, poi **il recupero alla partenza del ponte ha fallito una volta su tre**. Nella serie CAB i due superstiti hanno effettuato soltanto scansioni, senza alcuna creazione entro 45 016 ms. Questo ulteriore controesempio appartiene al banco. Non si può attribuirlo a una finestra del 23 dicembre.

Il ruolo complementare calcolato dall'ultimo collegamento interno autenticato era disponibile in Kotlin. Dart lo scartava per `_members != 3` e, con quattro iscritti, sceglieva indipendentemente su entrambe le radio. La prova `collision` usa il vero backoff con due sequenze di scelte casuali ripetibili. La prima estrazione rende entrambi proprietari e la seconda entrambi cercatori. Su 4b3d285 il recupero fallisce di nuovo a 45 012 ms con una creazione per ciascuno.

[44de036](https://github.com/Arduino89/convoy-mesh/commit/44de0366dfc43ed5a97bd6d0e6c99f6f50bfbb8a) riutilizza il ruolo complementare recente **solo con prova del contatto interno**, anche in presenza di altri iscritti. Rimangono controllo di membership, indizio privato, validità limitata al contatto e alla breve finestra dopo distacco, ricerca preliminare del vecchio ponte, rotazione programmata e requisiti esistenti di cleanup. Non si elegge il proprietario leggendo un elenco più grande. Stesse estrazioni e stesso limite, coppia riagganciata in 3 049 ms e verifica dei due aggiornamenti successivi in altri 5 056 ms.

## Metodo, tracciabilità e riproduzione

- GitHub PR #10 e `git ls-remote` per stato e riferimenti, `gh api repos/Arduino89/convoy-mesh/actions/jobs/<job>` per i passi storici. Effetti limitati al ramo tecnico, al checkpoint operativo documentale e al deposito in PR. [Diff sorgente e gate](https://github.com/Arduino89/convoy-mesh/compare/70b32aedc891a67dfd83f768bcec9360deb6869f...44de0366dfc43ed5a97bd6d0e6c99f6f50bfbb8a). Il delta produttivo interessa soltanto i due file Dart del controller e pannello condivisi e i due file Kotlin del bridge e della stanza P9.
- Enterprise main `323bdd89ee7caf081224ff45d40505fbc4498fec`. AGENTS, fonti, principi, operating model, manifest, continuità, notebook e protocollo di apprendimento. Riusato il profilo `convoy_ledger_p9_field_readiness` PILOT, Android multi-device, integrazione reale e dati sensibili. Nessuna nuova dipendenza o authority. `tools/assess_idea_profile.py` e `tools/resolve_enterprise_task_context.py`, fasi EXECUTION e VALIDATION, tag android,flutter,github,posthog,privacy,testing,recovery,telemetry. Entrambe READY/CONTROLLED, routing EVIDENCE_AVAILABLE. Fingerprint `5012b23cf86ed6678d02aafdcea61469b3e2c3e13f05890a688e9356e5c08df6` e `a280fcc9f68bff697127a263ddc3a1121d410f2ea3c806888596ec0c72bfe8f9`. EP-001/002/003/004/005/006/007/009/010 applicati secondo fase. Nessuna modifica centrale.
- Principio 11 livello 2, [contratto, soglie e comandi di replica](../../experiments/wifi_direct_offline_lab/field50/README.md). [ffeb8fe](https://github.com/Arduino89/convoy-mesh/commit/ffeb8fe9f0a364ab61cc3f4896ac37a7d0dd22ef) introduce la sentinella, [d1ffee7](https://github.com/Arduino89/convoy-mesh/commit/d1ffee70be90c3763f120e75cdf5de9b83202c74) completa il gate. Riutilizzati i sorgenti del banco esistente. Nessun CI aggiunto né attivato. Il gate funzionale è eseguibile localmente e blocca la decisione di avanzamento. I workflow protetti restano invariati.
- SIMULAZIONE con provider sintetico, GPS all'ingresso del controller, callback Wi-Fi Direct, servizio Android, storage privato di test e pause della proiezione. TCP reale su loopback, tre controller e contesti nativi distinti, StandardMethodCodec, autenticazione e parser di produzione. Rendering effettivo della mappa Flutter e tap sul reinvito. Conferme programmatiche dopo confronto del SAS. Nessuna misura di prompt di sistema o latenza umana.
- **Upgrade**. La classe di archivio Android è identica tra +49 e +50. Il test esegue il codice dei due checkout in processi successivi, scrive dati con il codec +49, rilegge la coppia attiva e i punti e controlla che non vi siano posizioni live ripescate. Riprende la coppia con le stesse chiavi e aggiunge C. In un caso distinto apre una nuova uscita sopra lo stato precedente. Il confronto pulito parte da directory nuove. Non viene riusata una sessione radio dopo sostituzione del processo. SQLite, chiavi hardware, preferenze Android, gruppi P2P memorizzati e comportamento OEM restano fuori da questa simulazione.
- Android su emulatore limitato alle ricevute storiche sopra. Nessun APK tecnico necessario. Android RF fisico assente. Le misure di banco non stimano probabilità di successo sul campo.

### Esecuzioni locali e deviazioni

Sistema Linux, Flutter 3.47.4, JDK 17, Kotlin 2.2.20, Android SDK 36. Comandi eseguiti dai checkout indicati e dal kit precedente. Le righe di esempio per il test singolo usano i valori della serie sul client. Per gli altri casi valgono nome, ordine e flag del [registro sintetico](field-cases.csv). Le istruzioni di ripetizione complete sono nel [banco](../../experiments/wifi_direct_offline_lab/field50/README.md).

```bash
flutter --no-version-check pub get --offline --enforce-lockfile
flutter --no-version-check analyze --no-pub --no-fatal-warnings --no-fatal-infos
flutter --no-version-check test --no-pub -j 2 -r expanded
bash "$F/native.sh" "$APP" "$KIT" "$T/native"
bash "$F/../verifica.sh" "$APP" smoke "$KIT"
bash "$F/../gps/campo.sh" "$APP" "$D"
bash "$R/prepare.sh" "$APP" "$KIT"
flutter --no-version-check test --no-pub -r expanded "$D/seed49_test.dart"
CASE=client ORDER=120 FLAGS=1 flutter --no-version-check test --no-pub -r expanded "$D/field_test.dart"
bash "$R/gate.sh" "$APP" "$OLD" "$KIT" noLive stale missing client:120:1 host:201:5
```

`APP` e `OLD` sono le cartelle ConvoyMeshApp del sorgente e della +49. `F` è radio/ nel pacchetto precedente, `R` è experiments/wifi_direct_offline_lab/field50, `T` è l'area temporanea locale e `D` la directory di lavoro emessa dal rispettivo script. La preparazione imposta il classpath, copia i test in build/ e assegna a ogni sessione una directory privata vuota o una copia dello stato sintetico +49. Lo script completo prepara questi parametri automaticamente. Sul primo delta è stata eseguita la selezione tramite script. Per la serie finale ogni caso è stato eseguito in un processo dedicato con checkout isolati. Sulle serie indipendenti cambia soltanto la sottorete di loopback della fixture. La stessa terna di indirizzi è sempre seriale. Il Kotlin è stato riusato dopo il secondo delta, che cambia solo Dart.

**Lettura del CSV.** v50/orig identificano la base, gate/extra/final/wrapper/post/collide i passaggi intermedi, retry/proof il sorgente finale. Le fasi temporizzate sono in millisecondi. Una cella vuota indica una fase non applicata o non raggiunta. `join1…3` seguono l'ordine delle ammissioni riuscite nel processo, includono 340 ms di attesa controllata al SAS. In ripresa il tempo di ripristino è separato. `first`, `moved`, `afterLoss` e `rejoined` attendono tutte le sei direzioni. `matrix6` conta gli stati verificati nei dati, `map6` e `map2` i passaggi completi di verifica visiva della mappa. `code` misura dal tap alla disponibilità del codice. `survivors` è il tempo di aggiornamento a due, `survivorsLink` il riaggancio dei superstiti dopo l'uscita in una topologia già cambiata. `postStop` comprende il limite scaduto nei risultati bloccanti. Le misure di recovery e del successivo aggiornamento sono consecutive.

**Prove esplorative fuori dal CSV.** Nella prima riproduzione, tre tap sulla base (ponte ABC, client BCA e ponte CAB) hanno fatto cadere la coppia in 3/3 casi. Ripetendo le stesse azioni sul primo delta, il contatto è rimasto attivo in 3/3. Due ulteriori prove sulla base si sono fermate già sul controllo aggiunto a entrambi gli slot pieni. Per separare i due difetti il banco memorizza quel risultato e controlla prima il taglio al tap, poi la protezione degli slot. Il passaggio preliminare con inviti concorrenti è escluso dai conteggi di qualifica. La serie finale comprende il ritardo esplicito da 620 ms.

**Scarti di preparazione, esclusi dai conteggi di qualifica.** Un avvio del banco si è fermato perché la coda del controller nasceva nella zona a tempo simulato. Ora viene creata in tempo reale. Un primo controllo dopo Stop cercava un nome senza suffisso. Il nuovo membro usa una chiave diversa e la regola di omonimia impone il suffisso esatto. Il test ora lo calcola separatamente e verifica anche la chiave precedente. Il caso con due sorgenti sospese inizialmente reinseriva un timestamp durante la codifica del secondo slot. L'iniezione è stata corretta e bloccata prima della serializzazione. La verifica del campione vecchio ora avviene a 18 s, quando è ancora visibile come non fresco, prima della rimozione a 30 s. Gli insuccessi di prodotto restano distinti e conservati.

Durante Stop viene invalidata la generazione Dart prima di `closeLink`. Il tentativo con generazione assente può essere respinto dal bridge. Il `finish` con generazione originale chiude la stanza, salva la replica inattiva e cancella i nomi. La prova controlla separatamente rilascio, cessazione del live e nuova ammissione. È un comportamento già presente nella base, senza nesso dimostrato con la difficoltà di aggiornamento. Nessuna modifica al contratto Stop.


## Prova fisica breve per Cama, solo dopo review e autorizzazioni

**Oggi non avviare un nuovo collaudo.** ADB locale disponibile, zero dispositivi online, nessun bus USB o KVM esposto alla Cloud. Gli ultimi job usano ubuntu-24.04, nessun runner self-hosted indicato dai workflow correnti. L'inventario runner del repository restituisce HTTP 403. Non è stato possibile identificare un canale autorizzato al PC con tre dispositivi ADB. Nessun nuovo accesso richiesto. Per un eventuale HIL basterebbero tre telefoni esistenti già autorizzati via USB sullo stesso PC con Wi-Fi Direct reale. Contare localmente i device online, verificare versione e capacità P2P su tutti e tre prima di usarli, mantenere umani consenso e confronto visivo. Nessuna prova via emulatore certifica la radio.

Riutilizzare i prerequisiti [della scheda](collaudo.md#prima-di-partire). Percorso sicuro, tutti a vista, versione futura autorizzata uguale sui tre, aggiornamento conservativo, rete dati e Bluetooth spenti, Wi-Fi attivo. Niente disinstallazione o azzeramento. Usare nomi di prova distinti e consenso esplicito su ciascun dispositivo. Non occorre consentire lo storico precedente o l'upload. Registrare localmente solo sigle, ruolo radio, fase e secondi. Nessun identificativo o screenshot con posizioni nella PR.

1. **Prima anomalia = fine prova.** Avviare A, ammettere B e C uno alla volta dopo confronto SAS. Se manca codice, prompt, verifica bilaterale o ingresso entro la finestra di 60 s annotare la fase e fermarsi. Con GPS utilizzabile dopo autenticazione, verificare sullo schermo di ciascuno due marker diretti freschi e due nomi corretti. Far variare separatamente le posizioni in sicurezza, uno per volta, con spostamento maggiore dell'incertezza. A ogni nuova posizione utilizzabile verificare i due destinatari entro 12 s. Annotare A→B □ A→C □ B→A □ B→C □ C→A □ C→B □. Se un telefono non produce il dato, distinguere acquisizione GPS da mancata ricezione. Non continuare con misure di autonomia.
2. **Reinvito da entrambi i ruoli.** Stop del terzo. Un superstite client richiede l'invito. Verificare che il codice coincida con quello sul ponte e che i due superstiti continuino gli aggiornamenti A↔B. Il terzo richiede l'ingresso e rinuncia prima della conferma. Verificare chiusura del codice, nessuna nuova ammissione e coppia intatta. Ora apre il ponte. Confermare in due e ricontrollare le sei caselle. Stop conclude la partecipazione locale, quindi il nuovo ingresso usa una nuova chiave. L'omonimo precedente può richiedere un suffisso. Una semplice perdita radio invece deve recuperare la stessa identità senza nuovo SAS.
3. **Continuità.** Togliere temporaneamente la radio al ponte senza Stop. Chiedere ai superstiti soltanto di osservare. Verificare i due versi entro 45 s, poi ripristinare il Wi-Fi e controllare il rientro e le sei direzioni. Registrare separatamente primo link e primo nuovo fix. Se il ponte è cambiato, verificare anche la partenza del fondatore. Questi sono limiti di interruzione rapida per il prossimo esperimento, non garanzie Android.
4. Soltanto se tutto passa, estendere con i passi 2–9 [della stessa scheda](collaudo.md#prova-guidata), inclusi permutazioni, schermo spento reale, 90 s di sosta, rotazione prolungata, cammino lento, ritiro e revoca. Al primo errore conservare la sigla della direzione, l'ultimo stato visibile e l'intervallo. Stop su tutti in sicurezza. Niente tentativi identici per cercare un verde.

## Criterio di avanzamento

Una direzione assente o vecchia, perdita della coppia sul tap, recupero oltre soglia o controllo negativo non discriminante **blocca** la prova. Per replicare le 23 esecuzioni del sorgente finale, oltre ai casi predefiniti di `gate.sh`, eseguire anche `bash "$R/gate.sh" "$APP" "$OLD" "$KIT" afterStop:120:1 afterStop:201:5`. Segnale di apprendimento locale e proposta per EP-004 nel [registro Enterprise](field-outcome.json). Verifica strutturale con `python3 -B "$E/tools/review_learning_sweep.py" --outcome docs/outdoor-50/field-outcome.json`. Nessuna regola globale introdotta.

**Unico prossimo passo, review indipendente di Jarvis** sul delta e sulle prove, in particolare la richiesta autenticata dal client, la compatibilità con il ponte precedente, la selezione del successore e i limiti del ripristino. Il risultato locale consente di sottoporre il codice a questa review. Un'eventuale futura prova privata richiederà le autorizzazioni di Cama. Nessun gate APK prima della review, nessuna certificazione funzionale senza verifica fisica. La +50 resta FIELD_FAIL. Nessun ritiro, Candidate, firma, pubblicazione, merge, spesa o scrittura PostHog.
