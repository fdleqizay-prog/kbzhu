import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart';

import 'dashboard.dart';
import 'fall.dart';
import 'foods.dart';
import 'patterns.dart';
import 'photo.dart';
import 'pro.dart';
import 'admin.dart';
import 'look.dart';
import 'scan.dart';
import 'social.dart';
import 'steps.dart';
import 'updater.dart';

// Адрес и ключ Supabase подставляются при сборке (секреты GitHub).
const supaUrl = String.fromEnvironment('SUPABASE_URL');
const supaKey = String.fromEnvironment('SUPABASE_ANON_KEY');
SupabaseClient get sb => Supabase.instance.client;

// Цвета берутся из выбранного стиля оформления (skins.dart).
Color get cP => skin.dots[0];
Color get cF => skin.dots[1];
Color get cC => skin.dots[2];
Color get cK => skin.dots[3];
Color get ink => skin.ink;
Color get mute => skin.mute;
const widgetName = 'ru.kbzhu.kbzhu.KbzhuWidget';

// ---------- helpers ----------
double dn(dynamic x) => x is num ? x.toDouble() : double.tryParse('$x') ?? 0;
double? parseNum(String s) {
  final t = s.trim().replaceAll(' ', '').replaceAll(',', '.');
  return t.isEmpty ? null : double.tryParse(t);
}
double r1(double x) => (x * 10).round() / 10;
String f1(double x) {
  final r = r1(x);
  return (r == r.roundToDouble() ? r.toInt().toString() : r.toStringAsFixed(1)).replaceAll('.', ',');
}
String fk(double x) => x.round().toString();
String dkey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime today() { final n = DateTime.now(); return DateTime(n.year, n.month, n.day); }
const _months = ['янв', 'фев', 'мар', 'апр', 'мая', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];
String nice(DateTime d) {
  final t = today();
  if (dkey(d) == dkey(t)) return 'Сегодня';
  if (dkey(d) == dkey(t.subtract(Duration(days: 1)))) return 'Вчера';
  return '${d.day} ${_months[d.month - 1]}${d.year != t.year ? ' ${d.year}' : ''}';
}

class Per100 {
  final double p, f, c, k;
  Per100(this.p, this.f, this.c, this.k);
  bool get ok => [p, f, c, k].every((v) => v.isFinite && v >= 0) && p + f + c <= 100.5 && k <= 950;
  static Per100 of(Map m) => Per100(dn(m['p']), dn(m['f']), dn(m['c']), dn(m['kcal']));
}

class Entry {
  final String id, name;
  final String? source;
  final double grams;
  final double? pieces; // сколько штук, если добавляли поштучно
  final Per100 v;
  Entry(Map m)
      : id = '${m['id']}', name = '${m['name']}', source = m['source'] as String?,
        grams = dn(m['grams']), pieces = m['pieces'] == null ? null : dn(m['pieces']), v = Per100.of(m);
  double get p => v.p * grams / 100;
  double get f => v.f * grams / 100;
  double get c => v.c * grams / 100;
  double get k => v.k * grams / 100;
}

class Found {
  final String name, src;
  final Per100 v;
  Found(this.name, this.v, this.src);
}

// Разбор товаров Open Food Facts (значения на 100 г).
List<Found> _parseOff(List items) {
  final out = <Found>[];
  for (final x in items) {
    if (x is! Map) continue;
    final n = (x['nutriments'] as Map?) ?? {};
    double? g(String key) => n[key] == null ? null : double.tryParse('${n[key]}');
    var k = g('energy-kcal_100g');
    final e = g('energy_100g');
    if (k == null && e != null) k = e / 4.184;
    final p = g('proteins_100g'), f = g('fat_100g'), c = g('carbohydrates_100g');
    if (p == null || f == null || c == null || k == null) continue;
    final v = Per100(r1(p), r1(f), r1(c), k.roundToDouble());
    var nm = '${x['product_name_ru'] ?? ''}'.trim();
    if (nm.isEmpty) nm = '${x['product_name'] ?? ''}'.trim();
    if (nm.isEmpty || !v.ok) continue;
    var brand = x['brands'];
    if (brand is List) brand = brand.isEmpty ? '' : brand.first;
    final b = '${brand ?? ''}'.split(',').first.trim();
    final code = '${x['code'] ?? ''}';
    out.add(Found(b.isEmpty ? nm : '$nm · $b', v, 'Open Food Facts${code.isEmpty ? '' : ' #$code'}'));
    if (out.length >= 10) break;
  }
  return out;
}

const _offHeaders = {'User-Agent': 'KBZHU/1.0 (personal nutrition tracker)'};
const _offFields = 'code,product_name,product_name_ru,brands,nutriments';

/// Поиск в Open Food Facts: сначала быстрый новый сервер, затем старый.
/// null — база не ответила.
Future<List<Found>?> searchOff(String q) async {
  var answered = false;
  try {
    final r = await http.get(
      Uri.https('search.openfoodfacts.org', '/search', {'q': q, 'page_size': '30', 'langs': 'ru', 'fields': _offFields}),
      headers: kIsWeb ? null : _offHeaders,
    ).timeout(Duration(seconds: 10));
    if (r.statusCode == 200) {
      answered = true;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final res = _parseOff((j is Map ? j['hits'] : null) as List? ?? []);
      if (res.isNotEmpty) return res;
    }
  } catch (_) {}
  try {
    final r = await http.get(
      Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
        'search_terms': q, 'search_simple': '1', 'action': 'process', 'json': '1',
        'page_size': '30', 'lc': 'ru', 'fields': _offFields,
      }),
      headers: kIsWeb ? null : _offHeaders,
    ).timeout(Duration(seconds: 15));
    if (r.statusCode == 200) {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return _parseOff((j is Map ? j['products'] : null) as List? ?? []);
    }
  } catch (_) {}
  return answered ? <Found>[] : null;
}

/// Товар по штрихкоду. null — не найден; исключение — нет связи.
Future<Found?> offByBarcode(String code) async {
  final r = await http.get(
    Uri.https('world.openfoodfacts.org', '/api/v2/product/$code.json', {'fields': _offFields}),
    headers: kIsWeb ? null : _offHeaders,
  ).timeout(Duration(seconds: 15));
  if (r.statusCode == 404) return null;
  if (r.statusCode != 200) throw Exception('http ${r.statusCode}');
  final j = jsonDecode(utf8.decode(r.bodyBytes));
  if (j is! Map || j['product'] is! Map) return null;
  final res = _parseOff([j['product']]);
  return res.isEmpty ? null : res.first;
}

// Список выбора: справочник сразу, Open Food Facts — по мере ответа.
class PickSheet extends StatefulWidget {
  final List<Found> local;
  final Future<List<Found>?> remote;
  PickSheet({super.key, required this.local, required this.remote});
  @override
  State<PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<PickSheet> {
  List<Found>? rem;
  bool done = false;

  @override
  void initState() {
    super.initState();
    widget.remote.then((r) {
      if (mounted) setState(() { rem = r; done = true; });
    });
  }

  Widget tile(Found x) => ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(x.name),
        subtitle: Text('Б ${f1(x.v.p)} · Ж ${f1(x.v.f)} · У ${f1(x.v.c)} · ${fk(x.v.k)} ккал', style: TextStyle(color: mute)),
        onTap: () => Navigator.pop(context, x),
      );

  Widget label(String t) => Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(t, style: TextStyle(color: mute, fontSize: 13, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
          child: ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(8, 12, 8, 12), children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text('Выберите продукт', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Text('Значения на 100 г', style: TextStyle(color: mute)),
            ),
            if (widget.local.isNotEmpty) ...[label('Справочник'), ...widget.local.map(tile)],
            label('Open Food Facts'),
            if (!done)
              Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Row(children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 12),
                  Text('Ищу…', style: TextStyle(color: mute)),
                ]),
              )
            else if (rem == null)
              Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 6), child: Text('Сервер сейчас не отвечает. Выберите из справочника или введите вручную.', style: TextStyle(color: mute)))
            else if (rem!.isEmpty)
              Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 6), child: Text('Ничего не нашлось.', style: TextStyle(color: mute)))
            else
              ...rem!.map(tile),
            Divider(height: 20),
            ListTile(leading: Icon(Icons.edit_outlined), title: Text('Ввести вручную'), onTap: () => Navigator.pop(context, 'manual')),
          ]),
        ),
      );
}

// ---------- Windows window ----------
class _WinSaver with WindowListener {
  @override
  void onWindowMoved() async {
    final p = await windowManager.getPosition();
    final s = await SharedPreferences.getInstance();
    await s.setDouble('wx', p.dx);
    await s.setDouble('wy', p.dy);
  }

  @override
  void onWindowResized() async {
    if (!widgetMode.value) return;
    final z = await windowManager.getSize();
    final s = await SharedPreferences.getInstance();
    await s.setDouble('ww', z.width);
    await s.setDouble('wh', z.height);
  }
}

Future<Size> savedWidgetSize() async {
  try {
    final s = await SharedPreferences.getInstance();
    final w = s.getDouble('ww'), h = s.getDouble('wh');
    if (w != null && h != null && w >= 150 && h >= 150) return Size(w, h);
  } catch (_) {}
  return Size(340, 440);
}

// Режим виджета: только карточка, без значка на панели задач, значок в трее.
final widgetMode = ValueNotifier<bool>(false);

/// Слой окна: виджет лежит на рабочем столе (если закреплён),
/// обычный режим ведёт себя как обычное окно или, по желанию, всегда сверху.
Future<void> applyWindowLayer() async {
  if (!isWin) return;
  try {
    final s = await SharedPreferences.getInstance();
    if (widgetMode.value) {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setAlwaysOnBottom(s.getBool('pin') ?? true);
    } else {
      await windowManager.setAlwaysOnBottom(false);
      await windowManager.setAlwaysOnTop(s.getBool('ontop') ?? false);
    }
  } catch (_) {}
}

Future<void> setWidgetMode(bool on) async {
  widgetMode.value = on;
  try { (await SharedPreferences.getInstance()).setBool('widget_mode', on); } catch (_) {}
  try {
    await windowManager.setSkipTaskbar(on);
    await windowManager.setSize(on ? await savedWidgetSize() : Size(400, 760));
  } catch (_) {}
  await applyWindowLayer();
  await updateTray();
}

class _Tray with tray.TrayListener {
  Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onTrayIconMouseDown() => _show();

  @override
  void onTrayIconRightMouseDown() => tray.trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(tray.MenuItem item) async {
    switch (item.key) {
      case 'show':
        await _show();
      case 'hide':
        await windowManager.hide();
      case 'mode':
        await setWidgetMode(!widgetMode.value);
        await _show();
      case 'pin':
        {
          final s = await SharedPreferences.getInstance();
          await s.setBool('pin', !(s.getBool('pin') ?? true));
          await applyWindowLayer();
        }
      case 'quit':
        try { await tray.trayManager.destroy(); } catch (_) {}
        await windowManager.destroy();
    }
  }
}

Future<void> initTray() async {
  try {
    await tray.trayManager.setIcon('assets/tray.ico');
    await tray.trayManager.setToolTip('КБЖУfidle');
    tray.trayManager.addListener(_Tray());
    await updateTray();
  } catch (_) {}
}

Future<void> updateTray() async {
  if (!isWin) return;
  try {
    await tray.trayManager.setContextMenu(tray.Menu(items: [
      tray.MenuItem(key: 'show', label: 'Показать'),
      tray.MenuItem(key: 'hide', label: 'Скрыть'),
      tray.MenuItem.separator(),
      tray.MenuItem(key: 'mode', label: widgetMode.value ? 'Обычный режим' : 'Режим виджета'),
      if (widgetMode.value) tray.MenuItem(key: 'pin', label: 'Закрепить на рабочем столе: вкл/выкл'),
      tray.MenuItem.separator(),
      tray.MenuItem(key: 'quit', label: 'Выход'),
    ]));
  } catch (_) {}
}

Future<void> setupWindow() async {
  await windowManager.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  widgetMode.value = prefs.getBool('widget_mode') ?? false;
  final opts = WindowOptions(
    size: widgetMode.value ? await savedWidgetSize() : Size(400, 760), minimumSize: Size(150, 150), title: 'КБЖУfidle',
    titleBarStyle: TitleBarStyle.hidden, backgroundColor: Color(0xFF1B2232), skipTaskbar: widgetMode.value,
  );
  await windowManager.waitUntilReadyToShow(opts, () async {
    final x = prefs.getDouble('wx'), y = prefs.getDouble('wy');
    if (x != null && y != null) await windowManager.setPosition(Offset(x, y));
    await windowManager.show();
    try { await windowManager.setResizable(true); } catch (_) {}
    await applyWindowOpacity();
    await applyWindowLayer();
  });
  windowManager.addListener(_WinSaver());
  await initTray();
}

const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
Future<bool> autostartOn() async =>
    (await Process.run('reg', ['query', _runKey, '/v', 'KBZHU'])).exitCode == 0;
Future<void> setAutostart(bool on) async {
  if (on) {
    await Process.run('reg', ['add', _runKey, '/v', 'KBZHU', '/t', 'REG_SZ', '/d', '"${Platform.resolvedExecutable}"', '/f']);
  } else {
    await Process.run('reg', ['delete', _runKey, '/v', 'KBZHU', '/f']);
  }
}

// ---------- сброс пароля ----------
/// true — человек пришёл по ссылке из письма: вместо приложения показываем экран нового пароля.
final recovering = ValueNotifier<bool>(false);
String? linkError;

/// Адрес веб-версии: туда ведёт ссылка из письма для сброса пароля.
String get webAppUrl {
  final p = appRepo.split('/');
  return p.length == 2 ? 'https://${p[0]}.github.io/${p[1]}/app/' : 'https://fdleqizay-prog.github.io/kbzhu/app/';
}

/// Ошибки входа по-русски.
String authRu(String m) {
  final s = m.toLowerCase();
  if (s.contains('invalid login')) return 'Неверная почта или пароль.';
  if (s.contains('token') || s.contains('otp')) return 'Код неверный или устарел. Проверьте цифры или нажмите «Отправить код ещё раз».';
  if (s.contains('already registered') || s.contains('already been registered')) return 'Эта почта уже зарегистрирована — войдите.';
  if (s.contains('security purposes')) {
    final sec = RegExp(r'(\d+)\s*second').firstMatch(s)?.group(1);
    return 'Письмо с кодом уже отправлено — проверьте почту и «Спам». Новое можно запросить через ${sec ?? '60'} сек.';
  }
  if (s.contains('email rate limit') || s.contains('over_email_send_rate_limit')) {
    return 'Сервер отправил слишком много писем за последний час. Подождите час и попробуйте снова.';
  }
  if (s.contains('error sending') || s.contains('smtp')) return 'Сервер не смог отправить письмо. Похоже, в Supabase неверно настроена почта (SMTP).';
  if (s.contains('rate limit')) return 'Слишком много попыток подряд. Подождите 5–10 минут и попробуйте снова.';
  if (s.contains('not authorized')) return 'Сервер пока не может отправить письмо на эту почту (в Supabase не настроена своя почта для писем).';
  if (s.contains('different from the old')) return 'Новый пароль совпадает со старым — придумайте другой.';
  if (s.contains('email not confirmed')) return 'Почта не подтверждена.';
  if (s.contains('password')) return 'Пароль слишком простой: минимум 6 символов.';
  return m;
}

// ---------- app ----------
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLook();
  if (isWin) await setupWindow();
  if (kIsWeb) {
    // Пришли по ссылке «сбросить пароль» из письма?
    final u = '${Uri.base.fragment}&${Uri.base.query}';
    if (u.contains('type=recovery')) recovering.value = true;
    if (u.contains('error_code=')) linkError = 'Ссылка из письма устарела или уже использована. Запросите новую: «Забыли пароль?».';
  }
  if (supaUrl.isNotEmpty) {
    // Обычный (не PKCE) вход по ссылкам: ссылку из письма можно открыть на любом устройстве.
    await Supabase.initialize(url: supaUrl, anonKey: supaKey, authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit));
    sb.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) recovering.value = true;
    }, onError: (_) {});
  }
  runApp(App());
}

class App extends StatelessWidget {
  App({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Look>(
      valueListenable: look,
      builder: (context, l, _) => MaterialApp(
        title: 'КБЖУfidle',
        builder: (c, child) => scaled(c, child ?? SizedBox()),
        debugShowCheckedModeBanner: false,
        locale: Locale('ru'),
        supportedLocales: [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          useMaterial3: true,
          brightness: l.skin.dark ? Brightness.dark : Brightness.light,
          colorScheme: ColorScheme.fromSeed(
              seedColor: l.skin.glass ? l.t.accent : l.skin.accent,
              brightness: l.skin.dark ? Brightness.dark : Brightness.light),
          scaffoldBackgroundColor: Colors.transparent,
          fontFamily: skinFamily(l.skin),
          textTheme: skinText(l.skin),
        ),
        home: Shell(),
      ));
}

/// Шрифт темы: Google Fonts (скачивается при первом выборе), иначе системный.
String? skinFamily(Skin k) {
  if (k.font == 'monospace') return isWin ? 'Consolas' : 'monospace';
  if (k.font == null) return isWin ? 'Segoe UI' : null;
  try {
    return GoogleFonts.getFont(k.font!).fontFamily;
  } catch (_) {
    return null;
  }
}

TextTheme skinText(Skin k) {
  final base = ThemeData(brightness: k.dark ? Brightness.dark : Brightness.light).textTheme.apply(bodyColor: k.ink, displayColor: k.ink);
  if (k.font == null || k.font == 'monospace') return base;
  try {
    return GoogleFonts.getTextTheme(k.font!, base);
  } catch (_) {
    return base;
  }
}

/// Текст прямо на фоне (вне карточки).
Color get onBg => skin.onBg ?? skin.ink;

/// Объёмная рамка в стиле Windows 95.
Border bevelBorder({bool inset = false}) {
  const hi = Color(0xFFFFFFFF), lo = Color(0xFF404040), mid = Color(0xFF808080);
  return inset
      ? Border(top: BorderSide(color: mid, width: 2), left: BorderSide(color: mid, width: 2), bottom: BorderSide(color: hi, width: 2), right: BorderSide(color: hi, width: 2))
      : Border(top: BorderSide(color: hi, width: 2), left: BorderSide(color: hi, width: 2), bottom: BorderSide(color: lo, width: 2), right: BorderSide(color: lo, width: 2));
}

Widget glass({required Widget child, double r = 22, EdgeInsets p = const EdgeInsets.all(14), bool tile = false, bool edge = true, Color? tint}) {
  final k = skin;
  final rr = tile ? k.tileR : (r == 0 ? 0.0 : r * k.cardR / 34);
  final e = tile ? k.tileEdge : k.cardEdge;
  return Container(
      padding: p,
      decoration: BoxDecoration(
        color: tint ?? (tile ? k.tileFill : k.cardFill),
        borderRadius: BorderRadius.circular(rr),
        border: k.bevel && edge
            ? bevelBorder(inset: tile)
            : (edge && e != null ? Border.all(color: e, width: tile ? k.tileEdgeW : k.cardEdgeW) : null),
        boxShadow: !edge ? null : (tile ? k.tileShadow : k.cardShadow),
      ),
      child: child,
    );
}

InputDecoration deco(String hint, {IconData? icon, String? suffix, Widget? suffixIcon}) {
  final InputBorder b = skin.inputLine
      ? UnderlineInputBorder(borderSide: BorderSide(color: skin.inputEdge, width: 1.5))
      : OutlineInputBorder(borderRadius: BorderRadius.circular(skin.inputR), borderSide: BorderSide(color: skin.inputEdge, width: skin.inputEdgeW));
  return InputDecoration(
    hintText: hint, hintStyle: TextStyle(color: mute),
    prefixIcon: icon == null ? null : Padding(padding: EdgeInsets.only(left: 14, right: 6), child: Icon(icon, color: mute)),
    suffixText: suffix, suffixIcon: suffixIcon, filled: !skin.inputLine, fillColor: skin.inputFill,
    border: b, enabledBorder: b,
    focusedBorder: b.copyWith(borderSide: BorderSide(color: skin.accent.withAlpha(0xB0), width: math.max(1.5, skin.inputEdgeW))),
    contentPadding: EdgeInsets.symmetric(horizontal: skin.inputLine ? 4 : 18, vertical: 18),
  );
}

class Shell extends StatelessWidget {
  Shell({super.key});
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
            if (l.fall != 0) Positioned.fill(child: FallLayer(key: ValueKey(l.fall), kind: l.fall)),
            SafeArea(
            child: Column(children: [
              if (isWin)
                ValueListenableBuilder<bool>(valueListenable: widgetMode, builder: (c, w, _) => w ? SizedBox.shrink() : WinBar()),
              Expanded(
                child: supaUrl.isEmpty
                    ? Center(child: Padding(padding: EdgeInsets.all(24),
                        child: Text('Приложение собрано без настроек Supabase. Добавьте секреты в GitHub и соберите заново.', textAlign: TextAlign.center)))
                    : StreamBuilder<AuthState>(
                        stream: sb.auth.onAuthStateChange,
                        builder: (c, s) => ValueListenableBuilder<bool>(
                          valueListenable: recovering,
                          builder: (c, rec, _) => sb.auth.currentSession == null ? AuthScreen() : (rec ? NewPasswordScreen() : Home()),
                        ),
                      ),
              ),
            ]),
          ),
          ]),
        ),
      ));
}

/// Развернуть окно на весь экран (появятся плашки) или вернуть обычный размер.
Future<void> toggleMaximize() async {
  try {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
      await applyWindowLayer();
    } else {
      await windowManager.setAlwaysOnBottom(false);
      await windowManager.maximize();
    }
  } catch (_) {}
}

class WinBar extends StatelessWidget {
  WinBar({super.key});
  @override
  Widget build(BuildContext context) => DragToMoveArea(
        child: SizedBox(
          height: 34,
          child: Row(children: [
            SizedBox(width: 14),
            Text('КБЖУfidle', style: TextStyle(color: onBg, fontSize: 13)),
            Spacer(),
            IconButton(iconSize: 16, tooltip: 'Свернуть', onPressed: () => windowManager.minimize(), icon: Icon(Icons.remove, color: onBg)),
            IconButton(iconSize: 15, tooltip: 'Развернуть на весь экран', onPressed: toggleMaximize, icon: Icon(Icons.crop_square, color: onBg)),
            IconButton(iconSize: 16, tooltip: 'Закрыть', onPressed: () => windowManager.close(), icon: Icon(Icons.close, color: onBg)),
          ]),
        ),
      );
}

// ---------- вход ----------
class AuthScreen extends StatefulWidget {
  AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthState();
}

class _AuthState extends State<AuthScreen> {
  final email = TextEditingController(), pass = TextEditingController(), code = TextEditingController();
  final firstC = TextEditingController(), lastC = TextEditingController();
  bool signUp = false, busy = false;
  String? err, info;
  /// Ждём код из письма: 'signup' — подтверждение регистрации, 'recovery' — сброс пароля.
  String? codeFor;
  /// Сколько секунд ждать до повторной отправки кода.
  int wait = 0;
  Timer? tick;

  void startWait([int sec = 60]) {
    tick?.cancel();
    wait = sec;
    tick = Timer.periodic(Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => wait--);
      if (wait <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    tick?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (isWin && widgetMode.value) setWidgetMode(false);
    err = linkError;
    linkError = null;
  }

  String ru(String m) => authRu(m);

  /// Общая обёртка: крутилка на кнопке, ошибки по-русски.
  Future<void> run(Future<void> Function() f) async {
    setState(() { busy = true; err = null; info = null; });
    try {
      await f();
    } on AuthException catch (x) {
      err = ru(x.message);
      // Сервер просит подождать (код 429) — показываем отсчёт до нового кода.
      final m = x.message.toLowerCase();
      if (x.statusCode == '429' || m.contains('security purposes') || m.contains('rate limit')) {
        final sec = int.tryParse(RegExp(r'(\d+)\s*second').firstMatch(m)?.group(1) ?? '') ?? 60;
        if (sec > wait) startWait(sec);
      }
    } catch (_) {
      err = 'Нет связи с сервером. Проверьте интернет.';
    }
    if (mounted) setState(() => busy = false);
  }

  void askCode(String kind, String e, {bool sent = true}) {
    codeFor = kind;
    code.clear();
    if (sent) startWait();
    info = kind == 'signup'
        ? 'Мы отправили код на $e. Введите его, чтобы подтвердить почту. Письма нет — проверьте «Спам».'
        : 'Если такой аккаунт есть, на $e придёт письмо с кодом. Введите его, затем задайте новый пароль. Письма нет — проверьте «Спам».';
  }

  /// «Забыли пароль?»: письмо с кодом.
  Future<void> forgot() async {
    final e = email.text.trim();
    if (!e.contains('@')) return setState(() { info = null; err = 'Впишите почту в поле выше и снова нажмите «Забыли пароль?».'; });
    await run(() async {
      try {
        await sb.auth.resetPasswordForEmail(e, redirectTo: webAppUrl);
        askCode('recovery', e);
      } on AuthException catch (x) {
        // Письмо уже уходило недавно — всё равно открываем окно для кода.
        if (x.message.toLowerCase().contains('security purposes')) askCode('recovery', e, sent: false);
        rethrow;
      }
    });
  }

  /// Отправить код ещё раз.
  Future<void> resend() async {
    final e = email.text.trim();
    final kind = codeFor;
    await run(() async {
      if (kind == 'signup') {
        await sb.auth.resend(type: OtpType.signup, email: e);
      } else {
        await sb.auth.resetPasswordForEmail(e, redirectTo: webAppUrl);
      }
      askCode(kind ?? 'recovery', e);
    });
  }

  /// Проверить код. После кода сброса откроется экран «Новый пароль».
  Future<void> verify() async {
    final e = email.text.trim(), t = code.text.replaceAll(RegExp(r'\D'), '');
    if (t.length < 6) return setState(() { info = null; err = 'Введите код из письма — только цифры.'; });
    final kind = codeFor;
    await run(() async {
      if (kind == 'recovery') {
        recovering.value = true;
        try {
          await sb.auth.verifyOTP(type: OtpType.recovery, email: e, token: t);
        } catch (_) {
          recovering.value = false;
          rethrow;
        }
      } else {
        await sb.auth.verifyOTP(type: OtpType.email, email: e, token: t);
      }
    });
    // При ошибке остаёмся на шаге с кодом и показываем, что пошло не так.
    if (mounted && err != null) setState(() {});
  }

  Future<void> go() async {
    final e = email.text.trim(), p = pass.text;
    if (!e.contains('@')) return setState(() => err = 'Введите почту.');
    if (p.length < 6) return setState(() => err = 'Пароль — минимум 6 символов.');
    final fn = firstC.text.trim(), ln = lastC.text.trim();
    if (signUp && (fn.isEmpty || ln.isEmpty)) return setState(() => err = 'Впишите имя и фамилию.');
    await run(() async {
      if (signUp) {
        try {
          final r = await sb.auth.signUp(email: e, password: p, data: {'first_name': fn, 'last_name': ln});
          if (r.session == null) askCode('signup', e);
        } on AuthException catch (x) {
          // Письмо уже уходило недавно — всё равно открываем окно для кода.
          if (x.message.toLowerCase().contains('security purposes')) askCode('signup', e, sent: false);
          rethrow;
        }
      } else {
        recovering.value = false;
        try {
          await sb.auth.signInWithPassword(email: e, password: p);
        } on AuthException catch (x) {
          // Почта ещё не подтверждена — шлём код заново и просим ввести его.
          if (!x.message.toLowerCase().contains('email not confirmed')) rethrow;
          // Открываем окно для кода, даже если новое письмо сейчас отправить нельзя.
          askCode('signup', e, sent: false);
          await sb.auth.resend(type: OtpType.signup, email: e);
          askCode('signup', e);
        }
      }
    });
  }

  Widget codeStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(codeFor == 'signup' ? 'Подтвердите почту' : 'Сброс пароля', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w600)),
        SizedBox(height: 4),
        Text(email.text.trim(), style: TextStyle(color: mute)),
        SizedBox(height: 18),
        TextField(
          controller: code,
          keyboardType: TextInputType.number,
          autofillHints: [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          style: TextStyle(fontSize: 22, letterSpacing: 6),
          decoration: deco('Код из письма', icon: Icons.pin_outlined),
          onSubmitted: (_) => verify(),
        ),
        if (err != null) Padding(padding: EdgeInsets.only(top: 12), child: Text(err!, style: TextStyle(color: skin.err))),
        if (info != null) Padding(padding: EdgeInsets.only(top: 12), child: Text(info!)),
        if (wait > 0)
          Container(
            margin: EdgeInsets.only(top: 12),
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: mute.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.hourglass_top, size: 20),
              SizedBox(width: 10),
              Expanded(child: Text('Новый код можно запросить через $wait сек. Подождите, пожалуйста.',
                  style: TextStyle(fontWeight: FontWeight.w600))),
            ]),
          ),
        SizedBox(height: 16),
        BigButton(label: codeFor == 'signup' ? 'Подтвердить' : 'Дальше', busy: busy, onTap: verify),
        TextButton(
          onPressed: busy || wait > 0 ? null : resend,
          child: Text(wait > 0 ? 'Отправить код ещё раз (через $wait с)' : 'Отправить код ещё раз', style: TextStyle(color: mute)),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() { codeFor = null; err = null; info = null; }),
          child: Text('Назад', style: TextStyle(color: mute)),
        ),
      ]);

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 400),
            child: glass(
              r: 34, p: EdgeInsets.all(20),
              child: codeFor != null ? codeStep() : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('КБЖУfidle', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w600)),
                SizedBox(height: 4),
                Text(signUp ? 'Создайте аккаунт — на почту придёт код для подтверждения.' : 'Войдите, чтобы записи были на всех ваших устройствах.',
                    style: TextStyle(color: mute)),
                SizedBox(height: 18),
                if (signUp) ...[
                  TextField(controller: firstC, textCapitalization: TextCapitalization.words, autofillHints: [AutofillHints.givenName],
                      decoration: deco('Имя', icon: Icons.person_outline), textInputAction: TextInputAction.next),
                  SizedBox(height: 12),
                  TextField(controller: lastC, textCapitalization: TextCapitalization.words, autofillHints: [AutofillHints.familyName],
                      decoration: deco('Фамилия', icon: Icons.badge_outlined), textInputAction: TextInputAction.next),
                  SizedBox(height: 12),
                ],
                TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: [AutofillHints.email],
                    decoration: deco('Почта', icon: Icons.mail_outline), textInputAction: TextInputAction.next),
                SizedBox(height: 12),
                TextField(controller: pass, obscureText: true, decoration: deco('Пароль', icon: Icons.lock_outline), onSubmitted: (_) => go()),
                if (err != null) Padding(padding: EdgeInsets.only(top: 12), child: Text(err!, style: TextStyle(color: skin.err))),
                if (info != null) Padding(padding: EdgeInsets.only(top: 12), child: Text(info!)),
                SizedBox(height: 16),
                BigButton(label: signUp ? 'Создать аккаунт' : 'Войти', busy: busy, onTap: go),
                if (!signUp)
                  TextButton(
                    onPressed: busy ? null : forgot,
                    child: Text('Забыли пароль?', style: TextStyle(color: mute)),
                  ),
                TextButton(
                  onPressed: () => setState(() { signUp = !signUp; err = null; info = null; }),
                  child: Text(signUp ? 'Уже есть аккаунт? Войти' : 'Нет аккаунта? Зарегистрироваться', style: TextStyle(color: mute)),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Экран «Новый пароль» — открывается после кода (или ссылки) из письма.
class NewPasswordScreen extends StatefulWidget {
  NewPasswordScreen({super.key});
  @override
  State<NewPasswordScreen> createState() => _NewPassState();
}

class _NewPassState extends State<NewPasswordScreen> {
  final pass = TextEditingController(), pass2 = TextEditingController();
  bool busy = false;
  String? err;

  Future<void> save() async {
    final p = pass.text;
    if (p.length < 6) return setState(() => err = 'Пароль — минимум 6 символов.');
    if (p != pass2.text) return setState(() => err = 'Пароли не совпадают.');
    setState(() { busy = true; err = null; });
    try {
      await sb.auth.updateUser(UserAttributes(password: p));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Пароль изменён. Входите с ним на всех устройствах.')));
      recovering.value = false;
      return;
    } on AuthException catch (x) {
      err = authRu(x.message);
    } catch (_) {
      err = 'Нет связи с сервером. Проверьте интернет.';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 400),
            child: glass(
              r: 34, p: EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Новый пароль', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w600)),
                SizedBox(height: 4),
                Text('Придумайте новый пароль для ${sb.auth.currentUser?.email ?? 'аккаунта'}.', style: TextStyle(color: mute)),
                SizedBox(height: 18),
                TextField(controller: pass, obscureText: true, decoration: deco('Новый пароль', icon: Icons.lock_outline), textInputAction: TextInputAction.next),
                SizedBox(height: 12),
                TextField(controller: pass2, obscureText: true, decoration: deco('Повторите пароль', icon: Icons.lock_outline), onSubmitted: (_) => save()),
                if (err != null) Padding(padding: EdgeInsets.only(top: 12), child: Text(err!, style: TextStyle(color: skin.err))),
                SizedBox(height: 16),
                BigButton(label: 'Сохранить пароль', busy: busy, onTap: save),
                TextButton(
                  onPressed: busy ? null : () => recovering.value = false,
                  child: Text('Пропустить', style: TextStyle(color: mute)),
                ),
              ]),
            ),
          ),
        ),
      );
}

class BigButton extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback onTap;
  final IconData? icon;
  BigButton({super.key, required this.label, required this.onTap, this.busy = false, this.icon});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Look>(
      valueListenable: look,
      builder: (context, l, _) => Material(
        color: Colors.transparent,
        child: Ink(
          height: 60,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(l.skin.btnR),
            color: l.skin.btnFill,
            border: l.skin.bevel ? bevelBorder() : (l.skin.btnEdge == null ? null : Border.all(color: l.skin.btnEdge!, width: l.skin.tileEdgeW > 1 ? 2 : 1)),
            boxShadow: l.skin.btnShadow,
            gradient: l.skin.glass
                ? LinearGradient(colors: [Color(0x29FFFFFF), l.t.accent.withAlpha(0x4D)])
                : (l.skin.btnGrad == null ? null : LinearGradient(colors: l.skin.btnGrad!)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(l.skin.btnR),
            onTap: busy ? null : onTap,
            child: Center(
              child: busy
                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[Icon(icon, size: 26, color: l.skin.btnText), SizedBox(width: 10)],
                      Text(label, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: l.skin.btnText)),
                    ]),
            ),
          ),
        ),
      ));
}

// ---------- главный экран ----------
class Home extends StatefulWidget {
  Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  DateTime day = today();
  String todayKey = dkey(today());
  List<Entry> entries = [];
  List<Map<String, dynamic>> products = [];
  bool searching = false, loaded = false;
  String? err;
  final nameC = TextEditingController(), gramsC = TextEditingController();
  bool byPiece = false; // в поле граммовки вводятся штуки

  // ----- огонёк и друзья -----
  Streak? streak;
  DateTime _streakAt = DateTime(2000);

  Future<void> refreshStreak({bool force = false}) async {
    if (!force && DateTime.now().difference(_streakAt).inSeconds < 50) return;
    _streakAt = DateTime.now();
    final s = await loadStreak();
    if (s != null && mounted) setState(() => streak = s);
  }

  /// При первом запуске новой версии: создать профиль и спросить имя, если его нет.
  Future<void> initSocial() async {
    final p = await loadProfile();
    if (p == null || !mounted) return;
    if (p.first.isEmpty) {
      final s = await SharedPreferences.getInstance();
      final k = 'askedName_${sb.auth.currentUser?.id}';
      if (s.getBool(k) == true || !mounted) return;
      await s.setBool(k, true);
      await roomy(() => askName(context, first: true));
    }
  }

  Future<void> friends() => roomy(() async {
        await showDialog(context: context, builder: (_) => FriendsDialog());
      });

  Future<void> streakInfo() async {
    final s = streak;
    if (s == null) return;
    final go = await roomy2(() => showStreakInfo(context, s));
    if (go == true) await friends();
  }

  Future<T?> roomy2<T>(Future<T?> Function() f) async {
    T? r;
    await roomy(() async { r = await f(); });
    return r;
  }

  // ----- шаги -----
  final counter = StepCounter();
  int? stepsDay, stepsLocal; // с сервера за выбранный день; с датчика за сегодня
  double kg = 70;
  String? stepsErr;
  int _sentSteps = -1;
  DateTime _sentAt = DateTime(2000);

  /// Открыть развёрнутую версию (кнопкой или свайпом вправо), с анимацией.
  void openDash() => Navigator.push(context, dashRoute(DashboardPage(steps: stepsShown, kg: kg)));

  int? get stepsShown {
    if (isAndroid && dkey(day) == dkey(today()) && (stepsLocal != null || stepsDay != null)) {
      return [stepsLocal ?? 0, stepsDay ?? 0].reduce(math.max);
    }
    return stepsDay;
  }

  void _onSteps(int n) {
    stepsLocal = n;
    if (mounted) setState(() {});
    final now = DateTime.now();
    if (n - _sentSteps >= 25 || now.difference(_sentAt).inMinutes >= 2) {
      _sentSteps = n;
      _sentAt = now;
      final uid = sb.auth.currentUser?.id;
      if (uid != null) {
        sb.from('steps').upsert({'user_id': uid, 'day': dkey(today()), 'steps': n}, onConflict: 'user_id,day').then((_) {
          // 15 000 шагов могут спасти серый огонёк — обновим его.
          if (n >= 15000 && streak?.status == 'grey') refreshStreak(force: true);
        }, onError: (_) {});
      }
    }
  }

  Future<void> startSteps() async {
    final e = await counter.start();
    if (mounted) setState(() => stepsErr = e);
  }

  String grp(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('\u202F');
      b.write(s[i]);
    }
    return b.toString();
  }

  Widget stepsRow() {
    final n = stepsShown;
    if (!isAndroid && !kIsWeb && n == null) return SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: !isAndroid && n == null ? iphoneSteps : stepsDialog,
          child: glass(
            r: 22, p: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Icon(Icons.directions_walk, color: mute),
              SizedBox(width: 10),
              Expanded(
                child: Text(n == null ? (!isAndroid ? 'Шаги с iPhone: нажмите, чтобы настроить' : (stepsErr == null ? 'Шаги: идёт подсчёт…' : 'Шаги: нажмите, чтобы включить')) : '${grp(n)} шагов',
                    style: TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              ),
              if (n != null) Text('≈ ${fk(stepKcal(n, kg))} ккал сожжено', style: TextStyle(color: mute, fontSize: 13)),
            ]),
          ),
        ),
      ),
    );
  }

  /// Личный ключ пользователя (для виджета и для шагов с iPhone).
  Future<String?> personalKey() async {
    try {
      var r = await sb.from('widget_keys').select('key').maybeSingle();
      r ??= await sb.from('widget_keys').insert({}).select('key').single();
      return '${r['key']}';
    } catch (_) {
      return null;
    }
  }

  /// Инструкция: шаги из «Здоровья» на iPhone через приложение «Команды».
  Future<void> iphoneSteps() async {
    final key = await personalKey();
    if (!mounted) return;
    if (key == null) return snack('Нет связи с сервером. Попробуйте позже.');
    final url = '$supaUrl/rest/v1/rpc/push_steps';
    Widget copy(String label, String value) => Padding(
          padding: EdgeInsets.only(top: 6, bottom: 6),
          child: Container(
            padding: EdgeInsets.fromLTRB(12, 6, 4, 6),
            decoration: BoxDecoration(color: skin.tileFill, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(color: mute, fontSize: 12)),
                  Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13)),
                ]),
              ),
              IconButton(
                tooltip: 'Скопировать',
                icon: Icon(Icons.copy, size: 18, color: mute),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: value));
                  snack('Скопировано: $label');
                },
              ),
            ]),
          ),
        );
    Widget step(String n, String t) => Padding(
          padding: EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 24, height: 24, alignment: Alignment.center,
              decoration: BoxDecoration(color: cK.withAlpha(60), shape: BoxShape.circle),
              child: Text(n, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(fontSize: 14))),
          ]),
        );
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        insetPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 20),
        title: Text('Шаги с iPhone'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Сайт сам не может читать шаги на iPhone, поэтому их будет отправлять встроенное приложение «Команды». Настраивается один раз, минут 5.',
                  style: TextStyle(color: mute)),
              step('1', 'Откройте приложение «Команды» на iPhone и нажмите «+» вверху справа — создаётся новая команда.'),
              step('2', 'Нажмите «Добавить действие», найдите «Найти образцы Здоровья». Нажмите на слово «Тип» и выберите «Шаги». В «Дата начала» выберите «Сегодня». Если iPhone попросит доступ к «Здоровью» — разрешите.'),
              step('3', 'Добавьте действие «Вычислить статистику» и выберите «Сумма».'),
              step('4', 'Добавьте действие «Получить содержимое URL». В поле адреса вставьте:'),
              copy('Адрес', url),
              step('5', 'В этом же действии нажмите «Показать больше». Метод: POST. В «Заголовках» нажмите «Добавить новый заголовок»: слева apikey, справа вставьте:'),
              copy('Значение заголовка apikey', supaKey),
              step('6', 'В «Тексте запроса» оставьте JSON и добавьте два поля. Первое: тип «Текст», ключ k, значение — ваш личный ключ:'),
              copy('Ваш личный ключ (никому не давайте)', key),
              step('7', 'Второе поле: тип «Число», ключ s, значение — нажмите и выберите вверху над клавиатурой «Статистика» (результат шага 3).'),
              step('8', 'Назовите команду «Шаги КБЖУfidle» и запустите её кнопкой ▶. Через минуту шаги появятся в приложении.'),
              step('9', 'Чтобы шаги отправлялись сами: вкладка «Автоматизация» → «+» → «Время суток», например 21:00, «Ежедневно», «Запускать сразу» → выберите команду «Шаги КБЖУfidle». Можно сделать несколько таких автоматизаций на разное время.'),
            ]),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text('Готово'))],
      ),
    );
    load();
  }

  Future<void> stepsDialog() async {
    final ctl = TextEditingController(text: f1(kg));
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        title: Text('Шаги'),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isAndroid
                ? 'Шаги считает датчик телефона, пока приложение установлено. Учитываются шаги с первого открытия приложения за день, поэтому заходите в него утром. С компьютера и сайта видно то, что насчитал телефон.'
                : 'Шаги считает приложение на Android-телефоне, здесь показано то, что он насчитал.',
                style: TextStyle(color: mute)),
            if (stepsErr != null) Padding(padding: EdgeInsets.only(top: 10), child: Text(stepsErr!, style: TextStyle(color: skin.err))),
            SizedBox(height: 14),
            TextField(
              controller: ctl,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Ваш вес, кг', border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
            ),
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Сожжённые калории примерные: около 0,5 ккал на каждый кг веса за 1000 шагов.', style: TextStyle(color: mute, fontSize: 12)),
            ),
          ]),
        ),
        actions: [
          if (isAndroid && stepsErr != null) TextButton(onPressed: () { Navigator.pop(c); startSteps(); }, child: Text('Включить шагомер')),
          if (!isAndroid) TextButton(onPressed: () { Navigator.pop(c); iphoneSteps(); }, child: Text('Шаги с iPhone')),
          FilledButton(
            onPressed: () {
              final v = parseNum(ctl.text);
              if (v != null && v >= 20 && v <= 300) { kg = v; setBodyKg(v); }
              Navigator.pop(c);
              setState(() {});
            },
            child: Text('Готово'),
          ),
        ],
      ),
    );
  }
  final nameF = FocusNode(), gramsF = FocusNode();
  Timer? timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshPro().then((_) { if (mounted) setState(() {}); });
    load();
    loadProducts();
    setupWidget();
    timer = Timer.periodic(Duration(seconds: 60), (_) => tick());
    widgetMode.addListener(_onMode);
    nameC.addListener(_onName);
    bodyKg().then((v) { kg = v; if (mounted) setState(() {}); });
    Future.delayed(Duration(seconds: 5), autoCheck);
    Future.delayed(Duration(seconds: 2), initSocial);
    if (isAndroid) {
      counter.onSteps = _onSteps;
      StepCounter.savedToday().then((v) { stepsLocal = v; if (mounted) setState(() {}); });
      startSteps();
    }
  }

  void _onName() {
    if (!mounted) return;
    if (unitFor(nameC.text) == null && byPiece) byPiece = false;
    setState(() {});
  }

  /// Вес одной штуки сохранённого продукта, если он указан.
  double? unitFor(String name) {
    final p = savedProduct(name.trim());
    final u = p == null || p['unit_g'] == null ? null : dn(p['unit_g']);
    return u != null && u > 0 ? u : null;
  }

  void _onMode() {
    if (!mounted) return;
    if (widgetMode.value && dkey(day) != dkey(today())) { day = today(); load(); }
    setState(() {});
  }

  bool roomyOpen = false;

  /// В режиме виджета временно увеличивает окно для списков и диалогов.
  Future<void> roomy(Future<void> Function() f) async {
    final w = isWin && widgetMode.value;
    Size? old;
    if (w) {
      roomyOpen = true;
      final s = look.value.scale;
      try {
        old = await windowManager.getSize();
        await windowManager.setSize(Size(math.max(old.width, 400 * s), math.max(old.height, 720 * s)));
      } catch (_) {}
    }
    try {
      await f();
    } finally {
      if (w) {
        roomyOpen = false;
        final o = old;
        if (o != null) { try { await windowManager.setSize(o); } catch (_) {} }
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    counter.stop();
    widgetMode.removeListener(_onMode);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      tick();
      // Pro могли выдать, пока приложение было свёрнуто — проверяем заново.
      refreshPro().then((_) { if (mounted) setState(() {}); });
    }
  }

  // ----- автообновление -----
  DateTime _lastCheck = DateTime(2000);
  String? _offered;

  Future<void> autoCheck() async {
    if (!mounted || !updatesSupported || appVersion == '0.0.0') return;
    if (!await autoUpdateOn()) return;
    _lastCheck = DateTime.now();
    UpdateInfo? u;
    try { u = await checkUpdate(); } catch (_) { return; }
    if (u == null || u.version == _offered || !mounted) return;
    _offered = u.version;
    final info = u;
    await roomy(() => offerUpdate(context, info));
  }

  Future<void> updatesMenu() async {
    final u = await showDialog<UpdateInfo>(context: context, builder: (_) => UpdatesDialog());
    if (u != null && mounted) await offerUpdate(context, u);
  }

  void tick() {
    if (DateTime.now().difference(_lastCheck).inHours >= 6) autoCheck();
    final now = dkey(today());
    if (now != todayKey) {
      if (dkey(day) == todayKey) day = today();
      todayKey = now;
    }
    load();
  }

  void snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> load() async {
    try {
      final r = await sb.from('entries').select().eq('day', dkey(day)).order('created_at');
      entries = (r as List).map((m) => Entry(m as Map)).toList();
      err = null;
    } catch (_) {
      err = 'Нет связи — данные могли не обновиться.';
    }
    try {
      final r = await sb.from('steps').select('steps').eq('day', dkey(day)).maybeSingle();
      stepsDay = r == null ? null : (r['steps'] as num).toInt();
    } catch (_) {
      stepsDay = null;
    }
    loaded = true;
    if (mounted) setState(() {});
    if (dkey(day) == dkey(today())) {
      pushWidget();
      refreshStreak(force: true);
    } else {
      refreshStreak();
    }
  }

  Future<void> loadProducts() async {
    try {
      final r = await sb.from('products').select().order('name');
      products = (r as List).map((m) => Map<String, dynamic>.from(m as Map)).toList();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  // ----- Android-виджет -----
  Future<void> setupWidget() async {
    if (!isAndroid) return;
    try {
      var r = await sb.from('widget_keys').select('key').maybeSingle();
      r ??= await sb.from('widget_keys').insert({}).select('key').single();
      await HomeWidget.saveWidgetData<String>('url', supaUrl);
      await HomeWidget.saveWidgetData<String>('anon', supaKey);
      await HomeWidget.saveWidgetData<String>('wkey', '${r['key']}');
      await syncWidgetLook();
      await pushWidget();
    } catch (_) {}
  }

  Future<void> pushWidget() async {
    if (!isAndroid) return;
    try {
      final t = totals();
      await HomeWidget.saveWidgetData<String>('p', f1(t[0]));
      await HomeWidget.saveWidgetData<String>('f', f1(t[1]));
      await HomeWidget.saveWidgetData<String>('c', f1(t[2]));
      await HomeWidget.saveWidgetData<String>('k', fk(t[3]));
      await HomeWidget.saveWidgetData<String>('date', dkey(today()));
      await HomeWidget.updateWidget(qualifiedAndroidName: widgetName);
    } catch (_) {}
  }

  List<double> totals() {
    double p = 0, f = 0, c = 0, k = 0;
    for (final e in entries) { p += e.p; f += e.f; c += e.c; k += e.k; }
    return [p, f, c, k];
  }

  void setDay(DateTime d) { setState(() { day = d; entries = []; }); load(); }

  // ----- добавление -----
  Map<String, dynamic>? savedProduct(String name) {
    for (final p in products) {
      if ('${p['name']}'.toLowerCase() == name.toLowerCase()) return p;
    }
    return null;
  }

  Future<void> add() async {
    final name = nameC.text.trim();
    final g = parseNum(gramsC.text);
    if (name.isEmpty) { nameF.requestFocus(); return snack('Введите продукт'); }
    if (g == null || g <= 0) { gramsF.requestFocus(); return snack(byPiece ? 'Введите количество' : 'Введите граммовку'); }
    final saved = savedProduct(name);
    if (saved != null) {
      final unit = unitFor(name);
      final piece = byPiece && unit != null;
      await insertEntry('${saved['name']}', piece ? g * unit : g, Per100.of(saved), (saved['source'] as String?) ?? 'Мои продукты',
          pieces: piece ? g : null);
      return clearInputs();
    }
    await roomy(() => pickAndAdd(name, g));
  }

  Future<void> pickAndAdd(String name, double g) async {
    final local = localFoods(name).map((f) => Found(f.name, Per100(f.p, f.f, f.c, f.k), f.src)).toList();
    final remote = searchOff(name);
    final pick = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: skin.dialog,
      isScrollControlled: true,
      builder: (c) => PickSheet(local: local, remote: remote),
    );
    if (!mounted || pick == null) return;
    if (pick is Found) {
      final out = await showEntryDialog(EntryDialog(
          title: 'Проверьте значения', note: 'При необходимости поправьте по упаковке.',
          name: pick.name, grams: g, v: pick.v, source: pick.src));
      if (out != null) await saveNew(out, pick.src);
    } else {
      await manual(name, g, 'Введите значения на 100 г с упаковки.');
    }
  }

  Future<void> scan() async {
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => ScanPage()));
    if (code == null || !mounted) return;
    snack('Ищу штрихкод $code…');
    Found? f;
    var failed = false;
    try { f = await offByBarcode(code); } catch (_) { failed = true; }
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final g = parseNum(gramsC.text);
    if (f != null) {
      final out = await showEntryDialog(EntryDialog(
          title: 'Проверьте значения', note: 'Найдено по штрихкоду. Укажите, сколько грамм съели.',
          name: f.name, grams: g, v: f.v, source: f.src));
      if (out != null) await saveNew(out, f.src);
    } else {
      final out = await showEntryDialog(EntryDialog(
          title: 'Ввести вручную',
          note: failed
              ? 'Нет связи с Open Food Facts — введите значения на 100 г с упаковки.'
              : 'Штрихкод $code не найден в Open Food Facts — введите значения на 100 г с упаковки.',
          name: nameC.text.trim(), grams: g));
      if (out != null) await saveNew(out, 'Ручной ввод');
    }
  }

  // Еда по фото: распознаём, пользователь проверяет граммы, добавляем всё разом.
  Future<void> photo() async {
    final items = await recognizeFood(context);
    if (items == null || items.isEmpty || !mounted) return;
    try {
      await sb.from('entries').insert([
        for (final it in items)
          {'day': dkey(day), 'name': it.name, 'grams': it.grams, 'p': it.v.p, 'f': it.v.f, 'c': it.v.c, 'kcal': it.v.k, 'source': 'Фото (GigaChat)'},
      ]);
    } catch (_) {
      snack('Не удалось сохранить. Проверьте интернет.');
    }
    await load();
  }

  Future<void> manual(String name, double g, String note) async {
    final out = await showEntryDialog(EntryDialog(title: 'Ввести вручную', note: note, name: name, grams: g));
    if (out != null) await saveNew(out, 'Ручной ввод');
  }

  Future<EntryOut?> showEntryDialog(EntryDialog d) => showDialog<EntryOut>(context: context, builder: (_) => d);

  Future<void> saveNew(EntryOut o, String src) async {
    if (o.save) await saveProduct(o.name, o.v, src, unit: o.unit);
    await insertEntry(o.name, o.grams, o.v, src, pieces: o.pieces);
    clearInputs();
  }

  void clearInputs() { byPiece = false; nameC.clear(); gramsC.clear(); nameF.requestFocus(); }

  Future<void> insertEntry(String name, double g, Per100 v, String? src, {double? pieces}) async {
    try {
      await sb.from('entries').insert({
        'day': dkey(day), 'name': name, 'grams': g, 'p': v.p, 'f': v.f, 'c': v.c, 'kcal': v.k, 'source': src,
        if (pieces != null) 'pieces': pieces,
      });
    } catch (_) {
      snack('Не удалось сохранить. Проверьте интернет.');
    }
    await load();
  }

  Future<void> saveProduct(String name, Per100 v, String? src, {double? unit}) async {
    try {
      await sb.from('products').upsert({
        'user_id': sb.auth.currentUser!.id, 'name': name, 'p': v.p, 'f': v.f, 'c': v.c, 'kcal': v.k, 'source': src,
        if (unit != null) 'unit_g': unit,
      }, onConflict: 'user_id,name');
      await loadProducts();
    } catch (_) {}
  }

  Future<void> edit(Entry e) async {
    final pc = e.pieces;
    final out = await showEntryDialog(EntryDialog(
        title: 'Изменить запись', note: '', name: e.name, grams: e.grams, v: e.v, source: e.source, edit: true,
        pieces: pc, unit: pc != null && pc > 0 ? e.grams / pc : unitFor(e.name)));
    if (out == null) return;
    try {
      if (out.delete) {
        await sb.from('entries').delete().eq('id', e.id);
      } else {
        await sb.from('entries').update({
          'name': out.name, 'grams': out.grams, 'p': out.v.p, 'f': out.v.f, 'c': out.v.c, 'kcal': out.v.k,
          if (out.pieces != null || e.pieces != null) 'pieces': out.pieces,
        }).eq('id', e.id);
        if (out.save) await saveProduct(out.name, out.v, e.source, unit: out.unit);
      }
    } catch (_) {
      snack('Не удалось сохранить. Проверьте интернет.');
    }
    await load();
  }

  Future<void> remove(Entry e) async {
    setState(() => entries.remove(e));
    try { await sb.from('entries').delete().eq('id', e.id); } catch (_) { snack('Не удалось удалить.'); }
    await load();
  }

  // ----- меню -----
  Future<void> clearDay() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Очистить ${nice(day).toLowerCase()}?'),
        content: Text('Будут удалены все записи за этот день (${entries.length}). Отменить нельзя.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Отмена')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Color(0xFFE05563)), onPressed: () => Navigator.pop(c, true), child: Text('Очистить')),
        ],
      ),
    );
    if (ok != true) return;
    try { await sb.from('entries').delete().eq('day', dkey(day)); } catch (_) { snack('Не удалось очистить.'); }
    await load();
  }

  Future<void> history() async {
    List rows = [];
    try {
      rows = await sb.from('entries').select('day,grams,p,f,c,kcal')
          .gte('day', dkey(today().subtract(Duration(days: 180)))) as List;
    } catch (_) {
      return snack('Нет связи с сервером.');
    }
    final by = <String, List<double>>{};
    for (final m in rows) {
      final g = dn(m['grams']) / 100;
      final t = by.putIfAbsent('${m['day']}', () => [0, 0, 0, 0]);
      t[0] += dn(m['p']) * g; t[1] += dn(m['f']) * g; t[2] += dn(m['c']) * g; t[3] += dn(m['kcal']) * g;
    }
    final days = by.keys.toList()..sort((a, b) => b.compareTo(a));
    if (!mounted) return;
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('История'),
        content: SizedBox(
          width: 360,
          child: days.isEmpty
              ? Text('Пока нет записей.')
              : ListView(shrinkWrap: true, children: [
                  for (final d in days)
                    ListTile(
                      title: Text(nice(DateTime.parse(d))),
                      subtitle: Text('${fk(by[d]![3])} ккал · Б ${f1(by[d]![0])} Ж ${f1(by[d]![1])} У ${f1(by[d]![2])}', style: TextStyle(color: mute)),
                      onTap: () => Navigator.pop(c, d),
                    ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('Закрыть'))],
      ),
    );
    if (pick != null) setDay(DateTime.parse(pick));
  }

  // ----- «Мои продукты»: поиск, добавление в день, новые продукты -----
  Future<void> productsSheet() async {
    var q = '';
    await showModalBottomSheet(
      context: context,
      backgroundColor: skin.dialog,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final list = [...products]..sort((a, b) => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
          final shown = q.isEmpty ? list : list.where((p) => '${p['name']}'.toLowerCase().contains(q.toLowerCase())).toList();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
            child: SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .85),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 8, 4),
                    child: Row(children: [
                      Expanded(child: Text('Мои продукты', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600))),
                      TextButton.icon(
                        onPressed: () async {
                          await newProductDialog();
                          set(() {});
                        },
                        icon: Icon(Icons.add),
                        label: Text('Новый'),
                      ),
                    ]),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      autofocus: !isAndroid,
                      decoration: deco('Поиск по моим продуктам', icon: Icons.search),
                      onChanged: (v) => set(() => q = v.trim()),
                    ),
                  ),
                  Flexible(
                    child: shown.isEmpty
                        ? Padding(
                            padding: EdgeInsets.all(20),
                            child: Text(
                                products.isEmpty
                                    ? 'Здесь будут ваши продукты. Нажмите «Новый», чтобы добавить первый, или ставьте галочку «Запомнить продукт» при добавлении.'
                                    : 'Ничего не нашлось.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: mute)),
                          )
                        : ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(8, 0, 8, 12), children: [
                            for (final p in shown)
                              ListTile(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                title: Text('${p['name']}'),
                                subtitle: Text(
                                    'Б ${f1(dn(p['p']))} · Ж ${f1(dn(p['f']))} · У ${f1(dn(p['c']))} · ${fk(dn(p['kcal']))} ккал / 100 г'
                                    '${p['unit_g'] != null && dn(p['unit_g']) > 0 ? ' · 1 шт = ${f1(dn(p['unit_g']))} г' : ''}',
                                    style: TextStyle(color: mute, fontSize: 12)),
                                onTap: () async {
                                  final added = await amountDialog(p);
                                  if (added && c.mounted) Navigator.pop(c);
                                },
                                trailing: IconButton(
                                  tooltip: 'Удалить продукт',
                                  icon: Icon(Icons.close, color: mute),
                                  onPressed: () async {
                                    try { await sb.from('products').delete().eq('id', '${p['id']}'); } catch (_) {}
                                    products.remove(p);
                                    set(() {});
                                    if (mounted) setState(() {});
                                  },
                                ),
                              ),
                          ]),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Сколько съели продукта из списка. true — запись добавлена.
  Future<bool> amountDialog(Map<String, dynamic> p) async {
    final unit = p['unit_g'] == null || dn(p['unit_g']) <= 0 ? null : dn(p['unit_g']);
    final v = Per100.of(p);
    final ctl = TextEditingController();
    var piece = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final n = parseNum(ctl.text) ?? 0;
          final g = piece && unit != null ? n * unit : n;
          final m = g / 100;
          return AlertDialog(
            backgroundColor: skin.dialog,
            title: Text('${p['name']}'),
            content: SizedBox(
              width: 340,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('На 100 г: Б ${f1(v.p)} · Ж ${f1(v.f)} · У ${f1(v.c)} · ${fk(v.k)} ккал', style: TextStyle(color: mute, fontSize: 13)),
                SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: ctl,
                      autofocus: true,
                      keyboardType: TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => set(() {}),
                      onSubmitted: (_) { if (g > 0) Navigator.pop(c, true); },
                      decoration: InputDecoration(
                        labelText: piece ? 'Количество, шт' : 'Граммовка, г',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ),
                  if (unit != null) ...[
                    SizedBox(width: 8),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: [ButtonSegment(value: false, label: Text('г')), ButtonSegment(value: true, label: Text('шт'))],
                      selected: {piece},
                      onSelectionChanged: (x) => set(() => piece = x.first),
                    ),
                  ],
                ]),
                SizedBox(height: 10),
                Text(g > 0 ? '${f1(g)} г: Б ${f1(v.p * m)} · Ж ${f1(v.f * m)} · У ${f1(v.c * m)} · ${fk(v.k * m)} ккал' : 'Введите, сколько съели.',
                    style: TextStyle(fontSize: 13)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Отмена')),
              FilledButton(onPressed: g > 0 ? () => Navigator.pop(c, true) : null, child: Text('Добавить')),
            ],
          );
        },
      ),
    );
    if (ok != true) return false;
    final n = parseNum(ctl.text) ?? 0;
    final usePiece = piece && unit != null;
    await insertEntry('${p['name']}', usePiece ? n * unit : n, v, (p['source'] as String?) ?? 'Мои продукты', pieces: usePiece ? n : null);
    snack('Добавлено: ${p['name']}');
    return true;
  }

  /// Новый продукт в список (без добавления в день).
  Future<void> newProductDialog() async {
    final n = TextEditingController(), pp = TextEditingController(), ff = TextEditingController(),
        cc = TextEditingController(), kk = TextEditingController(), uu = TextEditingController();
    String? warn;
    Widget fld(TextEditingController t, String l, {Color? col, bool isNum = true}) => Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: t,
            keyboardType: isNum ? TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
            decoration: InputDecoration(
              labelText: l, isDense: true,
              labelStyle: col == null ? null : TextStyle(color: col),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        );
    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          backgroundColor: skin.dialog,
          insetPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          title: Text('Новый продукт'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                fld(n, 'Название', isNum: false),
                Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 8), child: Text('На 100 г продукта:', style: TextStyle(color: mute, fontSize: 13))),
                Row(children: [Expanded(child: fld(pp, 'Белки', col: cP)), SizedBox(width: 8), Expanded(child: fld(ff, 'Жиры', col: cF))]),
                Row(children: [Expanded(child: fld(cc, 'Углеводы', col: cC)), SizedBox(width: 8), Expanded(child: fld(kk, 'Ккал', col: cK))]),
                fld(uu, 'Вес 1 шт, г — необязательно'),
                if (warn != null) Text(warn!, style: TextStyle(color: skin.err)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text('Отмена')),
            FilledButton(
              onPressed: () async {
                final name = n.text.trim();
                final v = Per100(parseNum(pp.text) ?? double.nan, parseNum(ff.text) ?? double.nan,
                    parseNum(cc.text) ?? double.nan, parseNum(kk.text) ?? double.nan);
                final u = parseNum(uu.text);
                if (name.isEmpty) return set(() => warn = 'Введите название.');
                if (!v.ok) return set(() => warn = 'Проверьте значения: числа не меньше 0, сумма БЖУ не больше 100 г, калорий не больше 950.');
                await saveProduct(name, v, 'Мои продукты', unit: u != null && u > 0 ? u : null);
                if (c.mounted) Navigator.pop(c);
                snack('Продукт сохранён: $name');
              },
              child: Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> signOut() async {
    if (isAndroid) {
      try {
        await HomeWidget.saveWidgetData<String>('wkey', null);
        await HomeWidget.saveWidgetData<String>('date', null);
        await HomeWidget.updateWidget(qualifiedAndroidName: widgetName);
      } catch (_) {}
    }
    await sb.auth.signOut();
  }

  Future<void> menu(String v) async {
    switch (v) {
      case 'widget': await setWidgetMode(true); return;
      case 'upd': await updatesMenu(); return;
      case 'look': await showDialog(context: context, builder: (_) => LookDialog()); return;
      case 'hist': return history();
      case 'pro': return roomy(() => showProScreen(context));
      case 'admin': return roomy(() => showAdmin(context));
      case 'stats': return roomy(() => showStats(context));
      case 'export':
        {
          final m = await exportDiary(context);
          if (m != null) snack(m);
        }
      case 'friends': return friends();
      case 'prod': return roomy(productsSheet);
      case 'clear': return clearDay();
      case 'out': return signOut();
      case 'ontop':
        {
          final s = await SharedPreferences.getInstance();
          final on = !(s.getBool('ontop') ?? false);
          await s.setBool('ontop', on);
          await applyWindowLayer();
          snack(on ? 'Окно всегда поверх других' : 'Окно ведёт себя как обычно');
        }
      case 'auto':
        {
          final on = !(await autostartOn());
          await setAutostart(on);
          snack(on ? 'Будет запускаться вместе с Windows' : 'Автозапуск выключен');
        }
    }
  }

  // ----- интерфейс -----
  static const _tileIdx = {'Белки': 0, 'Жиры': 1, 'Углеводы': 2, 'Калории': 3};

  Widget tile(String label, Color dot, String val, String unit) {
    final i = _tileIdx[label] ?? 0;
    final rot = skin.tileRot;
    final w = glass(
          tile: true,
          tint: skin.tileTints == null ? null : skin.tileTints![i],
          p: EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(children: [
              Container(width: 11, height: 11, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              SizedBox(width: 9),
              Flexible(child: Text(label, style: TextStyle(color: mute, fontSize: 15), overflow: TextOverflow.ellipsis)),
            ]),
            SizedBox(height: 2),
            Padding(
              padding: EdgeInsets.only(left: 18),
              child: FittedBox(
                fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                child: Text.rich(TextSpan(text: val, style: TextStyle(fontSize: 34, fontWeight: FontWeight.w500, color: skin.colorValues ? dot : ink), children: [
                  TextSpan(text: ' $unit', style: TextStyle(fontSize: 20)),
                ])),
              ),
            ),
          ]),
        );
    return Expanded(child: rot == null ? w : Transform.rotate(angle: rot[i] * math.pi / 180, child: w));
  }

  Widget maybeDrag(Widget w) => isWin && widgetMode.value ? DragToMoveArea(child: w) : w;

  Widget card(List<double> t, {bool compact = false}) {
    final row1 = [tile('Белки', cP, f1(t[0]), 'г'), SizedBox(width: 12), tile('Жиры', cF, f1(t[1]), 'г')];
    final row2 = [tile('Углеводы', cC, f1(t[2]), 'г'), SizedBox(width: 12), tile('Калории', cK, fk(t[3]), 'ккал')];
    final stats = compact
        ? Expanded(
            child: maybeDrag(Column(children: [
              Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: row1)),
              SizedBox(height: 12),
              Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: row2)),
            ])),
          )
        : Column(children: [Row(children: row1), SizedBox(height: 12), Row(children: row2)]);
    final head = skin.header;
    return glass(
              r: compact ? 0 : 34, edge: !compact, p: EdgeInsets.all(16),
              child: Column(children: [
                if (head != null && !compact)
                  Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(head, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700,
                          color: skin.cardFill.a == 0 ? onBg : ink)),
                    ),
                  ),
                stats,
                SizedBox(height: 14),
                RawAutocomplete<Map<String, dynamic>>(
                  textEditingController: nameC,
                  focusNode: nameF,
                  optionsBuilder: (v) {
                    final q = v.text.trim().toLowerCase();
                    if (q.isEmpty) return Iterable<Map<String, dynamic>>.empty();
                    return products.where((p) => '${p['name']}'.toLowerCase().contains(q)).take(6);
                  },
                  displayStringForOption: (p) => '${p['name']}',
                  optionsViewOpenDirection: compact ? OptionsViewOpenDirection.up : OptionsViewOpenDirection.down,
                  onSelected: (_) => gramsF.requestFocus(),
                  fieldViewBuilder: (c, ctl, fn, _) => TextField(
                    controller: ctl, focusNode: fn,
                    decoration: deco('Продукт', icon: Icons.search,
                        suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(tooltip: 'Мои продукты', onPressed: () => roomy(productsSheet), icon: Icon(Icons.bookmarks_outlined, color: mute)),
                          if (photoAllowed)
                            IconButton(tooltip: 'Еда по фото', onPressed: photo, icon: Icon(Icons.photo_camera_outlined, color: mute)),
                          if (isAndroid || kIsWeb)
                            IconButton(tooltip: 'Сканировать штрихкод', onPressed: scan, icon: Icon(Icons.qr_code_scanner, color: mute)),
                          SizedBox(width: 4),
                        ])),
                    textInputAction: TextInputAction.next, onSubmitted: (_) => gramsF.requestFocus(),
                  ),
                  optionsViewBuilder: (c, onSel, opts) => Align(
                    alignment: compact ? Alignment.bottomLeft : Alignment.topLeft,
                    child: Material(
                      color: skin.dialog,
                      borderRadius: BorderRadius.circular(18),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: compact ? 180 : 260, maxWidth: 380),
                        child: ListView(padding: EdgeInsets.all(6), shrinkWrap: true, children: [
                          for (final p in opts)
                            ListTile(
                              dense: true,
                              title: Text('${p['name']}'),
                              trailing: Text('${fk(dn(p['kcal']))} ккал/100 г', style: TextStyle(color: mute, fontSize: 12)),
                              onTap: () => onSel(p),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 14),
                TextField(
                  controller: gramsC, focusNode: gramsF,
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  decoration: unitFor(nameC.text) == null
                      ? deco('Граммовка', icon: Icons.scale_outlined, suffix: 'г')
                      : deco(byPiece ? 'Количество' : 'Граммовка', icon: Icons.scale_outlined,
                          suffixIcon: Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: TextButton(
                              onPressed: () => setState(() => byPiece = !byPiece),
                              child: Text(byPiece ? 'шт ⇄ г' : 'г ⇄ шт'),
                            ),
                          )),
                  onSubmitted: (_) => add(),
                ),
                SizedBox(height: 14),
                BigButton(label: searching ? 'Ищу…' : 'Добавить', icon: Icons.add, busy: searching, onTap: add),
              ]),
            );
  }

  @override
  Widget build(BuildContext context) {
    final t = totals();
    final email = sb.auth.currentUser?.email ?? '';
    if (isWin && widgetMode.value) {
      // Карточка заполняет всё окно и масштабируется вместе с ним.
      return LayoutBuilder(builder: (c, box) {
        final k = math.min(box.maxWidth / 340, box.maxHeight / 440).clamp(0.4, 4.0).toDouble();
        return Stack(children: [
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.fill,
              child: SizedBox(width: box.maxWidth / k, height: box.maxHeight / k, child: card(t, compact: true)),
            ),
          ),
          if (look.value.fall != 0)
            Positioned.fill(child: FallLayer(key: ValueKey('w${look.value.fall}'), kind: look.value.fall)),
          Positioned(
            top: 0, right: 0,
            child: IconButton(
              tooltip: 'Обычный режим',
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              onPressed: () => setWidgetMode(false),
              icon: Icon(Icons.open_in_full, color: mute),
            ),
          ),
        ]);
      });
    }
    return LayoutBuilder(builder: (context, box) {
    final wide = !isAndroid && box.maxWidth >= 1000;
    final normal = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 440),
        child: RefreshIndicator(
          onRefresh: () async { await load(); await loadProducts(); },
          child: ListView(padding: EdgeInsets.fromLTRB(14, 6, 14, 24), children: [
            Row(children: [
              if (streak != null)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: streakInfo,
                  child: Tooltip(
                    message: 'Огонёк: дней подряд с выполненной целью',
                    child: Padding(padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8), child: Flame(streak, textColor: onBg)),
                  ),
                ),
              IconButton(onPressed: () => setDay(day.subtract(Duration(days: 1))), icon: Icon(Icons.chevron_left, color: onBg), tooltip: 'Предыдущий день'),
              Expanded(
                child: TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(context: context, initialDate: day, firstDate: DateTime(2020), lastDate: DateTime(2100));
                    if (d != null) setDay(d);
                  },
                  child: Text(nice(day), style: TextStyle(color: onBg, fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
              IconButton(onPressed: () => setDay(day.add(Duration(days: 1))), icon: Icon(Icons.chevron_right, color: onBg), tooltip: 'Следующий день'),
              IconButton(
                tooltip: 'Друзья',
                icon: Icon(Icons.people_alt_outlined, color: onBg),
                onPressed: friends,
              ),
              if (!wide)
                IconButton(
                  tooltip: 'Развёрнутая версия',
                  icon: Icon(Icons.dashboard_customize_outlined, color: onBg),
                  onPressed: openDash,
                ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_horiz, color: onBg),
                onSelected: menu,
                itemBuilder: (c) => [
                  PopupMenuItem(value: 'pro', child: Row(children: [Text('КБЖУfidle '), ProBadge()])),
                  if (isAdmin) PopupMenuItem(value: 'admin', child: Text('Админ: выдать Pro')),
                  PopupMenuItem(value: 'friends', child: Text('Друзья')),
                  PopupMenuItem(value: 'look', child: Text('Внешний вид')),
                  PopupMenuItem(value: 'hist', child: Text('История')),
                  PopupMenuItem(value: 'stats', child: Text(isPro ? 'Статистика' : 'Статистика 🔒')),
                  PopupMenuItem(value: 'export', child: Text(isPro ? 'Выгрузить в Excel' : 'Выгрузить в Excel 🔒')),
                  PopupMenuItem(value: 'prod', child: Text('Мои продукты')),
                  if (entries.isNotEmpty) PopupMenuItem(value: 'clear', child: Text('Очистить день')),
                  if (isWin) PopupMenuItem(value: 'widget', child: Text('Режим виджета')),
                  if (isWin) PopupMenuItem(value: 'ontop', child: Text('Всегда поверх других окон: вкл/выкл')),
                  if (isWin) PopupMenuItem(value: 'auto', child: Text('Запуск вместе с Windows: вкл/выкл')),
                  if (updatesSupported) PopupMenuItem(value: 'upd', child: Text('Обновления')),
                  PopupMenuItem(value: 'out', child: Text('Выйти ($email)')),
                ],
              ),
            ]),
            SizedBox(height: 6),
            card(t),
            stepsRow(),
            if (err != null) Padding(padding: EdgeInsets.only(top: 10), child: Text(err!, textAlign: TextAlign.center, style: TextStyle(color: skin.err))),
            if (entries.isNotEmpty) ...[
              SizedBox(height: 14),
              glass(
                r: 26, p: EdgeInsets.all(6),
                child: Column(children: [
                  for (final e in entries)
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => edit(e),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(14, 8, 2, 8),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w500)),
                              Text('${e.pieces != null ? '${f1(e.pieces!)} шт · ' : ''}${f1(e.grams)} г · Б ${f1(e.p)} · Ж ${f1(e.f)} · У ${f1(e.c)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mute, fontSize: 13)),
                            ]),
                          ),
                          Text('${fk(e.k)} ккал'),
                          IconButton(onPressed: () => remove(e), tooltip: 'Удалить', icon: Icon(Icons.close, size: 20, color: mute)),
                        ]),
                      ),
                    ),
                ]),
              ),
            ] else if (loaded)
              Padding(padding: EdgeInsets.only(top: 16), child: Text('За этот день записей нет', textAlign: TextAlign.center, style: TextStyle(color: onBg))),
            Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text('Данные о продуктах: Open Food Facts. Проверяйте по упаковке.', textAlign: TextAlign.center, style: TextStyle(color: onBg.withAlpha(170), fontSize: 12)),
            ),
          ]),
        ),
      ),
    );
    // На телефоне: свайп вправо — развёрнутая версия.
    if (!wide) return SwipeArea(onRight: openDash, child: normal);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 440, child: normal),
      Expanded(child: DashboardPanels(key: ValueKey('dash${dkey(day)}'), steps: stepsShown, kg: kg)),
    ]);
    });
  }
}

// ---------- окно записи ----------
class EntryOut {
  final bool delete, save;
  final String name;
  final double grams;
  final double? pieces, unit;
  final Per100 v;
  EntryOut(this.name, this.grams, this.v, this.save, {this.delete = false, this.pieces, this.unit});
}

class EntryDialog extends StatefulWidget {
  final String title, note, name;
  final double? grams, pieces, unit;
  final Per100? v;
  final String? source;
  final bool edit;
  EntryDialog({super.key, required this.title, required this.note, required this.name, this.grams, this.v, this.source, this.edit = false, this.pieces, this.unit});
  @override
  State<EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<EntryDialog> {
  late final n = TextEditingController(text: widget.name);
  late final g = TextEditingController(text: widget.grams == null ? '' : f1(widget.grams!));
  late final p = TextEditingController(text: widget.v == null ? '' : f1(widget.v!.p));
  late final f = TextEditingController(text: widget.v == null ? '' : f1(widget.v!.f));
  late final c = TextEditingController(text: widget.v == null ? '' : f1(widget.v!.c));
  late final k = TextEditingController(text: widget.v == null ? '' : fk(widget.v!.k));
  late final u = TextEditingController(text: widget.unit == null ? '' : f1(widget.unit!));
  late final q = TextEditingController(text: widget.pieces == null ? '' : f1(widget.pieces!));
  late bool byPiece = widget.pieces != null && (widget.unit ?? 0) > 0;
  late bool save = !widget.edit;

  double? get unit { final x = parseNum(u.text); return x != null && x > 0 ? x : null; }
  double get grams {
    final un = unit;
    if (byPiece && un != null) return (parseNum(q.text) ?? 0) * un;
    return parseNum(g.text) ?? 0;
  }

  void switchMode(bool piece) {
    final un = unit;
    if (un == null) return;
    setState(() {
      if (piece && !byPiece) {
        final gr = parseNum(g.text);
        if (gr != null && gr > 0) q.text = f1(gr / un);
      } else if (!piece && byPiece) {
        final qq = parseNum(q.text);
        if (qq != null && qq > 0) g.text = f1(qq * un);
      }
      byPiece = piece;
    });
  }
  String? warn;

  Per100 get v => Per100(parseNum(p.text) ?? double.nan, parseNum(f.text) ?? double.nan, parseNum(c.text) ?? double.nan, parseNum(k.text) ?? double.nan);

  Widget field(TextEditingController ctl, String label, {Color? dot, bool number = true, bool autofocus = false}) => Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: ctl, autofocus: autofocus,
          keyboardType: number ? TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          onChanged: (_) => setState(() => warn = null),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: dot == null ? null : TextStyle(color: dot),
            floatingLabelStyle: dot == null ? null : TextStyle(color: dot),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );

  void submit() {
    final name = n.text.trim(), gr = grams, vv = v;
    final piece = byPiece && unit != null;
    if (name.isEmpty) return setState(() => warn = 'Введите название.');
    if (gr <= 0) return setState(() => warn = piece ? 'Введите количество.' : 'Введите граммовку.');
    if (!vv.ok) return setState(() => warn = 'Проверьте значения: числа не меньше 0, сумма БЖУ не больше 100 г, калорий не больше 950.');
    Navigator.pop(context, EntryOut(name, gr, vv, save, pieces: piece ? parseNum(q.text) : null, unit: unit));
  }

  @override
  Widget build(BuildContext context) {
    final grams = this.grams, vv = v, m = grams / 100;
    final hasUnit = unit != null;
    if (!hasUnit && byPiece) byPiece = false;
    final preview = grams > 0 && vv.ok
        ? 'На ${byPiece && hasUnit ? '${f1(parseNum(q.text) ?? 0)} шт (${f1(grams)} г)' : '${f1(grams)} г'}: Б ${f1(vv.p * m)} · Ж ${f1(vv.f * m)} · У ${f1(vv.c * m)} · ${fk(vv.k * m)} ккал'
        : 'Заполните граммовку и значения на 100 г (дробные — через запятую).';
    final noValues = widget.v == null;
    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      backgroundColor: skin.dialog,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.note.isNotEmpty) Padding(padding: EdgeInsets.only(bottom: 12), child: Text(widget.note, style: TextStyle(color: mute))),
            field(n, 'Продукт', number: false),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: byPiece ? field(q, 'Количество, шт') : field(g, 'Граммовка, г')),
              if (hasUnit) ...[
                SizedBox(width: 8),
                Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: [ButtonSegment(value: false, label: Text('г')), ButtonSegment(value: true, label: Text('шт'))],
                    selected: {byPiece},
                    onSelectionChanged: (x) => switchMode(x.first),
                  ),
                ),
              ],
            ]),
            Padding(padding: EdgeInsets.fromLTRB(4, 2, 4, 8), child: Text('На 100 г продукта:', style: TextStyle(color: mute, fontSize: 13))),
            Row(children: [Expanded(child: field(p, 'Белки', dot: cP, autofocus: noValues)), SizedBox(width: 8), Expanded(child: field(f, 'Жиры', dot: cF))]),
            Row(children: [Expanded(child: field(c, 'Углеводы', dot: cC)), SizedBox(width: 8), Expanded(child: field(k, 'Ккал', dot: cK))]),
            field(u, 'Вес 1 шт, г — необязательно'),
            Container(
              width: double.infinity, padding: EdgeInsets.all(12),
              decoration: BoxDecoration(color: skin.tileFill, borderRadius: BorderRadius.circular(14)),
              child: Text(preview, style: TextStyle(fontSize: 13)),
            ),
            if (widget.source != null) Padding(padding: EdgeInsets.only(top: 8), child: Text('Источник: ${widget.source}', style: TextStyle(color: mute, fontSize: 12))),
            if (warn != null) Padding(padding: EdgeInsets.only(top: 8), child: Text(warn!, style: TextStyle(color: skin.err))),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
              value: save, onChanged: (x) => setState(() => save = x ?? false),
              title: Text('Запомнить продукт'),
            ),
          ]),
        ),
      ),
      actions: [
        if (widget.edit)
          TextButton(
            onPressed: () => Navigator.pop(context, EntryOut('', 0, Per100(0, 0, 0, 0), false, delete: true)),
            child: Text('Удалить', style: TextStyle(color: Color(0xFFFF7A85))),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text('Отмена')),
        FilledButton(onPressed: submit, child: Text(widget.edit ? 'Сохранить' : 'Добавить')),
      ],
    );
  }
}
