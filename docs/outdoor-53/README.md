# Outdoor +53 · diagnosi di campo · 27 dicembre 2026

**HOLD_INDEPENDENT_REVIEW · HOLD_SIGNATURE · HOLD_PRIVATE_DELIVERY**

B6 OPEN · ultimo campo +52 FIELD_FAIL · +53 RF_UNVERIFIED

[Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8126865274) · [diff app](https://github.com/Arduino89/convoy-mesh/compare/f64507cb4a872dca4948c8d6597c34248052c2f1...49396d695c3440979e17d5eb7def645b15f996e8) · [prove](receipts.json) · [protocollo sui telefoni](campo.md) · [A separata](https://github.com/Arduino89/convoy-mesh/blob/67982b7a1c7b999b20db171931c601375eb776d5/docs/delivery/53-readiness.md)

## Decisione per Jarvis

Rivedere la versione sorgente `0.7.7-outdoor+53`, ramo `fix/outdoor-50-field-20261224`, base `f64507cb4a872dca4948c8d6597c34248052c2f1`, codice `49396d695c3440979e17d5eb7def645b15f996e8`. Il commit successivo con queste ricevute lascia invariato il sottoalbero app `44e71e80be41340eb13387b19186abb2e50d4f95`. Usare lo SHA del codice per il futuro gate. Il ramo operativo contiene il checkpoint. PR #10 resta draft.

Il blocco del 27/12 è localizzabile prima della conferma. La +52 non rivela il primo esito Android che ha impedito il progresso. La +53 rende quella distinzione verificabile. Nessuna modifica alle scadenze radio, al filtro dei peer, ai ruoli di sicurezza, alle mappe, al BLE o all'algoritmo GPS. Due limiti separati rimangono aperti, la causa sul campo e l'autorità SAS dell'invitante tramite ponte.

## B · Fino a dove arriva la +52

[Query e aggregati](eu52.json) di PostHog EU 330212 in sola lettura. Il 27/12 dalle 17 UTC fino a fine giornata, dati disponibili alla verifica, 17:27:10.747–17:36:09.034 UTC. 87 finestre con 87 UUID, un solo build commit con prefisso `f64507c` in tutte, cinque sessioni e tre installazioni. Raggruppamento per sessione e installazione senza restituire gli identificativi. Sequenze distinte in ogni gruppo. Nessuna associazione a persone per ordine di arrivo. La giornata conteneva anche una prova separata con aperture e ammissioni, da escludere. La lettura non certifica che non vi siano ulteriori eventi offline.

| Finestre | Crea | Cerca | Start radio | Formato | Timeout | Cleanup |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 | 4 | — | 4 | 4 | 4 | 4 |
| 29 | — | 3 | 3 | — | 2 | 3 |
| 17 | — | 1 | 1 | — | 1 | 1 |
| 5 | 1 | — | 1 | 1 | 1 | 1 |
| 4 | — | 1 | 1 | — | — | 1 |

Il trattino indica proprietà assente. Le cinque formazioni ricadono nelle due sessioni di creazione. `peersNow` misura la presenza autenticata al campionamento, somma 0. Le somme di `dial`, `socketOpen`, `sasShown`, `admitted`, `retry` e `radioError` sono nulle, senza campioni del contatore. Non trasformarle in conteggi certificati. In particolare i due start senza timeout osservato non dimostrano né successo né Stop.

Il controller conta `discover` prima della risposta a `discoverGroupPeers`. Sul percorso condiviso Android usa `discoverServices` dopo richiesta DNS-SD. Il fallback alla scansione generica riguarda il LAB. `requestCurrentPeers` filtra già per indizio di gruppo, poi Dart verifica stato e corrispondenza prima di `dial`. A parità di vecchi contatori il banco distingue lista vuota e lista con un dispositivo simulato escluso dal filtro. Un TXT coerente sblocca il percorso simulato. Formare il gruppo sul creatore non implica che l'altro ne abbia ricevuto l'annuncio. Nessuna prova per attribuire il guasto ad aggiornamento, OEM, permessi, banda, filtro, socket o SAS.

## Diagnostica e consenso

- [Percorso Android](../../ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyWifiDirectLabAdapter.kt) e [controller](../../ConvoyMeshApp/lib/ledger/shared_outing_controller.dart) mantengono le operazioni esistenti. L'osservatore si abilita all'avvio del contatto con consenso v2. Le osservazioni non autorizzano azioni. La chiusura del canale diagnostico non ordina ritentativi. Gli esiti di permessi, sessione, listener DNS, TXT, peer, connessione, invito, socket, conferma, recovery e rilascio sono codificati. [Schema e lettura](campo.md).
- [P9](../../ConvoyMeshApp/lib/services/p9_diagnostics.dart) riusa le finestre da 15 s e l'ultima parziale. [Archivio privato](../../ConvoyMeshApp/lib/services/beta_diagnostics.dart) e sender esistenti, nessun servizio o evento EU aggiuntivo. Aumenta il volume per finestra. Limiti di 16.000 righe, 16 MiB per i dati trattenuti e 7 giorni. Scrittura periodica, flush anche a fine uscita e in pausa. A processo ucciso si può perdere la finestra non chiusa o la parte non persistita. Ritentativo con UUID invariati, fino a 100 per lotto e 12 richieste per ciclo, attesa crescente e ripresa manuale. Un ACK del server non prova indicizzazione, deduplica definitiva o accoppiamento.
- L'alias diagnostico scelto localmente è distinto dal nome visibile ai compagni. Nessuna identità preimpostata. La +52 conserva il consenso precedente per i soli contatori. A uscita finita si può estenderlo per le nuove finestre con consenso informato. Archivio precedente e UUID restano intatti. Solo il canale P9 privato autorizzato può spedire l'alias. Il JSONL privato esportato intenzionalmente può contenerlo, va custodito. Il Test log manuale è separato e può contenere dati sensibili. Nessuna coordinata, nome peer, indirizzo, invito, SAS, token o errore libero nella nuova timeline. Revoca blocca ulteriori invii e cancella la coda locale, senza richiamare richieste già spedite.
- In Outdoor l'entrata illustrata **Avvia uscita** offre creazione, ingresso e percorso precedente. Il codice d'invito è evidenziato. Resta il comando Bluetooth facoltativo. Test log mostra subito alias, stato, contatori, ultimo esito e ultimo invio accettato. Spiegazione, consenso, sincronizzazione ed export sono espandibili. Rimosso il ping dalla vista ordinaria, nascoste le condizioni nella vista integrata. Nessuna rimozione del registratore tecnico.

## Autorità e continuità

[Controesempio](../../ConvoyMeshApp/android/app/src/test/kotlin/com/example/convoy_mesh/SharedOutingIntegrationTest.kt) `forwardingTheCodeDoesNotDelegateSasToTheRequester`. A e B sono già ammessi. B chiede ad A di invitare C, A restituisce il codice a B. In [SharedOutingRoom](../../ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingRoom.kt) `inviteControl` inoltra il segnale. `verifying` sceglie il nuovo collegamento esterno A–C. A e C hanno lo stesso SAS, B non ne ha e `approve` su B fallisce. Con la sola conferma di A, C non entra e A–B scambia ancora dati. Dopo la conferma di C il trio comunica. **PASS di caratterizzazione, requisito B–C non soddisfatto.** È successivo al punto osservabile del guasto +52.

**Gate Cama** per vincolare l'ammissione all'invitante B. Una delega verificabile con verifica B–C attraverso A mantiene la coppia ma richiede sessione end-to-end legata all'invito, identità, scadenza, rifiuto e revoca e negoziazione di compatibilità. Spostare l'owner su B prima dell'invito rischia di interrompere A–B, come nel caso B6.1. Limitare esplicitamente l'invito al ponte sarebbe più semplice ma cambierebbe il contratto. Nessun inoltro libero di SAS o approvazione per conto terzi. Preservare i due consensi. Il ponte non coincide necessariamente con il fondatore. Le prove JVM coprono anche membri che operano senza il creatore, backlog e ritiro. Perdita radio con appartenenza valida, Stop locale, revoca e ritiro rimangono casi distinti.

Riusate [B6](../outdoor-50/b6.md) e [B6.1](../outdoor-50/b6-1.md), verificati i 167+7 elementi dei due manifest SHA-256. Già dimostrati sul banco 61 controlli bidirezionali in 620 s e 30 dopo ricostruzione del ponte nell'assenza di 320 s. Questi sono risultati storici. Non certificano la +53 su telefoni.

## GPS

179 osservazioni, 175 indicazioni di stima fresca, un riancoraggio nella sessione da 29 finestre. Nessun contatore valorizzato per avanzamento, scarto o indisponibilità. Al riuso dello stream, prima misura e prima utilizzabile dopo 417, 1.102 o 2.302 ms. Con provider richiesto, 4.648→18.371 ms e 193→21.674 ms. Il secondo caso mostra che una misura può arrivare presto ma restare inutilizzabile a lungo. Baseline dalla richiesta o promozione dello stream dell'uscita, non TTFF del chip. Nessuna attribuzione del salto al riancoraggio o a un telefono specifico.

[LocationFusionService](../../ConvoyMeshApp/lib/services/location_fusion_service.dart) distingue richiesta, riuso, errore e istante della misura. P9 legge solo gli esiti durante la registrazione. Età alla ricezione e flag simultanei distinguono una stima ancora fresca da un campione scartato, un riancoraggio e un punto aggiunto. Presenza radio, fix diretto utilizzabile e vertici della traccia sono verifiche diverse. Nessuno spostamento o segmento inventato.

## Prove e vincoli

[Ricevute locali](receipts.json) con argomenti esatti, digest dei log locali e metodi eseguiti. Le selezioni si sovrappongono e non vanno sommate. Nessun log grezzo o dato personale nel deposito.

- Flutter 3.47.4, Dart 3.13.3. Primo passaggio di sviluppo con 247 casi incluso GPS lento, fermo, gap e riacquisizione. Sul codice finale 182 casi su controller B5/B6/B6.1, sequenze Android, P9, privacy, coda, identità e UI. Due casi UI con flag Outdoor e due con configurazione predefinita. Il valore 49 della fixture predefinita simula una versione, il passaggio con flag usa 53. Test a 320×640 e 390×844, entrambi i temi e percorsi di consenso e permessi. Tile di rete simulate con risposta 400 dal framework. Nessun collaudo cartografico online.
- Regressioni incontrate durante lo sviluppo. La prima aspettativa sul replay ometteva lo Stop finale, ora è richiesto. Una chiave condivisa fra espansione e scorrimento causava un cast bool/double aprendo l'alias. Sostituita con una chiave locale e provato l'inserimento. Su pulsante disabilitato si verifica la posizione nel viewport, sul pulsante attivo la raggiungibilità al tocco. Ripetizione con codice di uscita diretto del processo dopo un wrapper iniziale ambiguo. Il test di coda usa stato v1 simulato, offline, ripartenza, retry, rifiuto e revoca durante la connettività. Il sender reale è verificato su loopback con dati sintetici. Nessuna scrittura PostHog. Resta da provare l'indicizzazione EU della nuova proprietà.
- `dart analyze` pulito sugli 11 file Dart toccati. Sul progetto intero il comando severo segnala 5 warning preesistenti in `gps_pedestrian_filter.dart` e 16 info. Output identico byte per byte alla +52 con le stesse dipendenze. Comando del gate `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` riuscito. `git diff --check` pulito.
- [Riproduzione JVM](bench.sh) dalla radice con `bash docs/outdoor-53/bench.sh`, kit field50 locale, JDK 17, Kotlin 2.2.20, SDK 36 e dipendenze Flutter già risolte. [Sonda](RadioProbe.java) sull'adattatore compilato e codec MethodChannel/EventChannel Flutter, con doppi Android. Attivazione solo su consenso, create e search senza peer, mancata callback, info tardiva, TXT divergente e valido, peer filtrato, connect tardivo, ruolo errato, retry dopo BUSY, scambio ruoli e pulizia. Sei metodi JUnit mirati. Il test controller attraversa ricezione, lista vuota, nessun dial, rilascio ed export. Il banco sostituisce Android, radio e archivio secondo field50. Nessun emulatore API35 disponibile in questa sessione. Nessuna prova RF.

## Gate successivi

Nessun job/run/attempt +53, richiesta Candidate o artefatto in questa fase. Dopo review indipendente usare il profilo `private-p9-eu-330212` e i gate correnti, salvo successiva autorizzazione di Lean. Verificare pin EU indipendente e provenienza prima della build. Conservare package `com.example.convoy_mesh.outdoor`, manifest, dipendenze bloccate e firma prevista. Verificare su un solo payload Candidate i controlli CI completi, API35, dimensione e SHA-256. Fermarsi per la firma personale. Riprendere da artefatto verificato se esiste.

[Baseline +52](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8119215338) Candidate 52098368739/1, firma e upgrade 52100963557/1 job 161101533137, validated 17973365535, provenance 17973037465. [Consegna](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8119710771) 52102353515/2 job 161111108713. Valori dalle ricevute, senza nuova estrazione.

- APK +52 di 60.989.864 byte SHA-256 `ee345f0bb4894dd41fe7d0223e8aa2aa366eb1871ec410561e4e8dc8587e856d`.
- Payload +52 `03a70aa4b6e965408f481c8b0d1695b3c7eaeb91cc5a5630b430e1a9434b90f3`. Certificato `dd058e998369d9e3b46ae91e60177b95a31aa096a6ed04b9f7ba29142480f965`.

Ancora da verificare dopo i rispettivi gate la continuità dello stesso payload +53 fino alla firma, identità, certificato, upgrade API35 +52→+53 senza disinstallare con UID, permessi, stato del consenso, dati e coda preservati, egress bloccato, downgrade respinto, custodia, readback HTTP privato e accesso anonimo negato. Conservare la +52 come versione di ripristino del sito. Nessuna promessa di downgrade in-place o di recupero dei dati su OEM. Nessuna firma, pubblicazione, modifica di segreti o permessi, spesa o merge.

## Governance e riuso

Codex unico esecutore. Rivalutati README, CONTINUITY, contratti Wi-Fi/P9, privacy e delivery, regole Enterprise su main `bd57d47e9a4b53911f4f0eef4519c91b60d043f8`. [Profilo](profile.json) PILOT e [ricevute per fase](outcome.json). Principio 11 applicato riutilizzando il pilota 704 e le prove B5–B6.1, componendo il banco field50 con il codec e l'archivio diagnostico esistenti, limitando il nuovo codice all'osservazione, al consenso e alla UI. Nessun nuovo servizio, agente o dipendenza. Il controllo locale del riepilogo non costituisce review indipendente.
