# Outdoor +55 · GPS preview dopo LAB e Home

[Mandato PR #10](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8235933718) · [Scheda +55](../README.md) · [Esiti riproducibili](bench.txt)

## Cosa prova la Candidate

[52846406386/1, Release 163592743498](https://github.com/Arduino89/convoy-mesh/actions/runs/52846406386/job/163592743498), controllo `b82b593b3b3900f003a167f4cca64cd71ab12aea`, sorgente `7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa`. Riusati suite 587/587, analyzer, build universale e Kotlin. [Invite 163592743868](https://github.com/Arduino89/convoy-mesh/actions/runs/52846406386/job/163592743868) riuscito per quel run soltanto. Il wrapper usa `candidate-source/tools/android_smoke.sh`. L'app +46 del ramo di controllo è estranea alla prova.

Il log conferma il controllo iniziale di almeno un permesso localizzazione, LAB con Posizione spenta, Home e ritorno senza foreground service. Registra i tap Mappa (160,581) e preview (101,392). Alle 21:57:21 UTC del 30 dicembre, fallisce l'asserzione alla riga 466 dopo il controllo SHA/versione. Quindi nel file letto mancava un `gps.fix` con `fresh` vero. Il job documenta i comandi impartiti, non il numero di callback. Il JSONL di quel tentativo non è disponibile. Anche con `continue-on-error` lo smoke è fallito, il classificatore ha escluso il recupero per mancanza di prova di perdita ADB. Nessun sigillo, artifact o ricevuta.

[+54, 52390837587/1, Release 162054661713](https://github.com/Arduino89/convoy-mesh/actions/runs/52390837587/job/162054661713) aveva superato preview e promozione con una sola richiesta e nessuna traccia anticipata. Rispetto a `0211d69415c87ea210d38f5401e336541ff8e6f4` coincidono gli oggetti Git di smoke, mappa, servizio, stimatore, recorder e lock. In `main.dart` il delta riguarda il messaggio JOURNAL_FULL nel ramo d'errore dell'avvio uscita, successivo al punto rosso.

## Prove host sui due sorgenti

- [Widget](gps_preview_widget_test.dart) con AppShell e componenti reali, font inclusi, schermo logico 320×640, DPR 1, margini verticali 24 px. Simulati permessi, ciclo di vita, servizi nativi, radio e provider. Si parte con preacquisizione, si spegne Posizione, si entra nel LAB e si verifica il distacco del listener, poi riattivazione, pausa/ripresa, ritorno, Vicini, Test log, Mappa, preview. Tap alle coordinate del job sui widget verificati, inclusa la richiesta permesso della mappa. Una sola nuova richiesta, registrazione su disco ancora attiva, nessuna uscita, FGS o traccia negli snapshot. Il timer del recorder avanza con il widget, le misure usano l'orologio reale. Con quattro consegne distanziate di almeno 5 s i valori `fresh` sono 0/0/1/1. Con le stesse quattro in meno di 8 s sono 0/0/0/0. Non si deduce la geometria di un altro schermo o il dispatch Android da questa prova.
- [Servizio e recorder](gps_preview_record_test.dart) con Geolocator simulato, file temporaneo reale e orologio controllato. Cinque casi. Promozione calda senza seconda richiesta, abilitazione tardiva, silenzio, dati vecchi di 16 s, confine 7/8 s. Nel caso statico servono almeno tre misure coerenti su almeno 8 s. Al terzo campione l'estimatore può già essere pronto mentre il file, prima del flush, mostra ancora due righe. Dopo il flush compare il terzo. Un flush senza nuova misura non trasforma due `acquiring` in un fix fresco.
- [Replay dello script](smoke_host.py) estrae funzioni e percorso originale dalla sessione diagnostica fino all'asserzione inclusa. ADB, XML, clock e invii sono simulati. I dati dei fix sono una proiezione a sei campi del test Flutter, con mutazioni esplicite per i negativi. I nodi XML del doppio verificano il flusso di controllo, la prova dei tap è nel widget. Nessun accesso al telefono.

## Difetto di sincronizzazione riprodotto

`_MapPageState._locate` attende il permesso. `_startInternal` controlla attività, autorizzazione e servizio. `_reconcilePositionStream` scrive `gps.position_request` prima di sottoscrivere lo stream. Il comando di tap può quindi terminare prima della richiesta. Su API 35 geolocator_android 5.2.1 chiede intervallo minimo 5 s e il client Fused controlla anche le impostazioni in modo asincrono. Una richiesta Dart non garantisce l'iscrizione Android e un comando accettato non garantisce una consegna.

Controesempio deterministico con abilitazione a +6 s e richiesta visibile a +7 s, rispetto al tap. Lo script originale inietta a 0/5/10/15 s. Le prime due misure non sono ricevute. Le altre due restano `acquiring` e si riproduce `Preview did not acquire a real provider fix`. Lo stesso accade sullo script +54. Questo dimostra una finestra di errore dello smoke. Non ricostruisce i tempi mancanti della Candidate.

## Controllo indipendente API 35 sul genitore

Banco esterno di CM_Work1 [52850625930/1, job 163607069111](https://github.com/Arduino89/convoy-mesh/actions/runs/52850625930/job/163607069111) su `7a3e1f78…` con profilo `private-p9-cloud-off`, commit di controllo `9d2515784273cf5fbb20467aa6ee3569431ee67e`. Prefisso originale fino all'asserzione, osservazioni aggiuntive durante le pause, exit 0. Due controlli LAB superati, fine ed enabled veri alla verifica del banco, quattro comandi accettati. Tempi dal marcatore dopo il tap in ms e conteggi cumulativi visibili nelle letture asincrone:

| Lettura | Invio ms | Richieste | Fix | Freschi | Ready |
|---|---:|---:|---:|---:|---:|
| Test log | – | 0 | 0 | 0 | 0 |
| 1 | 6 | 0 | 0 | 0 | 0 |
| 2 | 5013 | 1 | 1 | 0 | 0 |
| 3 | 10021 | 1 | 2 | 0 | 0 |
| 4 | 15028 | 1 | 3 | 1 | 1 |
| Preview e lettura tardiva | – | 1 | 4 | 2 | 2 |

Nessun errore di stream o Stop nei campioni. La prima lettura senza richiesta è compatibile anche con il buffer. Il successo esclude un fallimento sistematico nelle condizioni del controllo. Non identifica la causa storica né prova il profilo EU, lo smoke completo o la patch.

## Delta da verificare

[`e4c0c1180edacc68e1e7bb5b409873008a500a7d`](https://github.com/Arduino89/convoy-mesh/commit/e4c0c1180edacc68e1e7bb5b409873008a500a7d) ha come unico genitore `7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa`. [Patch](preview.patch) su `tools/android_smoke.sh` soltanto. Verificati albero e delta tramite API GitHub e fetch Git diretto. App, versione, workflow, request e profili invariati.

- Nel percorso Outdoor Release condiviso, prima delle quattro iniezioni, si attende sul file già acquisito una richiesta di preview successiva alla lettura Vicini. Si applica un budget di 10 s con timeout ADB residuo. Se manca la richiesta si fallisce senza iniezioni. La preacquisizione al primo piano è interrotta all'apertura LAB (`main.dart`, riga 312). Gli altri percorsi non ricevono questo vincolo.
- Il controllo riconosce il prefisso dello stesso log, indici progressivi, una sola sessione aperta, una sola richiesta senza traccia e precedente ai fix. I contatori stampati non includono coordinate, timestamp, identità o testo degli errori. Le quattro iniezioni a 5 s, le asserzioni di freschezza, assenza di traccia e servizio, la promozione con `fresh` e `gps_ready` e il limite del recorder restano invariati. Nessun recupero automatico o invio aggiuntivo.
- Nel replay tardivo gli istanti diventano 7/12/17/22 s. Quattro consegne e due fix freschi. Tre consegne regolari su quattro bastano. Mancanza di richiesta, stream silente, soli fix scaduti, traccia precoce, richiesta con registrazione o doppia, Stop e cambio sessione falliscono. Il banco modella il tempo e il flush. Non garantisce le consegne Fused successive alla richiesta Dart.

## Riproduzione e limite

Su un clone locale che contiene gli oggetti +54, +55 e la scheda, con Flutter 3.47.4, Dart 3.13.3, font e pacchetti già in cache, eseguire dalla radice:

```bash
bash docs/outdoor-55/gps/replay.sh
```

Il replay estrae due copie temporanee, controlla il blob iniziale, usa `pub get --offline --enforce-lockfile` e la binding Flutter con HTTP bloccato. Esegue analyzer dei due file, servizio, UI in due processi separati e replay rosso/verde. Controlla applicazione, blob finale e reversibilità. Le righe `exit 1` dei controesempi sono attese e verificate. Rimuove le sole copie temporanee. Per la regressione aggiuntiva già eseguita, da `ConvoyMeshApp` sull'app identica con le dipendenze disponibili:

```bash
flutter --no-version-check test --no-pub -r expanded test/location_service_contract_test.dart test/diagnostic_recorder_test.dart test/gps_pedestrian_filter_test.dart
```

**Gate lasciato a CM_Work1** · Controllo isolato Android sul delta e review indipendente. Il banco del produttore dispone del client ADB, senza emulatore, immagine API 35 o KVM. Restano aperti l'attribuzione puntuale della run storica e il comportamento Android della correzione. Nessun difetto applicativo dimostrato. Candidate e firma ferme. Nessuna prova fisica, ingestione, distribuzione o merge. Nessun cambio a +54, B6 o stato RF.
