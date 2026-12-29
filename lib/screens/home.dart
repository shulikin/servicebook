import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../commands.dart';
import '../pc_split.dart';
import '../repo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'help.dart';
import 'order.dart';
import 'settings_screen.dart';
import 'to_actions.dart';

/// Главная — текущая работа: три раскрывающихся блока (гармошка).
/// Заголовок блока: число, название, стрелка раскрыть/свернуть.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final todayLabel = DateFormat('EEEE, d MMMM', 'ru').format(DateTime.now());
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: dataVersion,
          builder: (context, _) => FutureBuilder(
            future: Future.wait([Repo.orders(status: 'open'), Repo.toUpcoming(), Repo.partsOverview()]),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('Ошибка: ${snap.error}'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final open = snap.data![0];
              final upcoming = snap.data![1];
              final toOrderList = snap.data![2].where((x) => partStatus(x) == 'order').toList();

              // блок-гармошка
              Widget section(String id, int n, String label, Color color, List<Widget> body, String empty) {
                final isOpen = _open.contains(id);
                return Card(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  clipBehavior: Clip.antiAlias,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    InkWell(
                      onTap: () => setState(() => isOpen ? _open.remove(id) : _open.add(id)),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Row(children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 48),
                            child: Text('$n', style: t.headlineSmall?.copyWith(color: color)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(label,
                                style: t.bodyLarge?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                          ),
                          AnimatedRotation(
                            turns: isOpen ? 0.5 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(Icons.expand_more, color: cs.onSurfaceVariant),
                          ),
                        ]),
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                      alignment: Alignment.topCenter,
                      child: !isOpen
                          ? const SizedBox(width: double.infinity)
                          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              const Divider(height: 1),
                              if (body.isEmpty)
                                Padding(padding: const EdgeInsets.all(16), child: Text(empty))
                              else
                                ...body,
                            ]),
                    ),
                  ]),
                );
              }

              return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${todayLabel[0].toUpperCase()}${todayLabel.substring(1)}',
                            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                        Text('ServiceBook', style: t.headlineSmall),
                      ]),
                    ),
                    IconButton(
                      tooltip: 'Инструкция',
                      icon: const Icon(Icons.help_outline),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpScreen())),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Настройки',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    ),
                  ]),
                ),
                section('orders', open.length, 'Текущие наряды', cs.primary, [
                  for (final o in open) OrderTile(o: o, card: false),
                ], 'Текущих нарядов нет.'),
                section('to', upcoming.length, 'ТО плановое', AppColors.done, [
                  for (final e in upcoming)
                    ListTile(
                      leading: Icon(Icons.event_repeat,
                          color: (e['date'] as String).compareTo(today()) < 0 ? cs.error : null),
                      title: Text(e['title'] as String),
                      subtitle: Text([
                        fmtDate(e['date'] as String?),
                        e['customerName'],
                        e['objectName'],
                        if ((e['date'] as String).compareTo(today()) < 0) 'просрочено',
                      ].whereType<String>().where((x) => x.isNotEmpty).join(' · ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => toEventActions(context, e),
                    ),
                ], 'На этот и следующий месяц ТО нет.'),
                section('parts', toOrderList.length, 'Материалы', AppColors.red, [
                  for (final x in toOrderList)
                    ListTile(
                      leading: const Icon(Icons.shopping_cart_outlined, color: AppColors.redFg),
                      title: Text(x['description'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        '${numStr(x['orderId'] != null ? orderQty(x) : toD(x['qty']))} шт.',
                        x['orderId'] == null
                            ? 'склад'
                            : '№ ${x['orderNo']}${x['customerName'] == null ? '' : ' · ${x['customerName']}'}',
                      ].join(' · ')),
                      trailing: x['orderId'] == null ? null : const Icon(Icons.chevron_right),
                      onTap: x['orderId'] == null
                          ? null
                          : () => openPage(context, OrderScreen(orderId: x['orderId'] as String)),
                    ),
                ], 'Заказывать нечего.'),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// Карточка наряда: номер и вид, статус, название крупно, заказчик и сумма.
class OrderTile extends StatelessWidget {
  final Rec o;
  final bool card;
  const OrderTile({super.key, required this.o, this.card = true});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final closed = o['status'] == 'closed';
    final temp = o['number'] == null;
    final where = [
      o['customerName'] as String? ?? '—',
      if (o['objectName'] != null && o['objectName'] != 'Основной') o['objectName'] as String,
    ].join(' · ');
    final pill = closed
        ? const Pill('закрыт', bg: AppColors.greyBg, fg: AppColors.muted)
        : temp
            ? const Pill('не синхр.', bg: AppColors.greyBg, fg: AppColors.muted)
            : const Pill('открыт', bg: AppColors.blueBg, fg: AppColors.blueFg);
    return Card(
      child: InkWell(
        onTap: () => openPage(context, OrderScreen(key: ValueKey(o['id']), orderId: o['id'] as String)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Text('№ ${orderNo(o)} · ${o['type'] == 'maintenance' ? 'ТО' : 'Ремонт'} · ${fmtDate(o['openedAt'] as String?)}',
                    style: t.bodySmall?.copyWith(color: muted, fontWeight: FontWeight.w700)),
              ),
              pill,
            ]),
            const SizedBox(height: 6),
            Text(orderTitle(o) ?? (o['customerName'] as String? ?? 'Без названия'),
                style: t.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text(where, style: t.bodyMedium?.copyWith(color: muted), overflow: TextOverflow.ellipsis)),
              Text(money(toD(closed ? o['total'] : o['approvedTotal'])),
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            ]),
          ]),
        ),
      ),
    );
  }
}
