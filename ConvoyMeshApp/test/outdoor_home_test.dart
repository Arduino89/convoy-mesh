import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/main.dart';
import 'package:convoy_mesh/services/convoy_mesh_service.dart';
import 'package:convoy_mesh/services/diagnostic_capture_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const build = String.fromEnvironment('HOME_BUILD', defaultValue: '49');
  const directory = String.fromEnvironment('HOME_PNG');
  testWidgets(
    'Outdoor $build • idle, shortcuts, consent, permission, legacy and Test log',
    (tester) async {
      await tester.runAsync(() async {
        for (final entry in {
          'Manrope': [400, 600, 800],
          'Fraunces': [500, 700],
          'JetBrainsMono': [500, 700],
        }.entries) {
          final loader = FontLoader(entry.key);
          for (final w in entry.value) {
            loader.addFont(rootBundle.load('assets/fonts/${entry.key}-$w.ttf'));
          }
          await loader.load();
        }
        final sdk = Platform.environment['FLUTTER_ROOT'];
        if (sdk != null) {
          final roboto = FontLoader('Roboto');
          for (final face in ['Regular', 'Medium', 'Bold']) {
            final bytes = await File(
              '$sdk/bin/cache/artifacts/material_fonts/Roboto-$face.ttf',
            ).readAsBytes();
            roboto.addFont(Future.value(ByteData.sublistView(bytes)));
          }
          await roboto.load();
        }
        final icons = FontLoader('MaterialIcons');
        icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
        await icons.load();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.padding = FakeViewPadding(top: 24, bottom: 16);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'my_name': 'Lù 2'});
      PackageInfo.setMockInitialValues(
        appName: 'Convoy',
        packageName: 'example',
        version: '0.7.7-outdoor',
        buildNumber: build,
        buildSignature: '',
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const permissions = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const system = MethodChannel('convoy_mesh/system');
      messenger.setMockMethodCallHandler(
        system,
        (call) async =>
            call.method == 'getDeviceCapabilities' ? {'sdkInt': 35} : null,
      );
      final requests = <List<Object?>>[];
      messenger.setMockMethodCallHandler(permissions, (call) async {
        if (call.method != 'requestPermissions') return 0;
        requests.add(List<Object?>.of(call.arguments as List));
        return {for (final value in call.arguments as List) value: 0};
      });
      Timer? bridgeTimer;
      runZoned(
        () => DiagnosticCaptureBridge.instance.attach(),
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, duration, callback) {
            bridgeTimer = parent.createPeriodicTimer(zone, duration, callback);
            return bridgeTimer!;
          },
        ),
      );
      try {
        final key = GlobalKey();
        Future<void> capture(String label) async {
          if (directory.isEmpty) return;
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$directory/$label-$build.png',
            ).writeAsBytes(png!.buffer.asUint8List());
            image.dispose();
          });
        }

        Future<void> tap(String label) async {
          await tester.tap(find.text(label).hitTestable().first);
          await tester.pumpAndSettle();
        }

        for (final premium in [true, false]) {
          tester.view.physicalSize = const Size(320, 640);
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: premium
                    ? buildConvoyTheme(DesignPresets.outdoorPremium)
                    : ThemeData(
                        colorScheme: ColorScheme.fromSeed(
                          seedColor: Colors.blueGrey,
                        ),
                        useMaterial3: true,
                      ),
                home: const AppShell(
                  wifiDirectIntegrated: true,
                  sharedOuting: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final style = premium ? 'segnavia' : 'classic';
          for (final width in [390, 320]) {
            tester.view.physicalSize = Size(
              width.toDouble(),
              width == 320 ? 640 : 844,
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await capture('$style-$width');
            if (build == '46') continue;
            for (final label in [
              'Crea gruppo Wi-Fi',
              'Richiedi ingresso',
              'Attiva Vicini Bluetooth',
            ]) {
              expect(find.text(label).hitTestable(), findsOneWidget);
            }
            expect(find.textContaining('0.7.7-outdoor'), findsNothing);
          }
          if (build == '46') {
            await tester.pumpWidget(const SizedBox.shrink());
            continue;
          }
          expect(requests.expand((v) => v).every((p) => p == 5), isTrue);
          expect(ConvoyMeshService.instance.myName, 'Lù 2');
          expect((await SharedPreferences.getInstance()).containsKey('my_id'), isFalse);
          await tap('Crea gruppo Wi-Fi');
          expect(find.text('Mostra “Lù 2” ai membri verificati'), findsOneWidget);
          expect(find.text('Uscita condivisa offline'), findsOneWidget);
          expect(find.byType(TextField), findsNothing);
          expect(
            tester
                .widget<CheckboxListTile>(find.byType(CheckboxListTile).first)
                .value,
            isFalse,
          );
          await capture('$style-create');
          await tap('Annulla');
          await tap('Richiedi ingresso');
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Invia richiesta'),
                )
                .onPressed,
            isNull,
          );
          await tester.enterText(find.byType(TextField), '12');
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Invia richiesta'),
                )
                .onPressed,
            isNotNull,
          );
          await capture('$style-join');
          await tap('Annulla');
          await tap('Avvia uscita');
          expect(find.text('Avvia uscita Outdoor'), findsOneWidget);
          expect(find.text('Avvia uscita condivisa offline'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tap('Test log');
          expect(
            find.text('App: 0.7.7-outdoor+$build').hitTestable(),
            findsOneWidget,
          );
          expect(find.textContaining('Build: ').hitTestable(), findsWidgets);
          await capture('$style-log');
          await tap('Radar BLE');
          for (final joining in [false, true]) {
            final before = requests.length;
            await tap(joining ? 'Richiedi ingresso' : 'Crea gruppo Wi-Fi');
            final visibility = find.byKey(const Key('shared-name-visibility'));
            if (premium && !joining) {
              expect(tester.widget<SwitchListTile>(visibility).value, isTrue);
              await tester.ensureVisible(visibility);
              await tester.tap(visibility);
              await tester.pumpAndSettle();
            }
            expect(tester.widget<SwitchListTile>(visibility).value, isFalse);
            if (joining) {
              await tester.enterText(find.byType(TextField), '12');
              await tester.pumpAndSettle();
            }
            await tap(joining ? 'Invia richiesta' : 'Avvia');
            expect(requests.skip(before).toList(), [
              [5],
            ]);
            expect(
              find.textContaining('Concedi il permesso Posizione'),
              findsOneWidget,
            );
            expect(
              find.text('Crea gruppo Wi-Fi').hitTestable(),
              findsOneWidget,
            );
          }
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
          expect(requests.expand((v) => v).every((p) => p == 5), isTrue);
          expect(ConvoyMeshService.instance.isRunning, isFalse);
          if (!premium) {
            // Android can answer before the permission sheet returns focus.
            const wifi = MethodChannel('convoy_mesh/wifi_direct_lab');
            final starts = <AppLifecycleState?>[];
            messenger.setMockMethodCallHandler(system, (call) async {
              if (call.method == 'startForegroundRuntime') {
                starts.add(tester.binding.lifecycleState);
                return false; // End the fixture before real GPS or radio startup.
              }
              return null;
            });
            messenger.setMockMethodCallHandler(
              wifi,
              (call) async => {
                'requiredRuntimePermissionGranted': true,
                'wifiDirectFeatureSupported': true,
                'wifiP2pServiceAvailable': true,
              },
            );
            messenger.setMockMethodCallHandler(permissions, (call) async {
              if (call.method != 'requestPermissions') return 0;
              final list = call.arguments as List;
              requests.add(List<Object?>.of(list));
              if (list.contains(17)) {
                tester.binding.handleAppLifecycleStateChanged(
                  AppLifecycleState.inactive,
                );
              }
              return {for (final value in list) value: 1};
            });
            try {
              for (final leave in [true, false]) {
                await tap('Crea gruppo Wi-Fi');
                await tap('Avvia');
                expect(
                  tester.binding.lifecycleState,
                  AppLifecycleState.inactive,
                );
                expect(starts, isEmpty);
                if (leave) {
                  tester.binding.handleAppLifecycleStateChanged(
                    AppLifecycleState.hidden,
                  );
                  tester.binding.handleAppLifecycleStateChanged(
                    AppLifecycleState.paused,
                  );
                  await tester.pump();
                  tester.binding.handleAppLifecycleStateChanged(
                    AppLifecycleState.hidden,
                  );
                  tester.binding.handleAppLifecycleStateChanged(
                    AppLifecycleState.inactive,
                  );
                }
                tester.binding.handleAppLifecycleStateChanged(
                  AppLifecycleState.resumed,
                );
                await tester.pumpAndSettle();
                expect(starts, leave ? isEmpty : [AppLifecycleState.resumed]);
                expect(ConvoyMeshService.instance.isRunning, isFalse);
              }
              expect(requests.expand((v) => v).toSet(), {5, 17});
            } finally {
              messenger.setMockMethodCallHandler(wifi, null);
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      } finally {
        bridgeTimer?.cancel();
        messenger.setMockMethodCallHandler(permissions, null);
        messenger.setMockMethodCallHandler(system, null);
      }
    },
  );
}
