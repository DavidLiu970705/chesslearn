import 'package:chesslearn/core/puzzles/puzzles.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every built-in puzzle is legal and mate puzzles end in mate', () {
    for (final p in builtinPuzzles) {
      var pos = p.position;
      for (final u in p.solution) {
        final m = Move.parse(u)!;
        expect(pos.isLegal(m), isTrue, reason: '${p.id}: $u');
        pos = pos.play(m);
      }
      if (p.themes.any((t) => t.startsWith('mateIn'))) {
        expect(pos.isCheckmate, isTrue, reason: p.id);
      }
    }
  });

  test(
    'PuzzleRun accepts correct moves, plays replies, rejects wrong ones',
    () {
      final fork = builtinPuzzles.firstWhere((p) => p.id == 'local-fork');
      final run = PuzzleRun(fork);
      expect(run.userMove(Move.parse('f5e7')!), isFalse);
      expect(run.failed, isTrue);
      expect(run.userMove(Move.parse('f5d6')!), isTrue);
      expect(run.opponentReply()!.uci, 'e8d7');
      expect(run.userMove(Move.parse('d6c8')!), isTrue);
      expect(run.solved, isTrue);
    },
  );

  test('builds a puzzle from Lichess API JSON', () {
    final p = puzzleFromLichessJson({
      'game': {'pgn': 'e4 e5 Qh5 Nc6 Bc4 Nf6'},
      'puzzle': {
        'id': 'abc',
        'initialPly': 5,
        'solution': ['h5f7'],
        'themes': ['mateIn1'],
        'rating': 900,
      },
    })!;
    expect(p.position.turn, Side.white);
    expect(p.lastMoveUci, 'g8f6');
    expect(p.solution, ['h5f7']);
  });
}
