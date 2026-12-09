import 'dart:io' as io;

import 'package:chesslearn/core/analysis/accuracy.dart';
import 'package:chesslearn/core/analysis/game_analysis.dart';
import 'package:chesslearn/core/chess_utils.dart';
import 'package:chesslearn/core/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the UCI driver and analyser against a real Stockfish binary.
/// Skipped unless STOCKFISH_PATH is set or /usr/games/stockfish exists
/// (CI installs it with `apt-get install stockfish`).
void main() {
  final path =
      io.Platform.environment['STOCKFISH_PATH'] ??
      (io.File('/usr/games/stockfish').existsSync()
          ? '/usr/games/stockfish'
          : null);

  test(
    'real Stockfish finds mate and flags the blunder',
    () async {
      final p = await io.Process.start(path!, const []);
      final out = p.stdout
          .transform(const io.SystemEncoding().decoder)
          .asBroadcastStream();
      final engine = UciEngine(output: out, send: (l) => p.stdin.writeln(l));
      await engine.start();

      // White to play mates in one (Qxf7#).
      final e = await engine.analyse(
        'r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4',
        depth: 10,
      );
      expect(e.bestMove, 'h5f7');
      expect(e.score!.mate, 1);

      final moves = replaySan([
        'e4',
        'e5',
        'Qh5',
        'Nc6',
        'Bc4',
        'Nf6',
        'Qxf7#',
      ]);
      final a = await GameAnalyzer(engine, depth: 10).analyse(moves);
      expect(a.moves[5].classification, MoveClass.blunder);
      expect(a.moves[6].classification, MoveClass.best);

      await engine.dispose();
      p.kill();
    },
    skip: path == null ? 'no stockfish binary' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
