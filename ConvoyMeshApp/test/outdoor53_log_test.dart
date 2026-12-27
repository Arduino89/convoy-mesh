import 'dart:io';
import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/pages/diagnostic_page.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Test log exposes status and requests EU opt-in before collecting',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final beta = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () async => false,
        send: (batch, allowed) async {
          fail('unexpected upload');
        },
      );
      await tester.runAsync(() => beta.initialize(directory: dir));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildConvoyTheme(DesignPresets.outdoorPremium),
          home: DiagnosticPage(
            deviceIdOverride: 1,
            deviceNameOverride: 'other',
            onOpenWifiDirectLab: () {},
            betaOverride: beta,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tile = find.text('Diagnostica privata gruppo Wi-Fi');
      expect(tile.hitTestable(), findsOneWidget);
      expect(find.textContaining('da scegliere').hitTestable(), findsOneWidget);
      expect(find.textContaining('0 in coda'), findsOneWidget);
      expect(
        find.text('Avvia registrazione diagnostica • max 4 min').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('test-context-panel'), skipOffstage: false),
        findsNothing,
      );
      expect(
        find.textContaining('Ping PostHog', skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('senza dati personali'), findsNothing);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.textContaining('senza dati personali'), findsOneWidget);
      final input = find.byType(TextField).first;
      await tester.ensureVisible(input);
      await tester.enterText(input, 'Test South');
      await tester.pumpAndSettle();
      expect(beta.collecting, isFalse);
      final consent = find.textContaining(
        'Acconsento all’invio automatico di alias',
      );
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      expect(beta.traceAlias, 'Test South');
      expect(beta.uploadAllowed, true);
      expect(find.text('Sincronizza ora'), findsOneWidget);
      expect(find.text('Esporta diagnostica privata'), findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.textContaining('Test South'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      beta.dispose();
    },
  );
}
