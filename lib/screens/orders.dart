import 'package:flutter/material.dart';

import '../commands.dart';
import '../repo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home.dart';
import 'new_order.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String _status = 'open';
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Наряды')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const NewOrderScreen())),
        child: const Icon(Icons.add),
      ),
      body: ListenableBuilder(
        listenable: dataVersion,
        builder: (context, _) => FutureBuilder(
          future: Repo.orders(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Ошибка: ${snap.error}'));
            final all = snap.data ?? [];
            final open = all.where((o) => o['status'] == 'open').length;
            var list = _status == 'all' ? all : all.where((o) => o['status'] == _status).toList();
            if (_q.isNotEmpty) {
              list = list.where((o) {
                final s = '${orderNo(o)} ${o['customerName'] ?? ''} ${o['objectName'] ?? ''} '
                        '${o['comment'] ?? ''} ${(o['equipment'] as List? ?? []).map((e) => (e as Map)['name']).join(' ')}'
                    .toLowerCase();
                return s.contains(_q);
              }).toList();
            }
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                // цветные «пилюли» как в «Материалах»: открытые — часы, закрытые — архив, все — список
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StatusChips<String>(
                    selected: _status,
                    onSelected: (v) => setState(() => _status = v),
                    items: [
                      StatusChip('open', Icons.schedule, 'Открытые', open,
                          fg: AppColors.blueFg, bg: AppColors.blueBg),
                      StatusChip('closed', Icons.inventory_2_outlined, 'Закрытые', all.length - open,
                          fg: AppColors.greenFg, bg: AppColors.greenBg),
                      StatusChip('all', Icons.format_list_bulleted, 'Все', all.length),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  decoration:
                      const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Название, номер, заказчик'),
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                ),
              ),
              Expanded(
                child: !snap.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : list.isEmpty
                        ? const Center(child: Text('Нарядов нет'))
                        : ListView(children: [for (final o in list) OrderTile(o: o)]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
