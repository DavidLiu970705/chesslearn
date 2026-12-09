import 'package:dartchess/dartchess.dart';

import '../chess_utils.dart';
import 'categories.dart';

/// One named opening line from lichess-org/chess-openings (CC0).
class OpeningEntry {
  OpeningEntry({
    required this.eco,
    required this.name,
    required this.sans,
    required this.epd,
  }) : categories = categorize(name, sans);

  final String eco;
  final String name;
  final List<String> sans;

  /// FEN without move counters, so transpositions match.
  final String epd;
  final Set<OpeningCategory> categories;

  /// "Sicilian Defense: Najdorf Variation" → "Sicilian Defense".
  String get family => name.split(':').first.trim();

  String get line => formatLine(sans);
}

String epdOf(Position p) => p.fen.split(' ').take(4).join(' ');

/// In-memory opening library with lookup by position.
class EcoDb {
  EcoDb(this.entries) {
    for (final e in entries) {
      _byEpd.putIfAbsent(e.epd, () => e);
    }
  }

  /// Parses the TSV files (`eco<TAB>name<TAB>pgn`, first line is a header).
  factory EcoDb.fromTsv(Iterable<String> files) {
    final entries = <OpeningEntry>[];
    for (final f in files) {
      for (final row in f.split('\n').skip(1)) {
        final cols = row.split('\t');
        if (cols.length < 3) continue;
        final sans = sanTokensFromPgn(cols[2].trim());
        final replay = replaySan(sans);
        if (replay.length != sans.length || sans.isEmpty) continue;
        entries.add(
          OpeningEntry(
            eco: cols[0].trim(),
            name: cols[1].trim(),
            sans: [for (final m in replay) m.san],
            epd: epdOf(replay.last.after),
          ),
        );
      }
    }
    return EcoDb(entries);
  }

  final List<OpeningEntry> entries;
  final _byEpd = <String, OpeningEntry>{};

  OpeningEntry? byPosition(Position p) => _byEpd[epdOf(p)];

  /// Deepest named opening reached by a game, and the ply where the game left
  /// the known lines ("book exit").
  ({OpeningEntry? opening, int bookPlies}) identify(List<ReplayedMove> moves) {
    OpeningEntry? found;
    var lastBookPly = 0;
    for (final m in moves) {
      final e = byPosition(m.after);
      if (e != null) {
        found = e;
        lastBookPly = m.ply;
      }
      // Stop scanning once we are far past the last known position.
      if (m.ply - lastBookPly > 6) break;
    }
    return (opening: found, bookPlies: lastBookPly);
  }

  List<OpeningEntry> inCategory(OpeningCategory c) => [
    for (final e in entries)
      if (e.categories.contains(c)) e,
  ];

  List<OpeningEntry> search(String q) {
    final s = q.toLowerCase();
    return [
      for (final e in entries)
        if (e.name.toLowerCase().contains(s) || e.eco.toLowerCase() == s) e,
    ];
  }
}
