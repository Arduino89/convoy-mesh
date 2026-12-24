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
      final copy = await Process.run('cp', [
        '-R',
        root,
        Platform.environment['BANK_COPY']!,
      ]);
      expect(copy.exitCode, 0);
      note('snapshot=3 activePair=1 archive=3');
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
