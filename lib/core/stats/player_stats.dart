import 'package:dartchess/dartchess.dart';

import '../analysis/accuracy.dart';
import '../chess_utils.dart';
import '../chesscom/chesscom_client.dart';

class Wdl {
  int wins = 0, draws = 0, losses = 0;
  int get games => wins + draws + losses;
  double get score => games == 0 ? 0 : (wins + draws * 0.5) / games;

  void add(GameResult r) {
    switch (r) {
      case GameResult.win:
        wins++;
      case GameResult.draw:
        draws++;
      case GameResult.loss:
        losses++;
    }
  }
}

class RatingPoint {
  RatingPoint(this.time, this.rating);
  final DateTime time;
  final int rating;
}

class PhasePoint {
  PhasePoint(this.time, this.byPhase);
  final DateTime time;
  final Map<GamePhase, double> byPhase;
}

/// Everything the "我的數據" page shows, computed from imported games.
class PlayerStats {
  PlayerStats._();

  final byColor = {Side.white: Wdl(), Side.black: Wdl()};
  final byTimeClass = <String, Wdl>{};
  final byOpening = <String, Wdl>{};
  final ratings = <String, List<RatingPoint>>{};
  final phaseTrend = <PhasePoint>[];
  final phaseAvg = <GamePhase, double>{};
  final blundersByPhase = {for (final p in GamePhase.values) p: 0};
  final mistakesByPhase = {for (final p in GamePhase.values) p: 0};

  int analysedGames = 0;

  /// Games where the user was clearly winning (≥ +2) at some point.
  int advantageGames = 0;
  int advantageConverted = 0;

  /// Games where the user was clearly losing (≤ −2) at some point.
  int deficitGames = 0;
  int deficitSaved = 0;

  double? get conversionRate =>
      advantageGames == 0 ? null : advantageConverted / advantageGames;
  double? get resilienceRate =>
      deficitGames == 0 ? null : deficitSaved / deficitGames;

  /// [openingOf] returns an opening family name for a game (from the ECO db).
  factory PlayerStats.compute(
    List<ImportedGame> games, {
    String Function(ImportedGame g)? openingOf,
  }) {
    final s = PlayerStats._();
    final sorted = [...games]..sort((a, b) => a.endTime.compareTo(b.endTime));
    final phaseSums = <GamePhase, List<double>>{};

    for (final g in sorted) {
      s.byColor[g.userColor]!.add(g.result);
      s.byTimeClass.putIfAbsent(g.timeClass, Wdl.new).add(g.result);
      if (openingOf != null) {
        s.byOpening.putIfAbsent(openingOf(g), Wdl.new).add(g.result);
      }
      final elo = g.userElo;
      if (elo != null) {
        s.ratings
            .putIfAbsent(g.timeClass, () => [])
            .add(RatingPoint(g.endTime, elo));
      }

      final a = g.analysis;
      if (a == null) continue;
      s.analysedGames++;
      final mine = a.side(g.userColor);
      final point = <GamePhase, double>{};
      for (final p in GamePhase.values) {
        final acc = mine.phaseAccuracy(p);
        if (acc != null) {
          point[p] = acc;
          phaseSums.putIfAbsent(p, () => []).add(acc);
        }
      }
      s.phaseTrend.add(PhasePoint(g.endTime, point));
      for (final m in mine.moves) {
        if (m.classification == MoveClass.blunder) {
          s.blundersByPhase[m.phase] = s.blundersByPhase[m.phase]! + 1;
        }
        if (m.classification == MoveClass.mistake) {
          s.mistakesByPhase[m.phase] = s.mistakesByPhase[m.phase]! + 1;
        }
      }

      // Conversion / resilience, from the user's point of view.
      final userCp = [
        for (final m in a.moves)
          g.userColor == Side.white
              ? m.evalAfter.centipawns
              : -m.evalAfter.centipawns,
      ];
      if (userCp.any((c) => c >= 200)) {
        s.advantageGames++;
        if (g.result == GameResult.win) s.advantageConverted++;
      }
      if (userCp.any((c) => c <= -200)) {
        s.deficitGames++;
        if (g.result != GameResult.loss) s.deficitSaved++;
      }
    }
    for (final e in phaseSums.entries) {
      s.phaseAvg[e.key] = e.value.reduce((x, y) => x + y) / e.value.length;
    }
    return s;
  }

  /// The weakest phase (lowest average accuracy), used to recommend practice.
  GamePhase? get weakestPhase {
    if (phaseAvg.isEmpty) return null;
    return phaseAvg.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
  }
}
