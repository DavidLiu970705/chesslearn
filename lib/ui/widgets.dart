import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../core/analysis/accuracy.dart';
import 'theme.dart';

/// A titled surface. Title is plain sentence-case text, no eyebrow labels.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
  });

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  /// Optional section colour shown as a short bar left of the title.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Palette.slate,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (accent != null) ...[
                  Container(
                    width: 4,
                    height: 18,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
  }
}

/// Big condensed number with a small caption underneath.
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.value,
    required this.caption,
    this.color,
    this.size = 40,
  });
  final String value;
  final String caption;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: AppFonts.numerals,
            fontWeight: FontWeight.w800,
            fontSize: size,
            height: 1.0,
            color: color ?? Palette.ivory,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          caption,
          style: const TextStyle(color: Palette.muted, fontSize: 12.5),
        ),
      ],
    );
  }
}

/// Win / draw / loss proportions as one bar.
class WdlBar extends StatelessWidget {
  const WdlBar({
    super.key,
    required this.w,
    required this.d,
    required this.l,
    this.colors = const [Palette.win, Palette.draw, Palette.loss],
    this.height = 14,
    this.showPercent = true,
  });

  final int w, d, l;
  final List<Color> colors;
  final double height;
  final bool showPercent;

  /// White / draw / black colouring for database statistics.
  static const boardColors = [
    Color(0xFFEDE6D6),
    Color(0xFF8C95A0),
    Color(0xFF2A3440),
  ];

  @override
  Widget build(BuildContext context) {
    final t = w + d + l;
    if (t == 0) return SizedBox(height: height);
    Widget seg(int v, Color c) {
      if (v == 0) return const SizedBox.shrink();
      final dark = c.computeLuminance() < 0.4;
      return Expanded(
        flex: v,
        child: Container(
          color: c,
          alignment: Alignment.center,
          child: showPercent && v / t > 0.14
              ? Text(
                  '${(v * 100 / t).round()}%',
                  style: TextStyle(
                    fontSize: height * 0.68,
                    height: 1,
                    color: dark ? Palette.ivory : Palette.ink,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : null,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 3),
      child: SizedBox(
        height: height,
        child: Row(
          children: [seg(w, colors[0]), seg(d, colors[1]), seg(l, colors[2])],
        ),
      ),
    );
  }
}

/// Coloured round marker for a move-quality class.
/// Round review badge for a move class, drawn entirely with vector paths:
/// a flat disc with a soft rim at the bottom and a chunky white glyph with a
/// hard shadow (down-left) in a darker shade of the disc colour.
class MoveClassDot extends StatelessWidget {
  const MoveClassDot(this.c, {super.key, this.size = 20});
  final MoveClass c;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: MoveBadgePainter(c)),
  );
}

class MoveBadgePainter extends CustomPainter {
  const MoveBadgePainter(this.c);
  final MoveClass c;

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    final color = moveClassColor(c);
    final center = Offset(d / 2, d / 2);
    // Rim / drop shadow just under the disc.
    canvas.drawCircle(
      center.translate(0, d * 0.025),
      d / 2,
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.01),
    );
    canvas.drawCircle(center, d / 2, Paint()..color = color);

    canvas.save();
    canvas.scale(d);
    final shadow = Color.lerp(color, Colors.black, 0.38)!;
    canvas.save();
    canvas.translate(-0.022, 0.026);
    _glyph(canvas, shadow);
    canvas.restore();
    _glyph(canvas, Colors.white);
    canvas.restore();
  }

  /// Draws the glyph in unit coordinates (the disc spans 0..1).
  void _glyph(Canvas canvas, Color col) {
    final fill = Paint()
      ..color = col
      ..isAntiAlias = true;
    Paint stroke(double w, {StrokeCap cap = StrokeCap.butt}) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.miter;

    switch (c) {
      case MoveClass.brilliant:
        _bang(canvas, fill, 0.385);
        _bang(canvas, fill, 0.615);
      case MoveClass.great:
        _bang(canvas, fill, 0.5);
      case MoveClass.inaccuracy:
        _question(canvas, col, 0.375, 0.88);
        _bang(canvas, fill, 0.655);
      case MoveClass.mistake:
        _question(canvas, col, 0.5, 1);
      case MoveClass.blunder:
        _question(canvas, col, 0.36, 0.9);
        _question(canvas, col, 0.64, 0.9);
      case MoveClass.miss:
        final p = stroke(0.145);
        canvas.drawLine(const Offset(0.28, 0.28), const Offset(0.72, 0.72), p);
        canvas.drawLine(const Offset(0.72, 0.28), const Offset(0.28, 0.72), p);
      case MoveClass.good:
        canvas.drawPath(
          Path()
            ..moveTo(0.2, 0.53)
            ..lineTo(0.39, 0.71)
            ..lineTo(0.8, 0.32),
          stroke(0.14),
        );
      case MoveClass.best:
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final r = i.isEven ? 0.315 : 0.14;
          final a = -math.pi / 2 + i * math.pi / 5;
          final o = Offset(0.5 + r * math.cos(a), 0.53 + r * math.sin(a));
          i == 0 ? star.moveTo(o.dx, o.dy) : star.lineTo(o.dx, o.dy);
        }
        star.close();
        canvas.drawPath(
          star,
          fill
            ..style = PaintingStyle.fill
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(star, stroke(0.03)..strokeJoin = StrokeJoin.round);
      case MoveClass.excellent:
        _thumb(canvas, fill);
      case MoveClass.book:
        _book(canvas, fill);
      case MoveClass.forced:
        canvas.drawRect(const Rect.fromLTRB(0.19, 0.42, 0.54, 0.6), fill);
        final head = Path()
          ..moveTo(0.52, 0.26)
          ..lineTo(0.82, 0.51)
          ..lineTo(0.52, 0.76)
          ..close();
        canvas.drawPath(head, fill);
        canvas.drawPath(head, stroke(0.03)..strokeJoin = StrokeJoin.round);
    }
  }

  /// "!" centred on x: a slightly tapered bar and a square dot.
  void _bang(Canvas canvas, Paint fill, double x) {
    final bar = Path()
      ..moveTo(x - 0.062, 0.175)
      ..lineTo(x + 0.062, 0.175)
      ..lineTo(x + 0.052, 0.62)
      ..lineTo(x - 0.052, 0.62)
      ..close();
    canvas.drawPath(bar, fill);
    canvas.drawPath(
      bar,
      Paint()
        ..color = fill.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.022
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(x - 0.068, 0.7, x + 0.068, 0.835),
        const Radius.circular(0.012),
      ),
      fill,
    );
  }

  /// "?" centred on x, scaled by s around the glyph's middle.
  void _question(Canvas canvas, Color col, double x, double s) {
    canvas.save();
    canvas.translate(x, 0.5);
    canvas.scale(s);
    final w = 0.13;
    final hook = Path()
      ..moveTo(-0.145, -0.14)
      ..arcTo(
        Rect.fromCircle(center: const Offset(0, -0.15), radius: 0.145),
        math.pi * 0.98,
        math.pi * 1.45,
        false,
      )
      ..quadraticBezierTo(0.0, -0.02, 0.0, 0.07)
      ..lineTo(0.0, 0.13);
    canvas.drawPath(
      hook,
      Paint()
        ..color = col
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.butt
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(-w / 2, 0.2, w / 2, 0.335),
        const Radius.circular(0.012),
      ),
      Paint()..color = col,
    );
    canvas.restore();
  }

  void _thumb(Canvas canvas, Paint fill) {
    // Cuff.
    canvas.drawRRect(
      RRect.fromLTRBR(0.22, 0.46, 0.34, 0.78, const Radius.circular(0.015)),
      fill,
    );
    // Palm.
    canvas.drawRRect(
      RRect.fromLTRBR(0.38, 0.44, 0.66, 0.79, const Radius.circular(0.03)),
      fill,
    );
    // Fingers stacked on the right.
    for (final y in [0.5, 0.575, 0.65, 0.725]) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          0.56,
          y - 0.04,
          0.745,
          y + 0.04,
          const Radius.circular(0.04),
        ),
        fill,
      );
    }
    // Thumb pointing up.
    canvas.save();
    canvas.translate(0.47, 0.46);
    canvas.rotate(0.22);
    canvas.drawRRect(
      RRect.fromLTRBR(-0.065, -0.25, 0.075, 0.02, const Radius.circular(0.065)),
      fill,
    );
    canvas.restore();
  }

  void _book(Canvas canvas, Paint fill) {
    final left = Path()
      ..moveTo(0.19, 0.27)
      ..quadraticBezierTo(0.36, 0.23, 0.485, 0.31)
      ..lineTo(0.485, 0.77)
      ..quadraticBezierTo(0.36, 0.68, 0.19, 0.71)
      ..close();
    canvas.drawPath(left, fill);
    final right = Path()
      ..moveTo(0.81, 0.27)
      ..quadraticBezierTo(0.64, 0.23, 0.515, 0.31)
      ..lineTo(0.515, 0.77)
      ..quadraticBezierTo(0.64, 0.68, 0.81, 0.71)
      ..close();
    canvas.drawPath(right, fill);
  }

  @override
  bool shouldRepaint(MoveBadgePainter old) => old.c != c;
}

class MiniBoard extends StatelessWidget {
  const MiniBoard({
    super.key,
    required this.fen,
    this.size = 160,
    this.orientation = Side.white,
    this.lastMove,
  });
  final String fen;
  final double size;
  final Side orientation;
  final Move? lastMove;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: StaticChessboard(
        size: size,
        orientation: orientation,
        fen: fen,
        lastMove: lastMove,
        settings: StaticChessboardSettings(colorScheme: boardColors),
      ),
    );
  }
}

/// Small rounded tag.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = Palette.muted});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Empty state that tells the user what to do next.
class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.text,
    this.action,
    this.onAction,
    this.icon = Icons.info_outline,
  });
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: Palette.muted),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Palette.muted, height: 1.5),
          ),
          if (action != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    ),
  );
}
