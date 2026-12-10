import 'package:dartchess/dartchess.dart';

/// A game with variations. `children[0]` is always the main continuation; any
/// further children are side lines created by playing a different move.
class MoveNode {
  // A start position with Black to move gets ply 1, so move numbering and
  // [mover] stay right (its first move is ply 2, a Black move).
  MoveNode._root(this.position)
    : san = '',
      uci = '',
      parent = null,
      ply = position.turn == Side.black ? 1 : 0;

  MoveNode._(this.parent, this.san, this.uci, this.position)
    : ply = parent!.ply + 1;

  final MoveNode? parent;
  final String san;
  final String uci;

  /// Position after this move (start position for the root).
  final Position position;
  final int ply;
  final children = <MoveNode>[];

  bool get isRoot => parent == null;
  Side get mover => ply.isOdd ? Side.white : Side.black;
  Move? get move => isRoot ? null : Move.parse(uci);

  /// True when every move from the root to here is a first child.
  bool get isMainline {
    MoveNode? n = this;
    while (n != null && n.parent != null) {
      if (n.parent!.children.first != n) return false;
      n = n.parent;
    }
    return true;
  }

  /// Side lines that start where this move was played (its later siblings).
  List<MoveNode> get alternatives =>
      parent == null || parent!.children.first != this
      ? const []
      : parent!.children.sublist(1);

  /// First move of the side line this node belongs to, or null on the mainline.
  MoveNode? get variationStart {
    MoveNode? n = this;
    MoveNode? start;
    while (n != null && n.parent != null) {
      if (n.parent!.children.first != n) start = n;
      n = n.parent;
    }
    return start;
  }

  /// Follows first children to the end of this line.
  List<MoveNode> get lineFromHere {
    final out = <MoveNode>[this];
    var n = this;
    while (n.children.isNotEmpty) {
      n = n.children.first;
      out.add(n);
    }
    return out;
  }

  List<MoveNode> get pathFromRoot {
    final out = <MoveNode>[];
    MoveNode? n = this;
    while (n != null && n.parent != null) {
      out.add(n);
      n = n.parent;
    }
    return out.reversed.toList();
  }

  List<String> get sanPath => [for (final n in pathFromRoot) n.san];
}

class MoveTree {
  MoveTree([Position start = Chess.initial]) : root = MoveNode._root(start);

  /// Builds a tree whose mainline is [sans]; stops at the first illegal move.
  factory MoveTree.fromSans(
    List<String> sans, [
    Position start = Chess.initial,
  ]) {
    final t = MoveTree(start);
    var n = t.root;
    for (final s in sans) {
      final next = t.playSan(n, s);
      if (next == null) break;
      n = next;
    }
    return t;
  }

  final MoveNode root;

  List<MoveNode> get mainline => root.lineFromHere.sublist(1);

  /// Plays [move] after [from]. Reuses an existing child with the same move,
  /// otherwise adds a new one (a new main move if [from] had none, a side
  /// line otherwise).
  MoveNode? play(MoveNode from, Move move) {
    if (!from.position.isLegal(move)) return null;
    final (next, san) = from.position.makeSan(move);
    for (final c in from.children) {
      if (c.san == san) return c;
    }
    final node = MoveNode._(from, san, move.uci, next);
    from.children.add(node);
    return node;
  }

  MoveNode? playSan(MoveNode from, String san) {
    final m = from.position.parseSan(san);
    return m == null ? null : play(from, m);
  }

  /// Removes a side line (and everything after it).
  void delete(MoveNode n) => n.parent?.children.remove(n);

  /// Makes the side line containing [n] the main continuation at its branch point.
  void promote(MoveNode n) {
    final start = n.variationStart;
    if (start == null) return;
    final siblings = start.parent!.children;
    siblings
      ..remove(start)
      ..insert(0, start);
  }
}

/// Rows of a two-column move table with side lines interleaved.
sealed class MoveRow {}

class PairRow extends MoveRow {
  PairRow(this.number, this.white, this.black);
  final int number;
  final MoveNode? white;
  final MoveNode? black;
}

class VariationRow extends MoveRow {
  VariationRow(this.depth, this.moves);
  final int depth;
  final List<MoveNode> moves;
}

List<MoveRow> buildMoveRows(MoveTree tree) {
  final rows = <MoveRow>[];
  MoveNode? pendingWhite;

  void emitVariations(MoveNode n, int depth) {
    for (final v in n.alternatives) {
      final line = v.lineFromHere;
      rows.add(VariationRow(depth, line));
      // Nested side lines inside this one.
      for (final x in line.skip(1)) {
        if (x.alternatives.isNotEmpty) emitVariations(x, depth + 1);
      }
    }
  }

  for (final m in tree.mainline) {
    final number = (m.ply + 1) ~/ 2;
    if (m.mover == Side.white) {
      if (m.alternatives.isNotEmpty) {
        rows.add(PairRow(number, m, null));
        emitVariations(m, 1);
      } else {
        pendingWhite = m;
      }
    } else {
      rows.add(PairRow(number, pendingWhite, m));
      pendingWhite = null;
      emitVariations(m, 1);
    }
  }
  if (pendingWhite != null) {
    rows.add(PairRow((pendingWhite.ply + 1) ~/ 2, pendingWhite, null));
  }
  return rows;
}
