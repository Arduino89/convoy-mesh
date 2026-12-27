import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design_tokens.dart';
import '../design/segnavia.dart';
import '../wifi_direct_lab/wifi_direct_group_onboarding.dart';
import 'shared_outing_controller.dart';

typedef SharedOutingChoice = ({SharedOutingStart? mode, int flags, String? room, String? displayName});

Future<SharedOutingChoice?> chooseOuting(
  BuildContext context, {
  required bool canResume,
  SharedOutingStart? shortcut,
  bool canDeliverWithdrawal = false,
  String? displayName,
  bool? nameVisible,
}) async {
  final t = ConvoyDesignTokens.maybeOf(context);
  final name = SharedOutingController.checkedName(displayName);
  // An older outing has no P9 preference. Keep resume anonymous until chosen.
  var showOnResume = nameVisible ?? false;
  var showOnStart = nameVisible ?? true;
  Widget visibility(bool enabled, ValueChanged<bool> changed) => SwitchListTile(
    key: const Key('shared-name-visibility'),
    title: Text('Mostra “$name” ai membri verificati'),
    subtitle: const Text('Il nome resta fuori dalla traccia. Ricorderemo la scelta.'),
    value: enabled,
    onChanged: changed,
  );
  final mode = shortcut?.name ?? await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: t?.canvas,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (t != null) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(t.hPad, 16, t.hPad, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegnaviaBrand(t),
                    const SizedBox(height: 12),
                    Text('Si parte.', style: t.display(38, color: t.inkOnCanvas)),
                    Text('Scegli come camminare.', style: t.body(16, color: t.inkOnCanvas)),
                  ],
                ),
              ),
              const SegnaviaRidge(),
            ],
            Material(
              color: t == null ? Colors.transparent : const Color(0xff103c31),
              child: ListTile(
                contentPadding: t == null
                    ? null
                    : EdgeInsets.symmetric(horizontal: t.hPad, vertical: 8),
                leading: t == null
                    ? null
                    : const Icon(Icons.groups_outlined, color: Color(0xffffce85)),
                title: Text(
                  'Avvia uscita condivisa offline',
                  style: t?.display(21, color: const Color(0xfffff7e6)),
                ),
                subtitle: t == null
                    ? null
                    : Text(
                        'Crea un gruppo con Wi-Fi Direct',
                        style: t.body(14, color: Colors.white),
                      ),
                trailing: t == null ? null : const Icon(Icons.arrow_forward, color: Colors.white),
                onTap: () => Navigator.pop(context, 'create'),
              ),
            ),
            ListTile(
              leading: t == null ? null : Icon(Icons.pin_outlined, color: t.accent),
              title: Text('Richiedi ingresso', style: t?.display(19, color: t.inkOnCanvas)),
              subtitle: t == null ? null : const Text('Ho un codice di invito'),
              onTap: () => Navigator.pop(context, 'join'),
            ),
            ListTile(
              leading: t == null ? null : Icon(Icons.bluetooth, color: t.accent),
              title: Text('Avvia uscita Outdoor', style: t?.display(19, color: t.inkOnCanvas)),
              subtitle: t == null ? null : const Text('Usa Bluetooth e GPS'),
              onTap: () => Navigator.pop(context, 'legacy'),
            ),
            if (canResume && !canDeliverWithdrawal && name != null)
              StatefulBuilder(builder: (_, update) => visibility(
                showOnResume, (value) => update(() => showOnResume = value),
              )),
            if (canResume || canDeliverWithdrawal)
              ListTile(
                title: Text(
                  canDeliverWithdrawal
                      ? 'Consegna il ritiro del consenso'
                      : 'Riprendi l’uscita condivisa',
                ),
                onTap: () => Navigator.pop(context, 'resume'),
              ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || mode == null) return null;
  if (mode == 'legacy') return (mode: null, flags: 0, room: null, displayName: null);
  if (mode == 'resume') {
    return (mode: SharedOutingStart.resume, flags: 0, room: null,
        displayName: !canDeliverWithdrawal && showOnResume ? name : null);
  }
  final joining = mode == 'join';
  var consent = false;
  var archive = false;
  var keepCopies = false;
  var history = false;
  var code = '';
  return showDialog<SharedOutingChoice>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        backgroundColor: t?.canvas,
        title: Text(
          joining ? 'Richiedi ingresso' : 'Uscita condivisa offline',
          style: t?.display(25, color: t.inkOnCanvas),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (t != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('La tua traccia', style: t.display(21, color: t.inkOnCanvas)),
                ),
              if (joining) _roomField((value) => update(() => code = value)),
              if (name != null)
                visibility(showOnStart, (value) => update(() => showOnStart = value)),
              CheckboxListTile(
                value: consent,
                title: const Text(
                  'Condivido la mia traccia con i membri verificati e consento loro di inoltrarla nel gruppo.',
                ),
                onChanged: (value) => update(() => consent = value == true),
              ),
              CheckboxListTile(
                value: archive,
                title: const Text(
                  'Conservo la mia traccia cifrata e autorizzo i membri a conservarne una copia.',
                ),
                onChanged: (value) => update(() => archive = value == true),
              ),
              CheckboxListTile(
                value: keepCopies,
                title: const Text(
                  'Conservo su questo telefono le copie autorizzate dagli altri autori.',
                ),
                onChanged: (value) => update(() => keepCopies = value == true),
              ),
              CheckboxListTile(
                value: history,
                title: const Text(
                  'I nuovi membri possono ricevere anche la mia traccia precedente al loro ingresso.',
                ),
                onChanged: consent ? (value) => update(() => history = value == true) : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(
            onPressed: joining && !WifiDirectGroupOnboarding.validRoom(code)
                ? null
                : () {
                    Navigator.pop(context, (
                      mode: joining ? SharedOutingStart.join : SharedOutingStart.create,
                      // These bits match the signed author policy in Android.
                      flags:
                          (consent ? 1 : 0) |
                          (archive ? 2 : 0) |
                          (consent && history ? 4 : 0) |
                          (keepCopies ? 8 : 0),
                      room: joining ? code : null,
                      displayName: showOnStart ? name : null,
                    ));
                  },
            child: Text(joining ? 'Invia richiesta' : 'Avvia'),
          ),
        ],
      ),
    ),
  );
}

Widget _roomField(ValueChanged<String> changed) => TextField(
  keyboardType: TextInputType.number,
  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
  decoration: const InputDecoration(labelText: 'Codice di ingresso a due cifre'),
  onChanged: changed,
);

class SharedOutingPanel extends StatelessWidget {
  const SharedOutingPanel({super.key, required this.outing, required this.onWithdraw});

  final SharedOutingController outing;
  final Future<void> Function() onWithdraw;

  String _revocableLabel(String id) {
    final name = outing.participantNames[id];
    final code = id.substring(0, id.length.clamp(0, 8));
    return name == null ? code : '$name ($code)';
  }

  Future<void> _retry(BuildContext context) async {
    var code = '';
    final value = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Richiedi ingresso'),
          content: _roomField((text) => update(() => code = text)),
          actions: [
            FilledButton(
              onPressed: WifiDirectGroupOnboarding.validRoom(code)
                  ? () => Navigator.pop(context, code)
                  : null,
              child: const Text('Cerca invito'),
            ),
          ],
        ),
      ),
    );
    if (value != null) await outing.retryJoin(value);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: outing,
    builder: (context, _) => outing.canRetryRelease
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed: outing.retryRelease,
                icon: const Icon(Icons.refresh),
                label: const Text('Riprova rilascio'),
              ),
              _panel(context),
            ],
          )
        : _panel(context),
  );

  Widget _panel(BuildContext context) =>
    ExpansionTile(
      key: ValueKey((outing.sas != null, outing.room != null, outing.awaitingInvite)),
      initiallyExpanded:
          ConvoyDesignTokens.maybeOf(context) != null &&
          (outing.sas != null || outing.room != null || outing.awaitingInvite),
      title: const Text('Uscita condivisa offline'),
      subtitle: Text(
        ConvoyDesignTokens.maybeOf(context) == null || outing.awaitingInvite
            ? outing.status
            : 'Inviti, consenso e stato tecnico',
      ),
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: ConvoyDesignTokens.maybeOf(context) == null ? 224 : double.infinity,
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                if (outing.viaRadioOwner)
                  Text(outing.room == null
                      ? 'Attendo il codice dal ponte radio'
                      : 'Il nuovo partecipante deve confrontare e confermare la verifica visiva con chi ospita la rete.'),
                if (outing.requestedByPeer)
                  const Text('Invito richiesto dall’altro membro. Verifica tu il nuovo partecipante.'),
                if (outing.room case final room?) ...[
                  Text('Codice $room', style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.bold)),
                  const Text('Comunicalo solo al partecipante che vuoi invitare.'),
                ],
                if (outing.awaitingInvite)
                  TextButton(
                    onPressed: outing.canRetryJoin ? () => _retry(context) : null,
                    child: const Text('Richiedi ingresso'),
                  ),
                if (outing.sas case final sas?) ...[
                  if (ConvoyDesignTokens.maybeOf(context) case final t?)
                    Container(
                      width: double.infinity,
                      color: const Color(0xff103c31),
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        children: [
                          Text(
                            'Verifica visiva',
                            style: t.caption(color: const Color(0xffffce85), size: 14),
                          ),
                          Semantics(
                            label: 'Verifica visiva $sas',
                            excludeSemantics: true,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                sas,
                                style: t
                                    .data(46, color: Colors.white)
                                    .copyWith(fontFamily: 'JetBrainsMono', letterSpacing: 4),
                              ),
                            ),
                          ),
                          const SizedBox(width: 170, child: SegnaviaRidge()),
                        ],
                      ),
                    )
                  else
                    Text('Verifica visiva $sas'),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Text(
                      'Confronta il codice sui due telefoni e conferma solo se riconosci la persona.',
                      textAlign: TextAlign.center,
                    ),
                  ),

                  FilledButton(
                    onPressed: outing.approved ? null : outing.approve,
                    child: Text(
                      outing.approved
                          ? 'Attendo l’altra conferma'
                          : (outing.inviting ? 'Autorizza partecipante' : 'Conferma partecipante'),
                    ),
                  ),
                ],
                if (outing.canInvite &&
                    (ConvoyDesignTokens.maybeOf(context) == null ||
                        outing.sas != null ||
                        outing.room != null ||
                        outing.awaitingInvite))
                  TextButton(
                    onPressed: outing.invite,
                    child: const Text('Inserisci un nuovo partecipante'),
                  ),
                if (!outing.awaitingInvite && !outing.deliveringWithdrawal)
                  TextButton(
                    onPressed: () async {
                      if (await _confirm(
                        context,
                        'Ritira consenso e lascia l’uscita',
                        'I membri che ricevono il ritiro smettono di vedere e inoltrare la tua traccia. Le adesioni già autorizzate restano valide.',
                      )) {
                        await onWithdraw();
                      }
                    },
                    child: const Text('Ritira consenso'),
                  ),
                for (final entry in outing.revocable.entries)
                  TextButton(
                    onPressed: () async {
                      if (await _confirm(
                        context,
                        'Revoca ammissione',
                        'Revocare l’ammissione del membro ${_revocableLabel(entry.value)}?',
                      )) {
                        await outing.revoke(entry.key);
                      }
                    },
                    child: Text('Revoca ammissione ${_revocableLabel(entry.value)}'),
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Scansioni ${outing.scans} · ${outing.scanMs ~/ 1000} s · tentativi ${outing.attempts} · rotazioni ${outing.rotations}\n'
                    'Ultimo rientro ${outing.lastRecoveryMs ?? "—"} ms · RX ${outing.bytesIn} B · TX ${outing.bytesOut} B\n'
                    'Dall’avvio radio (ms) · scoperta ${outing.matchMs ?? "—"} · gruppo ${outing.groupMs ?? "—"} · socket ${outing.socketMs ?? "—"}\n'
                    'SAS ${outing.sasMs ?? "—"} · conferma locale ${outing.confirmMs ?? "—"} · link verificato ${outing.linkMs ?? "—"}\n'
                    'Primo fix remoto ${outing.firstFixMs < 0 ? "—" : "${outing.firstFixMs} ms"} · intervallo max ${outing.maxIntervalMs} ms\n'
                    'Conferme RAM ${outing.ramAck} · archivio ${outing.diskAck} · punti salvati ${outing.stored}'
                    '\nUltima interruzione · ${outing.lastFailure.isEmpty ? "—" : outing.lastFailure}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );

  Future<bool> _confirm(BuildContext context, String title, String detail) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Conferma'),
            ),
          ],
        ),
      ) ??
      false;
}
