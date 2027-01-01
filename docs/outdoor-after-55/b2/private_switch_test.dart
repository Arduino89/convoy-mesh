// Same probe in B1 and B3. It tests operability without relying on title copy.
import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/pages/map_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Walk extends SharedOutingController {
  _Walk() : super(runtimePulse: () async {});
  @override
  bool get active => true;
  @override
  bool get privateMap => true;
}

void main() {
  for (final premium in [false, true]) {
    testWidgets('P9 online choice in both styles • premium=$premium', (
      t,
    ) async {
      final walk = _Walk();
      addTearDown(walk.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: premium
              ? buildConvoyTheme(DesignPresets.outdoorPremium)
              : null,
          home: MapPage(sharedOuting: walk),
        ),
      );
      await t.pump();
      final switches = t.widgetList<Switch>(find.byType(Switch)).toList();
      final state = switches.isEmpty
          ? 'absent'
          : switches.single.onChanged == null
          ? 'disabled'
          : switches.single.value
          ? 'ON'
          : 'OFF and enabled';
      expect(
        state,
        'OFF and enabled',
        reason: 'User must be able to opt in on this private map.',
      );
    });
  }
}
