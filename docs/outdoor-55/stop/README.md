# Outdoor +55 · Stop P2P · delta per CM_Work1

[Mandato unico](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8229173011) · [GO condizionato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8232854730) · [Review precedente](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8231973796) · [Delta applicabile](stop.patch) · [Ricevuta e hash](bench.txt)

**Produttore, 30 dicembre 2026. Correzione del solo test.** La [Candidate 52829872032/1](https://github.com/Arduino89/convoy-mesh/actions/runs/52829872032) resta fallita. Su GitHub il [job release-candidate](https://github.com/Arduino89/convoy-mesh/actions/runs/52829872032/job/163536572869) ha eseguito il checkout di `10d36cb` dalla richiesta di `2dac9a3`. Al passo 12 si è fermato con 586 test superati e uno fallito. Build Release e archiviazione saltate, zero artefatti. [invite-methodchannel-api35](https://github.com/Arduino89/convoy-mesh/actions/runs/52829872032/job/163536573380) riuscito sul sorgente precedente. Quel risultato resta associato al suo run.

## Causa verificata

Il test Dart legge il testo Kotlin. Il blob del test `b64ea8cd02f1e2502cc52af542ac483adeed6129` era identico sulla vera +54 e sulla prima +55. Il vecchio controllo passa leggendo l’adattatore +54. Sulla prima +55 fallisce anche in isolamento a `wifi_direct_android_sequence_test.dart:94:5`. Cercava le chiamate con listener letterale `null`. In [releaseP2p](https://github.com/Arduino89/convoy-mesh/blob/7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa/ConvoyMeshApp/android/app/src/main/kotlin/com/example/convoy_mesh/ConvoyWifiDirectLabAdapter.kt#L1333) la P1 passa invece il listener tramite `request`. L’invio avviene anche senza osservatore attivo. Solo una diagnosi attiva registra le risposte.

Riusati il test esistente, il banco field50 e il codec. Il [test corretto](https://github.com/Arduino89/convoy-mesh/blob/7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa/ConvoyMeshApp/test/wifi_direct_android_sequence_test.dart#L72) controlla annullamento delle risposte pendenti, passaggio della sonda, invio e callback, ordine di stop, cancel, remove e verifica, chiusura del canale e unico successo per assenza del gruppo. Nessuna modifica produttiva, di soglie, permessi, profilo, richiesta o pipeline.

| Oggetto | Prima | Dopo |
|---|---|---|
| Sorgente | [10d36cbd6c4c1c69fb075f6f48cc5c43f9d93f75](https://github.com/Arduino89/convoy-mesh/commit/10d36cbd6c4c1c69fb075f6f48cc5c43f9d93f75) | [7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa](https://github.com/Arduino89/convoy-mesh/commit/7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa) |
| Albero Git | `1a87126144ffe79321439c98c04fe87f96e4130e` | `f3df1cb7a18129a1182ebc7a7328aa0ab8fbc2c9` |
| ConvoyMeshApp, test inclusi | `20d0b5964c4f51ebc626a411a7524d9229d085ae` | `6b9cd5a5c96e64719b1081484f7f7578126db375` |

Verificata la catena dalla +54 `0211d69` al cumulativo Work `cb4b5eb`, albero `4a2e42e9c89414073e5344fa1a5a32084789aabd`, app `bb424d6efbe7f040ab2df56e5c9839ba7cff36e0`. Da lì a `10d36cb` cambia solo pubspec. Da `10d36cb` a `7a3e1f7` cambia solo il test. Commit recuperato per SHA da GitHub e confrontato con l'albero collaudato. Applicazione della patch e inversa verificate. Il ramo documentale conserva l'app +46.

## Prove e limiti

- **Statica eseguita da Flutter.** Il file passa 6/6. [Sei mutazioni in copie temporanee](controls.py) falliscono per asserzione, incluse inversione stop/cancel, cancel omesso, listener forzato a null, guardia disabilitata rimossa, successo anticipato e predicato di assenza invertito.
- **Suite Flutter host.** 587/587, uscita Flutter 0. Analisi con le opzioni della Candidate, uscita 0, 5 warning e 16 info in altri file. Nessun errore. I due comandi sono stati avvolti da una shell di login che ha restituito 1 in uscita. Verificati i codici dei processi prima del logout e riprodotto il solo errore `clear_console` in `.bash_logout` con `exit 0`.
- **Runtime JVM.** [Probe](StopProbe.java) sull’adattatore Kotlin compilato contro SDK 36 con codec Flutter, piattaforma simulata API 28, timer e manager finti. 12/12. OFF, ON e P1 chiusa con `p1Seal`, ciascuna con assenza, doppio BUSY seguito da assenza, presenza persistente e nessuna risposta. La creazione pendente riceve una sola cancellazione. Una risposta tardiva non la riattiva. Il rilascio prosegue anche con eccezione simulata sul clear e rifiuto del cancel. Verificati i listener sulle quattro richieste e gli esiti registrati solo in ON. Anche dopo ACK di remove, presenza o silenzio danno quattro verifiche e `P2P_CLEANUP_INCOMPLETE`. Lo stesso Stop può poi riuscire con assenza confermata. Nel banco, dopo il primo caso negativo, è stato necessario completare quel retry prima della prova seguente perché il cleanup pendente è condiviso. Nessun reset forzato.
- **Preflight locale.** Su una copia temporanea della richiesta con il solo SHA aggiornato, verificati HEAD, versione, profilo e destinatario. Cache remote da ricontrollare nel gate. Il certificato di trasporto supera il minimo di 24 ore ma scade il **7 gennaio 2027 alle 15:05:25 UTC**. Nessuna modifica al certificato.
- **Limiti.** Il test Dart dipende dalla forma del codice. Il probe verifica le chiamate e le risposte simulate. Restano da provare il framework Android reale, il rilascio radio fisico, RF, GPS e la nuova P1 EU su due telefoni. Nessuna compilazione APK, firma, pubblicazione, chiamata PostHog o prova fisica in questo intervento.

## Riproduzione

Dalla radice della PR con Flutter 3.47.4, Dart 3.13.3, dipendenze in cache, Python 3, JDK 17 e [kit field50](../../outdoor-54/b6/README.md) Kotlin 2.2.20, SDK 36, `FLUTTER_ROOT`, `ANDROID_HOME`, `KIT`. Il primo blocco permette la review del delta anche senza SDK. La copia di lavoro temporanea è dedicata alla prova.

```bash
set -euo pipefail
proof="$PWD/docs/outdoor-55/stop"
base=10d36cbd6c4c1c69fb075f6f48cc5c43f9d93f75
fixed=7a3e1f78d854e95f60bfab2a7dc65f41f43e20fa
file=ConvoyMeshApp/test/wifi_direct_android_sequence_test.dart
(cd "$proof" && sed -n '/^sha256$/,$ p' bench.txt | tail -n +2 | sha256sum -c -)
git fetch origin "$fixed"
test "$(git rev-parse "$fixed^")" = "$base"
test "$(git diff --name-only "$base" "$fixed")" = "$file"
git diff --exit-code "$base" "$fixed" -- . ":(exclude)$file"
git diff --full-index "$base" "$fixed" | cmp - "$proof/stop.patch"
lab=$(mktemp -d)
git worktree add --quiet --detach "$lab/source" "$base"
cd "$lab/source"
git apply --check "$proof/stop.patch"
```

```bash
(cd ConvoyMeshApp && flutter pub get --offline --enforce-lockfile)
if (cd ConvoyMeshApp && flutter test --no-pub -r expanded test/wifi_direct_android_sequence_test.dart --plain-name 'native Stop cancels the pending reply and requests P2P cleanup') > "$lab/red" 2>&1
then exit 1
fi
grep -F 'wifi_direct_android_sequence_test.dart 94:5' "$lab/red"
grep -F 'manager.stopPeerDiscovery(channel, null)' "$lab/red"
git apply --index "$proof/stop.patch"
test "$(git write-tree)" = "$(git rev-parse "$fixed^{tree}")"
(cd ConvoyMeshApp && flutter test --no-pub -r expanded test/wifi_direct_android_sequence_test.dart)
python3 -IB "$proof/controls.py"
bash "$proof/stop.sh"
(cd ConvoyMeshApp && flutter test --no-pub --reporter compact)
(cd ConvoyMeshApp && flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings)
```

**Prossimo gate** — CM_Work1 verifica il delta rispetto a `10d36cb`. Jarvis coordina l’eventuale nuova richiesta sull’esatto sorgente corretto. La vecchia run resta legata al test precedente. B6 OPEN / RF_UNVERIFIED.
