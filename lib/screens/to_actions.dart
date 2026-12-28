import 'package:flutter/material.dart';

import '../commands.dart';
import '../repo.dart';
import '../widgets.dart';
import 'order.dart';

/// Описание события ТО для подсказок: «15.01.2027 — N, А».
String toEventLabel(Rec ev) => '${fmtDate(ev['date'] as String?)} — ${ev['equipmentName'] ?? ev['title']}';

/// Если у заказчика уже назначено ТО — предложить включить машину туда.
/// Возвращает: null — отмена, '' — отдельная дата, иначе id события, к которому присоединить.
Future<String?> askJoinTo(BuildContext context, String? customerId, String date,
    {String? eqId, String? exceptOrder}) async {
  if (customerId == null) return '';
  final evs = [
    for (final e in await Repo.plannedTo(customerId, exceptOrder: exceptOrder))
      // своё же событие машины (где она одна) не предлагаем
      if (!(eqId != null && Repo.eventEq(e).length == 1 && Repo.eventEq(e).first == eqId)) e
  ];
  if (evs.isEmpty || !context.mounted) return '';
  final name = evs.first['customerName'] ?? 'заказчика';
  return pickFrom<String>(context, 'У «$name» уже назначено ТО. Включить сюда?', [
    for (final e in evs) ('Включить в ТО ${toEventLabel(e)}', e['id'] as String),
    ('Отдельная дата — ${fmtDate(date)}', ''),
  ]);
}

/// Назначить машине ТО на дату с предложением объединить с уже назначенным ТО заказчика.
Future<void> scheduleWithOffer(BuildContext context, Rec eq, String date) async {
  final r = await askJoinTo(context, eq['customerId'] as String?, date, eqId: eq['id'] as String);
  if (r == null) return;
  await Repo.scheduleTo([eq['id'] as String], date: date, joinEventId: r.isEmpty ? null : r);
  dataChanged();
}

/// Новый наряд: предложить сделать в этот визит ТО заказчика (просроченные и в ближайшие 30 дней).
Future<void> offerDueTo(BuildContext context, String orderId, String customerId) async {
  final due = await Repo.dueToFor(customerId);
  if (due.isEmpty || !context.mounted) return;
  final sel = <String>{for (final e in due) e['id'] as String};
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text('У «${due.first['customerName'] ?? 'заказчика'}» скоро ТО. Сделать в этот визит?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in due)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: sel.contains(e['id']),
              title: Text(toEventLabel(e)),
              subtitle: (e['date'] as String).compareTo(today()) < 0 ? const Text('просрочено') : null,
              onChanged: (v) => setD(() => v == true ? sel.add(e['id'] as String) : sel.remove(e['id'])),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Добавить в наряд')),
        ],
      ),
    ),
  );
  if (ok != true || sel.isEmpty) return;
  await Repo.attachEventsToOrder(orderId, [for (final e in due) if (sel.contains(e['id'])) e]);
  dataChanged();
}

/// После переноса: если в этот день у заказчика уже есть ТО — предложить объединить.
Future<void> _offerMerge(BuildContext context, Rec ev, String date) async {
  final cid = ev['customerId'] as String?;
  if (cid == null) return;
  final same = [
    for (final e in await Repo.plannedTo(cid))
      if (e['id'] != ev['id'] && e['date'] == date) e
  ];
  if (same.isEmpty || !context.mounted) return;
  if (await confirm(context, 'На ${fmtDate(date)} у заказчика уже назначено ТО (${same.first['equipmentName'] ?? ''}). Объединить?')) {
    await Repo.mergeEvents(ev['id'] as String, same.first['id'] as String);
  }
}

/// Действия с событием ТО (календарь и Главная).
Future<void> toEventActions(BuildContext context, Rec ev) async {
  final evId = ev['id'] as String;
  final eqIds = Repo.eventEq(ev);
  final a = await pickFrom<String>(context, ev['title'] as String, [
    if (ev['orderId'] == null) ('Открыть наряд ТО', 'order'),
    if (ev['orderId'] != null) ('Показать наряд', 'show'),
    ('Перенести…', 'move'),
    ('Пропустить это ТО', 'skip'),
    ('Удалить', 'del'),
  ]);
  if (a == null || !context.mounted) return;
  switch (a) {
    case 'order':
      final oid = newOrder();
      Repo.updateOrder(oid, {'type': 'maintenance', 'comment': ev['title']});
      final ob = await Repo.object(ev['objectId'] as String?);
      if (ob != null) {
        await Repo.setCustomer(oid, ob['customerId'] as String);
        await Repo.setObject(oid, ob['id'] as String);
      }
      if (eqIds.isNotEmpty) await Repo.setOrderEquipment(oid, eqIds);
      Repo.updateEvent(evId, {'orderId': oid});
      dataChanged();
      if (context.mounted) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: oid)));
      }
    case 'show':
      await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: ev['orderId'] as String)));
    case 'move':
      await _move(context, ev);
    case 'skip':
      if (await confirm(context, 'Пропустить это ТО? Следующее будет назначено по графику от ${fmtDate(ev['date'] as String?)}.')) {
        await Repo.skipEvent(evId);
      }
    case 'del':
      final stop = await _pickStop(context, ev, eqIds);
      if (stop == null) return;
      if (stop.isEmpty && eqIds.isNotEmpty) return;
      if (eqIds.isEmpty) {
        Repo.deleteEvent(evId);
      } else {
        await Repo.stopTo(evId, stop);
      }
  }
  dataChanged();
}

Future<void> _move(BuildContext context, Rec ev) async {
  final base = DateTime.now();
  final cid = ev['customerId'] as String?;
  // ближайший другой визит к этому заказчику
  Rec? next;
  if (cid != null) {
    for (final e in await Repo.plannedTo(cid)) {
      if (e['id'] != ev['id'] && (e['date'] as String).compareTo(today()) >= 0) {
        next = e;
        break;
      }
    }
  }
  if (!context.mounted) return;
  final m = await pickFrom<String>(context, 'Перенести ТО', [
    ('На завтра', 'tomorrow'),
    ('На неделю (+7 дней)', 'week'),
    if (next != null) ('К визиту ${toEventLabel(next)}', 'visit'),
    ('Выбрать дату…', 'pick'),
  ]);
  if (m == null || !context.mounted) return;
  String? date;
  switch (m) {
    case 'tomorrow':
      date = Repo.isoDate(base.add(const Duration(days: 1)));
    case 'week':
      date = Repo.isoDate((DateTime.tryParse(ev['date'] as String) ?? base).isBefore(base)
          ? base.add(const Duration(days: 7))
          : DateTime.parse(ev['date'] as String).add(const Duration(days: 7)));
    case 'visit':
      await Repo.mergeEvents(ev['id'] as String, next!['id'] as String);
      return;
    case 'pick':
      final d = await showDatePicker(
          context: context,
          initialDate: DateTime.tryParse(ev['date'] as String) ?? base,
          firstDate: DateTime(2020),
          lastDate: DateTime(2100));
      if (d == null) return;
      date = Repo.isoDate(d);
  }
  if (date == null) return;
  await Repo.moveEvent(ev['id'] as String, date);
  if (context.mounted) await _offerMerge(context, ev, date);
}

/// Какие машины снять с регулярного ТО при удалении. null — отмена.
Future<List<String>?> _pickStop(BuildContext context, Rec ev, List<String> eqIds) async {
  if (eqIds.isEmpty) {
    return await confirm(context, 'Удалить «${ev['title']}»?') ? <String>[] : null;
  }
  final names = (ev['equipmentName'] as String? ?? '').split(', ');
  if (eqIds.length == 1) {
    return await confirm(context, 'Удалить ТО и прекратить регулярное ТО для ${names.first}?') ? eqIds : null;
  }
  final sel = {...eqIds};
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Text('Удалить ТО и прекратить регулярное ТО для:'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < eqIds.length; i++)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: sel.contains(eqIds[i]),
              title: Text(i < names.length ? names[i] : eqIds[i]),
              onChanged: (v) => setD(() => v == true ? sel.add(eqIds[i]) : sel.remove(eqIds[i])),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, sel.toList()), child: const Text('Удалить')),
        ],
      ),
    ),
  );
}
