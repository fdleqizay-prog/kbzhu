// Развёрнутая версия: цели, неделя, план тренировок, прогресс в упражнениях, вес, вода, шаги.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'fall.dart';
import 'look.dart';
import 'main.dart';
import 'patterns.dart';
import 'steps.dart';

/// Хранилище «ключ — значение» пользователя (таблица kv в Supabase).
class Kv {
  static Future<dynamic> get(String key) async {
    final r = await sb.from('kv').select('value').eq('key', key).maybeSingle();
    return r?['value'];
  }

  static Future<void> set(String key, dynamic value) async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;
    await sb.from('kv').upsert({'user_id': uid, 'key': key, 'value': value}, onConflict: 'user_id,key');
  }
}

/// Переход в развёрнутую версию: она выезжает слева (как будто страницу потянули вправо).
Route<void> dashRoute(Widget page) => PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) => SlideTransition(
        position: Tween(begin: const Offset(-1, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
        child: child,
      ),
    );

/// Ловит свайп пальцем влево/вправо (мышь не реагирует).
class SwipeArea extends StatefulWidget {
  final Widget child;
  final VoidCallback? onRight, onLeft;
  const SwipeArea({super.key, required this.child, this.onRight, this.onLeft});
  @override
  State<SwipeArea> createState() => _SwipeAreaState();
}

class _SwipeAreaState extends State<SwipeArea> {
  double dx = 0;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        supportedDevices: const {PointerDeviceKind.touch},
        onHorizontalDragStart: (_) => dx = 0,
        onHorizontalDragUpdate: (d) => dx += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if ((dx > 70 && v >= 0) || v > 700) {
            widget.onRight?.call();
          } else if ((dx < -70 && v <= 0) || v < -700) {
            widget.onLeft?.call();
          }
        },
        child: widget.child,
      );
}

const _wd = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

/// Экран развёрнутой версии для телефона (и узких окон).
class DashboardPage extends StatelessWidget {
  final int? steps;
  final double kg;
  const DashboardPage({super.key, this.steps, required this.kg});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Look>(
        valueListenable: look,
        builder: (context, l, _) => Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: l.skin.glass ? l.t.bg : l.skin.bg),
            ),
            child: Stack(fit: StackFit.expand, children: [
              if (l.skin.pattern != null) Positioned.fill(child: CustomPaint(painter: PatternPainter(l.skin.pattern!))),
              if (l.fall != 0) Positioned.fill(child: FallLayer(key: ValueKey('d${l.fall}'), kind: l.fall)),
              SafeArea(
                child: SwipeArea(
                 onLeft: () => Navigator.maybePop(context),
                 child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 16, 0),
                    child: Row(children: [
                      TextButton.icon(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.arrow_back, color: l.skin.onBg ?? l.skin.ink),
                        label: Text('Обычная версия', style: TextStyle(color: l.skin.onBg ?? l.skin.ink)),
                      ),
                      const Spacer(),
                    ]),
                  ),
                  Expanded(child: DashboardPanels(steps: steps, kg: kg)),
                 ]),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// Плашки развёрнутой версии. Сами раскладываются в 1–3 колонки по ширине и листаются.
class DashboardPanels extends StatefulWidget {
  final int? steps;
  final double kg;
  const DashboardPanels({super.key, this.steps, required this.kg});
  @override
  State<DashboardPanels> createState() => _DashState();
}

class _DashState extends State<DashboardPanels> {
  Map<String, dynamic> goals = {'kcal': 2000, 'p': 100, 'f': 70, 'c': 250, 'water': 8, 'glass': 250};
  List<double> weekKcal = List.filled(7, 0);
  List<double> todayT = [0, 0, 0, 0]; // б, ж, у, ккал
  int water = 0;
  Map<String, dynamic> plan = {};
  List<dynamic> done = [];
  int planDay = DateTime.now().weekday;
  List<dynamic> exercises = [];
  String? exSel;
  List<dynamic> exLog = [];
  List<dynamic> weights = [];
  bool loading = true;
  String? err;
  Timer? timer;

  String get todayKey => dkey(today());

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 60), (_) => loadWeek());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  double _n(dynamic x) => x is num ? x.toDouble() : double.tryParse('$x') ?? 0;

  Future<void> load() async {
    try {
      final g = await Kv.get('goals');
      if (g is Map) goals = {...goals, ...Map<String, dynamic>.from(g)};
      final w = await Kv.get('water:$todayKey');
      water = w is num ? w.toInt() : 0;
      final p = await Kv.get('plan');
      plan = p is Map ? Map<String, dynamic>.from(p) : {};
      final d = await Kv.get('done:$todayKey');
      done = d is List ? List.of(d) : [];
      final e = await Kv.get('ex');
      exercises = e is List ? List.of(e) : [];
      if (exercises.isNotEmpty) await selectEx('${(exercises.first as Map)['id']}');
      final ws = await Kv.get('weights');
      weights = ws is List ? List.of(ws) : [];
      await loadWeek();
      err = null;
    } catch (_) {
      err = 'Нет связи с сервером. Если это первый запуск — выполните SQL из обновления в Supabase.';
    }
    loading = false;
    if (mounted) setState(() {});
  }

  Future<void> loadWeek() async {
    try {
      final from = today().subtract(const Duration(days: 6));
      final rows = await sb.from('entries').select('day,grams,p,f,c,kcal').gte('day', dkey(from)) as List;
      final kc = List<double>.filled(7, 0);
      final t = [0.0, 0.0, 0.0, 0.0];
      for (final r in rows) {
        final m = _n(r['grams']) / 100;
        final day = DateTime.parse('${r['day']}');
        final i = DateTime(day.year, day.month, day.day).difference(from).inDays;
        if (i >= 0 && i < 7) kc[i] += _n(r['kcal']) * m;
        if ('${r['day']}' == todayKey) {
          t[0] += _n(r['p']) * m;
          t[1] += _n(r['f']) * m;
          t[2] += _n(r['c']) * m;
          t[3] += _n(r['kcal']) * m;
        }
      }
      weekKcal = kc;
      todayT = t;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> save(String key, dynamic v) async {
    try {
      await Kv.set(key, v);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось сохранить. Проверьте интернет.')));
    }
  }

  Future<void> selectEx(String id) async {
    exSel = id;
    final l = await Kv.get('exlog:$id');
    exLog = l is List ? List.of(l) : [];
    if (mounted) setState(() {});
  }

  // ---------- общие кусочки ----------
  Widget panel(String title, IconData icon, Widget child, {Widget? action}) => glass(
        r: 26,
        p: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 20, color: mute),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            if (action != null) action,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      );

  Widget bar(String label, double v, double goal, Color c, String unit) {
    final k = goal <= 0 ? 0.0 : (v / goal).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: mute, fontSize: 13))),
          Text('${unit == 'ккал' ? fk(v) : f1(v)} / ${unit == 'ккал' ? fk(goal) : f1(goal)} $unit', style: const TextStyle(fontSize: 13)),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: k, minHeight: 8, color: c, backgroundColor: mute.withAlpha(40)),
        ),
      ]),
    );
  }

  Future<Map<String, double>?> numbersDialog(String title, List<(String, String, double?)> fields, {String? hint}) async {
    final ctl = {for (final f in fields) f.$1: TextEditingController(text: f.$3 == null ? '' : f1(f.$3!))};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        title: Text(title),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (hint != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(hint, style: TextStyle(color: mute, fontSize: 13))),
              for (final f in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: ctl[f.$1],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: f.$2, isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                  ),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Сохранить')),
        ],
      ),
    );
    if (ok != true) return null;
    return {for (final f in fields) f.$1: parseNum(ctl[f.$1]!.text) ?? double.nan};
  }

  Future<String?> textDialog(String title, String label) async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        title: Text(title),
        content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Добавить')),
        ],
      ),
    );
    final t = ctl.text.trim();
    return ok == true && t.isNotEmpty ? t : null;
  }

  // ---------- плашки ----------
  Widget goalsPanel() {
    final g = goals;
    final burned = widget.steps == null ? 0.0 : stepKcal(widget.steps!, widget.kg);
    return panel('Цели на сегодня', Icons.flag_outlined,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          bar('Калории', todayT[3], _n(g['kcal']), cK, 'ккал'),
          bar('Белки', todayT[0], _n(g['p']), cP, 'г'),
          bar('Жиры', todayT[1], _n(g['f']), cF, 'г'),
          bar('Углеводы', todayT[2], _n(g['c']), cC, 'г'),
          Text(
            'Осталось ${fk(math.max(0, _n(g['kcal']) - todayT[3] + burned))} ккал'
            '${burned > 0 ? ' (с учётом ≈ ${fk(burned)} ккал, сожжённых шагами)' : ''}',
            style: TextStyle(color: mute, fontSize: 13),
          ),
        ]),
        action: IconButton(
          tooltip: 'Изменить цели',
          icon: Icon(Icons.edit_outlined, size: 18, color: mute),
          onPressed: () async {
            final r = await numbersDialog('Цели на день', [
              ('kcal', 'Калории, ккал', _n(g['kcal'])),
              ('p', 'Белки, г', _n(g['p'])),
              ('f', 'Жиры, г', _n(g['f'])),
              ('c', 'Углеводы, г', _n(g['c'])),
              ('water', 'Вода, стаканов', _n(g['water'])),
            ]);
            if (r == null) return;
            for (final e in r.entries) {
              if (e.value.isFinite && e.value >= 0) goals[e.key] = e.value;
            }
            setState(() {});
            save('goals', goals);
          },
        ));
  }

  Widget weekPanel() {
    final from = today().subtract(const Duration(days: 6));
    final avg = weekKcal.where((x) => x > 0).fold<double>(0, (a, b) => a + b) / math.max(1, weekKcal.where((x) => x > 0).length);
    return panel('Неделя', Icons.bar_chart_rounded,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 140, child: CustomPaint(painter: _Bars(weekKcal, _n(goals['kcal']), cK, mute))),
          const SizedBox(height: 6),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Text(_wd[from.add(Duration(days: i)).weekday - 1],
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: i == 6 ? ink : mute, fontWeight: i == 6 ? FontWeight.w600 : FontWeight.w400)),
              ),
          ]),
          const SizedBox(height: 8),
          Text('В среднем ${fk(avg)} ккал в день · цель ${fk(_n(goals['kcal']))}', style: TextStyle(color: mute, fontSize: 13)),
        ]));
  }

  Widget waterPanel() {
    final goal = _n(goals['water']).round();
    final glassMl = _n(goals['glass']) > 0 ? _n(goals['glass']) : 250.0;
    return panel('Вода', Icons.water_drop_outlined,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (var i = 0; i < math.max(goal, water); i++)
              Icon(i < water ? Icons.water_drop : Icons.water_drop_outlined, color: i < water ? cP : mute.withAlpha(120), size: 26),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text('$water из $goal стаканов · ${fk(water * glassMl)} мл\nстакан ${fk(glassMl)} мл', style: const TextStyle(fontSize: 14))),
            IconButton.outlined(
              tooltip: 'Убрать стакан',
              onPressed: water <= 0 ? null : () { setState(() => water--); save('water:$todayKey', water); },
              icon: const Icon(Icons.remove),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              tooltip: 'Добавить стакан',
              onPressed: () { setState(() => water++); save('water:$todayKey', water); },
              icon: const Icon(Icons.add),
            ),
          ]),
        ]),
        action: IconButton(
          tooltip: 'Объём стакана',
          icon: Icon(Icons.edit_outlined, size: 18, color: mute),
          onPressed: () async {
            final r = await numbersDialog('Объём стакана', [('glass', 'Один стакан, мл', glassMl)],
                hint: 'Сколько миллилитров добавляет одно нажатие «+». Например 200, 250, 330 или 500.');
            final v = r?['glass'];
            if (v == null || !v.isFinite || v < 10 || v > 3000) return;
            setState(() => goals['glass'] = v);
            save('goals', goals);
          },
        ));
  }

  Widget stepsPanel() {
    final s = widget.steps;
    final burned = s == null ? 0.0 : stepKcal(s, widget.kg);
    return panel('Шаги и баланс', Icons.directions_walk,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s == null ? 'Шаги появятся с Android-телефона' : '${s.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} шагов',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Съедено ${fk(todayT[3])} ккал · сожжено шагами ≈ ${fk(burned)} ккал', style: TextStyle(color: mute, fontSize: 13)),
          Text('Баланс: ${fk(todayT[3] - burned)} ккал', style: const TextStyle(fontSize: 14)),
        ]));
  }

  Widget weightPanel() {
    final pts = weights.map((w) => _n((w as Map)['kg'])).toList();
    final last = pts.isEmpty ? null : pts.last;
    final diff = pts.length < 2 ? null : pts.last - pts.first;
    return panel('Вес тела', Icons.monitor_weight_outlined,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (pts.length >= 2) SizedBox(height: 110, child: CustomPaint(painter: _Line(pts.length > 30 ? pts.sublist(pts.length - 30) : pts, cC, mute))),
          if (pts.length < 2)
            Text(pts.isEmpty ? 'Записывайте вес раз в несколько дней — здесь появится график.' : 'Ещё одна запись — и появится график.',
                style: TextStyle(color: mute, fontSize: 13)),
          const SizedBox(height: 8),
          Text(
            last == null ? '' : 'Сейчас ${f1(last)} кг${diff == null ? '' : ' · ${diff >= 0 ? '+' : '−'}${f1(diff.abs())} кг с первой записи'}',
            style: const TextStyle(fontSize: 14),
          ),
        ]),
        action: TextButton.icon(
          onPressed: () async {
            final r = await numbersDialog('Вес сегодня', [('kg', 'Вес, кг', last)], hint: 'Вес также используется для подсчёта калорий за шаги.');
            final kg = r?['kg'];
            if (kg == null || !kg.isFinite || kg < 20 || kg > 300) return;
            weights.removeWhere((w) => (w as Map)['d'] == todayKey);
            weights.add({'d': todayKey, 'kg': kg});
            setState(() {});
            save('weights', weights);
            setBodyKg(kg);
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Записать'),
        ));
  }

  Widget planPanel() {
    final list = (plan['$planDay'] as List?) ?? [];
    final isToday = planDay == DateTime.now().weekday;
    return panel('План тренировок', Icons.fitness_center,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var d = 1; d <= 7; d++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(_wd[d - 1]),
                    selected: planDay == d,
                    onSelected: (_) => setState(() => planDay = d),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(isToday ? 'На сегодня упражнений нет — день отдыха или добавьте их.' : 'Упражнений на этот день нет.',
                  style: TextStyle(color: mute, fontSize: 13)),
            ),
          for (var i = 0; i < list.length; i++)
            Builder(builder: (c) {
              final e = Map<String, dynamic>.from(list[i] as Map);
              final w = _n(e['w']);
              final sub = '${_n(e['sets']).round()} × ${_n(e['reps']).round()}${w > 0 ? ' · ${f1(w)} кг' : ''}';
              final checked = isToday && done.contains(i);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: isToday
                    ? Checkbox(
                        value: checked,
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              done.add(i);
                            } else {
                              done.remove(i);
                            }
                          });
                          save('done:$todayKey', done);
                        },
                      )
                    : Icon(Icons.circle_outlined, size: 18, color: mute),
                title: Text('${e['name']}', style: TextStyle(decoration: checked ? TextDecoration.lineThrough : null)),
                subtitle: Text(sub, style: TextStyle(color: mute, fontSize: 12)),
                trailing: IconButton(
                  tooltip: 'Удалить',
                  icon: Icon(Icons.close, size: 18, color: mute),
                  onPressed: () {
                    setState(() => (plan['$planDay'] as List).removeAt(i));
                    save('plan', plan);
                  },
                ),
              );
            }),
          if (isToday && list.isNotEmpty)
            Text('Выполнено ${done.where((x) => x is int && x < list.length).length} из ${list.length}', style: TextStyle(color: mute, fontSize: 13)),
        ]),
        action: TextButton.icon(
          onPressed: () async {
            final name = await textDialog('Упражнение на ${_wd[planDay - 1]}', 'Название, например «Приседания»');
            if (name == null) return;
            final r = await numbersDialog(name, [('sets', 'Подходы', 3.0), ('reps', 'Повторы', 10.0), ('w', 'Вес, кг (если есть)', null)]);
            if (r == null) return;
            final l = List.of((plan['$planDay'] as List?) ?? []);
            l.add({'name': name, 'sets': r['sets']!.isFinite ? r['sets'] : 3, 'reps': r['reps']!.isFinite ? r['reps'] : 10, 'w': r['w']!.isFinite ? r['w'] : 0});
            setState(() => plan['$planDay'] = l);
            save('plan', plan);
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Упражнение'),
        ));
  }

  Widget progressPanel() {
    final pts = exLog.map((x) => _n((x as Map)['w'])).toList();
    Map? best;
    for (final x in exLog) {
      if (best == null || _n((x as Map)['w']) > _n(best['w'])) best = x as Map;
    }
    final lastRec = exLog.isEmpty ? null : exLog.last as Map;
    return panel('Прогресс в упражнениях', Icons.trending_up,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (exercises.isEmpty)
            Text('Добавьте упражнение, например «Жим лёжа», и записывайте вес и повторы после тренировки.', style: TextStyle(color: mute, fontSize: 13)),
          if (exercises.isNotEmpty)
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in exercises)
                InputChip(
                  label: Text('${(e as Map)['name']}'),
                  selected: exSel == '${e['id']}',
                  onSelected: (_) => selectEx('${e['id']}'),
                  onDeleted: () {
                    setState(() {
                      exercises.remove(e);
                      if (exSel == '${e['id']}') { exSel = null; exLog = []; }
                    });
                    save('ex', exercises);
                  },
                ),
            ]),
          if (exSel != null) ...[
            const SizedBox(height: 10),
            if (pts.length >= 2) SizedBox(height: 110, child: CustomPaint(painter: _Line(pts.length > 30 ? pts.sublist(pts.length - 30) : pts, cF, mute))),
            if (pts.length < 2) Text('Нужно минимум две записи для графика.', style: TextStyle(color: mute, fontSize: 13)),
            const SizedBox(height: 8),
            if (lastRec != null) Text('Последний раз: ${f1(_n(lastRec['w']))} кг × ${_n(lastRec['r']).round()} (${lastRec['d']})', style: const TextStyle(fontSize: 14)),
            if (best != null) Text('Рекорд: ${f1(_n(best['w']))} кг × ${_n(best['r']).round()}', style: TextStyle(color: mute, fontSize: 13)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final r = await numbersDialog('Новый результат', [('w', 'Вес, кг', lastRec == null ? null : _n(lastRec['w'])), ('r', 'Повторы', lastRec == null ? null : _n(lastRec['r']))]);
                  if (r == null || !(r['w']!.isFinite) || !(r['r']!.isFinite)) return;
                  setState(() => exLog.add({'d': todayKey, 'w': r['w'], 'r': r['r']}));
                  save('exlog:$exSel', exLog);
                },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Записать результат'),
              ),
            ),
          ],
        ]),
        action: TextButton.icon(
          onPressed: () async {
            final name = await textDialog('Новое упражнение', 'Название');
            if (name == null) return;
            final id = DateTime.now().millisecondsSinceEpoch.toString();
            setState(() => exercises.add({'id': id, 'name': name}));
            save('ex', exercises);
            selectEx(id);
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Упражнение'),
        ));
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    final panels = [goalsPanel(), weekPanel(), planPanel(), progressPanel(), stepsPanel(), weightPanel(), waterPanel()];
    return LayoutBuilder(builder: (c, box) {
      final cols = (box.maxWidth / 380).floor().clamp(1, 3);
      final columns = List.generate(cols, (_) => <Widget>[]);
      for (var i = 0; i < panels.length; i++) {
        columns[i % cols].add(Padding(padding: const EdgeInsets.only(bottom: 14), child: panels[i]));
      }
      return RefreshIndicator(
        onRefresh: load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (err != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(err!, style: TextStyle(color: skin.err))),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < cols; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: columns[i])),
              ],
            ]),
          ]),
        ),
      );
    });
  }
}

/// Столбики калорий за неделю с линией цели.
class _Bars extends CustomPainter {
  final List<double> v;
  final double goal;
  final Color c, m;
  _Bars(this.v, this.goal, this.c, this.m);

  @override
  void paint(Canvas canvas, Size s) {
    final top = math.max(goal, v.fold<double>(0, math.max)) * 1.15;
    if (top <= 0) return;
    final w = s.width / v.length;
    final p = Paint()..color = c;
    for (var i = 0; i < v.length; i++) {
      final h = v[i] / top * s.height;
      p.color = i == v.length - 1 ? c : c.withAlpha(150);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(i * w + w * .2, s.height - h, w * .6, h), const Radius.circular(6)), p);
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
  bool shouldRepaint(_Bars o) => true;
}

/// Простой линейный график.
class _Line extends CustomPainter {
  final List<double> v;
  final Color c, m;
  _Line(this.v, this.c, this.m);

  @override
  void paint(Canvas canvas, Size s) {
    if (v.length < 2) return;
    var lo = v.reduce(math.min), hi = v.reduce(math.max);
    if (hi - lo < 1) { lo -= 1; hi += 1; }
    Offset pt(int i) => Offset(i / (v.length - 1) * (s.width - 8) + 4, s.height - 6 - (v[i] - lo) / (hi - lo) * (s.height - 12));
    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < v.length; i++) {
      path.lineTo(pt(i).dx, pt(i).dy);
    }
    canvas.drawPath(path, Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round);
    final dot = Paint()..color = c;
    for (var i = 0; i < v.length; i++) {
      canvas.drawCircle(pt(i), i == v.length - 1 ? 4.5 : 2.5, dot);
    }
  }

  @override
  bool shouldRepaint(_Line o) => true;
}
