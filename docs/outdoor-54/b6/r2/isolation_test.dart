import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';

import 'bank.dart';
import 'field_test.dart' show real, query;
import 'controller_test.dart' show entries, points, identities, root;

const create = SharedOutingStart.create;
const resume = SharedOutingStart.resume;
final which = Platform.environment['R2_CASE']!;

bool cleanRefusal(Map p) {
  final marks = (p['radio_trace_v2'] as List? ?? const [])
      .whereType<List>()
      .where((m) => ['mode', 'startError', 'stop'].contains(m[3]));
  return marks.map((m) => m[3]).join(',') == 'mode,startError,stop' &&
      marks.first[4] == 'create' &&
      p['start'] == 1 &&
      p['startError'] == 1 &&
      p['stop'] == 1 &&
      ![
        'group_corr_id',
        'stored',
        'verified',
        'projected',
        'vertices',
        'viewError',
      ].any(p.containsKey);
}

// Observe a real, opt-in local P9 window, including any erroneous old scope.
// The sender is a trap. No network or phone is used.
void main() {
  testWidgets('R2 $which', (tester) async {
    final clock = Zone.current;
    final j = JVM();
    final manual = DiagnosticRecorder.forTest();
    var sends = 0;
    final beta = BetaDiagnostics(
      p9Only: true,
      validatedInternet: () async => false,
      send: (_, _) async {
        sends++;
        throw StateError('offline');
      },
    );
    final d = P9Diagnostics(beta, manual);
    late Phone guest;
    late SharedOutingController c;
    final periodic = <Timer>[];
    final calls = <String>[];
    late final Completer<void> got, release, first;
    var disposed = false, listenerStop = false;
    var oldErrorReachedCaller = false, bAlive = false;
    final cancel = which == 'cancel';
    final lateError = which == 'late-error';
    final lateReply = which == 'late-success';
    final view = which == 'view';
    final duringApply = which == 'stop' || which == 'dispose';
    final dbFailure = lateReply;
    int live() => periodic.where((t) => t.isActive).length;
    // Keep SQL, JVM and actual MethodChannel futures on real time. Move only
    // the controller's 15-second periodic timer onto Flutter's virtual clock.
    Future<void> timed(Future<void> Function() body) => runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, duration, fn) {
          if (duration != const Duration(seconds: 15)) {
            return parent.createPeriodicTimer(zone, duration, fn);
          }
          final timer = clock.createPeriodicTimer(
            duration,
            zone.bindUnaryCallback(fn),
          );
          periodic.add(timer);
          return timer;
        },
      ),
    );
    final binding =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Future<void> setup() async {
      got = Completer<void>();
      release = Completer<void>();
      first = Completer<void>();
      await j.start();
      guest = Phone(j, 0, diag: d);
      c = guest.o;
      await beta.initialize(directory: Directory('$root/diag')..createSync());
      expect(
        beta.enable(
          'bench',
          upload: true,
          p9Counters: true,
          p9Eu: true,
          radioAlias: 'Test West',
        ),
        true,
      );
      await c.restore();
      expect(c.canResume && c.stored > 0, true);
      expect((await query(guest, entries)).length, 20);
      expect(identities(), 20);
      binding.setMockMessageHandler('p90', (data) async {
        final call = codec.decodeMethodCall(data!);
        calls.add(call.method);
        final held =
            !got.isCompleted &&
            ((view && call.method == 'view') ||
                ((cancel || lateError || lateReply) && call.method == 'start'));
        final result = await j.inspect(0, 'p9', data);
        if (held) {
          got.complete();
          await release.future;
          if (view) {
            return codec.encodeErrorEnvelope(code: 'SHARED_OUTING_VIEW_FAILED');
          }
        }
        if (call.method == 'finish' && !first.isCompleted) first.complete();
        return result;
      });
    }

    Future<void> refuse() async {
      try {
        await c.start(create, 0);
        fail('missing rejection');
      } on PlatformException catch (e) {
        expect(e.code, 'SHARED_OUTING_START_FAILED');
        expect(e.details == (dbFailure ? null : 'JOURNAL_FULL'), true);
        c.failedStartup(); // wrapper calls it after the controller's own cleanup
        await c.stop();
      }
    }

    Future<List<Map>> windows() async {
      await beta.flush();
      final events = LineSplitter.split(await beta.exportJsonl())
          .map(jsonDecode)
          .where((e) => e['event'] != null)
          .toList();
      final result = events
          .where((e) => e['event'] == 'cm_diag_p9_window')
          .map((e) => e['properties'] as Map)
          .toList();
      for (final p in result.where((p) => p.containsKey('startError'))) {
        if (p.containsKey('group_corr_id')) continue; // report explicitly below
        expect(
          events
              .where((e) => e['properties']['session_id'] == p['session_id'])
              .any(
                (e) => (e['properties'] as Map).containsKey('group_corr_id'),
              ),
          false,
        );
      }
      return result;
    }

    await real(tester, setup);
    try {
      await real(
        tester,
        () => timed(() async {
          if (duringApply) {
            Future<void>? stopping;
            c.addListener(() {
              if (listenerStop || c.displayName == null) return;
              listenerStop = true;
              if (which == 'dispose') {
                // ChangeNotifier prohibits dispose inside its synchronous dispatch.
                scheduleMicrotask(() {
                  disposed = true;
                  c.dispose();
                });
              } else {
                stopping = c.stop();
              }
            });
            await c.start(resume, 0, displayName: 'Test');
            expect(listenerStop, true);
            await (stopping ?? first.future).timeout(
              const Duration(seconds: 5),
            );
            await Future<void>.delayed(Duration.zero);
            expect(c.active, false);
          } else if (view) {
            c.setProjectionVisible(true);
            await got.future.timeout(const Duration(seconds: 5));
            c.beginDiagnostics();
            final refused = refuse();
            release.complete();
            await refused;
          } else {
            final a = c
                .start(lateError || cancel ? create : resume, 0)
                .catchError((Object error) async {
                  oldErrorReachedCaller = true;
                  c.failedStartup();
                  await c.stop();
                });
            await got.future.timeout(const Duration(seconds: 5));
            final closing = c.stop();
            if (dbFailure) File('$root/read-armed').createSync();
            final b = lateError || cancel
                ? c.start(resume, 0, displayName: 'Test')
                : refuse();
            final again = cancel ? c.stop() : Future<void>.value();
            release.complete();
            await Future.wait([a, closing, b, again]);
            if (dbFailure) expect(File('$root/read-fired').existsSync(), true);
            bAlive =
                c.active &&
                c.displayName != null &&
                guest.state['member'] == true;
          }
        }),
      );
      final aliveBefore = live();
      final listening = j.events['e0']!.hasListener;
      await tester.pump(const Duration(seconds: 15));
      final pulse = guest.pulses;
      await real(tester, () async {
        if (which == 'stop') {
          final rows = await query(guest, entries),
              oldPoints = await query(guest, points);
          await refuse();
          expect((await query(guest, entries)).join() == rows.join(), true);
          expect((await query(guest, points)).join() == oldPoints.join(), true);
        }
        if (lateError) await c.stop();
        final events = await windows();
        final rejected = events
            .where((p) => p.containsKey('startError'))
            .toList();
        final oldScope = rejected.any((p) => p.containsKey('group_corr_id'));
        final oldCounts = rejected.any(
          (p) => [
            'stored',
            'verified',
            'projected',
            'vertices',
          ].any(p.containsKey),
        );
        final staleView = rejected.any((p) => p.containsKey('viewError'));
        final starts = events.where((p) => p['start'] == 1).length;
        final stops = events.where((p) => p['stop'] == 1).length;
        final isolated = cancel
            ? calls.where((m) => m == 'start').length == 1 &&
                  c.canResume &&
                  rejected.isEmpty &&
                  !oldErrorReachedCaller
            : lateError
            ? bAlive &&
                  !oldErrorReachedCaller &&
                  rejected.isEmpty &&
                  calls.where((m) => m == 'start').length == 2 &&
                  events.where((p) => p.containsKey('group_corr_id')).length ==
                      2
            : which == 'dispose'
            ? rejected.isEmpty
            : rejected.length == 1 && cleanRefusal(rejected.single);
        final expectedAttempts = cancel || view || which == 'dispose' ? 1 : 2;
        final sessions = events.map((p) => p['session_id']).toSet();
        final split =
            sessions.length == expectedAttempts &&
            !sessions.contains(null) &&
            events.length == expectedAttempts + (lateError ? 1 : 0) &&
            (!lateError ||
                (events.first['session_id'] != events[1]['session_id'] &&
                    !events.first.containsKey('group_corr_id') &&
                    events[1]['session_id'] == events.last['session_id']));
        note(
          'R2 $which timersAt15=$aliveBefore pulses=$pulse listening=$listening '
          'starts=$starts stops=$stops errors=${rejected.length} sessions=${sessions.length} windows=${events.length} '
          'tagged=$oldScope oldCounts=$oldCounts staleView=$staleView '
          'nativeStarts=${calls.where((m) => m == "start").length} resumable=${c.canResume} AerrorEscaped=$oldErrorReachedCaller Bactive=$bAlive',
        );
        expect(
          sends == 0 && !beta.requestMayHaveBeenSent && identities() == 20,
          true,
        );
        expect(
          isolated &&
              split &&
              aliveBefore == (lateError ? 1 : 0) &&
              pulse == (lateError ? 1 : 0) &&
              (!duringApply || !listening) &&
              starts == expectedAttempts &&
              stops == expectedAttempts &&
              !c.active &&
              live() == 0 &&
              c.radioReleased,
          true,
          reason: 'R2 $which isolation',
        );
      });
    } finally {
      if (!release.isCompleted) release.complete();
      for (final timer in periodic) {
        timer.cancel();
      }
      await real(tester, () async {
        await c.stop();
        if (!disposed) c.dispose();
        await j.p.stdin.close();
        expect(await j.p.exitCode, 0);
        await beta.flush();
        beta.dispose();
        manual.dispose();
      });
    }
  });
}
