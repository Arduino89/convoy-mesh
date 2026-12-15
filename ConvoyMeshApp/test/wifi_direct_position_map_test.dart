import 'dart:async';
import 'dart:convert';

import 'package:convoy_mesh/ledger/ledger_foundation.dart';
import 'package:convoy_mesh/location/fused_location.dart';
import 'package:convoy_mesh/pages/map_page.dart';
import 'package:convoy_mesh/wifi_direct_lab/wifi_direct_lab_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _MapSession extends WifiDirectLabController {
  _MapSession() : super(observePlatform: false, positionTransportEnabled: true);

  bool groupActive = true;
  @override
  bool get canSharePosition => groupActive;
  @override
  bool get sharesPosition => localPosition != null;

  @override
  FusedLocation? localPosition;
  @override
  int? get localPositionAgeMs => localPosition == null ? null : elapsed;
  @override
  ({LedgerPoint point, int ageMs})? get sharedPosition {
    final fix = localPosition;
    if (fix == null) return null;
    return (
      point: LedgerPoint(
        key: const LedgerPointKey(
          stream: LedgerStreamId(originId: 'local', incarnationId: 'lease'),
          pointId: 1,
        ),
        segmentId: 0,
        timeOffsetMs: 0,
        latE7: (fix.lat! * 10000000).round(),
        lonE7: (fix.lon! * 10000000).round(),
        accuracyDm: (fix.accuracyM! * 10).round(),
        state: 0,
      ),
      ageMs: elapsed,
    );
  }

  int elapsed = 0;
  List<WifiDirectGroupPosition> positions = [];
  final tracks = <int?, List<LedgerPoint>>{};

  @override
  List<LedgerPoint> get personalPositionTrack => tracks[null] ?? const [];
  @override
  List<LedgerPoint> peerPositionTrack(int number) => tracks[number] ?? const [];

  @override
  List<WifiDirectGroupPosition> get groupPositions => [
    for (final peer in positions)
      (
        number: peer.number,
        name: peer.name,
        connected: peer.connected,
        lat: peer.lat,
        lon: peer.lon,
        accuracy: peer.accuracy,
        ageMs: peer.ageMs == null ? null : peer.ageMs! + elapsed,
        historyCount: peer.historyCount,
      ),
  ];

  void publish() => notifyListeners();
}

WifiDirectGroupPosition _peer(
  int number, {
  LatLng? point,
  String? name,
  int history = 0,
  bool online = true,
}) => (
  number: number,
  name: name,
  connected: online,
  lat: point?.latitude,
  lon: point?.longitude,
  accuracy: point == null ? null : 3.0,
  ageMs: point == null ? null : 0,
  historyCount: history,
);

FusedLocation _localFix(LatLng point) => FusedLocation(
  lat: point.latitude,
  lon: point.longitude,
  accuracyM: 3,
  rawLat: null,
  rawLon: null,
  hasPermission: true,
  serviceEnabled: true,
  gpsState: GpsUiState.ok,
  gpsBars: 4,
  gpsQuality: 100,
  ts: DateTime.utc(2026, 12, 2),
  measurementAt: DateTime.utc(2026, 12, 2),
  isMoving: false,
  motionReliable: false,
  motionScore: 0,
  gpsDecision: 'anchored',
  gpsReason: 'anchored',
);

Future<void> _show(
  WidgetTester tester,
  _MapSession session, {
  bool visible = true,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(
    MaterialApp(
      home: MapPage(wifiLab: session, wifiMapVisible: visible),
    ),
  );
  await tester.pump();
}

Iterable<Map<String, dynamic>> _timing(_MapSession session) => session
    .exportJsonl()
    .trim()
    .split('\n')
    .where((line) => line.isNotEmpty)
    .map((line) => jsonDecode(line) as Map<String, dynamic>)
    .where((row) => row['event'] == 'position_timing');

void main() {
  testWidgets('online basemap follows consent, route, Internet and group Stop', (tester) async {
    final session = _MapSession()
      ..localPosition = _localFix(const LatLng(12, 24))
      ..positions = [_peer(2, point: const LatLng(12.001, 24.001))];
    final navigator = GlobalKey<NavigatorState>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    const channel = MethodChannel('convoy_mesh/wifi_basemap');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opens = <int>[];
    final closes = <int>[];
    final tiles = <Map<Object?, Object?>>[];
    final delayedTile = Completer<Uint8List?>();
    Completer<bool>? delayedNetwork;
    var online = false;
    var probes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'available':
          probes++;
          return await delayedNetwork?.future ?? online;
        case 'open':
          opens.add(call.arguments as int);
          return online;
        case 'close':
          closes.add(call.arguments as int);
          return null;
        case 'tile':
          tiles.add(call.arguments as Map<Object?, Object?>);
          if (tiles.length == 1) return delayedTile.future;
          return tiles.length == 2 ? Uint8List(3) : null;
        default:
          fail('Unexpected tile operation ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final consent = find.byKey(const Key('wifi-basemap-opt-in'));
    final layer = find.byType(TileLayer);
    Future<void> refreshNetwork() async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    }
    Future<void> show({bool visible = true}) async {
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        home: MapPage(wifiLab: session, wifiMapVisible: visible),
      ));
      await tester.pump();
    }
    Future<void> toggle() async {
      await tester.tap(consent);
      await tester.pump();
      await tester.pump();
    }

    await show();
    expect(tester.widget<SwitchListTile>(consent).value, isFalse);
    expect(find.textContaining('riceve il tuo IP'), findsOneWidget);
    expect(probes, 0);
    expect(layer, findsNothing);
    await toggle();
    expect(opens, isEmpty);
    expect(tiles, isEmpty);
    expect(find.textContaining('Partecipante 2'), findsWidgets);

    online = true;
    await refreshNetwork();
    expect(opens, hasLength(1));
    expect(layer, findsOneWidget);
    expect(find.text('OpenStreetMap contributors'), findsOneWidget);
    expect(tester.widget<TileLayer>(layer).panBuffer, 0);
    expect(tiles, isNotEmpty);
    for (final request in tiles) {
      expect(request.keys, unorderedEquals(['lease', 'z', 'x', 'y']));
      expect(request['lease'], opens.single);
    }
    final received = tiles.length;
    await toggle();
    expect(closes, contains(opens.single));
    delayedTile.complete(TileProvider.transparentImage);
    await refreshNetwork();
    expect(tiles, hasLength(received), reason: 'Late tile after revocation cannot restart the layer');
    expect(layer, findsNothing);

    await toggle();
    expect(layer, findsOneWidget);
    final priorLoss = opens.last;
    online = false;
    await refreshNetwork();
    expect(layer, findsNothing);
    expect(closes, contains(priorLoss));
    expect(find.byType(MarkerLayer), findsOneWidget);
    online = true;
    await refreshNetwork();
    expect(layer, findsOneWidget);
    expect(opens.last, isNot(priorLoss));
    expect(tester.takeException(), isNull, reason: 'Tile errors leave local layers working');

    final priorRoute = opens.last;
    unawaited(navigator.currentState!.push<void>(MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Altra pagina')),
    )));
    await tester.pumpAndSettle();
    expect(closes, contains(priorRoute));
    final hiddenCount = tiles.length;
    await refreshNetwork();
    expect(tiles, hasLength(hiddenCount));
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(layer, findsOneWidget);
    final priorTab = opens.last;
    await show(visible: false);
    expect(closes, contains(priorTab));
    expect(layer, findsNothing);
    await show();
    expect(layer, findsOneWidget);
    final priorBackground = opens.last;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(closes, contains(priorBackground));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(layer, findsOneWidget);
    final priorStop = opens.last;
    session.groupActive = false;
    session.publish();
    await tester.pump();
    expect(closes, contains(priorStop));
    expect(layer, findsNothing);
    expect(tester.widget<SwitchListTile>(consent).value, isFalse);
    expect(find.byType(MarkerLayer), findsOneWidget);

    session.groupActive = true;
    session.publish();
    await tester.pump();
    final openCount = opens.length;
    delayedNetwork = Completer<bool>();
    await toggle();
    await toggle();
    delayedNetwork.complete(true);
    await tester.pump();
    expect(opens, hasLength(openCount), reason: 'Late validation cannot resurrect revoked consent');
    expect(layer, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets(
    'renders per-author trails, joins backfill, and leaves measurement gaps',
    (tester) async {
      LedgerPoint fix(int author, int id, int time) => LedgerPoint(
        key: LedgerPointKey(
          stream: LedgerStreamId(
            originId: 'owner-$author',
            incarnationId: 'lease',
          ),
          pointId: id,
        ),
        segmentId: 0,
        timeOffsetMs: time,
        latE7: 450000000 + author * 1000,
        lonE7: 105000000 + id * 100,
        accuracyDm: 30,
        state: 0,
      );
      final remote = [
        fix(1, 1, 0),
        fix(1, 3, 20000),
        fix(1, 4, 29200),
        fix(1, 5, 65000),
        fix(1, 6, 76000),
      ];
      final session = _MapSession()
        ..positions = [_peer(1, history: 5, online: false)];
      session.tracks[null] = [fix(0, 1, 0), fix(0, 2, 5000)];
      session.tracks[1] = remote;
      addTearDown(session.dispose);
      await _show(tester, session);
      List<Polyline> lines() =>
          tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines;
      expect(lines().map((line) => line.points.length), [2, 2, 2]);
      expect(lines().first.color, isNot(lines()[1].color));
      expect(
        tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers,
        isEmpty,
      );
      await tester.tap(find.text('Partecipante 1 · Scollegato'));
      await tester.pump();
      expect(
        tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera
            .center,
        const LatLng(45.0001, 10.50006),
      );
      final recovered = [...remote]..insert(1, fix(1, 2, 8700));
      session.tracks[1] = recovered;
      session.publish();
      await tester.pump();
      expect(lines().map((line) => line.points.length), [2, 4, 2]);
      // Hide the peer as on revocation, with the local track still available.
      session.positions = [];
      session.publish();
      await tester.pump();
      expect(lines(), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('map opens before GPS and distinguishes history from live', (
    tester,
  ) async {
    final session = _MapSession()..positions = [_peer(1, history: 3), _peer(2)];
    addTearDown(session.dispose);
    await _show(tester, session);
    expect(find.text('Mappa gruppo Wi-Fi'), findsOneWidget);
    expect(find.text('In attesa di una posizione live'), findsOneWidget);
    expect(
      find.text('Partecipante 1 · Storico ricevuto · in attesa del GPS live'),
      findsOneWidget,
    );
    expect(
      find.text('Partecipante 2 · In attesa del GPS live'),
      findsOneWidget,
    );
    expect(
      tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers,
      isEmpty,
    );
    expect(find.byType(TileLayer), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);

    session.positions = [_peer(1, point: const LatLng(1, 2), history: 3)];
    session.publish();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Partecipante 1 · Posizione live'), findsOneWidget);
    expect(
      tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single.point,
      const LatLng(1, 2),
    );

    session.positions = [_peer(1, point: const LatLng(1, 2), online: false)];
    session.publish();
    await tester.pump();
    expect(find.text('Partecipante 1 · Scollegato'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('local and remote fixes age out while the screen stays open', (
    tester,
  ) async {
    const localPoint = LatLng(1, 2);
    final session = _MapSession()
      ..localPosition = _localFix(localPoint)
      ..positions = [_peer(1, point: const LatLng(1.002, 2.002))];
    addTearDown(session.dispose);
    await _show(tester, session);
    expect(find.text('Io · Posizione disponibile'), findsOneWidget);
    expect(find.text('Partecipante 1 · Posizione live'), findsOneWidget);
    session.elapsed = 15000;
    await tester.pump(const Duration(seconds: 15));
    expect(find.text('Partecipante 1 · Posizione live'), findsOneWidget);
    session.elapsed = 15001;
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Io · Ultima posizione'), findsOneWidget);
    expect(find.text('Partecipante 1 · Ultima posizione'), findsOneWidget);
    expect(
      tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.first.point,
      localPoint,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('frames a late peer then preserves manual pan and zoom', (
    tester,
  ) async {
    const local = LatLng(44.1, 10.1);
    const latePeer = LatLng(44.12, 10.12);
    final session = _MapSession()..localPosition = _localFix(local);
    addTearDown(session.dispose);
    await _show(tester, session);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final controller = map.mapController!;
    expect(controller.camera.center, local);

    session.positions = [_peer(1, point: latePeer)];
    session.publish();
    await tester.pump();
    await tester.pump();
    expect(controller.camera.visibleBounds.contains(local), isTrue);
    expect(controller.camera.visibleBounds.contains(latePeer), isTrue);
    final currentMap = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(currentMap.options, same(map.options));
    // A trackpad or a two-finger gesture uses the same gesture camera callback.
    final center = tester.getCenter(find.byType(FlutterMap));
    final a = await tester.startGesture(
      center - const Offset(30, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      center + const Offset(30, 0),
      pointer: 2,
    );
    await a.moveBy(const Offset(-80, -25));
    await b.moveBy(const Offset(85, 25));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.drag(find.byType(FlutterMap), const Offset(100, 25));
    await tester.pumpAndSettle();
    final manualCenter = controller.camera.center;
    final manualZoom = controller.camera.zoom;
    const secondPeer = LatLng(45, 11);
    session.positions = [
      _peer(1, point: latePeer),
      _peer(2, point: secondPeer),
    ];
    session.publish();
    await tester.pump();
    await tester.pump();
    expect(controller.camera.center, manualCenter);
    expect(controller.camera.zoom, manualZoom);
    expect(controller.camera.visibleBounds.contains(secondPeer), isFalse);

    var timings = _timing(session).map((row) => row['data'] as Map).toList();
    expect(
      timings.where(
        (row) => row['stage'] == 'marker_submitted' && row['target'] == 'peer',
      ),
      hasLength(2),
    );
    expect(
      timings.where(
        (row) => row['stage'] == 'marker_visible' && row['target'] == 'peer',
      ),
      hasLength(1),
    );

    await tester.tap(find.byTooltip('Inquadra gruppo'));
    await tester.pumpAndSettle();
    expect(controller.camera.visibleBounds.contains(secondPeer), isTrue);
    timings = _timing(session).map((row) => row['data'] as Map).toList();
    expect(
      timings.where(
        (row) => row['stage'] == 'marker_visible' && row['target'] == 'peer',
      ),
      hasLength(2),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'coincident markers group on their actual coordinate and log only when presented',
    (tester) async {
      const point = LatLng(1.2345678, 2.3456789);
      final session = _MapSession()
        ..localPosition = _localFix(point)
        ..positions = [_peer(1, name: 'Marco', point: point)];
      addTearDown(session.dispose);
      await _show(tester, session, visible: false);
      expect(_timing(session), isEmpty);
      await _show(tester, session);
      expect(find.text('2 qui'), findsOneWidget);
      expect(find.text('Io · Posizione disponibile'), findsOneWidget);
      expect(find.text('Marco · Posizione live'), findsOneWidget);
      expect(
        tester
            .widget<MarkerLayer>(find.byType(MarkerLayer))
            .markers
            .single
            .point,
        point,
      );
      final jsonl = session.exportJsonl();
      for (final coordinate in [
        '1.2345678',
        '2.3456789',
        '12345678',
        '23456789',
      ]) {
        expect(jsonl, isNot(contains(coordinate)));
      }
      final timings = _timing(
        session,
      ).map((row) => row['data'] as Map).toList();
      expect(timings.first, {'stage': 'map_opened'});
      expect(timings.where((row) => row['stage'] == 'marker_visible'), [
        {'stage': 'marker_visible', 'target': 'self', 'grouped': true},
        {
          'stage': 'marker_visible',
          'target': 'peer',
          'participant': 1,
          'grouped': true,
        },
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
