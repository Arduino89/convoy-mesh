import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design_tokens.dart';

class SegnaviaBrand extends StatelessWidget {
  const SegnaviaBrand(this.tokens, {super.key});
  final ConvoyDesignTokens tokens;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      CustomPaint(size: const Size(32, 26), painter: _Mark(tokens.accent)),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          tokens.copy.appKicker,
          style: tokens.body(17, color: tokens.inkOnCanvas, weight: FontWeight.w800),
        ),
      ),
    ],
  );
}

class _Mark extends CustomPainter {
  const _Mark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(1, 22)
      ..lineTo(12, 4)
      ..lineTo(17, 13)
      ..lineTo(21, 7)
      ..lineTo(31, 22)
      ..close()
      ..moveTo(8, 22)
      ..lineTo(12, 15)
      ..lineTo(16, 22)
      ..lineTo(21, 14)
      ..lineTo(26, 22);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(_Mark old) => color != old.color;
}

/// Static drawing from the approved 390-unit Segnavia illustration.
/// Transparent sky adapts to the surrounding paper or verification panel.
class SegnaviaRidge extends StatelessWidget {
  const SegnaviaRidge({super.key});
  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: AspectRatio(
      aspectRatio: 390 / 183,
      child: ClipRect(child: CustomPaint(painter: _Ridge())),
    ),
  );
}

class _Ridge extends CustomPainter {
  const _Ridge();
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 390);
    final brush = Paint();
    const pine = Color(0xff103c31), gold = Color(0xfff4b655);
    c.drawCircle(const Offset(287, 85), 44, brush..color = const Color(0xfff2a335));
    for (int i = -10; i <= 10; i++) {
      final a = i * math.pi / 20;
      final d = Offset(math.sin(a), -math.cos(a));
      const center = Offset(287, 85);
      c.drawLine(
        center + d * 51,
        center + d * (i % 3 == 0 ? 63 : 56),
        brush
          ..color = gold
          ..strokeWidth = 1,
      );
    }
    void face(int color, List<double> xy) {
      final path = Path()..moveTo(xy[0], xy[1]);
      for (int i = 2; i < xy.length; i += 2) {
        path.lineTo(xy[i], xy[i + 1]);
      }
      c.drawPath(path..close(), brush..color = Color(color));
    }

    face(0xff9caf99, [
      0,
      81,
      35,
      65,
      51,
      79,
      74,
      68,
      108,
      90,
      145,
      82,
      166,
      57,
      193,
      84,
      219,
      69,
      227,
      74,
      244,
      60,
      286,
      100,
      321,
      79,
      332,
      82,
      364,
      49,
      390,
      71,
      390,
      190,
      0,
      190,
    ]);
    face(0xff527e68, [
      0,
      111,
      33,
      84,
      48,
      89,
      59,
      78,
      79,
      89,
      113,
      54,
      122,
      58,
      147,
      31,
      159,
      50,
      166,
      46,
      206,
      91,
      225,
      81,
      263,
      111,
      319,
      91,
      347,
      65,
      390,
      100,
      390,
      190,
      0,
      190,
    ]);
    face(0xfff3e9cd, [
      50,
      114,
      113,
      54,
      122,
      58,
      147,
      31,
      140,
      57,
      126,
      80,
      135,
      55,
      113,
      72,
      113,
      61,
      95,
      87,
      100,
      71,
    ]);
    face(0xfff3e9cd, [147, 31, 159, 50, 166, 46, 192, 76, 168, 58, 161, 64, 156, 53, 156, 60]);
    face(0xfff3e9cd, [318, 93, 347, 65, 364, 80, 347, 72, 342, 83, 341, 76]);
    face(0xff285947, [
      0,
      80,
      55,
      108,
      77,
      103,
      110,
      124,
      148,
      81,
      154,
      86,
      166,
      66,
      207,
      96,
      217,
      93,
      259,
      122,
      314,
      102,
      352,
      115,
      390,
      85,
      390,
      190,
      0,
      190,
    ]);
    face(0xffb9c9ad, [120, 115, 148, 81, 154, 86, 166, 66, 161, 85, 146, 101, 151, 89]);
    c.drawPath(
      Path()
        ..moveTo(0, 110)
        ..quadraticBezierTo(83, 119, 165, 145)
        ..lineTo(390, 104)
        ..lineTo(390, 190)
        ..lineTo(0, 190),
      brush..color = const Color(0xff346553),
    );
    final woods = Path()..moveTo(0, 190);
    final rng = math.Random(1901);
    for (double x = -3; x <= 396; x += 4) {
      final y = 141 + math.sin(x / 61) * 16 - 10 * math.cos(x / 42);
      final h = (7 + rng.nextDouble() * 19) * (x > 312 ? 1.95 : 1);
      woods
        ..lineTo(x - 2, y)
        ..lineTo(x, y - h)
        ..lineTo(x + 2, y);
    }
    c.drawPath(
      woods
        ..lineTo(390, 190)
        ..close(),
      brush..color = pine,
    );
    c.drawPath(
      Path()
        ..moveTo(75, 190)
        ..quadraticBezierTo(63, 173, 134, 165)
        ..quadraticBezierTo(205, 157, 171, 146)
        ..quadraticBezierTo(137, 135, 204, 130),
      brush
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    c.drawCircle(const Offset(204, 130), 4, brush..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_Ridge old) => false;
}

/// Decorative contours, independent of coordinates and radio measurements.
class SegnaviaContours extends CustomPainter {
  const SegnaviaContours(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final center in [Offset(15, size.height * .17), Offset(size.width, size.height * .85)]) {
      for (int i = 0; i < 18; i++) {
        final r = 15.0 + i * 11;
        final path = Path();
        for (int j = 0; j < 120; j++) {
          final a = j * math.pi / 60;
          final radius =
              r *
              (1 +
                  .16 * math.sin(3 * a + r / 75) +
                  .10 * math.cos(2 * a) +
                  .035 * math.cos(6 * a + r / 36));
          final p = center + Offset(radius * math.cos(a), radius * .83 * math.sin(a));
          if (j == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(
          path..close(),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = i % 4 == 0 ? 1 : .7
            ..color = color,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SegnaviaContours old) => color != old.color;
}
