# Outdoor +50 · gate funzionale del 24 dicembre

[Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8025681372) · [scheda](../../../docs/outdoor-50/collaudo.md). Il riferimento è il sorgente distribuito 70b32ae. La suite precedente rimane obbligatoria. La promozione resta sospesa.

## Contratto fissato prima della prova

Impiegare tre controller con tre contesti nativi, sessioni, chiavi, journal e orologi monotoni separati sullo stesso host. Ingresso tramite codice, confronto SAS e consenso diretto sui due capi. Mai restituire un'ammissione o un fix da un mock. Per ogni coppia ordinata il ricevente deve avere il peer autenticato, un campione diretto attribuito esattamente all'autore, nome atteso, latitudine e longitudine corrispondenti allo stimolo corrente. A ogni nuova fase cambiare in modo distinto il campione di ciascun autore, controllare entrambe le variazioni sulla mappa. Il solo storico, un socket, un frame o un nome non soddisfano il gate.

- P9 conserva pulse 5 s, risposta entro 5 s, diretto fino a 30 s, fresco fino a 15 secondi interi. Per una variazione concediamo 12 s sul banco, due pulse più 2 s di margine locale, senza estendere l'età ammissibile. Verificare anche senza consenso allo storico precedente. Controlli negativi obbligatori sulla singola direzione e sull'età.
- Per un SAS o riaggancio locale usare 12 s per fase come per il link interno. Per una perdita rilevata o cambio di ruolo concedere 45 s (30 s di perdita più una negoziazione e margine). Il tempo decorre dall'azione, nessun intervento intermedio nascosto. Nessun requisito di prestazione RF deriva da questi tempi.
- Invito 60 s al massimo per accettare, più 2 s solo per osservare chiusura e cleanup. Se esiste uno slot, il nuovo invito non deve staccare la coppia verificata, nemmeno dopo Stop del terzo. Confrontare anche invito dal client. Se i due slot sono occupati, proteggere il contatto. Stop, rifiuto e revoca non devono creare nuove autorizzazioni.
- Almeno tre ordini di ingresso, misurare tutte le esecuzioni. Una direzione mancante, invito distruttivo, recupero fallito o un controllo negativo che passa impongono STOP. Separare prova locale, smoke Android ed esito fisico. RF_UNVERIFIED finché mancano tre radio fisiche.

## Riuso e perimetro

Enterprise main 323bdd8, profilo convoy_ledger_p9_field_readiness riutilizzato per PILOT Android multi-device, EXECUTION e VALIDATION READY/CONTROLLED. Principio 11 livello 2. Gli assert di singoli strati non eliminano il bisogno. Si riusa il banco radio della +50 (archivio originale SHA-256 8df6572c5566e9674db26cf4708d40d690ec2a18201ca334cc81ac445c4c6b9e), la mappa Flutter e la scheda fisica. Un solo ampliamento del banco collega l'oracolo a sei direzioni allo stato persistente e alla UI. Nessun servizio, permesso, dipendenza o workflow aggiunto. Codex produce le prove, Jarvis le riesamina, Cama riserva i gate successivi.
