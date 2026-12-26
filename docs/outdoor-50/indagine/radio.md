# Outdoor +51 · Come ho scelto quando cercare

[Decisione](../indagine.md) · [Condizioni di prova](prove.md) · [Confronti finali](../indagine.md#confronto-su-field50)

A, B e C indicano i ruoli logici della spiegazione. A ospita la rete, B e C sono i due client. Le lettere nei file degli eventi possono cambiare con la prova. B5 è il delta depositato. V sopprime la rotazione della coppia nel trio, F tenta il rinnovo preventivo. Entrambe sono varianti scartate. Le sigle successive identificano i controller isolati della [tabella di ricostruzione](trees.csv).

## Perdita temporanea e ricerca dopo tentativi a vuoto

Si tratta ora dello **stesso membro**, senza Stop. L’uscita resta attiva, A e un client scambiano continuamente, l’altro torna nel raggio del banco dopo diverse finestre vuote. Ho fissato soltanto i sorteggi di ruolo e attesa come nei controlli B2. Le chiavi rimangono casuali. Su un canale pulito e un annuncio ancora visibile, la [ricerca ordinaria](../../../ConvoyMeshApp/lib/ledger/shared_outing_controller.dart#L716-L815) può offrire la rete per 32 s mentre servirebbe cercarla. Anche l’attesa fra tentativi cresce da 2–3 a 16–24 s. Il [recupero guidato di B2](../../../ConvoyMeshApp/lib/ledger/shared_outing_controller.dart#L1276-L1411) ha invece precedenza una prima volta, con ruoli complementari, eventuale controllo dell’annuncio e finestra da 40 s.

**Confronto più discriminante.** Far rientrare il client subito dopo il rilascio della terza scansione privata. Nessuna alterazione di DNS-SD, P9, GPS, diritti o risposta del ponte. [Misure complete](measures.csv) · [Cronologia](times.csv) · [Condizioni](prove.md)

| Prova | Dopo la scansione | Risultato entro 45 s |
|---|---|---|
| `endB`, B5 | Attesa di 16 s, poi gruppo da proprietario per 32 s. | BLOCK, zero nuove scansioni e zero dial. |
| `endS`, [scansione alla fine di un gruppo vuoto](scan.patch) | Offre ancora per 32 s. Il tempo disponibile finisce prima dello scambio di ruolo. | BLOCK, zero nuove scansioni e zero dial. |
| `endT`, [16 s come proprietario, poi scansione da 16 s](split.patch) | Dopo più tentativi a vuoto in un trio, il client riusa il tempo di attesa per cercare. | Trio in 33,506 s con una scansione e un dial, senza SAS o distacco. Movimento nei sei versi in 4,311 s, poi 8 cambi in 39,592 s. |

Una prima variante che cambiava solo il secondo sorteggio GO consecutivo passa con ritorno a 120 s in 39,863 s, fallisce con ritorno a 100 s. S ripristina i contatti in 40,516 s a 100 e 16,957 s a 120. T li ripristina in 3,416 s a 120. A 92 s S e T passano in 43,322 e 31,481 s, ma il ritorno è rispettivamente circa 6 e 2 s dopo l’ultima scansione. Per questo la prova decisiva usa l’evento di rilascio. Sono casi singoli, non percentuali di affidabilità.

**Perché T sembrava promettente.** In quel tratto senza guasti, un’attesa da 16 a 24 s più 16 s da proprietario dà una nuova opportunità di ricerca dopo 32–40 s anziché 48–56. Non è un limite garantito per la connessione. Cleanup, negoziazione, sovrapposizione di due client in cerca, BUSY e ritardi OEM possono consumare il margine. Si riduce l’esposizione come proprietario e si aggiunge una transizione, con costo energetico e rischio di mancato incontro in topologie diverse. Rimane una sonda con 15 controlli mirati superati. Non estenderla a inviti, primo recupero guidato o elenchi più grandi.

**E se l’annuncio resta invisibile?** A 280 s con annuncio normale, B5 e V recuperano in 1,669 e 1,096 s. Sopprimendo solo le notifiche della registrazione corrente il banco osserva due notifiche trattenute. V non trova il terzo entro 45 s. B5 ricrea il gruppo e lo trova in 25,433 s a costo di perdere la coppia. Entrambi bocciati. [F](fresh.patch) rinnova l’annuncio privato prima del ritorno e riesce in 1,309 s. Basta però un singolo [rifiuto simulato](fault.patch) della rimozione per interrompere una coppia sana ancora prima del ritorno. L’[adapter](../../../ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyWifiDirectLabAdapter.kt#L862-L925) evita di ripetere una registrazione invariata e interrompe la sessione se la rimozione è incerta. Eviterei il rinnovo preventivo. Il modello di callback trattenuto non prova che un telefono reale abbia perso il TXT.

## Controprova senza fondatore e senza coppia

Ho cercato di smentire T sul [medesimo banco con due superstiti](apart.patch). Dopo i sei flussi iniziali A termina. B e C perdono la radio reciproca per 111 s. Quando tornano a portata non c’è un gruppo ad aspettarli. Ho scelto deliberatamente questo istante e i due semi del sorteggio (1 e 3) per far iniziare una ricerca durante la **seconda metà** di un annuncio lungo. I dispositivi scelgono autonomamente i ruoli iniziali autenticati. Dopo il primo tentativo guidato a vuoto, le fasi dei tentativi ordinari sono confrontabili.

- `apartB` su B5. B offre la rete da circa 106 s, C la cerca a 130 s. Un dial, coppia in 19,356 s dal riavvicinamento, primo movimento in 5,192 s e altri otto cambi in 40,095 s. Nessun nuovo SAS.
- `apartT`. All’incirca a 122 s B ha già ritirato la rete e inizia a cercare. C cerca a 130 s. Le due ricerche si sovrappongono per quasi otto secondi. Nessun dial entro 45 s. Il ponte iniziale è fermo in entrambe le prove. **Scartare T come soluzione generale**, benché recuperi il terzo nella prova precedente e superi le 15 sentinelle originali.

## Una variante con i meccanismi di B2

[U](pre.patch) interviene solo dopo una perdita in un trio e una finestra privata interamente trascorsa a vuoto, con attesa di almeno 16 s. Se dopo una scansione è stato estratto il ruolo da proprietario, usa gli ultimi 8 s dell’attesa per il controllo privato già presente in B2. Se non trova nessuno, offre la rete per i 40 s di B2. Alla fine di un’offerta rimasta vuota cerca subito, come S. Nessuna nuova decisione di consenso, nessun formato, nessun nuovo timer concorrente. Gli 8 s sono un valore sperimentale, metà dell’attesa minima tardiva. Non sono una stima della latenza Android.

| Ritorno | Riscontro con U |
|---|---|
| Alla fine della terza ricerca, coppia già attiva | `endU`. 9,120 s, movimento in 4,475 s e altri otto cambi in 39,839 s. |
| Appena mancata anche la ricerca aggiuntiva | `gapU`. Rientro a 107 s, trio in 40,038 s, movimento in 4,774 s, otto cambi in 39,608 s. |
| Superstiti del fondatore, entrambi isolati | `apartU`. Coppia in 19,357 s, movimento in 5,182 s, altri sette in 35,099 s. |

## Due controlli che cambiano la scelta

[Tempi del controller con radio simulata](clock.txt) · [Scenari](Duty.dart.in). Dopo un distacco, 300 s di isolamento. Ho provato gli stessi due semi e le due assegnazioni iniziali del client. Confronto il periodo massimo continuo senza una scansione privata in ciascuna esecuzione. È tempo software, non un limite sull’incontro reale.

| Variante | Client inizialmente incaricato di cercare, semi 1 / 3 | Successore, semi 1 / 3 | Sessioni avviate in 300 s | Secondi con sessione attiva |
|---|---:|---:|---:|---:|
| B5 | 175 / 154 s | 175 / 154 s | 7–8 | 184–203 |
| T | 37 / 48 s | 44 / 88 s | 10–11 | 183–188 |
| U | 40 / 48 s | 44 / 88 s | 10–12 | 220–224 |
| [W](sooner.patch) | 40 / 40 s | 44 / 78 s | 11–12 | 220–241 |
| [X](after-owner.patch) | 40 / 40 s | 40 / 40 s | 11–13 | 191–238 |
| [Y](cover.patch) | 32 / 38 s | 40 / 40 s | 10–13 | 255–269 |
| [Z](rest.patch) | 40 / 40 s | 40 / 40 s | 10–12 | 231–252 |

1. **Rientro alla fine del primo tentativo guidato.** Fra 43 e 91 s, U attende 6 s, offre per 32 e ne attende altri 10. Ancora 48 s senza cercare. Il [banco Early](early.patch) conferma il BLOCK sia su B5 sia su U. W usa il controllo da 8 s appena l’attesa estratta può contenerlo e comincia la ricerca dopo l’offerta vuota. Rientro in 39,443 s.
2. **Invertire il ruolo del disperso.** Il successore comincia con un breve controllo seguito da un’offerta guidata di 40 s. W può ancora estrarre un’altra offerta dopo 6 s, per altri 32 s. Il [banco Mirror](mirror.patch) rileva due gruppi privati in contemporanea a circa 8 s dalla perdita e nessun dial entro 45 s su B5 e W. X impone una singola scansione dopo ogni offerta privata scaduta davvero vuota, anche quando il ritardo estratto è breve. Non interrompe un annuncio ancora in corso. Il primo tentativo complementare di B2 rimane invariato. Si modifica la selezione successiva, da sottoporre a review.

[Esito di X e scelte Y e Z](../indagine.md#quali-finestre-radio-conviene-conservare) · [Confronto secondo per secondo](coverage.csv)
