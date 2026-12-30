# B6-DNS-P1 · Osservabilità locale di un riaggancio

[Mandato Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8219173910) · [decisione](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8216040892) · [review R2](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8214738762) · [delta](local.patch) · [ricevuta](bench.txt) · [protocollo proposto](field.md)

**PASS_SCOPED del produttore su host. B6 OPEN / RF_UNVERIFIED / +55 HOLD.** La proposta distingue sul banco assenza di ingressi osservati, callback scartate, ingressi ammessi e lacune del percorso P9. La causa del mancato riaggancio sui telefoni rimane aperta. Nessuna correzione radio o modifica all'app distribuita.

## Motivo della modifica

Prima di intervenire ho riusato il [confronto B6](../README.md) e la [ricevuta originale](../bench.txt), insieme a [riscontro sul campo](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8193970402), [rapporto B6](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8196266082) e [review Work](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8197453940). Nessuna nuova lettura PostHog.

Nella +54 la guardia precede il trace. Nessuna consegna e una consegna al listener superato producono le stesse righe normalizzate. Anche l'eccezione di `clearServiceRequests` non si distingue dalla chiamata ordinaria. Il codice passa listener nulli ai quattro comandi di pulizia. `cleanupCheck.absent` riguarda solo il gruppo. Il trace ha inoltre limiti nativi e Dart separati. La nuova osservazione resta fuori da quel flusso per poter misurare anche le sue omissioni.

## Provenienza e perimetro

Genitore documentale `f5b50efecf5d7e3c4262083527342479ef6e3e05`. L'app +46 del ramo PR rimane invariata. Il [replay](replay.sh) usa un worktree temporaneo di `0211d69415c87ea210d38f5401e336541ff8e6f4`, la vera +54, e verifica ogni albero.

| Passaggio | Albero Git completo |
|---|---|
| +54 | `2ede813f8284ded231a8ce859e401f5e227212ae` |
| [B6](../startup.patch) | `e9cd9717161153e1bc342bc262baeaf8a4657fa2` |
| [R1](../r1/fix.patch) | `e2c28d558fc4b507dc2a988e0a390f66050c3140` |
| [R2](../r2/fix.patch) | `a55b39c5b9a2653c34cccf0e0d8fdf2b5c0850a4` |
| [P1](local.patch) | `6e116051a78f4e45085e2466c67e880dc120ecc7` |

Albero `ConvoyMeshApp` risultante `b7ae5dddfff962471dd86860214716506076d942`. Sono identificatori ricostruibili localmente. Il commit della PR contiene solo documenti, patch e prove.

| File della proposta sotto `ConvoyMeshApp` | Effetto |
|---|---|
| `android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyWifiDirectLabAdapter.kt` | Attivazione, lettura e chiusura sul MethodChannel esistente. Osservazione dei listener originari, dello stato Android e degli esiti di rilascio |
| `android/app/src/main/kotlin/com/example/convoy_mesh/WifiDirectSession.kt` | Contatori in RAM e distinzione fra budget esaurito, tentativo di emissione e mancata emissione |
| `lib/services/beta_diagnostics.dart` | Durata legata al consenso, revoca e chiusura del servizio diagnostico |
| `lib/services/p9_diagnostics.dart` | Turni locali, ruolo, collegamento e perdita, confronto fra ingressi e righe trattenute, lettura privata |
| `lib/ledger/shared_outing_controller.dart` e `lib/wifi_direct_lab/wifi_direct_lab_transport.dart` | Passaggio del solo numero di turno quando la prova è attiva |
| `lib/pages/diagnostic_page.dart` | Comandi locali nella scheda della diagnostica privata, lettura disponibile dopo Stop |

## Segnali e limiti

- **Listener.** L'ingresso incrementa il contatore prima di `current()`. La decisione resta quella della guardia originale. Un rifiuto termina l'elaborazione prima di qualsiasi lettura di dominio, indirizzo o TXT. La classificazione dà precedenza a sessione inattiva, revisione superata, gruppo formato e discovery spenta. I conteggi restano nel turno e listener di origine. `lateTn` indica ingressi avvenuti durante un turno successivo. Si osserva il listener effettivamente chiamato dall'app. Android potrebbe consegnare a un listener nuovo una risposta generata prima, impossibile da datare con questa sonda.
- **Stato.** Su API 29+ `requestDiscoveryState` usa manager e canale esistenti dopo l'esito della query ancora corrente e all'avvio della chiusura, prima dei comandi di pulizia. Nessun receiver aggiunto. Su API precedenti resta `unsupported`. Se il canale si chiude subito, la risposta finale può mancare. La lettura non attende e non riapre il canale. La presenza di richieste diagnostiche sullo stesso canale introduce un carico aggiuntivo limitato, di impatto temporale non misurato su Android reale.
- **Pulizia.** Ordine invariato di `clearLocalServices`, `clearServiceRequests`, `stopPeerDiscovery`, `cancelConnect`, poi `removeGroup` e verifica del gruppo. Nessuna nuova attesa o ritentativo. I primi quattro ricevono listener passivi solo durante la prova. A lettura, una risposta assente da almeno 1.500 ms è classificata `timeout`. Una risposta successiva alla soglia o alla chiusura osservata compare come `late_*`. È una soglia di osservazione, non un timeout operativo. Gli ACK non certificano la rimozione effettiva di servizi e richieste.
- **Copertura.** Solo `txt.in=0` esplicito, con listener installato, query accettata, controllo positivo, intervallo verificato e copertura locale valida consente di riferire zero invocazioni osservate. Nessun valore mancante viene convertito in zero. Il divario Dart per turno confronta gli ingressi ammessi con i record trattenuti. Include la traccia spenta, gli scarti per budget e le perdite di canale. La causa di una differenza residua non è automaticamente identificabile. La consegna al sink non prova ricezione né persistenza.
- **Dati.** Occorrono consenso P9 e attivazione separata prima dell'uscita. Nessun invio aggiuntivo, nessuna modifica al formato o ai limiti `radio_trace_v2`. La modalità locale non richiede l'upload. Con consenso EU già attivo il percorso preesistente continua a operare. P1 non esporta le sue misure. Solo indicatori interi, categorie fisse e tempi relativi. Una uscita, fino a 4 minuti di raccolta, 12 turni, 480 campi nativi più richieste pendenti limitate agli stessi comandi, contatori saturati con indicazione di copertura parziale. Il riepilogo è volatile, leggibile dopo Stop, invalidato dalla revoca e azzerabile esplicitamente. Una lettura indisponibile o oltre i limiti è inconcludente.

## Verifica riproducibile

Con la +54 già presente nel repository e le cache [R1](../r1/README.md) disponibili, eseguire `bash docs/outdoor-54/b6/dns-p1/replay.sh` dalla radice del checkout documentale. Richiede `FLUTTER_ROOT`, `ANDROID_HOME`, `KIT`, Java, Python e SQLite. Risoluzione offline con lockfile. L'adattatore è compilato contro SDK 36. A runtime i doppi Android sostituiscono il framework. Nessuna compilazione dell'app Android.

- [Banco B6](../DnsGenerationProbe.java) e `RadioProbe` originali, sonda spenta. Il vecchio trace conserva la controprova di indistinguibilità. [Prova P1](P1Probe.java) attivata su [copie dei doppi](probe.sh) con callback e tempo controllati. Mappa TXT che fallisce se letta negli scarti. Zero chiamate di connessione su peer grezzo e codice diverso. Una connessione autorizzata solo dopo la corrispondenza. Stato, pulizia, budget, chiusura canale e risposte tardive verificati separatamente.
- [Flutter](p1_test.dart) verifica consenso, pannello, revoca con risposta in volo, perdita di copertura, limiti e mantenimento del formato P9. Con 120 ingressi simulati alla traccia Dart, 63 TXT restano in memoria e 57 sono omessi. L'errore di canale non diventa una lettura vuota.
- [Percorso con due controller](path_test.dart) tramite codec Flutter, adattatore JVM, SQLite e socket locali. Collegamento con SAS e Stop su entrambi, lettura dopo Stop e confronto TXT nativo/Dart sul client. Il `linkDown` di questo controllo è dovuto a Stop. Non simula un allontanamento fisico. I due lati leggono il riepilogo tramite lo stesso metodo usato dal pannello. Il pulsante è provato separatamente in un widget test.
- Regressioni mirate sulla proposta cumulativa, con fixture e asserzioni R1/R2 invariate. `CASE=p0Rotation` serve al banco esistente per la scelta di ruolo. Nessuna campagna P0, interrogazione di dati storici o nuova simulazione di massa.

**Esito sul checkout pulito.** Analisi Dart senza rilievi su cinque file applicativi e due test P1. Superati i 16 test Flutter di diagnostica e interfaccia, il percorso bilaterale sintetico, i sei casi R2, i quattro casi R1 a 20 uscite, il test di avvio B6 e otto controlli selezionati del controller. Il primo passaggio di analisi aveva rilevato un import superfluo nel nuovo test e una concatenazione da semplificare. Corretti entrambi prima del replay finale. Nessuna suite generale o Actions richiesta.

**Riserva già nota.** La ricevuta distingue i rifiuti intercettati di `closeLink` su contatti aperti. Sette nei quattro casi R1, uno nella preparazione del registro e uno nella nuova prova bilaterale. Nessuno nei sei casi R2. Il rilascio del controller è verificato dai test. Questi conteggi non dimostrano né la riuscita di ogni operazione nativa né un cambiamento causale rispetto alle esecuzioni precedenti.

**Prossimo gate** — revisione indipendente Work di `local.patch` sull'albero indicato. [Unica sequenza proposta e prerequisiti](field.md) per una decisione futura distinta. Nessuna autorizzazione a produrre una Candidate, firmare, distribuire o collaudare su telefoni. La soglia di 20 uscite, le guardie di ammissione, il consenso, il GPS e le strategie di recupero restano quelli della base revisionata.
