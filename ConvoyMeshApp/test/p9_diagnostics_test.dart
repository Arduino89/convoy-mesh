import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const scope = '0123456789abcdef0123456789abcdef';
  test('P9 consent isolated from legacy, restart and revocation', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final manual = DiagnosticRecorder.forTest();
    Future<BetaDiagnostics> open() async {
      final beta = BetaDiagnostics(validatedInternet: () async => false);
      await beta.initialize(directory: folder);
      return beta;
    }

    var beta = await open();
    expect(beta.enable('fixture', upload: true, p9Counters: true), false);
    expect(beta.enable('fixture', upload: false), true);
    var d = P9Diagnostics(beta, manual);
    d.begin(0);
    d.window(1, scope, end: true);
    expect(beta.retained, 0);
    await beta.revoke();
    expect(beta.enable('fixture', upload: false, p9Counters: true), true);
    d.begin(0);
    d.begin(1);
    d.count(P9Metric.linkUp);
    d.window(15000, scope);
    await beta.flush();
    beta.dispose();
    beta = await open();
    d = P9Diagnostics(beta, manual);
    d.begin(0);
    d.count(P9Metric.withdrawn);
    d.window(1, scope, end: true);
    d.window(2, scope, end: true);
    final rows = LineSplitter.split(await beta.exportJsonl())
        .map(jsonDecode)
        .toList();
    expect(rows.first['manifest']['sessions_without_final'], hasLength(1));
    final events = rows.skip(1);
    expect(
      events.where((e) => e['event'] == 'cm_diag_session_start'),
      hasLength(2),
    );
    expect(events.where((e) => e['properties']['final'] == true), hasLength(1));
    expect(events.map((e) => e['uuid']).toSet(), hasLength(events.length));
    expect(beta.uploadAllowed, false);
    d.begin(0);
    await beta.revoke();
    d.window(10, scope, end: true);
    expect(beta.retained, 0);
    beta.dispose();
  });

  test('EU profile never restores legacy or local upload authority', () async {
    for (final upload in [false, true]) {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final legacy = BetaDiagnostics(
        validatedInternet: () async => false,
        send: (_, _) async => BetaBatchResult.retry,
      );
      await legacy.initialize(directory: dir);
      expect(legacy.enable('legacy', upload: upload, p9Counters: true), true);
      legacy.record(BetaDiagnosticEvent.gpsSample, {'raw_lat': 42});
      await legacy.flush();
      legacy.dispose();
      var calls = 0;
      final beta = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () async => true,
        send: (_, _) async {
          calls++;
          return BetaBatchResult.accepted;
        },
      );
      await beta.initialize(directory: dir);
      expect(beta.uploadAllowed, false);
      expect(
        beta.enable('new', upload: true, p9Counters: true, p9Eu: true),
        false,
      );
      await beta.sync();
      expect(calls, 0);
      expect(await beta.revoke(), true);
      expect(beta.enable('new', upload: true, p9Counters: true), false);
      expect(
        beta.enable('new', upload: true, p9Counters: true, p9Eu: true),
        true,
      );
      expect(beta.retained, 0);
      beta.startSession(transport: 'wifi_direct', role: 'owner');
      beta.record(BetaDiagnosticEvent.gpsSample, {'raw_lat': 42});
      beta.recordTrack(
        peerSlot: null,
        selfGeometry: [
          [1, 2],
        ],
        counts: {},
      );
      beta.endSession();
      expect(beta.retained, 0);
      expect(await beta.revoke(), true);
      await beta.sync();
      expect(calls, 0);
      beta.dispose();
    }
  });

  test('EU restart keeps only dedicated authority until revocation', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    BetaDiagnostics open() => BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => false,
      send: (_, _) async => fail('offline'),
    );
    final first = open();
    await first.initialize(directory: dir);
    expect(
      first.enable('eu', upload: true, p9Counters: true, p9Eu: true),
      true,
    );
    final diagnostics = P9Diagnostics(first, DiagnosticRecorder.forTest());
    diagnostics.begin(0);
    diagnostics.window(15000, scope, end: true);
    await first.flush();
    first.dispose();
    final restored = open();
    await restored.initialize(directory: dir);
    expect(restored.uploadAllowed, true);
    expect(restored.pending, 3);
    expect(await restored.revoke(), true);
    restored.dispose();
    final revoked = open();
    await revoked.initialize(directory: dir);
    expect(revoked.uploadAllowed, false);
    expect(revoked.pending, 0);
    revoked.dispose();
  });

  test('two installations correlate only by group, bounded P9 windows on EU sender loopback', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final events = <dynamic>[];
    final attempts = <String>[];
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      attempts.add(body);
      if (attempts.length.isOdd) {
        req.response.statusCode = 503;
        await req.response.close();
        return;
      }
      events.addAll(jsonDecode(body)['batch'] as List);
      req.response.write('{"status":1}');
      await req.response.close();
    });
    for (final tester in ['tester_a', 'tester_b']) {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => folder.delete(recursive: true));
      var online = false;
      final beta = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () async => online,
        send: (rows, permitted) => DetailedDiagnosticUploadSender.sendBetaBatch(
          rows,
          'phc_synthetic_local_only_do_not_use_remotely',
          permitted,
          () async => online,
          loopback: Uri.parse('http://127.0.0.1:${server.port}/batch/'),
        ),
      );
      await beta.initialize(directory: folder);
      expect(
        beta.enable(tester, upload: true, p9Counters: true, p9Eu: true),
        true,
      );
      final d = P9Diagnostics(beta, DiagnosticRecorder.forTest());
      d.begin(0);
      for (var i = 0; i < 500; i++) {
        d.count(P9Metric.rx);
        d.observeLink({
          'offers': 2,
          'sas': '123456',
          'latitude': 123456,
          'ticket': 'private',
        });
      }
      d.window(15000, scope, end: true);
      await beta.flush();
      await Future<void>.delayed(Duration.zero);
      expect(beta.pending, 3);
      online = true;
      await beta.sync();
      expect(beta.pending, 3);
      await beta.sync(retryPaused: true);
      expect(attempts.last, attempts[attempts.length - 2]);
      await beta.sync();
      expect(beta.pending, 0);
      beta.dispose();
    }
    final windows = events
        .where((r) => r['event'] == 'cm_diag_p9_window')
        .map((r) => r['properties'])
        .toList();
    expect(windows, hasLength(2));
    expect(windows.first['rx'], 500);
    expect(windows.first['offers'], 2);
    expect(windows.first['group_corr_id'], isNotNull);
    expect(windows.first['group_corr_id'], windows.last['group_corr_id']);
    expect(windows.first['distinct_id'], isNot(windows.last['distinct_id']));
    for (final forbidden in [
      scope,
      'tester_a',
      'tester_b',
      'latitude',
      'longitude',
      'ticket',
      '"sas"',
      'self_geometry',
    ]) {
      expect(jsonEncode(events), isNot(contains(forbidden)));
    }
  });
}
