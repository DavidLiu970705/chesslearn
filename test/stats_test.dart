import 'package:chesslearn/core/chesscom/chesscom_client.dart';
import 'package:chesslearn/core/stats/player_stats.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

ImportedGame _g(int i, GameResult r, Side c, int elo) => ImportedGame(
  id: '$i',
  source: 't',
  pgn: '',
  white: 'a',
  black: 'b',
  whiteElo: c == Side.white ? elo : 1500,
  blackElo: c == Side.black ? elo : 1500,
  userColor: c,
  result: r,
  timeClass: 'blitz',
  endTime: DateTime(2026, 1, i),
  sans: const ['e4', 'e5'],
);

void main() {
  test('results and rating series', () {
    final s = PlayerStats.compute([
      _g(2, GameResult.win, Side.white, 1510),
      _g(1, GameResult.loss, Side.black, 1500),
      _g(3, GameResult.draw, Side.white, 1512),
    ], openingOf: (_) => 'Open Game');
    expect(s.byColor[Side.white]!.games, 2);
    expect(s.byColor[Side.white]!.score, 0.75);
    expect(s.ratings['blitz']!.map((p) => p.rating), [1500, 1510, 1512]);
    expect(s.byOpening['Open Game']!.games, 3);
    expect(s.analysedGames, 0);
    expect(s.conversionRate, isNull);
  });
}
