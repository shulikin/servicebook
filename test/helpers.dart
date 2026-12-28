// Общие заготовки для тестов: настройки по умолчанию, база в памяти, ожидание записей.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Чистые настройки (как после установки) и русские даты.
Future<void> initTestEnv() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  await Settings.instance.load();
  await initializeDateFormatting('ru');
}

/// Новая пустая база в памяти — вместо облака. Настоящие данные не трогаются.
FakeFirebaseFirestore freshDb() {
  final db = FakeFirebaseFirestore();
  Repo.useDb(db);
  return db;
}

/// Приложение пишет в базу «не дожидаясь» — даём записям завершиться.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

/// Заказчик с одним объектом (km — расстояние в одну сторону). Возвращает (заказчик, объект).
Future<(String, String)> makeCustomer(String name, {double? km}) async {
  final c = Repo.createCustomer(name);
  await settle();
  final obj = (await Repo.objects(c)).first['id'] as String;
  if (km != null) {
    await Repo.updateObject(obj, {'km': km});
    await settle();
  }
  return (c, obj);
}

/// Наряд у заказчика.
Future<String> makeOrder(String customerId, {String type = 'repair'}) async {
  final id = Repo.createOrder(type: type);
  await settle();
  await Repo.setCustomer(id, customerId);
  await settle();
  return id;
}

/// Строка наряда, дождавшись записи и пересчёта.
Future<String> addLine(String orderId, Map<String, dynamic> v) async {
  final id = Repo.addLine(orderId, v);
  await settle();
  await Repo.recalc(orderId);
  await settle();
  return id;
}
