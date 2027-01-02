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
  bool preview,
  bool busy,
  String? error,
  String? previewError,
  bool sharedFix,
  LabGpsHealth gpsHealth,
  String? gpsRecoveryResult,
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
  Map<int?, List<LedgerPoint>> _tracks = const {};
  Timer? _expiry;
  bool _basemapOptedIn = false;
  bool _basemapReady = false;
  bool _routeCurrent = false;
  Timer? _basemapPoll;
  Timer? _networkCheck;
  _WifiBasemapProvider? _basemap;

  bool get _mayUseBasemap => _basemapOptedIn && _presenting &&
      _routeCurrent && widget.lab.canSharePosition;

  bool get _presenting => widget.visible && _foreground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.lab.addListener(_refresh);
    _readModel();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeCurrent = ModalRoute.isCurrentOf(context) != false;
    _syncBasemap();
  }

  void _syncBasemap() {
    if (!_mayUseBasemap) {
      _basemapPoll?.cancel();
      _basemapPoll = null;
      _dropBasemap();
    } else if (_basemapPoll == null) {
      _basemapPoll = Timer.periodic(const Duration(seconds: 2), _checkBasemap);
      unawaited(_checkBasemap(_basemapPoll!));
    }
  }

  void _dropBasemap() {
    _basemapReady = false;
    final provider = _basemap;
    _basemap = null;
    provider?.dispose();
  }

  Future<void> _checkBasemap(Timer poll) async {
    bool current() => mounted && _mayUseBasemap && identical(_basemapPoll, poll);
    if (!current() || identical(_networkCheck, poll)) return;
    _networkCheck = poll;
    try {
      final available = await _WifiBasemapProvider.available();
      if (!current()) return;
      if (!available) {
        if (_basemap != null) setState(_dropBasemap);
        return;
      }
      if (_basemap != null) return;
      late final _WifiBasemapProvider provider;
      provider = _basemap = _WifiBasemapProvider(() => current() &&
          identical(_basemap, provider) && ModalRoute.of(context)?.isCurrent != false);
      final opened = await provider.open();
      if (!current() || !identical(provider, _basemap)) return;
      if (opened) {
        setState(() => _basemapReady = true);
      } else {
        _dropBasemap();
      }
    } finally {
      if (identical(_networkCheck, poll)) _networkCheck = null;
    }
  }

  @override
  void didUpdateWidget(covariant _WifiPositionMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (!widget.visible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !widget.visible) {
            unawaited(widget.lab.setPersonalPositionPreview(false));
          }
        });
      }
      _readModel();
      _syncBasemap();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    final hadBasemap = _basemapReady;
    _syncBasemap();
    if (_presenting) {
      setState(_readModel);
    } else {
      _expiry?.cancel();
      if (hadBasemap) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.lab.removeListener(_refresh);
    _expiry?.cancel();
    _basemapPoll?.cancel();
    _basemapPoll = null;
    _dropBasemap();
    _map.dispose();
    super.dispose();
  }

  void _refresh() {
    final hadBasemap = _basemapReady;
    final optedIn = _basemapOptedIn;
    if (!widget.lab.canSharePosition) _basemapOptedIn = false;
    _syncBasemap();
    if (!_presenting) return;
    final previous = _participants;
    final status = _status;
    final tracks = _tracks;
    _readModel();
    if (hadBasemap != _basemapReady || optedIn != _basemapOptedIn ||
        !listEquals(previous, _participants) ||
        status != _status ||
        tracks.length != _tracks.length ||
        _tracks.entries.any(
          (entry) => !listEquals(tracks[entry.key], entry.value),
        )) {
      setState(() {});
    }
  }

  void _readModel() {
    final lab = widget.lab;
    final peers = lab.groupPositions;
    final local = lab.localPosition;
    final shared = lab.sharedPosition;
    final locationOff = lab.positionServiceAvailable == false;
    final localPoint = shared != null
        ? _trackCoordinate(shared.point)
        : local?.lat == null || local?.lon == null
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
        localPoint != null &&
        !locationOff &&
        !lab.positionProviderInterrupted &&
        freshAt(shared?.ageMs ?? lab.localPositionAgeMs);
    _participants = [
      if (lab.sharesPosition || lab.previewsPersonalPosition)
        (
          number: null,
          name: shared != null || localPoint == null && lab.sharesPosition
              ? 'Io'
              : 'Io (solo locale)',
          point: localPoint,
          accuracy: shared == null
              ? local?.accuracyM
              : shared.point.accuracyDm / 10,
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
    _tracks = {
      null: lab.personalPositionTrack,
      for (final peer in peers) peer.number: lab.peerPositionTrack(peer.number),
    };
    _status = (
      sharing: lab.sharesPosition,
      preview: lab.keepsPersonalPositionPreview,
      busy: lab.positionShareBusy,
      error: lab.positionShareError,
      previewError: lab.positionPreviewError,
      sharedFix: shared != null,
      gpsHealth: lab.gpsHealth,
      gpsRecoveryResult: lab.gpsRecoveryResult,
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
      name: peer.name ?? (peer.number == 0 ? 'Capogruppo' : 'Partecipante ${peer.number}'),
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

  LatLng _trackCoordinate(LedgerPoint point) =>
      LatLng(point.latE7 / 10000000, point.lonE7 / 10000000);

  void _frameGroup(Iterable<LatLng> points) {
    final positions = points.toSet();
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

  Map<int?, LatLng> _frameAnchors() => {
    for (final entry in _tracks.entries)
      if (entry.value.isNotEmpty) entry.key: _trackCoordinate(entry.value.last),
    for (final participant in _participants)
      if (participant.point != null) participant.number: participant.point!,
  };

  void _scheduleInitialFrame() {
    if (_manualCamera ||
        _framePending ||
        !_presenting ||
        _frameAnchors().keys.every(_framedParticipants.contains)) {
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
      final positions = _frameAnchors();
      _framedParticipants.addAll(positions.keys);
      _frameGroup(positions.values);
    });
  }

  Color _colour(ConvoyDesignTokens? tokens, int? number) => number == null
      ? tokens?.accent ?? Colors.blue
      : Color(ConvoyMeshService.colorForUser(number + 1));

  List<Polyline> _trackLines(ConvoyDesignTokens? tokens) {
    final lines = <Polyline>[];
    final observe =
        _presenting &&
        ModalRoute.isCurrentOf(context) != false &&
        widget.lab.diagnostics?.collecting == true;
    for (final entry in _tracks.entries) {
      final colour = _colour(tokens, entry.key);
      var segment = <LatLng>[];
      var fullyConsented = true;
      final selfGeometry = <List<int>>[];
      var vertices = 0, segments = 0, omitted = 0;
      var accuracyCuts = 0, streamCuts = 0, idCuts = 0;
      var timeCuts = 0, longitudeCuts = 0, identical = 0;

      void finishSegment() {
        if (segment.length >= 2) {
          if (observe) {
            vertices += segment.length;
            segments++;
            if (entry.key == null) {
              if (fullyConsented) {
                for (var index = 0; index < segment.length; index++) {
                  final point = segment[index];
                  selfGeometry.add([
                    (point.latitude * 1e7).round(),
                    (point.longitude * 1e7).round(),
                    if (index == 0) 1 else 0,
                  ]);
                }
              } else {
                omitted++;
              }
            }
          }
          lines.add(
            Polyline(
              points: segment,
              strokeWidth: 3,
              color: colour.withValues(alpha: 0.65),
            ),
          );
        }
        segment = [];
        fullyConsented = true;
      }

      LedgerPoint? previous;
      for (final point in entry.value) {
        if (point.accuracyDm > LabPositionHistory.maxTrackAccuracyDm) {
          if (observe) accuracyCuts++;
          finishSegment();
          previous = null;
          continue;
        }
        if (previous != null) {
          final gap = point.timeOffsetMs - previous.timeOffsetMs;
          // Enumerate the existing renderer's first matching condition.
          if (point.stream != previous.stream) {
            if (observe) streamCuts++;
            finishSegment();
          } else if (point.key.pointId != previous.key.pointId + 1) {
            if (observe) idCuts++;
            finishSegment();
          } else if (gap <= 0 || gap > LabPositionHistory.maxTrackGapMs) {
            if (observe) timeCuts++;
            finishSegment();
          } else if ((point.lonE7 - previous.lonE7).abs() > 1800000000) {
            if (observe) longitudeCuts++;
            finishSegment();
          }
        }
        final coordinate = _trackCoordinate(point);
        if (segment.isEmpty || segment.last != coordinate) {
          segment.add(coordinate);
          if (observe &&
              entry.key == null &&
              !widget.lab.capturedDiagnosticPoint(point.key.pointId)) {
            fullyConsented = false;
          }
        } else if (observe) {
          identical++;
        }
        previous = point;
      }
      finishSegment();
      if (observe) {
        widget.lab.diagnostics!.recordTrack(
          peerSlot: entry.key,
          selfGeometry: selfGeometry,
          counts: {
            'processed': entry.value.length,
            'vertices': vertices,
            'segments': segments,
            'segments_omitted': omitted,
            'cut_accuracy': accuracyCuts,
            'cut_stream': streamCuts,
            'cut_id_gap': idCuts,
            'cut_time': timeCuts,
            'cut_longitude': longitudeCuts,
            'skip_identical': identical,
          },
        );
      }
    }
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ConvoyDesignTokens.maybeOf(context);
    final currentRoute = _routeCurrent;
    final basemap = _basemapReady && _mayUseBasemap ? _basemap : null;
    if (currentRoute) _scheduleInitialFrame();
    final points = _participants
        .where((participant) => participant.point != null)
        .toList();
    final lines = _trackLines(tokens);
    final hasHistory = _tracks.values.any((track) => track.isNotEmpty);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mappa gruppo Wi-Fi'),
        actions: [
          IconButton(
            tooltip: 'Inquadra gruppo',
            onPressed: points.isEmpty && !hasHistory
                ? null
                : () {
                    _manualCamera = true;
                    _frameGroup([
                      for (final participant in points) participant.point!,
                      for (final track in _tracks.values)
                        ...track.map(_trackCoordinate),
                    ]);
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
                      ? 'Verifica autorizzazioni…'
                      : _status.sharing
                      ? _status.sharedFix
                            ? 'Condivisione attiva · ${_participants.first.status}'
                            : 'Condivisione attiva · in attesa di un nuovo fix'
                      : _status.preview
                      ? 'Condivisione disattivata · GPS solo su questo telefono'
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
          if (!_status.sharing)
            TextButton(
              onPressed: _status.busy
                  ? null
                  : () =>
                        widget.lab.setPersonalPositionPreview(!_status.preview),
              child: Text(
                _status.preview
                    ? 'Ferma GPS personale'
                    : 'Mostra la mia posizione',
              ),
            ),
          if (_status.previewError case final error? when !_status.sharing)
            Text(error),
          Row(
            children: [
              Expanded(
                child: Text(_status.gpsRecoveryResult ?? switch (_status.gpsHealth) {
                  LabGpsHealth.idle => 'GPS non richiesto',
                  LabGpsHealth.acquiring => 'GPS in acquisizione',
                  LabGpsHealth.ready => 'GPS pronto',
                  LabGpsHealth.permission => 'Serve il permesso Posizione',
                  LabGpsHealth.locationOff => 'Posizione Android disattivata',
                  LabGpsHealth.interrupted => 'Flusso GPS interrotto',
                  LabGpsHealth.silent => 'Nessuna nuova misura GPS',
                  LabGpsHealth.unusable => 'Misure GPS senza un fix utilizzabile',
                  LabGpsHealth.recovering => 'Ripristino GPS in corso',
                }),
              ),
              TextButton(
                key: const Key('wifi-gps-recovery'),
                onPressed: !_presenting || _status.busy ? null : switch (_status.gpsHealth) {
                  LabGpsHealth.permission => widget.lab.openAppSettings,
                  LabGpsHealth.locationOff => () => widget.lab.openLocationSettings(
                    resumePersonalPreview: _status.preview,
                  ),
                  LabGpsHealth.interrupted || LabGpsHealth.silent =>
                    widget.lab.retryPositionProvider,
                  _ => null,
                },
                child: Text(switch (_status.gpsHealth) {
                  LabGpsHealth.permission => 'Permessi app',
                  LabGpsHealth.locationOff => 'Impostazioni Posizione',
                  _ => 'Ripristina GPS',
                }),
              ),
            ],
          ),
          SwitchListTile(
            key: const Key('wifi-basemap-opt-in'),
            dense: true,
            title: Text(_basemapOptedIn && basemap == null
                ? 'Cartografia online · in attesa di Internet'
                : 'Cartografia online'),
            subtitle: const Text(
              'OpenStreetMap riceve il tuo IP e l’area visibile, che può rivelare la posizione.',
            ),
            value: _basemapOptedIn,
            onChanged: _presenting && currentRoute && widget.lab.canSharePosition
                ? (enabled) => setState(() {
                    _basemapOptedIn = enabled;
                    _syncBasemap();
                  })
                : null,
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
                        onPressed: _participantAnchor(participant) == null
                            ? null
                            : () {
                                final anchor = _participantAnchor(participant);
                                if (anchor == null) return;
                                _manualCamera = true;
                                _map.move(anchor, _map.camera.zoom);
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
                if (basemap != null)
                  TileLayer(
                    key: ObjectKey(basemap),
                    tileProvider: basemap,
                    panBuffer: 0,
                    keepBuffer: 0,
                  ),
                if (points.isEmpty && lines.isEmpty)
                  Center(
                    child: Text(
                      hasHistory
                          ? 'Storico disponibile · percorso ancora incompleto'
                          : 'In attesa di una posizione live',
                    ),
                  ),
                if (lines.isNotEmpty) PolylineLayer(polylines: lines),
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
                if (basemap != null)
                  SimpleAttributionWidget(
                    source: const Text('OpenStreetMap contributors'),
                    onTap: basemap.openAttribution,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  LatLng? _participantAnchor(_MapParticipant participant) {
    final last = _tracks[participant.number]?.lastOrNull;
    return participant.point ?? (last == null ? null : _trackCoordinate(last));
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
      final sharedSelf = _status.sharedFix;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_presenting) return;
        widget.lab.recordPositionMapOpened();
        for (final group in groups) {
          for (final participant in group.members) {
            if (participant.number == null && !sharedSelf) continue;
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
