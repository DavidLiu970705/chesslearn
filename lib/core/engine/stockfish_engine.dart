import 'dart:async';
import 'dart:io';

import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import 'engine.dart';

/// Creates the engine used by the app.
///
/// * Default: Stockfish compiled into the app (Android, Windows, macOS, Linux)
///   through the `stockfish_chess_engine` plugin (GPLv3).
/// * If [customBinaryPath] is set (desktop only), launches that UCI binary
///   instead, so a user can plug in a newer Stockfish or another engine.
Future<ChessEngine> createEngine({String? customBinaryPath}) async {
  if (customBinaryPath != null &&
      customBinaryPath.isNotEmpty &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    final p = await Process.start(customBinaryPath, const []);
    final out = p.stdout
        .transform(const SystemEncoding().decoder)
        .asBroadcastStream();
    final engine = _ProcessEngine(p, out);
    await engine.start();
    return engine;
  }
  final sf = await stockfishAsync();
  final engine = _PluginEngine(sf);
  await engine.start();
  return engine;
}

class _PluginEngine extends UciEngine {
  _PluginEngine(this._sf)
    : super(output: _sf.stdout, send: (l) => _sf.stdin = l);

  final Stockfish _sf;

  @override
  Future<void> dispose() async {
    await super.dispose();
    if (_sf.state.value == StockfishState.ready) _sf.dispose();
  }
}

class _ProcessEngine extends UciEngine {
  _ProcessEngine(this._p, Stream<String> out)
    : super(output: out, send: (l) => _p.stdin.writeln(l));

  final Process _p;

  @override
  Future<void> dispose() async {
    await super.dispose();
    _p.stdin.writeln('quit');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    _p.kill();
  }
}
