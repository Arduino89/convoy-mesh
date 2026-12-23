
import 'package:flutter/material.dart';

import '../../location/gps_visual_state.dart';
import '../segnavia.dart';
import '../design_presets.dart';
import '../design_tokens.dart';
import '../outdoor_components.dart';

/// Purely visual wrapper and controls for the Map screen in Outdoor Premium.
/// All map data, trails, circles and markers remain owned by `MapPage`.
class DesignedMapScaffold extends StatelessWidget {
  const DesignedMapScaffold({
    super.key,
    required this.tokens,
    required this.gpsVisual,
    required this.gpsStatusText,
    this.historyStatusText,
    this.sharedStatus,
    required this.onlineBasemap,
    required this.peerCountWithFix,
    required this.hasOwnTrail,
    this.keepsArchive = false,
    required this.mapChild,
    required this.onLocate,
    required this.onToggleBasemap,
    required this.onClearTrail,
    required this.onChooseDesign,
  });

  final ConvoyDesignTokens tokens;
  final GpsVisualState gpsVisual;
  final String gpsStatusText;
  final String? sharedStatus;
  final String? historyStatusText;
  final bool onlineBasemap;
  final int peerCountWithFix;
  final bool hasOwnTrail;
  final bool keepsArchive;
  final Widget mapChild;
  final VoidCallback onLocate;
  final ValueChanged<bool>? onToggleBasemap;
  final VoidCallback onClearTrail;
  final VoidCallback onChooseDesign;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final dark = t.brightness == Brightness.dark;
    final sidePad = t.hPad * 0.78;

    return Scaffold(
      backgroundColor: t.canvas,
      body: Stack(children: [
        // Offline vector/topographic surface sits beneath FlutterMap so offline
        // sessions remain crisp and readable without network tiles.
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _OfflineCartoPainter(tokens: t),
            ),
          ),
        ),
        Positioned.fill(child: mapChild),
        // Top floating GPS status bar + Customise trigger
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(sidePad, t.space(2.5), sidePad, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _GpsStatusPill(
                      tokens: t,
                      gpsVisual: gpsVisual,
                      gpsStatusText: gpsStatusText,
                      historyStatusText: historyStatusText,
                      peerCountWithFix: sharedStatus==null?peerCountWithFix:0,
                      onTap: onLocate,
                    ),
                  ),
                  SizedBox(width: t.space(2)),
                  _FloatingCircleButton(
                    key: const Key('map-open-design-btn'),
                    tokens: t,
                    icon: Icons.palette_outlined,
                    tooltip: 'Personalizza Outdoor Premium o torna a Originale',
                    onTap: onChooseDesign,
                  ),
                ],
              ),
            ),
          ),
        ),
        // Bottom one-handed thumb dock
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(t.hPad,12,t.hPad,6),
            decoration: BoxDecoration(
              color: t.surface.withValues(alpha: dark ? 0.94 : 0.96),
              borderRadius: BorderRadius.vertical(top:Radius.circular(t.radiusLarge)),
              border: Border.all(color: t.outline, width: t.borderWidth),
              boxShadow: t.elevated ? t.shadow : const [],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if(sharedStatus case final status?)...[
                  Row(children:[
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Text('Uscita condivisa',style:t.display(22)),
                      Text(status,style:t.body(14,color:t.inkMuted)),
                    ])),
                    Icon(Icons.groups_outlined,color:t.accent),
                  ]),
                  const SizedBox(height:10),
                ],
                Row(children: [
                  Expanded(
                    child: _PrimaryLocateButton(
                      tokens: t,
                      gpsVisual: gpsVisual,
                      onTap: onLocate,
                    ),
                  ),
                  SizedBox(width: t.space(2)),
                  _DockIconButton(
                    tokens: t,
                    icon: Icons.info_outline,
                    tooltip: 'Legenda mappa e mappe offline',
                    onTap: () => _showLegend(context),
                  ),
                  if(sharedStatus==null)...[SizedBox(width: t.space(1.5)),
                  _DockIconButton(
                    tokens: t,
                    icon: Icons.delete_outline,
                    tooltip: keepsArchive ? 'Rimuovi traccia dalla mappa' : 'Cancella la mia traccia',
                    destructive: true,
                    enabled: hasOwnTrail,
                    onTap: () => _confirmClearTrail(context),
                  )],
                ]),
                SizedBox(height: t.space(2)),
                Row(children: [
                  Icon(
                    onlineBasemap ? Icons.public : Icons.layers_clear_outlined,
                    size: t.iconSize(16),
                    color: onlineBasemap ? t.accent : t.inkMuted,
                  ),
                  SizedBox(width: t.space(2)),
                  Expanded(
                    child: Text(
                      onlineBasemap
                          ? 'Sfondo OpenStreetMap online'
                          : 'Solo reticolo locale (offline)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body(13, color: t.ink, weight: FontWeight.w600),
                    ),
                  ),
                  if(onToggleBasemap!=null) Switch.adaptive(
                    value: onlineBasemap,
                    onChanged: onToggleBasemap,
                  ),
                ]),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Future<void> _showLegend(BuildContext context) {
    final t = tokens;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(t.hPad, 0, t.hPad, t.space(5)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutdoorCardHeader(
                tokens: t,
                icon: Icons.map_outlined,
                title: 'Legenda mappa',
                subtitle: 'Cosa indicano marker, cerchi e tracce',
              ),
              SizedBox(height: t.space(3.5)),
              _legendRow(
                icon: Icons.radio_button_unchecked,
                color: t.accent,
                title: 'Cerchi = incertezza GPS stimata',
                subtitle:
                    'La sovrapposizione dei cerchi non dimostra posizione identica.',
              ),
              SizedBox(height: t.space(2.5)),
              _legendRow(
                icon: Icons.more_horiz,
                color: t.highlight,
                title: 'Tratteggio = percorso recuperato',
                subtitle:
                    'Punti di traccia ricevuti via HISTORY dopo una riconnessione BLE.',
              ),
              SizedBox(height: t.space(2.5)),
              _legendRow(
                icon: Icons.cloud_off_outlined,
                color: t.inkMuted,
                title: 'Sfondo cartografico online',
                subtitle:
                    'Senza rete restano coordinate, marker e tracce; non sono mappe offline scaricate.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legendRow({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    final t = tokens;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(t.radiusSmall),
        ),
        child: Icon(icon, color: color, size: t.iconSize(19)),
      ),
      SizedBox(width: t.space(3)),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: t.body(14.5, weight: FontWeight.w700)),
          SizedBox(height: t.space(0.5)),
          Text(subtitle, style: t.body(13, color: t.inkMuted)),
        ]),
      ),
    ]);
  }

  Future<void> _confirmClearTrail(BuildContext context) async {
    final t = tokens;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: OutdoorDialogTitle(
          tokens: t,
          icon: Icons.delete_outline,
          title: keepsArchive ? 'Rimuovere la traccia dalla mappa?' : 'Cancellare la tua traccia?',
          tone: OutdoorTone.critical,
        ),
        content: SingleChildScrollView(
          child: Text(
            keepsArchive
                ? 'La traccia verrà rimossa dalla mappa. La copia cifrata del test resta sul telefono.'
                : 'Verranno rimossi i punti della tua traccia visibili in mappa e invalidati eventuali pacchetti HISTORY in coda.',
            style: t.body(14),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: t.critical,
              foregroundColor: t.onCritical,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(keepsArchive ? 'Rimuovi dalla mappa' : 'Cancella traccia'),
          ),
        ],
      ),
    );
    if (confirmed == true) onClearTrail();
  }
}

/// A shared position stays on its exact map point. Only its text can move
/// to avoid covering another label. Other markers keep their original layout.
Widget mapMarkerBody({
  required Widget pin,
  required Widget caption,
  Offset? labelOffset,
  double gap = 3,
}) {
  if (labelOffset == null) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      pin, SizedBox(height: gap), caption,
    ]);
  }
  return Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      pin,
      Transform.translate(
        offset: labelOffset,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 30),
          child: FittedBox(fit: BoxFit.scaleDown, child: caption),
        ),
      ),
    ],
  );
}

/// Marker widget styled for Outdoor Premium.
class DesignedMapMarker extends StatelessWidget {
  const DesignedMapMarker({
    super.key,
    required this.tokens,
    required this.colour,
    required this.label,
    required this.fresh,
    this.isSelf = false,
    this.labelOffset,
  });

  final ConvoyDesignTokens tokens;
  final Color colour;
  final String label;
  final bool fresh;
  final bool isSelf;
  final Offset? labelOffset;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final dark = t.brightness == Brightness.dark;
    final iconFg =
        isSelf ? t.onAccent : DesignPresets.contrastingInkOn(colour);
    final labelBg = fresh ? colour : t.inkMuted;
    final labelFg = DesignPresets.contrastingInkOn(labelBg);
    return Center(
      child: mapMarkerBody(
          labelOffset: labelOffset,
          pin: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: fresh?colour:t.surface,
              borderRadius: BorderRadius.circular(fresh?15:5),
              border: Border.all(
                color: fresh?(dark ? t.canvas : Colors.white):t.inkMuted,
                width: 2.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              isSelf ? Icons.person : Icons.circle,
              color: fresh?iconFg:t.inkMuted,
              size: 17,
            ),
          ),
          caption: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: labelBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: dark
                    ? colour.withValues(alpha: 0.6)
                    : Colors.white.withValues(alpha: 0.22),
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: t.dataFamily ?? t.bodyFamily,
                color: labelFg,
                fontSize: t.sp(12),
                fontWeight: ConvoyDesignTokens.resolveWeight(
                  t.dataFamily ?? t.bodyFamily,
                  FontWeight.w700,
                ),
              ),
            ),
          ),
      ),
    );
  }
}

class _GpsStatusPill extends StatelessWidget {
  const _GpsStatusPill({
    required this.tokens,
    required this.gpsVisual,
    required this.gpsStatusText,
    required this.historyStatusText,
    required this.peerCountWithFix,
    required this.onTap,
  });

  final ConvoyDesignTokens tokens;
  final GpsVisualState gpsVisual;
  final String gpsStatusText;
  final String? historyStatusText;
  final int peerCountWithFix;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final dark = t.brightness == Brightness.dark;
    final tone = gpsVisual.isGreen ? t.positive : t.warning;
    return Material(
      color: t.surface.withValues(alpha: dark ? 0.94 : 0.96),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(t.radiusMedium),
        side: BorderSide(color: t.outline, width: t.borderWidth),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(t.radiusMedium),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: t.space(3.5), vertical: t.space(2.5)),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(t.radiusSmall),
              ),
              child: Icon(
                gpsVisual.mode == GpsVisualMode.off
                    ? Icons.gps_off
                    : gpsVisual.mode == GpsVisualMode.searching
                        ? Icons.gps_not_fixed
                        : Icons.gps_fixed,
                color: tone,
                size: t.iconSize(19),
              ),
            ),
            SizedBox(width: t.space(2.5)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.label(gpsVisual.label),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(13.5, color: tone, weight: FontWeight.w800),
                  ),
                  Text(
                    gpsStatusText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(12, color: t.inkMuted),
                  ),
                  if (historyStatusText case final status?)
                    Text(status, style: t.body(12, color: t.inkMuted)),
                ],
              ),
            ),
            if (peerCountWithFix > 0) ...[
              SizedBox(width: t.space(2)),
              Container(
                padding: EdgeInsets.symmetric(
                    horizontal: t.space(2), vertical: t.space(1)),
                decoration: BoxDecoration(
                  color: t.surfaceRaised,
                  borderRadius: BorderRadius.circular(t.radiusSmall),
                  border: Border.all(color: t.outline, width: t.borderWidth),
                ),
                child: Text(
                  '$peerCountWithFix peer',
                  style: t.data(11.5, color: t.ink, weight: FontWeight.w700),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _PrimaryLocateButton extends StatelessWidget {
  const _PrimaryLocateButton({
    required this.tokens,
    required this.gpsVisual,
    required this.onTap,
  });

  final ConvoyDesignTokens tokens;
  final GpsVisualState gpsVisual;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final tone = gpsVisual.isGreen ? t.accent : t.ink;
    final fg = gpsVisual.isGreen
        ? t.onAccent
        : DesignPresets.contrastingInkOn(t.ink);
    final labelText = gpsVisual.mode == GpsVisualMode.off
        ? t.copy.mapSearchCta
        : t.copy.mapRecenterCta;

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: '${gpsVisual.label} • tocca per localizzarti',
      child: Material(
        color: tone,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.radiusMedium),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(t.radiusMedium),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minHeight: t.minTouchTarget.clamp(48.0, 62.0)),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: t.space(3.5)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.my_location, color: fg, size: t.iconSize(19)),
                SizedBox(width: t.space(2)),
                Flexible(
                  child: Text(
                    t.label(labelText),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(14, color: fg, weight: FontWeight.w800),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    required this.tokens,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.destructive = false,
    this.enabled = true,
  });

  final ConvoyDesignTokens tokens;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool destructive;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final s = t.minTouchTarget.clamp(48.0, 62.0);
    final fg = !enabled
        ? t.inkMuted.withValues(alpha: 0.4)
        : destructive
            ? t.critical
            : t.ink;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: t.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.radiusMedium),
          side: BorderSide(color: t.outline, width: t.borderWidth),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(t.radiusMedium),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: s,
            height: s,
            child: Icon(icon, color: fg, size: t.iconSize(21)),
          ),
        ),
      ),
    );
  }
}

class _FloatingCircleButton extends StatelessWidget {
  const _FloatingCircleButton({
    super.key,
    required this.tokens,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final ConvoyDesignTokens tokens;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final s = (t.minTouchTarget - 4).clamp(48.0, 56.0);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: t.surface.withValues(alpha: 0.95),
        shape: CircleBorder(
          side: BorderSide(color: t.outline, width: t.borderWidth),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: s,
            height: s,
            child: Icon(icon, color: t.ink, size: t.iconSize(20)),
          ),
        ),
      ),
    );
  }
}

/// Topographic offline grid drawn beneath FlutterMap in Outdoor Premium.
class _OfflineCartoPainter extends CustomPainter {
  _OfflineCartoPainter({required this.tokens});
  final ConvoyDesignTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final t = tokens;
    canvas.drawRect(Offset.zero & size, Paint()..color = t.canvas);

    final gridColor =
        t.outline.withValues(alpha: t.brightness == Brightness.dark ? 0.45 : 0.65);
    final minorPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    final majorPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.2;

    const step = 45.0;
    for (var x = 0.0, i = 0; x <= size.width; x += step, i++) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i % 4 == 0 ? majorPaint : minorPaint,
      );
    }
    for (var y = 0.0, j = 0; y <= size.height; y += step, j++) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        j % 4 == 0 ? majorPaint : minorPaint,
      );
    }

    if (t.showTopoContours) {
      SegnaviaContours(t.accent.withValues(alpha:0.14)).paint(canvas,size);
    }
  }

  @override
  bool shouldRepaint(covariant _OfflineCartoPainter old) =>
      old.tokens.canvas != tokens.canvas ||
      old.tokens.outline != tokens.outline ||
      old.tokens.accent != tokens.accent ||
      old.tokens.brightness != tokens.brightness ||
      old.tokens.showTopoContours != tokens.showTopoContours;
}
