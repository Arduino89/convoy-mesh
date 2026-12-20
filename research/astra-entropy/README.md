# Project Entropy e Wi-Fi First · decisione Astra

20 dicembre 2026 · Ricerca isolata per la revisione indipendente di Jarvis. **GO per la revisione delle prove. HOLD operativo. NO-GO per il formato P10 attuale come sostituto generale.**

Il risultato più utile per il gruppo è che il fondatore può già sparire dall'esecuzione di una normale ammissione fra delegati. Sono invece ancora aperti il recupero radio reale, la gestione dei posti contesi e l'esclusione senza sponsor. Prima della compressione conviene stabilizzare questi tre percorsi e il funzionamento con Bluetooth spento. Il caso numericamente più favorevole alla compressione è il recupero dello storico. Non estrapolare quel risultato alla durata della batteria.

| Domanda | Evidenza ottenuta | Decisione |
|---|---|---|
| A deve essere presente dopo il bootstrap? | Sulla JVM B e C invitano D ed E isolatamente. D ed E si incontrano senza A. Dopo riavvio quattro superstiti hanno lo stesso stato e cinque record ciascuno. Separatamente viene rimosso B, proprietario della stanza | Riutilizzare P9, provare la ricostituzione radio autonoma e le permutazioni di ruolo |
| Tutti possono sempre invitare ed escludere? | 32 offerte interrotte bloccano la successiva, 19+1+1 non converge, solo lo sponsor revoca il proprio titolo | NO-GO per una garanzia incondizionata. Definire capacità e regola di esclusione |
| Quanto vale il codec? | 960 prove di contabilità Rice. H2 con inoltro di blocchi interi risparmia il 96,32% medio nel modello a un verso. Per il cammino il predittore complesso guadagna solo 12 B su 605 punti rispetto al budget di primo ordine | Studiare prima framing, riconciliazione e delta interi. Nessun vantaggio energetico ancora misurato |
| È lossless e inoltrabile? | I sei campi coincidono sui percorsi simulati, ma quattro limiti del dominio P9 falliscono. Falliscono 465 delle 528 ricostruzioni di suffisso legittime nel prototipo | NO-GO per dati generali e redazione parziale. Conservare firme e storico P9 |
| Quanto vale il live? | −48,29% nella stima originale, −40,16% nel modello alternativo con firma per supporto | HOLD sul gate 45%. Separare presenza e freschezza, Live-AEAD escluso |
| La rete resta disponibile ed efficiente? | Nella simulazione nominale di coppia il primo tentativo complementare porta il recupero entro 120 s da 87,15% a 98,85%, con vista obsoleta scende a 72,6%. A 20 lo storico può convergere mentre 300 direzioni su 380 non hanno mai live | Direct stabile a tre come riferimento. Condizionare Aware e multi-hop a prove fisiche. Nessuna promessa di portata, continuità o autonomia |

## Leggere in ordine

1. [Audit funzionale](AUDIT.md) con classificazione, responsabilità del codice, riproduzioni, conseguenze e alternative minime.
2. [Dossier sperimentale](MISURE.md) con formule, contabilità del traffico, limiti delle prove e casi negativi.
3. [Architettura di rete](RETE.md) con membership, partizioni, GO, API Android, limiti di servizio e simulazioni.
4. [Energia, soglie, piano fisico e sequenza Codex](COLLAUDO.md). Decisioni riservate a Cama e review indipendente.
5. [Risultati leggibili](results/) e [manifest di questa consegna](MANIFEST.sha256). Lo SHA del commit e del manifest sono nella ricevuta della PR.

## Provenienza e limiti

- Mandati letti integralmente [7750105713](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7750105713) e [7766542692](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7766542692). Consultate le fonti operative e di governance correnti. Materiale riservato escluso dal deposito.
- PR #10 aperta in bozza, experiment/wifi-direct-offline-lab-20261121, [HEAD 1d4a133](https://github.com/Arduino89/convoy-mesh/tree/1d4a133ff78d30de6447846268f034ed77819a48). [README](https://github.com/Arduino89/convoy-mesh/blob/1d4a133ff78d30de6447846268f034ed77819a48/README.md), [CONTINUITY](https://github.com/Arduino89/convoy-mesh/blob/1d4a133ff78d30de6447846268f034ed77819a48/CONTINUITY.md), [contratto diagnostico](https://github.com/Arduino89/convoy-mesh/blob/1d4a133ff78d30de6447846268f034ed77819a48/docs/diagnostic-study-contract.md) e [laboratorio](https://github.com/Arduino89/convoy-mesh/tree/1d4a133ff78d30de6447846268f034ed77819a48/experiments/wifi_direct_offline_lab).
- [Collaudo +45](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7700830024) e [seguito](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7701606688) sono evidenze fisiche pregresse di problemi di aggancio e posizioni sulla beta distribuita, non un test di +46. Candidato [Outdoor +46, 7ba7cfd](https://github.com/Arduino89/convoy-mesh/commit/7ba7cfd19ae0332e529587647c6208ece6fb6db0) in review. Fino alla testa esaminata, in ConvoyMeshApp cambia solo test/shared_outing_controller_test.dart. Dallo [snapshot R&D 58cf313](https://github.com/Arduino89/convoy-mesh/commit/58cf313cb0768e52790650449e311e723698f858) a HEAD cambiano quattro file del cantiere LAB2 e continuità. Nessuna attribuzione di capacità tra cantieri.
- [Ricevuta Gemini 7766747994](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7766747994) e [archivio completo dei due dossier, script e output](https://github.com/Arduino89/convoy-mesh/tree/a52b5c2ca0ca031e0b575d6ef9102562f8f5befc/research/project-entropy-evidence-20261215). Entrambi gli ZIP sono recuperati, non ricostruiti. Manifest di consegna 34 voci, interni 19 e 10, 31 file decompressi byte-identici. SHA-256 del manifest originale a3a5150936a3d7191b661dd3a0f18730848ff98067b1e3ce8553df1f20367673.
- Nessun accesso diretto agli allegati interni del progetto ChatGPT in questa sessione. Non sono stati individuati ulteriori allegati locali, un audit successivo di Gemini o altri artefatti Entropy nelle fonti GitHub accessibili controllate. Non si può escludere altro materiale fuori da tali canali. Non è stato necessario ricreare gli ZIP. Tutti i nuovi test, modelli e documenti in questa directory sono di Astra. La [tabella prior](results/prior.csv) aggrega 840 prove preesistenti, senza farle passare per una nuova esecuzione.
- Verifiche nuove eseguite su host o in simulazione. Nessun telefono, test RF, misura di batteria, modifica al prodotto o ai servizi. La verifica software di Astra non costituisce review indipendente di Jarvis.

| Archivio originale | Byte | SHA-256 |
|---|---:|---|
| [ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip](https://github.com/Arduino89/convoy-mesh/blob/a52b5c2ca0ca031e0b575d6ef9102562f8f5befc/research/project-entropy-evidence-20261215/archives/ConvoyMesh_ProjectEntropy_RD_Evidence_v1.zip) | 289915 | 3b5d0f2cc8192644cc02ad1df991c302f80b431e7e67a31c80db6e9f03ca2a07 |
| [ConvoyMesh_ProjectEntropy_WiFiFirst_Addendum_v2.zip](https://github.com/Arduino89/convoy-mesh/blob/a52b5c2ca0ca031e0b575d6ef9102562f8f5befc/research/project-entropy-evidence-20261215/archives/ConvoyMesh_ProjectEntropy_WiFiFirst_Addendum_v2.zip) | 53120 | c411d24ebce7a93629cdf5e057de2f381fe8458a24aa86315cfa739fefb3c353 |

## Riproduzione isolata

Bash su Linux, Git, curl, unzip, sha256sum. Partire da questa directory alla revisione indicata nella ricevuta. I comandi non modificano il prodotto. Si usa una directory temporanea esterna con sorgenti pubblici verificati, fixture e chiavi transitorie. Lasciare abilitati gli assert Python. Ambiente di misura Python 3.12.14, cryptography 50.0.0, Kotlin 2.1.20 per i soli test host isolati, JUnit 4.13.2, Hamcrest Core 1.3. Usare un JDK 17 o 21. I test Gradle del prodotto sono distinti dai test JVM qui sotto.

~~~bash
set -euo pipefail
sha256sum -c MANIFEST.sha256
L=$(mktemp -d)
mkdir -p "$L"/{app,gemini,out,jars}
git init -q --bare "$L/source.git"
G=a52b5c2ca0ca031e0b575d6ef9102562f8f5befc
A=1d4a133ff78d30de6447846268f034ed77819a48
git --git-dir="$L/source.git" fetch -q --no-tags https://github.com/Arduino89/convoy-mesh.git "$A" "$G"
git --git-dir="$L/source.git" archive "$A" ConvoyMeshApp experiments/wifi_direct_offline_lab/research/results.csv | tar -xf - -C "$L/app"
git --git-dir="$L/source.git" archive "$G" research/project-entropy-evidence-20261215 | tar -xf - -C "$L/gemini"
E="$L/gemini/research/project-entropy-evidence-20261215"
python3 -m venv "$L/py"
"$L/py/bin/python" -m pip install 'cryptography==50.0.0'
P="$L/py/bin/python"
"$P" -B replay.py "$E" | tee "$L/out/replay.txt"
"$P" -B entropy.py "$E" "$L/out"
"$P" -B policy.py "$L/out"
"$P" -B radio.py "$L/out" "$L/app/experiments/wifi_direct_offline_lab/research/results.csv"
for path in results/*.{csv,json}; do cmp "$path" "$L/out/${path##*/}"; done
~~~

Con una distribuzione Kotlin 2.1.20 già disponibile si può riusarla al posto dell'archivio. Le righe seguenti continuano nella stessa shell.

~~~bash
(
  cd "$L/jars"
  curl -fsSLo kotlin.zip https://github.com/JetBrains/kotlin/releases/download/v2.1.20/kotlin-compiler-2.1.20.zip
  curl -fsSLO https://repo.maven.apache.org/maven2/junit/junit/4.13.2/junit-4.13.2.jar
  curl -fsSLO https://repo.maven.apache.org/maven2/org/hamcrest/hamcrest-core/1.3/hamcrest-core-1.3.jar
  sha256sum -c <<'DIGESTS'
a118197b0de55ffab2bc8d5cd03a5e39033cfb53383d6931bc761dec0784891a  kotlin.zip
8e495b634469d64fb8acfa3495a065cbacc8a0fff55ce1e31007be4c16dc57d3  junit-4.13.2.jar
66fdef91e9739348df7a096aa384a5685f4e875584cce89386a7a47251c4d8e9  hamcrest-core-1.3.jar
DIGESTS
  unzip -q kotlin.zip
)
export PATH="$L/jars/kotlinc/bin:$PATH"
bash jvm.sh "$L/app" "$L/jars" | tee "$L/out/jvm.txt"
ASTRA_LOAD=1 bash jvm.sh "$L/app" "$L/jars" | tee "$L/out/load.txt"
~~~

**Come interpretare il confronto.** Le tabelle CSV e JSON di Astra sono state riprodotte e confrontate byte per byte. I tempi e le lunghezze DER reali nei log non sono vincolati. [jvm.sh](jvm.sh) estrae solo la classe JCA necessaria dal file che contiene anche un adattatore Flutter, riusa le fixture in memoria e le due suite integre. Esito atteso 23 test originali più cinque prove Astra, 28 totali. Le prove negative passano se il limite denunciato è osservato. I test non simulano una misura SQLite o l'esecuzione del framework Android. Il probe opzionale esegue il codice di carico originale del ramo, senza socket o database. Non sommare i 23 test a eventuali suite Gradle che già li includono.
