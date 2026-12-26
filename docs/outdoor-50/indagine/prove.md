# Come riprodurre le osservazioni

[Decisione](../indagine.md) · [Alberi](trees.csv) · [Esecuzioni](runs.csv) · [Misure](measures.csv) · [Eventi minimizzati](times.csv) · [Prove JVM](native.txt) · [Scadenze Flutter](clock.txt)

I file `.in` e `.patch` sono sonde isolate. Il prodotto sul ramo tecnico coincide con `76ecaf5`. Nessuna sonda è nel percorso di compilazione. Si usa il banco [field50](../../../experiments/wifi_direct_offline_lab/field50/README.md) con SDK già presenti, cache Flutter offline e dati nuovi. Linux, JDK 17.0.21.1, Android SDK 36 per i tipi, Kotlin 2.2.20, Flutter 3.47.4, Dart 3.13.3, SQLite 3.53.4. [Impronte del kit](../../../experiments/wifi_direct_offline_lab/field50/strumenti.sha256). Servono `ANDROID_HOME`, `FLUTTER_ROOT` e `KIT`, quest’ultima directory con `kotlinc/bin/kotlinc`, AndroidX core, JUnit 4.13.2 e Hamcrest 1.3. Nessuna APK o esecuzione su telefono.

## Controllo rapido senza Flutter

Dalla radice del ramo tecnico. Il [controllo delle ricevute](audit.py) confronta le tabelle, i criteri temporali e gli istanti di taglio e recupero. [coverage.py](coverage.py) ricava i tempi di esposizione confrontando secondo per secondo i calendari del controller. Entrambi leggono soltanto i file locali. Non eseguono di nuovo l’app. Nessuna tabella aggregata può sostituire l’osservazione della radio reale.

```bash
(
  cd docs/outdoor-50/indagine
  sha256sum -c SHA256SUMS
  python3 -B audit.py
  python3 -B coverage.py | cmp - coverage.csv
)
```

## Lettura dei risultati

- `runs.csv` identifica ogni prova con una coppia app/banco, ordine, opzioni, rete locale, parametri diversi dai valori comuni, exit e SHA-256 del riepilogo locale verificato. L’impronta distingue l’esecuzione originale. Tempi, firme, ruoli e SHA dei commit locali possono variare. Usare `trees.csv` per ricostruire gli alberi, `SHA256SUMS` per verificare i file consegnati. I commit delle varianti sperimentali non sono pubblicati.
- `measures.csv` riporta millisecondi. Celle vuote indicano una misura non applicabile o non conclusa. `beforeMs` è l’attesa osservata dal distacco alla richiesta o al ritorno. `backMs` misura fino a due contatti per telefono (uno per superstite in Apart) o allo scadere dei 45 s. Il leggero eccesso temporale al timeout è un BLOCK. `newScans` conta le nuove scansioni, quindi può essere zero se il telefono stava già cercando. `matrixBackMs` cronometra un **nuovo movimento** dopo il recupero, separato da `backMs`. `firstSixMs` parte invece dall’ultima conferma nel caso di una nuova ammissione.
- `changes` conta le matrici successive completate. `maps6` e `maps2` includono anche i controlli visivi iniziali. `targetDirections` indica quanti versi devono essere aggiornati **dopo** il rientro. In Apart e Islands non esiste una coppia già connessa da mantenere durante la separazione. Scansioni e dial sono sommati sui due superstiti o sui tre telefoni delle prove Islands. `maxFreshAtFinishMs` è il massimo delle guardie completate, solo nei PASS. La durata del tratto stabile è osservata a parte. Una coppia rilasciata resta una bocciatura anche dopo il recupero. Le righe di `times.csv` usano il cronometro del caso, non gli orologi delle persone. Lettere e ordine sono etichette locali riassegnate. Identificare il ponte dai due socket. Un evento senza istante è un riscontro aggiuntivo, senza ordine implicito.
- Ogni caso field50 usa controller Flutter e widget della mappa, Bridge e Room Kotlin, adattatore compilato contro l’SDK, TCP loopback, SQLite locale col percorso B4. Radio, callback, GPS e supporto al Keystore sono simulati. Controllo di entrambe le direzioni della coppia alle notifiche e ogni 100 ms. Sei direzioni fra tre autori, due fra i superstiti di Apart, nome atteso, campione mosso, età fresca fino a 15 secondi interi e marker effettivi. Massimo 12 s per movimento, 45 s per il recupero, almeno 35 s di variazioni dopo il rientro. Nessun recupero successivo cancella una perdita.
- Il seme +49 passa prima di ogni caso, anche quando il caso successivo è rosso. Il banco registra anche errori `closeLink` in fase di Stop e teardown. Sono contati separatamente per il caso nella tabella delle esecuzioni. Nei casi di nuovo ingresso precedono la nuova richiesta o seguono il verdetto. In Apart il primo coincide con lo Stop del fondatore, prima di riavvicinare i due superstiti. Il [comportamento di Stop già isolato](../b5.md#cosa-ho-tenuto-sotto-osservazione) invalida la generazione, poi finish chiude il contatto. Non ho classificato queste righe come rifiuto dell’autenticazione. Verificati exit, impronta locale e checkout puliti all’inizio e alla fine. Nessun log grezzo è incluso.

## Preparazione

Dalla radice del ramo tecnico contenente questo deposito, usare un clone con le revisioni indicate disponibili. Ogni nome si prepara una volta in una directory temporanea. La riga di commit locale serve al controllo di integrità del banco e rimane staccata da ogni ramo.

```bash
set -euo pipefail
export JAVA_OPTS="-Xmx850m -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2"
studio="$PWD/docs/outdoor-50/indagine"
banco=experiments/wifi_direct_offline_lab/field50
base49=b292a7e79a1246bf8bde92a3204d24f366152966
tmp=$(mktemp -d)
prepara_variante() {
  local sigla base modifiche albero app nome
  IFS=, read -r sigla base modifiche albero app < <(grep "^$1," "$studio/trees.csv")
  test "$sigla" = "$1"
  git worktree add -q --detach "$tmp/$sigla" "$base"
  for nome in $modifiche; do
    git -C "$tmp/$sigla" apply --index "$studio/$nome"
  done
  test "$(git -C "$tmp/$sigla" write-tree)" = "$albero"
  if [[ -n "$modifiche" ]]; then
    git -C "$tmp/$sigla" -c user.name=Codex -c user.email=noreply@github.com \
      commit -qm "Prova locale $sigla"
  fi
  test "$(git -C "$tmp/$sigla" rev-parse HEAD:ConvoyMeshApp)" = "$app"
}
echo "$tmp"
```

Esempio per `endT`. L’app T usa il controller modificato solo nella copia locale. Il banco End osserva la fine della terza ricerca privata. Per un’altra riga di [runs.csv](runs.csv) sostituire i due nomi, `BANK_NET`, lo scenario e le sole variabili della colonna `environment` in una shell pulita. Lasciare distinti app, seme e banco. Non riutilizzare contemporaneamente la stessa rete e gli stessi checkout.

```bash
prepara_variante T
prepara_variante End
git worktree add -q --detach "$tmp/old" "$base49"
FIELD_SQL=1 B5_RX_MS=60 B5_LEAD_MS=820 BANK_NET=187 \
  AFTER_SCAN=1 ONE_OWNER=0 SOURCE_SHA=$(git -C "$tmp/T" rev-parse HEAD) \
  bash "$tmp/End/$banco/gate.sh" \
  "$tmp/T/ConvoyMeshApp" "$tmp/old/ConvoyMeshApp" "$KIT" b5Back:012:11
```

Verificata la ricostruzione di ogni albero della tabella, anche con più patch in ordine. Per evitare interferenze usare una rete loopback e una directory di build diverse per prova. Le esecuzioni possono condividere risorse della macchina ospite. Le differenze di pochi millisecondi non misurano il vantaggio fra politiche. Un exit 1 rimane tale. Nelle prove negative leggere il motivo, senza abbassare soglie o sostituire un caso con un altro. L’infrastruttura di prova originale rimuove lo stato sintetico a fine esecuzione. Rimuovere solo le copie temporanee create per lo studio con `git worktree remove` dopo avere verificato che siano pulite.

### Come rifare il confronto a 107 s

Dopo la sola preparazione iniziale, indipendentemente dall’esempio T. Il ciclo riutilizza le copie di prova solo in sequenza. Sono quattro righe identiche tranne il controller e il ritardo dopo la scoperta. Il valore atteso per `delayZ` è un fallimento temporale. Verificare che in quel caso il mancato recupero avvenga allo stadio `back`, che il seme +49 sia passato e che il riepilogo mostri il ritardo applicato. L’uscita 1 da sola non basta.

```bash
for variante in Y Z Roles Late; do
  [[ -d "$tmp/$variante" ]] || prepara_variante "$variante"
done
if [[ ! -d "$tmp/old" ]]; then git worktree add -q --detach "$tmp/old" "$base49"; fi
for caso in gapY gapZ delayY delayZ; do
  IFS=, read -r nome app prova scenario net opts atteso resto < <(grep "^$caso," "$studio/runs.csv")
  test "$nome" = "$caso"
  test "$opts" = "BACK_S=107 ONE_OWNER=0"
  esito=0
  FIELD_SQL=1 B5_RX_MS=60 B5_LEAD_MS=820 BANK_NET="$net" BACK_S=107 ONE_OWNER=0 \
    SOURCE_SHA=$(git -C "$tmp/$app" rev-parse HEAD) \
    bash "$tmp/$prova/$banco/gate.sh" \
      "$tmp/$app/ConvoyMeshApp" "$tmp/old/ConvoyMeshApp" "$KIT" "$scenario" || esito=$?
  printf '%s exit=%d atteso=%s\n' "$caso" "$esito" "$atteso"
  test "$esito" = "$atteso"
done
```

### Quale ipotesi cambia

| Configurazione | Differenza rispetto al controllo |
|---|---|
| B5, P, V | `76ecaf5`, [rinvio limitato già proposto](../b5/proposta.patch), [nessuna rotazione della coppia nel trio](pair.patch). Edge è il banco immutato `cac0dd7`. Confronti B5 e P preesistenti in [matrix.csv](../b5/matrix.csv) e [transitions.csv](../b5/transitions.csv). |
| [Long](long.patch) e [Leave](leave.patch) | Stesso banco Edge, richiesta dal client 290 s dopo l’uscita, lettura di almeno 18 s, allineamento al pulse. Si osservano 310 s dopo il ritorno. `DROP_OLD=1` usa la revoca esplicita sul garante. `SELF_WITHDRAW=1` sostituisce lo Stop con il ritiro del titolare e richiede consegna, assenza di dati e riduzione a due membri prima del nuovo invito. Ogni ritorno dopo chiusura esige nuova identità e doppio consenso. |
| [Back](back.patch) | Su `e730986` scegliere il client verificato assegnato alla prima scansione, interromperne la radio, conservare l’uscita attiva e renderlo nuovamente raggiungibile. `b5Mute` sopprime solo la consegna dell’istanza TXT privata presente all’allontanamento. La registrazione successiva è visibile. Nessun pacchetto P9 viene cambiato. |
| [Roles](roles.patch) e [End](end.patch) | Ripetere con il seed 1 del backoff B2. Le chiavi restano casuali. `ONE_OWNER=1` converte il secondo sorteggio GO consecutivo in scanner nella sola fixture, mantenendo l’attesa. `BACK_S` sceglie il rientro dalla rilevazione della coppia superstite. `AFTER_SCAN=1` sincronizza invece al rilascio dopo la terza scansione del disperso. Osservare sia `releasedAfterThird` sia `outsideMs`. |
| [S](scan.patch) e [T](split.patch) | S usa una scansione ordinaria da 16 s dopo la scadenza di una finestra privata vuota, se il ritardo estratto è almeno 16 s e la radio è stata rilasciata. Il contatore di backoff avanza. La scansione sostituisce l’attesa e il sorteggio successivo può cambiare. T riduce a 16 s il tratto da proprietario nelle ripetizioni tardive del trio. Inviti pubblici e primo recupero guidato conservano la precedenza. |
| [Apart](apart.patch) | Dopo il primo triangolo interrompere la visibilità reciproca di B e C, terminare l’uscita su A, verificare che sia fermo e che i due superstiti isolati siano privi di diretti. Ripristinare la portata reciproca dopo 111 s. Richiedere collegamento entro 45 s, identità immutate, nessun SAS, movimenti e marker a due per almeno 35 s. Scelti volutamente semi 1 e 3 e ritorno durante il tratto da proprietario del primo client, in base alle finestre nominali di B5 e T. Cambia il ruolo iniziale assegnato dalle chiavi, non il confronto dei tempi dopo i primi tentativi. |
| [U](pre.patch) | Solo dopo una perdita in un trio, un tentativo privato vuoto e un’attesa estratta di almeno 16 s. Se il sorteggio dopo una scansione è da proprietario, usare gli ultimi 8 s dell’attesa per il controllo già presente in B2. Se non trova nessuno segue la finestra esistente da 40 s. Dopo una finestra vuota da proprietario si cerca subito come in S. `endU` ripete il caso al rilascio, `gapU` fissa il ritorno a 107 s per mancare il controllo aggiuntivo, `apartU` verifica i superstiti. |
| [Early](early.patch) | Rientro immediatamente dopo il rilascio della **prima** ricerca guidata, sorteggio B2 con seme 3. Scelto per indagare il tratto iniziale di 48 s senza ricerca in [clock.txt](clock.txt). Nessuna attesa di consenso. |
| [W](sooner.patch) | Unica differenza rispetto a U, eseguire il controllo da 8 s appena l’attesa estratta può contenerlo, anche nella fascia 8–12 s. Non cambiano gli intervalli estratti né l’algoritmo casuale. Il numero di sorteggi può cambiare perché dopo un’offerta rimasta vuota si cerca direttamente. Ripetuti ingresso tardivo, ingresso subito dopo il controllo, caso iniziale e superstiti. |
| [Mirror](mirror.patch) | Stesso seme 3 di Early. Isolare questa volta il client che ha ricevuto il ruolo di successore. Attendere 8 s, verificare che entrambi i gruppi siano privati e già formati sul banco. Rendere di nuovo visibile la radio. Registrare anche la ricerca brevissima iniziale. |
| [X](after-owner.patch) | Dopo una perdita di collegamento, se una finestra privata da proprietario del trio si è esaurita senza connessioni, cercare subito anche quando l’attesa estratta è inferiore a 8 s. Negli altri casi valgono le condizioni di W. |
| [Islands](islands.patch) | Estensione di Apart. Nessuno dei tre termina. Dopo il primo triangolo sospendere la portata reciproca e segnalare la perdita del gruppo al ponte. Dopo 75 s dalla caduta dei contatti ripristinare la portata dei tre. Semi 5, 1, 3. Valgono gli stessi requisiti di prima, ora con sei flussi aggiornati e tre coppie sorvegliate dopo il recupero. Nessuna iniezione di rifiuti, errori GPS o callback mancanti al ritorno. |
| [Y](cover.patch) | Parte da B5. Su un tentativo privato del trio concluso senza compagni dopo una perdita si estrae il ruolo successivo una volta sola. Se segue un’offerta, si ascolta durante l’attesa dopo un’offerta o negli ultimi 8 s di un’attesa sufficiente dopo una ricerca. Se segue una ricerca dopo un’offerta, si anticipa l’inizio mantenendo il termine. L’offerta programmata conserva la finestra ordinaria da 32 s. La verifica iniziale del successore conserva i 40 s di B2. Verificato prima sul controller e poi su field50. |
| [Z](rest.patch) | Come Y, con 8 s di pausa dopo un’offerta vuota quando il ritardo estratto è almeno 16 s. Si confrontano i medesimi sei casi di X, inclusi i due ruoli, il mancato incontro di due superstiti e il distacco di tutti. |
| [Late e LateEarly](delayed.patch) | Stessi banchi Roles a 107 s ed Early al rilascio, con un ritardo di 6 s sulla consegna al controller degli eventi `peers_updated` non vuoti per il solo client rientrato. Rimangono invariati l’annuncio, l’adattatore, il contenuto, l’ID di sessione, il percorso TCP, le soglie e lo scorrere degli altri eventi. `postponed` e `delivered` contano gli elenchi trattenuti e consegnati. `listDelayMs` riporta il tempo effettivo. Il ritardo non è una stima del tempo DNS-SD su Android. |
| [F](fresh.patch) e [Fault](fault.patch) | F forza una sola sostituzione del medesimo annuncio privato nel tratto finale della finestra, se il ponte ha una sola connessione verificata e nessun invito. Fault rifiuta una volta la rimozione durante questa operazione senza trattenere alcun annuncio. Il ritorno doveva trovare la coppia originale. |

### Motore e timer

```bash
prepara_variante B5
prepara_variante P
prepara_variante V
bash "$studio/native.sh" "$tmp/B5" "$KIT"
bash "$studio/clock.sh" "$tmp/B5"
bash "$studio/clock.sh" "$tmp/P"
# S, F, T, U, W, X, Y e Z in checkout dedicati. Esempio per T.
[[ -d "$tmp/T" ]] || prepara_variante T
(cd "$tmp/T/ConvoyMeshApp" &&
  flutter --no-version-check pub get --offline --enforce-lockfile &&
  flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart \
    --name 'B2 |verified relay loss|isolated successor|Stop cancels the private|one BUSY retry|healthy pair in a trio|trio lease expires|roster growth|two members keep')
# Controprova V. Accertarsi che i quattro test originali segnalati restino rossi.
v_exit=0
bash "$studio/clock.sh" "$tmp/V" || v_exit=$?
test "$v_exit" = 1
```

[Script nativo](native.sh) e [fixture](Study.kt.in). JVM host, oggetti P9 reali e journal sintetico della suite del progetto. `FLOW` misura le scritture emesse, inclusi controlli e pulse. `roomRounds` conta lotti FIFO, non RTT fisici. Il modello B usa un contatto separato per l’introduzione e lo chiude prima del nuovo collegamento privato. `introFrames` è contato a parte. I flag 1 e 5 consentono entrambi la condivisione. Il 5 include anche lo storico precedente. A parità di canale il volume in byte può variare con le firme. Il riavvio dalle copie ricostruite ha riprodotto i 25 esiti e contatori, esclusi i byte. `MIX` carica anche la Room della proposta rinominata per la coesistenza sulla JVM. Sono verificati i messaggi nativi, non due APK. `AGE` avanza la data simulata di sette giorni e riavvia le repliche con un nuovo tempo monotono. Gli otto `STOCK` sono metodi originali della [suite P9](../../../ConvoyMeshApp/android/app/src/test/kotlin/com/example/convoy_mesh/SharedOutingIntegrationTest.kt).

[Script Flutter](clock.sh) e [scenari](Clock.dart.in). Controller vero, effetto della ricezione temporizzato dopo la decodifica simulata su MethodChannel. `before` consegna l’avviso 1 ms prima della decisione, poi una chiusura. `absentAtDecision` lo lascia assente fino alla decisione. `silent` separa i 30 s di silenzio dalla ricerca volontaria. `oldTicket` e `extraTicketFull` distinguono uno e due compagni presenti su quattro titoli. `complete` è il controllo con tre su tre. Le sei verifiche originali e i 15 controlli mirati per le altre varianti sono riportati in [clock.txt](clock.txt).

La [controprova delle varianti da U a Z](Timing.dart.in) usa le stesse classi di prova del progetto. Avanza il tempo simulato sul controller dopo una perdita verificata. Imposta gli intervalli del caso discriminante. A 1 ms dalla scadenza del controllo prova Stop e riconoscimento su due esecuzioni separate. Verifica anche due rifiuti del rilascio da parte della radio simulata e lo scambio di ruolo a finestra vuota. Per Y e Z si verifica la chiusura dell’offerta ordinaria a 32 s e per Z anche la pausa di 8 s successiva. Nessuna negoziazione nativa è dedotta da questa prova.

[Occupazione prevista](Duty.dart.in). La prima associazione è simulata come client. Dopo il distacco, i tempi e i ruoli delle ricerche successive sono quelli del controller con `SharedOutingRetry(Random(seed))`. Nessun incontro per 300 secondi, nessun errore radio e conferme di rilascio immediate. Campionamento ogni secondo a partire da zero, fino a 299 incluso, con tutte le transizioni su confini interi. `S` ricerca, `G` offerta, `-` nessuna sessione. `active` è la somma dei secondi con una sessione richiesta. `longestNoScan` include attese, offerte e fine osservazione. `starts` esclude il contatto iniziale. I semi controllano il sorteggio della radio, mai le chiavi. Durate teoriche da confrontare solo con la stessa simulazione. Ricalcolati i totali dalle transizioni nei 28 calendari. Il primo controllo temporale scritto per il solo scanner presumeva almeno 40 s di scansione. Estendendolo al successore ha segnalato 35 s totali sulla base con seme 3. Il valore resta visibile. Ora si verifica che la finestra guidata sia esattamente di 40 s nel **ruolo assegnato** e alla scadenza attesa in entrambi i casi. Restano invariati i criteri funzionali del banco.

```bash
prepara_variante U
prepara_variante W
prepara_variante X
[[ -d "$tmp/Y" ]] || prepara_variante Y
[[ -d "$tmp/Z" ]] || prepara_variante Z
for variante in B5 T U W X Y Z; do
  (
    cd "$tmp/$variante/ConvoyMeshApp"
    flutter --no-version-check pub get --offline --enforce-lockfile
    mkdir -p build
    for prova in Duty Timing; do
      if [[ $prova = Timing && ($variante = B5 || $variante = T) ]]; then continue; fi
      sed '/^void main() {/,$d' test/shared_outing_controller_test.dart >build/measure_test.dart
      cat "$studio/$prova.dart.in" >>build/measure_test.dart
      flutter --no-version-check test --no-pub -r expanded --dart-define="STUDY=$variante" build/measure_test.dart
    done
  )
done
```

### Confronto delle opportunità originarie

[Calcolo](coverage.py) · [Tabella](coverage.csv). `successor=true` indica il client incaricato di sostituire il ponte. `lostOwner` e `lostScan` misurano i secondi in cui B5 offriva o cercava e la variante non svolgeva la stessa azione. `newScanInWait` misura solo le scansioni nei tempi morti di B5. Su Y e Z verificare la conservazione di **ogni** secondo originario, a ruoli invariati, non solo il totale. Il confronto non include i ritardi del sistema operativo.

```bash
python3 -B "$studio/coverage.py" >"$tmp/coverage.csv"
cmp "$tmp/coverage.csv" "$studio/coverage.csv"
(cd "$studio" && sha256sum -c SHA256SUMS)
```
