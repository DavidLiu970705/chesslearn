import 'dart:io' show gzip;
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import 'puzzles.dart';

/// One row of the bundled pack, in Lichess' format: [fen] is the position
/// *before* the opponent's move, and `moves[0]` is that move.
class PackedPuzzle {
  PackedPuzzle(this.id, this.fen, this.moves, this.rating, this.themes);
  final String id;
  final String fen;
  final List<String> moves;
  final int rating;
  final List<String> themes;

  /// Converts to a [Puzzle] where the user is to move.
  Puzzle? toPuzzle() {
    try {
      final start = Chess.fromSetup(Setup.parseFen(fen));
      final first = Move.parse(moves.first);
      if (first == null || !start.isLegal(first)) return null;
      final pos = start.play(first);
      return Puzzle(
        id: id,
        fen: pos.fen,
        solution: moves.sublist(1),
        themes: themes,
        rating: rating,
        lastMoveUci: moves.first,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Offline puzzle collection sorted by rating, with "pick one near rating X".
class PuzzleBank {
  PuzzleBank(List<PackedPuzzle> puzzles)
    : _all = [...puzzles]..sort((a, b) => a.rating.compareTo(b.rating));

  /// Parses the gzip CSV produced by `tool/build_puzzle_pack.py`.
  factory PuzzleBank.fromGzip(List<int> bytes) =>
      PuzzleBank.fromCsv(String.fromCharCodes(gzip.decode(bytes)));

  factory PuzzleBank.fromCsv(String csv) {
    final out = <PackedPuzzle>[];
    for (final line in csv.split('\n').skip(1)) {
      final c = line.trim().split(',');
      if (c.length < 5) continue;
      final rating = int.tryParse(c[3]);
      if (rating == null) continue;
      out.add(
        PackedPuzzle(c[0], c[1], c[2].split(' '), rating, c[4].split(' ')),
      );
    }
    return PuzzleBank(out);
  }

  final List<PackedPuzzle> _all;
  final _rng = math.Random();

  int get length => _all.length;
  bool get isEmpty => _all.isEmpty;
  int get minRating => _all.isEmpty ? 0 : _all.first.rating;
  int get maxRating => _all.isEmpty ? 0 : _all.last.rating;

  int _lowerBound(int rating) {
    var lo = 0, hi = _all.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_all[mid].rating < rating) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// A random puzzle within ±[window] of [rating] (widening if needed),
  /// optionally with [theme], never one of [exclude].
  Puzzle? pick(
    int rating, {
    String? theme,
    Set<String> exclude = const {},
    int window = 60,
  }) {
    if (_all.isEmpty) return null;
    for (var w = window; w <= 1600; w *= 2) {
      final lo = _lowerBound(rating - w);
      final hi = _lowerBound(rating + w + 1);
      final candidates = [
        for (var i = lo; i < hi; i++)
          if (!exclude.contains(_all[i].id) &&
              (theme == null ||
                  theme == 'mix' ||
                  _all[i].themes.contains(theme)))
            i,
      ];
      if (candidates.isEmpty) continue;
      for (var tries = 0; tries < 5; tries++) {
        final p = _all[candidates[_rng.nextInt(candidates.length)]].toPuzzle();
        if (p != null) return p;
      }
    }
    return null;
  }

  int countWithTheme(String theme) =>
      _all.where((p) => p.themes.contains(theme)).length;
}
