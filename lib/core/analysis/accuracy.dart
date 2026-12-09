import 'dart:math' as math;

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

enum MoveClass { best, good, inaccuracy, mistake, blunder }

extension MoveClassLabel on MoveClass {
  String get label => switch (this) {
    MoveClass.best => '最佳',
    MoveClass.good => '良好',
    MoveClass.inaccuracy => '不精確',
    MoveClass.mistake => '錯誤',
    MoveClass.blunder => '漏著',
  };

  String get glyph => switch (this) {
    MoveClass.best || MoveClass.good => '',
    MoveClass.inaccuracy => '?!',
    MoveClass.mistake => '?',
    MoveClass.blunder => '??',
  };
}

/// Classifies a move by how much winning chance (percentage points) the mover
/// lost. Thresholds match Lichess (0.1 / 0.2 / 0.3 on its -1..1 scale).
MoveClass classify(double winBefore, double winAfter, {required bool wasBest}) {
  if (wasBest) return MoveClass.best;
  final drop = winBefore - winAfter;
  if (drop >= 15) return MoveClass.blunder;
  if (drop >= 10) return MoveClass.mistake;
  if (drop >= 5) return MoveClass.inaccuracy;
  return MoveClass.good;
}
