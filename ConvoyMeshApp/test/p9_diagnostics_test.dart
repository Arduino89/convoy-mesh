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

  test('two installations correlate only by group, bounded P9 windows on EU sender loopback', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final events = <dynamic>[];
    server.listen((req) async {
      events.addAll(
        jsonDecode(await utf8.decoder.bind(req).join())['batch'] as List,
      );
      req.response.write('{"status":1}');
      await req.response.close();
    });
    for (final tester in ['tester_a', 'tester_b']) {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => folder.delete(recursive: true));
      var online = false;
      final beta = BetaDiagnostics(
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
      expect(beta.enable(tester, upload: true, p9Counters: true), true);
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
      online = true;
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
