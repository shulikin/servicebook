import 'package:flutter/material.dart';

import 'repo.dart';
import 'widgets.dart';

/// Счётчик изменений данных — экраны перечитывают базу, когда он растёт.
final dataVersion = ValueNotifier<int>(0);
void dataChanged() => dataVersion.value++;

/// Выбор заказчика из списка с поиском или новый.
Future<String?> chooseCustomer(BuildContext context) async {
  final list = await Repo.customers();
  if (!context.mounted) return null;
  final pick = await showFormPage<String>(
    context: context,
    builder: (ctx) {
      var q = '';
      return StatefulBuilder(
        builder: (ctx, setD) {
          final shown = list.where((c) => (c['name'] as String).toLowerCase().contains(q)).toList();
          return FormDialog(
            scroll: false,
            title: const Text('Заказчик'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(children: [
                TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Поиск'),
                  onChanged: (v) => setD(() => q = v.trim().toLowerCase()),
                ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('Новый заказчик'),
                  onTap: () => Navigator.pop(ctx, '+'),
                ),
                Expanded(
                  child: ListView(children: [
                    for (final c in shown)
                      ListTile(
                        leading: Icon(c['type'] == 'person' ? Icons.person : Icons.business),
                        title: Text(c['name'] as String),
                        onTap: () => Navigator.pop(ctx, c['id'] as String),
                      ),
                  ]),
                ),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена'))],
          );
        },
      );
    },
  );
  if (pick != '+' || !context.mounted) return pick;
  final name = await askText(context, 'Новый заказчик');
  if (name == null || name.isEmpty || !context.mounted) return null;
  final type = await pickFrom<String>(context, 'Тип', [('Организация', 'org'), ('Физлицо', 'person')]) ?? 'org';
  final id = Repo.createCustomer(name, type: type);
  dataChanged();
  return id;
}

/// Выбор объекта заказчика или новый объект.
Future<String?> chooseObject(BuildContext context, String customerId) async {
  final objs = await Repo.objects(customerId);
  if (!context.mounted) return null;
  final pick = await pickFrom<String>(context, 'Объект', [
    ('＋ Новый объект', '+'),
    for (final o in objs) ('${o['name']}${o['address'] == null ? '' : ' · ${o['address']}'}', o['id'] as String),
  ]);
  if (pick != '+' || !context.mounted) return pick;
  final name = await askText(context, 'Название объекта', hint: 'например, завод в Рустави');
  if (name == null || name.isEmpty) return null;
  final id = Repo.createObject(customerId, name);
  dataChanged();
  return id;
}

/// Выбор оборудования объекта галочками; «＋ Новое» добавляет единицу на объект.
Future<List<String>?> chooseEquipment(
    BuildContext context, String customerId, String? objectId, List<String> selected) async {
  var list = await Repo.equipmentList(customerId: customerId, objectId: objectId);
  if (!context.mounted) return null;
  final sel = {...selected};
  return showFormPage<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => FormDialog(
        title: const Text('Оборудование'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Новое оборудование'),
              onTap: () async {
                final name = await askText(ctx, 'Оборудование', hint: 'например, болгарка Makita 9558');
                if (name == null || name.isEmpty) return;
                final id = Repo.createEquipment(customerId, objectId, name);
                list = [
                  ...list,
                  {'id': id, 'name': name}
                ];
                setD(() => sel.add(id));
              },
            ),
            if (list.isEmpty) const ListTile(title: Text('На объекте пока нет оборудования')),
            for (final e in list)
              CheckboxListTile(
                value: sel.contains(e['id']),
                title: Text(e['name'] as String),
                subtitle: Text([
                  if (e['serial'] != null) 'S/N ${e['serial']}',
                  if (e['ownNo'] != null) '${e['ownNo']}',
                ].join(' · ')),
                onChanged: (v) => setD(() => v == true ? sel.add(e['id'] as String) : sel.remove(e['id'])),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, sel.toList()), child: const Text('OK')),
        ],
      ),
    ),
  );
}

/// Новый наряд: создаётся черновик, дальше всё заполняется в форме наряда.
String newOrder({String? parentId}) {
  final id = Repo.createOrder(parentId: parentId);
  dataChanged();
  return id;
}
