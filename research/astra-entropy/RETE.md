# Wi-Fi First · decisione di architettura

## Perimetro che si può garantire

L'identità dell'uscita e le autorizzazioni devono sopravvivere al fondatore. Il servizio live richiede una via bidirezionale abbastanza rapida fra due processi attivi. Per lo storico può bastare una successione nel tempo di contatti autorizzati con capacità sufficiente. Se l'unica copia di una misura era sul telefono perduto prima del commit altrove, nessun protocollo può recuperarla. Una partizione permanente rende impossibile anche consegnare subito una revoca. Esporre queste condizioni all'utente con stati separati per membro noto, raggiungibile, posizione con età e storico incompleto.

**Raccomandazione.** Conservare l'autorità verificabile e la replica P9 come base. Rendere sostituibile il trasporto. Per due o tre telefoni qualificare prima il gruppo Direct stabile +46 con recupero automatico e nessun vincolo sul fondatore. Per gruppi maggiori provare collegamenti di vicinato simultanei solo dove il dispositivo li dimostra, con percorsi corti e un limite di lavoro. Mantenere replica differita esplicita sul resto della flotta. Bluetooth solo con scelta separata, completamente assente dalla scoperta necessaria, dall'autenticazione e dal recupero. Nessun servizio remoto richiesto.

## 1. Chi può fare cosa

| Operazione | Oggi, perduto A | Regola proposta e prova da superare |
|---|---|---|
| Conservare la sessione | Le repliche conservano radice pubblica, credenziali locali ed eventi | Identità di uscita immutabile e identità individuale locale. Nessuna chiave online esclusiva di A. Conservare stato cifrato, epoca di processo distinta e ultimo commit |
| Invitare e approvare | B e C delegati possono proporre e concludere il consenso reciproco. La capacità residua conta | Qualsiasi membro autorizzato può essere sponsor. SAS reciproco solo per un nuovo vincolo. Nessun consenso di A o vincolo sul ruolo radio. Testare tutte le permutazioni di sponsor, invitato, proprietario e percorso |
| Riunire componenti | La JVM verifica D ed E mai presentati fra loro, senza richiamare A | Validare catene e accettazioni, confrontare revoche e consensi prima di aprire il flusso. Convergenza degli stessi eventi in qualunque ordine ammesso. Un peer già noto non riceve un nuovo invito |
| Smettere di condividere | Ritiro proprio distinto da revoca del grant e da spegnimento | Stop locale immediato. Ritiro persistente, prioritario alla riconnessione, anche al rientro di un dispositivo fuori rete. Nessuna promessa di cancellare copie già esportate |
| Escludere un altro membro | Solo l'emittente può revocare quel ticket, non c'è espulsione generale senza A | Serve una decisione sulla policy. Non estendere implicitamente la delega di invito a potere di esclusione |
| Ultimo posto conteso | Due rami validi possono essere incompatibili | Esplicitare l'ammissione condizionata alla capacità disponibile. Nessun dato a un candidato ancora provvisorio. Vedere il limite sotto |

### Flusso minimo verificabile

1. A inizializza una volta. All'avvio B e C ricevono credenziali verificabili autonomamente. Identità e potere di delega provengono dai grant, non da IP, nome, SSID, codice abbreviato o possesso del segreto di scoperta. Il segreto condiviso per individuare l'uscita non è sufficiente ad autorizzare.
2. Uno sponsor attivo genera un'offerta univoca legata a uscita, soggetto, emittente, titolo padre, diritti e versione. Persistenza prima dell'invio, ripresa per identificatore, conferma delle due parti sulla stessa trascrizione. Verificare che i diritti siano delegabili e mai più ampi del titolo padre. Conflitto, risorse esaurite o genitore mancante bloccano l'uso del grant, senza annullare la sessione sana. La UI deve distinguere rifiuto, sospensione e offerta recuperabile.
3. Tra membri noti autenticazione nuova a ogni canale con le primitive già revisionate del prodotto. Legare contesto, identità, direzione, sessione e contatori. Eliminare replay, chiudere i circuiti dell'epoca precedente. Scambiare la vista di autorità prima dei dati, con limiti di memoria, richieste per dipendenze mancanti e deduplicazione. Unire eventi verificati, conservare revoche, intersecare consensi concorrenti e applicare il floor più restrittivo per la chiave pertinente. Rivalutare al commit e svuotare le code incompatibili. Non ricavare ordine da orologi civili.
4. Distinguere la revoca di un titolo dalla perdita dell'identità. Un ramo ancora valido non cade per errore quando un altro è ritirato. Con più titoli per lo stesso soggetto richiedere un floor esplicito per quello selezionato, mai ereditare accessi da un altro ramo. Un grant discendente isolato resta sospeso finché la catena è incompleta. Le operazioni già ricevute durante la partizione restano potenzialmente conosciute.
5. Il segreto e l'indizio di scoperta P9 possono restare noti all'ex membro. Non promettere invisibilità retroattiva. Per il futuro prevedere rotazione dopo esclusione, consegna protetta individuale solo agli ammessi, verifica di epoca e recupero dei superstiti fuori linea. Niente segreto statico ricavato dall'uscita per accesso perpetuo al gruppo radio. La gestione di epoche concorrenti e delle rotazioni richiede review prima di essere abilitata.

### Due decisioni che non si possono nascondere nel trasporto

**Revoca.** Prima conservare il ritiro personale e la revoca dell'emittente. Per consentire esclusione anche del fondatore irraggiungibile confrontare un veto individuale, rapido ma abusabile, con una maggioranza di una vista confermata. Preferenza di ricerca per la seconda. Una regola candidata richiede più di metà dell'elettorato fissato nell'ultima vista approvata, nessun voto del bersaglio, un solo successore votabile per epoca con voto durevole, nessun privilegio di A. A tre B e C possono escludere A. A due una decisione collettiva di esclusione può risultare impossibile. Senza quorum continuano sospensione locale, stop e attività consentite dalla vista vigente, senza promuovere uno stato globale incompatibile. Un nuovo invitato può operare nei limiti del suo grant senza diventare automaticamente elettore. Il quorum non va richiesto agli inviti ordinari. Questo schema assume votanti che non firmano due viste rivali, non è un protocollo di consenso bizantino. Se si richiede resistenza a membri che equivocano, la scelta è HOLD fino a modello di minaccia e protocollo revisionati. Evitare la dipendenza perpetua da un elettorato scomparso. Testare esplicitamente il ricambio progressivo dei votanti.

**Capacità.** [policy.py](policy.py) esamina 992 combinazioni di 1–5 posti residui ripartiti fra due sponsor onesti e 0–3 richieste per lato. Usare autonomamente tutta la capacità residua su ciascun lato eccede il limite in 178 casi. Quote disgiunte evitano l'eccesso nel modello, ma in 282 combinazioni bloccano almeno una richiesta pur avendo spazio globale sufficiente. Le combinazioni non sono frequenze di campo. Le 24 permutazioni di due grant, annullamento di uno ed esclusione dell'identità controllano la precedenza logica, presupposta la validità degli eventi. Nessuna garanzia contro doppia spesa di titoli offline. Se il cap resta rigido, distribuire posti prima della separazione e trasferirli solo con passaggio verificato, altrimenti sospendere l'ammissione contesa. Se si esige che qualunque delegato concluda sempre offline, occorre cambiare il vincolo di capacità e definire una strategia di saturazione anche per storage ed eventi. Aumentare semplicemente 20 non risolve il problema. Queste modifiche di policy richiedono Cama e Jarvis.

## 2. Continuità radio

La macchina a stati proposta mantiene indipendenti uscita e contatto.

- **Associato.** Misurare l'ultimo messaggio valido per socket con tempo monotono. Conservare una coppia o terna sana. Nessuna rotazione periodica solo perché un iscritto non risponde. Tenere un debito di ricerca limitato per gli altri. Priorità ai messaggi di controllo e di revoca, poi ALERT esplicito, poi live e recupero equo per autore.
- **Sospetto.** Callback di perdita o mancata risposta portano a verifica locale. Prima invalidare il solo slot guasto e i tunnel dipendenti. Con perdita del GO invalidare sessioni radio, vecchie code e callback tardive, conservare stato logico e cursori confermati. Misurare separatamente il tempo fino al rilevamento, incluso il timeout di 30 s. Un timeout del genere da solo impedisce di garantire recupero in 6 s.
- **Ricerca.** Se la vista recente concorda su una coppia di superstiti, per un solo tentativo scegliere ruoli complementari ordinando gli identificatori di sessione verificati dei due. Nessun ruolo permanente. Scaduto il tentativo, alternare finestre con jitter locale, limiti e backoff. Con più vicini o vista incerta evitare elezione globale basata sulla lista storica. Consentire più isole. In caso BUSY attendere pulizia e riprovare, mai cancellare l'uscita, mai un ciclo continuo di scansioni.
- **Rientro.** Confermare il proprietario effettivo e indirizzo restituiti dal sistema, connettività del socket e identità. Riconciliare autorità, poi storico e nuovo live. Operazioni idempotenti in caso di due connessioni contemporanee. La fusione fra isole richiede un contatto reale. Tenere aperto il vecchio percorso durante la transizione solo dove la concorrenza è provata. Altrimenti contabilizzare l'interruzione.
- **Sospeso o Stop.** Permesso mancante, radio spenta dall'utente, stato di sistema non disponibile e Stop esplicito non autorizzano riattivazioni occulte. Identificare quando Android esige una conferma umana. Se la pretende a ogni ricostituzione il profilo non supera il requisito di recupero automatico.

### Evidenza Android e alternative

Fonti tecniche controllate nel [pacchetto sorgenti Android 36 r01](https://dl.google.com/android/repository/source-36_r01.zip), checksum SHA-1 del [catalogo SDK](https://dl.google.com/android/repository/repository2-3.xml) cbd2cf0e67abf996c4ad6cf6955c3a781d75852a. Percorsi relativi ad android/net/wifi. Sono contratti API, non prove su firmware. Versioni di introduzione verificate anche nel descrittore API della piattaforma.

| Tecnologia | Evidenza e possibile utilità | Limite eliminatorio |
|---|---|---|
| [Wi-Fi Direct](https://developer.android.com/reference/android/net/wifi/p2p/WifiP2pManager) | p2p/WifiP2pManager.java 98,114,2474,2514, K/ConvoyWifiDirectLabAdapter.kt 306–319,415,690. Gruppo locale, socket al GO e tunnel reciproco esistenti | Il sistema non promette trasferimento trasparente del GO. Rifare il gruppo, misurare eventuali prompt. Nessuna assunzione di indirizzo fisso o di più gruppi simultanei |
| [Direct 2,4 GHz](https://developer.android.com/reference/android/net/wifi/p2p/WifiP2pConfig.Builder) | Da API 29 configurazione esplicita con nome e passphrase validi per creazione configurata, p2p/WifiP2pConfig.java 646,695,737–765,966. Provare 2,4 con timeout e successivo tentativo AUTO. Prima di API 29 usare AUTO | Il vincolo di banda può far fallire il tentativo. Non è fallback automatico. Leggere MHz da WifiP2pGroup.java 455 quando disponibile, altrimenti registrare ignoto. Confrontare anche congestione e vincoli OEM |
| [Wi-Fi Aware](https://developer.android.com/reference/android/net/wifi/aware/WifiAwareManager) | API 26+, aware/WifiAwareManager.java 91,147,324,442. Feature, disponibilità corrente, callback, permessi, richiesta di rete e socket vincolato alla Network corretta. Da API 31 risorse riportate da AwareResources. Usare NDP per i dati | Il conteggio è istantaneo, due o tre NDP simultanei e coesistenza Direct vanno provati. DiscoverySession.java 238 non garantisce consegna dei messaggi. Non trattare 255 B come dimensione universale del trasporto, né onAvailable come eco riuscito |
| LAN già presente o [hotspot locale](https://developer.android.com/reference/android/net/wifi/WifiManager#startLocalOnlyHotspot(android.net.wifi.WifiManager.LocalOnlyHotspotCallback,android.os.Handler)) | Trasporto locale opzionale, hotspot da API 26, nessun WAN necessario. Possibile riferimento per separare radio da replica | Host, associazione, permessi, isolamento client o approvazione utente. Non soddisfa da solo la continuità in cammino |
| Framework con scelta opaca dei trasporti, BLE o infrastruttura esterna | Utile solo come confronto o funzione volontaria separata | Escluso dal percorso necessario se dipende da Bluetooth, Internet, servizio centrale o installazioni aggiuntive |

La differenza ideale di perdita in spazio libero a distanza costante è 20 log₁₀(5/2,4) ≈ 6,38 dB. Non si converte in metri garantiti, perché potenza, tasca, antenna, rumore, canale e ostacoli cambiano. Permessi minimi secondo versione, servizi di posizione per il GNSS e le operazioni che li richiedono, foreground service visibile, rilascio verificabile di lock e socket. Non introdurre un Wi-Fi lock permanente senza un confronto con la stessa copertura di servizio.

## 3. Simulazioni sottoposte a controprove

[radio.py](radio.py) usa soltanto semi locali e libreria standard. [Recupero](results/recovery.csv), 2 000 prove per cella, 30 000 in totale. Modello di coppia ispirato al controller, non esecuzione del controller. Tempi discreti, rilevamento uniforme 0…D, backoff con jitter da 2–3 a 16–24 s, finestre 32/16, almeno 2 s sovrapposti più negoziazione, una prova per sovrapposizione. La finestra deve coprire l'intero aggancio. Censura a 180 s inclusa nei percentili. Due telefoni indipendenti salvo l'eventuale indicazione iniziale. I profili sono ipotesi dichiarate, non probabilità Android misurate.

| Scenario | Ruoli | Entro 6 s | Entro 20 s | Entro 120 s | P95 s |
|---|---|---:|---:|---:|---:|
| D=5, join 4 s, errore 10%, sync 1 s | Casuali | 0% | 44,25% | 87,15% | >180 |
| Idem | Complementari solo all'inizio | 0% | 89,5% | 98,85% | 37 |
| Idem | Entrambi proprietari al primo giro | 0% | 0% | 72,6% | >180 |
| D=30, resto uguale | Complementari | 0% | 12,5% | 92,1% | 162 |
| D=30, join 10 s, errore 40%, sync 4 s | Complementari | 0% | 0,45% | 63,2% | >180 |
| Diniego persistente | Tutti | 0% | 0% | 0% | >180 |

In condizioni nominali il minimo matematico è 2+2+4+1 = 9 s. Il risultato a 6 s è imposto dalle ipotesi. La scelta complementare merita una prova quando la vista è recente. È peggiore di quella casuale se entrambi scelgono di ospitare. Il gate di 6 s richiede un socket già pronto, rilevamento anticipato o tempi reali diversi, non una deduzione dai 3,4 s assegnati dal modello v2.

### Oltre tre telefoni

Riutilizzati i [risultati originari del ramo](https://github.com/Arduino89/convoy-mesh/tree/1d4a133ff78d30de6447846268f034ed77819a48/experiments/wifi_direct_offline_lab/research). [Riepilogo Astra](results/prior.csv) controlla 840 combinazioni distinte, 12 per cella. A 20 nel profilo shortbusy ci sono 126 direzioni mai servite sommate sulle repliche. Non sono 126 direzioni distinte nella stessa esecuzione. Il prototipo Routed.kt con percorsi predisposti e la sonda AwareProbe.kt 121–158,353,402,416 non certificano la disponibilità della topologia su telefoni.

[Nuovi scenari](results/topology.csv). Cinque taglie × sette profili deterministici. 96 record iniziali e 240 nuovi per autore, tick di 5 s per 20 min, poi 10 min solo storico. Taglio fisico fra metà ai tick 90…125, ossia 180 s. Nel controllo negativo permanente il taglio non si richiude. Il profilo rotante sposta la griglia delle terne di un posto ogni minuto, perdendo 10 s all'inizio di ogni minuto. Invio differito sullo stato del tick precedente fino a 128 record per arco diretto, inventario perfetto, consenso universale, nessuna perdita nei link disponibili. Il live usa il percorso percorribile nello stesso tick, tempo per salto e per verso 60 o 180 ms, RTT ≤ 5 s, supponendo sempre fix valido. Nessun costo di contesa. Questi sono limiti di fattibilità logica, non stime di autonomia.

| 20 telefoni, 380 direzioni | Mai live | Peggiore direzione | Copie storiche mancanti al minuto 30 | Recupero dopo lo stop della produzione |
|---|---:|---:|---:|---:|
| Terne statiche | 342 | 0% | 114 912 | incompleto |
| Terne a rotazione | 300 | 0% | 0 | 320 s |
| Catena, live solo adiacente | 342 | 0% | 0 | 90 s |
| Catena instradata, 60 ms | 0 | 85% | 0 | 90 s |
| Catena instradata, 180 ms | 42 | 0% | 0 | 90 s |
| Catena, taglio permanente dopo 450 s | 0 | 37,5% | 30 900 | incompleto |
| Anello, 60 ms | 0 | 85% | 0 | 45 s |

Con taglio permanente le coppie si erano viste prima del guasto. Il solo indicatore «mai» nasconde 750 s di silenzio. A quattro la rotazione raggiunge tutte le direzioni ma solo il 33,33% dei tick nella peggiore, con buco massimo 375 s nel profilo col taglio. Con 180 ms per salto si superano i 5 s a 14 salti. A 20 la catena rapida richiede 566 400 attraversamenti per direzione di richiesta sommati nel tempo, contro 431 760 nell'anello, escluso il ritorno. Il costo di tutti contro tutti cresce rapidamente. Non confondere storico eventualmente completo con live tempestivo.

**Percorso raccomandato se le risorse lo consentono.** Due collegamenti di vicinato persistenti come prima ipotesi, terzo solo se verificato. Scegliere vicini reciproci con ordinamento stabile, priorità a componenti prima separate, isteresi e scadenza. Limitare numero di circuiti, salti, byte in coda, tentativi e periodo di validità. Primo test A–B–C, poi A–B–C–D. Per lo storico usare store-and-forward verificato con diritti di relay. Per il live serve una richiesta e risposta protetta fra gli estremi sul percorso attuale, con identificatore, sequenza, scadenza e controllo dell'intero RTT. Un relay trasporta buste opache e non aggiorna l'età. Alla perdita di un arco eliminare il circuito, rivalidare le identità alla ricostituzione e non trasformare mai una copia in transito in posizione diretta. Non generalizzare il tunnel a tre attuale senza test di loop, collisioni di slot, equità e saturazione. Se il telefono non sostiene il grado richiesto, mostrare il servizio parziale e tornare al percorso Direct provato.
