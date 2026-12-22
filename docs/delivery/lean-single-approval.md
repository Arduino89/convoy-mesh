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
