import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../repo.dart';
import '../widgets.dart';
import 'home.dart';
import 'to_actions.dart';

/// Карточка оборудования — сервисная книжка.
class EquipmentScreen extends StatefulWidget {
  final String equipmentId;
  const EquipmentScreen({super.key, required this.equipmentId});
  @override
  State<EquipmentScreen> createState() => _EquipmentScreenState();
}

class _EquipmentScreenState extends State<EquipmentScreen> {
  String get id => widget.equipmentId;

  void _changed() {
    dataChanged();
    if (mounted) setState(() {});
  }

  Future<void> _text(Rec e, String field, String title) async {
    final v = await askText(context, title, initial: e[field] as String? ?? '');
    if (v == null) return;
    if (field == 'name' && v.isEmpty) return;
    Repo.updateEquipment(id, {field: v.isEmpty ? null : v});
    _changed();
  }

  Future<void> _move(Rec e) async {
    final objs = await Repo.objects(e['customerId'] as String);
    if (!mounted) return;
    final others = objs.where((o) => o['id'] != e['objectId']).toList();
    if (others.isEmpty) {
      toast(context, 'У заказчика нет других объектов');
      return;
    }
    final to = await pickFrom<String>(
        context, 'Переместить на объект', [for (final o in others) (o['name'] as String, o['id'] as String)]);
    if (to != null) await Repo.moveEquipment(id, to);
    _changed();
  }

  Future<void> _toPeriod(Rec e) async {
    final m = await askNumber(context, 'Периодичность ТО, месяцев (0 — без ТО)',
        initial: (e['toMonths'] as num?)?.toDouble());
    if (m == null) return;
    final months = m.round();
    if (months <= 0) {
      Repo.updateEquipment(id, {'toMonths': null});
      await Repo.unscheduleEq(id);
    } else {
      Repo.updateEquipment(id, {'toMonths': months});
      // ТО ещё не назначено — назначить через период, предложив присоединить к ТО заказчика
      if (e['nextTo'] == null && mounted) {
        await scheduleWithOffer(context, e, Repo.isoDate(addMonths(DateTime.now(), months)));
      }
    }
    _changed();
  }

  Future<void> _nextTo(Rec e) async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(e['nextTo'] as String? ?? '') ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    await scheduleWithOffer(context, e, DateFormat('yyyy-MM-dd').format(d));
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: (() async => <Object?>[await Repo.equipment(id), await Repo.equipmentOrders(id), await Repo.warrantyUntil(id)])(),
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(body: Center(child: Text('Ошибка: ${snap.error}')));
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final e = snap.data![0] as Rec?;
        if (e == null) return const Scaffold(body: Center(child: Text('Не найдено')));
        final orders = snap.data![1] as List<Rec>;
        final war = snap.data![2] as DateTime?;
        final moves = (e['moves'] as List? ?? []).map((m) => Map<String, dynamic>.from(m as Map)).toList().reversed;
        return Scaffold(
          appBar: AppBar(title: Text(e['name'] as String)),
          body: ListView(children: [
            if (war != null && war.isAfter(DateTime.now()))
              Card(
                margin: const EdgeInsets.all(16),
                child: ListTile(
                  leading: const Icon(Icons.verified),
                  title: Text('На гарантии до ${DateFormat('dd.MM.yyyy').format(war)}'),
                  subtitle: e['sealNo'] == null ? null : Text('Проверьте пломбу № ${e['sealNo']}'),
                ),
              ),
            ListTile(title: const Text('Название'), subtitle: Text(e['name'] as String), onTap: () => _text(e, 'name', 'Название')),
            ListTile(
                title: const Text('Заказчик / объект'),
                subtitle: Text('${e['customerName'] ?? ''} · ${e['objectName'] ?? 'без объекта'}'),
                trailing: const Icon(Icons.swap_horiz),
                onTap: () => _move(e)),
            ListTile(
                title: const Text('Серийный номер'),
                subtitle: Text(e['serial'] as String? ?? '—'),
                onTap: () => _text(e, 'serial', 'Серийный номер')),
            ListTile(
                title: const Text('Свой номер'),
                subtitle: Text(e['ownNo'] as String? ?? 'присвоится при синхронизации')),
            ListTile(
                title: const Text('Пломба'),
                subtitle: Text(e['sealNo'] as String? ?? 'нет'),
                onTap: () => _text(e, 'sealNo', 'Номер пломбы')),
            ListTile(
              title: const Text('Комментарий 🔒'),
              subtitle: Text(e['notes'] as String? ?? '—'),
              onTap: () async {
                final c = await askComment(context, 'Комментарий к оборудованию', initial: e['notes'] as String? ?? '');
                if (c != null) Repo.updateEquipment(id, {'notes': c.isEmpty ? null : c});
                _changed();
              },
            ),
            ListTile(
                title: const Text('Периодичность ТО'),
                subtitle: Text(e['toMonths'] == null ? 'не задана' : 'каждые ${e['toMonths']} мес.'),
                onTap: () => _toPeriod(e)),
            ListTile(
                title: const Text('Следующее ТО'),
                subtitle: Text(e['nextTo'] == null ? '—' : fmtDate(e['nextTo'] as String)),
                onTap: () => _nextTo(e)),
            const SectionTitle('Сервисная книжка'),
            if (orders.isEmpty) const ListTile(title: Text('Нарядов пока нет')),
            for (final o in orders) OrderTile(o: o),
            if (moves.isNotEmpty) const SectionTitle('Перемещения'),
            for (final m in moves)
              ListTile(
                dense: true,
                leading: const Icon(Icons.local_shipping_outlined),
                title: Text('${m['from'] ?? '—'} → ${m['to'] ?? '—'}'),
                subtitle: Text(fmtDate(m['date'] as String?)),
              ),
            const SizedBox(height: 40),
          ]),
        );
      },
    );
  }
}
