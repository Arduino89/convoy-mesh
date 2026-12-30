// Same probe before and after the proposal. No real device, profiles or server.
import 'dart:io';

import 'package:convoy_mesh/pages/diagnostic_page.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bank.dart';
import 'field_test.dart' show real;

void main() {
  testWidgets('P1 requires a preflight in the actual private panel', (
    tester,
  ) async {
    final beta = BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticPage(
          deviceNameOverride: 'Test',
          deviceIdOverride: 1,
          betaOverride: beta,
        ),
      ),
    );
    final tile = find.text('Diagnostica privata gruppo Wi-Fi');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Controllo preliminare P1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    beta.dispose();
  });
  testWidgets('P1 empty storage status through the actual bridge', (
    tester,
  ) async {
    await real(tester, () async {
      final root = Directory(Platform.environment['BANK_STATE']!);
      expect(!root.existsSync() || root.listSync().isEmpty, true);
      final j = JVM();
      await j.start();
      try {
        final reply = codec.decodeEnvelope(
          await j.send(
            0,
            'p9',
            codec.encodeMethodCall(const MethodCall('preflight')),
          ),
        ) as Map;
        expect(reply['status'], 'missing');
        expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
      } finally {
        await j.p.stdin.close();
        expect(await j.p.exitCode, 0);
      }
    });
  });
}
