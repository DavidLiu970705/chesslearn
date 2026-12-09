import 'package:chesslearn/core/chesscom/chesscom_client.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const pgn =
      '[Event "Live Chess"]\n[White "Alice"]\n[Black "bob"]\n[Result "0-1"]\n\n'
      '1. e4 {[%clk 0:02:59.9]} 1... e5 {[%clk 0:02:59]} 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 0-1';

  test('parses a chess.com archive game from the user perspective', () {
    final g = parseChessComGame({
      'url': 'https://www.chess.com/game/live/1',
      'pgn': pgn,
      'time_class': 'blitz',
      'end_time': 1700000000,
      'rules': 'chess',
      'white': {'username': 'Alice', 'rating': 1500, 'result': 'checkmated'},
      'black': {'username': 'bob', 'rating': 1480, 'result': 'win'},
    }, 'BOB')!;
    expect(g.userColor, Side.black);
    expect(g.result, GameResult.win);
    expect(g.sans, ['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#']);
    expect(g.userElo, 1480);
    expect(ImportedGame.fromJson(g.toJson()).sans.length, 7);
  });

  test('skips variants and maps draws', () {
    expect(
      parseChessComGame({
        'rules': 'chess960',
        'pgn': pgn,
        'white': {},
        'black': {},
      }, 'x'),
      isNull,
    );
    expect(mapChessComResult('repetition'), GameResult.draw);
    expect(mapChessComResult('timeout'), GameResult.loss);
  });
}
