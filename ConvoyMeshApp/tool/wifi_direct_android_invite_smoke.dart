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
    debugPrint('CONVOY_INVITE_ANDROID_PASS');
  } catch (error) {
    final category = error is WifiDirectInviteException
        ? error.failure.name
        : error.runtimeType;
    debugPrint('CONVOY_INVITE_ANDROID_FAIL $category');
  }
}
