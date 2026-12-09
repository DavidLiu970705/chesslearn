import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../core/openings/opening_tree.dart';
import 'theme.dart';

/// Colours for opening families on the dark canvas. Assigned by family name so
/// the same opening always gets the same colour.
const _familyColors = [
  Color(0xFF7FB26A), // sage green
  Color(0xFF5B8FE0), // cornflower
  Color(0xFFE07B55), // copper
  Color(0xFFB48AD8), // lilac
  Color(0xFFD2A84E), // brass
  Color(0xFF4FB6B0), // teal
  Color(0xFFD9605A), // brick
  Color(0xFF9DB4C9), // steel
  Color(0xFFC98FB0), // mauve
  Color(0xFF8FA34E), // olive
];

Color familyColor(String? family) {
  if (family == null || family.isEmpty) return Palette.muted;
  var h = 0;
  for (final c in family.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _familyColors[h % _familyColors.length];
}

/// The family name a node belongs to (its own label, or its nearest
/// labelled ancestor's).
String? familyOf(TreeNode n) {
  TreeNode? x = n;
  while (x != null) {
    if (x.labels.isNotEmpty) return x.labels.first.split(':').first.trim();
    x = x.parent;
  }
  return null;
}

/// Short label under a node: the part of the opening name after the colon.
String? variationLabel(TreeNode n) {
  if (n.labels.isEmpty) return null;
  final name = n.labels.reduce((a, b) => a.length <= b.length ? a : b);
  final parts = name.split(':');
  if (parts.length == 1) return name;
  final rest = parts.sublist(1).join(':').trim();
  final comma = rest.split(',');
  return comma.last.trim();
}

/// Horizontal, zoomable move tree: one pill per move, branches fanning out to
/// the right, coloured by opening family.
class BranchTree extends StatefulWidget {
  const BranchTree({
    super.key,
    required this.root,
    this.selected,
    this.onSelect,
    this.onHover,
    this.expandDepth = 2,
    this.colorOf,
    this.badgeOf,
    this.rootLabel = 'Start',
  });

  final TreeNode root;
  final TreeNode? selected;
  final void Function(TreeNode node)? onSelect;

  /// Called with the node under the mouse (null when leaving). Desktop only.
  final void Function(TreeNode? node)? onHover;
  final int expandDepth;
  final Color Function(TreeNode node)? colorOf;

  /// Optional small text at the right end of a pill (e.g. "62%").
  final String? Function(TreeNode node)? badgeOf;
  final String rootLabel;

  @override
  State<BranchTree> createState() => _BranchTreeState();
}

class _BranchTreeState extends State<BranchTree> {
  static const _w = 104.0, _h = 32.0, _col = 138.0, _row = 54.0, _pad = 40.0;

  final _expanded = <TreeNode>{};
  final _tc = TransformationController();
  Size _viewport = Size.zero;
  bool _placed = false;

  @override
  void initState() {
    super.initState();
    _expandTo(widget.root, widget.expandDepth);
    _expandPath(widget.selected);
  }

  @override
  void didUpdateWidget(covariant BranchTree old) {
    super.didUpdateWidget(old);
    if (old.root != widget.root) {
      _expanded.clear();
      _expandTo(widget.root, widget.expandDepth);
      _placed = false;
    }
    if (old.selected != widget.selected) _expandPath(widget.selected);
  }

  void _expandTo(TreeNode n, int depth) {
    if (depth <= 0) return;
    _expanded.add(n);
    // Auto-expand single-child chains so a line reads as a line.
    for (final c in n.children.values) {
      _expandTo(c, n.children.length == 1 ? depth : depth - 1);
    }
  }

  void _expandPath(TreeNode? n) {
    var x = n;
    while (x != null) {
      _expanded.add(x);
      x = x.parent;
    }
    if (n != null && n.children.length == 1) _expanded.add(n);
  }

  // ---- layout

  ({Map<TreeNode, Offset> pos, Size size}) _layout() {
    final pos = <TreeNode, Offset>{};
    var nextRow = 0;
    var maxDepth = 0;
    double place(TreeNode n, int depth) {
      maxDepth = math.max(maxDepth, depth);
      final kids = _expanded.contains(n) ? _ordered(n) : const <TreeNode>[];
      double y;
      if (kids.isEmpty) {
        y = nextRow++ * _row;
      } else {
        final ys = [for (final c in kids) place(c, depth + 1)];
        y = (ys.first + ys.last) / 2;
      }
      pos[n] = Offset(_pad + depth * _col, _pad + y);
      return y;
    }

    place(widget.root, 0);
    return (
      pos: pos,
      size: Size(
        _pad * 2 + maxDepth * _col + _w + 40,
        _pad * 2 + math.max(1, nextRow) * _row,
      ),
    );
  }

  List<TreeNode> _ordered(TreeNode n) {
    final kids = n.children.values.toList();
    // Most played first when stats exist, otherwise largest subtree first.
    kids.sort((a, b) {
      final g = b.games.compareTo(a.games);
      return g != 0 ? g : b.size.compareTo(a.size);
    });
    return kids;
  }

  Color _color(TreeNode n) =>
      widget.colorOf?.call(n) ?? familyColor(familyOf(n));

  void _zoom(double f) {
    final m = _tc.value.clone();
    final c = Offset(_viewport.width / 2, _viewport.height / 2);
    final scene = _tc.toScene(c);
    m.translateByDouble(scene.dx, scene.dy, 0, 1);
    m.scaleByDouble(f, f, 1, 1);
    m.translateByDouble(-scene.dx, -scene.dy, 0, 1);
    _tc.value = m;
  }

  void _centerOn(Offset p) {
    final s = _tc.value.getMaxScaleOnAxis();
    _tc.value = Matrix4.identity()
      ..translateByDouble(
        _viewport.width / 2 - (p.dx + _w / 2) * s,
        _viewport.height / 2 - (p.dy + _h / 2) * s,
        0,
        1,
      )
      ..scaleByDouble(s, s, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final layout = _layout();
    return LayoutBuilder(
      builder: (context, c) {
        _viewport = Size(c.maxWidth, c.maxHeight);
        if (!_placed) {
          _placed = true;
          final rootPos = layout.pos[widget.root]!;
          final target = layout.pos[widget.selected] ?? rootPos;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (widget.selected != null) {
              _centerOn(target);
            } else {
              _tc.value = Matrix4.identity()
                ..translateByDouble(
                  0,
                  c.maxHeight / 2 - rootPos.dy - _h / 2,
                  0,
                  1,
                );
            }
          });
        }
        return Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _tc,
                constrained: false,
                minScale: 0.25,
                maxScale: 2.5,
                boundaryMargin: const EdgeInsets.all(600),
                child: SizedBox(
                  width: layout.size.width,
                  height: layout.size.height,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _EdgePainter(
                            layout.pos,
                            _expanded,
                            _color,
                            widget.selected,
                          ),
                        ),
                      ),
                      for (final e in layout.pos.entries)
                        ..._node(e.key, e.value),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 12,
              child: _ZoomControls(
                onIn: () => _zoom(1.25),
                onOut: () => _zoom(0.8),
                onFocus: () {
                  final p =
                      layout.pos[widget.selected] ?? layout.pos[widget.root]!;
                  _centerOn(p);
                },
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _node(TreeNode n, Offset p) {
    final selected = widget.selected == n;
    final onPath = _isOnSelectedPath(n);
    final color = _color(n);
    final label = variationLabel(n);
    final hasKids = n.children.isNotEmpty;
    final open = _expanded.contains(n);
    final isRoot = n.parent == null;
    final badge = widget.badgeOf?.call(n);

    return [
      Positioned(
        left: p.dx,
        top: p.dy,
        width: _w,
        height: _h,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => widget.onHover?.call(n),
          onExit: (_) => widget.onHover?.call(null),
          child: GestureDetector(
            onTap: () {
              setState(() {
                if (!open) _expanded.add(n);
              });
              widget.onSelect?.call(n);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              decoration: BoxDecoration(
                color: selected
                    ? color.withValues(alpha: 0.32)
                    : Color.alphaBlend(
                        color.withValues(alpha: 0.14),
                        Palette.slate,
                      ),
                borderRadius: BorderRadius.circular(_h / 2),
                border: Border.all(
                  color: selected
                      ? Palette.ivory
                      : color.withValues(alpha: onPath ? 0.95 : 0.55),
                  width: selected ? 2 : 1.2,
                ),
                boxShadow: selected || onPath
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: 0.35),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
              padding: const EdgeInsets.only(left: 6, right: 2),
              child: Row(
                children: [
                  if (!isRoot) _PieceIcon(node: n),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      isRoot ? widget.rootLabel : n.san,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: const TextStyle(
                        color: Palette.ivory,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (badge != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: color,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (hasKids)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() {
                        open ? _collapse(n) : _expanded.add(n);
                      }),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: Icon(
                          open ? Icons.remove : Icons.add,
                          size: 14,
                          color: color,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (label != null)
        Positioned(
          left: p.dx - 14,
          top: p.dy + _h + 2,
          width: _w + 28,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Palette.muted, fontSize: 10.5),
          ),
        ),
    ];
  }

  void _collapse(TreeNode n) {
    void rec(TreeNode x) {
      _expanded.remove(x);
      x.children.values.forEach(rec);
    }

    rec(n);
  }

  bool _isOnSelectedPath(TreeNode n) {
    TreeNode? x = widget.selected;
    while (x != null) {
      if (x == n) return true;
      x = x.parent;
    }
    return false;
  }
}

class _PieceIcon extends StatelessWidget {
  const _PieceIcon({required this.node});
  final TreeNode node;

  @override
  Widget build(BuildContext context) {
    final white = node.depth.isOdd;
    final san = node.san;
    final role = san.startsWith('O-O')
        ? Role.king
        : switch (san[0]) {
            'K' => Role.king,
            'Q' => Role.queen,
            'R' => Role.rook,
            'B' => Role.bishop,
            'N' => Role.knight,
            _ => Role.pawn,
          };
    final kind = Piece(color: white ? Side.white : Side.black, role: role).kind;
    return Container(
      width: 22,
      height: 22,
      decoration: const BoxDecoration(
        color: Color(0x33EDE6D6),
        shape: BoxShape.circle,
      ),
      padding: const EdgeInsets.all(2),
      child: Image(image: PieceSet.cburnettAssets[kind]!),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.pos, this.expanded, this.colorOf, this.selected);

  final Map<TreeNode, Offset> pos;
  final Set<TreeNode> expanded;
  final Color Function(TreeNode) colorOf;
  final TreeNode? selected;

  static const _w = _BranchTreeState._w, _h = _BranchTreeState._h;

  @override
  void paint(Canvas canvas, Size size) {
    final onPath = <TreeNode>{};
    TreeNode? x = selected;
    while (x != null) {
      onPath.add(x);
      x = x.parent;
    }
    for (final e in pos.entries) {
      final parent = e.key.parent;
      if (parent == null) continue;
      final a = pos[parent];
      if (a == null) continue;
      final b = e.value;
      final from = Offset(a.dx + _w, a.dy + _h / 2);
      final to = Offset(b.dx, b.dy + _h / 2);
      final mid = (from.dx + to.dx) / 2;
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..cubicTo(mid, from.dy, mid, to.dy, to.dx, to.dy);
      final hot = onPath.contains(e.key);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hot ? 2.4 : 1.4
          ..color = colorOf(e.key).withValues(alpha: hot ? 0.95 : 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter old) => true;
}

class _ZoomControls extends StatelessWidget {
  const _ZoomControls({
    required this.onIn,
    required this.onOut,
    required this.onFocus,
  });
  final VoidCallback onIn, onOut, onFocus;

  @override
  Widget build(BuildContext context) {
    Widget b(IconData i, String tip, VoidCallback f) => IconButton(
      tooltip: tip,
      onPressed: f,
      icon: Icon(i, size: 18),
      style: IconButton.styleFrom(
        backgroundColor: Palette.slate,
        foregroundColor: Palette.ivory,
      ),
    );
    return Column(
      children: [
        b(Icons.add, '放大', onIn),
        const SizedBox(height: 6),
        b(Icons.remove, '縮小', onOut),
        const SizedBox(height: 6),
        b(Icons.center_focus_strong, '回到選取的著法', onFocus),
      ],
    );
  }
}
