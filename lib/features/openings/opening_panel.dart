import 'dart:math' as math;

import 'package:chessground/chessground.dart' show Arrow, Shape;
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/openings/eco_db.dart';
import '../../core/openings/opening_book.dart';
import '../../core/openings/opening_catalog.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'opening_style.dart';

/// Colour of the book-move arrows and the tree's main branch.
const bookBlue = Color(0xFF5FA3C9);

/// Arrows for the book moves from [node], thicker for moves with more theory.
Set<Shape> bookArrows(BookNode node, {int max = 6}) {
  final kids = node.sortedChildren.take(max).toList();
  if (kids.isEmpty) return const {};
  final top = kids.first.lines.clamp(1, 1 << 30);
  final out = <Shape>{};
  for (final k in kids) {
    final m = Move.parse(k.uci);
    if (m is! NormalMove || m.from == m.to) continue;
    final share = k.lines / top;
    out.add(
      Arrow(
        color: bookBlue.withValues(alpha: 0.35 + 0.4 * share),
        orig: m.from,
        dest: m.to,
        scale: 0.35 + 0.5 * share,
      ),
    );
  }
  return out;
}

/// "Sicilian Defense: Najdorf Variation, English Attack" → the part after the
/// family ("Najdorf Variation, English Attack"), or the family itself.
String variationPart(String name) {
  final i = name.indexOf(':');
  return i < 0 ? name : name.substring(i + 1).trim();
}

/// Moves with numbers, as they follow on from [nodes.first.ply - 1].
String movesLabel(List<BookNode> nodes) {
  final b = StringBuffer();
  for (var i = 0; i < nodes.length; i++) {
    final n = nodes[i];
    if (i > 0) b.write(' ');
    if (n.ply.isOdd) {
      b.write('${(n.ply + 1) ~/ 2}.${n.san}');
    } else if (i == 0) {
      b.write('${n.ply ~/ 2}...${n.san}');
    } else {
      b.write(n.san);
    }
  }
  return b.toString();
}

/// A straight run of book moves without branches, ending at a named line or
/// a branch point (at most [max] moves).
List<BookNode> chainFrom(BookNode first, {int max = 4}) {
  final out = [first];
  var n = first;
  while (n.entry == null && n.children.length == 1 && out.length < max) {
    n = n.children.values.first;
    out.add(n);
  }
  return out;
}

/// Name of the line a chain leads to: its own, or the nearest one above.
OpeningEntry? chainName(List<BookNode> chain) => chain.last.name;

/// Everything about the opening at the board's position: name, ideas, the
/// book moves from here and a tree of what follows.
class OpeningPanel extends StatelessWidget {
  const OpeningPanel({
    super.key,
    required this.book,
    required this.location,
    required this.boardPlies,
    required this.onPlayLine,
    required this.onGoTo,
    this.customStart = false,
  });

  final OpeningBook book;
  final BookLocation location;

  /// Plies on the board's current line.
  final int boardPlies;

  /// Plays moves from the board's current position.
  final void Function(List<String> sans) onPlayLine;

  /// Replaces the board's line with [sans] from the start.
  final void Function(List<String> sans) onGoTo;

  /// The board starts from a set-up position: no opening names apply.
  final bool customStart;

  @override
  Widget build(BuildContext context) {
    if (customStart) {
      return const EmptyHint(
        icon: Icons.edit_outlined,
        text: '這是自訂局面，沒有對應的開局。\n清空棋盤後從初始局面走棋，就會即時顯示開局。',
      );
    }
    final node = location.node;
    final inBook = location.inBook;
    final opening = node.isRoot ? null : book.openingAt(node);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        if (node.isRoot && inBook)
          _startCard(context)
        else
          _headerCard(context, node, opening),
        const SizedBox(height: 12),
        if (inBook) ...[_nextMoves(context, node)],
        if (opening != null && opening.plans.isNotEmpty) ...[
          const SizedBox(height: 12),
          Panel(
            title: '要點',
            accent: Palette.brass,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in opening.plans)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 7, right: 8),
                          child: Icon(
                            Icons.circle,
                            size: 6,
                            color: Palette.brass,
                          ),
                        ),
                        Expanded(
                          child: Text(p, style: const TextStyle(height: 1.45)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _startCard(BuildContext context) => Panel(
    title: '起始局面',
    accent: Palette.brass,
    child: Text(
      '在棋盤上走第一步，或點下面的走法，就會即時顯示這是什麼開局。藍色箭頭是開局庫裡的走法，越粗代表後面的理論越多。',
      style: TextStyle(
        color: Palette.ivory.withValues(alpha: 0.85),
        height: 1.5,
      ),
    ),
  );

  Widget _headerCard(BuildContext context, BookNode node, OpeningInfo? o) {
    final entry = node.name;
    final t = Theme.of(context).textTheme;
    final leftBook = !location.inBook;
    // Named lines on the way here, for the breadcrumb.
    final crumbs = <BookNode>[
      for (final n in node.path)
        if (n.entry != null) n,
    ];
    return Container(
      decoration: BoxDecoration(
        color: Palette.slate,
        borderRadius: BorderRadius.circular(14),
        border: Border(
          left: BorderSide(
            color: o == null ? Palette.line : sideColor(o.side),
            width: 4,
          ),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  o?.zh ?? entry?.family ?? '開局',
                  style: t.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: Palette.ivory,
                  ),
                ),
              ),
              if (location.transposed)
                const Tooltip(
                  message: '用不同的走法順序走到了開局庫裡的局面',
                  child: Tag('轉位', color: Palette.brass),
                ),
              if (leftBook) const Tag('已離開開局庫', color: Palette.loss),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (entry != null) entry.eco,
              o?.en ?? entry?.family ?? '',
            ].where((s) => s.isNotEmpty).join(' · '),
            style: const TextStyle(color: Palette.muted, fontSize: 13),
          ),
          if (entry != null && entry.name.contains(':')) ...[
            const SizedBox(height: 8),
            Text(
              variationPart(entry.name),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
                color: bookBlue,
              ),
            ),
          ],
          if (o != null) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: openingTagChips(o)),
            const SizedBox(height: 10),
            Text(o.idea, style: const TextStyle(height: 1.55)),
          ],
          if (crumbs.length > 1) ...[
            const SizedBox(height: 12),
            const Text(
              '一路經過的變例',
              style: TextStyle(color: Palette.muted, fontSize: 12),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 0; i < crumbs.length; i++) ...[
                  if (i > 0)
                    const Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: Palette.muted,
                    ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      variationPart(crumbs[i].entry!.name),
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => onGoTo(crumbs[i].sans),
                  ),
                ],
              ],
            ),
          ],
          if (leftBook) ...[
            const SizedBox(height: 12),
            Text(
              location.bookPlies == 0
                  ? '第一步就已經不在開局庫裡了。'
                  : '在第 ${(location.bookPlies + 1) ~/ 2} 步之後離開了開局庫，之後的走法沒有名稱。',
              style: const TextStyle(color: Palette.muted, height: 1.5),
            ),
            if (location.bookPlies > 0 && boardPlies > location.bookPlies)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  onPressed: () => onGoTo(node.sans),
                  icon: const Icon(Icons.undo, size: 18),
                  label: const Text('回到最後的開局局面'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _nextMoves(BuildContext context, BookNode node) {
    final kids = node.sortedChildren;
    if (kids.isEmpty) {
      return const Panel(
        title: '下一步',
        accent: bookBlue,
        child: Text(
          '開局庫到這裡結束了，接下來就進入中局。可以打開引擎看看局面評估。',
          style: TextStyle(color: Palette.muted, height: 1.5),
        ),
      );
    }
    final total = kids.fold<int>(0, (a, k) => a + k.lines);
    final shown = kids.take(8).toList();
    return ValueListenableBuilder(
      valueListenable: treeView,
      builder: (context, tree, _) => Panel(
        title: '下一步 · ${kids.length} 種走法',
        accent: bookBlue,
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
        trailing: SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(
              value: true,
              icon: Icon(Icons.account_tree_outlined, size: 16),
              label: Text('開局樹'),
              tooltip: '從目前局面展開的主要分支；線越粗，後面的變例越多',
            ),
            ButtonSegment(
              value: false,
              icon: Icon(Icons.view_list_outlined, size: 16),
              label: Text('清單'),
            ),
          ],
          selected: {tree},
          onSelectionChanged: (v) => treeView.value = v.first,
        ),
        child: tree
            ? BranchMap(node: node, onTap: onPlayLine)
            : _moveList(kids, shown, total),
      ),
    );
  }

  Widget _moveList(List<BookNode> kids, List<BookNode> shown, int total) {
    return Column(
      children: [
        for (final k in shown)
          _MoveRow(
            node: k,
            share: total == 0 ? 0 : k.lines / total,
            onTap: () => onPlayLine([k.san]),
          ),
        if (kids.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final k in kids.skip(shown.length))
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(movesLabel([k])),
                    onPressed: () => onPlayLine([k.san]),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Tree or list for the next moves; remembered while the app runs.
final treeView = ValueNotifier(true);

class _MoveRow extends StatelessWidget {
  const _MoveRow({
    required this.node,
    required this.share,
    required this.onTap,
  });
  final BookNode node;
  final double share;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chain = chainFrom(node, max: 1);
    final name = node.entry ?? chainName(chain);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 74,
              child: Text(
                movesLabel([node]),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name == null ? '—' : variationPart(name.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: node.entry != null ? Palette.ivory : Palette.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: share.clamp(0.02, 1.0),
                      minHeight: 5,
                      backgroundColor: Palette.line.withValues(alpha: 0.5),
                      color: bookBlue,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 52,
              child: Text(
                '${node.lines} 變例',
                textAlign: TextAlign.right,
                style: const TextStyle(color: Palette.muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Branch map: the next few levels of the book drawn as a sideways tree.

class _Seg {
  _Seg(this.nodes, this.parent);
  final List<BookNode> nodes;
  final _Seg? parent;
  final kids = <_Seg>[];
  int depth = 0;
  double row = 0;

  /// Hidden siblings beyond the ones shown.
  int more = 0;

  BookNode get end => nodes.last;

  /// Moves from the map's root to the end of this segment.
  List<String> get sans {
    final out = <String>[];
    for (_Seg? s = this; s != null; s = s.parent) {
      out.insertAll(0, [for (final n in s.nodes) n.san]);
    }
    return out;
  }
}

/// A sideways tree of the main branches from [node]: up to three levels,
/// straight runs of moves merged into one box, line width by theory.
class BranchMap extends StatelessWidget {
  const BranchMap({super.key, required this.node, required this.onTap});

  final BookNode node;
  final void Function(List<String> sans) onTap;

  static const _limits = [5, 2, 1];
  static const _nodeW = 156.0;
  static const _nodeH = 46.0;
  static const _pitch = 54.0;
  static const _rootW = 46.0;
  static const _gap = 26.0;

  List<_Seg> _build(BookNode from, _Seg? parent, int depth) {
    final kids = from.sortedChildren;
    final take = kids.take(_limits[depth]).toList();
    final out = <_Seg>[];
    for (final k in take) {
      final s = _Seg(chainFrom(k), parent)..depth = depth;
      if (depth + 1 < _limits.length) {
        s.kids.addAll(_build(s.end, s, depth + 1));
      }
      out.add(s);
    }
    if (out.isNotEmpty) out.last.more = kids.length - take.length;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final top = _build(node, null, 0);
    // Rows: leaves one after another, parents centred on their children.
    var next = 0.0;
    final all = <_Seg>[];
    double place(_Seg s) {
      all.add(s);
      if (s.kids.isEmpty) {
        s.row = next;
        next += 1;
      } else {
        final rows = [for (final k in s.kids) place(k)];
        s.row = (rows.first + rows.last) / 2;
      }
      return s.row;
    }

    for (final s in top) {
      place(s);
    }
    final rows = math.max(next, 1.0);
    final height = rows * _pitch;
    final depthMax = all.fold<int>(0, (a, s) => math.max(a, s.depth));
    final width = _rootW + (depthMax + 1) * (_gap + _nodeW);
    final rootRow = top.isEmpty ? 0.0 : (top.first.row + top.last.row) / 2;

    double x(int depth) => _rootW + _gap + depth * (_nodeW + _gap);
    double y(double row) => row * _pitch + (_pitch - _nodeH) / 2;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _EdgePainter(
                  top: top,
                  rootRow: rootRow,
                  rootLines: node.lines,
                  x: x,
                  y: y,
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: y(rootRow),
              width: _rootW,
              height: _nodeH,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Palette.brass,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  '目前',
                  style: TextStyle(
                    color: Palette.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            for (final s in all)
              Positioned(
                left: x(s.depth),
                top: y(s.row),
                width: _nodeW,
                height: _nodeH,
                child: _SegBox(
                  seg: s,
                  main: s.parent == null
                      ? s == top.first
                      : s == s.parent!.kids.first,
                  onTap: () => onTap(s.sans),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SegBox extends StatelessWidget {
  const _SegBox({required this.seg, required this.main, required this.onTap});
  final _Seg seg;
  final bool main;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final named = seg.end.entry;
    final name = named ?? seg.end.name;
    return Tooltip(
      waitDuration: const Duration(milliseconds: 400),
      message: [
        movesLabel(seg.nodes),
        if (name != null) name.name,
        '之後還有 ${seg.end.lines} 個變例',
        if (seg.more > 0) '（這一層另有 ${seg.more} 種較少見的走法）',
      ].join('\n'),
      child: Material(
        color: main ? Palette.raised : Palette.ink,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: main ? bookBlue.withValues(alpha: 0.7) : Palette.line,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        movesLabel(seg.nodes),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Text(
                      '${seg.end.lines}',
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                if (name != null)
                  Text(
                    variationPart(name.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: named != null ? bookBlue : Palette.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({
    required this.top,
    required this.rootRow,
    required this.rootLines,
    required this.x,
    required this.y,
  });

  final List<_Seg> top;
  final double rootRow;
  final int rootLines;
  final double Function(int depth) x;
  final double Function(double row) y;

  static const _h = BranchMap._nodeH;

  @override
  void paint(Canvas canvas, Size size) {
    void edge(Offset a, Offset b, double share, bool main) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.5 + 5 * share
        ..color = main
            ? bookBlue.withValues(alpha: 0.85)
            : Palette.line.withValues(alpha: 0.9);
      final mid = (a.dx + b.dx) / 2;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
      canvas.drawPath(path, p);
    }

    void draw(List<_Seg> segs, Offset from, int parentLines) {
      for (var i = 0; i < segs.length; i++) {
        final s = segs[i];
        final to = Offset(x(s.depth), y(s.row) + _h / 2);
        final share = parentLines == 0 ? 0.0 : s.end.lines / parentLines;
        edge(from, to, share.clamp(0.0, 1.0), i == 0);
        draw(
          s.kids,
          Offset(x(s.depth) + BranchMap._nodeW, y(s.row) + _h / 2),
          s.end.lines,
        );
      }
    }

    draw(top, Offset(BranchMap._rootW, y(rootRow) + _h / 2), rootLines);
  }

  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
