# B6-DNS-P1 · Una sola prova bilaterale proposta

**HOLD.** Documento di collaudo futuro. Occorrono prima review Work della proposta precisa, decisione distinta di Cama su Candidate, firma e aggiornamento privato, poi autorizzazione della singola prova. La +54 già installata non contiene il pannello P1. Nessuna prova fisica è stata eseguita.

## Prerequisiti su entrambi i telefoni

Usare due sigle temporanee A e B. Tenere privati la corrispondenza con i dispositivi e i controlli locali. Non copiare alias, identificativi, schermate o log. Se manca anche un solo prerequisito essenziale, classificare il blocco e fermarsi.

| Controllo sul posto | Condizione per procedere |
|---|---|
| Versione e continuità dell'installazione | Stessa futura versione e build diagnostica verificate sul dispositivo. Continuità di ciascuna installazione e della stessa uscita ripristinabile con i due membri autorizzati, senza reset o nuovo invito. L'alias da solo non identifica l'installazione |
| Journal | Verifica locale in sola lettura della capienza effettiva su ciascun telefono, con almeno un posto libero per il collaudo. Se pieno, non verificabile o errore di lettura, HOLD. Mai inferire il conteggio dai gruppi P9, creare uscite di prova o cancellare dati |
| Android | Wi-Fi attivo, supporto e servizio P2P disponibili, Posizione di sistema e permessi richiesti già disponibili per quella API, app in primo piano e avvio consentito. Nessuna nuova autorizzazione introdotta da P1 |
| Riservatezza | Consenso P9 valido su ogni lato e adesione esplicita alla prova locale. È sufficiente la modalità locale. Non estendere il consenso per la prova. Se già attivo, il profilo EU conserva il comportamento di invio precedente |
| GPS separato | Annotare solo pronto, non pronto o ignoto, età della misura disponibile e possibile deriva a telefono fermo. Nessuna posizione. Un fix lento o un movimento apparente da fermo non spiega il DNS-SD. Se Android blocca l’avvio, segnare un blocco di avvio |

**Limite attuale.** Non ho trovato sulla +54 un indicatore utente affidabile dei posti liberi o un'attestazione visibile dell'identità di installazione. Il pannello P1 non li aggiunge. Se non è disponibile un controllo locale indipendente già consentito, la prova rimane bloccata. Non esportare il database o la telemetria per colmare la lacuna.

## Sequenza unica

Usare un riferimento temporale comune e annotare separatamente gli scarti di A e B. I limiti sotto sono proposti per l'osservazione, senza modifiche ai timer dell'app.

1. **t0 su A e B.** Nella pagina diagnostica, aprire **Diagnostica privata gruppo Wi-Fi** e scegliere **Attiva prova DNS locale** prima della ripresa. Annotare l'istante su ciascun lato. Se il pannello o l'attivazione manca, interrompere. Tenere la stessa sessione e lo schermo acceso.
2. **Controllo positivo entro 60 s.** Riprendere la stessa uscita e verificare il collegamento reciproco autenticato. Annotare i due tempi. Se non si collega, Stop su entrambi e classificare il problema iniziale. La lettura conclusiva deve confermare `linkUp` su A e B e un TXT corrente sul lato di ricerca per usare quel collegamento come controllo DNS.
3. **Una perdita intenzionale.** Portare i due telefoni fuori portata in sicurezza e poi nuovamente vicini alla perdita rilevata, senza terminare l'uscita o cambiare impostazioni. Annotare tempi di perdita e rientro. Se non avviene entro t0 + 100 s, fermarsi. Richiedere `linkDown` precedente al tentativo di riaggancio su entrambi. Anche lo Stop finale può generare `linkDown`.
4. **Una finestra complementare.** Lasciare lavorare il recupero automatico fino al riaggancio o al termine della prima finestra complementare osservabile, comunque entro t0 + 180 s. Nessun tentativo manuale. Allineare a posteriori i due orologi con gli scarti iniziali. Confrontare il primo intervallo sovrapposto successivo alla perdita, con un lato offerente e l'altro in ricerca, annuncio e query accettati. Se i tempi sono ambigui o manca sovrapposizione, esito inconcludente. Non ripetere.
5. **Stop su entrambi.** Annotare i tempi e gli esiti di rilascio. Dopo almeno 2 s dalla chiusura, entro t0 + 210 s, usare **Leggi prova DNS locale**. Fermarsi davanti a qualsiasi perdita di copertura rilevata. Se la sola risposta di Stop è incerta, non forzare la pulizia. Dopo la lettura, **Chiudi prova e svuota i contatori DNS** riguarda unicamente i contatori volatili della prova.

## Interpretazione

- Per ogni sigla annotare solo tempi relativi, turni, ruoli, conteggi e classi sintetiche necessari. `Tn` è il tentativo locale, `Lm` il listener originario, `Ck` il giro di pulizia. I numeri di turno dei due telefoni non sono correlatori. `begin`, `end` e i suffissi `Ms` sono millisecondi relativi all'attivazione locale. I due orologi Dart e Android non hanno sincronizzazione garantita.
- `partial=1`, lettura mancante, processo ricreato, listener mancante, nessun `query.accepted`, tentativo aperto o finestra incerta impediscono di concludere «zero TXT». `partial=0` è solo un controllo strutturale. Verificare anche la risposta di stato, i singoli esiti, i limiti e il controllo positivo. Con copertura valida, solo uno zero esplicito `txt.in=0` dopo `installed` descrive zero ingressi in **quel listener** fino alla lettura. Controllare i vecchi listener e `lateTn` prima di interpretare l'intero turno.
- `txt.in` e `svc.in` contano l'ingresso, `ok` indica superamento della guardia. Gli scarti distinguono sessione inattiva, revisione superata, gruppo formato e discovery disabilitata. `ok` non certifica un codice valido. `sent` indica consegna tentata al canale, `budget` il limite, `sink` il canale assente o fallito, `off` la traccia P9 non attiva. `dart.*.kept` conta i record trattenuti dalla traccia, `gap` la differenza rispetto agli ingressi ammessi. Un divario non spiegato rimane una lacuna. Nessuna conclusione da un evento cloud assente.
- `state` dopo la query e `final` alla chiusura sono fotografie del framework. `unknown`, `unsupported`, `unavailable`, `error`, `pending` o `timeout` non equivalgono a STOPPED. Per i quattro metodi di pulizia, `ack` significa risposta positiva al comando. `late_*` indica risposta tardiva. `closed` registra la chiusura del canale e `cleanupCheck.absent` l'assenza del gruppo in quella lettura. Nessuna di queste misure dimostra lo svuotamento delle cache DNS, l'emissione o la ricezione RF, o una causa OEM.
