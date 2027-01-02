# B6-R2 · Avvii concorrenti sullo stesso controller

[Mandato Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8211752026) · [controesempi Work](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8202026456) · [delta](fix.patch) · [test](isolation_test.dart) · [ricevuta](bench.txt)

**PASS_SCOPED del produttore su host.** Sei fallimenti riprodotti su B6 + R1, poi risolti sullo stesso banco. I quattro percorsi R1 rimangono verdi. Resta da fare la revisione indipendente del solo delta R2. B6 OPEN, RF_UNVERIFIED, +55 HOLD.

## Base verificata

La PR è documentale. Il suo genitore `82f2a2d1b05ee7b1d829da6cd4a31cdbb56675d7` contiene ancora l'app +46. Il [replay](replay.sh) usa un worktree separato della [+54](https://github.com/Arduino89/convoy-mesh/commit/0211d69415c87ea210d38f5401e336541ff8e6f4) e verifica gli alberi Git a ogni passaggio.

| Stato della prova | Albero completo |
|---|---|
| +54 distribuita, sorgente `0211d69415c87ea210d38f5401e336541ff8e6f4` | `2ede813f8284ded231a8ce859e401f5e227212ae` |
| dopo [B6](../startup.patch) | `e9cd9717161153e1bc342bc262baeaf8a4657fa2` |
| dopo [R1](../r1/fix.patch), prima di R2 | `e2c28d558fc4b507dc2a988e0a390f66050c3140` |
| dopo R2, proposta cumulativa | `a55b39c5b9a2653c34cccf0e0d8fdf2b5c0850a4` |

Solo `ConvoyMeshApp/lib/ledger/shared_outing_controller.dart` cambia tra gli ultimi due alberi. L'albero app proposto è `e51a1405f26bfa0cd200bfdf8ad827885f0e5489`. Questi sono alberi locali ricostruibili, non nuove revisioni di release.

## Cosa falliva e cosa cambia

1. `start` controllava la generazione prima di `_apply`. La notifica del cambiamento di nome può richiamare Stop dentro `_apply`. Al ritorno, `start` installava ancora ascoltatore e timer. Lo Stop del tentativo successivo usava la presenza di un timer attivo per decidere se campionare il registro. Così un rifiuto poteva ereditare il gruppo precedente. R2 ricontrolla generazione e stato di `dispose` all'ingresso in coda, alla risposta e dopo `_apply`. Il campionamento è attribuito alla generazione effettivamente avviata. Il timer verifica il proprietario prima del pulse e di nuovo prima del campione.
2. La coda serializzava le chiamate native. Restavano sovrapponibili la conclusione della finestra di A e l'avvio di B. Il ramo di errore di A poteva contare l'errore, fermare B e rilanciare al chiamante un errore ormai superato. R2 rende inerte anche la risposta negativa di un avvio già annullato. Un errore del tentativo corrente continua a raggiungere il chiamante. Il nuovo avvio aspetta la conclusione di Stop, inclusi `finish`, finestra finale e notifica. Un ulteriore Stop invalida anche chi era in attesa.
3. Una copia della mappa richiesta prima dell'avvio poteva registrare `viewError` nella finestra successiva. Le risposte superate vengono scartate. Se la proiezione è ancora visibile può essere richiesta di nuovo per lo stato corrente. Solo la generazione che sta campionando può conteggiare quell'errore.

## Controprove sullo stesso oggetto

Ogni riga parte da una copia indipendente del medesimo stato sintetico a 20 uscite. Il banco usa il controller Dart, P9 locale, il bridge JVM e SQLite di R1. Il test ritarda la **consegna** della risposta MethodChannel già prodotta dal bridge. Solo il timer periodico da 15 s usa l'orologio virtuale Flutter. Le chiamate al bridge e al database procedono in tempo reale. Il banco rileva i timer attivi e la presenza di un ascoltatore prima di avanzare di 15 s, poi conta le invocazioni di `runtimePulse`. Verifica anche che a fine caso non rimanga alcun timer periodico da 15 s. I casi rossi devono fallire l'asserzione di isolamento prevista e mostrare il sintomo specifico.

| Caso | Prima | Con R2 |
|---|---|---|
| `stop` · Stop dal listener di ripresa, poi creazione a registro pieno | A +15 s un timer, un pulse e un ascoltatore. Rifiuto con gruppo e conteggi precedenti | Tutti e tre assenti. Rifiuto isolato. Righe e punti uguali prima e dopo la creazione rifiutata |
| `late-error` · A rifiutato per capienza, Stop, B ripresa, rilascio errore A | Errore al chiamante, B inattivo | B attivo con nome presente e membro valido. Solo B produce un pulse e due finestre associate, periodica e finale. Zero errori attribuiti |
| `late-success` · ripresa A, Stop, creazione B con errore di lettura | Un'unica sessione, manca l'errore di B | Due sessioni, chiusura di A e rifiuto isolato di B |
| `cancel` · come `late-error` con secondo Stop prima della risposta | Due avvii nativi, uscita non più ripristinabile | Un solo avvio nativo. B annullato, azione di ripresa conservata |
| `dispose` · chiamata in microtask dalla notifica | Timer, pulse e ascoltatore residui | Nessuno dei tre |
| `view` · risposta di mappa precedente al nuovo avvio | `viewError` nel rifiuto | Nessun errore di mappa nel rifiuto |

Per ogni rifiuto atteso, il test richiede un solo `start`, un solo `startError` e un solo `stop` nella finestra. Controlla in memoria l'ordine dei marcatori di modalità, errore e Stop, l'assenza del gruppo negli eventi di quella sessione e l'assenza di `stored`, `verified`, `projected` e `vertices`. Il caso con risposta positiva tardiva inietta il guasto alla lettura del conteggio con il marcatore di R1 e ne verifica il consumo. Il caso mappa inietta un errore del canale dopo la lettura. Nessuna associazione, traccia o identità reale è necessaria.

## Controlli conservati

- [Quattro casi R1 invariati](../r1/controller_test.dart) su ripresa e consegna del ritiro, ciascuna con registro pieno e con lettura fallita. Dopo il rifiuto, stesso controller, pannello azionabile, BLOB delle uscite e dei punti invariati, consenso invariato, nessuna identità aggiunta, nessuna radio o trasmissione diagnostica. Il confronto riguarda il rifiuto, prima delle successive azioni intenzionali.
- La ripresa mantiene l'identità. Il ritiro arriva al peer locale, la conferma è elaborata e alla riapertura il ritiro non risulta più pendente. Nessuna nuova approvazione in questi due percorsi. Un ingresso successivo esplicito richiede ancora SAS e cambia identità mantenendo invariate le altre 19 righe. Restano 20 uscite.
- [Avvio B6](../startup_test.dart) e otto controlli selezionati del controller su Stop, ritiro, ruolo di ripresa, P9 e visibilità della mappa. Analisi Dart limitata al controller e ai tre test del banco. Nessuna suite generale.

**Come leggere la ricevuta.** `resumable` è rilevato a fine scenario. Lo Stop esplicito di una ripresa già accettata dal bridge termina quell'uscita. Il caso `cancel` verifica invece che un avvio ancora in attesa, annullato prima del bridge, lasci disponibile la ripresa. `Bactive` è il controllo positivo prima dello Stop conclusivo. `tagged`, `oldCounts` e `staleView` riguardano le finestre di errore. L'assenza di tale finestra quando era dovuta fa fallire la prova anche se i tre indicatori sono falsi.

**Osservazione separata.** Zero rifiuti di `closeLink` nei sei scenari di isolamento sia prima che dopo. Sui contatti già aperti dei quattro controlli R1 se ne osservano otto intercettati, contro sette nella [ricevuta precedente](../r1/bench.txt). La differenza è un secondo rifiuto dopo la ripresa nel caso di lettura fallita. La preparazione comune del registro ne registra uno separato. Il banco conferma il rilascio del controller e la persistenza finale del ritiro. Non dimostra il successo di ogni chiamata nativa intermedia né la causa della variazione di un'unità. Nessuna modifica al percorso di rilascio del contatto.

## Riproduzione e limiti

Dalla radice del checkout documentale, con la sorgente +54 già disponibile, cache Flutter bloccata e prerequisiti [R1](../r1/README.md) (`FLUTTER_ROOT`, `ANDROID_HOME`, `KIT`, Java, SQLite e Python), eseguire `bash docs/outdoor-54/b6/r2/replay.sh`. Il banco riusa [preparazione](../r1/prepare.sh) e [stato iniziale](../r1/seed_test.dart) senza modifiche. `CASE=p0Rotation` serve solo alla scelta guidata del ruolo di ripiego del membro ritirato. Nessuna ricevuta di ritiro sintetizzata. La [ricevuta](bench.txt) contiene esiti aggregati e impronte verificabili.

La concorrenza è forzata all'API del controller. Il test riproduce le chiamate di pulizia del chiamante, senza eseguire l'intero flusso Android, i dialoghi dei permessi o il blocco `_busy` dell'interfaccia. Non stima la frequenza su telefono e non attribuisce a queste corse gli episodi radio sul campo. Nessun emulatore, telefono, accesso PostHog, CI, APK, firma, pubblicazione o merge. La registrazione P9 è locale, con Internet simulato assente e un mittente spia mai invocato.

**Prossimo gate** — revisione indipendente Work del solo delta R2. Restano separate la decisione sulla capienza e l'eventuale diagnostica radio bilaterale da autorizzare.
