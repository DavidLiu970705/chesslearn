import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';

/// A chess.com player's avatar, looked up once and cached. Players without
/// one (or while it loads) get a neutral grey pawn.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar(this.username, {super.key, this.size = 28});
  final String username;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = context.watch<AppState>().avatarOf(username);
    final fallback = CustomPaint(painter: const _PawnAvatarPainter());
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.14),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
      ),
    );
  }
}

/// Default avatar: a pawn shaded from warm yellow at the head through pink
/// to deep plum at the base, lit from the left, on a light grey tile.
class _PawnAvatarPainter extends CustomPainter {
  const _PawnAvatarPainter();

  static const _bg = Color(0xFFE6E5E3);

  Path _body() => Path()
    // Collar.
    ..moveTo(0.33, 0.39)
    ..lineTo(0.42, 0.355)
    ..lineTo(0.58, 0.355)
    ..lineTo(0.67, 0.39)
    ..lineTo(0.655, 0.455)
    ..lineTo(0.345, 0.455)
    ..close()
    // Stem flaring into the base.
    ..moveTo(0.415, 0.455)
    ..lineTo(0.585, 0.455)
    ..cubicTo(0.6, 0.6, 0.66, 0.66, 0.72, 0.71)
    ..cubicTo(0.77, 0.75, 0.78, 0.8, 0.78, 0.86)
    ..cubicTo(0.66, 0.91, 0.34, 0.91, 0.22, 0.86)
    ..cubicTo(0.22, 0.8, 0.23, 0.75, 0.28, 0.71)
    ..cubicTo(0.34, 0.66, 0.4, 0.6, 0.415, 0.455)
    ..close();

  /// The lit left side of the stem and base.
  Path _litSide() => Path()
    ..moveTo(0, 0.3)
    ..lineTo(0.5, 0.3)
    ..lineTo(0.505, 0.455)
    ..cubicTo(0.53, 0.5, 0.52, 0.6, 0.5, 0.73)
    ..cubicTo(0.49, 0.78, 0.45, 0.8, 0.38, 0.8)
    ..lineTo(0.2, 0.79)
    ..lineTo(0, 0.79)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _bg);
    canvas.save();
    canvas.scale(size.width, size.height);
    final gradient = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFF6DE92),
          Color(0xFFF4D580),
          Color(0xFFEBAE79),
          Color(0xFFD97774),
          Color(0xFFCB6471),
          Color(0xFFB1566D),
          Color(0xFF8F4B67),
          Color(0xFF5D3453),
          Color(0xFF543251),
        ],
        stops: [0.15, 0.29, 0.4, 0.55, 0.62, 0.69, 0.76, 0.83, 0.87],
      ).createShader(const Rect.fromLTWH(0, 0, 1, 1));
    final shade = Paint()..color = const Color(0x3A1A0A20);
    final lift = Paint()..color = const Color(0x18FFFFFF);

    // Head with a shaded crescent on the right and a shine.
    final head = Path()
      ..addOval(
        Rect.fromCircle(center: const Offset(0.5, 0.235), radius: 0.135),
      );
    final lit = Path()
      ..addOval(
        Rect.fromCircle(center: const Offset(0.485, 0.235), radius: 0.122),
      );
    canvas.drawPath(head, gradient);
    canvas.drawPath(Path.combine(PathOperation.difference, head, lit), shade);
    canvas.save();
    canvas.translate(0.45, 0.17);
    canvas.rotate(-0.5);
    canvas.drawOval(
      const Rect.fromLTRB(-0.045, -0.024, 0.045, 0.024),
      Paint()..color = const Color(0x66FFFFFF),
    );
    canvas.restore();

    // Collar and body: lit on the left, shaded on the right.
    final body = _body();
    canvas.drawPath(body, gradient);
    final litSide = _litSide();
    canvas.drawPath(Path.combine(PathOperation.intersect, body, litSide), lift);
    canvas.drawPath(
      Path.combine(PathOperation.difference, body, litSide),
      shade,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PawnAvatarPainter old) => false;
}

/// The flag of a chess.com player's country (nothing if unknown). Flag
/// images come from flagcdn.com, which serves them by ISO country code.
class CountryFlag extends StatelessWidget {
  const CountryFlag({super.key, required this.username, this.height = 14});
  final String username;
  final double height;

  @override
  Widget build(BuildContext context) {
    final code = context.watch<AppState>().countryOf(username);
    // chess.com uses X* codes for regions without a real flag.
    if (code == null || code.length != 2 || code.startsWith('X')) {
      return const SizedBox.shrink();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: Image.network(
        'https://flagcdn.com/h40/${code.toLowerCase()}.png',
        height: height,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}
