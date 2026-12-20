# Project Entropy · Fase 3 · checkpoint del 20 dicembre 2026

**HOLD · indagine interrotta.** Deposito intermedio del [mandato Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7881813484). WP1–WP5 restano sospesi. Restano validi il NO-GO precedente per P10 generale e il vincolo di mantenere disabilitato Live-AEAD. Manca il verdetto di Fase 3. Occorre la revisione indipendente di Jarvis prima di qualsiasi intervento operativo.

## Provenienza e perimetro

- [Prodotto esaminato](https://github.com/Arduino89/convoy-mesh/tree/1d4a133ff78d30de6447846268f034ed77819a48) su PR #10, ramo experiment/wifi-direct-offline-lab-20261121, Outdoor +46. Tra 7ba7cfd e questo head, nell'app cambia solo test/shared_outing_controller_test.dart. La modifica precede questa indagine. Il ramo documentale parte da dd0a8e0e2908ebbc1c290be5f0a9181cbcb091c8 per isolare il deposito.
- [Gemini](https://github.com/Arduino89/convoy-mesh/tree/a52b5c2ca0ca031e0b575d6ef9102562f8f5befc/research/project-entropy-evidence-20261215) 34/34. SHA-256 del manifest originale `a3a5150936a3d7191b661dd3a0f18730848ff98067b1e3ce8553df1f20367673`.
- [Astra](https://github.com/Arduino89/convoy-mesh/tree/b7e9ec7c465fc0e4ad5e726d67c426c7c83fc831/research/astra-entropy) 25/25. SHA-256 del manifest originale `962a5d2a10968d40bd263cfe284ef4275b7082d700ffa644e425f8c65962b0a1`. Riutilizzate le 11 tabelle Python già riprodotte da Jarvis.
- [Note](notes/) con le copie dei quattro commenti pubblici della PR, identificate dal numero del commento e confrontate byte per byte con GitHub. [Checkpoint iniziale](notes/context.txt) con le cinque linee di indagine definite prima del confronto con la review. Omessi i riferimenti di governance privata, incluso govref. Gli originali del prodotto e delle ricerche restano ai commit indicati.

## Risultati conservati

[Log JVM](proof/cross.txt) e [copia di consegna](results/jvm-cross.txt) identici. Prima dell'interruzione è stata rieseguita la [suite Astra esistente](https://github.com/Arduino89/convoy-mesh/blob/b7e9ec7c465fc0e4ad5e726d67c426c7c83fc831/research/astra-entropy/jvm.sh) su host con JDK 17.0.21.1+2, Kotlin 2.1.20 e JUnit 4.13.2. 28/28 in 51,08 s. È una replica dello stesso harness. Una seconda implementazione indipendente resta aperta.

- Dopo 32 offerte interrotte, mayInvite rimane vero e il tentativo successivo fallisce anche dopo riavvio. Con 19+1+1 il merge è respinto in entrambi gli ordini. La revoca del titolo spetta all'emittente.
- In assenza del fondatore B e C ammettono D ed E. Dopo il contatto fornito dall'host, quattro repliche ripristinate contengono cinque record ciascuna. Riprodotto anche il recupero dopo interruzione prima dell'ACK. Queste prove lasciano aperta la ricostituzione radio.
- H2 bidirezionale con 1.080 record DATA e 398 frame, 226.480 B binari e 302.786 B Base64+LF. Dati invariati, 6.686 B a caldo e 22.890 B a freddo in Base64+LF. Live con 719 supporti su sei direzioni, 11.504 frame e 1.449.292 B Base64+LF. I totali possono variare con la lunghezza delle firme. Nessuna misura RF o energetica.

[Ricevuta Cloud](proof/receipt.txt) e [script originale](receipt.py). Il controllo precedente ha confrontato ZIP, 201 blob, lockfile, log e otto XML locali. Il setup preesistente riporta 400 test Flutter e 36 JVM Gradle superati, 0 errori, 5 warning e 17 info. Nessun APK/AAB nella copia. Flutter 3.47.4, Dart 3.13.3, Java 17, SDK 36, Gradle 8.14. Cache calda 5,191 s. Lo script dipende dalla struttura locale del laboratorio e dai log privati esclusi dal deposito. La persistenza del setup nelle future istanze resta da confermare. Nessuna nuova esecuzione per questo deposito.

## Lavoro aperto alla ripresa

1. Completare l'audit trasversale e la matrice requisiti, componenti, prove e regressioni. Verificare su casi nuovi gli esiti A1–A9, la revoca durante sync, i floor, i diritti obsoleti, l'interruzione della scrittura e la saturazione dell'archivio. Cap ed esclusione richiedono decisione Cama.
2. Falsificare le ipotesi di ricomparsa di posizioni dopo resume e di conflitti fra proprietari GPS, BLE e servizio in primo piano durante Stop. Verificare soglie, tempo di misura, deriva, sosta, ripartenza e riacquisizione. Sono ipotesi aperte.
3. Completare Wi-Fi First, Bluetooth facoltativo, perdita GO durante invito, riunione delle partizioni, scala e multi-hop. Mancano nuove simulazioni e misure fisiche Android, radio e batteria.
4. Completare i controlli di formato Merkle, Rice a 64 bit, dominio P9, fallback e confronto bidirezionale a garanzie equivalenti con P9 corretto, variante semplice e avanzata. D1 resta un budget.
5. Preparare dossier, giudizio critico, piano incrementale per Codex, criteri GO/NO-GO e piano fisico. Nessuna promozione +46 o modifica LAB2.

Per controllare la sola integrità dei file pubblicati, usare `sha256sum -c MANIFEST.sha256` in questa directory. Il manifest copre tutti i file del deposito tranne sé stesso.
