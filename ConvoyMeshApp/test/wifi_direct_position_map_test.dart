import 'package:convoy_mesh/pages/map_page.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

class _MapSession extends WifiDirectLabController {
  _MapSession() : super(observePlatform: false, positionTransportEnabled: true);

  bool connected = true;

  @override
  List<
    ({
      int number,
      bool connected,
      double? lat,
      double? lon,
      double? accuracy,
      int? ageMs,
    })
  >
  get groupPositions => [
    (
      number: 1,
      connected: connected,
      lat: 1.0,
      lon: 2.0,
      accuracy: 3.0,
      ageMs: 500,
    ),
    (
      number: 2,
      connected: true,
      lat: 1.002,
      lon: 2.002,
      accuracy: 5.0,
      ageMs: 16000,
    ),
  ];

  void disconnect() {
    connected = false;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'Wi-Fi map shows received positions without online tiles or a made-up trail',
    (tester) async {
      final session = _MapSession();
      await tester.pumpWidget(MaterialApp(home: MapPage(wifiLab: session)));
      await tester.pump();
      expect(find.text('Mappa gruppo Wi-Fi'), findsOneWidget);
      expect(find.text('Partecipante 1'), findsOneWidget);
      expect(find.text('Partecipante 2 · ultima posizione'), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.byType(PolylineLayer), findsNothing);
      session.disconnect();
      await tester.pump();
      expect(find.text('Partecipante 1 · scollegato'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );
}
