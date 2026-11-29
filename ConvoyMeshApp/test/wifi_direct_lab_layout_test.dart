import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'wifi_direct_offline_lab_test.dart' show FakeWifiDirectPlatformBridge;

void main() {
  testWidgets('LAB actions and diagnostics fit a narrow screen at 200% text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final bridge = FakeWifiDirectPlatformBridge();
    final controller = WifiDirectLabController(platform: bridge);
    addTearDown(() async {
      controller.dispose();
      await bridge.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: WifiDirectLabPage(controller: controller, integratedMode: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(await controller.requestDiscovery(), isTrue);
    bridge.emit({
      'type': 'peers_updated',
      'peers': [
        {
          'peer_id': 'peer-01',
          'status': 'available',
          'declared_name': 'Partecipan',
        },
      ],
    });
    await tester.pumpAndSettle();

    final diagnostic = find.byKey(const Key('wfd_advanced_diagnostics'));
    await tester.ensureVisible(diagnostic);
    await tester.tap(diagnostic);
    await tester.pumpAndSettle();
    final connect = find.byKey(const Key('wfd_connect_peer-01'));
    final copy = find.byKey(const Key('wfd_copy_jsonl_button'));
    for (final action in [connect, copy]) {
      expect(action, findsOneWidget);
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
