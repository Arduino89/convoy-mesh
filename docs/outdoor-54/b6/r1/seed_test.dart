import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';

import 'bank.dart';
import 'field_test.dart' show join, real, query, Start;

void main() {
  testWidgets('R1 synthetic snapshot before Stop', (tester) async {
    await real(tester, () async {
      final j = JVM();
      await j.start();
      final guest = Phone(j, 0), host = Phone(j, 2);
      try {
        for (var n = 0; n < 19; n++) {
          await guest.o.start(SharedOutingStart.create, 0);
          await guest.o.stop();
        }
        await host.start(SharedOutingStart.create);
        await join(host, guest);
        host.move();
        guest.move();
        await until(
          () => host.o.stored > 0 && guest.o.stored > 0,
          'durable pair',
        );
        await Future<void>.delayed(const Duration(milliseconds: 350));
        expect(await query(guest, 'SELECT count(*) FROM outings'), ['20']);
        expect(
          (await query(guest, 'SELECT hex(entry) FROM points')).isNotEmpty,
          true,
        );
        expect(guest.o.connected && host.o.connected, true);
        // Same active-snapshot method as field50/seed49_test.dart.
        final result = await Process.run('cp', [
          '-R',
          Platform.environment['BANK_STATE']!,
          Platform.environment['BANK_COPY']!,
        ]);
        expect(result.exitCode, 0);
        note('seed rows=20 activePair=true stored=true');
      } finally {
        await guest.o.stop();
        await host.o.stop();
        await j.p.stdin.close();
        expect(await j.p.exitCode, 0);
      }
    });
  });
}
