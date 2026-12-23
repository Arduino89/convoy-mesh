import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/ledger/shared_outing_panel.dart';
import 'package:convoy_mesh/services/convoy_mesh_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('no implicit name from a device, BLE id or a malformed label', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ConvoyMeshService.instance;
    expect(await service.sharedNamePreference(), (name: null, visible: null));
    expect(service.myName, 'User');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('my_id'), isFalse);
    await prefs.setString('my_name', '  Lù 🥾  ');
    expect((await service.sharedNamePreference()).name, 'Lù 🥾');
    expect(service.myName, 'Lù 🥾');
    expect(service.isRunning, isFalse);
    await service.rememberSharedNameVisibility(false);
    expect(await service.sharedNamePreference(), (
      name: 'Lù 🥾',
      visible: false,
    ));
    expect(prefs.containsKey('my_id'), isFalse);
    expect(SharedOutingController.checkedName('🥾' * 10), '🥾' * 10);
    for (final name in ['', '\t', 'a\nb', 'x\u202ed', 'x\u2066', '🥾' * 11]) {
      expect(SharedOutingController.checkedName(name), isNull);
    }
  });

  testWidgets(
    'a user sees the proposed name and can suppress it independently of track rights',
    (tester) async {
      const visibility = Key('shared-name-visibility');
      SharedOutingChoice? choice;
      Future<void> open({
        SharedOutingStart? shortcut,
        bool? visible,
        bool withdrawal = false,
      }) async {
        choice = null;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    choice = await chooseOuting(
                      context,
                      canResume: !withdrawal,
                      canDeliverWithdrawal: withdrawal,
                      displayName: 'Lù 🥾',
                      nameVisible: visible,
                      shortcut: shortcut,
                    );
                  },
                  child: const Text('Opzioni'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Opzioni'));
        await tester.pumpAndSettle();
      }

      Future<void> choose(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await open(shortcut: SharedOutingStart.create);
      expect(find.text('Mostra “Lù 🥾” ai membri verificati'), findsOneWidget);
      await choose('Avvia');
      expect(choice?.displayName, 'Lù 🥾');
      expect(choice?.flags, 0);
      await open(shortcut: SharedOutingStart.join);
      await tester.enterText(find.byType(TextField), '42');
      await tester.tap(find.byKey(visibility));
      await tester.pumpAndSettle();
      await choose('Invia richiesta');
      expect(choice?.displayName, isNull);
      expect(choice?.room, '42');
      expect(choice?.flags, 0);

      for (final visible in <bool?>[null, false, true]) {
        await open(visible: visible);
        expect(
          tester.widget<SwitchListTile>(find.byKey(visibility)).value,
          visible ?? false,
        );
        await choose('Riprendi l’uscita condivisa');
        expect(choice?.displayName, visible == true ? 'Lù 🥾' : null);
      }
      await open(visible: true, withdrawal: true);
      expect(find.byKey(visibility), findsNothing);
      await choose('Consegna il ritiro del consenso');
      expect(choice?.mode, SharedOutingStart.resume);
      expect(choice?.displayName, isNull);
      await open(visible: true);
      await choose('Avvia uscita Outdoor');
      expect(choice?.mode, isNull);
      expect(choice?.displayName, isNull);
    },
  );
}
