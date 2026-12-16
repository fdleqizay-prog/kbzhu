// КБЖУfidle Pro: кто получает Pro, экран «Что даёт Pro», статистика за период и выгрузка дневника.
// Оплаты пока нет: Pro есть у аккаунтов из proEmails и у тех, кому его выдал администратор
// (сервер отвечает на is_pro(), см. setup.sql). Позже туда же будет писать оплата через ЮKassa.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dashboard.dart';
import 'look.dart';
import 'main.dart';
import 'save_web_stub.dart' if (dart.library.js_interop) 'save_web.dart';

const proEmails = ['fdleqizay@gmail.com'];

/// Есть ли у текущего пользователя Pro.
final proNow = ValueNotifier<bool>(false);

bool get isPro => proNow.value;

/// Проверить Pro: сначала по списку, затем у сервера (если там уже есть функция is_pro).
/// Вызывается при запуске и каждый раз, когда приложение снова открывают.
Future<void> refreshPro() async {
  final email = (sb.auth.currentUser?.email ?? '').toLowerCase();
  if (email.isEmpty) {
    proNow.value = false;
    return;
  }
  if (proEmails.contains(email)) {
    proNow.value = true;
    return;
  }
  try {
    final r = await sb.rpc('is_pro');
    proNow.value = r == true;
  } catch (_) {
    // Нет связи или функции на сервере ещё нет — оставляем как было.
  }
}

/// Небольшая плашка «PRO».
class ProBadge extends StatelessWidget {
  final double size;
  const ProBadge({super.key, this.size = 11});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * .55, vertical: size * .15),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFFFB547), Color(0xFFFF6A3D)]),
          borderRadius: BorderRadius.circular(size),
        ),
        child: Text('PRO', style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w800, letterSpacing: .6)),
      );
}

const _features = <(IconData, String, String, bool)>[
  (Icons.photo_camera_outlined, 'Еда по фото', 'Сфотографируйте тарелку — блюда и КБЖУ посчитаются сами. До 7 фото в день', true),
  (Icons.insights_outlined, 'Статистика за месяц и год', 'Средние калории и БЖУ, дни в цели, изменение веса', true),
  (Icons.table_chart_outlined, 'Выгрузка в Excel', 'Весь дневник одним файлом: можно показать тренеру или врачу', true),
  (Icons.menu_book_outlined, 'Свои рецепты', 'КБЖУ блюда из нескольких продуктов на порцию', false),
  (Icons.local_fire_department_outlined, 'Больше спасений огонька', '5 в месяц вместо 2', false),
  (Icons.fitness_center_outlined, 'Программы тренировок', 'Готовые планы на 4–8 недель', false),
];

/// Экран «КБЖУfidle Pro».
Future<void> showProScreen(BuildContext context) => showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          Text('КБЖУfidle'),
          ProBadge(size: 14),
        ]),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: skin.accent.withAlpha(30), borderRadius: BorderRadius.circular(16)),
                child: Text(
                  isPro ? 'Pro включён на этом аккаунте. Спасибо!' : 'Pro сейчас в тестировании. Оформить подписку можно будет совсем скоро.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 10),
              for (final f in _features)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(f.$1, color: f.$4 ? skin.accent : mute),
                  title: Text(f.$2 + (f.$4 ? '' : ' · скоро')),
                  subtitle: Text(f.$3, style: TextStyle(color: mute, fontSize: 12)),
                ),
              const SizedBox(height: 4),
              Text('Всё бесплатное остаётся бесплатным: дневник, поиск и штрихкоды, цели, вода, вес, шаги, виджет и друзья.',
                  style: TextStyle(color: mute, fontSize: 12)),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Закрыть'))],
      ),
    );

/// true — Pro есть. Иначе показывает экран Pro и возвращает false.
Future<bool> needPro(BuildContext context) async {
  if (isPro) return true;
  await showProScreen(context);
  return false;
}

// ---------- статистика ----------

class _Day {
  double p = 0, f = 0, c = 0, k = 0;
}

Future<void> showStats(BuildContext context) async {
  if (!await needPro(context)) return;
  if (!context.mounted) return;
  final from = today().subtract(const Duration(days: 364));
  final by = <String, _Day>{};
  Map goals = {};
  List weights = [];
  String? err;
  try {
    final rows = await _allEntries('day,grams,p,f,c,kcal', from: from);
    for (final m in rows) {
      final g = dn(m['grams']) / 100;
      final d = by.putIfAbsent('${m['day']}', () => _Day());
      d.p += dn(m['p']) * g; d.f += dn(m['f']) * g; d.c += dn(m['c']) * g; d.k += dn(m['kcal']) * g;
    }
    final gl = await Kv.get('goals');
    if (gl is Map) goals = gl;
    final ws = await Kv.get('weights');
    if (ws is List) weights = ws;
  } catch (_) {
    err = 'Нет связи с сервером.';
  }
  if (!context.mounted) return;
  var span = 30;
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final start = today().subtract(Duration(days: span - 1));
      final days = [for (var i = 0; i < span; i++) start.add(Duration(days: i))];
      final logged = [for (final d in days) if (by.containsKey(dkey(d))) by[dkey(d)]!];
      double avg(double Function(_Day) f) => logged.isEmpty ? 0 : logged.map(f).reduce((a, b) => a + b) / logged.length;
      final goalK = dn(goals['kcal']);
      final inGoal = goalK <= 0 ? null : logged.where((d) => (d.k - goalK).abs() <= goalK * .1).length;
      // Столбики: по дням для месяца, по неделям для 3 месяцев и года.
      final step = span <= 31 ? 1 : 7;
      final bars = <double>[];
      for (var i = 0; i < days.length; i += step) {
        final part = [for (var j = i; j < math.min(i + step, days.length); j++) by[dkey(days[j])]].whereType<_Day>().toList();
        bars.add(part.isEmpty ? 0 : part.map((d) => d.k).reduce((a, b) => a + b) / part.length);
      }
      final ws = weights
          .whereType<Map>()
          .where((w) => '${w['d']}'.compareTo(dkey(start)) >= 0)
          .toList()
        ..sort((a, b) => '${a['d']}'.compareTo('${b['d']}'));
      final dw = ws.length >= 2 ? dn(ws.last['kg']) - dn(ws.first['kg']) : null;

      Widget row(String a, String b) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [Expanded(child: Text(a, style: TextStyle(color: mute))), Text(b, style: const TextStyle(fontWeight: FontWeight.w600))]),
          );

      return AlertDialog(
        backgroundColor: skin.dialog,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Row(children: [const Expanded(child: Text('Статистика')), const ProBadge()]),
        content: SizedBox(
          width: 380,
          child: err != null
              ? Text(err)
              : SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 30, label: Text('Месяц')),
                        ButtonSegment(value: 91, label: Text('3 мес')),
                        ButtonSegment(value: 365, label: Text('Год')),
                      ],
                      selected: {span},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => set(() => span = s.first),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(height: 120, child: CustomPaint(painter: _StatBars(bars, goalK, cK, mute))),
                    Text(step == 1 ? 'Калории по дням' : 'Калории: среднее за неделю', textAlign: TextAlign.center, style: TextStyle(color: mute, fontSize: 12)),
                    const SizedBox(height: 10),
                    row('Дней с записями', '${logged.length} из $span'),
                    if (inGoal != null) row('Дней в цели по калориям (±10%)', '$inGoal'),
                    row('В среднем калорий', '${fk(avg((d) => d.k))} ккал${goalK > 0 ? ' / ${fk(goalK)}' : ''}'),
                    row('Белки', '${f1(avg((d) => d.p))} г${dn(goals['p']) > 0 ? ' / ${f1(dn(goals['p']))}' : ''}'),
                    row('Жиры', '${f1(avg((d) => d.f))} г${dn(goals['f']) > 0 ? ' / ${f1(dn(goals['f']))}' : ''}'),
                    row('Углеводы', '${f1(avg((d) => d.c))} г${dn(goals['c']) > 0 ? ' / ${f1(dn(goals['c']))}' : ''}'),
                    if (dw != null) row('Вес', '${dw > 0 ? '+' : ''}${f1(dw)} кг (${f1(dn(ws.first['kg']))} → ${f1(dn(ws.last['kg']))})'),
                    const SizedBox(height: 6),
                    Text('Средние считаются только по дням, где есть записи.', style: TextStyle(color: mute, fontSize: 12)),
                  ]),
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Закрыть'))],
      );
    }),
  );
}

class _StatBars extends CustomPainter {
  final List<double> v;
  final double goal;
  final Color c, m;
  _StatBars(this.v, this.goal, this.c, this.m);

  @override
  void paint(Canvas canvas, Size s) {
    if (v.isEmpty) return;
    final top = math.max(goal, v.fold<double>(0, math.max)) * 1.15;
    if (top <= 0) return;
    final w = s.width / v.length;
    final p = Paint()..color = c.withAlpha(190);
    for (var i = 0; i < v.length; i++) {
      final h = v[i] / top * s.height;
      if (h <= 0) continue;
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(i * w + w * .15, s.height - h, w * .7, h), Radius.circular(math.min(4, w * .3))), p);
    }
    if (goal > 0) {
      final y = s.height - goal / top * s.height;
      final g = Paint()
        ..color = m
        ..strokeWidth = 1;
      for (var x = 0.0; x < s.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, s.width), y), g);
      }
    }
  }

  @override
  bool shouldRepaint(_StatBars o) => true;
}

// ---------- выгрузка ----------

/// Все записи пользователя (по 1000 штук за запрос).
Future<List> _allEntries(String cols, {DateTime? from}) async {
  final out = [];
  for (var at = 0;; at += 1000) {
    var q = sb.from('entries').select(cols);
    if (from != null) q = q.gte('day', dkey(from));
    final part = await q.order('day').order('created_at').range(at, at + 999) as List;
    out.addAll(part);
    if (part.length < 1000) break;
  }
  return out;
}

String _num(double x) {
  final r = (x * 10).round() / 10;
  return r == r.roundToDouble() ? '${r.round()}' : r.toStringAsFixed(1).replaceAll('.', ',');
}

String _cell(String s) => s.contains(';') || s.contains('"') || s.contains('\n') ? '"${s.replaceAll('"', '""')}"' : s;

/// Выгрузить весь дневник в CSV (открывается в Excel). Возвращает текст для подсказки или null.
Future<String?> exportDiary(BuildContext context) async {
  if (!await needPro(context)) return null;
  List rows;
  try {
    rows = await _allEntries('day,name,grams,p,f,c,kcal,created_at');
  } catch (_) {
    return 'Нет связи с сервером.';
  }
  if (rows.isEmpty) return 'Дневник пока пустой.';
  final b = StringBuffer('﻿Дата;Продукт;Граммы;Белки, г;Жиры, г;Углеводы, г;Калории\r\n');
  for (final m in rows) {
    final g = dn(m['grams']);
    final k = g / 100;
    b.write([
      '${m['day']}',
      _cell('${m['name']}'),
      _num(g),
      _num(dn(m['p']) * k),
      _num(dn(m['f']) * k),
      _num(dn(m['c']) * k),
      '${(dn(m['kcal']) * k).round()}',
    ].join(';'));
    b.write('\r\n');
  }
  final bytes = utf8.encode(b.toString());
  final name = 'kbzhufidle-${dkey(today())}.csv';
  try {
    if (!kIsWeb && Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? '.';
      var dir = Directory('$home\\Downloads');
      if (!dir.existsSync()) dir = Directory(home);
      final path = '${dir.path}\\$name';
      await File(path).writeAsBytes(bytes);
      try { await Process.run('explorer.exe', ['/select,', path]); } catch (_) {}
      return 'Сохранено: $path';
    }
    if (kIsWeb) {
      downloadOnWeb(bytes, name, 'text/csv');
      return 'Файл $name скачан.';
    }
    // Android: сохраняем во временную папку и открываем «Поделиться» (почта, мессенджер, Диск).
    const ch = MethodChannel('kbzhu/steps');
    final cache = await ch.invokeMethod<String>('cacheDir');
    final dir = Directory('$cache/updates');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes);
    await ch.invokeMethod('shareFile', {'path': f.path, 'mime': 'text/csv'});
    return null;
  } catch (e) {
    return 'Не удалось сохранить файл.';
  }
}
