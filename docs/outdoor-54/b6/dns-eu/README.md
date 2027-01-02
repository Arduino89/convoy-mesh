# B6-DNS-P1 EU · Ricevute di una prova bilaterale

[Mandato del 30 dicembre](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8220455201) · [P1 precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8219709490) · [Delta](eu.patch) · [Prove](bench.txt) · [Replay](replay.sh)

**PASS_SCOPED del produttore su host. B6 OPEN / RF_UNVERIFIED / +55 HOLD.** La prova locale precedente non lasciava una ricevuta P1 in coda. La decisione di Cama richiede dati leggibili da entrambi i telefoni dopo l'eventuale ritorno della rete. Nel riscontro +54 citato dal mandato era visibile una sola installazione nella finestra di interesse. Quel silenzio resta inconcludente. Nessun accesso a PostHog in questo lavoro.

## Base riproducibile

Il genitore documentale è `fc7871d3fab6ee34074c873aecf0f4b226e9f239`. I file applicativi +46 della PR restano intatti. Ricostruire il codice in un checkout separato della +54 `0211d69415c87ea210d38f5401e336541ff8e6f4`. Il replay controlla ciascun albero prima di procedere.

| Passo | Albero Git |
|---|---|
| +54 | `2ede813f8284ded231a8ce859e401f5e227212ae` |
| [B6](../startup.patch) | `e9cd9717161153e1bc342bc262baeaf8a4657fa2` |
| [R1](../r1/fix.patch) | `e2c28d558fc4b507dc2a988e0a390f66050c3140` |
| [R2](../r2/fix.patch) | `a55b39c5b9a2653c34cccf0e0d8fdf2b5c0850a4` |
| [P1 locale](../dns-p1/local.patch) | `6e116051a78f4e45085e2466c67e880dc120ecc7` |
| [Integrazione EU](eu.patch) | `dacdce248371300dd751ab635c95f6f43e6ad25b` |

Albero `ConvoyMeshApp` risultante `4b24080ccda30509e1317bda47375c769c1e64f4`. La +54 distribuita non contiene queste patch. Nei soli test EU i valori di build/versione della +54 sono parametri sintetici del banco. In campo vanno verificati quelli dell'eventuale sorgente approvata.

## Cosa cambia nella proposta

- **Scelta su ogni telefono.** La pagina privata conserva la modalità locale. Per la modalità EU servono il sender P9 dedicato e configurato, consenso P9 EU valido, build identificata e un gesto distinto prima dell'uscita. Il consenso P9 da solo non abilita P1. Un identificatore di sessione v2 viene prenotato nella stessa autorità privata prima di iniziare. L'autorizzazione vale per una sola uscita. Al riavvio consente i retry delle righe esistenti, senza riarmare il rilevatore. Massimo 32 autorizzazioni trattenute, potate alla successiva attivazione in base alla coda. Al limite l'attivazione fallisce. Nessun vincolo aggiuntivo sull'uso ordinario offline.
- **Stessa prova.** Le installazioni, il gruppo e gli intervalli temporali possono ripetersi. Al primo `linkUp`, solo per la prova abilitata, il bridge richiede un singolo contatto autenticato. Deriva `p1_trial_id` con SHA-256, etichetta dedicata e il valore comune già calcolato sul transcript pubblico fresco dell'handshake. Il risultato opaco di 64 cifre esadecimali viene fissato sul telefono anche attraverso i tentativi di recupero. Se manca al primo contatto, un nuovo collegamento non può sostituirlo. Nessun nuovo frame, nessuna modifica a chiavi, SAS, protocollo, ammissione o recupero. Il riferimento serve alla correlazione. La verifica presuppone client e archivio attendibili.
- **Chiusura.** Dopo la finestra P9 finale si conservano sessione, progressivo, tempo relativo e catena in una coda di chiusura separata dallo stato della prossima uscita. Lo Stop non attende la lettura. Dopo 1,7 s per osservare la soglia di cleanup di 1,5 s si legge il contatore nativo con timeout di 2 s. Revoca e cambio di consenso bloccano la scrittura. Cambio di prova, dati mancanti o limiti superati rendono la copertura parziale. Un arresto del processo prima della persistenza può lasciare solo lo start o nessuna traccia.
- **Volume.** Una riga `cm_diag_p1_turn` per turno osservato, massimo 12 in 4 minuti, più il manifesto finale P9 esistente. Nessun evento aggiuntivo per callback. Allowlist `_admissibleP9` anche al ripristino, massimo 4096 byte per riga P1 inclusi indice e metadati. Restano coda privata v2 di 7 giorni, 16 000 righe e 16 MiB, lotti fino a 100, 12 richieste per ciclo e limite del sender 750 000 byte. Nessun servizio, SDK, token operativo o dipendenza aggiuntiva. Nessun costo attivato. Un futuro invio userebbe la quota EU già prevista.
- **Trasporto.** Solo il canale esistente `CONVOY_P9_EU_330212` e `CONVOY_DIAG_AUTO_CLOUD` con Internet convalidato da Android. UUID, timestamp e proprietà restano invariati al retry. Timestamp P1 in UTC a millisecondi per la catena già usata dai manifesti. Quota e credenziali sospendono il drenaggio. Il rifiuto isolato è una perdita esplicita. Un guasto di rete non elimina il journal. Resta la revoca v2 che blocca l'invio e rimuove la coda locale. Non può ritirare byte già consegnati.
- **Pannello.** `armed` prima della prova, `collected` durante la raccolta, `pending` per il residuo, `failed` per blocco o rifiuto, `partial` per copertura insufficiente e `sent (ACK)` per la risposta del sender. Lo stato riguarda l'ultima prova locale. Finché si attende il finale può comparire `partial`. Un danno pregresso del journal con perdite non attribuibili mantiene prudenzialmente lo stato parziale. La conferma richiede sempre il readback EU separato.

## Schema e minimizzazione

Busta v2, protocollo 9, `p1_schema=1`. Conserva build, versione, riferimenti pseudonimi P9, sessione, progressivo e tempo relativo. Nella sessione P1 EU le finestre P9 riportano solo aggregati e `trace_omitted`, inclusa almeno un'omissione alla segnalazione nativa di troncamento. Restano gli indicatori GPS aggregati già consentiti, separati dal giudizio radio. Sono esclusi alias, riferimento gruppo, traccia dettagliata, TXT e domini, room code, indirizzi, hardware, coordinate, percorsi, chiavi, errori liberi e log. P9 ordinaria mantiene il proprio contratto.

Il finale e i turni riportano `p1_turns`, `p1_partial` e, se disponibile, il riferimento condiviso. I nomi seguenti hanno prefisso `p1_`.

| Campi | Lettura |
|---|---|
| `turn, owner, begin, end, up, down, up_ms, down_ms` | Numero locale, ruolo 1 offerente o 0 ricerca, tempi relativi in ms e conteggi del collegamento. I due orologi sono indipendenti. |
| `adv, query, query_calls, adv_ms, query_ms, listeners` | Annunci e query accettati, chiamate e tempi. |
| `txt_in, txt_ok, txt_session_inactive, txt_revision_stale, txt_discovery_off, txt_group_formed` | Ingressi prima della guardia, ammessi e scarti per motivo. `-1` indica lettura assente. Uno zero richiede il listener installato con contatore esplicito. |
| `txt_sent, txt_sink, txt_budget, txt_off, txt_unknown, kept, omitted, gap, late, svc_in, svc_ok` | Consegna al sink, anomalie, confronto con Dart, ritardi e servizio. Il dettaglio per listener resta locale. |
| `state, final_state` | Bit 0…7 per started, stopped, unknown, error, timeout, pending, unsupported, unavailable. I bit alti indicano risposte tardive. |
| `local, requests, stop_scan, cancel` | Maschere per le quattro chiamate di pulizia. Bit 0…4 per ack, rejected, error, timeout, pending. Aggiungere 8 alla posizione per le risposte tardive. |
| `remove, remove_ack, remove_rejected, remove_timeout, checks, present, absent, closed, channel_lost` | Rimozione del gruppo, verifica passiva, chiusura e perdita del canale. Leggere gli esiti anche con dati completi. |

## Prova eseguibile senza cloud

Dalla radice del checkout documentale con cache e strumenti [R1](../r1/README.md), `FLUTTER_ROOT`, `ANDROID_HOME`, `KIT`, Java, Python 3 e SQLite disponibili, eseguire `bash docs/outdoor-54/b6/dns-eu/replay.sh`. Risoluzione offline con lockfile. Nessuna APK. [Ricevuta sintetica e hash](bench.txt).

1. [Flutter e coda](eu_test.dart). Due code offline, ripartenza, retry identico, ACK per sessione e controllo delle proprietà. Consenso, pannello, revoca durante la chiusura e dopo ripristino, dati assenti, errore di avvio, troncamento, saturazione, rifiuto, proprietà iniettate, dimensioni e autorità mancanti. Il sender di produzione è esercitato a `127.0.0.1` con profilo fittizio, pausa per quota e nuovo tentativo identico. Il binding Flutter ordinario intercettava HTTP prima del loopback. Il test limita il ripristino del client SDK alla zona di questa prova.
2. **Difetto trovato e corretto durante il collaudo.** Con spazio per tre righe su cinque, il primo manifesto indicava una sola perdita perché ignorava l'espulsione provocata dalla propria scrittura. La versione finale conteggia due perdite prima di sigillare il manifesto. Un contatore assente resta `-1`. Anche con ACK lo stato rimane `partial`.
3. [Due controller](eu_pair_test.dart). Controller Flutter, bridge Kotlin/JVM, SQLite e socket locali con doppi Android. Primo collegamento SAS, Stop, ripresa da una copia sintetica della stessa uscita attiva, stesse identità e due code offline. Riferimenti uguali sui due lati di ciascuna prova e distinti tra le prove. Il retry riproduce le buste originali. Questa verifica riguarda l'abbinamento effettivo, senza simulare un'intera perdita RF.
4. [Verifica offline](verify.py) e [46 controlli](test_verify.py). Due turni per lato con risposte native simulate, serializzati dal vero registratore nel sender finto. La seconda coppia è costruita con nuovi UUID, sessioni, catene e riferimento, mantenendo installazioni, build e tempi. Ciascuna coppia completa passa col proprio riferimento. Falliscono entrambi gli incroci, il retry arretrato duplicato più un lato nuovo, la vecchia coppia completa con riferimento nuovo, sessioni in eccesso e UUID in conflitto. I retry identici anche fuori ordine sono deduplicati. Nessun dato di prova individuale depositato.

**Regressioni mirate.** Analisi Dart senza rilievi su sei file applicativi e quattro test. Superati i controlli dell'adattatore Android con doppi API 28/29, 16 test di diagnostica e interfaccia, percorso bilaterale P1 locale senza nuovi invii, nove test EU e collegamento ripetuto. Superati anche sei casi R2, quattro casi R1 su journal con 20 uscite, avvio B6 e otto verifiche del controller. Nessun ampliamento della soglia.

**Riserva del banco.** Come nel [replay precedente](../dns-p1/README.md), il banco intercetta rifiuti di `closeLink` su contatti aperti. In questo replay se ne contano due nei due collegamenti EU, uno nel percorso P1 locale, uno nella preparazione e otto nei quattro casi R1. Nessuno nei sei R2. Il rilascio del controller è verificato entro il perimetro dei test. La riuscita di ogni pulizia radio Android resta da accertare su dispositivi.

## Gate futuro di lettura EU 330212

Questa procedura resta sospesa. Per una futura prova autorizzata conservare i prerequisiti e la sequenza [P1](../dns-p1/field.md), inclusi verifica indipendente delle due installazioni, capienza, controllo positivo, perdita, rientro e allineamento temporale. Al posto della sola attivazione locale occorre la scelta esplicita P1 EU su entrambi prima della ripresa. Dopo Stop attendere le sintesi, confrontare privatamente i riferimenti mostrati **prima di armare un'altra prova** e conservare quello atteso separatamente dal readback. Non ricavare il valore atteso dagli eventi da convalidare.

1. Dopo l'eventuale ritorno della rete, leggere in sola lettura nel progetto previsto per build, versione, periodo UTC e le due installazioni attese. Individuare le due sessioni dal riferimento annotato, controllare che siano univoche, poi rileggere **tutte** le righe per sessione dall'inizio al finale, anche quelle prive del riferimento. Evitare filtri sul solo orario di caricamento e sul solo `p1_trial_id`. Verificare che non vi siano pagine o righe mancanti.
2. Proiettare in privato un array JSON di buste con `event, uuid, timestamp, properties` per `cm_diag_session_start`, `cm_diag_p9_window`, `cm_diag_p1_turn` e `cm_diag_session_summary`. Usare `distinct_id` dell'evento in `properties.distinct_id` se il backend lo espone come colonna. Conservare tipi nativi, sequenza, flag se restituiti e tempi UTC con millisecondi. Escludere solo arricchimenti del servizio, mai correggere o inventare dati del client. Lo schema è definito in `verify.py`. Nessuna estrazione è stata effettuata qui.
3. Verificare in ambiente privato con `python3 -B verify.py "$BUILD_COMMIT" "$APP_VERSION" "$EXPECTED_TRIAL" < coppia.json`. Il controllo richiede due installazioni e sessioni distinte, stessa prova attesa, start, finestre, finale, sequenze contigue, UUID coerenti, catene dei manifesti, zero perdite e omissioni, copertura, controllo DNS positivo, perdita e ruoli complementari successivi. Il riferimento è obbligatorio. Il verificatore non effettua richieste di rete.
4. `EVIDENCE_COMPLETE` riguarda la completezza strutturale. Verificare separatamente identità attese, periodo, sovrapposizione dopo la perdita e prima dello Stop, stati ed esiti. La catena P9 verifica ordine e identità degli eventi, senza attestare l'integrità dei valori in un client compromesso. Se manca consenso, lettura, copertura o attribuzione certa, esito **INCONCLUSIVE/RETRY_DIAG**. Nessuna deduzione automatica di RF_PASS o di zero TXT. La forma della risposta reale del servizio e la fedeltà dei tempi restano da verificare.

**Prossimo gate** — revisione indipendente Work di P1 integrata sull'albero indicato. Successive decisioni separate per eventuale Candidate e singola prova bilaterale. Soglia delle 20 uscite invariata. Nessuna build Android, firma, pubblicazione o modifica alla pipeline.
