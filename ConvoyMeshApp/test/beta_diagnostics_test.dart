import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, dynamic>> decode(String content) => [
  for (final line in content.split('\n'))
    jsonDecode(line) as Map<String, dynamic>,
];

Map<String, dynamic> properties(Map<String, dynamic> event) =>
    (event['properties'] as Map).cast<String, dynamic>();

Future<Directory> scratch() async {
  final dir = await Directory.systemTemp.createTemp('convoy-beta-test-');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

void main() {
  test(
    'explicit opt-in; offline restart retains attribution and a frozen retry',
    () async {
      final dir = await scratch();
      final baseline = File('${dir.path}/convoy-test-synthetic.jsonl');
      await baseline.writeAsString('legacy');
      var online = false;
      final syntheticCloud = <String, Map<String, Object?>>{};
      final dispatches = <String>[];
      Future<bool> sender(
        List<Map<String, Object?>> rows,
        bool Function() permitted,
      ) async {
        expect(permitted(), isTrue);
        dispatches.add(jsonEncode(rows));
        for (final row in rows) {
          syntheticCloud.putIfAbsent(row['uuid']! as String, () => row);
        }
        return dispatches.length > 1;
      }

      var time = DateTime.utc(2026, 12, 4);
      Future<BetaDiagnostics> open() async {
        final diagnostics = BetaDiagnostics(
          validatedInternet: () async => online,
          send: sender,
          now: () => time,
        );
        await diagnostics.initialize(directory: dir);
        return diagnostics;
      }

      var recorder = await open();
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'ignored'});
      expect(recorder.retained, 0);
      expect(recorder.enable('synthetic-a', upload: true), isTrue);
      recorder.startSession(transport: 'wifi_direct', role: 'client');
      recorder.associateGroup('node-00000001');
      recorder.record(BetaDiagnosticEvent.gpsSample, {
        'mode': 'preview',
        'raw_lat': 1.0,
        'peer_lat': 76.54321,
        'mac': 'NEVER_SEND',
      });
      recorder.endSession();
      await recorder.flush();
      final offline = await recorder.exportJsonl();
      final manifest = decode(offline).last;
      expect(properties(manifest)['total_seq_events'], 3);
      var chain = '';
      for (final event in decode(offline).skip(1).take(2)) {
        chain = sha256
            .convert(
              utf8.encode('$chain|${event['uuid']}|${event['timestamp']}'),
            )
            .toString();
      }
      expect(properties(manifest)['prior_identity_sha256'], chain);
      expect(offline, isNot(contains('76.54321')));
      expect(offline, isNot(contains('NEVER_SEND')));
      await recorder.sync();
      expect(dispatches, isEmpty);

      online = true;
      await recorder.sync();
      expect(dispatches, hasLength(1));
      expect(recorder.pending, 3);
      recorder.dispose();

      time = time.add(const Duration(hours: 1));
      recorder = await open();
      final deadline = Stopwatch()..start();
      while (recorder.pending != 0 &&
          deadline.elapsed < const Duration(seconds: 2)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await recorder.flush();
      expect(dispatches, hasLength(2));
      expect(dispatches[1], dispatches[0]);
      expect(syntheticCloud, hasLength(3));
      expect(recorder.pending, 0);
      expect(await baseline.readAsString(), 'legacy');
      await recorder.revoke();
      recorder.dispose();
    },
  );

  test(
    'same tester on two phones, then a different tester on the first phone',
    () async {
      Future<BetaDiagnostics> phone() async {
        final recorder = BetaDiagnostics(validatedInternet: () async => false);
        await recorder.initialize(directory: await scratch());
        addTearDown(recorder.dispose);
        return recorder;
      }

      Future<Map<String, dynamic>> sample(
        BetaDiagnostics phone,
        String tester,
      ) async {
        expect(phone.enable(tester, upload: false), isTrue);
        phone.record(BetaDiagnosticEvent.lifecycle, {'state': 'resumed'});
        return properties(decode(await phone.exportJsonl()).last);
      }

      final a = await phone();
      final b = await phone();
      final a1 = await sample(a, 'synthetic-a');
      final b1 = await sample(b, 'synthetic-a');
      expect(a1['tester_id'], b1['tester_id']);
      expect(a1['installation_id'], isNot(b1['installation_id']));
      expect(a1['distinct_id'], isNot(b1['distinct_id']));
      expect(a1['distinct_id'], isNot(contains('synthetic-a')));
      expect(await a.revoke(), isTrue);
      final a2 = await sample(a, 'synthetic-b');
      expect(a2['installation_id'], a1['installation_id']);
      expect(a2['distinct_id'], isNot(a1['distinct_id']));
      expect(a2['session_id'], isNot(a1['session_id']));
      expect(a2['consent_gen'], isNot(a1['consent_gen']));
      final expected = [a1, b1, a2]
        ..removeWhere(
          (row) =>
              row['diag_channel'] == 'private_beta_auto' &&
              row['distinct_id'] == a1['distinct_id'],
        );
      expect(expected, [b1, a2]);
      expect(await a.revoke(), isTrue);
      final a3 = await sample(a, 'synthetic-a');
      expect(a3['distinct_id'], a1['distinct_id']);
    },
  );

  test(
    'revocation survives restart and closes the body gate for an in-flight connection',
    () async {
      final dir = await scratch();
      final opening = Completer<void>();
      final continuation = Completer<void>();
      var transmitted = 0;
      var dispatches = 0;
      Future<bool> sender(
        List<Map<String, Object?>> rows,
        bool Function() permitted,
      ) async {
        dispatches++;
        opening.complete();
        await continuation.future;
        if (!permitted()) return false;
        transmitted++;
        return true;
      }

      final recorder = BetaDiagnostics(
        validatedInternet: () async => true,
        send: sender,
      );
      await recorder.initialize(directory: dir);
      expect(recorder.enable('demo', upload: true), isTrue);
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'paused'});
      final dispatch = recorder.sync();
      await opening.future;
      expect(await recorder.revoke(), isTrue);
      continuation.complete();
      await dispatch;
      expect(transmitted, 0);
      expect(recorder.requestMayHaveBeenSent, isTrue);
      recorder.dispose();

      final restarted = BetaDiagnostics(
        validatedInternet: () async => true,
        send: sender,
      );
      await restarted.initialize(directory: dir);
      await restarted.sync();
      expect(restarted.collecting, isFalse);
      expect(restarted.retained, 0);
      expect(dispatches, 1);
      restarted.dispose();
    },
  );

  test('interrupted authority update fails closed after restart', () async {
    final dir = await scratch();
    final recorder = BetaDiagnostics(
      validatedInternet: () async => true,
      send: (_, _) async => throw StateError('Unexpected send'),
    );
    await recorder.initialize(directory: dir);
    expect(recorder.enable('synthetic', upload: true), isTrue);
    recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'paused'});
    await recorder.flush();
    recorder.dispose();
    await File('${dir.path}/beta-v2/consent.tmp').writeAsString('partial');
    var dispatched = false;
    final restarted = BetaDiagnostics(
      validatedInternet: () async => true,
      send: (_, _) async {
        dispatched = true;
        return true;
      },
    );
    await restarted.initialize(directory: dir);
    await restarted.sync();
    expect(restarted.collecting, isFalse);
    expect(dispatched, isFalse);
    expect(await restarted.exportJsonl(), isEmpty);
    restarted.dispose();
  });

  test(
    'bounded offline queue reports eviction and preserved partial session',
    () async {
      final dir = await scratch();
      final recorder = BetaDiagnostics(
        validatedInternet: () async => false,
        maxRows: 4,
      );
      await recorder.initialize(directory: dir);
      expect(recorder.enable('synthetic', upload: false), isTrue);
      for (var index = 0; index < 8; index++) {
        recorder.record(BetaDiagnosticEvent.radioEvent, {'service_ms': index});
      }
      await Future.wait(List.generate(4, (_) => recorder.flush()));
      expect(recorder.retained, 4);
      expect(recorder.dropped, 5);
      recorder.dispose();

      final restarted = BetaDiagnostics(
        validatedInternet: () async => false,
        maxRows: 4,
      );
      await restarted.initialize(directory: dir);
      final rows = decode(await restarted.exportJsonl());
      final manifest = rows.first['manifest'] as Map;
      expect(manifest['sessions_without_final'], hasLength(1));
      expect(manifest['dropped_unsent'], 5);
      expect(rows.skip(1).map((row) => properties(row)['seq_no']), [
        5,
        6,
        7,
        8,
      ]);
      restarted.dispose();
    },
  );
}
