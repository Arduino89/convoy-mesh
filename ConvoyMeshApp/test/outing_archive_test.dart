import 'dart:async';
import 'dart:convert';

import 'package:convoy_mesh/ledger/outing_archive.dart';
import 'package:convoy_mesh/ledger/outing_ledger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('convoy_mesh/outing_archive');
  final start = DateTime.utc(2026, 1, 1);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('a lost receipt retries the same committed operation', (
    tester,
  ) async {
    final firstReceipt = Completer<int>();
    final attempts = <(int, String)>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'begin') return 1;
      final args = call.arguments as Map;
      final sequence = args['sequence'] as int;
      attempts.add((sequence, utf8.decode(args['data'] as Uint8List)));
      return attempts.length == 1 ? firstReceipt.future : sequence;
    });
    final ledger = OutingLedger(start);
    final archive = OutingArchive.start(ledger, () {});
    expect(
      ledger.appendAccepted(
        measuredAt: start.add(const Duration(seconds: 5)),
        latitude: 0,
        longitude: 0,
        accuracyM: 4,
        segment: 1,
      ),
      isTrue,
    );
    archive.append(ledger.latest!);
    archive.clear();
    await tester.pump();
    expect(attempts.map((call) => call.$1), [1]);
    await tester.pump(const Duration(seconds: 8));
    expect(attempts.map((call) => call.$1), [1, 1, 2]);
    expect(attempts[0], attempts[1]);
    expect(archive.saving, isFalse);
    expect(archive.failed, isFalse);
    firstReceipt.complete(1);
    await tester.pump();
    expect(attempts, hasLength(3));
  });

  test(
    'saturation keeps the already queued commit prefix and retires the writer',
    () async {
      final beginning = Completer<int>();
      final committed = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'begin') return beginning.future;
        final data = (call.arguments as Map)['data'] as Uint8List;
        committed.add((jsonDecode(utf8.decode(data)) as List)[1] as int);
        return (call.arguments as Map)['sequence'];
      });
      final ledger = OutingLedger(start);
      final archive = OutingArchive.start(ledger, () {});
      for (var i = 1; i <= 40; i++) {
        expect(
          ledger.appendAccepted(
            measuredAt: start.add(Duration(seconds: i * 5)),
            latitude: 0,
            longitude: 0.00002,
            accuracyM: 4,
            segment: 1,
          ),
          isTrue,
        );
        archive.append(ledger.latest!);
      }
      expect(archive.failed, isTrue);
      beginning.complete(1);
      await Future<void>.delayed(Duration.zero);
      expect(archive.saving, isFalse);
      expect(committed, List.generate(31, (i) => i + 1));
      expect(ledger.count, 40);
    },
  );

  test('a failed transaction suppresses subsequent queued writes', () async {
    var writes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'begin') return 1;
      writes++;
      throw PlatformException(code: 'OUTING_ARCHIVE_UNAVAILABLE');
    });
    final ledger = OutingLedger(start);
    final archive = OutingArchive.start(ledger, () {});
    for (var i = 1; i <= 3; i++) {
      ledger.appendAccepted(
        measuredAt: start.add(Duration(seconds: i * 5)),
        latitude: 0,
        longitude: 0.00002,
        accuracyM: 4,
        segment: 1,
      );
      archive.append(ledger.latest!);
    }
    await Future<void>.delayed(Duration.zero);
    expect(archive.saving, isFalse);
    expect(archive.failed, isTrue);
    expect(writes, 1);
    expect(ledger.count, 3);
  });
}
