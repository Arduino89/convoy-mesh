import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:convoy_mesh/location/outing_gps_diagnostics.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late bool online;
  late List<List<Map<String, Object?>>> sent;
  late BetaBatchResult result;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    online = false;
    sent = [];
    result = BetaBatchResult.accepted;
  });
  tearDown(() => dir.delete(recursive: true));

  Future<BetaDiagnostics> open() async {
    final beta = BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => online,
      send: (batch, allowed) async {
        expect(allowed(), isTrue);
        sent.add(batch);
        return result;
      },
    );
    await beta.initialize(directory: dir);
    await Future<void>.delayed(Duration.zero);
    return beta;
  }

  Map<String, Object?> observation(String handle) => {
    'session_id': handle,
    'stage': 'requestPeers',
    'outcome': 'received',
    'value': 3,
    'call': 5,
    'duration_ms': 20,
    'native_ms': 400,
    'secret': 'never-upload',
    'address': 'unexpected',
    'room': 'inv-42',
  };

  test(
    'upgrade preserves backlog and never relabels historical UUIDs',
    () async {
      final previous = await open();
      expect(
        previous.enable(
          'local_only',
          upload: true,
          p9Counters: true,
          p9Eu: true,
        ),
        true,
      );
      final old = P9Diagnostics(previous, DiagnosticRecorder.forTest());
      old.begin(0);
      old.attempt('radio-private', host: true);
      old.native(observation('radio-private'));
      old.window(15000, null, end: true);
      await previous.flush();
      final historical = (await previous.exportJsonl())
          .split('\n')
          .skip(1)
          .toList();
      expect(historical.length, 3);
      expect(historical.join(), isNot(contains('radio_trace')));
      previous.dispose();

      final beta = await open();
      expect(beta.pending, 3);
      expect(beta.traceAlias, isNull);
      for (final invalid in [
        'inv-42',
        'phc_mocksecret',
        '12',
        '00:11:22:ff:ff:ff',
        'a@b.c',
      ]) {
        expect(beta.extendWithAlias(invalid), false);
      }
      expect(beta.extendWithAlias('Test North'), true);
      final d = P9Diagnostics(beta, DiagnosticRecorder.forTest());
      d.begin(0);
      d.attempt('radio-private', host: false);
      d.native(observation('radio-private'));
      d.native({...observation('radio-private'), 'stage': 'never-upload'});
      d.count(P9Metric.timeout);
      d.attempt('retry', host: true);
      d.native(observation('radio-private'));
      d.window(15000, null, end: true);
      await beta.flush();
      await beta.sync();
      expect(beta.offline, true);
      expect(sent, isEmpty);
      expect(beta.pending, 6);
      final before = (await beta.exportJsonl()).split('\n').skip(1).toList();
      expect(before.take(3), historical);
      beta.dispose();

      final replay = await open();
      expect(replay.traceAlias, 'Test North');
      online = true;
      result = BetaBatchResult.retry;
      await replay.sync(retryPaused: true);
      expect(replay.pending, 6);
      expect(replay.lastResult, BetaBatchResult.retry);
      result = BetaBatchResult.accepted;
      await replay.sync(retryPaused: true);
      expect(replay.pending, 0);
      expect(replay.accepted, 6);
      expect(sent.length, 2);
      expect(sent.first.map(jsonEncode), before);
      expect(sent.last.map(jsonEncode), before);
      expect(sent.last.map((r) => r['uuid']).toSet(), hasLength(6));
      expect(
        jsonEncode(sent.last.take(3).toList()),
        isNot(contains('Test North')),
      );
      final props = sent.last[4]['properties'] as Map;
      expect(props['tester_alias'], 'Test North');
      final rows = props['radio_trace_v2'] as List;
      expect(rows.map((r) => [r[2], r[3], r[4]]), [
        [1, 'attempt', 'client'],
        [1, 'requestPeers', 'received'],
        [1, 'timeout', 'received'],
        [2, 'attempt', 'owner'],
        [2, 'stop', 'received'],
      ]);
      expect(rows[1].sublist(5), [3, 5, 400, 20]);
      expect(rows.every((r) => r[0] > 0 && r[1] >= 0), true);
      for (final secret in [
        'local_only',
        'radio-private',
        'never-upload',
        'unexpected',
        'inv-42',
      ]) {
        expect(jsonEncode(sent), isNot(contains(secret)));
      }
      final stamp = replay.lastSent;
      expect(stamp, isNotNull);
      replay.dispose();
      final restored = await open();
      expect(restored.accepted, 6);
      expect(restored.lastSent, stamp);
      expect(restored.lastResult, BetaBatchResult.accepted);
      expect(restored.pending, 0);
      expect(sent.length, 2);
      await restored.revoke();
      expect(restored.traceAlias, isNull);
      expect(restored.lastSent, isNull);
      expect(restored.accepted, 0);
      restored.dispose();
    },
  );

  test(
    'bounded trace and terminal rows, rejection distinct from no match',
    () async {
      final beta = await open();
      expect(
        beta.enable(
          'fixture',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'North',
        ),
        true,
      );
      final d = P9Diagnostics(beta, DiagnosticRecorder.forTest());
      d.begin(0);
      d.attempt('fixture', host: false);
      for (var i = 0; i < 120; i++) {
        d.native(observation('fixture'));
      }
      d.count(P9Metric.cleanup);
      d.window(10, null, end: true);
      await beta.flush();
      final row = jsonDecode(
        (await beta.exportJsonl()).split('\n')[2],
      )['properties'];
      expect(row['trace_omitted'], 57);
      expect(row['radio_trace_v2'].last[3], 'stop');
      expect(row['cleanup'], 1);
      online = true;
      result = BetaBatchResult.rejected;
      await beta.sync(retryPaused: true);
      expect(beta.rejected, 3);
      expect(beta.lastResult, BetaBatchResult.rejected);
      expect(beta.lastSent, isNull);
      expect(beta.pending, 0);
      beta.dispose();
    },
  );

  test(
    'revoke during connectivity check prevents consented alias dispatch',
    () async {
      final check = Completer<bool>();
      final beta = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () => check.future,
        send: (_, _) async => fail('revoked'),
      );
      await beta.initialize(directory: dir);
      expect(
        beta.enable(
          'test',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'North',
        ),
        true,
      );
      final d = P9Diagnostics(beta, DiagnosticRecorder.forTest());
      d.begin(0);
      d.attempt('private', host: false);
      d.window(10, null);
      final sync = beta.sync();
      await beta.revoke();
      check.complete(true);
      await sync;
      expect(d.tracing, false);
      d.window(20, null, end: true);
      expect(beta.retained, 0);
      beta.dispose();
      final after = await open();
      expect(after.collecting, false);
      expect(after.traceAlias, isNull);
      expect(after.pending, 0);
      after.dispose();
    },
  );

  test(
    'private sender forwards the bounded timeline only to the loopback fixture',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final bodies = <List>[];
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        bodies.add(body['batch'] as List);
        request.response.write('{"status":1}');
        await request.response.close();
      });
      final send = BetaDiagnostics.configuredSender(
        enabled: true,
        paused: false,
        token: 'phc_synthetic_local_only_do_not_use_remotely',
        validatedInternet: () async => online,
        loopback: Uri.parse('http://127.0.0.1:${server.port}/batch/'),
      );
      final beta = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () async => online,
        send: send,
      );
      await beta.initialize(directory: dir);
      expect(
        beta.enable(
          'bench',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'Test East',
        ),
        true,
      );
      final d = P9Diagnostics(beta, DiagnosticRecorder.forTest());
      d.begin(0);
      d.provider(0, OutingProviderEvent.reused);
      d.gps(15, (
        ageMs: 12,
        fresh: true,
        usable: false,
        coarse: false,
        rejected: true,
        reanchored: false,
        advance: false,
        fallback: false,
      ));
      d.attempt('private', host: false);
      d.native(observation('private'));
      d.window(100, null);
      await beta.flush();
      online = true;
      await beta.sync();
      expect(beta.lastResult, BetaBatchResult.accepted);
      final batch = bodies.single;
      expect(batch.first['properties'].containsKey('tester_alias'), false);
      final p = batch.last['properties'];
      expect(p['tester_alias'], 'Test East');
      expect(p['gpsRejected'], 1);
      expect(p['gpsFresh'], 1);
      expect(p['radio_trace_v2'][0].sublist(3, 5), ['provider', 'reused']);
      expect(p['radio_trace_v2'][1].sublist(3, 7), ['fix', 'received', 12, 9]);
      expect(p['radio_trace_v2'][3].sublist(3, 7), [
        'requestPeers',
        'received',
        3,
        5,
      ]);
      expect(
        jsonEncode(batch),
        isNot(matches(r'never-upload|unexpected|inv-42')),
      );
      await beta.revoke();
      beta.dispose();
    },
  );
}
