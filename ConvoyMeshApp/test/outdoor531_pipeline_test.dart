import 'dart:convert';
import 'dart:io';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const handle = 'bench-origin';
Map<String, Object?> observation(
  String stage,
  String result,
  int call, [
  int value = -1,
]) => {
  'type': 'p9_observation',
  'session_id': handle,
  'stage': stage,
  'outcome': result,
  'call': call,
  'value': value,
  'duration_ms': 5,
  'native_ms': 8,
};

// The differential JVM bench passes the actual encoded callback stream.
// Keep the Dart-only CI variant independent from an Android SDK.
List<Map<String, Object?>> envelopes(String stage) {
  const codec = StandardMethodCodec();
  final root = Platform.environment['CONVOY_B531_ENVELOPES'];
  final data = <ByteData>[];
  if (root != null) {
    final file = stage == 'query' ? 'query' : 'cleanup';
    final b = File('$root/$file.bin').readAsBytesSync();
    for (var i = 0; i < b.length;) {
      final n = ByteData.sublistView(b, i, i + 4).getUint32(0);
      i += 4;
      data.add(ByteData.sublistView(Uint8List.fromList(b.sublist(i, i + n))));
      i += n;
    }
  } else {
    for (final status in [
      'call',
      'timed_out',
      'late',
      stage == 'query' ? 'rejected' : 'absent',
    ]) {
      data.add(
        codec.encodeSuccessEnvelope(
          observation(stage, status, 3, status == 'rejected' ? 2 : -1),
        ),
      );
    }
  }
  return data
      .map((e) => Map<String, Object?>.from(codec.decodeEnvelope(e) as Map))
      .toList();
}

void main() {
  const aliases = ['Peak One', 'Peak Two', 'Lake East'];
  test(
    'three testers, offline reload, stable replay, UUID attribution and revoke',
    () async {
      final oldVersion = DiagnosticRecorder.appVersion;
      addTearDown(() => DiagnosticRecorder.appVersion = oldVersion);
      DiagnosticRecorder.appVersion = '0.7.7-outdoor+53';
      final root = await Directory.systemTemp.createTemp('p9-test-');
      addTearDown(() => root.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = <List>[];
      var online = false;
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        received.add(body['batch'] as List);
        request.response.statusCode = received.length.isOdd ? 503 : 200;
        request.response.write(received.length.isOdd ? '{}' : '{"status":1}');
        await request.response.close();
      });
      final send = BetaDiagnostics.configuredSender(
        enabled: true,
        paused: false,
        token: 'phc_synthetic_local_only_do_not_use_remotely',
        validatedInternet: () async => online,
        loopback: Uri.parse('http://127.0.0.1:${server.port}/batch/'),
      );
      Future<BetaDiagnostics> open(Directory d) async {
        final beta = BetaDiagnostics(
          p9Only: true,
          validatedInternet: () async => online,
          send: send,
        );
        await beta.initialize(directory: d);
        await Future<void>.delayed(Duration.zero);
        return beta;
      }

      final all = <Map>[];
      for (final (n, alias) in aliases.indexed) {
        final dir = await Directory('${root.path}/$n').create();
        online = false;
        var b = await open(dir);
        expect(
          b.enable(
            'fixture',
            upload: true,
            p9Counters: true,
            p9Eu: true,
            radioAlias: alias,
          ),
          true,
        );
        final recorder = DiagnosticRecorder.forTest();
        final p = P9Diagnostics(b, recorder)..begin(0);
        p.attempt(handle, host: false);
        for (final e in envelopes('query')) {
          p.native(e);
        }
        p.window(15000, null);
        p.attempt('other-radio', host: false);
        // A late resolution from the old attempt cannot be moved to the new one.
        p.native(observation('query', 'accepted', 99));
        for (final e in envelopes('cleanupCheck')) {
          p.native({...e, 'session_id': 'other-radio'});
        }
        p.window(18000, null, end: true);
        await b.flush();
        final archived = LineSplitter.split(
          await b.exportJsonl(),
        ).skip(1).map(jsonDecode).toList();
        expect(archived, hasLength(4));
        expect(b.pending, 4);
        expect(received, hasLength(n * 2));
        b.dispose();
        recorder.dispose();

        b = await open(dir);
        expect(b.traceAlias, alias);
        expect(b.pending, 4);
        online = true;
        await b.sync(retryPaused: true);
        expect(b.lastResult, BetaBatchResult.retry);
        expect(b.pending, 4);
        await b.sync(retryPaused: true);
        expect(b.lastResult, BetaBatchResult.accepted);
        expect(b.pending, 0);
        expect(b.accepted, 4);
        expect(received, hasLength(n * 2 + 2));
        expect(received[n * 2], archived);
        expect(received.last, archived);
        final rows = received.last.cast<Map>();
        all.addAll(rows);
        expect(rows.map((e) => e['event']), [
          'cm_diag_session_start',
          'cm_diag_p9_window',
          'cm_diag_p9_window',
          'cm_diag_session_summary',
        ]);
        expect(rows.map((e) => e['properties']['seq_no']), [0, 1, 2, 3]);
        for (final (idx, stage) in ['query', 'cleanupCheck'].indexed) {
          final props = rows[1 + idx]['properties'];
          expect(props['tester_alias'], alias);
          final trace = props['radio_trace_v2'] as List;
          expect(P9Diagnostics.validTrace(trace), true);
          expect(
            trace.every((r) => r[0] > 0 && r[1] >= 0 && r[2] == idx + 1),
            true,
          );
          final first = trace.firstWhere((r) => r[3] == stage);
          final call = trace.where((r) => r[3] == stage && r[6] == first[6]);
          expect(call.map((r) => r[4]), [
            'call',
            'timed_out',
            'late',
            idx == 0 ? 'rejected' : 'absent',
          ]);
          expect(call.last[5], idx == 0 ? 2 : -1);
          expect(call.every((r) => r[7] >= 0 && r[8] >= 0), true);
          if (idx == 1) {
            expect(props['trace_omitted'], 1);
            expect(trace.any((r) => r[6] == 99), false);
          }
        }
        expect(
          jsonEncode(rows),
          isNot(matches(r'bench-origin|other-radio|inv-42|fixture|phc_')),
        );
        expect(await b.revoke(), true);
        b.dispose();
        b = await open(dir);
        expect(b.traceAlias, isNull);
        expect(b.retained, 0);
        expect(b.uploadAllowed, false);
        await b.sync(retryPaused: true);
        expect(received, hasLength(n * 2 + 2));
        b.dispose();
      }
      expect(all.map((e) => e['uuid']).toSet(), hasLength(12));
      expect(
        all.map((e) => e['properties']['installation_id']).toSet(),
        hasLength(3),
      );
      // Join without using arrival order or a mutable profile.
      String key(Map e) {
        final p = e['properties'];
        expect(p['version_code'], 53);
        return jsonEncode([
          p['installation_id'],
          p['session_id'],
          p['version_code'],
          p['build_commit'],
        ]);
      }

      final bindings = <String, Set<String>>{};
      for (final e in all.reversed) {
        if (e['event'] == 'cm_diag_p9_window') {
          (bindings[key(e)] ??= <String>{}).add(
            e['properties']['tester_alias'] as String,
          );
        } else {
          expect(e['properties'].containsKey('tester_alias'), false);
        }
      }
      expect(bindings, hasLength(3));
      for (final (i, e) in all.indexed) {
        expect(bindings[key(e)]!.single, aliases[i ~/ 4]);
      }
    },
  );

  test(
    'DNS flood preserves timeout and late result or advertises gaps',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final b = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () async => false,
        send: (_, _) async => fail('offline'),
      );
      await b.initialize(directory: dir);
      expect(
        b.enable(
          'demo',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'North',
        ),
        true,
      );
      final p = P9Diagnostics(b, DiagnosticRecorder.forTest())
        ..begin(0)
        ..attempt(handle, host: false);
      for (var i = 0; i < 200; i++) {
        p.native(observation('dnsTxt', 'different', 0));
      }
      p.native(observation('dnsTxt', 'truncated', 0));
      for (final status in ['call', 'timed_out', 'late', 'rejected']) {
        p.native(
          observation('query', status, 4, status == 'rejected' ? 2 : -1),
        );
      }
      p.window(10, null, end: true);
      await b.flush();
      final props = jsonDecode(
        (await b.exportJsonl()).split('\n')[2],
      )['properties'];
      final trace = props['radio_trace_v2'] as List;
      expect(trace.length, lessThanOrEqualTo(80));
      expect(props['trace_omitted'], 137);
      expect(trace.skip(64).map((r) => r[4]), [
        'truncated',
        'call',
        'timed_out',
        'late',
        'rejected',
        'received',
      ]);
      expect(trace.last[3], 'stop');
      await b.revoke();
      b.dispose();
    },
  );
}
