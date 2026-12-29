import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/services/beta_diagnostics.dart';
import 'package:convoy_mesh/services/diagnostic_recorder.dart';

import 'bank.dart';
import 'field_test.dart' show query, real, join, Milestones, Start;

enum Stage { ok, full, ownerLost, before, after }

final baseline = Platform.environment['EXPECT'] == 'baseline';

// Count disposable fixture objects only. Never read or log key data.
int aliases() =>
    Directory('${Platform.environment['BANK_STATE']!}/0')
        .listSync()
        .where((f) => f.path.endsWith('.pk8'))
        .length;

void main() {
  testWidgets('B6 +54 startup discriminants', (tester) async {
    await real(tester, () async {
      const entries = 'SELECT hex(entry) FROM outings ORDER BY rowid';
      final groups = <String>{};
      late List<String> before;
      late String latest;
      final results = <bool>[];
      // Restarting the process after the first rejection preserves the SQL store.
      for (final cold in [false, true]) {
        final j = JVM();
        await j.start();
        try {
          final full = Phone(j, 0);
          if (!cold) {
            // Solo outings with default permissions, without SQL fixture inserts.
            for (var n = 0; n < 20; n++) {
              if (n == 19) expect((await query(full, entries)).length, 19);
              final result = await observe(full, Stage.ok);
              groups.add(result.group!);
            }
            expect(groups.length, 20);
            before = await query(full, entries);
            expect(before.length, 20);
            expect(await query(full, 'SELECT count(*) FROM points'), ['0']);
            latest = full.state['scope'] as String;
            expect(aliases(), 20);
            note('solo=20 distinctGroups=20 rows=20 points=0');
          } else {
            await full.o.restore();
            expect(full.state['scope'] == latest, true);
          }
          final initial = aliases();
          final result = await observe(full, Stage.full);
          results.add(result.explicit);
          expect((await query(full, entries)).join() == before.join(), true);
          note(
            'full cold=$cold extraIdentities=${aliases() - initial} explicit=${result.explicit} unchanged=true',
          );
          if (cold) {
            await observe(Phone(j, 1), Stage.ownerLost);
            final controls = Phone(j, 2);
            await observe(controls, Stage.before);
            await observe(controls, Stage.after);
            final excess = aliases() - 20;
            note('refusedCreates=2 extraIdentities=$excess');
            expect(
              excess,
              baseline ? 2 : 0,
              reason: 'extra identities on full create',
            );
            expect(results, [!baseline, !baseline]);
            // Reuse the B4 full-guest path on the same store. Only the
            // initial start may succeed. A new scope still cannot be inserted.
            expect(scenario, 'b4LimitGuest');
            final host = Phone(j, 2), guest = Phone(j, 0);
            final trace = Milestones();
            j.phase = trace.mark;
            j.radioCall = null;
            try {
              await host.start(SharedOutingStart.create);
              await join(host, guest);
              await until(
                () => trace.calls.containsKey('A.receiveFailed'),
                'refusal',
              );
              expect(trace.calls['A.approve'], 1);
              expect(trace.calls['C.approve'], 1);
              expect(host.o.connected || guest.o.connected, false);
              expect(
                (await query(guest, entries)).join() == before.join(),
                true,
              );
              note(
                'guest=20 approvals=2 receiveFailed=1 linked=0 unchanged=true',
              );
            } finally {
              await guest.o.stop();
              await host.o.stop();
            }
          }
        } finally {
          await j.p.stdin.close();
          expect(await j.p.exitCode, 0);
        }
      }
    });
  });
}

Future<({String? group, bool explicit})> observe(Phone p, Stage stage) async {
  final dir = Directory.systemTemp.createTempSync();
  final beta = BetaDiagnostics(
    p9Only: true,
    validatedInternet: () async => false,
    send: (_, _) async => throw StateError('offline'),
  );
  final manual = DiagnosticRecorder.forTest();
  final d = P9Diagnostics(beta, manual);
  final outing = SharedOutingController(
    channel: MethodChannel('p9${p.i}'),
    platform: Radio(MethodChannel('radio${p.i}'), p.jvm.events['e${p.i}']!),
    runtimePulse: () async {},
    diagnostics: d,
  );
  final ledger = <String>[], radio = <String>[];
  p.jvm.phase = (_, m) => ledger.add(m);
  p.jvm.radioCall = (_, c) => radio.add(c.method);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // Only the environment and app-wrapper boundaries are fixtures. Dart
  // requestPermission/start/stop and Kotlin bridge + SQL are the real ones.
  messenger.setMockMessageHandler('radio${p.i}', (b) async {
    if (codec.decodeMethodCall(b!).method == 'requestRequiredPermission') {
      return codec.encodeSuccessEnvelope({
        'sdkInt': 37,
        'requiredRuntimePermissionGranted': true,
        'wifiDirectFeatureSupported': true,
        'wifiP2pServiceAvailable': true,
        'wifiEnabled': true,
        'p2pStateEnabled': true,
        'locationServiceEnabled': true,
        'fineLocationPermissionGranted': true,
        'nearbyWifiPermissionGranted': true,
      });
    }
    return p.jvm.inspect(p.i, 'radio', b);
  });
  try {
    await beta.initialize(directory: dir);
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
    var explicit = false;
    outing.beginDiagnostics();
    d.mark('intent', 'create');
    d.mark('locationPermission', 'call');
    d.mark('locationPermission', 'accepted');
    expect(await outing.requestPermission(), true);
    // Model main.dart immediately before shared.start, during the bridge
    // and after the awaiting caller regains control. No actual FGS or GPS.
    if (stage == Stage.before) {
      outing.failedStartup();
    } else {
      try {
        await outing.start(SharedOutingStart.create, 0);
        expect(stage == Stage.ok || stage == Stage.after, true);
        expect(outing.active, true);
        if (stage == Stage.after) outing.failedStartup();
      } on PlatformException catch (e) {
        expect(stage == Stage.full || stage == Stage.ownerLost, true);
        expect(e.code, 'SHARED_OUTING_START_FAILED');
        explicit = e.details == 'JOURNAL_FULL';
        expect(e.message == null, true);
        expect(e.details == null || stage == Stage.full && explicit, true);
        expect(outing.active, false);
        outing.failedStartup();
      }
    }
    await outing.stop();
    expect(outing.active, false);
    expect(outing.radioReleased, true);
    expect(radio, isEmpty);
    expect(ledger, stage == Stage.before ? isEmpty : ['start', 'finish']);
    await beta.flush();
    final data = await beta.exportJsonl();
    final props = LineSplitter.split(data)
        .map(jsonDecode)
        .singleWhere((r) => r['event'] == 'cm_diag_p9_window')['properties'];
    final trace = props['radio_trace_v2'] as List;
    expect(
      trace.singleWhere((r) => r[3] == 'environment' && r[4] == 'received')[5],
      255,
    );
    expect(trace.map((r) => '${r[3]}/${r[4]}').toList(), [
      'intent/create',
      'locationPermission/call',
      'locationPermission/accepted',
      'environment/call',
      'androidApi/received',
      'environment/received',
      if (stage != Stage.before) 'mode/create',
      if (stage != Stage.ok) 'startError/received',
      'stop/received',
    ]);
    final id = props['group_corr_id'] as String?;
    final group = id != null;
    expect(group, stage == Stage.ok || stage == Stage.after);
    if (stage != Stage.ok) {
      note(
        '${stage.name} env=255 mode=${stage != Stage.before} error=${stage != Stage.ok} group=$group radio=0',
      );
    }
    return (group: id, explicit: explicit);
  } finally {
    await outing.stop();
    outing.dispose();
    await beta.revoke();
    beta.dispose();
    manual.dispose();
    dir.deleteSync(recursive: true);
  }
}
