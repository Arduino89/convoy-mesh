import 'dart:convert';
import 'dart:math';

import 'package:convoy_mesh/ledger/lab_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'repeated separation resumes exact holes and preserves immutable history',
    () {
      var now = 0;
      final organizer = LabSyntheticHistory(
        origin: 'organizer',
        random: Random(1),
      );
      final guest = LabSyntheticHistory(origin: 'guest', random: Random(2));
      final pull = LabHistorySync(guest, author: 'organizer', nowMs: () => now);
      final serve = LabHistorySync(
        organizer,
        author: 'guest',
        nowMs: () => now,
      );

      void reconnect() {
        pull.attach();
        serve.attach();
        pull.receive(serve.nextFrame()!);
        serve.receive(pull.nextFrame()!);
      }

      reconnect();
      expect(pull.stats.phase, LabHistoryPhase.converged);
      pull.detach();
      serve.detach();
      expect(organizer.generate(120), 120);
      reconnect();
      expect(pull.stats.missing, 120);
      expect(pull.nextFrame()!.split(':').last, '1,2,3,4,5,6,7,8');

      final incarnation = organizer.stream.incarnationId;
      String observation(int id, int state) => 'LH32:R:$incarnation:$id:$state';
      pull.receive(observation(5, 1));
      pull.receive(observation(2, 2));
      pull.receive(observation(2, 2));
      pull.receive(observation(2, 3));
      pull.receive(observation(2, 0));
      expect(pull.record(2)!.state, 2);
      expect(pull.record(2)!.key.stream.originId, 'organizer');
      expect(pull.stats.duplicates, 1);
      expect(pull.stats.conflicts, 1);
      expect(pull.receive(observation(121, 0)), isFalse);

      now += 2000;
      expect(pull.nextFrame()!.split(':').last, '1,3,4,6,7,8,9,10');
      pull.detach();
      serve.detach();
      expect(pull.nextFrame(), isNull);
      expect(pull.receive(observation(1, 1)), isFalse);
      expect(organizer.generate(30), 30);
      reconnect();
      for (var tick = 0; tick < 250; tick++) {
        now += 50;
        if (pull.nextFrame() case final request?) serve.receive(request);
        if (serve.nextFrame() case final record?) pull.receive(record);
      }
      expect(pull.stats.recovered, 150);
      expect(pull.stats.missing, 0);
      expect(pull.stats.phase, LabHistoryPhase.converged);
      expect(pull.stats.elapsedMs, greaterThan(0));

      final emptyInventory = base64Encode(List.filled(64, 0));
      expect(pull.receive('LH32:I:$incarnation:$emptyInventory'), isTrue);
      expect(pull.stats.available, 0);
      expect(pull.stats.recovered, 150);
      expect(pull.record(2)!.state, 2);
      expect(organizer.count, 150);
      expect(
        pull.receive('LH32:I:${guest.stream.incarnationId}:$emptyInventory'),
        isFalse,
      );
    },
  );

  test('retention, frame size, and per-link reply queue are bounded', () {
    final history = LabSyntheticHistory(origin: 'local', random: Random(5));
    final sync = LabHistorySync(history, author: 'remote', nowMs: () => 0);
    expect(history.generate(1000), LabSyntheticHistory.capacity);
    expect(history.generate(1), 0);
    sync.attach();
    expect(sync.nextFrame()!.length, LabHistorySync.frameLimit);
    final incarnation = history.stream.incarnationId;
    sync.receive('LH32:Q:$incarnation:1,2,3,4,5,6,7,8,9');
    sync.receive('LH32:Q:$incarnation:1,1');
    sync.receive('LH32:Q:$incarnation:1,513');
    expect(sync.nextFrame(), isNull);
    for (var replay = 0; replay < 100; replay++) {
      sync.receive('LH32:Q:$incarnation:1,2,3,4,5,6,7,512');
    }
    for (var i = 0; i < LabHistorySync.batchSize; i++) {
      expect(sync.nextFrame(), startsWith('LH32:R:'));
    }
    expect(sync.nextFrame(), isNull);
  });
}
