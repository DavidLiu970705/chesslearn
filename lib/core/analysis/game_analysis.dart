import 'package:dartchess/dartchess.dart';

import '../chess_utils.dart';
import '../engine/engine.dart';
import '../engine/uci.dart';
import 'accuracy.dart';

/// Engine verdict on one half-move.
class AnalyzedMove {
  AnalyzedMove({
    required this.ply,
    required this.san,
    required this.uci,
    required this.fenBefore,
    required this.evalBefore,
    required this.evalAfter,
    required this.bestUci,
    required this.bestSan,
    required this.classification,
    required this.accuracy,
    required this.phase,
  });

  final int ply;
  final String san;
  final String uci;
  final String fenBefore;

  /// White-relative evals.
  final EngineScore evalBefore;
  final EngineScore evalAfter;
  final String? bestUci;
  final String? bestSan;
  final MoveClass classification;
  final double accuracy;
  final GamePhase phase;

  Side get mover => ply.isOdd ? Side.white : Side.black;

  /// Mover-relative eval before the move, in centipawns.
  int get moverCpBefore =>
      mover == Side.white ? evalBefore.centipawns : -evalBefore.centipawns;

  Map<String, dynamic> toJson() => {
    'ply': ply,
    'san': san,
    'uci': uci,
    'fen': fenBefore,
    'eb': evalBefore.toJson(),
    'ea': evalAfter.toJson(),
    'bu': bestUci,
    'bs': bestSan,
    'c': classification.name,
    'a': accuracy,
    'p': phase.name,
  };

  factory AnalyzedMove.fromJson(Map<String, dynamic> j) => AnalyzedMove(
    ply: j['ply'] as int,
    san: j['san'] as String,
    uci: j['uci'] as String,
    fenBefore: j['fen'] as String,
    evalBefore: EngineScore.fromJson(j['eb'] as Map<String, dynamic>),
    evalAfter: EngineScore.fromJson(j['ea'] as Map<String, dynamic>),
    bestUci: j['bu'] as String?,
    bestSan: j['bs'] as String?,
    classification: MoveClass.values.byName(j['c'] as String),
    accuracy: (j['a'] as num).toDouble(),
    phase: GamePhase.values.byName(j['p'] as String),
  );
}

/// Per-side summary used by the stats page.
class SideSummary {
  SideSummary(this.moves);

  final List<AnalyzedMove> moves;

  double get accuracy => gameAccuracy([for (final m in moves) m.accuracy]);

  double? phaseAccuracy(GamePhase p) {
    final a = [
      for (final m in moves)
        if (m.phase == p) m.accuracy,
    ];
    return a.isEmpty ? null : gameAccuracy(a);
  }

  /// Average centipawn loss (capped at 1000 per move, like Lichess).
  double get acpl {
    if (moves.isEmpty) return 0;
    var total = 0;
    for (final m in moves) {
      final before = m.mover == Side.white
          ? m.evalBefore.centipawns
          : -m.evalBefore.centipawns;
      final after = m.mover == Side.white
          ? m.evalAfter.centipawns
          : -m.evalAfter.centipawns;
      total += (before - after).clamp(0, 1000);
    }
    return total / moves.length;
  }

  int count(MoveClass c) => moves.where((m) => m.classification == c).length;

  /// Ballpark strength shown in this game (see [estimateGameRating]).
  int get estimatedRating => estimateGameRating(acpl);
}

class GameAnalysis {
  GameAnalysis({
    required this.moves,
    required this.depth,
    this.engine,
    this.rules = classifierVersion,
  });

  /// Bump when the move classification rules change, so older reviews are
  /// known to be stale and get analysed again.
  static const classifierVersion = 2;

  /// Classifier version this review was made with (1 for old reviews).
  final int rules;
  bool get isStale => rules < classifierVersion;

  final List<AnalyzedMove> moves;
  final int depth;

  /// Name of the engine that produced this review (null for old reviews).
  String? engine;

  SideSummary side(Side s) => SideSummary([
    for (final m in moves)
      if (m.mover == s) m,
  ]);

  Map<String, dynamic> toJson() => {
    'depth': depth,
    'engine': engine,
    'rules': rules,
    'moves': [for (final m in moves) m.toJson()],
  };

  factory GameAnalysis.fromJson(Map<String, dynamic> j) => GameAnalysis(
    depth: j['depth'] as int,
    engine: j['engine'] as String?,
    rules: j['rules'] as int? ?? 1,
    moves: [
      for (final m in j['moves'] as List)
        AnalyzedMove.fromJson(m as Map<String, dynamic>),
    ],
  );
}

/// Score of a finished position that the engine cannot search
/// (checkmate / stalemate).
EngineScore? terminalScore(Position pos) {
  if (pos.isCheckmate) {
    // The side to move has been mated.
    return EngineScore.cp(pos.turn == Side.white ? -10000 : 10000);
  }
  if (pos.isStalemate || pos.isInsufficientMaterial) {
    return const EngineScore.cp(0);
  }
  return null;
}

class AnalysisCancelled implements Exception {
  const AnalysisCancelled();
}

/// Runs the engine over every position of a game.
class GameAnalyzer {
  GameAnalyzer(
    this.engine, {
    this.depth = 12,
    this.movetimeMs,
    this.isBook,
    this.isCancelled,
  });

  final ChessEngine engine;
  final int depth;

  /// Time per position; when set it replaces [depth] as the limit, which
  /// keeps the speed predictable whichever engine is used.
  final int? movetimeMs;

  /// Whether a position is a known opening position (for "Book" moves).
  final bool Function(Position)? isBook;

  /// Checked before each position; when it returns true the analysis stops
  /// with [AnalysisCancelled].
  final bool Function()? isCancelled;

  Future<GameAnalysis> analyse(
    List<ReplayedMove> moves, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (moves.isEmpty) return GameAnalysis(moves: const [], depth: depth);

    // Evaluate positions 0..n (n+1 positions), two best lines each.
    final positions = [moves.first.before, for (final m in moves) m.after];
    final evals = <EngineEval?>[];
    final scores = <EngineScore>[];
    final reached = <int>[];
    for (var i = 0; i < positions.length; i++) {
      if (isCancelled?.call() ?? false) throw const AnalysisCancelled();
      final pos = positions[i];
      final terminal = terminalScore(pos);
      if (terminal != null) {
        evals.add(null);
        scores.add(terminal);
      } else {
        final e = await engine.analyse(
          pos.fen,
          depth: depth,
          movetimeMs: movetimeMs,
          multiPv: 2,
        );
        reached.add(e.depth);
        evals.add(e);
        scores.add(e.score ?? const EngineScore.cp(0));
      }
      onProgress?.call(i + 1, positions.length);
    }

    final phases = phasesForGame(moves);
    final out = <AnalyzedMove>[];
    var inBook = isBook != null;
    for (var i = 0; i < moves.length; i++) {
      final m = moves[i];
      final white = m.mover == Side.white;
      double moverWin(EngineScore s) =>
          white ? winPercent(s.centipawns) : 100 - winPercent(s.centipawns);
      final wb = moverWin(scores[i]);
      final wa = moverWin(scores[i + 1]);
      final ev = evals[i];
      final bestUci = ev?.bestMove;
      final second = (ev != null && ev.lines.length > 1) ? ev.lines[1] : null;
      inBook = inBook && isBook!(m.after);
      final cls = classifyMove(
        MoveContext(
          winBefore: wb,
          winAfter: wa,
          wasBest: bestUci == m.uci,
          secondBestWin: second == null ? null : moverWin(second.score),
          isBook: inBook,
          isForced:
              m.before.legalMoves.values.fold<int>(0, (a, s) => a + s.size) ==
              1,
          isRecapture:
              i > 0 &&
              isRecapture(
                previous: Move.parse(moves[i - 1].uci),
                beforePrevious: moves[i - 1].before,
                move: Move.parse(m.uci)!,
              ),
          isSacrifice: isSacrifice(
            before: m.before,
            after: m.after,
            move: Move.parse(m.uci),
            previous: i > 0 ? moves[i - 1].before : null,
            pvAfter: evals[i + 1]?.lines.firstOrNull?.pv ?? const [],
          ),
          opponentJustErred:
              out.isNotEmpty && out.last.classification.isSerious,
        ),
      );
      out.add(
        AnalyzedMove(
          ply: m.ply,
          san: m.san,
          uci: m.uci,
          fenBefore: m.before.fen,
          evalBefore: scores[i],
          evalAfter: scores[i + 1],
          bestUci: bestUci,
          bestSan: bestUci == null ? null : uciToSan(m.before, bestUci),
          classification: cls,
          accuracy: cls == MoveClass.book || cls == MoveClass.forced
              ? 100
              : moveAccuracy(wb, wa),
          phase: phases[i],
        ),
      );
    }
    // With a time limit, record the average depth the engine reached.
    final shownDepth = movetimeMs == null || reached.isEmpty
        ? depth
        : (reached.reduce((a, b) => a + b) / reached.length).round();
    return GameAnalysis(moves: out, depth: shownDepth);
  }
}
