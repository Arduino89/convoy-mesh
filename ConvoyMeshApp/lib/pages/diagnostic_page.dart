import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../design/design_direction_picker.dart';
import '../design/design_tokens.dart';
import '../design/diagnostic/designed_diagnostic_header.dart';
import '../design/outdoor_components.dart';
import '../services/background_runtime_service.dart';
import '../services/beta_diagnostics.dart';
import '../services/convoy_mesh_service.dart';
import '../services/diagnostic_capture_bridge.dart';
import '../services/diagnostic_recorder.dart';
import '../services/detailed_diagnostic_upload.dart';
import '../services/diagnostic_test_context.dart';
import 'detailed_diagnostic_upload_card.dart';

class DiagnosticPage extends StatefulWidget {
  const DiagnosticPage({
    super.key,
    this.deviceIdOverride,
    this.deviceNameOverride,
    this.captureNowOverride,
    this.betaOverride,
    this.onOpenWifiDirectLab,
    this.allowRecording = true,
  });

  final int? deviceIdOverride;
  final String? deviceNameOverride;
  final VoidCallback? captureNowOverride;
  final BetaDiagnostics? betaOverride;

  /// Optional entry into the isolated Wi-Fi Direct LAB; absent in normal builds.
  final VoidCallback? onOpenWifiDirectLab;
  final bool allowRecording;

  @override
  State<DiagnosticPage> createState() => _DiagnosticPageState();
}

class _DiagnosticPageState extends State<DiagnosticPage> {
  static const _privacyLead =
      'Registrazione indipendente dall’uscita; non attiva GPS o servizi extra.';
  static const _privacyDetail =
      'Start/Stop non inviano dati. Il file locale può contenere nomi, ID e coordinate: condividilo solo con destinatari scelti.';
  static const _recoveredWarning =
      'File recuperato: può essere parziale se il processo è stato interrotto.';
  static const _uploadPrivacyNote =
      'Invio dettagliato separato, manuale e soggetto al consenso di ogni partecipante; nessun invio automatico.';
  static const _runtimeDisclaimer =
      'Presenza BLE e posizione GPS recente sono stati distinti. Non sono garanzie di sicurezza.';
  static const _guideBullets = [
    'TX richiesto, esito del plugin, pacchetto ricevuto e decisione GPS sono registrati separatamente.',
    'UTC permette il confronto fra telefoni; il tempo monotono conserva l’ordine locale. Orologi diversi richiedono verifica.',
    'Dopo uno stop o un riavvio puoi condividere l’ultimo file senza rifare il test.',
  ];

  BetaDiagnostics get _beta => widget.betaOverride ?? BetaDiagnostics.instance;
  final _betaCode = TextEditingController();
  bool get _hasBetaDiagnostics =>
      widget.betaOverride != null ||
      (widget.onOpenWifiDirectLab != null &&
          const bool.fromEnvironment('CONVOY_WIFI_DIRECT_POSITIONS'));

  String _environment = 'unknown';
  String _selfMovement = 'unknown';
  String _peersMovement = 'unknown';
  String _placement = 'unknown';
  String _screen = 'unknown';
  String _outcome = 'not_checked';
  late Listenable _mergedListenable;

  bool get _hasDeviceOverrides =>
      widget.deviceIdOverride != null && widget.deviceNameOverride != null;

  Listenable _buildListenable() {
    final recorder = DiagnosticRecorder.instance;
    final runtime = BackgroundRuntimeService.instance;
    final mesh = _hasDeviceOverrides ? null : ConvoyMeshService.instance;
    return Listenable.merge([
      recorder,
      runtime,
      if (mesh != null) mesh,
      if (_hasBetaDiagnostics) _beta,
    ]);
  }

  @override
  void initState() {
    super.initState();
    _mergedListenable = _buildListenable();
  }

  @override
  void didUpdateWidget(DiagnosticPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hadOverrides = oldWidget.deviceIdOverride != null &&
        oldWidget.deviceNameOverride != null;
    if (hadOverrides != _hasDeviceOverrides ||
        oldWidget.betaOverride != widget.betaOverride ||
        oldWidget.onOpenWifiDirectLab != widget.onOpenWifiDirectLab) {
      _mergedListenable = _buildListenable();
    }
  }

  @override
  void dispose() {
    _betaCode.dispose();
    super.dispose();
  }

  Widget _betaCard() {
    final beta = _beta;
    void message(String text) =>
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(text)));
    String alias() => _betaCode.text.trim().replaceAll(RegExp(' +'), ' ');
    final result = switch (beta.lastResult) {
      BetaBatchResult.accepted => 'accettato',
      BetaBatchResult.retry => 'da riprovare',
      BetaBatchResult.credentials => 'credenziali',
      BetaBatchResult.quota => 'quota esaurita',
      BetaBatchResult.rejected => 'rifiutato',
      BetaBatchResult.tooLarge => 'lotto troppo grande',
      null => 'nessun esito',
    };
    final sent = beta.lastSent?.toLocal().toString().split('.').first ?? 'mai';
    final state = beta.storageError
        ? 'errore archivio'
        : !beta.collecting
        ? 'disattivata'
        : !beta.uploadAllowed
        ? 'solo locale'
        : !beta.canUpload
        ? 'invio sospeso'
        : beta.offline
        ? 'offline'
        : 'EU';
    return ExpansionTile(
      key: const ValueKey('p9-privacy'),
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: const Text(
        'Diagnostica privata gruppo Wi-Fi',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
      ),
      subtitle: Text(
        'Alias tester · ${beta.traceAlias ?? (beta.uploadAllowed ? "da scegliere" : beta.tester ?? "da scegliere")} · $state\n'
        '${beta.retained} locali · ${beta.uploadAllowed ? beta.pending : 0} in coda · ${beta.accepted} inviati · ${beta.rejected} respinti\n'
        'Invio · $result · ultimo OK $sent',
      ),
      children: [
        const Text(
          'Usa un alias di prova distinto su ciascun telefono, senza dati personali o codici. '
          'Non cambia il nome nel gruppo. Raccolta locale fino a 7 giorni entro i limiti della coda. '
          'La modalità solo locale può includere GPS e traccia personale.',
        ),
        if (beta.canUpload)
          const Text(
            'Con il consenso EU, dalla prossima uscita condivisa inviamo a PostHog EU 330212 '
            'alias, identificativi pseudonimi, versione, livello API Android, stato app, permessi, orari, esiti Wi-Fi e tempi GPS '
            'quando torna Internet. Niente coordinate, nomi dei membri o codici. '
            'La revoca blocca nuovi invii e cancella la coda locale. I dati già inviati possono restare online. '
            'Un invio accettato non conferma il collegamento Wi-Fi.',
          ),
        if (beta.uploadAllowed && beta.traceAlias == null)
          const Text(
            'Consenso precedente per soli contatori. A uscita finita scegli un alias e autorizza '
            'la nuova diagnostica. Gli eventi precedenti restano senza alias.',
          ),
        if (beta.storageError)
          const Text('Archivio in errore. Raccolta e invio sospesi.'),
        if (!beta.collecting || beta.canExtend) ...[
          TextField(
            controller: _betaCode,
            decoration: const InputDecoration(
              labelText: 'Alias tester',
              helperText: '2–24 lettere, spazi, trattini o underscore',
              helperMaxLines: 2,
            ),
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            maxLength: 24,
          ),
          if (!beta.collecting)
            OutlinedButton(
              onPressed: !beta.available || beta.storageError
                  ? null
                  : () {
                      if (BetaDiagnostics.validAlias(alias()) &&
                          beta.enable(
                            alias().replaceAll(' ', '_'),
                            upload: false,
                            p9Counters: true,
                          )) {
                        _betaCode.clear();
                      } else {
                        message('Scegli un alias di prova valido.');
                      }
                    },
              child: const Text('Acconsento alla raccolta locale'),
            ),
          if (beta.canUpload)
            FilledButton(
              onPressed: !beta.available || beta.storageError
                  ? null
                  : () {
                      if (beta.canExtend
                          ? beta.extendWithAlias(alias())
                          : beta.enable(
                              alias().replaceAll(' ', '_'),
                              upload: true,
                              p9Counters: true,
                              p9Eu: true,
                              radioAlias: alias(),
                            )) {
                        _betaCode.clear();
                      } else {
                        message('Scegli un alias di prova valido.');
                      }
                    },
              child: const Text(
                'Acconsento all’invio automatico di alias e diagnostica P9 a PostHog EU',
              ),
            ),
        ],
        if (beta.collecting) ...[
          if (!beta.p9Allowed)
            const Text(
              'P9 escluso dal consenso precedente. Per includerlo, esporta i dati da conservare, revoca e rinnova il consenso.',
            ),
          if (beta.canUpload && !beta.uploadAllowed)
            const Text(
              'Consenso attivo solo per la raccolta locale · P9 EU 330212. Per scegliere '
              'l’invio automatico, esporta i dati che vuoi conservare, revoca '
              'il consenso locale e configura di nuovo il tester.',
            ),
          Text(
            '${beta.retained} eventi locali · ${beta.dropped} eventi non inviati rimossi',
          ),
          const Text(
            'Invii conteggiati dalla +53. L’esportazione include l’alias se autorizzato.',
          ),
          if (beta.uploadAllowed) ...[
            Text(
              beta.canUpload
                  ? 'Invio automatico P9 attivo · PostHog EU 330212'
                  : 'Invio P9 sospeso in questa build',
            ),
            if (beta.sendPaused case final reason?)
              Text(
                reason == BetaBatchResult.quota
                    ? 'Sincronizzazione sospesa per quota PostHog.'
                    : 'Sincronizzazione sospesa per credenziali PostHog.',
              ),
            OutlinedButton(
              onPressed: !beta.canUpload || beta.pending == 0
                  ? null
                  : () => beta.sync(retryPaused: true),
              child: const Text('Sincronizza ora'),
            ),
          ],
          OutlinedButton(
            onPressed: beta.retained == 0
                ? null
                : () async {
                    final content = await beta.exportJsonl();
                    if (content.isEmpty || !mounted) return;
                    final file = XFile.fromData(
                      Uint8List.fromList(utf8.encode(content)),
                      mimeType: 'application/x-ndjson',
                    );
                    await SharePlus.instance.share(
                      ShareParams(
                        title: 'Diagnostica privata Convoy Mesh',
                        files: [file],
                        fileNameOverrides: [
                          'convoy-diagnostica-privata-v2.jsonl',
                        ],
                      ),
                    );
                  },
            child: const Text('Esporta diagnostica privata'),
          ),
        ],
        if (beta.collecting || beta.storageError)
          TextButton(
            onPressed: () async {
              final alreadyDispatched = beta.requestMayHaveBeenSent;
              final revoked = await beta.revoke();
              if (!mounted) return;
              if (revoked) {
                message(
                  alreadyDispatched
                      ? 'Consenso revocato. Alcuni eventi possono essere già arrivati a PostHog.'
                      : 'Consenso revocato e archivio locale eliminato.',
                );
              } else {
                message('Revoca locale da verificare. Invio sospeso.');
              }
            },
            child: const Text('Revoca e cancella i dati locali'),
          ),
      ],
    );
  }

  Map<String, Object> _contextData() => DiagnosticTestContext.context(
        environment: _environment,
        selfMovement: _selfMovement,
        peersMovement: _peersMovement,
        phonePlacement: _placement,
        screenReported: _screen,
      );

  void _setCondition(String key, String value) {
    setState(() {
      if (key == 'environment') _environment = value;
      if (key == 'self_movement') _selfMovement = value;
      if (key == 'peers_movement') _peersMovement = value;
      if (key == 'phone_placement') _placement = value;
      if (key == 'screen_reported') _screen = value;
    });
    if (DiagnosticRecorder.instance.isActive) {
      DiagnosticRecorder.instance
          .record('test', 'context', data: _contextData());
    }
  }

  Widget _selector(
    ConvoyDesignTokens? t,
    String title,
    String key,
    String selected,
    Map<String, String> options,
  ) {
    final dropdown = DropdownButton<String>(
      value: selected,
      isExpanded: true,
      items: [
        for (final item in options.entries)
          DropdownMenuItem<String>(value: item.key, child: Text(item.value)),
      ],
      onChanged: (v) {
        if (v != null) _setCondition(key, v);
      },
    );
    if (t == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Text(title), dropdown],
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: t.space(2)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: t.caption(color: t.inkMuted, size: 11.5)),
          SizedBox(height: t.space(0.75)),
          Container(
            padding: EdgeInsets.symmetric(horizontal: t.space(3)),
            decoration: BoxDecoration(
              color: t.surfaceRaised,
              borderRadius: BorderRadius.circular(t.radiusSmall),
              border: Border.all(color: t.outline, width: t.borderWidth),
            ),
            child: DropdownButtonHideUnderline(child: dropdown),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recorder = DiagnosticRecorder.instance;
    final runtime = BackgroundRuntimeService.instance;
    final overrides = _hasDeviceOverrides;
    final mesh = overrides ? null : ConvoyMeshService.instance;
    return AnimatedBuilder(
      animation: _mergedListenable,
      builder: (context, _) {
        final id = widget.deviceIdOverride ?? mesh!.myId;
        final name = widget.deviceNameOverride ?? mesh!.myName;
        final ready = id > 0 && (overrides || mesh!.isRunning);
        final t = ConvoyDesignTokens.maybeOf(context);
        return Scaffold(
          backgroundColor: t?.canvas,
          appBar: AppBar(
            title: Text(t != null ? t.copy.diagnosticTitle : 'Test diagnostico'),
            actions: [
              if (widget.onOpenWifiDirectLab != null)
                IconButton(
                  key: const Key('diag-open-wifi-lab-btn'),
                  tooltip: const bool.fromEnvironment('CONVOY_WIFI_DIRECT_POSITIONS')
                      ? 'Apri gruppo Wi-Fi Direct con GPS'
                      : 'Apri Wi-Fi Direct LAB (solo probe sintetici)',
                  icon: const Icon(Icons.wifi_tethering_outlined),
                  onPressed: widget.onOpenWifiDirectLab,
                ),
              IconButton(
                key: const Key('diag-open-design-btn'),
                tooltip: 'Personalizza Outdoor Premium o torna a Originale',
                icon: const Icon(Icons.palette_outlined),
                onPressed: () => showDesignDirectionPicker(context),
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              t?.hPad ?? 16,
              t?.space(3) ?? 16,
              t?.hPad ?? 16,
              t?.space(6) ?? 16,
            ),
            children: [
              _card(t, [
                if (t != null)
                  Wrap(
                    spacing: t.space(2.5),
                    runSpacing: t.space(0.5),
                    children: [
                      Text(
                        'App: ${DiagnosticRecorder.appVersion}',
                        style: t.data(11.5,
                            color: t.inkMuted, weight: FontWeight.w600),
                      ),
                      Text(
                        'Build: ${DiagnosticRecorder.buildCommit}',
                        style: t.data(11.5,
                            color: t.inkMuted, weight: FontWeight.w600),
                      ),
                    ],
                  ),
                if (t == null) ...[
                  Text('App: ${DiagnosticRecorder.appVersion}'),
                  Text('Build: ${DiagnosticRecorder.buildCommit}'),
                ],
                if (_hasBetaDiagnostics) _betaCard(),
                if (t != null && (!_hasBetaDiagnostics || recorder.isActive))
                  DesignedDiagnosticStatusStrip(
                    tokens: t,
                    active: recorder.isActive,
                    ready: ready,
                    persistent: recorder.isPersistent,
                    elapsed: recorder.elapsed,
                    remaining: recorder.remaining,
                    eventCount: recorder.eventCount,
                    droppedEvents: recorder.droppedEvents,
                  ),
                Text(
                  t != null
                      ? (recorder.isActive
                          ? t.copy.diagnosticActiveTitle
                          : t.copy.diagnosticStartTitle)
                      : (recorder.isActive
                          ? 'Registrazione locale in corso'
                          : 'Registrazione diagnostica locale'),
                  style: t != null
                      ? t.display(18)
                      : Theme.of(context).textTheme.titleLarge,
                ),
                SizedBox(height: t?.space(1.25) ?? 8),
                Text('Telefono: $name • ID $id',
                    style: t?.body(13.5, weight: FontWeight.w700)),
                SizedBox(height: t?.space(2) ?? 8),
                if (recorder.isActive) ...[
                  if (t == null) ...[
                    Text(
                      'Durata ${DiagnosticRecorder.formatDuration(recorder.elapsed)} • restante ${DiagnosticRecorder.formatDuration(recorder.remaining)}',
                    ),
                    Text(
                      'Eventi ${recorder.eventCount} • scartati per limite ${recorder.droppedEvents}',
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: () => _addMarker(context, recorder),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Segna qui un problema'),
                  ),
                  if (t != null) SizedBox(height: t.space(1.5)),
                  FilledButton.icon(
                    style: t != null
                        ? FilledButton.styleFrom(
                            backgroundColor: t.critical,
                            foregroundColor: t.onCritical,
                          )
                        : null,
                    onPressed: () async {
                      recorder.record(
                        'test',
                        'outcome',
                        data: DiagnosticTestContext.outcome(_outcome),
                      );
                      recorder.stop(reason: 'manual_stop');
                      await recorder.flush();
                    },
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Termina registrazione diagnostica'),
                  ),
                ] else ...[
                  FilledButton.icon(
                    onPressed: ready && widget.allowRecording
                        ? () async {
                            recorder.start(deviceId: id, deviceName: name);
                            recorder.record(
                              'test',
                              'context',
                              data: _contextData(),
                            );
                            if (widget.captureNowOverride != null) {
                              widget.captureNowOverride!();
                            } else {
                              await runtime.refreshCapabilities();
                              DiagnosticCaptureBridge.instance.captureNow();
                            }
                          }
                        : null,
                    icon: const Icon(Icons.fiber_manual_record),
                    label: Text(
                      ready
                          ? 'Avvia registrazione diagnostica • max 4 min'
                          : 'Attendo modalità Vicini',
                    ),
                  ),
                ],
                SizedBox(height: t?.space(2) ?? 8),
                if (t == null) ...[
                  const Text('Registrazione diagnostica: massimo 4 minuti'),
                  const SizedBox(height: 8),
                  Text(
                    recorder.isPersistent
                        ? 'Log salvato progressivamente sul telefono.'
                        : 'Salvataggio su disco non disponibile: il log in memoria può andare perso.',
                  ),
                  if (recorder.storageError != null)
                    Text(recorder.storageError!,
                        style: const TextStyle(color: Colors.red)),
                  const Text(_privacyLead),
                  const Text(_privacyDetail),
                ] else ...[
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: t.space(2.75),
                      vertical: t.space(1.75),
                    ),
                    decoration: BoxDecoration(
                      color: t.surfaceRaised,
                      borderRadius: BorderRadius.circular(t.radiusSmall),
                      border:
                          Border.all(color: t.outline, width: t.borderWidth),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Registrazione diagnostica: massimo 4 minuti',
                          style: t.body(12.5,
                              color: t.ink, weight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: t.space(1.5)),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          recorder.isPersistent
                              ? Icons.save_outlined
                              : Icons.warning_amber_rounded,
                          size: t.iconSize(16),
                          color: recorder.isPersistent ? t.positive : t.warning,
                        ),
                      ),
                      SizedBox(width: t.space(1.5)),
                      Expanded(
                        child: Text(
                          recorder.isPersistent
                              ? 'Log salvato progressivamente sul telefono.'
                              : 'Salvataggio su disco non disponibile: il log in memoria può andare perso.',
                          style: t.body(
                            12.5,
                            color: recorder.isPersistent ? t.inkMuted : t.warning,
                            weight: recorder.isPersistent
                                ? FontWeight.w500
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (recorder.storageError != null) ...[
                    SizedBox(height: t.space(1.5)),
                    OutdoorCallout(
                      tokens: t,
                      icon: Icons.error_outline,
                      text: recorder.storageError!,
                      tone: OutdoorTone.critical,
                    ),
                  ],
                  SizedBox(height: t.space(1.75)),
                  OutdoorCallout(
                    tokens: t,
                    icon: Icons.privacy_tip_outlined,
                    text: '$_privacyLead\n$_privacyDetail',
                  ),
                ],
              ]),
              if (widget.onOpenWifiDirectLab == null) _card(t, [
                ExpansionTile(
                  key: const Key('test-context-panel'),
                  leading: t != null
                      ? Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: t.accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(t.radiusSmall),
                          ),
                          child: Icon(Icons.fact_check_outlined,
                              color: t.accent, size: t.iconSize(18)),
                        )
                      : null,
                  title: Text(
                    t != null
                        ? t.copy.diagnosticContextTitle
                        : 'Condizioni reali della prova',
                    style: t?.display(17.5),
                  ),
                  subtitle: Text(
                    'Facoltativo • indicazioni umane, non misure GPS',
                    style: t?.body(12, color: t.inkMuted),
                  ),
                  initiallyExpanded: false,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.only(top: t?.space(2) ?? 6),
                  children: [
                    Text(
                      'Compila prima o durante il test. I cambi di scelta '
                      'mentre registri vengono annotati col tempo del telefono. '
                      'Se non sai, lascia «Non so».',
                      style: t?.body(13, color: t.inkMuted),
                    ),
                    if (!recorder.isActive && recorder.hasExport) ...[
                      if (t != null) SizedBox(height: t.space(1.5)),
                      Text(
                        'Il file appena chiuso NON cambia: le nuove '
                        'scelte valgono per una prossima registrazione.',
                        style: t?.body(12.5,
                            color: t.warning, weight: FontWeight.w600),
                      ),
                    ],
                    if (t != null) SizedBox(height: t.space(2)),
                    _selector(
                      t,
                      'Ambiente',
                      'environment',
                      _environment,
                      DiagnosticTestContext.environments,
                    ),
                    _selector(
                      t,
                      'Questo telefono',
                      'self_movement',
                      _selfMovement,
                      DiagnosticTestContext.movements,
                    ),
                    _selector(
                      t,
                      'Altri partecipanti (se osservati)',
                      'peers_movement',
                      _peersMovement,
                      DiagnosticTestContext.peers,
                    ),
                    _selector(
                      t,
                      'Dove si trova questo telefono',
                      'phone_placement',
                      _placement,
                      DiagnosticTestContext.placements,
                    ),
                    _selector(
                      t,
                      'Schermo durante la prova',
                      'screen_reported',
                      _screen,
                      DiagnosticTestContext.screens,
                    ),
                    Text(
                      'Esito osservato (salvato al termine del test)',
                      style: t?.caption(color: t.inkMuted, size: 11.5),
                    ),
                    if (t != null) SizedBox(height: t.space(0.75)),
                    _outcomeDropdown(t),
                    if (recorder.isActive) ...[
                      const Divider(),
                      Text(
                        'Segna subito i cambi di movimento o segnale '
                        'che osservi: sono dichiarazioni, non misure automatiche.',
                        style: t?.body(12.5, color: t.inkMuted),
                      ),
                      if (t != null) SizedBox(height: t.space(1.5)),
                      Wrap(
                        spacing: t?.space(2) ?? 6,
                        runSpacing: t?.space(1.5) ?? 4,
                        children: [
                          for (final marker
                              in DiagnosticTestContext.markers.entries)
                            ActionChip(
                              avatar: t != null
                                  ? Icon(Icons.add_circle_outline,
                                      size: t.iconSize(15), color: t.accent)
                                  : null,
                              label: Text(marker.value),
                              onPressed: () {
                                recorder.record(
                                  'test',
                                  'marker',
                                  data:
                                      DiagnosticTestContext.marker(marker.key),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Annotato: ${marker.value}'),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ]),
              if (!recorder.isActive && recorder.hasExport)
                _card(t, [
                  if (t == null)
                    const Text('File pronto',
                        style: TextStyle(fontWeight: FontWeight.bold))
                  else
                    OutdoorCardHeader(
                      tokens: t,
                      icon: Icons.description_outlined,
                      title: 'File pronto',
                      subtitle:
                          'Chiusura: ${recorder.lastStopReason ?? '-'}',
                      tone: OutdoorTone.positive,
                    ),
                  SizedBox(height: t?.space(2) ?? 4),
                  if (t == null) ...[
                    SelectableText(recorder.lastFileName ?? '-'),
                    Text('Chiusura: ${recorder.lastStopReason ?? '-'}'),
                  ] else
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: t.space(3),
                        vertical: t.space(2),
                      ),
                      decoration: BoxDecoration(
                        color: t.surfaceRaised,
                        borderRadius: BorderRadius.circular(t.radiusSmall),
                        border:
                            Border.all(color: t.outline, width: t.borderWidth),
                      ),
                      child: SelectableText(
                        recorder.lastFileName ?? '-',
                        style: t.data(12.5, weight: FontWeight.w700),
                      ),
                    ),
                  if (recorder.lastStopReason ==
                      'recovered_file_check_session_stop') ...[
                    if (t != null) SizedBox(height: t.space(1.5)),
                    if (t == null)
                      const Text(_recoveredWarning)
                    else
                      OutdoorCallout(
                        tokens: t,
                        icon: Icons.restore,
                        text: _recoveredWarning,
                        tone: OutdoorTone.warning,
                      ),
                  ],
                  if (t != null) SizedBox(height: t.space(1.5)),
                  Text(
                    'Condividi solo tramite la scelta esplicita di Android; il file può contenere coordinate e nomi.',
                    style: t?.body(12.5, color: t.inkMuted),
                  ),
                  if (recorder.lastSummary != null) ...[
                    SizedBox(height: t?.space(2.5) ?? 8),
                    Text(
                      'Riepilogo tecnico locale',
                      style: t != null
                          ? t.body(15, weight: FontWeight.w800)
                          : const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: t?.space(0.5) ?? 2),
                    Text(
                      'Conteggi dei campioni osservati, non tempi di disponibilità né errore GPS reale.',
                      style: t?.body(12, color: t.inkMuted),
                    ),
                    ..._buildReviewSummary(t, recorder.lastSummary!.toReviewFields()),
                    SizedBox(height: t?.space(2) ?? 8),
                    if (t == null)
                      const Text(_uploadPrivacyNote)
                    else
                      OutdoorCallout(
                        tokens: t,
                        icon: Icons.verified_user_outlined,
                        text: _uploadPrivacyNote,
                      ),
                  ],
                  SizedBox(height: t?.space(2) ?? 4),
                  FilledButton.icon(
                    onPressed: () => _share(context, recorder),
                    icon: const Icon(Icons.share),
                    label: const Text('Condividi file (manuale)'),
                  ),
                ]),
              if (!recorder.isActive &&
                  recorder.hasExport &&
                  recorder.lastContent != null)
                DetailedDiagnosticUploadCard(
                  key: ValueKey('upload-${recorder.lastFileName}'),
                  jsonl: recorder.lastContent!,
                ),
              _card(t, [
                if (t == null) ...[
                  const Text('Runtime e capacità hardware',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                      'Servizio foreground: ${runtime.isRunning ? 'ATTIVO (uscita)' : 'NON ATTIVO'}'),
                  Text(
                      'UWB: ${runtime.uwbSupported ? 'hardware supportato' : 'non rilevato'} • ranging non attivo'),
                  Text(
                      'Wi-Fi RTT: ${runtime.wifiRttSupported ? 'hardware supportato' : 'non rilevato'} • ranging non attivo'),
                  Text('Android API ${runtime.sdkInt ?? '-'} • ${runtime.model ?? '-'}'),
                  if (runtime.lastError != null)
                    Text(runtime.lastError!,
                        style: const TextStyle(color: Colors.red)),
                  const Text(_runtimeDisclaimer),
                ] else ...[
                  OutdoorCardHeader(
                    tokens: t,
                    icon: Icons.memory_outlined,
                    title: t.copy.diagnosticRuntimeTitle,
                  ),
                  SizedBox(height: t.space(2)),
                  OutdoorSpecRow(
                    tokens: t,
                    label: 'Servizio foreground',
                    value:
                        runtime.isRunning ? 'ATTIVO (uscita)' : 'NON ATTIVO',
                    valueColor: runtime.isRunning ? t.positive : t.ink,
                  ),
                  OutdoorSpecRow(
                    tokens: t,
                    label: 'UWB',
                    value:
                        '${runtime.uwbSupported ? 'hardware supportato' : 'non rilevato'} • ranging non attivo',
                  ),
                  OutdoorSpecRow(
                    tokens: t,
                    label: 'Wi-Fi RTT',
                    value:
                        '${runtime.wifiRttSupported ? 'hardware supportato' : 'non rilevato'} • ranging non attivo',
                  ),
                  OutdoorSpecRow(
                    tokens: t,
                    label: 'Dispositivo',
                    value:
                        'Android API ${runtime.sdkInt ?? '-'} • ${runtime.model ?? '-'}',
                    showDivider: false,
                  ),
                  if (runtime.lastError != null) ...[
                    SizedBox(height: t.space(2)),
                    OutdoorCallout(
                      tokens: t,
                      icon: Icons.error_outline,
                      text: runtime.lastError!,
                      tone: OutdoorTone.critical,
                    ),
                  ],
                  SizedBox(height: t.space(2)),
                  OutdoorCallout(
                    tokens: t,
                    icon: Icons.info_outline,
                    text: _runtimeDisclaimer,
                  ),
                ],
              ]),
              _card(t, [
                if (t == null) ...[
                  const Text('Lettura dei log',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  for (final bullet in _guideBullets) Text(bullet),
                ] else ...[
                  OutdoorCardHeader(
                    tokens: t,
                    icon: Icons.menu_book_outlined,
                    title: t.copy.diagnosticGuideTitle,
                  ),
                  SizedBox(height: t.space(2.25)),
                  for (final bullet in _guideBullets) _guideBullet(t, bullet),
                ],
              ]),
            ],
          ),
        );
      },
    );
  }

  Widget _outcomeDropdown(ConvoyDesignTokens? t) {
    final dropdown = DropdownButton<String>(
      isExpanded: true,
      value: _outcome,
      items: [
        for (final o in DiagnosticTestContext.outcomes.entries)
          DropdownMenuItem<String>(value: o.key, child: Text(o.value)),
      ],
      onChanged: (v) {
        if (v != null) setState(() => _outcome = v);
      },
    );
    if (t == null) return dropdown;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.space(3)),
      decoration: BoxDecoration(
        color: t.surfaceRaised,
        borderRadius: BorderRadius.circular(t.radiusSmall),
        border: Border.all(color: t.outline, width: t.borderWidth),
      ),
      child: DropdownButtonHideUnderline(child: dropdown),
    );
  }

  List<Widget> _buildReviewSummary(
    ConvoyDesignTokens? t,
    Map<String, Object?> fields,
  ) {
    final entries = fields.entries.toList(growable: false);
    if (t == null) {
      return [
        for (final field in entries) Text('${field.key}: ${field.value}'),
      ];
    }
    return [
      SizedBox(height: t.space(1.75)),
      Container(
        padding: EdgeInsets.symmetric(
          horizontal: t.space(3),
          vertical: t.space(1),
        ),
        decoration: BoxDecoration(
          color: t.surfaceRaised,
          borderRadius: BorderRadius.circular(t.radiusSmall),
          border: Border.all(color: t.outline, width: t.borderWidth),
        ),
        child: Column(
          children: [
            for (var i = 0; i < entries.length; i++)
              OutdoorSpecRow(
                tokens: t,
                label: entries[i].key,
                value: entries[i].value.toString(),
                showDivider: i < entries.length - 1,
              ),
          ],
        ),
      ),
    ];
  }

  Widget _guideBullet(ConvoyDesignTokens t, String text) => Padding(
        padding: EdgeInsets.only(bottom: t.space(1.75)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
          ),
          SizedBox(width: t.space(2.25)),
          Expanded(child: Text(text, style: t.body(13, color: t.inkMuted))),
        ]),
      );

  Widget _card(ConvoyDesignTokens? t, List<Widget> children) {
    if (t != null) {
      return OutdoorCard(
        tokens: t,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  static Future<void> _share(
      BuildContext context, DiagnosticRecorder recorder) async {
    try {
      final result = await recorder.shareLast();
      if (result == null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nessun file disponibile.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Condivisione non riuscita: $e')),
        );
      }
    }
  }

  static Future<void> _addMarker(
      BuildContext context, DiagnosticRecorder recorder) async {
    final t = ConvoyDesignTokens.maybeOf(context);
    var draft = '';
    var submitted = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        void submit(String value) {
          if (submitted) return;
          submitted = true;
          if (recorder.isActive && value.trim().isNotEmpty) {
            recorder.addMarker(value.trim());
          }
          Navigator.pop(dialogContext);
        }

        return AlertDialog(
          title: t != null
              ? OutdoorDialogTitle(
                  tokens: t,
                  icon: Icons.flag_outlined,
                  title: 'Segna il problema',
                  tone: OutdoorTone.warning,
                )
              : const Text('Segna il problema'),
          content: TextFormField(
            autofocus: true,
            maxLength: 120,
            onChanged: (value) => draft = value,
            onFieldSubmitted: submit,
            decoration: const InputDecoration(
              hintText: 'Es: Francesca non vede più Cama',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => submit(draft),
              child: const Text('Aggiungi'),
            ),
          ],
        );
      },
    );
  }
}
