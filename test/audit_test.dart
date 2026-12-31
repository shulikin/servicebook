// Версия для ПК: сверка счетов и взаиморасчётов, журнал, выгрузка в Excel, экраны.
import 'package:excel/excel.dart' show Excel;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/audit.dart';
import 'package:servicebook/pc/export.dart';
import 'package:servicebook/pc/pc_app.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/roles.dart';
import 'package:servicebook/settings.dart';

import 'helpers.dart';

Future<(String, String)> closedOrder(String cust, double price) async {
  final o = await makeOrder(cust);
  await addLine(o, {'kind': 'work', 'description': 'Ремонт', 'qty': 1, 'price': price, 'done': true});
  await Repo.closeOrder(o);
  await settle();
  return (o, cust);
}

Future<String> invoiceFor(String cust, List<String> orders) async {
  final inv = Repo.createInvoice(cust);
  await settle();
  for (final o in orders) {
    await Repo.linkOrder(inv, o);
    await settle();
  }
  return inv;
}

List<String> texts(List<Issue> l) => l.map((i) => i.text).toList();

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);

  test('чистая база — замечаний нет', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    await invoiceFor(c, [o]);
    final a = auditInvoices(await AccData.load());
    expect(a, hasLength(1));
    expect(a.single.hasProblems, isFalse, reason: texts(a.single.issues).join('; '));
    expect(a.single.total, 100);
  });

  test('дубль счёта: лишний — красный, основной — жёлтый', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    final first = await invoiceFor(c, [o]);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = await invoiceFor(c, [o]);
    final a = {for (final x in auditInvoices(await AccData.load())) x.id: x};
    expect(a[second]!.worst, Sev.bad);
    expect(texts(a[second]!.issues).first, startsWith('Дубль счёта'));
    expect(a[first]!.worst, Sev.warn);
  });

  test('основным считается оплаченный счёт', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    final first = await invoiceFor(c, [o]);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = await invoiceFor(c, [o]);
    Repo.addPayment(c, 100, 'bank', invoiceId: second);
    await settle();
    final a = {for (final x in auditInvoices(await AccData.load())) x.id: x};
    expect(a[first]!.worst, Sev.bad);
    expect(a[second]!.worst, Sev.warn);
  });

  test('наряд в двух разных счетах', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o1, _) = await closedOrder(c, 100);
    final (o2, _) = await closedOrder(c, 50);
    final i1 = await invoiceFor(c, [o1]);
    final i2 = await invoiceFor(c, [o1, o2]);
    final a = {for (final x in auditInvoices(await AccData.load())) x.id: x};
    expect(texts(a[i1]!.issues).any((t) => t.contains('также в счёте')), isTrue);
    expect(texts(a[i2]!.issues).any((t) => t.contains('также в счёте')), isTrue);
  });

  test('пустой счёт, удалённый заказчик, удалённый наряд', () async {
    final (c, _) = await makeCustomer('Альфа');
    final empty = await invoiceFor(c, []);
    final (c2, _) = await makeCustomer('Бета');
    final (o2, _) = await closedOrder(c2, 70);
    final inv2 = await invoiceFor(c2, [o2]);
    await Repo.col('customers').doc(c2).update({'deleted': true});
    await Repo.col('orders').doc(o2).update({'deleted': true});
    final a = {for (final x in auditInvoices(await AccData.load())) x.id: x};
    expect(texts(a[empty]!.issues), contains('Пустой счёт: нет нарядов и строк'));
    expect(texts(a[inv2]!.issues), contains('Заказчик удалён'));
    expect(texts(a[inv2]!.issues).any((t) => t.contains('удалён, а в счёте остался')), isTrue);
  });

  test('сумма в счёте не совпадает с нарядом', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    final inv = await invoiceFor(c, [o]);
    await Repo.col('orders').doc(o).update({'total': 120});
    final a = auditInvoices(await AccData.load()).firstWhere((x) => x.id == inv);
    expect(a.worst, Sev.warn);
    expect(texts(a.issues.where((i) => i.sev != Sev.info).toList()).single, contains('в наряде'));
  });

  test('удалённый счёт виден отдельно и возвращается', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    final inv = await invoiceFor(c, [o]);
    Repo.deleteInvoice(inv);
    await settle();
    var a = auditInvoices(await AccData.load()).single;
    expect(a.deleted, isTrue);
    expect(a.issues, isEmpty);
    Repo.restoreInvoice(inv);
    await settle();
    a = auditInvoices(await AccData.load()).single;
    expect(a.deleted, isFalse);
  });

  test('взаиморасчёты: начислено, оплачено, баланс', () async {
    final (c, _) = await makeCustomer('Альфа');
    await closedOrder(c, 100);
    await closedOrder(c, 50);
    Repo.addPayment(c, 120, 'bank');
    await settle();
    final ca = auditCustomers(await AccData.load()).single;
    expect(ca.charged, 150);
    expect(ca.paid, 120);
    expect(ca.balance, -30);
    expect(ca.hasProblems, isFalse, reason: texts(ca.issues).join('; '));
  });

  test('двойное начисление и поступление по удалённому счёту', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    await Repo.col('ledger').add({
      'customerId': c, 'date': nowIso(), 'amount': -100, 'kind': 'charge', 'orderId': o, 'deleted': false,
    });
    final inv = await invoiceFor(c, [o]);
    Repo.addPayment(c, 100, 'bank', invoiceId: inv);
    await settle();
    Repo.deleteInvoice(inv);
    await settle();
    final t = texts(auditCustomers(await AccData.load()).single.issues);
    expect(t.any((x) => x.startsWith('Двойное начисление')), isTrue);
    expect(t.any((x) => x.contains('по удалённому счёту')), isTrue);
  });

  test('журнал за месяц и выгрузка в Excel', () async {
    final (c, _) = await makeCustomer('Альфа');
    final (o, _) = await closedOrder(c, 100);
    await invoiceFor(c, [o]);
    Repo.addPayment(c, 100, 'cash');
    await settle();
    final d = await AccData.load();
    final n = DateTime.now();
    final m = monthDocs(d, n.year, n.month);
    expect(m.orders, hasLength(1));
    expect(m.invoices, hasLength(1));
    expect(m.payments, hasLength(1));
    final bytes = buildMonthXlsx(d, n.year, n.month);
    expect(bytes, isNotEmpty);
    final book = Excel.decodeBytes(bytes);
    expect(book.tables.keys, containsAll(['Наряды', 'Счета', 'Поступления', 'Взаиморасчёты']));
    expect(book.tables['Наряды']!.maxRows, 3); // заголовок, наряд, итого
  });

  Future<void> pumpPc(WidgetTester t, [Set<Role> roles = const {Role.accountant, Role.admin}]) async {
    t.view.physicalSize = const Size(1366, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: PcRoot(signOut: false, roles: roles)));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump();
    }
  }

  group('Авансы, промежуточные и итоговые счета', () {
    test('аванс по открытому наряду зачитывается в итоговом счёте', () async {
      final (c, _) = await makeCustomer('Альфа');
      final o = await makeOrder(c);
      await addLine(o, {'kind': 'work', 'description': 'Ремонт', 'qty': 1, 'price': 1000, 'done': true});
      final adv = Repo.createAdvance(c, o, 300, 'Т-1');
      await settle();
      Repo.addPayment(c, 300, 'bank', invoiceId: adv);
      await settle();
      var d = await AccData.load();
      final w = workOrders(d).single;
      expect(w.advancePaid, 300);
      expect(w.advances.single.available, 300);

      await Repo.closeOrder(o);
      await settle();
      d = await AccData.load();
      final t = toInvoice(d).single;
      expect(t.total, 1000);
      expect(t.advanceAvail, 300);
      expect(t.due, 700);
      final fin = await Repo.createFinal(c, o, offsets: [Repo.offsetLine(t.advances.single.inv, 300)]);
      await settle();
      d = await AccData.load();
      expect(toInvoice(d), isEmpty);
      final a = {for (final x in auditInvoices(d)) x.id: x};
      expect(a[fin]!.total, 700);
      expect(a[fin]!.hasProblems, isFalse, reason: texts(a[fin]!.issues).join('; '));
      expect(a[adv]!.hasProblems, isFalse, reason: texts(a[adv]!.issues).join('; '));
      // баланс: аванс 300 − наряд 1000 = −700, ровно сумма итогового счёта
      final ca = auditCustomers(d).single;
      expect(ca.balance, -700);
      expect(ca.hasProblems, isFalse, reason: texts(ca.issues).join('; '));
    });

    test('промежуточный счёт: строки заперты, при закрытии начисляется остаток', () async {
      final (c, _) = await makeCustomer('Альфа');
      final o = await makeOrder(c);
      final l1 = await addLine(o, {'kind': 'work', 'description': 'Этап 1', 'qty': 1, 'price': 400, 'done': true});
      await addLine(o, {'kind': 'work', 'description': 'Этап 2', 'qty': 1, 'price': 600});
      var d = await AccData.load();
      var w = workOrders(d).single;
      expect(w.doneFreeSum, 400);
      final inv = await Repo.createInterim(c, w.order, w.doneFree);
      await settle();
      final ls = await Repo.lines(o);
      expect(ls.firstWhere((l) => l['id'] == l1)['invoiceId'], inv);
      expect((await Repo.balance(c)).balance, -400);

      // этап 2 выполнен, наряд закрыт — начисляется только 600
      final l2 = ls.firstWhere((l) => l['id'] != l1)['id'] as String;
      Repo.updateLine(o, l2, {'done': true});
      await settle();
      await Repo.closeOrder(o);
      await settle();
      expect((await Repo.balance(c)).balance, -1000);
      d = await AccData.load();
      final t = toInvoice(d).single;
      expect(t.interim, 400);
      expect(t.due, 600);
      final fin = await Repo.createFinal(c, o);
      await settle();
      d = await AccData.load();
      final a = {for (final x in auditInvoices(d)) x.id: x};
      expect(a[fin]!.total, 600);
      expect(a[fin]!.hasProblems, isFalse, reason: texts(a[fin]!.issues).join('; '));
      expect(a[inv]!.hasProblems, isFalse, reason: texts(a[inv]!.issues).join('; '));
      expect(auditCustomers(d).single.hasProblems, isFalse,
          reason: texts(auditCustomers(d).single.issues).join('; '));
    });

    test('удаление промежуточного счёта снимает замочки и начисление', () async {
      final (c, _) = await makeCustomer('Альфа');
      final o = await makeOrder(c);
      await addLine(o, {'kind': 'work', 'description': 'Этап 1', 'qty': 1, 'price': 400, 'done': true});
      final w = workOrders(await AccData.load()).single;
      final inv = await Repo.createInterim(c, w.order, w.doneFree);
      await settle();
      await Repo.deleteInvoiceFull(inv);
      await settle();
      expect((await Repo.lines(o)).single['invoiceId'], isNull);
      expect((await Repo.balance(c)).balance, 0);
      await Repo.restoreInvoiceFull(inv);
      await settle();
      expect((await Repo.lines(o)).single['invoiceId'], inv);
      expect((await Repo.balance(c)).balance, -400);
    });

    test('правка и удаление поступления меняют баланс', () async {
      final (c, _) = await makeCustomer('Альфа');
      final p = Repo.addPayment(c, 100, 'bank');
      await settle();
      await Repo.updatePayment(p, {'amount': 150, 'note': 'выписка'});
      await settle();
      expect((await Repo.balance(c)).balance, 150);
      await Repo.deletePayment(p);
      await settle();
      expect((await Repo.balance(c)).balance, 0);
    });

    test('правка счёта пишется в журнал изменений', () async {
      final (c, _) = await makeCustomer('Альфа');
      final id = Repo.createFree(c, 'Аванс', 500);
      await settle();
      final inv = (await Repo.invoice(id))!;
      await Repo.saveInvoice(inv, [
        {'description': 'Аванс', 'qty': 1, 'price': 450, 'kind': 'misc', 'orderId': null}
      ], date: nowIso());
      await settle();
      expect(Repo.invoiceTotal((await Repo.invoice(id))!), 450);
      final ch = await Repo.changes();
      expect(ch.any((x) => x['entityId'] == id && '${x['text']}'.contains('500')), isTrue);
    });

    test('наличные помечаются в расчётах', () async {
      final (c, _) = await makeCustomer('Альфа');
      Repo.addPayment(c, 50, 'cash');
      await settle();
      expect(texts(auditCustomers(await AccData.load()).single.issues).any((x) => x.contains('наличными')), isTrue);
    });
  });

  testWidgets('ПК: бухгалтер — разделы, переключение на администратора', (t) async {
    await t.runAsync(() async {
      final (c, _) = await makeCustomer('Альфа');
      final (o, _) = await closedOrder(c, 100);
      await invoiceFor(c, [o]);
      await invoiceFor(c, [o]);
      final o2 = await makeOrder(c);
      await addLine(o2, {'kind': 'work', 'description': 'Долгий ремонт', 'qty': 1, 'price': 500, 'done': true});
    });
    await pumpPc(t);
    expect(find.text('Роль: Бухгалтер'), findsOneWidget);
    expect(find.text('В работе'), findsWidgets);
    await t.tap(find.text('Счета').first);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Дубль счёта'), findsOneWidget);
    await t.tap(find.text('Расчёты'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Взаиморасчёты'), findsOneWidget);
    await t.tap(find.text('Журнал'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Excel'), findsOneWidget);
    // переключатель роли
    await t.tap(find.text('Роль: Бухгалтер'));
    await t.pumpAndSettle();
    await t.tap(find.text('Роль: Администратор').last);
    await t.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump();
    }
    expect(find.text('Пользователи'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  test('роли: владелец — все, неизвестный — никаких, добавленный — свои', () async {
    expect(await rolesFor('Alex@Shulikin.com'), Role.values.toSet());
    expect(await rolesFor('x@y.ge'), isEmpty);
    await Repo.saveUser('buh@y.ge', roles: ['accountant']);
    expect(await rolesFor('buh@y.ge'), {Role.accountant});
    await Repo.saveUser('buh@y.ge', roles: ['accountant'], active: false);
    expect(await rolesFor('buh@y.ge'), isEmpty);
  });

  test('тарифы: владелец отдаёт свои в облако, остальные получают их оттуда', () async {
    final s = Settings.instance;
    s.laborRate = 77;
    s.minWarranty = 6;
    await Repo.pullConfig(seed: true);
    await settle();
    final c = await Repo.config();
    expect((c!['tariffs'] as Map)['laborRate'], 77);
    // другой телефон с прежними тарифами
    s.laborRate = 10;
    s.minWarranty = 1;
    await Repo.pullConfig();
    expect(s.laborRate, 77);
    expect(s.minWarranty, 6);
  });

  test('тарифы: без облака и не владелец — ничего не отправляет', () async {
    await Repo.pullConfig();
    await settle();
    expect((await Repo.config())?['tariffs'], isNull);
  });

  test('личные настройки: у каждого свои, хранятся в его записи', () async {
    await Repo.savePersonal('rem@y.ge', {'prefs': {'fontScale': 1.3}, 'name': 'Гоги'});
    await settle();
    final u = await Repo.user('rem@y.ge');
    expect(u!['name'], 'Гоги');
    await Repo.pullPersonal('rem@y.ge');
    expect(Settings.instance.fontScale, closeTo(1.3, 0.001));
    Settings.instance.fontScale = 1.0;
  });

  testWidgets('ПК: администратор видит «Тарифы», ремонтник — свои разделы', (t) async {
    await pumpPc(t, {Role.admin});
    await t.tap(find.text('Тарифы'));
    await t.pumpAndSettle();
    expect(find.text('Стоимость нормо-часа'), findsOneWidget);
    expect(find.text('Внешний вид'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('ПК: «?» в верхней полосе и меню аватара', (t) async {
    await pumpPc(t, {Role.admin});
    expect(find.byTooltip('Инструкция'), findsOneWidget);
    await t.tap(find.byTooltip('Мои настройки'));
    await t.pumpAndSettle();
    expect(find.text('Мои настройки'), findsOneWidget);
    expect(find.text('Инструкция'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('заявка «забыл пароль»: видна администратору, после ответа закрывается', () async {
    await Repo.requestPassword(' Rem@Y.ge ');
    var l = await Repo.requests();
    expect(l.single['email'], 'rem@y.ge');
    await Repo.closeRequest(l.single['id'] as String, 'письмо отправлено');
    l = await Repo.requests();
    expect(l, isEmpty);
  });

  test('удалённый счёт можно удалить навсегда, действующий — нельзя', () async {
    final (c, _) = await makeCustomer('Альфа');
    final id = Repo.createFree(c, 'Работа', 100);
    await settle();
    expect(await Repo.purgeInvoice(id), isNotNull);
    await Repo.deleteInvoiceFull(id);
    await settle();
    expect(await Repo.purgeInvoice(id), isNull);
    expect((await Repo.col('invoices').doc(id).get()).exists, isFalse);
  });

  test('снабжение: купил больше, чем нужно в наряд — остаток на склад, запись видна в «Закупках»', () async {
    Repo.currentName = 'Алексей';
    final (c, _) = await makeCustomer('Бета');
    final oid = await makeOrder(c);
    final lid = await addLine(oid, {'kind': 'part', 'description': 'Болт М8', 'qty': 2, 'price': 1});
    final line = (await Repo.lines(oid)).firstWhere((l) => l['id'] == lid);
    await Repo.setPartStatus(oid, line, 'stock', qty: 10, supplier: 'Дидубе');
    await settle();
    final after = (await Repo.lines(oid)).firstWhere((l) => l['id'] == lid);
    expect(partStatus(after), 'stock');
    expect(partSign(after), startsWith('Алексей · купил'));
    final stock = await Repo.stock();
    expect(stock.single['description'], 'Болт М8');
    expect(stock.single['qty'], 8);
    final p = (await Repo.purchases()).single;
    expect(p['act'], 'bought');
    expect(p['qty'], 10);
    expect(p['inOrder'], 2);
    expect(p['supplier'], 'Дидубе');
    expect(p['amount'], isNull); // сумму вписывает бухгалтер
  });

  test('снабжение: заказал → принял, покупка впрок, списание', () async {
    final (c, _) = await makeCustomer('Гамма');
    final oid = await makeOrder(c);
    final lid = await addLine(oid, {'kind': 'part', 'description': 'Щётки', 'qty': 1, 'price': 5});
    var l = (await Repo.lines(oid)).firstWhere((x) => x['id'] == lid);
    await Repo.setPartStatus(oid, l, 'transit');
    await settle();
    l = (await Repo.lines(oid)).firstWhere((x) => x['id'] == lid);
    await Repo.setPartStatus(oid, l, 'stock');
    await settle();
    final acts = (await Repo.purchases()).map((p) => p['act']).toSet();
    expect(acts, {'ordered', 'received'});
    final id = Repo.buyToStock('Изолента', 5);
    await settle();
    final item = (await Repo.stock()).firstWhere((x) => x['id'] == id);
    Repo.writeOff(item, 2, 'брак');
    await settle();
    expect((await Repo.stock()).firstWhere((x) => x['id'] == id)['qty'], 3);
    expect((await Repo.purchases()).where((p) => p['act'] == 'writeoff').single['note'], 'брак');
  });

  testWidgets('ПК: снабженец — заявки, склад, поставщики, закупки', (t) async {
    await pumpPc(t, {Role.supply});
    for (final s in ['Заявки', 'Склад', 'Поставщики', 'Закупки']) {
      await t.tap(find.text(s).first);
      await t.pumpAndSettle();
    }
    expect(find.text('Закупки'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  test('брак под нарядом: строка снова «Заказать», списание в «Закупках»', () async {
    final (c, _) = await makeCustomer('Дельта');
    final oid = await makeOrder(c);
    final lid = await addLine(oid, {'kind': 'part', 'description': 'Блок питания 9 В', 'qty': 1, 'price': 20, 'pstatus': 'stock'});
    final l = (await Repo.lines(oid)).firstWhere((x) => x['id'] == lid);
    await Repo.writeOffLine(oid, l, 1, 'брак');
    await settle();
    final after = (await Repo.lines(oid)).firstWhere((x) => x['id'] == lid);
    expect(partStatus(after), 'order');
    final p = (await Repo.purchases()).single;
    expect(p['act'], 'writeoff');
    expect(p['note'], contains('брак'));
  });

  test('взял со склада в наряд — подпись под материалом и строка в «Закупках»', () async {
    Repo.currentName = 'Алексей';
    final (c, _) = await makeCustomer('Эпсилон');
    final oid = await makeOrder(c);
    final sid = Repo.buyToStock('Болт М8', 10);
    await settle();
    final item = (await Repo.stock()).firstWhere((x) => x['id'] == sid);
    final lid = Repo.takeFromStock(oid, item, 2);
    await settle();
    final l = (await Repo.lines(oid)).firstWhere((x) => x['id'] == lid);
    expect(partSign(l), startsWith('Алексей · взял со склада'));
    expect((await Repo.stock()).firstWhere((x) => x['id'] == sid)['qty'], 8);
    final taken = (await Repo.purchases()).where((p) => p['act'] == 'taken').single;
    expect(taken['qty'], 2);
    expect(taken['orderId'], oid);
  });
}
