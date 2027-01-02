# Lettura bilaterale EU 330212 · procedura per il gate successivo

**Replay offline, controllo separato della compatibilità EU in sola lettura.** La procedura riusa il [verificatore strutturale](../dns-eu/verify.py). Per il campo usare **[readback.py](readback.py)**, che esige anche l’identità delle due installazioni e delle sessioni, valuta la cronologia locale e verifica separatamente l’allineamento. È un programma offline. Non contiene accessi alla rete o credenziali.

## Prima della lettura

Su un supporto privato compilare il piano con quanto osservato localmente, indipendentemente dagli eventi trovati su PostHog. Gli esempi di orari sono fittizi e mostrano orologi civili differenti. I segnaposto vanno sostituiti per intero. La versione deve includere il codice dopo `+`. Verificare a parte che versione e commit coincidano con l’artefatto esatto autorizzato.

```json
{
  "project_id": 330212,
  "build_commit": "<40 cifre esadecimali>",
  "app_version": "<versione-outdoor+codice>",
  "trial": "<64 cifre del riferimento comune>",
  "return_ms": [46200, 46700],
  "sides": [
    {
      "installation_id": "<64 cifre A>",
      "session_id": "<UUID P1 A>",
      "from_utc": "2026-12-30T08:00:00Z",
      "to_utc": "2026-12-30T08:03:00Z",
      "arm_ms": [0, 550],
      "stop_ms": [80300, 80600]
    },
    {
      "installation_id": "<64 cifre B>",
      "session_id": "<UUID P1 B>",
      "from_utc": "2026-12-30T08:00:43Z",
      "to_utc": "2026-12-30T08:03:43Z",
      "arm_ms": [120, 690],
      "stop_ms": [80400, 80800]
    }
  ]
}
```

- **Prima di iniziare** verificare i riferimenti di installazione rispetto alla fonte precedente attendibile, la stessa uscita e i membri nel controllo preliminare. Trascrivere integralmente i riferimenti delle installazioni. L’alias non consente di ricostruirli.
- **Durante l’unica prova** usare un solo cronometro indipendente. Per ogni lato annotare in millisecondi la fascia da prima del tocco di attivazione alla conferma sul pannello. Includere il margine per ritardo di lettura, differenza tra le origini Dart e Android e possibile deriva sull’intera prova. Scegliere lo zero del cronometro abbastanza presto per mantenere limiti non negativi. Annotare analogamente la fascia del rientro fisico dopo la perdita e l’istante di Stop per ciascun telefono. Conservare separatamente i riscontri sul collegamento e sulla perdita. Usare `null` dove manca un intervallo attendibile. Non ricavare gli scarti dal server o dal risultato desiderato.
- **Alla chiusura** rilevare su ciascun telefono l’UUID della sessione della prova e confrontare il riferimento comune prima di qualsiasi riarmo. Se manca il primo handshake o i riferimenti divergono, usare `trial: null` nel piano. La coppia rimane inconcludente. Conservare i riepiloghi individuali autorizzati. Per ogni telefono annotare anche due istanti UTC del suo orologio civile, uno precedente all’avvio e l’altro successivo alla finalizzazione. L’intervallo include l’estremo iniziale ed esclude il finale. Usare il periodo di raccolta, anche se la rete torna giorni dopo. Se manca un identificatore indispensabile, tenere il lato disponibile e interrompere il giudizio bilaterale.

## Lettura privata completa

Solo con l’eventuale successiva autorizzazione, verificare nel servizio la regione EU, il progetto **330212** e l’accesso in sola lettura. Il codice controlla il numero dichiarato nel piano. La provenienza effettiva dei dati deve essere controllata dall’operatore. Non depositare piano, identificatori, query compilate, risposte o screenshot in PR.

1. In questa directory, in ambiente privato con Python 3, generare la proiezione HogQL con `python3 -IB readback.py piano.json --query 0`. Eseguire la sola SELECT nell’editor del progetto verificato, senza altri filtri o campionamento. Il filtro usa soltanto gli UUID delle sessioni annotate. Include start, finestre, turni, manifesti intermedi e finale anche senza tag. La query proietta solo i campi previsti. Per i campi privati esplicitamente proibiti verifica la presenza senza restituirne il contenuto.
2. Con il connettore usare **testo nativo senza `--json`, con `truncate: false`**. Conservare il solo valore `results` di ciascuna pagina come stringa JSON, con intestazione completa e tutte le righe inalterate. Se il servizio fornisce direttamente una matrice JSON integrale senza intestazione, il lettore accetta anche quella. Le otto colonne in ordine sono posizione, totale, UUID evento, istante UTC, evento, pseudonimo P9, presenza di campi proibiti e array di scalari JSON della proiezione. La stringa vuota in una cella significa proprietà assente. I tipi sono conservati. Il verificatore rimette il pseudonimo dell’evento in `properties.distinct_id` e interpreta l’istante UTC esplicitato dalla query.
3. Per pagine successive usare `--query 32`, poi `--query 64` e così via fino all’ultima posizione uguale al totale. Tenere i valori di pagina in un array JSON, ad esempio `[prima_matrice, seconda_matrice]`, senza concatenarle in un’unica pagina. Anche per una sola pagina usare l’array esterno. I dati devono essere stabili. Con conteggi cambiati, posizione mancante, pagine sovrapposte o risposta tagliata sospendere il giudizio. Il programma limita l’input a 16 MiB e 8192 righe.
4. Verificare con `python3 -IB readback.py piano.json < pagine.json`. Il programma non stampa identificatori. Mostra le righe uniche e i turni per lato dopo il controllo dei riferimenti, anche senza primo handshake se le righe sono disponibili. Con input insufficiente emette `INCONCLUSIVE/RETRY_DIAG` e termina con codice 1. I totali da soli non autorizzano interpretazioni. Una conferma HTTP può precedere o mascherare una lettura parziale. Tenere separati stato locale, coda, ACK e dati effettivamente interrogabili.

**Riscontro CM_Work1 su soli letterali sintetici in EU 330212.** A parità di proiezione di 152 campi e `truncate: false`, con `--json` sono arrivate 15 delle prime 32 righe. In testo nativo sono arrivate 32 + 8 righe su 40, incluse le repliche esatte. Conservare anche le repliche. In caso di taglio scartare la lettura incompleta e acquisire nuovamente pagine intere da offset 0. Mai riempire, ricucire o rinumerare i frammenti. Il delta del produttore verifica questi due formati localmente senza altra interrogazione del servizio.

Il rendering di UTC con millisecondi, l’UUID, il trattamento di `distinct_id` e la fedeltà dei tipi nella nuova P1 richiedono ancora una verifica sul servizio. L’eventuale rimozione dei due flag di instradamento è già gestita dal verificatore originale. Se la proiezione non è disponibile o non conserva i dati attesi, interrompere con esito inconcludente. Non aggiungere valori predefiniti e non estrarre proprietà grezze per aggirare il problema.

## Interpretazione

- `STRUCTURE_MATCHED` richiede entrambi i lati attesi, versione, codice, SHA, periodo, sessioni e prova attesa, controlli originari di duplicati, catena, sequenze e copertura. Ogni telefono deve superare il controllo temporale locale descritto sotto. Transizioni multiple non ordinabili nel medesimo turno o tempi civili regressivi restano inconcludenti.
- `OVERLAP_CONDITIONAL` richiede controllo positivo simultaneo entro i margini, perdita su entrambi prima del rientro, e una prima coppia di turni complementari di recupero attribuibile con certezza entro i margini. Per ogni lato l’inizio è l’accettazione dell’annuncio o della query e la fine è la chiusura del turno. Il programma limita l’intervallo al periodo dopo il rientro e prima dei due Stop. Usa gli inizi più tardivi e le fini più precoci. Se il primo intervallo possibile è incerto non ne sceglie un altro più favorevole. I numeri di turno sono locali. La durata minima è condizionata alla correttezza degli intervalli forniti.
- `EVIDENCE_COMPLETE` e codice 0 indicano che le righe fornite e i riscontri temporali superano questi controlli. Restano da verificare provenienza EU, riscontri di campo, esiti di cleanup e interpretazione degli ingressi e degli scarti. Nessuna attestazione automatica di ingestione integrale o successo RF. La catena P9 controlla ordine e identità degli eventi. Non autentica ogni valore di un client compromesso. Se manca un riscontro necessario vale `INCONCLUSIVE/RETRY_DIAG`.

### Cronologia di un telefono

Il lettore cerca una sola assegnazione delle origini per tutta la sessione. Ogni orologio conserva lo stesso scarto in tutti i turni e le finestre. Le origini effettive Dart e Android includono il margine di misura e di deriva annotato. Come prima, lo scarto fra le due può avere entrambi i segni entro quella fascia. La fattibilità locale non riduce i margini usati per il confronto bilaterale.

1. I tempi dei contatti Dart e dei turni Android partono nell’intervallo di armamento. La sessione Beta può cominciare più tardi. Ogni turno, anche senza contatti, deve rientrare fra avvio della sessione e campione finale P9. L’accettazione DNS precede il contatto e la fine del turno segue il relativo distacco.
2. Il controller osserva l’inizio della prima finestra prima dell’avvio del cronometro Beta. Sommare i `windowMs` individua i tagli sul primo orologio. La scrittura di ciascuna finestra registra `elapsed_ms` sul secondo, anche con ritardo. Il saldo e i conteggi progressivi assegnano in ordine ogni up e down alla sua finestra. Ciascuna transizione deve rispettare sia i tagli sia gli istanti di scrittura. Il valore `linked`, se presente, deve concordare col saldo. Un manifesto intermedio non apre una nuova finestra.
3. Stop può causare un down e precedere il rilascio radio. Il campione finale deve poter seguire Stop, senza imporre un ritardo massimo arbitrario. Turni e manifesto finale portano lo stesso tempo congelato. I 1700 ms di attesa prima della lettura differita non estendono la sessione.

Il controllo confronta le differenze fra origini. Per i campioni troncati al millisecondo usa intervalli semiaperti, così una transizione sul bordo può ricadere su uno dei due lati compatibili. Se i vincoli formano un ciclo incompatibile il lettore restituisce codice 1 prima di calcolare la sovrapposizione. Nessuna correzione dei dati e nessuna sincronizzazione degli orologi civili.

## Verifiche di compatibilità effettuate il 30 dicembre 2026

Il replay è locale. In una verifica distinta e in sola lettura tramite il connettore PostHog, sul [progetto EU 330212](https://eu.posthog.com/project/330212), il catalogo ha restituito gli eventi P9 `cm_diag_session_start`, `cm_diag_p9_window` e `cm_diag_session_summary`. Per le finestre ha confermato i nomi di sessione, installazione, progressivo, commit, versione e codice. La nuova P1 non è stata inviata.

- Eseguita la SELECT generata con due UUID di sessione sintetici. Nessuna riga, otto intestazioni nell’ordine previsto. In una SELECT separata di soli letterali sintetici il connettore ha restituito `results` come tabella testuale anche con `--json`. Le celle per numero, proprietà mancante, booleano e stringa erano rispettivamente `'1'`, `''`, `'true'` e `'"v0.7.7-outdoor+54"'`. Il lettore riconosce la forma osservata senza eseguire il contenuto. Qualsiasi forma incompatibile o abbreviata impedisce il giudizio.
- Controllata la forma di una finestra storica della +54 con la seguente interrogazione limitata. Si riportano solo dimensioni, confronti booleani e tipo. La larghezza 26 è compatibile con UTC e sei decimali. L’effettiva fedeltà della catena P1 va ancora provata con le nuove ricevute.

```sql
SELECT length(toString(timestamp,'UTC')) AS utc_width,
       length(toString(uuid)) AS uuid_width, length(distinct_id) AS distinct_width,
       length(JSONExtractRaw(properties,'session_id')) AS session_json_width,
       length(JSONExtractRaw(properties,'installation_id')) AS install_json_width,
       JSONExtractRaw(properties,'p1_schema') = '' AS no_p1_is_empty,
       JSONExtractRaw(properties,'seq_no') = toString(toInt(properties.seq_no)) AS numeric_json,
       toTypeName([JSONExtractRaw(properties,'build_commit'),JSONExtractRaw(properties,'p1_schema')]) AS projected_type
FROM events
WHERE event = 'cm_diag_p9_window'
  AND properties.build_commit = '0211d69415c87ea210d38f5401e336541ff8e6f4'
  AND timestamp >= toDateTime('2026-12-28 00:00:00','UTC')
  AND timestamp < toDateTime('2026-12-31 00:00:00','UTC')
LIMIT 1
```

```text
utc_width|uuid_width|distinct_width|session_json_width|install_json_width|no_p1_is_empty|numeric_json|projected_type
26|36|64|38|66|1|1|Array(String)
```

Resta simulata la coppia P1 su più pagine. Nessuna operazione di scrittura, ingestione o modifica dello storico.

## Riproduzione del delta offline

Dalla radice della PR, con Python 3.10+ e la base indicata nel repository locale. Lo stesso [test](test_readback.py) usa prima il lettore esatto sottoposto a review e poi quello corretto. Nessun SDK, servizio o dump necessario.

```bash
set -euo pipefail
base=4779abb96e03c8a4af103dc4a4f600f03503fdbf
d=docs/outdoor-54/b6/dns-close
tmp=$(mktemp -d)
git archive "$base" "$d/readback.py" docs/outdoor-54/b6/dns-eu/verify.py | tar -x -C "$tmp"
cp "$d/test_readback.py" "$tmp/$d/"
python3 -IB "$tmp/$d/test_readback.py" --synthetic --time-red
python3 -IB "$d/test_readback.py" --synthetic
git diff "$base" HEAD -- "$d/readback.py" "$d/test_readback.py"
```

`--time-red` richiede che il vecchio eseguibile accetti i cinque casi impossibili e i due controlli validi. Il comando successivo esige il rifiuto dei cinque prima di `STRUCTURE_MATCHED`, conserva entrambi i positivi e verifica separatamente la disgiunzione. Il [resoconto](bench.txt) contiene codici e hash. Per ripetere sul campione del sender finto già disponibile, sostituire `--synthetic` con il percorso privato del campione in entrambi i comandi.

## Confronto con il verificatore strutturale originario

Sul solo file sintetico temporaneo del sender finto usare `python3 -IB test_readback.py fixture.json --baseline` per riprodurre le tre accettazioni del controllo precedente e `python3 -IB test_readback.py fixture.json` per il nuovo controllo. Il primo comando termina con successo se riproduce il difetto. Il [test](test_readback.py) mantiene la forma delle buste e assegna tempi espliciti ai due turni simulati, ricalcolando le catene. Per le pagine simulate il test verifica entrambe le forme del risultato. I casi includono lati con orologi civili diversi, un disallineamento monotono di 28 s correggibile con osservazioni indipendenti, intervalli realmente disgiunti, attivazioni prive di primo collegamento, conflitti, pagine mancanti e ripetute.
