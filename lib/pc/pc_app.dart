// ServiceBook для ПК. Вверху — переключатель роли: каждый видит программу так, как увидит этот человек.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../audit.dart';
import '../commands.dart';
import '../pc_split.dart';
import '../profile_sync.dart';
import '../repo.dart';
import '../roles.dart';
import '../screens/calendar.dart';
import '../screens/customers.dart';
import '../screens/help.dart';
import '../screens/home.dart';
import '../screens/login.dart';
import '../screens/orders.dart';
import '../screens/parts.dart';
import '../screens/settings_screen.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'acc_pages.dart';
import 'admin_pages.dart';
import 'supply_pages.dart';

const pcVersion = '0.26';

class PcApp extends StatelessWidget {
  const PcApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => MaterialApp(
        title: 'ServiceBook',
        debugShowCheckedModeBanner: false,
        themeMode: s.themeMode,
        theme: buildTheme(s.seed, Brightness.light),
        darkTheme: buildTheme(s.seed, Brightness.dark),
        home: StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            final u = snap.data;
            return u == null ? const LoginScreen() : PcRoot(key: ValueKey(u.email), email: u.email);
          },
        ),
      ),
    );
  }
}

/// Главное окно. [roles] — для тестов (без Firebase).
class PcRoot extends StatefulWidget {
  final String? email;
  final Set<Role>? roles;
  final bool signOut;
  const PcRoot({super.key, this.email, this.roles, this.signOut = true});
  @override
  State<PcRoot> createState() => _PcRootState();
}

class _PcRootState extends State<PcRoot> {
  Set<Role>? _roles;
  Role? _role;
  final _tab = {Role.repair: 0, Role.accountant: 0, Role.supply: 0, Role.admin: 0};
  Timer? _timer;
  Timer? _pingTimer;
  bool _online = true;

  /// Проверка связи с базой каждые 15 секунд (в браузере нет копии базы, как на телефоне).
  Future<void> _ping() async {
    final ok = await Repo.ping();
    if (mounted && ok != _online) setState(() => _online = ok);
  }
  String? _photo;
  AccData? _d;
  Object? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Repo.currentUser = normEmail(widget.email);
    _init();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pingTimer?.cancel();
    super.dispose();
  }

  /// Как в телефоне: постоянные номера нарядов, тарифы и реквизиты из облака.
  Future<void> _sync() async {
    try {
      await Repo.assignNumbers();
      await Repo.pullConfig(seed: Repo.currentUser == ownerEmail);
      dataChanged();
    } catch (_) {}
  }

  Future<void> _init() async {
    Set<Role> r;
    try {
      r = widget.roles ?? await rolesFor(widget.email);
    } catch (e) {
      r = {};
      _err = e;
    }
    final saved = roleByName(Settings.instance.pcRole);
    final first = [Role.accountant, Role.supply, Role.admin, Role.repair].where(r.contains).firstOrNull;
    if (!mounted) return;
    setState(() {
      _roles = r;
      _role = r.contains(saved) ? saved : first;
    });
    if (_role == Role.accountant) await _load();
    if (widget.roles == null) {
      // личные настройки вида — свои у каждого; тарифы и реквизиты — общие
      await Repo.pullPersonal(Repo.currentUser);
      watchPersonal();
      final photo = await syncGoogleProfile();
      if (mounted && photo != null) setState(() => _photo = photo);
      await _sync();
      _timer = Timer.periodic(const Duration(minutes: 1), (_) => _sync());
      _pingTimer = Timer.periodic(const Duration(seconds: 15), (_) => _ping());
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final d = await AccData.load();
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) setState(() => _err = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _switch(Role r) {
    setState(() => _role = r);
    Settings.instance.pcRole = r.name;
    if (r == Role.accountant) _load(); // свежие данные после работы «ремонтником»
  }

  @override
  Widget build(BuildContext context) {
    final roles = _roles;
    if (roles == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final role = _role;
    if (role == null) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 48),
            const SizedBox(height: 12),
            Text('Для ${widget.email} доступ не открыт.\nПопросите администратора добавить вас в «Пользователи».',
                textAlign: TextAlign.center),
            if (_err != null) Text('$_err'),
            const SizedBox(height: 16),
            if (widget.signOut)
              OutlinedButton(onPressed: () => FirebaseAuth.instance.signOut(), child: const Text('Выйти')),
          ]),
        ),
      );
    }
    final color = roleColors[role]!;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: color,
        foregroundColor: Colors.white,
        titleSpacing: 16,
        title: Row(children: [
          const Icon(Icons.menu_book),
          const SizedBox(width: 10),
          const Text('ServiceBook $pcVersion', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(width: 24),
          // переключатель роли
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<Role>(
                value: role,
                dropdownColor: color,
                iconEnabledColor: Colors.white,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                items: [
                  for (final r in Role.values.where(roles.contains))
                    DropdownMenuItem(
                      value: r,
                      child: Row(children: [
                        Icon(roleIcons[r], color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                        Text('Роль: ${roleNames[r]}'),
                      ]),
                    ),
                ],
                onChanged: roles.length < 2
                    ? null
                    : (r) {
                        if (r != null) _switch(r);
                      },
              ),
            ),
          ),
        ]),
        actions: [
          IconButton(
            tooltip: 'Инструкция',
            icon: const Icon(Icons.help_outline),
            onPressed: _help,
          ),
          if (role == Role.accountant)
            IconButton(
              tooltip: 'Обновить из базы',
              onPressed: _busy ? null : _load,
              icon: _busy
                  ? const SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.refresh),
            ),
          const SizedBox(width: 4),
          _avatar(),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(children: [
        // нет связи с базой — видно сразу, а не после потерянной правки
        if (!_online)
          Material(
            color: Theme.of(context).colorScheme.error,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                Icon(Icons.cloud_off, color: Colors.white),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Нет связи с базой. Изменения уйдут, когда связь вернётся, — не закрывайте и не обновляйте страницу.',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ),
          ),
        Expanded(
          child: switch (role) {
            Role.repair => _repair(),
            Role.accountant => _accountant(),
            Role.supply => _supply(),
            Role.admin => _admin(),
          },
        ),
      ]),
    );
  }

  /// «?» — сразу глава и подраздел той страницы, где сейчас человек.
  void _help() {
    final tab = _tab[_role] ?? 0;
    final (String ch, List<String?> heads) = switch (_role ?? Role.repair) {
      Role.repair => ('4.', const <String?>[null]),
      Role.accountant => (
          '5.',
          const ['В работе', 'К выставлению', 'Счета', 'Оплата и поступления', 'Расчёты', 'Закупки', 'Журнал']
        ),
      Role.supply => ('6.', const ['Заявки', 'Склад', 'Поставщики', 'Закупки']),
      Role.admin => ('7.', const ['Пользователи', 'Тарифы', 'Тарифы']),
    };
    openHelpAt(context, ch, heading: tab < heads.length ? heads[tab] : null);
  }

  void _mySettings() => Navigator.push(
      context,
      MaterialPageRoute(
          builder: (ctx) => Material(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: SettingsScreen(header: _Profile(email: Repo.currentUser)),
                  ),
                ),
              )));

  /// Аватар с инициалами и почтой: «Мои настройки», «Инструкция», «Выйти».
  Widget _avatar() {
    final email = widget.email ?? '';
    final letter = email.isEmpty ? '?' : email[0].toUpperCase();
    return PopupMenuButton<String>(
      tooltip: 'Мои настройки',
      position: PopupMenuPosition.under,
      onSelected: (v) async {
        switch (v) {
          case 'me':
            _mySettings();
          case 'help':
            _help();
          case 'out':
            if (await confirm(context, 'Выйти из учётной записи?')) await FirebaseAuth.instance.signOut();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'me', child: ListTile(leading: Icon(Icons.tune), title: Text('Мои настройки'))),
        const PopupMenuItem(
            value: 'help', child: ListTile(leading: Icon(Icons.help_outline), title: Text('Инструкция'))),
        if (widget.signOut)
          const PopupMenuItem(value: 'out', child: ListTile(leading: Icon(Icons.logout), title: Text('Выйти'))),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: Colors.white,
            foregroundImage: _photo == null ? null : NetworkImage(_photo!),
            child: Text(letter, style: TextStyle(color: roleColors[_role]!, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 8),
          Text(email.isEmpty ? 'Я' : email, style: const TextStyle(color: Colors.white)),
          const Icon(Icons.arrow_drop_down, color: Colors.white),
        ]),
      ),
    );
  }

  /// Ремонтник на ПК: те же разделы, что в телефоне; слева список, справа наряд или заказчик.
  Widget _repair() {
    const empty = 'Выберите наряд слева';
    final body = switch (_tab[Role.repair]) {
      0 => const SplitView(key: ValueKey('home'), list: HomeScreen(), empty: empty),
      1 => const SplitView(key: ValueKey('orders'), list: OrdersScreen(), empty: empty),
      2 => const SplitView(key: ValueKey('cal'), list: CalendarScreen(), empty: 'Выберите ТО слева', listWidth: 520),
      3 => const SplitView(key: ValueKey('parts'), list: PartsScreen(), empty: empty, listWidth: 520),
      _ => const SplitView(key: ValueKey('cust'), list: CustomersScreen(), empty: 'Выберите заказчика слева'),
    };
    return _rail(
        Role.repair,
        const [
          (Icons.home_outlined, 'Главная'),
          (Icons.assignment_outlined, 'Наряды'),
          (Icons.event_outlined, 'Календарь'),
          (Icons.inventory_2_outlined, 'Материалы'),
          (Icons.people_outline, 'Заказчики'),
        ],
        body);
  }

  Widget _rail(Role role, List<(IconData, String)> items, Widget body) => Row(children: [
        NavigationRail(
          selectedIndex: _tab[role]!,
          onDestinationSelected: (i) => setState(() => _tab[role] = i),
          labelType: NavigationRailLabelType.all,
          indicatorColor: roleColors[role]!.withValues(alpha: .18),
          destinations: [
            for (final (icon, label) in items) NavigationRailDestination(icon: Icon(icon), label: Text(label)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: body),
      ]);

  Widget _accountant() {
    final d = _d;
    final Widget body;
    if (_err != null) {
      body = Center(child: Text('Не удалось прочитать базу:\n$_err', textAlign: TextAlign.center));
    } else if (d == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = switch (_tab[Role.accountant]) {
        0 => WorkPage(data: d, reload: _load),
        1 => ToInvoicePage(data: d, reload: _load),
        2 => InvoicesPage(data: d, reload: _load),
        3 => PaymentsPage(data: d, reload: _load),
        4 => CustomersAuditPage(data: d, reload: _load),
        5 => const PurchasesPage(money: true),
        _ => JournalPage(data: d),
      };
    }
    return _rail(
        Role.accountant,
        const [
          (Icons.construction_outlined, 'В работе'),
          (Icons.outbox_outlined, 'К выставлению'),
          (Icons.receipt_long_outlined, 'Счета'),
          (Icons.payments_outlined, 'Поступления'),
          (Icons.account_balance_outlined, 'Расчёты'),
          (Icons.shopping_cart_outlined, 'Закупки'),
          (Icons.calendar_month_outlined, 'Журнал'),
        ],
        body);
  }

  /// Снабженец: заявки, склад, поставщики, закупки.
  Widget _supply() => _rail(
      Role.supply,
      const [
        (Icons.playlist_add_check, 'Заявки'),
        (Icons.inventory_2_outlined, 'Склад'),
        (Icons.storefront_outlined, 'Поставщики'),
        (Icons.shopping_cart_outlined, 'Закупки'),
      ],
      switch (_tab[Role.supply]) {
        0 => const RequestsPage(),
        1 => const StockPage(),
        2 => const SuppliersPage(),
        _ => const PurchasesPage(),
      });

  Widget _admin() => _rail(
      Role.admin,
      const [
        (Icons.group_outlined, 'Пользователи'),
        (Icons.tune, 'Тарифы'),
        (Icons.badge_outlined, 'Реквизиты'),
      ],
      switch (_tab[Role.admin]) {
        0 => const UsersPage(),
        1 => const TariffsPage(),
        _ => const RequisitesPage(),
      });
}

/// Профиль в «Моих настройках»: имя (видно в истории изменений) и телефон.
class _Profile extends StatefulWidget {
  final String email;
  const _Profile({required this.email});
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Repo.user(widget.email).then((u) {
      if (!mounted) return;
      setState(() {
        _name.text = u?['name'] as String? ?? '';
        _phone.text = u?['phone'] as String? ?? '';
        _loaded = true;
      });
    }).catchError((_) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  Future<void> _save() async {
    await Repo.savePersonal(widget.email, {'name': _name.text.trim(), 'phone': _phone.text.trim()});
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Профиль сохранён')));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.email, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 12),
          TextField(
              controller: _name, enabled: _loaded, decoration: const InputDecoration(labelText: 'Имя')),
          const SizedBox(height: 12),
          TextField(
              controller: _phone, enabled: _loaded, decoration: const InputDecoration(labelText: 'Телефон')),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _loaded ? _save : null, child: const Text('Сохранить')),
          ),
        ]),
      );
}
