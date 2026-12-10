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
class MoveClassDot extends StatelessWidget {
  const MoveClassDot(this.c, {super.key, this.size = 20});
  final MoveClass c;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = moveClassColor(c);
    final icon = switch (c) {
      MoveClass.best => Icons.star,
      MoveClass.excellent => Icons.thumb_up_rounded,
      MoveClass.good => Icons.check_rounded,
      MoveClass.book => Icons.menu_book_rounded,
      MoveClass.forced => Icons.arrow_forward_rounded,
      MoveClass.miss => Icons.close_rounded,
      _ => null,
    };
    final glyph = switch (c) {
      MoveClass.brilliant => '!!',
      MoveClass.great => '!',
      MoveClass.inaccuracy => '?!',
      MoveClass.mistake => '?',
      MoveClass.blunder => '??',
      _ => '',
    };
    // Flat disc with a soft grey drop shadow under it; bold white glyph with
    // a hard shadow in a darker shade of the disc colour.
    final glyphShadow = [
      Shadow(
        color: Color.lerp(color, Colors.black, 0.22)!,
        offset: Offset(size * 0.02, size * 0.045),
      ),
    ];
    final iconScale = switch (c) {
      MoveClass.best => 0.72,
      MoveClass.excellent => 0.6,
      MoveClass.book => 0.64,
      MoveClass.miss => 0.7,
      _ => 0.68,
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(
            color: const Color(0x4D000000),
            blurRadius: size * 0.04,
            offset: Offset(0, size * 0.04),
          ),
        ],
      ),
      child: icon != null
          ? Icon(
              icon,
              size: size * iconScale,
              color: Colors.white,
              shadows: glyphShadow,
            )
          : glyph.isEmpty
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: size * 0.02),
              child: Text(
                glyph,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontFamily: AppFonts.numerals,
                  fontSize: size * (glyph.length > 1 ? 0.66 : 0.72),
                  fontWeight: FontWeight.w900,
                  letterSpacing: -size * 0.02,
                  height: 1,
                  shadows: glyphShadow,
                ),
              ),
            ),
    );
  }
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
