import 'dart:async';
import 'dart:io';

import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import 'engine.dart';

/// Creates an engine.
///
/// * [binaryPath] null or empty: Stockfish compiled into the app through the
///   `stockfish_chess_engine` plugin (GPLv3).
/// * Otherwise (desktop only): launches that UCI executable as a child
///   process, with its own folder as the working directory so engines that
///   load network files next to themselves find them.
Future<ChessEngine> createEngine({
  String? binaryPath,
  Map<String, String> options = const {},
}) async {
  if (binaryPath != null &&
      binaryPath.isNotEmpty &&
      (Platform.isWindows ||
          Platform.isLinux ||
          Platform.isMacOS ||
          Platform.isAndroid)) {
    final p = await Process.start(
      binaryPath,
      const [],
      workingDirectory: File(binaryPath).parent.path,
    );
    final out = p.stdout
        .transform(const SystemEncoding().decoder)
        .asBroadcastStream();
    // Drain stderr so a chatty engine never blocks on a full pipe.
    p.stderr.drain<void>();
    final engine = _ProcessEngine(p, out, options);
    try {
      // An exit during the handshake (e.g. a build this CPU cannot run)
      // fails at once instead of waiting for the timeout.
      await Future.any<void>([
        engine.start(),
        p.exitCode.then<void>((c) => throw StateError('結束代碼 $c')),
      ]).timeout(const Duration(seconds: 30));
    } catch (e) {
      p.kill();
      throw EngineStartError(binaryPath, e);
    }
    return engine;
  }
  final sf = await stockfishAsync();
  final engine = _PluginEngine(sf, options);
  await engine.start();
  return engine;
}

class EngineStartError implements Exception {
  EngineStartError(this.path, this.cause);
  final String path;
  final Object cause;
  @override
  String toString() => '引擎無法啟動（$path）：$cause';
}

class _PluginEngine extends UciEngine {
  _PluginEngine(this._sf, Map<String, String> options)
    : super(output: _sf.stdout, send: (l) => _sf.stdin = l, options: options) {
    // The plugin runs Stockfish on a thread with a small (1 MB) stack on
    // Windows; very deep searches overflow it and kill the whole app.
    if (Platform.isWindows) maxDepth = 20;
  }

  final Stockfish _sf;

  @override
  Future<void> dispose() async {
    await super.dispose();
    if (_sf.state.value == StockfishState.ready) _sf.dispose();
  }
}

class _ProcessEngine extends UciEngine {
  _ProcessEngine(Process p, Stream<String> out, Map<String, String> options)
    : _p = p,
      super(
        output: out,
        send: (l) {
          try {
            p.stdin.writeln(l);
          } catch (_) {}
        },
        options: options,
      ) {
    // Writing to an engine that has exited must not crash the app.
    p.stdin.done.catchError((Object _) {});
  }

  final Process _p;

  @override
  Future<void> dispose() async {
    await super.dispose();
    try {
      _p.stdin.writeln('quit');
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 200));
    _p.kill();
  }
}
