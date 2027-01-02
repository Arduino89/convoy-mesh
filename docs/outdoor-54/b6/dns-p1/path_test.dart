import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';

import 'bank.dart';
import 'field_test.dart' show join, real, Start;

void main() {
  testWidgets('P1 two controllers, Android adapter, SAS, Stop, private read', (
    tester,
  ) async {
    await real(tester, () async {
      final j = JVM();
      await j.start();
      final binding =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const name = 'convoy_mesh/wifi_direct_lab';
      // Each simulated app has its own messenger on a phone. Route only the
      // private controls here. Radio calls already have a per-phone channel.
      void select(int slot) => binding.setMockMessageHandler(
        name,
        (b) => j.inspect(slot, 'radio', b!),
      );
      var sends = 0;
      final beta = <BetaDiagnostics>[], phones = <Phone>[];
      final manual = DiagnosticRecorder.forTest();
      try {
        for (final slot in [0, 2]) {
          final b = BetaDiagnostics(
            p9Only: true,
            validatedInternet: () async => false,
            send: (_, _) async {
              sends++;
              throw StateError('offline');
            },
          );
          beta.add(b);
          final dir = Directory(
            '${Platform.environment['BANK_STATE']}/diag$slot',
          )..createSync(recursive: true);
          await b.initialize(directory: dir);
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
          select(slot);
          expect(await b.p1.arm(), true);
          phones.add(Phone(j, slot, diag: P9Diagnostics(b, manual)));
        }
        final client = phones.first, host = phones.last;
        await host.start(SharedOutingStart.create);
        await join(host, client);
        await client.o.stop();
        await host.o.stop();
        for (final phone in phones) {
          select(phone.i);
          final b = beta[phones.indexOf(phone)];
          final rows = (await b.p1.read())!;
          expect(rows['partial'], 0);
          expect(rows['T1.dart.linkUp'], 1);
          expect(rows['T1.dart.linkDown'], 1);
          expect(rows['T1.cleanupCheck.absent'], 1);
          if (phone == client) {
            expect(rows['T1.L1.query.accepted'], 1);
            expect(rows['T1.L1.txt.ok']! > 0, true);
            expect(rows['T1.dart.txt.kept'], rows['T1.L1.txt.ok']);
            expect(rows.containsKey('T1.dart.txt.gap'), false);
          } else {
            expect(rows['T1.advertisement.accepted']! > 0, true);
          }
          expect(phone.o.radioReleased, true);
          expect((await b.exportJsonl()).contains('T1.'), false);
          await b.p1.clear();
        }
        expect(sends, 0);
        note(
          'P1 SAS=1 linkUpBoth=1 stopBoth=1 readBoth=1 txtKept=1 extraExports=0 sends=0',
        );
      } finally {
        for (final p in phones) {
          await p.o.stop();
          p.o.dispose();
        }
        for (final b in beta) {
          await b.flush();
          b.dispose();
        }
        binding.setMockMessageHandler(name, null);
        manual.dispose();
        await j.p.stdin.close();
        expect(await j.p.exitCode, 0);
      }
    });
  });
}
