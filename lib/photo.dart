// Распознавание еды по фото (GigaChat или Gemini через функцию Supabase food-photo).
// Это функция Pro (pro.dart). Сервер дополнительно проверяет лимит фото в день.
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dashboard.dart';
import 'look.dart';
import 'main.dart';
import 'pro.dart';

bool get photoAllowed => isPro;

/// Какой ИИ распознаёт фото: 'gigachat' или 'gemini'. Выбирается в настройках,
/// хранится на телефоне и в аккаунте (таблица kv), чтобы был одинаковым на всех устройствах.
final photoEngine = ValueNotifier<String>('gigachat');
const photoEngines = {'gigachat': 'GigaChat', 'gemini': 'Gemini'};

/// Какой ИИ ответил в последний раз (его имя пишем в запись дневника).
String lastPhotoEngine = 'GigaChat';

Future<void> loadPhotoEngine() async {
  try {
    final v = (await SharedPreferences.getInstance()).getString('photo_engine');
    if (photoEngines.containsKey(v)) photoEngine.value = v!;
  } catch (_) {}
  try {
    final v = await Kv.get('photo_engine');
    if (v is String && photoEngines.containsKey(v)) {
      photoEngine.value = v;
      (await SharedPreferences.getInstance()).setString('photo_engine', v);
    }
  } catch (_) {}
}

Future<void> setPhotoEngine(String v) async {
  if (!photoEngines.containsKey(v)) return;
  photoEngine.value = v;
  try { await (await SharedPreferences.getInstance()).setString('photo_engine', v); } catch (_) {}
  try { await Kv.set('photo_engine', v); } catch (_) {}
}

class PhotoItem {
  String name;
  double grams;
  final Per100 v;
  bool on = true;
  PhotoItem(this.name, this.grams, this.v);
}

// Выбор фото → отправка на сервер → список блюд (или null, если отменили / ошибка показана).
Future<List<PhotoItem>?> recognizeFood(BuildContext context) async {
  ImageSource? src = ImageSource.gallery;
  if (isAndroid || kIsWeb) {
    src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: skin.dialog,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.photo_camera_outlined), title: Text('Сфотографировать'), onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(leading: Icon(Icons.photo_library_outlined), title: Text('Выбрать из галереи'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ]),
      ),
    );
  }
  if (src == null || !context.mounted) return null;

  XFile? file;
  try {
    file = await ImagePicker().pickImage(source: src, maxWidth: 1280, maxHeight: 1280, imageQuality: 80);
  } catch (_) {
    if (context.mounted) _say(context, 'Не удалось открыть камеру или галерею. Разрешите приложению доступ в настройках телефона.');
    return null;
  }
  if (file == null || !context.mounted) return null;
  final bytes = await file.readAsBytes();
  final name = file.name.toLowerCase();
  final mime = name.endsWith('.png') ? 'image/png' : name.endsWith('.webp') ? 'image/webp' : 'image/jpeg';
  if (!context.mounted) return null;

  // Окно «Распознаю…», пока ждём ответ.
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: skin.dialog,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        content: Row(children: [
          SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          SizedBox(width: 18),
          Expanded(child: Text('Распознаю еду на фото…\nЭто занимает 5–20 секунд.')),
        ]),
      ),
    ),
  );

  String? err;
  List<PhotoItem>? items;
  int? left;
  try {
    final body = {'image': base64Encode(bytes), 'mime': mime, 'model': photoEngine.value};
    FunctionResponse r;
    try {
      r = await sb.functions.invoke('food-photo', body: body);
    } on FunctionException catch (e) {
      // В панели Supabase функцию иногда создают с адресом food_photo — пробуем и его.
      if (e.status != 404) rethrow;
      r = await sb.functions.invoke('food_photo', body: body);
    }
    final data = r.data is String ? jsonDecode(r.data as String) : r.data;
    final list = (data is Map ? data['items'] : null) as List?;
    if (data is Map && data['left'] is num) left = (data['left'] as num).toInt();
    if (data is Map) lastPhotoEngine = photoEngines[data['engine']] ?? 'GigaChat';
    if (list == null) {
      err = 'Сервер ответил непонятно. Попробуйте ещё раз.';
    } else {
      items = [
        for (final x in list)
          if (x is Map) PhotoItem('${x['name']}', dn(x['grams']), Per100.of(x)),
      ];
    }
  } on FunctionException catch (e) {
    final d = e.details;
    final m = d is Map ? d['error'] : (d is String ? d : null);
    err = m == null ? 'Ошибка сервера (${e.status}).' : '$m';
    if (e.status == 404) err = 'Функция распознавания ещё не установлена в Supabase.';
  } catch (_) {
    err = 'Нет связи с сервером. Проверьте интернет.';
  }
  if (!context.mounted) return null;
  Navigator.of(context, rootNavigator: true).pop();
  if (err != null) {
    _say(context, err);
    return null;
  }
  if (items!.isEmpty) {
    _say(context, 'Не нашёл еду на фото. Попробуйте снять поближе и при хорошем свете.');
    return null;
  }
  return showDialog<List<PhotoItem>>(context: context, builder: (_) => PhotoReviewDialog(items: items!, left: left));
}

void _say(BuildContext context, String m) => showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('Фото еды'),
        content: Text(m),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('Понятно'))],
      ),
    );

// Экран проверки: что нашлось на фото, граммы можно поправить, лишнее — снять галочку.
class PhotoReviewDialog extends StatefulWidget {
  final List<PhotoItem> items;
  final int? left; // сколько фото осталось сегодня
  const PhotoReviewDialog({super.key, required this.items, this.left});
  @override
  State<PhotoReviewDialog> createState() => _PhotoReviewState();
}

class _PhotoReviewState extends State<PhotoReviewDialog> {
  late final names = [for (final i in widget.items) TextEditingController(text: i.name)];
  late final grams = [for (final i in widget.items) TextEditingController(text: f1(i.grams))];

  @override
  void dispose() {
    for (final c in [...names, ...grams]) {
      c.dispose();
    }
    super.dispose();
  }

  List<PhotoItem> get chosen => [
        for (var i = 0; i < widget.items.length; i++)
          if (widget.items[i].on && (parseNum(grams[i].text) ?? 0) > 0 && names[i].text.trim().isNotEmpty)
            widget.items[i]
              ..name = names[i].text.trim()
              ..grams = parseNum(grams[i].text)!,
      ];

  @override
  Widget build(BuildContext context) {
    double p = 0, f = 0, c = 0, k = 0;
    for (var i = 0; i < widget.items.length; i++) {
      final it = widget.items[i];
      final g = parseNum(grams[i].text) ?? 0;
      if (!it.on || g <= 0) continue;
      p += it.v.p * g / 100; f += it.v.f * g / 100; c += it.v.c * g / 100; k += it.v.k * g / 100;
    }
    final any = widget.items.any((x) => x.on);
    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      backgroundColor: skin.dialog,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text('Что на фото'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Это примерная оценка. Проверьте граммы и снимите галочку с лишнего.', style: TextStyle(color: mute)),
            ),
            for (var i = 0; i < widget.items.length; i++) _row(i),
            Divider(),
            Text('Итого: ${fk(k)} ккал · Б ${f1(p)} · Ж ${f1(f)} · У ${f1(c)}', style: TextStyle(fontWeight: FontWeight.w600)),
            if (widget.left != null)
              Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Фото на сегодня осталось: ${widget.left} из 7', style: TextStyle(color: mute, fontSize: 12)),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text('Отмена')),
        FilledButton(onPressed: any ? () => Navigator.pop(context, chosen) : null, child: Text('Добавить')),
      ],
    );
  }

  Widget _row(int i) {
    final it = widget.items[i];
    final g = parseNum(grams[i].text) ?? 0;
    final m = g / 100;
    return Opacity(
      opacity: it.on ? 1 : 0.45,
      child: Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Checkbox(value: it.on, onChanged: (v) => setState(() => it.on = v ?? false)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: names[i],
                    decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Название'),
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                SizedBox(width: 8),
                SizedBox(
                  width: 84,
                  child: TextField(
                    controller: grams[i],
                    keyboardType: TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true, suffixText: 'г',
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ]),
              SizedBox(height: 4),
              Text('${fk(it.v.k * m)} ккал · Б ${f1(it.v.p * m)} · Ж ${f1(it.v.f * m)} · У ${f1(it.v.c * m)}',
                  style: TextStyle(color: mute, fontSize: 13)),
            ]),
          ),
        ]),
      ),
    );
  }
}
