import '../chesscom/chesscom_client.dart';

/// A node in an opening tree. The root has an empty [san].
class TreeNode {
  TreeNode(this.san, {this.parent});

  final String san;
  final TreeNode? parent;
  final children = <String, TreeNode>{};

  int wins = 0;
  int draws = 0;
  int losses = 0;

  /// Optional labels attached to this node (opening name, repertoire line ids).
  final labels = <String>{};

  int get games => wins + draws + losses;

  /// Score from the perspective used when building (usually the user): 0..1.
  double get score => games == 0 ? 0 : (wins + draws * 0.5) / games;

  int get depth => parent == null ? 0 : parent!.depth + 1;

  List<String> get path {
    final out = <String>[];
    TreeNode? n = this;
    while (n != null && n.parent != null) {
      out.add(n.san);
      n = n.parent;
    }
    return out.reversed.toList();
  }

  /// Children sorted by popularity.
  List<TreeNode> get sortedChildren =>
      children.values.toList()..sort((a, b) => b.games.compareTo(a.games));

  TreeNode child(String san) =>
      children.putIfAbsent(san, () => TreeNode(san, parent: this));

  TreeNode? find(List<String> sans) {
    TreeNode? n = this;
    for (final s in sans) {
      n = n?.children[s];
      if (n == null) return null;
    }
    return n;
  }

  /// Total number of nodes in this subtree (including this one).
  int get size => 1 + children.values.fold(0, (a, c) => a + c.size);
}

/// Builds a tree from lines; each line may carry a result to accumulate stats.
TreeNode buildTree(
  Iterable<({List<String> sans, GameResult? result, String? label})> lines, {
  int maxDepth = 20,
}) {
  final root = TreeNode('');
  for (final l in lines) {
    var n = root;
    void add(TreeNode node) {
      switch (l.result) {
        case GameResult.win:
          node.wins++;
        case GameResult.draw:
          node.draws++;
        case GameResult.loss:
          node.losses++;
        case null:
          break;
      }
    }

    add(root);
    for (final san in l.sans.take(maxDepth)) {
      n = n.child(san);
      add(n);
    }
    if (l.label != null) n.labels.add(l.label!);
  }
  return root;
}

/// Personal opening tree from imported games, split by the user's color.
TreeNode buildPersonalTree(
  Iterable<ImportedGame> games, {
  required bool asWhite,
  int maxDepth = 16,
}) {
  return buildTree([
    for (final g in games)
      if ((g.userColor.name == 'white') == asWhite)
        (sans: g.sans, result: g.result, label: null),
  ], maxDepth: maxDepth);
}
