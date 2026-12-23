import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/location/outing_gps_diagnostics.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const scope = '0123456789abcdef0123456789abcdef';
  const sample = (
    ageMs: 200,
    fresh: true,
    usable: true,
    coarse: false,
    rejected: false,
    reanchored: false,
    advance: true,
    fallback: true,
  );
  test(
    'P9 GPS baselines cross windows, reset at Stop and honor consent',
    () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => folder.delete(recursive: true));
      final beta = BetaDiagnostics(validatedInternet: () async => false);
      await beta.initialize(directory: folder);
      addTearDown(beta.dispose);
      final d = P9Diagnostics(beta, DiagnosticRecorder.forTest());
      d.begin(0);
      d.provider(1, OutingProviderEvent.reused);
      d.gps(2, sample);
      d.window(3, scope, end: true);
      expect(beta.retained, 0);
      expect(beta.enable('synthetic', upload: false, p9Counters: true), isTrue);
      d.begin(100);
      d.provider(200, OutingProviderEvent.requested);
      d.gps(3200, (
        ageMs: 0,
        fresh: true,
        usable: false,
        coarse: true,
        rejected: false,
        reanchored: false,
        advance: false,
        fallback: false,
      ));
      d.window(15100, scope);
      d.provider(15200, OutingProviderEvent.unavailable);
      d.provider(18500, OutingProviderEvent.requested);
      d.gps(20200, sample);
      d.gps(22200, sample);
      d.window(22500, scope, end: true);
      d.begin(30000);
      d.provider(31000, OutingProviderEvent.reused);
      d.gps(31900, sample);
      d.window(32000, scope, end: true);
      final windows = LineSplitter.split(await beta.exportJsonl())
          .map(jsonDecode)
          .where((r) => r['event'] == 'cm_diag_p9_window')
          .map((r) => r['properties'] as Map)
          .toList();
      expect(windows, hasLength(3));
      expect(windows.first['gpsFirstSampleMs'], 3000);
      expect(windows.first['gpsCoarse'], 1);
      expect(windows.first['gpsFirstUsableMs'], isNull);
      expect(windows[1]['gpsFirstSampleMs'], isNull);
      expect(windows[1]['gpsUnavailable'], 1);
      expect(windows[1]['gpsRequested'], 1);
      expect(windows[1]['gpsFirstUsableMs'], 20000);
      expect(windows.last['gpsReused'], 1);
      expect(windows.last['gpsFirstSampleMs'], 900);
      expect(windows.last['gpsFirstUsableMs'], 900);
      d.begin(40000);
      d.provider(40000, OutingProviderEvent.reused);
      expect(await beta.revoke(), isTrue);
      d.gps(40600, sample);
      d.window(41000, scope, end: true);
      expect(beta.retained, 0);
    },
  );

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
      d.provider(100, OutingProviderEvent.requested);
      d.gauge(P9Metric.peersNow, 2);
      d.count(P9Metric.relayRecovery);
      for (var i = 0; i < 500; i++) {
        d.gps(500 + i, sample);
        d.count(P9Metric.rx);
        d.observeLink({
          'participantNames': {'synthetic': 'never-send-me'},
          'rawSpeed': 1.23456789,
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
    expect(windows.first['peersNow'], 2);
    expect(windows.first['relayRecovery'], 1);
    expect(windows.first['gpsFirstUsableMs'], 400);
    expect(windows.first['gpsAdvanceFallback'], 500);
    expect(windows.first['gpsAdvance'], 500);
    expect(windows.first['gps'], 500);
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
      'participantNames',
      'never-send-me',
      'rawSpeed',
      '1.23456789',
      'ticket',
      '"sas"',
      'self_geometry',
    ]) {
      expect(jsonEncode(events), isNot(contains(forbidden)));
    }
  });
}
