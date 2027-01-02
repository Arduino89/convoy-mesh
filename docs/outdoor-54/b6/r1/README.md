# B6-R1 · Azioni disponibili dopo una creazione rifiutata

[Mandato Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8198579578) · [review Work](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8197453940) · [delta R1](fix.patch) · [prove e SHA-256](bench.txt) · [riproduzione](replay.sh)

**PASS_SCOPED del produttore sul banco locale.** Sulla proposta B6 il rifiuto per capienza nascondeva l'azione precedente. L'errore di lettura conservava l'azione ma attribuiva il tentativo al gruppo precedente. Con il delta R1 la stessa istanza conserva l'azione, che si può scegliere nel pannello ed eseguire. Resta il limite di 20 uscite. B6 aperto, +55 sospesa.

## Risultati sullo stesso controller

| Stato ripristinato | Rifiuto di `create` | B6 prima di R1 | B6 + R1 dopo il tocco |
|---|---|---|---|
| Membro attivo | Archivio pieno | Ripresa scomparsa | Ripresa, coppia autenticata e storico presente |
| Membro attivo | Eccezione di lettura | Ripresa visibile, vecchio gruppo e contatori su P9 | Ripresa della stessa coppia senza falsa attribuzione |
| Ritiro pendente | Archivio pieno | Consegna scomparsa | Ritiro ricevuto, confermato e non più pendente alla riapertura |
| Ritiro pendente | Eccezione di lettura | Consegna visibile, vecchio gruppo e contatori su P9 | Stessa conferma persistente senza falsa attribuzione |

Le quattro prove falliscono sull'asserzione prevista prima del delta e passano dopo. Il [test](controller_test.dart) usa una sola chiamata `latest` sul controller in prova. Mostra il vero `chooseOuting` prima e dopo il rifiuto e aziona la voce disponibile. Non interpone un nuovo ripristino o un cambio di controller. Il controllo finale del ritiro riapre il registro con una JVM separata **solo dopo** la conferma.

- [Preparazione](seed_test.dart) con il banco SQL field50, 19 creazioni e Stop, un'ammissione bilaterale come ventesima uscita e punti sintetici persistenti. Si copia il registro mentre la coppia è attiva, come in `seed49_test.dart`. Ogni caso riparte da una copia privata. Nei casi di ritiro, un processo di preparazione esegue il ritiro isolato prima del ripristino in prova. Nessuna riga inserita a mano.
- Per il guasto, [il doppio SQL di test](prepare.sh) solleva una singola eccezione sul conteggio delle uscite prima del confronto con 20. La prova verifica il consumo del marcatore e il codice generico senza dettaglio. Solo il rifiuto per capienza restituisce `JOURNAL_FULL`. Sono reali il flusso di errore nel bridge e la propagazione nel controller. È simulata l'eccezione del driver.
- Per ogni rifiuto si verificano l'uguaglianza byte per byte dei BLOB delle uscite e dei punti, l'invarianza del file di consenso diagnostico e del numero di identità, zero attività radio, nessun invio, nessuna nuova ammissione. Si controllano un solo `finish` e l'idempotenza di Stop anche dopo `failedStartup`. L'invarianza dei BLOB include le autorizzazioni memorizzate. La successiva consegna intenzionale del ritiro aggiorna il registro come previsto.
- P9 è attivo solo nella copia locale con dati sintetici, Internet dichiarato indisponibile e mittente sostituito da una spia. Zero chiamate al mittente, nessuna richiesta a PostHog. Nel rifiuto rimangono una sola finestra locale con `startError` e `stop` e un solo riepilogo. Nessuna associazione al vecchio gruppo negli eventi, nessun contatore del suo storico. Il controllo positivo verifica che la ripresa riuscita conservi la sua associazione. La normale sincronizzazione consentita quando torna la rete non è oggetto della prova.
- La ripresa mantiene l'identità. Per il ritiro si verifica la ricevuta generata dall'altro partecipante, l'elaborazione sul mittente, l'uscita automatica dal contatto e la persistenza della conferma. Nessuna nuova approvazione per queste due azioni. Si guida soltanto la scelta complementare del ruolo di ripiego per il membro ritirato tramite il banco P0. I messaggi di protocollo e la ricevuta passano sul trasporto locale. Nessuna ricevuta iniettata.
- Dopo ripresa e Stop nel caso di capienza, ingresso esplicito nello stesso gruppo con nuova conferma SAS bilaterale. Lo scope resta lo stesso e l’ammissione genera una nuova identità locale. Totale fermo a 20, le altre 19 righe restano identiche. Il vincolo di zero nuove identità vale durante il rifiuto e il recupero, prima di questa distinta ammissione.

## Causa e delta

Quando `start` viene rifiutato, il bridge non ha adottato il nuovo token. `finish` non finalizza il vecchio membro ma restituisce comunque la replica corrente. Il controller applica quella risposta. Con [la proposta B6](../startup.patch) il ramo pieno azzerava la replica per evitare un'associazione errata. Di conseguenza il pannello perdeva l'azione. Se la lettura sollevava un'eccezione prima dell'azzeramento, la replica era ancora presente e il campionamento finale esportava nella finestra locale il vecchio scope e i conteggi della vecchia uscita.

[La correzione](fix.patch) tocca due file. Il bridge mantiene la replica precedente sul rifiuto. Il controller verifica prima della cancellazione se è partito il campionamento periodico, attivato soltanto dopo avere applicato la risposta di avvio riuscita. Se manca, chiude la finestra diagnostica senza scope né campionamento del registro. Resta invariato il percorso di Stop, inclusi rilascio, controllo del token e `finish`. Nessuna nuova proprietà telemetrica o modifica a firma, autorizzazioni, revoche o policy di conservazione.

## Provenienza e limiti

`bash docs/outdoor-54/b6/r1/replay.sh` usa un checkout separato con le cache offline e i [prerequisiti B6](../README.md#riproduzione). Applicare nell'ordine `startup.patch` e `r1/fix.patch`. I tree sono controllati dallo script. Non usare l'app +46 del ramo documentale.

| Passo | SHA Git |
|---|---|
| Sorgente distribuita +54 | `0211d69415c87ea210d38f5401e336541ff8e6f4` |
| Tree della proposta B6 già revisionata | `e9cd9717161153e1bc342bc262baeaf8a4657fa2` |
| Tree dopo il solo delta R1 | `e2c28d558fc4b507dc2a988e0a390f66050c3140` |
| Sottoalbero app dopo R1 | `437121aa9c4f2011beb65de1d478790cf96d7e1a` |

**Eseguiti** i quattro casi prima e dopo, lo [startup B6 originale](../startup_test.dart) con la patch corretta e otto controlli Flutter selezionati su Stop, ripresa, ritiro, P9 e messaggio locale. Analisi Dart mirata. Il banco usa SQLite, JVM, controller, widget e protocolli applicativi con servizi Android, identità di prova e radio simulati.

**Nota su Stop.** Durante la chiusura di contatti già aperti il banco registra anche il rifiuto di `closeLink`, presente già prima di R1. Il controller invalida la generazione e intercetta questa eccezione in `_releaseContact`. Il rifiuto di creazione non apre alcun contatto. Il test richiede il rilascio del controller e controlla la persistenza finale del ritiro. Non conclude che tutte le chiamate intermedie a livello nativo abbiano avuto successo. I due casi rossi con ritiro lo osservano durante la preparazione. Dopo il delta si osservano i medesimi due rifiuti e altri cinque nelle azioni che prima il test non poteva completare (due riprese, due consegne e un ingresso). I totali non sono confrontabili a parità di contatti. Questo percorso non è stato modificato.

**Solo letti** il wrapper completo di avvio e le condizioni del runtime Android. Nessuna attestazione di KeyStore fisico, FGS, GPS, trasmissione RF o prestazioni su telefono. Non sono state rilanciate le suite complete, la diagnosi radio o la CI. Nessuna nuova APK, firma, pubblicazione o modifica al sito.

**Prossimo gate — review indipendente Work del solo delta R1.** La capienza resta una decisione separata di Cama. Le alternative da valutare sono una gestione esplicita delle sole uscite terminate con backup verificato e tutela di diritti e ritiri pendenti, oppure una soglia diversa giustificata da misure di spazio e tempi. Nessuna delle due è stata implementata. La diagnostica radio resta sospesa.
