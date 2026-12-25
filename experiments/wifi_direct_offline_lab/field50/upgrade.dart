part of 'field_test.dart';

// Real-time milestones at the Flutter/native boundary. No names, addresses,
// codes, keys, row contents or coordinates leave the disposable fixture.
class Milestones {
  final watch = Stopwatch()..start();
  final times = <String, int>{};
  final calls = <String, int>{};
  static const tracked = {
    'latest',
    'requestRequiredPermission',
    'start',
    'startSharedOutingRadio',
    'createOwnerGroup',
    'openSharedInvite',
    'discoverPeers',
    'peers_updated',
    'connectPeer',
    'group_formed',
    'open',
    'sas',
    'approve',
    'auth',
    'receiveFailed',
    'advertised',
  };
  void mark(int i, String op) {
    if (!tracked.contains(op)) return;
    final k = '${"ABC"[i]}.$op';
    times.putIfAbsent(k, () => watch.elapsedMilliseconds);
    calls[k] = (calls[k] ?? 0) + 1;
  }

  void report(String stage) {
    for (final letter in 'ABC'.split('')) {
      final events = times.keys
          .where((k) => k.startsWith(letter))
          .map(
            (k) =>
                '${k.substring(2)}=${times[k]}${calls[k]! > 1 && !{'auth', 'sas', 'group_formed'}.contains(k.substring(2)) ? "x${calls[k]}" : ""}',
          )
          .join(' ');
      if (events.isNotEmpty) note('$stage $letter ms $events');
    }
    times.clear();
    calls.clear();
    watch.reset();
  }
}

Future<List<String>> query(Phone p, String sql) async {
  final root = Platform.environment['BANK_STATE']!;
  final result = await Process.run('sqlite3', [
    '-readonly',
    '-batch',
    '-init',
    '/dev/null',
    '$root/${p.i}/shared-outing-v1.db',
    sql,
  ]);
  expect(result.exitCode, 0);
  return (result.stdout as String)
      .trim()
      .split('\n')
      .where((s) => s.isNotEmpty)
      .toList();
}

// Open another JVM while the admitted application is quiescent. No Stop,
// no interception of latest(), no edits to the database or connection.
Future<void> reopen(Phone p) async {
  final process = JVM();
  await process.start();
  try {
    final before = p.state;
    final data = await process.send(
      p.i,
      'p9',
      codec.encodeMethodCall(const MethodCall('latest')),
    );
    final read = codec.decodeEnvelope(data) as Map;
    final same =
        read['scope'] == before['scope'] && read['own'] == before['own'];
    final rows = await query(
      p,
      'SELECT scope FROM outings ORDER BY rowid DESC',
    );
    final index = rows.indexOf(before['scope']);
    final sameHint = read['hint'] != null && read['hint'] == before['hint'];
    note(
      'reopen ${p.label} rows=${rows.length} admittedRank=${index + 1} selectedAdmitted=$same sameHint=$sameHint active=${read["member"]} historical=${read["stored"] > 0}',
    );
    if (!same || !sameHint || read['member'] != true) {
      note('BLOCK latest afterBilateralSAS beforeRadio=1');
      throw StateError('wrong restored membership');
    }
    expect(read['stored'] > 0 && (read['directs'] as List).isEmpty, true);
  } finally {
    await process.p.stdin.close();
    await process.p.exitCode;
  }
}

Future<void> upgrade(WidgetTester tester, JVM j, List<Phone> phones) async {
  var [a, b, c] = phones;
  final clean = scenario.endsWith('Clean');
  final fresh =
      scenario.startsWith('b4New') ||
      scenario.startsWith('b4Lag') ||
      scenario == 'b4Done';
  final refuse = scenario == 'b4Refuse';
  const recent = 'SELECT hex(entry) FROM outings ORDER BY rowid DESC';
  String? other;
  final again = scenario == 'b4Again';
  final rejoin =
      scenario == 'b4Rejoin' ||
      scenario == 'b4Left' ||
      scenario == 'b4Interrupted';
  final limit = scenario.startsWith('b4Limit');
  final lag = scenario.startsWith('b4Lag');
  final trace = Milestones();
  j.phase = trace.mark;
  var stage = 'restore';
  final prior = <Phone, Map>{};
  final history = <Phone, List<String>>{};
  const inventory = 'SELECT hex(entry) FROM points';
  try {
    await real(tester, () async {
      for (final p in phones) {
        await p.o.restore();
        final row = prior[p] = p.state;
        expect(
          (row['scope'] == null) == clean &&
              !p.o.active &&
              p.o.directs.isEmpty &&
              p.o.participantNames.isEmpty,
          true,
        );
        if (!clean) {
          history[p] = await query(p, inventory);
          expect(history[p]!.isNotEmpty, true);
          p.step = 8;
        }
        expect(await p.o.requestPermission(), true);
      }
      final same = !clean && a.state['scope'] == b.state['scope'];
      note(
        'restore clean=$clean sameGroup=$same resume=${phones.map((p) => p.o.canResume ? 1 : 0).join()} permissions=3 live=0',
      );
      trace.report(stage);
      if (again) {
        expect(!same && !b.o.canResume, true);
        expect(
          (await query(
            b,
            'SELECT scope FROM outings ORDER BY rowid DESC',
          )).indexOf(a.state['scope']),
          1,
        );
        note('LIMIT priorRejoin49 latestMismatch=1 implicitResume=0');
        return;
      }
      if (phaseStopped(clean, scenario)) {
        expect(phones.every((p) => !p.o.canResume), true);
      }
      stage = 'pair';
      if (limit) {
        final full = phones.firstWhere((p) => p.i == 1);
        const size = 'SELECT count(*) FROM outings';
        const rows = 'SELECT hex(entry) FROM outings ORDER BY rowid';
        final archive = await query(full, rows);
        expect(archive.length, 20);
        if (scenario == 'b4LimitOwner') {
          await expectLater(
            a.start(SharedOutingStart.create),
            throwsA(
              isA<PlatformException>().having(
                (e) => e.code,
                'code',
                'SHARED_OUTING_START_FAILED',
              ),
            ),
          );
          expect(trace.calls.containsKey('B.startSharedOutingRadio'), false);
          note('LIMIT owner rows=20 startFailed=1 radio=0');
        } else {
          expect((await query(a, size)).single, '19');
          await a.start(SharedOutingStart.create);
          expect((await query(a, size)).single, '20');
          await join(a, b);
          await until(
            () => trace.calls.containsKey('B.receiveFailed'),
            'admission failure',
          );
          expect(
            trace.calls['A.approve'] == 1 &&
                trace.calls['B.approve'] == 1 &&
                !a.o.connected &&
                !b.o.connected,
            true,
          );
          note(
            'LIMIT owner19to20=1 guest20=1 receiveFailed=1 approvals=2 linked=0',
          );
        }
        expect((await query(full, rows)).join() == archive.join(), true);
        expect(
          (await query(full, inventory)).join() == history[full]!.join(),
          true,
        );
        return;
      }
      if (refuse) {
        final saved = await query(b, recent);
        expect(a.o.canResume && !b.o.canResume, true);
        await a.start(SharedOutingStart.resume);
        await join(a, b, refuse: true);
        await b.o.restore();
        expect(
          (await query(b, recent)).join() == saved.join() &&
              !b.o.canResume &&
              b.state['own'] == prior[b]!['own'] &&
              b.state['scope'] == prior[b]!['scope'],
          true,
        );
        note(
          'sasDeclined=1 newAdmission=0 journalUnchanged=1 implicitResume=0',
        );
        return;
      }
      if (rejoin) {
        if (scenario != 'b4Left') {
          expect(!same, true);
          other = (await query(b, recent)).first;
        }
        expect(
          a.o.canResume && b.o.canResume == (scenario == 'b4Interrupted'),
          true,
        );
        await a.start(SharedOutingStart.resume);
        expect(a.o.owns(prior[a]!['own']), true);
        await join(a, b);
        expect(
          !b.o.owns(prior[b]!['own']) && a.state['scope'] == b.state['scope'],
          true,
        );
      } else if (fresh) {
        await a.start(SharedOutingStart.create);
        if (lag) {
          await j.command(b.i, 'mode', 7 | 512);
          await a.o.invite();
          await until(() => a.o.room != null, 'owner code');
          await b.start(SharedOutingStart.join, a.o.room);
          await until(() => b.o.scans > 0, 'discover');
          await Future<void>.delayed(const Duration(milliseconds: 1500));
          note('lag preBroadcast dials=${j.dialed(b.i)}');
          expect(j.dialed(b.i), 0);
          await j.command(b.i, 'peersReady');
          await until(() => b.o.sas != null && a.o.sas != null, 'late peer');
          expect(a.o.sas == b.o.sas, true);
          await a.o.approve();
          expect(b.o.connected, false);
          await b.o.approve();
          await until(() => b.o.connected && a.o.connected, 'late admission');
        } else {
          await join(a, b);
        }
        for (final p in [a, b]) {
          if (!clean) {
            expect(
              !p.o.owns(prior[p]!['own']) &&
                  prior[p]!['scope'] != p.state['scope'],
              true,
            );
          }
        }
      } else {
        expect(same && a.o.canResume && b.o.canResume, true);
        await Future.wait([
          a.start(SharedOutingStart.resume),
          b.start(SharedOutingStart.resume),
        ]);
        await until(
          () => a.o.connected && b.o.connected,
          'private return',
          limit: 45000,
        );
        for (final p in [a, b]) {
          expect(
            p.o.owns(prior[p]!['own']) && p.o.sas == null && p.o.stored > 0,
            true,
          );
        }
        expect(
          !trace.times.keys.any(
            (k) => k.endsWith('.sas') || k.endsWith('.approve'),
          ),
          true,
        );
        if (j.created(b.i) > 0) (a, b) = (b, a);
        note('authenticatedResume pairIdentity=2 history=2 sas=0');
      }
      trace.report(stage);
      stage = 'pairLive';
      await matrix([a, b], stage);
    });
    if (again || limit || refuse) return;
    await markers(tester, [a, b]);
    await real(tester, () async {
      if (rejoin) {
        stage = 'reopen';
        await reopen(b);
        if (scenario == 'b4Rejoin') {
          final env = Platform.environment;
          final dest = '${env["BANK_COPY"]}-next';
          expect(
            (await Process.run('cp', [
              '-R',
              env['BANK_STATE']!,
              dest,
            ])).exitCode,
            0,
          );
        }
      }
      stage = 'third';
      trace.report('endPair');
      final guard = PairGuard(a, b);
      await join(a, c);
      await until(() => phones.every((p) => p.o.present == 2), 'third');
      guard.finish('third');
      trace.report(stage);
      stage = 'trio';
      await matrix(phones, 'first');
    });
    await markers(tester, phones);
    await real(tester, () async {
      await matrix(phones, 'changed');
      for (final p in history.keys) {
        final after = await query(p, inventory);
        expect(after.toSet().containsAll(history[p]!), true);
      }
      note(
        'priorPointsIntact=${history.length} roles=${a.label}${b.label}${c.label}',
      );
    });
    await markers(tester, phones);
    if (rejoin) {
      stage = 'stop';
      await real(tester, () async {
        final admitted = b.state;
        await b.o.stop();
        await b.o.restore();
        expect(
          !b.o.active &&
              !b.o.canResume &&
              b.o.directs.isEmpty &&
              b.state['scope'] == admitted['scope'] &&
              b.state['own'] == admitted['own'],
          true,
        );
        if (other != null) {
          final after = await query(b, recent);
          expect(after.length == 2 && after.last == other, true);
          note('otherOutingBytesIntact=1');
        }
        note('stop admittedLatest=1 canResume=0 live=0');
      });
    }
  } catch (_) {
    note('BLOCK stage=$stage');
    rethrow;
  } finally {
    trace.report(stage);
    j.phase = null;
  }
}

bool phaseStopped(bool clean, String name) =>
    clean || name == 'b4Done' || name.startsWith('b4Limit');
