import 'dart:math';

import 'package:convoy_mesh/ledger/lab_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'recovers positions after separation with independent clocks and keeps live separate',
    () {
      var senderMs = 100;
      var receiverMs = 20000;
      final sender = LabPositionHistory(
        origin: 'sender',
        random: Random(1),
        nowMs: () => senderMs,
      );
      final receiver = LabPositionHistory(
        origin: 'receiver',
        random: Random(2),
        nowMs: () => receiverMs,
      );
      final incoming = LabHistorySync(
        receiver,
        author: 'sender',
        nowMs: () => receiverMs,
      );
      final outgoing = LabHistorySync(
        sender,
        author: 'receiver',
        nowMs: () => senderMs,
      );
      for (var i = 0; i < 121; i++) {
        senderMs += 5000;
        expect(
          sender.add(
            latitude: i / 10000,
            longitude: 0,
            accuracyM: 4,
            ageMs: 200,
          ),
          isTrue,
        );
      }
      outgoing.attach();
      incoming.attach();
      final live = outgoing.nextFrame()!;
      expect(incoming.receive(live), isTrue);
      expect(incoming.livePoint?.key.pointId, 121);
      expect(incoming.liveAgeMs, 200);
      receiverMs += 1000;
      expect(incoming.receive(live), isFalse);
      expect(incoming.liveAgeMs, 1200);

      for (var i = 0; i < 300; i++) {
        final toReceiver = outgoing.nextFrame();
        if (toReceiver != null) incoming.receive(toReceiver);
        final toSender = incoming.nextFrame(offerLocal: false);
        if (toSender != null) outgoing.receive(toSender);
      }
      expect(incoming.stats.missing, 0);
      expect(incoming.stats.recovered, 121);
      expect(incoming.record(1)?.latE7, 0);
      expect(incoming.livePoint?.key.pointId, 121);
      expect(incoming.liveAgeMs, 1200);
      expect(
        sender.add(latitude: 91, longitude: 3, accuracyM: 4, ageMs: 0),
        isFalse,
      );
      expect(
        sender.add(latitude: 1, longitude: 3, accuracyM: 4, ageMs: 15001),
        isFalse,
      );
      expect(outgoing.nextFrame(offerLocal: false), isNull);
    },
  );
}
