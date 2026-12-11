# Convoy Outdoor +42 per collaudo privato

Il profilo Release `private-42` usa il package `com.example.convoy_mesh.outdoor` e la firma permanente. Il selettore **Avvia uscita** offre Outdoor con BLE e Uscita condivisa offline. Il flag P9 è attivo in questo profilo, spento nel default generale. La condivisione richiede una scelta esplicita. La diagnostica è raccolta ed esportata soltanto in locale. La cancellazione PostHog precedente resta PENDING.

## Firma e aggiornamento

La CI ordinaria verifica una build Release **con chiave di CI**. La firma permanente parte solo dopo il commento personale di Arduino89, con versione, modalità cloud e SHA esatti verificati dal gate. Il file di richiesta vincola anche il run CI, il tentativo e l’ID del commento. L’approvazione dell’ambiente `convoy-beta-signing` è un passaggio distinto. La ricevuta del run protetto attesta l’APK esatto, l’identità, i permessi, la persistenza sintetica, il consenso locale e il blocco IPv4/IPv6 su API 35. L’emulatore prova anche il rifiuto del downgrade con installazione in-place. [Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7600161789)

La +41 ha dimensione 59.842.984 B e SHA-256 `58c3f9940d2f56a3156b71bfc8500e626e3819044f54efdd52d14a7cb0b05c54`. La procedura di consegna verifica ricevuta, parti e firma e, al momento della promozione della +42, conserva pagina, ricevuta e download +41 separati nello stesso sito privato. [Ricevuta +41](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7499819513)

Se serve tornare al comportamento precedente, usare **Avvia uscita Outdoor** sulla +42 per continuare in BLE mantenendo dati e installazione. Per reinstallare la versione +41 dopo un downgrade rifiutato, conservare prima i dati esportabili con **Esporta diagnostica privata**. La disinstallazione può rimuovere dati locali e chiavi dell’app. L’esportazione diagnostica è un file per consultazione e il ripristino dell’archivio cifrato dopo disinstallazione resta da verificare. La scelta di reinstallare è manuale e va fatta solo quando l’archivio locale è stato valutato.

## Collaudo dopo la consegna

1. Iniziare nel P4 sintetico. Passare a prove brevi su due o tre telefoni consenzienti e usarne un quarto per la delega. Verificare ingresso volontario con SAS, creatore assente dal collegamento, separazione e rientro di un membro noto, schermo spento, differenza tra posizione fresca e storico, ritiro effettuato in isolamento e poi consegnato esplicitamente, e Stop.
2. Confrontare +41 BLE e P9 sugli stessi telefoni, a parità di GPS, ruoli e condizioni. Dopo le prove brevi, ripetere a schermo spento per 4–8 ore. Registrare rientri riusciti, tempo di primo rientro, scansioni e rotazioni, traffico, wakelock e consumo. Controllare anche la finestra estesa di 12 minuti a coppia inattiva o 20 con traffico quando ricompare ripetutamente lo stesso membro.
3. Il ritiro consegnato certifica il commit di un membro raggiunto. Per propagarsi agli altri servono altri incontri. Lo storico resta cifrato e filtrato dal consenso. Il collaudo riguarda l’uso in montagna, mentre l’app non è uno strumento di soccorso certificato. [Contratto P9](../../experiments/wifi_direct_offline_lab/README.md#ledger-p9-per-il-collaudo-privato)
