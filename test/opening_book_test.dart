import 'dart:io';

import 'package:chesslearn/core/chess_utils.dart';
import 'package:chesslearn/core/openings/eco_db.dart';
import 'package:chesslearn/core/openings/opening_book.dart';
import 'package:chesslearn/core/openings/opening_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late OpeningBook book;

  setUpAll(() {
    final files = [
      for (final f in ['a', 'b', 'c', 'd', 'e'])
        File('assets/openings/$f.tsv').readAsStringSync(),
    ];
    book = OpeningBook(EcoDb.fromTsv(files));
  });

  test('every curated opening is a position in the library', () {
    final missing = [
      for (final o in catalog)
        if (book.nodeOf(o) == null) '${o.id}: ${o.line}',
    ];
    expect(missing, isEmpty);
    final ids = {for (final o in catalog) o.id};
    expect(ids.length, catalog.length);
  });

  test('every curated opening identifies itself', () {
    for (final o in catalog) {
      final n = book.nodeOf(o)!;
      expect(book.openingAt(n)?.id, o.id, reason: o.line);
    }
  });

  test('deeper lines map to the most specific opening', () {
    OpeningInfo? at(String pgn) {
      final sans = sanTokensFromPgn(pgn);
      final replay = replaySan(sans);
      return book.openingAt(book.locate(sans, replay.last.after).node);
    }

    expect(at('1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3')?.id, 'italian');
    expect(at('1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. b4 Bxb4')?.id, 'evans');
    expect(at('1. d4 d5 2. c4 e5 3. dxe5 d4')?.id, 'albin');
    expect(at('1. d4 d5 2. c4 e6 3. Nc3 Nf6')?.id, 'qgd');
    expect(
      at('1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6 6. Be3')?.id,
      'najdorf',
    );
  });

  test('transpositions find the book line', () {
    // Nimzo-Indian reached via 1.d4 e6 2.c4 Nf6 3.Nc3 Bb4.
    final sans = ['d4', 'e6', 'c4', 'Nf6', 'Nc3', 'Bb4'];
    final loc = book.locate(sans, replaySan(sans).last.after);
    expect(loc.inBook, isTrue);
    expect(book.openingAt(loc.node)?.id, 'nimzo-indian');
  });

  test('leaving the book keeps the last book position', () {
    final sans = ['e4', 'e5', 'Qh5', 'Ke7', 'Qxe5+'];
    final loc = book.locate(sans, replaySan(sans).last.after);
    expect(loc.inBook, isFalse);
    expect(loc.bookPlies, lessThan(sans.length));
    expect(book.root.lines, greaterThan(3000));
  });
}
