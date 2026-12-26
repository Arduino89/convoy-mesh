import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/design/shared_group.dart';

import 'bank.dart';

import 'package:convoy_mesh/pages/map_page.dart';

import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/design/outdoor_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart'
    show MarkerLayer, FlutterMap, TileLayer;
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

part 'upgrade.dart';
part 'reentry.dart';
part 'recovery.dart';

extension Start on Phone {
  Future<void> start(SharedOutingStart mode, [String? room]) => o.start(
    mode,
    scenario == 'consent' && i != 2 ||
            scenario == 'b3Mixed' && i == int.parse(order[1]) ||
            scenario == 'b3Receive' && i == int.parse(order[2])
        ? 0
        : flags,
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
  if (scenario == 'b4LimitGuest') return;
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
    if (scenario == 'b6Back') expect(ms, lessThanOrEqualTo(12000));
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
  // B5: a code was delivered in the timeout and refusal cases. Check the
  // requesting phone too, where closing the invitation used to be silent.
  final failed = find.textContaining('Invito non');
  note('sender=${sender.label} visibleOutcome=${failed.evaluate().length}');
  expect(sender.o.lastFailure, isNotEmpty);
  expect(failed, findsWidgets);
  note('visibleFailure=1');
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
    var falseFailure = false;
    void observeRetry() {
      falseFailure |= pair.any((p) => p.o.status.contains('Invito non'));
    }

    for (final p in pair) {
      p.o.addListener(observeRetry);
    }
    await join(a, c);
    final phones = [a, b, c];
    await until(
      () => phones.every((p) => p.o.present == 2 && !p.o.inviting),
      'triangle',
    );
    guard.finish('admitted');
    for (final p in pair) {
      p.o.removeListener(observeRetry);
    }
    note('falseFailureOnSuccess=$falseFailure');
    expect(falseFailure, false);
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

// Three radios, four signed identities. Never Stop or restart the bridge
// during an outage. Only DNS-SD visibility and the loss event come from us.
Future<void> recovery(WidgetTester tester, JVM j, List<Phone> phones) async {
  final [founder, b, c] = phones;
  final ids = {for (final p in phones) p: p.state['own']};
  expect({...ids.values, c.previousIdentity}.length, 4);
  expect(phones.every((p) => p.state['members'] == 4), true);
  note('roster=4 radios=3 freshAdmission=bilateral');
  bool safe = true;
  void observe() {
    safe &= phones.every(
      (p) =>
          p.o.sas == null &&
          !p.o.inviting &&
          p.o.present <= 2 &&
          p.o.owns(ids[p]!) &&
          !p.o.presentPeers.contains(c.previousIdentity),
    );
  }

  for (final p in phones) {
    p.o.addListener(observe);
  }
  observe();
  var back = founder;
  final repeat = scenario == 'b2Cycle' || scenario == 'b2Early';
  try {
    for (var turn = 1; turn <= (repeat ? 2 : 1); turn++) {
      final fault = turn == 1 ? scenario : '';
      final pair = phones.where((p) => p != back).toList();
      final owner = pair.singleWhere((p) => p.state['relayOwnerNext'] == true);
      final client = pair.singleWhere(
        (p) => p.state['relayOwnerNext'] == false,
      );
      expect((back.state['verifiedSlots'] as List).length, 2);
      final probe = j.relay = RelayProbe(owner, client, back, fault);
      final creates = j.created(owner.i);
      final calls = j.dialed(client.i);
      final returns = j.dialed(back.i);
      final backCreates = j.created(back.i);
      note(
        'loss=$turn bridge=${back.label} elected=${owner.label} client=${client.label}',
      );
      late Stopwatch elapsed;
      bool linked(List<Phone> group) => group.every(
        (p) =>
            p.o.connected &&
            p.o.present == group.length - 1 &&
            group
                .where((q) => p != q)
                .every((q) => p.o.presentPeers.contains(ids[q])),
      );
      Future<void> waitFor(List<Phone> group, String phase) async {
        try {
          await until(
            () =>
                linked(group) ||
                probe.dropped > 0 && (fault != 'b2Early' || probe.bothSent) ||
                probe.fallback != null &&
                    probe.target.retry.draws > probe.fallback!,
            phase,
            limit: 45000 - elapsed.elapsedMilliseconds,
          );
        } on StateError {
          note(
            'BLOCK $phase ms=${elapsed.elapsedMilliseconds} pending=${probe.pending != null} backCreates=${j.created(back.i) - backCreates} pair=${linked(pair)}',
          );
          rethrow;
        }
        if (probe.dropped > 0) {
          note('BLOCK secondSocket lostBeforeTrio=${probe.dropped}');
          throw StateError('lost private socket');
        }
        if (probe.fallback != null &&
            probe.target.retry.draws > probe.fallback!) {
          note(
            'BLOCK busy roleRandomized=1 confirmed=${probe.confirmed} wrongRole=${probe.target.retry.lastDraw != (probe.target == owner)}',
          );
          throw StateError('lost verified role on BUSY');
        }
        expect(elapsed.elapsedMilliseconds, lessThanOrEqualTo(45000));
        note('$phase ms=${elapsed.elapsedMilliseconds}');
      }

      FreshPair? steady;
      try {
        await real(tester, () async {
          if (fault == 'b2BusyDial') await j.command(client.i, 'mode', 7 | 128);
          if (fault == 'b2BusyHost') await j.command(owner.i, 'mode', 7 | 64);
          await j.command(back.i, 'away', 1);
          elapsed = Stopwatch()..start();
          await j.command(back.i, 'loss');
          await until(() => !back.o.connected, 'loss seen');
          expect(back.o.directs, isEmpty);
          if (fault == 'b2Fence') {
            await until(() => owner.o.canRetryRelease, 'release action');
            await Future<void>.delayed(const Duration(seconds: 4));
            expect(
              owner.o.canRetryRelease &&
                  !owner.o.radioReleased &&
                  probe.blocked == 2 &&
                  !probe.overlap &&
                  probe.same &&
                  probe.confirmed == 0 &&
                  j.created(owner.i) == creates,
              true,
            );
            note('fenced explicitOnly=1');
            await owner.o.retryRelease();
          }
          if (fault == 'b2Early') return;
          await waitFor(pair, 'pair$turn');
          await matrix(pair, 'pairLive$turn');
          steady = FreshPair(owner, client);
        });
        if (fault != 'b2Early') await markers(tester, pair);
        await real(tester, () async {
          if (fault != 'b2Early') {
            elapsed.reset();
            await j.command(back.i, 'away', 0);
          }
          await waitFor(phones, 'trio$turn');
          await matrix(phones, 'trioLive$turn');
          steady?.finish('return$turn');
          steady = null;
          final ad = await j.advertising(owner);
          expect(ad['private'] == true && ad['public'] == false, true);
          expect(
            phones.every(
              (p) =>
                  p.state['members'] == 4 &&
                  p.state['own'] == ids[p] &&
                  !p.o.canInvite,
            ),
            true,
          );
          expect((owner.state['verifiedSlots'] as List).length, 2);
          expect(
            probe.privateOnly && safe && probe.same && !probe.overlap,
            true,
          );
          expect(j.created(owner.i) - creates, fault == 'b2BusyHost' ? 2 : 1);
          expect(j.dialed(client.i) - calls, fault == 'b2BusyDial' ? 2 : 1);
          expect(j.dialed(back.i) - returns, 1);
          expect(j.created(back.i) - backCreates, 0);
          expect(probe.busy, fault.startsWith('b2Busy') ? 1 : 0);
          expect(
            probe.blocked,
            fault == 'b2Clean'
                ? 1
                : fault == 'b2Fence'
                ? 2
                : 0,
          );
          expect(probe.confirmed, probe.busy + probe.blocked > 0 ? 1 : 0);
          expect(probe.bothSent, fault == 'b2Early');
          note('private=1 sas=0 identities=stable slots=2');
        });
        await markers(tester, phones);
        await real(tester, () => matrix(phones, 'trioMove$turn'));
        await markers(tester, phones);
      } finally {
        j.relay = null;
        steady?.timer.cancel();
        note(
          'turn=$turn create=${j.created(owner.i) - creates} dial=${j.dialed(client.i) - calls} back=${j.dialed(back.i) - returns} dropped=${probe.dropped} blocked=${probe.blocked} confirmed=${probe.confirmed} same=${probe.same} overlap=${probe.overlap}',
        );
      }
      back = owner;
    }
    expect(safe, true);
  } finally {
    for (final p in phones) {
      p.o.removeListener(observe);
    }
  }
  if (scenario == 'b2Founder') {
    await real(tester, () async {
      final guard = FreshPair(b, c);
      await founder.o.stop();
      await until(() => b.o.present == 1 && c.o.present == 1, 'founder Stop');
      expect(
        !founder.o.active && !founder.o.canResume && founder.o.radioReleased,
        true,
      );
      await matrix([b, c], 'afterFounder');
      guard.finish('founderStop');
    });
    await markers(tester, [b, c]);
  }
}

Future<void> expectExcessRefused(JVM j, Phone waiting, List<Phone> trio) async {
  final participants = [waiting, ...trio];
  // A private recovery can now schedule a fixed scan without drawing
  // a random host role. Observe the actual rejected contact instead.
  final dial = j.dialed(waiting.i);
  final draws = waiting.retry.draws;
  int releases() => j.radioAcks[(waiting.i, 'stopAll')] ?? 0;
  final released = releases();
  final steps = <String>[];
  var safe = true;
  final w = waiting.o;
  void check() {
    safe &=
        w.active &&
        !w.connected &&
        w.sas == null &&
        w.present == 0 &&
        w.directs.isEmpty &&
        trio.every(
          (p) =>
              p.o.present == 2 &&
              p.o.connected &&
              !p.o.presentPeers.contains(waiting.state['own']),
        ) &&
        (trio.first.state['verifiedSlots'] as List).length == 2;
  }

  expect(j.phase, isNull);
  expect(j.observed, isNull);
  j.phase = (i, event) {
    if (i != waiting.i) return;
    if (const {'connectPeer', 'open', 'closeLink', 'stopAll'}.contains(event)) {
      steps.add(event);
    }
    if (event == 'auth' || event == 'sas') safe = false;
  };
  j.observed = (i, op, state) {
    if (i != waiting.i) return;
    if (op == 'open') steps.add('opened');
    if (op == 'closeLink') steps.add('closed');
    if (state['connected'] == true ||
        state['sas'] != null ||
        (state['peers'] as List).isNotEmpty ||
        (state['directs'] as List).isNotEmpty) {
      safe = false;
    }
  };
  for (final p in participants) {
    p.o.addListener(check);
  }
  check();
  final watch = Stopwatch()..start();
  int? confirmed;
  try {
    await j.command(waiting.i, 'away', 0);
    await until(
      () =>
          j.dialed(waiting.i) > dial &&
          releases() > released &&
          w.radioReleased,
      'excess client rejected',
    );
    confirmed = watch.elapsedMilliseconds;
    expect(confirmed, lessThanOrEqualTo(12000));
    expect(steps, [
      'connectPeer',
      'open',
      'opened',
      'closeLink',
      'closed',
      'stopAll',
    ]);
    expect(j.dialed(waiting.i) - dial, 1);
    expect(releases() - released, 1);
  } finally {
    check();
    j.observed = null;
    j.phase = null;
    for (final p in participants) {
      p.o.removeListener(check);
    }
    note(
      'excessMs=${confirmed ?? watch.elapsedMilliseconds} events=${steps.join(',')} '
      'acks=${releases() - released} draws=${waiting.retry.draws - draws} '
      'released=${w.radioReleased} safe=$safe',
    );
  }
  expect(safe, true);
}

// A real fourth synthetic installation, not merely an old ticket. Keep
// three peers active when the excess client dials, then release one slot.
Future<void> four(WidgetTester tester, JVM j, List<Phone> phones) async {
  final a = phones.first;
  final waiting = phones.singleWhere((p) => p.state['relayOwnerNext'] == false);
  final kept = phones.singleWhere((p) => p.state['relayOwnerNext'] == true);
  late Phone d;
  late FreshPair guard;
  await real(tester, () async {
    d = Phone(j, 3);
    phones.add(d);
    await j.command(d.i, 'mode', 7);
    guard = FreshPair(a, kept);
    await j.command(waiting.i, 'away', 1);
    await j.command(waiting.i, 'loss');
    await until(
      () => !waiting.o.connected && a.o.present == 1 && kept.o.present == 1,
      'one free slot',
    );
    await join(a, d);
    final trio = [a, kept, d];
    await matrix(trio, 'fourAdmitted');
    expect(
      phones.every((p) => p.o.active) &&
          phones.map((p) => p.state['own']).toSet().length == 4,
      true,
    );
    expect(trio.every((p) => p.state['members'] == 4 && !p.o.canInvite), true);
    await expectExcessRefused(j, waiting, trio);
    expect(
      !waiting.o.connected &&
          waiting.o.sas == null &&
          waiting.o.directs.isEmpty,
      true,
    );
    expect((a.state['verifiedSlots'] as List).length, 2);
    await matrix(trio, 'fourFull');
  });
  await markers(tester, [a, kept, d]);
  await real(tester, () async {
    final attempts = j.dialed(waiting.i);
    await j.command(d.i, 'away', 1);
    await j.command(d.i, 'loss');
    final trio = [a, kept, waiting];
    final reuse = await until(
      () => trio.every(
        (p) =>
            p.o.present == 2 &&
            p.o.presentPeers.every((id) => trio.any((q) => q.o.owns(id))),
      ),
      'slot reuse',
      limit: 45000,
    );
    expect(reuse, lessThanOrEqualTo(45000));
    expect(j.dialed(waiting.i), greaterThan(attempts));
    note('slotReuseMs=$reuse newDial=true');
    await matrix(trio, 'fourReuse');
    expect(trio.every((p) => p.state['members'] == 4 && p.o.sas == null), true);
    guard.finish('fourRadios');
    note('active=4 slots=2 excessRejected=1 reused=1');
  });
  await markers(tester, [a, kept, waiting]);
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
        if (scenario.startsWith('b4') || reentryCase) return;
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
        if (timed) return;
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
      if (reentryCase) {
        await reentry(tester, j, phones);
        return;
      }
      if (scenario.startsWith('b4')) {
        await upgrade(tester, j, phones);
        return;
      }
      if (timed) {
        await isolation(tester, j, phones);
        return;
      }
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
      if (scenario == 'b2Four') {
        await four(tester, j, phones);
        return;
      }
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
          // A timeout alone does not distinguish an absent policy update
          // from a stale projection. Keep only counts and boolean verdicts.
          final watch = Stopwatch()..start();
          String policy(Phone p) =>
              '${p.state["members"]}/${p.o.present}/'
              '${p.o.directs.containsKey(gone) ? 1 : 0}/'
              '${p.o.participantNames.containsKey(gone) ? 1 : 0}';
          void snapshot(String event) {
            note(
              'policy $event ms=${watch.elapsedMilliseconds} '
              'first=${policy(a)} second=${policy(b)} '
              'departed=${!c.o.connected} pending=${c.state["withdrawalPending"] == true}',
            );
          }

          j.phase = (i, event) {
            if (event == 'receiveFailed') {
              snapshot(
                i == a.i
                    ? 'bridgeError'
                    : i == b.i
                    ? 'clientError'
                    : 'departingError',
              );
            }
          };
          if (scenario == 'withdraw') {
            await c.o.withdraw();
          } else {
            final ticket = a.o.revocable.entries
                .singleWhere((e) => e.value == gone)
                .key;
            await a.o.revoke(ticket);
          }
          snapshot('requested');
          try {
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
            snapshot('observed');
          } catch (_) {
            snapshot('timeout');
            rethrow;
          } finally {
            j.phase = null;
          }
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
      final sender =
          scenario.startsWith('b2') ||
              ['client', 'afterStop', 'collision'].contains(scenario)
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
      if (scenario.startsWith('b2')) {
        await recovery(tester, j, phones);
        return;
      }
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
      if (timed) note('teardown');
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
  }, timeout: Timeout(Duration(minutes: reentryCase ? 16 : 4)));
}

// B3. Roles follow the admission order, independently of phone labels.
// Check the *exact* set, including forbidden and not-yet-supported sources.
Future<void> directed(
  List<Phone> phones,
  String stage,
  Set<(Phone, Phone)> expected,
) async {
  String? mismatch() {
    for (final to in phones) {
      final incoming = expected.where((link) => link.$2 == to).length;
      final peers = phones.where((p) => p != to);
      if (!to.o.connected ||
          to.o.present != peers.length ||
          (to.state['directs'] as List).length != incoming ||
          to.o.directs.length != incoming) {
        return '${to.label}:count';
      }
      for (final from in peers) {
        final id = from.state['own'];
        final path = from.label + to.label;
        if (!to.o.presentPeers.contains(id) ||
            to.o.participantNames[id] != aliases[from.i]) {
          return '$path:profile';
        }
        if (expected.contains((from, to))) {
          final error = defect(from, to);
          if (error != null) return '$path:$error';
        } else if (to.o.directs.containsKey(id) ||
            (to.state['directs'] as List).any((x) => x['author'] == id)) {
          return '$path:unexpected';
        }
      }
    }
    return null;
  }

  try {
    final ms = await until(() => mismatch() == null, stage);
    final list = expected.map((x) => x.$1.label + x.$2.label).join(',');
    note(
      '$stage native=dart=$list named=${phones.length * (phones.length - 1)} ms=$ms',
    );
  } on StateError {
    note(
      'BLOCK $stage ${mismatch()} native=${phones.map((p) => (p.state["directs"] as List).length).join("/")} dart=${phones.map((p) => p.o.directs.length).join("/")}',
    );
    rethrow;
  }
}

Future<void> isolation(WidgetTester tester, JVM j, List<Phone> phones) async {
  final [a, b, c] = phones;
  final pair = [a, b];
  final ab = {(a, b), (b, a)};
  final reverse = {...ab, (c, a), (c, b)};
  final all = {...reverse, (a, c), (b, c)};
  final history = scenario == 'b3History';
  final mixed = scenario == 'b3Mixed';
  final receiveOnly = scenario == 'b3Receive';
  Future<void> map() async {
    final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConvoyTheme(tokens),
        home: MapPage(sharedOuting: c.o),
      ),
    );
    await tester.pump();
  }

  note(
    'owner=${a.label} first=${b.label} last=${c.label} relay=${mixed
        ? "101"
        : receiveOnly
        ? "110"
        : "111"}',
  );
  await real(tester, () async {
    await until(() => b.o.present == 1 && a.o.present == 1, 'pair');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (!mixed && scenario != "b3Gps") {
      for (final p in pair) {
        if (history) {
          p.move();
        } else {
          p.support();
        }
      }
      await directed(pair, 'before', ab);
      for (final p in pair) {
        p.support();
      }
    }
    final guard = PairGuard(a, b);
    await join(a, c);
    await until(
      () => phones.every(
        (p) => p.o.present == 2 && p.o.participantNames.length == 2,
      ),
      'profiles',
    );
    guard.finish('third');
    expect((a.state['verifiedSlots'] as List).toSet(), {0, 1});
    for (final p in phones) {
      p.o.setProjectionVisible(true);
    }
    j.cross.clear();
    j.supplied.clear();
    if (remoteSite) {
      expect(c.observation, isNull);
      expect(c.o.directs, isEmpty);
      return;
    }
    if (receiveOnly) {
      final incoming = {...ab, (a, c), (b, c)};
      for (final p in phones) {
        p.move();
      }
      await directed(phones, 'receiveOnly', incoming);
      c.o.clearDirect();
      expect(c.o.directs, isEmpty);
      for (final p in phones) {
        p.move();
      }
      await directed(phones, 'afterClear', incoming);
      expect(pair.every((p) => !p.o.trails.containsKey(c.state['own'])), true);
      return;
    }
    if (mixed) {
      for (final p in phones) {
        p.move();
      }
      await directed(phones, 'denied', {(a, b), (a, c), (c, b), (c, a)});
      await Future<void>.delayed(const Duration(seconds: 6));
      await directed(phones, 'stillDenied', {(a, b), (a, c), (c, b), (c, a)});
      expect(
        [a, c].every((p) => !p.o.trails.containsKey(b.state['own'])),
        true,
      );
      return;
    }
    // C has support. Both older observations are fresh for A↔B, but
    // predate the two new authenticated sessions.
    c.support();
    final rx = c.o.framesIn;
    await Future<void>.delayed(const Duration(milliseconds: 5400));
    expect(c.o.framesIn > rx, true);
    await directed(phones, 'beforeNewSupport', reverse);
    note('preAuth rxDelta=${c.o.framesIn - rx} freshAtLast=0');
    if (history) {
      final past = flags & 4 != 0;
      bool received(Phone p) {
        final rows = c.o.trails[p.state['own']];
        if (rows == null) return false;
        for (var i = 0; i + 2 < rows.length; i += 3) {
          if (rows[i] == p.lat && rows[i + 1] == p.lon) return true;
        }
        return false;
      }

      if (past) await until(() => pair.every(received), 'authorised history');
      expect(pair.every((p) => received(p) == past), true);
      expect(c.o.directs, isEmpty);
      note('preAdmissionHistory=${past ? 2 : 0} freshAtLast=0');
    }
    // Independent new samples, without moving or updating the journal.
    a.support();
    c.support();
    await directed(phones, 'oneNewSupport', {...reverse, (a, c)});
    b.support();
    a.support();
    c.support();
    await directed(phones, 'twoNewSupports', all);
    if (!history) {
      expect(
        phones.every(
          (p) => p.step == 0 && p.o.trails.values.every((rows) => rows.isEmpty),
        ),
        true,
      );
    }
  });
  if (mixed) return;
  if (receiveOnly) {
    await map();
    expect(await pairOnScreen(tester, a, b), 2);
    note('receiveOnlyVisible=2');
    await tester.pumpWidget(const SizedBox.shrink());
    return;
  }
  if (scenario == 'b3Gps') return gpsMap(tester, phones, map);
  if (remoteSite) {
    if (scenario != 'b3Open') await map();
    final pan = scenario == 'b3Pan';
    camera() => tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    if (pan) {
      final start = camera().center;
      await tester.drag(find.byType(FlutterMap), const Offset(100, 30));
      await tester.pump(const Duration(seconds: 2));
      expect(camera().center != start, true);
    }
    final chosen = pan ? camera().center : null;
    await real(tester, () async {
      for (final p in pair) {
        p.support();
      }
      await directed(phones, 'noLocal', {...ab, (a, c), (b, c)});
      expect(linkLabel(c.o), contains('2 posizioni recenti'));
    });
    if (scenario == 'b3Open') await map();
    final visible = await pairOnScreen(tester, a, b);
    if (pan) {
      expect(camera().center == chosen, true);
      note('gesturePreserved=1');
      await tester.pumpWidget(const SizedBox.shrink());
      return;
    }
    note('last local=0 native=2 dart=2 recent=2 exactPins=2 visible=$visible');
    expect(visible, 2, reason: 'fresh pair on initial private map');
    if (scenario == 'b3Open') {
      // Reuse the page. A private target must never become the initial
      // camera for the public tiles. Flutter tests intercept all HTTP.
      final previous = camera().center;
      await tester.pumpWidget(const MaterialApp(home: MapPage()));
      expect(find.byType(TileLayer), findsOneWidget);
      expect(
        camera().center != previous &&
            camera().center ==
                tester
                    .widget<FlutterMap>(find.byType(FlutterMap))
                    .options
                    .initialCenter,
        true,
      );
      note('publicCameraReset=1');
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await real(tester, () async {
      for (final p in phones) {
        p.support();
      }
      await directed(phones, 'firstLocal', all);
    });
  }
  await markers(tester, phones);
  await real(tester, () async {
    final owner = j.supplied[(a.i, 0)] != null && j.supplied[(a.i, 1)] != null;
    final clients = [
      b,
      c,
    ].every((p) => j.supplied.keys.any((path) => path.$1 == p.i));
    final crossed = [
      for (int slot = 0; slot <= 1; slot++) j.cross[(a.i, slot)] ?? 0,
    ];
    note(
      'supportOwnerBoth=$owner supportBothClients=$clients cross01/10=${crossed.join("/")}',
    );
    expect(owner && clients && crossed.every((n) => n > 0), true);
    for (final p in phones) {
      for (final q in phones.where((q) => p != q)) {
        q.support();
      }
      p.move();
      await directed(phones, 'move${p.label}', all);
    }
    await matrix(phones, 'next');
  });
  await markers(tester, phones);
  if (scenario != 'b3Return') return;
  await real(tester, () async {
    final guard = PairGuard(a, b);
    final clock = Stopwatch()..start();
    await j.command(c.i, 'loss');
    await until(() => !c.o.connected, 'loss seen');
    expect(c.o.directs, isEmpty);
    await until(
      () => phones.every((p) => p.o.present == 2),
      'return',
      limit: 45000 - clock.elapsedMilliseconds,
    );
    expect(phones.every((p) => p.o.sas == null), true);
    guard.finish('return');
    note('returnMs=${clock.elapsedMilliseconds}');
    expect(c.o.directs, isEmpty);
    await matrix(phones, 'resumed');
    await matrix(phones, 'advanced');
  });
  await markers(tester, phones);
}

Future<int> pairOnScreen(WidgetTester tester, Phone a, Phone b) async {
  final pair = [a, b];
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  final pins = tester
      .widgetList<MarkerLayer>(find.byType(MarkerLayer))
      .expand((layer) => layer.markers);
  int visible = 0;
  for (final p in pair) {
    final label = RegExp('^${aliases[p.i]} · fix diretto fresco · [0-9]+ s');
    final pin = pins.singleWhere(
      (m) =>
          m.child is Semantics &&
          label.hasMatch((m.child as Semantics).properties.label ?? ''),
    );
    expect(
      (pin.point.latitude * 1e7).round() == p.lat &&
          (pin.point.longitude * 1e7).round() == p.lon,
      true,
    );
    final match = find.bySemanticsLabel(label);
    if (match.evaluate().length == 1 &&
        tester.getRect(match).overlaps(tester.getRect(find.byType(MapPage)))) {
      visible++;
    }
  }

  expect(find.byType(TileLayer), findsNothing);
  return visible;
}

// Same Geolocator and sensor doubles as location_service_contract_test.dart
// (appended by gate.sh). Keep wall time, filtering, ledger and P9 hooks.
class ReceiverGps {
  final Phone phone;
  final platform = _LocationPlatform();
  final sensors = _SilentSensors();
  final LocationFusionService service;
  ReceiverGps(this.phone, bool local)
    : service = local
          ? LocationFusionService.instance
          // Fixture is run from build/field50, outside the test directory.
          // ignore: invalid_use_of_visible_for_testing_member
          : LocationFusionService.forTest(now: DateTime.now);

  Future<void> start() async {
    GeolocatorPlatform.instance = platform;
    SensorsPlatform.instance = sensors;
    phone.provider = () => service.liveOutingFix;
    service.onAcceptedOutingPoint = phone.o.capture;
    await service.startOuting();
    expect(service.hasActivePositionStream, true);
  }

  void sample() {
    platform.positions.add(
      Position(
        latitude: phone.lat / 1e7,
        longitude: phone.lon / 1e7,
        accuracy: 4,
        timestamp: DateTime.now(),
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0.02,
        speedAccuracy: 0.05,
      ),
    );
  }

  Future<void> close() async {
    service.onAcceptedOutingPoint = null;
    await service.disposeService();
    await platform.positions.close();
    await platform.statuses.close();
    await sensors.events.close();
  }
}

Future<void> gpsMap(
  WidgetTester tester,
  List<Phone> phones,
  Future<void> Function() map,
) async {
  final [a, b, c] = phones;
  final before = GeolocatorPlatform.instance;
  final imu = SensorsPlatform.instance;
  final receivers = (await tester.runAsync(
    () async => [for (final p in phones) ReceiverGps(p, p == c)],
  ))!;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const permission = MethodChannel('flutter.baseflow.com/permissions/methods');
  messenger.setMockMethodCallHandler(permission, (call) async {
    expect(call.method, 'checkPermissionStatus');
    return 1;
  });
  Timer? cadence;
  var local = false;
  void sample() {
    for (final r in receivers) {
      if (local || r.phone != c) r.sample();
    }
  }

  try {
    await map();
    await real(tester, () async {
      for (final r in receivers) {
        await r.start().timeout(const Duration(seconds: 5));
        note("provider=${r.phone.label}");
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
      sample();
      cadence = Timer.periodic(const Duration(seconds: 5), (_) => sample());
      await until(
        () => receivers.take(2).every((r) => r.service.liveOutingFix != null),
        'GPS pair',
        limit: 30000,
      );
      await directed(phones, 'filteredNoLocal', {
        (a, b),
        (b, a),
        (a, c),
        (b, c),
      });
      expect(receivers.last.service.liveOutingFix, isNull);
      expect(linkLabel(c.o), contains('2 posizioni recenti'));
    });
    final visible = await pairOnScreen(tester, a, b);
    // Keep measuring even on the baseline, to isolate what the local fix changes.
    await real(tester, () async {
      local = true;
      await until(
        () => receivers.last.service.liveOutingFix != null,
        'local acquisition',
        limit: 30000,
      );
      await directed(phones, 'filteredLocal', {
        for (final p in phones)
          for (final q in phones)
            if (p != q) (p, q),
      });
    });
    final after = await pairOnScreen(tester, a, b);
    final camera = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    expect(
      (camera.center.latitude * 1e7).round() == c.lat &&
          (camera.center.longitude * 1e7).round() == c.lon,
      true,
    );
    note(
      'filtered localLate=1 centeredSelf=1 initialVisible=$visible afterVisible=$after',
    );
    expect(after, 2);
    expect(visible, 2, reason: 'fresh pair before first local GPS');
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await real(tester, () async {
      cadence?.cancel();
      for (final r in receivers) {
        await r.close();
      }
    });
    GeolocatorPlatform.instance = before;
    SensorsPlatform.instance = imu;
    messenger.setMockMethodCallHandler(permission, null);
  }
}
