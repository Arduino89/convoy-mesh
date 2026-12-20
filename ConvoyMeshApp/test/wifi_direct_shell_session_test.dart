import 'dart:async';

import 'package:convoy_mesh/ble/ble_page.dart';
import 'package:convoy_mesh/main.dart';
import 'package:convoy_mesh/pages/diagnostic_page.dart';
import 'package:convoy_mesh/services/convoy_mesh_service.dart';
import 'package:convoy_mesh/services/diagnostic_capture_bridge.dart';
import 'package:convoy_mesh/services/location_fusion_service.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wifi_direct_offline_lab_test.dart'
    show FakeWifiDirectPlatformBridge, PairedInMemorySocketTransport;

class _ShellLab extends WifiDirectLabController {
  _ShellLab({
    required super.platform,
    required super.socketTransport,
    required super.positionTransportEnabled,
  });

  @override
  bool get canSharePosition => positionTransportEnabled && isGroupFormed;

  void pulse() => notifyListeners();
}

void main() {
  testWidgets(
    'Outdoor shell retains both LAB modes across tabs and stops them on background',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(appName: 'Convoy', packageName: 'example',
          version: '0.7.7-outdoor', buildNumber: '47', buildSignature: '');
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
      Completer<void>? nearbyHandoff;
      messenger.setMockMethodCallHandler(permissions, (call) async {
        if (call.method != 'requestPermissions') return 0;
        requests.add(List<Object?>.of(call.arguments as List));
        await nearbyHandoff?.future;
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
        await tester.pumpWidget(
          const MaterialApp(home: AppShell(wifiDirectIntegrated: true, sharedOuting: true)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Attiva Vicini Bluetooth'), findsOneWidget);
        expect(requests, [[5]]); // permission_handler locationWhenInUse
        expect(ConvoyMeshService.instance.isRunning, isFalse);
        await tester.tap(find.text('Attiva Vicini Bluetooth'));
        await tester.pumpAndSettle();
        expect(requests.last, containsAll([28, 29, 30]));
        await tester.pumpWidget(const SizedBox.shrink());
        for (final withGps in [false, true]) {
          final bridge = FakeWifiDirectPlatformBridge();
          _ShellLab newController() => _ShellLab(
            platform: bridge,
            socketTransport: PairedInMemorySocketTransport.createPair().$1,
            positionTransportEnabled: withGps,
          );
          var controller = newController();
          var opens = 0;
          try {
            await tester.pumpWidget(
              MaterialApp(
                home: AppShell(
                  wifiDirectIntegrated: true,
                  wifiLabControllerFactory: () {
                    if (opens++ > 0) controller = newController();
                    return controller;
                  },
                ),
              ),
            );
            await tester.pumpAndSettle();
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .onDestinationSelected!(2);
            await tester.pumpAndSettle();
            final labButton = find.byKey(const Key('diag-open-wifi-lab-btn'));
            await tester.tap(labButton);
            for (
              var i = 0;
              i < 20 && find.byType(WifiDirectLabPage).evaluate().isEmpty;
              i++
            ) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            await tester.pumpAndSettle();
            expect(find.byType(WifiDirectLabPage), findsOneWidget);
            expect(find.byKey(const Key('wfd_keep_group')), findsNothing);
            expect(await controller.requestDiscovery(), isTrue);
            bridge.emit({'type': 'group_formed', 'role': 'group_owner'});
            await tester.pumpAndSettle();
            expect(controller.isSocketOpen, isTrue);
            await tester.tap(find.byKey(const Key('wfd_return_to_outdoor')));
            if (withGps) {
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 50));
              // The retiring route still guards controller disposal. The shell
              // has already selected the map in the frame underneath it.
              expect(find.byType(WifiDirectLabPage), findsOneWidget);
              expect(
                tester
                    .widget<NavigationBar>(find.byType(NavigationBar))
                    .selectedIndex,
                1,
              );
            }
            await tester.pumpAndSettle();
            if (withGps) {
              expect(
                find.text('In attesa di una posizione live'),
                findsOneWidget,
              );
              final diag = find.byType(DiagnosticPage, skipOffstage: false);
              final before = tester.widget(diag);
              controller.pulse();
              await tester.pump();
              expect(tester.widget(diag), same(before));
            }
            expect(find.byKey(const Key('wfd_retained_stop')), findsOneWidget);
            expect(bridge.stopCalls, 0);

            for (final tab in [0, 1, 2]) {
              tester
                  .widget<NavigationBar>(find.byType(NavigationBar))
                  .onDestinationSelected!(tab);
              await tester.pumpAndSettle();
              expect(find.byType(BlePage), findsNothing);
              expect(
                find.text('Mappa gruppo Wi-Fi'),
                withGps && tab == 1 ? findsOneWidget : findsNothing,
              );
              expect(
                find.byKey(const Key('wfd_retained_stop')),
                findsOneWidget,
              );
              expect(controller.isSocketOpen, isTrue);
              expect(ConvoyMeshService.instance.isRunning, isFalse);
              expect(
                LocationFusionService.instance.last?.serviceEnabled,
                isFalse,
              );
              expect(LocationFusionService.instance.isRecordingTrack, isFalse);
            }

            await tester.tap(find.byKey(const Key('diag-open-wifi-lab-btn')));
            await tester.pumpAndSettle();
            expect(controller.isSocketOpen, isTrue);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await tester.pumpAndSettle();
            expect(bridge.stopCalls, 0);

            if (withGps) {
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
              await tester.pumpAndSettle();
              tester
                  .widget<NavigationBar>(find.byType(NavigationBar))
                  .onDestinationSelected!(2);
              await tester.pumpAndSettle();
              final stop = find.byKey(const Key('wfd_retained_stop'));
              final release = Completer<void>();
              bridge.stopReply = release;
              await tester.tap(stop);
              await tester.pump();
              expect(controller.radioOperationPending, isTrue);
              await tester.tap(find.byKey(const Key('diag-open-wifi-lab-btn')));
              await tester.pumpAndSettle();
              expect(find.byType(WifiDirectLabPage), findsNothing);
              release.completeError(
                StateError('simulated native cleanup timeout'),
              );
              await tester.pumpAndSettle();
              expect(
                find.textContaining('Chiusura Wi-Fi Direct da confermare'),
                findsOneWidget,
              );
              expect(controller.canStartGroup, isFalse);
              bridge.stopReply = null;
              nearbyHandoff = Completer<void>();
              await tester.tap(stop);
              await tester.pumpAndSettle();
              expect(stop, findsNothing);
              expect(bridge.stopCalls, 2);
              final open = find.byKey(const Key('diag-open-wifi-lab-btn'));
              await tester.tap(open);
              await tester.pumpAndSettle();
              expect(
                find.byType(WifiDirectLabPage),
                findsNothing,
                reason: 'nearby handoff still owns the shell transition',
              );
              nearbyHandoff.complete();
              await tester.pump(const Duration(milliseconds: 100));
              nearbyHandoff = null;
              await tester.pumpAndSettle();
              tester.widget<IconButton>(open).onPressed!();
              for (
                var i = 0;
                i < 20 && find.byType(WifiDirectLabPage).evaluate().isEmpty;
                i++
              ) {
                await tester.pump(const Duration(milliseconds: 50));
              }
              await tester.pumpAndSettle();
              expect(find.byType(WifiDirectLabPage), findsOneWidget);
              expect(await controller.requestDiscovery(), isTrue);
              bridge.emit({'type': 'group_formed', 'role': 'group_owner'});
              await tester.pumpAndSettle();
              await tester.tap(find.byKey(const Key('wfd_appbar_stop_button')));
              await tester.pumpAndSettle();
              expect(find.byType(WifiDirectLabPage), findsOneWidget);
              expect(controller.isSocketOpen, isFalse);
              expect(await controller.requestDiscovery(), isTrue);
              bridge.emit({'type': 'group_formed', 'role': 'group_owner'});
              await tester.pumpAndSettle();
              expect(controller.isSocketOpen, isTrue);
              continue;
            }

            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.paused,
            );
            await tester.pumpAndSettle();
            expect(controller.isSocketOpen, isFalse);
            expect(bridge.lastStopReason, 'app_backgrounded_paused');
            // Flutter suppresses frames while paused; check the presented state on resume.
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
            await tester.pumpAndSettle();
            expect(find.byKey(const Key('wfd_retained_stop')), findsNothing);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
            await bridge.dispose();
          }
        }
      } finally {
        bridgeTimer?.cancel();
        messenger.setMockMethodCallHandler(permissions, null);
        messenger.setMockMethodCallHandler(system, null);
      }
    },
  );
}
