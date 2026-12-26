part of 'field_test.dart';

// Optional sensitivity check, separate from the primary reproduction.
// b5Fin forwards every byte but delays notification of the client's
// own close. Only the two negative deadline controls withhold the offer.
// Never inject a frame, choose a role or disconnect a live client.
class _TimingProbe {
  bool holdOffer = false;
  bool held = false;
  final streams = <Socket>[];
  final releases = <Timer>[];
  late final ServerSocket server;
  Future<void> start(JVM j, Phone a, Phone b, void Function(String) log) async {
    final net = Platform.environment['BANK_NET']!;
    final real = '127.0.$net.${11 + a.i}';
    final alias = '127.0.$net.${85 + a.i}';
    server = await ServerSocket.bind(alias, 41072);
    j.clientAddress = (i, dst) => i == b.i && dst == real ? alias : dst;
    server.listen((client) async {
      final owner = await Socket.connect(real, 41072);
      streams.addAll([owner, client]);
      var closed = false;
      void localClose() {
        if (closed) return;
        closed = true;
        log('clientClosed delayedNoticeMs=40000');
        releases.add(Timer(const Duration(seconds: 40), owner.destroy));
      }

      void remoteClose() {
        closed = true;
        client.destroy();
        owner.destroy();
      }

      client.done.catchError((_) => localClose());
      owner.done.catchError((_) => remoteClose());
      client.listen(
        owner.add,
        onError: (_) => localClose(),
        onDone: localClose,
      );
      owner.listen(
        (d) {
          if (holdOffer) {
            held = true;
          } else if (!closed) {
            client.add(d);
          }
        },
        onError: (_) => remoteClose(),
        onDone: remoteClose,
      );
    });
  }

  Future<void> finish() async {
    await server.close();
    for (final link in streams) {
      link.destroy();
    }
    for (final t in releases) {
      t.cancel();
    }
  }
}

// B5. On the full path the three controllers use their own stopwatches,
// native clocks and timers. Align a user tap, never a heartbeat or a loss.
Future<void> reentry(WidgetTester tester, JVM j, List<Phone> phones) async {
  var [a, b, c] = phones;
  final pair = [a, b];
  final field = scenario == 'b5Field';
  final flip = scenario == 'b5Flip';
  final fast = scenario == 'b5Fast';
  final first = scenario == 'b5First';
  final crossing = scenario.startsWith('b5Edge');
  final reading = scenario.startsWith('b5Read');
  final limit = scenario == 'b5ReadLimit';
  final stalled = limit || scenario == 'b5ReadStall';
  final ownerInvites =
      scenario == 'b5Owner' ||
      scenario == 'b5EdgeOwner' ||
      scenario == 'b5ReadOwner';
  final omitRevoke = crossing || scenario == 'b5Keep';
  final lead = int.parse(Platform.environment['B5_LEAD_MS'] ?? '820');
  final transit = int.parse(Platform.environment['B5_RX_MS'] ?? '60');
  final clock = Stopwatch()..start();
  int ms() => clock.elapsedMilliseconds;
  void log(String s) => note('t=${ms()} $s');
  final pulses = <int, int>{};
  final last = <int, String>{};
  final byId = {for (final p in phones) p.i: p};
  var stage = 'start';
  var pendingDrops = 0;
  int? sawSas;
  int? clearedAt, dropAt;
  var leftSas = false;
  var trace = false, gap = false;
  j.deliveryMs = transit;
  j.phase = (i, op) {
    if (op == 'pulse') pulses[i] = ms();
    if (reading && trace && i == a.i && op == 'drop') {
      pendingDrops++;
      dropAt = ms();
      log(
        'bridgeDrop slotExpired=${a.o.lastFailure == 'secondo socket · Collegamento scaduto'}',
      );
    }
    if (trace &&
        const {
          'pulse',
          'drop',
          'stopAll',
          'closeLink',
          'createOwnerGroup',
          'discoverPeers',
          'open',
          'connectPeer',
        }.contains(op)) {
      final p = byId[i]!;
      final detail = op == 'closeLink'
          ? ' prior=${last[i]} rotations=${p.o.rotations}'
          : '';
      log('${p.label} $op$detail');
    }
  };
  j.observed = (i, op, r) {
    if (reading &&
        trace &&
        i == a.i &&
        sawSas != null &&
        r['sas'] == null &&
        !leftSas) {
      leftSas = true;
      clearedAt = ms();
      log(
        'leftSas op=$op afterMs=${ms() - sawSas!} verified=${(r["verifiedSlots"] as List).length}',
      );
    }
    final key =
        'members=${r["members"] ?? 0} peers=${(r["peers"] as List).length} sockets=${(r["verifiedSlots"] as List).length}';
    if (last[i] != key) {
      last[i] = key;
      log('${byId[i]!.label} $op $key');
    }
  };
  int rotations() => phones.fold(0, (n, p) => n + p.o.rotations);
  String counts() => phones.map((p) => p.o.present).join();
  Timer? support;
  _TimingProbe? proxy;
  final guards = <PairGuard>[];
  PairGuard watch(Phone x, Phone y, {bool fresh = true}) {
    final g = fresh ? FreshPair(x, y) : PairGuard(x, y);
    guards.add(g);
    return g;
  }

  late PairGuard guard;
  var visible = 0, expiries = 0;
  Future<void> startGuest(Phone p) async {
    if (p.o.active) {
      expect(p.o.canRetryJoin, true);
      await p.o.retryJoin(a.o.room!);
    } else {
      await p.start(SharedOutingStart.join, a.o.room);
    }
  }

  // Withhold only the searching guest's discovery on designated early
  // attempts. The real owner's advertisement and both deadlines still run.
  Future<void> missed(Phone p, String label) async {
    stage = label;
    final start = ms();
    final dials = j.dialed(p.i);
    final scans = p.o.scans;
    int releases() => j.radioAcks[(p.i, 'stopAll')] ?? 0;
    int retirements() => j.radioAcks[(a.i, 'closeSharedInvite')] ?? 0;
    final priorStop = releases(), priorClose = retirements();
    if (scenario == 'b5Cleanup') j.holdCloseOf = p.i;
    await j.command(p.i, 'away', 1);
    await a.o.invite();
    await until(() => a.o.room != null, 'offer $label');
    final opened = ms();
    await startGuest(p);
    log('$label opened afterMs=${opened - start}');
    if (p != b) {
      expect((await j.advertising(a))['public'], true);
      while (ms() - opened < 41000) {
        await matrix(pair, label);
        expect(a.o.inviting && !p.o.connected && p.o.sas == null, true);
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
    // Clearing the Dart session id precedes closeLink and stopAll. Measure
    // that intermediate state, but require *both* native acknowledgements
    // inside the original cleanup bound before asserting the final UI.
    bool idle() =>
        !a.o.inviting && p.o.radioReleased && p.o.canRetryJoin && a.o.canInvite;
    await until(idle, 'expire $label', limit: 62000 - (ms() - opened));
    final early = releases() == priorStop;
    log(
      '$label idle afterMs=${ms() - start} stopAck=${!early} retry=${p.o.status.contains('riprova')}',
    );
    await until(
      () =>
          idle() &&
          releases() > priorStop &&
          (p == b || retirements() > priorClose),
      'native cleanup $label',
      limit: 62000 - (ms() - start),
    );
    j.holdCloseOf = null;
    if (scenario == 'b5Cleanup') expect(early, true);
    expect(p.o.scans, greaterThan(scans));
    final delta = j.dialed(p.i) - dials;
    final retry = p.o.status.contains('riprova');
    final clear =
        p.o.sas == null &&
        !p.o.connected &&
        p.o.participantNames.isEmpty &&
        p.o.directs.isEmpty &&
        a.o.room == null;
    log(
      '$label released afterMs=${ms() - start} dials=$delta clear=$clear retry=$retry',
    );
    expect(delta, 0);
    expect(clear, true);
    expect(retry, true);
    if (p != b) {
      final ad = await j.advertising(a);
      log(
        '$label public=${ad['public']} private=${ad['private']} formed=${ad['formed']}',
      );
      expect(
        ad['public'] == false && ad['private'] == true && ad['formed'] == true,
        true,
      );
      expiries++;
    }
    final duration = ms() - start;
    log('$label expired ms=$duration dials=0 approval=0 live=0 retry=1');
    expect(duration, inInclusiveRange(60000, 62000));
    await j.command(p.i, 'away', 0);
  }

  Future<void> outcome() async {
    final tokens = DesignPresets.paletteOf(OutdoorPalettePreset.pinoECarta);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildConvoyTheme(tokens),
        home: Scaffold(
          body: SharedGroup(
            outing: a.o,
            onWithdraw: () async {},
            tokens: tokens,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Inserisci un nuovo partecipante'), findsOneWidget);
    if (find.textContaining('Invito non confermato').evaluate().isNotEmpty) {
      visible++;
    }
    log('visibleExpiry=$visible/$expiries');
    await tester.pumpWidget(const SizedBox.shrink());
  }

  var tap = 0;
  Future<void> admit(Phone sender, Phone guest, {bool align = false}) async {
    expect(sender.o.canInvite, true);
    final start = ms();
    await sender.o.invite();
    await until(
      () => sender.o.room != null && sender.o.room == a.o.room,
      'code',
    );
    await startGuest(guest);
    await until(() => a.o.sas != null && guest.o.sas != null, 'sas');
    expect(
      a.o.sas == guest.o.sas && (sender == a || sender.o.sas == null),
      true,
    );
    if (sender != a) {
      expect(sender.o.viaRadioOwner && a.o.requestedByPeer, true);
    }
    final ownerFirst = align && ownerInvites;
    if (align && (crossing || reading)) {
      trace = true;
      stage = 'pendingSAS';
      sawSas = ms();
      log('opened currentOwner=${a.label} request=${sender.label}');
    }
    await (ownerFirst ? a : guest).o.approve();
    await Future<void>.delayed(
      Duration(
        milliseconds: !align
            ? 350
            : crossing || reading
            ? 18000
            : field
            ? 13000
            : 350,
      ),
    );
    expect(
      !guest.o.connected &&
          guest.o.directs.isEmpty &&
          guest.o.participantNames.isEmpty,
      true,
    );
    log(
      'request=${sender.label} approve=${a.label}+${guest.label} unilateralAccess=0',
    );
    if (align) {
      expect(
        guard.kept && guest.o.sas != null && guest.o.sas == a.o.sas,
        true,
        reason: 'pair or SAS lost before final confirmation',
      );
      final alignOn = reading ? a.i : b.i;
      if (limit) {
        await Future<void>.delayed(
          Duration(milliseconds: start + 54000 - ms()),
        );
      } else {
        final prev = pulses[alignOn];
        await until(() => pulses[alignOn] != prev, 'pulse alignment');
        await Future<void>.delayed(Duration(milliseconds: 5000 - lead));
      }
      trace = true;
      stage = 'readmit';
      log(
        'finalApproval afterPulseMs=${ms() - pulses[alignOn]!} selectedLead=$lead',
      );
    }
    tap = ms();
    if (align && stalled) proxy!.holdOffer = true;
    await (ownerFirst ? guest : a).o.approve();
    if (align && stalled) {
      await until(
        () => pendingDrops == 1 && !a.o.inviting,
        'pending deadline',
        limit: limit ? start + 62000 - ms() : 18000,
      );
      final elapsed = dropAt! - clearedAt!;
      log(
        'stalled held=${proxy!.held} afterSasMs=$elapsed afterInviteMs=${dropAt! - start}',
      );
      expect(proxy!.held, true);
      if (limit) {
        expect(elapsed, lessThan(12000));
        expect(dropAt! - start, inInclusiveRange(60000, 62000));
      } else {
        expect(elapsed, inInclusiveRange(12000, 18000));
      }
      expect(
        !guest.o.connected &&
            guest.o.directs.isEmpty &&
            guest.o.participantNames.isEmpty &&
            a.o.canInvite &&
            pair.every((p) => p.state['members'] == 2 && p.o.present == 1),
        true,
      );
      return;
    }
    await until(
      () => guest.o.connected && a.o.presentPeers.any(guest.o.owns),
      'accepted',
    );
  }

  Future<void> exchange(List<Phone> group, String phase) async {
    await real(tester, () async {
      await matrix(group, phase);
    });
    await markers(tester, group);
  }

  var left = 0;
  Future<void> at(int seconds) async {
    await real(tester, () async {
      while (ms() - left < seconds * 1000 - 13000) {
        await Future<void>.delayed(const Duration(seconds: 7));
        await matrix(pair, 'waiting');
      }
      final remaining = left + seconds * 1000 - ms();
      if (remaining > 0) {
        await Future<void>.delayed(Duration(milliseconds: remaining));
      }
    });
  }

  try {
    await real(tester, () async {
      log('mode=$scenario rxDelayMs=$transit wall=${!fast} founder=${a.label}');
      if (scenario == 'b5Fin') {
        proxy = _TimingProbe();
        await proxy!.start(j, a, b, log);
      }
      support = Timer.periodic(const Duration(seconds: 1), (_) {
        for (final p in phones) {
          if (p.o.active && !(p == a && gap)) p.support();
        }
      });
      await a.start(SharedOutingStart.create);
      if (field) await missed(b, 'first');
      await admit(a, b);
    });
    await exchange(pair, 'pair');
    void protect() {
      guard = watch(a, b, fresh: !fast && scenario != 'b5Gap');
    }

    await real(tester, () async {
      for (final p in phones) {
        p.o.setProjectionVisible(true);
      }
      if (!flip) protect();
      left = ms();
      if (!first) {
        await admit(b, c);
        await until(
          () => phones.every((p) => p.o.present == 2),
          'first triangle',
        );
      }
    });
    String? old;
    if (!first) {
      await exchange(phones, 'initial');
      if (scenario == 'b6Back') {
        guard.finish('beforeLoss');
        guards.clear();
        await _recoverClient(tester, j, phones, exchange, guards);
        return;
      }
      if (field) await exchange(phones, 'initialChanged');
      if (flip) {
        await real(tester, () async {
          final founder = a;
          final before = {for (final p in phones) p: j.created(p.i)};
          await j.command(founder.i, 'loss');
          await until(() => !founder.o.connected, 'loss');
          await until(
            () => phones.every((p) => p.o.present == 2),
            'new bridge',
            limit: 45000,
          );
          a = phones.singleWhere((p) => j.created(p.i) > before[p]!);
          expect(a != founder, true);
          b = founder;
          c = phones.singleWhere((p) => p != a && p != b);
          pair.setAll(0, [a, b]);
          log(
            'transferred founder=${b.label} bridge=${a.label} guest=${c.label}',
          );
        });
        await exchange(phones, 'transferred');
        await real(tester, () async {
          protect();
        });
      }
      old = c.state['own'] as String;
      final sponsor = flip ? b : a;
      if (field || scenario == 'b5Gap') {
        await real(tester, () async {
          await until(
            () => pair.every((p) => p.o.trails[old]?.isNotEmpty == true),
            'third journal',
          );
          log('oldHistory=2');
        });
      }
      await real(tester, () async {
        stage = 'stop';
        await c.o.stop();
        await until(
          () => pair.every(
            (p) => p.o.present == 1 && !p.o.presentPeers.contains(old),
          ),
          'left',
        );
        left = ms();
        expect(
          !c.o.active &&
              !c.o.canResume &&
              c.o.radioReleased &&
              sponsor.o.revocable.containsValue(old) &&
              pair.every(
                (p) => p.state['members'] == 3 && !p.o.directs.containsKey(old),
              ),
          true,
        );
        log('stopped=1 resumable=0 revocable=1 sponsor=${sponsor.label}');
      });
      await exchange(pair, 'remaining');
      final repeat = scenario == 'b5Repeat';
      if (field ||
          repeat ||
          scenario == 'b5Expiry' ||
          scenario == 'b5Cleanup') {
        if (field) await at(48);
        final attempts = field
            ? 2
            : repeat
            ? 4
            : 1;
        for (var index = 1; index <= attempts; index++) {
          await real(tester, () async {
            await missed(c, 'pending$index');
          });
          await outcome();
          await exchange(pair, 'afterMiss$index');
        }
        await real(tester, () async {
          await c.o.stop();
        });
        if (!field) {
          guard.finish('expiry');
          expect(visible, expiries, reason: 'expiry not visible');
          return;
        }
        await at(220);
      }
      if (!omitRevoke) {
        await real(tester, () async {
          stage = 'revoke';
          final ticket = sponsor.o.revocable.entries
              .singleWhere((e) => e.value == old)
              .key;
          await sponsor.o.revoke(ticket);
          await until(
            () => pair.every(
              (p) =>
                  p.state['members'] == 2 &&
                  !p.o.participantNames.containsKey(old) &&
                  !p.o.directs.containsKey(old) &&
                  p.o.trails[old]?.isNotEmpty != true,
            ),
            'revoked',
          );
          expect(!sponsor.o.revocable.containsValue(old), true);
          log('oldRevoked=1 retainedPair=1');
        });
        await exchange(pair, 'afterRevocation');
      } else {
        c.previousIdentity = old;
      }
    }
    if (field) {
      await at(265);
      await real(tester, () async {
        await missed(c, 'pending3');
      });
      await outcome();
      await exchange(pair, 'afterMiss3');
      await at(373);
    } else if (!fast && !reading && scenario != 'b5Short') {
      await at(
        crossing
            ? 290
            : omitRevoke
            ? 188
            : 310,
      );
    }
    if (scenario == 'b5Gap') {
      await real(tester, () async {
        stage = 'gpsGap';
        final before = b.o.framesIn;
        gap = true;
        await Future<void>.delayed(const Duration(seconds: 35));
        expect(
          b.o.framesIn > before &&
              b.o.present == 1 &&
              b.o.directs.isEmpty &&
              defect(b, a) == null &&
              guard.kept,
          true,
        );
        log('supportGap=35s presence=11 fresh=10 stillRx=1');
        gap = false;
      });
      await exchange(pair, 'gpsRecovered');
    }
    if (stalled) {
      await real(tester, () async {
        proxy = _TimingProbe();
        await proxy!.start(j, a, c, log);
        await admit(a, c, align: true);
        await c.o.stop();
      });
      await exchange(pair, 'afterStall');
      guard.finish('afterStall');
      expiries++;
      await outcome();
      expect(visible, 1, reason: 'unsuccessful invitation must be visible');
      return;
    }
    await real(tester, () async {
      stage = 'invite';
      if (fast) {
        final prev = pulses[b.i];
        await until(() => pulses[b.i] != prev, 'pulse');
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final rx = [a.o.framesIn, b.o.framesIn];
        for (final p in pair) {
          p.offset += 310000;
        }
        log('controllerAdvanceMs=310000');
        await admit(b, c, align: true);
        expect(a.o.framesIn > rx.first && b.o.framesIn > rx.last, true);
      } else {
        log('sinceDropOrPairMs=${ms() - left}');
        await admit(ownerInvites ? a : b, c, align: true);
      }
      if (old != null) expect(!c.o.owns(old), true);
      bool lost() => !guard.kept || rotations() > 0;
      bool received() => phones.every(
        (to) =>
            to.o.present == 2 &&
            phones.every((from) => from == to || defect(from, to) == null),
      );
      try {
        await until(
          () => lost() || received(),
          'first six',
          limit: 12000 - (ms() - tap),
        );
        if (!lost()) expect(ms() - tap, lessThanOrEqualTo(12000));
      } catch (_) {
        final missing = [
          for (final to in phones)
            for (final from in phones)
              if (from != to && defect(from, to) != null)
                '${from.label}${to.label}=${defect(from, to)}',
        ];
        log('incomplete afterMs=${ms() - tap} directions=${missing.join(",")}');
        rethrow;
      }
      if (!lost()) {
        log('firstSixMs=${ms() - tap}');
        watch(a, c);
        watch(b, c);
        if (fast || scenario == 'b5Gap') watch(a, b);
        await matrix(phones, 'firstLive', advance: false);
        while (ms() - tap < 7500 && !lost()) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      if (lost()) {
        // Record recovery, but never let later success mask a break of A-B.
        final start = ms();
        var zero = 0, allDown = false;
        while (ms() - tap < 105000 && phones.any((p) => p.o.present != 2)) {
          if (phones.every((p) => p.o.present == 0)) {
            if (!allDown) {
              log(
                'allDown=1 direct=${phones.map((p) => p.o.directs.length).join()}',
              );
              allDown = true;
            }
            zero++;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        log(
          'BLOCK continuity kept=${guard.kept} rotations=${rotations()} present=${counts()} zeroSamples100ms=$zero observeMs=${ms() - start}',
        );
        throw StateError('lost the existing pair');
      }
      if (reading) {
        expect(leftSas, true);
        expect(pendingDrops, 0, reason: 'second socket retired after consent');
      }
      trace = false;
      expect(
        phones.every(
          (p) =>
              p.state['members'] == (omitRevoke ? 4 : 3) &&
              !p.o.inviting &&
              p.o.sas == null &&
              !p.o.status.contains('Invito non'),
        ),
        true,
      );
      stage = 'trio';
    });
    await markers(tester, phones);
    final stable = ms();
    var n = 0;
    do {
      await exchange(phones, 'changed${++n}');
      expect(rotations(), 0);
      if (old != null) {
        for (final p in phones) {
          expect(
            !p.o.presentPeers.contains(old) && !p.o.directs.containsKey(old),
            true,
          );
          if (!omitRevoke) {
            expect(
              !p.o.participantNames.containsKey(old) &&
                  p.o.trails[old]?.isNotEmpty != true,
              true,
            );
          }
        }
      }
    } while (ms() - stable < (field || scenario == 'b5Fin' ? 105000 : 35000));
    await real(tester, () async {
      for (final g in guards) {
        g.finish('${g.a.label}-${g.b.label}');
      }
      log('stable=${ms() - stable}ms changes=$n rotations=${rotations()}');
      expect(visible, expiries, reason: 'expiry not visible');
    });
  } catch (_) {
    log('BLOCK stage=$stage present=${counts()} rotations=${rotations()}');
    rethrow;
  } finally {
    support?.cancel();
    for (final g in guards) {
      if (g is FreshPair) g.timer.cancel();
      for (final p in [g.a, g.b]) {
        p.o.removeListener(g.check);
      }
    }
    j.phase = null;
    j.observed = null;
    if (proxy != null) {
      await real(tester, () async {
        for (final p in phones) {
          await p.o.stop();
        }
        await proxy!.finish();
      });
    }
  }
}
