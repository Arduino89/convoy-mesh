# Outdoor +50 · gate funzionale del 24 dicembre

[Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8025681372) · [scheda](../../../docs/outdoor-50/collaudo.md). Il riferimento è il sorgente distribuito 70b32ae. La suite precedente rimane obbligatoria. La promozione resta sospesa.

## Contratto fissato prima della prova

Impiegare tre controller con tre contesti nativi, sessioni, chiavi, journal e orologi monotoni separati sullo stesso host. Ingresso tramite codice, confronto SAS e consenso diretto sui due capi. Mai restituire un'ammissione o un fix da un mock. Per ogni coppia ordinata il ricevente deve avere il peer autenticato, un campione diretto attribuito esattamente all'autore, nome atteso, latitudine e longitudine corrispondenti allo stimolo corrente. A ogni nuova fase cambiare in modo distinto il campione di ciascun autore, controllare entrambe le variazioni sulla mappa. Il solo storico, un socket, un frame o un nome non soddisfano il gate.

- P9 conserva pulse 5 s, risposta entro 5 s, diretto fino a 30 s, fresco fino a 15 secondi interi. Per una variazione concediamo 12 s sul banco, due pulse più 2 s di margine locale, senza estendere l'età ammissibile. Verificare anche senza consenso allo storico precedente. Controlli negativi obbligatori sulla singola direzione e sull'età.
- Per un SAS o riaggancio locale usare 12 s per fase come per il link interno. Per una perdita rilevata o cambio di ruolo concedere 45 s (30 s di perdita più una negoziazione e margine). Il tempo decorre dall'azione, nessun intervento intermedio nascosto. Nessun requisito di prestazione RF deriva da questi tempi.
- Invito 60 s al massimo per accettare, più 2 s solo per osservare chiusura e cleanup. Se esiste uno slot, il nuovo invito non deve staccare la coppia verificata, nemmeno dopo Stop del terzo. Confrontare anche invito dal client. Se i due slot sono occupati, proteggere il contatto. Stop, rifiuto e revoca non devono creare nuove autorizzazioni.
- Almeno tre ordini di ingresso, misurare tutte le esecuzioni. Una direzione mancante, invito distruttivo, recupero fallito o un controllo negativo che passa impongono STOP. Separare prova locale, smoke Android ed esito fisico. RF_UNVERIFIED finché mancano tre radio fisiche.

## Riuso e perimetro

Enterprise main 323bdd8, profilo convoy_ledger_p9_field_readiness riutilizzato per PILOT Android multi-device, EXECUTION e VALIDATION READY/CONTROLLED. Principio 11 livello 2. Gli assert di singoli strati non eliminano il bisogno. Si riusa il banco radio della +50 (archivio originale SHA-256 8df6572c5566e9674db26cf4708d40d690ec2a18201ca334cc81ac445c4c6b9e), la mappa Flutter e la scheda fisica. Un solo ampliamento del banco collega l'oracolo a sei direzioni allo stato persistente e alla UI. Nessun servizio, permesso, dipendenza o workflow aggiunto. Codex produce le prove, Jarvis le riesamina, Cama riserva i gate successivi.

## Come ripetere il gate

Usare Linux con JDK 17, Flutter 3.47.4 (cache delle dipendenze già risolta), Android SDK 36 e Kotlin 2.2.20. Il kit locale contiene `kotlinc/bin/kotlinc` e `androidx-core.jar` da AndroidX Core 1.16.0. Le impronte del kit originale sono in [strumenti.sha256](strumenti.sha256). Le altre librerie del banco precedente servono soltanto per rieseguire JUnit. Il test non scarica dipendenze e non installa nulla.

Da un checkout pulito del ramo tecnico, con `KIT` impostato alla directory del kit, preparare le due versioni di riferimento in directory libere. La prima esecuzione sulla base deve uscire con STOP.

```bash
git worktree add --detach ../field-base49 b292a7e79a1246bf8bde92a3204d24f366152966
git worktree add --detach ../field-base50 70b32aedc891a67dfd83f768bcec9360deb6869f
gate=experiments/wifi_direct_offline_lab/field50/gate.sh
old=../field-base49/ConvoyMeshApp
bash "$gate" ../field-base50/ConvoyMeshApp "$old" "$KIT" client:120:1
```

Per ripetere l'altro caso rosso usare `host:201:5` come ultimo argomento. Per l'intero gate sul delta eseguire un solo comando.

```bash
bash "$gate" ConvoyMeshApp "$old" "$KIT"
```

Il riepilogo è in `ConvoyMeshApp/build/field50.*/summary.txt` nel checkout in prova. Il processo restituisce 1 al primo risultato inatteso. I casi `missing` e `stale` richiedono il **fallimento** Flutter per la ragione specifica A→C nel controllo di movimento. Un errore di compilazione o un altro timeout non vale come controllo riuscito. L'esecuzione di un sottoinsieme serve alla diagnosi. Non autorizza una promozione.

| Argomento | Stimolo |
|---|---|
| `clean`, `upgradeNew`, `upgrade` | Stato vuoto, avvio di una nuova uscita dopo ripristino +49, ripresa dell'uscita attiva +49. Controllo di stato già scritto, identità della coppia, mancata riattivazione dei fix, nuova ammissione e mappa. |
| `host:201:5`, `client:012:11`, `clientFirst:120:1` | Gli indici 0/1/2 indicano A/B/C in ordine di ingresso. Le opzioni 1, 5 e 11 corrispondono rispettivamente a condivisione, condivisione con storico, condivisione con archivio e copie senza storico pregresso. Dopo Stop del terzo si preme il pulsante vero sul ponte o sul client e si ammette di nuovo il terzo. Nel terzo caso il primo invito al terzo parte dal client. |
| `compete`, `reject`, `expiry` | Richieste contemporanee dai due terminali con ritardo di 620 ms su receive, rinuncia prima del SAS confermato, SAS lasciato senza risposta per tutta la finestra. Callback di gruppo anticipate e ripetute, elenco peer inizialmente vuoto e callback DNS-SD duplicate (modo 7). |
| `loss`, `transfer`, `founder` | Perdita radio simulata che chiude il vero socket di un client o del ponte, recupero autonomo senza ruoli precostituiti, poi partenza del nuovo ponte o del fondatore ora client. |
| `afterStop`, `collision` | Dopo nuova ammissione dal client ci sono quattro identità iscritte e tre radio. Esce il ponte. Stessa soglia di 45 s. Nel secondo caso i seed 5 e 9 del solo backoff riproducono due scelte concordi se si perde il ruolo verificato. Nessuna alterazione delle sessioni, delle conferme o delle scelte crittografiche. |
| `withdraw`, `revoke` | Ritiro del terzo, oppure revoca firmata da chi lo aveva ammesso. Rimozione del diretto e del nome e aggiornamento reciproco dei superstiti. |
| `noLive`, `consent`, `dark` | Due sorgenti senza supporto live, due senza consenso all'inoltro, sospensione della proiezione con timer attivi e successivo ridisegno. Schermo spento Android e Doze rimangono prove fisiche. |

### Che cosa viene iniettato

Per B1 si riusa questo banco (Principio 11, livello 2). Prima di cambiare il prodotto, eseguire separatamente `b1Client` e `b1Owner` sul sorgente 44de036. Impostare `SOURCE_SHA` all'intero SHA da verificare. Il gate controlla i checkout puliti all'ingresso e all'uscita e registra SHA di app e banco, invocazioni, exit code e digest della sintesi. `BANK_NET` seleziona il terzo ottetto del solo loopback, 50 di default. Una sessione alla volta per terna di indirizzi.

Il controllo segue entrambi i diretti a ogni notifica e ogni 100 ms. Verifica nuove posizioni entro 12 s e rifiuta qualsiasi interruzione o campione oltre la soglia P9 durante l'invito facoltativo. Confronta il TXT del servizio simulato con l'indizio della replica senza esportarlo. Dopo l'errore verificare esito visibile e ripetere l'invito fino alla mappa a sei direzioni. Restano le soglie di 60 + 2 s per la scadenza e 45 s per il recupero se manca la prova di sicurezza.

| Casi B1 | Stimolo |
|---|---|
| `b1Client`, `b1Owner` | Eccezione prima della consegna di richiesta P9 o apertura DNS-SD. Poi rifiuto e nuovo tentativo con due conferme. |
| `b1Code`, `b1Close` | Stesso errore prima dell'invio del codice o della sua chiusura dal ponte. |
| `b1Add` | Android respinge l'aggiunta del servizio pubblico dopo rimozione dell'indizio. |
| `b1WaitClient`, `b1WaitOwner` | Scadenza effettiva senza conferme, coppia in movimento durante il SAS e reinvito. |
| `b1Ack`, `b1Late`, `b1Remove` | Risposta persa dopo esecuzione nativa, annuncio installato con callback tardivo oltre il deadline simulato di Android, rimozione pubblica respinta. Esigere cleanup e recupero verificato. |
| `b1Throw`, `b1Stall` | Eccezione dopo aver installato il servizio oppure risposta a Flutter ritardata di 9 s. Il limite di 8 s copre rimozione e aggiunta, ciascuna con due callback da 1,5 s e un retry dopo 350 ms. Esigere rilascio, assenza di servizio pubblico e coppia recuperata. |

### B2 · cambio di ponte dopo Stop e nuovo SAS

[Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8038087002). Stesso gate, stessa matrice, stessi limiti. In ciascun caso salvo `b2Four` riusare il percorso di `afterStop` fino a quattro identità per tre radio. Leggere il successore dal ruolo P9 dopo il link interno autenticato. Oscurare il DNS-SD del ponte, provocare la perdita e ripristinare solo la visibilità. Vietati Stop, inviti, conferme o avvii comandati durante il recupero. Misurare dal guasto e dal rientro, entro 45 s ogni volta. Verificare due direzioni fra i superstiti, continuità con FreshPair al rientro, due spostamenti per il trio con sei direzioni e marker a ogni variazione. Verificare l'assenza di SAS e la stabilità delle chiavi durante il recupero. Niente nomi o chiavi nei log.

| Caso | Evento isolato e vincolo |
|---|---|
| `b2Early` | Rientro anticipato durante la prima autenticazione. Trattenere la prima receive sul successore fino alle due scritture client e altri 400 ms. Esigere zero chiusure e un solo dial per client. Il primo ciclo misura direttamente il trio dalla perdita. Secondo ciclo con la coppia isolata. |
| `b2BusyHost`, `b2BusyDial:201:5` | Un callback BUSY (2) di creazione o connessione. Dopo il rilascio confermato sullo stesso ID, riprovare il ruolo senza sorteggi, con nuovo match lato client. |
| `b2Clean:120:1`, `b2Fence:021:5` | Una o due richieste stopAll trattenute prima dell'adapter. Vietato iniziare un'altra radio prima di una risposta positiva sullo stesso ID. Solo nel controllo con due errori esigere il blocco e provare esplicitamente l'azione utente di rilascio. |
| `b2Return:210:11` | Due sorteggi sfavorevoli farebbero creare due gruppi al vecchio ponte, ancora separato dalla coppia. Esigere la ricerca della coppia. |
| `b2Cycle:102:11`, `b2Founder:201:1` | Due perdite di ponti successivi, oppure Stop del fondatore dopo il suo ritorno come client. |
| `b2Four:021:11` | Quattro controller e chiavi distinti attivi. Assenza temporanea di un client, ammissione di un quarto, rifiuto del socket eccedente a gruppo pieno e riuso dello slot liberato. |

Nel caso `b2Four` il client fuori portata può conoscere ancora soltanto tre titoli. B6 può programmare una ricerca senza sorteggiare il prossimo ruolo. Il conteggio dei sorteggi rimane diagnostico. Entro 12 s dal ritorno esigere un tentativo, apertura nativa, chiusura del contatto e conferma di `stopAll`, con i due slot del ponte conservati e senza SAS, presenza o dati sul client respinto. Esigere di nuovo i sei versi sul gruppo a capacità piena, poi una nuova chiamata e il riuso dello slot entro 45 s dalla sua liberazione. Rimangono le verifiche di movimento, marker, identità e continuità.

Solo il generatore del backoff e dei ruoli casuali è ripetibile. Seme 1, salvo 5 sui due superstiti in b2BusyDial e 8 sul ponte iniziale in b2Return. L'ordine delle chiavi rimane casuale. Il banco controlla separatamente entrambi i ruoli e registra le lettere sintetiche. Le prove controller B2 con 4 e 20 ticket verificano anche il ritorno al backoff ordinario senza un ruolo o dopo un secondo BUSY.

### Confini del banco

- `bank.dart` collega i tre controller a canali distinti. Il messenger di test trasporta byte StandardMethodCodec al processo JVM. Il codec Android, il bridge, le repliche, i controlli di consenso e i socket sono quelli dell'app. Il listener usa porte TCP reali su loopback. Non avviare due copie sulla stessa terna di indirizzi.
- `TcpRig.java`, `fake/` e `Owners.kt` rappresentano i servizi Android non disponibili sul computer. Le risposte di discovery, gli eventi del gruppo e l'ordine dei callback sono sintetici. Il provider consegna campioni controllati, con tempi di sistema e stimoli distinti per autore. La sorgente può mancare prima della valutazione nativa. Nessuna alterazione dei dati restituiti al controller.
- `seed49_test.dart` usa il Dart e Kotlin di b292a7e e scrive due membri di una coppia attiva più un'altra uscita su C, con punti e autorizzazioni. La copia precede Stop. `Store.kt.in` usa il codec dello stato estratto da quella revisione e le funzioni dei punti di quella stessa versione. Il secondo processo apre la copia con il proprio codice. I file temporanei sintetici sono separati per istanza, locali e distrutti all'uscita. Nessun accesso al database dei telefoni. In questa simulazione la persistenza su file sostituisce Android Keystore e SQLite. Non si prova un aggiornamento del sistema operativo o dello stato radio Android.
- `field_test.dart` controlla ogni autore sul ricevente effettivo, l'evoluzione dei punti e le proprietà visibili dei marker a coordinate precise. Le approvazioni programmatiche avvengono dopo confronto SAS, con verifica del mancato accesso dopo una sola conferma. La UI esegue il tap di reinvito e il rendering della mappa. L'inserimento iniziale dei parametri parte dal controller. Non si simula l'intero percorso del sistema operativo.

### B3 · ultimo ammesso, dal campione al marker

Usare la stessa revisione di questo banco sui due checkout puliti. Provare separatamente `b3Cold:210:1`, `b3Open:201:5` e `b3Gps:102:11` sulla base 77cfb10. Uno STOP termina quella serie. La riga `owner/first/last` associa i ruoli alle lettere degli apparati sintetici. Le coppie di lettere sono sorgente e destinatario. Ogni insieme richiesto è esatto, incluse le direzioni assenti. La soglia resta 12 s dalla disponibilità per aggiornamento e 45 s per il rientro. Si mantengono le soglie P9 e i controlli missing/stale/noLive.

- Nei casi B3 una lettura non rinnova il tempo. `b3Pulse` distingue il supporto precedente all'autenticazione, un singolo autore aggiornato e un secondo autore aggiornato a posizione invariata, senza vertici. `b3History` usa invece anche due vertici precedenti, negati con flag 11 e condivisibili con 5. Si provano movimenti separati, un secondo aggiornamento e marker nei sei versi. `b3Return` interrompe il socket dell'ultimo ammesso e verifica recupero e altri due aggiornamenti.
- `b3Mixed` nega l'inoltro al primo client. `b3Receive` lo nega all'ultimo, che deve ricevere entrambe le posizioni anche dopo la pulizia dei diretti usata alla ripresa. I contatori di passaggio fra slot del ponte non ispezionano i contenuti. La prova di consegna richiede riscontro autenticato del campione.
- `b3Cold` monta la mappa privata prima dei due diretti, `b3Open` dopo. Gruppo vicino, sito sintetico lontano dal centro iniziale, GPS locale tardivo. Confrontare conteggio recente, punti dei marker e loro effettiva presenza nel rettangolo dello schermo. Controllare il ritorno alla vista pubblica senza ereditare il centro privato. `b3Pan` verifica il gesto precedente. `b3Gps` usa tre LocationFusionService, sensori e Geolocator simulati, in tempo reale con campioni ogni 5 s. Limite di preparazione 30 s per ottenere stime utilizzabili, distinto dall'attesa per la consegna. L'ultimo usa il singleton letto da MapPage. Rilevare la visibilità prima e dopo il primo fix locale, senza inventare la posizione propria.
- Il gate include anche `b2Cycle:021:11` nel recupero automatico. Il seme +49 è il controllo preesistente del banco. Non costituisce una prova di aggiornamento dell'APK.

### B5 · rientro dopo Stop

[Rapporto e limiti](../../../docs/outdoor-50/b5.md) · [esecuzioni](../../../docs/outdoor-50/b5/invocations.txt). Per B5 il riferimento applicativo è +51, Enterprise main `b4dfed0`. Le prove B5 sono esplicite. Usare `FIELD_SQL=1`. Come per B4, il seme +49 è un controllo separato. Ogni caso B5 crea la propria uscita. Servono un checkout pulito per il banco, uno per il codice in prova e uno per la +49. Impostare `KIT` come sopra. Esempio dal repository, in directory libere.

```bash
git worktree add --detach ../b5-oracle cf4898a
git worktree add --detach ../b5-before 067da52
git worktree add --detach ../b5-after 76ecaf5
git worktree add --detach ../b5-seed b292a7e
F=../b5-oracle/experiments/wifi_direct_offline_lab/field50
OLD=../b5-seed/ConvoyMeshApp
export FIELD_SQL=1 B5_RX_MS=60 B5_LEAD_MS=820
BANK_NET=111 bash "$F/gate.sh" ../b5-before/ConvoyMeshApp "$OLD" "$KIT" b5Field
BANK_NET=143 bash "$F/gate.sh" ../b5-after/ConvoyMeshApp "$OLD" "$KIT" b5Field
```

Eseguire i due comandi separatamente. Una prova rossa si ferma al primo STOP. Il secondo comando usa lo stesso oracolo. Per gli altri scenari usare il commit `bench` riportato nell'esecuzione corrispondente. Non condividere checkout né sottorete fra processi concorrenti. Per il confronto temporale conviene un host scarico. Stimare circa dieci minuti per la sequenza integrale dopo la preparazione.

- `b5Field` ripete primo tentativo senza scoperta, coppia, trio, Stop, due tentativi, revoca, terzo tentativo e rientro dal compagno. Orologi reali, nessuna perdita pilotata al rientro. `b5Expiry`, `b5Repeat` e `b5Cleanup` isolano una scadenza, quattro consecutive e la finestra fra azzeramento locale e conferma di rilascio. Solo nell'ultimo caso si ritarda `closeLink` di 250 ms.
- `b5Short` riprova subito, `b5First` verifica il primo terzo dopo 310 s, `b5Keep` conserva il vecchio titolo. `b5Owner` inverte richiesta e conferme. `b5Flip` cambia ponte prima dello Stop. `b5Gap` sospende per 35 s il supporto live di una sorgente e ne verifica la ripresa. `b5Fin` ritarda di 40 s la notifica TCP solo se il client stesso chiude.
- `b5Fast` è la sola riduzione che avanza di 310 s i due orologi dei controller della coppia. `b5Read` e `b5ReadOwner` allineano la conferma al tick del ponte dopo almeno 18 s di lettura. `b5ReadStall` e `b5ReadLimit` trattengono la risposta per verificare le due scadenze. `b5Edge` e `b5EdgeOwner` incrociano la ricerca volontaria prima della nuova ammissione.
- `B5_RX_MS` aggiunge un tempo uniforme prima delle ricezioni P9 nel caso B5. `B5_LEAD_MS` è l'anticipo richiesto per il tocco rispetto al prossimo tick stimato. Non pilota i timer. Misurare l'ordine effettivo. Il caso discriminante richiede elenco cresciuto, tick del compagno, secondo peer autenticato, in quest'ordine. Per la lettura lenta serve invece la sequenza fine SAS, tick del ponte, secondo slot verificato. Un PASS fuori fase è un controllo e da solo non prova la correzione.
- La presenza di due peer su tre dispositivi non basta. Servono i primi sei versi entro 12 s dall'ultimo consenso, i cambi successivi entro 12 s ciascuno, età fresca, controlli per autore e riscontro visivo sui tre widget. Almeno 105 s di cambi in `b5Field` e `b5Fin`, 35 s negli altri rientri positivi. La fase di osservazione dopo una perdita serve a misurare la ripresa senza riqualificare il caso.
