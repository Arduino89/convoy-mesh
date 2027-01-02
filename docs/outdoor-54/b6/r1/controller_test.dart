import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/ledger/shared_outing_panel.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';

import 'bank.dart';
import 'field_test.dart' show join, real, query;

final root = Platform.environment['BANK_STATE']!;
final pending = Platform.environment['ACTION'] == 'withdraw';
final fault = Platform.environment['FAULT']!;
const entries = 'SELECT hex(entry) FROM outings ORDER BY rowid';
const points =
    'SELECT hex(entry) FROM points ORDER BY scope,author,point,digest';

int identities() =>
    Directory('$root/0')
        .listSync()
        .where((e) => e.path.endsWith('.pk8'))
        .length;

// A separate preparation process creates a durable pending withdrawal.
// No SQL edits, no injection into the controller under test.
Future<void> prepareWithdrawal() async {
  final j = JVM();
  await j.start();
  final guest = Phone(j, 0);
  try {
    await guest.o.restore();
    expect(guest.o.canResume, true);
    await guest.o.start(SharedOutingStart.resume, 0);
    await guest.o.withdraw();
    expect(guest.o.canDeliverWithdrawal && !guest.o.active, true);
  } finally {
    await guest.o.stop();
    await j.p.stdin.close();
    expect(await j.p.exitCode, 0);
  }
}

void main() {
  testWidgets('R1 single controller ${pending ? "withdraw" : "resume"} $fault', (
    tester,
  ) async {
    final j = JVM();
    var sends = 0;
    final beta = BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => false,
      send: (_, _) async {
        sends++;
        throw StateError('offline');
      },
    );
    final manual = DiagnosticRecorder.forTest();
    final d = P9Diagnostics(beta, manual);
    late Phone guest, peer;
    late SharedOutingController controller;
    late List<String> oldRows, oldPoints;
    late String previousScope, previousOwn;
    late int oldKeys;
    final methods = <String>[];
    var radio = 0, tagged = false, leaked = false;
    SharedOutingChoice? choice;
    const resumeLabel = 'Riprendi l’uscita condivisa';
    const withdrawLabel = 'Consegna il ritiro del consenso';
    final label = pending ? withdrawLabel : resumeLabel;
    Future<bool> menu({required bool tap}) async {
      choice = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  choice = await chooseOuting(
                    context,
                    canResume: controller.canResume,
                    canDeliverWithdrawal: controller.canDeliverWithdrawal,
                  );
                },
                child: const Text('Opzioni'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Opzioni'));
      await tester.pumpAndSettle();
      expect(find.text(pending ? resumeLabel : withdrawLabel), findsNothing);
      final item = find.text(label);
      final visible = item.evaluate().length == 1;
      if (tap && visible) {
        await tester.ensureVisible(item);
        await tester.tap(item);
      } else {
        Navigator.of(tester.element(find.text('Opzioni'))).pop();
      }
      await tester.pumpAndSettle();
      return visible;
    }

    await real(tester, () async {
      if (pending) await prepareWithdrawal();
      await j.start();
      guest = Phone(j, 0, diag: d);
      peer = Phone(j, 2);
      controller = guest.o;
      await beta.initialize(directory: Directory('$root/diag')..createSync());
      expect(
        beta.enable(
          'bench',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'Test West',
        ),
        true,
      );
      j.phase = (n, m) {
        if (n == 0) methods.add(m);
      };
      j.radioCall = (n, c) {
        if (n == 0) radio++;
      };
      await controller.restore();
      expect(controller.canResume, !pending);
      expect(controller.canDeliverWithdrawal, pending);
      previousScope = guest.state['scope'] as String;
      previousOwn = guest.state['own'] as String;
      oldRows = await query(guest, entries);
      oldPoints = await query(guest, points);
      oldKeys = identities();
      expect(oldRows.length, 20);
      expect(oldPoints.isNotEmpty, true);
      expect(oldKeys, 20);
    });
    try {
      expect(await menu(tap: false), true);
      await real(tester, () async {
        final consent = File('$root/diag/beta-v2/consent.json');
        final previousConsent = consent.readAsStringSync();
        if (fault == 'read') File('$root/read-armed').createSync();
        controller.beginDiagnostics();
        d.mark('intent', 'create');
        try {
          await controller.start(SharedOutingStart.create, 0);
          fail('unexpected start');
        } on PlatformException catch (e) {
          expect(e.code, 'SHARED_OUTING_START_FAILED');
          expect(e.message == null, true);
          expect(e.details == (fault == 'full' ? 'JOURNAL_FULL' : null), true);
        }
        // main.dart also reports the failure and calls Stop again.
        controller.failedStartup();
        await controller.stop();
        expect(File('$root/read-fired').existsSync(), fault == 'read');
        expect(controller.radioReleased && !controller.active, true);
        expect(methods.where((m) => m == 'latest').length, 1);
        expect(methods.where((m) => m == 'finish').length, 1);
        expect(methods.where((m) => m == 'start').length, 1);
        expect(
          methods.any(
            (m) => [
              'open',
              'receive',
              'approve',
              'withdraw',
              'pulse',
              'capture',
            ].contains(m),
          ),
          false,
        );
        expect(radio, 0);
        expect(identities(), oldKeys);
        expect((await query(guest, entries)).join() == oldRows.join(), true);
        expect((await query(guest, points)).join() == oldPoints.join(), true);
        await beta.flush();
        final events = LineSplitter.split(await beta.exportJsonl())
            .map(jsonDecode)
            .where((row) => row['event'] != null)
            .toList();
        final props =
            events.singleWhere(
                  (r) => r['event'] == 'cm_diag_p9_window',
                )['properties']
                as Map;
        expect(props['startError'], 1);
        expect(props['stop'], 1);
        expect(
          events.where((e) => e['event'] == 'cm_diag_session_summary').length,
          1,
        );
        tagged = events.any(
          (e) => (e['properties'] as Map).containsKey('group_corr_id'),
        );
        leaked = [
          'stored',
          'verified',
          'projected',
          'vertices',
        ].any((k) => (props[k] as int? ?? 0) > 0);
        if (!tagged && controller.privateMap) {
          expect(
            [
              'stored',
              'verified',
              'projected',
              'vertices',
            ].any(props.containsKey),
            false,
          );
        }
        expect(consent.readAsStringSync() == previousConsent, true);
        expect(
          beta.p9Allowed && !beta.requestMayHaveBeenSent && sends == 0,
          true,
        );
      });
      final visible = await menu(tap: true);
      note(
        'R1 pending=$pending fault=$fault visible=$visible tagged=$tagged oldGauges=$leaked rowsSame=1 pointsSame=1 consentSame=1 addedKeys=0 radio=0 sends=$sends',
      );
      expect(
        visible && !tagged && !leaked,
        true,
        reason: 'R1 visibility and attribution',
      );
      expect(choice?.mode, SharedOutingStart.resume);
      expect(choice?.displayName, null);
      expect(identical(controller, guest.o), true);
      expect(controller.canResume, !pending);
      expect(controller.canDeliverWithdrawal, pending);
      await real(tester, () async {
        var receipt = false, acknowledged = false;
        bool? owner;
        j.observed = (slot, method, payload) {
          if (slot == 2 && method == 'start') {
            owner = payload['pairOwner'] as bool?;
          }
          if (slot == 2 &&
              method == 'receive' &&
              payload['withdrawalReceipt'] == true) {
            receipt = true;
          }
          if (slot == 0 &&
              method == 'receive' &&
              payload['withdrawalPending'] == false) {
            acknowledged = true;
          }
        };
        await peer.o.start(SharedOutingStart.resume, 0);
        expect(peer.state['scope'] == previousScope, true);
        expect(owner != null, true);
        // Only the withdrawing member has no pair election. Give it a
        // complementary fallback role, never inject a handshake or a receipt.
        if (pending) guest.retry.fallback = !owner!;
        await controller.start(
          choice!.mode!,
          choice!.flags,
          displayName: choice!.displayName,
        );
        expect(
          guest.state['own'] == previousOwn &&
              guest.state['scope'] == previousScope,
          true,
        );
        expect(controller.deliveringWithdrawal, pending);
        if (pending) {
          await until(
            () =>
                receipt &&
                acknowledged &&
                !controller.active &&
                controller.radioReleased,
            'receipt',
          );
          expect(
            controller.canDeliverWithdrawal || controller.canResume,
            false,
          );
          expect(peer.state['members'], 1);
          await reopenCheck(guest);
          note('R1 withdrawalReceipt=1 acknowledged=1 pendingAfterReopen=0');
        } else {
          await until(
            () => controller.connected && peer.o.connected,
            'resume pair',
          );
          expect(controller.stored > 0, true);
          note('R1 resumed=1 sameMember=1 pair=1 stored=1');
        }
        expect(identities(), oldKeys);
        expect(methods.where((m) => m == 'latest').length, 1);
        expect(methods.where((m) => m == 'start').length, 2);
        expect(methods.contains('approve') || methods.contains('sas'), false);
        await controller.stop();
        expect(
          controller.radioReleased &&
              !controller.active &&
              !controller.canResume,
          true,
        );
        if (!pending && fault == 'full') {
          await until(
            () => !peer.o.connected && peer.o.canInvite,
            'ready to readmit',
          );
          await join(peer, guest);
          expect(
            guest.state['scope'] == previousScope &&
                guest.state['own'] != previousOwn,
            true,
          );
          expect(identities(), oldKeys + 1);
          final next = await query(guest, entries);
          expect(next.length, 20);
          expect(next.take(19).join() == oldRows.take(19).join(), true);
          expect(methods.where((m) => m == 'approve').length, 1);
          note('R1 explicitJoin=1 sameScope=1 other19Same=1 rows=20 SAS=1');
          await controller.stop();
        }
        expect(!controller.active && controller.radioReleased, true);
        // Positive control. Genuine resumed sessions keep their own association.
        await beta.flush();
        final windows = LineSplitter.split(await beta.exportJsonl())
            .map(jsonDecode)
            .where((e) => e['event'] == 'cm_diag_p9_window')
            .map((e) => e['properties'] as Map)
            .toList();
        expect(windows.length >= 2, true);
        expect(windows.first.containsKey('group_corr_id'), false);
        expect(
          windows[1]['group_corr_id'] ==
              BetaDiagnostics.groupId('p9:$previousScope'),
          true,
        );
        expect(!beta.requestMayHaveBeenSent && sends == 0, true);
      });
    } finally {
      await real(tester, () async {
        await controller.stop();
        await peer.o.stop();
        await j.p.stdin.close();
        expect(await j.p.exitCode, 0);
        await beta.flush();
        beta.dispose();
        manual.dispose();
      });
    }
  });
}

// Independent read only after the receipt, never between refusal and action.
Future<void> reopenCheck(Phone guest) async {
  final j = JVM();
  await j.start();
  try {
    final data = await j.send(
      guest.i,
      'p9',
      codec.encodeMethodCall(const MethodCall('latest')),
    );
    final read = codec.decodeEnvelope(data) as Map;
    expect(
      read['scope'] == guest.state['scope'] &&
          read['own'] == guest.state['own'],
      true,
    );
    expect(read['withdrawalPending'] == false && read['member'] == false, true);
  } finally {
    await j.p.stdin.close();
    expect(await j.p.exitCode, 0);
  }
}
