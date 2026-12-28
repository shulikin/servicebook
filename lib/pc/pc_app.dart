// ServiceBook для ПК. Вверху — переключатель роли: каждый видит программу так, как увидит этот человек.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../audit.dart';
import '../main.dart' show RootScreen;
import '../repo.dart';
import '../roles.dart';
import '../screens/login.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'acc_pages.dart';
import 'admin_pages.dart';

const pcVersion = '0.20';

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
  final _tab = {Role.accountant: 0, Role.admin: 0};
  AccData? _d;
  Object? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Repo.currentUser = normEmail(widget.email);
    _init();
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
    final first = [Role.accountant, Role.admin, Role.repair].where(r.contains).firstOrNull;
    if (!mounted) return;
    setState(() {
      _roles = r;
      _role = r.contains(saved) ? saved : first;
    });
    if (_role == Role.accountant) await _load();
    // реквизиты из облака — для PDF счетов
    if (widget.roles == null) await Repo.pullConfig();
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
          Text('ServiceBook $pcVersion', style: const TextStyle(fontWeight: FontWeight.w800)),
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
          if (widget.email != null)
            Center(child: Padding(padding: const EdgeInsets.only(right: 8), child: Text(widget.email!))),
          if (role == Role.accountant)
            IconButton(
              tooltip: 'Обновить из базы',
              onPressed: _busy ? null : _load,
              icon: _busy
                  ? const SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.refresh),
            ),
          if (widget.signOut)
            IconButton(
              tooltip: 'Выйти',
              onPressed: () async {
                if (await confirm(context, 'Выйти из учётной записи?')) await FirebaseAuth.instance.signOut();
              },
              icon: const Icon(Icons.logout),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: switch (role) {
        Role.repair => _phone(),
        Role.accountant => _accountant(),
        Role.admin => _admin(),
      },
    );
  }

  /// Ремонтник: интерфейс телефона по центру экрана.
  Widget _phone() => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Container(
              width: 400,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: roleColors[Role.repair]!, width: 6),
                boxShadow: const [BoxShadow(blurRadius: 24, color: Color(0x33000000))],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: const RootScreen(),
              ),
            ),
          ),
        ),
      );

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
          (Icons.calendar_month_outlined, 'Журнал'),
        ],
        body);
  }

  Widget _admin() => _rail(
      Role.admin,
      const [
        (Icons.group_outlined, 'Пользователи'),
        (Icons.badge_outlined, 'Реквизиты'),
      ],
      _tab[Role.admin] == 0 ? const UsersPage() : const RequisitesPage());
}
