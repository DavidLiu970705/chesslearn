import 'dart:io' as io;

import 'package:chesslearn/core/lessons/lessons.dart';
import 'package:chesslearn/core/move_tree.dart';
import 'package:chesslearn/core/openings/courses.dart';
import 'package:chesslearn/core/openings/eco_db.dart';
import 'package:chesslearn/core/puzzles/puzzle_bank.dart';
import 'package:chesslearn/core/puzzles/puzzle_modes.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('move tree', () {
    test('playing a new move creates a variation; replaying reuses it', () {
      final t = MoveTree.fromSans(['e4', 'e5', 'Nf3', 'Nc6']);
      expect(t.mainline.map((n) => n.san), ['e4', 'e5', 'Nf3', 'Nc6']);
      final e5 = t.mainline[1];
      final bc4 = t.playSan(e5, 'Bc4')!;
      expect(bc4.isMainline, isFalse);
      expect(t.playSan(e5, 'Bc4'), same(bc4));
      expect(t.playSan(e5, 'Nf3'), same(t.mainline[2]));
      expect(bc4.variationStart, same(bc4));
      expect(bc4.sanPath, ['e4', 'e5', 'Bc4']);

      final rows = buildMoveRows(t);
      final vars = rows.whereType<VariationRow>().toList();
      expect(vars, hasLength(1));
      expect(vars.single.moves.first.san, 'Bc4');

      t.promote(bc4);
      expect(t.mainline.map((n) => n.san), ['e4', 'e5', 'Bc4']);
      t.delete(t.mainline[2]);
      expect(t.mainline.map((n) => n.san), ['e4', 'e5', 'Nf3', 'Nc6']);
    });

    test('illegal moves are rejected', () {
      final t = MoveTree.fromSans(['e4']);
      expect(t.playSan(t.mainline.last, 'e4'), isNull);
    });
  });

  group('puzzles', () {
    const csv =
        'PuzzleId,FEN,Moves,Rating,Themes\n'
        'a1,r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR b KQkq - 3 3,g8f6 f3f7,600,mateIn1 short\n'
        'b2,r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR b KQkq - 3 3,g8f6 f3f7,1500,mateIn1\n'
        'c3,r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR b KQkq - 3 3,g8f6 f3f7,2400,mateIn1\n';

    test('bank picks near the target rating and respects exclusions', () {
      final bank = PuzzleBank.fromCsv(csv);
      expect(bank.pick(620)!.id, 'a1');
      expect(bank.pick(2300)!.id, 'c3');
      expect(bank.pick(620, exclude: {'a1'})!.id, isNot('a1'));
      final p = bank.pick(1500)!;
      // The opponent's first move has been played; the user is White.
      expect(p.position.turn, Side.white);
      expect(p.solution, ['f3f7']);
    });

    test('bundled pack parses and covers low to high ratings', () {
      final f = io.File('assets/puzzles/puzzles.csv.gz');
      if (!f.existsSync()) return;
      final bank = PuzzleBank.fromGzip(f.readAsBytesSync());
      for (final r in [400, 800, 1500, 2200]) {
        final p = bank.pick(r);
        expect(p, isNotNull, reason: '$r');
        expect((p!.rating! - r).abs(), lessThan(300), reason: '$r');
        expect(p.position.isLegal(Move.parse(p.solution.first)!), isTrue);
      }
      expect(bank.pick(1200, theme: 'rookEndgame'), isNotNull);
    });

    test('performance rating rises with more solves', () {
      final low = performanceRating([
        for (var i = 0; i < 10; i++) (rating: 1000, solved: i < 3),
      ]);
      final high = performanceRating([
        for (var i = 0; i < 10; i++) (rating: 1000, solved: i < 9),
      ]);
      expect(high, greaterThan(low));
      expect(high, greaterThan(1000));
      expect(low, lessThan(1000));
    });

    test('rating update is zero-sum-ish and clamped', () {
      final up = updatePuzzleRating(
        rating: 1000,
        puzzleRating: 1000,
        solved: true,
        gamesPlayed: 0,
      );
      final down = updatePuzzleRating(
        rating: 1000,
        puzzleRating: 1000,
        solved: false,
        gamesPlayed: 0,
      );
      expect(up.delta, greaterThan(0));
      expect(down.delta, lessThan(0));
      expect(up.delta, -down.delta);
    });

    test('rush ends after three misses, storm gives combo bonuses', () {
      final rush = TimedSession(TimedMode.rush3);
      for (var i = 0; i < 3; i++) {
        rush.record(rating: rush.targetRating(), solved: false);
      }
      expect(rush.over, isTrue);
      expect(rush.targetRating(), greaterThan(rush.startRating));

      final storm = TimedSession(TimedMode.storm);
      var bonus = 0;
      for (var i = 0; i < 5; i++) {
        bonus += storm.record(rating: 600, solved: true);
      }
      expect(bonus, 3);
      storm.tick(const Duration(minutes: 10));
      expect(storm.over, isTrue);
    });
  });

  group('courses', () {
    late EcoDb db;
    setUpAll(() {
      db = EcoDb.fromTsv([
        for (final l in ['a', 'b', 'c', 'd', 'e'])
          io.File('assets/openings/$l.tsv').readAsStringSync(),
      ]);
    });

    test('every course root is legal and has library lines', () {
      expect(courses.length, greaterThan(20));
      for (final c in courses) {
        Position p = Chess.initial;
        for (final s in c.root) {
          final m = p.parseSan(s);
          expect(m, isNotNull, reason: '${c.name}: $s');
          p = p.play(m!);
        }
        expect(c.lines(db), isNotEmpty, reason: c.name);
      }
      expect(courses.map((c) => c.id).toSet().length, courses.length);
    });
  });

  group('lessons', () {
    test('every step position and task is legal', () {
      for (final l in lessons) {
        for (final s in l.steps) {
          final p = s.position;
          for (final t in s.task ?? const <String>[]) {
            final m = Move.parse(t)!;
            expect(p.isLegal(m), isTrue, reason: '${l.id}: $t');
          }
          for (final a in s.arrows) {
            expect(a.length, 4, reason: '${l.id}: $a');
          }
        }
        if (l.practice != null) {
          final p = Chess.fromSetup(Setup.parseFen(l.practice!.fen));
          expect(p.isGameOver, isFalse, reason: l.id);
        }
      }
      expect(
        lessons.where((l) => l.section == LessonSection.middlegame),
        isNotEmpty,
      );
      expect(
        lessons.where((l) => l.section == LessonSection.endgame),
        isNotEmpty,
      );
    });
  });
}
