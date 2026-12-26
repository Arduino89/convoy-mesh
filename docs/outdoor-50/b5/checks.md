# B5 · ricevute locali e riproduzione

[Banco](../../../experiments/wifi_direct_offline_lab/field50/README.md) · [comandi per ogni esecuzione](invocations.txt) · [mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8080162296) · [rapporto](../b5.md)

Linux, OpenJDK 17.0.21.1, SDK Android 36, Kotlin 2.2.20, Flutter 3.47.4, Dart 3.13.3, SQLite 3.53.4. Verificate le sette [impronte degli strumenti](../../../experiments/wifi_direct_offline_lab/field50/strumenti.sha256). Nessun dispositivo Android, Gradle, APK o firma. Il sottalbero Android di `76ecaf5` coincide con quello già provato in `12ffc42` (albero `d7f277de12c5a53e7bf52eec11ccfbee6ef9dc3f`). Vale anche per `cf508a1` e `7b72ab5` (albero `1161a2316b6d902b3858c727233a13f953e094ec`). **JVM locale e widget Flutter**. La classe `R` usata per la verifica di compilazione su host espone soltanto la costante dell'icona.

## Comandi complementari

Dalla directory ConvoyMeshApp del relativo checkout con la cache offline.

```bash
flutter --no-version-check pub get --offline --enforce-lockfile
flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart --plain-name 'roster growth'
flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart --plain-name 'a requester gets an outcome'
flutter --no-version-check test --no-pub -r expanded --concurrency=1
dart analyze --format=machine lib test
```

| Controllo eseguito | Esito |
|---|---|
| Due casi di crescita, `e7dd69a` | exit 1, entrambi attendevano zero rotazioni e ne hanno vista una |
| Stessi due casi, `9fc00cc` | exit 0, entrambi passano |
| Richiedente, avviso di chiusura assente | `7c7438a` exit 1, semplice stato di coppia. `76ecaf5` exit 0, esito visibile e nessuna persistenza dopo trio riuscito e nuovo distacco del terzo |
| Suite Flutter completa | `9fc00cc` 490/490, exit 0. `12ffc42` 490/490, exit 0. `76ecaf5` 491/491, exit 0. |
| Analisi base `067da52`, primo delta `9fc00cc`, `12ffc42`, `76ecaf5` e tre revisioni della proposta isolata | exit 2 per avvisi su tutti. 0 errori, gli stessi 5 warning e 14 info. Dopo rimozione della radice del checkout e del solo numero di riga, righe ordinate con SHA-256 `7ece447bf7d83ef870a374c01620701e34677acdca4d540bdfee216618d68186` |
| Analisi Dart del banco nel gate | exit 0 prima di ciascuna esecuzione elencata |
| JVM `12ffc42` | 29 file Kotlin, 46/46, exit 0. Eseguita anche la sola SharedOutingIntegrationTest dopo l'aggiunta del caso su canale interno, 28/28 |
| [Variante proposta](proposta.md) | `flutter --no-version-check test --no-pub -r expanded test/shared_outing_controller_test.dart` 69/69. JVM 46/46. Anche 70/70 su `cf508a1` dopo il delta sul richiedente. Tutti exit 0 |

Nei test Flutter alcune richieste simulate delle tessere mappa hanno restituito HTTP 400. La verifica riguarda i marker Flutter, la loro identità, posizione e inquadratura. Non certifica la disponibilità delle tessere o la rete esterna.

Per la JVM si riutilizza lo script locale del banco +50 `bash "$F/native.sh" "$APP" "$KIT" "$NATIVE"`, SHA-256 `30d40aad07e29e02b9fb192dbf8228284bc8d52944c09b0dcc60f777d474d4db`. Qui il corpo eseguibile equivalente per chi non ha la directory di lavoro originale. Impostare percorsi assoluti. `APP` è ConvoyMeshApp. `NATIVE` contiene le tre librerie JVM indicate sotto.

```bash
set -euo pipefail
export JAVA_OPTS="-XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2"
dest=$(mktemp -d "$NATIVE/native.XXXXXXXX")
droid="$ANDROID_HOME/platforms/android-36/android.jar"
engine="$FLUTTER_ROOT/bin/cache/artifacts/engine/android-x64/flutter.jar"
deps="$droid:$engine:$KIT/androidx-core.jar:$KIT/junit-4.13.2.jar:$KIT/hamcrest-core-1.3.jar:$NATIVE/okhttp-4.12.0.jar:$NATIVE/okio-jvm-3.6.0.jar:$NATIVE/lifecycle-common-2.7.0.jar"
cd "$APP/android"
src=app/src/main/kotlin/com/example/convoy_mesh
unit=app/src/test/kotlin/com/example/convoy_mesh
echo 'package com.example.convoy_mesh
object R { object mipmap { const val ic_launcher = 1 } }' > "$dest/R.kt"
"$KIT/kotlinc/bin/kotlinc" -J-Xmx2800m -jvm-target 17 -cp "$deps" -d "$dest/compiled" "$dest/R.kt" "$src"/*.kt "$unit"/*.kt
cp="$dest/compiled:$KIT/kotlinc/lib/kotlin-stdlib.jar:$deps"
cases=()
for file in "$unit/"*Test.kt; do
  base=${file##*/}
  cases+=("com.example.convoy_mesh.${base%.kt}")
done
java -Xmx2200m -cp "$cp" org.junit.runner.JUnitCore "${cases[@]}"
```

## Come leggere le ricevute

Le 69 invocazioni con versione del banco fissata includono riproduzioni sulla base, riduzioni, correzioni intermedie e prototipi isolati. Esclusi i semi, le 68 prove B5 riportano 43 PASS e 25 BLOCK. Le altre 85 prove includono 77 PASS, 4 BLOCK e 4 rifiuti previsti per dato mancante o scaduto. I blocchi restano visibili anche in caso di successiva ripetizione riuscita. Sul prodotto finale `76ecaf5` i due soli BLOCK su 27 casi sono `checkEdgeClient` e `checkEdgeOwner`. Questo conteggio serve a controllare la completezza del deposito. Non è una percentuale di successo sul campo.


- `BANK` è la cartella `experiments/wifi_direct_offline_lab` al commit `bench`. `APP` e `OLD` nei comandi normalizzati di `invocations.txt` sono le radici dei checkout, rispettivamente `SOURCE_SHA` e `b292a7e79a1246bf8bde92a3204d24f366152966`. `KIT` è la directory del kit. La JVM del banco usa `JAVA_OPTS="-Xmx850m -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2"` per preparare Kotlin. I percorsi transitori sono sostituiti da nomi logici.
- Ogni riepilogo è stato controllato con `sha256sum -c summary.sha256`, verifica dei checkout puliti, seme +49 superato ed exit coerente. L'impronta è quella della singola prova locale. Orologi, chiavi e ritardi cambiano a ogni esecuzione. Il confronto usa gli stati osservati. Le varianti isolate hanno commit locali ricostruibili per albero come [descritto qui](proposta.md).
- [Matrice](matrix.csv) e [transizioni](transitions.csv) usano le lettere dei ruoli sintetici. `order` è una stringa. 0/1/2 = A/B/C, nell'ordine fondatore, secondo, terzo alla partenza. I tempi delle transizioni dopo la conferma sono in ms rispetto a `lastTapBenchMs`. `otherDecision` è il primo pulse osservato del compagno o il suo rilascio, `elapsedDecisionFromRoster` la differenza dall'elenco. Un valore negativo indica un tick anticipato. `firstTrio` misura la presenza. `firstSixMs` richiede anche dati attuali e nomi. Le colonne `visible6` includono anche la formazione iniziale, ove prevista. Gli zeri di `zeroSamples100ms` riguardano il periodo osservato dopo una rottura. Campo vuoto significa non osservato o non applicabile.
- [Inviti](invitations.csv) elenca in ordine anche il primo insuccesso di B. `checkedExtra` riguarda il pannello dei soli inviti aggiuntivi. [Scadenze](deadlines.csv) distingue il timer del secondo slot dal termine complessivo. `bridgeNextPulseFromClearMs` è il primo comando di pulse effettivamente inoltrato. Se il controller decide invece di chiudere si usa `slotDropAfterSasMs`. Le serie separate da `/` seguono l'ordine dei tentativi.
- [Regressioni](regression.csv) conta soltanto i controlli esplicitamente registrati con quel tipo di misura. I casi B3 hanno anche un oracolo specifico su direzioni, filtro e inquadratura. `policyApplied` riporta per ciascun superstite iscritti, presenti, diretto e nome del partecipante uscito. `CONTROL_REJECTED` richiede il fallimento Flutter esatto della sentinella negativa. Un `BLOCK` rimane tale anche se la presenza torna in seguito. Un comando interrotto al primo STOP non esegue le prove elencate dopo.
- [Ripresa](recovery.csv) riassume i casi di rotazione dopo l'ammissione con tre iscritti. `start` è il rilascio del compagno. Tutti i tempi sono relativi all'ultimo consenso. `firstLocalOpen` è l'apertura sul compagno, `firstOwnerOpen` la prima nuova apertura sul ponte originario. `firstOwnerSlotFreed` è il primo passaggio del ponte da due socket autenticati a uno, quale che sia l'uscente. `otherReauthenticated` indica un contatto autenticato del compagno dopo il rilascio, anche con un ponte diverso. I conteggi finali seguono l'ordine sintetico del caso.
- Nelle prove B1 del banco `dda49aa`, `panelHits` registra le occorrenze dell'esito visibile sul telefono richiedente, `falseFailure` rileva un eventuale avviso durante il tentativo riuscito successivo. Nelle scadenze `idleAtMs` e `releasedAtMs` riguardano il controllo locale e il controllo dopo le risposte native. `heldAfterSasMs` è l'intervallo calcolato direttamente dal banco fra l'uscita dal SAS e la richiesta di chiusura. Le differenze ricostruite dalle righe della prova includono anche il tempo necessario al rilevamento.
- Le soglie sono indipendenti dall'esito. `12.000 ms` per i primi sei con sorgenti disponibili e per ciascuna variazione, `60.000 ms` per la finestra, fino a `2.000 ms` aggiuntivi per osservare la pulizia, `45.000 ms` per il riaggancio ove previsto. La continuità vieta un taglio della coppia anche se il riaggancio è rapido. Per gli ingressi si controllano assenza di accesso unilaterale, identità, presenze, campioni distinti e marker. Il supporto live è sintetico e indipendente dall'algoritmo GPS.

### Prove esplorative

[Quindici esecuzioni di sviluppo](exploration.csv) su +51 prima del congelamento. Quattro exit 0, dieci exit 1 e una incompleta con exit 79. Non costituiscono ricevute di accettazione. `base`, `alt` e `field` erano copie temporanee, con riduzioni e durate in evoluzione. In particolare `b5Aged` e `b5Shadow` erano prototipi. L'esecuzione usava `flutter --no-version-check test --no-pub -r expanded` sul file di prova preparato con `FIELD_SQL=1`, scenario, ordine, anticipo e ritardo indicati. Per riprodurre le conclusioni usare esclusivamente le revisioni e i comandi congelati.

### Interpretazione del controllo automatico

`python3 -B "$ENTERPRISE/tools/review_learning_sweep.py" --outcome docs/outdoor-50/b5-outcome.json` controlla la documentazione locale delle decisioni Enterprise. Non è una review di Jarvis. `(cd docs/outdoor-50/b5 && sha256sum -c SHA256SUMS)` verifica le ricevute minimizzate. Le prove contengono solo misure consentite. Nessun dato grezzo dei dispositivi, codice di accesso o contenuto dei database è necessario per rileggerle.
