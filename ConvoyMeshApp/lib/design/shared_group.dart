import 'package:flutter/material.dart';

import '../ledger/shared_outing_controller.dart';
import '../ledger/shared_outing_panel.dart';
import 'design_tokens.dart';
import 'segnavia.dart';

/// Local abbreviations are for reading the map, never for admission or SAS.
String authorLabel(String id) => id.substring(0, id.length.clamp(0, 4)).toUpperCase();

bool directFixFresh(int seconds) => seconds >= 0 && seconds <= 15;

String linkLabel(SharedOutingController outing) {
  if (!outing.connected) return outing.status;
  if (outing.present > 1) {
    final fresh = outing.directs.values.where((fix) => directFixFresh((fix['ageMs'] as int) ~/ 1000)).length;
    return '${outing.present} sul link · $fresh con fix fresco';
  }
  final fix = outing.direct;
  if (fix == null) return 'Sul link · nessun fix fresco';
  final age = (fix['ageMs'] as int) ~/ 1000;
  final state = directFixFresh(age) ? 'fix' : 'fix non fresco';
  return '${authorLabel(fix['author'] as String)} sul link · $state $age s';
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
                        entry.key,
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
                own ? 'La mia traccia' : 'Autore ${authorLabel(author)}',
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
