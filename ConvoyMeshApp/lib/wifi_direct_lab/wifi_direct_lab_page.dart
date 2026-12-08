import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'wifi_direct_group_onboarding.dart';
import 'package:permission_handler/permission_handler.dart';

import '../ledger/lab_history.dart';
import 'wifi_direct_lab_controller.dart';
import 'wifi_direct_lab_models.dart';
import 'wifi_direct_lab_pairing.dart';
import 'wifi_direct_synthetic_ledger.dart';

/// Isolated Flutter application root for the Wi-Fi Direct Offline Lab.
///
/// Mounting this widget never instantiates `AppShell`, `ConvoyMeshService`,
/// `BackgroundRuntimeService`, `LocationFusionService`, or PostHog uploaders.
class WifiDirectOfflineLabApp extends StatelessWidget {
  const WifiDirectOfflineLabApp({
    super.key,
    this.controller,
  });

  final WifiDirectLabController? controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Convoy Wi-Fi Direct LAB',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1B5E20),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: WifiDirectLabPage(controller: controller),
    );
  }
}

class WifiDirectLabPage extends StatefulWidget {
  const WifiDirectLabPage({
    super.key,
    this.controller,
    this.integratedMode = false,
    this.shellOwnsSession = false,
  });

  final WifiDirectLabController? controller;
  final bool integratedMode;
  /// The integrated shell is the sole owner of cleanup and app lifecycle.
  final bool shellOwnsSession;

  @override
  State<WifiDirectLabPage> createState() => _WifiDirectLabPageState();
}

class _WifiDirectLabPageState extends State<WifiDirectLabPage>
    with WidgetsBindingObserver {
  late WifiDirectLabController _controller;
  late bool _ownsController;
  bool _probeSendConsented = false;
  bool _exitInProgress = false;
  final _labCode = TextEditingController();

  Future<void> _returnToOutdoor() async {
    if (_exitInProgress) return;
    _exitInProgress = true;
    try {
      if (!widget.shellOwnsSession) {
        await _controller.stopAll(reason: 'return_to_outdoor');
      }
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(widget.shellOwnsSession &&
            (_controller.isBackgroundLab || _controller.isGroupFormed));
      }
    } finally {
      _exitInProgress = false;
    }
  }

  @override
  void initState() {
    super.initState();
    if (!widget.shellOwnsSession) WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? WifiDirectLabController();
    _controller.addListener(_onChanged);
    unawaited(_controller.refreshEnvironment());
  }

  @override
  void didUpdateWidget(WifiDirectLabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _controller.removeListener(_onChanged);
      if (_ownsController) {
        _controller.dispose();
      }
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? WifiDirectLabController();
      _controller.addListener(_onChanged);
      unawaited(_controller.refreshEnvironment());
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(_controller.onAppLifecycleStateChanged(state));
  }

  @override
  void dispose() {
    _labCode.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onChanged);
    if (_ownsController) {
      _controller.dispose();
    } else if (!widget.shellOwnsSession) {
      unawaited(_controller.stopAll(reason: 'page_disposed'));
    }
    super.dispose();
  }

  Future<void> _confirmAndConnectPeer(String peerId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Conferma connessione a $peerId'),
        content: Text(
          'Stai per richiedere una connessione Wi-Fi Direct locale a $peerId.\n\n'
          '• Nessuna connessione automatica a sconosciuti.\n'
          '• Verranno scambiati solo probe sintetici e ACK con nonce.\n'
          '• Il collegamento scambia solo dati sintetici. Il nome Convoy è visibile in scoperta solo a scelta dell’utente e non autentica il peer.',
        ),
        actions: [
          TextButton(
            key: const Key('wfd_cancel_connect_button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            key: const Key('wfd_confirm_connect_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Acconsento e connetti'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _controller.requestConnect(
        peerId: peerId,
        userConsented: true,
      );
    }
  }

  Future<void> _copyJsonlToClipboard() async {
    final jsonl = _controller.exportJsonl();
    await Clipboard.setData(ClipboardData(text: jsonl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Log JSONL sintetico copiato (${_controller.logs.length} eventi, 0 MAC/SSID/coordinate).',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final env = _controller.environment;
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !widget.integratedMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.integratedMode) {
          unawaited(_returnToOutdoor());
        }
      },
      child: Scaffold(
      appBar: AppBar(
        leading: widget.integratedMode
            ? IconButton(
                key: const Key('wfd_return_to_outdoor'),
                tooltip: widget.shellOwnsSession ? 'Torna a Convoy' : 'Chiudi LAB e torna a Convoy',
                onPressed: _exitInProgress ? null : _returnToOutdoor,
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        title: const Text('Convoy Wi-Fi Direct LAB', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.shellOwnsSession && _controller.isGroupFormed)
            IconButton(
              key: const Key('wfd_keep_group'),
              tooltip: 'Torna a Convoy mantenendo il gruppo',
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.apps),
            ),
          IconButton(
            key: const Key('wfd_appbar_stop_button'),
            tooltip: 'Stop e chiudi risorse',
            onPressed: () => _controller.stopAll(reason: 'manual_stop'),
            icon: const Icon(Icons.stop_circle_outlined),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_controller.stopIncomplete)
              Text(_controller.canDetachSyntheticRadio
                      ? 'Chiusura Wi-Fi Direct da confermare. Premi Riprova distacco.'
                      : 'Chiusura Wi-Fi Direct da confermare. Premi Stop per riprovare.',
                  style: TextStyle(color: scheme.error)),
            _buildGroupCard(scheme),
            _buildSyntheticLedger(),
            const SizedBox(height: 10),
            if (!env.locationServiceEnabled)
              OutlinedButton.icon(
                onPressed: _controller.openLocationSettings,
                icon: const Icon(Icons.location_searching),
                label: const Text('Impostazioni Posizione'),
              ),
            if (env.wifiDirectFeatureSupported && !env.requiredRuntimePermissionGranted)
              OutlinedButton.icon(
                onPressed: _controller.requestPermission,
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('Consenti Wi-Fi Direct'),
              ),
            Card(
              child: ExpansionTile(
                key: const Key('wfd_advanced_diagnostics'),
                title: const Text('Diagnostica avanzata'),
                maintainState: true,
                children: [
                  _buildIsolationBanner(scheme),
                  if (_controller.lastError != null)
                    _buildErrorBanner(_controller.lastError!, scheme),
                  _buildEnvironmentCard(env, scheme),
                  _buildBackgroundLabCard(),
                  if (_controller.ledgerLocalCount != null) _buildHistoryCard(),
                  _buildDiscoveryAndPeersCard(env, scheme),
                  _buildSocketAndProbesCard(scheme),
                  _buildEventLogCard(scheme),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Future<void> _openSyntheticLedger() async {
    LabLedgerSlot? slot;
    var code = '';
    var inputVersion = 0;
    final selection = await showDialog<(LabLedgerSlot, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Avvia replica sintetica'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<LabLedgerSlot>(
                key: const Key('wfd_p3_slot'),
                value: slot,
                hint: const Text('Scegli uno slot distinto'),
                items: [
                  for (final item in LabLedgerSlot.values)
                    DropdownMenuItem(value: item, child: Text(item.name.toUpperCase())),
                ],
                onChanged: (value) => update(() => slot = value),
              ),
              TextFormField(
                key: ValueKey('wfd_p3_code_$inputVersion'),
                initialValue: code,
                maxLength: 32,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Codice esperimento (32 caratteri)'),
                onChanged: (text) => update(() => code = text.trim().toLowerCase()),
              ),
              TextButton(
                onPressed: () => update(() {
                  code = WifiDirectLabPairing.newCode();
                  inputVersion++;
                }),
                child: const Text('Genera codice da condividere offline'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
            FilledButton(
              key: const Key('wfd_p3_confirm'),
              onPressed: slot == null || !WifiDirectLabPairing.isCode(code)
                  ? null : () => Navigator.pop(context, (slot!, code)),
              child: const Text('Attiva P3'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selection == null) return;
    _controller.startSyntheticLedger(slot: selection.$1, code: selection.$2);
  }

  Widget _buildSyntheticLedger() {
    final slot = _controller.syntheticLedgerSlot;
    if (slot == null) {
      return _controller.canStartSyntheticLedger
          ? TextButton(
              key: const Key('wfd_p3_start'),
              onPressed: _openSyntheticLedger,
              child: const Text('Prova replica sintetica P3'),
            )
          : const SizedBox.shrink();
    }
    final history = _controller.syntheticLedgerHistory;
    final contacts = _controller.syntheticLedgerContacts;
    return Card(
      child: ExpansionTile(
        key: const Key('wfd_p3_panel'),
        initiallyExpanded: true,
        title: Text('Replica sintetica · slot ${slot.name.toUpperCase()}'),
        subtitle: Text(
          '${history.length} punti · ${_controller.syntheticLedgerConflicts} conflitti · '
          '${contacts.length} collegamenti P3',
        ),
        children: [
          if (_controller.canStartGroup) const Text('Radio libera. Crea o unisciti a un nuovo gruppo.'),
          for (final entry in contacts.entries)
            Text('Peer ${entry.key.name.toUpperCase()} · scope ${entry.value.map((id) => id.substring(6).toUpperCase()).join(", ")}'),
          for (final author in LabLedgerSlot.values)
            Text('${author.name.toUpperCase()} · ${history.where((p) => p.originId == "synth-${author.name}").length}'),
          if (_controller.syntheticLedgerFull) const Text('Capacità locale raggiunta'),
          Wrap(
            children: [
              TextButton(
                key: const Key('wfd_p3_add'),
                onPressed: _controller.syntheticLedgerFull ? null : () => _controller.appendSyntheticLedger(),
                child: const Text('Genera punto'),
              ),
              TextButton(
                key: const Key('wfd_p3_gap'),
                onPressed: _controller.syntheticLedgerFull ? null :
                    () => _controller.appendSyntheticLedger(breakBefore: true),
                child: const Text('Genera con lacuna'),
              ),
              TextButton(
                key: const Key('wfd_p3_detach'),
                onPressed: _controller.canDetachSyntheticRadio ? _controller.detachSyntheticRadio : null,
                child: Text(_controller.stopIncomplete ? 'Riprova distacco' : 'Distacca solo radio'),
              ),
              TextButton(
                key: const Key('wfd_p3_stop'),
                onPressed: _controller.stopAll,
                child: const Text('Stop esperimento'),
              ),
            ],
          ),
          if (history.isNotEmpty)
            ExpansionTile(
              title: const Text('Identità e segmenti'),
              children: [
                SelectableText([
                  for (final point in history)
                    '${point.key} · segmento ${point.segmentId}',
                ].join('\n')),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _openGroup({required bool organizer}) async {
    if (!_controller.canStartGroup) return;
    var room = WifiDirectGroupOnboarding.roomCode();
    if (!organizer) {
      final entered = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          String value = '';
          return AlertDialog(
            title: const Text('Unisciti al gruppo'),
            content: TextField(
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 2,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Codice gruppo (2 cifre)'),
              onChanged: (text) => value = text,
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Annulla')),
              FilledButton(onPressed: () => Navigator.of(dialogContext).pop(value),
                  child: const Text('Cerca')),
            ],
          );
        },
      );
      if (!mounted || entered == null) return;
      if (!WifiDirectGroupOnboarding.validRoom(entered)) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Il codice del gruppo deve avere due cifre.')));
        return;
      }
      room = entered;
    }
    if (_controller.environment.sdkInt >= 33 &&
        !(await Permission.notification.request()).isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Concedi Notifiche per fermare il gruppo anche a schermo spento.'),
        ));
      }
      return;
    }
    if (mounted) await _controller.startGroup(organizer: organizer, room: room);
  }

  Widget _buildGroupCard(ColorScheme scheme) {
    final room = _controller.inviteRoom;
    final verification = _controller.inviteVerification;
    final quality = _controller.quality;
    final matches = _controller.groupCandidates;
    final active = room != null || _controller.isGroupFormed || _controller.isBackgroundLab;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(room == null ? 'Gruppo Wi-Fi Direct' : 'Gruppo $room',
                style: Theme.of(context).textTheme.titleLarge),
            if (!active) ...[
              const Text('LAB Wi-Fi Direct, anche a schermo spento.'),
              if (_controller.syntheticLedgerSlot == null)
                const Text('Il nome Convoy è visibile sul collegamento verificato del gruppo.'),
              if (_controller.groupEndMessage case final message?) Text(message),
              if (_controller.peerLeftGroup)
                const Text('Il partecipante ha lasciato il gruppo.'),
              if (_controller.lastError != null)
                const Text('Operazione interrotta. I dettagli sono nella diagnostica.'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('wfd_create_group'),
                    onPressed: _controller.canStartGroup ? () => _openGroup(organizer: true) : null,
                    icon: const Icon(Icons.group_add_outlined),
                    label: const Text('Crea gruppo'),
                  ),
                  OutlinedButton(
                    key: const Key('wfd_join_group'),
                    onPressed: _controller.canStartGroup ? () => _openGroup(organizer: false) : null,
                    child: const Text('Unisciti al gruppo'),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 8),
              Text(_controller.backgroundStatus),
              if (room != null && _controller.isOrganizer &&
                  (_controller.managesGroup || !_controller.hasTrustedPeer))
                const Text('Comunica il codice del gruppo a chi vuoi invitare.'),
              if (room != null && !_controller.isOrganizer && !_controller.hasTrustedPeer &&
                    !_controller.isGroupFormed && !_controller.isConnecting) ...[
                if (matches.isEmpty)
                  const Text('Nessun gruppo con questo codice rilevato.'),
                if (matches.length > 1)
                  const Text('Più gruppi hanno questo codice. Scegli quello giusto e confronta la verifica prima di autorizzare.'),
                for (final peer in matches)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton(
                      key: Key('wfd_group_candidate_${peer.peerId}'),
                      onPressed: _controller.radioOperationPending
                          ? null
                          : () => _controller.requestConnect(peerId: peer.peerId, userConsented: true),
                      child: Text(peer.declaredName == null
                          ? 'Richiedi ingresso · ${peer.peerId}'
                          : 'Richiedi ingresso · ${peer.declaredName} (${peer.peerId})'),
                    ),
                  ),
              ],
              if (room != null && !_controller.hasTrustedPeer &&
                  !_controller.isGroupFormed && !_controller.isConnecting &&
                  (!_controller.isOrganizer || _controller.lastError != null))
                TextButton(
                  onPressed: _controller.radioOperationPending ? null : _controller.requestDiscovery,
                  child: const Text('Cerca di nuovo'),
                ),
              if (verification != null) ...[
                Text('Verifica visiva $verification',
                  key: const Key('wfd_group_verification'),
                  style: Theme.of(context).textTheme.titleMedium),
                const Text('Confronta questo valore su entrambi i telefoni. Conferma solo se è uguale e riconosci la persona.'),
                FilledButton.tonal(
                  key: const Key('wfd_approve_group'),
                  onPressed: _controller.inviteLocallyApproved ? null : _controller.approveGroupPeer,
                  child: Text(_controller.inviteLocallyApproved
                      ? 'Attendo l’altra conferma'
                      : _controller.isOrganizer ? 'Autorizza partecipante' : 'Conferma organizzatore'),
                ),
              ],
              if (_controller.groupCounts case (final total, final online))
                Text(_controller.managesGroup
                    ? '${online - 1} client connessi · ${total - 1} autorizzati'
                    : '$online online · $total nel gruppo'),
              if (_controller.hasWaitingJoin)
                const Text('Una richiesta attende il prossimo turno.'),
              if (_controller.managesGroup)
                for (final peer in _controller.groupMembers)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Partecipante ${peer.number} · ${peer.status}'),
                        if (peer.quality case final quality?) Text('Qualità · ${quality.label}'),
                        if (peer.authorized || peer.status == 'In attesa di autorizzazione')
                          Wrap(children: [
                            if (peer.connected)
                              TextButton(
                                onPressed: () => _controller.sendGroupProbe(peer.number),
                                child: const Text('Invia probe'),
                              ),
                            TextButton(
                              onPressed: () => _controller.removeGroupMember(peer.number),
                              child: Text(peer.authorized ? 'Revoca' : 'Rifiuta'),
                            ),
                          ]),
                      ],
                    ),
                  ),
              if (_controller.hasTrustedPeer && !_controller.managesGroup)
                Text(_controller.isSocketOpen ? 'Partecipante autorizzato · connesso'
                    : 'Partecipante autorizzato · ${_controller.backgroundStatus}'),
              if (!_controller.managesGroup) Text('Qualità · ${quality.label}'),
              if (!_controller.managesGroup && quality.ackPercentage != null)
                LinearProgressIndicator(value: quality.ackPercentage! / 100),
              if (_controller.lastError != null)
                Text('Connessione da verificare. Vedi diagnostica.',
                     style: TextStyle(color: scheme.error)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _controller.stopAll(reason: 'manual_stop'),
                icon: const Icon(Icons.stop),
                label: Text(room != null && !_controller.isOrganizer
                    ? 'Lascia il gruppo'
                    : _controller.managesGroup ? 'Termina gruppo' : 'Termina sessione'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildIsolationBanner(ColorScheme scheme) {
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.integratedMode
                  ? 'Wi-Fi Direct LAB — opzione sperimentale Outdoor'
                  : 'Laboratorio Wi-Fi Direct Offline (app separata)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Bluetooth spento • Internet assente • Solo probe sintetici e ACK '
              '(nessuna coordinata reale, nessun BLE, PostHog o Rescue).',
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 6),
            SelectableText(
              'Sessione: ${_controller.sessionId} • Nodo locale: ${_controller.localNodeId}',
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: scheme.onSecondaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String errorText, ColorScheme scheme) {
    return Container(
      key: const Key('wfd_error_banner'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.error),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              errorText,
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEnvironmentCard(
    WifiDirectEnvironmentStatus env,
    ColorScheme scheme,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '1. Verifica ambiente Android (BT spento / Offline / Permessi)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            _statusRow(
              label: 'Feature Wi-Fi Direct (PackageManager)',
              value: env.wifiDirectFeatureSupported && env.wifiP2pServiceAvailable
                  ? 'Supportato (OK)'
                  : 'Non disponibile',
              ok: env.wifiDirectFeatureSupported && env.wifiP2pServiceAvailable,
            ),
            _statusRow(
              label: 'Bluetooth (deve restare SPENTO)',
              value: env.isBluetoothOffClean
                  ? 'SPENTO (OK)'
                  : 'ATTIVO — Spegnere Bluetooth',
              ok: env.isBluetoothOffClean,
            ),
            _statusRow(
              label: 'Wi-Fi / Stato P2P',
              value: env.wifiEnabled && env.p2pStateEnabled
                  ? 'ATTIVO (OK)'
                  : 'SPENTO — Attivare Wi-Fi',
              ok: env.wifiEnabled && env.p2pStateEnabled,
            ),
            _statusRow(
              label: 'Internet (prova offline senza router)',
              value: env.isOfflineClean
                  ? 'ASSENTE (OK offline)'
                  : 'Connessione Internet rilevata (disattivare dati/router)',
              ok: env.isOfflineClean,
            ),
            _statusRow(
              label: 'Permesso P2P (${env.requiredPermissionName}, SDK ${env.sdkInt})',
              value: env.requiredRuntimePermissionGranted
                  ? 'Concesso (OK)'
                  : 'Non concesso',
              ok: env.requiredRuntimePermissionGranted,
            ),
            _statusRow(
              label: 'Posizione Android (richiesta per la scoperta)',
              value: env.locationServiceEnabled ? 'Attiva' : 'Disattivata',
              ok: env.locationServiceEnabled,
            ),
            _statusRow(
              label: 'Servizio foreground Outdoor',
              value: !env.foregroundServiceRunning
                  ? 'Inattivo (OK)'
                  : 'Attivo · termina l’uscita Outdoor',
              ok: !env.foregroundServiceRunning,
            ),
            if (env.readinessBlockers.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final blocker in env.readinessBlockers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• $blocker',
                    style: TextStyle(color: scheme.error, fontSize: 12.5),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('wfd_refresh_env_button'),
                  onPressed: _controller.refreshEnvironment,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Aggiorna stato'),
                ),
                OutlinedButton.icon(
                  key: const Key('wfd_request_permission_button'),
                  onPressed: _controller.requestPermission,
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: const Text('Richiedi permesso P2P'),
                ),
                OutlinedButton.icon(
                  key: const Key('wfd_open_bt_settings_button'),
                  onPressed: _controller.openBluetoothSettings,
                  icon: const Icon(Icons.bluetooth_disabled, size: 18),
                  label: const Text('Impostazioni BT'),
                ),
                if (!env.locationServiceEnabled)
                  OutlinedButton.icon(
                    key: const Key('wfd_open_location_settings_button'),
                    onPressed: _controller.openLocationSettings,
                    icon: const Icon(Icons.location_searching, size: 18),
                    label: const Text('Impostazioni Posizione'),
                  ),
                OutlinedButton.icon(
                  key: const Key('wfd_open_wifi_settings_button'),
                  onPressed: _controller.openWifiSettings,
                  icon: const Icon(Icons.wifi, size: 18),
                  label: const Text('Impostazioni Wi-Fi'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startBackgroundLab() async {
    final code = _labCode.text;
    if (!WifiDirectLabPairing.isCode(code.trim().toLowerCase())) {
      await _controller.startBackgroundLab(code);
      return;
    }
    if (_controller.environment.sdkInt >= 33 &&
        !(await Permission.notification.request()).isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Concedi Notifiche per poter fermare il LAB a schermo spento.'),
        ));
      }
      return;
    }
    if (mounted && await _controller.startBackgroundLab(code) && mounted) {
      _labCode.clear();
    }
  }

  Widget _buildHistoryCard() {
    final count = _controller.ledgerLocalCount!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Storico sintetico', style: Theme.of(context).textTheme.titleMedium),
            Text('Osservazioni locali: $count/${LabSyntheticHistory.capacity}'),
            const Text('Conservate in memoria fino alla fine della sessione LAB.'),
            if (count == LabSyntheticHistory.capacity)
              const Text('Archivio pieno. Le osservazioni già raccolte restano disponibili.'),
            TextButton(
              onPressed: count == LabSyntheticHistory.capacity
                  ? null
                  : () => _controller.addSyntheticObservations(),
              child: const Text('Genera fino a 120 osservazioni'),
            ),
            for (final (member, stats) in _controller.ledgerLinkStats) ...[
              Text(member == null ? 'Organizzatore' : 'Partecipante $member'),
              Text(
                'Disponibili: ${stats.available} · Mancanti: ${stats.missing} · '
                'Recuperate: ${stats.recovered}',
              ),
              Text('Duplicati: ${stats.duplicates} · Conflitti: ${stats.conflicts}'),
              Text(
                '${switch (stats.phase) {
                  LabHistoryPhase.offline => 'Collegamento assente',
                  LabHistoryPhase.waiting => 'In attesa dell’inventario',
                  LabHistoryPhase.syncing => 'Recupero in corso',
                  LabHistoryPhase.converged => 'Storico allineato',
                }} · ${stats.elapsedMs} ms',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBackgroundLabCard() {
    final active = _controller.isBackgroundLab;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Wi-Fi Direct a schermo spento', style: theme.textTheme.titleMedium),
            Text(_controller.backgroundStatus, key: const Key('wfd_background_status')),
            if (!active) ...[
              const SizedBox(height: 8),
              const Text('Sessione fino a 30 minuti. Invia un probe sintetico ogni 5 secondi dopo la verifica del peer.'),
              const Text('Condividi in privato un codice LAB generato e inseriscilo su entrambi i telefoni prima della ricerca.'),
              TextField(
                key: const Key('wfd_background_code'),
                controller: _labCode,
                enabled: _controller.canStartBackgroundLab,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Codice LAB temporaneo'),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _controller.canStartBackgroundLab
                        ? () => _labCode.text = WifiDirectLabPairing.newCode()
                        : null,
                    child: const Text('Genera codice'),
                  ),
                  FilledButton.tonal(
                    key: const Key('wfd_start_background'),
                    onPressed: _controller.canStartBackgroundLab ? _startBackgroundLab : null,
                    child: const Text('Avvia LAB schermo spento'),
                  ),
                ],
              ),
            ],
            if (_controller.managesGroup)
              for (final peer in _controller.groupMembers)
                if (peer.quality case final quality?) ...[
                  const SizedBox(height: 8),
                  _buildLinkQuality('Partecipante ${peer.number}', quality),
                ],
            if (!_controller.managesGroup)
              _buildLinkQuality('Qualità Wi-Fi Direct', _controller.quality),
            const Text('Finestra di 60 secondi. RSSI Wi-Fi Direct non disponibile.'),
          ],
        ),
      ),
    );
  }

  Widget _buildLinkQuality(String label, WifiDirectLabQuality quality) {
    final scheme = Theme.of(context).colorScheme;
    final percent = quality.ackPercentage;
    final color = switch (quality.label) {
      'Stabile' => scheme.primary,
      'Variabile' => scheme.tertiary,
      'Debole' => scheme.error,
      _ => scheme.outline,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(Icons.network_check, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('$label · ${quality.label}',
              key: label == 'Qualità Wi-Fi Direct' ? const Key('wfd_link_quality') : null)),
        ]),
        if (quality.connected && quality.samples >= 5)
          LinearProgressIndicator(value: percent! / 100, color: color),
        Text([
          if (percent != null) 'ACK $percent%',
          if (quality.medianRttMs != null) 'RTT mediano ${quality.medianRttMs} ms',
          'Timeout ${quality.timeouts}',
          'Ritrasmissioni ${quality.retries}',
          if (quality.lastAckAgeMs != null) 'Ultimo ACK ${quality.lastAckAgeMs! ~/ 1000} s fa',
          'Collegato ${quality.connectedMs ~/ 1000} s',
          'Interruzioni ${quality.interruptions}',
        ].join(' · ')),
      ],
    );
  }

  Widget _buildDiscoveryAndPeersCard(
    WifiDirectEnvironmentStatus env,
    ColorScheme scheme,
  ) {
    final peers = _controller.peers;
    final convoyPeers = peers.where((peer) => peer.declaredName != null).toList();
    final otherPeers = peers.where((peer) => peer.declaredName == null).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '2. Scoperta e connessione Wi-Fi Direct (Consenso locale)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 6),
            const Text(
              'Ogni peer ha un ID temporaneo. Un nome Convoy dichiarato può '
              'essere condiviso o imitato da più dispositivi e non autentica il peer.',
              style: TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              key: const Key('wfd_share_convoy_name'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Mostra il mio nome Convoy ai dispositivi vicini'),
              subtitle: const Text('Solo nel LAB. Puoi disattivarlo qui o usare Stop.'),
              value: _controller.sharesConvoyName,
              onChanged: (_controller.radioOperationPending || _controller.isConnecting)
                  ? null
                  : _controller.setShareConvoyName,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('wfd_discover_button'),
                  onPressed: (_controller.radioOperationPending || _controller.isConnecting || _controller.isGroupFormed)
                      ? null
                      : _controller.requestDiscovery,
                  icon: const Icon(Icons.radar),
                  label: Text(
                    _controller.isDiscovering
                        ? 'Riavvia scoperta peer P2P'
                        : 'Scopri peer Wi-Fi Direct',
                  ),
                ),
                if (peers.isEmpty)
                  OutlinedButton.icon(
                    key: const Key('wfd_no_peers_button'),
                    onPressed: _controller.reportNoPeersObserved,
                    icon: const Icon(Icons.search_off),
                    label: const Text('Annota 0 peer rilevati'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Servizio Convoy rilevato (${convoyPeers.length})'),
            if (convoyPeers.isEmpty)
              const Text('Per vedere i nomi, attiva l’annuncio e la scoperta su entrambi i telefoni.')
            else
              for (final peer in convoyPeers) _buildPeerRow(peer),
            if (otherPeers.isNotEmpty)
              ExpansionTile(
                key: const Key('wfd_other_p2p'),
                tilePadding: EdgeInsets.zero,
                title: Text('Altri dispositivi P2P (${otherPeers.length})'),
                subtitle: const Text('Diagnostica. Servizio Convoy non rilevato.'),
                children: [for (final peer in otherPeers) _buildPeerRow(peer)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeerRow(WifiDirectSyntheticPeer peer) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.phonelink_ring),
            const SizedBox(width: 8),
            Expanded(child: Text(
              peer.declaredName == null
                  ? '${peer.peerId} (${peer.status})'
                  : '${peer.declaredName} — ${peer.peerId} (${peer.status})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            )),
          ],
        ),
        Text(
          '${peer.declaredName == null ? '' : 'Nome dichiarato, non autenticato.\n'}'
          'Rilevato a t=${peer.firstSeenElapsedMs} ms • agg. ${peer.lastSeenElapsedMs} ms',
          style: const TextStyle(fontSize: 12),
        ),
        FilledButton.tonal(
          key: Key('wfd_connect_${peer.peerId}'),
          onPressed: (_controller.radioOperationPending || _controller.isConnecting || _controller.isGroupFormed)
              ? null
              : () => _confirmAndConnectPeer(peer.peerId),
          child: const Text('Connetti'),
        ),
      ],
    ),
  );

  Widget _buildSocketAndProbesCard(ColorScheme scheme) {
    if (_controller.managesGroup) {
      final port = _controller.groupListeningPort;
      final (total, online) = _controller.groupCounts!;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _statusRow(
                label: 'Gruppo Android',
                value: _controller.isGroupFormed ? 'Formato' : 'Non formato',
                ok: _controller.isGroupFormed,
              ),
              _statusRow(
                label: 'Listener TCP del capogruppo',
                value: port == null ? 'Non disponibile' : 'In ascolto (porta $port)',
                ok: port != null,
              ),
              Text('Client autenticati: ${total - 1} · connessi: ${online - 1}'),
              const Text('Seleziona un partecipante nella scheda del gruppo per inviare un probe.'),
            ],
          ),
        ),
      );
    }
    final rttMean = _controller.meanRttMs;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '3. Connessione Socket TCP & Scambio Bidirezionale (20 Probe + ACK)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            _statusRow(
              label: 'Gruppo Wi-Fi Direct (group_formed)',
              value: _controller.isGroupFormed
                  ? 'FORMATO (ruolo: ${_controller.groupRole.wireName})'
                  : 'Non formato',
              ok: _controller.isGroupFormed,
            ),
            _statusRow(
              label: 'Socket TCP locale (socket_open)',
              value: _controller.isSocketOpen
                  ? 'APERTO (porta ${_controller.activePort})'
                  : 'Chiuso',
              ok: _controller.isSocketOpen,
            ),
            const Divider(height: 16),
            CheckboxListTile(
              key: const Key('wfd_probe_consent_checkbox'),
              contentPadding: EdgeInsets.zero,
              value: _probeSendConsented,
              onChanged: (val) =>
                  setState(() => _probeSendConsented = val ?? false),
              title: const Text(
                'Confermo l’invio locale di soli probe sintetici (seq + nonce casuale, 0 coordinate)',
                style: TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('wfd_send_20_probes_button'),
                  onPressed: _controller.isSendingBatch
                      ? null
                      : () => _controller.sendProbeBatch(
                            userConsented: _probeSendConsented,
                            count: WifiDirectLabController.defaultProbeBatchSize,
                          ),
                  icon: const Icon(Icons.send),
                  label: const Text('Invia 20 probe sintetici'),
                ),
                OutlinedButton.icon(
                  key: const Key('wfd_send_single_probe_button'),
                  onPressed: _controller.isSendingBatch
                      ? null
                      : () => _controller.sendSingleProbe(
                            userConsented: _probeSendConsented,
                          ),
                  icon: const Icon(Icons.bolt),
                  label: const Text('Invia 1 probe'),
                ),
                OutlinedButton.icon(
                  key: const Key('wfd_resume_probes_button'),
                  onPressed: _controller.isSendingBatch
                      ? null
                      : () => _controller.resumeAfterReconnect(
                            userConsented: _probeSendConsented,
                          ),
                  icon: const Icon(Icons.replay),
                  label: const Text('Riprendi non confermati'),
                ),
                FilledButton.tonalIcon(
                  key: const Key('wfd_stop_all_button'),
                  onPressed: () => _controller.stopAll(reason: 'manual_stop'),
                  icon: const Icon(Icons.stop),
                  label: const Text('STOP • Chiudi tutto'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Inviati (probe_sent): ${_controller.probesSentCount} • '
                    'Confermati (ack_received): ${_controller.acksConfirmedCount} • '
                    'Non confermati/persi: ${_controller.unconfirmedProbesCount}',
                    key: const Key('wfd_outbound_counters_text'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Falsi ACK respinti: ${_controller.falseAcksRejected} (0 false conferme) • '
                    'ACK duplicati ignorati: ${_controller.duplicateAcksIgnored}',
                    key: const Key('wfd_ack_integrity_text'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ricevuti unici (probe_received): ${_controller.uniqueProbesDelivered} • '
                    'Duplicati soppressi: ${_controller.duplicateProbesSuppressed} • '
                    'ACK inviati: ${_controller.acksSentCount}',
                    key: const Key('wfd_inbound_counters_text'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'RTT locale (ms): min=${_controller.minRttMs ?? "-"} • '
                    'medio=${rttMean != null ? rttMean.toStringAsFixed(1) : "-"} • '
                    'max=${_controller.maxRttMs ?? "-"}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventLogCard(ColorScheme scheme) {
    final entries = _controller.logs.reversed.toList(growable: false);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '4. Log eventi distinguibili (${_controller.logs.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                TextButton.icon(
                  key: const Key('wfd_copy_jsonl_button'),
                  onPressed:
                      _controller.logs.isEmpty ? null : _copyJsonlToClipboard,
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copia JSONL'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Eventi di sistema (system), trasporto (transport) e applicativi (application) registrati separatamente.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              const Text(
                'Nessun evento registrato.',
                style: TextStyle(fontStyle: FontStyle.italic),
              )
            else
              for (final e in entries.take(60))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: SelectableText(
                    '#${e.index} [${e.layer.wireName}] +${e.elapsedMs}ms ${e.kind.wireName} ${e.data}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _statusRow({
    required String label,
    required String value,
    required bool ok,
  }) {
    final color = ok ? const Color(0xFF1B5E20) : const Color(0xFFB71C1C);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.cancel_outlined,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
