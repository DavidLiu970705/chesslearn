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
  PhasePoint(this.time, this.byPhase, {this.accuracy, this.estimatedRating});
  final DateTime time;
  final Map<GamePhase, double> byPhase;
  final double? accuracy;
  final int? estimatedRating;
}

/// A notable move from the user's games (brilliant / great), for highlights.
class Highlight {
  Highlight(this.game, this.ply, this.san, this.kind);
  final ImportedGame game;
  final int ply;
  final String san;
  final MoveClass kind;
}

/// Time-usage figures, from chess.com clock comments.
class TimeStats {
  int movesWithClock = 0;
  final secondsByPhase = {for (final p in GamePhase.values) p: <double>[]};
  int troubleMoves = 0;
  int troubleErrors = 0;
  int normalMoves = 0;
  int normalErrors = 0;
  int lostOnTime = 0;
  int gamesWithClock = 0;

  double? avgSeconds(GamePhase p) {
    final l = secondsByPhase[p]!;
    return l.isEmpty ? null : l.reduce((a, b) => a + b) / l.length;
  }

  double? get troubleErrorRate =>
      troubleMoves == 0 ? null : troubleErrors / troubleMoves;
  double? get normalErrorRate =>
      normalMoves == 0 ? null : normalErrors / normalMoves;
}

/// Everything the stats page shows, computed from imported games.
class PlayerStats {
  PlayerStats._();

  final byColor = {Side.white: Wdl(), Side.black: Wdl()};
  final byTimeClass = <String, Wdl>{};
  final byOpening = <String, Wdl>{};
  final ratings = <String, List<RatingPoint>>{};
  final phaseTrend = <PhasePoint>[];
  final phaseAvg = <GamePhase, double>{};
  final classCounts = {for (final c in MoveClass.values) c: 0};
  final errorsByPhase = {
    for (final p in GamePhase.values) p: <MoveClass, int>{},
  };
  final highlights = <Highlight>[];
  final time = TimeStats();
  final all = Wdl();
  int userMoves = 0;

  int analysedGames = 0;
  double? avgAccuracy;
  int? avgEstimatedRating;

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

  int errorsIn(GamePhase p, MoveClass c) => errorsByPhase[p]![c] ?? 0;

  /// Per analysed game.
  double perGame(MoveClass c) =>
      analysedGames == 0 ? 0 : classCounts[c]! / analysedGames;

  /// [openingOf] returns an opening family name for a game (from the ECO db).
  /// [timeClass] and [since] filter the games first.
  factory PlayerStats.compute(
    List<ImportedGame> games, {
    String Function(ImportedGame g)? openingOf,
    String? timeClass,
    DateTime? since,
  }) {
    final s = PlayerStats._();
    final sorted = [
      for (final g in games)
        if ((timeClass == null || g.timeClass == timeClass) &&
            (since == null || g.endTime.isAfter(since)))
          g,
    ]..sort((a, b) => a.endTime.compareTo(b.endTime));
    final phaseSums = <GamePhase, List<double>>{};
    final accs = <double>[];
    final ests = <int>[];

    for (final g in sorted) {
      s.all.add(g.result);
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
      if (g.result == GameResult.loss && g.endReason == 'timeout') {
        s.time.lostOnTime++;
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
      accs.add(mine.accuracy);
      ests.add(mine.estimatedRating);
      s.phaseTrend.add(
        PhasePoint(
          g.endTime,
          point,
          accuracy: mine.accuracy,
          estimatedRating: mine.estimatedRating,
        ),
      );
      for (final m in mine.moves) {
        s.userMoves++;
        s.classCounts[m.classification] = s.classCounts[m.classification]! + 1;
        if (m.classification.isError) {
          final e = s.errorsByPhase[m.phase]!;
          e[m.classification] = (e[m.classification] ?? 0) + 1;
        }
        if (m.classification.isHighlight) {
          s.highlights.add(Highlight(g, m.ply, m.san, m.classification));
        }
      }

      // Time management (needs clocks).
      final spent = g.timeSpent;
      final tc = parseTimeControl(g.timeControl);
      if (spent.isNotEmpty && tc != null) {
        s.time.gamesWithClock++;
        final trouble = tc.base * 0.1 < 30 ? 30.0 : tc.base * 0.1;
        for (final m in mine.moves) {
          final i = m.ply - 1;
          if (i >= spent.length || spent[i] == null) continue;
          s.time.movesWithClock++;
          s.time.secondsByPhase[m.phase]!.add(spent[i]!);
          final before = i >= 2 ? g.clocks[i - 2] : tc.base.toDouble();
          final inTrouble = before != null && before < trouble;
          final err = m.classification.isSerious;
          if (inTrouble) {
            s.time.troubleMoves++;
            if (err) s.time.troubleErrors++;
          } else {
            s.time.normalMoves++;
            if (err) s.time.normalErrors++;
          }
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
    if (accs.isNotEmpty) {
      s.avgAccuracy = accs.reduce((a, b) => a + b) / accs.length;
    }
    if (ests.isNotEmpty) {
      s.avgEstimatedRating = (ests.reduce((a, b) => a + b) / ests.length)
          .round();
    }
    s.highlights.sort((a, b) => b.game.endTime.compareTo(a.game.endTime));
    return s;
  }

  /// The weakest phase (lowest average accuracy), used to recommend practice.
  GamePhase? get weakestPhase {
    if (phaseAvg.isEmpty) return null;
    return phaseAvg.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
  }
}
