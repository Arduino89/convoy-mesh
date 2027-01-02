import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:convoy_mesh/pages/diagnostic_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('convoy_mesh/wifi_direct_lab');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const snapshot = {
    'partial': 0,
    'T1.begin': 0,
    'T1.end': 12000,
    'T1.L1.installed': 1,
    'T1.L1.txt.in': 1,
  };
  late BetaDiagnostics beta;
  late P9Diagnostics p9;
  late Future<Map<String, int>?> Function() read;
  final calls = <String>[];
  setUp(() async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    calls.clear();
    read = () async => snapshot;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'p1Read') return await read();
      return call.method == 'p1Arm' || call.method == 'p1Clear';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var sends = 0;
    beta = BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => false,
      send: (_, _) async {
        sends++;
        throw StateError('offline');
      },
    );
    await beta.initialize(directory: folder);
    addTearDown(() async {
      await beta.flush();
      beta.dispose();
      expect(sends, 0);
    });
    final manual = DiagnosticRecorder.forTest();
    addTearDown(manual.dispose);
    p9 = P9Diagnostics(beta, manual);
  });

  Future<Map> window() async {
    final text = await beta.exportJsonl();
    for (final needle in ['T1.', 'private-handle', 'hidden-value', '"p1']) {
      expect(text.contains(needle), false);
    }
    final rows = LineSplitter.split(text).skip(1).map(jsonDecode);
    expect(rows.map((r) => r['event']), [
      'cm_diag_session_start',
      'cm_diag_p9_window',
      'cm_diag_session_summary',
    ]);
    return rows.elementAt(1)['properties'] as Map;
  }

  test(
    'P1 requires consent, survives Stop locally and clears on request',
    () async {
      expect(await beta.p1.arm(), false);
      expect(calls, isNot(contains('p1Arm')));
      expect(beta.enable('bench', upload: false, p9Counters: true), true);
      expect(await beta.p1.arm(), true);
      expect(calls, contains('p1Arm'));
      expect(beta.p1.turn, isNull);
      p9.begin(0);
      expect(p9.tracing, false);
      p9.attempt('private-handle', host: false);
      expect(beta.p1.turn, 1);
      p9.window(12000, null, end: true);
      expect((await beta.p1.read())?['T1.L1.txt.in'], 1);
      expect((await window()).containsKey('radio_trace_v2'), false);
      read = () async => throw PlatformException(code: 'CLOSED');
      expect(await beta.p1.read(), isNull);
      await beta.p1.clear();
      expect(beta.p1.armed, false);
      expect(calls, contains('p1Clear'));
    },
  );

  test(
    'revocation invalidates even a delayed reply across renewed consent',
    () async {
      expect(beta.enable('bench', upload: false, p9Counters: true), true);
      expect(await beta.p1.arm(), true);
      p9.begin(0);
      p9.attempt('private-handle', host: false);
      p9.window(12000, null, end: true);
      await beta.flush();
      final waiting = Completer<void>(), release = Completer<void>();
      read = () async {
        waiting.complete();
        await release.future;
        return snapshot;
      };
      final old = beta.p1.read();
      await waiting.future.timeout(const Duration(seconds: 2));
      expect(await beta.revoke(), true);
      expect(beta.p1.armed, false);
      expect(calls, contains('p1Clear'));
      expect(await beta.p1.read(), isNull);
      expect(beta.enable('bench', upload: false, p9Counters: true), true);
      expect(await beta.p1.arm(), true);
      release.complete();
      expect(await old, isNull);
      await beta.p1.clear();
    },
  );

  test(
    'local counts distinguish P9 TXT budget loss without extending v2',
    () async {
      expect(
        beta.enable(
          'bench',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'Test West',
        ),
        true,
      );
      expect(await beta.p1.arm(), true);
      p9.begin(0);
      p9.attempt('private-handle', host: false);
      for (var i = 0; i < 120; i++) {
        p9.native({
          'session_id': 'private-handle',
          'stage': 'dnsTxt',
          'outcome': 'match',
          'value': 1,
          'call': 0,
          'duration_ms': 0,
          'native_ms': i,
          'secret': 'hidden-value',
        });
      }
      p9.count(P9Metric.linkDown);
      p9.window(12000, null, end: true);
      read = () async => {
        ...snapshot,
        'T1.L1.txt.in': 120,
        'T1.L1.txt.ok': 120,
      };
      final local = await beta.p1.read();
      expect(local?['T1.dart.txt.kept'], 63);
      expect(local?['T1.dart.txt.budget'], 57);
      expect(local?['T1.dart.txt.gap'], 57);
      final props = await window();
      final trace = props['radio_trace_v2'] as List;
      expect(P9Diagnostics.validTrace(trace), true);
      expect(trace.where((r) => r[3] == 'dnsTxt'), hasLength(63));
      expect(trace.first[3], 'attempt');
      expect(trace[64][3], 'linkDown');
      expect(trace.last[3], 'stop');
      expect(props['trace_omitted'], 57);
      await beta.p1.clear();
    },
  );

  test(
    'P1 missing listener, lost row and capped turns never give a silent zero',
    () async {
      expect(beta.enable('bench', upload: false, p9Counters: true), true);
      expect(await beta.p1.arm(), true);
      p9.begin(0);
      p9.attempt('private-handle', host: false);
      read = () async => {'partial': 0, 'T1.begin': 0, 'T1.end': 12000};
      expect((await beta.p1.read())?['partial'], 1);
      read = () async => {...snapshot, 'T1.L1.txt.ok': 1, 'T1.L1.txt.sent': 1};
      expect((await beta.p1.read())?['T1.dart.txt.gap'], 1);
      for (var n = 2; n <= 13; n++) {
        p9.attempt('private-handle', host: false);
      }
      expect(beta.p1.turn, isNull);
      final rows = (await beta.p1.read())!;
      expect(rows['partial'], 1);
      expect(rows.keys.any((key) => key.startsWith('T13.')), false);
      p9.window(1, null, end: true);
      await beta.p1.clear();
    },
  );

  testWidgets('P1 private panel requires consent and clears its preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticPage(
          deviceIdOverride: 1,
          deviceNameOverride: 'Test',
          betaOverride: beta,
        ),
      ),
    );
    Future<void> tap(String caption) async {
      final label = find.text(caption);
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
    }

    await tap('Diagnostica privata gruppo Wi-Fi');
    expect(find.text('Attiva prova DNS locale'), findsNothing);
    await tester.runAsync(() async {
      expect(beta.enable('bench', upload: false, p9Counters: true), true);
    });
    await tester.pumpAndSettle();
    await tap('Attiva prova DNS locale');
    expect(beta.p1.armed, true);
    await tap('Leggi prova DNS locale');
    expect(find.textContaining('T1.L1.txt.in=1'), findsOneWidget);
    expect(find.textContaining('partial=1'), findsOneWidget);
    await tap('Chiudi prova e svuota i contatori DNS');
    expect(find.textContaining('T1.L1.txt.in=1'), findsNothing);
    expect(beta.p1.armed, false);
    await tester.pumpWidget(const SizedBox());
  });
}
