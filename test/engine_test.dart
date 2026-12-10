import 'dart:async';

import 'package:chesslearn/core/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal fake UCI engine: answers isready, and every "go" with a fixed eval.
class FakeUci {
  final out = StreamController<String>.broadcast();
  final sent = <String>[];
  void send(String l) {
    sent.add(l);
    if (l == 'uci') {
      scheduleMicrotask(() => out.add('id name Fake 1\nuciok'));
    }
    if (l == 'isready') scheduleMicrotask(() => out.add('readyok'));
    if (l.startsWith('go')) {
      scheduleMicrotask(() {
        out.add(
          'info depth 1 multipv 1 score cp 10 pv e2e4\ninfo depth 2 multipv 1 score cp 20 pv d2d4',
        );
        out.add('bestmove d2d4');
      });
    }
  }
}

void main() {
  test('UciEngine queues searches and returns last info', () async {
    final f = FakeUci();
    final e = UciEngine(output: f.out.stream, send: f.send);
    await e.start();
    final results = await Future.wait([
      e.analyse(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        depth: 2,
      ),
      e.analyse(
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        depth: 2,
      ),
    ]);
    expect(results[0].score!.cp, 20);
    expect(results[0].bestMove, 'd2d4');
    // Black to move: engine's +20 means good for Black → -20 White-relative.
    expect(results[1].score!.cp, -20);
    expect(f.sent.where((l) => l.startsWith('go')).length, 2);
  });
}
