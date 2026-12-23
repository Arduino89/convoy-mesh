# Outdoor +50 · scheda per il collaudo a tre

Da usare dopo revisione indipendente, compilazione, verifiche Android e autorizzazioni della consegna. L'obiettivo è capire se ciascun partecipante continua a ricevere dati recenti, anche quando il telefono che ospita la rete si allontana. Si può usare il seguente ordine per ripetere la prova della +49.

## Prima di partire

- [ ] Verificare su tutti e tre i telefoni la stessa versione autorizzata, il mantenimento delle impostazioni e il consenso individuale. Nessuna disinstallazione o cancellazione dei dati per preparare la prova.
- [ ] Scegliere una zona sicura e misurabile. Nessuno deve affidarsi all'app per orientamento o soccorso. Rimanere a vista durante le prove di separazione.
- [ ] Wi-Fi attivo, dati mobili e Bluetooth spenti, nessuna rete con accesso a Internet. Usare lo stesso sfondo offline. Annotare permesso di posizione precisa o approssimativa, stato GPS e risparmio energetico.
- [ ] Usare tre sigle A, B, C sul foglio di prova. Tenere l'associazione ai telefoni solo in locale. Usare nomi di prova. Escludere nomi reali, posizioni, schermate geolocalizzate, codici di invito, SAS e identificatori tecnici da quanto viene condiviso.
- [ ] L'uscita deve funzionare con diagnostica disattivata. Se si raccolgono misure, concordarlo prima con ciascun tester. È sufficiente il log locale autorizzato. Il consenso cloud è distinto e facoltativo. Il rischio residuo di cancellazione su PostHog è [documentato](../diagnostic-study-contract.md#decisione-proprietario--eccezione-cloud-per-beta-private-dal-13-dicembre-2026).

## Prova guidata

| Passo | Cosa fare | Cosa verificare |
|---|---|---|
| 1 · Primo GPS | Aprire i tre telefoni insieme all'esterno dopo un periodo di inattività. Ripetere a caldo. Provare anche il ritorno dalle impostazioni dopo aver concesso il permesso. | Per ciascuno annotare primo campione, primo punto locale utilizzabile e prima posizione fresca vista dal compagno. Separare anteprima già avviata, acquisizione nuova e provider indisponibile. |
| 2 · Coppia | Alternare chi apre l'invito. Nell'approfondimento ripetere 10 volte per direzione a breve distanza. | Contare tutti i tentativi, i fallimenti e i nuovi inviti. Distinguere il tempo del prompt Android, il confronto umano del SAS e la conferma finale. |
| 3 · Terzo ingresso | Dal ponte invitare il terzo, attendere prima di confermare. Provare anche un invito lasciato scadere, poi uno nuovo. Ripetere da un client. | Quando invita il ponte, la prima coppia continua a scambiarsi dati. Da client può esserci una transizione radio. Prima della doppia conferma nessun nome o posizione del nuovo partecipante. Alla fine ognuno vede gli altri due. |
| 4 · Nomi | Usare prima tre nomi diversi, poi un omonimo e un nome nascosto. Provare anche senza fix GPS e con due telefoni affiancati. | Stessa associazione in gruppo e mappa. Elenco visibile anche in attesa del GPS. Omonimi distinguibili e nome nascosto sostituito dal codice. Ripetere il controllo dopo ogni cambio di ponte. |
| 5 · Continuità | Lasciare A e B vicini. Su C, in uscite distinte, eseguire Stop, ritiro del consenso e perdita di segnale. Invertire poi i ruoli. Distinguere chi ha fondato il gruppo da chi ospita la radio. | Dopo ciascun distacco A e B devono mantenere o recuperare il contatto senza nuovo invito o SAS. Verificare aggiornamenti in **entrambi** i versi facendo muovere una persona per volta. Annotare separatamente prompt di sistema e tempo dal distacco alla prima posizione reciproca fresca. |
| 6 · Rientro e durata | Dopo Stop o perdita, far rientrare il telefono ammesso. Ripetere separando prima un client e dopo circa 30 s il ponte. Lasciare anche due superstiti attivi oltre la prima rotazione di 5 minuti, con un tratto a schermo spento. | Nessun nuovo fondatore necessario. Verificare il ritorno di due interlocutori per telefono. Controllare continuità, nomi, ricerca periodica, rilascio radio e consumo. Un ritiro confermato è distinto dallo Stop e non deve consentire un rientro automatico come membro. |
| 7 · Sosta | Affiancare i tre telefoni per almeno 5 minuti. Ripetere tenendoli in mano senza camminare. Se possibile ripetere a cielo aperto e con visibilità parziale del cielo. | Contare spostamenti visibili, punti salvati e periodi senza fix. Osservare sia mappa locale sia ricevente. Distinguere un punto invecchiato da un avanzamento reale. |
| 8 · Cammino | Segnare un tratto di 9 m e percorrerlo in circa 60 s, poi ripetere in 30 s. Fare una sosta e una ripartenza, una curva, un'inversione e un tratto a passo normale. | Annotare il ritardo fino al movimento visibile, eventuali tratti persi e falsi avanzamenti dopo la sosta. Ripetere con lo stesso telefono in tasca e in mano. |
| 9 · Chiusura | Eseguire Stop su tutti, poi riaprire l'app. | Nessuna radio residua o registrazione in corso, nessuna posizione altrui trattata come ancora presente. I nomi remoti richiedono un nuovo contatto verificato. |

## Come annotare ogni tentativo

| Prova | Telefono | Ruolo osservato | Esito | Tentativi | Tempo locale | Freschezza reciproca | Anomalia |
|---|---|---|---|---:|---|---|---|
| | | | | | | | |

Misurare ogni intervallo con un solo orologio. Riportare esiti sul totale, misure disponibili, mediana, 95º percentile e massimo quando ci sono ripetizioni. Un dato assente resta sconosciuto. Indicare durata di osservazione se il collegamento o il fix non arrivano. I tempi del banco TCP sono riferimenti tecnici e non soglie per il collaudo Android.

Se disponibili, leggere i [contatori aggregati](../diagnostic-study-contract.md#lettura-delle-finestre-outdoor-dalla-50). Per distinguere fondatore e ponte usare `relayUp` dopo la formazione del trio. Seguire `peerDrop`, `relayRecovery`, `linkUp`, `peersNow` e `freshNow`. Una singola ricevuta di ritiro attesta almeno una consegna. Per l'avvio GPS confrontare `gpsFirstSampleMs` con `gpsFirstUsableMs`. Questi tempi partono dal servizio dell'app, senza misurare direttamente il ricevitore GNSS.
