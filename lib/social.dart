// Друзья, личный ID и огонёк (серия дней, когда цель КБЖУ выполнена).
// Вся логика серии считается на сервере (функции my_streak и friends в Supabase).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'look.dart';
import 'main.dart';

/// Огонёк: n — сколько дней подряд, status — lit (горит), grey (серый), none (нет).
class Streak {
  final int n;
  final String status;
  final bool today, saved;
  final int rescues;
  Streak(Map m)
      : n = (m['n'] as num?)?.toInt() ?? 0,
        status = '${m['status'] ?? 'none'}',
        today = m['today'] == true,
        saved = m['saved'] == true,
        rescues = (m['rescues'] as num?)?.toInt() ?? 0;
}

class Profile {
  final String first, last, code;
  Profile(Map m)
      : first = '${m['first_name'] ?? ''}',
        last = '${m['last_name'] ?? ''}',
        code = '${m['code'] ?? ''}';
  String get name => '$first $last'.trim();
}

/// ID «12345678» показываем как «1234 5678», чтобы легче диктовать.
String niceCode(String c) => c.length == 8 ? '${c.substring(0, 4)} ${c.substring(4)}' : c;

Future<Streak?> loadStreak() async {
  try {
    final r = await sb.rpc('my_streak', params: {'d': dkey(today())});
    return r is Map ? Streak(r) : null;
  } catch (_) {
    return null; // сервер ещё не обновлён или нет связи — огонёк просто не показываем
  }
}

Future<Profile?> loadProfile() async {
  try {
    final r = await sb.rpc('my_profile');
    return r is Map ? Profile(r) : null;
  } catch (_) {
    return null;
  }
}

const flameColor = Color(0xFFFF7A1A);

/// Значок огонька с числом (левый верхний угол и список друзей).
class Flame extends StatelessWidget {
  final Streak? s;
  final double size;
  final Color? textColor;
  Flame(this.s, {super.key, this.size = 24, this.textColor});
  @override
  Widget build(BuildContext context) {
    final st = s?.status ?? 'none';
    final n = s?.n ?? 0;
    final Color c = st == 'lit' ? flameColor : (st == 'grey' ? Color(0xFF9AA0A6) : (textColor ?? mute).withAlpha(110));
    // Горит, но сегодня цель ещё не выполнена — чуть приглушённый.
    final dim = st == 'lit' && s?.today != true;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Opacity(opacity: dim ? 0.6 : 1, child: Icon(st == 'none' ? Icons.local_fire_department_outlined : Icons.local_fire_department, color: c, size: size)),
      SizedBox(width: 2),
      Text('$n', style: TextStyle(color: st == 'lit' ? c : (textColor ?? mute), fontWeight: FontWeight.w700, fontSize: size * 0.68)),
    ]);
  }
}

String streakText(Streak s) {
  final days = daysWord(s.n);
  switch (s.status) {
    case 'lit':
      if (s.saved && !s.today) return 'Огонёк спасён шагами! ${s.n} $days подряд. Выполните цель сегодня, чтобы прибавить ещё день.';
      if (s.today) return 'Цель на сегодня выполнена! Огонёк горит ${s.n} $days подряд.';
      return 'Огонёк горит ${s.n} $days подряд. Выполните цель КБЖУ сегодня, чтобы он вырос.';
    case 'grey':
      return 'Вчера цель не выполнена, огонёк серый. Пройдите сегодня 15 000 шагов, чтобы его спасти, иначе завтра он погаснет. Спасений в этом месяце осталось: ${s.rescues}.';
    default:
      return 'Огонька пока нет. Выполните цель КБЖУ за день, и он загорится.';
  }
}

String daysWord(int n) {
  final a = n % 100, b = n % 10;
  if (a >= 11 && a <= 14) return 'дней';
  if (b == 1) return 'день';
  if (b >= 2 && b <= 4) return 'дня';
  return 'дней';
}

/// Окно с объяснением огонька. Возвращает true, если нажали «Друзья».
Future<bool?> showStreakInfo(BuildContext context, Streak s) => showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        title: Row(children: [Flame(s, size: 30, textColor: ink), SizedBox(width: 10), Expanded(child: Text('Огонёк'))]),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(streakText(s)),
            SizedBox(height: 14),
            Text('Как это работает', style: TextStyle(fontWeight: FontWeight.w600)),
            SizedBox(height: 4),
            Text(
              '• День засчитан, если калории в пределах ±10% от цели, а белки, жиры и углеводы — в пределах ±20%.\n'
              '• Не выполнили цель — на следующий день огонёк серый. Пройдите в этот день 15 000 шагов, и он спасён. Так можно 2 раза в месяц.\n'
              '• Не спасли — огонёк гаснет, и серия начинается заново.\n'
              '• Цели меняются в развёрнутой версии.',
              style: TextStyle(color: mute, fontSize: 13),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Друзья')),
          TextButton(onPressed: () => Navigator.pop(c), child: Text('Закрыть')),
        ],
      ),
    );

/// Спросить имя и фамилию (для тех, кто зарегистрировался до версии 1.6.0).
Future<bool> askName(BuildContext context, {Profile? p, bool first = false}) async {
  final f = TextEditingController(text: p?.first ?? ''), l = TextEditingController(text: p?.last ?? '');
  String? err;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        backgroundColor: skin.dialog,
        title: Text(first ? 'Как вас зовут?' : 'Ваше имя'),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (first) Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Друзья увидят ваше имя, когда вы добавите друг друга.', style: TextStyle(color: mute))),
            TextField(controller: f, textCapitalization: TextCapitalization.words, decoration: deco('Имя', icon: Icons.person_outline), textInputAction: TextInputAction.next),
            SizedBox(height: 10),
            TextField(controller: l, textCapitalization: TextCapitalization.words, decoration: deco('Фамилия', icon: Icons.badge_outlined)),
            if (err != null) Padding(padding: EdgeInsets.only(top: 10), child: Text(err!, style: TextStyle(color: skin.err))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(first ? 'Позже' : 'Отмена')),
          TextButton(
            onPressed: () async {
              if (f.text.trim().isEmpty || l.text.trim().isEmpty) return set(() => err = 'Впишите имя и фамилию.');
              try {
                await sb.rpc('set_name', params: {'f': f.text.trim(), 'l': l.text.trim()});
                if (c.mounted) Navigator.pop(c, true);
              } catch (_) {
                set(() => err = 'Нет связи с сервером. Попробуйте позже.');
              }
            },
            child: Text('Сохранить'),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}

/// Окно «Друзья»: мой ID, добавить по ID, заявки и список с огоньками.
class FriendsDialog extends StatefulWidget {
  FriendsDialog({super.key});
  @override
  State<FriendsDialog> createState() => _FriendsState();
}

class _FriendsState extends State<FriendsDialog> {
  Profile? me;
  List<Map> list = [];
  bool loading = true, busy = false;
  String? err, info;
  final codeC = TextEditingController();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await sb.rpc('my_profile');
      final r = await sb.rpc('friends', params: {'d': dkey(today())});
      me = Profile(p as Map);
      list = (r as List).cast<Map>();
      err = null;
    } catch (_) {
      err = 'Не получилось загрузить друзей. Проверьте интернет. Если не помогло — сервер ещё не обновлён до версии 1.6.0.';
    }
    loading = false;
    if (mounted) setState(() {});
  }

  Future<void> add() async {
    final c = codeC.text.replaceAll(RegExp(r'\D'), '');
    if (c.length != 8) return setState(() { info = null; err = 'ID — это 8 цифр. Попросите друга открыть «Друзья» и продиктовать его ID.'; });
    setState(() { busy = true; err = null; info = null; });
    try {
      final r = '${await sb.rpc('friend_request', params: {'c': c})}';
      const msg = {
        'sent': 'Заявка отправлена. Друг появится в списке, когда примет её.',
        'accepted': 'Готово! Этот человек уже звал вас в друзья — теперь вы друзья.',
        'pending': 'Заявка уже отправлена, ждём ответа.',
        'friends': 'Вы уже друзья.',
        'self': 'Это ваш собственный ID 🙂',
        'notfound': 'Человека с таким ID нет. Проверьте цифры.',
        'limit': 'Слишком много заявок без ответа. Подождите, пока их примут.',
      };
      final ok = r == 'sent' || r == 'accepted';
      if (ok) codeC.clear();
      if (ok || r == 'pending' || r == 'friends') { info = msg[r]; } else { err = msg[r] ?? 'Не получилось. Попробуйте позже.'; }
      await load();
    } catch (_) {
      err = 'Нет связи с сервером. Попробуйте позже.';
    }
    busy = false;
    if (mounted) setState(() {});
  }

  Future<void> act(String fn, String id) async {
    setState(() => busy = true);
    try {
      await sb.rpc(fn, params: {'other': id});
      await load();
    } catch (_) {
      err = 'Нет связи с сервером. Попробуйте позже.';
    }
    busy = false;
    if (mounted) setState(() {});
  }

  Future<void> confirmRemove(Map f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        title: Text('Удалить из друзей?'),
        content: Text('${f['first_name']} ${f['last_name']}'.trim()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Удалить')),
        ],
      ),
    );
    if (ok == true) await act('friend_remove', '${f['id']}');
  }

  Widget person(Map f) {
    final name = '${f['first_name']} ${f['last_name']}'.trim();
    final state = '${f['state']}';
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: skin.accent.withAlpha(60),
          child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
        ),
        SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? 'Без имени' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w500)),
            Text(state == 'incoming' ? 'Хочет добавить вас в друзья' : (state == 'outgoing' ? 'Заявка отправлена' : 'ID ${niceCode('${f['code']}')}'),
                style: TextStyle(color: mute, fontSize: 12)),
          ]),
        ),
        if (state == 'friend') ...[
          Flame(f['streak'] is Map ? Streak(f['streak']) : null, size: 22, textColor: ink),
          IconButton(tooltip: 'Удалить из друзей', onPressed: busy ? null : () => confirmRemove(f), icon: Icon(Icons.close, size: 18, color: mute)),
        ],
        if (state == 'incoming') ...[
          IconButton(tooltip: 'Принять', onPressed: busy ? null : () => act('friend_accept', '${f['id']}'), icon: Icon(Icons.check_circle, color: Color(0xFF34A853))),
          IconButton(tooltip: 'Отклонить', onPressed: busy ? null : () => act('friend_remove', '${f['id']}'), icon: Icon(Icons.cancel_outlined, color: mute)),
        ],
        if (state == 'outgoing')
          TextButton(onPressed: busy ? null : () => act('friend_remove', '${f['id']}'), child: Text('Отменить', style: TextStyle(color: mute))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = me;
    return AlertDialog(
      backgroundColor: skin.dialog,
      title: Text('Друзья'),
      content: SizedBox(
        width: 380,
        child: loading
            ? SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : ListView(shrinkWrap: true, children: [
                if (m != null) ...[
                  Container(
                    padding: EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(color: skin.tileFill, borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m.name.isEmpty ? 'Имя не указано' : m.name, style: TextStyle(fontWeight: FontWeight.w600)),
                          Text('Ваш ID: ${niceCode(m.code)}', style: TextStyle(fontSize: 16, letterSpacing: 1)),
                        ]),
                      ),
                      IconButton(
                        tooltip: 'Скопировать ID',
                        icon: Icon(Icons.copy, size: 18, color: mute),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: m.code));
                          setState(() { err = null; info = 'ID скопирован. Отправьте его другу.'; });
                        },
                      ),
                      IconButton(
                        tooltip: 'Изменить имя',
                        icon: Icon(Icons.edit_outlined, size: 18, color: mute),
                        onPressed: () async {
                          if (await askName(context, p: m)) load();
                        },
                      ),
                    ]),
                  ),
                  SizedBox(height: 12),
                ],
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: codeC,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')), LengthLimitingTextInputFormatter(10)],
                      decoration: deco('ID друга', icon: Icons.person_add_alt),
                      onSubmitted: (_) => add(),
                    ),
                  ),
                  SizedBox(width: 6),
                  IconButton.filledTonal(tooltip: 'Добавить', onPressed: busy ? null : add, icon: Icon(Icons.add)),
                ]),
                if (err != null) Padding(padding: EdgeInsets.only(top: 10), child: Text(err!, style: TextStyle(color: skin.err))),
                if (info != null) Padding(padding: EdgeInsets.only(top: 10), child: Text(info!)),
                SizedBox(height: 10),
                if (list.isEmpty && err == null)
                  Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Пока никого. Добавьте друга по его ID.', style: TextStyle(color: mute)))
                else
                  for (final f in list) person(f),
              ]),
      ),
      actions: [
        TextButton(onPressed: loading ? null : () { setState(() => loading = true); load(); }, child: Text('Обновить')),
        TextButton(onPressed: () => Navigator.pop(context), child: Text('Закрыть')),
      ],
    );
  }
}
