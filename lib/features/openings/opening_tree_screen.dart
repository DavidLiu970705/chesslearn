import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/openings/explorer_client.dart';
import '../../core/openings/opening_tree.dart';
import '../../core/openings/repertoire.dart';
import '../../ui/branch_tree.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../analysis/analysis_page.dart';
import '../board/board_view.dart';
import 'drill_page.dart';

/// Branch diagram on the left, position panel on the right.
///
/// Hovering a node (desktop) previews its position on the board; tapping
/// selects it. Moves played on the board walk the tree too.
class OpeningTreeScreen extends StatefulWidget {
  const OpeningTreeScreen({
    super.key,
    required this.root,
    this.initialPath = const [],
    this.orientation = Side.white,
    this.sidebarTop,
    this.colorOf,
    this.badgeOf,
    this.expandDepth = 2,
    this.courseTag,
  });

  final TreeNode root;
  final List<String> initialPath;
  final Side orientation;

  /// Extra widget above the board (e.g. the opening chips of the explorer).
  final Widget Function(void Function(List<String> path) jump)? sidebarTop;
  final Color Function(TreeNode)? colorOf;
  final String? Function(TreeNode)? badgeOf;
  final int expandDepth;

  /// Tag added to lines saved from here (a course name).
  final String? courseTag;

  @override
  State<OpeningTreeScreen> createState() => _OpeningTreeScreenState();
}

class _OpeningTreeScreenState extends State<OpeningTreeScreen> {
  late TreeNode _selected;
  TreeNode? _hover;
  List<String> _offTree = []; // moves played on the board beyond the tree
  late Side _orientation = widget.orientation;
  ExplorerDb _db = ExplorerDb.lichess;

  @override
  void initState() {
    super.initState();
    _selected = widget.root.find(widget.initialPath) ?? widget.root;
  }

  @override
  void didUpdateWidget(covariant OpeningTreeScreen old) {
    super.didUpdateWidget(old);
    if (old.root != widget.root) {
      _selected = widget.root.find(widget.initialPath) ?? widget.root;
      _offTree = [];
    }
  }

  List<String> get _path => [..._selected.path, ..._offTree];

  void _jump(List<String> path) {
    final n = widget.root.find(path);
    setState(() {
      if (n != null) {
        _selected = n;
        _offTree = [];
      }
    });
  }

  void _onBoardMove(Move m) {
    final moves = replaySan(_path);
    final pos = moves.isEmpty ? Chess.initial : moves.last.after;
    final san = pos.makeSan(m).$2;
    setState(() {
      final child = _offTree.isEmpty ? _selected.children[san] : null;
      if (child != null) {
        _selected = child;
      } else {
        _offTree = [..._offTree, san];
      }
    });
  }

  void _back() {
    setState(() {
      if (_offTree.isNotEmpty) {
        _offTree = _offTree.sublist(0, _offTree.length - 1);
      } else if (_selected.parent != null) {
        _selected = _selected.parent!;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 900;
    final tree = BranchTree(
      root: widget.root,
      selected: _selected,
      expandDepth: widget.expandDepth,
      colorOf: widget.colorOf,
      badgeOf: widget.badgeOf,
      onSelect: (n) => setState(() {
        _selected = n;
        _offTree = [];
      }),
      onHover: (n) => setState(() => _hover = n),
    );
    final side = _SidePanel(
      path: _path,
      hoverPath: _hover?.path,
      orientation: _orientation,
      db: _db,
      courseTag: widget.courseTag,
      top: widget.sidebarTop?.call(_jump),
      onDb: (d) => setState(() => _db = d),
      onFlip: () => setState(() => _orientation = _orientation.opposite),
      onBack: _back,
      onMove: _onBoardMove,
      onPlaySan: (san) {
        final child = _offTree.isEmpty ? _selected.children[san] : null;
        setState(() {
          if (child != null) {
            _selected = child;
          } else {
            _offTree = [..._offTree, san];
          }
        });
      },
      onJumpPly: (i) {
        final p = _path.take(i).toList();
        final n = widget.root.find(p);
        setState(() {
          if (n != null) {
            _selected = n;
            _offTree = [];
          } else {
            _offTree = p.sublist(_selected.path.length);
          }
        });
      },
    );
    if (wide) {
      return Row(
        children: [
          Expanded(child: ClipRect(child: tree)),
          const VerticalDivider(width: 1),
          SizedBox(width: 400, child: side),
        ],
      );
    }
    return Column(
      children: [
        Expanded(flex: 4, child: ClipRect(child: tree)),
        const Divider(height: 1),
        Expanded(flex: 6, child: side),
      ],
    );
  }
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.path,
    required this.hoverPath,
    required this.orientation,
    required this.db,
    required this.onDb,
    required this.onFlip,
    required this.onBack,
    required this.onMove,
    required this.onPlaySan,
    required this.onJumpPly,
    this.top,
    this.courseTag,
  });

  final List<String> path;
  final List<String>? hoverPath;
  final Side orientation;
  final ExplorerDb db;
  final Widget? top;
  final String? courseTag;
  final void Function(ExplorerDb) onDb;
  final VoidCallback onFlip, onBack;
  final void Function(Move) onMove;
  final void Function(String) onPlaySan;
  final void Function(int ply) onJumpPly;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final previewing =
        hoverPath != null && hoverPath!.join(' ') != path.join(' ');
    final shown = previewing ? hoverPath! : path;
    final moves = replaySan(shown);
    final pos = moves.isEmpty ? Chess.initial : moves.last.after;
    final named = app.eco?.identify(moves).opening;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ?top,
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    named?.name ?? 'Starting position',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (named != null)
                    Text(
                      named.eco,
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            if (previewing) const Tag('預覽', color: Palette.brass),
            IconButton(
              tooltip: '上一步',
              onPressed: onBack,
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: '翻轉棋盤',
              onPressed: onFlip,
              icon: const Icon(Icons.swap_vert),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 1,
          child: BoardView(
            position: pos,
            orientation: orientation,
            interactive: !previewing,
            lastMove: moves.isEmpty ? null : Move.parse(moves.last.uci),
            onMove: onMove,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 2,
          runSpacing: 2,
          children: [
            for (var i = 0; i < path.length; i++)
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => onJumpPly(i + 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    formatLine([path[i]], startPly: i + 1),
                    style: TextStyle(
                      color: i == path.length - 1
                          ? Palette.brass
                          : Palette.ivory,
                      fontWeight: i == path.length - 1
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: path.isEmpty ? null : () => _save(context, path),
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('加入我的開局庫'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: '用引擎分析',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AnalysisPage(initialSans: path),
                ),
              ),
              icon: const Icon(Icons.memory),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Panel(
          title: 'Move statistics',
          padding: const EdgeInsets.all(12),
          trailing: SegmentedButton<ExplorerDb>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: ExplorerDb.lichess, label: Text('Online')),
              ButtonSegment(value: ExplorerDb.masters, label: Text('Masters')),
            ],
            selected: {db},
            onSelectionChanged: (s) => onDb(s.first),
          ),
          child: _ExplorerMoves(
            fen: pos.fen,
            db: db,
            ply: shown.length,
            onPlay: onPlaySan,
          ),
        ),
        const SizedBox(height: 12),
        _MyResults(path: shown, onPlay: onPlaySan),
      ],
    );
  }

  Future<void> _save(BuildContext context, List<String> sans) async {
    final app = context.read<AppState>();
    final name = TextEditingController(
      text: app.eco?.identify(replaySan(sans)).opening?.name ?? 'My line',
    );
    var side = orientation;
    final tags = <String>{?courseTag};
    var custom = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Palette.slate,
          title: const Text('加入我的開局庫'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatLine(sans),
                    style: const TextStyle(color: Palette.muted),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: '名稱'),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<Side>(
                    segments: const [
                      ButtonSegment(value: Side.white, label: Text('我執白')),
                      ButtonSegment(value: Side.black, label: Text('我執黑')),
                    ],
                    selected: {side},
                    onSelectionChanged: (s) => setD(() => side = s.first),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: custom,
                    title: const Text('這是我自創的開局或棄兵'),
                    onChanged: (v) => setD(() => custom = v ?? false),
                  ),
                  TagPicker(
                    selected: tags,
                    suggestions: app.allTags,
                    onChanged: (_) => setD(() {}),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('儲存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await app.upsertLine(
      RepertoireLine(
        id: 'line-${DateTime.now().microsecondsSinceEpoch}',
        name: name.text.trim().isEmpty ? 'My line' : name.text.trim(),
        side: side,
        sans: [...sans],
        tags: tags,
        isCustom: custom,
      ),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('已加入開局庫'),
          action: SnackBarAction(
            label: '馬上練習',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DrillPage(lines: [app.repertoire.last]),
              ),
            ),
          ),
        ),
      );
    }
  }
}

class _ExplorerMoves extends StatelessWidget {
  const _ExplorerMoves({
    required this.fen,
    required this.db,
    required this.ply,
    required this.onPlay,
  });
  final String fen;
  final ExplorerDb db;
  final int ply;
  final void Function(String) onPlay;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return FutureBuilder<ExplorerResult>(
      key: ValueKey('$db|$fen'),
      future: app.explorer.query(fen, db: db),
      builder: (context, snap) {
        if (snap.hasError) {
          return Text(
            '${snap.error}',
            style: const TextStyle(color: Palette.muted),
          );
        }
        if (!snap.hasData) return const LinearProgressIndicator();
        final r = snap.data!;
        if (r.moves.isEmpty) {
          return const Text(
            '資料庫裡沒有這個局面',
            style: TextStyle(color: Palette.muted),
          );
        }
        return Column(
          children: [
            for (final m in r.moves.take(8))
              InkWell(
                onTap: () => onPlay(m.san),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 64,
                        child: Text(
                          formatLine([m.san], startPly: ply + 1),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Text(
                          '${(r.frequency(m) * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(color: Palette.muted),
                        ),
                      ),
                      Expanded(
                        child: WdlBar(
                          w: m.white,
                          d: m.draws,
                          l: m.black,
                          colors: WdlBar.boardColors,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${r.total} games',
                style: const TextStyle(color: Palette.muted, fontSize: 11),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MyResults extends StatelessWidget {
  const _MyResults({required this.path, required this.onPlay});
  final List<String> path;
  final void Function(String) onPlay;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final rows = <Widget>[];
    for (final (label, white) in [('執白', true), ('執黑', false)]) {
      final n = app.personalTree(asWhite: white).find(path);
      if (n == null || n.games == 0) continue;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(width: 44, child: Text(label)),
              SizedBox(
                width: 56,
                child: Text(
                  '${n.games} 盤',
                  style: const TextStyle(color: Palette.muted),
                ),
              ),
              Expanded(
                child: WdlBar(w: n.wins, d: n.draws, l: n.losses),
              ),
            ],
          ),
        ),
      );
      for (final c in n.sortedChildren.take(4)) {
        rows.add(
          InkWell(
            onTap: () => onPlay(c.san),
            child: Padding(
              padding: const EdgeInsets.only(left: 44, bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(formatLine([c.san], startPly: path.length + 1)),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${c.games}',
                      style: const TextStyle(color: Palette.muted),
                    ),
                  ),
                  Expanded(
                    child: WdlBar(
                      w: c.wins,
                      d: c.draws,
                      l: c.losses,
                      height: 10,
                      showPercent: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Panel(
      title: '我在這個局面的戰績',
      padding: const EdgeInsets.all(12),
      child: Column(children: rows),
    );
  }
}

/// Chips for choosing tags (built-in categories or the user's own courses).
class TagPicker extends StatefulWidget {
  const TagPicker({
    super.key,
    required this.selected,
    required this.suggestions,
    required this.onChanged,
  });
  final Set<String> selected;
  final Set<String> suggestions;
  final void Function(Set<String>) onChanged;

  @override
  State<TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<TagPicker> {
  final _ctrl = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final all = {...widget.suggestions, ...widget.selected};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('課程標籤', style: TextStyle(color: Palette.muted)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final t in all)
              FilterChip(
                label: Text(t),
                selected: widget.selected.contains(t),
                onSelected: (v) {
                  setState(
                    () =>
                        v ? widget.selected.add(t) : widget.selected.remove(t),
                  );
                  widget.onChanged(widget.selected);
                },
              ),
          ],
        ),
        TextField(
          controller: _ctrl,
          decoration: const InputDecoration(hintText: '新增標籤，例如「對付 Sicilian」'),
          onSubmitted: (v) {
            if (v.trim().isEmpty) return;
            setState(() => widget.selected.add(v.trim()));
            widget.onChanged(widget.selected);
            _ctrl.clear();
          },
        ),
      ],
    );
  }
}
