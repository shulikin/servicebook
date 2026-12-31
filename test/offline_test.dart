// Обрыв связи посередине составной операции: либо записалось всё, либо ничего.
// «Обрыв» — исключение на k-й записи внутри операции; проверяем каждое k по очереди.
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/repo.dart';

import 'helpers.dart';

int _n = 0;

/// Сбой на k-й записи внутри составной операции.
void failAt(int k) {
  _n = 0;
  Repo.writeHook = () {
    if (Repo.inAtomic && ++_n == k) throw StateError('нет связи');
  };
}

/// Выполнить операцию со сбоем на k-й записи. true — сбой случился (операция прервана).
Future<bool> interrupted(Future<void> Function() op, int k) async {
  failAt(k);
  var failed = false;
  try {
    await op();
  } catch (_) {
    failed = true;
  }
  Repo.writeHook = null;
  await settle();
  return failed;
}

Future<List<Rec>> all(String c) => Repo.allDocs(c);
Future<List<Rec>> alive(String c) async => (await all(c)).where((x) => x['deleted'] != true).toList();

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);
  tearDown(() => Repo.writeHook = null);

  /// Закрытый наряд у заказчика с выполненной работой.
  Future<(String, String)> closedOrder() async {
    final (c, _) = await makeCustomer('Альфа');
    final o = await makeOrder(c);
    await addLine(o, {'kind': 'work', 'description': 'Ремонт', 'qty': 1, 'price': 100, 'done': true});
    await Repo.closeOrder(o);
    await settle();
    return (c, o);
  }

  for (var k = 1; k <= 3; k++) {
    test('поступление: обрыв на $k-й записи — ни поступления, ни движения по счёту', () async {
      final (c, _) = await makeCustomer('Бета');
      final failed = await interrupted(() async => Repo.addPayment(c, 50, 'bank'), k);
      if (failed) {
        expect(await alive('payments'), isEmpty);
        expect(await alive('ledger'), isEmpty);
      } else {
        expect((await alive('payments')).length, 1);
        expect((await alive('ledger')).length, 1);
      }
    });
  }

  for (var k = 1; k <= 6; k++) {
    test('закрытие наряда: обрыв на $k-й записи — наряд открыт, начислений и остатка на складе нет', () async {
      final (c, _) = await makeCustomer('Гамма');
      final o = await makeOrder(c);
      await addLine(o, {'kind': 'work', 'description': 'Ремонт', 'qty': 1, 'price': 100, 'done': true});
      await addLine(o, {'kind': 'part', 'description': 'Щётки', 'qty': 1, 'orderQty': 3, 'price': 10, 'done': true});
      final failed = await interrupted(() => Repo.closeOrder(o), k);
      final ord = (await Repo.order(o))!;
      final charges = (await alive('ledger')).where((x) => x['kind'] == 'charge').toList();
      final stock = await alive('stock');
      if (failed) {
        expect(ord['status'], 'open');
        expect(charges, isEmpty);
        expect(stock, isEmpty);
      } else {
        expect(ord['status'], 'closed');
        expect(charges.length, 1);
        expect(stock.single['qty'], 2);
      }
    });
  }

  for (var k = 1; k <= 4; k++) {
    test('промежуточный счёт: обрыв на $k-й записи — ни счёта, ни замочков, ни начисления', () async {
      final (c, _) = await makeCustomer('Дельта');
      final o = await makeOrder(c);
      await addLine(o, {'kind': 'work', 'description': 'Этап 1', 'qty': 1, 'price': 100, 'done': true});
      await addLine(o, {'kind': 'work', 'description': 'Этап 2', 'qty': 1, 'price': 200, 'done': true});
      final ls = await Repo.lines(o);
      final ord = (await Repo.order(o))!;
      final failed = await interrupted(() => Repo.createInterim(c, ord, ls), k);
      final locked = (await Repo.lines(o)).where((l) => l['invoiceId'] != null).length;
      if (failed) {
        expect(await alive('invoices'), isEmpty);
        expect(locked, 0);
        expect(await alive('ledger'), isEmpty);
      } else {
        expect((await alive('invoices')).length, 1);
        expect(locked, 2);
        expect((await alive('ledger')).length, 1);
      }
    });
  }

  for (var k = 1; k <= 4; k++) {
    test('промежуточный счёт в корзину: обрыв на $k-й записи — счёт, замочки и начисление на месте', () async {
      final (c, _) = await makeCustomer('Эпсилон');
      final o = await makeOrder(c);
      await addLine(o, {'kind': 'work', 'description': 'Этап', 'qty': 1, 'price': 100, 'done': true});
      final id = await Repo.createInterim(c, (await Repo.order(o))!, await Repo.lines(o));
      await settle();
      final failed = await interrupted(() => Repo.deleteInvoiceFull(id), k);
      final inv = (await all('invoices')).single;
      final locked = (await Repo.lines(o)).where((l) => l['invoiceId'] != null).length;
      final charge = await alive('ledger');
      if (failed) {
        expect(inv['deleted'], isNot(true));
        expect(locked, 1);
        expect(charge.length, 1);
      } else {
        expect(inv['deleted'], true);
        expect(locked, 0);
        expect(charge, isEmpty);
      }
    });
  }

  for (var k = 1; k <= 8; k++) {
    test('перенос поступлений и корзина: обрыв на $k-й записи — всё по-старому', () async {
      final (c, o) = await closedOrder();
      final inv1 = await Repo.createFinal(c, o);
      final inv2 = Repo.createFree(c, 'Сервис', 300);
      await settle();
      final p1 = Repo.addPayment(c, 60, 'bank', invoiceId: inv1);
      final p2 = Repo.addPayment(c, 40, 'bank', invoiceId: inv1);
      await settle();
      final failed = await interrupted(() => Repo.movePaymentsAndTrash(inv1, {p1: inv2, p2: null}), k);
      final pays = {for (final p in await alive('payments')) p['id']: p['invoiceId']};
      final inv = (await all('invoices')).firstWhere((x) => x['id'] == inv1);
      if (failed) {
        expect(pays[p1], inv1);
        expect(pays[p2], inv1);
        expect(inv['deleted'], isNot(true));
      } else {
        expect(pays[p1], inv2);
        expect(pays[p2], isNull);
        expect(inv['deleted'], true);
      }
    });
  }

  for (var k = 1; k <= 4; k++) {
    test('«купил 10, нужно 2»: обрыв на $k-й записи — ни статуса, ни остатка, ни записи в «Закупках»', () async {
      final (c, _) = await makeCustomer('Дзета');
      final o = await makeOrder(c);
      final lid = await addLine(o, {'kind': 'part', 'description': 'Болт', 'qty': 2, 'price': 1});
      final l = (await Repo.lines(o)).firstWhere((x) => x['id'] == lid);
      final failed = await interrupted(() => Repo.setPartStatus(o, l, 'stock', qty: 10), k);
      final after = (await Repo.lines(o)).firstWhere((x) => x['id'] == lid);
      if (failed) {
        expect(partStatus(after), 'order');
        expect(await alive('stock'), isEmpty);
        expect(await alive('purchases'), isEmpty);
      } else {
        expect(partStatus(after), 'stock');
        expect((await alive('stock')).single['qty'], 8);
        expect((await alive('purchases')).length, 1);
      }
    });
  }

  for (var k = 1; k <= 3; k++) {
    test('брак под нарядом: обрыв на $k-й записи — материал на месте, списания нет', () async {
      final (c, _) = await makeCustomer('Эта');
      final o = await makeOrder(c);
      final lid = await addLine(o, {'kind': 'part', 'description': 'БП 9 В', 'qty': 1, 'price': 20, 'pstatus': 'stock'});
      final l = (await Repo.lines(o)).firstWhere((x) => x['id'] == lid);
      final failed = await interrupted(() => Repo.writeOffLine(o, l, 1, 'брак'), k);
      final after = (await Repo.lines(o)).firstWhere((x) => x['id'] == lid);
      if (failed) {
        expect(partStatus(after), 'stock');
        expect(await alive('purchases'), isEmpty);
      } else {
        expect(partStatus(after), 'order');
        expect((await alive('purchases')).single['act'], 'writeoff');
      }
    });
  }

  for (var k = 1; k <= 3; k++) {
    test('взять со склада: обрыв на $k-й записи — склад не уменьшился, в наряде ничего не появилось', () async {
      final (c, _) = await makeCustomer('Тета');
      final o = await makeOrder(c);
      final sid = Repo.buyToStock('Изолента', 5);
      await settle();
      final item = (await Repo.stock()).firstWhere((x) => x['id'] == sid);
      final failed = await interrupted(() async => Repo.takeFromStock(o, item, 2), k);
      final left = (await Repo.stock()).firstWhere((x) => x['id'] == sid)['qty'];
      final lines = await Repo.lines(o);
      if (failed) {
        expect(left, 5);
        expect(lines, isEmpty);
      } else {
        expect(left, 3);
        expect(lines.length, 1);
      }
    });
  }

  test('два телефона без связи: наряды без номеров, после связи номера разные', () async {
    final (c, _) = await makeCustomer('Йота');
    // телефон А и телефон Б создали наряды офлайн — номеров ещё нет
    final a = [for (var i = 0; i < 3; i++) await makeOrder(c)];
    final b = [for (var i = 0; i < 2; i++) await makeOrder(c)];
    for (final id in [...a, ...b]) {
      expect((await Repo.order(id))!['number'], isNull);
    }
    // связь появилась: сначала синхронизировался А, потом Б (и ещё раз А — повторно не нумерует)
    await Repo.assignNumbers();
    await Repo.assignNumbers();
    await Repo.assignNumbers();
    final nums = [for (final id in [...a, ...b]) (await Repo.order(id))!['number']];
    expect(nums.toSet().length, 5);
    expect(nums.every((n) => n is int && n >= 1 && n <= 5), isTrue);
  });

  test('сбой вне составной операции не ломает следующие: после сбоя запись снова проходит', () async {
    final (c, _) = await makeCustomer('Каппа');
    await interrupted(() async => Repo.addPayment(c, 10, 'bank'), 1);
    Repo.addPayment(c, 20, 'bank');
    await settle();
    expect((await alive('payments')).single['amount'], 20);
  });
}
