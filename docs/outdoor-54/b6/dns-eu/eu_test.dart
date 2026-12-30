import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter/material.dart';
import 'package:convoy_mesh/pages/diagnostic_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _LoopbackHttp extends HttpOverrides {}

const channel = MethodChannel('convoy_mesh/wifi_direct_lab');
Map<String, int> snapshot(bool host) => {
  'partial': 0,
  'atMs': 27000,
  for (int i = 1; i <= 2; i++) ...{
    'T$i.begin': (i - 1) * 12000,
    'T$i.end': i * 12000,
    'T$i.final.stopped': 1,
    for (final k in [
      'clearLocalServices',
      'clearServiceRequests',
      'stopPeerDiscovery',
      'cancelConnect',
    ])
      'T$i.C1.$k.ack': 1,
    'T$i.C1.closed': 1,
    'T$i.C1.clearLocalServices.call': 1,
    'T$i.removeGroup.call': 1,
    'T$i.removeGroup.accepted': 1,
    'T$i.cleanupCheck.call': 1,
    'T$i.cleanupCheck.absent': 1,
    if ((i == 1) == host) ...{
      'T$i.advertisement.accepted': 1,
      'T$i.advertisedMs': (i - 1) * 12000 + 20,
    } else ...{
      'T$i.L1.installed': 1,
      'T$i.L1.query.call': 1,
      'T$i.L1.query.accepted': 1,
      'T$i.L1.query.replyMs': (i - 1) * 12000 + 50,
      'T$i.L1.state.started': 1,
      'T$i.L1.svc.in': 0,
      'T$i.L1.txt.in': i == 1 ? 1 : 0,
      if (i == 1) ...{'T$i.L1.txt.ok': 1, 'T$i.L1.txt.sent': 1},
    },
  },
  'forbidden_untrusted_field': 123,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final binding =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;
  late Map<String, int>? response;
  var online = false;
  final requests = <String>[];
  var result = BetaBatchResult.retry;
  final manual = DiagnosticRecorder.forTest();
  setUp(() async {
    online = false;
    requests.clear();
    result = BetaBatchResult.retry;
    root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    response = null;
    binding.setMockMethodCallHandler(
      channel,
      (c) async => c.method == 'p1Read' ? response : true,
    );
    addTearDown(() => binding.setMockMethodCallHandler(channel, null));
  });
  tearDownAll(manual.dispose);
  Future<BetaDiagnostics> open(String slot, {int capacity = 16000}) async {
    final b = BetaDiagnostics(
      p9Only: true,
      maxRows: capacity,
      validatedInternet: () async => online,
      send: (rows, permitted) async {
        expect(online && permitted(), true);
        requests.add(jsonEncode(rows));
        return result;
      },
    );
    await b.initialize(
      directory: Directory('${root.path}/$slot')..createSync(recursive: true),
    );
    await Future<void>.delayed(Duration.zero);
    return b;
  }

  void consent(BetaDiagnostics b) => expect(
    b.enable(
      'bench',
      upload: true,
      p9Counters: true,
      p9Eu: true,
      radioAlias: 'Test Local',
    ),
    true,
  );
  Future<void> trial(BetaDiagnostics b, bool owner, {String? drop}) async {
    response = snapshot(owner)..remove(drop);
    expect(await b.p1.arm(eu: true), true);
    final d = P9Diagnostics(b, manual);
    d.begin(0);
    expect(b.p1Status, 'collected');
    d.attempt('control', host: owner);
    d.firstContact('a' * 64);
    d.count(P9Metric.linkUp);
    if (!owner) {
      d.native({
        'session_id': 'control',
        'stage': 'dnsTxt',
        'outcome': 'match',
        'value': 1,
        'call': 1,
        'native_ms': 1,
        'duration_ms': 1,
      });
    }
    d.count(P9Metric.linkDown);
    d.attempt('recovery', host: !owner);
    d.firstContact('b' * 64);
    d.window(24000, '1' * 32, end: true);
    await b.p1.settled;
    await b.flush();
  }

  test('P1 EU: two offline queues, restart, exact retry, no private fields, per-session ACK', () async {
    final merged = <dynamic>[];
    for (final owner in [true, false]) {
      final slot = owner ? 'a' : 'b';
      online = false;
      final b = await open(slot);
      consent(b);
      await trial(b, owner);
      expect(requests, isEmpty);
      expect(b.p1Status, 'pending');
      b.dispose();
      final restored = await open(slot);
      expect(restored.pending, 5);
      expect(restored.p1Status, 'pending');
      online = true;
      result = BetaBatchResult.retry;
      await restored.sync();
      expect(requests.length, 1);
      expect(restored.pending, 5);
      result = BetaBatchResult.accepted;
      await restored.sync(retryPaused: true);
      expect(requests.length, 2);
      expect(requests.first == requests.last, true);
      expect(restored.p1Status, 'sent (ACK)');
      expect(restored.pending, 0);
      final rows = jsonDecode(requests.last) as List;
      for (final key in [
        'tester_alias',
        'Test Local',
        'radio_trace_v2',
        'group_corr_id',
        'forbidden_untrusted_field',
        'private-handle',
        'latitude',
        'longitude',
        'room',
        'T1.',
      ]) {
        expect(requests.last.contains(key), false);
      }
      expect(rows.every((r) => utf8.encode(jsonEncode(r)).length < 4096), true);
      final p = rows.last['properties'];
      expect(
        p['p1_trial_id'] == 'a' * 64 &&
            p['p1_partial'] == false &&
            p['total_seq_events'] == rows.length,
        true,
      );
      merged.addAll(rows);
      requests.clear();
      expect(await restored.p1.arm(eu: true), true);
      expect(restored.p1Status != 'sent (ACK)', true);
      await restored.p1.clear();
      restored.dispose();
    }
    final fixture = Platform.environment['EU_SYNTHETIC'];
    if (fixture != null) {
      await File(fixture).writeAsString(jsonEncode(merged), flush: true);
    }
  });

  test(
    'P9 alone never opts a phone into P1 EU; revocation wins during closing',
    () async {
      final b = await open('local');
      expect(await b.p1.arm(eu: true), false);
      expect(b.enable('bench', upload: false, p9Counters: true), true);
      expect(await b.p1.arm(eu: true), false);
      expect(await b.p1.arm(), true);
      await b.p1.clear();
      expect(await b.revoke(), true);
      consent(b);
      final d = P9Diagnostics(b, manual);
      d.begin(0);
      expect(await b.p1.arm(eu: true), false);
      d.window(1, null, end: true);
      await b.flush();
      online = true;
      result = BetaBatchResult.accepted;
      await b.sync();
      expect(requests.any((q) => q.contains('p1_')), false);
      online = false;
      requests.clear();
      expect(await b.p1.arm(eu: true), true);
      d.begin(2);
      d.attempt('private-handle', host: true);
      d.window(10, null, end: true);
      expect(await b.revoke(), true);
      await b.p1.settled;
      expect(b.retained, 0);
      expect(b.p1Status, isNull);
      b.dispose();
      final restored = await open('local');
      online = true;
      await restored.sync();
      expect(restored.pending, 0);
      expect(requests, isEmpty);
      restored.dispose();
    },
  );

  test(
    'Restarted spool revocation before reconnect deletes pending EU receipts',
    () async {
      final b = await open('withdraw');
      consent(b);
      await trial(b, true);
      b.dispose();
      final restored = await open('withdraw');
      expect(restored.pending, 5);
      expect(await restored.revoke(), true);
      online = true;
      await restored.sync();
      expect(restored.retained, 0);
      expect(requests, isEmpty);
      expect(
        Directory('${root.path}/withdraw/beta-v2')
            .listSync()
            .where((f) => f.path.endsWith('.jsonl')),
        isEmpty,
      );
      restored.dispose();
    },
  );

  test('Missing channel, startError, native truncation and no control yield explicit gaps', () async {
    final b = await open('missing');
    consent(b);
    expect(await b.p1.arm(eu: true), true);
    final d = P9Diagnostics(b, manual);
    d.begin(0);
    d.attempt('private-handle', host: false);
    d.native({
      'session_id': 'private-handle',
      'stage': 'peersChanged',
      'outcome': 'truncated',
      'value': 1,
      'call': 1,
      'native_ms': 1,
      'duration_ms': 1,
    });
    d.count(P9Metric.startError);
    d.firstContact(null);
    d.firstContact('a' * 64);
    d.window(1, null, end: true);
    await b.p1.settled;
    expect(b.p1Status, contains('partial'));
    expect(b.p1Reference, isNull);
    online = true;
    result = BetaBatchResult.accepted;
    await b.sync();
    expect(b.p1Status, 'partial');
    final rows = jsonDecode(requests.single) as List;
    expect(rows.length, 3);
    expect(rows[1]['properties']['trace_omitted'], 1);
    expect(rows[1]['properties']['startError'], 1);
    expect(rows.last['properties']['p1_partial'], true);
    expect(rows.last['properties'].containsKey('p1_trial_id'), false);
    b.dispose();
  });

  test(
    'Local loss and ACK cannot mask a missing start or a missing TXT reading',
    () async {
      final b = await open('small', capacity: 3);
      consent(b);
      await trial(b, true, drop: 'T2.L1.txt.in');
      expect(b.p1Status, contains('partial'));
      result = BetaBatchResult.accepted;
      online = true;
      await b.sync();
      final rows = jsonDecode(requests.single) as List;
      expect(rows.length, 3);
      expect(rows.last['properties']['dropped_unsent'], 2);
      expect(rows[1]['properties']['p1_txt_in'], -1);
      expect(rows.first['properties']['p1_partial'], true);
      expect(b.p1Status, 'partial');
      b.dispose();
    },
  );

  test(
    'Malformed restored events and missing P1 authority never reach the sender',
    () async {
      final b = await open('disk');
      consent(b);
      await trial(b, true);
      b.dispose();
      final folder = Directory('${root.path}/disk/beta-v2');
      final slab = folder.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.jsonl'),
      );
      final saved = slab.readAsLinesSync();
      final auth = File('${folder.path}/consent.json');
      for (final delta in <Map<String, dynamic>>[
        {'tester_alias': 'Test Local'},
        {'p1_extra': 'private-handle'},
        {'p1_state': 'bad'},
        {'p1_query': 65536},
        {'p1_trial_id': 'z' * 64},
        {'p1_trial_id': 'a' * 4100},
        {'p1_schema': true},
        {'p1_owner': -1},
        {'radio_trace_v2': []},
        {'group_corr_id': 'a' * 32},
        {'app_version': 'arbitrary text'},
        {'p1_down': false},
        {},
      ]) {
        final lines = List.of(saved);
        final item = jsonDecode(lines[2]);
        if (delta.isEmpty) {
          final authority = jsonDecode(auth.readAsStringSync()) as Map;
          authority.remove('p1_sessions');
          auth.writeAsStringSync(jsonEncode(authority));
        } else {
          (item[1]['properties'] as Map).addAll(delta);
          lines[2] = jsonEncode(item);
        }
        slab.writeAsStringSync('${lines.join('\n')}\n');
        online = false;
        final restored = await open('disk');
        online = true;
        await restored.sync();
        expect(restored.storageError, true);
        expect(requests, isEmpty);
        restored.dispose();
      }
    },
  );

  test('Existing HTTP loopback: quota pause, durable retry and ACK of the same P1 envelopes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      final body = await utf8.decoder.bind(r).join();
      expect(
        utf8.encode(body).length,
        lessThan(DetailedDiagnosticUpload.maxRequestBytes),
      );
      requests.add(jsonEncode(jsonDecode(body)['batch']));
      r.response.write(
        requests.length == 1
            ? '{"status":1,"quota_limited":true}'
            : '{"status":1}',
      );
      await r.response.close();
    });
    final send = BetaDiagnostics.configuredSender(
      enabled: true,
      paused: false,
      token: 'phc_synthetic_local_only_do_not_use_remotely',
      validatedInternet: () async => online,
      loopback: Uri.parse('http://127.0.0.1:${server.port}/batch/'),
    );
    expect(send, isNotNull);
    final b = BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => online,
      send: send,
    );
    await b.initialize(directory: root);
    consent(b);
    await trial(b, true);
    expect(requests, isEmpty);
    // Restore the SDK HTTP transport in this zone only. configuredSender pins
    // this synthetic profile to 127.0.0.1 with redirects and proxies disabled.
    await HttpOverrides.runWithHttpOverrides(() async {
      online = true;
      await b.sync();
      expect(b.p1Status, 'failed · pending');
      expect(b.pending, 5);
      await b.sync();
      expect(requests.length, 1);
      await b.sync(retryPaused: true);
      expect(requests.length, 2);
      expect(requests.first == requests.last, true);
      expect(b.p1Reference == 'a' * 64, true);
      expect(b.p1Status, 'sent (ACK)');
    }, _LoopbackHttp());
    b.dispose();
  });

  test('Single rejected row is never reported as ACK', () async {
    final b = await open('bad');
    consent(b);
    await trial(b, false);
    result = BetaBatchResult.rejected;
    online = true;
    await b.sync();
    expect(b.p1Status, 'failed · partial');
    b.dispose();
  });

  testWidgets('EU requires a second, explicit choice before the outing', (
    tester,
  ) async {
    final b = (await tester.runAsync(() => open('ui')))!;
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticPage(
          deviceIdOverride: 1,
          deviceNameOverride: 'Test',
          betaOverride: b,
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

    const label = 'Acconsento alla prova DNS e all’invio P1 EU';
    await tap('Diagnostica privata gruppo Wi-Fi');
    expect(find.text(label), findsNothing);
    await tester.runAsync(() async => consent(b));
    await tester.pumpAndSettle();
    expect(b.p1.armed, false);
    await tap(label);
    expect(b.p1.euEnabled, true);
    expect(b.p1Status, 'armed');
    expect(find.text(label), findsNothing);
    expect(find.textContaining('Nessun invio aggiuntivo'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    b.dispose();
  });
}
