// Экран «Настройки» (шестерёнка справа сверху): всё, что раньше лежало в меню «⋯»,
// плюс выбор ИИ для распознавания еды по фото.
// Пункт, который открывает окно (история, продукты, внешний вид…), закрывает экран
// и возвращает своё имя — главный экран открывает нужное окно (menu() в main.dart).
// Переключатели (ИИ для фото, поверх окон, автозапуск) меняются прямо здесь.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'admin.dart';
import 'fall.dart';
import 'look.dart';
import 'main.dart';
import 'patterns.dart';
import 'photo.dart';
import 'pro.dart';
import 'updater.dart';

class SettingsPage extends StatefulWidget {
  final String email;
  final bool canClear;
  final String dayName;
  const SettingsPage({super.key, required this.email, required this.canClear, required this.dayName});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool onTop = false, autostart = false;

  @override
  void initState() {
    super.initState();
    if (isWin) {
      SharedPreferences.getInstance().then((s) { if (mounted) setState(() => onTop = s.getBool('ontop') ?? false); });
      autostartOn().then((v) { if (mounted) setState(() => autostart = v); }).catchError((_) {});
    }
  }

  void go(String v) => Navigator.pop(context, v);

  Widget section(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: Text(title, style: TextStyle(color: onBg, fontWeight: FontWeight.w600)),
          ),
          glass(r: 26, p: const EdgeInsets.symmetric(vertical: 4), child: Column(children: children)),
        ]),
      );

  Widget item(IconData icon, String title, String v, {Widget? trailing, String? sub}) => ListTile(
        leading: Icon(icon, color: mute),
        title: Text(title),
        subtitle: sub == null ? null : Text(sub, style: TextStyle(color: mute, fontSize: 12)),
        trailing: trailing ?? Icon(Icons.chevron_right, color: mute),
        onTap: () => go(v),
      );

  Widget engineTile(String v, String name, String sub) => RadioListTile<String>(
        value: v,
        groupValue: photoEngine.value,
        onChanged: (x) async {
          if (x == null) return;
          await setPhotoEngine(x);
          if (mounted) setState(() {});
        },
        title: Text(name),
        subtitle: Text(sub, style: TextStyle(color: mute, fontSize: 12)),
      );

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
              if (l.fall != 0) Positioned.fill(child: FallLayer(key: ValueKey('s${l.fall}'), kind: l.fall)),
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 24), children: [
                      Row(children: [
                        IconButton(
                          tooltip: 'Назад',
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.arrow_back, color: onBg),
                        ),
                        const SizedBox(width: 4),
                        Text('Настройки', style: TextStyle(color: onBg, fontSize: 20, fontWeight: FontWeight.w600)),
                      ]),

                      section('Аккаунт', [
                        ListTile(
                          leading: Icon(Icons.workspace_premium_outlined, color: mute),
                          title: const Row(children: [Text('КБЖУfidle '), ProBadge()]),
                          subtitle: Text(isPro ? 'Включён' : 'Что даёт Pro', style: TextStyle(color: mute, fontSize: 12)),
                          trailing: Icon(Icons.chevron_right, color: mute),
                          onTap: () => go('pro'),
                        ),
                        if (isAdmin) item(Icons.admin_panel_settings_outlined, 'Админ: выдать Pro', 'admin'),
                        item(Icons.people_alt_outlined, 'Друзья', 'friends'),
                      ]),

                      section('Еда по фото — какой ИИ распознаёт', [
                        engineTile('gigachat', 'GigaChat (Сбер)', 'Российский, хорошо знает наши блюда.'),
                        engineTile('gemini', 'Gemini (Google)', 'Часто точнее определяет еду и порции.'),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                          child: Text(
                            (isPro ? '' : 'Еда по фото — функция Pro. ') +
                                'Если выбранный ИИ не ответит, приложение само попробует второй.',
                            style: TextStyle(color: mute, fontSize: 12),
                          ),
                        ),
                      ]),

                      section('Дневник', [
                        item(Icons.history, 'История', 'hist'),
                        item(Icons.bookmarks_outlined, 'Мои продукты', 'prod'),
                        item(Icons.bar_chart, isPro ? 'Статистика' : 'Статистика 🔒', 'stats'),
                        item(Icons.file_download_outlined, isPro ? 'Выгрузить в Excel' : 'Выгрузить в Excel 🔒', 'export'),
                        if (widget.canClear)
                          item(Icons.delete_sweep_outlined, 'Очистить день', 'clear', sub: widget.dayName),
                      ]),

                      section('Оформление', [
                        item(Icons.palette_outlined, 'Внешний вид', 'look', sub: 'Темы, фон, размер'),
                      ]),

                      if (isWin)
                        section('Windows', [
                          item(Icons.widgets_outlined, 'Режим виджета', 'widget'),
                          SwitchListTile(
                            secondary: Icon(Icons.flip_to_front_outlined, color: mute),
                            title: const Text('Всегда поверх других окон'),
                            value: onTop,
                            onChanged: (on) async {
                              final s = await SharedPreferences.getInstance();
                              await s.setBool('ontop', on);
                              await applyWindowLayer();
                              if (mounted) setState(() => onTop = on);
                            },
                          ),
                          SwitchListTile(
                            secondary: Icon(Icons.power_settings_new, color: mute),
                            title: const Text('Запуск вместе с Windows'),
                            value: autostart,
                            onChanged: (on) async {
                              try {
                                await setAutostart(on);
                                final v = await autostartOn();
                                if (mounted) setState(() => autostart = v);
                              } catch (_) {}
                            },
                          ),
                        ]),

                      if (updatesSupported)
                        section('Приложение', [
                          item(Icons.system_update_outlined, 'Обновления', 'upd'),
                        ]),

                      section('Выход', [
                        ListTile(
                          leading: Icon(Icons.logout, color: l.skin.err),
                          title: Text('Выйти', style: TextStyle(color: l.skin.err)),
                          subtitle: Text(widget.email, style: TextStyle(color: mute, fontSize: 12)),
                          onTap: () => go('out'),
                        ),
                      ]),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}
