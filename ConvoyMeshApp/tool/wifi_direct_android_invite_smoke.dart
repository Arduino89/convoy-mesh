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
    debugPrint('CONVOY_INVITE_ANDROID_PASS');
  } catch (error) {
    final category = error is WifiDirectInviteException
        ? error.failure.name
        : error.runtimeType;
    debugPrint('CONVOY_INVITE_ANDROID_FAIL $category');
  }
}
