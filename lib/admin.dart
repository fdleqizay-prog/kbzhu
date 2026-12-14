// Окно администратора: выдать или забрать Pro у пользователя.
// Кнопка видна только адресам из adminEmails, но настоящую проверку делает сервер
// (функции admin_* в setup.sql отказывают всем, кого нет в таблице app_admins).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'look.dart';
import 'main.dart';
import 'pro.dart';

const adminEmails = ['fdleqizay@gmail.com'];

bool get isAdmin => adminEmails.contains((sb.auth.currentUser?.email ?? '').toLowerCase());

String _date(dynamic v) {
  if (v == null) return '';
  final d = DateTime.tryParse('$v')?.toLocal();
  if (d == null) return '';
  if (d.year >= 2999) return 'навсегда';
  return 'до ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

String _err(Object e) {
  final m = e is PostgrestException ? e.message : '$e';
  if (m.contains('Could not find the function') || m.contains('PGRST202')) {
    return 'На сервере ещё нет обновления 1.9.0. Выполните setup.sql в Supabase → SQL Editor.';
  }
  if (m.contains('Нет прав')) return 'Нет прав администратора.';
  if (m.contains('не найден')) return 'Пользователь с такой почтой не найден.';
  return 'Ошибка: $m';
}

Future<void> showAdmin(BuildContext context) => showDialog(context: context, builder: (_) => const _AdminDialog());

class _AdminDialog extends StatefulWidget {
  const _AdminDialog();
  @override
  State<_AdminDialog> createState() => _AdminState();
}

class _AdminState extends State<_AdminDialog> {
  final q = TextEditingController();
  List found = [];
  List pros = [];
  String? msg;
  bool busy = false, searched = false;

  @override
  void initState() {
    super.initState();
    loadList();
  }

  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  Future<void> loadList() async {
    try {
      final r = await sb.rpc('admin_pro_list');
      pros = r is List ? r : [];
    } catch (e) {
      msg = _err(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> find() async {
    final t = q.text.trim();
    if (t.isEmpty) return;
    setState(() { busy = true; msg = null; });
    try {
      final r = await sb.rpc('admin_find', params: {'q': t});
      found = r is List ? r : [];
      searched = true;
    } catch (e) {
      msg = _err(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> give(String email, int days) async {
    setState(() { busy = true; msg = null; });
    try {
      final till = await sb.rpc('admin_give_pro', params: {'e': email, 'days': days});
      msg = 'Pro выдан: $email, ${_date(till)}.';
      await refreshPro();
      await loadList();
      if (searched) await find();
    } catch (e) {
      msg = _err(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> take(String email) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: skin.dialog,
        title: const Text('Забрать Pro?'),
        content: Text('У $email сразу пропадут функции Pro.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Забрать')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() { busy = true; msg = null; });
    try {
      await sb.rpc('admin_take_pro', params: {'e': email});
      msg = 'Pro забран у $email.';
      await loadList();
      if (searched) await find();
    } catch (e) {
      msg = _err(e);
    }
    if (mounted) setState(() => busy = false);
  }

  String who(Map u) {
    final n = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
    return n.isEmpty ? '${u['email']}' : '$n · ${u['email']}';
  }

  Widget userCard(Map u) {
    final email = '${u['email']}';
    final till = _date(u['pro_until']);
    final active = till.isNotEmpty && (till == 'навсегда' || (DateTime.tryParse('${u['pro_until']}')?.isAfter(DateTime.now()) ?? false));
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: mute.withAlpha(25), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(who(u), style: const TextStyle(fontWeight: FontWeight.w600)),
        if ('${u['code'] ?? ''}'.isNotEmpty) Text('ID ${u['code']}', style: TextStyle(color: mute, fontSize: 12)),
        Text(active ? 'Pro $till' : 'Pro нет', style: TextStyle(color: active ? skin.accent : mute, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          OutlinedButton(onPressed: busy ? null : () => give(email, 30), child: const Text('+ месяц')),
          OutlinedButton(onPressed: busy ? null : () => give(email, 365), child: const Text('+ год')),
          OutlinedButton(onPressed: busy ? null : () => give(email, 0), child: const Text('Навсегда')),
          if (active) TextButton(onPressed: busy ? null : () => take(email), child: Text('Забрать', style: TextStyle(color: skin.err))),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: skin.dialog,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [Text('Выдать'), ProBadge(size: 14)]),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Введите почту пользователя или его ID из 8 цифр (виден в разделе «Друзья»).', style: TextStyle(color: mute, fontSize: 13)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: q,
                    keyboardType: TextInputType.emailAddress,
                    decoration: deco('почта или ID', icon: Icons.search),
                    onSubmitted: (_) => find(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: busy ? null : find, child: const Text('Найти')),
              ]),
              if (busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
              if (msg != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(msg!, style: const TextStyle(fontWeight: FontWeight.w600))),
              if (searched && found.isEmpty && !busy)
                Padding(padding: const EdgeInsets.only(top: 10), child: Text('Никого не нашлось.', style: TextStyle(color: mute))),
              for (final u in found) userCard(Map.from(u as Map)),
              const SizedBox(height: 18),
              Text('Сейчас с Pro: ${pros.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              for (final u in pros)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(who(Map.from(u as Map))),
                  subtitle: Text('Pro ${_date(u['pro_until'])}', style: TextStyle(color: mute, fontSize: 12)),
                  trailing: IconButton(
                    tooltip: 'Забрать Pro',
                    icon: Icon(Icons.close, color: mute),
                    onPressed: busy ? null : () => take('${u['email']}'),
                  ),
                ),
              const SizedBox(height: 6),
              Text('У вас самого Pro всегда, как у администратора.', style: TextStyle(color: mute, fontSize: 12)),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть'))],
      );
}
