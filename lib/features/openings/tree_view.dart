import 'package:material_ui/material_ui.dart';

import '../../core/chess_utils.dart';
import '../../core/openings/opening_tree.dart';

/// Win/draw/loss bar (white/grey/black by default, or green/grey/red).
class WdlBar extends StatelessWidget {
  const WdlBar({
    super.key,
    required this.w,
    required this.d,
    required this.l,
    this.colors = const [
      Color(0xFFEEEEEE),
      Color(0xFF9E9E9E),
      Color(0xFF333333),
    ],
    this.height = 14,
  });

  final int w, d, l;
  final List<Color> colors;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = w + d + l;
    if (t == 0) return SizedBox(height: height);
    Widget seg(int v, Color c, Color text) => v == 0
        ? const SizedBox.shrink()
        : Expanded(
            flex: v,
            child: Container(
              color: c,
              alignment: Alignment.center,
              child: v / t > 0.12
                  ? Text(
                      '${(v * 100 / t).round()}%',
                      style: TextStyle(
                        fontSize: height * 0.7,
                        color: text,
                        height: 1,
                      ),
                    )
                  : null,
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            seg(w, colors[0], Colors.black87),
            seg(d, colors[1], Colors.white),
            seg(l, colors[2], Colors.white),
          ],
        ),
      ),
    );
  }
}

/// Collapsible opening tree. Each row shows the move, how often it was reached
/// and the user's results; tapping selects the node (e.g. to show it on a board).
class OpeningTreeView extends StatefulWidget {
  const OpeningTreeView({
    super.key,
    required this.root,
    this.onSelect,
    this.selected,
    this.initiallyExpandedDepth = 2,
    this.minGames = 1,
  });

  final TreeNode root;
  final void Function(TreeNode)? onSelect;
  final TreeNode? selected;
  final int initiallyExpandedDepth;
  final int minGames;

  @override
  State<OpeningTreeView> createState() => _OpeningTreeViewState();
}

class _OpeningTreeViewState extends State<OpeningTreeView> {
  final _expanded = <TreeNode>{};

  @override
  void initState() {
    super.initState();
    void walk(TreeNode n) {
      if (n.depth < widget.initiallyExpandedDepth) {
        _expanded.add(n);
        n.children.values.forEach(walk);
      }
    }

    walk(widget.root);
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    void add(TreeNode n) {
      for (final c in n.sortedChildren) {
        if (c.games < widget.minGames && c.games != 0) continue;
        final open = _expanded.contains(c);
        rows.add(_row(c, open));
        if (open) add(c);
      }
    }

    add(widget.root);
    if (rows.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16), child: Text('目前沒有資料'));
    }
    return ListView(children: rows);
  }

  Widget _row(TreeNode n, bool open) {
    final ply = n.depth;
    final label = formatLine([n.san], startPly: ply);
    return InkWell(
      onTap: () => widget.onSelect?.call(n),
      child: Container(
        color: widget.selected == n
            ? Theme.of(context).colorScheme.primaryContainer
            : null,
        padding: EdgeInsets.only(
          left: 8.0 + (ply - 1) * 14,
          right: 8,
          top: 2,
          bottom: 2,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: n.children.isEmpty
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      icon: Icon(
                        open ? Icons.expand_more : Icons.chevron_right,
                      ),
                      onPressed: () => setState(
                        () => open ? _expanded.remove(n) : _expanded.add(n),
                      ),
                    ),
            ),
            SizedBox(
              width: 82,
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (n.labels.isNotEmpty)
              Flexible(
                flex: 3,
                child: Text(
                  n.labels.first,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (n.games > 0) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 44,
                child: Text('${n.games}', textAlign: TextAlign.right),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: WdlBar(
                  w: n.wins,
                  d: n.draws,
                  l: n.losses,
                  colors: const [Colors.green, Colors.grey, Colors.redAccent],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
