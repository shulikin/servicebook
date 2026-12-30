import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../repo.dart';
import '../roles.dart';
import '../settings.dart';
import '../widgets.dart';

const _palette = <int>[
  0xFF1565C0, 0xFF00838F, 0xFF2E7D32, 0xFF81C784, 0xFF558B2F, 0xFFF9A825, 0xFFB26A00, 0xFFFFB74D,
  0xFFEF6C00, 0xFFC62828, 0xFFEF9A9A, 0xFFAD1457, 0xFF6A1B9A, 0xFF4E342E, 0xFF455A64, 0xFF212121,
];

Future<Color?> pickColor(BuildContext context, String title) => showDialog<Color>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Wrap(spacing: 10, runSpacing: 10, children: [
          for (final c in _palette)
            InkWell(
              onTap: () => Navigator.pop(ctx, Color(c)),
              child: CircleAvatar(backgroundColor: Color(c), radius: 20),
            ),
        ]),
      ),
    );

/// Настройки. Телефон и «Мои настройки» — личные (вид, Gemini, учётная запись).
/// [tariffs] — раздел администратора: тарифы, реквизиты, прайс (общие для всех).
class SettingsScreen extends StatelessWidget {
  final bool tariffs;
  final Widget? header;
  const SettingsScreen({super.key, this.tariffs = false, this.header});

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        Widget colorTile(String label, BalanceState st, Brightness b) => ListTile(
              title: Text(label),
              trailing: CircleAvatar(backgroundColor: s.balanceColor(st, b), radius: 14),
              onTap: () async {
                final c = await pickColor(context, label);
                if (c != null) s.setBalanceColor(st, b, c);
              },
            );
        return Scaffold(
          appBar: AppBar(title: Text(tariffs ? 'Тарифы' : 'Настройки')),
          body: ListView(padding: const EdgeInsets.only(bottom: 40), children: groupIntoCards([
            if (!tariffs) ...[
            if (header != null) ...[const SectionTitle('Профиль'), header!],
            const SectionTitle('Внешний вид'),
            ListTile(
              title: Text('Размер шрифта: ${(s.fontScale * 100).round()}%'),
              subtitle: Slider(
                  value: s.fontScale, min: 0.8, max: 1.6, divisions: 8, onChanged: (v) => s.fontScale = v),
            ),
            ListTile(
              title: const Text('Тема'),
              // значки вместо слов: солнце — светлая, луна — тёмная, половина круга — как в системе
              subtitle: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), tooltip: 'Светлая'),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), tooltip: 'Тёмная'),
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.contrast), tooltip: 'Как в системе'),
                ],
                selected: {s.themeMode},
                onSelectionChanged: (v) => s.themeMode = v.first,
              ),
            ),
            ListTile(
              title: const Text('Основной цвет'),
              trailing: CircleAvatar(backgroundColor: s.seed, radius: 14),
              onTap: () async {
                final c = await pickColor(context, 'Основной цвет');
                if (c != null) s.seed = c;
              },
            ),
            if (showMoney) ...[
            const SectionTitle('Цвета баланса — светлая тема'),
            colorTile('Аванс', BalanceState.plus, Brightness.light),
            colorTile('Долг в пределах лимита', BalanceState.warn, Brightness.light),
            colorTile('Лимит превышен', BalanceState.minus, Brightness.light),
            const SectionTitle('Цвета баланса — тёмная тема'),
            colorTile('Аванс', BalanceState.plus, Brightness.dark),
            colorTile('Долг в пределах лимита', BalanceState.warn, Brightness.dark),
            colorTile('Лимит превышен', BalanceState.minus, Brightness.dark),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: s.resetBalanceColors, child: const Text('Сбросить цвета баланса')),
            ),
            ],
            const SectionTitle('Gemini'),
            ListTile(
              title: const Text('API-ключ'),
              subtitle: Text(s.geminiKey.isEmpty
                  ? 'не задан'
                  : '••••${s.geminiKey.substring(s.geminiKey.length > 4 ? s.geminiKey.length - 4 : 0)}'),
              onTap: () async {
                final v = await askText(context, 'API-ключ Gemini', hint: 'из aistudio.google.com');
                if (v != null) s.geminiKey = v;
              },
            ),
            ListTile(
              title: const Text('Модель'),
              subtitle: Text(s.geminiModel),
              onTap: () async {
                final v = await askText(context, 'Модель Gemini', initial: s.geminiModel);
                if (v != null && v.isNotEmpty) s.geminiModel = v;
              },
            ),
            ],
            // тарифы, реквизиты, прайс — у администратора
            if (tariffs) ...[
            const SectionTitle('Нормо-час'),
            ListTile(
              title: const Text('Стоимость нормо-часа'),
              subtitle: Text(money(s.laborRate)),
              onTap: () async {
                final v = await askNumber(context, 'Нормо-час, ₾', initial: s.laborRate);
                if (v != null && v > 0) s.laborRate = v;
              },
            ),
            ListTile(
              title: const Text('Коэффициенты удалённости'),
              subtitle: Text('до ${numStr(s.coefKm1)} км — ×1\n'
                  '${numStr(s.coefKm1)}–${numStr(s.coefKm2)} км — ×${coefStr(s.coef1)}\n'
                  'свыше ${numStr(s.coefKm2)} км — ×${coefStr(s.coef2)}'),
              isThreeLine: true,
              onTap: () async {
                final a = await askNumber(context, 'Первая граница, км', initial: s.coefKm1);
                if (a == null || !context.mounted) return;
                final k1 = await askNumber(context, 'Коэффициент после ${numStr(a)} км', initial: s.coef1);
                if (k1 == null || !context.mounted) return;
                final b = await askNumber(context, 'Вторая граница, км', initial: s.coefKm2);
                if (b == null || !context.mounted) return;
                final k2 = await askNumber(context, 'Коэффициент после ${numStr(b)} км', initial: s.coef2);
                if (k2 == null) return;
                s.coefKm1 = a;
                s.coef1 = k1;
                s.coefKm2 = b < a ? a : b;
                s.coef2 = k2;
              },
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('Км — расстояние до объекта в одну сторону. Коэффициент повышает нормо-час '
                  '(потеря рабочего времени в дороге); выезд по км считается отдельно, без коэффициента. '
                  'Новая ставка действует для новых нарядов.'),
            ),
            const SectionTitle('Выезд'),
            ListTile(
              title: const Text('Населённый пункт мастера'),
              subtitle: Text(s.masterHome),
              onTap: () async {
                final v = await askText(context, 'Откуда считать выезд', initial: s.masterHome);
                if (v != null && v.isNotEmpty) s.masterHome = v;
              },
            ),
            ListTile(
              title: const Text('Цена за км'),
              subtitle: Text(money(s.kmRate)),
              onTap: () async {
                final v = await askNumber(context, 'Цена за км, ₾', initial: s.kmRate);
                if (v != null) s.kmRate = v;
              },
            ),
            SwitchListTile(
                title: const Text('Считать туда и обратно'), value: s.roundTrip, onChanged: (v) => s.roundTrip = v),
            ListTile(
              title: const Text('Минимальная плата за выезд'),
              subtitle: Text(money(s.minTrip)),
              onTap: () async {
                final v = await askNumber(context, 'Минимум за выезд, ₾', initial: s.minTrip);
                if (v != null) s.minTrip = v;
              },
            ),
            const SectionTitle('Материалы'),
            ListTile(
              title: const Text('Наценка по умолчанию'),
              subtitle: Text('${numStr(s.markup)} %'),
              onTap: () async {
                final v = await askNumber(context, 'Наценка на материалы, %', initial: s.markup);
                if (v != null) s.markup = v;
              },
            ),
            const SectionTitle('Гарантия'),
            ListTile(
              title: const Text('Минимальный срок'),
              subtitle: Text('${s.minWarranty} мес.'),
              onTap: () async {
                final v = await askNumber(context, 'Минимальная гарантия, месяцев', initial: s.minWarranty.toDouble());
                if (v != null && v >= 0) s.minWarranty = v.round();
              },
            ),
            const SectionTitle('ТО'),
            ListTile(
              title: const Text('Периодичность по умолчанию'),
              subtitle: Text('каждые ${s.toDefMonths} мес.'),
              onTap: () async {
                final v = await askNumber(context, 'Периодичность ТО по умолчанию, месяцев', initial: s.toDefMonths.toDouble());
                if (v != null && v >= 1) s.toDefMonths = v.round();
              },
            ),
            const SectionTitle('Прайс'),
            ListTile(
              title: const Text('Запомненные цены'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PricesScreen())),
            ),
            ],
            if (!tariffs) ...[
            const SectionTitle('Учётная запись'),
            ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(FirebaseAuth.instance.currentUser?.email ?? '—'),
              subtitle: const Text('Данные в облаке Firebase'),
            ),
            // пароль меняет сам человек; вход через Google — пароль у Google
            if (FirebaseAuth.instance.currentUser?.providerData.any((p) => p.providerId == 'password') ?? false)
              ListTile(
                leading: const Icon(Icons.password),
                title: const Text('Сменить пароль'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => changePassword(context),
              ),
            ListTile(
              leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
              title: Text('Выйти', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              onTap: () async {
                if (await confirm(context, 'Выйти из учётной записи?')) {
                  await FirebaseAuth.instance.signOut();
                  if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                }
              },
            ),
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('ServiceBook 0.23 · облачная версия', textAlign: TextAlign.center),
            ),
            ],
          ])),
        );
      },
    );
  }
}

class PricesScreen extends StatefulWidget {
  const PricesScreen({super.key});
  @override
  State<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends State<PricesScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Прайс')),
      body: FutureBuilder(
        future: Repo.prices(),
        builder: (context, snap) {
          final list = snap.data ?? [];
          if (list.isEmpty) {
            return const Center(
                child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Пусто. Цены материалов и время работ попадают сюда при закрытии нарядов.', textAlign: TextAlign.center),
            ));
          }
          return ListView(children: [
            for (final p in list)
              ListTile(
                title: Text(p['description'] as String),
                subtitle: Text('${kindNames[p['kind']]} · использована ${p['uses']} раз'),
                trailing: Text(p['hours'] != null
                    ? '${numStr(toD(p['hours']))} ч'
                    : p['price'] != null
                        ? money(p['price'] as num)
                        : ''),
                onLongPress: () async {
                  if (await confirm(context, 'Удалить из прайса?')) {
                    Repo.deletePrice(p['id'] as String);
                    setState(() {});
                  }
                },
              ),
          ]);
        },
      ),
    );
  }
}

/// Смена своего пароля: старый пароль, новый дважды.
Future<void> changePassword(BuildContext context) async {
  final old = TextEditingController();
  final p1 = TextEditingController();
  final p2 = TextEditingController();
  String? err;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        Future<void> save() async {
          if (p1.text.length < 6) {
            setD(() => err = 'Новый пароль — минимум 6 символов');
            return;
          }
          if (p1.text != p2.text) {
            setD(() => err = 'Новые пароли не совпадают');
            return;
          }
          setD(() {
            busy = true;
            err = null;
          });
          try {
            final u = FirebaseAuth.instance.currentUser!;
            await u.reauthenticateWithCredential(EmailAuthProvider.credential(email: u.email!, password: old.text));
            await u.updatePassword(p1.text);
            if (ctx.mounted) Navigator.pop(ctx);
            if (context.mounted) toast(context, 'Пароль изменён');
          } on FirebaseAuthException catch (e) {
            setD(() => err = switch (e.code) {
                  'wrong-password' || 'invalid-credential' => 'Старый пароль неверный',
                  'weak-password' => 'Новый пароль слишком простой',
                  'network-request-failed' => 'Нет связи',
                  _ => '${e.code}: ${e.message}',
                });
          } finally {
            if (ctx.mounted) setD(() => busy = false);
          }
        }

        return AlertDialog(
          title: const Text('Сменить пароль'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: old, obscureText: true, decoration: const InputDecoration(labelText: 'Старый пароль')),
              const SizedBox(height: 8),
              TextField(controller: p1, obscureText: true, decoration: const InputDecoration(labelText: 'Новый пароль')),
              const SizedBox(height: 8),
              TextField(
                  controller: p2,
                  obscureText: true,
                  onSubmitted: (_) => busy ? null : save(),
                  decoration: const InputDecoration(labelText: 'Новый пароль ещё раз')),
              if (err != null) ...[
                const SizedBox(height: 12),
                Text(err!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: busy ? null : save, child: const Text('Сменить')),
          ],
        );
      },
    ),
  );
}
