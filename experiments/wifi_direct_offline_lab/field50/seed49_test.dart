import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';

import 'bank.dart';

// Run ONLY with b292a7e Dart, Kotlin, authority, controller and state codec.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('persist a real +49 contact with archive, no history grant', () async {
    final j = JVM();
    await j.start();
    final a = Phone(j, 0), b = Phone(j, 1), c = Phone(j, 2);
    final phones = [a, b, c];
    try {
      await a.o.start(SharedOutingStart.create, 11);
      await c.o.start(SharedOutingStart.create, 11);
      a.move();
      c.move();
      await a.o.invite();
      await until(() => a.o.room != null, 'owner code');
      await b.o.start(SharedOutingStart.join, 11, room: a.o.room);
      await until(() => a.o.sas != null && a.o.sas == b.o.sas, 'SAS');
      await a.o.approve();
      await b.o.approve();
      await until(() => a.o.connected && b.o.connected, 'pair');
      for (final p in phones) {
        p.move();
      }
      await until(
        () =>
            a.o.directs.isNotEmpty &&
            b.o.directs.isNotEmpty &&
            phones.every((p) => p.o.stored > 0),
        'persisted pair',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Simulate process replacement before Stop. Snapshot includes the
      // independent, older active outing on C, not just an empty filesystem.
      final root = Platform.environment['BANK_STATE']!;
      final dest = Platform.environment['BANK_COPY']!;
      Future<void> save(String path) async {
        final copy = await Process.run('cp', ['-R', root, path]);
        expect(copy.exitCode, 0);
      }

      await save(dest);
      note('snapshot=3 activePair=1 archive=3');
      if (Platform.environment['FIELD_SQL'] != '1') return;
      // Preserve the actual commit order. Never insert an archive row by hand.
      final oldKey = b.state['own'];
      final scope = a.state['scope'];
      await b.o.stop();
      await until(() => !a.o.connected && a.o.canInvite, 'left');
      expect(!b.o.canResume && b.o.radioReleased, true);
      await save('$dest-left');
      await b.o.start(SharedOutingStart.create, 11);
      b.move();
      await until(() => b.o.stored > 0, 'intervening history');
      await save('$dest-interrupted');
      await b.o.stop();
      expect(!b.o.canResume && b.state['scope'] != scope, true);
      await save('$dest-other');
      note('stopped=1 separateStopped=1');
      // B returns to the first group with a new key and bilateral SAS.
      await a.o.invite();
      await until(() => a.o.room != null, 'reopen');
      await b.o.start(SharedOutingStart.join, 11, room: a.o.room);
      await until(() => a.o.sas != null && a.o.sas == b.o.sas, 'new SAS');
      await a.o.approve();
      expect(b.o.connected, false);
      await b.o.approve();
      await until(() => a.o.connected && b.o.connected, 'new admission');
      expect(b.state['scope'] == scope && b.state['own'] != oldKey, true);
      a.move();
      b.move();
      await until(
        () =>
            a.o.directs.isNotEmpty && b.o.directs.isNotEmpty && b.o.stored > 0,
        'returned live',
      );
      await save('$dest-again');
      note('readmitted=1 freshKey=1 sameGroup=1 twoLive=1');
      for (final p in phones) {
        await p.o.stop();
        expect(p.o.canResume, false);
      }
      await save('$dest-done');
      // Exercise the existing product limit, including application commits
      // with no captured points. Never increase the journal budget.
      for (var i = 0; i < 18; i++) {
        for (final p in [a, b]) {
          await p.o.start(SharedOutingStart.create, 0);
          await p.o.stop();
          expect(p.o.canResume, false);
        }
      }
      await save('$dest-full');
      note('boundary prepared by 18 additional starts and stops per role');
    } finally {
      for (final p in phones) {
        await p.o.stop();
        p.o.dispose();
      }
      await j.p.stdin.close();
      await j.p.exitCode;
    }
  });
}
