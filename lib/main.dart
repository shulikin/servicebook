import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'commands.dart';
import 'firebase_options.dart'; // создаётся командой: flutterfire configure
import 'profile_sync.dart';
import 'repo.dart';
import 'roles.dart';
import 'screens/calendar.dart';
import 'screens/customers.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'screens/orders.dart';
import 'screens/parts.dart';
import 'settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ru');
  await Settings.instance.load();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // копия облачной базы на телефоне — работа без связи
  fs.FirebaseFirestore.instance.settings =
      const fs.Settings(persistenceEnabled: true, cacheSizeBytes: fs.Settings.CACHE_SIZE_UNLIMITED);
  runApp(const ServiceBookApp());
}

class ServiceBookApp extends StatelessWidget {
  const ServiceBookApp({super.key});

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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(s.fontScale)),
          child: child!,
        ),
        home: StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            return snap.data == null ? const LoginScreen() : RoleGate(email: snap.data!.email, child: const RootScreen());
          },
        ),
      ),
    );
  }
}

class RootScreen extends StatefulWidget {
  const RootScreen({super.key});
  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  int _tab = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
    // постоянные номера нарядов и счетов присваиваются, когда есть связь
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _sync());
  }

  Future<void> _sync() async {
    await Repo.assignNumbers();
    await Repo.pullConfig(seed: Repo.currentUser == ownerEmail);
    dataChanged();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _tab, children: const [
        HomeScreen(),
        OrdersScreen(),
        CalendarScreen(),
        PartsScreen(),
        CustomersScreen(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Главная'),
          NavigationDestination(
              icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment), label: 'Наряды'),
          NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Календарь'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2), label: 'Материалы'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Заказчики'),
        ],
      ),
    );
  }
}

/// Телефон — для ремонтника. Без роли «Ремонтник» — вход закрыт.
class RoleGate extends StatefulWidget {
  final String? email;
  final Widget child;
  const RoleGate({super.key, required this.email, required this.child});
  @override
  State<RoleGate> createState() => _RoleGateState();
}

class _RoleGateState extends State<RoleGate> {
  late Future<Set<Role>> _roles = rolesCached(widget.email);

  @override
  void initState() {
    super.initState();
    // тема, шрифт, цвет — у каждого свои, хранятся в облаке
    Repo.pullPersonal(normEmail(widget.email)).then((_) => watchPersonal());
    syncGoogleProfile(); // имя и фото из Google, если вход через Google
  }

  @override
  void didUpdateWidget(RoleGate old) {
    super.didUpdateWidget(old);
    if (old.email != widget.email) _roles = rolesCached(widget.email);
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.email;
    final child = widget.child;
    Repo.currentUser = normEmail(email);
    return FutureBuilder<Set<Role>>(
      future: _roles,
      builder: (context, snap) {
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (snap.data!.contains(Role.repair)) return child;
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock_outline, size: 48),
                const SizedBox(height: 12),
                Text(
                  snap.data!.isEmpty
                      ? 'Для $email доступ не открыт.\nПопросите администратора добавить вас в «Пользователи».'
                      : 'Телефон — рабочее место ремонтника.\nВаша роль работает в версии для ПК.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(onPressed: () => FirebaseAuth.instance.signOut(), child: const Text('Выйти')),
              ]),
            ),
          ),
        );
      },
    );
  }
}
