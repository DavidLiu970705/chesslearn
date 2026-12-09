import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/analysis/game_analysis.dart';
import 'core/chess_utils.dart';
import 'core/chesscom/chesscom_client.dart';
import 'core/engine/engine.dart';
import 'core/engine/stockfish_engine.dart';
import 'core/openings/courses.dart';
import 'core/openings/eco_db.dart';
import 'core/openings/explorer_client.dart';
import 'core/openings/opening_tree.dart';
import 'core/openings/repertoire.dart';
import 'core/puzzles/puzzle_bank.dart';
import 'core/puzzles/puzzle_modes.dart';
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

  /// Offline puzzle pack (null until loaded or if the pack is missing).
  PuzzleBank? puzzleBank;

  /// Rated-puzzle rating and history of timed sessions.
  int puzzleRating = 800;
  int puzzleGames = 0;
  List<({DateTime at, int rating})> puzzleRatingHistory = [];
  List<Map<String, dynamic>> timedSessions = [];

  /// Lesson id -> 1 (read) or 2 (practice passed).
  final lessonProgress = <String, int>{};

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

    for (final j in await store.readList('lessons')) {
      lessonProgress[j['id'] as String] = j['p'] as int? ?? 1;
    }

    final ps = await store.readList('puzzle_stats');
    if (ps.isNotEmpty) {
      final j = ps.first;
      puzzleRating = j['rating'] as int? ?? 800;
      puzzleGames = j['games'] as int? ?? 0;
      puzzleRatingHistory = [
        for (final h in (j['history'] as List? ?? const []))
          (
            at: DateTime.fromMillisecondsSinceEpoch((h as List)[0] as int),
            rating: h[1] as int,
          ),
      ];
      timedSessions = [
        for (final t in (j['timed'] as List? ?? const []))
          (t as Map).cast<String, dynamic>(),
      ];
    }
    try {
      final data = await rootBundle.load('assets/puzzles/puzzles.csv.gz');
      puzzleBank = await compute(
        PuzzleBank.fromGzip,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } catch (_) {
      puzzleBank = null; // pack not built yet: online + built-in puzzles only
    }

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

  // ---------------- Puzzles ----------------

  Future<void> markLesson(String id, int level) async {
    if ((lessonProgress[id] ?? 0) >= level) return;
    lessonProgress[id] = level;
    notifyListeners();
    await store.writeList('lessons', [
      for (final e in lessonProgress.entries) {'id': e.key, 'p': e.value},
    ]);
  }

  Future<void> _savePuzzleStats() => store.writeList('puzzle_stats', [
    {
      'rating': puzzleRating,
      'games': puzzleGames,
      'history': [
        for (final h in puzzleRatingHistory)
          [h.at.millisecondsSinceEpoch, h.rating],
      ],
      'timed': timedSessions,
    },
  ]);

  /// Rated puzzle finished: update the puzzle rating.
  Future<int> recordRatedPuzzle(int puzzleRatingValue, bool solved) async {
    final r = updatePuzzleRating(
      rating: puzzleRating,
      puzzleRating: puzzleRatingValue,
      solved: solved,
      gamesPlayed: puzzleGames,
    );
    puzzleRating = r.rating;
    puzzleGames++;
    puzzleRatingHistory.add((at: DateTime.now(), rating: puzzleRating));
    await _savePuzzleStats();
    notifyListeners();
    return r.delta;
  }

  Future<void> recordTimedSession(TimedSession s) async {
    timedSessions.add(s.summaryJson(DateTime.now()));
    await _savePuzzleStats();
    notifyListeners();
  }

  int bestScore(TimedMode m) => timedSessions
      .where((t) => t['mode'] == m.name)
      .fold(0, (a, t) => (t['solved'] as int) > a ? t['solved'] as int : a);

  /// Next puzzle near [rating]: offline pack first, then Lichess, then the
  /// small built-in set.
  Future<Puzzle> nextPuzzle({
    required int rating,
    String theme = 'mix',
    Set<String> exclude = const {},
  }) async {
    final local = puzzleBank?.pick(rating, theme: theme, exclude: exclude);
    if (local != null) return local;
    try {
      return await puzzleClient.next(
        theme: theme,
        token: settings.lichessToken,
      );
    } catch (_) {
      final pool = builtinPuzzles
          .where((p) => !exclude.contains(p.id))
          .toList();
      return (pool.isEmpty ? builtinPuzzles : pool)[exclude.length %
          (pool.isEmpty ? builtinPuzzles.length : pool.length)];
    }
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
      final db = eco;
      final result =
          await GameAnalyzer(
            e,
            depth: settings.analysisDepth,
            isBook: db == null ? null : (p) => db.byPosition(p) != null,
          ).analyse(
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

  /// Lines of a course the user has drilled at least once / lines in course.
  ({int learned, int total}) courseProgress(OpeningCourse c) {
    final db = eco;
    final total = db == null ? 0 : c.lines(db).length;
    final learned = repertoire
        .where((l) => l.tags.contains(c.name) && l.reps > 0)
        .length;
    return (learned: learned, total: total);
  }

  /// Adds every line of a course to the repertoire (tagged with its name).
  Future<int> enrolCourse(OpeningCourse c) async {
    final db = eco;
    if (db == null) return 0;
    final have = {for (final l in repertoire) l.sans.join(' ')};
    var added = 0;
    var i = 0;
    for (final e in c.lines(db)) {
      final sans = e.sans.take(c.maxPlies).toList();
      if (have.contains(sans.join(' '))) continue;
      have.add(sans.join(' '));
      repertoire.add(
        RepertoireLine(
          id: 'course-${c.id}-${DateTime.now().microsecondsSinceEpoch}-${i++}',
          name: e.name,
          side: c.side,
          sans: sans,
          tags: {c.name},
        ),
      );
      added++;
    }
    await _saveRepertoire();
    notifyListeners();
    return added;
  }

  @override
  void dispose() {
    _engine?.dispose();
    super.dispose();
  }
}
