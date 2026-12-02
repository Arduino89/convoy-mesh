part of 'map_page.dart';

typedef _MapParticipant = ({
  int? number,
  LatLng? point,
  double? accuracy,
  bool fresh,
  String name,
  String status,
});

typedef _MapStatus = ({
  bool sharing,
  bool busy,
  bool locationOff,
  String? error,
  String connection,
  int connections,
  int localHistory,
  int remoteHistory,
  bool historyFull,
});

class _WifiPositionMap extends StatefulWidget {
  const _WifiPositionMap({super.key, required this.lab, required this.visible});

  final WifiDirectLabController lab;
  final bool visible;

  @override
  State<_WifiPositionMap> createState() => _WifiPositionMapState();
}

class _WifiPositionMapState extends State<_WifiPositionMap>
    with WidgetsBindingObserver {
  final _map = MapController();
  late final _options = MapOptions(
    initialCenter: const LatLng(45.25, 10.75),
    initialZoom: 15,
    backgroundColor: const Color(0xFFE0E0E0),
    onPositionChanged: (_, hasGesture) {
      if (hasGesture) _manualCamera = true;
    },
  );
  final _framedParticipants = <int?>{};
  bool _manualCamera = false;
  bool _framePending = false;
  bool _foreground =
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  late _MapStatus _status;
  List<_MapParticipant> _participants = const [];
  Timer? _expiry;

  bool get _presenting => widget.visible && _foreground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.lab.addListener(_refresh);
    _readModel();
  }

  @override
  void didUpdateWidget(covariant _WifiPositionMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) _readModel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_presenting) {
      setState(_readModel);
    } else {
      _expiry?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.lab.removeListener(_refresh);
    _expiry?.cancel();
    _map.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!_presenting) return;
    final previous = _participants;
    final status = _status;
    _readModel();
    if (!listEquals(previous, _participants) || status != _status) {
      setState(() {});
    }
  }

  void _readModel() {
    final lab = widget.lab;
    final peers = lab.groupPositions;
    final local = lab.localPosition;
    final locationOff = lab.positionServiceAvailable == false;
    final localPoint = local?.lat == null || local?.lon == null
        ? null
        : LatLng(local!.lat!, local.lon!);
    int? nextExpiry;
    bool freshAt(int? age) {
      if (age == null || age > LabPositionHistory.maxAgeMs) return false;
      final remaining = LabPositionHistory.maxAgeMs + 1 - age;
      nextExpiry = math.min(nextExpiry ?? remaining, remaining);
      return true;
    }

    final localFresh =
        localPoint != null && !locationOff && freshAt(lab.localPositionAgeMs);
    _participants = [
      if (lab.sharesPosition)
        (
          number: null,
          name: 'Io',
          point: localPoint,
          accuracy: local?.accuracyM,
          fresh: localFresh,
          status: locationOff
              ? 'Posizione Android non disponibile'
              : localFresh
              ? 'Posizione disponibile'
              : localPoint == null
              ? 'Ricerca GPS'
              : 'Ultima posizione',
        ),
      for (final peer in peers)
        _peerView(peer, peer.connected && freshAt(peer.ageMs)),
    ];
    _status = (
      sharing: lab.sharesPosition,
      busy: lab.positionShareBusy,
      locationOff: locationOff,
      error: lab.positionShareError,
      connection: lab.backgroundStatus,
      connections: peers.where((peer) => peer.connected).length,
      localHistory: lab.positionHistoryCount,
      remoteHistory: lab.remoteHistoryCount,
      historyFull: lab.positionHistoryFull,
    );
    _expiry?.cancel();
    final delay = nextExpiry;
    if (_presenting && delay != null) {
      _expiry = Timer(Duration(milliseconds: delay), _refresh);
    }
  }

  _MapParticipant _peerView(WifiDirectGroupPosition peer, bool fresh) {
    final point = peer.lat == null || peer.lon == null
        ? null
        : LatLng(peer.lat!, peer.lon!);
    return (
      number: peer.number,
      point: point,
      accuracy: peer.accuracy,
      fresh: fresh && point != null,
      name: peer.number == 0 ? 'Capogruppo' : 'Partecipante ${peer.number}',
      status: !peer.connected
          ? 'Scollegato'
          : point == null
          ? peer.historyCount > 0
                ? 'Storico ricevuto · in attesa del GPS live'
                : 'In attesa del GPS live'
          : fresh
          ? 'Posizione live'
          : 'Ultima posizione',
    );
  }

  void _frameGroup(List<_MapParticipant> points) {
    final positions = points.map((participant) => participant.point!).toSet();
    if (positions.length == 1) {
      _map.move(positions.single, 16);
    } else if (positions.isNotEmpty) {
      final viewport = _map.camera.nonRotatedSize;
      final padding = math.min(64.0, math.min(viewport.x, viewport.y) / 4);
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(positions.toList()),
          padding: EdgeInsets.all(padding),
          maxZoom: 16,
        ),
      );
    }
  }

  void _scheduleInitialFrame() {
    if (_manualCamera ||
        _framePending ||
        !_presenting ||
        !_participants.any(
          (participant) =>
              participant.point != null &&
              !_framedParticipants.contains(participant.number),
        )) {
      return;
    }
    _framePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _framePending = false;
      if (!mounted ||
          !_presenting ||
          _manualCamera ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final positions = _participants
          .where((participant) => participant.point != null)
          .toList();
      _framedParticipants.addAll(
        positions.map((participant) => participant.number),
      );
      _frameGroup(positions);
    });
  }

  Color _colour(ConvoyDesignTokens? tokens, int? number) => number == null
      ? tokens?.accent ?? Colors.blue
      : Color(ConvoyMeshService.colorForUser(number + 1));

  @override
  Widget build(BuildContext context) {
    final tokens = ConvoyDesignTokens.maybeOf(context);
    final currentRoute = ModalRoute.isCurrentOf(context) != false;
    if (currentRoute) _scheduleInitialFrame();
    final points = _participants
        .where((participant) => participant.point != null)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mappa gruppo Wi-Fi'),
        actions: [
          IconButton(
            tooltip: 'Inquadra gruppo',
            onPressed: points.isEmpty
                ? null
                : () {
                    _manualCamera = true;
                    _frameGroup(points);
                  },
            icon: const Icon(Icons.fit_screen),
          ),
        ],
      ),
      body: Column(
        children: [
          SwitchListTile(
            dense: true,
            title: const Text('Condividi la posizione con il gruppo'),
            subtitle: Text(
              _status.error ??
                  (_status.busy
                      ? 'Avvio GPS…'
                      : _status.sharing
                      ? _participants.first.status
                      : 'Condivisione disattivata'),
            ),
            secondary: _status.busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            value: _status.sharing,
            onChanged: _status.busy ? null : widget.lab.setPositionSharing,
          ),
          Text(
            '${_status.connection} · ${_status.connections} collegamenti attivi',
            textAlign: TextAlign.center,
          ),
          Text(
            'Storico in memoria · ${_status.localHistory} locali · ${_status.remoteHistory} ricevute',
          ),
          if (_status.historyFull)
            const Text(
              'Storico locale pieno · la posizione live continua ad aggiornarsi.',
            ),
          if (_status.sharing && _status.locationOff)
            TextButton(
              onPressed: widget.lab.openLocationSettings,
              child: const Text('Impostazioni Posizione'),
            ),
          if (_participants.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  for (final participant in _participants)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ActionChip(
                        avatar: Icon(
                          Icons.person,
                          color: _colour(tokens, participant.number),
                          size: 16,
                        ),
                        label: Text(
                          '${participant.name} · ${participant.status}',
                        ),
                        onPressed: participant.point == null
                            ? null
                            : () {
                                _manualCamera = true;
                                _map.move(participant.point!, _map.camera.zoom);
                              },
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: FlutterMap(
              mapController: _map,
              options: _options,
              children: [
                if (points.isEmpty)
                  const Center(child: Text('In attesa di una posizione live')),
                CircleLayer(
                  circles: [
                    for (final participant in points)
                      if (participant.accuracy case final accuracy?
                          when accuracy > 0 && accuracy <= 500)
                        CircleMarker(
                          point: participant.point!,
                          radius: accuracy,
                          useRadiusInMeter: true,
                          color: _colour(
                            tokens,
                            participant.number,
                          ).withValues(alpha: participant.fresh ? 0.12 : 0.04),
                          borderColor: _colour(
                            tokens,
                            participant.number,
                          ).withValues(alpha: 0.45),
                          borderStrokeWidth: 1,
                        ),
                  ],
                ),
                Builder(
                  builder: (context) => _markers(
                    MapCamera.of(context),
                    tokens,
                    points,
                    currentRoute,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _markers(
    MapCamera camera,
    ConvoyDesignTokens? tokens,
    List<_MapParticipant> points,
    bool currentRoute,
  ) {
    final size = camera.nonRotatedSize;
    final groups =
        <
          ({
            math.Point<double> anchor,
            bool visible,
            List<_MapParticipant> members,
          })
        >[];
    for (final participant in points) {
      final pixel = camera.latLngToScreenPoint(participant.point!);
      final visible =
          pixel.x >= 0 && pixel.y >= 0 && pixel.x < size.x && pixel.y < size.y;
      final match = groups
          .where(
            (group) =>
                visible &&
                group.visible &&
                group.anchor.distanceTo(pixel) <= 36,
          )
          .firstOrNull;
      if (match == null) {
        groups.add((anchor: pixel, visible: visible, members: [participant]));
      } else {
        match.members.add(participant);
      }
    }
    final layer = MarkerLayer(
      markers: [
        for (final group in groups.map((group) => group.members))
          Marker(
            point: group.first.point!,
            width: 164,
            height: 60,
            child: group.length == 1
                ? _marker(
                    tokens,
                    _colour(tokens, group.first.number),
                    group.first.name,
                    group.first.fresh,
                    isSelf: group.first.number == null,
                  )
                : Tooltip(
                    message: group
                        .map((participant) => participant.name)
                        .join(', '),
                    child: _marker(
                      tokens,
                      _colour(tokens, group.first.number),
                      '${group.length} qui',
                      group.any((participant) => participant.fresh),
                    ),
                  ),
          ),
      ],
    );
    if (_presenting && currentRoute) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_presenting) return;
        widget.lab.recordPositionMapOpened();
        for (final group in groups) {
          for (final participant in group.members) {
            widget.lab.recordPositionMarker(
              participant.number,
              visible: group.visible,
              grouped: group.members.length > 1,
            );
          }
        }
      });
    }
    return layer;
  }
}
