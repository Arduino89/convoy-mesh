import 'dart:typed_data';

import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/design/outdoor_config.dart';
import 'package:convoy_mesh/design/shared_group.dart';
import 'package:convoy_mesh/design/shell/designed_app_shell.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/ledger/shared_outing_panel.dart';
import 'package:convoy_mesh/pages/map_page.dart';
import 'package:convoy_mesh/design/map/designed_map_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show CircleLayer;
import 'package:flutter_test/flutter_test.dart';

import 'render_design_previews_test.dart' show capturePreviewBoundary, loadPreviewFonts;

const _render = bool.fromEnvironment('RENDER_PREVIEWS');

class _Outing extends SharedOutingController {
  _Outing() : super(runtimePulse: () async {}) {
    connected = true;
    status = 'Membro presente · sincronizzazione in corso';
    trails['11110000'] = Int64List.fromList([
      452455000,
      107453000,
      0,
      452472000,
      107481000,
      1,
      452485000,
      107471000,
      1,
      452500000,
      107495000,
      1,
    ]);
    trails['a4f20000'] = Int64List.fromList([
      452481000,
      107539000,
      0,
      452501000,
      107525000,
      1,
      452513000,
      107543000,
      1,
      452522000,
      107522000,
      1,
      452535000,
      107539000,
      1,
    ]);
    trails['b6710000'] = Int64List.fromList([
      452463000,
      107438000,
      0,
      452479000,
      107451000,
      1,
      452497000,
      107445000,
      0,
      452516000,
      107457000,
      1,
    ]);
  }
  bool hasFix = true;
  @override
  final Map<String, String> participantNames = {};
  @override
  Iterable<String> get presentPeers => !connected
      ? const []
      : ['a4f20000', if (second) 'b6710000'];
  int age = 4;
  @override
  bool get active => true;
  @override
  bool get awaitingInvite => false;
  @override
  bool get privateMap => true;
  @override
  bool owns(String author) => author == '11110000';
  @override
  Map<String, Object?>? get direct => hasFix && age <= 30
      ? {
          'author': 'a4f20000',
          'latitude': 452535000,
          'longitude': 107539000,
          'ageMs': age * 1000,
          'accuracy': 70,
        }
      : null;
  bool second = false;
  bool together = false;
  @override
  Map<String, Map<String, Object?>> get directs => {
    if (connected && direct != null) 'a4f20000': direct!,
    if (connected && second) 'b6710000': {
      'author': 'b6710000', 'latitude': together ? 452535000 : 452540000,
      'longitude': together ? 107539000 : 107540000,
      'accuracy': 50, 'ageMs': 5000,
    },
  };
  @override
  int get present => second ? 2 : 1;
  void refresh() => notifyListeners();
  @override
  Future<void> stop() async {}
}

void main() {
  testWidgets('classic map separates labels without changing coincident positions', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final outing = _Outing()
      ..second = true
      ..together = true
      ..participantNames.addAll({'a4f20000': 'Alessandra', 'b6710000': 'Marta'});
    addTearDown(outing.dispose);
    await tester.pumpWidget(MaterialApp(home: MapPage(sharedOuting: outing)));
    await tester.pump(const Duration(milliseconds: 300));
    final first = tester.getRect(find.text('Alessandra · 4 s'));
    final second = tester.getRect(find.text('Marta · 5 s'));
    expect(first.inflate(2).overlaps(second.inflate(2)), isFalse);
    final layer = tester.widget<CircleLayer>(find.byType(CircleLayer));
    expect(layer.circles, hasLength(2));
    expect(layer.circles.first.point, layer.circles.last.point);
    expect(find.bySemanticsLabel('Alessandra · fix diretto fresco · 4 s'), findsOneWidget);
    expect(find.bySemanticsLabel('Marta · fix diretto fresco · 5 s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final compact in [false, true]) {
    testWidgets(
      'Segnavia ${compact ? "360 scaled night" : "day"} preserves P9 choices, link, history and Stop',
      (tester) async {
        await tester.runAsync(loadPreviewFonts);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = compact ? const Size(360, 740) : const Size(390, 844);
        addTearDown(tester.view.reset);
        final tokens = DesignPresets.paletteOf(
          compact ? OutdoorPalettePreset.abeteNotturno : OutdoorPalettePreset.pinoECarta,
        );
        final key = GlobalKey();
        final outing = _Outing();
        addTearDown(outing.dispose);
        SharedOutingChoice? choice;
        var stopped = false, withdrawn = false;
        Future<void> show(Widget body, {int page = 0, bool active = true}) async {
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MaterialApp(
                theme: buildConvoyTheme(tokens),
                debugShowCheckedModeBanner: false,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(compact ? 1.3 : 1)),
                  child: child!,
                ),
                home: Scaffold(
                  body: body,
                  bottomNavigationBar: DesignedBottomDock(
                    tokens: tokens,
                    selectedIndex: page,
                    onSelectIndex: (_) {},
                    outingActive: active,
                    sharedMode: active,
                    busy: false,
                    error: null,
                    onToggleOuting: () => stopped = true,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        }

        Future<void> snap(String name) async {
          expect(tester.takeException(), isNull);
          if (_render) {
            await capturePreviewBoundary(tester, key, '${compact ? "night" : "day"}-$name.png');
          }
        }

        await show(
          Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  choice = await chooseOuting(context, canResume: false);
                },
                child: const Text('Apri'),
              ),
            ),
          ),
          active: false,
        );
        await tester.tap(find.text('Apri'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await snap('choice');
        for (final name in [
          'Avvia uscita Outdoor',
          'Richiedi ingresso',
          'Avvia uscita condivisa offline',
        ]) {
          expect(find.text(name).hitTestable(), findsOneWidget);
        }
        await tester.tap(find.text('Avvia uscita condivisa offline'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester
              .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
              .every((c) => c.value == false),
          isTrue,
        );
        await tester.tap(find.byType(CheckboxListTile).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await snap('consent');
        await tester.tap(find.text('Avvia'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(choice?.flags, 1);
        expect(choice?.mode, SharedOutingStart.create);
        await show(
          SharedGroup(
            outing: outing,
            tokens: tokens,
            onWithdraw: () async {
              withdrawn = true;
            },
          ),
        );
        await snap('group');
        expect(find.text('Inserisci un nuovo partecipante'), findsNothing);
        expect(find.text('Gruppo'), findsNWidgets(2));
        expect(find.text('Fix fresco'), findsOneWidget);
        for (final age in [15, 16, 30, 31]) {
          outing.age = age;
          outing.refresh();
          await tester.pump();
          if (age <= 30) {
            expect(find.text(age == 15 ? 'Fix fresco' : 'Fix diretto non fresco'), findsOneWidget);
            expect(find.text('Storico'), findsOneWidget);
            expect(find.text('A4F2 sul link · fix ${age == 15 ? "" : "non fresco "}$age s'), findsOneWidget);
          } else {
            expect(find.text('Storico'), findsNWidgets(2));
          }
        }
        outing.age = 4;
        outing.hasFix = false;
        outing.refresh();
        await tester.pump();
        expect(find.text('Sul link · nessun fix fresco'), findsOneWidget);
        expect(find.text('Storico'), findsNWidgets(2));
        outing.connected = false;
        outing.status = 'Registro locale';
        outing.refresh();
        await tester.pump();
        expect(find.text('SENZA LINK'), findsOneWidget);
        await tester.tap(find.text('Uscita condivisa offline'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.ensureVisible(find.text('Ritira consenso'));
        await tester.tap(find.text('Ritira consenso'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await snap('withdraw');
        await tester.tap(find.text('Annulla'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(withdrawn, isFalse);
        await tester.tap(find.text('Ritira consenso'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Conferma'));
        await tester.pumpAndSettle();
        expect(withdrawn, isTrue);
        withdrawn = false;
        outing.sas = '418205';
        outing.refresh();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await snap('sas');
        expect(find.text('418205'), findsOneWidget);
        await tester.ensureVisible(find.text('Conferma partecipante'));
        expect(find.text('Conferma partecipante').hitTestable(), findsOneWidget);
        outing.sas = null;
        outing.connected = true;
        outing.status = 'Membro presente · scambio corrente completato';
        outing.hasFix = !compact;
        await show(MapPage(sharedOuting: outing), page: 1);
        await snap('map');
        expect(
          find.text(compact ? 'Sul link · nessun fix fresco' : 'A4F2 sul link · fix 4 s'),
          findsOneWidget,
        );
        expect(find.text('B671 · storico'), findsOneWidget);
        outing.hasFix = true;
        final history = outing.trails.remove('a4f20000')!;
        outing.age = 0;
        outing.refresh();
        await tester.pump();
        expect(find.text('A4F2 · 0 s'), findsOneWidget);
        outing.second = true;
        outing.refresh();
        await tester.pump();
        expect(find.text('A4F2 · 0 s'), findsOneWidget);
        expect(find.text('B671 · 5 s'), findsOneWidget);
        expect(find.text('B671 · storico'), findsNothing);
        expect(find.text('2 sul link · 2 con fix fresco'), findsOneWidget);
        outing.second = false;
        outing.trails['a4f20000'] = history;
        for (final age in [15, 16, 30, 31]) {
          outing.age = age;
          outing.refresh();
          await tester.pump();
          if (age == 31) {
            expect(find.text('A4F2 · storico'), findsOneWidget);
            expect(find.byType(CircleLayer), findsNothing);
            continue;
          }
          final marker = tester.widget<DesignedMapMarker>(find.widgetWithText(DesignedMapMarker, 'A4F2 · $age s'));
          expect(marker.fresh, age == 15);
          expect(find.bySemanticsLabel('A4F2 · fix diretto ${age == 15 ? "fresco" : "non fresco"} · $age s'), findsOneWidget);
          final layer = tester.widget<CircleLayer>(find.byType(CircleLayer));
          expect(layer.circles.single.color.a, closeTo(age == 15 ? 0.12 : 0.04, 0.001));
        }
        outing
          ..age = 3
          ..second = true
          ..participantNames.addAll({'a4f20000': 'Lù 🥾', 'b6710000': 'Ari'})
          ..refresh();
        await tester.pump();
        expect(find.text('Lù 🥾 · 3 s'), findsOneWidget);
        expect(find.text('Ari · 5 s'), findsOneWidget);
        expect(find.text('Lù 🥾 e Ari · 2 posizioni recenti'), findsOneWidget);
        expect(find.bySemanticsLabel('Lù 🥾 · fix diretto fresco · 3 s'), findsOneWidget);
        outing.participantNames['a4f20000'] = 'Ari';
        outing.refresh();
        await tester.pump();
        expect(find.text('Ari (A4F2) · 3 s'), findsOneWidget);
        expect(find.text('Ari (B671) · 5 s'), findsOneWidget);
        final firstName = tester.getRect(find.text('Ari (A4F2) · 3 s'));
        final secondName = tester.getRect(find.text('Ari (B671) · 5 s'));
        expect(firstName.inflate(2).overlaps(secondName.inflate(2)), isFalse,
            reason: 'Two nearby walkers must remain readable: $firstName / $secondName.');
        await snap('member-map');
        outing.together = true;
        outing.refresh();
        await tester.pump();
        final pins = find.descendant(of: find.byType(DesignedMapMarker), matching: find.byIcon(Icons.circle));
        expect(pins, findsNWidgets(2));
        expect(tester.getCenter(pins.first), tester.getCenter(pins.last));
        final unchanged = tester.getRect(find.text('Ari (A4F2) · 3 s'));
        final adjacent = tester.getRect(find.text('Ari (B671) · 5 s'));
        expect(unchanged.inflate(2).overlaps(adjacent.inflate(2)), isFalse);
        outing.together = false;
        outing
          ..hasFix = false
          ..participantNames['a4f20000'] = 'Lù 🥾';
        outing.refresh();
        await tester.pump();
        expect(find.text('Lù 🥾 · storico'), findsOneWidget);
        expect(find.text('Lù 🥾 e Ari · 1 posizione recente'), findsOneWidget);
        outing.trails.clear();
        outing.status = '2 membri presenti · scambio corrente completato';
        await show(SharedGroup(outing: outing, tokens: tokens, onWithdraw: () async {}));
        expect(find.text('Lù 🥾'), findsOneWidget);
        expect(find.text('Ari'), findsOneWidget);
        expect(find.text('Senza posizione'), findsOneWidget);
        expect(find.text('GPS · 5 s fa'), findsOneWidget);
        expect(find.text('Nessuna traccia disponibile'), findsOneWidget);
        outing.participantNames['a4f20000'] = 'Luca';
        outing.refresh();
        await tester.pump();
        await snap('member-group');

        final stop = find.byKey(const Key('designed-outing-toggle'));
        expect(tester.getSize(stop).height, greaterThanOrEqualTo(48));
        await tester.tap(stop);
        expect(stopped, isTrue);
        expect(withdrawn, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
