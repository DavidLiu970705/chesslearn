import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/openings/repertoire.dart';
import '../analysis/analysis_page.dart';
import '../../ui/layout.dart';
import '../board/board_view.dart';

/// Spaced-repetition drill: the app plays the opponent, you play your moves.
class DrillPage extends StatefulWidget {
  const DrillPage({super.key, required this.lines});
  final List<RepertoireLine> lines;

  @override
  State<DrillPage> createState() => _DrillPageState();
}

class _DrillPageState extends State<DrillPage> {
  int _index = 0;
  late DrillSession _session;
  Position _pos = Chess.initial;
  Move? _last;
  String _message = '';
  bool _showHint = false;
  int _correctLines = 0;

  @override
  void initState() {
    super.initState();
    _startLine();
  }

  RepertoireLine get _line => widget.lines[_index];

  void _startLine() {
    _session = DrillSession(_line);
    _pos = Chess.initial;
    _last = null;
    _showHint = false;
    _message = '你執${_line.side == Side.white ? '白' : '黑'}，走出「${_line.name}」';
    _autoReply();
  }

  void _autoReply() {
    Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final san = _session.autoPlay();
      if (san != null) {
        final m = _pos.parseSan(san)!;
        setState(() {
          _pos = _pos.play(m);
          _last = m;
        });
      }
      if (_session.finished) _finishLine();
    });
  }

  void _onMove(Move m) {
    if (!_session.userToMove) return;
    final san = _pos.makeSan(m).$2;
    if (_session.tryMove(san)) {
      setState(() {
        _pos = _pos.play(m);
        _last = m;
        _showHint = false;
        _message = '正確！';
      });
      if (_session.finished) {
        _finishLine();
      } else {
        _autoReply();
      }
    } else {
      setState(() => _message = '$san 不在這條變化裡，再想想（錯 ${_session.mistakes} 次）');
    }
  }

  void _finishLine() {
    _line.review(mistakes: _session.mistakes);
    context.read<AppState>().upsertLine(_line);
    if (_session.mistakes == 0) _correctLines++;
    setState(() {
      _message = _session.mistakes == 0
          ? '完成！下次複習：${_line.intervalDays.round()} 天後'
          : '完成，錯了 ${_session.mistakes} 次，等等會再出現';
    });
  }

  @override
  Widget build(BuildContext context) {
    final finished = _session.finished;
    final last = _index == widget.lines.length - 1;
    return Scaffold(
      appBar: AppBar(title: Text('開局練習 ${_index + 1}/${widget.lines.length}')),
      body: splitLayout(
        board: BoardView(
          position: _pos,
          lastMove: _last,
          orientation: _line.side,
          onlySide: _line.side,
          interactive: _session.userToMove,
          onMove: _onMove,
        ),
        side: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Text(_line.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(formatLine(_line.sans.take(_session.ply).toList())),
            const SizedBox(height: 12),
            Text(_message, style: const TextStyle(fontSize: 16)),
            if (_line.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('筆記：${_line.note}'),
            ],
            const SizedBox(height: 12),
            if (!finished)
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _showHint = true;
                  _session.mistakes++;
                }),
                icon: const Icon(Icons.lightbulb_outline),
                label: Text(
                  _showHint ? '答案：${_session.expected}' : '看提示（算一次錯）',
                ),
              ),
            if (finished)
              FilledButton(
                onPressed: last
                    ? () => Navigator.of(context).pop()
                    : () => setState(() {
                        _index++;
                        _startLine();
                      }),
                child: Text(
                  last
                      ? '結束（全對 $_correctLines / ${widget.lines.length}）'
                      : '下一條',
                ),
              ),
            if (finished)
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AnalysisPage(initialSans: _line.sans),
                  ),
                ),
                child: const Text('用引擎看這條變化'),
              ),
          ],
        ),
      ),
    );
  }
}
