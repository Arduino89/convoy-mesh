# Segnavia · Outdoor +43

Render Flutter dal sorgente `2376410`, con dati sintetici. Il confronto alterna [concept approvato](https://github.com/Arduino89/convoy-mesh/pull/10#issuecomment-7656708180) e widget Flutter per avvio e gruppo. La scelta resta un foglio modale. Lo sfondo uniforme dietro il foglio appartiene alla fixture. La barra di Stop resta disponibile durante l’uscita.

![Avvio e gruppo, prima il concept poi Flutter](confronto.jpg)

## Avvio, reticolo offline e gruppo

Giorno a 390 × 844 dp. Le tracce sul telefono includono lo storico. Il collegamento e la freschezza della posizione sono indicazioni distinte.

![Avvio, mappa e gruppo](cammino.jpg)

## Radar BLE, diagnostica e mappa senza fix fresco

Il radar mostra la qualità del segnale. La mappa notturna mostra il caso di collegamento attivo con sole posizioni storiche.

![Radar, test diagnostico e notte](strumenti.jpg)

## Consenso, verifica visiva e ritiro

Il primo consenso è selezionato dal test dopo la verifica delle caselle inizialmente vuote. Il codice di confronto è fittizio. Il ritiro richiede conferma separata.

![Consenso, SAS e ritiro](scelte.jpg)

## Notte a 360 × 740 dp con testo 1,3×

![Avvio, gruppo e SAS compatti](compatto.jpg)

Per rigenerare le catture usare una copia di lavoro temporanea di ConvoyMeshApp. Il renderer riscrive anche le anteprime storiche nella copia.

```sh
flutter test --dart-define=RENDER_PREVIEWS=true test/segnavia_test.dart test/render_design_previews_test.dart
```

Le tavole accostano le catture per la revisione. Nessun APK o collegamento radio è stato usato per generarle.
