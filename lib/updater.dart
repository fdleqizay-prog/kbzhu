// Автообновление (Windows и Android) из GitHub Releases.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'look.dart';

/// Версия и репозиторий подставляются при сборке на GitHub.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.0.0');
const appRepo = String.fromEnvironment('GITHUB_REPO', defaultValue: 'fdleqizay-prog/kbzhu');

bool get updatesSupported => isWin || isAndroid;

Future<bool> autoUpdateOn() async => (await SharedPreferences.getInstance()).getBool('auto_update') ?? true;
Future<void> setAutoUpdate(bool on) async => (await SharedPreferences.getInstance()).setBool('auto_update', on);

class UpdateInfo {
  final String version, url;
  UpdateInfo(this.version, this.url);
}

List<int> _parts(String v) =>
    v.replaceFirst(RegExp(r'^[vV]'), '').split('.').map((x) => int.tryParse(x.replaceAll(RegExp(r'\D'), '')) ?? 0).toList();

bool _newer(String a, String b) {
  final x = _parts(a), y = _parts(b);
  for (var i = 0; i < 3; i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p > q;
  }
  return false;
}

/// Свежая версия на GitHub, если она новее установленной. Исключение — нет связи.
Future<UpdateInfo?> checkUpdate() async {
  if (!updatesSupported) return null;
  final r = await http.get(Uri.parse('https://api.github.com/repos/$appRepo/releases/latest'),
      headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 15));
  if (r.statusCode == 404) return null;
  if (r.statusCode != 200) throw Exception('http ${r.statusCode}');
  final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final tag = '${j['tag_name'] ?? ''}';
  if (tag.isEmpty || !_newer(tag, appVersion)) return null;
  final suffix = isWin ? '-windows.zip' : '-android.apk';
  for (final a in (j['assets'] as List? ?? const [])) {
    if (a is Map && '${a['name']}'.endsWith(suffix)) {
      return UpdateInfo(tag.replaceFirst(RegExp(r'^[vV]'), ''), '${a['browser_download_url']}');
    }
  }
  return null;
}

const _ch = MethodChannel('kbzhu/steps'); // общий канал с MainActivity

/// Скачивает файл, сообщая прогресс 0..1.
Future<File> _download(String url, String path, void Function(double) progress) async {
  final client = http.Client();
  try {
    final res = await client.send(http.Request('GET', Uri.parse(url)));
    if (res.statusCode != 200) throw Exception('http ${res.statusCode}');
    final total = res.contentLength ?? 0;
    final f = File(path);
    await f.parent.create(recursive: true);
    final sink = f.openWrite();
    var got = 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) progress(got / total);
    }
    await sink.close();
    return f;
  } finally {
    client.close();
  }
}

/// Скачивает и ставит обновление. На Windows приложение перезапустится само.
Future<void> installUpdate(UpdateInfo u, void Function(double) progress) async {
  if (isWin) {
    final tmp = Directory('${Directory.systemTemp.path}\\kbzhu_update');
    if (await tmp.exists()) await tmp.delete(recursive: true);
    final zip = await _download(u.url, '${tmp.path}\\update.zip', progress);
    final exe = Platform.resolvedExecutable;
    final dir = File(exe).parent.path;
    final name = exe.split('\\').last;
    String q(String s) => s.replaceAll("'", "''");
    final log = '${tmp.path}\\update.log';
    final script = '''
\$ErrorActionPreference = 'Continue'
Start-Transcript -Path '${q(log)}' -Force | Out-Null
# 1. ждём, пока старая версия полностью закроется
Wait-Process -Id $pid -Timeout 60 -ErrorAction SilentlyContinue
for (\$i = 0; \$i -lt 60; \$i++) {
  try { \$f = [IO.File]::Open('${q(exe)}', 'Open', 'ReadWrite', 'None'); \$f.Close(); break } catch { Start-Sleep -Milliseconds 500 }
}
# 2. быстро распаковываем архив
Add-Type -AssemblyName System.IO.Compression.FileSystem
\$x = '${q(tmp.path)}\\x'
if (Test-Path \$x) { Remove-Item \$x -Recurse -Force }
[IO.Compression.ZipFile]::ExtractToDirectory('${q(zip.path)}', \$x)
\$src = Join-Path \$x 'KBZHU'
if (-not (Test-Path \$src)) { \$src = \$x }
# 3. заменяем файлы программы целиком, включая папку data
robocopy \$src '${q(dir)}' /E /R:10 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
Stop-Transcript | Out-Null
# 4. запускаем обновлённую версию
Start-Process -FilePath '${q(exe)}'
''';
    final ps = File('${tmp.path}\\update.ps1');
    // UTF-8 с BOM, чтобы PowerShell верно прочитал русские буквы в путях.
    await ps.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(script)]);
    await Process.start('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ps.path],
        mode: ProcessStartMode.detached);
    try { await windowManager.destroy(); } catch (_) {}
    exit(0);
  }
  if (isAndroid) {
    final cache = await _ch.invokeMethod<String>('cacheDir');
    final apk = await _download(u.url, '$cache/updates/kbzhu.apk', progress);
    await _ch.invokeMethod('installApk', {'path': apk.path});
  }
}

/// Окно «Доступно обновление» с прогрессом скачивания.
Future<void> offerUpdate(BuildContext context, UpdateInfo u) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: skin.dialog,
      title: const Text('Доступно обновление'),
      content: Text('Новая версия ${u.version} (у вас $appVersion). Обновить сейчас?'
          '${isAndroid ? '\n\nТелефон попросит подтвердить установку.' : '\n\nПриложение закроется и откроется уже обновлённым.'}'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Позже')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Обновить')),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final prog = ValueNotifier<double?>(null);
  var failed = false;
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      backgroundColor: skin.dialog,
      title: const Text('Скачиваю обновление'),
      content: ValueListenableBuilder<double?>(
        valueListenable: prog,
        builder: (c, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: v),
          const SizedBox(height: 8),
          Text(v == null ? '' : '${(v * 100).round()}%'),
        ]),
      ),
    ),
  );
  try {
    await installUpdate(u, (v) => prog.value = v);
  } catch (_) {
    failed = true;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  if (failed && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось скачать обновление. Проверьте интернет.')));
  }
}

/// Окно настроек обновлений.
class UpdatesDialog extends StatefulWidget {
  const UpdatesDialog({super.key});
  @override
  State<UpdatesDialog> createState() => _UpdatesDialogState();
}

class _UpdatesDialogState extends State<UpdatesDialog> {
  bool on = true, busy = false;
  String? msg;

  @override
  void initState() {
    super.initState();
    autoUpdateOn().then((v) { if (mounted) setState(() => on = v); });
  }

  Future<void> checkNow() async {
    setState(() { busy = true; msg = null; });
    UpdateInfo? u;
    var err = false;
    try { u = await checkUpdate(); } catch (_) { err = true; }
    if (!mounted) return;
    setState(() {
      busy = false;
      msg = err ? 'Нет связи с GitHub.' : (u == null ? 'У вас последняя версия.' : null);
    });
    if (u != null) Navigator.pop(context, u); // окно обновления откроет главный экран
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: skin.dialog,
        title: const Text('Обновления'),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Установлена версия $appVersion', style: TextStyle(color: skin.mute)),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Проверять обновления автоматически'),
              subtitle: Text('При запуске и раз в несколько часов', style: TextStyle(color: skin.mute, fontSize: 12)),
              value: on,
              onChanged: (v) { setState(() => on = v); setAutoUpdate(v); },
            ),
            if (msg != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(msg!)),
          ]),
        ),
        actions: [
          TextButton(onPressed: busy ? null : checkNow, child: Text(busy ? 'Проверяю…' : 'Проверить сейчас')),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Готово')),
        ],
      );
}
