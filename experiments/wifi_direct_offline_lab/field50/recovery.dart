part of 'field_test.dart';

// B6. Interrupt one client's simulated coverage, without Stop. Neither
// a role nor a peer is injected. Only positive lists on that channel may
// be delayed. Observe the unmodified session and peer ids, never print them.
Future<void> _recoverClient(
  WidgetTester tester,
  JVM j,
  List<Phone> phones,
  Future<void> Function(List<Phone>, String) exchange,
  List<PairGuard> guards,
) async {
  final env = Platform.environment;
  int option(String key) => int.parse(env['B6_$key']!);
  final successor = env['B6_ROLE'] == 'successor';
  final target = option('BACK_MS'), after = option('AFTER_SCAN');
  final lag = option('LAG_MS'), miss = option('MISS');
  final a = phones.first;
  final c = phones.singleWhere((p) => p.state['relayOwnerNext'] == successor);
  final b = phones.singleWhere((p) => p != a && p != c);
  expect(b.state['relayOwnerNext'], !successor);
  final original = {for (final p in phones) p: p.state['own']};
  final watch = Stopwatch();
  int ms() => watch.elapsedMilliseconds;
  void log(String s) => note('lossMs=${ms()} $s');
  final timers = <Timer>[];
  var sas = false, restarted = false, invalid = false;
  void check() {
    sas |= phones.any((p) => p.o.sas != null || p.o.inviting);
    restarted |= phones.any(
      (p) => !p.o.active || p.state['own'] != original[p],
    );
  }

  bool complete() => phones.every(
    (p) =>
        p.o.connected &&
        p.o.present == 2 &&
        phones.every((q) => p == q || p.o.presentPeers.contains(original[q])),
  );
  String counts() => [a, b, c].map((p) => p.o.present).join();
  final listening = <Object>{}, retired = <Object>{};
  final usable = <(Object, Object)>{};
  int acks() => j.radioAcks[(c.i, 'stopAll')] ?? 0;
  final before = acks();
  var scans = 0, offers = 0, closed = 0, dials = 0;
  var lists = 0, delivered = 0, late = 0, releases = 0;
  Object? active;
  var back = -1;
  j.radioCall = (n, call) {
    if (n != c.i) return;
    final id = call.arguments['sessionId'];
    switch (call.method) {
      case 'startSharedOutingRadio':
        invalid |=
            id == null ||
            retired.contains(id) ||
            active != null ||
            releases != acks() - before;
        active = id;
      case 'discoverPeers':
        invalid |= id != active || retired.contains(id);
        listening.add(id);
        log('scan=${++scans} ack=${acks() - before}');
      case 'createOwnerGroup':
        invalid |= id != active || retired.contains(id);
        log('offer=${++offers} ack=${acks() - before}');
      case 'stopAll':
        if (listening.contains(id)) closed++;
        retired.add(id);
        active = null;
        log('release=${++releases} scansClosed=$closed');
      case 'connectPeer':
        final valid =
            back >= 0 &&
            id == active &&
            !retired.contains(id) &&
            usable.contains((id, call.arguments['peerId']));
        invalid |= !valid;
        log('dial=${++dials} valid=$valid');
    }
  };
  j.listDelivery = (n, event, send) {
    if (n != c.i) return send();
    final arrived = ms();
    final id = event['session_id'];
    invalid |= back < 0;
    log('list=${++lists}');
    void dispatch() {
      delivered++;
      final stale = id != active || retired.contains(id);
      if (stale) {
        late++;
      } else {
        for (final p in event['peers'] as List) {
          if (p['group_hint'] == c.state['hint']) {
            usable.add((id!, p['peer_id']));
          }
        }
      }
      log('delivered=$delivered lagMs=${ms() - arrived} late=$stale');
      send(); // Also forward late lists. The app must ignore them.
    }

    if (lag == 0) return dispatch();
    timers.add(Zone.root.createTimer(Duration(milliseconds: lag), dispatch));
  };
  try {
    await real(tester, () async {
      final guard = FreshPair(a, b);
      guards.add(guard);
      for (final p in phones) {
        p.o.addListener(check);
      }
      await j.command(c.i, 'away', 1);
      watch.start();
      log(
        'successor=$successor seed=${option("SEED")} targetMs=$target afterScan=$after lag=$lag miss=$miss',
      );
      await j.command(c.i, 'loss');
      await until(() => !c.o.connected, 'client loss');
      expect(c.o.directs, isEmpty);
      if (miss == 1) await j.command(c.i, 'missAd');
      if (after > 0) {
        await until(
          () => closed >= after && acks() - before == releases,
          'scan release',
          limit: 280000,
        );
      } else {
        final remaining = target - ms();
        if (remaining > 0) {
          await Future<void>.delayed(Duration(milliseconds: remaining));
        }
      }
      final ad = await j.advertising(a), second = await j.advertising(c);
      expect(
        ad['private'] == true && ad['formed'] == true && ad['public'] == false,
        true,
      );
      expect(guard.kept && guard.fresh && !c.o.connected, true);
      back = ms();
      log(
        'returnMs=$back private=1 twoOwners=${second["private"] == true && second["formed"] == true}',
      );
      await j.command(c.i, 'away', 0);
      try {
        await until(complete, 'back', limit: 45000 - (ms() - back));
        expect(ms() - back, lessThanOrEqualTo(45000));
      } finally {
        guard.check();
        log(
          'backMs=${ms() - back} counts=${counts()} kept=${guard.kept} fresh=${guard.fresh} '
          'sas=$sas restarted=$restarted lists=$lists delivered=$delivered late=$late '
          'dials=$dials invalid=$invalid offers=$offers scans=$scans ack=${acks() - before}',
        );
      }
      expect((await j.advertising(c))['missed'], miss);
      expect(phones.every((p) => p.state['members'] == 3), true);
      expect(dials, 1);
      expect(invalid || sas || restarted, false);
      expect(releases, acks() - before);
      // Start guarding presence immediately, even before the first fix.
      guards.addAll([PairGuard(a, c), PairGuard(b, c)]);
    });
    final since = ms();
    await exchange(phones, 'matrixBack');
    await real(tester, () async {
      guards.addAll([FreshPair(a, c), FreshPair(b, c)]);
    });
    final begin = ms();
    var changes = 0;
    do {
      await exchange(phones, 'again${++changes}');
    } while (ms() - begin < 35000);
    await real(tester, () async {
      for (final g in guards) {
        g.finish('steady');
      }
      check();
      expect(invalid || sas || restarted || !complete(), false);
      expect(delivered, lists);
      expect(dials, 1);
      expect(phones.every((p) => p.o.rotations == 0), true);
      log(
        'steadyMs=${ms() - begin} changes=$changes fullMs=${ms() - since} '
        'late=$late invalid=$invalid dials=$dials sas=$sas restarted=$restarted',
      );
    });
  } finally {
    for (final timer in timers) {
      timer.cancel();
    }
    for (final p in phones) {
      p.o.removeListener(check);
    }
    j.radioCall = null;
    j.listDelivery = null;
  }
}
