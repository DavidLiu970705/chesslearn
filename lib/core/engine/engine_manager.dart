import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'cpu_features.dart';
import 'engine_catalog.dart';
import 'stockfish_engine.dart';

/// An engine the user can pick for analysis.
class InstalledEngine {
  InstalledEngine({
    required this.id,
    required this.name,
    required this.path,
    this.version,
    this.asset,
    this.catalogId,
  });

  /// `builtin`, a catalog id, or `custom-...`.
  final String id;
  String name;

  /// Executable path; empty for the built-in Stockfish.
  final String path;
  final String? version;

  /// Release asset it came from (catalog engines only).
  final String? asset;
  final String? catalogId;

  bool get isBuiltin => id == builtinEngineId;
  bool get isCustom => catalogId == null && !isBuiltin;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'version': version,
    'asset': asset,
    'catalogId': catalogId,
  };

  factory InstalledEngine.fromJson(Map<String, dynamic> j) => InstalledEngine(
    id: j['id'] as String,
    name: j['name'] as String,
    path: j['path'] as String,
    version: j['version'] as String?,
    asset: j['asset'] as String?,
    catalogId: j['catalogId'] as String?,
  );
}

const builtinEngineId = 'builtin';

final builtinEngine = InstalledEngine(
  id: builtinEngineId,
  name: 'Stockfish（內建）',
  path: '',
);

/// Downloads catalog engines from their official GitHub releases into the
/// app's data folder, and checks each one actually starts before keeping it.
class EngineInstaller {
  EngineInstaller({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  Future<Directory> enginesDir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}engines');
    await d.create(recursive: true);
    return d;
  }

  /// Latest release tag and its asset names/urls.
  Future<({String tag, Map<String, String> assets})> latestRelease(
    EngineSpec spec,
  ) async {
    final r = await _http.get(
      Uri.https('api.github.com', '/repos/${spec.repo}/releases/latest'),
      headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'chesslearn',
      },
    );
    if (r.statusCode != 200) {
      throw HttpException('GitHub 回應 ${r.statusCode}');
    }
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return (
      tag: j['tag_name'] as String,
      assets: {
        for (final a in j['assets'] as List)
          (a as Map)['name'] as String: a['browser_download_url'] as String,
      },
    );
  }

  /// Downloads [spec], trying the fastest build for this CPU first and
  /// falling back to slower ones if a build will not start.
  Future<InstalledEngine> install(
    EngineSpec spec, {
    void Function(double? progress, String status)? onProgress,
  }) async {
    onProgress?.call(null, '查詢最新版本…');
    final rel = await latestRelease(spec);
    final candidates = spec.pickAssets(
      rel.assets.keys.toList(),
      detectCpuTier(),
    );
    if (candidates.isEmpty) {
      throw StateError('${spec.name} ${rel.tag} 沒有適合這台電腦的 Windows 版本');
    }
    final root = await enginesDir();
    final dir = Directory('${root.path}${Platform.pathSeparator}${spec.id}');
    Object? lastError;
    for (final asset in candidates) {
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      try {
        final file = File('${dir.path}${Platform.pathSeparator}$asset');
        await _download(
          rel.assets[asset]!,
          file,
          (p) => onProgress?.call(p, '下載 $asset'),
        );
        var exe = file.path;
        if (asset.toLowerCase().endsWith('.zip')) {
          onProgress?.call(null, '解壓縮…');
          await extractFileToDisk(file.path, dir.path);
          await file.delete();
          exe = await _findExe(dir) ?? (throw StateError('壓縮檔裡找不到 .exe'));
        }
        onProgress?.call(null, '測試引擎能否啟動…');
        final e = await createEngine(binaryPath: exe);
        final name = e.name ?? '${spec.name} ${rel.tag}';
        await e.dispose();
        return InstalledEngine(
          id: spec.id,
          catalogId: spec.id,
          name: name,
          path: exe,
          version: rel.tag,
          asset: asset,
        );
      } catch (e) {
        lastError = e;
      }
    }
    if (await dir.exists()) await dir.delete(recursive: true);
    throw StateError('${spec.name} 安裝失敗：$lastError');
  }

  Future<void> uninstall(InstalledEngine e) async {
    if (e.catalogId == null) return; // never delete the user's own files
    final root = await enginesDir();
    final dir = Directory(
      '${root.path}${Platform.pathSeparator}${e.catalogId}',
    );
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// Checks a user-chosen executable speaks UCI and returns it as an engine.
  Future<InstalledEngine> addCustom(String path) async {
    final e = await createEngine(binaryPath: path);
    final name = e.name ?? File(path).uri.pathSegments.last;
    await e.dispose();
    return InstalledEngine(
      id: 'custom-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      path: path,
    );
  }

  Future<void> _download(
    String url,
    File to,
    void Function(double? progress) onProgress,
  ) async {
    final req = http.Request('GET', Uri.parse(url))
      ..headers['User-Agent'] = 'chesslearn';
    final res = await _http.send(req);
    if (res.statusCode != 200) {
      throw HttpException('下載失敗（${res.statusCode}）');
    }
    final total = res.contentLength;
    var got = 0;
    final sink = to.openWrite();
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(total == null || total == 0 ? null : got / total);
      }
    } finally {
      await sink.close();
    }
  }

  Future<String?> _findExe(Directory dir) async {
    await for (final f in dir.list(recursive: true)) {
      if (f is File && f.path.toLowerCase().endsWith('.exe')) return f.path;
    }
    return null;
  }
}
