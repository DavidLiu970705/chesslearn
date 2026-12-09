import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/accuracy.dart';
import '../../core/chess_utils.dart';
import '../../core/engine/engine.dart';

/// Live Stockfish evaluation of [position] (top 3 lines).
class EnginePanel extends StatefulWidget {
  const EnginePanel({
    super.key,
    required this.position,
    this.onPlay,
    this.depth = 18,
  });

  final Position position;
  final void Function(Move)? onPlay;
  final int depth;

  @override
  State<EnginePanel> createState() => _EnginePanelState();
}

class _EnginePanelState extends State<EnginePanel> {
  bool _on = false;
  EngineEval? _eval;
  String? _error;
  Timer? _debounce;
  int _token = 0;

  @override
  void didUpdateWidget(covariant EnginePanel old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) _schedule();
  }

  void _schedule() {
    if (!_on) return;
    _debounce?.cancel();
    setState(() => _eval = null);
    _debounce = Timer(const Duration(milliseconds: 250), _run);
  }

  Future<void> _run() async {
    final pos = widget.position;
    if (pos.isGameOver) return;
    final my = ++_token;
    try {
      final app = context.read<AppState>();
      if (app.analysingGameId != null) {
        setState(() => _error = '正在背景分析對局，完成後即可使用即時分析');
        return;
      }
      final engine = await app.engine();
      engine.cancelPending();
      engine.stop();
      await engine.analyse(
        pos.fen,
        depth: widget.depth,
        multiPv: 3,
        onProgress: (e) {
          if (mounted && my == _token) setState(() => _eval = e);
        },
      );
    } on StateError {
      // cancelled because a newer position was requested
    } catch (e) {
      if (mounted && my == _token) setState(() => _error = '引擎無法啟動：$e');
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _token++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eval = _eval;
    final score = eval?.score;
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.memory, size: 18),
                const SizedBox(width: 6),
                Text(
                  'Stockfish',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const Spacer(),
                if (score != null)
                  Text(
                    '${score.format()}  深度 ${eval!.depth}',
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                Switch(
                  value: _on,
                  onChanged: (v) {
                    setState(() {
                      _on = v;
                      _error = null;
                    });
                    if (v) {
                      _schedule();
                    } else {
                      _token++;
                      context.read<AppState>().engine().then((e) => e.stop());
                    }
                  },
                ),
              ],
            ),
            if (score != null)
              LinearProgressIndicator(
                value: winPercent(score.centipawns) / 100,
                minHeight: 8,
                backgroundColor: Colors.black87,
                color: Colors.white,
              ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            if (_on && eval != null)
              for (final line in eval.lines)
                InkWell(
                  onTap: line.pv.isEmpty || widget.onPlay == null
                      ? null
                      : () => widget.onPlay!(Move.parse(line.pv.first)!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${line.score.format()}  ',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(
                            text: formatLine(
                              uciLineToSan(widget.position, line.pv),
                              startPly: widget.position.ply + 1,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
