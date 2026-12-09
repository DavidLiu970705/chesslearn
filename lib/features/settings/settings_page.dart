import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppState app = context.read<AppState>();
  late final _user = TextEditingController(text: app.settings.chessComUser);
  late final _token = TextEditingController(text: app.settings.lichessToken);
  late final _engine = TextEditingController(
    text: app.settings.customEnginePath,
  );
  late double _depth = app.settings.analysisDepth.toDouble();

  Future<void> _save() async {
    app.settings
      ..chessComUser = _user.text.trim()
      ..lichessToken = _token.text.trim()
      ..customEnginePath = _engine.text.trim()
      ..analysisDepth = _depth.round();
    await app.saveSettings();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已儲存')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _user,
            decoration: const InputDecoration(
              labelText: 'chess.com 帳號名稱',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _token,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Lichess API token（開局統計用，選填）',
              helperText: '到 lichess.org/account/oauth/token 建立，不需勾選任何權限',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text('對局分析深度：${_depth.round()}（越深越準、越慢）'),
          Slider(
            value: _depth,
            min: 8,
            max: 20,
            divisions: 12,
            onChanged: (v) => setState(() => _depth = v),
          ),
          if (desktop) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _engine,
              decoration: const InputDecoration(
                labelText: '外部 UCI 引擎路徑（選填）',
                helperText: '留空＝使用內建 Stockfish；也可指定較新的 Stockfish 執行檔',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.cloud_off),
            title: const Text('雲端同步（Firebase）'),
            subtitle: Text(
              app.sync.isSignedIn
                  ? '已登入：${app.sync.userLabel}'
                  : '尚未啟用，資料目前只存在這台裝置',
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('儲存')),
          const SizedBox(height: 24),
          const Text(
            'chesslearn 是 GPLv3 開源軟體。內建 Stockfish（GPLv3）。\n'
            '開局資料與戰術題來自 Lichess（CC0）。對局資料來自 chess.com 公開 API。',
            style: TextStyle(fontSize: 12),
          ),
          TextButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'chesslearn',
            ),
            child: const Text('開源授權'),
          ),
        ],
      ),
    );
  }
}
