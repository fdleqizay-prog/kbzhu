// Внешний вид: тема, размер интерфейса, прозрачность окна и виджета.
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'skins.dart';
export 'skins.dart';

bool get isWin => !kIsWeb && Platform.isWindows;
bool get isAndroid => !kIsWeb && Platform.isAndroid;

class ThemeSpec {
  final String name;
  final List<Color> bg;
  final Color accent;
  final int widget; // цвет фона виджета на телефоне (ARGB)
  const ThemeSpec(this.name, this.bg, this.accent, this.widget);
}

const themes = <ThemeSpec>[
  ThemeSpec('Ночь', [Color(0xFF4A5B80), Color(0xFF242E44), Color(0xFF1B2232), Color(0xFF34446A)], Color(0xFFA98BFF), 0xFF222B3E),
  ThemeSpec('Океан', [Color(0xFF2A7A9C), Color(0xFF123852), Color(0xFF0B2236), Color(0xFF1C5274)], Color(0xFF7CC4FF), 0xFF10304A),
  ThemeSpec('Фиолет', [Color(0xFF7B55B0), Color(0xFF33215A), Color(0xFF1F1438), Color(0xFF543384)], Color(0xFFC6A8FF), 0xFF2C1D48),
  ThemeSpec('Лес', [Color(0xFF468A66), Color(0xFF1E4232), Color(0xFF12281E), Color(0xFF30654C)], Color(0xFF6FDC7A), 0xFF1A3A2C),
  ThemeSpec('Закат', [Color(0xFFB06A52), Color(0xFF552E32), Color(0xFF2E1A22), Color(0xFF7A4040)], Color(0xFFFFA25C), 0xFF44262C),
  ThemeSpec('Графит', [Color(0xFF55565C), Color(0xFF2C2C31), Color(0xFF1C1C20), Color(0xFF3E3F45)], Color(0xFFC4C6D0), 0xFF27272C),
];

class Look {
  final double scale, opacity, widgetAlpha;
  final int theme;
  final int fall; // 0 — выкл, 1 — снег, 2 — листья, 3 — сакура
  final int style; // стиль оформления, см. skins
  const Look({this.scale = 1, this.theme = 0, this.opacity = 1, this.widgetAlpha = .9, this.fall = 0, this.style = 0});
  Skin get skin => skins[style.clamp(0, skins.length - 1)];
  ThemeSpec get t => themes[theme.clamp(0, themes.length - 1)];
  Look copy({double? scale, int? theme, double? opacity, double? widgetAlpha, int? fall, int? style}) => Look(
        scale: scale ?? this.scale, theme: theme ?? this.theme,
        opacity: opacity ?? this.opacity, widgetAlpha: widgetAlpha ?? this.widgetAlpha, fall: fall ?? this.fall,
        style: style ?? this.style);
}

final look = ValueNotifier<Look>(const Look());

/// Текущий стиль оформления.
Skin get skin => look.value.skin;

Future<void> loadLook() async {
  try {
    final s = await SharedPreferences.getInstance();
    look.value = Look(
      scale: s.getDouble('look_scale') ?? 1,
      theme: s.getInt('look_theme') ?? 0,
      opacity: s.getDouble('look_opacity') ?? 1,
      widgetAlpha: s.getDouble('look_walpha') ?? .9,
      fall: s.getInt('look_fall') ?? 0,
      style: s.getInt('look_style') ?? 0,
    );
  } catch (_) {}
}

Future<void> setLook(Look l) async {
  final old = look.value;
  look.value = l;
  try {
    final s = await SharedPreferences.getInstance();
    await s.setDouble('look_scale', l.scale);
    await s.setInt('look_theme', l.theme);
    await s.setDouble('look_opacity', l.opacity);
    await s.setDouble('look_walpha', l.widgetAlpha);
    await s.setInt('look_fall', l.fall);
    await s.setInt('look_style', l.style);
  } catch (_) {}
  if (old.opacity != l.opacity) await applyWindowOpacity();
  if (old.theme != l.theme || old.widgetAlpha != l.widgetAlpha || old.style != l.style || old.fall != l.fall) await syncWidgetLook();
}

Future<void> applyWindowOpacity() async {
  if (!isWin) return;
  try { await windowManager.setOpacity(look.value.opacity.clamp(.3, 1.0)); } catch (_) {}
}

String _argb(Color c) => '${c.toARGB32()}';

/// Цвета и прозрачность виджета на телефоне — как у выбранного стиля.
Future<void> syncWidgetLook() async {
  if (!isAndroid) return;
  final l = look.value, k = l.skin;
  String list(List<Color> cs) => cs.map(_argb).join(',');
  final bgGrad = k.glass ? l.t.bg : k.bg;
  final btnGrad = k.glass
      ? [const Color(0x29FFFFFF), l.t.accent.withAlpha(0x4D)]
      : (k.btnGrad ?? [k.btnFill, k.btnFill]);
  final data = <String, String>{
    'bg_grad': list(bgGrad),
    'card': _argb(k.cardFill),
    'bg_alpha': '${(l.widgetAlpha * 255).round()}',
    'tile_alpha': '${(k.tileFill.a * 255).round().clamp(0, 255)}',
    'ink': _argb(k.ink),
    'mute': _argb(k.mute),
    'color_values': k.colorValues ? '1' : '0',
    'btn_grad': list(btnGrad),
    'btn_r': '${k.btnR.clamp(2, 20)}',
    'btn_text': _argb(k.btnText),
    'fall': '${l.fall}',
    'snow': _argb(k.dark ? const Color(0xFFFFFFFF) : const Color(0xFF9FB0C8)),
  };
  if (k.cardEdge != null) data['card_edge'] = _argb(k.cardEdge!);
  if (k.btnEdge != null) data['btn_edge'] = _argb(k.btnEdge!);
  for (var i = 0; i < 4; i++) {
    data['dot$i'] = _argb(k.dots[i]);
    data['tile$i'] = _argb((k.tileTints?[i] ?? k.tileFill).withAlpha(255));
  }
  try {
    for (final e in data.entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }
    for (final key in ['card_edge', 'btn_edge']) {
      if (!data.containsKey(key)) await HomeWidget.saveWidgetData<String>(key, null);
    }
    await HomeWidget.updateWidget(qualifiedAndroidName: 'ru.kbzhu.kbzhu.KbzhuWidget');
  } catch (_) {}
}

/// Масштабирует весь интерфейс, включая окна и списки.
Widget scaled(BuildContext context, Widget child) => ValueListenableBuilder<Look>(
      valueListenable: look,
      builder: (c, l, _) {
        final s = l.scale;
        if (s == 1) return child;
        final mq = MediaQuery.of(c);
        return LayoutBuilder(
          builder: (c, box) => FittedBox(
            fit: BoxFit.fill,
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: box.maxWidth / s,
              height: box.maxHeight / s,
              child: MediaQuery(
                data: mq.copyWith(
                  size: mq.size / s,
                  padding: mq.padding / s,
                  viewPadding: mq.viewPadding / s,
                  viewInsets: mq.viewInsets / s,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );

/// Окно настроек внешнего вида. Изменения видны сразу.
class LookDialog extends StatelessWidget {
  const LookDialog({super.key});

  Widget title(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Look>(
        valueListenable: look,
        builder: (c, l, _) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          backgroundColor: l.skin.dialog,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: const Text('Внешний вид'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                title('Обычные темы'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < skins.length; i++)
                    if (!skins[i].special)
                      ChoiceChip(
                        label: Text(skins[i].name),
                        selected: l.style == i,
                        onSelected: (_) => setLook(l.copy(style: i)),
                      ),
                ]),
                title('Нестандартные темы'),
                Text('Свои шрифты и рисунки фона. Шрифт скачивается из интернета при первом выборе.',
                    style: TextStyle(fontSize: 12, color: l.skin.mute)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < skins.length; i++)
                    if (skins[i].special)
                      ChoiceChip(
                        label: Text(skins[i].name),
                        selected: l.style == i,
                        onSelected: (_) => setLook(l.copy(style: i)),
                      ),
                ]),
                if (l.skin.glass) title('Цвет стекла'),
                if (l.skin.glass) Wrap(spacing: 10, runSpacing: 10, children: [
                  for (var i = 0; i < themes.length; i++)
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setLook(l.copy(theme: i)),
                      child: SizedBox(
                        width: 64,
                        child: Column(children: [
                          Container(
                            width: 44, height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: themes[i].bg),
                              border: Border.all(color: i == l.theme ? themes[i].accent : const Color(0x33FFFFFF), width: i == l.theme ? 3 : 1),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(themes[i].name, style: const TextStyle(fontSize: 12)),
                        ]),
                      ),
                    ),
                ]),
                title('Эффект на фоне'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in const [(0, 'Выключен'), (1, 'Снегопад'), (2, 'Листопад'), (3, 'Сакура')])
                    ChoiceChip(
                      label: Text(e.$2),
                      selected: l.fall == e.$1,
                      onSelected: (_) => setLook(l.copy(fall: e.$1)),
                    ),
                ]),
                title('Размер интерфейса: ${(l.scale * 100).round()}%'),
                Slider(
                  value: l.scale, min: .8, max: 1.3, divisions: 10,
                  label: '${(l.scale * 100).round()}%',
                  onChanged: (v) => setLook(l.copy(scale: double.parse(v.toStringAsFixed(2)))),
                ),
                if (isWin) ...[
                  title('Прозрачность окна: ${(100 - l.opacity * 100).round()}%'),
                  Slider(
                    value: l.opacity, min: .3, max: 1, divisions: 14,
                    onChanged: (v) => setLook(l.copy(opacity: double.parse(v.toStringAsFixed(2)))),
                  ),
                  Text('Сквозь окно будет виден рабочий стол.', style: TextStyle(fontSize: 12, color: l.skin.mute)),
                ],
                if (isAndroid) ...[
                  title('Прозрачность виджета: ${(100 - l.widgetAlpha * 100).round()}%'),
                  Slider(
                    value: l.widgetAlpha, min: 0, max: 1, divisions: 20,
                    onChanged: (v) => setLook(l.copy(widgetAlpha: double.parse(v.toStringAsFixed(2)))),
                  ),
                  Text('Фон виджета на главном экране. 100% — только цифры, без фона.', style: TextStyle(fontSize: 12, color: l.skin.mute)),
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => setLook(const Look()), child: const Text('Сбросить')),
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Готово')),
          ],
        ),
      );
}
