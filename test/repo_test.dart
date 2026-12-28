// Логика с базой: заказчики, наряды, нормо-час, закрытие, склад, счета, оплаты.
// База — имитация в памяти, каждый тест начинает с пустой.
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/settings.dart';

import 'helpers.dart';

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);

  group('Заказчик и объект', () {
    test('новый заказчик сразу получает объект «Основной»', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final objs = await Repo.objects(c);
      expect(objs.length, 1);
      expect(objs.first['name'], 'Основной');
    });

    test('в наряд подставляется единственный объект заказчика', () async {
      final (c, obj) = await makeCustomer('Цемзавод');
      final o = (await Repo.order(await makeOrder(c)))!;
      expect(o['customerName'], 'Цемзавод');
      expect(o['objectId'], obj);
    });

    test('у заказчика два объекта — объект не выбирается сам', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      Repo.createObject(c, 'Цех 2');
      await settle();
      final o = (await Repo.order(await makeOrder(c)))!;
      expect(o['objectId'], isNull);
    });
  });

  group('Нормо-час и коэффициент', () {
    test('объект в 130 км — нормо-час 60 ₾ (40 × 1,5)', () async {
      final (c, _) = await makeCustomer('Цемзавод', km: 130);
      final o = (await Repo.order(await makeOrder(c)))!;
      expect(await Repo.hourPrice(o), 60);
    });

    test('объект без км — коэффициент 1, нормо-час 40 ₾', () async {
      final (c, _) = await makeCustomer('Стройсервис');
      final o = (await Repo.order(await makeOrder(c)))!;
      expect(await Repo.hourPrice(o), 40);
    });

    test('коэффициент вручную важнее расстояния', () async {
      final (c, _) = await makeCustomer('Цемзавод', km: 300);
      final id = await makeOrder(c);
      Repo.updateOrder(id, {'coef': 1.0});
      await settle();
      expect(await Repo.hourPrice((await Repo.order(id))!), 40);
    });

    test('1,5 н/ч при 60 ₾ = 90 ₾ в итоге наряда', () async {
      final (c, _) = await makeCustomer('Цемзавод', km: 130);
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Замена якоря', 'qty': 1.5, 'price': 60});
      expect(toD((await Repo.order(id))!['approvedTotal']), 90);
    });

    test('сменили км объекта — работы открытого наряда пересчитаны', () async {
      final (c, obj) = await makeCustomer('Цемзавод', km: 130);
      final id = await makeOrder(c);
      final lid = await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Замена якоря', 'qty': 1.5, 'price': 60});
      await Repo.updateObject(obj, {'km': 300});
      await settle();
      final l = (await Repo.lines(id)).firstWhere((x) => x['id'] == lid);
      expect(toD(l['price']), 80, reason: 'свыше 250 км — ×2 → 80 ₾');
      await Repo.recalc(id);
      await settle();
      expect(toD((await Repo.order(id))!['approvedTotal']), 120);
    });

    test('работа с фиксированной ценой (из старых версий) не пересчитывается', () async {
      final (c, obj) = await makeCustomer('Цемзавод', km: 50);
      final id = await makeOrder(c);
      final lid = await addLine(id, {'kind': 'work', 'description': 'Старая работа', 'qty': 1, 'price': 100});
      await Repo.updateObject(obj, {'km': 300});
      await settle();
      final l = (await Repo.lines(id)).firstWhere((x) => x['id'] == lid);
      expect(toD(l['price']), 100);
    });
  });

  group('Итоги наряда', () {
    test('сумма всех строк и сумма выполненных', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'trip', 'description': 'Выезд', 'qty': 1, 'price': 156, 'done': true});
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95});
      await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Замена', 'qty': 1.5, 'price': 60, 'done': true});
      final o = (await Repo.order(id))!;
      expect(toD(o['approvedTotal']), 341);
      expect(toD(o['doneTotal']), 246);
    });

    test('удалённая строка не считается', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      final lid = await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95});
      Repo.deleteLine(id, lid);
      await settle();
      await Repo.recalc(id);
      await settle();
      expect(toD((await Repo.order(id))!['approvedTotal']), 0);
      expect(await Repo.lines(id), isEmpty);
    });
  });

  group('Закрытие наряда', () {
    test('в итог и на счёт заказчика идут только выполненные строки', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95, 'done': true});
      await addLine(id, {'kind': 'work', 'description': 'Не сделано', 'qty': 1, 'price': 50});
      await Repo.closeOrder(id);
      await settle();
      final o = (await Repo.order(id))!;
      expect(o['status'], 'closed');
      expect(toD(o['total']), 95);
      expect((await Repo.balance(c)).balance, -95);
    });

    test('оплата при закрытии — баланс 0', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95, 'done': true});
      await Repo.closeOrder(id, payMethod: 'cash');
      await settle();
      expect((await Repo.balance(c)).balance, 0);
    });

    test('заказали 2, в наряд 1 — 1 шт. уходит на склад', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {
        'kind': 'part',
        'description': 'Щётки CB-419',
        'qty': 1,
        'orderQty': 2,
        'buyPrice': 24,
        'price': 30,
        'pstatus': 'stock',
        'done': true,
      });
      await Repo.closeOrder(id);
      await settle();
      final st = await Repo.stock();
      expect(st.length, 1);
      expect(st.first['description'], 'Щётки CB-419');
      expect(toD(st.first['qty']), 1);
      expect(toD(st.first['buyPrice']), 24);
      expect(st.first['pstatus'], 'stock');
      expect(st.first['fromOrder'], isNotNull);
    });

    test('без лишнего — склад пуст', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95, 'done': true});
      await Repo.closeOrder(id);
      await settle();
      expect(await Repo.stock(), isEmpty);
    });

    test('переоткрыли — списание отменено', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95, 'done': true});
      await Repo.closeOrder(id);
      await settle();
      await Repo.reopenOrder(id);
      await settle();
      expect((await Repo.order(id))!['status'], 'open');
      expect((await Repo.balance(c)).balance, 0);
    });

    test('закрытый наряд нельзя удалить', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await Repo.closeOrder(id);
      await settle();
      await expectLater(Repo.deleteOrder(id), throwsStateError);
    });

    test('время выполненной работы попадает в прайс', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Замена якоря', 'qty': 1.5, 'price': 40, 'done': true});
      await Repo.closeOrder(id);
      await settle();
      final p = await Repo.lookupPrice('work', 'замена  ЯКОРЯ');
      expect(p, isNotNull);
      expect(toD(p!['hours']), 1.5);
    });
  });

  group('Склад и вкладка «Материалы»', () {
    test('взять со склада часть — остаток уменьшается, цена с наценкой 25 %', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      Repo.addStock({'description': 'Масло 1 л', 'qty': 4, 'buyPrice': 10, 'pstatus': 'stock'});
      await settle();
      Repo.takeFromStock(id, (await Repo.stock()).first, 3);
      await settle();
      expect(toD((await Repo.stock()).first['qty']), 1);
      final l = (await Repo.lines(id)).single;
      expect(toD(l['qty']), 3);
      expect(toD(l['price']), 12.5);
      expect(l['pstatus'], 'stock');
    });

    test('взять всё — позиция исчезает со склада', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      Repo.addStock({'description': 'Масло 1 л', 'qty': 2, 'buyPrice': 10});
      await settle();
      Repo.takeFromStock(id, (await Repo.stock()).first, 5);
      await settle();
      expect(await Repo.stock(), isEmpty);
      expect(toD((await Repo.lines(id)).single['qty']), 2, reason: 'больше, чем есть, не берётся');
    });

    test('поиск на складе без учёта регистра и пробелов', () async {
      Repo.addStock({'description': 'Щётки  CB-419', 'qty': 1});
      await settle();
      expect((await Repo.stockMatches('щётки cb-419')).length, 1);
      expect(await Repo.stockMatches('якорь'), isEmpty);
    });

    test('в списке — неиспользованные материалы открытых нарядов и склад', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95});
      await addLine(id, {'kind': 'part', 'description': 'Уже стоит', 'qty': 1, 'price': 10, 'done': true});
      await addLine(id, {'kind': 'work', 'description': 'Работа', 'qty': 1, 'price': 40});
      Repo.addStock({'description': 'Масло 1 л', 'qty': 3});
      await settle();
      final list = await Repo.partsOverview();
      expect(list.map((x) => x['description']).toSet(), {'Якорь', 'Масло 1 л'});
      expect(list.firstWhere((x) => x['description'] == 'Якорь')['orderNo'], isNotNull);
      expect(list.firstWhere((x) => x['description'] == 'Масло 1 л')['orderId'], isNull);
    });

    test('закрытый наряд в список не попадает', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95});
      await Repo.closeOrder(id);
      await settle();
      expect(await Repo.partsOverview(), isEmpty);
    });

    test('удалённая строка → на склад целиком, с её статусом', () async {
      Repo.lineToStock({'description': 'Якорь', 'qty': 1, 'orderQty': 2, 'buyPrice': 76, 'pstatus': 'transit'});
      await settle();
      final st = (await Repo.stock()).single;
      expect(toD(st['qty']), 2);
      expect(st['pstatus'], 'transit');
    });
  });

  group('Счета и оплаты', () {
    test('счёт: не оплачен → частично → оплачен', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final inv = Repo.createInvoice(c);
      await settle();
      Repo.updateInvoice(inv, {
        'lines': [
          {'description': 'Аванс', 'qty': 1, 'price': 100, 'kind': 'misc'}
        ]
      });
      await settle();
      Future<String> status() async => Repo.invoiceStatus((await Repo.invoice(inv))!);
      expect(await status(), 'unpaid');
      Repo.addPayment(c, 40, 'cash', invoiceId: inv);
      await settle();
      expect(await status(), 'partial');
      Repo.addPayment(c, 60, 'bank', invoiceId: inv);
      await settle();
      expect(await status(), 'paid');
    });

    test('в счёт из закрытого наряда идут только выполненные строки', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95, 'done': true});
      await addLine(id, {'kind': 'work', 'description': 'Не сделано', 'qty': 1, 'price': 50});
      await Repo.closeOrder(id);
      await settle();
      final inv = Repo.createInvoice(c);
      await settle();
      await Repo.linkOrder(inv, id);
      await settle();
      final i = (await Repo.invoice(inv))!;
      expect(Repo.invoiceTotal(i), 95);
      expect(List<String>.from(i['orderIds'] as List), [id]);
    });

    test('в счёт из открытого наряда идут все строки', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 95});
      await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Замена', 'qty': 1.5, 'price': 40});
      final inv = Repo.createInvoice(c);
      await settle();
      await Repo.linkOrder(inv, id);
      await settle();
      expect(Repo.invoiceTotal((await Repo.invoice(inv))!), 155);
    });

    test('баланс: аванс, открытый наряд, кредитный лимит', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      Repo.addPayment(c, 100, 'cash');
      await settle();
      expect((await Repo.balance(c)).state, BalanceState.plus);
      final id = await makeOrder(c);
      await addLine(id, {'kind': 'part', 'description': 'Якорь', 'qty': 1, 'price': 150});
      expect((await Repo.balance(c)).expected, -50);
      expect((await Repo.balance(c)).state, BalanceState.minus);
      Repo.updateCustomer(c, {'creditLimit': 100});
      await settle();
      expect((await Repo.balance(c)).state, BalanceState.warn);
    });
  });
}
