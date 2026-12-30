import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';
import 'package:convoy_mesh/services/detailed_diagnostic_upload.dart';

import 'bank.dart';
import 'field_test.dart' show join, real, Start;

// Only synthetic data in a NEW field50 BANK_STATE. The two test installations
// keep their original EU queues independently of the radio/outing fixture.
void main() {
  testWidgets('P1 EU: one tag per actual link, distinct on same-group resume', (
    tester,
  ) async {
    await real(tester, () async {
      final root = Platform.environment['BANK_STATE']!;
      const slots = [0, 2];
      expect(
        root.isNotEmpty &&
            (!Directory(root).existsSync() ||
                Directory(root).listSync().isEmpty),
        true,
      );
      final binding =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const name = 'convoy_mesh/wifi_direct_lab';
      final beta = <int, BetaDiagnostics>{};
      final manual = DiagnosticRecorder.forTest();
      final sent = {for (final s in slots) s: <String>[]};
      var online = false, invalidSend = false;
      final identities = <int, Object?>{};
      Object? scope;

      Future<void> trial(bool resume) async {
        final j = JVM();
        await j.start();
        // The real apps have separate messengers. Select the app during arm,
        // Stop and its delayed native read, without redirecting the radio.
        void select(int s) => binding.setMockMessageHandler(
          name,
          (b) => j.inspect(s, 'radio', b!),
        );
        final phones = {
          for (final s in slots)
            s: Phone(j, s, diag: P9Diagnostics(beta[s]!, manual)),
        };
        final client = phones[0]!, host = phones[2]!;
        try {
          for (final s in slots) {
            select(s);
            expect(await beta[s]!.p1.arm(eu: true), true);
          }
          if (!resume) {
            await host.start(SharedOutingStart.create);
            await join(host, client); // both real approval calls, checked SAS
            client.move();
            host.move();
            await until(
              () => host.o.stored > 0 && client.o.stored > 0,
              'active pair',
            );
            await Future<void>.delayed(const Duration(milliseconds: 350));
            scope = host.state['scope'];
            for (final s in slots) {
              identities[s] = phones[s]!.state['own'];
              // R1 active snapshot, synthetic archive only. No queue copies.
              final r = await Process.run('cp', [
                '-R',
                '$root/$s',
                '$root/active-$s',
              ]);
              expect(r.exitCode, 0);
            }
          } else {
            for (final p in [host, client]) {
              await p.o.restore();
              expect(p.o.canResume, true);
            }
            await host.o.start(SharedOutingStart.resume, 0);
            await client.o.start(SharedOutingStart.resume, 0);
            await until(
              () => host.o.connected && client.o.connected,
              'same pair resumed',
            );
          }
          for (final s in slots) {
            final p = phones[s]!;
            expect(
              p.o.connected &&
                  scope != null &&
                  p.state['scope'] == scope &&
                  identities[s] != null &&
                  p.state['own'] == identities[s],
              true,
            );
          }
          for (final s in slots) {
            select(s);
            await phones[s]!.o.stop();
            await beta[s]!.p1.settled.timeout(const Duration(seconds: 8));
            await beta[s]!.flush();
            expect(phones[s]!.o.radioReleased && beta[s]!.pending > 0, true);
            await beta[s]!.p1.clear();
          }
        } finally {
          for (final p in phones.values) {
            await p.o.stop();
            p.o.dispose();
          }
          binding.setMockMessageHandler(name, null);
          await j.p.stdin.close();
          expect(await j.p.exitCode, 0);
        }
      }

      try {
        for (final s in slots) {
          final b = BetaDiagnostics(
            p9Only: true,
            validatedInternet: () async => online,
            send: (batch, allowed) async {
              if (!online || !allowed()) invalidSend = true;
              sent[s]!.add(jsonEncode(batch));
              return sent[s]!.length == 1
                  ? BetaBatchResult.retry
                  : BetaBatchResult.accepted;
            },
          );
          beta[s] = b;
          await b.initialize(
            directory: Directory('$root/diag$s')..createSync(recursive: true),
          );
          expect(
            b.enable(
              'bench',
              upload: true,
              p9Counters: true,
              p9Eu: true,
              radioAlias: 'Test West',
            ),
            true,
          );
        }
        await trial(false);
        for (final s in slots) {
          await Directory('$root/$s').rename('$root/finished-$s');
          await Directory('$root/active-$s').rename('$root/$s');
        }
        await trial(true);
        expect(sent.values.every((b) => b.isEmpty), true);
        // Keep only synthetic values in memory. Never print tags, identifiers,
        // envelopes or private adapter outputs, including on assertion failure.
        final tags = <int, List<String>>{};
        final frozen = <int, String>{};
        for (final s in slots) {
          final rows = LineSplitter.split(await beta[s]!.exportJsonl())
              .skip(1)
              .map(jsonDecode)
              .toList();
          frozen[s] = jsonEncode(rows);
          final trials = <String, String>{};
          for (final row in rows) {
            final p = row['properties'] as Map;
            if (p.containsKey('p1_schema') ||
                row['event'] == 'cm_diag_p1_turn') {
              expect(
                p['p1_schema'] == 1 &&
                    ![
                      'tester_alias',
                      'radio_trace_v2',
                      'group_corr_id',
                    ].any(p.containsKey),
                true,
              );
            }
            if (row['event'] != 'cm_diag_p1_turn') continue;
            final tag = p['p1_trial_id'];
            expect(
              tag is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(tag),
              true,
            );
            final id = p['session_id'] as String;
            expect(trials.putIfAbsent(id, () => tag as String) == tag, true);
          }
          tags[s] = trials.values.toList();
          expect(trials.length == 2 && trials.values.toSet().length == 2, true);
        }
        expect(tags[0]![0] == tags[2]![0] && tags[0]![1] == tags[2]![1], true);
        expect(tags[0]![0] != tags[2]![1], true);
        online = true;
        for (final s in slots) {
          final b = beta[s]!;
          for (var n = 0; n < 10 && b.pending > 0; n++) {
            await b.sync(retryPaused: true);
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          expect(
            b.pending == 0 && !b.storageError && sent[s]!.length == 2,
            true,
          );
          expect(sent[s]!.every((batch) => batch == frozen[s]), true);
        }
        expect(invalidSend, false);
        note(
          'EU_PAIR SAS=1 coldResume=1 sameGroup=1 sameMembers=1 trialPairs=2 crossedMatch=0 offlineSends=0 immutableRetry=1 fakeAckBoth=1',
        );
      } finally {
        for (final b in beta.values) {
          await b.flush();
          b.dispose();
        }
        manual.dispose();
      }
    });
  });
}
