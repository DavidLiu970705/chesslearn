import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

/// Formulas published by Lichess (https://lichess.org/page/accuracy).

/// Winning chance in percent (0..100) for White, given a centipawn eval.
double winPercent(int cp) {
  final c = cp.clamp(-1000, 1000);
  return 50 + 50 * (2 / (1 + math.exp(-0.00368208 * c)) - 1);
}

/// Accuracy of a single move (0..100) from the mover's win% before/after.
double moveAccuracy(double winBefore, double winAfter) {
  final drop = math.max(0.0, winBefore - winAfter);
  final a = 103.1668 * math.exp(-0.04354 * drop) - 3.1669;
  return a.clamp(0, 100).toDouble();
}

/// Game accuracy: average of the arithmetic and harmonic mean of the move
/// accuracies. (Lichess additionally weights by position volatility; this
/// simpler version is close enough for trend charts.)
double gameAccuracy(List<double> moveAccuracies) {
  if (moveAccuracies.isEmpty) return 0;
  final arith = moveAccuracies.reduce((a, b) => a + b) / moveAccuracies.length;
  final harm =
      moveAccuracies.length /
      moveAccuracies.map((a) => 1 / math.max(a, 1)).reduce((a, b) => a + b);
  return (arith + harm) / 2;
}

/// Rough playing-strength estimate for one side of one game, from its average
/// centipawn loss. It is a ballpark figure for trends, not a rating.
int estimateGameRating(double acpl) =>
    (3100 * math.exp(-0.01 * acpl)).clamp(200, 3200).round();

/// Move quality labels, from best to worst. Names stay in English, matching
/// the vocabulary players already know.
enum MoveClass {
  brilliant('Brilliant', '!!'),
  great('Great', '!'),
  best('Best', '★'),
  excellent('Excellent', ''),
  good('Good', ''),
  book('Book', ''),
  forced('Forced', ''),
  inaccuracy('Inaccuracy', '?!'),
  mistake('Mistake', '?'),
  miss('Miss', '×'),
  blunder('Blunder', '??');

  const MoveClass(this.label, this.glyph);
  final String label;
  final String glyph;

  bool get isError =>
      this == inaccuracy || this == mistake || this == miss || this == blunder;
  bool get isSerious => this == mistake || this == miss || this == blunder;
  bool get isHighlight => this == brilliant || this == great;
}

/// Everything [classifyMove] needs to know about one move.
class MoveContext {
  const MoveContext({
    required this.winBefore,
    required this.winAfter,
    required this.wasBest,
    this.secondBestWin,
    this.isBook = false,
    this.isForced = false,
    this.isSacrifice = false,
    this.opponentJustErred = false,
  });

  /// Mover's winning chances (0..100) before and after the move.
  final double winBefore;
  final double winAfter;

  /// The engine's first choice was played.
  final bool wasBest;

  /// Mover's winning chances after the engine's second-best move, if known.
  final double? secondBestWin;
  final bool isBook;
  final bool isForced;

  /// The move gives up material that the engine's main line does not win back.
  final bool isSacrifice;

  /// The opponent's previous move was a mistake or blunder.
  final bool opponentJustErred;
}

/// Thresholds follow the expected-points bands chess.com documents
/// (0.02 / 0.05 / 0.10 / 0.20), expressed in win-percentage points. Brilliant,
/// Great and Miss use the same published descriptions, implemented as
/// heuristics.
MoveClass classifyMove(MoveContext m) {
  if (m.isForced) return MoveClass.forced;
  if (m.isBook) return MoveClass.book;
  final loss = math.max(0.0, m.winBefore - m.winAfter);
  final nearBest = m.wasBest || loss < 2;

  if (nearBest && m.isSacrifice && m.winAfter >= 50 && m.winBefore < 90) {
    return MoveClass.brilliant;
  }
  if (m.wasBest &&
      m.secondBestWin != null &&
      m.winBefore - m.secondBestWin! >= 20 &&
      m.winBefore < 90 &&
      m.winAfter >= 40) {
    return MoveClass.great;
  }
  if (m.wasBest) return MoveClass.best;
  if (loss < 2) return MoveClass.excellent;
  if (loss < 5) return MoveClass.good;
  if (m.opponentJustErred && loss >= 10 && m.winAfter < 65) {
    return MoveClass.miss;
  }
  if (loss < 10) return MoveClass.inaccuracy;
  if (loss < 20) return MoveClass.mistake;
  return MoveClass.blunder;
}

/// Back-compatible wrapper used by older code and tests.
MoveClass classify(double winBefore, double winAfter, {required bool wasBest}) {
  return classifyMove(
    MoveContext(winBefore: winBefore, winAfter: winAfter, wasBest: wasBest),
  );
}

const _values = {
  Role.pawn: 1,
  Role.knight: 3,
  Role.bishop: 3,
  Role.rook: 5,
  Role.queen: 9,
  Role.king: 0,
};

/// Material balance (White minus Black) in pawns.
int materialBalance(Board b) {
  var total = 0;
  for (final (_, piece) in b.pieces) {
    final v = _values[piece.role]!;
    total += piece.color == Side.white ? v : -v;
  }
  return total;
}

/// True when, along the engine's main line after the move, the mover ends up
/// at least [threshold] points of material down compared to before the move.
bool isSacrifice({
  required Position before,
  required Position after,
  required List<String> pvAfter,
  int threshold = 2,
  int plies = 4,
}) {
  final mover = before.turn;
  int moverMaterial(Position p) => mover == Side.white
      ? materialBalance(p.board)
      : -materialBalance(p.board);
  final start = moverMaterial(before);
  var p = after;
  var worst = moverMaterial(p);
  for (final u in pvAfter.take(plies)) {
    if (u.length < 4) break;
    final m = Move.parse(u);
    if (m == null || !p.isLegal(m)) break;
    p = p.play(m);
    final v = moverMaterial(p);
    if (v < worst) worst = v;
  }
  // Must still be down at the end of the line, not just mid-exchange.
  return start - moverMaterial(p) >= threshold && start - worst >= threshold;
}
