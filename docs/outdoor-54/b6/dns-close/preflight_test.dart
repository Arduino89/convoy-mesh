// Field50 doubles and synthetic SQL fixtures only. No raw identifiers or
// evidence are printed. Private snapshot digests stay in memory.
import 'dart:convert';
import 'dart:io';

import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/pages/diagnostic_page.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bank.dart';
import 'field_test.dart' show join, real, Start;

const channel = 'convoy_mesh/shared_outing';
Future<Map> command(
  JVM j,
  int slot,
  String method, [
  Map<String, Object>? data,
]) async => codec.decodeEnvelope(
  await j.send(slot, 'p9', codec.encodeMethodCall(MethodCall(method, data))),
) as Map;

Future<void> close(JVM j) async {
  await j.p.stdin.close();
  expect(await j.p.exitCode, 0);
}

Future<void> create(JVM j, int slot, {bool active = false}) async {
  await command(j, slot, 'start', {
    'mode': 'create',
    'flags': 0,
    'generation': 'test',
  });
  if (!active) await command(j, slot, 'finish', {'generation': 'test'});
}

// Compare all synthetic file names, lengths, last-write times and content,
// including encrypted SQL, disposable keys, consent and installation metadata.
String snapshot(Directory d) {
  final rows = <String>[];
  for (final f in d.listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('/read-armed') || f.path.endsWith('/read-fired')) {
      continue;
    }
    rows.add(
      '${f.path}|${f.lastModifiedSync().microsecondsSinceEpoch}|${f.lengthSync()}|${sha256.convert(f.readAsBytesSync())}',
    );
  }
  return sha256.convert(utf8.encode((rows..sort()).join('\n'))).toString();
}

// As in the previous paired replay, capture only the synthetic active outing.
// Both copies are distinct and Stops only affect the original fixtures.
Future<void> seed(Directory root) async {
  final seed = JVM();
  await seed.start();
  try {
    for (final i in [0, 2]) {
      for (int n = 0; n < 18; n++) {
        await create(seed, i);
      }
    }
    await create(seed, 1, active: true);
    expect((await command(seed, 1, 'preflight'))['status'], 'busy');
    final client = Phone(seed, 0), host = Phone(seed, 2);
    await host.start(SharedOutingStart.create);
    await join(host, client);
    host.move();
    client.move();
    await until(
      () => host.o.stored > 0 && client.o.stored > 0,
      'active durable outing',
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final dest = Directory('${root.path}-active');
    expect(dest.existsSync(), false);
    expect((await Process.run('cp', ['-R', root.path, dest.path])).exitCode, 0);
    await client.o.stop();
    await host.o.stop();
    await close(seed);
    root.renameSync('${root.path}-stopped');
    dest.renameSync(root.path);
  } catch (_) {
    seed.p.kill();
    rethrow;
  }
}

void main() {
  testWidgets(
    'P1 private panel → MethodChannel → readonly latest, roster and capacity',
    (tester) async {
      final root = Directory(Platform.environment['BANK_STATE']!);
      expect(!root.existsSync() || root.listSync().isEmpty, true);
      final j = JVM();
      int slot = 0;
      int radio = 0, sends = 0, probes = 0;
      final beta = BetaDiagnostics(
        p9Only: true,
        validatedInternet: () async => false,
        send: (rows, permitted) async {
          sends++;
          throw StateError('unexpected transport');
        },
      );
      late String prior;
      final binding =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      await real(tester, () async {
        await seed(root);
        j.radioCall = (_, _) => radio++;
        await j.start();
        await beta.initialize(
          directory: Directory('${root.path}/beta')..createSync(),
        );
        final id = File('${root.path}/beta/beta-v2/installation')
            .readAsStringSync();
        prior = sha256
            .convert(utf8.encode('convoy-beta-installation:$id'))
            .toString();
        expect(
          beta.enable(
            'bench',
            upload: true,
            p9Counters: true,
            p9Eu: true,
            radioAlias: 'Test Local',
          ),
          true,
        );
        await beta.flush();
      });
      final messages = <String>[];
      binding.setMockMessageHandler(channel, (message) async {
        final method = codec.decodeMethodCall(message!).method;
        messages.add(method);
        expect(method, 'preflight');
        probes++;
        return j.send(slot, 'p9', message);
      });
      for (final name in [
        'convoy_mesh/wifi_direct_lab',
        'convoy_mesh/system',
        'flutter.baseflow.com/geolocator',
      ]) {
        binding.setMockMessageHandler(name, (bytes) async {
          messages.add('unexpected');
          return codec.encodeErrorEnvelope(code: 'not_permitted');
        });
        addTearDown(() => binding.setMockMessageHandler(name, null));
      }
      addTearDown(() => binding.setMockMessageHandler(channel, null));
      Future<void> tap(String caption) async {
        final label = find.text(caption);
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        await tester.tap(label);
        await tester.pumpAndSettle();
      }

      Future<String> inspect(String ref) async {
        final before = snapshot(root);
        await tap('Controllo preliminare P1');
        expect(find.byKey(const Key('p1-local-result')), findsNothing);
        expect(find.textContaining(prior), findsNothing);
        if (ref.isNotEmpty) {
          await tester.enterText(find.byKey(const Key('p1-prior')), ref);
          await tester.pumpAndSettle();
        }
        final n = probes;
        await tap('Verifica locale');
        final output = find.byKey(const Key('p1-local-result'));
        for (int i = 0; i < 80 && output.evaluate().isEmpty; i++) {
          await real(
            tester,
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(probes, n + 1);
        expect(output.evaluate().length, 1);
        final text = tester.widget<SelectableText>(output).data!;
        await tap('Chiudi');
        expect(before == snapshot(root), true);
        expect(
          beta.p1.armed ||
              !beta.p9Allowed ||
              !beta.uploadAllowed ||
              beta.retained != 0,
          false,
        );
        return text;
      }

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: DiagnosticPage(
              deviceIdOverride: 1,
              deviceNameOverride: 'Test',
              betaOverride: beta,
            ),
          ),
        );
        await tap('Diagnostica privata gruppo Wi-Fi');
        final unknown = await inspect('');
        expect(
          unknown.startsWith('Non verificabile') &&
              unknown.contains(prior) &&
              unknown.contains('19/20'),
          true,
        );
        final wrong = await inspect('0' * 64);
        expect(
          wrong.startsWith('Non verificabile') &&
              wrong.contains('non confermato'),
          true,
        );
        final ready = await inspect(prior);
        expect(
          ready.startsWith('Pronto localmente') &&
              ready.contains('19/20') &&
              ready.contains(prior),
          true,
        );
        final before = snapshot(root);
        await real(tester, () async {
          final a = await command(j, 0, 'preflight');
          final b = await command(j, 2, 'preflight');
          expect(a.keys.toSet(), {
            'status',
            'used',
            'capacity',
            'first',
            'pair',
          });
          expect(
            a['pair'] == b['pair'] &&
                a['first'] != b['first'] &&
                ready.contains(a['pair'] as String) &&
                a['used'] == 19 &&
                b['used'] == 19,
            true,
          );
        });
        expect(before == snapshot(root), true);
        File('${root.path}/read-armed').writeAsStringSync('synthetic');
        expect((await inspect(prior)).startsWith('Errore'), true);
        expect(File('${root.path}/read-fired').existsSync(), true);
        // A separate disposable slot with synthetic junk. No removal or
        // repair is allowed when the archive key is missing or SQL is bad.
        slot = 3;
        final bad = Directory('${root.path}/3')..createSync();
        File('${bad.path}/shared-outing-v1.db')
            .writeAsStringSync('invalid-synthetic-archive');
        expect((await inspect(prior)).startsWith('Errore'), true);
        File('${bad.path}/test.aes').writeAsBytesSync(List<int>.filled(32, 0));
        expect((await inspect(prior)).startsWith('Errore'), true);
        slot = 1;
        expect((await inspect(prior)).contains('due membri autorizzati'), true);
        await real(tester, () async => create(j, 1));
        expect((await inspect(prior)).contains('non ripristinabile'), true);
        slot = 0;
        // One more *fixture* outing, outside the measured operation.
        await real(tester, () async => create(j, 0));
        final full = await inspect(prior);
        expect(full.startsWith('Pieno') && full.contains('20/20'), true);
        expect(messages.every((method) => method == 'preflight'), true);
        expect(sends + radio, 0);
        expect(j.calls.isEmpty && j.creates.isEmpty, true);
        note(
          'PREFLIGHT PASS panel=1 readOnly=1 pair=1 opposite=1 prior=match/missing/wrong 19/20=ready 20/20=full solo=hold inactive=hold readError=hold missingKey=hold badSql=hold unchanged=1 radio=0 gps=0 sends=0',
        );
      } finally {
        await tester.pumpWidget(const SizedBox());
        beta.dispose();
        await real(tester, () => close(j));
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
