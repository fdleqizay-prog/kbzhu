// Шагомер (Android): датчик шагов телефона, счёт за сегодня.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'look.dart';

String _dkey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class StepCounter {
  static const _m = MethodChannel('kbzhu/steps');
  static const _e = EventChannel('kbzhu/steps/stream');

  /// Шаги за сегодня на этом телефоне (null — ещё нет данных).
  void Function(int steps)? onSteps;
  StreamSubscription? _sub;

  /// Запускает подсчёт. Возвращает текст ошибки или null.
  Future<String?> start() async {
    if (!isAndroid) return null;
    try {
      if (await _m.invokeMethod<bool>('available') != true) return 'В телефоне нет датчика шагов.';
      if (await _m.invokeMethod<bool>('permission') != true) {
        return 'Нет разрешения «Физическая активность». Разрешите его приложению КБЖУfidle в настройках телефона.';
      }
      _sub ??= _e.receiveBroadcastStream().listen((v) => _on((v as num).toInt()), onError: (_) {});
      return null;
    } catch (_) {
      return 'Шагомер недоступен.';
    }
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
  }

  // Датчик отдаёт шаги с момента включения телефона. Считаем разницу
  // с первым значением за день и учитываем перезагрузку телефона.
  Future<void> _on(int total) async {
    final p = await SharedPreferences.getInstance();
    final today = _dkey(DateTime.now());
    var base = p.getInt('st_base') ?? total;
    var acc = p.getInt('st_acc') ?? 0;
    final last = p.getInt('st_last') ?? total;
    if (p.getString('st_day') != today) {
      base = total;
      acc = 0;
      await p.setString('st_day', today);
    } else if (total < last) {
      acc += last - base; // телефон перезагрузили: счётчик начался с нуля
      base = 0;
    }
    await p.setInt('st_base', base);
    await p.setInt('st_acc', acc);
    await p.setInt('st_last', total);
    onSteps?.call(acc + total - base);
  }

  /// Шаги за сегодня, сохранённые на этом телефоне.
  static Future<int?> savedToday() async {
    final p = await SharedPreferences.getInstance();
    if (p.getString('st_day') != _dkey(DateTime.now())) return null;
    final base = p.getInt('st_base'), last = p.getInt('st_last');
    if (base == null || last == null) return null;
    return (p.getInt('st_acc') ?? 0) + last - base;
  }
}

/// Вес тела для подсчёта калорий за шаги (хранится на устройстве).
Future<double> bodyKg() async => (await SharedPreferences.getInstance()).getDouble('body_kg') ?? 70;
Future<void> setBodyKg(double kg) async => (await SharedPreferences.getInstance()).setDouble('body_kg', kg);

/// Примерно: 0,5 ккал на каждый килограмм веса за 1000 шагов.
double stepKcal(int steps, double kg) => steps * kg * 0.0005;
