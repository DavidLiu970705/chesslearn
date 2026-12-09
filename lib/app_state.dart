import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/analysis/game_analysis.dart';
import 'core/chess_utils.dart';
import 'core/chesscom/chesscom_client.dart';
import 'core/engine/engine.dart';
import 'core/engine/stockfish_engine.dart';
import 'core/openings/eco_db.dart';
import 'core/openings/explorer_client.dart';
import 'core/openings/opening_tree.dart';
import 'core/openings/repertoire.dart';
import 'core/puzzles/puzzles.dart';
import 'core/storage/local_store.dart';
import 'core/sync/sync_service.dart';

Future<EcoDb> _parseEco(List<String> files) async => EcoDb.fromTsv(files);

class Settings {
  String chessComUser = '';
  String lichessToken = '';
  int analysisDepth = 12;
  String customEnginePath = '';
}

/// Central app state. Pages read it with `context.watch<AppState>()`.
class AppState extends ChangeNotifier {
  AppState({LocalStore? store, SyncService? sync})
    : store = store ?? LocalStore(),
      sync = sync ?? LocalOnlySync();

  final LocalStore store;
  final SyncService sync;
  final settings = Settings();
  final chessCom = ChessComClient();
  final explorer = ExplorerClient();
  final puzzleClient = LichessPuzzleClient();

  EcoDb? eco;

  /// Tree of every named line in the library (labels = opening names).
  TreeNode? ecoTree;
  List<ImportedGame> games = [];
  List<RepertoireLine> repertoire = [];
  final solvedPuzzles = <String, bool>{}; // id -> solved first try

  ChessEngine? _engine;
  Future<ChessEngine>? _engineFuture;
  String? engineError;

  // Background game analysis progress.
  String? analysingGameId;
  double analysisProgress = 0;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    settings
      ..chessComUser = prefs.getString('chessComUser') ?? ''
      ..lichessToken = prefs.getString('lichessToken') ?? ''
      ..analysisDepth = prefs.getInt('analysisDepth') ?? 12
      ..customEnginePath = prefs.getString('customEnginePath') ?? '';
    explorer.token = settings.lichessToken;

    games = [
      for (final j in await store.readList('games')) ImportedGame.fromJson(j),
    ];
    repertoire = [
      for (final j in await store.readList('repertoire'))
        RepertoireLine.fromJson(j),
    ];
    notifyListeners();

    final files = await Future.wait([
      for (final l in ['a', 'b', 'c', 'd', 'e'])
        rootBundle.loadString('assets/openings/$l.tsv'),
    ]);
    eco = await compute(_parseEco, files);
    ecoTree = buildTree([
      for (final e in eco!.entries) (sans: e.sans, result: null, label: e.name),
    ], maxDepth: 40);
    _openingCache.clear();
    notifyListeners();
  }

  Future<void> saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chessComUser', settings.chessComUser);
    await prefs.setString('lichessToken', settings.lichessToken);
    await prefs.setInt('analysisDepth', settings.analysisDepth);
    await prefs.setString('customEnginePath', settings.customEnginePath);
    explorer.token = settings.lichessToken;
    // Restart engine if the binary changed.
    final old = _engine;
    _engine = null;
    _engineFuture = null;
    await old?.dispose();
    notifyListeners();
  }

  // ---------------- Engine ----------------

  Future<ChessEngine> engine() {
    return _engineFuture ??= () async {
      try {
        final e = await createEngine(
          customBinaryPath: settings.customEnginePath,
        );
        _engine = e;
        engineError = null;
        return e;
      } catch (err) {
        engineError = '$err';
        _engineFuture = null;
        notifyListeners();
        rethrow;
      }
    }();
  }

  // ---------------- Games ----------------

  Future<int> importChessCom(String username, {int max = 30}) async {
    settings.chessComUser = username;
    await saveSettings();
    final fetched = await chessCom.recentGames(username, max: max);
    final known = {for (final g in games) g.id};
    final fresh = [
      for (final g in fetched)
        if (!known.contains(g.id)) g,
    ];
    games = [...fresh, ...games]
      ..sort((a, b) => b.endTime.compareTo(a.endTime));
    await _saveGames();
    notifyListeners();
    return fresh.length;
  }

  Future<void> _saveGames() =>
      store.writeList('games', [for (final g in games) g.toJson()]);

  Future<void> analyseGame(ImportedGame g) async {
    if (analysingGameId != null) return;
    analysingGameId = g.id;
    analysisProgress = 0;
    notifyListeners();
    try {
      final e = await engine();
      final moves = replaySan(g.sans);
      final result = await GameAnalyzer(e, depth: settings.analysisDepth)
          .analyse(
            moves,
            onProgress: (done, total) {
              analysisProgress = done / total;
              notifyListeners();
            },
          );
      g.analysis = result;
      await _saveGames();
    } finally {
      analysingGameId = null;
      notifyListeners();
    }
  }

  /// Analyses every imported game that has no analysis yet, newest first.
  Future<void> analyseAll() async {
    for (final g in [...games]) {
      if (g.analysis == null) await analyseGame(g);
    }
  }

  final _openingCache = <String, String>{};

  String openingFamilyOf(ImportedGame g) {
    final db = eco;
    if (db == null) return '未知開局';
    return _openingCache.putIfAbsent(g.id, () {
      final id = db.identify(replaySan(g.sans.take(30).toList()));
      return id.opening?.family ?? '未知開局';
    });
  }

  final _personalTrees = <bool, TreeNode>{};
  int _personalTreesFor = -1;

  /// The user's own opening tree, rebuilt when the game list changes.
  TreeNode personalTree({required bool asWhite}) {
    if (_personalTreesFor != games.length) {
      _personalTrees.clear();
      _personalTreesFor = games.length;
    }
    return _personalTrees.putIfAbsent(
      asWhite,
      () => buildPersonalTree(games, asWhite: asWhite),
    );
  }

  // ---------------- Repertoire ----------------

  Future<void> upsertLine(RepertoireLine line) async {
    final i = repertoire.indexWhere((l) => l.id == line.id);
    if (i >= 0) {
      repertoire[i] = line;
    } else {
      repertoire.add(line);
    }
    await _saveRepertoire();
    notifyListeners();
  }

  Future<void> deleteLine(String id) async {
    repertoire.removeWhere((l) => l.id == id);
    await _saveRepertoire();
    notifyListeners();
  }

  Future<void> _saveRepertoire() =>
      store.writeList('repertoire', [for (final l in repertoire) l.toJson()]);

  Set<String> get allTags => {for (final l in repertoire) ...l.tags};

  @override
  void dispose() {
    _engine?.dispose();
    super.dispose();
  }
}
