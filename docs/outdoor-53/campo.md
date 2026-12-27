# Collaudo fisico da eseguire dopo i gate +53

Obiettivo primario per ogni tentativo, anche senza SAS, è ottenere l'ultima tappa provata da entrambi i lati e la prima divergenza. I test sintetici non attestano la radio. Usare tre alias di collaudo diversi, assegnati privatamente, qui A, B e C. Nessun identificativo reale nella PR.

## Preparazione

1. Prima della distribuzione verificare il gate API35 con dati sintetici. Sui telefoni partire dalla +52, annotare versione, dati riconoscibili, consenso, uscita e coda. Verificare che siano conservati dopo l'aggiornamento firmato +53 sul posto. Nessuna disinstallazione, cancellazione, reset radio o riassociazione preventiva. Se l'upgrade fallisce conservare lo stato e fermarsi.
2. Allineare gli orologi UTC e annotare lo scarto. In Test log controllare la versione. Espandere la diagnostica privata, scegliere su ogni telefono l'alias concordato, diverso dal profilo, e accettare solo se informati. Sul consenso EU preesistente estendere a uscita finita. Una coda locale da conservare va esportata prima di una revoca. Verificare alias e contatori in vista chiusa. Separare le prove di revoca dai tentativi radio.
3. Prima prova ravvicinata e schermi attivi, Wi-Fi e localizzazione accesi, Bluetooth spento e nessuna rete con Internet. Verificare permessi e stato dell'uscita. Annotare in privato modello, versione Android, ora, distanza indicativa, ruolo e cambio di stato, senza coordinate o codici. Non cambiare più variabili insieme.

## Esecuzione e criteri

- Da **Avvia uscita**, A crea e B richiede ingresso. Comunicare il codice solo fra tester. Registrare tempi fino a codice visibile, ricerca, richiesta Android, SAS su entrambi, conferme e collegamento. Se il SAS differisce rifiutare. Lasciare scadere il tentativo prima di un singolo retry e osservare il rilascio. Ripetere invertendo A e B in una prova distinta. Se necessario ripetere una coppia con C per separare ruolo e dispositivo. In caso di arresto non forzare l'ingresso, salvare comunque i riscontri.
- Nella coppia viva avviare un invito al terzo senza ricreare l'uscita, prima dall'owner e in una prova distinta dal client. Controllare scambi A↔B durante attesa, eventuale rifiuto e seconda richiesta. Annotare chi ha chiesto l'invito, chi vede il SAS e chi può confermare. Se l'invitante e l'entrante non possono confrontare il SAS, segnare il requisito fallito. Non trasferire conferme. Per continuare usare un invito esplicito del ponte in una prova separata.
- Dopo ammissione verificare **A→B, A→C, B→A, B→C, C→A, C→B**. A turno ogni mittente cammina lentamente mentre gli altri osservano un aggiornamento nuovo, direzione, età e coerenza del nome. Annotare sei esiti distinti. Un pallino persistente o tre nomi non bastano. Durante una mancanza di fix valutare la presenza indipendentemente dal movimento.
- Allontanare fisicamente un client senza Stop. In una seconda prova allontanare il ponte e verificare anche la perdita del fondatore se diverso. Tenere un'assenza oltre 300 s per attraversare la rotazione storica, con prove bidirezionali periodiche sui superstiti. Distinguere coppia intatta da ricostruzione necessaria quando si perde il ponte. Al rientro di un membro valido attendere recupero automatico senza codice, nuovo invito o SAS. Cronometrare interruzione, ricostruzione e primo aggiornamento in ciascuna delle sei direzioni. Registrare anche i vuoti transitori.
- Eseguire separatamente Stop volontario, revoca di un membro e ritiro confermato usando gruppi di prova. Stop non deve riavviare da solo la sessione. Un membro revocato o ritirato non deve rientrare grazie a vecchi dati. Distinguere ritiro pendente da ritiro recepito. La revoca del consenso diagnostico ha effetti diversi da quella dell'appartenenza.
- All'aperto osservare due minuti da fermi, un tratto a piccoli passi molto lenti con soste, una pausa con perdita naturale di fix se disponibile e la ripresa. Annotare tempi del primo campione e del primo utilizzabile a provider appena richiesto e già attivo. Confrontare presenza, età, riancoraggi, avanzamenti, segmenti e posizione visualizzata. Segnalare salti senza inventare percorsi. Confrontare con uno stesso intervallo sugli altri telefoni.
- A uscita finita controllare coda offline e riapertura dell'app, esportare il JSONL privato localmente, ripristinare Internet e controllare ripresa automatica o **Sincronizza ora**, ultimo esito, accettati, coda e respinti. Confrontare gli UUID e le sequenze con EU dopo l'indicizzazione. Un errore di upload non è un errore radio. Verificare revoca diagnostica solo dopo aver salvato le prove, con consenso specifico del tester. Una volta revocata non devono più partire nuovi invii.

## Lettura di una finestra P9

Selezionare `cm_diag_p9_window`, build e versione esatti. In privato raggruppare per `installation_id`, `session_id` e `tester_alias`, deduplicare per `uuid` e ordinare per `seq_no` e indice nella lista `radio_trace_v2`. La sequenza include anche manifest e transizioni della sessione. La prima posizione mancante fra sole finestre non dimostra perdita. Usare UTC per il confronto fra telefoni e orologio monotono solo sullo stesso telefono. Un alias non prova identità né contemporaneità.

| Indice | Significato |
| --- | --- |
| 0, 1 | UTC alla ricezione Dart in ms e tempo monotono in ms dalla partenza della sessione Dart |
| 2 | Numero del tentativo entro la sessione, 0 prima della prima radio. L'invito laterale conserva la radio e si distingue per sequenza ed evento `invite` |
| 3, 4 | Tappa ed esito da vocabolario chiuso |
| 5 | Valore secondo la tappa, −1 se assente. I conteggi e codici Android sono saturati a 255 |
| 6 | ID chiamata entro il tentativo per Android, 0 per notifiche. Per `fix` è la maschera degli esiti |
| 7, 8 | Tempo monotono dall'avvio dell'osservatore Android e durata della chiamata in ms. −1 se non applicabile |

- `intent` precede le richieste di permesso. `environment` contiene i bit 1 permesso runtime, 2 supporto Direct, 4 servizio P2P, 8 Wi-Fi, 16 localizzazione, 32 stato P2P, 64 posizione precisa, 128 Wi-Fi nelle vicinanze. Leggere con `locationPermission` e `mode`. `attempt` identifica il ruolo richiesto. `connectionInfo` mostra il ruolo ottenuto. Un owner radio non prova chi ha fondato il gruppo.
- Incrociare `advertisement` e `createGroup` con `dnsListener`, `add_request`, `query`, `dnsService`, `dnsTxt` e `peersChanged`. Distinguere richiesta accettata, TXT mancante o diverso, `requestPeers/received` con conteggio grezzo, `filtered` con conteggio rimasto, decisione Dart `peers`. Per `ignored` i valori 1/2/3/4 indicano owner, dial in corso, discovery non pronta o lista malformata. Mancanza di notifiche durante l'ascolto non equivale a errore Android.
- Sullo stesso ID cercare `call`, callback, esito ed eventuale `late`. Per requestPeers, connect e connectionInfo 5 s è una soglia di osservazione senza intervento. Per le azioni Android è mantenuto il timeout operativo di 1,5 s e per la verifica di cleanup 350 ms. Una chiamata senza risposta prima di interruzione o fine finestra non è una callback certamente persa. Cercare anche `stale`, `interrupted`, `background`, `timeout`, `release`, `removeGroup`, `cleanupCheck`, `cleanupPending`, `busyRetry`, `retry` e `stop`.
- Seguire `dial`, `connect`, `formed`, `socket`, `socketOpen`, `sasShown`, `confirmed`, `admitted` e `linkUp`. `socket/ignored` distingue socket già armato (1) e client senza dial (2). `invite/owner` porta 1 per richiesta inoltrata e 0 per owner localmente attivo. Non confondere la chiamata al listener con l'apertura del socket.
- `provider` indica richiesta, riuso o indisponibilità dello stream locale. Per `fix` il valore è l'età in ms alla ricezione, negativa ricondotta a −1. Bit 1 stima fresca, 2 utilizzabile, 4 grossolana, 8 scartata, 16 riancoraggio, 32 aggiunta alla traccia, 64 fallback. Confrontare `peersNow`, `directNow`, `freshNow` e `vertices`. Non si può ricostruire la geometria da questi dati.
- Limiti per finestra Dart, fino a 80 righe, campioni GPS e Android ammessi solo entro le prime 64, `trace_omitted` per gli scarti. L'osservatore Android limita a 128 notifiche per intervallo di 15 s per radio, con segnale `truncated` al limite. Se c'è saturazione, fine anticipata, perdita di coda o skew, riportare incertezza e ultimo evento osservato. Non inferire da assenze.

Per la PR usare soltanto aggregati e questa scheda sintetica per ciascun tentativo. Conservare log, identificativi e alias effettivi nel perimetro privato.

| Prova e ruoli astratti | UTC e durata | Ultima tappa per lato | Prima divergenza | Interruzione e ripresa | GPS e sei flussi | Coda ed esito EU | Limite o esito |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Da compilare in campo | — | — | — | — | — | — | RF_UNVERIFIED |
