import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/move_tree.dart';
import '../../ui/theme.dart';
import 'analysis_board.dart';

/// Free analysis board: play any moves, branch anywhere, engine on demand.
class AnalysisPage extends StatefulWidget {
  const AnalysisPage({
    super.key,
    this.initialSans = const [],
    this.embedded = false,
  });

  final List<String> initialSans;

  /// True when shown as a top-level section (no back button).
  final bool embedded;

  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  late MoveTree _tree = MoveTree.fromSans(widget.initialSans);
  List<String> _path = const [];
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _path = widget.initialSans;
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<AppState>().eco;
    final opening = eco?.identify(replaySan(_path)).opening;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(opening?.name ?? 'Analysis board'),
        actions: [
          IconButton(
            tooltip: '清空棋盤',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => setState(() {
              _tree = MoveTree();
              _path = const [];
              _version++;
            }),
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Palette.line),
        ),
      ),
      body: AnalysisBoard(
        key: ValueKey(_version),
        tree: _tree,
        startAtEnd: true,
        onPathChanged: (p) => setState(() => _path = p),
      ),
    );
  }
}
