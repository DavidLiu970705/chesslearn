import 'package:chesslearn/core/analysis/accuracy.dart';
import 'package:chesslearn/core/analysis/game_analysis.dart';
import 'package:chesslearn/core/chess_utils.dart';
import 'package:chesslearn/core/engine/engine.dart';
import 'package:chesslearn/core/engine/uci.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

/// Engine that returns scripted White-relative evals per FEN.
class ScriptedEngine implements ChessEngine {
  ScriptedEngine(this.evals, this.best);
  final Map<String, int> evals;
  final Map<String, String> best;
  @override
  String? get name => 'Scripted';
  @override
  Future<void> start() async {}
  @override
  Future<EngineEval> analyse(
    String fen, {
    int? depth = 14,
    int? movetimeMs,
    int multiPv = 1,
    void Function(EngineEval)? onProgress,
  }) async {
    final s = EngineScore.cp(evals[fen] ?? 0);
    return EngineEval(
      fen: fen,
      depth: depth ?? 0,
      lines: [
        UciInfo(depth: depth ?? 0, multiPv: 1, score: s, pv: [best[fen] ?? '']),
      ],
      bestMove: best[fen],
    );
  }

  @override
  void stop() {}
  @override
  void cancelPending() {}
  @override
  Future<void> dispose() async {}
}

void main() {
  test('win percent is symmetric and bounded', () {
    expect(winPercent(0), closeTo(50, 1e-9));
    expect(winPercent(300) + winPercent(-300), closeTo(100, 1e-9));
    expect(winPercent(100000), lessThanOrEqualTo(100));
  });

  test('move accuracy is ~100 with no loss and drops with loss', () {
    expect(moveAccuracy(60, 60), closeTo(100, 0.01));
    expect(moveAccuracy(60, 30), lessThan(30));
  });

  test('classification thresholds', () {
    expect(classify(60, 58, wasBest: false), MoveClass.good);
    expect(classify(60, 54, wasBest: false), MoveClass.inaccuracy);
    expect(classify(60, 49, wasBest: false), MoveClass.mistake);
    expect(classify(60, 30, wasBest: false), MoveClass.blunder);
    expect(classify(60, 30, wasBest: true), MoveClass.best);
  });

  test('analyser flags a blunder and computes per-side accuracy', () async {
    // 1.e4 e5 2.Qh5 Nc6 3.Bc4 Nf6?? 4.Qxf7#
    final moves = replaySan(['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#']);
    expect(moves.length, 7);
    final evals = <String, int>{for (final m in moves) m.before.fen: 30};
    // Position after 3.Bc4 (Black to move): still fine for Black.
    evals[moves[5].before.fen] = 50;
    // After 3...Nf6?? White mates in one.
    evals[moves[6].before.fen] = 900;
    final best = {moves[5].before.fen: 'g7g6'};
    final a = await GameAnalyzer(
      ScriptedEngine(evals, best),
      depth: 8,
    ).analyse(moves);
    expect(a.moves.length, 7);
    final nf6 = a.moves[5];
    expect(nf6.san, 'Nf6');
    expect(nf6.classification, MoveClass.blunder);
    expect(nf6.bestSan, 'g6');
    // Final position is mate → White winning.
    expect(a.moves.last.evalAfter.centipawns, 10000);
    expect(
      a.side(Side.white).accuracy,
      greaterThan(a.side(Side.black).accuracy),
    );
    // JSON round-trip.
    final back = GameAnalysis.fromJson(a.toJson());
    expect(back.moves[5].classification, MoveClass.blunder);
  });

  test('phases progress monotonically', () {
    final moves = replaySan(['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6']);
    final phases = phasesForGame(moves);
    expect(phases.every((p) => p == GamePhase.opening), isTrue);
    final endgame = Chess.fromSetup(
      Setup.parseFen('8/5k2/8/8/8/8/3K4/R7 w - - 0 50'),
    );
    expect(phaseOf(endgame, 99), GamePhase.endgame);
  });

  test('formatLine', () {
    expect(formatLine(['e4', 'e5', 'Nf3']), '1. e4 e5 2. Nf3');
    expect(formatLine(['e5'], startPly: 2), '1... e5');
  });
}
