// График ТО: объединение машин в одно ТО, перенос, пропуск, удаление, ТО при закрытии наряда, «заодно ТО».
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/settings.dart';

import 'helpers.dart';

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);

  Future<String> makeEq(String c, String obj, String name, {int? months}) async {
    final id = Repo.createEquipment(c, obj, name);
    await settle();
    if (months != null) {
      Repo.updateEquipment(id, {'toMonths': months});
      await settle();
    }
    return id;
  }

  String inDays(int d) => Repo.isoDate(DateTime.now().add(Duration(days: d)));

  Future<List<Rec>> planned() async {
    await settle();
    return Repo.calendar();
  }

  test('назначенное ТО машины видно в календаре и у заказчика', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'Компрессор N', months: 6);
    final ev = await Repo.scheduleTo([n], date: inDays(20));
    final list = await planned();
    expect(list.length, 1);
    expect(list.first['id'], ev);
    expect(list.first['title'], 'ТО: Компрессор N');
    expect(list.first['customerId'], c);
    expect((await Repo.equipment(n))!['nextTo'], inDays(20));
    expect((await Repo.plannedTo(c)).length, 1);
  });

  test('вторая машина включается в уже назначенное ТО — одна строка «ТО: N, А»', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А', months: 6);
    final ev = await Repo.scheduleTo([n], date: inDays(20));
    await settle();
    await Repo.scheduleTo([a], date: inDays(90), joinEventId: ev);
    final list = await planned();
    expect(list.length, 1);
    expect(Repo.eventEq(list.first), unorderedEquals([n, a]));
    expect(list.first['title'], 'ТО: N, А');
    expect((await Repo.equipment(a))!['nextTo'], inDays(20));
  });

  test('новая дата машины убирает её из прежнего ТО', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А', months: 6);
    await Repo.scheduleTo([n, a], date: inDays(20));
    await settle();
    await Repo.scheduleTo([a], date: inDays(60));
    final list = await planned();
    expect(list.length, 2);
    final byDate = {for (final e in list) e['date']: Repo.eventEq(e)};
    expect(byDate[inDays(20)], [n]);
    expect(byDate[inDays(60)], [a]);
  });

  test('перенос ТО меняет и «Следующее ТО» у машин', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final ev = await Repo.scheduleTo([n], date: inDays(-3));
    await settle();
    await Repo.moveEvent(ev, inDays(1));
    await settle();
    expect((await Repo.calendar()).first['date'], inDays(1));
    expect((await Repo.equipment(n))!['nextTo'], inDays(1));
  });

  test('объединение двух ТО в одно', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А', months: 6);
    final e1 = await Repo.scheduleTo([n], date: inDays(10));
    final e2 = await Repo.scheduleTo([a], date: inDays(30));
    await settle();
    await Repo.mergeEvents(e2, e1);
    final list = await planned();
    expect(list.length, 1);
    expect(Repo.eventEq(list.first), unorderedEquals([n, a]));
    expect((await Repo.equipment(a))!['nextTo'], inDays(10));
  });

  test('пропуск ТО: событие «пропущено», следующее — по графику от его даты', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final base = DateTime.now().subtract(const Duration(days: 5));
    final ev = await Repo.scheduleTo([n], date: Repo.isoDate(base));
    await settle();
    await Repo.skipEvent(ev);
    await settle();
    final all = await Repo.calendar(onlyPlanned: false);
    expect(all.firstWhere((e) => e['id'] == ev)['status'], 'skipped');
    final next = Repo.isoDate(addMonths(base, 6));
    final list = await planned();
    expect(list.length, 1);
    expect(list.first['date'], next);
    expect((await Repo.equipment(n))!['nextTo'], next);
  });

  test('удаление ТО снимает выбранные машины с регулярного ТО, остальные остаются', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А', months: 6);
    final ev = await Repo.scheduleTo([n, a], date: inDays(10));
    await settle();
    await Repo.stopTo(ev, [a]);
    await settle();
    expect((await Repo.equipment(a))!['toMonths'], isNull);
    expect((await Repo.equipment(a))!['nextTo'], isNull);
    final list = await planned();
    expect(Repo.eventEq(list.single), [n]);
    await Repo.stopTo(ev, [n]);
    expect(await planned(), isEmpty);
  });

  test('«заодно ТО»: просроченные и ближайшие 30 дней, без дальних', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А', months: 6);
    final b = await makeEq(c, obj, 'Б', months: 6);
    await Repo.scheduleTo([n], date: inDays(-4));
    await Repo.scheduleTo([a], date: inDays(25));
    await Repo.scheduleTo([b], date: inDays(60));
    await settle();
    final due = await Repo.dueToFor(c);
    expect(due.map((e) => Repo.eventEq(e).single), unorderedEquals([n, a]));
  });

  test('ТО, добавленное в ремонт, закрывается с нарядом; следующее — от даты визита', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final ev = await Repo.scheduleTo([n], date: inDays(-2));
    await settle();
    final id = await makeOrder(c);
    final due = await Repo.dueToFor(c);
    await Repo.attachEventsToOrder(id, due);
    await settle();
    expect((await Repo.order(id))!['equipmentIds'], [n]);
    await addLine(id, {'kind': 'work', 'description': 'ТО', 'qty': 1, 'price': 40, 'done': true});
    await Repo.closeOrder(id);
    await settle();
    final all = await Repo.calendar(onlyPlanned: false);
    expect(all.firstWhere((e) => e['id'] == ev)['status'], 'done');
    final next = Repo.isoDate(addMonths(DateTime.now(), 6));
    final list = await planned();
    expect(list.single['date'], next);
    expect(Repo.eventEq(list.single), [n]);
  });

  test('закрытие наряда ТО ставит следующее ТО по периодичности', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 3);
    final id = await makeOrder(c, type: 'maintenance');
    await Repo.setOrderEquipment(id, [n]);
    await settle();
    await Repo.closeOrder(id);
    final list = await planned();
    expect(list.single['date'], Repo.isoDate(addMonths(DateTime.now(), 3)));
  });

  test('при закрытии ремонта машину можно поставить на ТО и присоединить к ТО заказчика', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А');
    final b = await makeEq(c, obj, 'Б');
    final ev = await Repo.scheduleTo([n], date: inDays(40));
    await settle();
    final id = await makeOrder(c);
    await Repo.setOrderEquipment(id, [a, b]);
    await settle();
    await Repo.closeOrder(id, toPlan: {a: ToPlan(6, joinEventId: ev), b: const ToPlan(12)});
    final list = await planned();
    expect(list.length, 2);
    final joined = list.firstWhere((e) => e['id'] == ev);
    expect(Repo.eventEq(joined), unorderedEquals([n, a]));
    final own = list.firstWhere((e) => e['id'] != ev);
    expect(Repo.eventEq(own), [b]);
    expect(own['date'], Repo.isoDate(addMonths(DateTime.now(), 12)));
    expect((await Repo.equipment(a))!['toMonths'], 6);
    expect((await Repo.equipment(b))!['toMonths'], 12);
  });

  test('ремонт машины на ТО без привязки к ТО график не трогает', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    await Repo.scheduleTo([n], date: inDays(40));
    await settle();
    final id = await makeOrder(c);
    await Repo.setOrderEquipment(id, [n]);
    await settle();
    await Repo.closeOrder(id);
    final list = await planned();
    expect(list.single['date'], inDays(40));
  });

  test('Главная: ТО просроченные и до конца следующего месяца, дальние — нет', () async {
    final (c, obj) = await makeCustomer('Цемзавод');
    final n = await makeEq(c, obj, 'N', months: 6);
    final a = await makeEq(c, obj, 'А', months: 6);
    final b = await makeEq(c, obj, 'Б', months: 6);
    final now = DateTime.now();
    final endNext = DateTime(now.year, now.month + 2, 0);
    await Repo.scheduleTo([n], date: inDays(-3));
    await Repo.scheduleTo([a], date: Repo.isoDate(endNext));
    await Repo.scheduleTo([b], date: Repo.isoDate(endNext.add(const Duration(days: 1))));
    await settle();
    final up = await Repo.toUpcoming();
    expect(up.map((e) => Repo.eventEq(e).single), unorderedEquals([n, a]));
  });

  test('периодичность по умолчанию — 6 месяцев', () async {
    expect(Settings.instance.toDefMonths, 6);
  });
}
