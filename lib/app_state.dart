import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/analysis/game_analysis.dart';
import 'core/chess_utils.dart';
import 'core/chesscom/chesscom_client.dart';
import 'core/engine/engine.dart';
import 'core/engine/engine_catalog.dart';
import 'core/engine/engine_manager.dart';
import 'core/engine/stockfish_engine.dart';
import 'core/openings/eco_db.dart';
import 'core/openings/opening_book.dart';
import 'core/storage/local_store.dart';

Future<EcoDb> _parseEco(List<String> files) async => EcoDb.fromTsv(files);

class Settings {
  String chessComUser = '';

  /// Engine time per position in game analysis (milliseconds).
  int analysisMs = 300;
  String selectedEngineId = builtinEngineId;
  int threads = defaultThreads();
  int hashMb = 256;
}

/// Leaves a couple of cores free so the app stays responsive.
int defaultThreads() {
  final n = Platform.numberOfProcessors;
  return n <= 2 ? 1 : n - 2;
}

/// Central app state. Pages read it with `context.watch<AppState>()`.
class AppState extends ChangeNotifier {
  AppState({LocalStore? store}) : store = store ?? LocalStore();

  final LocalStore store;
  final settings = Settings();
  final chessCom = ChessComClient();

  /// chess.com avatar URLs and country codes by lower-case username
  /// ('' = none), kept between runs so each player is looked up only once.
  final _avatars = <String, String>{};
  final _countries = <String, String>{};
  final _profileRequested = <String>{};

  void _lookupProfile(String key) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!_profileRequested.add(key)) return;
    chessCom
        .profile(key)
        .then(
          (p) async {
            _avatars[key] = p.avatar ?? '';
            _countries[key] = p.country ?? '';
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('avatars', jsonEncode(_avatars));
            await prefs.setString('countries', jsonEncode(_countries));
            notifyListeners();
          },
          onError: (Object _) {
            _profileRequested.remove(key);
          },
        );
  }

  /// Avatar URL of [username], or null while unknown / when they have none.
  /// The first call starts a lookup and notifies listeners when it lands.
  String? avatarOf(String username) {
    final key = username.toLowerCase();
    final cached = _avatars[key];
    if (cached == null || !_countries.containsKey(key)) _lookupProfile(key);
    return cached == null || cached.isEmpty ? null : cached;
  }

  /// Two-letter country code of [username] (e.g. "TW"), if known.
  String? countryOf(String username) {
    final key = username.toLowerCase();
    final c = _countries[key];
    if (c == null) _lookupProfile(key);
    return c == null || c.isEmpty ? null : c;
  }

  /// Opening book, used to mark book moves and name openings.
  EcoDb? eco;

  /// The library as a move tree, with the curated catalogue on top.
  OpeningBook? book;
  List<ImportedGame> games = [];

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
      ..analysisMs = prefs.getInt('analysisMs') ?? 300
      ..selectedEngineId = prefs.getString('engine') ?? builtinEngineId
      ..threads = prefs.getInt('threads') ?? defaultThreads()
      ..hashMb = prefs.getInt('hashMb') ?? 256;
    try {
      _avatars.addAll(
        (jsonDecode(prefs.getString('avatars') ?? '{}') as Map)
            .cast<String, String>(),
      );
      _countries.addAll(
        (jsonDecode(prefs.getString('countries') ?? '{}') as Map)
            .cast<String, String>(),
      );
    } catch (_) {}
    installedEngines = [
      for (final j in jsonDecode(prefs.getString('engines') ?? '[]') as List)
        InstalledEngine.fromJson((j as Map).cast<String, dynamic>()),
    ];

    unawaited(_ensureDesktopStockfish());
    await _findAndroidStockfish();

    games = [
      for (final j in await store.readList('games')) ImportedGame.fromJson(j),
    ];
    notifyListeners();

    final files = await Future.wait([
      for (final l in ['a', 'b', 'c', 'd', 'e'])
        rootBundle.loadString('assets/openings/$l.tsv'),
    ]);
    eco = await compute(_parseEco, files);
    book = OpeningBook(eco!);
    _openingCache.clear();
    notifyListeners();
  }

  /// The in-process Stockfish (plugin) runs on a thread with a 1 MB stack on
  /// Windows and overflows on deep searches, crashing the app. On desktop we
  /// therefore fetch the official Stockfish build once and switch to it.
  Future<void> _ensureDesktopStockfish() async {
    if (!Platform.isWindows ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    InstalledEngine? sf() {
      for (final e in installedEngines) {
        if (e.catalogId == 'stockfish') return e;
      }
      return null;
    }

    if (sf() == null) {
      try {
        await installEngine(
          engineCatalog.firstWhere((s) => s.id == 'stockfish'),
        );
      } catch (e) {
        engineError = '無法自動下載 Stockfish：$e';
        notifyListeners();
        return;
      }
    }
    final e = sf();
    if (e != null && settings.selectedEngineId == builtinEngineId) {
      await selectEngine(e.id);
    }
  }

  Future<void> saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chessComUser', settings.chessComUser);
    await prefs.setInt('analysisMs', settings.analysisMs);
    await prefs.setString('engine', settings.selectedEngineId);
    await prefs.setInt('threads', settings.threads);
    await prefs.setInt('hashMb', settings.hashMb);
    await prefs.setString(
      'engines',
      jsonEncode([for (final e in installedEngines) e.toJson()]),
    );
    notifyListeners();
  }

  // ---------------- Engine ----------------

  final installer = EngineInstaller();

  /// Engines downloaded or added by the user (the built-in one is implicit).
  List<InstalledEngine> installedEngines = [];

  /// Every engine the user can pick, built-in first.
  List<InstalledEngine> get engines => [
    builtinEngine,
    ?_androidStockfish,
    ...installedEngines,
  ];

  /// Official Stockfish bundled in the Android app as an executable.
  InstalledEngine? _androidStockfish;

  Future<void> _findAndroidStockfish() async {
    if (!Platform.isAndroid) return;
    try {
      final dir = await const MethodChannel('chesslearn/native')
          .invokeMethod<String>('nativeLibraryDir');
      final path = '$dir/libstockfish.so';
      if (dir == null || !File(path).existsSync()) return;
      _androidStockfish = InstalledEngine(
        id: 'android-stockfish',
        name: 'Stockfish 19',
        path: path,
        version: '19',
      );
      // The official build is newer and stronger than the in-app one.
      if (settings.selectedEngineId == builtinEngineId) {
        await selectEngine(_androidStockfish!.id);
      }
      notifyListeners();
    } catch (_) {}
  }

  InstalledEngine get selectedEngine => engines.firstWhere(
    (e) => e.id == settings.selectedEngineId,
    orElse: () => builtinEngine,
  );

  /// Catalog id -> install progress (null = indeterminate) and status text.
  final installing = <String, ({double? progress, String status})>{};

  Future<void> _restartEngine() async {
    final old = _engineFuture;
    _engine = null;
    _engineFuture = null;
    engineError = null;
    try {
      await (await old)?.dispose();
    } catch (_) {}
  }

  /// Switches the engine used everywhere (analysis board and game review).
  Future<void> selectEngine(String id) async {
    if (id == settings.selectedEngineId) return;
    settings.selectedEngineId = id;
    await _restartEngine();
    await saveSettings();
  }

  /// Applies new Threads / Hash values (restarts the engine).
  Future<void> setEngineResources({int? threads, int? hashMb}) async {
    if (threads != null) settings.threads = threads;
    if (hashMb != null) settings.hashMb = hashMb;
    await _restartEngine();
    await saveSettings();
  }

  Future<void> installEngine(EngineSpec spec) async {
    if (installing.containsKey(spec.id)) return;
    installing[spec.id] = (progress: null, status: '準備中…');
    notifyListeners();
    try {
      if (settings.selectedEngineId == spec.id) await _restartEngine();
      final e = await installer.install(
        spec,
        onProgress: (p, s) {
          installing[spec.id] = (progress: p, status: s);
          notifyListeners();
        },
      );
      installedEngines = [
        for (final x in installedEngines)
          if (x.id != e.id) x,
        e,
      ];
      await saveSettings();
    } finally {
      installing.remove(spec.id);
      notifyListeners();
    }
  }

  Future<void> removeEngine(InstalledEngine e) async {
    if (e.isBuiltin || e.id == 'android-stockfish') return;
    if (settings.selectedEngineId == e.id) {
      settings.selectedEngineId = builtinEngineId;
      await _restartEngine();
    }
    await installer.uninstall(e);
    installedEngines = [
      for (final x in installedEngines)
        if (x.id != e.id) x,
    ];
    await saveSettings();
  }

  Future<InstalledEngine> addCustomEngine(String path) async {
    final e = await installer.addCustom(path);
    installedEngines = [...installedEngines, e];
    await saveSettings();
    return e;
  }

  /// The engine if it is already running (does not start one).
  ChessEngine? get runningEngine => _engine;

  Future<ChessEngine> engine() {
    return _engineFuture ??= () async {
      try {
        final e = await createEngine(
          binaryPath: selectedEngine.path,
          options: {
            // The built-in Stockfish runs inside the app process, where its
            // helper threads get Windows' small default stack and overflow
            // (crashing the whole app). Keep it single-threaded; downloaded
            // engines run as their own processes and can use every core.
            'Threads': selectedEngine.isBuiltin ? '1' : '${settings.threads}',
            'Hash': '${settings.hashMb}',
          },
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

  bool _cancelRequested = false;

  /// True while "analyse all" is working through the game list.
  bool analysingAll = false;

  /// Stops the running game analysis (and the rest of "analyse all").
  void cancelAnalysis() {
    if (analysingGameId == null && !analysingAll) return;
    _cancelRequested = true;
    _engine?.stop();
  }

  Future<void> analyseGame(ImportedGame g) async {
    if (analysingGameId != null) return;
    if (!analysingAll) _cancelRequested = false;
    analysingGameId = g.id;
    analysisProgress = 0;
    notifyListeners();
    try {
      final e = await engine();
      // Free the engine from any live board search first.
      e.cancelPending();
      e.stop();
      final moves = replaySan(g.sans);
      final db = eco;
      final result =
          await GameAnalyzer(
            e,
            movetimeMs: settings.analysisMs,
            isBook: db == null ? null : (p) => db.byPosition(p) != null,
            isCancelled: () => _cancelRequested,
          ).analyse(
            moves,
            onProgress: (done, total) {
              analysisProgress = done / total;
              notifyListeners();
            },
          );
      g.analysis = result..engine = e.name ?? selectedEngine.name;
      await _saveGames();
    } on AnalysisCancelled {
      // Stopped by the user: keep nothing for this game.
    } finally {
      analysingGameId = null;
      notifyListeners();
    }
  }

  /// Analyses every imported game that has no analysis yet, newest first.
  Future<void> analyseAll() async {
    if (analysingAll) return;
    analysingAll = true;
    _cancelRequested = false;
    notifyListeners();
    try {
      for (final g in [...games]) {
        if (_cancelRequested) break;
        if (g.analysis == null || g.analysis!.isStale) await analyseGame(g);
      }
    } finally {
      analysingAll = false;
      _cancelRequested = false;
      notifyListeners();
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

  @override
  void dispose() {
    _engine?.dispose();
    super.dispose();
  }
}
