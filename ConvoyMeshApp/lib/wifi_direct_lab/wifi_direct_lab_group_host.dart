part of 'wifi_direct_lab_controller.dart';

class WifiDirectLabMember {
  const WifiDirectLabMember({
    required this.number,
    required this.status,
    required this.connected,
    required this.authorized,
    this.quality,
  });

  final int number;
  final String status;
  final bool connected;
  final bool authorized;
  final WifiDirectLabQuality? quality;
}

extension on WifiDirectLabController {
  Future<void> _createOwnedGroup() async {
    final id = _radioSessionId;
    final room = _inviteRoom;
    if (id == null ||
        room == null ||
        _waitingForWifi ||
        _groupStartPending ||
        _isGroupFormed) {
      return;
    }
    final epoch = _radioEpoch;
    _groupStartPending = true;
    try {
      final bridge = _platform as WifiDirectGroupOwnerBridge;
      await bridge.createOwnerGroup(id, room, _advertisedName);
      if (_isRadioEpochCurrent(epoch) && _isRadioSessionCurrent(id)) {
        _lastError = null;
      }
    } catch (_) {
      if (_isRadioEpochCurrent(epoch) && _isRadioSessionCurrent(id)) {
        _recordError(
          stage: 'create_p2p_group',
          code: 'P2P_HOST_UNAVAILABLE',
          message:
              'Android non ha ancora aperto il gruppo. Nuovo tentativo in attesa.',
        );
      }
    } finally {
      if (_isRadioEpochCurrent(epoch) && _isRadioSessionCurrent(id)) {
        _groupStartPending = false;
        if (!_isGroupFormed) _scheduleRecovery(id);
        _notify();
      }
    }
  }

  bool _receiveGroupNotice(String? payload) {
    switch (payload) {
      case 'LAB31_GROUP_ENDED':
        unawaited(_requestStop('group_ended_by_organizer', keepSynthetic: true));
        return true;
      case 'LAB31_REVOKED':
        unawaited(stopAll(reason: 'authorization_revoked'));
        return true;
    }
    if (payload == null || !payload.startsWith('LAB31_COUNTS:')) return false;
    final parts = payload.split(':');
    if (parts.length == 3) {
      final total = int.tryParse(parts[1]);
      final online = int.tryParse(parts[2]);
      if (total != null &&
          online != null &&
          online >= 2 &&
          online <= total &&
          total <= 3) {
        _receivedGroupCounts = (total, online);
        _notify();
      }
    }
    return true;
  }
}

class _WifiDirectLabGroupHost {
  _WifiDirectLabGroupHost(this.owner);

  final WifiDirectLabController owner;
  final listener = WifiDirectGroupListener();
  final _peers = <String, _HostedLabPeer>{};
  final _departed = <WifiDirectLabMember>[];
  int _nextNumber = 0;
  bool _closed = false;
  bool _accepting = false;
  final _fullReplies = <WifiDirectIncomingSocket>{};
  int? _lastFullLog;
  static const inviteTimeout = Duration(seconds: 45);
  static const queueTimeout = Duration(seconds: 50);
  ({String node, WifiDirectIncomingSocket socket, Timer timer})? _queued;
  String? _queuedHello;

  bool get hasWaitingJoin => _queued != null;

  WifiDirectLabController? get pending {
    for (final peer in _peers.values) {
      if (!peer.controller.hasTrustedPeer) return peer.controller;
    }
    return null;
  }

  bool get hasTrustedPeer =>
      _peers.values.any((peer) => peer.controller.hasTrustedPeer);

  (int, int) get counts => (
    1 + _peers.values.where((peer) => peer.controller.hasTrustedPeer).length,
    1 + _peers.values.where((peer) => peer.controller.isSocketOpen).length,
  );

  List<(int, LabHistoryStats)> get historyStats => [
    for (final peer in _peers.values)
      if (peer.controller._ledgerSync case final sync?)
        (peer.number, sync.stats),
  ];

  List<WifiDirectLabMember> get members => [
    for (final peer in _peers.values)
      WifiDirectLabMember(
        number: peer.number,
        status: _status(peer.controller),
        connected: peer.controller.isSocketOpen,
        authorized: peer.controller.hasTrustedPeer,
        quality: peer.controller.hasTrustedPeer
            ? peer.controller.quality
            : null,
      ),
    ..._departed,
  ];

  String _status(WifiDirectLabController peer) {
    if (!peer.hasTrustedPeer) return 'In attesa di autorizzazione';
    if (peer.isSocketOpen) return 'Connesso';
    if (owner._waitingForWifi) return 'Scollegato · in attesa del Wi-Fi';
    if (peer._groupSocketArmed || !owner.isGroupFormed) {
      return 'In riconnessione';
    }
    return 'Scollegato · in attesa del rientro';
  }

  Future<void> open(
    String id,
    WifiDirectGroupRole role,
    String host,
    int port,
  ) async {
    void failed() {
      if (_closed || !owner._isRadioSessionCurrent(id)) return;
      _accepting = false;
      owner._groupSocketArmed = false;
      owner._recordError(
        stage: 'group_tcp_listener',
        code: 'GROUP_LISTEN_FAILED',
        message: 'Il gruppo non riesce ad aprire il servizio TCP.',
      );
      unawaited(
        Future.wait([listener.close(), _clearWaiting()]).then((_) {
          if (owner._isRadioSessionCurrent(id)) owner._scheduleRecovery(id);
        }),
      );
    }

    if (role != WifiDirectGroupRole.groupOwner || host.isEmpty) {
      owner._recordError(
        stage: 'create_p2p_group',
        code: 'P2P_OWNER_REQUIRED',
        message: 'Questo telefono deve essere il Group Owner Android.',
      );
      await owner.stopAll(reason: 'p2p_owner_required');
      return;
    }
    _accepting = true;
    try {
      await listener.listen(host, port, _accept, failed);
      if (_accepting &&
          listener.port != null &&
          owner._isRadioSessionCurrent(id)) {
        owner._record(
          WifiDirectLabEventKind.lifecycle,
          data: {'state': 'group_listener_ready'},
        );
      }
    } catch (_) {
      failed();
    }
  }

  bool _accept(WifiDirectIncomingSocket socket, String line) {
    if (!_accepting || _closed || !line.startsWith('LAB31:')) return false;
    final node = line.substring('LAB31:'.length);
    final id = owner._radioSessionId;
    if (id == null ||
        !WifiDirectSyntheticFrame.validSyntheticNodeId(node) ||
        node == owner._localNodeId) {
      return false;
    }
    return _acceptPeer(socket, node, id);
  }

  bool _acceptPeer(
    WifiDirectIncomingSocket socket,
    String node,
    String id, {
    String? firstInvite,
  }) {
    var peer = _peers[node];
    if (peer == null) {
      if (_peers.length + (_queued == null ? 0 : 1) >= 2 ||
          node == _queued?.node) {
        if (_fullReplies.length >= 2) return false;
        _fullReplies.add(socket);
        unawaited(
          _finishJoin(socket, 'FULL').whenComplete(() {
            _fullReplies.remove(socket);
          }),
        );
        final now = owner._elapsedMs();
        if (_lastFullLog == null || now - _lastFullLog! >= 2000) {
          _lastFullLog = now;
          owner._record(
            WifiDirectLabEventKind.lifecycle,
            data: {'state': 'group_join_full'},
          );
        }
        return true;
      }
      if (pending != null) {
        _waitForApproval(socket, node);
        return true;
      }
      final transport = _HostedLabTransport();
      final controller =
          WifiDirectLabController(
              platform: owner._platform,
              socketTransport: transport,
              observePlatform: false,
              diagnostics: owner._syntheticRadio ? null : owner.diagnostics,
            )
            .._syntheticHost = owner
            .._syntheticRadio = owner._syntheticRadio
            .._inboundPeerNode = node
            .._organizer = true
            .._inviteRoom = owner._inviteRoom
            .._radioSessionId = id
            .._ledgerLocal = owner._ledgerLocal
            .._positionLocal = owner._positionLocal
            .._localNodeId = owner._localNodeId
            .._localGroupName = owner._localGroupName
            .._environment = owner._environment;
      controller._backgroundStarted = controller._elapsedMs();
      controller._labTick = Timer.periodic(const Duration(seconds: 5), (_) {
        controller._environment = owner._environment;
        unawaited(controller._sampleBackground());
      });
      peer = _HostedLabPeer(++_nextNumber, transport, controller);
      controller._hostedDiagnosticSlot = peer.number;
      _peers[node] = peer;
      controller.addListener(() => _peerChanged(node));
      owner._record(
        WifiDirectLabEventKind.lifecycle,
        data: {'state': 'group_peer_pending', 'participant': peer.number},
      );
    }
    final controller = peer.controller;
    if (controller._groupSocketArmed ||
        controller._socketCleanup != null ||
        !controller._isRadioSessionCurrent(id)) {
      return false;
    }
    peer.transport
      ..incoming = socket
      ..firstInvite = firstInvite;
    controller._isGroupFormed = true;
    controller._groupRole = WifiDirectGroupRole.groupOwner;
    unawaited(
      controller._openSocketForGroup(
        sessionId: id,
        role: WifiDirectGroupRole.groupOwner,
        ownerHost: owner._ownerHost,
        port: socket.port,
      ),
    );
    return true;
  }

  void _waitForApproval(WifiDirectIncomingSocket socket, String node) {
    final timer = Timer(owner._groupJoinQueueTimeout, () {
      unawaited(_clearWaiting('TIMEOUT'));
      owner._record(
        WifiDirectLabEventKind.lifecycle,
        data: {'state': 'group_join_wait_timeout'},
      );
    });
    _queued = (node: node, socket: socket, timer: timer);
    socket.bind(
      line: (line) {
        // The guest sends only its commitment before the host's first frame.
        if (_queuedHello == null && _inviteCommitment.hasMatch(line)) {
          _queuedHello = line;
        } else {
          unawaited(_clearWaiting());
        }
      },
      disconnected: (_) => unawaited(_clearWaiting()),
      failed: (_, _) => unawaited(_clearWaiting()),
    );
    unawaited(
      socket.sendJsonLine('LAB33_WAIT').catchError((Object _) async {
        if (identical(_queued?.socket, socket)) {
          await _clearWaiting();
        }
      }),
    );
    owner._record(
      WifiDirectLabEventKind.lifecycle,
      data: {'state': 'group_join_waiting'},
    );
  }

  static final _inviteCommitment = RegExp(r'^G1C:[0-9a-f]{64}$');

  void _promoteWaiting() {
    final entry = _queued;
    final id = owner._radioSessionId;
    if (entry == null ||
        id == null ||
        !_accepting ||
        _closed ||
        pending != null) {
      return;
    }
    final hello = _queuedHello;
    _queued = null;
    _queuedHello = null;
    entry.timer.cancel();
    if (!_acceptPeer(entry.socket, entry.node, id, firstInvite: hello)) {
      unawaited(entry.socket.close());
    }
  }

  Future<void> _clearWaiting([String? outcome]) async {
    final entry = _queued;
    if (entry == null) return;
    _queued = null;
    _queuedHello = null;
    entry.timer.cancel();
    owner._notify();
    if (outcome == null) {
      await entry.socket.close();
    } else {
      await _finishJoin(entry.socket, outcome);
    }
  }

  Future<void> _finishJoin(
    WifiDirectIncomingSocket socket,
    String outcome,
  ) async {
    try {
      await socket
          .sendJsonLine('LAB33_$outcome')
          .timeout(const Duration(milliseconds: 250));
    } catch (_) {
      // The socket may already have disconnected.
    } finally {
      await socket.close();
    }
  }

  void _peerChanged(String node) {
    if (_closed) return;
    final peer = _peers[node];
    if (peer == null) return;
    final controller = peer.controller;
    while (peer.forwardedLogs < controller._logs.length) {
      final event = controller._logs[peer.forwardedLogs++];
      owner._record(
        event.kind,
        layer: event.layer,
        data: {...event.data, 'participant': peer.number},
      );
    }
    if (!controller.isBackgroundLab && !controller.radioOperationPending) {
      _peers.remove(node);
      if (controller.peerLeftGroup) {
        _rememberDeparture(peer.number, 'Uscito dal gruppo');
      }
      scheduleMicrotask(controller.dispose);
    }
    _promoteWaiting();
    _broadcastCounts();
    owner._notify();
  }

  void _broadcastCounts() {
    final current = counts;
    for (final peer in _peers.values) {
      final controller = peer.controller;
      if (!controller.isSocketOpen) {
        peer.lastCounts = null;
      } else if (peer.lastCounts != current) {
        peer.lastCounts = current;
        final message = controller._pairing!.seal(
          'LAB31_COUNTS:${current.$1}:${current.$2}',
        );
        controller._sendProof(message, controller._socketGeneration);
      }
    }
  }

  void _rememberDeparture(int number, String status) {
    if (_departed.length == 2) _departed.removeAt(0);
    _departed.add(
      WifiDirectLabMember(
        number: number,
        status: status,
        connected: false,
        authorized: false,
      ),
    );
    owner._record(
      WifiDirectLabEventKind.lifecycle,
      data: {'state': 'group_peer_departed', 'participant': number},
    );
  }

  Future<void> remove(int number) async {
    String? node;
    for (final entry in _peers.entries) {
      if (entry.value.number == number) {
        node = entry.key;
        break;
      }
    }
    if (node == null) return;
    final peer = _peers.remove(node)!;
    final authorized = peer.controller.hasTrustedPeer;
    if (peer.controller._syntheticMemberSlot case final slot?) {
      owner._activeSyntheticExperiment?.revoke(slot);
    }
    if (authorized) {
      _rememberDeparture(number, 'Autorizzazione revocata');
    } else {
      _rememberDeparture(number, 'Ingresso rifiutato');
      if (peer.transport.incoming case final socket?) {
        await _finishJoin(socket, 'REJECTED');
      }
    }
    _promoteWaiting();
    _broadcastCounts();
    owner._notify();
    await peer.controller.stopAll(reason: 'authorization_revoked');
    peer.controller.dispose();
  }

  Future<bool> sendProbe(int number) async {
    for (final peer in _peers.values) {
      if (peer.number == number && peer.controller.isSocketOpen) {
        return peer.controller.sendSingleProbe(userConsented: true);
      }
    }
    return false;
  }

  Future<void> suspend() async {
    _accepting = false;
    await Future.wait([
      listener.close(),
      _clearWaiting(),
      for (final socket in _fullReplies.toList()) socket.close(),
      for (final peer in _peers.values.toList())
        peer.controller._dropBackgroundSocket('group_radio_lost'),
    ]);
  }

  Future<void> close({bool notifyPeers = false}) async {
    _closed = true;
    _accepting = false;
    final peers = _peers.values.toList();
    _peers.clear();
    await Future.wait([
      listener.close(),
      _clearWaiting(),
      for (final socket in _fullReplies.toList()) socket.close(),
      for (final peer in peers) _closePeer(peer, notifyPeers),
    ]);
  }

  Future<void> _closePeer(_HostedLabPeer peer, bool notify) async {
    await peer.controller.stopAll(
      reason: notify ? 'group_ended_by_organizer' : 'group_transport_closed',
    );
    peer.controller.dispose();
  }
}

class _HostedLabPeer {
  _HostedLabPeer(this.number, this.transport, this.controller);

  final int number;
  final _HostedLabTransport transport;
  final WifiDirectLabController controller;
  (int, int)? lastCounts;
  int forwardedLogs = 0;
}

/// Binds an already accepted socket to the existing per-peer controller.
class _HostedLabTransport implements WifiDirectSocketTransport {
  WifiDirectIncomingSocket? incoming;
  String? firstInvite;

  @override
  bool get isSocketOpen => incoming?.isSocketOpen ?? false;

  @override
  int? get boundPort => incoming?.port;

  @override
  Future<void> startGroupOwnerServer({
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) async {
    final socket = incoming;
    if (socket == null) {
      onSocketError(
        'GROUP_PEER_SOCKET_MISSING',
        'Connessione del partecipante assente.',
      );
      return;
    }
    socket.bind(
      line: onLineReceived,
      disconnected: onSocketDisconnected,
      failed: onSocketError,
    );
    onSocketOpen(socket.port);
    final hello = firstInvite;
    firstInvite = null;
    if (hello != null) await onLineReceived(hello);
  }

  @override
  Future<void> connectAsClient({
    required String host,
    required int port,
    required void Function(int) onSocketOpen,
    required FutureOr<void> Function(String) onLineReceived,
    required void Function(String) onSocketDisconnected,
    required void Function(String, String) onSocketError,
  }) => throw UnsupportedError(
    'Only the group listener accepts hosted connections',
  );

  @override
  Future<void> sendJsonLine(String jsonLine) async {
    final socket = incoming;
    if (socket == null) throw StateError('Hosted peer socket closed');
    await socket.sendJsonLine(jsonLine);
  }

  @override
  Future<void> close({bool graceful = false}) async {
    final socket = incoming;
    incoming = null;
    await socket?.close(graceful: graceful);
  }
}
