import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/design/shared_group.dart';

import 'bank.dart';

import 'package:convoy_mesh/pages/map_page.dart';

import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/design/outdoor_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show MarkerLayer;

extension Start on Phone {
  Future<void> start(SharedOutingStart mode, [String? room]) => o.start(
    mode,
    scenario == 'consent' && i != 2 ? 0 : flags,
    room: room,
    displayName: aliases[i],
  );
}

Future<void> join(Phone owner, Phone guest, {bool refuse = false}) async {
  final timer = Stopwatch()..start();
  final host = owner.o, client = guest.o;
  if (host.room == null) await host.invite();
  await until(() => host.room != null, 'owner code');
  await guest.start(SharedOutingStart.join, host.room);
  await until(() => host.sas != null && client.sas != null, 'SAS');
  expect(host.sas == client.sas, true);
  await Future.delayed(const Duration(milliseconds: 340));
  if (refuse) {
    await client.stop();
    await until(() => host.sas == null && !host.inviting, 'rejection');
    expect(client.canResume, false);
    return;
  }
  final before = host.present;
  await (guest.i.isEven ? host : client).approve();
  expect(
    !client.connected &&
        client.directs.isEmpty &&
        client.participantNames.isEmpty &&
        host.present == before,
    true,
  );
  await (guest.i.isEven ? client : host).approve();
  await until(() => host.present > before && client.connected, 'admission');
  note('join=${guest.label} ms=${timer.elapsedMilliseconds}');
}

String expectedLabel(Phone from, Phone to) {
  final alias = aliases[from.i];
  if (from.previousIdentity == null) return alias;
  // Stop ends this installation's participation. A fresh admission is
  // a different key with the same name. Require exact disambiguation.
  final author = from.state['own'] as String;
  expect(to.o.participantNames[from.previousIdentity], alias);
  final others = {...to.o.participantNames.keys, ...to.o.trails.keys}
    ..remove(author);
  var n = 4;
  while (others.any((id) => id.startsWith(author.substring(0, n)))) {
    n += 4;
  }
  return '$alias (${author.substring(0, n).toUpperCase()})';
}

String? defect(Phone from, Phone to) {
  final id = from.state['own'];
  if (id == null ||
      !from.o.owns(id) ||
      !(to.state['peers'] as List).contains(id)) {
    return 'peer';
  }
  if (!(to.state['directs'] as List).any(
    (x) =>
        x['author'] == id &&
        x['latitude'] == from.lat &&
        x['longitude'] == from.lon,
  )) {
    return 'sample';
  }
  final fix = to.o.directs[id];
  if (fix == null ||
      fix['author'] != id ||
      fix['latitude'] != from.lat ||
      fix['longitude'] != from.lon) {
    return 'projection';
  }
  if ((fix['ageMs'] as int) ~/ 1000 > 15) return 'stale';
  if (to.o.participantNames[id] != aliases[from.i] ||
      to.o.participantLabel(id) != expectedLabel(from, to)) {
    return 'label';
  }
  return null;
}

Future<void> matrix(
  List<Phone> phones,
  String phase, {
  bool advance = true,
}) async {
  final rx = {for (final p in phones) p: p.o.framesIn};
  if (advance) {
    for (final p in phones) {
      p.move();
    }
  }
  Map<String, String> failures() {
    final errors = <String, String>{};
    for (final to in phones) {
      if (!to.o.connected ||
          to.o.present != phones.length - 1 ||
          to.o.directs.length != phones.length - 1) {
        errors[to.label] = 'count';
      }
      for (final from in phones.where((p) => p != to)) {
        final d = defect(from, to);
        if (d != null) errors[from.label + to.label] = d;
      }
    }
    return errors;
  }

  try {
    // At 18 s the sample should still exist, visibly stale. Waiting for
    // disappearance at 30 s would not distinguish the two boundaries.
    final ms = await until(
      () => failures().isEmpty,
      phase,
      limit: advance ? 12000 : 0,
    );
    note('$phase directed=${phones.length * (phones.length - 1)} ms=$ms');
  } on StateError {
    final errors = failures();
    note(
      'BLOCK $phase $errors rxDelta=${phones.map((p) => p.o.framesIn - rx[p]!).join("/")}',
    );
    rethrow;
  }
}

Future<void> markers(WidgetTester tester, List<Phone> phones) async {
  final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
  for (final to in phones) {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConvoyTheme(tokens),
        home: MapPage(sharedOuting: to.o),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    final markers = tester
        .widgetList<MarkerLayer>(find.byType(MarkerLayer))
        .expand((layer) => layer.markers);
    for (final from in phones.where((p) => p != to)) {
      expect(defect(from, to), isNull);
      final label = RegExp.escape(expectedLabel(from, to));
      final regex = RegExp('^$label · fix diretto fresco · [0-9]+ s');
      final found = find.bySemanticsLabel(regex);
      expect(found, findsOneWidget);
      expect(
        tester.getRect(found).overlaps(tester.getRect(find.byType(MapPage))),
        true,
      );
      final pin = markers.singleWhere(
        (m) =>
            m.child is Semantics &&
            regex.hasMatch((m.child as Semantics).properties.label ?? ''),
      );
      expect(
        (pin.point.latitude * 1e7).round() == from.lat &&
            (pin.point.longitude * 1e7).round() == from.lon,
        true,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }
  note('visible=${phones.length * (phones.length - 1)}');
}

class PairGuard {
  final Phone a, b;
  bool kept = true;
  late final (int, int, int, int) start;
  (int, int, int, int) get attempts =>
      (a.o.attempts, b.o.attempts, a.o.scans, b.o.scans);
  PairGuard(this.a, this.b) {
    start = attempts;
    a.o.addListener(check);
    b.o.addListener(check);
    check();
  }
  void check() {
    kept &= a.o.connected && b.o.connected && attempts == start;
  }

  void finish(String reason) {
    a.o.removeListener(check);
    b.o.removeListener(check);
    check();
    if (!kept) {
      note('BLOCK $reason pairReleased');
      throw StateError('pairReleased');
    }
    note('$reason uninterrupted');
  }
}

Future<void> real(WidgetTester tester, Future<void> Function() task) async {
  final ok = await tester.runAsync(() async {
    await task();
    return true;
  });
  if (ok != true) {
    throw tester.takeException() ?? StateError('real time stage failed');
  }
}

// B1. Observe both directions at every notification and between pulses.
// The pair may keep its previous fresh fix until the next moving sample.
class FreshPair extends PairGuard {
  FreshPair(super.a, super.b) {
    timer = Timer.periodic(const Duration(milliseconds: 100), (_) => check());
  }
  late final Timer timer;
  int worst = 0;
  bool fresh = true;

  @override
  void check() {
    super.check();
    for (final (source, target) in [(a, b), (b, a)]) {
      final author = source.state['own'];
      final fix = target.o.directs[author];
      final age = fix?['ageMs'] as int?;
      if (age == null ||
          age ~/ 1000 > 15 ||
          !target.o.presentPeers.contains(author) ||
          target.o.participantNames[author] != aliases[source.i]) {
        fresh = false;
      } else if (age > worst) {
        worst = age;
      }
    }
  }

  @override
  void finish(String reason) {
    timer.cancel();
    super.finish(reason);
    note('bothFresh=$fresh maxAgeMs=$worst');
    expect(fresh, true, reason: reason);
  }
}

Future<void> invitationFault(
  WidgetTester tester,
  JVM j,
  Phone a,
  Phone b,
  Phone c,
) async {
  final pair = [a, b];
  final sender =
      [
        'b1Owner',
        'b1WaitOwner',
        'b1Late',
        'b1Remove',
        'b1Throw',
        'b1Stall',
      ].contains(scenario)
      ? a
      : b;
  final waiting = scenario.startsWith('b1Wait');
  final unsafe = [
    'b1Ack',
    'b1Remove',
    'b1Late',
    'b1Throw',
    'b1Stall',
  ].contains(scenario);
  final refuse = scenario == 'b1Close' || scenario == 'b1Remove';
  final clock = Stopwatch();
  late FreshPair guard;
  const tap = 'Inserisci un nuovo partecipante';
  Future<void> panel() async {
    final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConvoyTheme(tokens),
        home: Scaffold(
          body: SharedGroup(
            outing: sender.o,
            onWithdraw: () async {},
            tokens: tokens,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text(tap), findsOneWidget);
    await tester.ensureVisible(find.text(tap));
  }

  Future<void> privatePair() async {
    final state = await j.advertising(a);
    expect(
      state['private'] == true &&
          state['public'] == false &&
          state['formed'] == true &&
          state['cleanup'] == 0,
      true,
    );
    expect(
      pair.every(
        (p) =>
            p.o.canInvite &&
            p.o.sas == null &&
            p.o.room == null &&
            p.o.present == 1 &&
            p.state['members'] == 2,
      ),
      true,
    );
    expect(
      !c.o.connected && c.o.directs.isEmpty && c.o.participantNames.isEmpty,
      true,
    );
    note('private=1 noAdmission=1 retryReady=1');
  }

  Future<void> code() async {
    await until(
      () => sender.o.room != null && a.o.room == sender.o.room,
      'code',
    );
    expect((await j.advertising(a))['public'], true);
  }

  await panel();
  await real(tester, () async {
    await privatePair();
    guard = FreshPair(a, b);
    switch (scenario) {
      case 'b1Client':
      case 'b1Code':
        j.failNext = 'inviteControl';
        break;
      case 'b1Owner':
        j.failNext = 'openSharedInvite';
        break;
      case 'b1Ack':
        j.failNext = 'lostReply';
        break;
      case 'b1Stall':
        j.failNext = 'stall';
        break;
      case 'b1Add':
        await j.command(a.i, 'rejectAdd');
        break;
      case 'b1Late':
        await j.command(a.i, 'holdAd');
        break;
      case 'b1Throw':
        await j.command(a.i, 'throwAd');
        break;
    }
    clock.start();
    await tester.tap(find.text(tap));
    if (waiting || refuse || scenario == 'b1Code') {
      if (scenario == 'b1Code') {
        // Arm the failure on the returning owner command, not on the request.
        await until(() => j.injected == 1, 'failed reply');
      } else {
        await code();
        if (refuse) {
          if (scenario == 'b1Remove') await j.command(a.i, 'rejectRetire');
          if (scenario == 'b1Close') j.failNext = 'inviteControl';
          await join(a, c, refuse: true);
        } else {
          await c.start(SharedOutingStart.join, sender.o.room);
          await until(
            () => c.o.sas != null && c.o.sas == a.o.sas,
            'waiting SAS',
          );
          for (var n = 0; n < 3; n++) {
            await matrix(pair, 'pending$n');
            expect(
              !c.o.connected &&
                  c.o.directs.isEmpty &&
                  c.o.participantNames.isEmpty,
              true,
            );
          }
          await until(
            () => pair.every((p) => !p.o.inviting) && a.o.sas == null,
            'expiry',
            limit: 62000 - clock.elapsedMilliseconds,
          );
          note('expiry ms=${clock.elapsedMilliseconds}');
          expect(clock.elapsedMilliseconds, inInclusiveRange(60000, 62000));
          expect(
            !c.o.connected &&
                c.o.directs.isEmpty &&
                c.o.participantNames.isEmpty,
            true,
          );
          await c.o.stop();
        }
      }
    }
    if (unsafe) {
      await until(() => !guard.kept, 'fail closed');
      guard.timer.cancel();
      a.o.removeListener(guard.check);
      b.o.removeListener(guard.check);
      await until(
        () => pair.every(
          (p) =>
              p.o.present == 1 &&
              p.o.connected &&
              p.o.sas == null &&
              !p.o.inviting,
        ),
        'bounded recovery',
        limit: 45000 - clock.elapsedMilliseconds,
      );
      note('recovered ms=${clock.elapsedMilliseconds}');
      final ads = await Future.wait(pair.map(j.advertising));
      expect(
        ads.every((v) => v['public'] == false && (v['cleanup'] as int) > 0) &&
            ads.where((v) => v['private'] == true).length == 1,
        true,
      );
      expect(
        scenario == 'b1Ack' || scenario == 'b1Stall'
            ? j.injected
            : ads.first['failures'],
        1,
      );
      expect(
        !c.o.connected && c.o.directs.isEmpty && c.o.participantNames.isEmpty,
        true,
      );
      note('cleanup=2 private=1 public=0 noAdmission=1');
      await matrix(pair, 'recoveredPair');
      return;
    }
    if (!waiting) {
      await until(
        () =>
            !guard.kept ||
            (!a.o.inviting &&
                !b.o.inviting &&
                (j.injected == 1 || scenario == 'b1Add') &&
                (refuse || sender.o.lastFailure.isNotEmpty)),
        'settled',
      );
      guard.check();
      if (!guard.kept) guard.finish('optionalFailure');
      expect(
        scenario == 'b1Add' ? (await j.advertising(a))['failures'] : j.injected,
        1,
      );
      note('controlled ms=${clock.elapsedMilliseconds}');
    }
    await privatePair();
    await matrix(pair, 'afterAttempt');
  });
  await tester.pumpWidget(const SizedBox.shrink());
  await markers(tester, pair);
  if (unsafe) return;
  await panel();
  if (!waiting && !refuse) {
    expect(sender.o.lastFailure, isNotEmpty);
    expect(find.textContaining('Invito non'), findsWidgets);
    note('visibleFailure=1');
  }
  await real(tester, () async {
    await tester.tap(find.text(tap));
    await code();
    await matrix(pair, 'duringRetry');
    if (scenario == 'b1Owner' || scenario == 'b1Client') {
      await join(a, c, refuse: true);
      await until(() => pair.every((p) => !p.o.inviting), 'retire refusal');
      await privatePair();
      await matrix(pair, 'afterRefusal');
      await sender.o.invite();
      await code();
    }
    await join(a, c);
    final phones = [a, b, c];
    await until(
      () => phones.every((p) => p.o.present == 2 && !p.o.inviting),
      'triangle',
    );
    guard.finish('admitted');
    final state = await j.advertising(a);
    expect(
      state['private'] == true &&
          state['public'] == false &&
          state['cleanup'] == 0,
      true,
    );
    expect(
      phones.every((p) => !p.o.canInvite && p.state['members'] == 3),
      true,
    );
    note('private=1 public=0 bothApproved=1');
    await matrix(phones, 'first');
  });
  await markers(tester, [a, b, c]);
  await real(tester, () => matrix([a, b, c], 'moved'));
  await markers(tester, [a, b, c]);
}

void main() {
  testWidgets('P9 three independent controllers, native channels, TCP and map', (
    tester,
  ) async {
    final j = JVM();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final phones = (await tester.runAsync(
      () async => order.split('').map((i) => Phone(j, int.parse(i))).toList(),
    ))!;
    var [a, b, c] = phones;
    try {
      await real(tester, () async {
        await j.start();
        note('JVM');
        for (final p in phones) {
          await j.command(p.i, 'mode', 7);
        }
        if (scenario.startsWith('upgrade')) {
          for (final p in phones) {
            await p.o.restore();
            expect(
              p.o.canResume &&
                  p.o.stored > 0 &&
                  p.o.directs.isEmpty &&
                  p.o.participantNames.isEmpty,
              true,
            );
            p.step = 5;
          }
        }
        if (scenario == 'upgrade') {
          final before = [a.state['own'], b.state['own']];
          final watch = Stopwatch()..start();
          await Future.wait([
            a.start(SharedOutingStart.resume),
            b.start(SharedOutingStart.resume),
          ]);
          await until(
            () => a.o.connected && b.o.connected,
            'resume pair',
            limit: 45000,
          );
          expect(
            a.o.owns(before[0]) &&
                b.o.owns(before[1]) &&
                a.o.sas == null &&
                b.o.sas == null,
            true,
          );
          if (j.created(b.i) > 0) (a, b) = (b, a);
          note('resumePair ms=${watch.elapsedMilliseconds}');
        } else {
          await a.start(SharedOutingStart.create);
          await join(a, b);
        }
        if (scenario != 'consent') {
          await matrix([a, b], 'before');
        }
        if (scenario.startsWith('b1')) return;
        final guard = PairGuard(a, b);
        if (scenario == 'reject') {
          await join(a, c, refuse: true);
          await matrix([a, b], 'afterRefusal');
        }
        if (scenario == 'expiry') {
          final duration = Stopwatch()..start();
          await b.o.invite();
          await until(() => b.o.room != null, 'client code');
          await c.start(SharedOutingStart.join, b.o.room);
          await until(
            () => c.o.sas != null && c.o.sas == a.o.sas,
            'pending SAS',
          );
          await until(
            () => !a.o.inviting && !b.o.inviting && a.o.sas == null,
            'expiry',
            limit: 62000 - duration.elapsedMilliseconds,
          );
          expect(duration.elapsedMilliseconds, inInclusiveRange(60000, 62000));
          expect(
            !c.o.connected &&
                c.o.participantNames.isEmpty &&
                c.o.directs.isEmpty,
            true,
          );
          note('expired ms=${duration.elapsedMilliseconds}');
          await c.o.stop();
          await matrix([a, b], 'afterExpiry');
        }
        if (scenario == 'clientFirst') {
          await b.o.invite();
          await until(() => b.o.room != null, 'client code');
          expect(b.o.room == a.o.room, true);
        }
        if (scenario == 'compete') {
          await Future.wait([a.o.invite(), b.o.invite()]);
          await until(
            () => a.o.room != null && b.o.room == a.o.room,
            'same invitation',
          );
          j.delayNext = true;
        }
        await join(a, c);
        await until(() => phones.every((p) => p.o.present == 2), 'triangle');
        guard.finish('third');
        if (scenario == 'consent') {
          for (final p in phones) {
            p.move();
          }
          await until(
            () =>
                defect(c, a) == null &&
                defect(c, b) == null &&
                c.o.participantNames.length == 2,
            'permitted directions',
          );
          final before = c.o.framesIn;
          await Future<void>.delayed(const Duration(seconds: 11));
          expect(
            c.o.framesIn > before &&
                c.o.directs.isEmpty &&
                c.o.present == 2 &&
                defect(c, a) == null &&
                defect(c, b) == null &&
                a.o.directs.length == 1 &&
                b.o.directs.length == 1,
            true,
          );
          note('noShare received=0 reverse=2 verified=2');
          return;
        }
        await matrix(phones, 'first');
      });
      if (scenario.startsWith('b1')) {
        await invitationFault(tester, j, a, b, c);
        return;
      }
      if (scenario == 'consent') {
        await tester.pumpWidget(MaterialApp(home: MapPage(sharedOuting: c.o)));
        await tester.pump();
        expect(find.bySemanticsLabel(RegExp('fix diretto')), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        return;
      }
      await markers(tester, phones);
      if (scenario == 'dark') {
        await real(tester, () async {
          final initial = [for (final p in phones) p.pulses];
          for (final p in phones) {
            p.o.setProjectionVisible(true);
          }
          await until(
            () => phones.every((p) => p.o.trails.isNotEmpty),
            'visible history',
          );
          for (final p in phones) {
            p.o.setProjectionVisible(false);
          }
          await matrix(phones, 'hidden');
          await Future<void>.delayed(const Duration(seconds: 16));
          await matrix(phones, 'stillHidden');
          for (var i = 0; i < phones.length; i++) {
            expect(phones[i].pulses > initial[i], true);
            phones[i].o.setProjectionVisible(true);
          }
        });
        await markers(tester, phones);
        return;
      }
      if (scenario == 'noLive') {
        await real(tester, () async {
          for (final p in phones) {
            p.o.setProjectionVisible(true);
          }
          final before = c.o.framesIn;
          await until(
            () => c.o.trails.keys.where((id) => !c.o.owns(id)).length == 2,
            'two authorised histories',
          );
          j.blockedSources.addAll([a.i, b.i]);
          await until(
            () =>
                c.o.directs.isEmpty &&
                c.o.trails.keys.where((id) => !c.o.owns(id)).length == 2,
            'live support absent with history retained',
          );
          expect(
            c.o.present == 2 &&
                c.o.framesIn > before &&
                a.o.directs.containsKey(c.state['own']) &&
                b.o.directs.containsKey(c.state['own']),
            true,
          );
          note('third connected=2 fresh=0 history=2 reverse=2');
        });
        final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildConvoyTheme(tokens),
            home: MapPage(sharedOuting: c.o),
          ),
        );
        await tester.pump();
        expect(
          find.bySemanticsLabel(RegExp('fix diretto fresco')),
          findsNothing,
        );
        for (final p in [a, b]) {
          expect(find.text('${aliases[p.i]} · storico'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await real(tester, () async {
          j.blockedSources.clear();
          await matrix(phones, 'restoredSupport');
        });
        await markers(tester, phones);
        return;
      }
      await real(tester, () async {
        if (scenario == 'missing') j.cut = true;
        if (scenario == 'stale') {
          for (final p in phones) {
            p.move();
          }
          await Future.delayed(const Duration(milliseconds: 20));
          j.freeze = DateTime.now();
          await Future.delayed(const Duration(seconds: 18));
        }
      });
      if (scenario == 'stale') {
        final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildConvoyTheme(tokens),
            home: MapPage(sharedOuting: c.o),
          ),
        );
        await tester.pump();
        expect(
          find.bySemanticsLabel(
            RegExp('^${aliases[a.i]} · fix diretto non fresco'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp('^${aliases[b.i]} · fix diretto fresco'),
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        note('UI stale=1 fresh=1');
      }
      await real(
        tester,
        () => matrix(phones, 'moved', advance: scenario != 'stale'),
      );
      await markers(tester, phones);
      if (scenario.startsWith('upgrade') || scenario == 'clean') return;
      if (['transfer', 'founder', 'loss'].contains(scenario)) {
        final isolate = scenario == 'loss' ? c : a;
        final before = {for (final p in phones) p: j.created(p.i)};
        final guard = scenario == 'loss' ? PairGuard(a, b) : null;
        final timer = Stopwatch()..start();
        await real(tester, () async {
          await j.command(isolate.i, 'loss');
          await until(() => !isolate.o.connected, 'loss seen');
          expect(isolate.o.directs, isEmpty);
          await until(
            () => phones.every((p) => p.o.present == 2),
            'recovery',
            limit: 45000 - timer.elapsedMilliseconds,
          );
          expect(phones.every((p) => p.o.sas == null), true);
          guard?.finish('lostClient');
          note('recovered ms=${timer.elapsedMilliseconds}');
          await matrix(phones, 'afterLoss');
        });
        await markers(tester, phones);
        if (scenario == 'loss') return;
        final owner = phones.singleWhere((p) => j.created(p.i) > before[p]!);
        expect(owner != a, true);
        final leaving = scenario == 'founder' ? a : owner;
        final survivors = phones.where((p) => p != leaving).toList();
        final steady = scenario == 'founder'
            ? PairGuard(survivors.first, survivors.last)
            : null;
        timer.reset();
        await real(tester, () async {
          await leaving.o.stop();
          await until(
            () => survivors.every(
              (p) =>
                  p.o.present == 1 &&
                  p.o.presentPeers.any(
                    survivors.firstWhere((q) => p != q).o.owns,
                  ),
            ),
            'survivors',
            limit: 45000 - timer.elapsedMilliseconds,
          );
          steady?.finish('founderAway');
          note('survivors ms=${timer.elapsedMilliseconds}');
          await matrix(survivors, 'afterDeparture');
        });
        await markers(tester, survivors);
        return;
      }
      if (scenario == 'revoke' || scenario == 'withdraw') {
        final gone = c.state['own'];
        await real(tester, () async {
          if (scenario == 'withdraw') {
            await c.o.withdraw();
          } else {
            final ticket = a.o.revocable.entries
                .singleWhere((e) => e.value == gone)
                .key;
            await a.o.revoke(ticket);
          }
          await until(
            () =>
                [a, b].every(
                  (p) =>
                      p.o.present == 1 &&
                      !p.o.directs.containsKey(gone) &&
                      !p.o.participantNames.containsKey(gone),
                ) &&
                !c.o.connected,
            'authority',
            limit: 45000,
          );
          expect(
            c.o.directs.isEmpty &&
                c.o.participantNames.isEmpty &&
                !c.o.canInvite,
            true,
          );
          await matrix([a, b], 'afterPolicy');
        });
        await markers(tester, [a, b]);
        return;
      }
      final fullProtected = phones.every((p) => !p.o.canInvite);
      await real(tester, () async {
        await c.o.stop();
        expect(
          !c.o.active &&
              c.o.radioReleased &&
              !c.o.canResume &&
              c.o.directs.isEmpty &&
              c.o.participantNames.isEmpty,
          true,
        );
        await until(() => a.o.present == 1 && b.o.present == 1, 'third Stop');
        await matrix([a, b], 'survivors');
      });
      final guard = PairGuard(a, b);
      final sender = ['client', 'afterStop', 'collision'].contains(scenario)
          ? b
          : a;
      final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildConvoyTheme(tokens),
          home: Scaffold(
            body: SharedGroup(
              outing: sender.o,
              onWithdraw: () async {},
              tokens: tokens,
            ),
          ),
        ),
      );
      await tester.pump();
      final button = find.text('Inserisci un nuovo partecipante');
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      final watch = Stopwatch()..start();
      await real(tester, () async {
        await tester.tap(button);
        await until(
          () => sender.o.room != null || !a.o.connected || !b.o.connected,
          'new code',
        );
        guard.finish('reinvite');
        expect(fullProtected, true, reason: 'both radio slots occupied');
        expect(sender.o.room != null && sender.o.room == a.o.room, true);
        note('code ms=${watch.elapsedMilliseconds}');
      });
      await tester.pump();
      expect(find.textContaining('Codice '), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await real(tester, () async {
        final keep = PairGuard(a, b);
        await matrix([a, b], 'during');
        final original = c.state['own'];
        c.previousIdentity = original as String;
        await join(a, c);
        await until(() => phones.every((p) => p.o.present == 2), 'readmission');
        expect(!c.o.owns(original) && !a.o.inviting && !b.o.inviting, true);
        await matrix(phones, 'rejoined');
        keep.finish('readmission');
      });
      await markers(tester, phones);
      if (scenario == 'afterStop' || scenario == 'collision') {
        await real(tester, () async {
          // Three live devices but four signed identities. A ticket retained
          // for history must not be mistaken for an active radio.
          expect(phones.every((p) => p.state['members'] == 4), true);
          final timer = Stopwatch()..start();
          await a.o.stop();
          try {
            await until(
              () =>
                  b.o.present == 1 &&
                  c.o.present == 1 &&
                  b.o.presentPeers.any(c.o.owns) &&
                  c.o.presentPeers.any(b.o.owns),
              'second departure',
              limit: 45000 - timer.elapsedMilliseconds,
            );
          } finally {
            note(
              'postStop ms=${timer.elapsedMilliseconds} scans=${b.o.scans}/${c.o.scans} creates=${j.created(b.i)}/${j.created(c.i)}',
            );
          }
          expect(b.o.sas == null && c.o.sas == null, true);
          await matrix([b, c], 'postStopPair');
        });
        await markers(tester, [b, c]);
      }
    } finally {
      await real(tester, () async {
        for (final p in phones) {
          await p.o.stop();
          p.o.dispose();
        }
        await j.p.stdin.close();
        await j.p.exitCode.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            j.p.kill();
            return -1;
          },
        );
      });
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
