# Dossier sperimentale · dati, protocollo e costi

Le righe v1 e v2 sono relative alla [consegna originale fissata](https://github.com/Arduino89/convoy-mesh/tree/a52b5c2ca0ca031e0b575d6ef9102562f8f5befc/research/project-entropy-evidence-20261215). I percorsi del prodotto sono quelli dell'[audit](AUDIT.md). Tutti i dati dei nuovi test sono sintetici. Le dimensioni riguardano il flusso applicativo. Sono esclusi IP, TCP, ACK TCP, 802.11, ritrasmissioni e traffico di discovery. I risparmi sono 100 × (1 − candidato / riferimento), sempre entro lo stesso perimetro.

## 1. Controllo degli originali

[replay.py](replay.py) vincola il digest del manifest, controlla tutti i file e confronta i membri decompressi. I tre programmi originali girano su copie temporanee senza riutilizzare i CSV di uscita. [Trascrizione](results/replay.txt). I conteggi nei due casi guida si riproducono. I tempi dipendono dall'host, le firme DER dalle chiavi e dalla codifica a lunghezza variabile. Non si può richiedere identità di tutti i CSV a ogni esecuzione. Ricalcolando l'ablazione sugli input archiviati si ottiene esattamente il CSV originale.

| Caso | Originale P9 → Gemini | Risparmio aritmetico | Cosa si è verificato |
|---|---:|---:|---|
| H1, tre autori × 360, stato uguale | 5 400 → 105 B | 98,06% | Budget di controllo a dizionario già condiviso |
| H2, sei × 360, coda mancante di 180 ciascuno | 292 068 → 9 295 B | 96,8175% | Calcolo di modello, non serializzazione di tutta la sessione |
| H3, dieci × 512, 768 assenti | 470 080 → 43 792 B | 90,68% | Modello a blocchi completi e bitmap da 512 bit |
| Live firmato, camminata | 1 388 504 → 717 945 B | 48,2936% | Somma di dimensioni assegnate, con semantica SAME da provare |

In v1/benchmark/protocol_sim.py 663–810, H2 usa un blocco pedonale iniziale da 265 B e scala linearmente quasi tutto il costo. Il risultato è round(36 × 265 × (0,15 + 0,85 × 180/192)) + 147 + 5 × 23 = 9 295. La firma e le intestazioni non si riducono con l'ultimo blocco. Le 36 pagine da creare ex novo non sono i 42 blocchi originali che contengono i nuovi punti. La coda parte a metà della pagina 161–192. Per autore cinque pagine sono intatte, sette coinvolte, l'ultima ha otto punti. Su 72 pagine sono 30 + 42. Il confronto v2/benchmark_v2_wifi_first/verify_v1_ablation.py 57–106 assume 18 pulite + 36 da riparare e dimensioni medie. Anche il programma v1 arrotonda e usa inventari pieni. L'etichetta DER 74 B non descrive ogni record osservato.

Il percorso di ablazione pubblicato è 292 068 → 216 954 → 127 450 → 49 294 → 26 614 → 9 295. Nel suo ordine, su 282 773 B rimossi, 75 114 derivano dal framing, 89 504 dalla riconciliazione (31,65%), 78 156 da firme/intestazioni, 22 680 dalla struttura e **17 319 dall'ultimo passo predittore più Rice (6,12%)**. Gli effetti interagiscono. Non si può attribuire il 96,8% a Rice né assumere che il 31,65% sia universale. La variante C9 da 7 182 B quantizza prima di firmare, può trasformare 15 001 ms in 15 000 ms e cambia le coordinate. Fuori dalla classe lossless.

## 2. Replica indipendente del conteggio

[entropy.py](entropy.py) usa il codec recuperato, verifica i campi e riconta separatamente i bit. Per gli scenari di rete usa dieci semi 20261215–20261224. La stessa traiettoria è replicata per autore in ciascun seme. Si varia la geometria dei punti e dei buchi, senza campionare dieci gruppi umani indipendenti. [Tutti i casi](results/sync.csv).

Per un messaggio chiaro di m byte, il modello P9 è 4 ceil((m+17)/3)+1, la sostituzione binaria m+19. Per pagina si contano 74 e 1 byte chiari, poi, se diversa, 34+36n, 34+36k, 34+115k e 3 con n elementi nella pagina e k mancanti. DER nominale 71 B. Il costo candidato usa 21+21N per il vettore, eventuale mappa 21+N(4+ceil(L/8)), 23 B ogni otto blocchi e, a stato uguale, risposta da 21. Si suppone mittente completo, diritti su tutto il blocco, un verso logico di trasferimento con i suoi controlli. Esclusi handshake, inventario inverso, dizionario iniziale, collisioni di versione, divergenza di policy, migrazione e recuperi di errore. Un digest del sottoinsieme corretto è indispensabile. La lunghezza effettiva del protocollo finale resta da misurare.

| Scenario | P9 nominale B | Ricomposizione da parte dell'autore B | Inoltro di blocchi originali B | Risparmio medio in inoltro |
|---|---:|---:|---:|---:|
| H1 | 5 400 | 105 | 105 | 98,06% |
| H2 | 295 800 | 9 502–9 754 | 10 803–10 965 | 96,317% |
| H3 | 460 560–462 360 | 9 592–9 843 | 43 852–44 832 | 90,386% |
| Un buco per autore su 360 | 22 656 | 1 223 | 2 079–2 139 | 90,70% |
| Un solo punto per ciascuno di sei autori | 3 828 | 908 | 908 | 76,28% |

H2 scende già a 222 018 B con il solo framing e a 126 370 B con inventario ottimistico e record ancora firmati individualmente. H3 tocca 159–160 blocchi. Il valore più piccolo presuppone che l'autore sia presente e possa produrre nuove attestazioni. Un intermediario offline non dispone di tale facoltà. Il numero di blocchi è rilevante anche se i buchi sono pochi. Dove mancano i blocchi di origine serve P9. La disponibilità delle prove di inclusione parziale non è assunta.

**Controllo sul codice dell'app.** [jvm.txt](results/jvm.txt) è una misura dei frame reali generati su host, con conteggio della trasformazione Base64 e LF del controller. H2 con sei autori, portatore distinto e destinatario, apertura completa e due direzioni ha trasferito 1 080 record, 398 frame, 226 454 B binari e 302 762 B testuali. Riapertura a parità di contenuto, zero DATA in entrambi i casi, 6 686 B con cursore caldo e 22 886 B dopo riavvio a freddo. I 105 B di H1 non includono questo perimetro. Una prova di equivalenza di sessione dovrà misurare tutto il ciclo anche per P10. Non dividere i byte sintetici di un solo verso per i byte osservati di due versi.

## 3. Rice, predizione e dominio rappresentabile

Per il residuo intero x usare z = 2|x| − [x<0]. Per un parametro k, q = z >> k. Il costo per simbolo è q+1+k se q<24, altrimenti 25+6+max(1,bit_length(z)). Si minimizza la somma sulle scelte rappresentabili con b bit, includendo i b bit di segnalazione per colonna attiva. Le colonne id e segmento possono essere implicite. Nel modello C7 si parte da 143 bit di base e flag, si arrotonda a byte una volta per blocco. v1/benchmark/codecs_point_and_batch.py 130–185,697–735,944–968,1124–1244. **960 vettori** confrontati, compresi zero, escape e valori grandi, costo e decodifica esatti. Un flusso troncato viene respinto. Questo è un controllo del codice testato, non una dimostrazione di ottimalità statistica.

| Scenario | Punti | C7 intero B | Delta semplice + Rice, budget B | Delta + varint C6 B | rANS C8 B |
|---|---:|---:|---:|---:|---:|
| Cammino | 605 | 5 141 | 5 153 | 7 102 | 5 452 |
| Curve | 350 | 2 925 | 2 935 | 4 089 | 3 144 |
| Arresti | 181 | 1 541 | 1 615 | 2 180 | 1 651 |
| GPS rumoroso | 239 | 2 404 | 2 390 | 3 098 | 2 561 |
| Sosta, campioni live per mancanza di vertici | 360 | 2 155 | 2 155 | 3 627 | 2 426 |

[Dettaglio](results/codec.csv), comprese due sollecitazioni non pedonali. Uguaglianza dei sei campi in ogni round trip C7 della tabella, zero stime. Sul cammino 8 × 5141/605 = 67,98 bit/punto. L'involucro effettivo da sottrarre è 102 B per blocco (19 + 3 + 16 + 64), quindi 3 203 B di corpo su 19 blocchi. Sottrarne 99 produce 3 260 B. Tutti i 19 blocchi superano 255 B, il massimo è 279 B. Il vantaggio del predittore rispetto al primo ordine è 12 B sull'intera camminata e si inverte col rumore. Prima scelta per un esperimento di portabilità è primo ordine intero + Rice, con varint come controllo e limite superiore di costo. Il budget D1 riusa la stessa busta e la stessa scelta esaustiva, manca un secondo decoder D1. Se si conserva il predittore specificare divisioni con segno, arrotondamento, scala della longitudine, computazione deterministica tra JVM e Dart e reset ai cambi di segmento.

**Blocco di correttezza, alto.** K/SharedOutingReplica.kt 9–42,432–435 e [checks.json](results/checks.json). C7 non conserva tutto il dominio P9. Il singolo id 65 536, il segmento 256, il tempo 2^44 ms e l'accuratezza 1 024 dm causano errore di codifica o di uguaglianza. Sono controesempi di formato, non affermazioni sulla frequenza di questi valori sul sentiero. Conservare il dominio completo, comprese prenotazioni dopo riavvio, o tornare a P9 prima di emettere un blocco non codificabile. Nessun troncamento silenzioso.

## 4. Autenticità e visibilità selettiva

**Difetto grave nel prototipo**, v1/benchmark/codecs_point_and_batch.py 613–688. La costruzione salata e la ricostruzione di un suffisso definiscono diversamente le foglie di riempimento. Per ogni lunghezza n da 1 a 32 e inizio da 0 a n−1, 528 casi validi. Passano i 63 casi con n potenza di due, **465 radici discordano**. Esempio minimo n=3 con suffisso valido. A n=32 le 32 alterazioni di foglia sono respinte. Anche il cambio di scope fallisce correttamente. Il difetto riguarda il percorso parziale. Non invalida i confronti dei blocchi completi e non dimostra accettazione di un falso nel prodotto.

In un blocco 225–256 con floor 251, l'indice zero-based è 26. Occorrono sei sali da 16 B e tre fratelli da 32 B, cioè 192 B di materiale di prova esclusi dati, framing e firma. Massimo osservato per suffisso proprio di un blocco pieno 528 B. La costante 224 B di H4 non è un limite. Il codice usa derivazioni per foglia, la descrizione di una delega gerarchica GGM non è verificata dal solo test. Non trasmettere il seme completo per una vista parziale né un'ancora di predizione pre-floor. Per la prima fase consentire esclusivamente blocchi integralmente ammessi e attestati all'origine. Conservare le attestazioni P9 per i confini. Non trasformare vecchie firme in una nuova firma del portatore. Il costo temporaneo di doppio formato, indici e revoche va misurato.

Prima del nuovo wire fissare versione, uscita, autore, incarnazione, numero/ordine, intervallo, indice di foglia e separazione dei tipi negli input canonici verificati. Verificare anche la politica corrente del destinatario al commit. Validare lunghezze e limiti prima di allocare, al più 32 punti e tetto del frame corrente, numeri canonici, reset per blocco, rifiuto di dati extra, proof errata o incompleta, overflow, campo fuori dominio, ripetizioni discordanti e cambio di sessione. Niente scritture parziali. Rinegoziazione autenticata tra versioni, senza riduzione implicita dei diritti o dell'autenticità. Revisione indipendente obbligatoria. Live-AEAD resta escluso.

## 5. Riconciliazione distribuita

Un prefisso contiguo e gli ultimi 64 bit non localizzano tutti i buchi. In 1…512, togliere {2,79} oppure {2,300} lascia gli stessi estremi e la stessa coda. Un digest segnala disparità ma non dice quali record richiedere. Per distinguere in un solo messaggio tutti gli insiemi di 77 assenze su 512 posizioni servono almeno ceil(log₂ C(512,77)) = 309 bit, anche a numerosità nota. Solo sulle prime 448 servono già 293 bit. Questa è una distinzione di insiemi, indipendente dalla proprietà del digest. L'identificatore a 16 bit del vettore va esteso. Il codice conta 21+21N, non i 4+5N riportati nel testo v2 intorno alla riga 228.

Proposta minima sulla replica corrente, in ordine di costo.

1. Negoziare una vista comune per uscita, incarnazione, autore, direzione, generazione dei diritti ed eventuale floor. Non pubblicizzare l'inventario nascosto. Un checkpoint persistito rappresenta solo dati effettivamente committati.
2. Confrontare il digest della vista intera. A parità rispondere una volta. Con append dimostrato e nessuna divergenza precedente usare intervalli. In caso di incertezza confrontare pagine delimitate, scegliendo in base ai byte effettivi tra bitmap, intervalli o id delta ordinati. Trattare una variante dello stesso id con contenuto diverso come conflitto da risolvere con l'inventario P9. Non basta il bitmap delle presenze.
3. Trasferire solo record autorizzati, ACK dopo commit, deduplicare per origine e variante, ripetere sul cambio di vista, verificare digest finale in entrambe le direzioni. Cursore scaduto, errore, partizione o variazione dei diritti riaprono il confronto esatto. I buchi strutturali non generano richieste infinite. Nessun riempimento geometrico.

[60 casi con confronto insiemistico](results/sets.csv), ricezione fuori ordine, duplicati, floor, riavvio simulato e ACK perso. In un universo denso di 512 posizioni bastano 64 B di bitmap, contro 1 740 B di id espliciti per 435 presenti. Con 1 000 record effettivi su un milione di id e 150 assenti la bitmap può costare 125 000 B, contro circa 1 600 B di delta. Segmentare prima di allocare. I test su insiemi assumono visibilità già calcolata e identificatori univoci. Le autorizzazioni e il caso reale di ripresa sono controllati separatamente sulla JVM. Per ora evitare strutture probabilistiche che richiedono comunque fallback esatto.

## 6. Live firmato

v1/benchmark/protocol_sim.py 481–570 applica un fattore medio 1,33 e dimensioni fisse. Nella stella a tre, per tipo di messaggio e tick ci sono quattro attraversamenti diretti e quattro della coppia incapsulata, due per verso. Per 719 tick si contano 11 504 frame di richiesta e risposta. Con lunghezze P9 22,141,44,163 e DER nominale 71 B, si ottengono 719 × 4 × somma(4 ceil(lunghezza/3)+1) = 1 449 504 B. [Misura JVM](results/jvm.txt) 1 449 408 B su sei direzioni, supporti freschi e collegamenti già aperti. Il numero di frame coincide.

Con 63 SAME e 656 nuovi aggiornamenti, applicando le ipotesi Gemini agli attraversamenti esatti, 719×8×24 + 8×(63×28 + 656×95) + 719×8×19 = 760 008 B, −47,568%. La dimensione SAME da 28 B non può contenere da sola una nuova firma P1363 da 64 B. L'eredità della posizione firmata non attesta un nuovo supporto.

[Prova alternativa Astra](results/live.csv). Si serializza una direzione con delta interi, reset ogni dodici campioni, firma di ogni nuova tupla sintetica, verifica e decodifica, poi si espande per gli attraversamenti e si stimano richieste, framing e tunnel. 867 336 B (−40,163%) in cammino, 429 720 su 725 760 B (−40,79%) in sosta. Le varint troncate, sovralunghe, ridondanti e con coda sono respinte. È un budget sperimentale con identificatore sintetico, età zero, base ricevuta e supporto a ogni tick. Non implementa l'intero vincolo historyId, perdita di base, tempo della coordinata distinto dal sostegno o integrazione sul canale Android. I byte aggiuntivi di tali vincoli possono peggiorare il risultato. Il 45% di v2 rimane da dimostrare a semantica equivalente.

[policy.py](policy.py) è un oracolo separato della semantica proposta. Presenza, storico e SAME senza sostegno nuovo non rinnovano la scadenza. La coordinata può avere un tempo precedente al supporto GNSS realmente accettato. Si confrontano differenze locali monotone, età all'origine + intero RTT ≤ 30 000 ms e RTT ≤ 5 000 ms. Richiesti base, sessione, id autorizzato, sequenza, controllo di moto e nuovo sostegno. Dopo ripartenza o perdita di base serve FULL. Esito in [policy.json](results/policy.json), 42 aggiornamenti negativi su tre offset senza spostare la scadenza, compresi perdita GPS, ritorno da boot, replay e dati indiretti. Il test assume il giudizio del filtro GNSS e un canale già autenticato. Non è verifica del sensore né un nuovo protocollo approvato.

## 7. Controllo di scala e tempi

[SharedOutingLoadProbe originale](https://github.com/Arduino89/convoy-mesh/blob/1d4a133ff78d30de6447846268f034ed77819a48/ConvoyMeshApp/android/app/src/test/kotlin/com/example/convoy_mesh/SharedOutingLoadProbe.kt), [esito completo](results/load.txt). JVM Temurin 17 su host condiviso, un processo con archivio volatile. Venti autori × 5 760 misure = 115 200 nel collettore, di cui 109 440 da altri dispositivi, 3 420 lotti e 12 585 472 B di soli record serializzati. Tempo osservato 250,112 s. La verifica di cardinalità è superata anche a 3 e 15 autori. Non confrontare questo tempo direttamente con una singola operazione di verifica. Il cronometro include cattura, firme, ricezione, controlli, serializzazione e visite della replica, con altre attività sull'host. Il riferimento storico di 136 s usato dal gate v1 non è una costante riproducibile su un'altra macchina.

Il passaggio da 109 440 verifiche individuali a 3 420 verifiche di radice consentirebbe un rapporto di 32 a 1 solo sul conteggio delle operazioni a blocchi pieni. Per un guadagno end-to-end di 15×, nel caso ideale in cui la sola parte accelerabile diventi 32 volte più rapida e il resto invariato, deve valere (1−f)+f/32 ≤ 1/15, ovvero f ≥ 96,34%. Anche questo è ottimistico perché esclude i nuovi costi per albero, decodifica e policy. Il probe non contiene la replica P10, quindi nessun PASS su latenza, memoria o velocità P10. Misurare separatamente con lo stesso carico e JVM dedicata prima di una decisione sulla CPU.
