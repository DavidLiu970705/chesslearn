import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/openings/eco_db.dart';
import '../../core/openings/opening_book.dart';
import '../../core/openings/opening_catalog.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../analysis/analysis_page.dart';
import 'opening_style.dart';

enum _Sort {
  popular('變例最多'),
  level('由淺到深'),
  name('名稱');

  const _Sort(this.label);
  final String label;
}

/// Filters of the library. Within a group any choice matches; across groups
/// all must match.
class _Filters {
  final sides = <Side>{};
  final firstMoves = <FirstMove>{};
  final structures = <Structure>{};
  final symmetries = <Symmetry>{};
  final styles = <Style>{};
  final risks = <Risk>{};
  final levels = <Level>{};
  final traits = <Trait>{};

  List<Set<Object>> get _all => [
    sides,
    firstMoves,
    structures,
    symmetries,
    styles,
    risks,
    levels,
    traits,
  ];

  int get count => _all.fold(0, (a, s) => a + s.length);
  bool get isEmpty => count == 0;

  void clear() {
    for (final s in _all) {
      s.clear();
    }
  }

  /// Whether [o] passes every group except [skip].
  bool matches(OpeningInfo o, {Set<Object>? skip}) {
    final t = o.tags;
    bool ok<T>(Set<T> s, T v) =>
        identical(s, skip) || s.isEmpty || s.contains(v);
    return ok(sides, o.side) &&
        ok(firstMoves, t.firstMove) &&
        ok(structures, t.structure) &&
        (identical(symmetries, skip) ||
            symmetries.isEmpty ||
            (t.symmetry != null && symmetries.contains(t.symmetry))) &&
        ok(styles, o.style) &&
        ok(risks, o.risk) &&
        ok(levels, o.level) &&
        (identical(traits, skip) ||
            traits.isEmpty ||
            o.traits.any(traits.contains));
  }

  /// The uncurated families only carry the tags that follow from moves.
  bool matchesOther(OtherFamily f) {
    if (sides.isNotEmpty ||
        styles.isNotEmpty ||
        risks.isNotEmpty ||
        levels.isNotEmpty ||
        traits.isNotEmpty) {
      return false;
    }
    final t = f.tags;
    return (firstMoves.isEmpty || firstMoves.contains(t.firstMove)) &&
        (structures.isEmpty || structures.contains(t.structure)) &&
        (symmetries.isEmpty ||
            (t.symmetry != null && symmetries.contains(t.symmetry)));
  }
}

final _fenCache = <String, ({String fen, Move? last})>{};

({String fen, Move? last}) _positionOf(List<String> sans) {
  final key = sans.join(' ');
  return _fenCache[key] ??= () {
    final r = replaySan(sans);
    if (r.isEmpty) return (fen: kInitialFEN, last: null);
    return (fen: r.last.after.fen, last: Move.parse(r.last.uci));
  }();
}

void openExplorer(
  BuildContext context, {
  required List<String> sans,
  Side orientation = Side.white,
}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AnalysisPage(
        initialSans: sans,
        orientation: orientation,
        openingMode: true,
      ),
    ),
  );
}

/// The opening library: every curated opening as a card, filtered by what
/// kind of game it leads to.
class OpeningsPage extends StatefulWidget {
  const OpeningsPage({super.key});
  @override
  State<OpeningsPage> createState() => _OpeningsPageState();
}

class _OpeningsPageState extends State<OpeningsPage> {
  final _f = _Filters();
  final _search = TextEditingController();
  var _sort = _Sort.popular;
  String get _q => _search.text.trim().toLowerCase();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _textMatch(OpeningInfo o) {
    final q = _q;
    if (q.isEmpty) return true;
    return o.zh.toLowerCase().contains(q) ||
        o.en.toLowerCase().contains(q) ||
        o.line.toLowerCase().contains(q) ||
        o.idea.toLowerCase().contains(q);
  }

  List<OpeningInfo> _visible(OpeningBook book) {
    final out = [
      for (final o in catalog)
        if (_f.matches(o) && _textMatch(o)) o,
    ];
    switch (_sort) {
      case _Sort.popular:
        out.sort((a, b) => book.linesOf(b).compareTo(book.linesOf(a)));
      case _Sort.level:
        out.sort((a, b) {
          final c = a.level.index.compareTo(b.level.index);
          return c != 0 ? c : book.linesOf(b).compareTo(book.linesOf(a));
        });
      case _Sort.name:
        out.sort((a, b) => a.en.compareTo(b.en));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final book = context.watch<AppState>().book;
    return Scaffold(
      appBar: AppBar(
        title: const Text('開局庫'),
        actions: [
          TextButton.icon(
            onPressed: () => openExplorer(context, sans: const []),
            icon: const Icon(Icons.travel_explore),
            label: const Text('在棋盤上找開局'),
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Palette.line),
        ),
      ),
      body: book == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth > 900;
                final content = _content(book, wide: wide);
                if (!wide) return content;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 280,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 12, 24),
                        children: _filterGroups(() => setState(() {})),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                );
              },
            ),
    );
  }

  Widget _content(OpeningBook book, {required bool wide}) {
    final list = _visible(book);
    final lines = _q.length >= 2
        ? book.searchLines(_q, max: 30)
        : const <OpeningEntry>[];
    final others = [
      for (final f in book.others)
        if (_f.matchesOther(f) &&
            (_q.isEmpty || f.name.toLowerCase().contains(_q)))
          f,
    ];
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _toolbar(list.length, wide: wide)),
        if (list.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: EmptyHint(
                icon: Icons.filter_alt_off_outlined,
                text: '沒有符合所有條件的開局。\n試著拿掉幾個篩選條件。',
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverLayoutBuilder(
              builder: (context, c) {
                final w = c.crossAxisExtent;
                if (w < 560) {
                  return SliverList.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _OpeningTile(
                      opening: list[i],
                      lines: book.linesOf(list[i]),
                    ),
                  );
                }
                final cols = (w / 290).floor().clamp(2, 6);
                final cardW = (w - (cols - 1) * 14) / cols;
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    mainAxisExtent: cardW + 164,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => _OpeningCard(
                      opening: list[i],
                      lines: book.linesOf(list[i]),
                    ),
                    childCount: list.length,
                  ),
                );
              },
            ),
          ),
        if (lines.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Panel(
                title: '名稱符合的變例',
                accent: Palette.brass,
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
                child: Column(
                  children: [
                    for (final e in lines)
                      ListTile(
                        dense: true,
                        title: Text(e.name),
                        subtitle: Text(
                          e.line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        leading: Text(
                          e.eco,
                          style: const TextStyle(color: Palette.muted),
                        ),
                        onTap: () => openExplorer(
                          context,
                          sans: e.sans,
                          orientation:
                              book.openingAt(book.nodeFor(e.sans)!)?.side ??
                              Side.white,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (others.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Container(
                decoration: BoxDecoration(
                  color: Palette.slate,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ExpansionTile(
                  shape: const Border(),
                  title: Text('更多開局（${others.length} 個冷門或沒有分類的開局）'),
                  subtitle: const Text(
                    '開局庫裡其他的開局家族，只依走法分類',
                    style: TextStyle(color: Palette.muted, fontSize: 12),
                  ),
                  children: [
                    for (final f in others)
                      ListTile(
                        dense: true,
                        title: Text(f.name),
                        subtitle: Text(f.first.line),
                        trailing: Text(
                          '${f.entries.length} 變例',
                          style: const TextStyle(color: Palette.muted),
                        ),
                        onTap: () => openExplorer(context, sans: f.first.sans),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _toolbar(int shown, {required bool wide}) {
    final search = TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: const Icon(Icons.search),
        hintText: '搜尋開局：中文、英文、ECO 或走法（例如 Najdorf、B90、1. d4 f5）',
        border: const OutlineInputBorder(),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () => setState(_search.clear),
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          search,
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '$shown 個開局',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (!_f.isEmpty) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => setState(_f.clear),
                  child: Text('清除 ${_f.count} 個條件'),
                ),
              ],
              const Spacer(),
              if (!wide)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton.icon(
                    onPressed: _openFilterSheet,
                    icon: const Icon(Icons.tune, size: 18),
                    label: Text(_f.isEmpty ? '篩選' : '篩選（${_f.count}）'),
                  ),
                ),
              DropdownButton<_Sort>(
                value: _sort,
                underline: const SizedBox.shrink(),
                items: [
                  for (final s in _Sort.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (s) => setState(() => _sort = s!),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Palette.slate,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.8,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: _filterGroups(() {
              setLocal(() {});
              setState(() {});
            }),
          ),
        ),
      ),
    );
  }

  List<Widget> _filterGroups(VoidCallback changed) {
    Widget group<T extends Object>(
      String title,
      Set<T> set,
      List<T> values,
      String Function(T) label,
      Color Function(T) color, {
      String? Function(T)? hint,
      bool Function(OpeningInfo, T)? has,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Palette.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in values)
                  Builder(
                    builder: (context) {
                      final n = catalog
                          .where(
                            (o) =>
                                _f.matches(o, skip: set) &&
                                _textMatch(o) &&
                                (has?.call(o, v) ?? false),
                          )
                          .length;
                      final on = set.contains(v);
                      final c = color(v);
                      final chip = FilterChip(
                        visualDensity: VisualDensity.compact,
                        showCheckmark: false,
                        selected: on,
                        selectedColor: c.withValues(alpha: 0.28),
                        side: BorderSide(color: on ? c : Palette.line),
                        label: Text(
                          '${label(v)}  $n',
                          style: TextStyle(
                            color: on
                                ? Palette.ivory
                                : (n == 0 ? Palette.muted : null),
                            fontSize: 13,
                          ),
                        ),
                        onSelected: (s) {
                          s ? set.add(v) : set.remove(v);
                          changed();
                        },
                      );
                      final h = hint?.call(v);
                      return h == null
                          ? chip
                          : Tooltip(message: h, child: chip);
                    },
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return [
      group<Side>(
        '執子',
        _f.sides,
        Side.values,
        sideLabel,
        (_) => TagColors.side,
        hint: (s) => s == Side.white ? '你執白時主動選擇的開局' : '你執黑時用來應對的防禦',
        has: (o, v) => o.side == v,
      ),
      group<FirstMove>(
        '第一步',
        _f.firstMoves,
        FirstMove.values,
        (v) => v.label,
        (_) => TagColors.firstMove,
        has: (o, v) => o.tags.firstMove == v,
      ),
      group<Structure>(
        '中心結構',
        _f.structures,
        Structure.values,
        (v) => v.label,
        (_) => TagColors.structure,
        hint: (v) => v.hint,
        has: (o, v) => o.tags.structure == v,
      ),
      group<Symmetry>(
        '對稱',
        _f.symmetries,
        Symmetry.values,
        (v) => v.label,
        (_) => TagColors.symmetry,
        hint: (v) => v.hint,
        has: (o, v) => o.tags.symmetry == v,
      ),
      group<Style>(
        '下法風格',
        _f.styles,
        Style.values,
        (v) => v.label,
        styleColor,
        hint: (v) => v.hint,
        has: (o, v) => o.style == v,
      ),
      group<Risk>(
        '風險',
        _f.risks,
        Risk.values,
        (v) => v.label,
        riskColor,
        hint: (v) => v.hint,
        has: (o, v) => o.risk == v,
      ),
      group<Level>(
        '難度',
        _f.levels,
        Level.values,
        (v) => v.label,
        (_) => TagColors.level,
        hint: (v) => v.hint,
        has: (o, v) => o.level == v,
      ),
      group<Trait>(
        '特色',
        _f.traits,
        Trait.values,
        (v) => v.label,
        (_) => TagColors.trait,
        hint: (v) => v.hint,
        has: (o, v) => o.traits.contains(v),
      ),
    ];
  }
}

class _OpeningCard extends StatefulWidget {
  const _OpeningCard({required this.opening, required this.lines});
  final OpeningInfo opening;
  final int lines;

  @override
  State<_OpeningCard> createState() => _OpeningCardState();
}

class _OpeningCardState extends State<_OpeningCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final o = widget.opening;
    final pos = _positionOf(o.sans);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: _hover ? Palette.raised : Palette.slate,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _hover
                ? Palette.brass.withValues(alpha: 0.6)
                : Palette.slate,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openExplorer(context, sans: o.sans, orientation: o.side),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, c) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiniBoard(
                    fen: pos.fen,
                    lastMove: pos.last,
                    size: c.maxWidth,
                    orientation: o.side,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: sideColor(o.side),
                          shape: BoxShape.circle,
                          border: Border.all(color: Palette.muted),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          o.zh,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${widget.lines} 變例',
                        style: const TextStyle(
                          color: Palette.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${o.en} · ${o.line}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Palette.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    o.idea,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Palette.ivory.withValues(alpha: 0.8),
                    ),
                  ),
                  const Spacer(),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: openingTagChips(o, compact: true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone version of the card: small board on the left.
class _OpeningTile extends StatelessWidget {
  const _OpeningTile({required this.opening, required this.lines});
  final OpeningInfo opening;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final o = opening;
    final pos = _positionOf(o.sans);
    return Material(
      color: Palette.slate,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => openExplorer(context, sans: o.sans, orientation: o.side),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MiniBoard(
                fen: pos.fen,
                lastMove: pos.last,
                size: 104,
                orientation: o.side,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            o.zh,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '$lines 變例',
                          style: const TextStyle(
                            color: Palette.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      o.line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: openingTagChips(o, compact: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
