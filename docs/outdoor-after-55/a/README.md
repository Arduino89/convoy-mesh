# A · Una sola uscita Wi-Fi, oltre all'alternativa BLE

[Mandato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-8285493212) · [Piano e governance](../plan.md). Fase produttore verificata su host. Nessuna autorizzazione di rilascio.

| Oggetto Git recuperabile | Commit | Albero radice |
|---|---|---|
| Outdoor +55 consegnata | [e4c0c1180edacc68e1e7bb5b409873008a500a7d](https://github.com/Arduino89/convoy-mesh/commit/e4c0c1180edacc68e1e7bb5b409873008a500a7d) | `3400cfe827c377e3d456cfe9784581857e4a5f6d` |
| A · rimozione, isolamento CI e prove | [2a36938527f50eb472b7f7cb2481da97bfd88546](https://github.com/Arduino89/convoy-mesh/commit/2a36938527f50eb472b7f7cb2481da97bfd88546) | `28593cd8c1645e9342bfd9b54662369e1e5f6f11` |
| A · checkpoint completo con tre prove TCP recuperate, solo un file test in più | [d7aefab081e1ec225068091a4adad2163f82298f](https://github.com/Arduino89/convoy-mesh/commit/d7aefab081e1ec225068091a4adad2163f82298f) | `1c3aacd461d676564bd1256a26386097996254e6` |

Ogni commit ha per unico genitore la riga precedente. Alla fine di A, albero `ConvoyMeshApp` `75ac1b63e3c9a6f3586e280347aded335ad96c58`, `lib` `9609859ab32363e3f227ba70236b7c88819c9506`. Versione 0.7.7-outdoor+55 e package invariati, nessun nuovo artefatto installabile. Oggetti completi per hash come per la consegna precedente. Il ramo di controllo conserva la sua app storica.

## Dipendenze e decisione

In +55 il pulsante nel Test log apre un percorso distinto con una propria radio, un servizio in primo piano e una schermata mappa. La guardia dell'AppShell blocca la partenza se quel percorso è rimasto attivo. La creazione ordinaria non lo avvia. È stata trovata anche la possibilità nativa di chiedere discovery fuori dall'uscita in assenza di un ID condiviso. Il banco dimostra ora il rifiuto senza sessione, senza runtime o con ID diverso. Nessuna prova che il LAB fosse attivo sui telefoni del collaudo o spiegasse un'anomalia RF.

| Parte della +55 | Operazione e riscontro |
|---|---|
| Route, UI, retention, controller e host LAB, mappa di laboratorio, toggle di build, modalità GPS privata dedicata | Rimossi da lib e dai punti di avvio. Rimossa la dipendenza di Test log dal pulsante. Il consenso EU e le schede P9/P1 seguono il flag posizioni effettivamente acceso. La cartografia volontaria è valutata separatamente in B. |
| Servizio Android LAB, secondo proprietario radio, comandi chiavi e cifratura di prova, annuncio LAB e scansione di ripiego non filtrata | Servizio e dichiarazione rimossi. Restano solo sessioni P9 con preflight, codice stanza valido, ruolo atteso e DNS-SD del gruppo. Nessuna richiesta indipendente della vecchia UI, nemmeno attraverso il canale. |
| Adapter Kotlin e percorsi `wifi_direct_lab` | La compatibilità P9 richiede ancora il bridge eventi e metodi, le richieste di permesso, i due helper stanza, listener e socket TCP. Mantenuti i nomi dei canali, l'istanza DNS-SD `convoy-lab` e il servizio `_convoy-outing._tcp`. `SharedOutingWire` usa la classe `WifiDirectGroupKey`, rimasta identica. Solo il secondo wrapper per inviti sintetici è uscito da main. |
| Uscita ordinaria | Il rientro dai permessi è nella shell. Selettore, pannello, controller, design, BLE, core Kotlin SharedOuting, servizio foreground, `releaseP2p` e registrazione beta verificati sul genitore. Rimangono reset al Wi-Fi disattivato, attesa, annullamento e conferma della scomparsa del gruppo. Nessun cambiamento alle soglie GPS, alla telemetria o a B6/P1. |
| Banco isolato | Invito, ledger e storico sintetico spostati in tool/test. Il target CI debug `.wifilab` è vincolato all'archivio strumentato, senza deroga al preflight. Usa l'anteprima e il servizio reali con campioni sintetici. Verifica una nuova richiesta e un callback successivo alla ricreazione, il listener originale con due eventi di controllo, Stop e riavvio del servizio. L'eco verifica la connessione del canale, non la radio. Il nome di pacchetto del banco e l'etichetta storica Outdoor LAB richiesta dai controlli di distribuzione non abilitano funzioni di laboratorio. |
| Controllo CI | Candidate richiama il build helper del ramo operativo e i due smoke del sorgente. Il vecchio define viene passato dal controllo soltanto a sorgenti che lo dichiarano. Lo smoke Release verifica Test log anche al ritorno da Home e l'assenza del vecchio accesso. Nel controllo upgrade il selettore storico resta fino a +55. Dopo +55 è richiesta la scheda privata associata al flag, con rifiuto del servizio e pulsante pensionati. Intatti i controlli di autorizzazione, credenziali, installazione, dati, permessi, consenso, rete, downgrade e firma. Nessuna richiesta di workflow o modifica agli YAML. |

## Riscontri

- Flutter 3.47.4, Dart 3.13.3. Suite su `2a369385` con 534 successi, poi 3/3 test TCP su `d7aefab0`. Il totale cambia per la rimozione dei casi sul LAB ritirato. Si possono rieseguire sul genitore. Le tre prove recuperate senza cambiare le asserzioni verificano lettura sospesa, scritture ordinate e annullamento del bind. Suite ordinaria con controller simulati per creazione, ingresso, ripresa, permessi, BLE, lifecycle, consensi, arresto e riaggancio. Analisi senza errori, 5 warning preesistenti in gps_pedestrian_filter e 16 info in file invariati. Analisi del file TCP senza rilievi.
- [Confronto grafico](home.sha256) identico 10/10 sullo stesso host, due stili e home a 320×640 e 390×844, più selettore, Crea e Richiedi ingresso. Il pannello che include Riprendi è invariato. Si confrontano i pixel codificati in PNG delle viste dichiarate, non tutti i possibili stati.
- Kotlin/JDK 17 con API Android 36 e flutter.jar. 49/49 JUnit. [Stop simulato](stop/result.txt) con adapter effettivo, codec Flutter e manager simulato, 12/12 tra OFF, ON e P1 sigillata. Gruppo assente e BUSY poi assente terminano. Gruppo presente o nessuna risposta restituiscono `P2P_CLEANUP_INCOMPLETE`. Verificati anche 7 metodi ritirati, ID estraneo, assenza di proprietario e callback tardivo. Compilazione Kotlin dell'archivio CI strumentato riuscita, 84 classi. La prova ha intercettato e fatto correggere il reset al Wi-Fi disabilitato ancora necessario e una coppia di newline generati erroneamente dal preparatore.
- [Anteprima sintetica](gps/result.txt) con il flusso Test log → Home → Vicini → Test log → Mappa. 5 casi provider, 2 widget con recorder reale su file temporaneo. Una richiesta per sequenza, 4 fix, 2 freschi se distanziati e zero nel burst, nessuna traccia. Riproduzione shell con ADB finto, 3 positivi e 8 negativi. La guardia `fix.fresh` resta intatta. In A la vecchia mappa tenta ancora di richiedere tessere fuori dall'uscita privata durante i test widget. Il client finto di Flutter risponde 400. È un obiettivo di B.
- Contratti degli script su host. Flag storico e nuovo controllati con i due main.dart, sette esiti attesi del selettore upgrade per ciascuna copia. Verifica sintattica bash. Nessun dispositivo o build di pacchetto usato.

| Misura sullo stesso banco | +55 | A | Delta |
|---|---:|---:|---:|
| Flutter AOT ARM64, byte di app.so | 11 301 664 | 10 415 904 | −885 760 (−7,84%) |
| File .class Android main prima di DEX/R8 | 94 | 81 | −13 |
| Somma byte .class | 720 642 | 638 409 | −82 233 |
| Linee nette sotto lib e Kotlin main | | | −10 172 |

Profilo AOT privato P9 cloud-off, identico stamp sintetico fissato alla base. Vecchio define solo sul genitore. SHA-256 locali di app.so `52eb6d9976e9693e41edd8589d8149ad6a31d4d1be68b8022326310b3d47b119` e `d4357222a5eaf24a81173d51a3be9a668b98e754564432517419d2357e976ba7`. Le stringhe del vecchio pulsante, avvio LAB, GPS LAB e annuncio sono scomparse, quelle dei comandi condivisi e della scheda privata restano. Misure dei componenti, esclusa ogni previsione di peso APK o consumo energetico.

## Riproduzione

Usare un checkout pulito per ciascun SHA, Flutter 3.47.4 con pacchetti già disponibili e `flutter pub get --offline --enforce-lockfile` dalla cartella app. Impostare `CONTROL` sul checkout del ramo operativo, `P="$CONTROL/docs/outdoor-after-55/a"` e `OUT` su una directory temporanea esterna. Dai checkout eseguibili eseguire in ordine i comandi applicabili. Per Kotlin servono `KIT` e `NATIVE` con i file del manifesto field50, `ANDROID_HOME` con SDK 36 e `FLUTTER_ROOT`. Il solo stub del type check è la risorsa icona R. Il banco Stop usa anche i doppi field50.

```bash
# Nel checkout di e4c0c118
bash "$P/home.sh" "$OUT/home0"
bash "$P/native.sh" "$OUT/kt0" compile
bash "$P/aot.sh" "$OUT/aot0" baseline

# Nel checkout completo d7aefab0
(cd ConvoyMeshApp && flutter test --no-pub -r expanded)
(cd ConvoyMeshApp && flutter analyze --no-pub --no-fatal-warnings --no-fatal-infos)
bash "$P/home.sh" "$OUT/homeA"
cmp "$OUT/home0/sums" "$OUT/homeA/sums"
bash "$P/native.sh" "$OUT/ktA"
bash "$P/stop/stop.sh"
bash "$P/gps/replay.sh" "$OUT/gpsA"
bash "$P/aot.sh" "$OUT/aotA" app
python3 -IB "$P/verify.py" "$OUT/aot0" "$OUT/aotA"
python3 -IB "$P/check_control.py" "$CONTROL"
mkdir "$OUT/invite"
git archive HEAD | tar -xf - -C "$OUT/invite"
python3 tools/wifi_direct_invite_smoke/prepare.py "$OUT/invite"
(cd "$OUT/invite" && bash "$P/native.sh" "$OUT/ktInviteA" compile)
```

Il controllo API 35 con permessi reali, notifica, schermo spento, upgrade, radio su telefoni e comportamento OEM restano aperti. In questo ambiente mancano AVD e KVM. B6 OPEN, RF_UNVERIFIED. Prossimo lavoro del produttore sulla sola mappa dopo questo checkpoint. Review indipendente CM_Work1 prima di ulteriori gate.
