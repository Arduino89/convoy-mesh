# Prova inerte 704 · Pacchetto di setup

## Esito verificato del 23 dicembre 2026

**PASS del collaudo inerte · LEAN_SINGLE_APPROVAL_PILOT_READY_FOR_REVIEW · attivazione beta sospesa.** [Run 51359042164](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/attempts/1) concluso con successo alle 14:44:47 UTC. Un solo run sul ramo, tentativo 1, cinque job riusciti. [Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7958336134) · [pacchetto approvato](https://github.com/Arduino89/convoy-mesh/blob/d0c5a1ac5e44acd47e50220ba074c6594dce7275/docs/delivery/lean-pilot-704.md) · [richiesta di review](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7996765206).

**Interventi osservati per la 704** · Un GO esplicito di setup, una procedura PowerShell amministrativa sul PC e un salvataggio manuale per disabilitare il bypass. Per l'esecuzione, una sola review nativa registrata su GitHub con il digest esatto nel commento. Zero altre decisioni di esecuzione per prenotazione, firma sintetica, custodia e recupero. Il push e la prenotazione sono stati eseguiti da Codex tramite la sessione Cloud già autorizzata. La cronologia attribuisce la review all'account Arduino89. Non distingue la persona da un altro utilizzatore dello stesso account. La prova 703 precedente resta contabilizzata separatamente con setup e review senza digest valido.

### Catena osservata

- Configurazione riletta prima del push. Ambiente `31893440851`, solo revisore Arduino89, ramo esatto e bypass amministrativo disabilitato. Ruleset `30330473` per update/deletion senza bypass. Ruleset `30330485` limitato alla creazione, eccezione solo per User `152981025`. Il messaggio Git relativo alla deroga alla creazione corrisponde a questa regola. Nessun aggiornamento o cancellazione.
- Workflow `465559956`, evento push, sorgente [81c9ba1](https://github.com/Arduino89/convoy-mesh/commit/81c9ba13894ec0ceb146e146afbdfa98944a71f0) sull'unico ramo ammesso. [Preview 158674145273](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/job/158674145273) e [review 158674325843](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/job/158674325843) riuscite. La rilettura indipendente della decisione e il ricalcolo dell'intento concordano su `50df7110c6f3efa39f2773d53e467f971c1bd18648612849307afa76e6af3ce2`.
- [Left 158675301836](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/job/158675301836) sul runner 1000006702 e [right 158675301963](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/job/158675301963) sul 1000006703. Offerte pubbliche 17673856412 e 17673277456 con chiavi diverse, entrambe riscaricate e verificate contro ZIP, nome, job e intento. Le due richieste concorrenti sullo stesso ref hanno dato una creazione e un `Reference already exists`. [Prenotazione b69a36c](https://github.com/Arduino89/convoy-mesh/commit/b69a36ce610ec07b105c25cb6fcfaf0cef1760bb) riletta con albero identico e genitore fissato, record uguale soltanto a left.
- Entrambi hanno eseguito il controllo di consumo. Solo left ha prodotto `INERT_VERIFIED` e caricato la ricevuta. Su right il salvataggio è skipped. [Recover 158675993680](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/job/158675993680) ha scaricato e verificato l'archivio sul runner 1000006704. Un solo artefatto di custodia fra i tre totali. Le prove documentano una firma valida osservata nel codice e nei log del run.
- [ZIP 17673058033](https://github.com/Arduino89/convoy-mesh/actions/runs/51359042164/artifacts/17673058033), 546 byte, scadenza GitHub 30 dicembre 2026 14:44:28 UTC. SHA-256 `504f151d860856f0610836275fffc66831b85746b8b094b1d4be02ba391c075d`. Un solo file `receipt.json` di 615 byte, SHA-256 `50ace1ea082b379bf8877aaef8a7146a9b1af6c060e7f8b182997bcc608e7044`. Payload sintetico SHA-256 `8b95b3561cc92d6c5bbbdd7aec2fbbbe7486538385280cbc9ce6d5341ac457c4`.

### Rilettura esterna e limiti

Il comando `pilot_relay.py read` ha verificato la prenotazione, poi Cloud ha ricevuto Forbidden sul redirect del download ZIP. Il connettore nativo GitHub ha recuperato gli stessi byte per ID. È stato sostituito esclusivamente il passaggio di download. Il verificatore originale ha confermato stato GitHub, identità, SHA del file e firma Ed25519. Controprova sui byte effettivi in memoria, senza nuove firme. La firma è valida con la chiave left sui dati originali. Dati modificati o chiave right sono stati respinti. Nessun secondo effetto.

Per riprodurre questo controllo in sola lettura prima della scadenza, usare i file di `65e4d81` da `docs/delivery`, in un checkout Git con accesso in lettura e l'archivio originale scaricato tramite GitHub. Passare il percorso locale dello ZIP al posto di `/percorso/inert-custody-704.zip`.

```sh
python3 -B - /percorso/inert-custody-704.zip <<'PY'
from pathlib import Path
import sys
import pilot_relay as relay
head, tree = relay.build()
if head != "81c9ba13894ec0ceb146e146afbdfa98944a71f0":
    raise ValueError("unexpected source")
manifest, intent = relay.decision(51359042164, head, approved=True, live=False)
if intent != "50df7110c6f3efa39f2773d53e467f971c1bd18648612849307afa76e6af3ce2":
    raise ValueError("unexpected intent")
def local_zip(i):
    if i != 17673058033:
        raise ValueError("unexpected artifact")
    return Path(sys.argv[1]).read_bytes()
print(intent, *relay.recover(manifest, fetch=local_zip))
PY
```

**Per la review Jarvis** · Lasciare intatti run, ref, ambiente e regole. Nessuna prova sulla resistenza a un amministratore che cambi la policy o occupi prematuramente lo slot. L'affidabilità del download diretto da Cloud resta aperta. Un futuro candidato separatamente autorizzato dovrebbe vincolare il digest ai byte della candidata EU già verificata, al rollback e alla destinazione, isolare il firmatario, verificare upgrade Android e custodia prima della consegna. Per ora restano il commento personale PR, i quattro passaggi GitHub osservati per +49 e il percorso privato Sites con controllo di audience, versione e rilettura. Nessuna riduzione misurata per la beta. Invariati PR operativa `158e7c2`, +49/+48, PostHog, Sites e configurazioni 702/703. Nessun APK o firma permanente. Richieste review Jarvis e autorizzazione Cama prima di ogni attivazione produttiva.

## Pacchetto precedente al GO

**Stato iniziale, superato dal GO di Cama e dalla prova sopra.** [Esito 703](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7996483176) e [mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7958336134). Il [secondo tentativo 703](https://github.com/Arduino89/convoy-mesh/actions/runs/51356700273/attempts/2) risulta skipped, review 158668645853, claim 158668646320 e recover 158668647760 saltati. L'endpoint di review corrente restituisce una lista vuota dopo il rerun. Resta la rilettura del primo tentativo registrata a `7d7ef16`. Nessun altro rerun, riuso, modifica o rimozione delle configurazioni 702 e 703.

## Unica decisione di setup

`GO SETUP INERTE 704` copre le sole risorse qui elencate e l'avvio di un unico run sintetico dopo CONFIG_ONLY. Nessuna review delegata. Codice [65e4d81](https://github.com/Arduino89/convoy-mesh/commit/65e4d810b03f2171463c8e216e3bc806f6c0abfe) ancora in docs. Repo pubblico Arduino89/convoy-mesh 1036940870, non fork. Solo runner GitHub standard ubuntu-24.04, nessuna spesa.

- Due ref nuovi esatti `refs/heads/proposal/lean-pilot-704` e `refs/heads/proposal/lean-reservation-704`. Prima del setup entrambi liberi, nessuna regola effettiva, ambiente assente. Escludere amministratori concorrenti. Nessuna creazione di ref durante il setup.
- Solo sui due ref, creare prima `Inert 704 immutable` attivo per update e deletion, nessun bypass o eccezione. Poi `Inert 704 owner create` attivo per creation, unica eccezione User 152981025 Arduino89 in modalità always. Verificare regole effettive e ID su entrambi.
- Nuovo ambiente vuoto `lean-inert-review-704`, revisore unico Arduino89, prevent_self_review=false perché il push usa la stessa identità. Unica policy custom branch `proposal/lean-pilot-704`, nessun tag. Bypass amministrativo disabilitato. Nessun secret, cambio di privilegi o accesso alla beta.
- Dopo verifica indipendente, unica creazione della sorgente al commit radice riproducibile `81c9ba13894ec0ceb146e146afbdfa98944a71f0`, albero `8229256231c64a71bb9aae4955b3298302cdc744`, solo workflow e script inerte. Un solo push da Arduino89, solo attempt 1. Actions fissate per SHA, lettura contents, actions e deployments. Nessuna credenziale scrivibile nei runner.

## Amministrazione solo dopo il GO

Sessione amministrativa Arduino89 esistente. L'integrazione Cloud ha ricevuto HTTP 403 sul setup precedente. Quattro scritture al massimo tramite [script](setup_inert_704.py), due POST rulesets, PUT del solo nuovo ambiente e POST della policy. PowerShell, una riga.

```powershell
$f = Join-Path $env:TEMP ("convoy704-" + [guid]::NewGuid().ToString() + ".py"); Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/Arduino89/convoy-mesh/65e4d810b03f2171463c8e216e3bc806f6c0abfe/docs/delivery/setup_inert_704.py" -OutFile $f -ErrorAction Stop; if ((Get-FileHash $f -Algorithm SHA256).Hash -eq '082f6f89c096b36f105707ce34473edd1cdf18103013fb33f289a5dd125ea8b1') { py -3.12 -I $f --apply } else { throw 'Hash inatteso' }
```

Solo se indicato, in Settings → Environments → lean-inert-review-704 deselezionare **Allow administrators to bypass configured protection rules** e salvare. Verificare con `py -3.12 -I $f` in sola lettura. Su risposta incerta o conflitto interrompere e rileggere, senza invii alla cieca. Codex verifica in modo indipendente lo stesso CONFIG_ONLY, ref ancora liberi, identità, SHA e integrità del collegamento Cloud.

## Review e verifica dell'effetto

1. Codex avvia il controllo Cloud sul run identificato, verifica la richiesta in attesa, confronta il digest e comunica il link. Scadenza 24 ore dalla creazione. Alla perdita della connessione durante l'attesa, ripetere solo le letture con pause di 5, 15, 30 e 60 secondi. Nessun automatismo di ripetizione dei POST.
2. Cama verifica il riepilogo preview. In Review deployments seleziona solo lean-inert-review-704 e incolla nel campo commento il digest di **quel run**, senza spazi o testo extra. Controllare i 64 caratteri visibili prima di premere Approve and deploy. Se il campo manca o resta vuoto chiudere senza approvare. La sola cronologia dell'account non attesta personalmente Cama.
3. Solo dopo verifica di tutti i vincoli, il processo Cloud crea due commit figli della sorgente con albero identico e offerte distinte, due richieste concorrenti sul solo ref di prenotazione. Due runner distinti, firma sintetica solo con la chiave effimera del vincitore verificato. Custodia pubblica `inert-custody-704` per 7 giorni. Rileggere ref, job e step, ZIP, digest, firma e ricevuta con `python3 -B pilot_relay.py read --run ID`. Nessuna nuova firma in stato incerto.
4. Arresto prima del push o prima della review in caso di anomalie. Dopo prenotazione, sola riconciliazione. Rimozione esclusivamente con ulteriore autorizzazione, dopo verifica degli ID e assenza di job attivi, conservando prove pubbliche. Solo in quel caso rimuovere ambiente 704, disattivare la sua immutabilità per cancellare i due ref esatti, poi rimuovere i soli due ruleset 704. La cronologia pubblica può persistere.

## Evidenza locale

Riprodotti separatamente l'arresto alla prima interruzione di lettura e l'errore generico con commento vuoto. Ora il riepilogo mostra un blocco copiabile e il controllo distingue nota vuota da digest errato. 11/11 test 704 con `python3 -B -m unittest -v check_final_pilot`, compresa perdita transitoria e persistente della lettura, nessun POST durante l'attesa. Actionlint 1.7.12 PASS. Albero locale ricostruito e confrontato byte per byte. Nessuna prova reale 704 fin qui. Nessuna modifica ad app, profilo EU, upgrade Android, firma permanente, Sites, audience, PostHog o +49/+48. I gate della beta restano invariati. Enterprise main `323bdd89ee7caf081224ff45d40505fbc4498fec`, invariati governance e strumenti rispetto al contesto del pilota precedente.
