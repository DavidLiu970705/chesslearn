import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:material_ui/material_ui.dart';

import '../core/analysis/accuracy.dart';

/// Design tokens.
///
/// The look is a night-time study table: slate-ink surfaces, ivory text, one
/// brass accent (the colour of a tournament clock's bell), and a board in
/// ivory and sage that stays the brightest thing on screen. Move-quality colours
/// are the only other saturated colours and always mean the same thing.
abstract final class Palette {
  static const ink = Color(0xFF131A21); // app background
  static const slate = Color(0xFF1B242E); // cards, panels
  static const raised = Color(0xFF243140); // hovered / selected surfaces
  static const line = Color(0xFF314150); // hairlines, chart grids
  static const ivory = Color(0xFFEDE6D6); // primary text
  static const muted = Color(0xFF9DA3A0); // secondary text
  static const brass = Color(0xFFD2A84E); // the one accent

  static const boardLight = Color(0xFFE6DECB);
  static const boardDark = Color(0xFF7D958F);

  static const win = Color(0xFF7FB26A);
  static const draw = Color(0xFF8C95A0);
  static const loss = Color(0xFFD9605A);

  /// Opening / middlegame / endgame / tactics — used for section identity.
  static const opening = Color(0xFFD2A84E);
  static const middlegame = Color(0xFF5FA3C9);
  static const endgame = Color(0xFFB48AD8);
  static const tactics = Color(0xFFE07B55);
}

// Sampled from the reference sheet the user supplied.
Color _rawClassColor(MoveClass c) => switch (c) {
  MoveClass.brilliant => const Color(0xFF24C3A3),
  MoveClass.great => const Color(0xFF749ABF),
  MoveClass.best => const Color(0xFF81B64C),
  MoveClass.excellent => const Color(0xFF81B64C),
  MoveClass.good => const Color(0xFF77925B),
  MoveClass.book => const Color(0xFFD5A47C),
  MoveClass.forced => const Color(0xFF95AF8A),
  MoveClass.inaccuracy => const Color(0xFFF8C631),
  MoveClass.mistake => const Color(0xFFFFA459),
  MoveClass.miss => const Color(0xFFFD776B),
  MoveClass.blunder => const Color(0xFFFA412D),
};

abstract final class AppFonts {
  static const family = 'Archivo';

  /// Condensed extra-bold, for big numbers (ratings, scores, timers).
  static const numerals = 'ArchivoCondensed';
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    surface: Palette.ink,
    surfaceContainerLowest: Palette.ink,
    surfaceContainerLow: Palette.slate,
    surfaceContainer: Palette.slate,
    surfaceContainerHigh: Palette.raised,
    surfaceContainerHighest: Palette.raised,
    onSurface: Palette.ivory,
    onSurfaceVariant: Palette.muted,
    primary: Palette.brass,
    onPrimary: Palette.ink,
    primaryContainer: Color(0xFF3A3222),
    onPrimaryContainer: Palette.ivory,
    secondary: Palette.boardDark,
    onSecondary: Palette.ink,
    secondaryContainer: Palette.raised,
    onSecondaryContainer: Palette.ivory,
    outline: Palette.line,
    outlineVariant: Palette.line,
    error: Palette.loss,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: AppFonts.family,
    scaffoldBackgroundColor: Palette.ink,
  );
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displaySmall: t.displaySmall?.copyWith(
        fontFamily: AppFonts.numerals,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: AppFonts.family,
        fontWeight: FontWeight.w800,
        fontSize: 22,
        color: Palette.ivory,
      ),
    ),
    cardTheme: const CardThemeData(
      color: Palette.slate,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Palette.line, space: 1),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Palette.slate,
      selectedColor: const Color(0xFF3A3222),
      side: const BorderSide(color: Palette.line),
      labelStyle: const TextStyle(color: Palette.ivory),
      shape: const StadiumBorder(),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Palette.ink,
      indicatorColor: Color(0xFF3A3222),
      selectedIconTheme: IconThemeData(color: Palette.brass),
      unselectedIconTheme: IconThemeData(color: Palette.muted),
      selectedLabelTextStyle: TextStyle(
        color: Palette.ivory,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
      unselectedLabelTextStyle: TextStyle(color: Palette.muted, fontSize: 12),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Palette.slate,
      indicatorColor: Color(0xFF3A3222),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Palette.slate,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        borderSide: BorderSide.none,
      ),
      isDense: true,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Palette.raised,
      contentTextStyle: TextStyle(color: Palette.ivory),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

ChessboardBackground _bg({bool coords = false, Side side = Side.white}) =>
    SolidColorChessboardBackground(
      lightSquare: Palette.boardLight,
      darkSquare: Palette.boardDark,
      coordinates: coords,
      orientation: side,
    );

final boardColors = ChessboardColorScheme(
  lightSquare: Palette.boardLight,
  darkSquare: Palette.boardDark,
  background: _bg(),
  whiteCoordBackground: _bg(coords: true),
  blackCoordBackground: _bg(coords: true, side: Side.black),
  lastMove: const HighlightDetails(solidColor: Color(0x80D2A84E)),
  selected: const HighlightDetails(solidColor: Color(0x70D2A84E)),
  validMoves: const Color(0x55243140),
  validPremoves: const Color(0x40203085),
);

Color _hsl(Color c, {double sat = 1, double? light, double lift = 0}) {
  final h = HSLColor.fromColor(c);
  final l = light ?? h.lightness + (0.58 - h.lightness) * lift;
  return h
      .withSaturation((h.saturation * sat).clamp(0.0, 1.0))
      .withLightness(l.clamp(0.0, 1.0))
      .toColor();
}

/// Colour of a move class (badges, charts), toned down to chess.com's
/// softer look.
Color moveClassColor(MoveClass c) =>
    _hsl(_rawClassColor(c), sat: 0.75, lift: 0.3);

/// Soft colour for a class name written on white (the highlight tag).
Color moveClassLabelColor(MoveClass c) =>
    _hsl(_rawClassColor(c), sat: 0.57, light: 0.58);

/// Tint laid over the square of a highlighted move.
Color moveClassTint(MoveClass c) =>
    _hsl(_rawClassColor(c), sat: 0.85, light: 0.36).withValues(alpha: 0.72);
