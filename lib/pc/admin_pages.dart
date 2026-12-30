// Разделы администратора: пользователи и роли, реквизиты.
import 'package:flutter/material.dart';

import '../repo.dart';
import '../roles.dart';
import '../screens/settings_screen.dart';
import '../settings.dart';
import '../widgets.dart';
import 'admin_auth.dart';
import 'common.dart';

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  late Future<List<Rec>> _users = Repo.users();
  late Future<List<Rec>> _req = Repo.requests().catchError((_) => <Rec>[]);

  void _reload() => setState(() {
        _users = Repo.users();
        _req = Repo.requests().catchError((_) => <Rec>[]);
      });

  /// Заявки «забыл пароль»: отправить письмо для нового пароля или закрыть.
  Widget _requests() => FutureBuilder<List<Rec>>(
        future: _req,
        builder: (context, snap) {
          final l = snap.data ?? const <Rec>[];
          if (l.isEmpty) return const SizedBox.shrink();
          return Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('Заявки (${l.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              for (final r in l)
                ListTile(
                  leading: const Icon(Icons.lock_reset),
                  title: Text('Забыл пароль: ${r['email']}'),
                  subtitle: Text(fmtDate(r['at'] as String?)),
                  trailing: Wrap(spacing: 8, children: [
                    FilledButton(
                      onPressed: () async {
                        final e = '${r['email']}';
                        final err = await sendPasswordReset(e);
                        if (!context.mounted) return;
                        if (err != null) {
                          toast(context, err);
                          return;
                        }
                        await Repo.closeRequest(r['id'] as String, 'письмо отправлено');
                        Repo.logChange('user', e, 'Сброс пароля по заявке: $e');
                        if (context.mounted) toast(context, 'Письмо для нового пароля отправлено на $e');
                        _reload();
                      },
                      child: const Text('Отправить письмо'),
                    ),
                    TextButton(
                      onPressed: () async {
                        await Repo.closeRequest(r['id'] as String, 'закрыто');
                        _reload();
                      },
                      child: const Text('Закрыть'),
                    ),
                  ]),
                ),
            ]),
          );
        },
      );

  Future<void> _edit(Rec? u) async {
    final email = TextEditingController(text: u?['email'] as String? ?? '');
    final name = TextEditingController(text: u?['name'] as String? ?? '');
    final pass = TextEditingController();
    final roles = <String>{...List<String>.from(u?['roles'] as List? ?? [])};
    var active = u?['active'] != false;
    var login = u?['login'] as String? ?? 'google';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(u == null ? 'Новый пользователь' : 'Пользователь'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const DlgTitle('Как входит'),
              RadioGroup<String>(
                groupValue: login,
                onChanged: (v) => setD(() => login = v ?? login),
                child: const Row(children: [
                  Expanded(child: RadioListTile<String>(dense: true, value: 'google', title: Text('Через Google'))),
                  Expanded(child: RadioListTile<String>(dense: true, value: 'password', title: Text('По паролю'))),
                ]),
              ),
              TextField(
                controller: email,
                enabled: u == null,
                decoration: InputDecoration(
                  labelText: login == 'google' ? 'Почта Google-аккаунта' : 'Почта',
                  helperText: login == 'google'
                      ? 'Тот адрес, которым человек входит в Google (например …@gmail.com)'
                      : 'Ей человек будет входить вместе с паролем',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                  controller: name,
                  decoration: InputDecoration(
                      labelText: 'Имя',
                      helperText: login == 'google' ? 'Пусто — подставится из Google при первом входе' : null)),
              if (u == null && login == 'password') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: pass,
                  decoration: const InputDecoration(
                    labelText: 'Пароль для входа',
                    helperText: 'Минимум 6 символов. Сменить его человек сможет в «Моих настройках»',
                  ),
                ),
              ],
              const DlgTitle('Роли'),
              for (final r in Role.values)
                CheckboxListTile(
                  dense: true,
                  value: roles.contains(r.name),
                  onChanged: (v) => setD(() => v == true ? roles.add(r.name) : roles.remove(r.name)),
                  secondary: Icon(roleIcons[r], color: roleColors[r]),
                  title: Text(roleNames[r]!),
                ),
              SwitchListTile(
                value: active,
                onChanged: (v) => setD(() => active = v),
                title: const Text('Доступ открыт'),
              ),
              if (u != null && login == 'password')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.lock_reset),
                    label: const Text('Сбросить пароль — отправить письмо'),
                    onPressed: () async {
                      final err = await sendPasswordReset(email.text);
                      if (ctx.mounted) {
                        toast(ctx, err ?? 'Письмо со ссылкой для нового пароля отправлено на ${email.text}');
                      }
                      if (err == null) Repo.logChange('user', email.text, 'Сброс пароля: ${email.text}');
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Text(login == 'google'
                  ? 'Человек нажимает «Войти через Google» и выбирает этот аккаунт. Пароль не нужен.'
                  : 'Сменить пароль человек может сам: «Мои настройки» → «Сменить пароль». '
                      'Забыл — придёт заявка вверх этой страницы.'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final e = normEmail(email.text);
    if (!e.contains('@')) {
      if (mounted) toast(context, 'Нужна почта');
      return;
    }
    if (u == null && login == 'password') {
      if (pass.text.length < 6) {
        if (mounted) toast(context, 'Задайте пароль — минимум 6 символов');
        return;
      }
      final err = await createLogin(e, pass.text);
      if (err != null && mounted) toast(context, err);
      if (err != null && !err.startsWith('Вход для этой почты уже есть')) return;
    }
    await Repo.saveUser(e,
        roles: roles.toList(),
        active: active,
        login: login,
        name: name.text.trim().isEmpty ? (u?['name'] as String?) : name.text.trim());
    Repo.logChange('user', e,
        'Пользователь $e: ${roles.map((r) => roleNames[roleByName(r)] ?? r).join(', ')}${active ? '' : ' (отключён)'}');
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Rec>>(
      future: _users,
      builder: (context, snap) {
        final list = snap.data ?? const <Rec>[];
        return ListView(children: [
          PageHead(title: 'Пользователи', actions: [
            FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.person_add_alt), label: const Text('Добавить')),
          ]),
          _requests(),
          const PageNote('$ownerEmail — владелец: все роли всегда, изменить нельзя.'),
          if (snap.hasError) PageNote('Не удалось прочитать: ${snap.error}'),
          TableBox(
            empty: snap.hasData ? 'Других пользователей пока нет' : 'Загрузка…',
            columns: const [
              DataColumn(label: Text('Почта')),
              DataColumn(label: Text('Имя')),
              DataColumn(label: Text('Вход')),
              DataColumn(label: Text('Роли')),
              DataColumn(label: Text('Доступ')),
            ],
            rows: [
              for (final u in list.where((u) => u['email'] != ownerEmail))
                DataRow(onSelectChanged: (_) => _edit(u), cells: [
                  DataCell(Text('${u['email'] ?? u['id']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  DataCell(Text('${u['name'] ?? ''}')),
                  DataCell(Text(switch (u['login']) { 'password' => 'пароль', 'google' => 'Google', _ => '—' })),
                  DataCell(Wrap(spacing: 6, children: [
                    for (final r in List<String>.from(u['roles'] as List? ?? []).map(roleByName).whereType<Role>())
                      Chip(
                        avatar: Icon(roleIcons[r], size: 16, color: roleColors[r]),
                        label: Text(roleNames[r]!),
                        visualDensity: VisualDensity.compact,
                      ),
                  ])),
                  DataCell(Icon(u['active'] == false ? Icons.block : Icons.check_circle_outline,
                      color: u['active'] == false ? Theme.of(context).colorScheme.error : const Color(0xFF2E7D32))),
                ]),
            ],
          ),
        ]);
      },
    );
  }
}

/// Реквизиты в документах — общие для телефона и ПК.
class RequisitesPage extends StatefulWidget {
  const RequisitesPage({super.key});
  @override
  State<RequisitesPage> createState() => _RequisitesPageState();
}

class _RequisitesPageState extends State<RequisitesPage> {
  final s = Settings.instance;
  late final _ka = TextEditingController(text: s.requisitesKa);
  late final _en = TextEditingController(text: s.requisitesEn);
  late final _ru = TextEditingController(text: s.requisitesRu);

  @override
  Widget build(BuildContext context) {
    Widget box(String label, TextEditingController c) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: SizedBox(
            width: 640,
            child: TextField(
              controller: c,
              minLines: 4,
              maxLines: 10,
              decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
            ),
          ),
        );
    return ListView(children: [
      PageHead(title: 'Реквизиты', actions: [
        FilledButton.icon(
          onPressed: () {
            s.requisitesKa = _ka.text;
            s.requisitesEn = _en.text;
            s.requisitesRu = _ru.text;
            Repo.pushRequisites();
            Repo.logChange('config', 'requisites', 'Реквизиты изменены');
            toast(context, 'Сохранено — телефон получит их при следующей синхронизации');
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Сохранить'),
        ),
      ]),
      const PageNote('Печатаются в счетах: банк, IBAN, ИП. Обязательно — оплата только безналом.'),
      box('Реквизиты (ქართული)', _ka),
      box('Реквизиты (English)', _en),
      box('Реквизиты (Русский)', _ru),
    ]);
  }
}

/// Тарифы — общие для всех нарядов. Каждое изменение уходит в облако и в журнал изменений.
class TariffsPage extends StatefulWidget {
  const TariffsPage({super.key});
  @override
  State<TariffsPage> createState() => _TariffsPageState();
}

class _TariffsPageState extends State<TariffsPage> {
  late Map<String, dynamic> _last = Settings.instance.tariffs();

  static const _names = {
    'kmRate': 'Цена за км',
    'roundTrip': 'Туда и обратно',
    'minTrip': 'Минимальный выезд',
    'masterHome': 'Населённый пункт мастера',
    'laborRate': 'Нормо-час',
    'coefKm1': 'Граница 1, км',
    'coef1': 'Коэффициент 1',
    'coefKm2': 'Граница 2, км',
    'coef2': 'Коэффициент 2',
    'markup': 'Наценка, %',
    'minWarranty': 'Минимальная гарантия, мес',
    'toDefMonths': 'Периодичность ТО, мес',
  };

  void _changed() {
    final now = Settings.instance.tariffs();
    if (Settings.instance.applyingRemote) {
      _last = now;
      return;
    }
    final diff = [
      for (final k in now.keys)
        if ('${now[k]}' != '${_last[k]}') '${_names[k] ?? k}: ${_last[k]} → ${now[k]}',
    ];
    if (diff.isEmpty) return;
    _last = now;
    Repo.pushTariffs();
    Repo.logChange('tariffs', 'shared', 'Тарифы — ${diff.join('; ')}');
  }

  @override
  void initState() {
    super.initState();
    Settings.instance.addListener(_changed);
  }

  @override
  void dispose() {
    Settings.instance.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          // своя навигация — «Запомненные цены» открываются здесь же
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const SettingsScreen(tariffs: true)),
          ),
        ),
      );
}
