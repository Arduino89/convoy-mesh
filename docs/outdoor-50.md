# Outdoor +50 · prove di affidabilità

La [PR #10](https://github.com/Arduino89/convoy-mesh/pull/10) raccoglie i risultati. La base è il [sorgente +49](https://github.com/Arduino89/convoy-mesh/commit/b292a7e79a1246bf8bde92a3204d24f366152966) della [Candidate](https://github.com/Arduino89/convoy-mesh/actions/runs/50889581812/attempts/2) poi [firmata](https://github.com/Arduino89/convoy-mesh/actions/runs/50980136997). Il ramo `candidate/outdoor-50` resta isolato dalla procedura di consegna.

## Perimetro e metodo

Enterprise `323bdd89ee7caf081224ff45d40505fbc4498fec`, profilo `convoy_ledger_p9_field_readiness`. EXECUTION e VALIDATION READY/CONTROLLED, senza rilievi. Impronte dei contesti `5012b23cf86ed6678d02aafdcea61469b3e2c3e13f05890a688e9356e5c08df6` e `a280fcc9f68bff697127a263ddc3a1121d410f2ea3c806888596ec0c72bfe8f9`. Principio 11 applicato partendo da evidenze e controlli esistenti, riuso della sessione P9 e interventi locali nei soli punti in cui le prove riproducono il problema. Nessun servizio aggiuntivo o nuovo potere di gestione del gruppo.

## 1 · Perdita del proprietario Wi-Fi Direct

**Evidenza di campo.** Lettura aggregata PostHog EU del progetto 330212 per la +49 al 23 dicembre. Tre sessioni su tre installazioni, 145 finestre di 15 s, tre riepiloghi finali. Le sessioni non contengono una corrispondenza verificabile con i nomi dei telefoni. L'indicatore di connessione attesta almeno una presenza. La visibilità reciproca di tutti e tre proviene dal collaudo umano.

| Sequenza nelle finestre del 22 dicembre (UTC) | Evidenza |
|---|---|
| 15:35:24 circa | Tre sessioni con collegamento attivo |
| 15:38:26 | Una sessione registra Stop e perdita del collegamento |
| 15:38:38–39 | Entrambe le altre registrano perdita del socket e ricerca |
| 15:38:53–54 | Entrambe scadono e creano un gruppo |
| 15:39:23–39 | Nuove scadenze e due nuove creazioni |
| Fino ai due Stop | Nessuna chiamata al peer, ricezione o nuova autenticazione osservata |

Il dato spiega quali tentativi sono avvenuti. Non consente di attribuire la perdita iniziale a un particolare componente Android o di dedurre la distanza fra i telefoni.

**Riproduzione.** Tre controller Flutter, P9 Kotlin e adapter Android reali su JVM, TCP in loopback, radio, archivio, servizio di primo piano e punti di posizione simulati. Ammissioni sequenziali con verifica bilaterale, due peer verificati e due posizioni per istanza prima della perdita. Sulla +49, forzando la stessa scelta casuale di ricerca dopo lo Stop, in 7,125 s entrambi i client cercano, nessuno chiama. Anche il test di rilascio fallisce, con una sola richiesta di pulizia su due attese.

**Causa e correzione.** Il recupero dei ruoli della +49 era limitato a due iscritti. Nel trio i due client sceglievano indipendentemente. Ora il collegamento interno già autenticato dà a ciascun superstite un ruolo complementare per il primo tentativo. Il proprietario precedente cerca il nuovo gruppo. L'ordine dipende dalle chiavi del singolo gruppo e non assegna diritti di invito. Il ritorno a tre presenze verificate azzera l'attesa accumulata. La pulizia mantiene la seconda verifica sullo stesso identificatore e il blocco se il rilascio resta incerto.

**Secondo cambio rapido.** Due prove intermedie superavano 7,1 s perché l'attesa di ricerca sopravviveva alla ricomposizione del trio. Inoltre due client simultanei potevano richiedere una seconda scansione. Il nuovo proprietario conserva al massimo un messaggio iniziale valido del secondo socket durante la verifica del primo, solo per il rientro noto a tre. Vale il termine della prima autenticazione. Dati ulteriori prima del turno, Stop o fine del contatto chiudono il socket in attesa. Nessuna seconda sessione P9 viene aperta in anticipo.

I test che ascoltano sulla porta 41072 vanno eseguiti in sequenza. Un'esecuzione concorrente è stata esclusa perché riceveva i frame dell'altro banco. Il simulatore può trattenere intenzionalmente la risposta di Android a `connectPeer` fino a Stop. Si misurano il collegamento e le posizioni entro limiti indipendenti dalla risposta dell'ActionListener.

**Esito dopo le correzioni.** 36/36 test Flutter del controller, 24/24 JVM (adapter, sessione e pulizia), 6/6 integrazioni P9 Kotlin. Verifiche permanenti in `shared_outing_controller_test.dart` e `SharedOutingIntegrationTest.kt`. Analyzer mirato senza rilievi.

| Banco con TCP locale | Prove riuscite | Risultato |
|---|---:|---|
| Stop e ritiro esplicito del fondatore, casualità forzata uguale (due ricerche o due creazioni) | 4/4 | Una ricerca, una creazione, due posizioni reciprocamente verificate |
| Perdita radio, ritorno a tre con proprietario diverso, poi Stop o ritiro di quest'ultimo | 2/2 | Anche il fondatore rientra come client |
| Come sopra con tentativi simultanei e precedente proprietario predisposto a creare di nuovo | 2/2 | Una sola ricerca dei due ex client per il cambio di proprietario |

Sul banco, dall'ultimo distacco al nuovo collegamento 2,114–3,447 s, alle posizioni reciproche 2,132–3,469 s. Nessun nuovo SAS, tutte le radio simulate rilasciate a fine prova. I limiti di 7,1 s per il contatto e 11,5 s successivi per entrambe le posizioni sono controlli di regressione del banco. Su Android incidono i tempi di rilevamento della perdita, i permessi, la negoziazione, la raggiungibilità radio e l'eventuale richiesta del sistema operativo.

## 2 · Ingresso del terzo e tentativi di riconnessione

La sessione +49 più interessata dalle ricerche ripetute riporta un recupero di 433.422 ms. Questo intervallo può comprendere un'attesa umana. Nei dati storici manca il tipo di contatto, quindi non si può attribuirlo interamente al Wi-Fi. Il codice e i test isolano tre problemi riproducibili.

| Riproduzione prima della modifica | Intervento verificato |
|---|---|
| Il proprietario di una coppia apre un invito e il primo collegamento viene chiuso. | Se la coppia è verificata e il proprietario dispone del secondo socket, si aggiorna solo l'annuncio DNS-SD. Il primo collegamento resta attivo. L'ospite deve superare la doppia conferma. |
| Due membri ripristinano l'uscita e possono scegliere entrambi di creare o di cercare. | Per il primo tentativo si usa l'ordine reciproco dei due iscritti attivi nel registro locale. In caso di insuccesso resta la ricerca a intervalli variabili. Il ritiro e i registri più grandi non attivano questa scelta. |
| Android risponde BUSY dopo la perdita del proprietario. Il nuovo proprietario rinuncia al suo ruolo e non si ricompone una coppia entro 7,165 s. | Un solo nuovo tentativo rapido nel tempo residuo dopo la pulizia confermata, conservando il ruolo e la modalità privata. Un nuovo abbinamento richiede comunque la scoperta del codice corrispondente. |

**Verifiche sul banco.** 39/39 Flutter del controller, 25/25 JVM e 8/8 integrazioni P9 Kotlin. Analyzer mirato senza rilievi. Nelle prove con tre istanze il gruppo accetta il terzo membro senza nuova acquisizione radio sui due già collegati. La coppia continua a scambiarsi le posizioni mentre si attende la seconda conferma. Provati sia l'abbandono sia la scadenza completa a 60 s. Il tentativo successivo richiede entrambe le conferme. L'adapter rifiuta codice errato, gruppo, sessione o ruolo diversi e ripristina l'annuncio privato. Se il ripristino resta incerto, la sessione viene rilasciata.

Il percorso con invito senza disconnessione riguarda il proprietario radio con un posto libero. Per l'invito da un client o con entrambi i posti occupati rimane la transizione della +49. Controllare sul campo entrambe le direzioni e la compatibilità dei produttori con il cambio di annuncio a gruppo formato.

**Regressione della +49.** 20/20 primi ingressi con ruoli invertiti e callback in ordine variabile, due ulteriori casi BUSY di ingresso, 13/13 riconnessioni di coppia senza nuovo SAS (mediana 3,056 s, massimo 3,438 s). Due prove aggiuntive con BUSY sia in creazione sia in chiamata dopo la perdita del proprietario, 2,113 e 3,155 s al nuovo collegamento. Tutti i tempi sono di loopback con approvazioni simulate.

Ripetuti anche gli otto scenari del blocco 1 dopo la modifica agli inviti. Tutti superati con primo collegamento mantenuto fino al distacco esplicito, terzo ingresso simulato in 0,336–0,808 s e posizioni dei superstiti ripristinate in 2,136–3,265 s.
