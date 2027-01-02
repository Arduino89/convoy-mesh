# Un’unica prova di perdita e rientro della coppia

**HOLD.** Procedura aggiornata per la futura diagnostica P1 EU. Sostituisce per il campo il [protocollo locale precedente](../dns-p1/field.md), conservato con le sue ricevute. La +54 installata non dispone di questi comandi. Servono la review indipendente, le distinte decisioni sugli artefatti e l’autorizzazione alla singola prova. Nessun test automatico o invio parte da questo documento.

## 1. Controllo preliminare sui due telefoni

Usare due sigle A e B. Prima di aprire il pannello predisporre privatamente il [piano di lettura](readback.md) con i dati noti, il riferimento P9 attendibile di ciascuna installazione **precedente** all’aggiornamento e lo SHA sorgente della build autorizzata. Tenere privati riferimenti, corrispondenze, dati del servizio e annotazioni. Niente screenshot, esportazioni del registro o log.

Su ogni telefono senza uscita in corso, aprire **Diagnostica privata gruppo Wi-Fi → Controllo preliminare P1**. Inserire il riferimento precedente, oppure lasciare vuoto se manca. Toccare **Verifica locale**. L’esito riguarda lo stato della lettura.

| Controllo | Condizione per procedere |
|---|---|
| Versione e build | Versione, codice e commit completi coincidono sui due telefoni e con l’artefatto autorizzato. Il commit della documentazione non identifica una build. |
| Continuità | Due esiti **Pronto localmente**, riferimenti P9 distinti, corrispondenti ciascuno al proprio riscontro anteriore e affidabile. Un riferimento ricopiato dalla lettura corrente, un alias o la vicinanza temporale non attestano continuità. |
| Uscita e membri | Ultima uscita effettivamente ripristinabile, due membri autorizzati, stessa impronta privata della coppia e lati opposti 1 e 2. Attendere la prova solo se l’uscita è quella prevista. |
| Journal | Almeno un posto libero per telefono, quindi al massimo 19/20. Con 20/20, lettura dubbia o errore interrompere. Nessuna prova di creazione, pulizia, reset, disinstallazione o cambio della soglia. |
| Android | Wi-Fi attivo, supporto e servizio P2P disponibili, permessi necessari per l’API, Posizione di sistema e avvio consentiti. App in primo piano e schermo attivo. |
| Dati | Consenso P9 EU su entrambi e disponibilità del comando P1 EU. La raccolta solo locale resta facoltativa e non soddisfa il gate EU. La normale attività offline resta utilizzabile anche senza consenso. |

**Pieno, non verificabile, errore, dati cambiati o prerequisito mancante → HOLD.** Se la continuità è ignota si conosce soltanto l’identità corrente. Non usare il valore appena mostrato come attestazione storica. Il controllo non riserva spazio. Non avviare altre uscite tra lettura e prova.

## 2. Sequenza unica

Usare un solo cronometro indipendente e annotare intervalli di incertezza in millisecondi, come in [readback.md](readback.md). Le soglie seguenti servono all’osservazione. I timer radio restano invariati.

1. **Attivazione.** Annotare l’ora UTC locale di ciascun telefono prima di iniziare. Avviare il cronometro con margine. Su A e B scegliere **Acconsento alla prova DNS e all’invio P1 EU**. Annotare per ciascuno l’intervallo tra prima del tocco e conferma, includendo il margine di misura. Usare il primo tocco come t0 per i limiti seguenti. Attivazione assente o fallita su un lato → interrompere.
2. **Collegamento iniziale entro t0 + 60 s.** Riprendere la stessa uscita. Verificare e annotare il primo collegamento reciproco autenticato. Se manca, Stop su entrambi e passare al punto 5. Classificare come problema di avvio o primo collegamento. Non simulare la perdita. Per un controllo DNS positivo occorreranno anche lo stesso riferimento, `linkUp` su entrambi e un TXT corrente sul lato di ricerca.
3. **Una perdita intenzionale.** Solo con collegamento iniziale riuscito, allontanare i telefoni in sicurezza senza terminare l’uscita né cambiare impostazioni. Annotare separatamente le perdite sui due lati. Se non avvengono entro t0 + 100 s, fermarsi. Altrimenti riavvicinare i telefoni e annotare l’intervallo del rientro. Entrambi i `linkDown` devono precedere il rientro e la finestra utile. Anche Stop può produrre `linkDown`.
4. **Recupero spontaneo.** Nessun tentativo manuale. Attendere il riaggancio o la conclusione della prima finestra complementare osservabile, comunque entro t0 + 180 s. Annotare il risultato. Non ripetere la sequenza per ottenere un esito favorevole.
5. **Stop su entrambi.** Annotare gli intervalli dei due Stop e l’esito di rilascio. Attendere la chiusura del riepilogo, usare **Leggi prova DNS locale** dopo almeno 2 s ed entro t0 + 210 s. Annotare privatamente sessione, riferimento di prova se presente, stato locale e limite UTC finale di ciascun telefono. Confrontare i riferimenti prima di ogni riarmo. Mantenere anche le evidenze individuali parziali. Svuotare i contatori volatili non cancella la coda. Non forzare la pulizia della radio.
6. **Consegna e lettura.** Consentire l’invio automatico della coda solo al ritorno di Internet convalidato. Distinguere raccolto, pendente, errore, parziale e ACK. Senza attendere nuove prove fisiche, eseguire il [readback di tutte le pagine](readback.md) per le sessioni annotate, comprese le righe senza riferimento. Se il primo handshake manca, usare `trial: null`. Nessuna associazione per vicinanza degli orari.

## 3. Decisione

- **Primo collegamento fallito** e **mancato recupero dopo il controllo positivo** sono osservazioni diverse. In assenza di entrambi i lati validi, riferimento comune, copertura, riscontro di perdita e rientro o sovrapposizione certa, il gate bilaterale è **INCONCLUSIVE/RETRY_DIAG**. Nessuna ripetizione automatica.
- Il controllo della prima sovrapposizione richiede ruoli complementari, query e annuncio accettati, e un intervallo sicuramente comune dopo il rientro e prima degli Stop. I numeri di turno sono locali. Non presumere orologi sincronizzati o usare l’ora di caricamento.
- Valutare gli ingressi prima della guardia, i motivi di scarto, gli ammessi e gli eventi trattenuti. Un valore mancante, `-1`, callback tardive non attribuibili, budget esaurito, copertura incompleta o scarti inspiegati impediscono di concludere «zero TXT». Solo uno zero esplicito su un listener installato e coperto descrive zero ingressi su quel listener nell’intervallo osservato.
- Stato discovery, risposte di pulizia, chiusura del canale e assenza del gruppo sono riscontri distinti. Nessuno dimostra svuotamento delle cache o successo RF. Né ACK né `EVIDENCE_COMPLETE` bastano per promuovere il gate fisico.
- **GPS separato.** Annotare disponibilità, tempo al primo fix utile, freschezza, qualità e possibile deriva a telefono fermo, senza coordinate o percorsi. Posizione indisponibile può impedire l’avvio Android. Un fix lento o una deriva non spiegano da soli il pairing o l’assenza di TXT.
