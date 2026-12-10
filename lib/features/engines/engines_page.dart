import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../core/engine/cpu_features.dart';
import '../../core/engine/engine_catalog.dart';
import '../../core/engine/engine_manager.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Pick the analysis engine, download engines from their official releases,
/// or add any UCI engine from disk.
class EnginesPage extends StatelessWidget {
  const EnginesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final installedIds = {for (final e in app.installedEngines) e.catalogId};
    return Scaffold(
      appBar: AppBar(title: const Text('引擎')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Panel(
            title: '我的引擎',
            trailing: TextButton.icon(
              onPressed: () => _addCustom(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('加入自己的引擎'),
            ),
            child: RadioGroup<String>(
              groupValue: app.settings.selectedEngineId,
              onChanged: (id) {
                if (id != null) app.selectEngine(id);
              },
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final e in app.engines) _InstalledTile(engine: e),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const _ResourcesPanel(),
          const SizedBox(height: 16),
          if (!Platform.isWindows)
            const Text(
              '這個平台使用內建的 Stockfish。下載其他引擎目前只支援 Windows。',
              style: TextStyle(color: Palette.muted, fontSize: 12),
            )
          else
            Panel(
              title: '可下載的引擎',
              trailing: Text(
                '這台電腦：${detectCpuTier().label}',
                style: const TextStyle(color: Palette.muted, fontSize: 12),
              ),
              child: Column(
                children: [
                  for (final s in engineCatalog)
                    _CatalogTile(
                      spec: s,
                      installed: installedIds.contains(s.id),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      '引擎都從作者在 GitHub 的官方發行版下載，會自動挑這台電腦能跑的最快版本。'
                      'Torch 是 chess.com 的閉源引擎，沒有公開下載，所以無法加入。',
                      style: TextStyle(color: Palette.muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _addCustom(BuildContext context) async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final r = await FilePicker.pickFiles(
      dialogTitle: '選擇 UCI 引擎執行檔',
      type: FileType.custom,
      allowedExtensions: ['exe'],
    );
    final path = r.isEmpty ? null : r.single.path;
    if (path == null) return;
    try {
      final e = await app.addCustomEngine(path);
      messenger.showSnackBar(SnackBar(content: Text('已加入 ${e.name}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('無法加入：$e')));
    }
  }
}

class _InstalledTile extends StatelessWidget {
  const _InstalledTile({required this.engine});
  final InstalledEngine engine;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final e = engine;
    final bundled = e.id == 'android-stockfish';
    final sub = bundled
        ? 'Stockfish 官方 Android 版，已內建在 App 裡，可用多執行緒'
        : e.isBuiltin
        ? '不用下載，但只能用 1 個執行緒，比較慢；建議下載 Stockfish 19'
        : e.isCustom
        ? e.path
        : '${e.version ?? ''} · ${e.asset ?? ''}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Radio<String>(value: e.id),
      title: Text(e.name),
      subtitle: Text(
        sub,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Palette.muted, fontSize: 12),
      ),
      onTap: () => app.selectEngine(e.id),
      trailing: e.isBuiltin || bundled
          ? null
          : IconButton(
              tooltip: e.isCustom ? '從清單移除' : '刪除',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => app.removeEngine(e),
            ),
    );
  }
}

class _CatalogTile extends StatelessWidget {
  const _CatalogTile({required this.spec, required this.installed});
  final EngineSpec spec;
  final bool installed;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final job = app.installing[spec.id];
    final Widget action;
    if (job != null) {
      action = SizedBox(
        width: 160,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            LinearProgressIndicator(value: job.progress),
            const SizedBox(height: 4),
            Text(
              job.status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Palette.muted, fontSize: 11),
            ),
          ],
        ),
      );
    } else {
      action = installed
          ? OutlinedButton(
              onPressed: () => _install(context),
              child: const Text('更新'),
            )
          : FilledButton.icon(
              onPressed: () => _install(context),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('下載'),
            );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      spec.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Tag(spec.license),
                    if (installed) const Tag('已安裝', color: Palette.win),
                  ],
                ),
                const SizedBox(height: 4),
                Text(spec.blurb, style: const TextStyle(height: 1.4)),
                InkWell(
                  onTap: () => launchUrl(Uri.parse(spec.homepage)),
                  child: Text(
                    '${spec.author} · github.com/${spec.repo}',
                    style: const TextStyle(color: Palette.muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          action,
        ],
      ),
    );
  }

  Future<void> _install(BuildContext context) async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await app.installEngine(spec);
      messenger.showSnackBar(SnackBar(content: Text('${spec.name} 安裝完成')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

/// Threads and hash size for whichever engine is selected.
class _ResourcesPanel extends StatefulWidget {
  const _ResourcesPanel();
  @override
  State<_ResourcesPanel> createState() => _ResourcesPanelState();
}

class _ResourcesPanelState extends State<_ResourcesPanel> {
  late final AppState app = context.read<AppState>();
  late double _threads = app.settings.threads.toDouble();
  late int _hash = app.settings.hashMb;
  static const _hashSizes = [64, 128, 256, 512, 1024, 2048];

  @override
  Widget build(BuildContext context) {
    final maxThreads = defaultThreads() + 2;
    return Panel(
      title: '引擎資源',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('執行緒：${_threads.round()}（這台電腦有 $maxThreads 個）'),
          Slider(
            value: _threads.clamp(1, maxThreads.toDouble()),
            min: 1,
            max: maxThreads.toDouble(),
            divisions: maxThreads > 1 ? maxThreads - 1 : null,
            onChanged: (v) => setState(() => _threads = v),
            onChangeEnd: (v) => app.setEngineResources(threads: v.round()),
          ),
          Row(
            children: [
              const Text('記憶體（Hash）：'),
              DropdownButton<int>(
                value: _hash,
                items: [
                  for (final h in _hashSizes)
                    DropdownMenuItem(value: h, child: Text('$h MB')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _hash = v);
                  app.setEngineResources(hashMb: v);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
