import 'dart:typed_data' show Int64List;

import 'package:convoy_mesh/ledger/outing_archive.dart';
import 'package:convoy_mesh/ledger/outing_ledger.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:convoy_mesh/services/background_runtime_service.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_pairing.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_group_onboarding.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_transport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// Built only in the isolated Android smoke checkout.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  try {
    Future<void> waitForArchive(OutingArchive archive) async {
      final timeout = Stopwatch()..start();
      while (archive.saving && timeout.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (archive.failed || archive.saving) {
        throw StateError('Archive commit failed');
      }
    }

    final archived = await OutingArchive.restore(() {});
    if (archived == null) {
      final start = DateTime.utc(2026, 1, 1);
      final ledger = OutingLedger(start);
      final archive = OutingArchive.start(ledger, () {});
      for (final second in [5, 10, 55]) {
        if (!ledger.appendAccepted(
          measuredAt: start.add(Duration(seconds: second)),
          latitude: 0.00001,
          longitude: 0.00002,
          accuracyM: 4,
          segment: 1,
        )) {
          throw StateError('Synthetic archive point refused');
        }
        archive.append(ledger.latest!);
      }
      await waitForArchive(archive);
      await _sharedOutingCommit();
      debugPrint('CONVOY_OUTING_ANDROID_COMMITTED');
      return;
    }
    final rows = archived.ledger.segments;
    if (archived.ledger.count != 3 ||
        rows.length != 2 ||
        rows.first.length != 2 ||
        rows.last.single.lonE7 != 200 ||
        rows.last.single.key.pointId != 3) {
      throw StateError('Archive restore failed');
    }
    debugPrint('CONVOY_OUTING_ANDROID_RESTORED');
    await _sharedOutingRestore();
    final nextLedger = OutingLedger(DateTime.utc(2026, 1, 2));
    final nextArchive = OutingArchive.start(nextLedger, () {});
    await waitForArchive(nextArchive);
    archived.archive.clear();
    await waitForArchive(archived.archive);
    const journal = MethodChannel('convoy_mesh/outing_archive');
    Future<int?> retry(int sequence, String operation) =>
        journal.invokeMethod<int>('append', {
          'scope': 1,
          'sequence': sequence,
          'data': Uint8List.fromList(operation.codeUnits),
        });
    if (await retry(4, '[0]') != 4) {
      throw StateError('Committed receipt not recovered');
    }
    for (final (sequence, data) in [(4, '[1]'), (6, '[0]')]) {
      try {
        await retry(sequence, data);
        throw StateError('Journal accepted conflict or gap');
      } on PlatformException catch (error) {
        if (error.code != 'OUTING_ARCHIVE_UNAVAILABLE') rethrow;
      }
    }
    if (await retry(5, '[0]') != 5) {
      throw StateError('Duplicate retry inserted a row');
    }
    debugPrint('CONVOY_OUTING_ANDROID_RECEIPT_PASS');
    final latest = await OutingArchive.restore(() {});
    if (latest?.ledger.outingId != nextLedger.outingId ||
        latest?.ledger.count != 0) {
      throw StateError('Archive commits crossed outing scopes');
    }
    debugPrint('CONVOY_OUTING_ANDROID_SCOPE_PASS');
    final bridge = MethodChannelWifiDirectPlatformBridge(
      methodChannel: const MethodChannel('convoy_mesh/smoke_invite'),
    );
    Future<WifiDirectGroupOnboarding> peer(
      String session,
      bool organizer,
    ) async {
      final key = await bridge.createInviteKey(session, '1');
      return WifiDirectGroupOnboarding(
        organizer: organizer,
        room: '07',
        publicKey: key,
        derive: (remote) => bridge.deriveInviteKey(session, '1', remote),
      );
    }

    final organizer = await peer('organizer', true);
    final joiner = await peer('joiner', false);
    final hostReveal = (await organizer.receive(joiner.hello))!;
    final joinerReveal = (await joiner.receive(organizer.hello))!;
    await Future.wait([
      organizer.receive(joinerReveal),
      joiner.receive(hostReveal),
    ]);
    if (organizer.verification == null ||
        organizer.verification != joiner.verification) {
      throw StateError('Comparison mismatch');
    }
    await organizer.receive(joiner.approve()!);
    if (organizer.approvedSecret != null || joiner.approvedSecret != null) {
      throw StateError('One-sided approval');
    }
    await joiner.receive(organizer.approve()!);
    if (organizer.approvedSecret == null ||
        organizer.approvedSecret != joiner.approvedSecret) {
      throw StateError('Transport key mismatch');
    }
    try {
      await bridge.createInviteKey('inactive', '2');
      throw StateError('Inactive session accepted');
    } on PlatformException catch (error) {
      if (error.code != 'WIFI_DIRECT_LAB_NATIVE') rethrow;
    }
    final hostProof = WifiDirectLabPairing(
      organizer.approvedSecret!,
      owner: true,
      localNode: 'node-00000001',
    );
    final clientProof = WifiDirectLabPairing(
      joiner.approvedSecret!,
      owner: false,
      localNode: 'node-00000002',
    );
    final hostReply = hostProof.receive(clientProof.hello).reply!;
    final clientReply = clientProof.receive(hostProof.hello).reply!;
    hostProof.receive(clientReply);
    clientProof.receive(hostReply);
    final envelope = await bridge.labAead(
      'joiner',
      clientProof.deriveAeadKey(outgoing: true),
      Uint8List.fromList([0x34, 1]),
      encrypt: true,
    );
    final clear = await bridge.labAead(
      'organizer',
      hostProof.deriveAeadKey(outgoing: false),
      envelope,
      encrypt: false,
    );
    if (clear.length != 2 || clear[0] != 0x34 || clear[1] != 1) {
      throw StateError('AEAD roundtrip failed');
    }
    final altered = Uint8List.fromList(envelope);
    altered[altered.length - 1] ^= 1;
    try {
      await bridge.labAead(
        'organizer',
        hostProof.deriveAeadKey(outgoing: false),
        altered,
        encrypt: false,
      );
      throw StateError('Altered ciphertext accepted');
    } on PlatformException catch (error) {
      if (error.code != 'LAB_AEAD_REJECTED') rethrow;
    }
    await bridge.stopAll(sessionId: 'joiner');
    try {
      await bridge.labAead(
        'joiner',
        clientProof.deriveAeadKey(outgoing: true),
        Uint8List.fromList([0x34, 1]),
        encrypt: true,
      );
      throw StateError('Inactive AEAD session accepted');
    } on PlatformException catch (error) {
      if (error.code != 'LAB_AEAD_REJECTED') rethrow;
    }
    debugPrint('CONVOY_GPS_ANDROID_START');
    await _checkGpsReattach();
    debugPrint('CONVOY_INVITE_ANDROID_PASS');
  } catch (error) {
    final category = error is WifiDirectInviteException
        ? error.failure.name
        : error.runtimeType;
    debugPrint('CONVOY_INVITE_ANDROID_FAIL $category');
  }
}

Future<void> _checkGpsReattach() async {
  final location = LocationFusionService.instance;
  const activity = MethodChannel('convoy_mesh/system');
  const smoke = MethodChannel('convoy_mesh/smoke');
  const beforeDetach = 'smoke-before-detach';
  const afterAttach = 'smoke-after-attach';
  var requests = 0;
  var samples = 0;
  int? samplesAtReattach;
  var providerFailed = false;
  // Keep the failure reason observable without logging coordinates or exceptions.
  final elapsed = Stopwatch()..start();
  void trace(String stage) => debugPrint(
    'CONVOY_GPS_ANDROID_STEP $stage ms=${elapsed.elapsedMilliseconds} '
    'lifecycle=${WidgetsBinding.instance.lifecycleState?.name} '
    'requests=$requests samples=$samples baseline=$samplesAtReattach '
    'providerFailed=$providerFailed',
  );
  Future<void> waitFor(Future<bool> Function() ready, String message) async {
    trace('waiting: $message');
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 25)) {
      if (providerFailed) {
        trace('provider error: $message');
        throw StateError('GPS provider failed');
      }
      if (await ready()) {
        trace('satisfied');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    trace('timeout: $message');
    throw StateError(message);
  }

  final bridge = MethodChannelWifiDirectPlatformBridge();
  final events = <Map<String, Object?>>[];
  final labEvents = bridge.events.listen(events.add);
  bool ended(String session, String reason) => events.any(
    (event) =>
        event['session_id'] == session &&
        event['type'] == 'p2p_disconnected' &&
        event['reason'] == reason &&
        event['session_ended'] == true,
  );
  Future<bool> leaseActive() async =>
      await smoke.invokeMethod<bool>('labLeaseActive') == true;
  try {
    await waitFor(
      () async =>
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      'Initial Activity did not resume',
    );
    if (!await bridge.startBackgroundLab(beforeDetach) ||
        !await leaseActive()) {
      throw StateError('Initial LAB lease did not start');
    }
    trace('starting preview');
    await location.startPreview(
      privateLab: true,
      onLabProviderStarted: () {
        if (++requests == 2) samplesAtReattach = samples;
      },
      onLabProviderIssue: (issue) => providerFailed |= issue != null,
      onLabSample: (_) => samples++,
    );
    await waitFor(() async => samples > 0, 'Initial GPS sample missing');
    final before = await activity.invokeMethod<int>(
      'locationActivityGeneration',
    );
    trace('recreate requested');
    await smoke.invokeMethod<bool>('recreate');
    await waitFor(
      () async =>
          (await activity.invokeMethod<int>('locationActivityGeneration')) !=
              before &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      'Cached-engine Activity did not reattach',
    );
    await waitFor(
      () async =>
          requests == 2 &&
          samplesAtReattach != null &&
          samples > samplesAtReattach!,
      'GPS samples did not resume after Activity recreation',
    );
    debugPrint('CONVOY_GPS_ANDROID_REATTACH_PASS');
    await location.disposeService();
    await waitFor(
      () async =>
          ended(beforeDetach, 'activity_detached') && !await leaseActive(),
      'The original LAB did not report detach and release its lease',
    );
    await bridge.stopAll(sessionId: beforeDetach);
    if (!await bridge.startBackgroundLab(afterAttach) || !await leaseActive()) {
      throw StateError('LAB lease did not restart on the attached Activity');
    }
    await smoke.invokeMethod<bool>('stopFromNotification', {
      'sessionId': afterAttach,
    });
    await waitFor(
      () async =>
          events.any(
            (event) =>
                event['type'] == 'notification_stop_requested' &&
                event['session_id'] == afterAttach,
          ) &&
          ended(afterAttach, 'notification_stop') &&
          !await leaseActive(),
      'The original listener did not receive Stop and fallback for the new LAB',
    );
    debugPrint('CONVOY_LAB_ANDROID_EVENT_REATTACH_PASS');
    debugPrint('CONVOY_LAB_ANDROID_LEASE_PASS');
  } finally {
    await labEvents.cancel();
    await location.disposeService();
  }
}

const _sharedOuting = MethodChannel('convoy_mesh/shared_outing');

Future<void> _startSharedSmokeRuntime(BackgroundRuntimeService runtime) async {
  final clock = Stopwatch()..start();
  while (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed &&
      clock.elapsed < const Duration(seconds: 10)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  await runtime.start();
  if (!runtime.isRunning) throw StateError('Shared foreground owner missing');
}

Future<void> _sharedOutingCommit() async {
  final runtime = BackgroundRuntimeService.instance;
  const generation = 'synthetic-smoke';
  Future<Map<String, Object?>?> start() =>
      _sharedOuting.invokeMapMethod<String, Object?>('start', {
        'generation': generation,
        'mode': 'create',
        'flags': 3,
      });
  try {
    await start();
    throw StateError('Shared outing accepted a missing foreground owner');
  } on PlatformException catch (error) {
    if (error.code != 'SHARED_OUTING_START_FAILED') rethrow;
  }
  await _startSharedSmokeRuntime(runtime);
  final initial = await start();
  if (initial?['member'] != true || initial?['members'] != 1) {
    throw StateError('Shared genesis unavailable');
  }

  for (var i = 0; i < 35; i++) {
    final result = await _sharedOuting
        .invokeMapMethod<String, Object?>('capture', {
          'generation': generation,
          'segment': 1,
          'sourceId': i + (i >= 12 ? 2 : 1),
          'time': 100000 + (i >= 34 ? i + 8 : i) * 5000,
          'latitude': i,
          'longitude': i * 2,
          'accuracy': 40,
        });
    if (result?['stored'] != i + 1) throw StateError('Lost synthetic point');
  }
  debugPrint('CONVOY_SHARED_ANDROID_COMMITTED');
}

Future<void> _sharedOutingRestore() async {
  final state = await _sharedOuting.invokeMapMethod<String, Object?>('latest');
  if (state?['member'] != true || state?['stored'] != 35) {
    throw StateError(
      'Shared authority or committed points missing after restart',
    );
  }
  final geometry = await _sharedOuting.invokeMethod<Int64List>('view', {
    'author': state!['own'],
  });
  if (geometry == null ||
      geometry.length != 105 ||
      geometry[2] != 0 ||
      geometry[5] != 1 ||
      geometry[38] != 0 ||
      geometry[41] != 1 ||
      geometry[103] != 68 ||
      geometry[104] != 0) {
    throw StateError('Shared archive projection bridged a synthetic gap');
  }
  debugPrint('CONVOY_SHARED_ANDROID_RESTORED');

  final runtime = BackgroundRuntimeService.instance;
  await _startSharedSmokeRuntime(runtime);
  const generation = 'synthetic-withdrawal';
  final args = {'generation': generation};
  try {
    await _sharedOuting.invokeMapMethod<String, Object?>('start', {
      ...args,
      'mode': 'resume',
      'flags': 0,
    });
    final withdrawn = await _sharedOuting.invokeMapMethod<String, Object?>(
      'withdraw',
      args,
    );
    if (withdrawn?['withdrawalPending'] != true ||
        withdrawn?['member'] != false) {
      throw StateError('Isolated withdrawal was not recorded');
    }
    await _sharedOuting.invokeMapMethod<String, Object?>('finish', args);
    final restored = await _sharedOuting.invokeMapMethod<String, Object?>(
      'latest',
    );
    final hidden = await _sharedOuting.invokeMethod<Int64List>('view', {
      'author': restored?['own'],
    });
    if (restored?['withdrawalPending'] != true ||
        restored?['member'] != false ||
        restored?['stored'] != 35 ||
        hidden == null ||
        hidden.isNotEmpty) {
      throw StateError('Withdrawal journal or scope could not be restored');
    }
    debugPrint('CONVOY_SHARED_ANDROID_WITHDRAWAL_PASS');
  } finally {
    await _sharedOuting.invokeMapMethod<String, Object?>('finish', args);
    await runtime.stop();
  }
}
