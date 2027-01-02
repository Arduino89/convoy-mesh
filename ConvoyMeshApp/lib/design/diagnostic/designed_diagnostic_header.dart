import 'package:flutter/material.dart';

import '../../services/diagnostic_recorder.dart';
import '../design_tokens.dart';
import '../outdoor_components.dart';
import '../radar/radar_components.dart';

/// Visual status header for the diagnostic recording card when Outdoor Premium
/// is active. Keeps idle height compact so the Start CTA remains above the fold.
class DesignedDiagnosticStatusStrip extends StatelessWidget {
  const DesignedDiagnosticStatusStrip({
    super.key,
    required this.tokens,
    required this.active,
    required this.ready,
    required this.persistent,
    required this.elapsed,
    required this.remaining,
    required this.eventCount,
    required this.droppedEvents,
  });

  final ConvoyDesignTokens tokens;
  final bool active;
  final bool ready;
  final bool persistent;
  final Duration elapsed;
  final Duration remaining;
  final int eventCount;
  final int droppedEvents;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final totalMs = DiagnosticRecorder.maxDuration.inMilliseconds;
    final fraction = totalMs <= 0 ? 0.0 : (elapsed.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final statusColor = ready ? t.positive : t.warning;

    if (active) {
      return Container(
        decoration: BoxDecoration(
          gradient: t.heroBackground,
          borderRadius: BorderRadius.circular(t.radiusMedium),
        ),
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Acquisizione locale attiva', style: t.caption(color: t.heroOfflineInk, size: 13)),
            Text(persistent ? 'File locale' : 'Solo memoria', style: t.body(14, color: t.heroInk)),
            const SizedBox(height: 8),
            Text('Restante', style: t.body(14, color: t.heroInk)),
            Text(
              DiagnosticRecorder.formatDuration(remaining),
              style: t.data(42, color: t.heroInk).copyWith(fontFamily: 'JetBrainsMono'),
            ),
            LinearProgressIndicator(
              value: fraction,
              minHeight: 7,
              backgroundColor: t.heroInk.withValues(alpha: .25),
              color: t.heroOfflineInk,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                for (final stat in [
                  'Trascorso ${DiagnosticRecorder.formatDuration(elapsed)}',
                  'Eventi $eventCount',
                  'Scartati $droppedEvents',
                ])
                  Text(stat, style: t.body(13, color: t.heroInk)),
              ],
            ),
          ],
        ),
      );
    }
    return Container(
      margin: EdgeInsets.only(bottom: t.space(1.75)),
      padding: EdgeInsets.symmetric(horizontal: t.space(2.75), vertical: t.space(1.4)),
      decoration: BoxDecoration(
        color: t.surfaceRaised,
        borderRadius: BorderRadius.circular(t.radiusSmall),
        border: Border.all(color: t.outline, width: t.borderWidth),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 250;
          final statusLine = Row(
            mainAxisSize: narrow ? MainAxisSize.min : MainAxisSize.max,
            children: [
              LiveDot(
                active: false,
                pulseEnabled: t.shouldPulseLive,
                color: statusColor,
                size: 7.5,
              ),
              SizedBox(width: t.space(1.5)),
              Flexible(
                child: Text(
                  t.label(ready ? 'Pronto per registrare' : 'In attesa di modalità Vicini'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption(color: statusColor, size: 11),
                ),
              ),
            ],
          );
          final storageBadge = OutdoorStatusBadge(
            tokens: t,
            label: persistent ? 'File locale' : 'Solo memoria',
            tone: persistent ? OutdoorTone.positive : OutdoorTone.warning,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (narrow) ...[
                statusLine,
                SizedBox(height: t.space(1)),
                storageBadge,
              ] else
                Row(
                  children: [
                    Expanded(child: statusLine),
                    SizedBox(width: t.space(1.5)),
                    Flexible(flex: 0, child: storageBadge),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
