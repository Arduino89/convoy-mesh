# Lean Delivery · Una sola decisione personale per candidata Outdoor

**22 dicembre 2026 · GO alla review della proposta · HOLD all’attivazione.** [Mandato Jarvis su PR #10](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7950529552). Lo studio riguarda le versioni future. La +49 è il caso di controllo e non va rieseguita.

La scelta consigliata è una sola **Review deployments** su GitHub, dopo i test e prima della firma. Nella stessa finestra Cama conferma il digest di una scheda immutabile che include anche la destinazione privata. La decisione autorizza soltanto la sequenza indicata, subordinata alle verifiche tecniche e alla disponibilità delle autorizzazioni native di Sites.

**Oggi l’intera catena a una decisione non è dimostrata.** Mancano protezioni della sorgente di rilascio, equivalenza verificata dell’approvazione personale, isolamento della build EU, consumo atomico della decisione e una via Sites con delega e audience vincolate. Fino alla loro risoluzione restano i gate correnti. Nessuna autorizzazione della +49 è trasferibile.

## Quanto cambia per Cama

| Passaggio ordinario | +49 osservata | Disegno condizionato |
| --- | ---: | ---: |
| Environment di Release Candidate | 1 | 0 |
| Commento personale separato su PR #10 | 1 | 0 |
| Environment di firma e upgrade | 1 | 1, con digest nella stessa review |
| Environment di promozione Git | 1 | 0 solo con trasporto segregato e autorizzato |
| **Decisioni GitHub** | **4** | **1 (−3, −75%)** |
| Consenso OAuth, conferme di scrittura o deploy Sites | non deducibili dai run | ogni richiesta nativa resta obbligatoria |

Si contano i gate della candidata riuscita. Il primo tentativo Candidate fu fermato prima dell’approvazione Release. I marker di avvio, la review progettuale e il mandato di distribuzione sono distinti dai quattro gate. Il numero totale di gesti storici fuori GitHub è ignoto. Con una conferma Sites aggiuntiva il totale futuro sarebbe **due**. Se per il trasporto serve ancora l’environment attuale, anche quel passaggio rimane separato.

**Procedura futura, solo dopo attivazione autorizzata.** Aprire dal run fidato la scheda della candidata, controllare versione, sorgente, payload, profilo/cloud, sito, destinatari privati, rollback ed effetti. Se tutto coincide, selezionare solo l’environment di firma in **Review deployments**, riportare nella nota il digest SHA-256 integrale mostrato dalla scheda e premere **Approve and deploy** una volta. Con dati mancanti o inattesi scegliere **Reject**. Attendere la ricevuta finale. In caso di HOLD si riparte dall’ultimo checkpoint dimostrato, senza ripetere una firma già eseguita.

## Base verificata e ricevuta +49

Il rapporto Dots del thread `6b2a6503-4c60-83eb-831d-21697d3fd1b2` non è accessibile con gli strumenti disponibili. Questa è una ricostruzione indipendente. Il [precedente nel progetto](wifi42-private.md#scelta-architetturale-e-principio-11-livello-minimo-sufficiente) propone già un ambiente separato per il solo trasporto. Da solo risolve al più una richiesta di approvazione.

[PR #10](https://github.com/Arduino89/convoy-mesh/pull/10) aperta, draft, ramo `experiment/wifi-direct-offline-lab-20261121`, [HEAD verificata `158e7c266e0ba8b1e30ee7897b4c78b907d7b16f`](https://github.com/Arduino89/convoy-mesh/tree/158e7c266e0ba8b1e30ee7897b4c78b907d7b16f). Il [README alla base](https://github.com/Arduino89/convoy-mesh/blob/158e7c266e0ba8b1e30ee7897b4c78b907d7b16f/README.md#stato-operativo--14-dicembre-2026) descrive ancora la +46. [CONTINUITY alla base](https://github.com/Arduino89/convoy-mesh/blob/158e7c266e0ba8b1e30ee7897b4c78b907d7b16f/CONTINUITY.md) arriva a firma verificata e distribuzione in attesa. Le prove successive vanno distinte.

| Fonte | Riscontro in sola lettura |
| --- | --- |
| [Candidate 50889581812/2](https://github.com/Arduino89/convoy-mesh/actions/runs/50889581812/attempts/2) · [ricevuta](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7938088278) | Marker `6441f75`, sorgente `b292a7e79a1246bf8bde92a3204d24f366152966`, `0.7.7-outdoor+49`, `private-p9-eu-330212`. Entrambi i job verdi. |
| [Consenso PR](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7938196197) · [firma 50980136997/1](https://github.com/Arduino89/convoy-mesh/actions/runs/50980136997/job/157385999073) · [ricevuta](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7942383673) | Marker `37ec4f2`. Upgrade +48 → +49 su API 35, downgrade respinto, uscita di rete bloccata. Stadio `validated_distributable`, APK firmato di 60 760 488 byte. |
| [Richiesta di consegna](../../.github/convoy-beta-delivery-request.json) · [51028478346/1](https://github.com/Arduino89/convoy-mesh/actions/runs/51028478346/job/157546165400) | Marker `e33dc50`, successivo lease cifrato `158e7c2`. Il job verde certifica `SOURCE_PREPARED` al commit privato `7004b71867579e67d7cde63cd3e6da6074f8977a`, +48 conservata. Nessun artifact di consegna nel run. |
| Sites nativo · `get_site`, `list_site_versions`, `get_site_version`, `get_deployment_status` | Convoy Outdoor attivo, versione Sites **27** con lo stesso commit, deployment associato `succeeded`, audience corrente `custom`, revisione 1. Riscontro ripetibile dal proprietario tramite il commit e l’ID di deployment della versione. Nessun elenco nominativo esposto. |
| [Verifica HTTP richiesta](wifi42-private.md#revisione-43--checkpoint-separati) | Ricevuta autenticata `HTTP_VERIFIED` per +49 e rollback +48 non reperita. Il deploy è confermato. Accesso anonimo negato e ricostruzione HTTP integrale restano da documentare. Nessuna nuova sessione o credenziale richiesta per questo studio. |

Confrontati i digest ZIP delle copie locali con `GET /repos/Arduino89/convoy-mesh/actions/runs/{id}/artifacts`. **4/4 corrispondono** per Candidate `17513663886`, pre-upgrade `17523393125`, validato `17524456925` e provenienza `17525041170`. Verificati anche i tre digest CMS, i riferimenti della richiesta e l’identità della ricevuta nei due ultimi ZIP. Nessuna decifratura o nuova verifica Android. Il download diretto della provenienza ha restituito 403 sul redirect allo storage. Le copie con hash corrispondenti consentono il riscontro senza dipendere da quel download.

| Oggetto | SHA-256 |
| --- | --- |
| APK prima della firma | `f1d37b478c303be766761ab188734e777ad3c53ddd274571e436606460f9103c` |
| Payload comune | `d2c7c1478feb29d8febbf350d9fe07447b4856fa1ba656e5d16f164620df095d` |
| APK firmato +49 | `a71d798faaa50ff637f273d4b3908ced30bb51fab496d1671d7598b7906b958d` |
| APK di rollback +48 | `68a07e4d07407b6ea74eba60663ec956eda375519a93381f0d118684e7fd6497` |
| File `signed-49-receipt.json` | `39ba2312a8ee845a4cf0e0d21cf0f8695197c2094c62b432607e668ae49e209c` |

## Cosa consentono i contratti attuali

- **Build.** [Candidate](../../.github/workflows/convoy-beta-candidate.yml#L17-L96) assegna `convoy-beta-signing` all’intero job Release. Lo step di compilazione riceve i valori EU, non passa direttamente il keystore. MethodChannel è separato. [Lo script](../../tools/wifi40_release_build.sh#L25-L65) incorpora nel profilo EU un token di ingestione persistente e controlla il suo pin solo se fornito. Un altro environment con quella chiave non soddisfa il requisito letterale di build senza chiavi permanenti.
- **Autorità.** [Delivery](../../.github/workflows/convoy-beta-delivery.yml#L1-L41) richiede lo stesso environment a ogni run. [La riga personale](../../tools/convoy_lean_delivery.sh#L114-L120) vincola versione, profilo, cloud, sorgente e payload. [Il gate](../../tools/convoy_lean_delivery.sh#L612-L680) verifica PR #10, login, `performed_via_github_app == null` e presenza della riga esatta. Manca il legame con audience, workflow e uso singolo. `owner_authorized` da solo non basta. `deliver_sites` resta `false` anche nell’operazione separata `deliver-sites`.
- **Provenienza.** [I controlli Candidate](../../tools/convoy_lean_delivery.sh#L682-L745) verificano run, tentativo, job, step, ricevuta e CMS. Il download usa il nome. Occorre fissare anche HEAD, ID e digest dell’archivio. [`checkpoint_steps`](../../tools/convoy_lean_delivery.sh#L585-L610) pretende esattamente un job completato. [La promozione](../../tools/convoy_lean_delivery.sh#L866-L916) richiede un run di validazione riuscito. Lanciare semplicemente il push nello stesso job renderebbe impossibile questa verifica.
- **Trasporto.** [Il lease](../../tools/convoy_lean_delivery.sh#L561-L583) lega run, tentativo, source, versione e scadenza, con oltre 150 s residui al gate iniziale. Non dimostra delega OAuth al deploy, identità dell’audience o consumo singolo del permesso. Un nuovo contratto deve coprire anche queste condizioni.

## Disegno proposto per la review

### 1. Preparare una volta senza segreti di rilascio

Un marker di candidata già ammesso sul ref previsto avvia i test. Il loro completamento verde abilita automaticamente il preflight, senza un nuovo avvio manuale. Isolare la build dal ref autorizzato a usare le chiavi. Il runner effimero riceve solo lettura minima, checkout per SHA, dipendenze verificate e certificato **pubblico** di trasporto fissato. Niente environment di firma, segreti di repository, chiavi private, credenziali Sites o cache scrivibile condivisa con il firmatario. Controllare che nessun altro workflow raggiungibile dalla sorgente non fidata possa acquisirli.

Mantenere una sola Release universale, test Flutter, analyzer, Kotlin, smoke Release e MethodChannel API 35. Consentire il solo recupero ADB già previsto, senza cambiare byte. Chiudere con `candidate_tested` cifrata e ricevuta. I profili cloud-off sono compatibili con questa separazione. **EU resta HOLD** finché esige una chiave permanente nel runner. Serve una soluzione esplicitamente autorizzata per un input client realmente non segreto, con pin indipendente obbligatorio, oppure una diversa architettura. Nessuna sostituzione silenziosa del profilo o ricompilazione dopo il consenso.

### 2. Mostrare e vincolare la candidata prima di chiedere il consenso

Un preflight fidato, senza privilegi di firma, ricostruisce da GitHub e dalla destinazione una scheda con formato chiuso. Pubblica nel riepilogo del run i dati verificabili, il riferimento alla vista privata dei destinatari e il digest. Il ref di controllo è già fissato. L’ID del run entra nella scheda generata durante l’esecuzione, evitando di inserire in un commit il suo stesso hash.

| Blocco | Valori da fissare integralmente |
| --- | --- |
| Identità e scopo | Schema, ID repository, package, nome e codice versione, sorgente completa, profilo, modalità cloud, operazioni autorizzate, scadenza UTC, identificatore univoco. |
| Candidate | Workflow ID, path e HEAD, run/tentativo e ID dei job, prove dei gate, ID e SHA-256 ZIP, ricevuta, CMS, byte e SHA dell’APK pre-firma, SHA del payload. |
| Esecutore | Ref protetto, SHA del workflow di consegna, run/tentativo, environment ID, policy e digest di workflow, script, action e componenti eseguibili, pin del firmatario e del destinatario CMS. |
| Rollback | Versione, provenienza e ricevuta validata della baseline, dimensioni, SHA-256, certificato, HEAD Git privato e versione live precedente. |
| Consegna | Unico progetto Sites e origin HTTPS autorizzati, modalità `custom`, revisione e impronta della lista effettiva di accessi. Identità e dettagli restano nella vista privata. Nessuna facoltà di cambiare audience. |

Usare JSON canonico UTF-8 con schema chiuso, chiavi ordinate, nessuno spazio superfluo, stringhe identificative ASCII, interi positivi limitati, hash esadecimali completi. Rifiutare duplicati, null, tipi ambigui e campi inattesi. Calcolare SHA-256 su un prefisso di dominio versionato e sui byte canonici. La sorgente del digest atteso deve essere indipendente dagli input del job che chiede di firmare. Non si può conoscere prima della firma lo SHA del binario firmato. Legarlo dopo, tramite ricevuta che conserva lo stesso digest d’intento e lo stesso payload.

### 3. Una review GitHub e consumo una sola volta

**Verifica nativa.** In questo repository pubblico l’[environment](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) `convoy-beta-signing`, ID `28033367362`, ha un solo reviewer, `Arduino89`, User ID `152981025`. `prevent_self_review=false`, `can_admins_bypass=true`, `deployment_branch_policy=null`. Branch operativo e `main` risultano non protetti e non risultano ruleset applicabili al ramo operativo. I tre endpoint [Candidate](https://api.github.com/repos/Arduino89/convoy-mesh/actions/runs/50889581812/approvals), [firma](https://api.github.com/repos/Arduino89/convoy-mesh/actions/runs/50980136997/approvals) e [promozione](https://api.github.com/repos/Arduino89/convoy-mesh/actions/runs/51028478346/approvals) riportano ciascuno una review approvata dello stesso utente e ambiente, senza nota. Sono riscontri storici, inidonei ad autorizzare il nuovo schema.

1. **Prima di qualsiasi uso reale** proteggere il ref di controllo e l’accesso all’environment, impedire il bypass, separare iniziatore automatico e reviewer personale e impedire l’auto-approvazione. Limitare i ref ammessi, le modifiche a workflow/script e le action a SHA revisionati. Approvare preventivamente il codice che potrebbe leggere i segreti. Uno script dentro un job compromesso non può difendere quei segreti. Nessuna esecuzione di script presi dalla candidata nel contesto privilegiato.
2. **Una sola decisione.** [GitHub permette una nota nello stesso invio](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments). Rendere obbligatoria per il contratto la nota contenente esattamente il digest completo. Solo il job protetto riceve l’environment. Rileggere [la cronologia del run](https://docs.github.com/en/rest/actions/workflow-runs#get-the-review-history-for-a-workflow-run) senza scriverla. Pretendere una sola review `approved`, il solo ambiente previsto, ID, login e tipo User attesi, nota esatta, stesso run, workflow e ref fissati, tentativo di consegna 1. Dati mancanti, revoca, stato ambiguo, bypass, scadenza, rerun o drift bloccano gli effetti. Nessun bot scrive commenti di consenso o richiama l’API di approvazione.
3. **Limite di identità.** La cronologia osservata espone `user`, `state`, `environments` e `comment`. Non attesta il gesto personale via browser, l’origine applicativa come nel commento PR, né il tentativo. Un ID User da solo non distingue l’uso delegato di credenziali. Prima di sostituire la riga PR occorrono prova di attribuzione personale adeguata, esclusione delle deleghe e accettazione esplicita di Jarvis e Cama. Se manca equivalenza, conservare anche il gate personale vigente. Vietato convertire la vecchia riga in una review.
4. **Consumo atomico.** Prima della firma riservare una sola volta `(repo, package, versionCode, fase)`, mai solo l’hash sostituibile. Il primo record vincola irrevocabilmente digest, run e tentativo. Le fasi successive devono riferirsi a quel record, al predecessore concluso e allo stesso intento. Per ogni effetto usare una creazione atomica esclusiva seguita da ricevuta separata. Includere firme storiche e versioni già emesse nel controllo di unicità. `concurrency` serializza ma non impedisce un replay tardivo.
5. **Ipotesi minima da validare.** Riusare [ref Git create-only](https://docs.github.com/en/rest/git/refs#create-a-reference) in uno spazio protetto da modifica e cancellazione, con scrittore fidato limitato alla prenotazione e senza bypass. Nessun dato sensibile nei ref. I workflow attuali hanno `contents: read`. Non allargarne genericamente i permessi. Se la piattaforma non consente il vincolo, HOLD. Dopo errore o risposta persa, riconciliare in sola lettura. Una prenotazione senza esito certo non autorizza una seconda esecuzione.

### 4. Conservare firma, upgrade, custodia e recupero

Riutilizzare [`sign-candidate`](../../tools/convoy_lean_delivery.sh#L936-L1004), [preparazione e finalizzazione](../../tools/convoy_lean_delivery.sh#L1042-L1247), con [upgrade Android esistente](../../.github/workflows/convoy-beta-delivery.yml#L55-L145). Subito prima della firma verificare di nuovo sorgente di controllo e intento, download per ID immutabile, hash ZIP e CMS, APK decifrato, package, versione, ABI, profilo e payload. Firma con certificato fissato, confronto del payload dopo la firma, custodia cifrata `signed_unvalidated` prima dell’upgrade.

Validare l’upgrade in-place dalla baseline su API 35, downgrade respinto, comportamento cloud previsto ed egress disabilitato. Solo con tutti gli step verdi, sigillare `validated_distributable` e rileggere dalla custodia sia il CMS sia la ricevuta. Conservare ID, digest, dimensioni, prove, scadenze e relazione con la baseline. Il certificato di trasporto scade il **7 gennaio 2027** e il gate richiede almeno 24 ore residue. La rotazione resta un mandato separato. La retention da sola non garantisce il recupero.

Il delta futuro deve introdurre un contratto versionato per le ricevute, sostituendo il rimando al commento solo nel percorso autorizzato. Mantenere il lettore storico. Se si aggiunge il preflight nel run di firma, accettare per il nuovo schema **solo** il grafo esatto preflight → firma, entrambi conclusi e verificati. Conservare il controllo a job singolo per lo schema esistente. Un consumatore separato di sola promozione verifica il run terminato e la custodia, senza accesso al keystore. Due environment sequenziali con reviewer non si sbloccano con un solo clic.

Se l’upgrade fallisce, conservare `signed_unvalidated` e ripartire solo dalla validazione tramite procedura autorizzata. Se la consegna fallisce, conservare `validated_distributable` e la baseline. Nessuna nuova firma. Una fase già completata è riutilizzabile solo tramite evidenza del suo risultato. Nessun fallback automatico al percorso storico dopo un rifiuto del nuovo gate. Un effetto incerto, un’autorizzazione scaduta o una nuova candidata richiedono stop e decisione esplicita sul recupero.

### 5. Consegna privata con Sites

**Confine OAuth.** Le capacità native osservate per questo sito Cloudflare distinguono accesso Git temporaneo, salvataggio, deploy e lettura HTTP autenticata. La connessione Sites di questa sessione non conferisce a GitHub Actions una delega OAuth. Non emerge un’autorizzazione non interattiva garantita per l’intera catena, né la prova che ogni versione richieda sempre un nuovo consenso. Nessuna prova di scrittura è ammessa dallo studio.

| Fase | Verifica richiesta e punto di arresto |
| --- | --- |
| Prima di scrivere | Verificare permesso ancora valido, [ID del sito](../../tools/convoy_lean_delivery.sh#L13-L20), [origin](../../tools/convoy_site_readback.py#L12), HEAD e versione live di partenza, policy `custom`, revisione e impronta canonica dei permessi effettivi. Includere utenti, gruppi, editor e accessi esterni. Se una parte è solo un conteggio non verificabile o la composizione di un gruppo può cambiare senza controllo, HOLD. |
| Accesso Git | `create_source_repository_write_credential` dà accesso temporaneo al solo repository del sito. Con `work_proxy` non c’è un token trasferibile. Mantenere ogni capacità nel proprio contesto. Nessun token di sessione in Actions, file, log, artifact o commenti. Il vecchio lease cifrato non è una delega generale. Se manca un percorso autorizzato per trasferire privatamente i byte verificati, fermarsi alla custodia. |
| Preparazione | Riusare [staging, verifica delle parti e protezione della baseline](../../tools/convoy_lean_delivery.sh#L1248-L1514) nel solo contesto autorizzato. Avanzare il ref privato soltanto dall’HEAD atteso. In caso di conflitto fermarsi. Se la stessa ricevuta è già presente, ricontrollarla senza push. `SOURCE_PREPARED` conclude solo la fase Git. |
| Salvataggio | Per audience `custom` usare `save_site_version` sul commit completo alla punta del ramo Sites, con archivio derivato solo da quel commit o build remota supportata. Verificare la corrispondenza tra sito, commit e ID di versione salvato. Vietare deploy di una generica versione “latest”. |
| Pubblicazione | `deploy_site_version` agisce sull’audience **corrente**. Rileggere la policy prima di staging, salvataggio, deploy e dopo il deploy. La firma dell’API non ha una precondizione atomica sulla revisione. Serve un blocco effettivo delle modifiche concorrenti a permessi e versione live o una garanzia equivalente del provider. Due letture non chiudono la finestra di gara. Senza garanzia, HOLD prima di pubblicare. |
| Ricevuta | Associare `deployment_id`, versione, commit e stato `succeeded`. [Readback indipendente](../../tools/convoy_site_readback.py) su root, pagine, ricevute, script e frammenti di entrambe le versioni. Richiedere 401/403 anonimo, 200 autenticato nello stesso origin, byte e hash completi e confronto con le ricevute fidate. Solo allora `HTTP_VERIFIED` e `DELIVERED`. |

Le opzioni `publish_on_push=private`, `save_version_and_deploy_private` e `deploy_private_site_version` sono riservate al solo proprietario. Escluderle su questo sito. Non modificare la condivisione per adattarla allo strumento. Conservare la versione live precedente e il percorso di rollback. Dopo un’anomalia post-deploy bloccare altre scritture, segnalare l’esito incompleto e consentire il ripristino solo con autorità esplicita e stesse verifiche.

**Alternativa in assenza di delega.** Concludere la fase automatica con APK validato e custodito. Il titolare prosegue nel contesto Sites autorizzato dal checkpoint verificato, con eventuale consenso nativo, accesso privato invariato e controlli di concorrenza. Se manca anche qui una precondizione di sicurezza, restare in HOLD. Nessuna scorciatoia tramite credenziali Git, token HTTP o API di approvazione.

## Prove, limiti e prossima decisione

Le prove si eseguono dalla radice del ramo di proposta con Python 3 e Git, senza rete, chiavi o strumenti Android.

```sh
python3 -B docs/delivery/check_single_approval.py -v
python3 -B docs/delivery/check_site_readback.py -v
```

| Prova | Risultato e limite |
| --- | --- |
| [Modello offline](check_single_approval.py) | **9/9**. Variazioni di tutti i 38 campi della scheda sintetica, schema ambiguo, scadenza, rerun, destinazione e profilo errati, evidenze mancanti o alterate, sostituzione CMS, ricevuta non validata e cambio destinatari a revisione costante. In 50 ripetizioni con due processi Git concorrenti su un ref temporaneo, sempre un solo vincitore e due replay tardivi respinti per ripetizione. |
| [Regressione esistente](check_site_readback.py) | **3/3**. Ricostruzione delle due versioni con trasporto in memoria, digest errato e ultimo frammento di rollback esposto. |
| Verifica esterna | Cronologia e job reali +49, quattro archivi confrontati, deploy e policy Sites letti. Nessun test sintetico rappresenta un’approvazione personale. Le prove locali non dimostrano ACL GitHub, consumo atomico remoto, OAuth, assenza di gare lato Sites o consegna HTTP live. |

**Review richiesta a Jarvis.** Prima di proporre l’attivazione servono un ref di controllo protetto, garanzia d’identità personale, percorso di build EU conforme, prenotazione esclusiva protetta, trasporto segregato e garanzia sull’audience. Con autorizzazione Cama specifica, provare in ambiente isolato la review reale su dati inerti, i rifiuti per identità/digest/rerun e drift del workflow, un doppio avvio e un cambio di audience concorrente. Non usare la +49 come nuova candidata. Fino a quel momento il ritorno al comportamento attuale consiste nel lasciare il ramo isolato.

**Governance.** Verificato Cama Enterprise `main` a `8e58162` con indice, modello operativo, principi, manifest Convoy e protocollo di continuità. Il riferimento storico del manifest non sostituisce PR e mandato correnti. Principio 11, livello 5 per comporre i controlli disponibili e livello 6 per il solo delta locale di prova. La configurazione da sola non copre il vincolo al digest né il contratto di provenienza a job singolo. Nessun servizio o nuova autorità introdotti.

Contesto Enterprise risolto con profilo `READY / CONTROLLED`, routing `EVIDENCE_AVAILABLE`. Impronte EXECUTION `90c6a5e324d517c74794c70b42ef82fb88973e498ad3cb009751fdef6789e37f` (EP-005, 006, 007, 009, 010) e VALIDATION `3f9c992cf5a09ac6746bbeb9356061b26a358629d67ad2a11332c9ab69417e49` (EP-001, 002, 003, 004, 009). Sei note operative consultate. Riferimenti completi nella ricevuta di esecuzione locale. Gli impedimenti riguardano il contratto locale. Nessuna estensione di autorità o aggiornamento della governance centrale.

## Pilota iterativo · 22 dicembre 2026 · blocco 1 PASS solo inerte

[Mandato PR #10](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7953537199).
Codex scrittore sul solo ramo di proposta, Jarvis reviewer indipendente, Cama decide l'attivazione.
Preflight centrale `8e58162`, profilo rivalutato PROTOTYPE 100/100 READY CONTROLLED, routing EVIDENCE_AVAILABLE.
EXECUTION `a7d786ec57855da77961ae9537338512b56875ec6ba4bc08ff89332c5921f91b`
(EP 005/006/007/009/010), VALIDATION `218e44a854c028cbcab286c37c998d80be878b914f3720d9d52d1e33c2536a5c`
(001/002/003/004/009). Notebook 2026-08-25 012/010/013/001/003 e 2026-09-08 001.
Livello 5 per comporre push e workflow_call nativi, livello 6 per il filtro esatto e la prova sui byte
che il solo trigger non offre. Nessun servizio, PAT, dispatch su main o push ricorsivo da GITHUB_TOKEN.

### Prova ripetibile e configurazione minima

Il ramo iniziale `93b199a` non aveva trigger corrispondenti. Il [chiamante a b754873](https://github.com/Arduino89/convoy-mesh/blob/b754873ef72ff74eaf9db155b26b909d5b5e928d/.github/workflows/lean-inert-probe.yml)
ascolta soltanto push del proprio file sul ramo di proposta. Invoca due volte
[il controllo a 76cb1ec](https://github.com/Arduino89/convoy-mesh/blob/76cb1ec4ed7b3cdd34d349f5a5f6bb7e49e56eea/.github/workflows/lean-inert-control.yml)
per SHA intero. Nessun checkout, action esterna, environment, secret, cache o write token.
Il controller verifica evento e identità GitHub e legge soltanto 2178 byte pubblici di CHANGELOG.md
dal commit operativo fissato `158e7c2` come dati, senza eseguirli. Il ref sorgente è un'etichetta
ammessa per quella coppia statica verificata su GitHub, non una risoluzione dinamica. La sorgente
sostituita `93b199a` ha lo stesso blob e viene rifiutata prima del download.

[Run 51089574775/1](https://github.com/Arduino89/convoy-mesh/actions/runs/51089574775), push Arduino89
(ID 152981025) da connettore, zero review environment. Due check eseguiti, consume
157755813739 riuscito, 157755831892 saltato per rifiuto, [evidence 157755881527](https://github.com/Arduino89/convoy-mesh/actions/runs/51089574775/job/157755881527)
ha controllato gli output. 18 s da creazione a ultimo aggiornamento, 14 s sommando i quattro
job eseguiti. Runner standard ubuntu-24.04, repository pubblico, nessun artifact o servizio pagato.
Costo runner $0 secondo [tariffa GitHub](https://docs.github.com/en/billing/concepts/product-billing/github-actions),
nessuna lettura della fattura. Nessuna identità aggiunta. L'attore del push non prova consenso personale.

- `python3 docs/delivery/check_inert_control.py -v` (PyYAML) passa 8/8 offline. Simula anche attore
  estraneo, ref, rerun, push forzato, byte alterati ed esiti mancanti.
- `python3 docs/delivery/verify_inert_run.py` da revisione fidata interroga API pubbliche e controlla
  l'esperimento fissato, inclusi ID, SHA chiamante e chiamato, job, step e sei mutazioni respinte.
  Qui eseguito con check_receipt sui due JSON REST letti dal connettore GitHub, senza token locale.
  L'assenza futura del run dopo retention non costituisce PASS. Non accettare risultati autocertificati dal ramo.

### Inventario e confine

Snapshot dei percorsi workflow sulle 21 teste di ramo e due tag visibili. Su proposta, ramo operativo,
candidate/outdoor47, candidate/outdoor-48, candidate/outdoor-49 e diagnostic/outdoor-49-activity
gli stessi 25 file iniziali, di cui 19 dichiarano convoy-beta-signing. Aware Lab2 e Candidate
richiamano input EU, Aware Sign il keystore LAB e trasporto, Delivery e wifi23/24/31–42 owner signing
il keystore beta e trasporto (39–41 anche token client), outdoor-beta-signing il keystore beta.
Anche experiment/frontend-design-studio contiene una variante di outdoor-beta-signing con quel gate.
Fuori da tale environment android-debug e telemetry-runtime-control hanno varianti con riferimento
al token client. Main e i due tag non dichiarano l'environment. Nessun valore letto.
Inventario statico di riferimenti, non attestazione dell'esistenza o visibilità dei secret.

Entrambe le branch operative e di proposta risultano non protette, rulesets restituiti vuoti.
Il pin e la verifica indipendente delimitano questo esperimento senza privilegi. Non impediscono
a un writer di proporre altro YAML. Nessuna autorità di firma deve dipendere dal solo chiamante
o da un controllo nel codice candidato. Prima dell'uso reale isolare il ref di controllo revisionato,
impedire scritture e bypass non ammessi, restringere l'environment a quel ref e ai soli percorsi
fidati, riesaminare i 19 entrypoint e fissare anche le action privilegiate. Nessuna modifica live.
Rollback della prova con commit inverso del solo chiamante [skip ci], poi del controllo se inutilizzato.
La pipeline beta non richiede ripristino. Prossimo gate separato, fixture EU.

## Blocco 2 · PASS fixture EU · gate Candidate reale conservato

Il [job Candidate](../../.github/workflows/convoy-beta-candidate.yml#L17-L96)
usa lo stesso environment della firma. Il codice della candidata entra nel job prima
degli input EU. La [guardia](../../tools/wifi40_release_build.sh#L40-L50) scarta valori
sintetici, ma il controllo indipendente è condizionato alla presenza del pin.
Riprodotto il solo frammento di pin sul blob `32c0109` con riferimento assente, exit 0.
Nessuna esecuzione del build o tentativo di far accettare una chiave sintetica alla pipeline.

```sh
sed -n '42,50p' tools/wifi40_release_build.sh | env -i PATH=/usr/bin:/bin bash -eu -s -- private-p9-eu-330212
python3 docs/delivery/check_inert_eu.py -v
```

Livello 5 per subprocess, SHA-256 e libseccomp.so.2 già installata su Linux,
6 per l'adattatore [di fixture](check_inert_eu.py). Namespace utente/rete indisponibile
(uid_map read-only), quindi processo Python isolato con environment vuoto, fd chiusi tranne pipe,
filtro seccomp default deny caricato prima degli input. Apertura socket IP, Unix e file
verificata con EPERM in ogni worker. Se manca il filtro la prova fallisce.
Il controller accetta solo pin indipendente fissato, profilo private-p9-eu-330212,
modalità p9-eu-330212 e input sintetico. Nessun programma della candidata eseguito.
Byte inerti restituiti in memoria e riletti con SHA-256
`fd7b6c064d013f9656458daef7712d7bcf01183d270ce1fa928706d7b811a090`.
4/4 casi PASS, inclusi pin assente/errato, profili cloud-off, cambio modalità,
campo inatteso, materiale di firma/trasporto simulato, sostituzione input, sorgente e risultato.

Questa prova non isola Flutter o Gradle reali. Con il contratto attuale la compilazione
richiede il valore client e produce un binario che lo incorpora. Manca una via autorizzata
per fornirlo in isolamento senza esporlo al codice della candidata. Resta quindi la review
Candidate per EU fino a isolamento e autorizzazione esplicita. Nessuna modifica a quel job,
alla classificazione dell'input o alla telemetria. Per annullare la fixture basta ritirarne il file.

## Blocco 3 · HOLD sul consumo esclusivo remoto

[Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7953537199) ·
[blocco 1](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7955903971) ·
[blocco 2](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7955975482).
Profilo rivalutato per la prova di esclusività, READY CONTROLLED, stessi pattern e note,
EXECUTION `c354023ea0aff2a8303edb38c97bafa4cd558103e5a6b3b337937e86013d2ff3`,
VALIDATION `540ddfabf0105b4c37feb9ee15438577dc58a0c6fb5c89102263f8364cfb27b7`.
Livello 5 per le API GitHub Contents, Git refs e rulesets. Livello 6 per correggere il modello
e distinguere il controllo di configurazione dalle prove di enforcement.

### Correzione riprodotta

Prima della modifica il modello accettava tutte e quattro le controprove. Con la ricevuta
ricalcolata accettava sia not-a-sha sia un digest ben formato inventato, accettava
not-a-commit nei due documenti e ignorava un rollback difforme nello staging.
[Fixture v2](check_single_approval.py) ora lega manifest canonico, run, tentativi, job, workflow,
attori distinti, tempi, profilo, operazione, baseline e destinazione. Impone documenti chiusi,
tipi, digest e commit, controlla i byte della fixture EU prima dell'ammissione e confronta
i record con riferimenti esterni ai documenti inviati. Le prove usano byte e identificativi
sintetici fissati dal test, senza implicare alcuna firma, cifratura o attestazione reale.
Primo ciclo 14/15, errore del test di mutazione che iterava anche sui byte come dizionari.
Separato il caso binario, 16/16 PASS, compresi nota, attore, digest, documenti coordinati,
revoca simulata per stato respinto, replay, scadenza, rerun e sostituzione di byte.

Le GET approvals dei tre run storici 50889581812, 50980136997, 51028478346 mostrano
ciascuna una review con utente 152981025, environment 28033367362 e nota vuota.
Il run inerte 51089574775 ne ha zero. Campi restituiti user, state, comment, environments.
L'account del connettore può comparire come Arduino89. Il consenso personale e l'attempt
non sono attestati dalla sola cronologia. Riletti prevent_self_review=false,
can_admins_bypass=true e deployment_branch_policy=null. Mantenere anche il commento
personale e i gate vigenti. Nessuna review live richiesta o inviata.

### Prove GitHub · due meccanismi, stesso limite

Slot di prova 101/org.example.fixture/702/sign, due intent sintetici. Nessun APK o marker.
Le risposte di creazione sono state accantonate fino alla rilettura indipendente, simulando
una risposta persa. Una prenotazione osservata non dimostra l'effetto e non abilita un retry.

| Prova | Risultato osservato |
|---|---|
| Due create concorrenti Contents sul medesimo file temporaneo della proposta | Una [creazione](https://github.com/Arduino89/convoy-mesh/commit/a0bc22b6e54b22e65f4d15b555f5ade07140bbe2), un HTTP 422 sha mancante. Riletto il vincitore run fixture 20. |
| Stesso writer e SHA corrente | [Sostituzione](https://github.com/Arduino89/convoy-mesh/commit/535c2ebfc4750b3d13e6fb43b736f46d648fec8a) e [cancellazione](https://github.com/Arduino89/convoy-mesh/commit/8c1968202cee808d20223b044ee0b2ec67c07775) entrambe consentite. [Delta finale vuoto](https://github.com/Arduino89/convoy-mesh/compare/d83043f184a763eb838bea812a87df4de9ce64dd...8c1968202cee808d20223b044ee0b2ec67c07775), stesso tree 9c74ee98213a08116c3417d14673af86cdbd1f50. |
| Due POST Git refs concorrenti, barriera a due, sui primi due commit sopra | Un successo, un HTTP 422 Reference already exists. Readback 535c2eb, replay 422. Branch protetto false, regole effettive vuote. |
| PATCH force=false verso il discendente 8c19682 | Accettato e confermato in lettura. Scrittore capace di aggiornare. |
| Cancellazione Git vincolata al solo 8c19682 della prova | Accettata. Prima lettura REST ancora obsoleta, poi ls-remote vuoto, GET ref 404 e matching-refs vuoto. Zero run sul ref temporaneo. |

Il solo ref di prova era `refs/heads/proposal/lean-inert-cas-101-702-8c19682`.
Il ramo dei sorgenti non è stato forzato o cancellato. Writer esistente, login Arduino89.
GitHub ha restituito zero ruleset anche con includes_parents=true. GET della protezione
classica tramite integrazione ha dato 403. Il limite è dimostrato dalle scritture riuscite,
indipendentemente da tale 403. [Creazione, update e cancellazione](https://docs.github.com/en/rest/git/refs)
condividono Contents write. Un controllo nel client, una concurrency group o una ripetizione
della gara non possono revocare il potere del writer di cambiare o liberare lo slot.

### Riproduzione e unica richiesta di setup

Su Linux con PyYAML e libseccomp.so.2, dalla radice di questa revisione eseguire

```sh
(cd docs/delivery && python3 -m unittest -v check_inert_control check_inert_eu check_single_approval check_inert_slot)
python3 docs/delivery/verify_inert_run.py
python3 docs/delivery/check_inert_slot.py --live
```

31/31 offline. Il verificatore pubblico del run è passato anche interrogando direttamente le API.
Il terzo comando usa solo GET tramite gh. Risultato attuale `effective: [] matching refs: 0`,
`HOLD: need separate creation and immutability policies`, exit 2. Il [preflight](check_inert_slot.py)
rifiuta anche bypass assente dal readback, policy allargate o inattive e slot già presente.

**Richiesta a Cama/amministratore, non eseguita.** Autorizzare e far applicare una volta i
[due ruleset di prova](inert-slot-rulesets.json.example) sul solo
`refs/heads/proposal/lean-inert-cas-101-702-v2` ancora assente.
Installare prima il blocco update/delete senza alcun bypass, poi la restrizione di creazione
con eccezione unicamente per l'ID esistente 152981025, senza nuovi privilegi. Verificare che
il piano e l'integrazione permettano l'eccezione User e la lettura delle liste di bypass.
Se nascoste, includere nel setup il readback amministrativo dei due soli ruleset, senza token.
Non sostituire con una deroga generale. [Regole native](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
e [schema REST](https://docs.github.com/en/rest/repos/rules#create-a-repository-ruleset).
Configurazione proposta, non collaudata lato provider. Non protegge da chi modifica le policy stesse.

Ripartire dal preflight del blocco 3. Dopo riscontro positivo dei due ruleset, provare sul solo
slot v2 gli stessi due POST da writer autorizzato, lettura prima delle risposte, replay e tentativi
di fast-forward e cancellazione. Pretendere un solo vincitore, rifiuto delle due mutazioni per
policy e identico SHA persistente. Se la risposta è incerta, riconciliare in lettura senza
ripetere l'effetto. Nessun PASS dalla sola configurazione. Il record riuscito resterà inerte
e bloccato. Per un eventuale rollback amministrativo rimuovere soltanto queste due policy
e il ref di prova dopo verifica del suo SHA. Nessuna estensione a ref operativi.
Blocchi 4–6 non avviati. Restano quattro decisioni GitHub storiche, più eventuali consensi
esterni. Riduzione per beta non dimostrata.

## Blocco 3 · Setup autorizzato

**22 dicembre 2026 · LEAN_SINGLE_APPROVAL_BLOCKED.** [Cama](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7956538259) ha autorizzato due regole sperimentali sulla sola branch `refs/heads/proposal/lean-inert-cas-101-702-v2`. Ripresa da [70cbd2c](https://github.com/Arduino89/convoy-mesh/commit/70cbd2c194718d610703542bda5f8efb5c93c81f). Il [checkpoint dei blocchi 1–2](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7956239919) resta valido nel suo perimetro inerte.

### Evidenza GitHub

| Verifica | Risultato |
| --- | --- |
| [Schema REST](https://docs.github.com/en/rest/repos/rules#create-a-repository-ruleset) e [modello fissato](https://github.com/Arduino89/convoy-mesh/blob/70cbd2c194718d610703542bda5f8efb5c93c81f/docs/delivery/inert-slot-rulesets.json.example) | Schema compatibile con `User`, `always`, `creation`, `update` senza fetch-and-merge e `deletion`. Confronto byte per byte del modello locale con GitHub. Include un solo ref letterale, nessun wildcard. Accettazione effettiva di User da parte del provider ancora da provare. |
| Prima della scrittura | Repo pubblico 1036940870, login Arduino89, User 152981025. Nessuna corrispondenza REST o Git sul ref. Nessun ruleset elencato o regola effettiva sullo slot. |
| Primo e unico tentativo di scrittura delle policy | 22 dicembre 2026, 15:26:24 UTC. `POST /repos/Arduino89/convoy-mesh/rulesets` con il solo oggetto di immutabilità, bypass vuoti. HTTP 403 `Resource not accessible by integration`, `X-Accepted-GitHub-Permissions: administration=write`, richiesta `E821:213F6A:3E98A0:B425A3:6B2A969F`. Il ruolo admin dell’utente non conferisce quella capacità all’integrazione. |
| Riconciliazione | Zero ruleset, zero ref corrispondenti e zero run sullo slot. Liste delle regole effettive prima e dopo identiche su main, ramo operativo, proposta e slot. Nessun POST di creazione del secondo ruleset. Il controllo `--live` restituisce `effective: [] matching refs: 0` e HOLD, exit 2. |
| Limite | Nessun nuovo permesso, cambio di identità o fallback su ruoli generici. Mancano ancora la gara v2, il rifiuto di update e delete per policy e lo SHA invariato. Nessuna deduzione dalla gara precedente. |

### Prove iterative

- Il modello precedente ammetteva una review esatta estratta da un altro run quando gli veniva passata la sola lista. [Decision](check_single_approval.py) ora esige due letture della sorgente vincolata al repository e al run. Verifica contesto normalizzato, workflow, ref, SHA, job protetto, tentativo, ambiente, attore, policy e nota. Provati run 30 anziché 20, identità incoerente, ambienti aggiuntivi, perdita o revoca della seconda evidenza e cambio policy.
- Il preflight accettava regole effettive provenienti dall’ID 99 con definizioni aventi ID 1 e 2. [SlotTest](check_inert_slot.py) ora esige la corrispondenza per ciascuna regola, origine, ambito e bypass espliciti. ID scambiati e bypass discordanti sono respinti. I byte dei due intent originali sono stati ricostruiti indipendentemente e confrontati con GitHub sui commit `a0bc22b` e `535c2eb`. Risposta persa, prova dell’altro concorrente o record alterato non consentono un nuovo effetto. La corrispondenza restituisce al massimo `RESERVED_ONLY`.
- Prove in memoria del setup con ordine obbligato, nessuna mutazione di default, arresto su bypass nascosti, ritardi di lettura, risposta persa, ripartenza da setup parziale e rigetto di ref occupato, attore o modello diversi. Corretto un errore di import nel test di riconciliazione emerso durante il riordino del codice. Suite finale **43/43** (8 controllo, 4 EU, 18 modello, 10 slot, 3 readback offline).
- Rilette le tre cronologie storiche e quella inerte. Le prime hanno nota vuota, l’ultima nessuna review. Le risposte non attestano il gesto personale o l’attempt. I dati della prova di consenso sono sintetici. Nessuna review live inviata o attribuita a Cama. Mantenere il commento personale e gli environment attuali. Restano quattro decisioni GitHub storiche, più eventuali consensi esterni.

Riproduzione locale e due verifiche GitHub in sola lettura, dalla radice della proposta

```sh
(cd docs/delivery && python3 -B -m unittest -v check_inert_control check_inert_eu check_single_approval check_inert_slot check_site_readback)
python3 -B docs/delivery/check_inert_slot.py --claims
python3 -B docs/delivery/check_inert_slot.py --live
```

### Singolo intervento amministrativo

Da una sessione di Arduino89 con GitHub CLI già abilitata a scrivere i ruleset, eseguire il solo file [setup_inert_slot.py](setup_inert_slot.py) revisionato con `python3 -I setup_inert_slot.py --apply`. Restituire la riga JSON `CONFIG_ONLY` o l’errore senza credenziali. Il file funziona da solo, scarica il modello dal commit autorizzato e confronta SHA-256 `0c3c0af26e7af25586e0118a7752855c259e3d54c071c3f4dfefa4e22136394a`. Non occorrono modifiche ai permessi dell’integrazione.

Il programma installa prima l’immutabilità senza bypass. Solo dopo lettura positiva crea il vincolo di creazione riservato a User 152981025. Non esegue PUT, PATCH, DELETE o operazioni sui ref. In caso di ritardi ripete solo GET. Dopo un errore riconciliare in lettura prima di qualsiasi altra scrittura. La [lettura dei bypass](https://docs.github.com/en/rest/repos/rules#get-a-repository-ruleset) può richiedere accesso di scrittura. La ricevuta amministrativa conserva il riscontro degli ID e dei bypass.

Riprendere nello stesso blocco confrontando ricevuta, policy correnti e regole effettive. Solo a ref ancora assente e condizioni confermate provare la gara, rilettura prima delle risposte, replay e mutazioni con SHA invariato come sopra. Se occupato, sola riconciliazione. Nessuna attivazione, nessun blocco successivo prima del PASS.

Enterprise main `8e58162`, profilo rivalutato READY/CONTROLLED, routing EVIDENCE_AVAILABLE. Livello 5 per le protezioni native e 6 per il controllo locale e il comando mirato. EXECUTION `f7aa5c67c613d60c480bb7c66bcb40feb7275c718ae96e90ffa4f7e558547da6` (EP-005, 006, 007, 009, 010), VALIDATION `97e9ac1356c7786cdd5e7de4e6d71634ea99e650ea5807fc05bda50504cf4ec8` (EP-001, 002, 003, 004, 009). Sei note operative nella ricevuta di contesto locale.

### Ripresa dopo il primo ruleset

Il comando del titolare ha creato [30231667](https://github.com/Arduino89/convoy-mesh/rules/30231667). Riprodotto `different rule` anche in sola lettura. La definizione e le regole effettive omettono entrambe i parametri di update. Repository 1036940870 con fork=false, nessun parent o source, regole update e deletion attive sul solo slot, bypass_actors vuoto e current_user_can_bypass=never. Il controllo accetta questa coppia esatta soltanto su questo repository non fork e ID di policy. Rifiuta eccezioni, discrepanze tra le letture o provenienza diversa.

44/44 offline. Preflight reale con scrittura intercettata prima della rete, unica richiesta prevista per la creazione. Tentativo reale Cloud sulla seconda regola respinto con HTTP 403. Riletti il solo 30231667 e zero ref. Riprendere con il nuovo [file standalone](setup_inert_slot.py) nella sessione amministrativa esistente, stesso comando. Nessuna modifica al modello. Attendere CONFIG_ONLY e verificare separatamente gara e mutazioni negate.

## Esito della prova inerte

**22 dicembre 2026 · LEAN_SINGLE_APPROVAL_READY_FOR_REVIEW per il prototipo. Attivazione HOLD.** [Mandato iterativo](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7953537199) e [perimetro autorizzato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7956538259). Questo esito aggiorna i checkpoint parziali precedenti del ramo di proposta. Il codice operativo resta invariato.

### Blocco 3 · Esclusività su GitHub

[Ricevuta](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7957763166). Ricevuta amministrativa CONFIG_ONLY del titolare del 22 dicembre alle 15:55:31 UTC, confermata separatamente alle 15:57:26 UTC. Stesso SHA-256 del modello fissato a `70cbd2c`. Solo `refs/heads/proposal/lean-inert-cas-101-702-v2`. [30231667](https://github.com/Arduino89/convoy-mesh/rules/30231667) vieta update e deletion, nessun bypass. [30231927](https://github.com/Arduino89/convoy-mesh/rules/30231927) limita creation, unica eccezione User 152981025. Entrambi active. Nessun altro attore impersonato.

| Operazione sul ref inizialmente assente | Riscontro |
| --- | --- |
| Due richieste REST di creazione lanciate da due thread con barriera | [a0bc22b](https://github.com/Arduino89/convoy-mesh/commit/a0bc22b6e54b22e65f4d15b555f5ade07140bbe2) HTTP 201, request ID `C384:3B74BB:B4C37E:20A9B78:6B2A9DE6`. [535c2eb](https://github.com/Arduino89/convoy-mesh/commit/535c2ebfc4750b3d13e6fb43b736f46d648fec8a) HTTP 422 Reference already exists, `C384:3B74BB:B4C397:20A9BE6:6B2A9DF0`. |
| Riconciliazione prima di leggere le risposte e replay del vincitore | Un solo ref, run sintetico 20, attempt 1. Replay 422, `8B86:15C255:65C57A:1260E04:6B2A9DF0`. Una prenotazione non autorizza una firma. |
| Fast-forward al discendente `8c19682` e cancellazione, ciascuno con lease sullo SHA esatto | GitHub GH013 «Cannot update this protected ref» e GH013 «Cannot delete this branch». REST dopo ciascuna prova e Git finale concordi su `a0bc22b6e54b22e65f4d15b555f5ade07140bbe2`. Zero run sul ref. |

Conservare il record. Non ripetere la gara remota. `check_inert_slot.py --live` è un preflight per uno slot vuoto, quindi ora deve fermarsi. Per verificare l’esito usare le letture seguenti e confrontare lo SHA con il vincitore. La gara riguarda un solo slot sperimentale, con un solo attore autorizzato. Non offre protezione contro la modifica amministrativa dei ruleset o contro uno scrittore che prenoti per primo un intento non autorizzato.

### Blocchi 4 e 5 · Firma e recupero

[Prima prova](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7957795065) e [verifica estesa](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7957903512). Il [programma offline](check_inert_handoff.py) usa byte della fixture EU isolata, review sintetica, firma Ed25519 effimera e cifratura AES-GCM temporanea. Verifica prima e dopo il passaggio i byte firmati, l’intento e la baseline. L’upgrade è un controllo di fixture con grafo sintetico. Il predicato jq originale `checkpoint_steps` è eseguito direttamente sul grafo, verificato anche sui metadati storici 50980136997/1. Il percorso storico consente upgrade-only. Per il percorso combinato si esigono entrambe le prove signed e validated, anche al consumo.

- Dopo una validazione fallita il recupero in un processo nuovo riceve solo il pin pubblico e la chiave temporanea di custodia. Stesso SHA firmato, zero firme nel processo di recupero. Dieci ripetizioni con due processi concorrenti hanno ciascuna un solo consumo e un rifiuto. Scadenza, revoca, ciphertext alterato, firma non verificabile, baseline o prenotazione sostituita e grafo ambiguo bloccano la progressione.
- La custodia temporanea si esaurisce con il test. Il ref GitHub, la fixture di consenso e il processo locale sono prove distinte. Manca una transazione distribuita che li colleghi in produzione. Nessuna prova di Android reale, persistenza dopo perdita delle chiavi o approvazione personale.
- Il lettore privato esistente ricostruisce 702 e rollback 701 in memoria. Sono respinti accesso anonimo sui singoli percorsi e parti alterate. Lo stato finale è `INERT_CUSTODY_ONLY`. Zero chiamate Sites, zero credenziali reali o pubblicazioni. Il contratto nativo `deploy_site_version` usa l’audience corrente senza vincolo atomico sulla revisione. Né delega OAuth né singolo consenso separato garantiti. Nessun token deve attraversare i contesti. Il percorso minimo mantiene custodia e promozione privata separata nel contesto autorizzato, solo se audience e concorrenza sono sotto controllo. Altrimenti HOLD.

### Blocco 6 · Riproduzione e conteggio

Linux, Python 3.12, Git, jq, PyYAML, cryptography con supporto Ed25519 e libseccomp. Dalla radice del ramo di proposta, test offline e letture remote senza effetti

```sh
(cd docs/delivery && python3 -B -m unittest -v check_inert_control check_inert_eu check_single_approval check_inert_slot check_site_readback check_inert_handoff)
python3 -B docs/delivery/check_inert_slot.py --claims
git ls-remote origin refs/heads/proposal/lean-inert-cas-101-702-v2
gh api repos/Arduino89/convoy-mesh/rules/branches/proposal%2Flean-inert-cas-101-702-v2
gh api repos/Arduino89/convoy-mesh/rulesets/30231667
gh api repos/Arduino89/convoy-mesh/rulesets/30231927
```

55/55, rispettivamente 8 + 4 + 18 + 11 + 3 + 11. Setup una tantum osservato, un GO specifico e **due esecuzioni amministrative** dopo autenticazione, la seconda necessaria per il confronto corretto della risposta GitHub. Nessun consenso beta utilizzato. La fixture verifica una sola decisione sintetica più volte, senza interventi personali. **Per la beta restano i quattro gate GitHub osservati sulla +49**, oltre a eventuali consensi esterni. Nessun risparmio reale misurato su una nuova versione. Il passaggio a una decisione personale richiede ancora controllo privilegiato e profilo EU autorizzati, equivalenza della review, consumo per versione in produzione, conferma Android e percorso privato verificabile. Nessuno di questi permessi è implicato nel setup.

Prossimo passo di review Jarvis su questo delta, poi autorizzazione Cama specifica prima di qualsiasi attivazione. Lasciando isolato il ramo si conserva la pipeline esistente. Rimozione del record e dei ruleset solo con mandato amministrativo distinto. Enterprise main `8e58162`, riuso livello 5 e delta locale livello 6. Profilo READY/CONTROLLED, routing EVIDENCE_AVAILABLE. EXECUTION `3eeba9129cada2005ba0b3f86b400952904b20111ebf048be94647d9de0e3972`, VALIDATION `6a02e49ac779337571cb64422dca40ee81bd4baee6165ca591c3f1faa13bd964`, medesimi pattern e note della ripresa al blocco 3.
