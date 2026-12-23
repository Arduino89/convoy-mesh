# Prova inerte 704 · Pacchetto di setup

**In attesa di GO esplicito di Cama.** [Esito 703](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7996483176) e [mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7958336134). Il [secondo tentativo 703](https://github.com/Arduino89/convoy-mesh/actions/runs/51356700273/attempts/2) risulta skipped, review 158668645853, claim 158668646320 e recover 158668647760 saltati. L'endpoint di review corrente restituisce una lista vuota dopo il rerun. Resta la rilettura del primo tentativo registrata a `7d7ef16`. Nessun altro rerun, riuso, modifica o rimozione delle configurazioni 702 e 703.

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
