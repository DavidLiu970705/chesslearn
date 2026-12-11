import 'package:dartchess/dartchess.dart';

import 'eco_db.dart';
import 'opening_catalog.dart';

/// One position in the opening book: a node of the move tree built from every
/// named line in the library.
class BookNode {
  BookNode._(this.san, this.uci, this.parent)
    : ply = parent == null ? 0 : parent.ply + 1;

  final String san;
  final String uci;
  final BookNode? parent;
  final int ply;

  /// Children in the order the library first lists them.
  final children = <String, BookNode>{};

  /// The named line that ends exactly here, if any.
  OpeningEntry? entry;

  /// Named lines in this subtree, this node included: how much theory
  /// follows from here.
  int lines = 0;

  bool get isRoot => parent == null;

  List<BookNode> get path {
    final out = <BookNode>[];
    for (BookNode? n = this; n != null && !n.isRoot; n = n.parent) {
      out.add(n);
    }
    return out.reversed.toList();
  }

  List<String> get sans => [for (final n in path) n.san];

  /// Children, most theory first.
  List<BookNode> get sortedChildren =>
      children.values.toList()..sort((a, b) => b.lines.compareTo(a.lines));

  /// Nearest named line at or above this node.
  OpeningEntry? get name {
    for (BookNode? n = this; n != null; n = n.parent) {
      if (n.entry != null) return n.entry;
    }
    return null;
  }

  bool isDescendantOf(BookNode other) {
    for (BookNode? n = this; n != null; n = n.parent) {
      if (n == other) return true;
    }
    return false;
  }
}

/// Where a position sits in the book.
class BookLocation {
  const BookLocation({
    required this.node,
    required this.inBook,
    required this.transposed,
    required this.bookPlies,
  });

  /// The book node for the position (or the last book position on the way
  /// there when the game has left the book).
  final BookNode node;

  /// The position itself is in the book.
  final bool inBook;

  /// Reached by a different move order than the book's.
  final bool transposed;

  /// Plies of the current line that were still book moves.
  final int bookPlies;
}

/// The library as a move tree, plus the curated catalogue on top of it.
class OpeningBook {
  OpeningBook(this.db) {
    for (final e in db.entries) {
      var n = root;
      for (var i = 0; i < e.sans.length; i++) {
        final san = e.sans[i];
        n = n.children[san] ??= BookNode._(san, e.ucis[i], n);
      }
      n.entry ??= e;
    }
    _count(root);
    for (final o in catalog) {
      final node = nodeFor(o.sans);
      if (node != null) _nodeOf[o] = node;
    }
    for (final o in catalog) {
      _byId[o.id] = o;
    }
    others = _buildOthers();
  }

  final EcoDb db;
  final root = BookNode._('', '', null);
  final _nodeOf = <OpeningInfo, BookNode>{};
  final _byId = <String, OpeningInfo>{};

  /// Families of the library that have no curated entry, for the long tail.
  late final List<OtherFamily> others;

  int _count(BookNode n) {
    var c = n.entry == null ? 0 : 1;
    for (final k in n.children.values) {
      c += _count(k);
    }
    return n.lines = c;
  }

  OpeningInfo? byId(String id) => _byId[id];

  /// Book node of the curated opening's defining position.
  BookNode? nodeOf(OpeningInfo o) => _nodeOf[o];

  /// Named lines that follow from the opening's defining position.
  int linesOf(OpeningInfo o) => _nodeOf[o]?.lines ?? 0;

  BookNode? nodeFor(List<String> sans) {
    var n = root;
    for (final s in sans) {
      final k = n.children[s];
      if (k == null) return null;
      n = k;
    }
    return n;
  }

  /// Finds the book position for a line of moves, following transpositions:
  /// a position reached by another move order maps onto the book's line.
  BookLocation locate(List<String> sans, Position position) {
    final exact = nodeFor(sans);
    if (exact != null) {
      return BookLocation(
        node: exact,
        inBook: true,
        transposed: false,
        bookPlies: sans.length,
      );
    }
    final e = db.byPosition(position);
    if (e != null) {
      final n = nodeFor(e.sans);
      if (n != null) {
        return BookLocation(
          node: n,
          inBook: true,
          transposed: true,
          bookPlies: sans.length,
        );
      }
    }
    // Left the book: the deepest book position on the way here.
    var n = root;
    var plies = 0;
    for (final s in sans) {
      final k = n.children[s];
      if (k == null) break;
      n = k;
      plies++;
    }
    return BookLocation(
      node: n,
      inBook: false,
      transposed: false,
      bookPlies: plies,
    );
  }

  /// The curated opening a book position belongs to: the most specific one
  /// whose defining position is on the way here, or whose name matches the
  /// line's name.
  OpeningInfo? openingAt(BookNode node) {
    OpeningInfo? best;
    var bestScore = -1;
    final name = node.name?.name;
    for (final o in catalog) {
      final on = _nodeOf[o];
      if (on == null) continue;
      final below = node.isDescendantOf(on);
      var prefix = 0;
      if (name != null) {
        for (final p in o.prefixes) {
          if (name.startsWith(p) && p.length > prefix) prefix = p.length;
        }
      }
      if (!below && prefix == 0) continue;
      // Deeper defining position first; then being on its line; then the
      // longer name match.
      final score = on.ply * 1000 + (below ? 500 : 0) + prefix;
      if (score > bestScore) {
        best = o;
        bestScore = score;
      }
    }
    return best;
  }

  /// Library lines whose name, ECO code or moves match [query].
  List<OpeningEntry> searchLines(String query, {int max = 40}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final out = <OpeningEntry>[];
    for (final e in db.entries) {
      if (e.name.toLowerCase().contains(q) ||
          e.eco.toLowerCase() == q ||
          e.line.toLowerCase().startsWith(q)) {
        out.add(e);
        if (out.length >= max) break;
      }
    }
    return out;
  }

  List<OtherFamily> _buildOthers() {
    final curatedPrefixes = [for (final o in catalog) ...o.prefixes];
    final byFamily = <String, List<OpeningEntry>>{};
    for (final e in db.entries) {
      if (curatedPrefixes.any(e.name.startsWith)) continue;
      // Skip lines that fall under a curated opening's defining position.
      final n = nodeFor(e.sans);
      if (n != null && _nodeOf.values.any((on) => n.isDescendantOf(on))) {
        continue;
      }
      byFamily.putIfAbsent(e.family, () => []).add(e);
    }
    final out = <OtherFamily>[];
    byFamily.forEach((family, entries) {
      entries.sort((a, b) => a.sans.length.compareTo(b.sans.length));
      out.add(OtherFamily(family, entries));
    });
    out.sort((a, b) => b.entries.length.compareTo(a.entries.length));
    return out;
  }
}

/// A family of library lines without a curated description.
class OtherFamily {
  OtherFamily(this.name, this.entries);
  final String name;
  final List<OpeningEntry> entries;
  OpeningEntry get first => entries.first;
  OpeningTags get tags => OpeningTags.derive(first.sans);
}
