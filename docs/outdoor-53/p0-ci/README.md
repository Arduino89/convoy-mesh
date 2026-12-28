# Outdoor +53 · verifica eseguibile P0 del 28 dicembre 2026

**CI_REPLAY_PASS · RF_UNVERIFIED · B6 OPEN · Candidate +54 in attesa di decisione.**

[Review Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8161484370) · [run 52371094850](https://github.com/Arduino89/convoy-mesh/actions/runs/52371094850) · [job 161987222839](https://github.com/Arduino89/convoy-mesh/actions/runs/52371094850/job/161987222839) · [estratti del runner](replay.txt) · [ricevuta con SHA, tempi e fasi](outcome.json)

GitHub Actions ha eseguito il [replay originale](../p0/replay.sh) su Ubuntu 24.04 in un runner distinto dal banco del produttore. Primo tentativo, un solo job, `success`, dalle 19:41:57 alle 19:49:01 UTC. Il replay ha restituito `0`. Il controllo eseguibile richiesto dalla [revisione statica indipendente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8161484370) è completato. La responsabilità della review umana rimane separata da questa esecuzione automatica.

## Provenienza e perimetro

| Ruolo | Oggetto verificato |
|---|---|
| PR prima del controllo | [`71481f587ba847f338f7c52fb79423f59c54d3ed`](https://github.com/Arduino89/convoy-mesh/commit/71481f587ba847f338f7c52fb79423f59c54d3ed) con app +46 |
| Solo orchestrazione CI | [`3a190d84c1fca921559953bf510805c2807b3567`](https://github.com/Arduino89/convoy-mesh/blob/3a190d84c1fca921559953bf510805c2807b3567/.github/workflows/outdoor53-p0-replay.yml) |
| Sorgente effettiva | [`fb091f1dfff0c23c3a8d374b8b1130d51eca7cf5`](https://github.com/Arduino89/convoy-mesh/commit/fb091f1dfff0c23c3a8d374b8b1130d51eca7cf5) · `0.7.7-outdoor+53` |
| Albero Git dopo [tests.patch](../p0/tests.patch) | `eb403a5d87fd30b4edc2aa90f9d8908faf30442b` |
| Albero Git dopo [fix.patch](../p0/fix.patch) | `3baa9a371a3c1af53ded4206ce456c93329441f7` |
| Equivalente revisionato | [`3c72a3405588a3ce249d135f7591c708b7ea7eff`](https://github.com/Arduino89/convoy-mesh/commit/3c72a3405588a3ce249d135f7591c708b7ea7eff) · unico genitore `fb091f1` |
| Sottoalbero app corretto | `38936d93435c36bfa6cae04f7061308acc867373` |

Il runner ha controllato il genitore tramite `git cat-file` e verificato gli hash di entrambe le patch e dello script contro [bench.txt](../p0/bench.txt). Ha ricostruito il tree su indice separato, verificato `git diff --cached --exit-code` contro il confronto e ricontrollato `git write-tree` nel replay. Il checkout operativo è servito solo per il materiale di prova. Il codice in esecuzione proviene dal worktree temporaneo di `fb091f1`.

Riuso del banco field50 e delle prove vigenti secondo il principio 11. Il workflow temporaneo era vincolato al ramo, al proprio percorso, all'HEAD precedente e al primo tentativo. Permessi del job vuoti, repository pubblico, nessun ambiente protetto o segreto. Ritiro del workflow nello stesso deposito di questa ricevuta. Nessun aggiornamento dei workflow di rilascio, del codice applicativo o delle patch. Nessuna APK, firma, pubblicazione o modifica di PostHog. Zero artefatti Actions. Restano intatte la +53 privata e la +52 di riferimento.

## Risultati del nuovo runner

Comando eseguito una volta dalla radice della PR dopo aver predisposto i tool e la cache del lockfile della +53

```bash
bash docs/outdoor-53/p0/replay.sh
```

Il [workflow eseguito](https://github.com/Arduino89/convoy-mesh/blob/3a190d84c1fca921559953bf510805c2807b3567/.github/workflows/outdoor53-p0-replay.yml) conserva i comandi completi. Flutter 3.47.4, Dart 3.13.3, JDK 17, Android SDK 36, Kotlin 2.2.20 e JUnit 4.13.2. La [scheda originale](../p0/README.md) descrive i prerequisiti e il metodo. Il replay ha richiesto le firme di errore prima di passare al delta.

| Verifica | Base +53 con soli test aggiunti | Stessi controlli con il delta |
|---|---|---|
| Controller | `unit-red exit=1`. Due controlli positivi, tre regressioni attese sui due ruoli OFF→ON e sull'offerta vuota | 161/161 test Flutter mirati, inclusi i cinque P0. Analisi Dart pulita |
| Wi-Fi di C OFF→ON | `wifi-red exit=1`. Al ritorno, zero ricerche e un'offerta | Una ricerca, zero offerte. Rientro in **5 272 ms** da ON. A↔B resta attiva, 6/6 flussi in altri 4 970 ms |
| Rotazione con proiezione nascosta | `rot-red exit=1`. Il terzo ripete l'offerta senza cercare | Dopo una sola offerta B cerca e si riunisce ad A↔C in **38 067 ms** dalla prima chiusura. La coppia resta attiva, 6/6 flussi in altri 4 979 ms |
| Guardie | Il caso si ferma prima delle liste grezze | Zero connessioni prima del TXT valido, una dopo. 42/42 test JUnit e sonde RadioProbe e LateProbe superati |

Il caso di rotazione ricrea **prima della misura** lo Stop e il nuovo invito del verbale per ottenere quattro identità su tre istanze. Rotazioni 1/1/0, C proprietario e A client nella nuova coppia. Il banco accelera l'età del lease e controlla i ruoli di ripiego. Entrambi i rientri automatici conservano le identità senza un ulteriore invito o SAS. Il messaggio preesistente `native error closeLink` durante Stop è visibile negli estratti. Il bridge respinge la generazione invalidata e il test richiede che `finish` lasci le tre istanze inattive, disconnesse e con radio rilasciata.

## Limiti e prossimo gate

Socket TCP locali, SQLite e controller effettivi con API Android simulate. Nessun emulatore o telefono. I tempi riguardano il banco. La ricezione reale DNS-SD/TXT, la continuità del servizio a schermo bloccato, Doze, le differenze OEM e il numero di identità al momento della caduta fisica restano da accertare.

**Richiesta separata da sottoporre a Cama.** Valutare la Candidate +54 con il solo incremento di versione a partire dall'esatto codice corretto `3c72a34`, ricostruibile dalle patch se necessario. Nessuna richiesta di pipeline inviata. Rimangono separati i gate di firma e consegna. Per chiudere B6 servirà un aggiornamento in posto dalla +53 su tre telefoni e un nuovo collaudo di OFF→ON e rotazione con blocco reale, distinguendo il trio esatto dal nuovo ingresso con identità aggiuntiva.
