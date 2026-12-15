# Outdoor +46 · Dal quarto telefono in poi

[Addendum Jarvis](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7709442895) · [contratto paritetico](https://github.com/Arduino89/convoy-mesh/issues/2#issuecomment-7529737026) · [app 7ba7cfd](https://github.com/Arduino89/convoy-mesh/commit/7ba7cfd19ae0332e529587647c6208ece6fb6db0)

**Decisione proposta.** Conservare la +46 come controllo a tre. Provare per prima l’equità degli incontri a capacità invariata. Per avere quattro persone contemporaneamente aggiornate serve anche verificare se i telefoni reggono un terzo client. Provare quel solo incremento in un secondo confronto isolato, subordinato alla capacità reale. Evitare sia il semplice taglio dei timer sia una generalizzazione immediata a venti socket. Nessuna modifica produttiva in questo checkpoint.

## Cosa succede oggi

Il limite di due client è nell’app. Il controller rifiuta il terzo in ingresso prima della chiamata nativa. SharedOutingRoom ha due slot, un solo canale interno e sceglie la destinazione con 1 meno lo slot. Non basta cambiare una costante. Se ci sono quattro membri ammessi, anche con due peer autenticati la condizione present < members−1 resta vera. La coppia o terna può cedere dopo 180 s inattiva o 300 s occupata, fino a 720/1200 s per incontri ripetuti. Il sorteggio dei ruoli e il primo indizio compatibile non prenotano un posto per l’escluso.

**Prova sul controller effettivo.** Flutter, 11/11 test nel file shared_outing_controller_test.dart. Con quattro membri simulati e due socket TCP reali su loopback, tre ingressi extra consecutivi con primo frame della forma corretta ricevono EOF. I due socket originali rispondono ancora, senza rilascio del gruppo. Dopo l’uscita di uno il posto viene riusato. Ripetuto il controllo a tre. Radio, autorizzazione e MethodChannel simulati. Il test non prova che Android accetti un quarto dispositivo nel gruppo radio. Riutilizzate le [prove crittografiche, di revoca e di replica +46](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7708953288). SharedOutingLoadProbe misura ricezione da venti autori su un collettore, senza contesa o pianificazione dei contatti.

**Controesempio senza guasti.** Quattro telefoni, stessi tre sempre primi (`sticky`). Dopo un’ora un telefono non ha ricevuto alcun live, 6 delle 12 direzioni non sono mai servite e mancano 2.016 copie su 4.032 attese. Il p95 degli intervalli osservati è comunque 5 s. Anche con scelta casuale (`p9`) in due semi su tre restano 2 direzioni mai servite nei primi 20 min. Sono traiettorie possibili del modello, non frequenze attese sul campo.

## Confronto con interruzioni

[300 esecuzioni complete](scalability-runs.csv) con e senza guasti. Qui solo quelle con guasti. Copertura media sui tre semi, altre colonne al peggior valore fra i tre. Una direzione è un autore verso un ricevente. Primo e intervallo massimi considerano solo campioni osservati. Il silenzio include anche i bordi. Tempi in secondi. Il recupero storico parte dalla fine della produzione. Una croce indica residui dopo altri 40 min.

|Telefoni|Politica|Copertura %|Mai servite a 20 min|Primo max|Età p95|Silenzio max|Recupero storico|Rotazioni in 1 h|
|---:|:---|---:|---:|---:|---:|---:|---:|---:|
|3|p9|92.5|0|15|15|135|0|0|
|3|fast|91.8|0|15|15|135|0|3|
|3|plan3|91.0|0|15|30|135|0|2|
|4|p9|50.9|0|475|695|990|1005|14|
|4|fast|40.1|0|225|395|585|305|59|
|4|plan3|35.3|0|135|155|315|80|58|
|4|plan4|91.1|0|15|30|135|0|2|
|6|p9|36.9|10|325|770|1200|×|29|
|6|fast|29.0|4|535|750|1200|×|117|
|6|plan3|28.8|0|195|250|600|25|117|
|6|plan4|33.0|0|135|255|840|80|114|
|6|plan6|94.3|0|15|0|135|15|0|
|10|p9|19.4|34|1095|740|1200|955|46|
|10|fast|15.5|0|1155|650|1155|230|176|
|10|plan3|14.6|0|375|340|740|200|176|
|10|plan4|21.3|0|315|265|635|140|174|
|10|plan6|33.7|0|195|170|635|85|116|
|20|p9|9.5|252|1155|730|1200|810|109|
|20|fast|7.4|68|1180|765|1200|505|410|
|20|plan3|7.4|4|855|625|1200|155|412|
|20|plan4|11.7|0|1155|475|1155|100|294|
|20|plan6|17.9|0|435|340|795|140|234|

### Lettura per la decisione

- A quattro, `plan3` sacrifica copertura media rispetto a `p9`, ma alza la copertura della direzione peggiore dal 14,3% al 24,5%. Il p95 degli intervalli passa da 5 a 80 s, il massimo da 370 a 320 s. Senza guasti, `plan3` arriva al primo fix di tutte le coppie entro 135 s, con intervallo massimo 140 s. Una soluzione di equità da sola resta insufficiente per un live continuo.
- Dopo perdita del proprietario, a quattro, nel caso peggiore `plan3` richiede 95 s perché tutti i superstiti abbiano di nuovo almeno un contatto e 155 s perché si ritrovino insieme, contro 15/15 s per `p9`. Il rientro dell’ultimo isolato richiede al massimo 15 s contro 135 s. A venti `plan3` dà 35/695 s. Con `plan6` la riunione di tutti gli ex client può mancare entro l’ora benché tornino a comunicare. Perdere il proprietario deve interrompere l’attesa del prossimo turno.
- A sei, `fast` lascia fino a 4 direzioni scoperte e 1.188 copie mancanti a un’ora. `plan3` chiude entrambi i deficit con lo stesso massimo di 117 rotazioni. A venti `p9` può finire con zero copie mancanti e **110 direzioni senza live**. Lo storico non misura la presenza.
- A venti, raddoppiare il turno a 120 s (`long3`) riduce le rotazioni massime da 412 a 201 ma porta le direzioni mai servite a 20 min da 4 a 52. Con 30 s di aggancio (`slow3`) la copertura media scende dal 7,4% al 4,1%. Ridurre il budget a una pagina (`thin3`) allunga il recupero da 155 a 695 s. Con soli due posti (`plan2`) la copertura è 3,9%, 24 direzioni possono mancare a 20 min. Il modello riserva il live per costruzione, quindi non stima la contesa CPU o TCP con le pagine.

### Costo e limite fisico da misurare

A parità di contatto, con k telefoni in un gruppo, ogni tick usa k(k−1) scambi direzionali, di cui (k−1)(k−2) interni a due attraversamenti. A 3/4/6 telefoni risultano 3/6/15 sessioni logiche e 8/18/50 attraversamenti richiesta-risposta. A venti simultanei sarebbero 190 sessioni e 722 attraversamenti. L’aumento pesa soprattutto sul proprietario temporaneo. Con gruppi disgiunti di capienza k la quota di direzioni simultanee è al massimo (k−1)/(n−1), anche prima di contare attese e resti. A venti con tre posti è al più 10,53%. L’inoltro dello storico non supera questo limite per il live verificato con richiesta e risposta entro 5 s.

A quattro con interruzioni i volumi medi live/dati in MB decimali per ora aggregati su tutti i collegamenti sono 0,99/0,86 per `p9`, 0,76/0,80 per `plan3`, 2,34/0,76 per `plan4`. A venti `plan3` e `plan6` passano da 4,94/21,40 a 16,10/31,84. La scelta più ampia riduce le rotazioni ma aumenta il traffico. Una stima energetica richiede almeno costi misurati di formazione, permanenza radio, byte e verifica crittografica per ruolo. Rotazioni, avvii e byte sono indicatori separati. Nessuna conversione giustificata in mAh.

## Adozione proposta e criteri da sottoporre a Jarvis

1. **Conservare il collegamento completo.** Eseguire il [collaudo +46 a tre](README.md#collaudo-fisico-dopo-i-gate) dopo i normali gate. Aggiungere una quarta identità già ammessa e ripetere scambiando proprietario e modello di telefono. Distinguere mancata associazione Android, mancato socket, rifiuto applicativo, autenticazione e primo fix. Mai dedurre la capienza dal solo numero di membri o da un singolo timeout.
2. **Primo prototipo isolato a tre posti.** Riutilizzare i contatti P9. Quando il gruppo è incompleto, preferire incontri trascurati rispetto alla ripetizione della stessa coppia. Provare una sequenza riproducibile con roster autorizzato canonico e ordine derivato dal segreto di uscita, senza pubblicare ID o nomi. Ruoli solo temporanei. Usare il calendario come preferenza, con attesa limitata e ritorno alla scoperta casuale su roster divergente, clock incerto o mancato incontro. Riformazione immediata alla perdita del proprietario, con backoff P9. Non espellere un membro su richiesta non autenticata. L’accordo effettivo sui turni, lo scarto degli orologi e la possibilità di selezionare un gruppo con indizio condiviso restano da provare. Nessuna nuova autorità temporale.
3. **Se gli OEM lo consentono, confronto isolato a quattro posti.** Provare un solo client aggiuntivo. Serve associare ciascun canale interno a entrambi gli endpoint autenticati e alla generazione, mantenere limiti per peer, impedire ricorsione, scartare frame tardivi e provare revoca durante sostituzione. Se il terzo client non entra, mantenere i due già verificati e tornare al profilo a tre o a coppie. Senza questa evidenza non espandere a sei. Inoltro live differito escluso dalla proposta minima. Una firma del punto non dimostra l’età al ricevente dopo una partizione. Restano necessari pulse end-to-end, RTT, firma, consenso, floor e revoca. Nessun recupero storico diventa live.
4. **Criteri proposti per l’esperimento, non SLA.** Tre prove da 20 min per configurazione. A tre nessuna rotazione a gruppo completo e nessuna interruzione causata da un tentativo extra lato app. A quattro senza guasti, con GPS fresco e consensi, 12/12 direzioni entro 180 s e nessun silenzio oltre 180 s. Per qualificare il live continuo richiedere separatamente almeno 90% dei tick serviti per direzione e p95 dell’intervallo entro 10 s. Dopo spegnimento del proprietario, superstiti di nuovo serviti entro 120 s senza creatore o nuova uscita. Verificare anche rientro, schermo spento e Stop. Con 96 punti iniziali e 240 nuovi per autore, zero copie autorizzate mancanti dopo 10 min di contatti stabili successivi, zero duplicati, attribuzioni errate o dati oltre i diritti. Provare anche diniego, ritiro e revoca. A 6/10/20 confrontare peggiore direzione e copie mancanti prima di estendere l’obiettivo. Registrare batteria e temperatura solo a servizio confrontabile. Nessun nuovo invio cloud.

## Riproduzione e limiti del modello

Dalla radice del repository con Python 3.12 e Flutter già predisposto:

```sh
(cd ConvoyMeshApp && flutter test --no-pub test/shared_outing_controller_test.dart)
cd experiments/wifi_direct_offline_lab
python3 scalability.py --out /tmp/convoy-runs.csv --pairs /tmp/convoy-pairs.csv
cmp scalability-runs.csv /tmp/convoy-runs.csv
sha256sum /tmp/convoy-pairs.csv
```

[Fixture](scalability.py) senza dipendenze. SHA-256 dettagli `5abbd05dcc68f43675cae61412e975cc9c88d8ff96bc9c21204f881cd85bf763`. 5 dimensioni × 10 casi × 3 semi (0,1,2) × 2 condizioni. Le 31.080 righe direzionali sono rigenerabili. Riscontro indipendente degli aggregati per numero di direzioni, assenze di servizio, silenzi massimi, copertura e residui. Semi di confronto, non intervalli di confidenza.

- Un’ora sintetica a tick di 5 s. Tutti ammessi, inoltro consentito, GPS sempre fresco. Nei primi 1.200 s ogni autore produce un punto per tick anche isolato. Poi solo live e recupero. Con guasti, telefono 1 assente 25 s a 210/660/1020 s, primo proprietario attivo da 460 s in poi assente 60 s e ultimo telefono isolato fra 780 e 900 s. Gruppi disgiunti in parallelo, una sola radio per telefono. Un proprietario perso scioglie il suo gruppo. Un client perso può lasciare il gruppo operativo. Il modello presume successo di ogni formazione proposta dopo 10 s più un tick per il primo fix, salvo interruzione. Nessuna simulazione del firmware, di DNS-SD, backoff reale, conflitti, RTT, jitter o throttling Android.
- `p9` approssima la +46 scegliendo a caso fra i liberi e usando la prima scadenza del gruppo, con ripetizioni ×1/2/4. Durante produzione continua si assume occupato, dopo allineamento dei prefissi si valuta l’inattività al tick. `sticky` fissa l’ordine come caso avverso. `fast` rimescola i liberi ogni 60 s di gruppo incompleto. `planK` genera lo stesso calendario teorico su tutti i telefoni, privilegiando la coppia pianificata meno di recente e completando il gruppo con lo stesso criterio. Turni di 60 s inclusa formazione, senza conoscenza delle assenze. K include il proprietario. Se tutti entrano si conserva il gruppo. Il calendario ideale assume roster e fase comuni, può sprecare posti e non garantisce equità con guasti arbitrari. `long3`, `slow3`, `thin3` variano un parametro di `plan3`.
- Storia rappresentata da prefissi immutabili per autore con unione idempotente, 96 punti iniziali. Ogni mittente serve fino a quattro pagine da 32 per tick alternando autori e destinatari. Invii simultanei partono dalla stessa fotografia, senza propagazione istantanea. Contati anche i trasferimenti ridondanti. Nessuna riscrittura d’origine. Ipotesi di ricezione atomica e ordinata senza buchi interni. Il test non riesegue firme, inventari, revoche o persistenza Android.
- `first95/Max`, `age50/95/Max`, `gap95/Max`, `silenceMax`, `coverage/minCoverage` sui primi 20 min. Età informativa dall’ultimo aggiornamento, zero al tick di arrivo, campionata solo se entrambi disponibili e dopo il primo dato. Non è freschezza mostrata. Intervalli fra aggiornamenti consecutivi, silenzio come durata dei tick senza aggiornamento inclusi assenze e bordi. Copertura media delle frazioni di tick serviti sui tick con entrambi disponibili. `never20/60` conta direzioni assenti e `isolated20` riceventi senza alcun autore. Quantili a rango superiore. Celle vuote se non osservabili.
- `resume/reunion/returnLast` misurano rispettivamente tempo perché ogni ex client abbia un nuovo contatto, perché tutti siano riuniti nello stesso gruppo e perché l’ultimo isolato torni servito. `missing20/60` conta copie mancanti, `drain` i secondi oltre il minuto 20 fino alla convergenza. `starts/rotations/breaks` contano gruppi avviati, scaduti e interrotti su tutta l’ora. `pulseHops` pesa doppi gli scambi tra client. `liveBytes` usa 22+142 B per richiesta e risposta, più 22 B per frame incapsulato per attraversamento. `dataBytes` usa 116 B per punto e attraversamento. Stime binarie a dimensione massima, esclusi inventari, handshake, ACK, framing DATA, Base64, TCP, ritrasmissioni e traffico di scoperta.
