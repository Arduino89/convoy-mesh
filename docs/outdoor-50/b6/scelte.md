# B6 · Come sono cambiate le scelte

[Decisione](../b6.md) · [Metodo e comandi](prove.md) · [Alberi e patch](trees.csv) · [Rientri](return.csv) · [Coppie e gruppi separati](groups.csv)

Le lettere dei prototipi sono chiavi per ricostruire gli alberi. I rami di prova sono rimasti locali. La colonna `app` in [runs.csv](runs.csv) identifica il codice in prova. `bank` identifica il banco, che può avere un albero applicativo diverso. In alcune controprove B5 usa `app=Bank`. Il contenuto di `ConvoyMeshApp` coincide con B5. Una patch che produce un fallimento serve a riprodurlo. Non applicarla all'app di consegna.

## Prima della connessione

In B5 i due client conoscono ruoli opposti dalla loro ultima sessione autenticata fra loro. Non possono sapere subito se è sparito il ponte o se sono rimasti isolati loro. Il successore ascolta durante la prima attesa, poi crea un gruppo per 40 s. L'altro cerca per 40 s. Seguono possibili offerte da 32 s, ricerche da 16 s e attese crescenti. Con seed 1 lo scanner può finire la terza ricerca a 90 s e iniziare la successiva a 265 s. Sul banco `bGap` l'annuncio originale c'è, la coppia è viva e nessuna lista raggiunge il telefono fra il rientro a 107 s e la scadenza. Nessun dial, quindi nessuna nuova autenticazione da correggere.

Y sfrutta alcune pause. Con successore 3, l'apertura nominale tra 43 e 49 s non basta per una lista dopo 6,001 o 7 s. [Eventi](timeline.csv) `pY6` e `pY7` mostrano l'effettiva consegna scaduta, ignorata correttamente. In `yDelay` la lista invece è valida. Il tentativo parte a +44.031 ms e la scadenza trova 2/1/2. [Transizioni](flow.csv) mostrano il secondo slot sul ponte prima della scadenza. In `yAfter` il dial è a +44.840 ms, ancora 1/1/0 al controllo. In quest'ultimo caso non si può dedurre un errore P9. Si è iniziato troppo tardi per misurare la sequenza completa.

## Proteggere le altre due persone

| Tentativo | Prova contraria | Decisione |
|---|---|---|
| A, offerta 16, ricerca 12, offerta 12 durante il recupero | `skewA` supera 7,1 s dopo la perdita del ponte sfalsata di 18 s. B5 impiega 3.367 ms. | La sola copertura di un annuncio fisso non basta. |
| B, prima offerta più lunga, scanner invariato | `skewB` passa. In `missB` basta omettere il primo annuncio. Nessun nuovo elenco in tempo. | Anche il client che cerca deve poter riaprire una ricerca. `missC` recupera in 18.113 ms. |
| C e D, due finestre nella stessa scadenza | Due verifiche di C non ottengono il secondo tentativo di rilascio. `splitD` supera 45 s a separazione sfalsata. | Ripristinare la procedura R49 sullo stesso ID. La conferma è obbligatoria. Due telefoni che cercano insieme possono ancora mancare l'incontro. |
| E e F, stima dal distacco osservato | In `splitE` il secondo client ha osservato meno di 16 s di assenza quando sono trascorsi 20 s sul banco. `splitF` e `flipF` passano con tolleranza di un battito. `slowF` e `startF` falliscono con conferme di rilascio ritardate di 4,5 s. | Imputare il tempo di rilascio alla pausa o al turno già assegnato. Mai avviare prima della conferma. `slowG` e `startG` passano. |
| G, stessa alternanza ripetuta | `blindG` e `occultG` superano 45 s quando il vecchio ponte ignora ancora la perdita di un client. B5 e Y passano. | Due periodi diversi. H passa entrambe le prove e i due orientamenti della separazione con notifica. |
| B6a e I | In `nCombined` manca il primo annuncio e la seconda lista ritardata di 7 s resta in coda alla scadenza. I anticipa la seconda ricerca e passa in 43.659 ms. In cambio `iBudget` manca l'incontro che `nBudget` ottiene in 258 ms. | Conservare le pause successive. [Sensibilità alle pause](pause.csv). |
| B6a e J | In `nQuiet` il ponte resta attivo per 26 s senza sapere della prima perdita. Entrambi i superstiti cercano, poi attendono. B5 e Y si ritrovano in meno di 2,6 s. | Riutilizzare l'età dell'ultimo scambio interno soltanto quando il ponte ha continuato a parlare. `qQuiet` e `qLateQuiet` passano, anche quando si perde la prima occasione. |
| K, M e N | In `rIslands` i due client ricostituiscono la coppia, il vecchio ponte resta solo. `rIslandsCheck` passa con ruoli invertiti. | Il ponte già verificato su due socket cerca prima per 16 s. Solo nel trio esatto prosegue con il ciclo del successore. K insiste di più, M ritarda l'offerta, N riduce i mancati percorsi a latenza nulla e a 2 s nel [modello a tre](trios.csv). Il risultato a 7 s dipende dal calendario. |
| L, prima offerta rapida di 16 s, due ricerche nel residuo | `lCombined` recupera in 29.387 ms. `lBefore` accetta la lista corrente, `lAfter` scarta quella scaduta e ne usa una nuova. `nL18`, `nL24` e `nL31` passano. | B6b combina J, L e N. Il recupero rapido resta nella scadenza iniziale, senza ripartire da 40 s al cambio di sessione. |

La prima versione del test JVM di J faceva avanzare il tempo dentro due altre verifiche GPS. Spostata la nuova verifica in un test separato, conservando tutte le precedenti. Nel test di rilascio transitorio di L il fault era ancora attivo al secondo tentativo perché la prima offerta terminava a 16 s. Rimosso il fault **dopo il primo rifiuto** rilevato, allineandolo alla nuova finestra. Resta il caso con due rifiuti, radio bloccata e sola riprova esplicita.

## Un socket pieno non identifica un estraneo

In [`fGhost`](ghost.csv) il proxy continua a nascondere la chiusura del TCP del telefono disperso. Il ponte ha ancora due slot pieni quando il telefono torna, trova l'annuncio e tenta la connessione. Rifiutare il terzo socket è corretto. Ci sono due problemi separati.

1. Sul client che resta, l'assenza del percorso interno per 30 s può scadere prima che il ponte elimini lo slot. Il vecchio errore di `pulse` chiude anche la sessione esterna sana. In `fGhost` si perde la coppia. O chiude subito il solo interno scaduto, solo nel trio verificato con traffico esterno successivo. Lo slot interno resta chiuso in attesa dell'ordinario messaggio del ponte con la stessa epoca. Se manca al prossimo battito, l'errore chiude il contatto. Nessun prolungamento della validità interna. In `pFull` il client passa a un peer **770 ms prima** del rilascio sul ponte e la coppia resta continua.
2. Anche senza la prima caduta, in `fFull` e `pFull` il telefono escluso torna ad offrire un secondo gruppo dopo la chiusura TCP. Non si riunisce. Q attende il termine del ciclo di rilevamento dalla perdita originale e richiede una nuova lista. `vFull` e `vFullMirror` passano con due soli tentativi, due sessioni diverse e occupazione 2 poi 1. In `vFull` i tentativi sono a 26.450 e 42.057 ms dalla perdita. Rientro in 33.247 ms. Nessuna espulsione preventiva.

Il rifiuto iniziale è identificato dall'occupazione sul banco. L'app non attribuisce una causa certa a `remote_socket_closed`. Applica la ripresa solo a una chiamata privata iniziale, non autenticata, verso un trio noto, prima della fine del periodo di rilevamento. Nessuna nuova tipologia di messaggio o modifica del protocollo P9.

## Quando il ponte sparisce davvero

I casi seguenti verificano la coppia superstite. Il cronometro è distinto dai 45 s del rientro. [Dettaglio delle chiusure](blackout.csv) e [azioni radio](switches.csv).

- **B6b** perde `fDarkCheck`. Il primo client finisce di offrire, l'altro rileva l'assenza dopo circa 34 s e i due cercano insieme. B5 impiega 3.303 ms. Il primo tentativo `bDark` era già bloccato alla matrice iniziale e `fDark` alla preparazione +49. [Tentativi senza misura](setup.csv).
- **Q** passa `vDark` ma `vMix2` fallisce a 15,4 s con attese iniziali diverse. `vMix` era passato a ruoli invertiti. Due casi con Q si fermano prima di misurare il secondo distacco. La notifica della perdita può arrivare dopo l'azzeramento dello stato. Eclipse parte dal secondo comando di chiusura, includendo il rilascio. `vDarkOtherCheck` e `vDarkBothCheck` passano con questa misura. **R** considera uno scarto di un battito e supera `wMix`.
- **S** copre anche la coda in cui il ruolo è già scaduto. Dopo 35,5 s `vGone` e `vAway` non rispettano i 7,1 s. `wGone` e `wAway` passano con la stessa ricerca per i due ruoli scaduti. Con liste a 2 s `wBothLag` e `wDarkLag` superano invece il limite, dove B5 passa.
- **T** fa invertire presto i ruoli dopo silenzio comune. `xBothLag` e `xDarkOtherLag` passano. `xDarkLag` fallisce con errore di battito a un'età esterna di 29.908 ms. `xDarkLagCheck` passa quando scade prima il timer ordinario. La scadenza interna può anticipare di pochi millisecondi quella esterna. Il nuovo test JVM ricostruisce l'ordine 30.000 e 29.908. Non si deduce l'origine di ogni errore dal solo nome del metodo.
- **U** chiude comunque il contatto rifiutato. Usa il recupero complementare soltanto con errore specifico del battito, silenzio prolungato e ruolo verificato. Allunga l'offerta temporanea dopo `xBothSkew`. `cancelBothSkew` e `cancelDarkLag` passano. Due liste al confine tra ricerche fanno ancora fallire `cancelBothGate` e `cancelDoor`, già verdi su B5.
- **V** riduce l'ascolto esplorativo a 2,5 s, riserva 4,25 s alla prima offerta in silenzio e 28 s all'offerta temporanea dell'altro client. `winBothGate`, `winDoor` e `winBothSkew` passano. In [`winKnown`](known.csv) il primo telefono inizia a cercare, il ponte esce dopo 19 s e il successore già avvisato attende ancora 3 s. Prima lista scaduta, seconda troppo tardi, 7.149 ms. B5 impiega 5.322 ms. **B6c** limita anche questa attesa a 2,5 s, solo dopo il distacco già osservato. `proofKnown` impiega 4.767 ms.

## Controprova a lista lenta

B6c passa i due rientri discriminanti e il cambio appena descritto. Tuttavia, se ogni lista su uno scanner isolato arriva dopo 12 s, **tutte** le ricerche successive al primo turno possono essere troppo corte. `zOver`, scanner 1 di ritorno a 44,5 s, ritardo richiesto 12.250 ms. Ricerca a 64.625, chiusura a 76.625, consegna a 76.900, nessun dial. B5 (`bOver`) riceve invece la lista dopo 12.777 ms e si riunisce in 16.575 ms. Il difetto si riproduce anche a tempo controllato con il solo nuovo test di B6 su B6c.

In B6d le **ricerche periodiche** durano tutte 16 s e le offerte 12 s. Sulla sequenza dello scanner quattro secondi passano dall'offerta alla ricerca. La somma e le pause fra i tentativi restano uguali. Diminuiscono i parametri del ciclo. La prima fase guidata resta invariata. In `proofOver` la ricerca riparte a 60.116 ms, la lista arriva dopo 12.273 ms nella sessione corrente, il trio si riunisce in 29.578 ms. È più lento di B5 per questo particolare rientro. Il tempo aggiuntivo evita l'esclusione indefinita da una sequenza di liste tutte più lente di 12 s e più rapide di 16 s **a parità di calendario e annuncio**. Un elenco a 12,25 s può ancora far superare i 45 s, soprattutto nel primo turno del successore. Nessuna garanzia per latenze arbitrarie.

[Confronto di 11 cicli](align.csv). Gli estremi B6c e B6d sono verificati sui calendari prodotti dal controller. Il resto è sensibilità di modello. Anche aumentando sia l'offerta sia la ricerca a 16 s e lasciando invariate le pause, 7.330 istanti su 65.536 non hanno incontro a latenza nulla dopo perdita simultanea del ponte. B6c e B6d ne hanno zero. Con la stessa modifica e una pausa di 20 s sul successore diminuisce l'attività simulata, ma aumentano i mancati incontri a perdita sfalsata. Portare l'offerta a 14 s e ridurre a 1 s le due pause minime migliora alcuni incroci rispetto a B6d. Occupa di più la radio e introduce una nuova durata.

**Compromesso mantenuto visibile.** Se ambedue i superstiti hanno perso il ponte, sono rimasti separati e ignorano lo scarto fra loro, con scarti da −35 a +35 s a passo 5 s e nessun ritardo si passa da 45.454 mancate occasioni su 911.360 in B6c a 87.483 in B6d. B5 ne ha 332.176, Y 89.002. A 7 s, 451.934 per B6d contro 374.514 per B6c, 510.467 per B5 e 270.589 per Y. Il caso con annuncio stabile della coppia ha priorità in B6d. Anche il [modello a tre](trios.csv) mostra limiti. Un avvio radio non dimostra l'incontro, tanto meno la disponibilità di tre posizioni sul campo. In queste formule sono assenti i costi della formazione del gruppo e i guasti Android.

## Dalla lista lenta all'annuncio perso

**B6d** ha esteso a 16 s la ricerca ricorrente. Si può però rientrare durante un'offerta, perdere un'intera occasione di rilevamento e attendere altri 7 s per la lista. Su un ponte che continua a trasmettere, [Dropout](dropout.patch) registra quale occasione è stata soppressa. La notifica aggiuntiva raggiunge soltanto l'osservatore di prova.

| Scanner 1, ritardo 7 s, una omissione | Ritorno a 42,5 s | Ritorno a 44,5 s |
|---|---:|---:|
| B5 | 39,692 s | 37,198 s |
| Y | 40,115 s | 37,705 s |
| B6d | Nessuna lista | Nessuna lista |
| W | Dial a 44,602 s, solo 2/1/1 | 43,689 s |
| X | 40,740 s | 39,186 s |

Le celle numeriche senza qualifiche sono tempi fino a due compagni autenticati per ciascuno, con prove successive superate. [return.csv](return.csv), suffissi `EdgeLoss` e `Hard`, prefissi `b y t a h`. W usa un ciclo di tre passi uguale per entrambi, con inizio diverso. Dopo un'offerta da 12 s si fanno due ricerche da 16 s. La pausa lunga di 6–8 s tra le due ricerche può ancora portare oltre il limite. Con X, stessa app di **B6e**, si abbrevia quella pausa nei primi due tentativi e si riposa di più solo se l'isolamento prosegue. Con `hBlind`, `hOccult`, `hBudget` e `hIslands` si recuperano anche coppie fuori portata e tre telefoni separati.

**Controprova a 92,5 s.** Il [modello di omissione](omission.csv) lascia in B6e 615.208 istanti scoperti su 8.160.032 a 7 s, con 62.023 casi nei quali B5 consentirebbe almeno una lista. Scelto lo scanner con seed 42. A 92,505 s dal distacco, `uTardy` trova il gruppo del ponte e una seconda offerta locale. L'occasione persa è a 107,357 s. La lista successiva entra in coda a 132,372 s. La scadenza a 137,523 s la trova ancora in transito. Nessun dial e coppia integra. Il banco ferma la prova, quindi qui non si osserva la consegna tardiva. Stesso obiettivo di rientro, stesse condizioni di lista e perdita, `bTardy` e `yTardy` completano in 36,228 e 37,203 s. Il rientro effettivo in `bTardy` è a 93,410 s, sempre dentro la ricerca fra 87 e 103 s. La controprova a tempo controllato fallisce anche a 95 s con seed 99991.

**Z.** Una sola pausa variabile di 4–6 s per ciclo, un secondo fra i cambi di ruolo, senza decidere in base all'età del distacco. `pacedTardy` supera il controllo in 23,335 s. La prima verifica del test dell'ex ponte ha invece superato di due secondi la transizione perché faceva avanzare il tempo di 3 s per includere la vecchia attesa variabile. `labZ0` riproduce il fallimento. `labZ` controlla entrambi i lati della pausa di 1 s e delle finestre di 12 e 16 s. Stesso codice applicativo.

## Due ricerche insieme non si incontrano

Una separazione prima del distacco del ponte può compensare esattamente lo sfasamento di avvio dei due cicli. La controprova usa [Silent](silent.patch). Lo scanner perde il contatto per primo. Il TCP non segnala subito la perdita all'altro client. Dopo 13 s si spegne il ponte. Solo dopo 69 s dal primo distacco i due superstiti tornano a portata. Entrambi usano il seed 3, scelta severa che replica le stesse estrazioni pur lasciando all'app l'elezione iniziale. È il controllo della coppia separata, distinto dal rientro su un annuncio stabile e dalla perdita del ponte con superstiti già vicini.

In `pacedDrift` i due comandi di ricerca sono a 92.347 e 92.364 ms sull'orologio del processo. Le creazioni dei gruppi sono a 109.342 e 109.382 ms. I due telefoni tornano a cercare a 122.348 e 122.384 ms. A 45,001 s dal ripristino della copertura nessuno ha un compagno. Le tre coppie di transizioni in [switches.csv](switches.csv) spiegano il risultato. Sul tempo controllato si arriva a due offerte contemporanee anche 2,5 s dopo la prima.

Sulla stessa prova B5 si riunisce in 22,552 s e Y in 12,747 s. B6e fallisce come Z. In AA si riduce l'offerta del successore, aumentando della stessa quantità la pausa. `phDrift` riesce in 27,748 s e `phJoint` con lista differita su entrambi in 29,436 s. Un solo elenco effettivo dopo 2,002 s. Con gli stessi sorteggi, l'ascolto del successore si protrae oltre l'inizio dell'offerta del superstite. Questo risultato spiega anche la diversa velocità di soluzione. Nel calendario precedente Y in quel punto era già pronta.

## Perché cambiare la durata dell'offerta in AA

La fase di ricerca periodica inizia solo dopo il tentativo guidato. Si mantiene un solo ciclo, con un'offerta e due ricerche da 16 s. Dopo il ruolo di successore l'offerta dura 8 s. Per l'altro client dura 12 s. Il tempo trasferito dall'offerta alla pausa fra le ricerche mantiene uguale la durata complessiva. Il ponte che ha perso due socket verificati comincia con una ricerca da 16 s e usa poi il ciclo da 12 s di offerta. In ogni caso vale la conferma di rilascio, anche se la pausa è interamente trascorsa. Quando è in corso un contatto valido prevalgono le scadenze originali del collegamento.

| Per telefono isolato, in secondi | Prima azione del ciclo | Offerta | Pausa tra ricerche | Altre due pause | Durata teorica |
|---|---|---:|---:|---:|---:|
| Successore | Prima ricerca | 8 | 8–10 | 1 + 1 | 50–52 |
| Altro client | Offerta | 12 | 4–6 | 1 + 1 | 50–52 |

Con i medesimi sorteggi e 13 s di scarto, il primo telefono inizia l'offerta al secondo 96. L'altro continua ad ascoltare fino a 99. Rimane quindi una finestra di 3 s, anche se l'inizio dei due cicli sembrava far coincidere ogni azione. L'elezione è quella dell'ultima coppia interna verificata. I ruoli indicano soltanto quando cercare e quando offrire. Il gruppo, il consenso e i diritti si verificano sempre nel codice preesistente. Nessun leader permanente.

Anche se si perde il primo annuncio disponibile, nel ciclo ideale il tempo che precede la ricerca seguente è al massimo di 36 s. Si sommano una ricerca da 16 s, l'offerta e la pausa variabile che insieme durano 16–18 s, e le due pause da un secondo. La lista dopo altri 7 s lascia nel caso estremo appena 2 s per il resto del lavoro. Non si può promettere quel margine su Android. La richiesta di una seconda occasione non giustifica interpretare un annuncio vecchio come un peer valido.

### Scelte scartate e limiti

- In [reserve.csv](reserve.csv) estendere il ciclo a quattro ricerche può ridurre il tempo attivo a 239,25 s su 300, ma lascia 15.334 mancate occasioni su 65.536 perfino con distacco simultaneo e latenza nulla. Tre ricerche con pause di 5–7 s aumentano l'attività a 255 s e lasciano 3.148 buchi. La posizione iniziale del ciclo conta.
- In [shifts.csv](shifts.csv), `short` è Z. Il ciclo a tre passi evita ogni buco a ritardo nullo per i distacchi simultanei dei 16 seed, ma si sincronizza sotto sfasamento. In [roles.csv](roles.csv) alternare una e due ricerche richiede fino a 20,8125 avvii medi e può richiedere offerte inferiori al ritardo di lista. Il confronto include anche un estremo senza riposo per uno dei due ruoli, escluso dall'implementazione.
- [offers.csv](offers.csv) confronta le durate mantenendo sempre le due ricerche. Sui 16 seed, accorciare l'offerta di 2 s e allungare di 2 s la pausa lascia uno scarto comune a tutti i seed con fallimento dopo il rientro a 69 s. Con 8 s di offerta e 8–10 di pausa si elimina questo gruppo di errori. Il vantaggio ulteriore di scendere a 7 s è piccolo e una lista ritardata di 7 s non starebbe nemmeno nell'offerta ideale.
- L'offerta di 9 s con pausa 7–9 s rimane una scelta vicina. Produce meno incroci mancati con ritardo di 2 o 7 s e due client isolati. A 13 s di scarto e stessi sorteggi rimangono esattamente 2 s di sovrapposizione, insufficienti per una lista a 2 s con scadenza stretta. Con 8 s si ottiene un secondo in più in quel caso, 2,5 s in meno di attività media e 8.115 invece di 9.303 mancate occasioni complessive senza latenza su 911.360. Il beneficio dipende dal tipo di errore.
- Nel [controllo aggiuntivo](contrast.csv) con 64 seed nuovi, a ritardo nullo restano 7 rientri scoperti dopo una perdita simultanea su 1.048.576 combinazioni. Con l'offerta di 9 s il numero scende a zero. Il calcolo a 7 s con un annuncio stabile e una sola omissione non lascia punti scoperti nelle due serie con rilascio immediato. Se ogni rilascio periodico costa almeno 4,5 s, si perdono invece 923.737 istanti sui 16 seed. Anche con questo costo si conserva la copertura nominale della lista a 7 s e 5 s di riserva quando il primo annuncio è disponibile. Le attese di avvio e la conferma reale del gruppo restano fuori da questi calcoli.

## Dallo scarto di due secondi a uno

AA supera i due casi a 13 s. Un rientro subito dopo la conferma di rilascio, con la prima occasione soppressa, lascia però **776 ms** al successore e **901 ms** allo scanner prima dei 45 s. In `phReleaseS` e `phReleaseC` il primo dial è a +43.020 e +43.006 ms. Già con rilascio ideale il [calcolo su tutti i sorteggi](horizon.csv) lascia 2.754 istanti senza i 2 s di riserva voluti dopo una lista a 7 s e una prima omissione.

Una seconda debolezza riguarda l'incontro di due client senza ponte. Si scelgono fra i 64 nuovi seed il successore 10016 e lo scanner 10029. Le prime quattro pause divergono. Se da entrambe le parti si parte appena possibile, i due finiscono per cercarsi contemporaneamente e per offrire quasi nello stesso tempo. Il [banco](later.csv) conferma uno dei sette mancati incontri previsti in AA, senza introdurre artificialmente un ritardo di lista.

- In `phLater` portata ripristinata a 206.502 ms. Sull'orologio comune di [switches.csv](switches.csv) il client C chiude la ricerca a 254.466 ms, B inizia a offrire a 254.592 ms. Lo scarto è 126 ms. Anche C inizia a offrire. Alla scadenza, 45.018 ms senza chiamata. Il test a tempo controllato riproduce le due ricerche sovrapposte.
- Con B6 una sola estrazione fra 0 e 1 s per ciclo limita la deriva. A parità di sorteggi iniziali, `m6Later` osserva il rientro a 206.505 ms. Il client C sta cercando quando B offre a 254.685 ms. Chiama a 254.689 ms. La coppia è completa in 31.545 ms, la prima matrice in 373 ms e la guardia dura 40.016 ms. Otto variazioni controllate. In `bLater` B5 aveva una ricerca già aperta al rientro, impiega solo 837 ms. Anche Y, in `yLater`, è più veloce con 444 ms. Il costo in tempo è reale sul banco.

Per il ciclo periodico B6 vale la tabella di AA con **4–5 s** fra le ricerche dello scanner e **8–9 s** fra quelle del successore. Il ciclo dura 50–51 s. Dopo un'intera occasione persa la ricerca successiva inizia entro 35 s nominali, anche con la pausa più lunga. Con lista dopo 7 s restano nel caso peggiore 3 s nominali per il resto. Perdita della prima occasione e tempo fisso di 5 s dopo la lista lasciano già **414.272** rientri scoperti su 8.160.032 nei 16 seed. In [release.csv](release.csv) con almeno 4,5 s per ogni rilascio successivo al turno guidato, se si perde il primo annuncio bastano i 7 s della lista per scoprire **854.240** rientri anche senza riserva finale. Con primo annuncio disponibile, per gli stessi calendari restano zero vuoti anche riservando 5 s. Nessuna di queste ipotesi misura la batteria o il ritardo reale del sistema operativo.

Il [confronto della durata di offerta](energy.csv) tiene fisse ricerche, sorteggi e durata del ciclo. Riducendo anche l'offerta da 12 a 10 s si risparmiano 5 s di attività su 300. Gli incontri mancati con perdite sfalsate a latenza nulla salgono da 6.579 a 26.959 su 911.360. Ricompaiono 180 combinazioni con almeno 45 istanti consecutivi di mancato incontro. Con 8 s uguali si sale a 74.346 mancate occasioni. Allungando a 15 s si guadagna nell'incontro dei superstiti, ma si aggiungono 7,5 s di attività per telefono e si allunga il periodo in cui C non può vedere il ponte sano. In B6 ha priorità l'annuncio della coppia che rimane collegata.

Nessuna durata assicura l'incontro a qualunque sfasamento. Anche lo scarto costante senza sorteggi (`fixed0`) dà buone medie su alcune griglie ma può mantenere indefinitamente la stessa relazione fra le due offerte. A perdita simultanea e lista dopo 2 s, su tutte le combinazioni dei primi cinque scarti rimangono **3 rientri scoperti su 1.048.576**. Con scarti di perdita da −35 a +35 s e liste a 7 s, il confronto dei 16 seed conta 471.925 mancate occasioni su 911.360. La diversa [prova teorica a tre](trios.csv) non lascia punti scoperti sui 16 seed, anche a 7 s, con ripristino simultaneo della portata reciproca e passaggio immediato dall'incontro al gruppo. Non include il tempo di connessione effettivo.

## Una risposta scaduta mentre è già aperta un'altra ricerca

In `m6Handoff` il ritardo è 7 s. Si segue il cronometro del distacco in [timeline.csv](timeline.csv). La terza ricerca è iniziata a 31.081 ms. C torna a 42.006 ms e una lista viene accodata a 42.014 ms. La terza ricerca termina a 43.068 ms. La quarta inizia a 44.069 ms, dopo la quinta conferma di rilascio, e un'altra lista viene accodata a 44.077 ms.

1. A 49.016 ms viene inoltrata la prima lista. C sta cercando ma quella sessione è già chiusa. Nessun dial.
2. A 51.090 ms viene inoltrata la seconda lista. A 51.093 ms parte l'unico dial, con la coppia sessione e peer osservata nell'elenco corrente.
3. A 52.163 ms si verifica 2/2/2. Seguono la prima matrice nei sei versi in 4.993 ms, otto cambi con un massimo di 5.513 ms, nove controlli dei marker e 40.213 ms di guardia.

Il [controllo delle ricevute](audit.py) ripercorre le aperture e le chiusure e associa in ordine accodamento e consegna degli elenchi, che hanno lo stesso ritardo configurato nella singola prova. Il [banco](../../../experiments/wifi_direct_offline_lab/field50/recovery.dart) verifica direttamente la sessione e il peer senza registrarli nelle ricevute pubbliche. Il controllo si applica anche ai vecchi elenchi che arrivano mentre il telefono è in offerta oppure in pausa.

## Una matrice riuscita non garantisce continuità

Le prime prove includevano compilatori e processi di laboratorio in parallelo su quattro CPU. I rientri hanno orologi propri. Variabilità e congestione sono possibili. I valori qui sotto sono [osservazioni](return.csv), con [fase del blocco](failures.csv). Il carico concorrente è una circostanza comune a diversi casi, senza una registrazione sincronizzata che consenta di attribuirgli la causa di un particolare errore.

| ID | Ultimo successo | Primo esito negativo |
|---|---|---|
| `nEnd` | Rientro a fine terza ricerca. Trio in 22.707 ms, prima matrice in 4.714 ms, otto variazioni con massimo 4.680 ms e nove controlli dei marker. | Quinta guardia, freschezza della coppia fra i due client. Presenza continua. |
| `zLong` | Successore 63 a 206 s, lista a 7 s. Trio in 12.262 ms, prima matrice in 5.361 ms, cinque variazioni con massimo 11.109 ms e sei controlli dei marker. | Stessa guardia. Il massimo di 15.865 ms riguarda i dati ancora validi. |
| `tMiss` | Scanner 3 a 10 s con prima occasione persa. Lista della nuova sessione, trio in 21.058 ms, cinque variazioni con massimo 7.054 ms. | `again6` scade con `BC=sample CB=sample`, ricezioni 52/26/26, presenze 2/2/2 e zero rotazioni. Mancano ancora i due campioni attesi a livello nativo. |

Nelle prime due prove erano passati il controllo continuo della coppia originale e quelli di presenza per le altre due coppie. La quinta guardia conserva ogni fallimento dall'inizio della fase, anche se il valore torna disponibile. Senza la misura del primo istante mancante non si può distinguere in modo retrospettivo un punto assente, troppo vecchio, senza presenza o senza nome. In `tMiss` il contatore delle ricezioni comprende anche messaggi privi di punto. Non dimostra che la posizione attesa sia stata accettata. La prova verifica il campione prima della proiezione e del marker.

### Controprove di freschezza

- `nEndObs` aggiunge la registrazione del primo intervallo senza dato corrente. Il rientro avviene in 22.474 ms e la guardia dura 35.035 ms senza errore.
- `nTrip` introduce una pausa artificiale di 5.100 ms durante la ricezione del client rientrato. Compare una risposta corrente dopo 5.610 ms con età alla fonte di 475 ms e `live=false`. Segue il [primo errore osservato](probes.csv) sulla tratta BA, con nome e presenza ma dato nativo assente. I tre restano collegati, i cinque cambi completi arrivano entro 9.142 ms. Questa volta fallisce la quarta guardia, su una tratta diversa. Con la pausa breve `nTripControl` passa. Anche `bTrip` sulla base B5, con la stessa pausa lunga ma una diversa sequenza di richieste, passa. L'iniezione di un'attesa non garantisce lo stesso ritardo di una risposta ancora attesa.
- La [prova a tempo controllato](boundary.csv) distingue una risposta corrente appena fuori dalla soglia di 5 s da una risposta ormai superata. In B5, B6b e B6 a 4.999 e 5.000 ms il dato corrente resta visibile, a 5.001 e 5.610 ms esce. Ricevere una risposta già superata a 5.610 ms conserva invece il dato in corso. Una nuova misura valida ripristina o aggiorna il punto in tutti i casi. [SharedOutingLink.kt](../../../ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/SharedOutingLink.kt) è identico su B5 e B6.

## Verifiche ai confini del turno finale

`Offer` e `Listen` mantengono gli istanti scelti per la prima revisione. Sul candidato l'offerta del successore con seed 3 termina prima. In [timeline.csv](timeline.csv) si può controllare la nuova transizione senza presupporre che il nome di un test descriva lo stato della radio.

| Prove B6, lista ritardata di 7 s | Cosa cambia | Tempo al trio |
|---|---|---|
| `m6Exit` e `m6Enter` | Rientro a 18.510 e 19.509 ms. Prima sono formati due gruppi privati, dopo il telefono disperso è in ricerca. | 9.253 e 8.741 ms |
| `m6BeforeMid` e `m6AfterMid` | Rientro a 30.512 e 31.506 ms. Appena prima del cambio di ricerca, la prima lista arriva troppo tardi. Appena dopo basta una lista. | 9.014 e 8.344 ms |
| `m6EdgeFit` e `m6EdgeLate` | A 23.875 ms il primo elenco arriva a 30.967 ms e viene usato. A 24.803 ms arriva invece a 31.854 ms, quando è già attiva la ricerca successiva. Viene ignorato. | 8.877 e 14.509 ms |
| `m6Before` e `m6After` | L'altro client torna a 42.505 e 43.541 ms, subito prima o dopo la fine del turno. Primo elenco scaduto solo nel primo caso. | 22.997 e 21.642 ms |

Fra le prove con un'occasione persa, `m6Combined` ricostituisce il trio in 29.218 ms. Le due prove `m6ReleaseS` e `m6ReleaseC` espongono il margine più stretto atteso nel calendario ordinario. Rientro appena confermata la chiusura, seed 99991, prima occasione omessa, lista dopo altri 7 s. Il primo tentativo parte a +42.058 e +42.143 ms. I tre tornano presenti in 43.278 e 43.232 ms. Restano 1.722 e 1.768 ms. Il miglioramento rispetto ad AA è misurabile sul banco, il margine rimane piccolo.

## Una perdita di portata non è sempre una chiusura TCP immediata

- In `m6Full` e `m6FullMirror` il [ponte](ghost.csv) ha ancora due slot al primo tentativo. Il telefono respinto effettua una nuova ricerca dopo il limite di rilevamento dalla perdita originale. La seconda chiamata, con una nuova lista e un solo slot già occupato sul ponte, riesce. Ricomposizione in 33.074 e 33.345 ms, coppia iniziale continua nei due casi. La presenza di un errore nativo in uno slot trattenuto è compatibile con il test. Conta se abbia interrotto l'altra comunicazione.
- In `m6Former` viene a mancare lo stesso ponte. I superstiti si associano in 2.496 ms, con dati reciproci entro 5.273 ms. Al ritorno dell'ex ponte dopo 100 s, elenco ritardato di 7 s, il trio si ricostituisce in altri 10.341 ms, senza interrompere la nuova coppia. In `bFormer` B5 aveva superato il primo passaggio e mancato il secondo, senza alcuna lista in 45 s. [Tempi della coppia](former.csv).
- Con il ponte tolto a 18, 24 o 31,2 s dal primo distacco, i tempi di `m6Skew18`, `m6Skew24` e `m6Skew31` dopo la seconda perdita sono rispettivamente 333, 3.210 e 3.479 ms. A 35,5 s si osservano 4.553 e 4.651 ms nei due ruoli (`m6Gone` e `m6Away`). In `m6Known`, 19.003 ms dall'apertura effettiva della prima ricerca, la coppia si ricostituisce in 4.800 ms con lista consegnata dopo 2.002 ms.
- In `m6Dark` e `m6DarkOther` si ritarda la notifica su un solo client. In `m6DarkBoth` su entrambi. Nel terzo caso il secondo distacco è rilevato a 33.273 ms. **Da quel momento** la coppia si riforma in 329 ms. Sommare anche il tempo di rilevamento per valutare l'interruzione percepita. In `m6Mix` è B a rilevare per primo la perdita del ponte, come nella controprova negativa `vMix2`. La coppia impiega 281 ms. [Notifiche e tempi osservati](blackout.csv).
- Anche un successo può essere più lento. Nascondendo la chiusura, con i due distacchi separati di 20 s e il ritorno dei superstiti dopo 69 s, in `m6Blind` e `m6Occult` si passa da 447 a 26.741 ms invertendo il primo ruolo. A 26 s di scarto e rientro a 27 s, `m6Quiet` impiega 2.174 ms. Lo stesso tentativo era fallito su B6a.

## Due superstiti senza annuncio stabile

Qui A è uscito. All'inizio **nessuna** coppia già collegata aspetta un terzo. B e C devono far coincidere offerta privata e ricerca, e l'offerta deve durare fino al tentativo. Il vincolo aggiuntivo cambia l'esito anche senza toccare la latenza.

In `m6Apart` i due si ritrovano in 25.681 ms dopo 111 s separati. In `m6Islands` i tre si ritrovano in 3.006 ms dopo 75 s separati. In `m6BothSkew` una notifica di distacco è trattenuta su una via fino a chiusura o 40 s, sull'altra fino a 11 s. Si osserva la seconda perdita dopo 32.033 ms, poi la coppia in 6.522 ms su 7.100 disponibili. In [groups.csv](groups.csv) le soglie partono rispettivamente dal rientro e dalla seconda perdita osservata.

Confronto fra due client, seed 3, distacco dello scanner per primo, rientro comune a 69 s. Il ritardo si applica agli elenchi utili su entrambi i telefoni. Tempi in ms dal rientro alla coppia. Tutti i successi includono le verifiche di dati, marker e continuità.

| Scarto fra i distacchi | Ritardo | ID finale | B5 | Y | B6 |
|---|---:|---|---:|---:|---:|
| 13 s | 0 | `m6Drift` | 22.552 | 12.747 | 26.366 |
| 13 s | 2 s | `m6Joint` | 24.671 | 14.402 | 28.350 |
| 11 s | 2 s | `m6Eleven` | Oltre 45 s | 14.497 | Oltre 45 s |

**Perché fallisce l'ultimo caso.** Confrontare [pair_lists.csv](pair_lists.csv) con [switches.csv](switches.csv), sul medesimo orologio. In `m6Eleven` il rientro è a 83.972 ms. B annuncia a 110.112 ms. L'elenco delle 110.116 arriva a 112.122 ms dopo la chiusura locale di C a 111.058 ms. C sta offrendo e non chiama. C riprende a cercare a 121.075 ms, l'elenco delle 121.083 arriva a 123.085 ms **nella stessa sessione di ricerca**. C chiama a 123.091 ms. L'offerta di B era finita a 122.118 ms, 973 ms prima della chiamata. Nessun trasporto. Anche `bEleven` chiama a offerta terminata. In `yEleven` l'offerta è ancora aperta alla chiamata. Accettare una lista locale scaduta non è una soluzione ammissibile.

Ho provato [360 ripartizioni delle pause](neutral.csv) lasciando inalterate le durate di ricerca, offerta e periodo. Con gli stessi sorteggi sui due client, 31 coprono nel modello tutti i 16 casi a 11 s. Nessuna di queste copre tutti i 16 a 13 s. Un'altra opzione è portare l'offerta lunga da 12 a 15 s, togliendo 3 s alla pausa. Copre i quattro scarti 10–13 s in [energy.csv](energy.csv), ma richiede in media altri 7,5 s attivi e allunga fino a 17 s la pausa fra due ricerche nel ciclo di quel client. Non si può dedurre un successo di trasporto dal modello.

## L'offerta più lunga sposta il fallimento

Ho provato [AC](labAC.patch) cambiando una sola durata nel codice del candidato. A 11 s di scarto, `acEleven` conferma la previsione. Anche qui una prima lista è scaduta. Alla seconda la chiamata avviene a 123.143 ms, con l'offerta iniziata a 109.491 ms ancora aperta. La coppia si ricostituisce in **40.102 ms**, con dati nei due versi entro 5.133 ms, sette variazioni e altri 35.196 ms di controllo. A 13 s di scarto `acJoint` passa in 28.455 ms, quasi come B6 con l'offerta da 12 s.

Il vantaggio dipende dal comportamento degli altri due telefoni. Ho ricontrollato il caso principale in cui A e B sono ancora insieme. Qui C è lo scanner, seed 3. La conferma di **ogni** rilascio è ritardata di 4,5 s, le liste di 7 s, senza chiamate forzate. In `SlowLate` si lascia disponibile il primo annuncio. In `SlowSkip` e `SlowCross` si sopprime la prima occasione dopo il rientro. Il tempo indicato termina con due peer autenticati su ogni telefono. Ogni successo include dati, mappa e controllo continuo.

| Rientro dal distacco | Prima occasione | B5 | Y | B6 | AC |
|---|---|---:|---:|---:|---:|
| 104,5 s | Disponibile | 8.902 ms | 8.238 ms | 28.251 ms | Non eseguita |
| 104,5 s | Omessa | Oltre 45 s | Oltre 45 s | Oltre 45 s | 33.140 ms |
| 90,5 s | Omessa | Non eseguita | Non eseguita | 41.735 ms | Oltre 45 s |

Per `m6SlowSkip` il rientro è a 104.521 ms e la lista viene accodata a 144.622 ms. Il completamento teorico più precoce dell'attesa è a 151.622 ms, oltre i 149.521 disponibili. La coppia tiene ma il telefono non può chiamare in tempo. In `acSlowCross` la lista viene accodata a 129.600 ms e la scadenza è a 135.514 ms. Anche qui i 7 s di attesa non entrano. In `m6SlowCross` invece la lista è consegnata a 131.204 ms. [Cronologia dei tentativi](timeline.csv). Il ritardo riguarda la conferma di un rilascio riuscito, non un'autorizzazione a riaprire la radio in assenza di conferma.

A parità di isolamento [il modello con conferme lente](slow_offers.csv) distingue due effetti. Senza omissioni, su 4.080.016 rientri dello scanner e con 5 s di riserva successiva alla lista, zero mancate occasioni su entrambi i calendari. Con un'omissione e nessuna riserva, a conferma in 4,5 s B6 perde 423.120 rientri e AC 760.128. Fra questi ultimi 669.580 sarebbero coperti con B6. In senso opposto AC recupera 332.572 rientri. Questi sono istanti campionati, non frequenze sul campo.

Il vincolo è concreto anche senza sovraccarico del sistema. Con rientro subito dopo la chiusura dell'ultima ricerca, prima opportunità omessa e offerta da 12 s, il tempo fino alla successiva lista può comprendere **tre rilasci da 4,5 s, un'offerta da 12 s, una ricerca da 16 s e 7 s di latenza**. Sono già 48,5 s, prima del collegamento. Le pause si sovrappongono all'attesa di rilascio solo per la durata effettivamente disponibile. Allungare l'offerta a 15 s peggiora questo caso. Per questo e per il costo maggiore ho mantenuto i 12 s nel candidato. Rimangono aperti sia l'incontro dei superstiti con scarto di 11 s sia il rientro con la combinazione avversa a 104,5 s.

**Controllo dell'omissione.** In `Slow` il controllo del contatore dell'annuncio omesso segue la ricomposizione. Se la prova si arresta prima, l'attivazione dello stimolo da sola non ne misura l'istante. Ho ripetuto i due fallimenti usando `SlowDropout`, che registra nel banco l'istante in cui il primo annuncio disponibile viene effettivamente soppresso. In `m6SlowSkipObs` il rientro è a 104.514 ms, l'omissione a 124.281 ms sulla quinta ricerca, la nuova lista a 144.861 ms. In `acSlowCrossObs` il rientro è a 90.559 ms, l'omissione a 90.578 ms sulla quarta ricerca, la nuova lista a 129.762 ms. Entrambe le prove si fermano prima di poter consegnare l'elenco, senza chiamate e con la coppia iniziale intatta. I tempi delle due ripetizioni restano distinti dai primi risultati.

## Con quattro controller bisogna osservare il rifiuto effettivo

**Primo esito da conservare.** In `m6B2` il [banco storico](https://github.com/Arduino89/convoy-mesh/blob/24aa9d1c94c3054aae1ae37830193b5b2af07ebd/experiments/wifi_direct_offline_lab/field50/field_test.dart#L745-L812) si ferma nella nona prova su dieci. Ha funzionato l'ammissione del quarto membro. Dopo `fourAdmitted` manca `fourFull`. Il riepilogo non identifica l'asserzione. L'ultimo ciclo richiesto non è stato eseguito. [Lotto originale](regression.csv) e [punto di arresto](block.csv).

**Riproduzione senza cambiare la condizione.** Nel [banco di osservazione](fourWatch.patch) si registrano solo tempi relativi, contatori e stati. Stesso ordine 021 e flag 11. In [four_watch.csv](four_watch.csv), `m6Watch` attende 12.185 ms. Il client in eccesso chiama, apre il contatto a 7 ms, ne chiede la chiusura a 13 ms e invoca `stopAll` a 17 ms. Alla scadenza il gruppo conserva entrambi gli slot. Sul client respinto ci sono zero presenze e nessun dato, SAS o collegamento. Sullo stesso banco e con la stessa attesa `bWatch` su B5 passa a 69 ms. Il primo stato divergente misurato è il conteggio dei sorteggi, 1 contro 0. Si è riprodotto il blocco del lotto, senza attribuire al riepilogo originale informazioni non registrate.

Il client assente conosceva ancora **tre** membri. Il ponte e i telefoni presenti avevano ammesso il quarto. Dopo il rifiuto di un socket aperto, B5 estrae un nuovo ruolo. B6 può attendere l'intervallo residuo di rilevamento dalla perdita originale e cercare direttamente, come in `m6Full`. Il sorteggio usato dal vecchio test come segnale del rifiuto non avviene. Non è stato aggiunto un sorteggio nell'app per far passare il test.

**Misurazione del requisito.** Nel [prototipo](FourGate.patch) il rifiuto e il rilascio sono confermati sul candidato dopo 54 ms. Il [banco aggiornato](https://github.com/Arduino89/convoy-mesh/commit/e326afdb5f7972ca5381866fd806d858e081f824) controlla anche la risposta nativa di chiusura. Resta il limite di 12 s. Richiede un tentativo con una sola chiamata, richiesta e conferma di apertura, chiusura del contatto, risposta positiva a `stopAll` e radio rilasciata. Ad ogni notifica controlla i partecipanti e i due slot. Sorveglia SAS, dati e presenze sia nel risultato nativo del respinto sia in Dart. Richiede un nuovo dial dopo la liberazione del posto e la ricomposizione entro 45 s. Restano obbligatori i sei versi al completo, i marker, la continuità della coppia e le quattro identità indipendenti.

| Banco finale | Rifiuto e rilascio | Matrice a capacità piena | Nuovo collegamento dopo lo slot libero | Matrice successiva | Sorteggi al rifiuto |
|---|---:|---:|---:|---:|---:|
| `bFourFinal` su B5 | 22 ms | 5.007 ms | 11.193 ms | 4.828 ms | 1 |
| `m6B2R` su B6 | 59 ms | 4.904 ms | 25.417 ms | 4.878 ms | 0 |

[Controlli e tempi](four_gate.csv). Nei due negativi su B5, `bFourMissing` e `bNoAckFinal`, la [variante](FourMissing.patch) nasconde esclusivamente la ricevuta al banco. La risposta all'app è normale. L'ultima prova registra 2 sorteggi e zero conferme osservate. Il nuovo controllo si arresta a 12.012 ms. Chiamata e sorteggio da soli avrebbero soddisfatto la precedente attesa. Le prove sull'effettiva mancata pulizia restano separate (`b2Clean` e `b2Fence`).

Il lotto completo B2 è stato rieseguito sul medesimo albero app del candidato con gli stessi parametri, cambiando solo il banco. Gli altri casi B2 mantengono le precedenti verifiche. La prima bocciatura del lotto al vecchio controllo rimane visibile per la review indipendente.

## Una coppia sana può comunque essere separata dal contratto

[Vedi i rientri `lease`](return.csv), le [transizioni della replica](flow.csv) e [l'integrità](integrity.csv). Stesso successore con seed 3, 295 s di assenza simulata, lista dopo altri 7 s. Si parte da un trio verificato. Il telefono assente non ha premuto Stop e non ha chiesto un nuovo invito. Le prove sono estranee al rinnovo delle vecchie appartenenze.

La prima rotazione è prevista a 300 s per una coppia che conosce un terzo membro. Il tempo è misurato dal controller e la decisione avviene al battito utile. Gli incontri ripetuti possono aumentare la durata. Qui il telefono rientra a 295 s dal distacco e, perfino con una ricerca immediatamente disponibile, l'elenco non può rientrare prima di 302 s. La verifica del tempo sul singolo telefono e la consegna dell'elenco sono indipendenti. La precedente perdita del client e l'inizio della misura sul banco non sono lo stesso istante.

- In `leaseB` e `leaseY` il trio torna visibile entro 45 s, rispettivamente dopo 32.974 e 14.287 ms. In entrambi i casi si chiude la coppia. La verifica fallisce anche se tornano i dati.
- In `leaseN`, prima iterazione B6a, nessuna lista in tempo. Si forma una coppia differente. Alla scadenza si osserva 0/1/1.
- In `leaseM` sul candidato, il trio si riforma in 11.919 ms ma si osservano `kept=false`, `fresh=false`, `pairReleased` e una rotazione. Sull'orologio comune di `flow`, A registra il distacco a 10.257 ms. B e A chiudono il contatto a 311.749 e 311.754 ms. Sono trascorsi 301.492 e 301.497 ms. Le otto successive variazioni riuscite e i nove controlli dei marker non ristabiliscono la continuità perduta.

La [regola di rotazione](../../../ConvoyMeshApp/lib/ledger/shared_outing_controller.dart#L47-L66) è già in B5. Nessun calendario può far pervenire una lista dopo 7 s prima di una chiusura a meno di 7 s dal rientro. Per distinguere l'effetto della regola dal calendario basterebbe un confronto delle stesse due coppie, con la sola decisione di cessione del ruolo diversa e lo stesso istante di distacco, in una copia di prova autorizzata.

La proposta per Cama è verificare separatamente se, con **esattamente tre titoli validi**, una coppia già autenticata e attiva in entrambe le direzioni debba conservare la connessione e l'annuncio privato anche a fine periodo. Si dovrebbe confrontare la regola attuale con questa sola eccezione, mantenendo le scadenze di una sessione silenziosa e il recupero se manca il ponte. La decisione riguarda la rotazione volontaria. Nessuna estensione del diritto a ricevere dati. Servono almeno le due orientazioni a cavallo dei cinque minuti, il distacco fisico del proprietario, due gruppi separati, un quarto membro reale, Stop, ritiro e revoca. Va misurato anche il costo di trattenere il ruolo radio. La proposta è esterna al delta. Restano valide le prove di rotazione esistenti.

## Come distinguere gli altri ostacoli

- Senza una prima condizione verificata il banco non dimostra l'esito del rientro. `nStale` si arresta prima della misura utile. Occorre controllare separatamente disponibilità dell'annuncio privato, continuità, freschezza della coppia e stato del terzo in quella fase. Un'altra prova riuscita non determina quale condizione fosse assente.
- In [`rRead`](block.csv) durante `b5ReadLimit` si osservano revoca, errore nativo in ricezione, chiusura del collegamento e ricostituzione della coppia. La fase a due dopo revoca termina in 11.700 ms ma la guardia ha già registrato la perdita. `rReadCheck` ripete lo stesso caso sullo stesso codice e supera anche `b5ReadStall`. Il controllo `baseRead` supera entrambi in B5. **Una ricostituzione non annulla il blocco originale.**
- In [revoke.kt.in](revoke.kt.in), una richiesta di dati di C, già avviata prima della revoca, arriva dopo. La richiesta è rifiutata. L'esperimento dimostra un meccanismo compatibile con l'errore, non l'identità della richiesta di `rRead`. Una verifica discriminante deve registrare nel solo banco il tipo di operazione respinta e l'ordine relativo a revoca e chiusura, senza contenuto né identità. Il rifiuto resta obbligatorio. Le prove non autorizzano un cambiamento di accesso.

## Ripetizioni in isolamento sui commit intermedi

Rieseguite una alla volta le stesse condizioni su ciascun albero app, con il banco comune, senza altri lotti di prove in parallelo. I nomi con `Clean` distinguono le nuove esecuzioni. Nessuna sostituisce la prima riga del [confronto](compare.csv). Tempo al trio e durata della sorveglianza in ms.

| Prima osservazione | Ripetizione | Trio | Variazioni nei sei versi | Massimo per variazione | Sorveglianza |
|---|---|---:|---:|---:|---:|
| `nEnd` freschezza persa | `nEndClean` | 21.926 | 8 | 4.812 | 39.625 |
| `nStale` arresto prima della misura | `nStaleClean` | 13.555 | 7 | 4.985 | 35.285 |
| `zLong` freschezza persa | `zLongClean` | 11.097 | 7 | 4.830 | 35.104 |
| `tMiss` campione assente al sesto cambio | `tMissClean` | 18.469 | 7 | 4.899 | 35.186 |

`nStaleClean` scarta la lista dopo 7.002 ms e ne usa una della seconda ricerca dopo 7.014 ms. `tMissClean` completa anche la fase che era scaduta. Le chiavi casuali, gli orari delle richieste e il carico dell'host possono cambiare. Il confronto non basta ad attribuire gli errori precedenti al carico. Una seconda prova distinta sul successore, `zCombined`, conferma su B6c il ritorno con prima occasione persa e successiva lista dopo 7 s, in 29.120 ms.

## Quando mancano posizioni dopo il rientro

Alla scadenza di `tMiss` i tre telefoni conservavano i due compagni autenticati. Alla sesta variazione mancavano nella replica i due campioni fra i client. I 52/26/26 frame in ingresso non distinguevano risposte alla richiesta più recente da altre operazioni. Ho ripetuto l'esperimento spostando il costo della ricezione **dopo** il primo controllo di posizioni e marker. Fino a quel momento il ritardo artificiale rimane di 60 ms per ricezione. [Metodo](prove.md) · [Fasi](delays.csv) · [Condizioni mancate](failures.csv).

Scanner, seed 3, rientro a 10 s e lista senza ritardo aggiunto. Per `tMissTrace` e le righe con `MissLoad` o `MissHeavy` si omette la prima occasione. In questa tabella BC e CB indicano i versi fra gli slot locali dei due client del banco. Tempi in ms. Le tre colonne di conteggi riguardano il percorso interno fra i due client, aggregato dopo il cambio del ritardo. Il massimo si riferisce ai tempi di andata e ritorno delle risposte valide.

| ID | App | Ricezione | Trio | Prima matrice | Valide | Massimo | Inutilizzabili | Superate | Ultimo controllo |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `bLoadBase` | B5 | 60 | 948 | 4.642 | 14 | 396 | 0 | 0 | 7 variazioni e continuità |
| `m6LoadBase` | B6 | 60 | 927 | 4.652 | 16 | 355 | 0 | 0 | 8 variazioni e continuità |
| `tMissTrace` | B6d | 60 | 18.335 | 4.680 | 14 | 554 | 0 | 0 | 7 variazioni e continuità |
| `bLoad` | B5 | 260 | 1.044 | 4.578 | 1 | 4.589 | 0 | 2 | again1 BC=sample |
| `m6Load` | B6 | 260 | 1.011 | 4.596 | 1 | 4.044 | 0 | 2 | again1 BC=sample |
| `tLoad` | B6d | 260 | 1.077 | 4.579 | 1 | 4.798 | 1 | 1 | again1 BC=sample |
| `m6MissLoad` | B6 | 260 | 18.111 | 4.657 | 2 | 4.458 | 0 | 1 | again1 CB=sample |
| `tMissLoad` | B6d | 260 | 18.104 | 4.594 | 2 | 3.987 | 0 | 1 | again1 CB=sample |
| `m6MissHeavy` | B6 | 360 | 18.221 | 4.605 | 1 | 980 | 0 | 1 | again1 CB=sample BC=sample |
| `tMissHeavy` | B6d | 360 | 18.092 | 4.631 | 0 | — | 0 | 2 | again1 CB=sample BC=sample |

A 60 ms si superano tutte le fasi. A 260 ms, senza omissione dell'annuncio, **B5 e B6 riproducono lo stesso guasto**. Al primo cambio manca B→C, con 45/24/24 frame entrati, un solo esito interno ancora valido e due risposte superate. Su B6d compare anche una risposta alla richiesta ancora attesa che ha impiegato 5.175 ms. È oltre il limite di 5.000 ms e rimane inutilizzabile. Con un annuncio omesso a 260 ms, sia su B6d sia su B6 manca C→B.

A 360 ms con la stessa omissione, sia `tMissHeavy` sia `m6MissHeavy` perdono **entrambi** i campioni al primo cambio. Si vedono ancora due compagni per telefono, con ingressi 32/18/17 e 32/19/17. In `tMissHeavy` risultano già superate due risposte. In `m6MissHeavy` una è ancora utilizzabile e una è superata. Una terza osservazione, stampata solo durante la chiusura del test dopo il fallimento, rimane fuori dai conteggi.

La prova cambia solo il ritardo dopo la matrice. Si può produrre il sintomo in condizioni di congestione pur avendo completato la riconnessione. È una proprietà del banco con ricezione rallentata per ogni frame. Su un telefono la consegna ha costi e concorrenza diversi. Un messaggio che risponde a una richiesta già superata viene ignorato. Una risposta valida può ancora riferirsi al campione precedente. Non si può attribuire la singola risposta a una variazione dal solo ordine di stampa.

Il fallimento originale `tMiss` era al **sesto** cambio e a 60 ms nominali, senza tempi di risposta registrati. Il meccanismo osservato è compatibile, la causa di quell'esecuzione rimane aperta. Per determinarla alla prossima occorrenza occorre correlare localmente l'ordine del cambio, dell'acquisizione del campione, della richiesta e della risposta per verso, con tempi relativi e senza contenuti. Resta invariata la [regola sui dati correnti](boundary.csv). Forzare la visualizzazione di risposte vecchie comprometterebbe il controllo di freschezza.

## Dieci confronti ripetuti in isolamento

Ho usato [replay.py](replay.py) per ricostruire ogni volta la versione, il banco e il seme +49, una prova alla volta. Le tre versioni cambiano ordine a ogni terna. Tutte le esecuzioni hanno nuovi archivi e processi locali. [Selezione e metodo](prove.md#seconda-serie-isolata) · [Ricevute affiancate](replicas.csv).

La tabella confronta **prima esecuzione → ripetizione**. I numeri sono secondi dal ritorno alla presenza autenticata sui tre controller, con le fasi successive superate. Le descrizioni indicano il primo ostacolo con le soglie originali. Nel sottoinsieme scelto dopo il primo passaggio i risultati iniziali erano B5 0/10, Y 5/10 e B6 10/10. Ripetendo le stesse condizioni ho misurato B5 0/10, Y 6/10 e B6 10/10.

| Caso | B5 | Y | B6 |
|---|---|---|---|
| Six | Nessuna lista → Nessuna lista | Lista scaduta o in attesa → Lista scaduta o in attesa | 16,398 → 16,046 |
| Seven | Nessuna lista → Nessuna lista | Lista scaduta o in attesa → Lista scaduta o in attesa | 17,577 → 17,059 |
| Delay | Nessuna lista → Nessuna lista | Incompleto → 44,962 | 21,153 → 21,112 |
| Early | Nessuna lista → Nessuna lista | 39,158 → 39,121 | 15,395 → 14,993 |
| Mirror | Nessuna lista → Nessuna lista | 36,005 → 35,989 | 12,145 → 12,023 |
| End | Nessuna lista → Nessuna lista | 9,274 → 8,988 | 6,126 → 5,997 |
| Gap | Nessuna lista → Nessuna lista | 32,872 → 32,057 | 1,493 → 1,242 |
| Long | Nessuna lista → Nessuna lista | 7,994 → 7,947 | 22,073 → 22,082 |
| Miss | Nessuna lista → Nessuna lista | Nessuna lista → Nessuna lista | 18,056 → 18,323 |
| After | Nessuna lista → Nessuna lista | Solo tentativo → Incompleto | 21,642 → 21,687 |

Nelle ripetizioni complete del candidato il tempo massimo per il trio è 22,082 s, per la prima matrice 5,029 s e per le 76 variazioni 4,983 s. La durata minima di controllo dopo la prima matrice è 35,028 s. La seconda serie verifica la ripetibilità di casi selezionati su questo banco. Non si può stimare da queste terne la probabilità di recupero su Android.

**`Delay` cambia esito su Y.** La prima volta la chiamata è partita dopo 44.031 ms. Alla verifica dei 45.022 ms erano presenti 2/1/2 compagni. Nella replica la chiamata parte dopo 44.023 ms e la conferma completa arriva dopo 44.962 ms, con **38 ms di margine**. Seguono una prima matrice in 4.635 ms, otto cambi e 39.793 ms di controllo. B6 impiega 21.153 e 21.112 ms per il trio, con oltre 23 s di margine in entrambi i casi. La differenza fra un esito completo e uno incompleto di Y è sensibile al tempo residuo dopo la chiamata. I due tentativi non isolano la causa degli scarti di qualche decina di ms.

**`After` cambia fase di arresto su Y.** In entrambe le esecuzioni fallisce. Con rientro a 43,5 s e lista a 7 s, il primo tentativo parte a 44.840 ms dal rientro e alla verifica i conteggi sono 1/1/0. Nella replica parte a 44.637 ms e alla verifica i conteggi sono 2/1/1. C'è evidenza di autenticazione parziale. Nessuna delle due misure dimostra il trio entro 45 s. Anche un tentativo ammesso da una lista corrente può lasciare troppo poco tempo per completare il collegamento.
