import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/lessons/lessons.dart';
import '../../ui/layout.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../board/board_view.dart';
import 'lesson_page.dart';

enum _Outcome { playing, passed, failed }

/// Play a lesson's practice position out against Stockfish.
class PracticePage extends StatefulWidget {
  const PracticePage({super.key, required this.lesson});
  final Lesson lesson;

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  late Position _pos;
  Move? _last;
  final _sans = <String>[];
  final _seen = <String, int>{};
  _Outcome _outcome = _Outcome.playing;
  String _message = '';
  bool _thinking = false;
  int _userMoves = 0;

  Practice get _p => widget.lesson.practice!;
  Side get _user => _p.userSide;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    _pos = Chess.fromSetup(Setup.parseFen(_p.fen));
    _last = null;
    _sans.clear();
    _seen.clear();
    _userMoves = 0;
    _outcome = _Outcome.playing;
    _message = '';
    _thinking = false;
    if (_pos.turn != _user) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _engineMove());
    }
  }

  String _key(Position p) => p.fen.split(' ').take(4).join(' ');

  void _apply(Move m) {
    final san = _pos.makeSan(m);
    _pos = san.$1;
    _sans.add(san.$2);
    _last = m;
    _seen[_key(_pos)] = (_seen[_key(_pos)] ?? 0) + 1;
  }

  /// Returns true if the game ended.
  bool _judge() {
    final goal = _p.goal;
    final limit = _p.moveLimit ?? 50;
    if (_pos.isCheckmate) {
      final userWon = _pos.turn != _user;
      _finish(userWon && goal == PracticeGoal.win, userWon ? '將死！' : '你被將死了。');
      return true;
    }
    String? drawReason;
    if (_pos.isStalemate) drawReason = '逼和';
    if (_pos.isInsufficientMaterial) drawReason = '子力不足，和棋';
    if (_pos.halfmoves >= 100) drawReason = '50 步規則，和棋';
    if ((_seen[_key(_pos)] ?? 0) >= 3) drawReason = '三次重複，和棋';
    if (drawReason != null) {
      _finish(goal == PracticeGoal.draw, drawReason);
      return true;
    }
    if (_userMoves >= limit && _pos.turn == _user) {
      if (goal == PracticeGoal.draw) {
        _finish(true, '守住 $limit 步了！');
      } else {
        _finish(false, '$limit 步內沒有將死。');
      }
      return true;
    }
    return false;
  }

  void _finish(bool passed, String why) {
    setState(() {
      _outcome = passed ? _Outcome.passed : _Outcome.failed;
      _message = why;
    });
    if (passed) context.read<AppState>().markLesson(widget.lesson.id, 2);
  }

  void _onMove(Move m) {
    if (_outcome != _Outcome.playing || _thinking) return;
    setState(() {
      _apply(m);
      _userMoves++;
    });
    if (_judge()) return;
    _engineMove();
  }

  Future<void> _engineMove() async {
    setState(() => _thinking = true);
    try {
      final e = await context.read<AppState>().engine();
      final ev = await e.analyse(_pos.fen, depth: 18);
      if (!mounted || ev.bestMove == null) return;
      final m = parseUci(ev.bestMove!);
      if (m == null) return;
      setState(() {
        _apply(m);
        _thinking = false;
      });
      _judge();
    } catch (err) {
      if (mounted) {
        setState(() {
          _thinking = false;
          _message = '引擎無法啟動：$err';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = sectionColor(widget.lesson.section);
    final board = BoardView(
      position: _pos,
      lastMove: _last,
      orientation: _user,
      interactive:
          _outcome == _Outcome.playing && !_thinking && _pos.turn == _user,
      onlySide: _user,
      onMove: _onMove,
    );
    final limit = _p.moveLimit ?? 50;
    final side = ListView(
      padding: const EdgeInsets.fromLTRB(4, 16, 16, 24),
      children: [
        Panel(
          title: _p.goal == PracticeGoal.win ? '目標：贏棋' : '目標：守和',
          accent: accent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_p.text, style: const TextStyle(height: 1.5)),
              const SizedBox(height: 14),
              Row(
                children: [
                  StatBlock(value: '$_userMoves', caption: '已走步數', size: 32),
                  const SizedBox(width: 28),
                  StatBlock(
                    value: '$limit',
                    caption: _p.goal == PracticeGoal.win ? '步內將死' : '步要守住',
                    size: 32,
                    color: Palette.muted,
                  ),
                  const Spacer(),
                  Tag(_user == Side.white ? '你執白' : '你執黑', color: accent),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_thinking)
          const Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('Stockfish 思考中…'),
            ],
          ),
        if (_outcome != _Outcome.playing || _message.isNotEmpty)
          _ResultBanner(outcome: _outcome, text: _message),
        const SizedBox(height: 12),
        if (_sans.isNotEmpty)
          Panel(
            title: '棋譜',
            child: Text(
              formatLine(_sans, startPly: _startPly),
              style: const TextStyle(color: Palette.muted, height: 1.6),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => setState(_reset),
          icon: const Icon(Icons.restart_alt),
          label: const Text('重新開始'),
        ),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: Text('練習：${widget.lesson.title}')),
      body: splitLayout(board: board, side: side),
    );
  }

  int get _startPly {
    final p = Chess.fromSetup(Setup.parseFen(_p.fen));
    return (p.fullmoves - 1) * 2 + (p.turn == Side.white ? 1 : 2);
  }
}

class _ResultBanner extends StatelessWidget {
  const _ResultBanner({required this.outcome, required this.text});
  final _Outcome outcome;
  final String text;

  @override
  Widget build(BuildContext context) {
    final (c, title) = switch (outcome) {
      _Outcome.passed => (Palette.win, '過關'),
      _Outcome.failed => (Palette.loss, '再試一次'),
      _Outcome.playing => (Palette.muted, ''),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: c, width: 3)),
      ),
      child: Text(
        title.isEmpty ? text : '$title　$text',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }
}
