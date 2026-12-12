import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../wifi_direct_lab/wifi_direct_group_onboarding.dart';
import 'shared_outing_controller.dart';

typedef SharedOutingChoice = ({
  SharedOutingStart? mode,
  int flags,
  String? room,
});

Future<SharedOutingChoice?> chooseOuting(
  BuildContext context, {
  required bool canResume,
  bool canDeliverWithdrawal = false,
}) async {
  final mode = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Wrap(
        children: [
          ListTile(
            title: const Text('Avvia uscita Outdoor'),
            onTap: () => Navigator.pop(context, 'legacy'),
          ),
          ListTile(
            title: const Text('Avvia uscita condivisa offline'),
            onTap: () => Navigator.pop(context, 'create'),
          ),
          ListTile(
            title: const Text('Richiedi ingresso'),
            onTap: () => Navigator.pop(context, 'join'),
          ),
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
  );
  if (!context.mounted || mode == null) return null;
  if (mode == 'legacy') return (mode: null, flags: 0, room: null);
  if (mode == 'resume') {
    return (mode: SharedOutingStart.resume, flags: 0, room: null);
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
        title: Text(joining ? 'Richiedi ingresso' : 'Uscita condivisa offline'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (joining) _roomField((value) => update(() => code = value)),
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
                onChanged: consent
                    ? (value) => update(() => history = value == true)
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: joining && !WifiDirectGroupOnboarding.validRoom(code)
                ? null
                : () {
                    Navigator.pop(context, (
                      mode: joining
                          ? SharedOutingStart.join
                          : SharedOutingStart.create,
                      // These bits match the signed author policy in Android.
                      flags:
                          (consent ? 1 : 0) |
                          (archive ? 2 : 0) |
                          (consent && history ? 4 : 0) |
                          (keepCopies ? 8 : 0),
                      room: joining ? code : null,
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
  inputFormatters: [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(2),
  ],
  decoration: const InputDecoration(
    labelText: 'Codice di ingresso a due cifre',
  ),
  onChanged: changed,
);

class SharedOutingPanel extends StatelessWidget {
  const SharedOutingPanel({
    super.key,
    required this.outing,
    required this.onWithdraw,
  });

  final SharedOutingController outing;
  final Future<void> Function() onWithdraw;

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
    builder: (context, _) => ExpansionTile(
      title: const Text('Uscita condivisa offline'),
      subtitle: Text(outing.status),
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 224),
          child: SingleChildScrollView(
            child: Column(
              children: [
                if (outing.canInvite)
                  TextButton(
                    onPressed: outing.invite,
                    child: const Text('Inserisci un nuovo partecipante'),
                  ),
                if (outing.room case final room?)
                  Text('Codice $room · comunica il codice al partecipante'),
                if (outing.awaitingInvite)
                  TextButton(
                    onPressed: () => _retry(context),
                    child: const Text('Richiedi ingresso'),
                  ),
                if (outing.sas case final sas?) ...[
                  Text('Verifica visiva $sas'),
                  const Text(
                    'Confronta il codice sui due telefoni e conferma solo se riconosci la persona.',
                    textAlign: TextAlign.center,
                  ),
                  FilledButton(
                    onPressed: outing.approved ? null : outing.approve,
                    child: Text(
                      outing.approved
                          ? 'Attendo l’altra conferma'
                          : (outing.canInvite
                                ? 'Autorizza partecipante'
                                : 'Conferma partecipante'),
                    ),
                  ),
                ],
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
                        'Revocare l’ammissione del membro ${entry.value}?',
                      )) {
                        await outing.revoke(entry.key);
                      }
                    },
                    child: Text('Revoca ammissione ${entry.value}'),
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Scansioni ${outing.scans} · ${outing.scanMs ~/ 1000} s · tentativi ${outing.attempts} · rotazioni ${outing.rotations}\n'
                    'Ultimo rientro ${outing.lastRecoveryMs} ms · RX ${outing.bytesIn} B · TX ${outing.bytesOut} B\n'
                    'Conferme RAM ${outing.ramAck} · archivio ${outing.diskAck} · punti salvati ${outing.stored}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String detail,
  ) async =>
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
