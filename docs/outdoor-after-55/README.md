# Outdoor dopo la +55 · consegna tecnica per CM_Work1

**Sorgente da revisionare [`be266cc32d920e586efa0e5477b1a44b0530f6cd`](https://github.com/Arduino89/convoy-mesh/commit/be266cc32d920e586efa0e5477b1a44b0530f6cd).** Controlli del produttore superati sul banco host. Review indipendente ancora da svolgere. [Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8285493212) · [Piano](plan.md) · [Prima consegna](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8286834924) · [Esiti del banco](bench.txt) · [Continuità](../../CONTINUITY.md#status).

Il sorgente parte dalla [Outdoor +55 consegnata](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8246301088). Conserva versione `0.7.7-outdoor+55`, package `com.example.convoy_mesh.outdoor` e lockfile. Non è stato prodotto un pacchetto da installare. La +55 privata rimane invariata. B6 OPEN · RF_UNVERIFIED.

## Sequenza verificata

Ogni riga è un commit completo con la precedente come unico genitore. Il recupero diretto dell'ultimo SHA da GitHub in un repository vuoto ha restituito l'intera sequenza. [Verifica dei genitori, alberi e perimetro](verify.py). Albero finale `d2f0928f49dfee66c20e1e45c317fa3ed4de6c7f`, sottostruttura `ConvoyMeshApp` `908c27ebd806111d0a217a78efbaf126be1613e3`.

| Fase | Commit eseguibile | Oggetto della verifica |
|---|---|---|
| Base | [`e4c0c1180edacc68e1e7bb5b409873008a500a7d`](https://github.com/Arduino89/convoy-mesh/commit/e4c0c1180edacc68e1e7bb5b409873008a500a7d) | +55 effettiva |
| A | [`2a36938527f50eb472b7f7cb2481da97bfd88546`](https://github.com/Arduino89/convoy-mesh/commit/2a36938527f50eb472b7f7cb2481da97bfd88546) | Rimozione del percorso LAB, riuso P9, banchi separati |
| A completa | [`d7aefab081e1ec225068091a4adad2163f82298f`](https://github.com/Arduino89/convoy-mesh/commit/d7aefab081e1ec225068091a4adad2163f82298f) | Recupero dei tre controlli TCP senza ulteriori cambi produttivi |
| B1 | [`bb5fb09d8230fcd8e393830900fc1a5f47334b7b`](https://github.com/Arduino89/convoy-mesh/commit/bb5fb09d8230fcd8e393830900fc1a5f47334b7b) | Tracce, autori e legenda |
| B2 | [`87ff722f3031da770e4f86069b722cc02e4a30a5`](https://github.com/Arduino89/convoy-mesh/commit/87ff722f3031da770e4f86069b722cc02e4a30a5) | Scelta cartografica e accesso alla rete |
| B3 | [`be266cc32d920e586efa0e5477b1a44b0530f6cd`](https://github.com/Arduino89/convoy-mesh/commit/be266cc32d920e586efa0e5477b1a44b0530f6cd) | Bussola, controlli con schermo ruotato, integrazione con B2 |

Il ramo `experiment/wifi-direct-offline-lab-20261121` della PR #10 è il ramo di controllo. L'app lì è ancora la +46 con albero `cd65d6d34287ab3bac2c300baaff99018f91db5e`. Il mandato indicava `ee6e6da`. Prima di A il ramo era avanzato a `8115d7b2989334d86af936d02c7690df515dd05a` con le precisazioni dell'owner. Il checkpoint A sul ramo è `d41bff8a35f2d8b8c75d21be6e83435e50d995ec`. B aggiunge al controllo la documentazione delle prove e aggiorna CONTINUITY. Nessuna riscrittura di storia, nuova PR, modifica YAML o richiesta a GitHub Actions.

## A · ritiro del laboratorio

[Inventario, scelte di riuso e prove della fase A](a/README.md). Il Test log poteva attivare un proprietario radio separato, con mappa e servizio propri. Mantenere attiva quella sessione impediva l'avvio ordinario. La creazione normale non apriva il LAB. Il coinvolgimento del LAB nella prova sul campo resta indimostrato.

Rimossi l'accesso, il controller sperimentale, il servizio dedicato, la discovery indipendente e il flag nel runtime. Il trasporto, il codice stanza, la barriera permesso/foreground e l'adattatore nativo servono ancora al gruppo. I nomi di compatibilità rimasti sono censiti in A. Le prove sintetiche restano disponibili fuori da `lib` e dal percorso Release. La schermata principale conserva le azioni Crea, Richiedi ingresso e Riprendi della stessa uscita Wi-Fi e l'alternativa BLE. Il Test log conserva diagnostica privata e controllo preliminare P1. I due helper di controllo modificati in A selezionano flag e prova UI secondo il sorgente e la versione. Restano in vigore i gate di firma e upgrade.

## B1 · significato delle tracce

[Osservazione di campo](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8283368223) e [audit precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8283522259) sono stati riusati senza interrogare PostHog. Le finestre P9 attestano attività del gruppo sui due telefoni. Non identificano la scheda effettivamente aperta né l'autore di ogni linea vista sul display.

- In +55 l'AppShell usa `MapPage` quando il LAB è inattivo. Con `privateMap` usa la proiezione P9. `isDotted: !own` tratteggiava tutti i tratti dell'altro partecipante anche a fix fresco. Spiega lo stile descritto da Cama New in quella vista. L'alternativa BLE distingue invece i punti `recovered`. La mappa separata del LAB disegnava linee continue.
- Su Franui il predicato P9 con autore proprio restituisce linea continua. Il materiale disponibile non consente di scegliere fra layer, interpretazione del colore, associazione dell'autore o discontinuità visive. **Causa individuale aperta**. I contatori `breaks` misurano la proiezione e non dimostrano un numero di perdite GNSS. Nessuna correzione a identità, radio, filtri GPS o protocollo su questa ipotesi.
- `SharedOutingBridge.view` espone adiacenza e identità. Non trasporta provenienza live/storica per arco. In entrambi gli stili, per Wi-Fi il colore identifica l'autore nella vista e la linea unisce solo punti adiacenti. Un'interruzione resta vuota. La legenda riporta Io e gli altri nomi. Il marker storico si distingue dal fix diretto con età. Il tratteggio resta per gli archi con punti recuperati via HISTORY BLE. Nessuno snap o riempimento di vuoti.

[Cinque rossi](b1/before.txt) sulle asserzioni di B1 applicate ad A. Risultato verde con entrambi gli autori, anche con lo stesso prefisso, entrambe le prospettive e gli stili, assenza/ritorno del contatto, confine da 256 punti. [Banco Kotlin](b1/projection.sh) con le repliche reali in memoria, bridge e codec su Android simulato. Ricezione arretrata, ripristino e nuovi punti verificati su entrambi i lati. ID mancante, tempo esattamente a 30 s, 30 s più 1 ms e nuovo segmento danno le [adiacenze attese](b1/result.txt).

| Tracce offline | Legenda | Orientamento simulato |
|---|---|---|
| [![Tracce](b3/tracks.png)](b3/tracks.png) | [![Legenda](b3/legend.png)](b3/legend.png) | [![Bussola](b3/compass.png)](b3/compass.png) |

Viste generate dai widget effettivi con due tracciati sintetici, una lacuna intenzionale e una lettura magnetica simulata di 74°. L'etichetta segue il punto senza ruotare con la mappa. Il comando indica come tornare al Nord. [Script](b3/preview.sh) e [impronte dei render](b3/preview.sha256).

## B2 · cartografia per scelta esplicita

Una [prova uguale su B1 e B3](b2/choice.sh) ha verificato il controllo in una sessione privata. Prima era disabilitato nello stile classico e assente in Outdoor. Ora è attivo come comando e spento come stato in entrambi. Nel vecchio percorso fuori dalla sessione privata, persino con la scheda nascosta e senza posizione, [compariva un TileLayer](b2/before.txt). Il finto client Flutter ha respinto 35 richieste. Nessuna chiamata a OpenStreetMap dal banco.

- Per ogni visita si parte da **Solo posizioni e tracce (offline)**, anche nel percorso BLE. La scelta non viene memorizzata. **Cartografia online** richiede conferma esplicita di IP, area inquadrata, cache e possibile uso dati mobili. Il reticolo decorativo resta locale. In assenza di una posizione utilizzabile la camera interna iniziale non genera un marker né richieste. Centrare su una traccia o su un altro partecipante non attribuisce quel fix al telefono.
- Il provider riprende cache, timeout, limiti e controlli di visibilità della vecchia mappa senza dipendere dal servizio LAB. La nuova verifica di sessione in `SharedOutingController.watchMapScope` osserva generazione, uscita e attività. Lo stesso test esclude consensi in ritardo, anche dopo Stop. Nessun identificativo di gruppo passato alla rete. Un cambio scheda o la perdita del primo piano revoca la scelta. Una finestra modale la sospende, con nuova verifica al ritorno nella stessa visita. Una risposta tardiva non può riattivare la mappa.
- Solo rete validata. Le tessere usano il DNS e i socket della singola rete selezionata. Con Wi-Fi locale è ammessa la rete cellulare già disponibile e validata. Nessuna accensione dei dati mobili, associazione dell'intero processo o richiesta di una seconda rete. Senza default, in caso di captive portal o con VPN non validata si rinuncia allo sfondo. Il client verifica nuovamente il permesso prima di DNS, invio e consegna della risposta, annulla le chiamate quando si chiude e osserva le perdite di rete. Una richiesta già trasmessa non può essere ritirata. Lo stato visivo viene ricontrollato ogni 4 secondi solo durante la scelta attiva.
- GET HTTPS a `tile.openstreetmap.org` su indici validi agli zoom 0–19. Attribuzione visibile e collegamento al copyright. User-Agent dedicato, cache HTTP 16 MiB, nessun redirect o download di aree, `panBuffer=0`. Il fallimento delle tessere lascia visibili le informazioni locali. I due esempi storici in `lib/map` non sono importati da main. Il template diretto è assente dal codice Flutter AOT controllato.

[Android host](b2/network.sh) usa il codice compilato, OkHttp e connettività simulata. Su 12 richieste solo le due ammesse raggiungono il DNS finto, una via mobile con Wi-Fi locale e una via Wi-Fi. Zero socket e zero risoluzioni reali. [Risultato](b2/result.txt). I widget ricevono tessere sintetiche o errori deterministici. Sono coperti anche attesa del primo punto, indirizzamento della camera, mancato consenso, cambio rete, stop, ritorno dalla scheda e indisponibilità del provider. Non è dimostrata la qualità dei dati mobili su un telefono con Wi-Fi Direct attivo.

## B3 · direzione del telefono

Il Nord segue la rotazione effettiva della mappa anche dopo un gesto manuale. **Segui orientamento** attiva solo sulla scheda visibile il vettore di rotazione Android con riferimento magnetico. In mancanza si prova il vettore geomagnetico. Il vettore per giochi non dà un riferimento al Nord. Le API native forniscono orientamento, qualità e tempo già correlati. Nessun nuovo pacchetto, permesso, flusso di posizione o evento cloud.

La stima proietta il bordo superiore dello schermo nei quattro orientamenti. Tiene conto di inclinazione, accuratezza Android, errore angolare quando presente e tempo monotono. Scarta vettori non validi, campioni ripetuti o più vecchi di un secondo, qualità sotto media, errore noto oltre 0,44 rad e inclinazione oltre 60° rispetto al piano con schermo verso l'alto. Richiede quattro letture coerenti con media circolare e filtra variazioni inferiori a 1°. Sono soglie di cautela, senza garanzia di precisione. Durante il seguito restano disponibili pan e zoom. Etichette dritte, nessun cambiamento ai fix.

**Nord in alto** disattiva il seguito. Il segnale assente, instabile o poco attendibile non conserva una direzione ingannevole. Messaggi specifici indicano calibrazione, postura, instabilità o sensore indisponibile. Tre secondi senza aggiornamenti fanno cessare l'ascolto. In pausa, su cambio scheda, copertura modale, cambio uscita o Stop il sensore viene sganciato. Per riattivarlo serve un nuovo tocco.

La direzione è magnetica e approssimata, indipendente dal percorso GPS. Nessuna correzione di declinazione. Distanza e direzione verso i partecipanti, opzionali, sono state omesse per evitare di suggerire precisione in assenza di due fix freschi comparabili. Restano indicatori di età e incertezza.

[Prova nativa del canale](b3/compass.sh) con codec Flutter, sensore e display simulati. Tre registrazioni e tre rimozioni. Verificati mancato sensore, rifiuto, revoca, riavvio e callback tardivo. [Esito](b3/result.txt). Nei widget a 640×320 con spazio riservato ai comandi esistenti, l'aggiunta degli strumenti lasciava [68 px di overflow nello stile classico e attribuzione coperta in Outdoor](b3/compact-before.txt). In presenza di poco spazio verticale e larghezza sufficiente si riusano lateralmente i controlli mappa. La stessa prova verifica ora l'attribuzione raggiungibile, lo spegnimento delle tessere durante la rotazione, il mantenimento della posizione e il ritorno al Nord. La disattivazione della disposizione laterale in una copia temporanea riproduce entrambi i fallimenti. Nessun cambio al selettore o alla navigazione della home.

## Esiti e limiti di validazione

Le selezioni mirate si sovrappongono alla suite completa. Tutti i dati dei banchi sono sintetici. Nessuna osservazione su telefoni in questa fase.

| Verifica | Esito |
|---|---|
| Flutter 3.47.4 / Dart 3.13.3 sul contenuto finale | **571/571**. Selezione integrata di mappa, BLE HISTORY, consensi, layout e bussola 68/68. Il test BLE in `trail_catchup_test.dart` controlla sei trattini sul tratto recuperato e nessun raccordo fra segmenti. |
| Analisi | Nove file del controllo mappa senza rilievi. Globalmente zero errori, cinque warning nel filtro pedonale e quindici info. I 13 file segnalati sono invariati dalla base consegnata. |
| Grafica principale | [10/10 PNG](a/home.sha256) identici byte per byte alla +55 sullo stesso host, incluse home 320×640 e 390×844, selettore, Crea e Richiedi ingresso in entrambi gli stili. Riprendi verificato tramite codice del pannello invariato e prove di flusso. |
| Kotlin | 57/57 JUnit su JVM con API Android 36. Compilazione host anche della copia CI strumentata di invito. Le 12 prove native di Stop in [A](a/stop/result.txt) restano valide per lo stesso adattatore. Controllo degli helper di versione superato su sorgente e controllo. |
| Anteprima GPS sullo SHA finale | 5/5 casi provider, 2/2 widget con recorder reale su file temporaneo. Sequenza Test log, Home, Vicini, Test log, Mappa. Il mirino resta a (101,392) sul banco. Un'unica richiesta per sequenza, 4 fix, 2 freschi se distanziati e zero nel burst. Nessuna traccia. Con ADB simulato 3 controlli positivi e 8 negativi attesi. Nessuna modifica a `fix.fresh`. |
| Dimensioni, identico profilo AOT ARM64 privato cloud-off | `app.so` da 11 301 664 a 10 415 904 byte in A, poi 10 131 008 in B3. Delta totale −1 170 656 byte, −10,36%. `.class` Kotlin main da 94 a 81 poi 97 per i due adattatori, 720 642 → 638 409 → 711 096 byte prima di DEX/R8. Saldo sotto lib e Kotlin main −9 080 righe. Nessuna stima del peso APK o della batteria. |

**Da verificare dopo la review e solo ai gate autorizzati.** La Cloud attuale non ha emulatore Android né KVM. Mancano Gradle con packaging, API 35 reale o emulata, prova di upgrade, radio fra telefoni, schermo spento su OEM, cambio rete reale con Wi-Fi Direct, resa della cartografia da server, calibrazione e disturbi magnetici. I test host coprono logica e confini simulati. Non certificano RF, GNSS, comportamento VPN degli OEM o precisione sul campo. Nessun download reale di tessere, dato di campo aggiuntivo, invio PostHog, Candidate, firma, pubblicazione, merge o spesa. La replica fra due telefoni della causa individuale riferita da Franui rimane una domanda aperta.

## Riproduzione

Usare un clone con accesso al repository. `CONTROL` indica il checkout documentale contenente questo rapporto. `OUT` è una directory temporanea vuota distinta dai checkout. Per prerequisiti e confronto +55/A vedere le [istruzioni A](a/README.md). Il fetch esplicito evita di eseguire la +46. I test mirati non richiedono credenziali applicative.

```bash
P="$CONTROL/docs/outdoor-after-55"
S=be266cc32d920e586efa0e5477b1a44b0530f6cd
git fetch --no-tags origin "$S"
git worktree add --detach "$OUT/source" "$S"
cd "$OUT/source"
python3 -IB "$P/verify.py"
(cd ConvoyMeshApp && flutter --no-version-check pub get --offline --enforce-lockfile)
(cd ConvoyMeshApp && flutter --no-version-check test --no-pub -r expanded)
(cd ConvoyMeshApp && flutter --no-version-check analyze --no-pub --no-fatal-warnings --no-fatal-infos)
bash "$P/controls.sh"
bash "$P/b2/choice.sh"
bash "$P/a/native.sh" "$OUT/native"
bash "$P/b1/projection.sh"
bash "$P/b2/network.sh" "$OUT/native/main"
bash "$P/b3/compass.sh" "$OUT/native/main"
bash "$P/b3/preview.sh" "$OUT/screens"
bash "$P/a/home.sh" "$OUT/home"
(cd "$OUT/home" && sha256sum --check "$P/a/home.sha256")
bash "$P/a/gps/replay.sh" "$OUT/gps" "$S"
python3 -IB "$P/a/check_control.py" "$CONTROL"
mkdir "$OUT/invite"
git archive HEAD | tar -xf - -C "$OUT/invite"
python3 tools/wifi_direct_invite_smoke/prepare.py "$OUT/invite"
(cd "$OUT/invite" && bash "$P/a/native.sh" "$OUT/invite-classes" compile)
bash "$P/a/aot.sh" "$OUT/aot" app
python3 -IB "$P/verify.py" "$OUT/aot/arm64-v8a/app.so"
```

Il banco registra i [controlli negativi](controls.txt), la [scelta privata prima e dopo](b2/choice.txt), i [risultati minimizzati](bench.txt) e gli hash locali. Il riferimento di build sintetico è identico nei tre AOT per isolare il confronto. Cambi di renderer, SDK e font possono dare hash differenti. Per un confronto grafico su un altro host rigenerare anche il riferimento +55 sullo stesso host.

## Governo e passaggio di consegne

Il manifest Enterprise punta al repository applicativo. La sua cronologia centrale si ferma a una versione precedente. Nessun registro locale `file_registry.json` o `FILE_REGISTRY.md` nei checkout. Per questo incarico la base, il mandato e il registro di consegna sono espliciti in PR #10 e nel CONTINUITY operativo. Il produttore ha scritto i commit sorgente e la documentazione della PR. Le immagini e i log derivano dai banchi indicati. [Esito schema 4](outcome.json) e [controllo del resoconto](sweep.json) senza modifica centrale.

**Prossimo gate** — CM_Work1 verifica indipendentemente i delta a partire da `e4c0c118`, incluso il controllo operativo A rispetto a `8115d7b2`. Non è stato espresso un verdetto indipendente. Anche un esito favorevole lascia separata la decisione sui gate successivi. La versione privata consegnata resta il riferimento.
