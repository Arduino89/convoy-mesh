# A · Due interventi Lean separabili prima di Outdoor +53

[Priorità Cama](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8127799843) · [precedente](../53-readiness.md) · [riuso del pilota 704](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7997133725) · [ricevuta B](https://github.com/Arduino89/convoy-mesh/tree/fb091f1dfff0c23c3a8d374b8b1130d51eca7cf5/docs/outdoor-53/b531)

**Esito per la review.** [A1](https://github.com/Arduino89/convoy-mesh/commit/deb5c910b8e7738ccdec28af8252c1bb95046b42) e [A2 cumulativo](https://github.com/Arduino89/convoy-mesh/compare/deb5c910b8e7738ccdec28af8252c1bb95046b42...6041da7a3a5c7042244b17c216a9286d64ad1829) provati localmente. La sospensione dovuta al terminale Cloud è risolta. Confrontati i file recuperati con gli originali, ripristinati due commenti e tre righe della fixture che ricava gli hash dalla Candidate indipendentemente dalla richiesta. Nessuna differenza nella logica eseguibile del trasporto. La patch A2 riletta dal commit 6041da7a3a5c7042244b17c216a9286d64ad1829 coincide byte per byte con la patch eseguita sulla copia della pipeline operativa. Superati i sette controlli in tale copia. Sono prove di banco, nessun job attivato. Approvazione unica ancora sospesa.

Solo proposta su `proposal/lean-one-approval-20261222`, da `67982b7a1c7b999b20db171931c601375eb776d5`. Revisione indipendente e scelta Cama prima di importare qualsiasi modifica. Nessuna autorizzazione al rilascio. Il ramo operativo di confronto è `2ddd04f7c9407cfe98bee9581dc7e38ba327c4a0`. [Evidenza locale](outcome.json).

## A1 · Decisione minima prima del Candidate

Adottare, dopo review, **solo la guardia EU** di [deb5c91](https://github.com/Arduino89/convoy-mesh/commit/deb5c910b8e7738ccdec28af8252c1bb95046b42) sul ramo operativo e verificare la disponibilità di un riferimento SHA-256 indipendente e controllato dal titolare per il progetto EU 330212. Il workflow Candidate fa checkout dell'app in `candidate-source` ma invoca `../../tools/wifi40_release_build.sh` dal ramo operativo. Applicare la guardia solo sull'app sarebbe inefficace. L'albero applicativo revisionato deve rimanere invariato. Usare il profilo `private-p9-eu-330212` e una sola Candidate con i controlli previsti, senza ricompilare in firma. Nessuna lettura dei valori dei segreti. Se il riferimento o la sua verifica mancano, HOLD.

La guardia precedente accetta l'assenza del riferimento o la stringa vuota. La [prova](../check53.py) sulla versione +53 rimuove e riapplica la patch in una copia, con una fixture locale. Dopo A1 i quattro casi assente, vuoto, malformato, diverso si fermano. Solo il riferimento corrispondente raggiunge lo stub con variabile di ingresso rimossa. Nessun valore della fixture nei flussi di output. La presenza dei valori veri nel runner resta da accertare. Il pin da solo non isola i processi che girano nello stesso job.

## A2 · Usare le ricevute una volta

- Riprodotto `1 != 2` con una Candidate riuscita al secondo tentativo e il parametro duplicato omesso. Da +53 `prepare-delivery --candidate-receipt` usa il run e il tentativo della ricevuta e blocca una discordanza esplicita. Il controllo indipendente dell'artifact resta al gate. Conservare la richiesta originale di firma e la ricevuta validata byte per byte.
- Dalla richiesta di firma e dalla ricevuta validata verificata si ricavano i campi della consegna. Confronto della fixture su 14 opzioni della vecchia CLI e tre input nuovi (due file e digest verificato), mantenendo anche la provenienza del Candidate. Il digest fornito protegge da sostituzione rispetto all'esemplare esaminato. La sua provenienza va verificata in review. Il programma produce solo JSON su stdout. Usare una directory locale protetta e file di prova, senza scrivere richieste attive.
- [Job proposto](convoy-beta-transport.yml.example) con trigger distinto, un solo job di trasporto, stesso lock, ambiente protetto e permessi di lettura. Da tre riferimenti a segreti nel workflow multiuso a uno nel modello. Nessun passo di firma, nessun riferimento al keystore. Il vecchio passo di sola promozione già riceveva solo la chiave di trasporto. La superficie dichiarata del job si riduce, la disponibilità potenziale di segreti nell'ambiente condiviso resta invariata.
- Il gate esistente controlla il commento personale PR #10, identità del prodotto, provenienza, upgrade, custodia e hash del cifrato. Il percorso dedicato verifica anche il run di firma, i passi riusciti e la richiesta originale all'HEAD immutabile. Ricostruisce la richiesta attesa. Il risultato intermedio non è consumabile dal passo di trasferimento. La seconda fase ricontrolla i byte della richiesta e richiede un lease valido prima di abilitarlo. Nessuna firma o upgrade accettati nel job dedicato.

```sh
python3 -I tools/convoy_lean_handoff.py prepare "$SIGN_REQUEST" "$VALIDATED" --reviewed-sha256 "$REVIEWED_SHA" > "$LOCAL_HANDOFF"
python3 -I tools/convoy_lean_handoff.py verify "$SIGN_REQUEST" "$VALIDATED" "$LOCAL_HANDOFF"
# Solo dopo futura installazione autorizzata, osservazione in lettura
python3 -I tools/convoy_lean_handoff.py watch "$LOCAL_HANDOFF" "$RUN" "$ATTEMPT" "$HEAD" --seconds 1200
```

## Attesa dell’approvazione e rinnovo

[Fallimento reale +52](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8119581668), [primo job](https://github.com/Arduino89/convoy-mesh/actions/runs/52102353515/job/161106023935) e [secondo](https://github.com/Arduino89/convoy-mesh/actions/runs/52102353515/job/161111108713). Dalla creazione alle 11:34:18 UTC all'avvio job alle 11:46:13 sono passati 715 s, comprendenti attesa e coda. Fallito il preflight alle 11:47:51, riuscito al tentativo 2 alle 11:51:08. A parità di vita **sintetica** di 300 s, il controllo reale rifiuta il lease anticipato di 715 s e accetta quello fresco dopo i controlli. Nessun token emesso in prova.

Il comando di osservazione confronta repository, ref, workflow, evento, run, tentativo, HEAD, job, passi e richiesta a quel commit. Attende la conclusione positiva della verifica e il passo di attesa in corso. Solo `READY_FOR_LEASE` indica la finestra utile per l'emittente autorizzato, previa verifica di review, consenso ancora valido, destinazione privata e stato dell'operazione. `TRANSFER_IN_PROGRESS` non chiede emissione. Nessuna emissione automatica. Il formato già in uso verifica run, tentativo, sorgente e versione. Il digest della richiesta è controllato dal job e dall'osservatore, non è un vincolo incorporato nel lease.

Restano 90 s di attesa al preflight e più di 150 s di vita residua richiesti. Rilegge la credenziale cifrata anche al trasferimento. Sotto 60 s o su errore Git il client esistente richiede oltre 120 s. L'emittente deve essere disponibile per la rotazione prima della scadenza. La latenza reale, i consensi Sites nativi e la rotazione restano da verificare. Stop se non pronto, revocato, scaduto, esito ambiguo o audience ignota.

## Risparmio misurato e confine di autorità

| Misura | Oggi | Proposta verificata su fixture |
|---|---|---|
| Input per generare la consegna nel caso provato | 14 opzioni | 2 file e 1 digest |
| Riferimenti a segreti distinti nel workflow di consegna | 3 | 1 |
| Gesti GitHub ordinari di Cama | 4 | 4 |
| Con una nuova approvazione per retry dovuto alla sola scadenza | 5 | 4 se la credenziale arriva nella finestra |

Conteggio dal via Candidate, esclusi consenso nativo e configurazione. Ambiente Candidate, commento personale sul payload, ambiente firma, ambiente di trasporto. Le opzioni sono lavoro dell'operatore. L'ultimo risparmio è la simulazione di un retry evitabile, nessuna diminuzione in produzione rivendicata. L'[autorizzazione continuativa](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8119314228) vale solo per la consegna privata conforme. La firma resta una decisione distinta.

**Approvazione unica sospesa.** Il pilota 704 non autorizza il riuso della sua prenotazione. Prima di togliere qualsiasi presidio servono firma esclusiva con codice fidato isolato, decisione personale vincolata al digest completo del candidato e del contratto, uso singolo atomico e custodia recuperabile anche dopo interruzione. Il confronto esatto dei file, il lock e la verifica del commento corrente da soli non lo garantiscono. Il job proposto non crea un ambiente dedicato né trasferisce segreti. La custodia separata richiede autorizzazione. Nessuna modifica di protezioni, permessi, credenziali, richieste o workflow attivi.

## Verifica e ritorno al percorso vigente

Dalla radice del ramo Lean eseguire le prove locali con bash, git, Python 3 con PyYAML, jq e OpenSSL. Usano una CLI GitHub finta senza fallback esterno e il certificato pubblico del repository. Nessuna APK o chiave reale richiesta.

```sh
bash -n tools/wifi40_release_build.sh
bash -n tools/convoy_lean_delivery.sh
python3 -B docs/delivery/check53.py
python3 -B docs/delivery/lean53/check_transport.py
python3 -B docs/delivery/check_site_readback.py
```

Le sette prove di trasporto nella copia operativa coprono anche duplicati e transizioni incomplete dei passi, tentativo errato, rifiuto della firma, destinazione e conservazione errate, commento di app, artifact scaduto, gate fallito, mutazione del parent o del cifrato, assenza e scadenza del lease, riuso della seconda fase e ricezione dopo upgrade separato. Le tre prove di readback coprono entrambe le versioni, digest errato e ultima parte rollback leggibile anonimamente. Verifiche locali e controllo del modello YAML. Nessuna esecuzione del job su Actions.

Una trasposizione meccanica dei commit Lean è sbagliata. Manca `check53.py` sul ramo operativo. Provati `git apply --check`, applicazione in copia pulita, confronto byte per byte e `git apply -R --check` con i perimetri seguenti. La seconda patch esclude i documenti di rendicontazione. I due workflow attivi coincidono e restano intatti. La ricevuta riporta gli SHA-256 delle due patch verificate. Gli SHA si riferiscono ai comandi esatti qui sotto, eseguiti con Git nel workspace di prova.

```sh
git diff --binary 2ddd04f7c9407cfe98bee9581dc7e38ba327c4a0 deb5c910b8e7738ccdec28af8252c1bb95046b42 -- tools/wifi40_release_build.sh docs/delivery/53-pin.patch docs/delivery/check53.py
git diff --binary deb5c910b8e7738ccdec28af8252c1bb95046b42 6041da7a3a5c7042244b17c216a9286d64ad1829 -- tools/convoy_lean_delivery.sh tools/convoy_lean_handoff.py docs/delivery/lean53/check_transport.py docs/delivery/lean53/convoy-beta-transport.yml.example
```

1. Dopo review di Jarvis e autorizzazione di Cama, importare A1 separatamente. Se A2 è sospeso, mantenere la pipeline vigente con i suoi gate e pin obbligatorio. Eseguire prima i controlli sul contratto e sulla custodia +52. Verificare Candidate unica, smoke API35 e payload prima della decisione di firma. Preservare dati, identità, consenso e UID nell'upgrade in-place.
2. Solo dopo un'ulteriore decisione, separare il trasporto. Prima della messa in servizio verificare il codice effettivo del runner, la custodia del destinatario, le protezioni e l'emittente. Il modello non si attiva finché resta in docs. Se adottato, un solo percorso per richiesta. Mai inviare anche la richiesta tradizionale. In caso di rinuncia fermare le nuove richieste e tornare al percorso vigente dopo aver riconciliato l'ultimo stato.
3. In caso di arresto rileggere i checkpoint. Se la firma è provata riprendere da signed-preupgrade mediante upgrade-only. Se validato riusare i byte identici, senza rifirmare. Verificare lo stato prima di un nuovo tentativo, sempre con lease del tentativo giusto. Se lo stesso sorgente è già preparato verificarne il contenuto. Se la pubblicazione è già riuscita passare al readback. Il job prepara soltanto la sorgente.
4. Preservare il riferimento +52 e l'artifact 17973365535 finché disponibile. In lettura sul run 52100963557 risulta non scaduto, scadenza registrata 2027-03-27T11:22:01Z. Riverificare prima dell'uso. Verificare installabilità, hash, byte, certificato, parti correnti e precedenti, accesso autenticato e diniego anonimo. In caso di difformità sospendere, riesaminare e ripristinare la sorgente privata nota solo con autorizzazione e nuovo readback. Il mantenimento della versione precedente non consente il downgrade sul telefono.
