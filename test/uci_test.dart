import 'package:chesslearn/core/engine/uci.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses cp score relative to side to move', () {
    const line =
        'info depth 12 seldepth 18 multipv 1 score cp 34 nodes 1000 nps 1 pv e2e4 e7e5';
    final w = parseInfoLine(line, whiteToMove: true)!;
    expect(w.depth, 12);
    expect(w.score, const EngineScore.cp(34));
    expect(w.pv, ['e2e4', 'e7e5']);
    final b = parseInfoLine(line, whiteToMove: false)!;
    expect(b.score, const EngineScore.cp(-34));
  });

  test('parses mate and bound markers and multipv', () {
    final i = parseInfoLine(
      'info depth 5 multipv 2 score mate -3 lowerbound pv a1a2',
      whiteToMove: true,
    )!;
    expect(i.multiPv, 2);
    expect(i.score, const EngineScore.mate(-3));
    expect(i.score.centipawns, lessThan(-9000));
  });

  test('ignores info string and currmove lines', () {
    expect(
      parseInfoLine('info string NNUE enabled', whiteToMove: true),
      isNull,
    );
    expect(
      parseInfoLine(
        'info depth 3 currmove e2e4 currmovenumber 1',
        whiteToMove: true,
      ),
      isNull,
    );
  });

  test('bestmove', () {
    expect(parseBestMove('bestmove e2e4 ponder e7e5'), 'e2e4');
    expect(parseBestMove('bestmove (none)'), isNull);
  });

  test('format', () {
    expect(const EngineScore.cp(-120).format(), '-1.20');
    expect(const EngineScore.mate(2).format(), '#2');
  });
}
