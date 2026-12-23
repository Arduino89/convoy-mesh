import 'package:flutter/material.dart';

import '../ledger/shared_outing_controller.dart';
import '../ledger/shared_outing_panel.dart';
import 'design_tokens.dart';
import 'segnavia.dart';

bool directFixFresh(int seconds) => seconds >= 0 && seconds <= 15;

String linkLabel(SharedOutingController outing) {
  if (!outing.connected) return outing.status;
  final peers = outing.presentPeers.toList()..sort();
  final named = peers.any(outing.participantNames.containsKey);
  if (outing.present > 1) {
    final fresh = outing.directs.values.where((fix) => directFixFresh((fix['ageMs'] as int) ~/ 1000)).length;
    if (!named) return '${outing.present} sul link · $fresh con fix fresco';
    final title = peers.map(outing.participantLabel).join(' e ');
    final state = switch (fresh) {
      0 => 'nessuna posizione recente',
      1 => '1 posizione recente',
      _ => '$fresh posizioni recenti',
    };
    return '$title · $state';
  }
  final fix = outing.direct;
  if (fix == null) {
    return named ? '${outing.participantLabel(peers.first)} · nessuna posizione recente'
        : 'Sul link · nessun fix fresco';
  }
  final age = (fix['ageMs'] as int) ~/ 1000;
  final state = directFixFresh(age) ? 'fix' : 'fix non fresco';
  if (named) {
    final label = outing.participantLabel(fix['author'] as String);
    return '$label · ${directFixFresh(age) ? "posizione" : "ultima posizione"} di $age s fa';
  }
  return '${outing.participantLabel(fix['author'] as String)} sul link · $state $age s';
}

/// Presence comes from this contact, independent of GPS and saved history.
class SharedParticipants extends StatelessWidget {
  const SharedParticipants(this.outing, {super.key});
  final SharedOutingController outing;

  @override
  Widget build(BuildContext context) {
    final t = ConvoyDesignTokens.maybeOf(context);
    final positions = outing.directs;
    final peers = outing.connected ? outing.presentPeers.toList() : <String>[];
    peers.sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (outing.displayName case final name?)
          Text('Il tuo nome · $name', style: t?.body(15, color: t.inkMutedOnCanvas)),
        for (final peer in peers)
          Row(
            children: [
              Icon(Icons.person_outline, color: t?.inkOnCanvas, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(outing.participantLabel(peer),
                  style: t?.body(16, color: t.inkOnCanvas, weight: FontWeight.w800))),
              Flexible(child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  positions[peer] == null ? 'Senza posizione'
                      : 'GPS · ${(positions[peer]!['ageMs'] as int) ~/ 1000} s fa',
                  textAlign: TextAlign.end,
                  style: t?.body(13, color: t.inkMutedOnCanvas),
                ),
              )),
            ],
          ),
      ],
    );
  }
}

/// Only authorized map projections. No inferred roster, radio reach or remote age.
class SharedGroup extends StatelessWidget {
  const SharedGroup({
    super.key,
    required this.outing,
    required this.onWithdraw,
    required this.tokens,
  });
  final SharedOutingController outing;
  final Future<void> Function() onWithdraw;
  final ConvoyDesignTokens tokens;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: outing,
    builder: (context, _) {
      final t = tokens;
      final positions = outing.directs;
      final entries = outing.trails.entries.where((e) => e.value.isNotEmpty).toList();
      final verifying = outing.sas != null || outing.room != null || outing.awaitingInvite;
      return SafeArea(
        bottom: false,
        child: ListView(
          key: ValueKey(('shared-group', outing.sas != null)),
          padding: EdgeInsets.only(bottom: t.space(5)),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.hPad, vertical: 12),
              child: SegnaviaBrand(t),
            ),
            Divider(height: 1, color: t.outline),
            Padding(
              padding: EdgeInsets.fromLTRB(t.hPad, 16, t.hPad, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Gruppo', style: t.display(33, color: t.inkOnCanvas)),
                  Text(
                    'Uscita condivisa · Wi-Fi Direct',
                    style: t.body(14, color: t.inkMutedOnCanvas),
                  ),
                ],
              ),
            ),
            if (!verifying)
              RepaintBoundary(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: t.heroBackground),
                  child: CustomPaint(
                    painter: t.showTopoContours
                        ? SegnaviaContours(t.heroInk.withValues(alpha: .09))
                        : null,
                    child: Padding(
                      padding: EdgeInsets.all(t.hPad),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                outing.connected ? Icons.sensors : Icons.sensors_off,
                                color: t.heroOfflineInk,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                outing.connected ? 'SUL LINK' : 'SENZA LINK',
                                style: t.caption(color: t.heroOfflineInk),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            outing.connected ? linkLabel(outing) : outing.status,
                            style: t.display(23, color: t.heroInk),
                          ),
                          if (outing.connected)
                            Text(outing.status, style: t.body(14, color: t.heroInk)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (!verifying && (outing.connected || outing.displayName != null))
              Padding(
                padding: EdgeInsets.fromLTRB(t.hPad, 10, t.hPad, 0),
                child: SharedParticipants(outing),
              ),
            if (outing.canInvite && !verifying)
              Padding(
                padding: EdgeInsets.fromLTRB(t.hPad, 14, t.hPad, 0),
                child: FilledButton.icon(
                  onPressed: outing.invite,
                  icon: const Icon(Icons.person_add_alt),
                  label: const Text('Inserisci un nuovo partecipante'),
                ),
              ),
            SharedOutingPanel(outing: outing, onWithdraw: onWithdraw),
            if (!outing.deliveringWithdrawal && !verifying)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: t.hPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),
                    Text('Tracce sul telefono', style: t.display(20, color: t.inkOnCanvas)),
                    Divider(color: t.accent, thickness: 2),
                    if (entries.isEmpty)
                      Text(
                        'Nessuna traccia disponibile',
                        style: t.body(15, color: t.inkMutedOnCanvas),
                      ),
                    for (final entry in entries) ...[
                      _TrackRow(
                        t,
                        outing.owns(entry.key),
                        outing.participantLabel(entry.key),
                        entry.value.length ~/ 3,
                        positions.containsKey(entry.key)
                            ? directFixFresh((positions[entry.key]!['ageMs'] as int) ~/ 1000)
                            : null,
                      ),
                      Divider(color: t.outline),
                    ],
                    Text(
                      'Lo storico non indica la presenza radio.',
                      style: t.body(14, color: t.inkMutedOnCanvas),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _TrackRow extends StatelessWidget {
  const _TrackRow(this.t, this.own, this.author, this.points, this.fresh);
  final ConvoyDesignTokens t;
  final bool own;
  final bool? fresh;
  final String author;
  final int points;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(
          own
              ? Icons.person
              : fresh == true
              ? Icons.circle
              : fresh == false
              ? Icons.schedule
              : Icons.square_outlined,
          color: t.accent,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                own ? 'La mia traccia' : 'Autore $author',
                style: t.body(16, color: t.inkOnCanvas, weight: FontWeight.w800),
              ),
              if (!own)
                Text(
                  fresh == null ? 'Storico' : fresh! ? 'Fix fresco' : 'Fix diretto non fresco',
                  style: t.body(14, color: t.inkMutedOnCanvas),
                ),
            ],
          ),
        ),
        Text('$points pt', style: t.data(14, color: t.inkOnCanvas)),
      ],
    ),
  );
}
