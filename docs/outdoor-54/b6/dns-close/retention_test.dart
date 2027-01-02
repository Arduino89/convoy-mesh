import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter_test/flutter_test.dart';

import 'eu_test.dart' show channel, snapshot;

class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime.utc(2026, 1, 1);
  final edge = start.add(const Duration(days: 7));
  final before = edge.subtract(const Duration(milliseconds: 1));
  final past = edge.add(const Duration(milliseconds: 1));
  final expired = edge.add(const Duration(seconds: 60));
  late DateTime clock;
  late Directory seed, root;
  late List<dynamic> original;
  final requests = <String>[];
  var online = false;
  var result = BetaBatchResult.retry;
  var probes = 0;
  Future<void> Function(int)? crossing;

  Future<bool> validate() async {
    if (!online) return false;
    probes++;
    await crossing?.call(probes);
    return true;
  }

  Future<BetaDiagnostics> open(
    Directory dir, {
    BetaDiagnosticSend? send,
  }) async {
    final b = BetaDiagnostics(
      p9Only: true,
      maxRows: 5,
      now: () => clock,
      validatedInternet: validate,
      send:
          send ??
          (rows, permitted) async {
            requests.add(jsonEncode(rows));
            return result;
          },
    );
    await b.initialize(directory: dir);
    await Future<void>.delayed(Duration.zero);
    return b;
  }

  Future<void> checkLoss(BetaDiagnostics b, int expiredCount) async {
    expect(b.dropped, expiredCount);
    expect(b.accepted, 0);
    expect(b.p1Status, contains('partial'));
    final manifest = jsonDecode(
      (await b.exportJsonl()).split('\n').first,
    )['manifest'];
    expect(
      manifest['session_loss'].values.single['expired_unsent'],
      expiredCount,
    );
  }

  setUpAll(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (c) async => c.method == 'p1Read' ? snapshot(true) : true,
    );
    clock = start;
    seed = await Directory.systemTemp.createTemp();
    final b = await open(seed);
    final manual = DiagnosticRecorder.forTest();
    try {
      expect(
        b.enable('bench', upload: true, p9Counters: true, p9Eu: true),
        true,
      );
      expect(await b.p1.arm(eu: true), true);
      final d = P9Diagnostics(b, manual);
      d.begin(0);
      d.attempt('control', host: true);
      d.firstContact('a' * 64);
      d.count(P9Metric.linkUp);
      d.count(P9Metric.linkDown);
      d.attempt('recovery', host: false);
      clock = start.add(const Duration(seconds: 24));
      d.window(24000, null, end: true);
      await b.p1.settled;
      original = (await b.exportJsonl())
          .split('\n')
          .skip(1)
          .map(jsonDecode)
          .toList();
      expect(original.length, 5);
      expect(b.p1Status, 'pending');
      expect(requests, isEmpty);
    } finally {
      b.dispose();
      manual.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
  tearDownAll(() => seed.delete(recursive: true));
  setUp(() async {
    root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final dest = Directory('${root.path}/beta-v2')..createSync();
    for (final f in Directory(
      '${seed.path}/beta-v2',
    ).listSync().whereType<File>()) {
      await f.copy('${dest.path}/${f.uri.pathSegments.last}');
    }
    clock = before;
    requests.clear();
    crossing = null;
    probes = 0;
    online = false;
    result = BetaBatchResult.retry;
  });
  test('retention: post-selection expiry keeps unexpired suffix exact across restart', () async {
    final b = await open(root);
    crossing = (probe) async {
      if (probe == 2) clock = past;
    };
    online = true;
    await b.sync();
    expect(requests.length, 0);
    expect(b.pending, 4);
    await checkLoss(b, 1);
    b.dispose();

    online = false;
    final restored = await open(root);
    addTearDown(restored.dispose);
    await checkLoss(restored, 1);
    online = true;
    await restored.sync();
    result = BetaBatchResult.accepted;
    await restored.sync(retryPaused: true);
    expect(requests.length, 2);
    expect(requests.first == jsonEncode(original.skip(1).toList()), true);
    expect(requests.last == requests.first, true);
    expect(restored.accepted, 4);
    expect(restored.pending, 0);
    expect(restored.p1Status, 'partial');
  });

  test(
    'retention: manual retry after quota may not send expired rows',
    () async {
      final b = await open(root);
      addTearDown(b.dispose);
      result = BetaBatchResult.quota;
      online = true;
      await b.sync();
      expect(requests.length, 1);
      result = BetaBatchResult.accepted;
      clock = expired;
      await b.sync(retryPaused: true);
      expect(requests.length, 1);
      expect(b.retained, 0);
      await checkLoss(b, 5);
    },
  );

  test(
    'retention: expiry during initial online validation records losses',
    () async {
      final b = await open(root);
      addTearDown(b.dispose);
      online = true;
      crossing = (probe) async {
        if (probe == 1) clock = expired;
      };
      await b.sync();
      expect(requests.length, 0);
      expect(b.retained, 0);
      await checkLoss(b, 5);
    },
  );

  test(
    'retention: the existing seven-day boundary remains inclusive',
    () async {
      final b = await open(root);
      addTearDown(b.dispose);
      online = true;
      result = BetaBatchResult.accepted;
      clock = edge;
      await b.sync();
      expect(requests.single == jsonEncode(original), true);
      expect(b.accepted, 5);
      expect(b.dropped, 0);
      expect(b.p1Status, 'sent (ACK)');
    },
  );

  for (final action in ['expiry', 'revoke', 'eviction', 'control']) {
    test('retention: HTTP loopback $action during final body check', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        final body = await utf8.decoder.bind(r).join();
        if (body.isNotEmpty) requests.add(body);
        r.response.write('{"status":1}');
        await r.response.close();
      });
      late BetaDiagnostics b;
      var checked = false;
      final sender = BetaDiagnostics.configuredSender(
        enabled: true,
        paused: false,
        token: 'phc_synthetic_local_only_do_not_use_remotely',
        loopback: Uri.parse('http://127.0.0.1:${server.port}/batch/'),
        validatedInternet: () async {
          if (checked) return online;
          checked = true;
          switch (action) {
            case 'expiry':
              clock = expired;
            case 'revoke':
              await b.revoke();
            case 'eviction':
              b.startSession(transport: 'wifi_direct_p9', role: 'participant');
          }
          return online;
        },
      );
      expect(sender, isNotNull);
      b = await open(root, send: sender);
      addTearDown(b.dispose);
      online = true;
      await HttpOverrides.runWithHttpOverrides(() => b.sync(), _LoopbackHttp());
      expect(checked, true);
      if (action == 'control') {
        expect(b.accepted, 5);
        expect(
          jsonEncode(jsonDecode(requests.single)['batch']) ==
              jsonEncode(original),
          true,
        );
        return;
      }
      expect(requests.length, 0);
      expect(b.accepted, 0);
      switch (action) {
        case 'expiry':
          await checkLoss(b, 5);
          expect(b.retained, 0);
        case 'revoke':
          expect(b.collecting, false);
          expect(b.retained, 0);
        case 'eviction':
          expect(b.dropped, 1);
          expect(b.pending, 5);
          expect(b.p1Status, contains('partial'));
      }
    });
  }
}
