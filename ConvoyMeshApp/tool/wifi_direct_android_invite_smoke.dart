import 'package:convoy_mesh/services/location_fusion_service.dart';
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
    final bridge = MethodChannelWifiDirectPlatformBridge();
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
    const activity = MethodChannel('convoy_mesh/system');
    if (await activity
            .invokeMethod<bool>('exerciseLabLease')
            .timeout(const Duration(seconds: 15)) !=
        true) {
      throw StateError('LAB lease fallback or restart failed');
    }
    debugPrint('CONVOY_LAB_ANDROID_LEASE_PASS');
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
  var requests = 0;
  var samples = 0;
  var providerFailed = false;
  Future<void> waitFor(Future<bool> Function() ready, String message) async {
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 25)) {
      if (providerFailed) throw StateError('GPS provider failed');
      if (await ready()) return;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw StateError(message);
  }

  final labEvents = MethodChannelWifiDirectPlatformBridge().events.listen(
    (_) {},
  );
  try {
    await waitFor(
      () async =>
          await activity.invokeMethod<bool>('hasLabEventSubscriber') == true,
      'LAB platform listener did not register',
    );
    await location.startPreview(
      privateLab: true,
      onLabProviderStarted: () => requests++,
      onLabProviderIssue: (issue) => providerFailed |= issue != null,
      onLabSample: (_, _, _) => samples++,
    );
    await waitFor(() async => samples > 0, 'Initial GPS sample missing');
    final before = await activity.invokeMethod<int>(
      'locationActivityGeneration',
    );
    final previous = samples;
    await activity.invokeMethod<bool>('recreateForGpsSmoke');
    await waitFor(
      () async =>
          (await activity.invokeMethod<int>('locationActivityGeneration')) !=
              before &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      'Cached-engine Activity did not reattach',
    );
    if (await activity.invokeMethod<bool>('hasLabEventSubscriber') != true) {
      throw StateError('Cached-engine LAB subscriber was lost');
    }
    debugPrint('CONVOY_LAB_ANDROID_EVENT_REATTACH_PASS');
    await waitFor(
      () async => requests == 2 && samples > previous,
      'GPS samples did not resume after Activity recreation',
    );
    debugPrint('CONVOY_GPS_ANDROID_REATTACH_PASS');
  } finally {
    await labEvents.cancel();
    await location.disposeService();
  }
}
