# Collaudo GitHub inerte 703

> Archivio della prova conclusa. Per riprodurre le verifiche locali usare il codice a `2bc7cfb`. Non rilanciare il run o il setup 703.

**22 dicembre 2026 · LEAN_SINGLE_APPROVAL_PILOT_BLOCKED · manca il GO per il nuovo setup.** Nessun run, attempt, job, approvazione o artefatto GitHub 703. Nessun cambiamento alle protezioni. Il [GO del blocco 3](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7956538259) copriva esclusivamente lo slot v2. La [ricevuta](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7957956868) e la [review Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7958240072) restano valide. Si riparte dalle tre controprove e dal [mandato conclusivo](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7958336134).

## Decisione di setup richiesta a Cama

**`GO SETUP INERTE 703`** autorizzerebbe solo il pacchetto qui descritto e l'avvio di un singolo run sintetico dopo la verifica della configurazione. Il GO non vale come review del run. Nessuna approvazione è delegata. Codice fissato a [2bc7cfb](https://github.com/Arduino89/convoy-mesh/commit/2bc7cfb33d08a169164afc0c51820d86f9dca312) sul ramo `proposal/lean-one-approval-20261222`, fuori dalla pipeline. Controllo eseguibile [setup_inert_703.py](https://github.com/Arduino89/convoy-mesh/blob/2bc7cfb33d08a169164afc0c51820d86f9dca312/docs/delivery/setup_inert_703.py), Python standard e GitHub CLI già autenticata.

| Risorsa nuova | Unico perimetro consentito |
| --- | --- |
| Sorgente | `refs/heads/proposal/lean-pilot-703`. Una creazione al commit radice riproducibile `96e5d4c3071102d5f44364dff6306d873c15d2ed`, albero `f9575b3824e06fbcf153303b6a02fadc31d896d1`. Oggi è solo un oggetto Git locale. |
| Prenotazione | `refs/heads/proposal/lean-reservation-703`. Solo dopo review valida, due richieste concorrenti di creazione, due commit figli della sorgente con albero identico e messaggio pubblico diverso. Un solo ref vincitore, nessun aggiornamento o cancellazione. |
| `Inert 703 immutable` | Primo ruleset attivo di ramo. Include esattamente i due ref sopra, zero esclusioni, impedisce update e deletion, nessun bypass o eccezione di sincronizzazione. |
| `Inert 703 owner create` | Secondo ruleset attivo sulle stesse due stringhe esatte. Solo creation, unica eccezione User `152981025` (Arduino89), modalità `always`. Nessun altro ruolo, utente o App. |
| `lean-inert-review-703` | Nuovo environment GitHub vuoto, solo revisore Arduino89. Solo ramo `proposal/lean-pilot-703` tramite una policy di tipo branch, nessun tag. Bypass amministrativo disabilitato. `prevent_self_review=false` perché la stessa identità avvia il push e Cama usa personalmente la UI. Nessun dato o secret di release. |

Il repository pubblico deve essere `Arduino89/convoy-mesh`, ID `1036940870`, non fork. Operare senza amministratori concorrenti. Prima dell'installazione richiedere entrambi i ref liberi, assenza di conflitti e ambiente nuovo. La PUT GitHub può aggiornare un oggetto esistente, quindi è indispensabile ricontrollare l'assenza immediatamente prima dell'invio. Solo in ripresa dopo una scrittura nota si accetta il sottoinsieme esatto già installato, previo confronto con la ricevuta. Alla prima discordanza o risposta incerta fermarsi e rileggere, senza invii alla cieca.

**Limite attuale.** La lettura Cloud ha confermato ref e ambiente assenti, nessuna regola effettiva sui nuovi ref e `HOLD: setup incomplete` senza scritture. Le impostazioni generali di Actions non sono leggibili dall'integrazione (403). La precedente installazione v2 da Cloud aveva ricevuto 403 su `administration:write`. Non si richiedono privilegi aggiuntivi. Il titolare può usare la propria sessione amministrativa esistente, solo dopo il GO, se necessaria. Non creare o copiare token.

### Installazione dopo il GO

Sono ammesse al massimo quattro scritture di setup tramite API. Prima i due POST dei ruleset in ordine con rilettura degli ID, ambito ed eccezioni effettive su entrambi i ref. Seguono la PUT del solo ambiente nuovo e il POST della singola policy di ramo. [API ambienti](https://docs.github.com/en/rest/deployments/environments) e [policy di ramo](https://docs.github.com/en/rest/deployments/branch-policies). Esempio amministrativo per PowerShell, valido solo per la revisione fissata.

```powershell
$script703 = Join-Path $env:TEMP ("convoy-703-" + [guid]::NewGuid().ToString() + ".py")
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/Arduino89/convoy-mesh/2bc7cfb33d08a169164afc0c51820d86f9dca312/docs/delivery/setup_inert_703.py" -OutFile $script703
if ((Get-FileHash -Algorithm SHA256 $script703).Hash -ne "de5b8032905404476b97e6dc43e309036008b33cc3d00088457f01c097f45fb2") { throw "File inatteso" }
py -3.12 -I $script703 --apply
```

La PUT documentata non espone l'opzione di bypass degli amministratori. Se il solo controllo residuo la segnala, in [Settings → Environments](https://github.com/Arduino89/convoy-mesh/settings/environments) aprire esclusivamente `lean-inert-review-703`, deselezionare **Allow administrators to bypass configured protection rules** e salvare. Verificare con `py -3.12 -I $script703` senza `--apply`. Prima del push Codex deve ottenere autonomamente lo stesso `CONFIG_ONLY`, con gli stessi ID, ref ancora assenti e controllo delle altre protezioni invariato. Un invio riuscito da solo non basta.

**Ripristino.** Prima del push basta non avviare. Dopo il push fermare il processo di prenotazione e non approvare il run. Dopo la prenotazione conservare la prova e riconciliare in sola lettura. Non riaprire lo slot. Qualsiasi rimozione richiede autorizzazione separata e verifica di ID, contenuti, assenza di job attivi e uso esclusivo. Per una dismissione autorizzata conservare le ricevute, rimuovere soltanto l'ambiente nuovo, disattivare la sola immutabilità 703 durante la rimozione dei due ref esatti, poi rimuovere i soli due ruleset 703. Nessuna pulizia automatica. Cronologia GitHub e oggetti pubblici già scritti possono persistere.

## Prove e diagnosi

Base remota `3682b2e7860d7b4c190b3608a72c276b508f5786`. Recuperati 55/55 indipendenti e gara v2 senza rieseguire la campagna. Slot v2 ancora a `a0bc22b6e54b22e65f4d15b555f5ade07140bbe2`. Rilette le regole 30231667 e 30231927, i rispettivi bypass e i tre vincoli effettivi. PR #10 draft a `158e7c266e0ba8b1e30ee7897b4c78b907d7b16f`.

| Controprova riprodotta sulla base | Correzione in [af8b1a1](https://github.com/Arduino89/convoy-mesh/commit/af8b1a1edfbeaf41c65f9b7eca521508cabf221d) e verifica |
| --- | --- |
| `upgrade` ripetuto falliva con `FileExistsError` su `validated` | Ripresa dai byte già presenti, verifica di entrambi i checkpoint, firma, grafo e prenotazione. Un file alterato blocca la ripresa, senza sovrascrittura. |
| Risposta persa dopo consumo, restavano 64 byte senza ricevuta recuperabile | Marcatore esclusivo prima dell'effetto e ricevuta canonica verificata. La rilettura restituisce la stessa ricevuta. Se incompleta, nessun secondo consumo. |
| Due workspace indipendenti, stesso intento, due firme | Due processi, chiavi distinte e registro condiviso in un terzo processo. Solo il possessore della chiave collegata alla prenotazione riletta firma. Una firma su due, anche se il primo salvataggio fallisce nessuna nuova firma. |

**26/26 mirati in locale.** 17 prove di ripresa e passaggio, 9 di configurazione e integrazione. Primo giro 16/17, la chiave alterata veniva respinta già sul vincolo del vincitore. Ora si verificano separatamente anche il rifiuto della firma e quello della prenotazione. Lo schema GitHub 2026-03-10 include un possibile elemento `branch_policy` fra le protezioni. Riprodotto il rifiuto errato e corretto il controllo, conservando la verifica indipendente della policy esatta e il rifiuto di regole extra.

[Prova della catena](https://github.com/Arduino89/convoy-mesh/blob/2bc7cfb33d08a169164afc0c51820d86f9dca312/docs/delivery/check_final_pilot.py) con identità fittizia, risposte GitHub simulate, Git locale reale, creazioni concorrenti, perdita della risposta vincente e workspace distinti. Verificate rilettura della prenotazione, una sola ricevuta, doppia riconciliazione, ZIP e firma indipendenti. Rifiutati contesto, run, tentativo, job, ref, ruolo, utente, chiave, digest, intento o ricevuta diversi, bypass abilitato, doppio runner coincidente, archivio alterato o scaduto, decisione rifiutata. Provati ritardo di visibilità dell'approvazione e arresto fra firma e custodia. Setup simulato idempotente, zero scritture su slot occupato. Riproduzione dalla proposta con Python 3.11+, cryptography con API raw, PyYAML, Git, jq e actionlint 1.7.12.

```sh
cd docs/delivery
python3 -B -m unittest -v check_inert_handoff check_final_pilot
actionlint -shellcheck='' -pyflakes='' lean-pilot.yml.example
python3 -B pilot_relay.py build
python3 -I setup_inert_703.py
```

L'ultimo comando è in sola lettura e deve restare in HOLD fino alla configurazione. Verificati sintassi Actions e contenuti esatti dell'albero senza genitori. Il [push inerte precedente](https://github.com/Arduino89/convoy-mesh/actions/runs/51089574775/attempts/1) conferma attore e trigger su ramo di proposta, con runner distinti. Riletti i metadati pubblici, lo schema di review e i riferimenti delle action. Restano da provare sul 703 la creazione del ramo protetto, i permessi effettivi del token temporaneo, la review personale e la catena remota.

## Ripresa tecnica dopo CONFIG_ONLY

1. Ricreare localmente il commit con [pilot_relay.py](https://github.com/Arduino89/convoy-mesh/blob/2bc7cfb33d08a169164afc0c51820d86f9dca312/docs/delivery/pilot_relay.py) e verificare SHA e albero indicati. Unico push di creazione sul ref sorgente, senza force. Contiene solo [lean-pilot.yml.example](https://github.com/Arduino89/convoy-mesh/blob/2bc7cfb33d08a169164afc0c51820d86f9dca312/docs/delivery/lean-pilot.yml.example) come `.github/workflows/lean-pilot.yml` e [inert_pilot.py](https://github.com/Arduino89/convoy-mesh/blob/2bc7cfb33d08a169164afc0c51820d86f9dca312/docs/delivery/inert_pilot.py). Nessuna eredità di altri workflow, nessun input libero. Solo push di creazione di Arduino89, tentativo 1. Checkout, upload e download fissati per SHA. Runner standard Ubuntu 24.04 del repository pubblico, nessun servizio a pagamento. Permessi del workflow limitati a lettura di contents, actions e deployments. Nessuna scrittura Git dal runner.
2. Identificare lo stesso run dal ref, SHA, evento e attore. In `docs/delivery`, `python3 -B pilot_relay.py preview --run ID` verifica la richiesta in attesa. Confrontare digest con il riepilogo. Avviare `python3 -B pilot_relay.py reserve --run ID --digest DIGEST` in Cloud prima di comunicare a Cama il link diretto e il testo esatto. Solo Cama usa **Review deployments** sul run, con il digest esatto come unico commento. Scadenza dell'intento a 24 ore dalla creazione. Nessun agente approva, nessun rerun.
3. Il processo Cloud resta necessario durante la prova. Rilegge stato, attore, policy, ambiente, decisione, digest, due offerte con chiavi pubbliche, job attivi e runner distinti. Usa la sessione esistente per creare i due commit e concorrere sul solo ref di prenotazione. I lavoratori attendono circa cinque minuti. Solo il vincitore firma con chiave effimera il proprio record e i byte sintetici con SHA-256 `56aa78d11a2ef86428e3342f269a2a8d062b2c354fe754989a7410a4a32a1684`. La chiave viene rimossa dal disco prima della firma. Nessuna chiave privata negli artefatti.
4. Custodia pubblica `inert-custody-703` per sette giorni. Il job di recupero scarica e verifica la ricevuta. `python3 -B pilot_relay.py read --run ID` verifica nuovamente senza firma la decisione, il ref, il digest dell'archivio e la ricevuta. Conservare SHA, run, tentativo, job, esiti dei singoli step, ID e digest. Lo slot da solo non prova l'effetto. Se la risposta è incerta, limitarsi alla riconciliazione. Se manca la ricevuta fermarsi.

**Interventi osservati sul 703 finora** · zero di setup eseguiti e zero review del run. Contare separatamente il GO, ogni eventuale azione amministrativa e la decisione personale effettiva. La cronologia non distingue l'uso delegato dello stesso account. Resta il rischio di modifica amministrativa delle regole o di occupazione anticipata. Nessuna equivalenza personale dichiarata. Restano i quattro passaggi GitHub osservati per +49. Qualsiasi futura integrazione richiede review Jarvis e autorizzazione di Cama. Mantenere commento PR, profilo EU, upgrade Android da baseline reale, gate di firma e consegna privata Sites separata con controllo di audience, versione e rilettura. Nessuna modifica ad app, +49/+48, PostHog, credenziali, release o protezioni operative.

**Contesto verificato** · README, CONTINUITY, contratti e pipeline. Enterprise main `8e581626a4b352191ed7811f575ee579d960e823`, profilo READY / CONTROLLED, routing EVIDENCE_AVAILABLE. Principio 11, livello 5 per combinare Actions, environment, ref Git e ricevute, livello 6 solo per le correzioni locali. EXECUTION EP-005/006/007/009/010 `8a17bda426a33b58ec5931ec04fc9efa51a2061e479c3eade2b4d26f8091026e`. VALIDATION EP-001/002/003/004/009 `bd8b0f6e83f5aeef52a04f7d3d07595d15c8de17b741ba12c4c9f4795bbb4b8d`.
