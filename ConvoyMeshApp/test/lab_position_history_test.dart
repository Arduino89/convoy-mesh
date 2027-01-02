import 'dart:math';

import 'package:convoy_mesh/ledger/lab_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final longStop in [false, true]) {
    test(
      'stationary live fixes stay out of remote history (longStop=$longStop)',
      () {
        var now = 0;
        final source = LabPositionHistory(
          origin: 'origin',
          random: Random(1),
          nowMs: () => now,
        );
        final peer = LabPositionHistory(
          origin: 'peer',
          random: Random(2),
          nowMs: () => now,
        );
        final sender = LabHistorySync(source, author: 'peer', nowMs: () => now)
          ..attach();
        final receiver = LabHistorySync(
          peer,
          author: 'origin',
          nowMs: () => now,
        )..attach();

        void exchange() {
          for (var i = 0; i < 30; i++) {
            final data = sender.nextFrame();
            final request = receiver.nextFrame(offerLocal: false);
            if (data == null && request == null) return;
            if (data != null) receiver.receive(data);
            if (request != null) sender.receive(request);
          }
        }

        void publish(double metres, {bool archive = true}) {
          expect(
            source.add(
              latitude: 45,
              longitude: 10 + metres / 78627,
              accuracyM: 10,
              ageMs: 200,
              archive: archive,
            ),
            isTrue,
          );
          exchange();
          expect(receiver.livePoint?.lonE7, source.latest?.lonE7);
          expect(receiver.liveAgeMs, 200);
          now += 5000;
        }

        publish(0);
        publish(1.5);
        for (var i = 0; i < (longStop ? 300 : 3); i++) {
          publish(i.isEven ? 2 : 2.5, archive: false);
        }
        if (!longStop) {
          expect(receiver.stats.phase, LabHistoryPhase.converged);
          expect(receiver.positionTrackPoints, source.trackPoints);
        }
        expect(source.historyFull, isFalse);
        publish(4);
        publish(5.5);
        expect(source.trackPoints.map((p) => p.key.pointId), [1, 2, 4, 5]);
        sender.detach();
        receiver.detach();
        now += 5000;
        source.markDiscontinuity();
        expect(
          source.add(
            latitude: 45,
            longitude: 10 + 7 / 78627,
            accuracyM: 10,
            ageMs: 200,
          ),
          isTrue,
        );
        sender.attach();
        receiver.attach();
        exchange();
        expect(receiver.positionTrackPoints, source.trackPoints);
        expect(receiver.positionTrackPoints.map((p) => p.key.pointId), [
          1,
          2,
          4,
          5,
          7,
        ]);
        expect(receiver.stats.missing, 0);
        expect(receiver.liveAgeMs, 200);
      },
    );
  }

  test('slightly early fixes do not alias into a ten-second cadence', () {
    var ms = 0;
    final history = LabPositionHistory(
      origin: 'sender',
      random: Random(14),
      nowMs: () => ms,
    );
    for (final measured in [0, 4900, 9900, 14850, 20100, 24950, 29900]) {
      ms = measured;
      if (history.isSampleDue(0)) {
        expect(
          history.add(latitude: 45, longitude: 10, accuracyM: 4, ageMs: 0),
          isTrue,
        );
      }
    }
    expect(history.trackPoints.map((point) => point.timeOffsetMs), [
      0,
      4900,
      9900,
      14850,
      20100,
      24950,
      29900,
    ]);
  });

  test('LP35 recovers sparse IDs and preserves a deliberate break', () {
    var ms = 0;
    final outgoing = LabPositionHistory(
      origin: 'sender',
      random: Random(11),
      nowMs: () => ms,
    );
    final incoming = LabPositionHistory(
      origin: 'receiver',
      random: Random(12),
      nowMs: () => ms,
    );
    final sender = LabHistorySync(outgoing, author: 'receiver', nowMs: () => ms)
      ..attach();
    final receiver = LabHistorySync(incoming, author: 'sender', nowMs: () => ms)
      ..attach();
    void add() => expect(
      outgoing.add(latitude: 45, longitude: 10, accuracyM: 4, ageMs: 0),
      isTrue,
    );
    add();
    outgoing.markDiscontinuity();
    // The old consent's last fix is not offered as live while waiting for
    // the first fix in the new segment. History can still be recovered.
    expect(sender.nextFrame(), startsWith('LP35:I:'));
    ms = 5000;
    add();
    ms = 10000;
    add();
    expect(outgoing.trackPoints.map((point) => point.key.pointId), [1, 3, 4]);
    for (var i = 0; i < 10; i++) {
      if (sender.nextFrame() case final frame?) receiver.receive(frame);
      if (receiver.nextFrame(offerLocal: false) case final frame?) {
        sender.receive(frame);
      }
    }
    expect(receiver.stats.recovered, 3);
    expect(receiver.stats.missing, 0);
    expect(receiver.positionTrackPoints, outgoing.trackPoints);
    final id = outgoing.stream.incarnationId;
    final conflict = 'LP35:R:$id:3:5000:450000000:100000001:40';
    expect(receiver.receive(conflict), isTrue);
    expect(receiver.positionTrackPoints.map((point) => point.key.pointId), [
      1,
      4,
    ]);
  });

  test('a 1 Hz input stream fits the full 30-minute lease', () {
    var ms = 0;
    final history = LabPositionHistory(
      origin: 'sender',
      random: Random(13),
      nowMs: () => ms,
    );
    for (; ms <= 1800000; ms += 1000) {
      if (history.isSampleDue(0)) {
        expect(
          history.add(latitude: 45, longitude: 10, accuracyM: 4, ageMs: 0),
          isTrue,
        );
      }
    }
    expect(history.count, 361);
    expect(history.historyFull, isFalse);
    expect(history.latest?.timeOffsetMs, 1800000);
  });

  test(
    'early samples borrow time once and an outage cannot accumulate credit',
    () {
      var ms = 0;
      final history = LabPositionHistory(
        origin: 'sender',
        random: Random(15),
        nowMs: () => ms,
      );
      for (final (time, admitted) in [
        (0, true),
        (4249, false),
        (4250, true),
        (8499, false),
        (8749, false),
        (8750, true),
        (60000, true),
        (60001, false),
      ]) {
        ms = time;
        expect(history.isSampleDue(0), admitted, reason: 'time $time');
        if (admitted) {
          expect(
            history.add(latitude: 45, longitude: 10, accuracyM: 4, ageMs: 0),
            isTrue,
          );
        }
      }
      // Sample just below, on and above the steady period for a full lease.
      final dense = LabPositionHistory(
        origin: 'sender',
        random: Random(16),
        nowMs: () => ms,
      );
      var i = 0;
      for (ms = 0; ms <= 1800000; ms += [4250, 4499, 4500, 4501][i++ % 4]) {
        if (dense.isSampleDue(0)) {
          expect(
            dense.add(latitude: 45, longitude: 10, accuracyM: 4, ageMs: 0),
            isTrue,
          );
        }
      }
      expect(dense.count, lessThanOrEqualTo(401));
      expect(dense.historyFull, isFalse);
      expect(dense.latest!.timeOffsetMs, greaterThan(1790000));
    },
  );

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
      expect(
        incoming.livePoint?.key.pointId,
        LabSyntheticHistory.capacity + 121,
      );
      expect(incoming.liveAgeMs, 200);
      expect(
        incoming.positionTrackPoints,
        isEmpty,
        reason: 'The marker arrives independently of authorized history',
      );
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
      expect(
        incoming.positionTrackPoints.map((point) => point.key.pointId),
        List.generate(121, (index) => index + 1),
      );
      expect(incoming.record(1)?.latE7, 0);
      expect(
        incoming.livePoint?.key.pointId,
        LabSyntheticHistory.capacity + 121,
      );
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
  test(
    'bounded archive continues live and shares wire bounds with its receiver',
    () {
      var now = 0;
      final local = LabPositionHistory(
        origin: 'sender',
        random: Random(1),
        nowMs: () => now,
      );
      final remote = LabPositionHistory(
        origin: 'receiver',
        random: Random(2),
        nowMs: () => 0,
      );
      final sender = LabHistorySync(local, author: 'receiver', nowMs: () => now)
        ..attach();
      final receiver = LabHistorySync(remote, author: 'sender', nowMs: () => 0)
        ..attach();
      bool add() =>
          local.add(latitude: 0, longitude: 0, accuracyM: 1, ageMs: 0);
      for (var id = LabSyntheticHistory.capacity + 1; id <= 2048; id++) {
        now++;
        expect(add(), isTrue);
      }
      expect(local.count, LabSyntheticHistory.capacity);
      expect(receiver.receive(sender.nextFrame()!), isTrue);
      expect(receiver.livePoint?.key.pointId, 2048);
      expect(local.trackPoints, hasLength(LabSyntheticHistory.capacity));
      expect(
        receiver.positionTrackPoints,
        isEmpty,
        reason:
            'Beyond-capacity live fixes cannot extend the recoverable trail.',
      );
      now++;
      expect(
        add(),
        isFalse,
        reason: 'Do not emit IDs rejected by the receiver',
      );

      final timed = LabPositionHistory(
        origin: 'timed',
        random: Random(3),
        nowMs: () => now,
      );
      now = 1800000;
      expect(
        timed.add(latitude: 90, longitude: -180, accuracyM: 1000, ageMs: 0),
        isTrue,
      );
      now++;
      expect(
        timed.add(latitude: 90, longitude: -180, accuracyM: 1000, ageMs: 0),
        isFalse,
      );
    },
  );
}
