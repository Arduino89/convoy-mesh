# Outdoor +50 · prove di affidabilità

**Stato della candidata** · [Risultati cumulativi](#12--verifica-conclusiva-e-confini-della-prova) · [Scheda di collaudo a tre](outdoor-50/collaudo.md) · [Rientro dei due superstiti](#1--perdita-del-proprietario-wi-fi-direct) · [Primo aggancio](#3b--primo-aggancio-e-prima-posizione-utilizzabile) · [Nomi e privacy](#4--nomi-dei-partecipanti)

Le sezioni 1–11 documentano le prove eseguite su ciascun checkpoint, inclusi i difetti trovati dopo un primo risultato positivo. La sezione 12 raccoglie la verifica del codice finale. Le osservazioni sui telefoni provengono dal collaudo della +49. I risultati della +50 sono misure di banco.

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

**Controllo della sequenza.** [Interrogazione aggregata rieseguita in lettura](outdoor-50/lettura-49.sql) sul [progetto EU 330212](https://eu.posthog.com/project/330212). Le fasi contengono 130 finestre prima dello Stop, una allo Stop, due con perdita del socket e 12 successive. In ciascuna fase il numero di UUID distinti coincide con quello delle righe. Le due finestre di perdita comprendono ancora cinque ricezioni. Non si può stabilire se siano precedenti o successive al distacco all'interno di quei 15 s. Le 12 successive, dalle 15:38:53 alle 15:40:07 UTC, contengono quattro creazioni, quattro segnalazioni di gruppo formato e cinque scadenze. Nessuna riga espone una chiamata, una nuova connessione o una ricezione in quest'ultima fase. I valori assenti descrivono ciò che manca nei contatori registrati. I dati non consentono di attribuire la perdita iniziale a un particolare componente Android o di dedurre la distanza fra i telefoni.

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

## 3a · Movimento apparente e passo molto lento

Le sessioni +49 riportano rispettivamente 118, 139 e 38 campioni GPS, 116, 126 e 38 callback con stima ancora fresca, 1, 19 e nessuna cattura osservata. Una chiamata a `capture` non equivale a una distanza percorsa. La prima finestra con una stima fresca termina circa 30, 45 e 15 s dopo l'avvio. Sono estremi di finestre aggregate, non tempi di primo fix GNSS né identificazioni dei telefoni. La causa esatta della prova fisica resta da misurare.

**Riproduzione sul servizio.** La +49 non usava velocità e incertezza della velocità già disponibili nel flusso Android. L'accelerazione ripetuta di un telefono maneggiato poteva sbloccare anche coordinate oscillanti. Una deriva coerente poteva superare la prova GPS. Viceversa una passeggiata a 0,3 m/s con accuratezza dichiarata di 10 m non copre 15 m nella finestra di 20 s. Cinque nuovi casi su `LocationFusionService` fallivano sulla base, uno di deriva e quattro di cammino.

**Correzione.** Due osservazioni con tempi sorgente distinti e velocità attendibile possono corroborare la quiete o un passo vicino. L'incertezza assente o nulla resta ignota. La sola accelerazione ripetuta non autorizza lo spostamento. Lo stimatore confronta più passi e la progressione della posizione rispetto al punto tenuto, anche se il moto tra singole letture è inferiore al rumore. Rimangono il limite di 26 campioni, i vincoli di freschezza, i segmenti e la distanza minima per scrivere il registro. Una misura incompatibile non ringiovanisce il punto. Una deriva prolungata contraddetta dalla velocità di quiete può quindi rendere temporaneamente indisponibile la posizione. Nessun nuovo sensore, richiesta al provider o invio di velocità.

**Prove sintetiche.** 138 test Flutter, inclusi il servizio con uscita P9, la regressione di 30 minuti da fermo e le cadenze irregolari. Una variante troppo permissiva è stata scartata proprio perché falliva la prova di 30 minuti. Con `dart tool/pedestrian_candidate_probe.dart` restano invariate 31 serie su 33. A 0,3 m/s senza IMU, errore massimo durante freschezza da 24 a 4,5 m e proposte di vertice da 0 a 21. Con telefono maneggiato e salto singolo di 20 m si passa da una proposta a zero. Il filtro del servizio applica ancora la propria distanza minima ai vertici proposti.

Due ulteriori serie sintetiche usano 100 semi ripetibili per combinazione. La prima copre 3.200 percorsi, cadenza 5 s, tre posizioni iniziali coincidenti, con e senza indicazione di movimento e velocità. Nelle passeggiate di 120 s a 0,15 e 0,30 m/s con rumore uniforme di ±1,5 m per asse e senza IMU la +49 non proponeva alcun vertice. La correzione ne propone almeno uno in 100/100 casi per velocità. Al percentile 95 l'errore finale è 8,4 e 12,9 m senza velocità, 1,5 e 1,7 m con la velocità sintetica attendibile. Non si presume che quest'ultima sia disponibile sui telefoni.

La seconda serie ha 1.800 sequenze di 80 campioni a intervalli di 3,5–6,5 s e rumore fin dalla partenza. Ogni cella indica le sequenze con almeno una proposta di vertice su 100, anche se poi il servizio non la salva.

| Scenario | +49 | +50 senza velocità | +50 con velocità attendibile |
|---|---:|---:|---:|
| Fermo, rumore uniforme ±3 m e telefono maneggiato | 100 | 2 | 0 |
| Fermo, rumore uniforme ±5 o ±10 m, per serie | 100 | 0 | 0 |
| Oscillazione periodica | 100 | 7 | 0 |
| Rumore correlato nel tempo | 100 | 7 | 0 |
| Deriva uniforme di 0,7 m/s, telefono fermo | 100 | 100 | 0 |
| Cammino a 0,15 o 0,30 m/s, per serie | 0 | 100 | 100 |
| Cammino a 1,2 m/s | 100 | 100 | 100 |

**Limite fisico.** Senza dati indipendenti, una deriva perfettamente coerente e una camminata con gli stessi ingressi sono indistinguibili. Il test esistente che lo dimostra resta attivo. Provare sui telefoni anche curve, inversioni, partenze lente e passaggio da fermo a cammino.

## 3b · Primo aggancio e prima posizione utilizzabile

Nelle tre sessioni +49, la prima finestra con almeno un campione fresco termina circa 30, 45 e 15 s dopo l'avvio di P9. Non indica quando il provider ha iniziato a cercare, quando ha risposto o se la precisione era già sufficiente per condividere un punto. Non permette di diagnosticare il ricevitore di uno specifico telefono.

Sono riproducibili tre problemi applicativi. I cinque test in `test/location_service_contract_test.dart` fallivano prima delle modifiche.

1. Al primo uso Outdoor provava l'anteprima prima del permesso. Dopo l'unica richiesta già prevista attende il ritorno in primo piano e avvia l'anteprima locale solo se le altre condizioni sono ancora valide. Il test della schermata con Android simulato controlla anche la scadenza a 30 s, il rilascio dei flussi di posizione, stato e accelerometro, l'assenza di registrazione e l'assenza di una posizione condivisibile.
2. Se l'anteprima era partita senza permesso, la successiva concessione poteva lasciare il servizio acceso senza alcuna sottoscrizione alle posizioni. Con o senza un evento di ripresa intermedio, la promozione a uscita recupera il provider mancante. I test verificano una sola sottoscrizione senza richieste aggiuntive all'utente.
3. Una prima stima centrata ma incerta oltre 50 m poteva rimanere esclusa da P9 indefinitamente, anche con misure successive molto migliori a meno di due metri. Il filtro conserva coordinate e istante originali e affina l'incertezza solo con conferma del gruppo di campioni. Include nel raggio anche lo scarto dal punto conservato e l'incertezza dell'ultima lettura. Prove a 65 → 4 m e 55 → 45 m, scarto 1 m. Una lettura isolata non basta. Nessun vertice aggiunto, stessa soglia di condivisione.

Superati 145 test Flutter GPS, schermata Outdoor e passaggi tra modalità. Analisi statica mirata senza rilievi. Ripetendo le due serie del blocco 3a si ottengono gli stessi risultati. Restano da misurare sul campo il tempo di risposta del ricevitore a freddo e il ritardo fino al punto effettivamente visibile all'altro partecipante.

## 4 · Nomi dei partecipanti

**Riproduzione.** Con Bluetooth spento la schermata iniziale poteva mostrare il valore predefinito malgrado un nome salvato. P9 ignorava il nome all'avvio e il collegamento non lo trasportava. Sul banco a tre contatti verificati nessun partecipante otteneva i due nomi. Entrambi i temi della mappa fallivano la ricerca dell'etichetta prevista anche fornendo alla vista i nomi sintetici.

**Scelta e privacy.** La schermata iniziale legge il nome già impostato anche senza un identificativo BLE. Per un nuovo gruppo o ingresso, se esiste un nome scelto, il dialogo di conferma propone di mostrarlo ai membri verificati. Si può disattivare. Il telefono ricorda la preferenza locale `p9_show_name`. La ripresa di un'uscita precedente senza preferenza propone il nome disattivato. La consegna di un ritiro lo esclude sempre. Il nome è indipendente dai consensi per traccia, storico e archivio. Per cambiarlo si usa il comando del nome nella schermata iniziale prima di avviare l'uscita.

**Trasporto.** Solo il primo PULSE di ogni contatto autenticato +50 richiede il nome tramite il valore iniziale dell'eco applicativa positiva `0x50010001`. La prima risposta LIVE può includere in coda il nome UTF-8 (massimo 10 punti di codice, 40 byte più 2 di lunghezza) anche in assenza di GPS. Nessun frame aggiuntivo. La +49 inizia da 1 e risponde all'eco positiva nel formato originale. Non cambiano chiavi, contatori di cifratura, firme, SAS, punti, archivio o autorizzazioni. Il collegamento autenticato identifica l'unico autore della risposta, anche fra i due client. Nessun nome in scoperta Wi-Fi, PostHog o storico. Il Test log locale manuale mantiene i metadati del proprio telefono già previsti dalla +49.

**Ciclo di vita.** I nomi remoti restano solo in RAM, indicizzati per chiave completa del membro nella singola uscita. Superano un'interruzione radio e vengono aggiornati alla riconnessione, anche tornando anonimi. Revoca e ritiro conosciuti rimuovono l'associazione. Stop locale o riavvio azzerano la memoria. Un dato storico non attesta presenza. Il nome non sostituisce il codice di verifica. Gli omonimi riportano un suffisso e la revoca mostra comunque il riferimento tecnico.

**Prove simulate.** 25 test JVM di sessione, pulizia e adattatore e 10 integrazioni P9 mirate. Il banco TCP ha verificato l'associazione autore–nome–posizione in 6 scenari a tre +50, inclusi cambi del proprietario, Stop, ritiro e rientri simultanei. Posizioni nuovamente disponibili a entrambi i superstiti in 2,122–3,437 s dopo l'ultimo distacco simulato.

In altri tre scenari un telefono alla volta ha eseguito il controller Dart e il nucleo P9 Kotlin originali di `b292a7e`. Tutti e tre hanno ottenuto due posizioni. Le due +50 si sono identificate per nome, anche attraverso la +49 proprietaria, che continua ad aprire il terzo invito interrompendo la prima coppia. Le interazioni con la +49 mantengono il codice breve. Il banco usa l'adattatore radio condiviso e Android simulato. Una prova iniziale che combinava controller +50 e nucleo nativo +49 sullo stesso telefono è stata scartata perché richiedeva al vecchio modulo l'invito simultaneo della +50.

**Leggibilità.** Il controllo visivo ha rilevato una sovrapposizione con due partecipanti vicini. Un test sui rettangoli di testo la riproduceva in entrambi i temi. La mappa ora dispone le etichette nello spazio visibile senza spostare i punti. Verificati anche due punti coincidenti e la vista classica. [Mappa notturna, due omonimi](outdoor-50/night-member-map.png) e [gruppo con GPS in attesa](outdoor-50/day-member-group.png) sono schermate Flutter con dati di fantasia.

Verifica mirata con 122 test Flutter superati, compresi avvio, permessi, nomi, mappe, controller, LAB e recupero BLE. Analisi statica del delta senza errori o avvisi, una segnalazione informativa preesistente su un import di ConvoyMeshService.

## 5 · Diagnostica verificabile e costi

Nei dati +49 le tre sequenze osservate erano continue, con 87, 66 e 31 eventi, senza scarti dichiarati. Le 145 finestre, 36 riepiloghi e 3 avvii spiegano l'incastro delle ricerche. Non misurano il numero di interlocutori verificati né separano un campione ricevuto da una posizione realmente utilizzabile. Sul banco, prima dell'intervento, il test di riconoscimento del trio falliva malgrado il recupero delle posizioni in 3,152 s.

**Correzione.** [Guida per leggere i nuovi contatori e tempi](diagnostic-study-contract.md#lettura-delle-finestre-outdoor-dalla-50). La finestra esistente distingue presenza, disponibilità e freschezza dei punti. Distingue la perdita di un client dal tentativo di ricostruire il gruppo dopo la perdita del ponte. Per il GPS separa l'attesa del primo callback da quella del primo punto locale utilizzabile e distingue avanzamenti, scarti e riagganci. Il testo in Test log esplicita il contenuto. Nessuna osservazione durante la sola anteprima GPS.

**Verifica.** 99 test Flutter mirati superati. Il banco TCP con registrazione manuale e invio disabilitato ha riconosciuto il trio su tutti i nodi, un solo proprietario iniziale e il recupero sugli altri due in 4/4 scenari, con Stop e ritiro anche dopo un cambio di proprietario. Il test di una finestra intera ha rilevato due presenze e due posizioni fresche su ciascun nodo. Il test Flutter ha distinto due posizioni di cui una sola fresca. Le prove del servizio distinguono anche una stima già fresca ma precedente all'uscita o troppo imprecisa per P9.

**Privacy e volume.** PostHog EU 330212 consultato in sola lettura. Su server HTTP locale isolato, 500 campioni per installazione hanno generato una sola finestra per ciascuna di due installazioni, con pseudonimi distinti e stessa correlazione di gruppo. Ripetizione identica del batch dopo 503, revoca e coda locale verificate. Nome, velocità, coordinate e codici di conferma della prova non compaiono nel corpo inviato. Nessun aumento della frequenza di raccolta o della quantità di eventi. Per 240 finestre sintetiche di 15 s, con sosta e cammino, rimuovendo solo i nuovi campi dalle stesse righe JSONL la differenza è 13.013 byte, circa 54 byte per finestra e dispositivo. Esclusi i riepiloghi periodici a tempo reale da questa simulazione accelerata. I limiti locali restano 7 giorni, 16.000 righe e 16 MiB, al primo limite raggiunto. Non è stata verificata la cancellazione remota.

## 6 · Perdita isolata e distacchi sfalsati

Due prove aggiuntive hanno fallito su quattro. Se si isolava il client destinato a fare da ponte, il telefono tentava di creare un nuovo gruppo mentre gli altri due erano ancora insieme. Nessun rientro entro 9 s. Se il primo a separarsi era l'altro client e il ponte si fermava 800 ms dopo, il superstite aveva già scartato il proprio ruolo. Entrambi cercavano e nessuno chiamava entro 7,1 s.

Il successore ora usa i 2–3 s della normale attesa per cercare l'annuncio privato esistente. Se lo vede rientra direttamente, altrimenti procede alla creazione dopo il rilascio confermato. La ricerca breve aggiunge una scansione nel caso ambiguo. Al primo checkpoint il ruolo verificato restava utilizzabile per 16 s dopo la perdita del collegamento interno, solo nello stesso gruppo e senza rinnovo sui messaggi successivi. La sezione 8 riporta i limiti finali dopo le prove di silenzio prolungato. Non viene conservata la posizione del membro assente. Nuovo contatore tecnico `relayCheck` nella finestra P9. Sul profilo sintetico della sezione 5, includendo un controllo in più nell'ora, il delta passa a 13.028 byte.

Il banco ora assegna un indirizzo di loopback distinto a ogni possibile ponte. In 2/2 casi di perdita di un solo client, rientro in 0,284 e 2,196 s, senza riavvii della coppia. In altri 6/6 casi il primo telefono era impossibilitato a vedere il ponte originale e il secondo lo perdeva dopo 0,8, 5,8 o 11,8 s. Posizioni nuovamente reciproche fra 2,134 e 3,592 s dal distacco finale. Verificati anche la scadenza del ruolo, il cambio di gruppo, Stop, un callback tardivo e la seconda verifica dello stesso rilascio prevista da R49-1.

**Distinzione importante per i test precedenti.** Le prove di riconnessione dopo la pressione di Ritiro attestavano il ritorno delle posizioni. Cercando di distinguere lo Stop dal ritiro consegnato, il controllo dei frame ha rilevato un difetto ulteriore sia con il fondatore sia con un altro telefono come ponte. In due prove Kotlin ha preparato due messaggi di ritiro, il controller ne ha trasmessi zero e i superstiti hanno conservato tre iscritti. Questo controllo richiede una correzione separata.

## 7 · Ritiro esplicito sul collegamento attivo

**Causa.** Il codice nativo registrava il ritiro e restituiva l'evento firmato. Il controller vedeva il passaggio a zero collegamenti autorizzati e invalidava immediatamente la radio, prima di scrivere l'evento. Lo stesso ordine poteva scartare la ricevuta dell'ultimo interlocutore. Sul banco, sia con il creatore sia dopo il cambio del ponte, 2 messaggi pronti, 0 trasmessi, entrambi i superstiti con 3 iscritti e ritiro ancora in attesa.

**Correzione.** Il consenso locale termina prima della trasmissione. Si usano solo i canali esistenti per il ritiro, senza riaprire inviti, autorizzare scambi di dati o richiedere nuove posizioni. Il mittente attende al massimo 2 s la prima ricevuta. Il destinatario può terminare la scrittura dell'unica ricevuta indicata dal codice nativo dopo verifica e salvataggio. Gli altri casi di perdita di autorità restano interrotti. Dopo un'interruzione o un invio fallito resta disponibile la [consegna esplicita](../experiments/wifi_direct_offline_lab/README.md#consegna-del-ritiro). Una ricevuta dimostra il salvataggio presso un membro raggiunto, non la propagazione a tutti. Nessuna modifica al formato del ritiro o della ricevuta, ai diritti o alle regole di conservazione.

**Prove.** 61 test Flutter mirati e tutti i 45 test JVM di progetto superati. Il fallimento sintetico del salvataggio sul ricevente impedisce la conferma. Dopo il riavvio del modello, il ritiro locale resta valido e il messaggio rimane in attesa. Una richiesta di posizione già in volo non genera un punto dopo il ritiro. Verificati anche scrittura sospesa, errore, Stop e scadenza senza ricevuta.

Sul banco TCP, 8/8 prove di ricomposizione con le posizioni nuovamente disponibili in 2,064–3,398 s dopo l'ultimo distacco. In 4/4 ritiri del ponte, anche non fondatore, 2 messaggi trasmessi, 2 iscritti su entrambi i superstiti e conferma memorizzata. In 2/2 ritiri di un client l'altro e il ponte mantengono il contatto e la corretta identità senza riavvio radio. In 4/4 prove diagnostiche il contatore di conferma si attiva solo per il ritiro effettivamente consegnato. Radio, posizioni, persistenza e tempi Android restano da verificare su telefoni fisici.

## 8 · Quando il secondo telefono rileva la perdita più tardi

Con 24 s di scarto il primo client poteva terminare la ricerca prima che il secondo si accorgesse del distacco. Forzando la stessa scelta casuale successiva, nessuna chiamata in 7,154 s dal secondo distacco. Il contatto verificato può scadere dopo 30 s di silenzio e il controllo avviene ogni 5 s. Finché il gruppo è lo stesso e l'utente ne fa parte, un ruolo già verificato copre ora fino a 35 s di differenza. Per un solo tentativo dopo la perdita del ponte, la disponibilità radio dei due client del trio può durare fino a 40 s, incluso un intervallo di margine. Dopo un successo la ricerca finisce subito. Nessuna estensione di un invito, di una verifica di autenticazione, di una rotazione o dei tentativi ordinari successivi. In assenza totale del peer la prima ricerca può durare di più. Il costo in batteria va misurato sul campo.

Superati 58 test del controller. Con orologio controllato, provati i limiti a 34.999 e 35.001 ms, chiusura del tentativo a 40.000 ms e ritorno alla durata normale. Su TCP locale i quattro distacchi a 24 e 31,2 s, invertendo i ruoli e tenendo invisibile il vecchio proprietario, hanno ripristinato le posizioni in 2,121–3,619 s dal secondo distacco.

## 9 · Velocità intermittente durante la sosta

Sul checkpoint `1dfde1d`, un telefono fermo con rumore alternato di ±2 m e due letture di velocità a 0,2 m/s con incertezza dichiarata di 0,07 m/s spostava il punto mostrato di 1,70 m. Riprodotto anche con velocità continuamente errata. Entrambi i test del servizio sono ora verdi per mappa, traccia e uscita verso il registro.

Sotto 0,5 m/s, per usare la velocità come conferma occorrono almeno tre letture su almeno 12 s, senza un'indicazione di quiete interposta. Si verifica la coerenza con le distanze osservate. Una transizione da fermo ha una soglia di partenza inferiore rispetto a un segnale sempre positivo. Restano disponibili le altre prove di moto e la conferma di quiete della sezione 3a. La regola iniziale con il solo rapporto tra distanza netta e percorso è stata scartata. A 0,15 m/s portava il 95º percentile del ritardo di rilevamento a 82 s nella prima serie.

Da `ConvoyMeshApp` eseguire `dart tool/outdoor50_pause_probe.dart 81200`, poi ripetere con `102400` e `57310`. Sono 8.400 sequenze sintetiche complessive, con 78 letture a intervalli di 3,5–6,5 s. Prova di sosta con rumore uniforme di ±3 m per asse e accuratezza dichiarata di 6 m. Cammino con rumore di ±1,2 m e accuratezza di 10 m, partenza a 20 s, svolta a 110 s e sosta da 175 s. Lo strumento interroga lo stimatore di produzione e applica la distanza minima tra punti del servizio. Le colonne misurano le sequenze con almeno un punto. Per chi cammina si considerano i punti durante il movimento.

| Condizione | Prima della rifinitura +50 | Dopo |
|---|---:|---:|
| Fermo, coppia di letture spurie ogni 17 campioni | 300/300 | 0/300 |
| Fermo, letture spurie con probabilità 20% | 277/300 | 6/300 |
| Fermo, indicazione errata continua di 0,2 m/s | 300/300 | 31/300 |
| Cammino a 0,15 e 0,30 m/s con velocità coerente, per passo | 300/300 | 300/300 |

Con velocità coerente il primo punto arriva dopo una mediana di 17–18 s a 0,15 m/s e di 17 s a 0,30 m/s, rispetto ai 7 s della prima serie prima dell'intervento. Senza velocità le mediane sono 80–81 s e 45–46 s. La minore prontezza è il costo per contenere le false partenze. Persistono falsi positivi con un segnale cronicamente errato. Nel primo confronto della sezione 3a, ripetuto a cadenza fissa con la regola definitiva, gli errori finali al 95º percentile con velocità attendibile e senza IMU sono ora 1,7 e 1,8 m. Le 33 serie storiche non cambiano rispetto al primo intervento e i 125 test Flutter mirati passano. Le sequenze sintetiche non identificano la causa sul telefono del collaudo.

## 10 · Camminata di un minuto e letture distanti

**Difetto riprodotto su `e610f5a`.** Senza velocità o IMU utilizzabili, 9 m in un minuto potevano restare sotto la soglia anche se il moto era regolare. Con un campione ogni 6,9 s, cinque osservazioni richiedono 27,6 s. Era quindi impossibile raccoglierle nella finestra di 25 s anche per una camminata a 1,2 m/s. Quattro nuovi test fallivano, incluso il caso lento con zero partenze su 50. Altri quattro casi con intervallo nominale 10 s e uno a 5 s con rumore hanno isolato anche le soglie di distanza fisse e i problemi di freschezza. È un difetto dello stimatore riproducibile con ingressi sintetici. I dati della +49 non permettono di assegnare questa specifica cadenza a un telefono.

**Modifica.** Massimo 26 osservazioni in RAM, distribuite su non più di 55 s di tempo sorgente. Nessun aumento del campionamento o delle registrazioni. La parte recente di 25 s continua a governare acquisizione, velocità e consenso spaziale. La freschezza resta di 15 s. Per il moto servono sempre cinque osservazioni effettive sulla via GPS senza sensori. Se non entrano nella finestra breve si esaminano le ultime cinque entro 45 s, senza attraversare intervalli superiori a 15 s. Si considera il tempo del singolo passo quando i campioni sono distanti o la posizione si è già allontanata nettamente. Per il passo molto lento, una regressione lineare in due dimensioni su 6–11 misure che coprono almeno 40 s può corroborare una partenza vicina. Sono richiesti residuo contenuto, progressione in avanti e coerenza con il punto di partenza. La retta non fornisce coordinate alla mappa o al registro.

**Confronto ripetibile.** [150 righe di risultati](outdoor-50/cadenze.csv) con due serie indipendenti di 6.000 sequenze sintetiche ciascuna. Semi iniziali 661100 e 750000, 80 percorsi per riga. Accuratezza dichiarata 10 m, partenza a 45 s, fine entro 211 s, velocità reale tra 0,15 e 1,2 m/s, nessuna velocità comunicata allo stimatore e niente IMU. Cadenze nominali 5, 6,9, 8, 9,6 e 10 s. Le righe con rumore hanno anche una variazione temporale di ±400 ms. Le componenti di rumore sono uniformi per asse. `points` conta le sequenze con almeno una proposta di traccia, `ever_stale` quelle con almeno una stima non fresca verificata alla ricezione di un campione dopo il secondo 45. La mediana del primo punto è relativa al secondo 45 e rimane vuota quando non raggiunta. Il confronto è tra il checkpoint e la correzione, non una misura del tempo del ricevitore GNSS.

| Riscontro sintetico | e610f5a | Correzione |
|---|---:|---:|
| Camminate con punti, serie 1 e 2 | 960 e 960 su 4.800 | 4.800 e 4.800 |
| Camminate con una perdita temporanea di freschezza | 3.861 e 3.868 | 0 e 0 |
| Camminate con errore finale oltre 12 m | 3.179 e 3.175 | 0 e 0 |
| Soste con falsi positivi e rumore casuale | 0 e 1 su 1.200 | 0 e 1 |

**Prove aggiuntive e limiti.** Su 500 camminate di 60 s a 0,15 m/s dopo 40 s di sosta, letture distanti 3,5–6,5 s e rumore di ±1,2 m, i percorsi con un punto durante il cammino passano da 1 a 452. Con ±2 m se ne riconoscono solo 9 su 500. Il caso di rumore correlato più forte passa da 15 a 16 falsi positivi su 500. Una deriva che percorre un cerchio regolare di raggio 6 m, senza alcuna indicazione di quiete indipendente, produce proposte in 499 prove su 500 sia prima che dopo. È compatibile anche con una vera camminata circolare. Scartata la variante che censurava le curve strette perché perdeva svolte reali. Con 6,9 s nominali, 60 camminate rettilinee su 60 a 1,2 m/s hanno punti già entro il minuto, contro zero in precedenza. A 0,15 m/s sono 56 su 60. In un'inversione dopo 30 s a 0,15 m/s possono mancare del tutto i primi 60 s.

Ripetendo la sezione 9, senza velocità le mediane iniziali diventano 49 e 42–43 s e restano invariati i conteggi della tabella. Nella serie a 5 s e rumore ±1,5 m della sezione 3a l'errore finale al percentile 95 senza IMU né velocità passa da 8,4 a 10,4 m a 0,15 m/s e da 12,9 a 7,1 m a 0,30 m/s. Il massimo durante il percorso al percentile 95 scende da 14,3 a 13,5 e da 18 a 14,5 m. Le 33 serie storiche mantengono gli stessi risultati del checkpoint. Superati 137 test Flutter mirati, inclusi il passaggio al registro dal servizio, la correttezza attraverso l'antimeridiano e il limite di memoria. Rimane necessaria la prova fisica.

## 11 · Rotazione della coppia quando il terzo resta assente

**Riproduzione su `f230957`.** Un rientro riuscito poteva essere seguito da una seconda perdita. Con tre membri iscritti e un solo interlocutore presente, dopo cinque minuti è prevista una ricerca per il terzo. Le due scadenze locali possono essere diverse. Il primo a cedere il collegamento sceglieva casualmente se creare o cercare. Il compagno vedeva invece la chiusura del socket e riprovava nel suo ruolo attuale. Potevano quindi scegliere la stessa azione. Non si può attribuire questo caso alla sessione di campo interrotta prima dei cinque minuti.

**Correzione locale.** Resta la cessione del contatto prevista per incontrare il membro mancante. Per il primo tentativo privato di questa coppia verificata, il telefono che cede conserva il proprio ruolo, complementare a quello del compagno. Rimangono le successive scelte variabili, la disponibilità per il terzo, i limiti di ricerca e la gestione separata dei gruppi più grandi. Nessun nuovo messaggio o timer. Il ruolo non assegna diritti nel gruppo.

Due test Flutter prima fallivano e ora passano. Sul banco con tre istanze, verificato il ritorno delle due posizioni dopo lo Stop del ponte, si anticipa la scadenza del controller indicato alla ricezione di un messaggio verificato. Il resto del banco continua con timer reali. La scelta casuale è forzata per riprodurre la collisione. Quando si anticipano entrambi, la chiusura può raggiungere il secondo prima del suo tick. L'ultima prova lascia trascorrere cinque minuti reali sulla macchina di test.

| Scadenza | Prima, nessuna chiamata entro il limite del banco | Dopo, due posizioni e nomi coerenti |
|---|---|---:|
| Prima il proprietario | Due ricerche, 7.106 ms | 5.159 ms |
| Prima il client | Due creazioni, 7.129 ms | 5.441 ms |
| Entrambi | Due ricerche, 7.111 ms | 2.435 ms |
| Orologi invariati | Nessuna prova sulla versione precedente | 3.082 ms |

In ogni prova positiva si osservano una creazione, una ricerca, una chiamata e nessun nuovo SAS. Il tempo indicato nella colonna finale decorre dalla rotazione. La relativa durata su telefoni fisici dipende dal sistema e dalla radio.

## 12 · Verifica conclusiva e confini della prova

La versione proposta è `0.7.7-outdoor+50`. Verifiche in Cloud con Flutter 3.47.4, JDK 17, Kotlin 2.2.20 e API di compilazione Android 36. Risoluzione offline con lockfile imposto. Impronte dei 182 file tracciati in `lib`, `android/app/src`, `test`, `tool`, `pubspec.yaml` e `pubspec.lock` confrontate prima e dopo le prove.

| Controllo | Esito |
|---|---|
| `flutter --no-version-check test --no-pub -r expanded` | 484/484. Il client simulato delle prove widget risponde anche con HTTP 400 alle richieste di tessere online. Nessuna verifica della cartografia remota. |
| `flutter --no-version-check analyze --no-pub --no-fatal-warnings --no-fatal-infos` | Zero errori, 5 avvisi e 16 indicazioni già presenti sulla +49. Confronto a parità di messaggio e file, escludendo il numero di riga. Nessun nuovo rilievo rispetto ai 22 iniziali. |
| JVM | Compilati 29 sorgenti Kotlin di produzione e test con un segnaposto per l'icona Android. 45/45 JUnit. Il banco ha inoltre superato 25 controlli sull'adapter, sessione e pulizia e 10 integrazioni P9. Copertura in parte sovrapposta. |
| Carico del registro | 8 ore simulate, fino a 20 autori e 115.200 punti. Verificati 109.440 punti remoti in 3.420 lotti. Nessuna deduzione sull'autonomia. |
| Percorso GPS del controllo Android | 12/12 sul servizio Flutter. Tre campioni fermi, poi avanzamenti di 0,00006° di latitudine ogni 5 s. Quattro accuratezze da 3 a 15 m e tre condizioni di velocità. Un'unica sottoscrizione da anteprima a uscita e ritorno. Da 1 a 5 punti nei primi 6 avanzamenti e da 7 a 14 nei successivi 14. Nessuna estensione della traccia dopo Stop. |
| Cadenze pedonali | Nuova esecuzione dei generatori, 150 righe identiche al [CSV depositato](outdoor-50/cadenze.csv). |

**Limite Android.** Nessun APK prodotto. I test su JVM e i campioni GPS iniettati non eseguono Android, la sospensione dello schermo, l'effettivo cambio Activity, la radio, il Keystore o la persistenza fisica. I controlli API 35 di Outdoor Release e MethodChannel restano necessari nel ciclo Candidate. Nessun cambiamento a workflow, procedura di firma, strumenti di distribuzione, dipendenze o autorizzazioni Android.

**Riproducibilità.** Dalla radice del sorgente, l'impronta SHA-256 dell'elenco ordinato delle impronte dei 182 file dell'app è `ac89a7ea87e596e88cf612466417177832a355b16763245e764f68f619f42591`. Il calcolo usa gli strumenti GNU su Linux.

```bash
git ls-files -z -- ConvoyMeshApp/lib ConvoyMeshApp/android/app/src \
  ConvoyMeshApp/test ConvoyMeshApp/tool ConvoyMeshApp/pubspec.yaml ConvoyMeshApp/pubspec.lock |
  LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum
```

Il pacchetto di prova consegnato a Cama contiene sorgenti del banco, comandi, dati sintetici, esiti, profilo Enterprise e impronte. Il riepilogo delle finestre +49 contiene unicamente conteggi e orari aggregati. Il banco richiede dipendenze locali già disponibili. Le prove TCP che usano la porta 41072 vanno eseguite in sequenza.

### Rete e gruppo

[36 scenari sul banco radio e TCP](outdoor-50/banco-radio.csv) eseguiti in sequenza sullo stesso sorgente. Ogni riga corrisponde a un caso di prova. Il caso `pair` comprende più ingressi e rientri. I tempi sono in millisecondi, una cella vuota indica l'assenza di una misura per quel caso.

| Scenario | Risultato finale sul banco |
|---|---|
| Coppie | 20/20 primi ingressi con ruoli alternati e 2/2 BUSY aggiuntivi. Mediana 67 ms dall'ingresso al collegamento, 95º percentile 116 ms con approvazioni simulate. 13/13 riconnessioni senza nuovo SAS, mediana 3.034 ms, massimo 3.110 ms. |
| Perdita del ponte | 8/8 con posizioni di entrambi in 2.119–3.156 ms dall'ultimo distacco. `base` usa il fondatore come ponte, `transfer` usa un altro membro e `tied` aggiunge tentativi simultanei. `scan` e `create` forzano la stessa scelta casuale iniziale. Quattro ritiri su quattro con ricevuta e due membri rimasti su entrambi i telefoni. |
| Radio occupata | 2/2 ulteriori casi BUSY dopo perdita del ponte. In entrambi, posizioni dei due superstiti entro 3.261 ms. |
| Terzo telefono | Verificati invito, abbandono, scadenza di 60 s, perdita isolata di ciascun client e ritiro dei due client in prove distinte. La coppia rimasta attiva ha conservato il contatto. |
| Distacchi sfalsati | 10/10 con posizioni reciproche in 2.075–3.413 ms dall'ultimo distacco. Scarti di 0,8, 5,8, 11,8, 24 e 31,2 s nei due ordini. |
| Diagnostica | 4/4 casi strumentati con rilevazione di ruoli e recuperi, conferma solo in presenza di ricevuta. La misura del volume su 240 finestre conferma il delta di 13.028 byte. |
| Convivenza +49 e +50 | 3/3 trii con un nodo +49 a turno e identità correttamente attribuite. Nel caso con ponte +49 verificato anche il ritorno delle due +50 dopo lo Stop. Per i casi con una +49 fra i superstiti non si deduce un recupero deterministico. |

Una misura preliminare degli avvii radio di un solo client era stata presa dopo aver già simulato la perdita. È stata spostata prima del distacco conservando il requisito di una sola scansione. Durante una successiva ripetizione ho aggiornato lo script di avvio mentre era in esecuzione e la shell ha interpretato una riga incompleta. La serie parziale è stata esclusa. La tabella usa un'unica serie completa su copia fissa dei 60 file del banco, con verifica delle impronte. Le rotazioni della sezione 11 e la prova integrata qui sotto sono aggiuntive.

### Tre servizi GPS collegati ai contatti P9

Il controllo aggiuntivo di 86 s sostituisce i punti pronti del banco radio con tre istanze di `LocationFusionService`. Usa il flusso di posizione, la registrazione dei punti accettati, il controller e le risposte P9 di produzione. Le posizioni sono iniettate localmente ogni 5 s con orologio reale, accelerometro senza eventi, permessi simulati e TCP di loopback. I nomi sono fittizi. Il profilo di velocità è sintetico e ha incertezza di 0,05 m/s. Nessuna associazione alle tre installazioni PostHog.

1. Prima di ricevere campioni GPS tutti e tre vedevano i due nomi verificati, con zero posizioni disponibili.
2. Il ponte fermo riceveva una velocità di 0,02 m/s e misure oscillanti fino a 4,1 m dal riferimento. Sui due client, 16 controlli su 16 con punto fresco rimasto sul riferimento. Zero vertici di traccia.
3. Il secondo telefono camminava a 0,15 m/s dopo 10 s di sosta. Sul terzo il movimento osservato è passato da 5,87 m prima dello Stop del ponte a 10,36 m alla fine. Tre punti di traccia conservati sul mittente.
4. Il terzo telefono è rimasto privo di campioni per 20 s. Dopo tre misure con incertezza di 65 m il nome era visibile e il punto ancora escluso. Misure successive a 1 m dal riferimento e con incertezza di 4 m hanno permesso di mostrare la posizione, senza scrivere un movimento in traccia.
5. Al secondo 55 tutti e tre vedevano nomi e posizioni recenti degli altri due. Dopo Stop del ponte, nuovo contatto fra i superstiti in 2,064 s senza SAS. Entrambe le posizioni disponibili al controllo del secondo 65. Un solo flusso di posizione per istanza, radio rilasciate e nomi remoti svuotati allo Stop.

È una verifica integrata con ingressi noti e ripetibili. La velocità di quiete dichiarata dal provider resta una fonte di incertezza su un telefono reale.

### Tracciabilità della decisione

Riletta la governance Enterprise su `323bdd89ee7caf081224ff45d40505fbc4498fec`, con le impronte in apertura. Le due letture della memoria di instradamento hanno dato `EVIDENCE_AVAILABLE`. Note selezionate in entrambe le fasi `JON-2026-08-25-001`, `003`, `005`, `009`, `010`, `011` con lo stesso prefisso.

| Fase e riferimenti | Applicazione ed evidenza |
|---|---|
| EXECUTION · EP-005, EP-006 | Limiti a retry, pulizia, invito, ritiro e rotazione nelle sezioni 1, 2, 6–8 e 11. In caso di rilascio incerto resta il blocco esplicito. Arresto delle modifiche dopo riproduzione, regressioni superate e confronto con le sentinelle. I restanti dubbi dipendono da osservazioni fisiche. Se la revisione fallisce, mantenere la +49 distribuita e correggere solo il delta sul ramo candidato. |
| EXECUTION · EP-007, EP-010 | Letti README, CONTINUITY, checkpoint della PR e sorgente attestato dalla Candidate +49. Principio 11, livello 2 per prove, flussi e contratti già disponibili, livello 5 per comporli nel banco, livello 6 per le lacune dimostrate. Nessun servizio, dipendenza o flusso di consegna aggiunto. Sezione 4 per identità verificata e rifiuto di etichette improprie, sezioni 2 e 7 per consenso e ricevute. Richiesta locale vincolata al commit finale. |
| VALIDATION · EP-001, EP-002 | Sorgente applicativo in `candidate/outdoor-50`, regia sulla PR #10 e rapporto in questo file. Codice e prove a cura di Codex su mandato di Cama. I CSV sono derivati da input sintetici. Le osservazioni PostHog sono aggregate. Misure mancanti o non attribuibili restano incognite. |
| VALIDATION · EP-003, EP-004 | Le segnalazioni della prova su tre telefoni sono le sentinelle. L'analisi automatica della +49 da sola non dimostra i due peer per dispositivo, il movimento fisico o i nomi. Riproduzione dei guasti indipendentemente dall'attribuzione dei telefoni. Verifica fino a dati freschi, nomi, ricevute e rilascio col banco integrato. |
| Entrambe · EP-009 | Escalation dai test locali a tre controller, Kotlin, TCP e servizio GPS. Mancano piattaforma Android, dispositivi reali e review indipendente. La decisione del produttore è **READY_FOR_INDEPENDENT_REVIEW**. |

Il prossimo ciclo parte dalla revisione del delta con la [scheda di collaudo](outdoor-50/collaudo.md). Il riferimento per l'eventuale compilazione è il commit esatto nella ricevuta conclusiva sulla PR #10. I gate di consegna restano invariati. Separata la procedura Lean Single Approval.
