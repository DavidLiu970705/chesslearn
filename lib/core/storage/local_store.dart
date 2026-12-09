import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Stores each collection as a JSON file in the app-support directory.
/// Simple on purpose: the data is small (hundreds of games, a few hundred
/// repertoire lines). Can be swapped for SQLite later without touching the UI.
class LocalStore {
  LocalStore([this._dirOverride]);

  final Directory? _dirOverride;
  Directory? _dir;

  Future<Directory> _root() async {
    if (_dir != null) return _dir!;
    final base = _dirOverride ?? await getApplicationSupportDirectory();
    _dir = Directory('${base.path}/chesslearn_data');
    await _dir!.create(recursive: true);
    return _dir!;
  }

  Future<List<Map<String, dynamic>>> readList(String name) async {
    final f = File('${(await _root()).path}/$name.json');
    if (!await f.exists()) return [];
    try {
      return (jsonDecode(await f.readAsString()) as List)
          .cast<Map<String, dynamic>>();
    } on FormatException {
      return [];
    }
  }

  Future<void> writeList(String name, List<Map<String, dynamic>> items) async {
    final dir = await _root();
    final tmp = File('${dir.path}/$name.json.tmp');
    await tmp.writeAsString(jsonEncode(items));
    await tmp.rename('${dir.path}/$name.json'); // atomic replace
  }
}
