import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/openings/explorer_client.dart';
import '../../core/openings/opening_tree.dart';
import '../../core/openings/repertoire.dart';
import '../analysis/analysis_page.dart';
import '../board/board_view.dart';
import 'tree_view.dart';

/// Walk through an opening move by move: theory continuations, Lichess
/// statistics (how often each move is played, results), your own results and
/// your saved lines — all for the position on the board.
class OpeningExplorerPage extends StatefulWidget {
  const OpeningExplorerPage({
    super.key,
    this.initialSans = const [],
    this.title,
  });
  final List<String> initialSans;
  final String? title;

  @override
  State<OpeningExplorerPage> createState() => _OpeningExplorerPageState();
}

class _OpeningExplorerPageState extends State<OpeningExplorerPage> {
  late List<String> _sans = [...widget.initialSans];
  ExplorerDb _db = ExplorerDb.lichess;
  Side _orientation = Side.white;

  List<ReplayedMove> get _moves => replaySan(_sans);
  Position get _pos => _sans.isEmpty ? Chess.initial : _moves.last.after;

  void _play(String san) => setState(() => _sans = [..._sans, san]);

  void _onBoardMove(Move m) => _play(_pos.makeSan(m).$2);

  Future<void> _save() async {
    final app = context.read<AppState>();
    final name = TextEditingController(
      text: app.eco?.identify(_moves).opening?.name ?? '自訂開局',
    );
    var side = _orientation;
    final tags = <String>{};
    var custom = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('加入我的開局庫'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(formatLine(_sans)),
                const SizedBox(height: 8),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: '名稱'),
                ),
                const SizedBox(height: 8),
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
                  title: const Text('這是我自創的開局／棄兵'),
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
        id: 'line-${DateTime.now().millisecondsSinceEpoch}',
        name: name.text.trim().isEmpty ? '自訂開局' : name.text.trim(),
        side: side,
        sans: [..._sans],
        tags: tags,
        isCustom: custom,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已加入開局庫')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final moves = _moves;
    final named = app.eco?.identify(moves).opening;
    final ecoNode = app.ecoTree?.find(_sans);
    final myWhite = app.personalTree(asWhite: true).find(_sans);
    final myBlack = app.personalTree(asWhite: false).find(_sans);
    final myLines = [
      for (final l in app.repertoire)
        if (l.sans.length >= _sans.length && _listStartsWith(l.sans, _sans)) l,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? '開局樹'),
        actions: [
          IconButton(
            tooltip: '翻轉',
            icon: const Icon(Icons.swap_vert),
            onPressed: () =>
                setState(() => _orientation = _orientation.opposite),
          ),
          IconButton(
            tooltip: '用引擎分析',
            icon: const Icon(Icons.memory),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AnalysisPage(initialSans: _sans),
              ),
            ),
          ),
          IconButton(
            tooltip: '加入我的開局庫',
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: _save,
          ),
        ],
      ),
      body: splitLayout(
        board: BoardView(
          position: _pos,
          orientation: _orientation,
          lastMove: moves.isEmpty ? null : Move.parse(moves.last.uci),
          onMove: _onBoardMove,
        ),
        side: ListView(
          padding: const EdgeInsets.all(8),
          children: [
            // Breadcrumb
            Wrap(
              spacing: 2,
              children: [
                ActionChip(
                  label: const Text('起始'),
                  onPressed: () => setState(() => _sans = []),
                ),
                for (var i = 0; i < _sans.length; i++)
                  ActionChip(
                    label: Text(formatLine([_sans[i]], startPly: i + 1)),
                    onPressed: () =>
                        setState(() => _sans = _sans.take(i + 1).toList()),
                  ),
              ],
            ),
            if (named != null)
              ListTile(
                dense: true,
                title: Text(named.name),
                subtitle: Text(
                  '${named.eco} · ${named.categories.map((c) => c.label).join('、')}',
                ),
              ),
            if (ecoNode != null && ecoNode.children.isNotEmpty)
              _Section(
                title: '理論延續（${ecoNode.children.length}）',
                children: [
                  for (final c
                      in ecoNode.children.values.toList()
                        ..sort((a, b) => b.size.compareTo(a.size)))
                    ListTile(
                      dense: true,
                      title: Text(
                        formatLine([c.san], startPly: _sans.length + 1),
                      ),
                      subtitle: Text(
                        _bestLabel(c),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: c.size > 1 ? Text('${c.size - 1} 條後續') : null,
                      onTap: () => _play(c.san),
                    ),
                ],
              ),
            _Section(
              title: 'Lichess 統計',
              trailing: SegmentedButton<ExplorerDb>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ExplorerDb.lichess, label: Text('線上')),
                  ButtonSegment(value: ExplorerDb.masters, label: Text('大師')),
                ],
                selected: {_db},
                onSelectionChanged: (s) => setState(() => _db = s.first),
              ),
              children: [
                _ExplorerMoves(
                  fen: _pos.fen,
                  db: _db,
                  ply: _sans.length,
                  onPlay: _play,
                ),
              ],
            ),
            for (final (label, node) in [
              ('我執白的對局', myWhite),
              ('我執黑的對局', myBlack),
            ])
              if (node != null && node.children.isNotEmpty)
                _Section(
                  title: label,
                  children: [
                    for (final c in node.sortedChildren.take(8))
                      InkWell(
                        onTap: () => _play(c.san),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: 8,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 72,
                                child: Text(
                                  formatLine([
                                    c.san,
                                  ], startPly: _sans.length + 1),
                                ),
                              ),
                              SizedBox(width: 48, child: Text('${c.games} 盤')),
                              Expanded(
                                child: WdlBar(
                                  w: c.wins,
                                  d: c.draws,
                                  l: c.losses,
                                  colors: const [
                                    Colors.green,
                                    Colors.grey,
                                    Colors.redAccent,
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
            if (myLines.isNotEmpty)
              _Section(
                title: '我的開局庫',
                children: [
                  for (final l in myLines)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        l.isCustom ? Icons.auto_awesome : Icons.bookmark,
                      ),
                      title: Text(l.name),
                      subtitle: Text(
                        formatLine(l.sans),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: l.sans.length > _sans.length
                          ? () => _play(l.sans[_sans.length])
                          : null,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// The shortest name in the subtree (usually the variation's own name).
  String _bestLabel(TreeNode n) {
    if (n.labels.isNotEmpty) return n.labels.first;
    final q = [...n.children.values];
    while (q.isNotEmpty) {
      final x = q.removeAt(0);
      if (x.labels.isNotEmpty) return x.labels.first;
      q.addAll(x.children.values);
    }
    return '';
  }
}

bool _listStartsWith(List<String> a, List<String> prefix) {
  for (var i = 0; i < prefix.length; i++) {
    if (a[i] != prefix[i]) return false;
  }
  return true;
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.trailing});
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    ),
  );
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
          return Padding(
            padding: const EdgeInsets.all(8),
            child: Text('${snap.error}'),
          );
        }
        if (!snap.hasData) return const LinearProgressIndicator();
        final r = snap.data!;
        if (r.moves.isEmpty) return const Text('資料庫中沒有這個局面');
        return Column(
          children: [
            const Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text('著法', style: TextStyle(fontSize: 12)),
                ),
                SizedBox(
                  width: 56,
                  child: Text('出現率', style: TextStyle(fontSize: 12)),
                ),
                Expanded(
                  child: Text('白勝 / 和 / 黑勝', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            for (final m in r.moves.take(10))
              InkWell(
                onTap: () => onPlay(m.san),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: Text(formatLine([m.san], startPly: ply + 1)),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(
                          '${(r.frequency(m) * 100).toStringAsFixed(1)}%',
                        ),
                      ),
                      Expanded(
                        child: WdlBar(w: m.white, d: m.draws, l: m.black),
                      ),
                    ],
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '共 ${r.total} 盤',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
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
        const Text('分類／課程標籤'),
        Wrap(
          spacing: 4,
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
          decoration: const InputDecoration(
            hintText: '新增標籤，例如「對付西西里」',
            isDense: true,
          ),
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
