// Экраны: открываются без ошибок на экране телефона (390×844) при обычном и крупном (200 %) шрифте.
// Наложение и обрезка элементов («overflowed by … pixels») здесь считаются ошибкой.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/screens/home.dart';
import 'package:servicebook/screens/new_order.dart';
import 'package:servicebook/screens/order.dart';
import 'package:servicebook/screens/orders.dart';
import 'package:servicebook/screens/parts.dart';

import 'helpers.dart';

/// Дождаться, пока экран прочитает базу (база работает «по-настоящему», вне виртуального времени теста).
Future<void> load(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump();
  }
}

/// Долистать список до элемента (при крупном шрифте он может быть ниже экрана), поставить его в середину и нажать.
Future<void> tapScrolled(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await t.ensureVisible(f);
  await t.pump(const Duration(milliseconds: 300));
  await t.tap(f);
}

Future<void> pumpScreen(WidgetTester t, Widget screen, double scale) async {
  await t.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(
    builder: (c, child) => MediaQuery(
      data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: screen,
  ));
  await load(t);
}

/// Данные как в жизни: заказчик в 130 км, наряд с выездом, материалами и работами, склад.
Future<String> seed(WidgetTester t) async {
  late String id;
  await t.runAsync(() async {
    final (c, _) = await makeCustomer('Цемзавод', km: 130);
    id = await makeOrder(c);
    Repo.updateOrder(id, {'comment': 'Перфоратор Makita — якорь\nискрит, перегрев после 10 мин'});
    await addLine(id, {'kind': 'trip', 'description': 'Выезд Тбилиси → Цемзавод, 2 × 130 км', 'qty': 1, 'price': 156, 'done': true});
    await addLine(id, {
      'kind': 'part',
      'description': 'Якорь Makita 516385-1 (оригинал, с подшипниками)',
      'qty': 1,
      'orderQty': 2,
      'buyPrice': 76,
      'price': 95,
      'pstatus': 'transit',
    });
    await addLine(id, {'kind': 'part', 'description': 'Щётки CB-419', 'qty': 1, 'price': 30, 'pstatus': 'stock', 'done': true});
    await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Диагностика', 'qty': 0.5, 'price': 60, 'done': true});
    await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Замена якоря', 'qty': 1.5, 'price': 60, 'warrantyMonths': 6});
    Repo.addStock({'description': 'Масло компрессорное 1 л', 'qty': 3});
    await settle();
  });
  return id;
}

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);

  for (final scale in [1.0, 2.0]) {
    final size = scale == 1.0 ? 'обычный шрифт' : 'шрифт 200 %';

    testWidgets('Главная — $size', (t) async {
      await seed(t);
      await pumpScreen(t, const HomeScreen(), scale);
      expect(find.text('ServiceBook'), findsOneWidget);
      // кнопки «Новый наряд» на Главной больше нет: три раскрывающихся блока
      expect(find.text('Новый наряд'), findsNothing);
      expect(find.text('Текущие наряды'), findsOneWidget);
      expect(find.text('ТО плановое'), findsOneWidget);
      expect(find.text('Материалы'), findsOneWidget);
      // свёрнуто — нарядов не видно; нажали — гармошка раскрылась
      expect(find.textContaining('Перфоратор Makita'), findsNothing);
      await t.tap(find.text('Текущие наряды'));
      await load(t);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Перфоратор Makita'), findsWidgets);
    });

    testWidgets('Наряды — $size', (t) async {
      await seed(t);
      await pumpScreen(t, const OrdersScreen(), scale);
      expect(find.textContaining('Перфоратор Makita'), findsWidgets);
    });

    testWidgets('Наряд — $size', (t) async {
      final id = await seed(t);
      await pumpScreen(t, OrderScreen(orderId: id), scale);
      expect(find.text('Цемзавод'), findsWidgets);
      await t.scrollUntilVisible(find.textContaining('Работы'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Нормо-час'), findsWidgets);
    });

    testWidgets('Наряд → «+ Материал» — экран ввода, поля по одному — $size', (t) async {
      final id = await seed(t);
      await pumpScreen(t, OrderScreen(orderId: id), scale);
      await tapScrolled(t, find.text('+ Материал'));
      await load(t);
      expect(find.text('Новый материал'), findsOneWidget);
      expect(find.text('В наряд, шт.'), findsOneWidget);
      expect(find.text('Сохранить'), findsOneWidget);
    });

    testWidgets('Наряд → «+ Работа» — экран ввода — $size', (t) async {
      final id = await seed(t);
      await pumpScreen(t, OrderScreen(orderId: id), scale);
      await tapScrolled(t, find.text('+ Работа'));
      await load(t);
      expect(find.text('Новая работа'), findsOneWidget);
      expect(find.text('Норма-часы (шаг 0,25)'), findsOneWidget);
    });

    testWidgets('Наряд → «+ Выезд» — экран ввода, сумма по формуле — $size', (t) async {
      final id = await seed(t);
      await pumpScreen(t, OrderScreen(orderId: id), scale);
      await tapScrolled(t, find.text('+ Выезд'));
      await load(t);
      expect(find.text('Новый выезд'), findsOneWidget);
      expect(find.text('156'), findsOneWidget, reason: '2 × 130 км × 0,60 ₾');
    });

    testWidgets('Материалы — $size', (t) async {
      await seed(t);
      await pumpScreen(t, const PartsScreen(), scale);
      expect(find.textContaining('Якорь Makita'), findsOneWidget);
      expect(find.textContaining('Масло компрессорное'), findsOneWidget);
      expect(find.textContaining('Щётки'), findsNothing, reason: 'использованный материал в списке не показывается');
    });

    testWidgets('Новый наряд — $size', (t) async {
      await pumpScreen(t, const NewOrderScreen(), scale);
      await t.scrollUntilVisible(find.text('выбрать заказчика'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('выбрать заказчика'), findsOneWidget);
      expect(find.text('Создать наряд'), findsOneWidget);
    });
  }
}
