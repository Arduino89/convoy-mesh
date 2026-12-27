# B6 · Come verificare le prove

[Decisione e limiti](../b6.md) · [Gate originale](../../../experiments/wifi_direct_offline_lab/field50/README.md) · [Confronto](compare.csv) · [Tutte le esecuzioni del banco](runs.csv)

## Provenienza e perimetro

Ramo tecnico `fix/outdoor-50-field-20261224`. L'app di partenza è B5 `76ecaf5cc7ed58c3612811914e38c251345975d8`, stesso albero applicativo `5ff1eea85c5828705d207cb6b431520218428397` del checkpoint `31987b93c8bc5a10548d0efdc91bfc4d9b4eb373` e del banco `24aa9d1c94c3054aae1ae37830193b5b2af07ebd`. Y usa la [patch dello studio](../indagine/cover.patch) su B5. B6a è `ba20d7c8c70d4fc46919e980c3b3a1036da1e29b`, B6b è `7a98dc9b75444fb847a4536d395457de7b3f48d1`, B6c è `cdca43f3a6fde27d1ab3340d84fc54d1eb3ffc4f`. B6d è `6476439a41aabfa462b1e40a839a6fc1c5ef07d5` e B6e `a1e26a8611b1579b8d41668cde0b82f469b9020c`. Il candidato B6 è `70038abd4cf1da7b899f02537418e6ef52e3128d` con albero app `08ff88aa18f4c53a76fae403c8780fd58712beec`. L'altro riferimento è il seme +49 `b292a7e79a1246bf8bde92a3204d24f366152966` per preparare gli archivi. Non viene installato alcun APK.

Eseguire dalla radice di un clone locale completo con la storia del ramo tecnico. Linux, Bash, Git, Python 3 con assert abilitati, JDK 17, Flutter 3.47.4, Dart 3.13.3, Android SDK 36, SQLite 3.53.4 e cache Flutter già popolata. Occorrono `FLUTTER_ROOT` e `ANDROID_HOME`. Impostare `KIT` ed `EXTRA` su percorsi assoluti. Usare subnet di loopback libere e una esecuzione per volta per il confronto dei tempi. Nessun servizio remoto, credenziale o telefono richiesto dal banco. Il codice di prova usa dati e identità sintetici. Tenere privati gli output locali.

```bash
set -euo pipefail
umask 077
export PYTHONDONTWRITEBYTECODE=1
D=docs/outdoor-50/b6
F=experiments/wifi_direct_offline_lab/field50
base=76ecaf5cc7ed58c3612811914e38c251345975d8
bank=24aa9d1c94c3054aae1ae37830193b5b2af07ebd
pin=70038abd4cf1da7b899f02537418e6ef52e3128d
(cd "$D" && sha256sum -c SHA256SUMS)
python3 -B "$D/rebuild.py"
python3 -B "$D/audit.py"
git diff --stat "$bank" "$pin"
git diff --exit-code "$pin" HEAD -- ConvoyMeshApp
```

Il confronto con HEAD vale per il deposito B6. Sui commit successivi usare il riferimento congelato. [rebuild.py](rebuild.py) applica le patch ordinate di [trees.csv](trees.csv) su indici temporanei, ricalcola sia l'albero completo sia il sottoalbero app e non cambia i file del checkout corrente. I riferimenti locali delle prove intermedie sono identificati da contenuto e genitore riproducibili. L'app `Bank` di `skewBase` coincide con B5. Il campo `bank` è il codice del banco, il campo `app` quello eseguito. [audit.py](audit.py) controlla coerenza, vincoli e denominatori dei riepiloghi e rigenera i CSV derivati. Non esegue Flutter o JUnit.

## Riesecuzione indipendente

Il kit contiene `kotlinc/bin/kotlinc` 2.2.20, AndroidX Core 1.16.0, JUnit 4.13.2 e Hamcrest 1.3. Per JUnit servono anche Lifecycle 2.7.0, OkHttp 4.12.0 e Okio 3.6.0 in `EXTRA`. Vedere [impronte di riferimento](../../../experiments/wifi_direct_offline_lab/field50/strumenti.sha256). B6 ha riusato il compilatore già estratto del kit B5 verificato. L'archivio zip originale non è stato riscaricato. SHA-256 locale di `kotlinc/lib/kotlin-compiler.jar` pari a `8546feb440ec2d59e00d475936523fcd3f528e21c7e8eb8a95e6de5044a6d496`. Ricontrollati gli altri sei file.

```bash
sed -n '2,4p' "$F/strumenti.sha256" | (cd "$KIT" && sha256sum -c -)
tail -3 "$F/strumenti.sha256" | (cd "$EXTRA" && sha256sum -c -)
sha256sum "$KIT/kotlinc/lib/kotlin-compiler.jar"
python3 -B "$D/calendars.py"
python3 -B "$D/replay.py" m6Six "$KIT" --net 179
python3 -B "$D/replay.py" m6Seven "$KIT" --net 180
```

[replay.py](replay.py) accetta ogni `id` di [runs.csv](runs.csv). Crea checkout temporanei, applica eventuali patch, verifica gli alberi, registra localmente le sole varianti che richiedono un commit per il controllo di pulizia, esegue `gate.sh` con `FIELD_SQL=1` e rimuove quei checkout. `--out` facoltativo copia riepilogo e relativa impronta in una nuova directory privata. Il codice di uscita è quello della nuova prova, anche per i BLOCK previsti. Per esempio, confrontare separatamente `pB6`, `pY6` e `m6Six`. Un'uscita 1 è spiegata solo con la corrispondente osservazione funzionale. Un errore di preparazione non riproduce il difetto. L'analisi di una prima copia di Stagger si fermò con uscita 2 per una dichiarazione non usata, prima dello scenario. Corretto il solo allestimento, registrato `skewA`.

Ogni batch ha controllato HEAD e pulizia dei tre checkout, analizzato con Dart gli adattatori del banco, avviato `seed49` e ricontrollato la pulizia. Solo dopo un seme riuscito si procede con i casi richiesti, in ordine. `net` seleziona unicamente gli indirizzi locali. `leadMs` e `rxMs` rappresentano i parametri B5 passati al comando. Solo i percorsi che li leggono li applicano. Nel banco comune `b6Back` il ritardo per chiamata `receive` è 60 ms. In `PressureSeed` può cambiare dopo la prima matrice al rientro. `parameters` riporta gli stimoli B6. La colonna `sha256` identifica il riepilogo privato originale verificato alla raccolta. I nuovi tempi, le chiavi e gli ID dei commit locali possono variare. Le impronte delle singole prove non sono attese identiche in ripetizione. I CSV sono estratti minimizzati, non sostituiscono le prove rieseguite.

### Confrontare una nuova esecuzione

Per un rientro singolo del banco comune la [lettura del riepilogo](observe.py) ripete il controllo della sessione radio, dei conteggi, dei tempi delle fasi e delle guardie. In caso di successo richiede anche il passaggio del gate originale. La riesecuzione non riproduce gli stessi millisecondi o lo stesso hash. Le chiavi sono nuove e lo scheduling dipende dalla macchina. Per le varianti con interventi aggiuntivi, i gruppi separati e le regressioni usare direttamente `replay.py`.

```bash
out=$(mktemp -d)
python3 -B "$D/replay.py" m6Six "$KIT" --net 211 --out "$out/six"
python3 -B "$D/observe.py" m6Six "$out/six"
```

Per ripetere la controprova con B5 sostituire `m6Six` con `pB6` e usare una directory nuova. Per Y usare `pY6`. Le terne per la lista a 7 s sono `pB7`, `pY7`, `m6Seven`. Se il gate termina con uscita 1, conservare l'esito prima di proseguire con la lettura del riepilogo. La tabella [outcomes.csv](outcomes.csv) separa l'autenticazione completa dalla validità delle fasi successive. [before.csv](before.csv) integra fino a uno stesso istante richiesto dal distacco le durate dal comando di ricerca o offerta al comando di rilascio. `otherMs` include anche il tempo di rilascio, le pause e l'attesa iniziale. I casi ancorati a un evento, a durata diversa fra versioni, sono esclusi da questa misura. Vedere anche [energy.csv](energy.csv) per la sola variazione della durata di offerta più lunga mantenendo la durata del ciclo.

### Seconda serie isolata

La tabella principale conserva sempre la prima esecuzione per versione. [Tabella e selezione delle ripetizioni](https://github.com/Arduino89/convoy-mesh/commit/636016ea281f5b63dc507a51df385b823322e083) depositate prima del secondo passaggio. [replicas.csv](replicas.csv) riporta a parte dieci confronti con un solo processo di prova alla volta. Si ripetono i quattro ostacoli di B5, `Delay`, `Six` e `Seven`, i due casi in cui una versione intermedia ha fallito dopo il rientro a 206 s o l'omissione della prima occasione e il tentativo tardivo `After`. `End` è anche il caso della terza chiusura in cui B6a ha perso freschezza. È una selezione mirata e successiva ai primi risultati.

Ogni terna ruota l'ordine B5, Y, B6. Ogni esecuzione usa copie pulite, artefatti locali ricostruiti, un nuovo archivio di partenza +49 e una diversa subnet di loopback. Il suffisso `Replay` identifica la seconda prova. Il codice preciso e le impostazioni del banco devono coincidere in ciascuna coppia di esecuzioni. Le ore di compilazione e di esecuzione, lo scheduling e gli istanti dei timer possono cambiare.

```bash
python3 -B "$D/replicas.py" | cmp - "$D/replicas.csv"
# Ripetere una riga, per esempio la prima. Conservare anche gli esiti negativi.
dir=$(mktemp -d)
status=0
python3 -B "$D/replay.py" pB6 "$KIT" --net 225 --out "$dir/one" || status=$?
printf 'gateExit=%s\n' "$status"
python3 -B "$D/observe.py" pB6 "$dir/one"
```

## Cosa misura il banco

- Tre controller Dart e tre contesti nativi distinti, registro e archivi SQLite, canali codificati con il codec reale, socket TCP di loopback, timer a tempo reale, widget Flutter. Rete Wi-Fi Direct, callback Android, supporto GPS e coordinate sono simulati. I test unitari e i calendari usano invece tempo controllato.
- Il trio si costituisce tramite invito, confronto e doppia conferma. La sola prima approvazione viene controllata senza accesso. Controllo iniziale dei sei versi e della mappa. Il client da allontanare è selezionato dal ruolo restituito dal collegamento autenticato. Il seed riproduce i sorteggi, senza introdurre un proprietario, peer, frame o autorizzazione. Le lettere nei file degli eventi si riferiscono agli slot locali. Possono scambiarsi fra prove.
- [recovery.dart](../../../experiments/wifi_direct_offline_lab/field50/recovery.dart) chiude la copertura di quel client e simula la perdita del gruppo radio. Al ritorno verifica l'annuncio formato, privato e non pubblico del ponte, la coppia e lo stato disconnesso del client, poi riabilita soltanto la consegna radio. La perdita iniziale è esplicita sul banco. Nessuna attesa di rilevamento fisico è stata misurata.
- Nel banco comune la latenza viene applicata alla consegna delle liste positive al solo client, in tempo reale, mantenendo identificativi e contenuto. Le liste scadute sono consegnate anche se nel frattempo è iniziata un'altra ricerca. Per ciascuna chiamata a `connectPeer` l'oracolo esige una lista corrente già consegnata, identificativo attivo, peer elencato e indizio privato coerente. Un vecchio evento non autorizza il contatto. `skip=1` omette una occasione di consegna TXT, senza togliere la rete alla coppia. I casi completati verificano anche il conteggio delle omissioni.
- Entro 45.000 ms dal comando di rientro, ognuno deve essere collegato **agli altri due identificativi iniziali**, senza SAS, invito o riavvio. La sola chiamata di connessione non basta. La [matrice](../../../experiments/wifi_direct_offline_lab/field50/field_test.dart) richiede entro 12.000 ms per fase sei campioni diretti attribuiti all'autore, freschi, posizioni esatte nella replica e nella proiezione, nomi e indicatore visibile nella mappa. I tempi delle fasi misurano il dato. Il rendering, verificato separatamente a ogni fase, non è un tempo di disegno Android.
- Si muovono i tre autori e si ricontrollano i sei versi per almeno 35.000 ms dopo la prima matrice. La coppia è sorvegliata alle notifiche e ogni 100 ms anche durante l'assenza. Guardie di presenza per i due nuovi collegamenti appena completo il trio, di freschezza dalla prima matrice. Le guardie accumulano gli errori. Un ripristino successivo non cancella una caduta. Resta il limite del campionamento e delle notifiche esposte dal controller.

## Leggere le ricevute

Le 468 esecuzioni in [runs.csv](runs.csv) comprendono tutti i riferimenti, le prove intermedie e i controlli negativi. I lotti possono contenere più casi e uno stesso caso può avere due rientri. [audit.py](audit.py) distingue 301 misure di rientro, 138 prove di coppia o gruppo, 167 righe di regressione e gli arresti senza misura. Ho controllato i 229 riepiloghi `b6Back` della variante comune `Bank` anche con [observe.py](observe.py). Tutti gli esiti e i campi confrontati coincidono, incluso `nStale` senza misura. Questi controlli verificano la lettura delle stesse prove.

Per la sola app B6, 9 dei 104 lotti terminano con codice 1. Sei riguardano il rientro e uno i superstiti. Gli altri due sono il primo B2 e la riproduzione dell'attesa del sorteggio. Per le regressioni B6 i 72 successi e due controlli negativi del rapporto riguardano i soli otto lotti completi scelti. Contando anche le prove diagnostiche e i lotti interrotti ci sono 81 successi, due rifiuti intenzionali e due interruzioni.

| File | Cosa si può controllare |
|---|---|
| [compare.csv](compare.csv) | Una riga per confronto predefinito. `elapsed` usa lo stesso istante richiesto dal distacco, `guidedEnd` la fine del recupero iniziale, `thirdClose` la terza ricerca terminata. La colonna `ReturnMs` misura il rientro effettivo. `ObservedMs` riparte da quel rientro. Il controllo `Abs` mantiene lo stesso bersaglio assoluto anche quando la terza ricerca finisce a orari diversi. |
| [return.csv](return.csv) e [integrity.csv](integrity.csv) | Ruolo, seed, ritardo richiesto, stop e conferme, liste correnti e scadute, tentativi, conteggi, variazioni, mappe e guardie. `twoOwners` fotografa se il disperso aveva a sua volta un gruppo privato formato al rientro. `peers=222` misura i tre conteggi. L'identità dei peer è verificata dal codice senza esportarne il valore. Le due righe di `Twice` appartengono allo stesso batch, con cronometri distinti. |
| [timeline.csv](timeline.csv) | Cronometro del distacco. `stop` è la richiesta di rilascio, con totale scansioni chiuse in `detail`. Per `scan` e `offer`, `detail` conta le conferme già ricevute. `list` precede l'eventuale ritardo. `late` e `current` misurano il ritardo effettivo. `dial` richiede una lista valida già ricevuta nello stesso intervallo. `observed` riporta lo stato alla verifica e il tempo dal rientro. |
| [flow.csv](flow.csv) | Variazioni dello stato nativo sul cronometro dell'uscita, con slot A, B, C. Le lettere possono differire dai ruoli della matrice. Nella prova di rientro A indica il ponte, B e C sono selezionati secondo il ruolo effettivo. Non sottrarre direttamente un tempo di `flow` da un tempo di `timeline`. |
| [groups.csv](groups.csv) e [switches.csv](switches.csv) | Separazioni, perdita progressiva o simultanea del ponte, cronometro dall'ultimo distacco o dal ritorno in copertura, soglia e operazioni. [blackout.csv](blackout.csv) e [known.csv](known.csv) riportano gli scarti effettivi e le liste ritardate. |
| [former.csv](former.csv) e [ghost.csv](ghost.csv) | Coppia superstite prima del rientro del vecchio ponte, oppure slot occupati prima di ogni tentativo del client. |
| [regression.csv](regression.csv), [controls.csv](controls.csv), [block.csv](block.csv) | Verifiche eseguite nel batch, compresi rifiuti intenzionali. I batch si fermano al primo errore. Un caso elencato nella richiesta ma non avviato non riceve un esito. |
| [setup.csv](setup.csv), [incomplete.csv](incomplete.csv) e [probes.csv](probes.csv) | Arresti prima della misura utile e campioni diagnostici selezionati dal banco esteso. Un valore vuoto indica dato non osservato o non applicabile. Uno zero è una misura o un conteggio esplicito. |

I tempi sono in millisecondi salvo indicazione diversa. `nativeBefore` e `nativeAfter` contano segnalazioni di errore prima e dopo l'inizio dello smontaggio. Il banco preesistente può produrre `closeLink` durante la chiusura, anche dopo una prova riuscita. Non conteggiare un errore di teardown come perdita della coppia durante la fase sorvegliata. Le prove con ponte che sparisce e socket trattenuto includono anche errori **prima** dello smontaggio. L'esito dipende dalle guardie e dalle fasi. Nessun errore viene trasformato in una misura di radio reale.

Gli stadi distinguono il primo risultato osservabile. `NO_LIST` indica nessuna lista positiva. `STALE_OR_PENDING` indica almeno una lista ma nessuna utilizzabile entro il termine. `DIAL_ONLY` indica l'avvio senza che sia osservata una nuova presenza. `FULL_NO_RETRY` richiede due slot occupati al tentativo e nessun nuovo tentativo in tempo. `PEERS_PARTIAL` indica almeno un nuovo collegamento autenticato e la matrice incompleta. `PAIR_LOSS` prevale anche dopo un riaggancio. `POST_AUTH` indica il superamento del limite di una fase di dati dopo la presenza piena. `FRESH_GAP` registra una guardia di freschezza fallita. Solo `COMPLETE` include sei direzioni, movimento, mappa e durata. Un `BLOCK` successivo non cancella le fasi già misurate. L'etichetta esterna `stage=start` del vecchio wrapper è meno precisa del cronometro interno `lossMs`.

### Cosa rappresentano i ritardi su Android

In [ConvoyWifiDirectLabAdapter.kt](../../../ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyWifiDirectLabAdapter.kt) sono distinte la conferma dell'operazione e l'osservazione dell'annuncio.

- `runP2pAction` prevede 1.500 ms per la risposta della singola operazione e un secondo tentativo dopo 350 ms se Android risponde BUSY. Per registrare una richiesta e avviare la ricerca dei servizi possono servire più operazioni. Un'accettazione non indica che sia già disponibile un elenco.
- `discoverConvoyNames` accetta TXT solo nella sessione e revisione correnti. `requestCurrentPeers` scarta istantanee superate e controlla la corrispondenza del gruppo privato. Sul banco il ritardo da 6.001 o 7.000 ms si applica al recapito dell'elenco positivo, dopo che il proxy ha trovato un annuncio corrispondente. Non simula un'azione Android in sospeso per sette secondi.
- La pulizia ha un limite proprio di 5.000 ms. La variante `Slow` ritarda una conferma riuscita di 4.500 ms. Le prove di rilascio incerto mantengono invece il blocco all'avvio. Il [controller](../../../ConvoyMeshApp/lib/ledger/shared_outing_controller.dart) ricontrolla la sessione prima della coda e durante l'elaborazione. Sul banco l'elenco scaduto viene inoltrato comunque, anche se Android avrebbe potuto già eliminarlo.

Si misura la risposta dell'app alle notifiche. La durata di formazione del gruppo, la disponibilità effettiva del TXT dopo un cambio Android e le eventuali limitazioni di frequenza della ricerca richiedono telefoni reali.

### Varianti del banco

- `Bank` è il gate depositato. Nessun aggancio forzato. `Slow` attende 4,5 s per la conferma del rilascio. `Twice` esegue due distacchi consecutivi. `Fresh` aggiunge osservazioni locali e `Trip` ritarda nel client una ricezione dopo un battito. Un intervallo rallentato non garantisce da solo che la risposta ancora attesa abbia lo stesso ritardo.
- `Stagger` perde un client, sorveglia la coppia fino allo Stop del ponte e misura i due superstiti. `Known` ancora lo Stop all'avvio effettivo della prima ricerca. `Split` ritarda anche il ritorno in copertura dei due superstiti. `Silent` trattiene la notifica TCP così che il secondo non abbia ancora saputo della prima assenza. `Apart` e `Islands` provengono dall'indagine, rispettivamente due superstiti o tre partecipanti da ricomporre. `Former` misura prima la nascita di una nuova coppia, poi il vecchio ponte che ritorna.
- `Ghost` e `Full` mantengono il TCP apparentemente occupato sul ponte. Il proxy di loopback inoltra i dati, ritarda la notifica di chiusura di 40 s, non fabbrica un messaggio di presenza. `Full` richiede esattamente due dial in sessioni distinte, il primo a capacità piena e il secondo con uno slot libero. Nel banco comune resta richiesto esattamente un dial.
- `Blackout` ed `Eclipse` trattengono la notifica di chiusura da uno o entrambi i lati dopo la scomparsa del ponte. `B6_BACK_MS` specifica l'attesa massima simulata. Un timeout applicativo può precederla. `Dusk` ritarda le liste positive dei superstiti. `Offset` trattiene la prima notifica per 11 s e l'altra per il tempo richiesto. Con `B6_MIX=1` il banco usa due seed diversi e allinea il taglio a una ricezione recente. Lo scarto fra l'ultima ricezione e la chiusura dipende comunque dallo scheduling. Non si sposta l'orologio reale di un telefono.

### Ripetere i controlli in isolamento

Le seguenti operazioni usano copie temporanee. Lasciare `KIT` ed `EXTRA` impostati come sopra. Il file `R.kt` generato da [native.sh](native.sh) fornisce al compilatore host solo l'identificativo della risorsa Android. Nessuna compilazione o installazione di APK.

```bash
scratch=$(mktemp -d)
git worktree add --detach "$scratch/target" "$pin"
app="$scratch/target/ConvoyMeshApp"
(
  cd "$app"
  flutter --no-version-check pub get --offline --enforce-lockfile
  dart analyze lib/ledger/shared_outing_controller.dart test/shared_outing_controller_test.dart
  flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart
  flutter --no-version-check test --no-pub -r expanded --concurrency=1
)
bash "$D/jitter-tests.sh" "$scratch/target"
mkdir "$scratch/jvm"
cp "$EXTRA"/{lifecycle-common-2.7.0.jar,okhttp-4.12.0.jar,okio-jvm-3.6.0.jar} "$scratch/jvm/"
bash "$D/native.sh" "$app" "$KIT" "$scratch/jvm"
bash "$D/p9-boundary.sh" "$KIT" "$EXTRA" "$base"
bash "$D/p9-boundary.sh" "$KIT" "$EXTRA" "$pin"
git worktree remove "$scratch/target"
```

### Controprove del controller

[discriminate.py](discriminate.py) verifica sei differenze riproducibili. Usa i due file Dart congelati e crea una copia temporanea. Mantiene identico il test mentre sostituisce il solo controller. Le due verifiche con i prototipi Z e AA richiedono gli alberi Git prodotti da `rebuild.py`. Lo script controlla l'esito Flutter, il conteggio dei test eseguiti ed elenca solo le impronte dei nomi dei casi che falliscono.

```bash
python3 -B "$D/discriminate.py" | cmp - "$D/discriminate.csv"
```

Le coppie di righe di [discriminate.csv](discriminate.csv) sono comprensibili anche senza il nome interno della variante.

- B5 → B6a copre il primo turno, rilascio, liste tardive e controllo dei ruoli. Sedici dei venti test aggiunti falliscono all'origine.
- B6c → B6d esercita la lista a 12,25 s. La versione precedente non chiama `slow`.
- B6d → B6e e B6e → Z perdono un annuncio seguito da una lista dopo 7 s. Si cerca una seconda occasione prima a 42 e 44,5 s, poi anche a 92,5 e 95 s.
- Z → AA verifica lo sfalsamento di 13 s. AA → B6 verifica il distacco simultaneo e il rientro a 206,5 s. In entrambi i confronti solo uno dei due ruoli soddisfaceva la condizione d'incontro prima del cambio.

Per confrontare l'analisi globale eseguire `dart analyze --format=machine lib test` dopo `pub get` in ciascuna app. Eliminare il prefisso assoluto fino a `ConvoyMeshApp/` nel campo del file e ordinare con `LC_ALL=C`. I messaggi di deprecazione preesistenti restano visibili.

## Ripetere la scansione degli istanti

[calendars.py](calendars.py) prepara ogni albero in una directory temporanea, chiama [calendar.sh](calendar.sh) e confronta le righe con i file depositati. [Duty.dart.in](Duty.dart.in) usa le stesse classi di prova del controller. Il ruolo e l'ammissione sono forniti al modello con un canale finto. Sul banco TCP vengono invece stabiliti dall'app. L'orologio controllato misura le transizioni in `[0,300 s)`, senza contare un avvio esattamente a 300 s. Campionamento ogni 125 ms per il primo turno, poi ogni secondo dal primo riposo dopo 40 s. Le durate del calendario ideale sono multiple di questi passi. La distinzione fra due ricerche adiacenti si conserva anche senza pausa. `S` indica una ricerca, `G` un'offerta, `-` il tempo fuori sessione.

- [clock.txt](clock.txt) comprende i due ruoli ordinari per 16 seed. Il sottoinsieme 1 e 3 ripete la review. [relay.txt](relay.txt) parte dall'ex ponte con due socket verificati. I file `clockG`, `clockI` e `clockM` controllano tre alternative. Il test esige anche che lo Stop rilasci ogni sessione. Riprodurre i sorteggi con `dart "$D/jitter.dart" | cmp - "$D/jitter.txt"`.
- [muted.txt](muted.txt) registra anche quattro condizioni della versione finale. `DARK4` ha 30 s di silenzio sulle due vie. `LATE4` ha 24 s senza traffico interno mentre il ponte risponde. `TAIL4` ha 35 s dopo la perdita confermata del compagno. `GAP4` ne ha 24. Le stesse sigle senza suffisso servono per B6c, con 2 per B6d e con 3 per B6e. Le altre sono le varianti elencate in `calendars.py`. Per uniformare la lettura, ogni traccia in questo file ha il prefisso `DUTY`. [extras.csv](extras.csv) include i costi e gli istanti scoperti anche per i turni speciali.
- [sweep.csv](sweep.csv) fa scorrere `r` da 0 a 255 s inclusi a passo 1 s. Per un annuncio sempre disponibile serve almeno una ricerca `[a,b)` con `max(a,r) + d < min(b,r + 45 s − riserva)`. Un'uguaglianza è già insufficiente. La riserva è per ciò che segue la lista valida, senza richiedere che l'autenticazione finisca nella stessa scansione. Con B5 i vuoti su 1.024 punti sono 530, 595 e 605 a ritardo 0, 6.001 e 7.000 ms. Con Y sono 0, 53 e 77. Con B6 sono 0, 0 e 0. Sui 16 seed i corrispondenti valori a 7 s sono 4.047, 626 e 0 su 8.192.
- [envelope.csv](envelope.csv) costruisce l'unione degli intervalli validi, inclusi entrambi gli estremi del dominio dei rientri `0..255000 ms`. Le frontiere con ±1 ms e ogni secondo intero sono confrontati con l'espressione diretta. Si varia l'istante di ritorno sul calendario osservato. Non è un campionamento di Android ogni millisecondo. `need=2` richiede una seconda opportunità utilizzabile indipendente dalla prima, condizione prudente rispetto all'omissione di una sola risposta. Le righe di `need=2` non sono fallimenti misurati da `missAd`.
- [cost.csv](cost.csv) confronta tempi medi e numeri di avvio in isolamento senza incontri. Il contatore `starts` somma ricerche e offerte avviate. Non conosciamo il consumo relativo dei ruoli, il costo di un avvio, i risvegli o l'impatto della contesa. Perciò il tempo attivo non è un rapporto fra mAh.
- [pairs.csv](pairs.csv) incrocia i 16 × 16 seed con le due sequenze ordinarie. Lo scarto positivo fa partire prima il successore. Per ogni scarto in secondi `−35, −30, …, 35` i rientri partono dalla seconda perdita e terminano a 255 s dalla prima. Servono un'offerta e una ricerca sovrapposte per più del ritardo. [trios.csv](trios.csv) valuta anche il ponte assente per tutti i 16³ abbinamenti. Si considera il primo incontro possibile, poi si addebita al terzo l'intera latenza dall'incontro al successivo ascolto utile. In caso di parità `noPath` richiede che falliscano tutti gli ordini e `someOrderFails` almeno uno. È una semplificazione, senza rappresentare gli stati intermedi di P9.
- [pause.csv](pause.csv) sposta due ricerche nella variante iniziale. `same` indica perdite simultanee. `floor4500` addebita alla pausa un minimo di 4,5 s. [align.csv](align.csv) confronta le durate ricorrenti. `no7plus5` conta istanti in ms con ritardo 7 s e riserva 5, `miss2_7plus5` gli stessi con due opportunità richieste. `all` somma i mancati incontri di coppie con scarti diversi. `trio` usa `noPath`.
- [silence.csv](silence.csv) e [skews.csv](skews.csv) riguardano il controllo separato di 7.100 ms. `unseen` rappresenta silenzio del ponte con perdita immediata su un client e ritardata sull'altro. `outer` assume che il ponte resti reattivo dopo una perdita segnalata. `both` parte con entrambe le rilevazioni tardive, distanti fino a 24 s. Sono classi ideali. La latenza di osservazione della perdita, l'età di una risposta e il momento del distacco possono differire nella realtà. Per `skews` ogni ricerca `[a,b)` e offerta `[c+δ,d+δ)`, o viceversa, devono soddisfare `max(a,c+δ)+ritardo < min(b,d+δ,δ+7100−riserva)`, in ms. Le unioni sono verificate anche direttamente ai confini. Con ritardo di 2 s e riserva di 500 ms la versione finale non lascia punti scoperti nei sei incroci. A 3 s ne lascia anche senza riserva. La prova in tempo reale con scarto ampio è essenziale.

Una lista non garantisce il trasporto, il trasporto non garantisce P9 e la presenza finale di tre marker non certifica la continuità. I modelli servono a scegliere condizioni ostili per il banco. Le prove a tempo reale condividono la macchina Cloud e in parte sono state eseguite in parallelo su checkout e subnet separati. Gli scarti sul tempo obiettivo, gli errori e i tentativi senza misura sono conservati. Il banco TCP riproduce le interazioni applicative. Gli esiti non stimano una probabilità sul campo.

## Una singola occasione persa

La combinazione `SlowDropout` applica [slow.patch](slow.patch) e [dropout.patch](dropout.patch) al banco comune. Verifica sia la conferma ritardata di `stopAll` sia la soppressione del primo annuncio nel momento in cui avviene, senza cambiare le soglie.

Il [banco comune](../../../experiments/wifi_direct_offline_lab/field50/TcpRig.java) ha un solo incontro per ricerca con lo stesso annuncio stabile. `B6_MISS=1` sopprime il primo incontro completo al rientro, inclusa l'eventuale ripetizione del record nella stessa chiamata. Il telefono non riceve alcuna indicazione di averlo perso. Nella variante [Dropout](dropout.patch) il proxy notifica **solo all'osservatore** l'istante dell'omissione. Si controllano lato, numero della ricerca, fase e conteggio. Le risposte corrette richiedono ancora un annuncio successivo e un elenco normale, senza iniezione del peer.

In [omission.csv](omission.csv) la prima ricerca che interseca il rientro perde la sua occasione anche se sarebbe troppo corta per il ritardo. Per un ritorno fra la fine della precedente ricerca inclusa e quella corrente esclusa, la prima lista possibile viene dalla ricerca seguente abbastanza lunga. L'istante di consegna deve precedere la fine della ricerca e la scadenza, con l'eventuale riserva. [omission.py](omission.py) confronta il calcolo per intervalli con l'enumerazione diretta ai secondi interi e intorno ai confini. Le colonne `addedVs` e `recoveredVs` contano i singoli istanti che cambiano esito rispetto al riferimento. In [envelope.csv](envelope.csv), `need=2` richiede invece due ricerche entrambe capaci di consegnare una lista in tempo. Le due ipotesi danno quindi numeri diversi.

[cycles.csv](cycles.csv) confronta la versione con due cicli e alternative con tre passi comuni. Si considerano i 16 seed iniziali e separatamente altri 64, da 10000 a 10063, con lo stesso generatore Dart e nuovi sorteggi. Le sequenze aggiuntive sono proiezioni di calendario, verificate sul controller per i 16 seed iniziali delle versioni effettivamente provate. `n` conta i seed per ruolo. `no` e `omit` coprono 2 × n × 255.001 rientri, rispettivamente con il primo annuncio disponibile e omesso. `plus5` riserva 5 s dopo la lista. `same` e `all` contano i mancati incontri di due client senza ponte a passi di un secondo, con qualunque combinazione di due seed. Il primo valore considera lo scarto zero, il secondo anche gli scarti da −35 a +35 s a passi di 5 s. `long` conta le combinazioni di due seed e scarto che lasciano almeno 45 istanti consecutivi senza un incontro utile nel tempo previsto. `trio` ripete il modello a tre solo con i 16 seed iniziali. Non è una misura di latenza del sistema operativo.

## Tempi della posizione dopo il recupero

La cifra `222` dimostra la presenza osservata di due compagni per telefono. Ogni `again` cambia la posizione di tutti i partecipanti. Se l'autore è presente ma nella replica nativa manca il campione atteso, il controllo registra `sample`. Se c'è nella replica e manca sul controller registra `projection`. [failures.csv](failures.csv) conserva il primo esito sfavorevole dopo aver osservato i tre conteggi pieni. `rxDelta` è il numero di frame ricevuti dai tre slot nella fase bloccata. Non identifica il contenuto. `guards` conta le guardie giunte alla verifica finale, `maxGoodAgeMs` l'età più alta ancora accettabile vista dalla prima guardia fallita. La prima perdita può avere un'età diversa oppure mancare del tutto il dato. Anche il ritorno di un campione valido lascia il controllo rosso.

La variante [Pressure](pressure.patch) deriva da [Fresh](fresh.patch). La prima preparazione si è fermata prima di eseguire il banco. Nella +49 la verifica della sequenza è nella stessa condizione di quella dei diritti, quindi mancava il punto da osservare. [PressureSeed](pressure_seed.patch) mantiene intatto il codice della +49 usato per il seme. Le prove con tempi delle risposte interne partono dal codice successivo, sul quale sono verificati entrambi i punti di osservazione. Solo **dopo** il primo controllo di tutti e sei i versi porta il ritardo artificiale per ciascuna ricezione dai 60 ms comuni al valore indicato. L'osservazione locale delle risposte interne non modifica il messaggio né la decisione della replica. [delays.csv](delays.csv) conta risposte ancora attese e accettate, ancora attese ma inutilizzabili, oppure superate da una richiesta successiva. Le osservazioni riguardano entrambi i client e sono aggregate fra un comando di movimento e il successivo. Lo scheduling e la consegna asincrona delle osservazioni impediscono di attribuire ogni risposta al movimento appena ordinato. Un tempo di fase vuoto indica che il relativo controllo non è terminato con successo. La colonna `postResult` separa le osservazioni stampate dopo il primo fallimento della fase o la fine del controllo. Non sono incluse nei conteggi precedenti.

[p9-boundary.sh](p9-boundary.sh) usa il codice nativo originale in una copia, con due prove diagnostiche in più. Il limite di 5 s riguarda l'intero viaggio di andata e ritorno della richiesta di posizione. La misura con orologio controllato distingue il caso corrente da una risposta ormai superata. Il controllo di revoca riguarda richieste già in transito. Nessuna variazione al protocollo o alle soglie.

## Dove possono sincronizzarsi le ricerche

[contrast.csv](contrast.csv) mette a confronto diverse durate di offerta sul solo successore. I valori sono in secondi, salvo i conteggi di istanti scoperti. In `releaseFloor` si suppone che **dopo il primo turno guidato** ogni rilascio richieda almeno quel tempo. Il controller non può riavviare la radio prima della conferma. La riga a 8 secondi ricostruisce AA, con variazione casuale di 0–2 s. Per la versione finale va consultato [narrow.csv](narrow.csv) alla riga `0-1`. Le sequenze sono verificate sulle uscite Dart per i 16 seed iniziali, sia sui due ruoli in [clock.txt](clock.txt), sia sull'ex ponte in [relay.txt](relay.txt). Le sigle AA e Z hanno file separati per entrambi.

`drift2` verifica una separazione sfalsata di 13 s, distacco dello scanner per primo e rientro a 69 s dal primo distacco, stessi sorteggi, 2 s per una lista. `same` e `all` hanno i significati già usati in [cycles.csv](cycles.csv). `same` comprende anche sorteggi diversi, con distacchi simultanei. Il banco [Joint](joint.patch) ritarda gli elenchi utili su **entrambi** i telefoni. Il numero di elenchi effettivi dipende dalle sovrapposizioni e si legge in [joint.csv](joint.csv). Il banco [LaterPair](laterPair.patch) riprende Apart. Assegna i seed 10016 e 10029 dopo l'elezione effettiva, rifiuta sorteggi anticipati, arresta il ponte e lascia i due superstiti separati per 206,5 s. [later.csv](later.csv) dà sullo stesso orologio di [switches.csv](switches.csv) il distacco già osservato su entrambi (`zeroMs`) e il ripristino della portata reciproca (`returnAtMs`). Il limite resta 45 s a partire dal rientro.

[horizon.csv](horizon.csv) elimina la dipendenza dalla scelta dei seed **nel perimetro del modello**. Per ogni ruolo si enumerano le due partenze e tutti i possibili primi cinque scarti del ciclo. Nessun sesto scarto può intervenire in 300 s. La verifica conta anche combinazioni con ultimo sorteggio ininfluente. Con variazione 0–1 s sono 64 sequenze per lato. Le prove su un annuncio stabile coprono tutti i millisecondi di rientro. Per il distacco simultaneo di due superstiti si combinano i due insiemi di sequenze con i 256 istanti a passi di un secondo. La colonna `same2` richiede una sovrapposizione di **più** di 2 s. Si accreditano alla radio tutte le occasioni geometriche d'incontro. Non si aggiungono ritardi di formazione del gruppo né negoziazione ai conteggi `same`.

```bash
dart "$D/check-seeds.dart" | cmp - "$D/check-seeds.txt"
dart "$D/narrow.dart" | cmp - "$D/narrow.txt"
python3 -B "$D/horizon.py" | cmp - "$D/horizon.csv"
```

## Costi e conferme di rilascio

- [energy.csv](energy.csv) tiene fissa l'offerta del successore (`offerS`) e prova nove durate dell'offerta dello scanner (`offerC`). Redistribuisce il tempo fra offerta e pausa nella parte periodica, lasciando invariati i due intervalli di ricerca e la lunghezza del ciclo. La riga 12/8 corrisponde al candidato. `skew11_d2` conta, sui 16 seed accoppiati a parità di sorteggi, gli incontri mancati con 11 s di scarto, rientro a 69 s e lista a 2 s. Gli altri scarti si leggono nello stesso modo.
- [release.csv](release.csv) usa gli stessi 16 seed. Per ciascun rilascio periodico si attende il massimo fra la pausa programmata e `floorMs`. I primi tentativi guidati rimangono invariati nel modello. Sul banco `Slow` il ritardo può incidere già prima dell'avvio del turno. `no7plus5` conta i rientri senza lista utile a 7 s con 5 s di riserva. `omit7` omette la prima occasione e non riserva altro tempo alla connessione.

```bash
python3 -B "$D/energy.py" | cmp - "$D/energy.csv"
python3 -B "$D/release.py" | cmp - "$D/release.csv"
```

## Come leggere i risultati locali

[checks.csv](checks.csv) conserva il primo esito dell'intera suite Flutter sul primo candidato, le ripetizioni isolate, il controllo dei due file Dart, il confronto di `lib test`, i calendari e i test Kotlin. I gruppi si sovrappongono. La suite contiene i test del controller e i test JVM con due prove in più includono anche la serie ordinaria. Non sommare i conteggi. `jitter16` ripete 77 test per ciascuna delle 16 inizializzazioni di `_HostFirst`. I test che fissano autonomamente i sorteggi mantengono gli stessi seed in ciascuna ripetizione.

In entrambe le suite Flutter intere, `mockTiles400=321` conta i diagnostici HTTP 400 del caricatore di tessere cartografiche. Il client sostitutivo di Flutter Test restituisce questo codice localmente (SDK, `packages/flutter_test/lib/src/_binding_io.dart`). Nessuna validazione del fornitore di mappe. Nelle prove dei marker il banco controlla separatamente widget, autore e corrispondenza dei punti.

In [boundary.csv](boundary.csv), `current` indica la risposta alla richiesta più recente. `superseded` indica una risposta alla richiesta precedente. `visibleOrRetained` misura rispettivamente la visibilità del dato corrente e la conservazione del dato già valido. `resumedOrUpdated` richiede una nuova lettura corretta dopo una risposta valida. Si varia il tempo sul clock di prova, con età alla fonte controllata. Nessun movimento è inferito dalla sola connessione.

## Scarto fra due perdite e durata dell'annuncio

In [pair_lists.csv](pair_lists.csv) gli istanti assoluti sono quelli del banco Joint. `queuedAtMs` registra l'elenco disponibile sul telefono indicato, `deliveredAtMs` la consegna alla ricerca che lo aveva richiesto. Confrontare gli estremi col rilascio del telefono in ricerca e con quello del telefono in offerta in [switches.csv](switches.csv). Per ogni prova `audit.py` verifica l'ordine degli eventi, inclusa l'assenza di chiamate dopo una consegna relativa a una ricerca chiusa e prima della lista valida successiva.

[neutral.py](neutral.py) ripartisce le pause intere del ciclo di 50–51 s. Per lo scanner (`C`) e il successore (`S`), `g` è la durata d'offerta. Le attese sono rispettivamente `a` prima dell'offerta, `b` prima della prima ricerca e `18 − g − a − b` prima della seconda, ciascuna almeno di 1 s. Solo l'ultima ha anche lo scarto casuale di 0–1 s. I ruoli indicano i calendari, indipendentemente dalle lettere che identificano i telefoni. In [neutral.csv](neutral.csv) la prima riga di dati è il calendario B6.

- `n7x5`, `n9x2` e `n12` contano gli istanti scoperti su 8.160.032 di [envelope.csv](envelope.csv) a 7 + 5 s, 9 + 2 s e 12,25 + 0 s. `o7x2`, `o7x3` e `o7x5` applicano la prima omissione di [omission.csv](omission.csv), con lista a 7 s e riserva rispettivamente di 2, 3 e 5 s.
- `same` e `all` riprendono [cycles.csv](cycles.csv). `d10`–`d13` contano i mancati incontri nominali sul sottoinsieme con 16 coppie di sorteggi uguali, distacco del successore 10–13 s dopo lo scanner, ritorno comune a 69 s dal primo distacco, 2 s di ritardo ed elenco prima dei 114 s. Il modello richiede sovrapposizione stretta di offerta e ricerca. Non considera l'attesa radio aggiuntiva.

```bash
python3 -B "$D/neutral.py" | cmp - "$D/neutral.csv"
```

## Confronto di due durate con rilascio lento

[slow_offers.py](slow_offers.py) riproduce il calendario dello scanner isolato, confrontando i 12 s di B6 con l'unica modifica di [labAC](labAC.patch), offerta di 15 s dopo il turno guidato. A differenza di [release.csv](release.csv), la durata del rilascio si applica **anche alla prima attesa e al cambio di ricerca durante il turno guidato**. Ogni avvio successivo rispetta sia la pausa sia l'avvenuta conferma. Con ritardo zero il calendario di B6 viene verificato contro [clock.txt](clock.txt). I tempi di avvio e i callback del sistema operativo restano fuori dal modello.

[slow_offers.csv](slow_offers.csv) usa 16 seed e 255.001 rientri per seed, in ms. `no7plus5` conta le mancate occasioni con lista da 7 s e riserva da 5 s per l'autenticazione. `skip7` conta i rientri senza lista entro i 45 s con la **prima** occasione persa, senza riserva. `worseThan12` e `betterThan12` contano, rispettivamente, gli istanti che si perdono e quelli che si recuperano rispetto ai 12 s. Le due colonne finali riportano il tempo simulato alla prima lista consegnabile con seed 3, distacco a zero, rientro a 90.500 e 104.500 ms, prima occasione omessa e 7 s di ritardo. Non includono il tempo per il collegamento.

```bash
python3 -B "$D/slow_offers.py" | cmp - "$D/slow_offers.csv"
```

## Quarto membro e compatibilità del banco storico

Per il confronto principale si conserva il banco `24aa9d1`. La prova del quarto membro è distinta. [four_watch.csv](four_watch.csv) usa lo stesso cronometro da quando si riapre la portata del client in eccesso. Il campo `released` da solo può essere transitorio mentre il controller passa la responsabilità del rilascio all'adattatore. In [four_gate.csv](four_gate.csv) la conferma deve anche risultare dal ritorno positivo di `stopAll`. `events` segue in ordine la richiesta di connessione, l'apertura nativa, la sua risposta, la chiusura del contatto e la richiesta di rilascio. Il banco finale registra anche la risposta alla chiusura (`closed`). `safe` è cumulativo fino alla verifica del rifiuto. Sono richiesti assenza di accesso del client, due slot confermati e gli stessi altri due compagni per ciascuno dei partecipanti presenti. `reuseMs` termina solo con una nuova chiamata e la coppia di compagni prevista su ogni telefono. `fullMs` e `newSixMs` esigono dati nuovi prima e dopo il riuso dello slot.

- `m6B2` usa il banco storico. Si ferma in `b2Four`. `m6Watch` e `bWatch` usano [fourWatch.patch](fourWatch.patch), che conserva l'attesa originale.
- `m6FourGate` e `bFourGate` usano [FourGate.patch](FourGate.patch), il controllo diretto preliminare. `m6B2R` riesegue l'intero lotto con il controllo finale. `bFourFinal` verifica il caso anche sulla base B5.
- `bFourMissing` e `bNoAckFinal` applicano [FourMissing.patch](FourMissing.patch) rispettivamente al prototipo e al banco finale. La ricevuta del banco è soppressa, mentre l'app riceve la conferma. Un rifiuto della prova in queste condizioni è l'esito voluto.
- Il tentativo di preparare `m6NoDelay` senza la copia locale +49 si è fermato prima dell'avvio del banco. È stata predisposta la copia pulita. La ricevuta riguarda l'unica esecuzione avviata.

```bash
python3 -B "$D/replay.py" m6B2R "$KIT" --net 186
python3 -B "$D/replay.py" bFourFinal "$KIT" --net 210
# Negativo di misura. Verificare anche la causa nel riepilogo.
rc=0
python3 -B "$D/replay.py" bNoAckFinal "$KIT" --net 210 || rc=$?
test "$rc" -eq 1
```
