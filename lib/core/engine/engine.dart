// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'uci.dart';

/// Result of analysing one position.
class EngineEval {
  const EngineEval({
    required this.fen,
    required this.depth,
    required this.lines,
    this.bestMove,
  });

  final String fen;
  final int depth;

  /// Best lines, ordered by multipv (index 0 = best). Scores are White-relative.
  final List<UciInfo> lines;

  /// Best move in UCI notation, or null if the side to move has no legal move.
  final String? bestMove;

  EngineScore? get score => lines.isEmpty ? null : lines.first.score;
}

/// Anything that can evaluate chess positions. The analysis code depends only
/// on this interface so it can be tested with a fake engine.
abstract class ChessEngine {
  Future<void> start();

  /// Name the engine reports for itself (`id name ...`), once started.
  String? get name;

  /// Analyses [fen] to [depth] (null = until [stop]). Calls are queued; only
  /// one search runs at a time.
  /// [onProgress] receives intermediate results (for a live eval bar).
  Future<EngineEval> analyse(
    String fen, {
    int? depth = 14,
    int? movetimeMs,
    int multiPv = 1,
    void Function(EngineEval partial)? onProgress,
  });

  /// Stops the current search (the pending [analyse] completes with what it has).
  void stop();

  /// Drops queued searches that have not started yet.
  void cancelPending();

  Future<void> dispose();
}

/// Drives any UCI engine over a line-based transport (an FFI plugin's
/// stdin/stdout, or a child process on desktop).
class UciEngine implements ChessEngine {
  UciEngine({
    required Stream<String> output,
    required void Function(String) send,
    this.options = const {},
  }) : _output = output,
       _send = send;

  final Stream<String> _output;
  final void Function(String) _send;

  /// UCI options to set after the handshake (e.g. Threads, Hash). Only the
  /// ones the engine declares are sent.
  final Map<String, String> options;

  /// Hard cap on search depth (null = none). Used for engines that cannot
  /// survive very deep searches.
  int? maxDepth;

  StreamSubscription<String>? _sub;
  Completer<void>? _uciOk;
  Completer<void>? _readyCompleter;
  _Job? _current;
  final _queue = <_Job>[];
  bool _started = false;

  @override
  String? name;

  /// Option names the engine declared, lower-cased.
  final declaredOptions = <String>{};

  @override
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _sub = _output
        .expand((chunk) => chunk.split('\n'))
        .map((l) => l.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .listen(_onLine);
    _uciOk = Completer<void>();
    _send('uci');
    await _uciOk!.future.timeout(const Duration(seconds: 20));
    for (final e in options.entries) {
      if (declaredOptions.contains(e.key.toLowerCase())) {
        _send('setoption name ${e.key} value ${e.value}');
      }
    }
    await _isReady();
  }

  Future<void> _isReady() {
    _readyCompleter = Completer<void>();
    _send('isready');
    return _readyCompleter!.future.timeout(const Duration(seconds: 30));
  }

  void _onLine(String line) {
    if (line.startsWith('id name ')) {
      name = line.substring(8).trim();
      return;
    }
    if (line.startsWith('option name ')) {
      final rest = line.substring(12);
      final i = rest.indexOf(' type ');
      declaredOptions.add((i < 0 ? rest : rest.substring(0, i)).toLowerCase());
      return;
    }
    if (line.startsWith('uciok')) {
      _uciOk?.complete();
      _uciOk = null;
      return;
    }
    if (line.startsWith('readyok')) {
      _readyCompleter?.complete();
      _readyCompleter = null;
      return;
    }
    final job = _current;
    if (job == null) return;
    if (line.startsWith('info')) {
      final info = parseInfoLine(line, whiteToMove: job.whiteToMove);
      if (info == null) return;
      job.lines[info.multiPv] = info;
      job.onProgress?.call(job.snapshot());
    } else if (line.startsWith('bestmove')) {
      job.bestMove = parseBestMove(line);
      _current = null;
      job.completer.complete(job.snapshot());
      _pump();
    }
  }

  @override
  Future<EngineEval> analyse(
    String fen, {
    int? depth = 14,
    int? movetimeMs,
    int multiPv = 1,
    void Function(EngineEval partial)? onProgress,
  }) {
    final job = _Job(fen, depth, multiPv, onProgress)..movetimeMs = movetimeMs;
    _queue.add(job);
    _pump();
    return job.completer.future;
  }

  void _pump() {
    if (_current != null || _queue.isEmpty) return;
    final job = _queue.removeAt(0);
    _current = job;
    _send('setoption name MultiPV value ${job.multiPv}');
    _send('position fen ${job.fen}');
    final cap = maxDepth;
    final depth = job.depth == null || cap == null
        ? (job.depth ?? cap)
        : (job.depth! < cap ? job.depth : cap);
    _send(
      job.movetimeMs != null
          ? 'go movetime ${job.movetimeMs}${cap == null ? '' : ' depth $cap'}'
          : depth == null
          ? 'go infinite'
          : 'go depth $depth',
    );
  }

  @override
  void stop() {
    if (_current != null) _send('stop');
  }

  @override
  void cancelPending() {
    for (final j in _queue) {
      j.completer.completeError(StateError('cancelled'));
    }
    _queue.clear();
  }

  @override
  Future<void> dispose() async {
    cancelPending();
    stop();
    await _sub?.cancel();
  }
}

class _Job {
  _Job(this.fen, this.depth, this.multiPv, this.onProgress)
    : whiteToMove = fen.split(' ').elementAtOrNull(1) != 'b';

  final String fen;
  final int? depth;
  int? movetimeMs;
  final int multiPv;
  final bool whiteToMove;
  final void Function(EngineEval)? onProgress;
  final completer = Completer<EngineEval>();
  final lines = <int, UciInfo>{};
  String? bestMove;

  EngineEval snapshot() {
    final keys = lines.keys.toList()..sort();
    return EngineEval(
      fen: fen,
      depth: lines[1]?.depth ?? 0,
      lines: [for (final k in keys) lines[k]!],
      bestMove: bestMove ?? lines[1]?.pv.firstOrNull,
    );
  }
}
