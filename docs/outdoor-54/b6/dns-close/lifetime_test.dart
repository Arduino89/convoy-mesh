import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';
import 'package:flutter_test/flutter_test.dart';

import 'eu_test.dart' show snapshot, channel;

// Same public calls and injected v2 clock on the old and corrected trees.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final binding =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final manual = DiagnosticRecorder.forTest();
  tearDownAll(manual.dispose);
  late BetaDiagnostics b;
  late P9Diagnostics d;
  late Directory folder;
  late int ms;
  late Map<String, int> native;
  late bool online;
  late List<String> sent;
  late BetaBatchResult result;
  Future<BetaDiagnostics> create() async {
    final current = BetaDiagnostics(
      p9Only: true,
      now: () => DateTime.utc(2026, 1, 1).add(Duration(milliseconds: ms)),
      validatedInternet: () async => online,
      send: (rows, ok) async {
        expect(ok() && online, true);
        sent.add(jsonEncode(rows));
        return result;
      },
    );
    await current.initialize(directory: folder);
    return current;
  }

  setUp(() async {
    ms = 0;
    online = false;
    sent = [];
    result = BetaBatchResult.retry;
    native = snapshot(true);
    folder = await Directory.systemTemp.createTemp();
    binding.setMockMethodCallHandler(
      channel,
      (c) async => c.method == 'p1Read' ? native : true,
    );
    b = await create();
    d = P9Diagnostics(b, manual);
    expect(b.enable('bench', upload: true, p9Counters: true, p9Eu: true), true);
    expect(await b.p1.arm(eu: true), true);
  });
  tearDown(() async {
    await b.p1.settled;
    await b.flush();
    b.dispose();
    binding.setMockMethodCallHandler(channel, null);
    await folder.delete(recursive: true);
  });
  Future<List<Map>> rows() async {
    await b.p1.settled;
    await b.flush();
    return const LineSplitter()
        .convert(await b.exportJsonl())
        .skip(1)
        .map((l) => jsonDecode(l)['properties'] as Map)
        .toList();
  }

  void attempt(int n) => d.attempt('s$n', host: n.isOdd);
  void contact() {
    d.firstContact('a' * 64);
    d.count(P9Metric.linkUp);
  }

  void stop() => d.window(ms, null, end: true);

  test(
    'L1 late begin stays ordinary P9, including after clock rollback',
    () async {
      ms = 240001;
      d.begin(ms);
      attempt(1);
      final ask = d.needsWitness;
      ms = 500;
      contact();
      stop();
      final list = await rows();
      expect(list.any((p) => p.containsKey('p1_schema')) || ask, false);
      expect(list.any((p) => p['linkUp'] == 1), true);
    },
  );
  test(
    'L2 thirteenth attempt cannot obtain a reference; preserve accepted turns',
    () async {
      d.begin(0);
      for (var i = 1; i <= 13; i++) {
        ms = i * 1000;
        attempt(i);
      }
      final ask = d.needsWitness;
      contact();
      stop();
      final list = await rows();
      expect(ask || list.any((p) => p.containsKey('p1_trial_id')), false);
      expect(list.last['p1_partial'], true);
      expect(list.last['p1_turns'], 12);
      expect(list.where((p) => p.containsKey('p1_turn')).length, 2);
    },
  );
  test(
    'L3 Stop at 239s preserves turns after late read, restart and retry',
    () async {
      d.begin(0);
      attempt(1);
      contact();
      attempt(2);
      ms = 239000;
      stop();
      ms = 240700;
      native.addAll({'atMs': 240001, 'partial': 1});
      final list = await rows();
      expect(list.where((p) => p.containsKey('p1_turn')).length, 2);
      expect(list.last['p1_partial'], true);
      expect(list.last['p1_trial_id'] == 'a' * 64, true);
      final queued = jsonEncode(list);
      b.dispose();
      b = await create();
      expect(b.p1.armed, false);
      expect(queued == jsonEncode(await rows()), true);
      online = true;
      await b.sync();
      result = BetaBatchResult.accepted;
      await b.sync(retryPaused: true);
      expect(sent.length, 2);
      expect(sent.first == sent.last, true);
      expect(b.p1Status, 'partial');
    },
  );
  test(
    'L4 reply crossing deadline is discarded, no further local observations',
    () async {
      d.begin(0);
      attempt(1);
      expect(d.needsWitness, true);
      ms = 240000;
      contact();
      ms = 1;
      final open = d.needsWitness || d.localTurn != null;
      stop();
      final list = await rows();
      expect(
        open ||
            list.any((p) => p.containsKey('p1_trial_id') || p['p1_up'] == 1),
        false,
      );
      expect(list.last['p1_partial'], true);
    },
  );
  test(
    'L5 malformed turn cannot zero a reading or suppress next valid turn',
    () async {
      d.begin(0);
      attempt(1);
      contact();
      attempt(2);
      native['T1.advertisement.accepted'] = 65536;
      stop();
      final list = await rows();
      expect(
        list.where((p) => p.containsKey('p1_turn')).map((p) => p['p1_turn']),
        [2],
      );
      expect(list.last['p1_partial'], true);
      expect(list.last['p1_turns'], 2);
    },
  );
  test(
    'L6 clear during deferred close cannot replace evidence with next trial',
    () async {
      d.begin(0);
      attempt(1);
      contact();
      attempt(2);
      ms = 27000;
      stop();
      await b.p1.clear();
      native = {};
      expect(await b.p1.arm(eu: true), true);
      final list = await rows();
      expect(list.where((p) => p.containsKey('p1_turn')).length, 2);
      expect(list.last['p1_trial_id'] == 'a' * 64, true);
      expect(b.p1Reference, isNull);
    },
  );
  test(
    'L7 no first handshake retains individual observations without tag',
    () async {
      d.begin(0);
      attempt(1);
      attempt(2);
      ms = 27000;
      stop();
      final list = await rows();
      expect(list.last['p1_partial'], true);
      expect(list.any((p) => p.containsKey('p1_trial_id')), false);
      expect(list.where((p) => p.containsKey('p1_turn')).length, 2);
      online = true;
      result = BetaBatchResult.accepted;
      await b.sync();
      expect(sent.length, 1);
      expect(b.p1Status, 'partial');
    },
  );
  test('L8 no witness before an authorized turn', () async {
    d.begin(0);
    expect(d.needsWitness, false);
    attempt(1);
    expect(d.needsWitness, true);
    await b.revoke();
    expect(d.needsWitness, false);
  });

  test(
    'L9 active turn at cutoff keeps its TXT reading with unknown end',
    () async {
      d.begin(0);
      attempt(1);
      contact();
      attempt(2);
      native.remove('T2.end');
      native.addAll({
        'atMs': 240001,
        'partial': 1,
        'T2.L1.txt.in': 2,
        'T2.L1.txt.revision_stale': 2,
      });
      ms = 241000;
      stop();
      final list = await rows();
      final search = list.where((p) => p['p1_turn'] == 2);
      expect(search.length, 1);
      expect(search.single['p1_end'], -1);
      expect(search.single['p1_txt_in'], 2);
      expect(search.single['p1_partial'], true);
    },
  );

  test('L10 delayed arm response cannot extend acquisition', () async {
    await b.p1.clear();
    binding.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'p1Arm') ms = 240001;
      return true;
    });
    final accepted = await b.p1.arm(eu: true);
    expect(accepted, false);
    expect(b.p1.armed, false);
    d.begin(ms);
    attempt(1);
    contact();
    stop();
    expect((await rows()).any((p) => p.containsKey('p1_schema')), false);
  });
  test(
    'L11 frozen final observation survives later TXT callbacks and reread',
    () async {
      d.begin(0);
      attempt(1);
      contact();
      attempt(2);
      ms = 27000;
      stop();
      final list = await rows();
      expect(list.last['p1_partial'], false);
      native['T2.L1.txt.in'] = 7;
      ms = 241000;
      final again = await b.p1.read();
      expect(again?['T2.L1.txt.in'], 0);
      expect(again?['partial'], 0);
      expect(jsonEncode(await rows()) == jsonEncode(list), true);
    },
  );
}
