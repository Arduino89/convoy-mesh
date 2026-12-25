import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../design/shared_group.dart';
import '../design/design_direction_picker.dart';
import '../design/design_tokens.dart';
import '../design/map/designed_map_chrome.dart';
import '../ledger/lab_history.dart';
import '../ledger/ledger_foundation.dart';
import '../ledger/outing_ledger.dart';
import '../ledger/shared_outing_controller.dart';
import '../services/beta_diagnostics.dart';
import '../location/gps_visual_state.dart';
import '../services/convoy_mesh_service.dart';
import '../services/location_fusion_service.dart';
import '../wifi_direct_lab/wifi_direct_lab_controller.dart';

part 'wifi_basemap.dart';
part 'wifi_position_map.dart';

class MapPage extends StatelessWidget {
  const MapPage({super.key, this.wifiLab, this.wifiMapVisible = true, this.sharedOuting});

  final WifiDirectLabController? wifiLab;
  final bool wifiMapVisible;
  final SharedOutingController? sharedOuting;

  @override
  Widget build(BuildContext context) {
    final lab = wifiLab;
    return lab == null
        ? _OutdoorMapPage(sharedOuting: sharedOuting)
        : _WifiPositionMap(key: ObjectKey(lab), lab: lab, visible: wifiMapVisible);
  }
}

class _OutdoorMapPage extends StatefulWidget {
  const _OutdoorMapPage({this.sharedOuting});

  final SharedOutingController? sharedOuting;

  @override
  State<_OutdoorMapPage> createState() => _MapPageState();
}

class _MapPageState extends State<_OutdoorMapPage> {
  final _map = MapController();
  // Both styles host the same live map, even though their chrome differs.
  // Reparent its state in the same frame instead of remounting the camera.
  final _mapKey = GlobalKey();
  final _peerMapKey = GlobalKey();
  bool _peerCamera = false, _manualCamera = false;
  late Listenable _mergedListenable;
  final _sharedLines = <String, (Object, Color, List<Polyline>)>{};
  bool _centered = false, _onlineBasemap = true, _centerOnNextFresh = false;

  @override
  void initState() {
    super.initState();
    _bindMap();
  }

  @override
  void didUpdateWidget(covariant _OutdoorMapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sharedOuting != oldWidget.sharedOuting) {
      _sharedLines.clear();
      _bindMap();
    }
  }

  void _bindMap() {
    _mergedListenable = Listenable.merge([
      ConvoyMeshService.instance,
      LocationFusionService.instance,
      widget.sharedOuting,
    ]);
  }

  List<Polyline> _projectShared(SharedOutingController shared, Color ownColor) {
    _sharedLines.removeWhere((author, _) => !shared.trails.containsKey(author));
    for (final entry in shared.trails.entries) {
      final own = shared.owns(entry.key);
      final colour = own ? ownColor : Color(ConvoyMeshService.colorForUser(
        int.parse(entry.key.substring(0, 7), radix: 16),
      ));
      final coords = entry.value;
      final cached = _sharedLines[entry.key];
      if (cached != null && identical(cached.$1, coords) && cached.$2 == colour) {
        continue;
      }
      final lines = <Polyline>[];
      var run = <LatLng>[];
      void flush() {
        if (run.length > 1) {
          lines.add(Polyline(
            points: run,
            color: colour.withValues(alpha: 0.7),
            strokeWidth: own ? 4 : 3.5,
            isDotted: !own,
          ));
        }
      }
      for (var i = 0; i + 2 < coords.length; i += 3) {
        if (coords[i + 2] == 0) {
          if (i > 0) shared.diagnostics?.count(P9Metric.breaks);
          flush();
          run = [];
        } else if (run.length == 256) {
          final boundary = run.last;
          flush();
          run = [boundary];
        }
        run.add(LatLng(coords[i] / 1e7, coords[i + 1] / 1e7));
      }
      flush();
      _sharedLines[entry.key] = (coords, colour, lines);
    }
    return _sharedLines.values.expand((entry) => entry.$3).toList();
  }

  Future<void> _locate(ConvoyMeshService mesh, LocationFusionService loc) async {
    _centerOnNextFresh = true;
    if (!mesh.isOutingActive && widget.sharedOuting?.active != true) {
      final permission = await ph.Permission.locationWhenInUse.request();
      if (!permission.isGranted) {
        _centerOnNextFresh = false;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Concedi il permesso Posizione per cercare il GPS.')),
          );
        }
        return;
      }
      if (!mounted) return;
      await loc.startPreview();
    }

    if (!mounted) return;
    final fix = loc.last;
    if (fix?.serviceEnabled == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Attiva la Posizione del telefono per cercare il GPS.')),
      );
      return;
    }
    if (fix?.hasFreshFixAt(DateTime.now()) == true && fix?.lat != null && fix?.lon != null) {
      _centerOnNextFresh = false;
      _map.move(LatLng(fix!.lat!, fix.lon!), _map.camera.zoom);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final mesh = ConvoyMeshService.instance;
    final loc = LocationFusionService.instance;
    return AnimatedBuilder(
      animation: _mergedListenable,
      builder: (context, _) {
        final me = mesh.myLast;
        final shared = widget.sharedOuting;
        final privateView = shared?.privateMap == true;
        final onlineBasemap = _onlineBasemap && !privateView;
        final now = DateTime.now();
        final mePos = me?.lat != null && me?.lon != null ? LatLng(me!.lat!, me.lon!) : null;
        final myFresh = me?.hasFreshFixAt(now) ?? false;
        final gpsVisual = GpsVisualState.from(loc.last, now);
        var centre = mePos ?? const LatLng(45.25, 10.75);
        if ((!_centered || _centerOnNextFresh) && myFresh && mePos != null) {
          _centered = true;
          _centerOnNextFresh = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _map.move(mePos, 16);
          });
        }

        final markers = <Marker>[];
        final participants = <_DirectMarker>[];
        final circles = <CircleMarker>[];
        final lines = <Polyline>[];

        void circle(LatLng position, double? accuracy, Color colour, bool fresh) {
          if (accuracy == null || !accuracy.isFinite || accuracy <= 0 || accuracy > 500) return;
          circles.add(CircleMarker(
            point: position,
            radius: accuracy,
            useRadiusInMeter: true,
            color: colour.withValues(alpha: fresh ? 0.12 : 0.04),
            borderColor: colour.withValues(alpha: 0.45),
            borderStrokeWidth: 1,
          ));
        }

        bool canJoinLegacyPoints(PeerPoint a, PeerPoint b) {
          final gap = b.ts.difference(a.ts);
          return a.segment == b.segment &&
              gap > Duration.zero &&
              gap <= const Duration(milliseconds: OutingLedger.maxLineGapMs) &&
              (a.lon - b.lon).abs() <= 180;
        }

        void addOwnTrail(List<PeerPoint> points, Color colour) {
          final segments = <List<LatLng>>[];
          PeerPoint? previous;
          for (final p in points) {
            if (previous == null || !canJoinLegacyPoints(previous, p)) {
              segments.add([]);
            }
            segments.last.add(LatLng(p.lat, p.lon));
            previous = p;
          }
          for (final segment in segments) {
            if (segment.length >= 2) {
              lines.add(Polyline(
                points: segment,
                strokeWidth: 3,
                color: colour.withValues(alpha: 0.5),
              ));
            }
          }
        }

        void addDashedPair(LatLng a, LatLng b, Color colour) {
          // flutter_map 6.2.1 has no StrokePattern API. Split each recovered
          // link into short physical polyline pieces instead of upgrading the
          // mapping dependency during a reliability pass.
          const pieces = 12;
          for (var i = 0; i < pieces; i += 2) {
            final t0 = i / pieces;
            final t1 = (i + 1) / pieces;
            final p0 = LatLng(
              a.latitude + (b.latitude - a.latitude) * t0,
              a.longitude + (b.longitude - a.longitude) * t0,
            );
            final p1 = LatLng(
              a.latitude + (b.latitude - a.latitude) * t1,
              a.longitude + (b.longitude - a.longitude) * t1,
            );
            lines.add(Polyline(
              points: [p0, p1],
              strokeWidth: 3,
              color: colour.withValues(alpha: 0.65),
            ));
          }
        }

        void addPeerTrail(List<PeerPoint> source, Color colour) {
          if (source.length < 2) return;
          final points = [...source]..sort((a, b) => a.ts.compareTo(b.ts));
          for (var i = 1; i < points.length; i++) {
            final a = points[i - 1];
            final b = points[i];
            // Missing HISTORY packets must remain a visible gap, not a made-up
            // straight line spanning a long period with no observations.
            if (!canJoinLegacyPoints(a, b)) continue;
            final start = LatLng(a.lat, a.lon);
            final end = LatLng(b.lat, b.lon);
            final recovered = a.recovered || b.recovered;
            if (recovered) {
              addDashedPair(start, end, colour);
            } else {
              lines.add(Polyline(
                points: [start, end],
                strokeWidth: 3,
                color: colour.withValues(alpha: 0.5),
              ));
            }
          }
        }

        final tokens = ConvoyDesignTokens.maybeOf(context);
        final selfColor = tokens != null ? tokens.accent : Colors.blue;
        final ledgerStatus = loc.outingLedgerStatus;
        final sharedLines = privateView ? _projectShared(shared!, selfColor) : const <Polyline>[];
        if (!privateView && ledgerStatus == null) {
          addOwnTrail(mesh.myTrail, selfColor);
        } else if (!privateView && ledgerStatus != null) {
          for (final segment in loc.outingLedgerSegments!) {
            if (segment.length < 2) continue;
            lines.add(Polyline(
              points: [
                for (final point in segment)
                  LatLng(point.latE7 / 1e7, point.lonE7 / 1e7),
              ],
              strokeWidth: 3,
              color: selfColor.withValues(alpha: 0.5),
            ));
          }
          // Beyond the ledger budget, show recent legacy fixes as a separate
          // run. Never join that run to the immutable prefix.
          if ((ledgerStatus.full, loc.outingLedgerLastMeasurement)
              case (true, final latest?)) {
            addOwnTrail(
              mesh.myTrail.where((point) => point.ts.isAfter(latest)).toList(),
              selfColor,
            );
          }
        }
        if (mePos != null) {
          circle(mePos, me!.accuracyM, selfColor, myFresh);
          markers.add(Marker(
            point: mePos,
            width: 132,
            height: 60,
            child: _marker(
              tokens,
              selfColor,
              myFresh ? 'Io' : 'Io • ultima nota',
              myFresh,
              isSelf: true,
            ),
          ));
        }

        var peerWithFixCount = 0;
        for (final p in privateView ? const <PeerState>[] : mesh.peers.values) {
          final colour = Color(ConvoyMeshService.colorForUser(p.userId));
          addPeerTrail(p.trail, colour);
          if (!p.hasFix) continue;
          peerWithFixCount++;
          final position = LatLng(p.lat!, p.lon!);
          final fresh = p.hasFreshFix && p.lastFixMeasuredAt != null;
          circle(position, p.accuracyM, colour, fresh);
          final name = p.name?.trim().isNotEmpty == true ? p.name! : 'User ${p.userId}';
          final age = p.lastFixMeasuredAt == null
              ? 'età GPS ignota'
              : ConvoyMeshService.ageLabel(p.lastFixMeasuredAt);
          markers.add(Marker(
            point: position,
            width: 150,
            height: 60,
            child: _marker(
              tokens,
              colour,
              fresh ? name : '$name • $age',
              fresh,
            ),
          ));
        }

        final positions = privateView && shared?.connected == true ? shared!.directs : const <String, Map<String, Object?>>{};
        if (tokens != null && privateView) {
          for (final entry in shared!.trails.entries) {
            final coords=entry.value;
            if(coords.length<3 || shared.owns(entry.key) || positions.containsKey(entry.key)) continue;
            markers.add(Marker(
              point:LatLng(coords[coords.length-3]/1e7,coords[coords.length-2]/1e7),
              width:156,height:68,
              child:DesignedMapMarker(tokens:tokens,colour:tokens.inkMuted,
                label:'${shared.participantLabel(entry.key)} · storico',fresh:false)));
          }
        }
        for (final direct in positions.values) {
          final author = direct['author'] as String;
          final label = shared!.participantLabel(author);
          final age = (direct['ageMs'] as int) ~/ 1000;
          if (age >= 0 && age <= 30) {
            final position = LatLng((direct['latitude'] as int) / 1e7, (direct['longitude'] as int) / 1e7);
            final colour = Color(ConvoyMeshService.colorForUser(int.parse(author.substring(0, 7), radix: 16)));
            final fresh = directFixFresh(age);
            circle(position, (direct['accuracy'] as int) / 10, colour, fresh);
            participants.add((point: position, author: author, label: label,
                colour: colour, age: age, fresh: fresh));
            peerWithFixCount++;
          }
        }

        final gpsText = switch (gpsVisual.mode) {
          GpsVisualMode.off => 'GPS non agganciato. Tocca il mirino per cercare la posizione.',
          GpsVisualMode.searching => 'Ricerca GPS in corso…',
          GpsVisualMode.stable => '${gpsVisual.label}. Incertezza ±${(me?.accuracyM ?? 0).toStringAsFixed(0)} m.',
          GpsVisualMode.unstable => '${gpsVisual.label}. Incertezza ±${(me?.accuracyM ?? 0).toStringAsFixed(0)} m.',
        };
        final archiveStatus = switch ((loc.outingArchiveFailed, loc.outingArchiveSaving)) {
          (true, _) => 'Archivio non aggiornato',
          (false, true) => 'Salvataggio in corso',
          _ => null,
        };
        final historyStatus = privateView
            ? '${shared!.connected ? linkLabel(shared) : shared.status}\nTracce degli altri membri puntinate · presenza separata'
            : ledgerStatus == null
            ? archiveStatus
            : '${ledgerStatus.active ? 'Registro locale' : 'Ultima uscita locale'}'
                ' · ${ledgerStatus.count} punti'
                '${ledgerStatus.full ? ' · limite raggiunto' : ''}'
                '${ledgerStatus.rejected > 0 ? ' · ${ledgerStatus.rejected} esclusi' : ''}'
                ' · sincronizzazione non disponibile'
                '${archiveStatus == null ? '' : '\n$archiveStatus'}';

        // The map stays mounted while joining. initialCenter alone cannot
        // move it off the default site when GPS is still cold. Use a separate
        // camera once, so public tiles can never inherit a private target.
        if (shared?.active != true) {
          _peerCamera = false;
        } else if (!_peerCamera && !_manualCamera && !_centered && mePos == null) {
          final first = participants.where((p) => p.fresh).firstOrNull;
          if (first != null) {
            centre = first.point;
            _peerCamera = true;
          }
        }

        final flutterMap = FlutterMap(
          key: _peerCamera ? _peerMapKey : _mapKey,
          mapController: _map,
          options: MapOptions(
            initialCenter: centre,
            onPositionChanged: (_, hasGesture) {
              if (hasGesture) _manualCamera = true;
            },
            initialZoom: 15,
            backgroundColor: tokens != null ? Colors.transparent : const Color(0xFFE0E0E0),
          ),
          children: [
            if (onlineBasemap)
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.convoy_mesh',
              ),
            if (circles.isNotEmpty) CircleLayer(circles: circles),
            if (lines.isNotEmpty) PolylineLayer(polylines: lines),
            if (sharedLines.isNotEmpty)
              PolylineLayer(polylines: sharedLines, polylineCulling: true),
            if (markers.isNotEmpty) MarkerLayer(markers: markers),
            if (participants.isNotEmpty)
              Builder(builder: (context) => _directLayer(
                MapCamera.of(context), participants, markers, tokens,
              )),
            if (onlineBasemap)
              Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: tokens != null
                        ? math.max(138.0, tokens.minTouchTarget + 94.0)
                        : 0,
                    right: tokens != null ? tokens.hPad * 0.78 : 0,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    decoration: BoxDecoration(
                      color: tokens != null
                          ? tokens.surface.withValues(alpha: 0.92)
                          : Colors.white,
                      borderRadius: tokens != null
                          ? BorderRadius.circular((tokens.radiusSmall * 0.5).clamp(4, 8))
                          : BorderRadius.zero,
                      border: tokens != null
                          ? Border.all(color: tokens.outline, width: 0.8)
                          : null,
                    ),
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(
                        fontSize: 10,
                        color: tokens != null ? tokens.inkMuted : Colors.black87,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );

        if (tokens != null) {
          return DesignedMapScaffold(
            tokens: tokens,
            gpsVisual: gpsVisual,
            gpsStatusText: gpsVisual.mode==GpsVisualMode.off?'Tocca il mirino per cercare il GPS.':gpsText,
            historyStatusText: privateView?null:historyStatus,
            sharedStatus: privateView?linkLabel(shared!):null,
            onlineBasemap: onlineBasemap,
            peerCountWithFix: peerWithFixCount,
            hasOwnTrail: !privateView && ((ledgerStatus?.count ?? 0) > 0 || mesh.myTrail.isNotEmpty),
            keepsArchive: loc.hasOutingArchive,
            mapChild: flutterMap,
            onLocate: () => _locate(mesh, loc),
            onToggleBasemap: privateView ? null : (v) => setState(() => _onlineBasemap = v),
            onClearTrail: mesh.clearMyTrail,
            onChooseDesign: () => showDesignDirectionPicker(context),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Mappa'),
            actions: [
              IconButton(
                tooltip: '${gpsVisual.label} • tocca per localizzarti',
                onPressed: () => _locate(mesh, loc),
                icon: _GpsStatusIcon(state: gpsVisual),
              ),
              if (!privateView) IconButton(
                tooltip: loc.hasOutingArchive
                    ? 'Rimuovi dalla mappa. La copia cifrata resta.'
                    : 'Cancella la mia traccia',
                onPressed: mesh.clearMyTrail,
                icon: const Icon(Icons.delete_outline),
              ),
              IconButton(
                key: const Key('map-open-design-btn'),
                tooltip: 'Personalizza Outdoor Premium o torna a Originale',
                onPressed: () => showDesignDirectionPicker(context),
                icon: const Icon(Icons.palette_outlined),
              ),
            ],
          ),
          body: Column(
            children: [
              SwitchListTile(
                dense: true,
                title: const Text('Sfondo cartografico online'),
                subtitle: const Text(
                  'Senza rete restano coordinate, marker e tracce; non sono mappe offline scaricate.',
                ),
                value: onlineBasemap,
                onChanged: privateView ? null : (v) => setState(() => _onlineBasemap = v),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '$gpsText Cerchi = incertezza stimata. Tratteggio = percorso recuperato dopo una riconnessione.',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              if (historyStatus != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(historyStatus, style: const TextStyle(fontSize: 12)),
                ),
              Expanded(child: flutterMap),
            ],
          ),
        );
      },
    );
  }

}

typedef _DirectMarker = ({
  LatLng point, String author, String label, Color colour, int age, bool fresh,
});

// Two live peers can be just a few metres apart. Lay out their labels in
// screen space again on zoom or rotation. Never offset a geographic fix.
Widget _directLayer(MapCamera camera, List<_DirectMarker> peers,
    List<Marker> existing, ConvoyDesignTokens? tokens) {
  Offset screen(LatLng point) {
    final p = camera.latLngToScreenPoint(point);
    return Offset(p.x, p.y);
  }
  final bounds = camera.nonRotatedSize;
  const width = 186.0;
  final occupied = [
    for (final m in existing)
      Rect.fromCenter(center: screen(m.point), width: m.width, height: m.height),
    for (final p in peers)
      Rect.fromCenter(center: screen(p.point), width: 32, height: 32),
  ];
  final markers = <Marker>[];
  final ordered = [...peers]..sort((a, b) => a.author.compareTo(b.author));
  for (final p in ordered) {
    final at = screen(p.point);
    final x = bounds.x > width && at.dx >= 0 && at.dx <= bounds.x
        ? at.dx.clamp(width / 2, bounds.x - width / 2) : at.dx;
    final options = [
      for (final dy in const [34.0, -34.0, 68.0, -68.0, 102.0, -102.0])
        Rect.fromCenter(center: Offset(x, at.dy + dy), width: width, height: 32),
    ];
    final free = options.where((rect) => !occupied.any(rect.overlaps));
    final margin = tokens == null ? 0.0 : bounds.y * .2;
    final place = free.firstWhere(
      (rect) => rect.top >= margin && rect.bottom <= bounds.y - margin,
      orElse: () => free.firstOrNull ?? options.first,
    );
    occupied.add(place);
    markers.add(Marker(
      point: p.point, width: width, height: 68, rotate: true,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: '${p.label} · fix diretto ${p.fresh ? "fresco" : "non fresco"} · ${p.age} s',
        child: _marker(tokens, p.colour, '${p.label} · ${p.age} s', p.fresh,
            labelOffset: place.center - at),
      ),
    ));
  }
  return MarkerLayer(markers: markers);
}

Widget _marker(
  ConvoyDesignTokens? tokens,
  Color colour,
  String label,
  bool fresh, {
  bool isSelf = false,
  Offset? labelOffset,
}) {
  if (tokens != null) {
    return DesignedMapMarker(
      tokens: tokens,
      colour: colour,
      label: label,
      fresh: fresh,
      isSelf: isSelf,
      labelOffset: labelOffset,
    );
  }
  return Opacity(
    opacity: fresh ? 1 : 0.55,
    child: mapMarkerBody(
        gap: 2,
        labelOffset: labelOffset,
        pin: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: colour,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: const Icon(Icons.person, color: Colors.white, size: 18),
        ),
        caption: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 10),
          ),
        ),
    ),
  );
}

class _GpsStatusIcon extends StatefulWidget {
  const _GpsStatusIcon({required this.state});

  final GpsVisualState state;

  @override
  State<_GpsStatusIcon> createState() => _GpsStatusIconState();
}

class _GpsStatusIconState extends State<_GpsStatusIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  late final Animation<double> _opacity = Tween<double>(begin: 0.35, end: 1).animate(
    CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  @override
  void didUpdateWidget(covariant _GpsStatusIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.mode != widget.state.mode ||
        oldWidget.state.blinkPeriod != widget.state.blinkPeriod) {
      _configure();
    }
  }

  void _configure() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final period = widget.state.blinkPeriod;
    if (period == null || reduceMotion) {
      _controller.stop();
      _controller.value = 1;
      return;
    }
    _controller.duration = period;
    if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colour = widget.state.isGreen ? Colors.green : Colors.red;
    return FadeTransition(
      opacity: _opacity,
      child: Icon(Icons.my_location, color: colour),
    );
  }
}
