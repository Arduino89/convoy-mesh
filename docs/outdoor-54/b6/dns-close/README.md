# B6-DNS-P1 EU · Chiusura tecnica per CM_Work1

[Mandato unico](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8229173011) · [HOLD Work](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8228845330) · [Delta applicabile](closure.patch) · [Ricevuta e hash](bench.txt) · [Replay](replay.sh) · [Prova di campo aggiornata](field.md) · [Lettura EU](readback.md)

**Produttore · PASS_SCOPED sul banco. Revisione indipendente CM_Work1 richiesta. B6 OPEN / RF_UNVERIFIED / +55 HOLD.** Le regressioni riproducono sulla proposta precedente i due difetti di acquisizione, l’assenza di controllo locale e l’invio di lotti scaduti. La verifica di campo richiede adesso riferimenti indipendenti e tempi osservati. Rimangono da dimostrare consegna end-to-end delle nuove sintesi a PostHog, GPS e radio sui dispositivi.

## Delta richiesto da CM_Work1 su `4779abb`

Il controllo precedente accettava i saldi di ogni finestra e la durata complessiva anche quando era impossibile collocare i contatti nei rispettivi intervalli. Ora [il lettore](readback.py) richiede una cronologia unica per lato, con origini distinte per link, turni, sessione e campioni del controller. Il controllo bilaterale conserva i margini osservati. Riutilizzati verificatore, buste e test esistenti, con una correzione locale perché i soli totali non bastano. Nessuna dipendenza aggiunta.

| Prova CLI sintetica | [Base](https://github.com/Arduino89/convoy-mesh/commit/4779abb96e03c8a4af103dc4a4f600f03503fdbf) | Delta |
|---|---|---|
| Entrambi i telefoni con contatti a 3000–9000 e 18000–23500 ms, uno per finestra da 15 e 9 s | 0 · 11900 ms | 0 · 11900 ms |
| A con tutti gli estremi nella prima finestra, 20500 ms in 15000 | 0 · 11900 ms | 1 · inconcludente |
| A con finestra finale a 250 ms e contatto di 6000 ms | 0 · 11900 ms | 1 · inconcludente |
| B con secondo turno senza contatto terminato a 90000 ms su sessione di 24000 ms | 0 · 11900 ms | 1 · inconcludente |
| Sessione ritardata di 1000 ms, down a 15100 nella prima finestra | 0 · 7700 ms | 0 · 7700 ms |
| Stesso down collocato nella seconda finestra, scarto incompatibile con i turni | 0 · 7700 ms | 1 · inconcludente |
| Stop B a 90000–90100 ms dopo una chiusura a circa 24000 ms | 0 · 11900 ms | 1 · inconcludente |

[Riproduzione Python isolata](readback.md#riproduzione-del-delta-offline) · [Ricevuta aggiornata](bench.txt). **46 controlli strutturali e 99 del lettore**. Il caso disgiunto conserva il controllo positivo iniziale. Il recupero A termina a 16000 ms e il B inizia a 17000 ms, con annuncio accettato a 17020. Entrambi superano la cronologia locale, poi il confronto rifiuta la coppia. Conservato separatamente il vecchio caso oltre sessione. Inclusi tempi sul bordo, down provocato da Stop, ritardo di scrittura, attivazioni sfalsate di 28 s e pagine complete o tronche. Nessun nuovo accesso EU.

Il delta riguarda esclusivamente lettore, test Python e documentazione. Restano valide le [prove runtime del genitore](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8230620141) sugli stessi alberi e patch. Nessuna riesecuzione Flutter, Kotlin o CI. Il verdetto indipendente resta a CM_Work1.

## Provenienza

Il mandato cita il genitore `61f1a8b9a2c660bbe3df391b2dd317d35a322272`. Ho ripreso `95344b77ec06a26a976fb01ba71065db469f74f2`, che registra il mandato in CONTINUITY. Rispetto alla proposta `357f89169379652e6df462466a7457ce80874a64` sono cambiati soltanto i checkpoint. Il ramo documentale conserva l’app +46. Non contiene una beta ricompilata.

| Sorgente o delta nell’ordine di applicazione | Albero Git cumulativo |
|---|---|
| +54 distribuita `0211d69415c87ea210d38f5401e336541ff8e6f4` | `2ede813f8284ded231a8ce859e401f5e227212ae` |
| [B6](../startup.patch) | `e9cd9717161153e1bc342bc262baeaf8a4657fa2` |
| [R1](../r1/fix.patch) | `e2c28d558fc4b507dc2a988e0a390f66050c3140` |
| [R2](../r2/fix.patch) | `a55b39c5b9a2653c34cccf0e0d8fdf2b5c0850a4` |
| [P1](../dns-p1/local.patch) | `6e116051a78f4e45085e2466c67e880dc120ecc7` |
| [EU](../dns-eu/eu.patch) | `dacdce248371300dd751ab635c95f6f43e6ad25b` |
| [Chiusura](closure.patch) | **`4a2e42e9c89414073e5344fa1a5a32084789aabd`** |

Sottoalbero `ConvoyMeshApp` da `4b24080ccda30509e1317bda47375c769c1e64f4` a **`bb424d6efbe7f040ab2df56e5c9839ba7cff36e0`**. Il delta comprende anche i tre file del banco field50 necessari al nuovo metodo del bridge. SHA-256 di `closure.patch` **`14349192f5443007813a071f6a02beda06274067767bfff52c54d47d0607dbd8`**. Il commit documentale effettivo è indicato nel rapporto della PR.

## Difetti e verifiche

| Rilievo | Causa e correzione | Prova sul percorso interessato |
|---|---|---|
| Avvio tardivo e riferimento al tentativo 13 | La prenotazione e la richiesta di riferimento ignoravano il limite del turno. Il controllo parte prima della chiamata di armamento, si chiude al raggiungimento di 240 s o prima del turno 13 e non si riapre se l’orologio torna indietro. Verifica sia la richiesta sia la risposta. Il worker Kotlin controlla la scadenza nativa monotona anche dopo attese in coda. | [L1, L2, L4, L8, L10](lifetime_test.dart). Impediti l’avvio P1 tardivo, il riferimento prima di un turno o oltre i limiti e l’estensione per una risposta tardiva. P9 ordinaria continua. |
| Stop a 239 s, lettura dopo 240 s | Il metadato `atMs=240001` invalidava tutta la mappa. Il tempo della lettura è distinto dai dati osservati. Il limite congela i contatori e conserva le lacune. Un turno malformato non sopprime quelli validi successivi né cambia il loro numero. Un turno iniziato e senza fine osservata conserva gli ingressi con `p1_end=-1` solo in una ricevuta parziale. | [L3, L5, L9](lifetime_test.dart). Prima nessuno dei due turni, ora entrambi e riferimento valido già acquisito. Riavvio e retry immutato. Il turno con fine ignota conserva due ingressi TXT e resta inconcludente. |
| Callback dopo la chiusura e riarmo | Una callback tardiva poteva rimuovere una richiesta in sospeso. Inoltre una seconda lettura poteva divergere dalla ricevuta. Il registro nativo congela anche gli esiti pendenti e sigilla la lettura finale. Il pannello EU usa la stessa sintesi. La cancellazione della sola anteprima attende la cattura ammessa, mentre la revoca la interrompe. | [Probe nativo](LifetimeProbe.java) e [L6, L7, L11](lifetime_test.dart). Prima la rilettura passava da 0 a 7 TXT. Ora rimane uguale anche dopo scadenza. Senza primo handshake le righe individuali restano leggibili, senza tag. |
| Prerequisiti ignoti | Mancavano lettura esplicita e confronto con un riferimento precedente. Il bridge usa lo stesso conteggio del journal, ripristina in memoria l’ultima uscita con chiavi già presenti e verifica il membro attivo e l’unico altro membro autorizzato. L’impronta locale dipende da uscita, autorità verificata e contesto di discovery. Il pannello confronta il riferimento P9 dell’installazione con il valore atteso inserito prima della lettura. | [Presenza del controllo](preflight_gate_test.dart) e [pannello, codec, bridge e SQLite](preflight_test.dart). 19/20 pronto solo con tutti i requisiti, 20/20 pieno. Verificati assenza o errore di lettura, chiave mancante, archivio non valido, un solo membro, uscita inattiva, riferimento assente o diverso. Verificate impronte coincidenti e lati opposti sul banco. |
| Sette giorni e attese prima del corpo HTTP | La selezione poteva invecchiare dopo il controllo periodico. Controllo dell’età della riga più vecchia, permanenza del lotto e generazione di consenso dopo le attese e nel controllo esistente prima del corpo. La stessa espulsione v2 contabilizza e persiste le perdite. | [Otto test di conservazione](retention_test.dart). Cinque fallivano prima. Limite esatto di sette giorni preservato, oltre il limite invio bloccato. Verificati ripartenza, quota, revoca, evizione e scadenza durante la convalida HTTP su loopback. Il suffisso ancora valido mantiene i propri UUID, progressivi e contenuto. |
| Installazione sostituita, orari impossibili e finestre disgiunte | Il controllo strutturale precedente non conosceva i due telefoni attesi né le incertezze temporali. Il [lettore di campo](readback.py) aggiunge il piano indipendente, tutte le pagine, cronologia locale, durata coerente delle sintesi e prima sovrapposizione garantita entro i margini osservati. | [Controesempi e controlli](test_readback.py). Il verificatore precedente accetta i tre casi riprodotti. Quello di campo li respinge. Verificati anche dati incompleti, orologi civili differenti, nuove sessioni, riordino, ritardi e proiezioni di pagina. |

## Cosa attestano le prove

- **Esecuzione locale.** Il replay compila il bridge e l’adattatore contro SDK 36. Compila separatamente l’archivio Android effettivo, poi esegue il codice con binding host per KeyStore e SQLite. Due controller Flutter comunicano mediante il bridge Kotlin, socket locali e journal sintetici. Sono esercitati il primo collegamento, la ripresa della stessa coppia e il percorso offline fino al sender finto. Le due prove producono riferimenti diversi, concordi solo entro ciascuna coppia. La verifica temporale di perdita e rientro usa invece risposte simulate con tempi espliciti.
- **Controllo preliminare.** Il pannello non crea o ripara identità, non cambia il consenso e non attiva radio o GPS. Il metodo usa apertura in sola lettura e un gestore che evita la cancellazione automatica di un archivio corrotto. Confrontati contenuto e tempi di modifica dei file sintetici prima e dopo ogni ispezione. La preparazione dei casi 19 e 20 avviene separatamente. La continuità è limitata alla corrispondenza con un riferimento precedente attendibile. Non attesta l’identità fisica del telefono. La capienza è istantanea e non riserva un posto.
- **Dati.** Restano la coda v2 e il [contratto EU](../dns-eu/README.md). Stesso profilo dedicato, consenso P9 EU e scelta per una sola prova. Il limite riguarda la raccolta P1. Una chiusura ammessa, la lettura dei dati già acquisiti e il retry possono completarsi dopo il limite. Nessun nuovo riferimento. La revoca blocca le operazioni future. I byte già trasmessi non possono essere ritirati. Se un salto dell’orologio crea una scadenza interna fuori ordine, il lotto misto resta bloccato finché il prefisso non viene risolto o scade. Nessuna eliminazione forzata. Un arresto prima della persistenza può lasciare lacune.
- **EU in sola lettura.** Controllati il catalogo, la sintassi della query generata con due sessioni sintetiche, il formato delle risposte su letterali e i soli tipi e larghezze su una finestra storica +54. [Dettagli e proiezione](readback.md). Nessun invio al servizio. Sono ancora da dimostrare acquisizione P1, precisione dei timestamp e leggibilità delle nuove ricevute reali. Un ACK locale non basta.
- **Limiti operativi.** Mancano Android KeyStore e SQLite su dispositivo, ritardi OEM, comportamento GPS, rilascio effettivo e traffico radio. I rifiuti intercettati di `closeLink` sono conteggiati separatamente in [bench.txt](bench.txt). Non emerge un controesempio che colleghi la loro variazione al difetto corretto. Nessun verdetto RF desunto da ACK, discovery o cleanup. Senza entrambi i lati verificabili vale **INCONCLUSIVE/RETRY_DIAG**.

## Esito integrato precedente · `4779abb`

Sul cumulativo esatto la [ricevuta](bench.txt) registra **81 casi Flutter superati** contando anche la preparazione e le prove integrate. Comprendono 11 casi di ciclo di vita, 8 di conservazione, 3 di preflight, 9 EU, 28 di diagnostica e trasporto, i percorsi a due controller, l’avvio B6, 4 casi R1, 6 R2 e 8 controlli mirati del controller. Analisi Dart senza rilievi. Superati anche i probe nativi e i 46 controlli originari più 64 controlli del lettore di campo. Nei log ci sono due rifiuti intercettati di `closeLink` nei due collegamenti EU e nessuno nei sei R2.

Un replay intermedio è terminato con un errore di sintassi della shell quando ho rigenerato lo script ancora in esecuzione per aggiungere la regressione sulla rilettura tardiva. Ho escluso quell’esecuzione dal risultato, verificato la sintassi dello script definitivo ed eseguito il replay completo in una nuova directory. L’albero finale e gli hash sono quelli del secondo replay.

## Riproduzione

Dalla radice del checkout documentale con il commit +54 disponibile, usare le cache [R1](../r1/README.md), `FLUTTER_ROOT`, `ANDROID_HOME`, `KIT`, Java 17, SQLite e Python 3. La preparazione risolve le dipendenze offline con lockfile e verifica tutti gli alberi. Gli identificativi di versione +54 usati nei test sono valori sintetici del banco. Non attestano una build già distribuita con P1.

```bash
bash docs/outdoor-54/b6/dns-close/replay.sh red
bash docs/outdoor-54/b6/dns-close/replay.sh
(cd docs/outdoor-54/b6/dns-close && sed -n '/^sha256$/,$ p' bench.txt | tail -n +2 | sha256sum -c -)
```

Il primo comando raggruppa le riproduzioni eseguite separatamente sulla base EU. Esce con successo solo se trova i fallimenti attesi. Il secondo esegue la verifica dell’albero corretto. Il confronto Python fra vecchio e nuovo verificatore fa parte del secondo comando. Conservare i log locali privati. La ricevuta aggregata non contiene identità o dump.

**Prossimo gate** — review indipendente CM_Work1 dell’esatto albero e del pacchetto della PR. Le correzioni pertinenti richieste dalla review rientrano nello stesso mandato. Nessun via libera anticipato a Candidate, firma, pubblicazione, prova fisica o merge.
