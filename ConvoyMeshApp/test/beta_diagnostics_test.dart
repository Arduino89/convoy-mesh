import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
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
      Future<BetaBatchResult> sender(
        List<Map<String, Object?>> rows,
        bool Function() permitted,
      ) async {
        expect(permitted(), isTrue);
        dispatches.add(jsonEncode(rows));
        for (final row in rows) {
          syntheticCloud.putIfAbsent(row['uuid']! as String, () => row);
        }
        return dispatches.length > 1
            ? BetaBatchResult.accepted
            : BetaBatchResult.retry;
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
      Future<BetaBatchResult> sender(
        List<Map<String, Object?>> rows,
        bool Function() permitted,
      ) async {
        dispatches++;
        opening.complete();
        await continuation.future;
        if (!permitted()) return BetaBatchResult.retry;
        transmitted++;
        return BetaBatchResult.accepted;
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
        return BetaBatchResult.accepted;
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

  test(
    'four 30 minute offline sessions retain acquisition and exact geometry',
    () async {
      final dir = await scratch();
      var now = DateTime.utc(2026, 12, 5);
      BetaDiagnostics create() =>
          BetaDiagnostics(validatedInternet: () async => false, now: () => now);
      var recorder = create();
      await recorder.initialize(directory: dir);
      expect(recorder.enable('volume-fixture', upload: false), isTrue);
      final expectedGeometry = <List<List<int>>>[];
      for (var session = 0; session < 4; session++) {
        final geometry = <List<int>>[];
        final countBySlot = <int, int>{1: 0, 2: 0};
        recorder.startSession(transport: 'wifi_direct', role: 'group_owner');
        for (var second = 0; second < 1800; second++) {
          now = now.add(const Duration(seconds: 1));
          recorder.record(BetaDiagnosticEvent.gpsSample, {
            'mode': second < 15 ? 'preview' : 'shared',
            'raw_lat': 1.0,
            'raw_lon': second / 10000000,
            'display_lat': 1.0,
            'display_lon': second / 10000000,
            'raw_accuracy': 3,
            'display_accuracy': 3,
            'coordinate_age_ms': 10,
            'age_ms': 5,
            'decision': second == 10 ? 'acquired' : 'walking',
            'motion_score': 0.3,
            'motion_reliable': true,
            'moving': second > 15,
            'add_to_track': second > 15,
          });
          if (second % 5 == 0) {
            geometry.add([
              10000000,
              second,
              if (second.isEven && second % 300 == 0) 1 else 0,
            ]);
          }
          for (final (slot, phase) in [(1, 1), (2, 3)]) {
            if (second % 5 == phase) {
              countBySlot[slot] = countBySlot[slot]! + 1;
              recorder.recordTrack(
                peerSlot: slot,
                selfGeometry: const [],
                counts: {
                  'processed': countBySlot[slot]!,
                  'vertices': countBySlot[slot]!,
                  'segments': 1,
                },
              );
            }
            if (second % 15 == 0) {
              for (final protocol in ['LP35', 'LH32']) {
                recorder.record(BetaDiagnosticEvent.linkWindow, {
                  'peer_slot': slot,
                  'protocol': protocol,
                  'rtt_ms': 15,
                  'available': second ~/ 5,
                  'recovered': second ~/ 5,
                  'missing': 0,
                });
              }
            }
          }
          // Repeat the same local track on every rebuild, including remote-only updates.
          recorder.recordTrack(
            peerSlot: null,
            selfGeometry: List.of(geometry),
            counts: {
              'processed': geometry.length,
              'vertices': geometry.length,
              'segments': second ~/ 300 + 1,
            },
          );
          if (second % 5 == 4) await recorder.flush();
        }
        expectedGeometry.add(geometry);
        recorder.endSession();
        await recorder.flush();
      }
      final writeBytes = recorder.bytesWritten;
      expect(recorder.dropped, 0);
      recorder.dispose();

      recorder = create();
      await recorder.initialize(directory: dir);
      final rows = decode(await recorder.exportJsonl());
      final sessions = <String, List<Map<String, dynamic>>>{};
      for (final row in rows.skip(1)) {
        final id = properties(row)['session_id'] as String;
        (sessions[id] ??= []).add(row);
      }
      expect(sessions, hasLength(4));
      for (final (index, events) in sessions.values.indexed) {
        expect(events.first['event'], 'cm_diag_session_start');
        expect(
          events.where((row) => row['event'] == 'cm_diag_gps_sample'),
          hasLength(1800),
        );
        expect(properties(events.last)['total_seq_events'], events.length);
        expect(properties(events.last)['final'], isTrue);
        final geometry = <List<int>>[];
        var emittedVertices = 0;
        for (final event in events) {
          final data = properties(event);
          if (data['geometry_prefix'] case final int prefix) {
            geometry.removeRange(prefix, geometry.length);
            for (final vertex in data['self_geometry'] as List) {
              geometry.add((vertex as List).cast<int>());
              emittedVertices++;
            }
          }
        }
        expect(geometry, expectedGeometry[index]);
        expect(emittedVertices, geometry.length);
      }
      var bytesOnDisk = 0;
      await for (final entry in Directory('${dir.path}/beta-v2').list()) {
        if (entry is File) bytesOnDisk += await entry.length();
      }
      expect(writeBytes, lessThan(bytesOnDisk + 65536));
      // Expose aggregate evidence only.
      printOnFailure(
        'volume_fixture rows=${rows.length - 1} writes=$writeBytes disk=$bytesOnDisk',
      );
      expect(writeBytes, lessThan(12 * 1024 * 1024));
      expect(await recorder.revoke(), isTrue);
      recorder.dispose();
    },
  );

  test(
    'a recovered torn tail remains partial and eviction is charged to the losing session',
    () async {
      final dir = await scratch();
      BetaDiagnostics create() =>
          BetaDiagnostics(validatedInternet: () async => false, maxRows: 7);
      var recorder = create();
      await recorder.initialize(directory: dir);
      expect(recorder.enable('loss-fixture', upload: false), isTrue);
      recorder.startSession(transport: 'wifi_direct', role: 'client');
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'first'});
      recorder.endSession();
      await recorder.flush();
      final initial = decode(await recorder.exportJsonl());
      final firstSession = properties(initial[1])['session_id'];
      recorder.startSession(transport: 'wifi_direct', role: 'client');
      for (var index = 0; index < 6; index++) {
        recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'second'});
      }
      await recorder.flush();
      recorder.dispose();
      final journal = await Directory('${dir.path}/beta-v2')
          .list()
          .where((file) => file.path.endsWith('.jsonl'))
          .cast<File>()
          .single;
      await journal.writeAsString(
        '[10,{"torn":',
        mode: FileMode.append,
        flush: true,
      );

      recorder = create();
      await recorder.initialize(directory: dir);
      final restored = decode(await recorder.exportJsonl());
      final manifest = restored.first['manifest'] as Map;
      expect(manifest['partial_write_recovered'], isTrue);
      expect(manifest['sessions_without_final'], hasLength(1));
      expect((manifest['session_loss'] as Map)[firstSession], {
        'evicted_unsent': 3,
        'expired_unsent': 0,
        'rejected': 0,
      });
      expect(recorder.retained, 7);
      expect((await journal.readAsString()).endsWith('\n'), isTrue);
      expect(await recorder.revoke(), isTrue);
      recorder.dispose();
    },
  );

  test(
    'revocation recovers a corrupt installation identifier without migrating authority',
    () async {
      final dir = await scratch();
      final recorder = BetaDiagnostics(validatedInternet: () async => false);
      await recorder.initialize(directory: dir);
      expect(recorder.enable('old-consent', upload: false), isTrue);
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'old'});
      await recorder.flush();
      recorder.dispose();
      await File('${dir.path}/beta-v2/installation').writeAsString('corrupted');

      final recovered = BetaDiagnostics(validatedInternet: () async => false);
      await recovered.initialize(directory: dir);
      expect(recovered.storageError, isTrue);
      expect(await recovered.revoke(), isTrue);
      expect(recovered.available, isTrue);
      expect(recovered.collecting, isFalse);
      expect(recovered.retained, 0);
      expect(recovered.enable('new-consent', upload: false), isTrue);
      await recovered.revoke();
      recovered.dispose();
    },
  );

  test(
    'expiry removes the last slab and reopens its index range safely',
    () async {
      final dir = await scratch();
      var now = DateTime.utc(2026, 12, 5);
      BetaDiagnostics create() =>
          BetaDiagnostics(validatedInternet: () async => false, now: () => now);
      final journal = Directory('${dir.path}/beta-v2');
      var recorder = create();
      await recorder.initialize(directory: dir);
      expect(recorder.enable('expiry-test', upload: false), isTrue);
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'expired'});
      await recorder.flush();
      final oldSlab = await journal
          .list()
          .where((file) => file.path.endsWith('.jsonl'))
          .cast<File>()
          .single;
      final oldBytes = await oldSlab.readAsString();
      now = now.add(const Duration(days: 8));
      expect(decode(await recorder.exportJsonl()), hasLength(1));
      expect(await oldSlab.exists(), isFalse);
      recorder.dispose();

      // Simulate process death after the expiry checkpoint, before unlink.
      await oldSlab.writeAsString(oldBytes);
      recorder = create();
      await recorder.initialize(directory: dir);
      expect(await oldSlab.exists(), isFalse);
      recorder.record(BetaDiagnosticEvent.lifecycle, {'state': 'fresh'});
      await recorder.flush();
      recorder.dispose();

      recorder = create();
      await recorder.initialize(directory: dir);
      final rows = decode(await recorder.exportJsonl());
      expect(rows.skip(1).map((row) => properties(row)['state']), [
        null,
        'fresh',
      ]);
      expect(await recorder.revoke(), isTrue);
      expect(
        await journal
            .list()
            .where((file) => file.path.endsWith('.jsonl'))
            .isEmpty,
        isTrue,
      );
      recorder.dispose();
    },
  );
}
