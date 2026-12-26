# B5 · decisione separata sugli inviti già aperti

[Patch per sola valutazione](proposta.patch) · [esecuzioni](invocations.txt) · [tempi](transitions.csv) · [ritorno al rapporto](../b5.md)

**Fuori dal codice attivo.** La variante richiede un giudizio sul contratto temporale e sul controllo P9. Nessuna autorizzazione al rilascio è implicita nella prova.

## Conflitto

C termina l'Uscita. Nessuno revoca il vecchio titolo. Dopo circa 290 s un nuovo invito viene aperto sullo slot libero. La lettura del SAS attraversa i cinque minuti previsti per la ricerca dell'assente. L'elenco non è ancora cresciuto. Il timer può staccare la coppia **prima** che sia lecito ammettere C. Il delta di B5 deve continuare a rispettare la ricerca programmata, la comparazione del codice e la scadenza dell'invito. Le due prove `b5Edge:201:11` e `b5EdgeOwner:120:11` distinguono richiesta dal compagno e apertura diretta del ponte. In entrambe la +51, il primo delta e `76ecaf5` riproducono il distacco. Con quest'ultimo avviene a 12.243 e 11.934 ms dalla comparsa del SAS. Il vecchio titolo è ancora valido anche se il terzo ha fatto Stop. Il caso è distinto da quello con revoca effettuata prima di cinque minuti, in cui la coppia ha solo due iscritti.

## Cambiamento proposto

Alla prima rotazione volontaria dovuta, consentire a un invito già in corso di finire. Il conto della ricerca non si azzera. Alla chiusura senza ammissione si torna a cercare al primo tick utile. Il rinvio ha un limite unico di 60 s dalla prima decisione, anche con segnalazioni ripetute. Le scadenze di silenzio e verifica hanno precedenza. La finestra pubblica dell'invito rimane quella originaria. Una vera crescita dell'elenco fa partire il periodo ordinario della correzione B5.

Un membro che ha chiesto l'invito conosce già il tentativo. Quando apre direttamente il ponte, l'altro membro non può saperlo. Il prototipo usa il controllo cifrato di invito esistente con valore riservato `-3` per segnalare l'apertura. È ammesso solo dal ponte già autenticato con facoltà di invito, su un singolo canale. Nessun codice, nome, titolo o consenso passa in questo avviso. Il client non può usarlo per diventare richiedente. Il ponte segnala la chiusura o l'avviso decade. Nessuna variazione al percorso di revoca o all'archivio.

| Percorso del prototipo isolato | Risultato osservato |
|---|---|
| Prima variante, richiesta dal compagno, `pendingA` | Nessuna rotazione, ma chiusura dello slot dopo il SAS e superamento del limite dei primi sei dati. Riprodotto poi sulla +51 con una coppia giovane. |
| Prima variante, ponte diretto, `pendingB` | Sei versi in 7.176 ms, 8 cambi. |
| Variante su `12ffc42`, `proposalClient` | Sei versi in 6.225 ms, 8 cambi in 39.069 ms, zero rotazioni. |
| Variante su `12ffc42`, `proposalOwner` | Sei versi in 6.243 ms, 8 cambi in 39.112 ms, zero rotazioni. |
| Stessa variante su `76ecaf5`, `proposalLastClient` | Sei versi in 6.155 ms, 8 cambi in 38.903 ms, zero rotazioni. |
| Stessa variante su `76ecaf5`, `proposalLastOwner` | Sei versi in 6.137 ms, 8 cambi in 38.505 ms, zero rotazioni. |
| Controlli locali | 69 test di controller su `7b72ab5` e 70 su `cf508a1` con chiusura, avvisi ripetuti e silenzio a 30 s. 46 test JVM inclusa la distinzione tra avviso e richiesta. |

**Rischi.** Un avviso può arrivare quando il client ha già iniziato la ricerca. Un client precedente può ignorarlo. Un ponte non aggiornato può non inviarlo. Il nuovo ordine può rimandare la ricerca di un assente reale. Con quattro titoli e tre radio restano le rotazioni successive previste per più iscritti. Non si può dedurre dall'alias che due identità siano la stessa persona, né revocare automaticamente il titolo precedente. Verificare su hardware anche coppie miste, invito rifiutato, sovrapposizione di richieste e fine annuncio incerta prima di valutare l'integrazione.

## Riproduzione separata

Da un checkout che contiene il rapporto, usare una directory di prova nuova. Il commit locale serve al vincolo di checkout pulito del banco. Non inviarlo a un remoto. Il valore riproducibile, indipendente dall'autore e dalla data del commit locale, è l'albero Git.

```bash
PATCH="$PWD/docs/outdoor-50/b5/proposta.patch"
git worktree add --detach ../b5-prototype 76ecaf5
git worktree add --detach ../b5-original-bank cac0dd7
git -C ../b5-prototype apply --index "$PATCH"
test "$(git -C ../b5-prototype write-tree)" = 28198712a43ab50f3dd7606cf15d06255f5234cf
git -C ../b5-prototype -c user.name=Codex -c user.email=noreply@github.com commit -m 'B5 proposed timer policy · separate local replay only [skip ci]'
F=../b5-original-bank/experiments/wifi_direct_offline_lab/field50
export FIELD_SQL=1 B5_RX_MS=60 B5_LEAD_MS=820
BANK_NET=146 bash "$F/gate.sh" ../b5-prototype/ConvoyMeshApp "$OLD" "$KIT" b5Edge:201:11
BANK_NET=147 bash "$F/gate.sh" ../b5-prototype/ConvoyMeshApp "$OLD" "$KIT" b5EdgeOwner:120:11
```

`OLD` indica la directory ConvoyMeshApp della +49 e `KIT` gli strumenti del banco. Il prototipo locale `cf508a1` corrisponde all'albero indicato. Per `7b72ab5` la base è `12ffc42` e l'albero atteso è `60753972d7c6d49162df6625c48c1936a20c3526`. Per la prima variante `ab1fa9d` utilizzare la base `9fc00cc` e le esclusioni `--exclude='ConvoyMeshApp/test/*' --exclude='ConvoyMeshApp/android/app/src/test/*'` durante l’applicazione. Albero atteso `c608cd7e1b3fc26f9e270ea85d4b019ea0efbc51`. Verificata la ricostruzione di tutti e tre gli alberi con la stessa patch.
