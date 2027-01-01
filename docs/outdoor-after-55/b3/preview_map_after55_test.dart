// Installed temporarily by preview.sh, alongside the existing font/render helper.
import 'dart:typed_data';

import 'package:convoy_mesh/design/design_presets.dart';
import 'package:convoy_mesh/design/design_theme.dart';
import 'package:convoy_mesh/design/outdoor_config.dart';
import 'package:convoy_mesh/design/shell/designed_app_shell.dart';
import 'package:convoy_mesh/ledger/shared_outing_controller.dart';
import 'package:convoy_mesh/pages/map_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'render_design_previews_test.dart'
    show capturePreviewBoundary, loadPreviewFonts;

const _self = '11110000', _peer = 'a4f20000';
Int64List _line(List<(int, int)> points, {int? gap}) => Int64List.fromList([
  for (final (i, p) in points.indexed) ...[
    420000000 + 319 * p.$2,
    80000000 + 429 * p.$1,
    if (i == 0 || i == gap) 0 else 1,
  ],
]);

class _Walk extends SharedOutingController {
  _Walk() : super(runtimePulse: () async {}) {
    connected = true;
    trails[_self] = _line([
      (-107, -59),
      (-83, -31),
      (-84, -4),
      (-55, 18),
      (-57, 32),
      (-29, 50),
      (-13, 81),
      (13, 100),
      (43, 104),
    ]);
    trails[_peer] = _line([
      (-78, -72),
      (-58, -43),
      (-58, -21),
      (-30, -4),
      (-17, 5),
      (10, 32),
      (30, 45),
      (35, 68),
      (70, 86),
      (96, 106),
    ], gap: 5);
  }
  @override
  bool get active => true;
  @override
  bool get privateMap => true;
  @override
  bool owns(String id) => id == _self;
  @override
  Map<String, String> get participantNames => {_peer: 'Ada'};
  @override
  Iterable<String> get presentPeers => [_peer];
  @override
  int get present => 1;
  @override
  Map<String, Object?> get direct => {
    'author': _peer,
    'ageMs': 3000,
    'latitude': 420000000 + 319 * 106,
    'longitude': 80000000 + 429 * 96,
    'accuracy': 70,
  };
  @override
  Map<String, Map<String, Object?>> get directs => {_peer: direct};
}

void main() {
  testWidgets(
    'P9 synthetic, two authors, one actual gap, north and magnetic orientation',
    (t) async {
      await t.runAsync(loadPreviewFonts);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final walk = _Walk();
      addTearDown(walk.dispose);
      final key = GlobalKey();
      int? token;
      const channel = MethodChannel('convoy_mesh/map_compass');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (c) async {
        token = c.method == 'start' ? c.arguments as int : null;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Future<void> show(bool night) async {
        final tokens = DesignPresets.paletteOf(
          night
              ? OutdoorPalettePreset.abeteNotturno
              : OutdoorPalettePreset.pinoECarta,
        );
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildConvoyTheme(tokens),
              home: Scaffold(
                body: MapPage(sharedOuting: walk),
                bottomNavigationBar: DesignedBottomDock(
                  tokens: tokens,
                  selectedIndex: 1,
                  onSelectIndex: (_) {},
                  outingActive: true,
                  sharedMode: true,
                  busy: false,
                  error: null,
                  onToggleOuting: () {},
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      Future<void> snap(String name) async {
        expect(t.takeException(), isNull);
        expect(find.byType(TileLayer), findsNothing);
        final lines = t
            .widget<PolylineLayer>(find.byType(PolylineLayer))
            .polylines;
        expect(lines.map((l) => l.points.length), [9, 5, 5]);
        expect(lines.every((l) => !l.isDotted), isTrue);
        await capturePreviewBoundary(t, key, '$name.png');
      }

      await show(false);
      final map = t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      map.move(const LatLng(42, 8), 15);
      await t.pumpAndSettle();
      await snap('tracks');
      await t.tap(find.byIcon(Icons.info_outline));
      await t.pumpAndSettle();
      expect(find.text('Io'), findsOneWidget);
      expect(find.text('Ada'), findsOneWidget);
      await snap('legend');
      Navigator.pop(t.element(find.text('Tracce Wi-Fi per autore')));
      await t.pumpAndSettle();
      await show(true);
      await t.tap(find.text('Segui orientamento'));
      await t.pump();
      expect(token, isNotNull);
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('heading', {
            'id': token,
            'state': 'ready',
            'degrees': 74.0,
          }),
        ),
        (_) {},
      );
      await t.pumpAndSettle();
      expect(map.camera.rotation, -74.0);
      await snap('compass');
      await t.pumpWidget(const SizedBox.shrink());
      expect(token, isNull);
    },
  );
}
