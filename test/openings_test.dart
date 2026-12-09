import 'dart:io' as io;

import 'package:chesslearn/core/chess_utils.dart';
import 'package:chesslearn/core/chesscom/chesscom_client.dart';
import 'package:chesslearn/core/openings/categories.dart';
import 'package:chesslearn/core/openings/eco_db.dart';
import 'package:chesslearn/core/openings/opening_tree.dart';
import 'package:chesslearn/core/openings/repertoire.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late EcoDb db;
  setUpAll(() {
    db = EcoDb.fromTsv([
      for (final l in ['a', 'b', 'c', 'd', 'e'])
        io.File('assets/openings/$l.tsv').readAsStringSync(),
    ]);
  });

  test('loads the full Lichess opening list', () {
    expect(db.entries.length, greaterThan(3000));
  });

  test('identifies an opening and the book exit, including transpositions', () {
    final ruy = db.identify(
      replaySan([
        'e4',
        'e5',
        'Nf3',
        'Nc6',
        'Bb5',
        'a6',
        'Ba4',
        'Nf6',
        'O-O',
        'Be7',
        'h3',
        'h6',
        'h4',
      ]),
    );
    expect(ruy.opening!.name, contains('Ruy Lopez'));
    expect(ruy.bookPlies, greaterThanOrEqualTo(9));
    // Italian via move-order transposition still matches by position.
    final it = db.identify(replaySan(['Nf3', 'Nc6', 'e4', 'e5', 'Bc4']));
    expect(it.opening!.name, contains('Italian'));
  });

  test('categories', () {
    Set<OpeningCategory> c(String name) =>
        db.entries.firstWhere((e) => e.name == name).categories;
    expect(
      c("King's Gambit"),
      containsAll([
        OpeningCategory.kingsPawn,
        OpeningCategory.gambit,
        OpeningCategory.symmetrical,
      ]),
    );
    expect(c('Sicilian Defense'), contains(OpeningCategory.asymmetrical));
    expect(c("King's Indian Defense"), contains(OpeningCategory.hypermodern));
    expect(c('Caro-Kann Defense'), contains(OpeningCategory.solid));
    expect(
      db
          .inCategory(OpeningCategory.pawnWall)
          .any((e) => e.name.contains('London')),
      isTrue,
    );
    expect(
      c("Queen's Gambit Declined"),
      isNot(contains(OpeningCategory.gambit)),
    );
  });

  test('tree statistics', () {
    final t = buildTree([
      (sans: ['e4', 'e5'], result: GameResult.win, label: null),
      (sans: ['e4', 'c5'], result: GameResult.loss, label: null),
      (sans: ['d4'], result: GameResult.draw, label: 'QP'),
    ]);
    expect(t.games, 3);
    expect(t.children['e4']!.games, 2);
    expect(t.children['e4']!.score, 0.5);
    expect(t.sortedChildren.first.san, 'e4');
    expect(t.find(['e4', 'c5'])!.losses, 1);
    expect(t.find(['e4', 'c5'])!.path, ['e4', 'c5']);
    expect(t.children['d4']!.labels, {'QP'});
  });

  test('drill session and spaced repetition', () {
    final line = RepertoireLine(
      id: '1',
      name: 'Caro',
      side: Side.black,
      sans: ['e4', 'c6', 'd4', 'd5'],
    );
    final s = DrillSession(line);
    expect(s.userToMove, isFalse);
    expect(s.autoPlay(), 'e4');
    expect(s.userToMove, isTrue);
    expect(s.tryMove('e5'), isFalse);
    expect(s.tryMove('c6'), isTrue);
    expect(s.autoPlay(), 'd4');
    expect(s.tryMove('d5'), isTrue);
    expect(s.finished, isTrue);

    final now = DateTime(2026, 1, 1);
    line.review(mistakes: 0, now: now);
    expect(line.intervalDays, 1);
    line.review(mistakes: 0, now: now);
    expect(line.intervalDays, 3);
    line.review(mistakes: 2, now: now);
    expect(line.intervalDays, 0);
    expect(line.isDue(now.add(const Duration(minutes: 11))), isTrue);
    final back = RepertoireLine.fromJson(line.toJson());
    expect(back.lapses, 1);
    expect(back.sans, line.sans);
  });
}
