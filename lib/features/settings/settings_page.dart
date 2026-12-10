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
  late double _depth = app.settings.analysisDepth.toDouble();

  Future<void> _save() async {
    app.settings
      ..chessComUser = _user.text.trim()
      ..analysisDepth = _depth.round();
    await app.saveSettings();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已儲存')));
    }
  }

  @override
  Widget build(BuildContext context) {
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
          Text('對局分析深度：${_depth.round()}（越深越準、越慢）'),
          Slider(
            value: _depth,
            min: 8,
            max: 20,
            divisions: 12,
            onChanged: (v) => setState(() => _depth = v),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('儲存')),
          const SizedBox(height: 24),
          const Text(
            'chesslearn 是 GPLv3 開源軟體。內建 Stockfish（GPLv3），其他引擎從各作者官方發行版下載，授權見「引擎」頁。\n'
            '開局名稱資料來自 Lichess（CC0）。對局資料來自 chess.com 公開 API。',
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
