import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/openings/categories.dart';
import '../../core/openings/eco_db.dart';
import '../../core/openings/opening_tree.dart';
import '../../core/openings/repertoire.dart';
import 'drill_page.dart';
import 'explorer_page.dart';
import 'tree_view.dart';

class OpeningsPage extends StatelessWidget {
  const OpeningsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('開局'),
          actions: [
            IconButton(
              tooltip: '從頭探索開局樹',
              icon: const Icon(Icons.account_tree_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OpeningExplorerPage(),
                ),
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: '開局庫'),
              Tab(text: '我的課程'),
              Tab(text: '我的開局統計'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_LibraryTab(), _RepertoireTab(), _PersonalTab()],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Library

class _LibraryTab extends StatefulWidget {
  const _LibraryTab();
  @override
  State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab> {
  final _selected = <OpeningCategory>{};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<AppState>().eco;
    if (eco == null) return const Center(child: CircularProgressIndicator());

    var entries = eco.entries;
    if (_query.isNotEmpty) entries = eco.search(_query);
    if (_selected.isNotEmpty) {
      entries = [
        for (final e in entries)
          if (_selected.every(e.categories.contains)) e,
      ];
    }
    // Group by family, keep the shortest line of each family as its entry point.
    final families = <String, List<OpeningEntry>>{};
    for (final e in entries) {
      families.putIfAbsent(e.family, () => []).add(e);
    }
    final names = families.keys.toList()..sort();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '搜尋開局名稱或 ECO（例如 Sicilian、C50）',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v.trim()),
          ),
        ),
        SizedBox(
          height: 132,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              for (final g in CategoryGroup.values)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 64,
                          child: Text(
                            g.label,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                        for (final c in OpeningCategory.values.where(
                          (c) => c.group == g,
                        ))
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Tooltip(
                              message: c.description,
                              child: FilterChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(c.label),
                                selected: _selected.contains(c),
                                onSelected: (v) => setState(
                                  () => v
                                      ? _selected.add(c)
                                      : _selected.remove(c),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Text(
                '${names.length} 個開局家族、${entries.length} 條變化',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const Spacer(),
              Text(
                '資料：lichess-org/chess-openings (CC0)',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: names.length,
            itemBuilder: (context, i) {
              final list = families[names[i]]!
                ..sort((a, b) => a.sans.length.compareTo(b.sans.length));
              final root = list.first;
              return ExpansionTile(
                title: Text(names[i]),
                subtitle: Text(
                  '${root.eco} · ${formatLine(root.sans)} · ${list.length} 條變化',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                children: [
                  for (final e in list.take(60))
                    ListTile(
                      dense: true,
                      title: Text(
                        e.name.contains(':')
                            ? e.name.split(':').skip(1).join(':').trim()
                            : e.name,
                      ),
                      subtitle: Text(
                        '${e.eco} · ${e.line}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => OpeningExplorerPage(
                            initialSans: e.sans,
                            title: e.name,
                          ),
                        ),
                      ),
                    ),
                  if (list.length > 60)
                    const ListTile(dense: true, title: Text('…更多變化請用開局樹瀏覽')),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Repertoire

class _RepertoireTab extends StatefulWidget {
  const _RepertoireTab();
  @override
  State<_RepertoireTab> createState() => _RepertoireTabState();
}

class _RepertoireTabState extends State<_RepertoireTab> {
  String? _tag;
  bool _treeMode = false;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final now = DateTime.now();
    final lines = [
      for (final l in app.repertoire)
        if (_tag == null || l.tags.contains(_tag)) l,
    ];
    final due = lines.where((l) => l.isDue(now)).toList();

    if (app.repertoire.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('還沒有自己的開局課程', style: TextStyle(fontSize: 18)),
              const SizedBox(height: 8),
              const Text(
                '在開局庫或開局樹裡按書籤圖示，就能把變化加進來；\n'
                '也可以自己在棋盤上走出自創開局或棄兵，加上標籤組成課程。',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OpeningExplorerPage(title: '建立自創開局'),
                  ),
                ),
                icon: const Icon(Icons.add),
                label: const Text('新增一條變化'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('全部'),
                selected: _tag == null,
                onSelected: (_) => setState(() => _tag = null),
              ),
              for (final t in app.allTags)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: ChoiceChip(
                    label: Text(t),
                    selected: _tag == t,
                    onSelected: (_) => setState(() => _tag = t),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: due.isEmpty
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DrillPage(lines: due),
                        ),
                      ),
                icon: const Icon(Icons.school),
                label: Text('複習到期 ${due.length} 條'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: lines.isEmpty
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DrillPage(lines: lines),
                        ),
                      ),
                child: const Text('全部練習'),
              ),
              const Spacer(),
              IconButton(
                tooltip: _treeMode ? '清單' : '樹狀圖',
                icon: Icon(_treeMode ? Icons.list : Icons.account_tree),
                onPressed: () => setState(() => _treeMode = !_treeMode),
              ),
              IconButton(
                tooltip: '新增變化',
                icon: const Icon(Icons.add),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OpeningExplorerPage(title: '建立自創開局'),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _treeMode
              ? OpeningTreeView(
                  root: buildTree([
                    for (final l in lines)
                      (sans: l.sans, result: null, label: l.name),
                  ]),
                  initiallyExpandedDepth: 6,
                  onSelect: (n) => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => OpeningExplorerPage(initialSans: n.path),
                    ),
                  ),
                )
              : ListView(children: [for (final l in lines) _LineTile(line: l)]),
        ),
      ],
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({required this.line});
  final RepertoireLine line;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final dueIn = line.due.difference(DateTime.now());
    return ListTile(
      leading: Icon(
        line.isCustom ? Icons.auto_awesome : Icons.bookmark,
        color: line.side.name == 'white' ? Colors.grey : Colors.black,
      ),
      title: Text(line.name),
      subtitle: Text(
        '${formatLine(line.sans)}\n'
        '${line.tags.join('、')}${line.tags.isEmpty ? '' : ' · '}'
        '${dueIn.isNegative ? '待複習' : '${dueIn.inDays} 天後複習'}',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              OpeningExplorerPage(initialSans: line.sans, title: line.name),
        ),
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'drill') {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => DrillPage(lines: [line])),
            );
          } else if (v == 'delete') {
            app.deleteLine(line.id);
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'drill', child: Text('練習這條')),
          PopupMenuItem(value: 'delete', child: Text('刪除')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Personal

class _PersonalTab extends StatefulWidget {
  const _PersonalTab();
  @override
  State<_PersonalTab> createState() => _PersonalTabState();
}

class _PersonalTabState extends State<_PersonalTab> {
  bool _white = true;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.games.isEmpty) {
      return const Center(child: Text('先到「對局」匯入 chess.com 對局，這裡就會出現你的開局樹與勝率'));
    }
    final tree = app.personalTree(asWhite: _white);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('我執白')),
              ButtonSegment(value: false, label: Text('我執黑')),
            ],
            selected: {_white},
            onSelectionChanged: (s) => setState(() => _white = s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Text(
                '${tree.games} 盤 · 得分率 ${(tree.score * 100).toStringAsFixed(0)}%',
              ),
              const Spacer(),
              const Text('綠＝勝 灰＝和 紅＝負', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
        Expanded(
          child: OpeningTreeView(
            key: ValueKey(_white),
            root: tree,
            initiallyExpandedDepth: 3,
            onSelect: (n) => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => OpeningExplorerPage(initialSans: n.path),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
