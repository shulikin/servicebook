import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' hide Settings;
import 'package:intl/intl.dart';

import 'settings.dart';

/// Запись базы: поля документа + 'id'.
typedef Rec = Map<String, dynamic>;

// ───────── ввод чисел ─────────
/// Разобрать число, введённое человеком: «12,5», «1 000», «1 000,50» (и неразрывные пробелы).
/// null — не число, бесконечность, NaN, слишком большое (больше [max]) или отрицательное без [negative].
double? safeNum(String? s, {bool negative = false, double max = 1e9}) {
  if (s == null) return null;
  final t = s.replaceAll(RegExp(r'[\s\u00A0\u202F]'), '').replaceAll(',', '.');
  if (t.isEmpty || !RegExp(r'^[-+]?\d*\.?\d+$').hasMatch(t)) return null;
  final v = double.tryParse(t);
  if (v == null || !v.isFinite || v.abs() > max) return null;
  if (v < 0 && !negative) return null;
  return v;
}

// ───────── форматирование ─────────
String nowIso() => DateTime.now().toIso8601String();
String today() => DateFormat('yyyy-MM-dd').format(DateTime.now());

String fmtDate(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final d = DateTime.tryParse(iso);
  return d == null ? iso : DateFormat('dd.MM.yyyy').format(d);
}

String money(num v) => '${NumberFormat('#,##0.##', 'ru').format(v)} ₾';

String numStr(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

double toD(dynamic v) => v == null ? 0 : (v as num).toDouble();

/// Номер наряда: 26-0047, а до синхронизации — временный Т-xxxx.
String orderNo(Rec o) {
  final n = o['number'] as int?;
  if (n == null) return 'Т-${(o['id'] as String).substring(0, 4).toUpperCase()}';
  return '${(o['year'] as int) % 100}-${n.toString().padLeft(4, '0')}';
}

String invoiceNo(Rec i) => orderNo(i);

/// Название наряда — первая строка внутреннего комментария.
String? orderTitle(Rec o) {
  final c = (o['comment'] as String?)?.trim();
  if (c == null || c.isEmpty) return null;
  return c.split('\n').first.trim();
}

const kindNames = {'part': 'Материал', 'work': 'Работа', 'trip': 'Выезд', 'misc': 'Прочее'};

/// Статус материала (пока не использован): заказать → доставляется → на складе.
const partStatuses = ['order', 'transit', 'stock'];
const partStatusNames = {'order': 'Заказать', 'transit': 'Доставляется', 'stock': 'На складе'};
const partStatusIcons = {'order': '🔴', 'transit': '🟡', 'stock': '🟢'};

/// Действия снабжения — подпись под материалом и строка в «Закупках».
const purchaseActNames = {
  'ordered': 'заказал',
  'bought': 'купил',
  'received': 'принял',
  'writeoff': 'списал',
  'taken': 'взял со склада',
};

/// «Алексей · купил 30.12» — кто и когда последним сдвинул материал.
String? partSign(Rec l) {
  final act = l['pAct'] as String?;
  if (act == null || l['pBy'] == null) return null;
  final d = DateTime.tryParse('${l['pAt'] ?? ''}');
  final when = d == null ? '' : ' ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
  return '${l['pBy']} · ${purchaseActNames[act] ?? act}$when';
}
String partStatus(Rec l) => (l['pstatus'] as String?) ?? 'order';

/// Сколько заказано (закупается) — не меньше, чем в наряде. Лишнее после закрытия уходит на склад.
double orderQty(Rec l) {
  final q = toD(l['qty']);
  final o = l['orderQty'] == null ? q : toD(l['orderQty']);
  return o > q ? o : q;
}

/// Лишнее сверх наряда (пойдёт на склад).
double spareQty(Rec l) => orderQty(l) - toD(l['qty']);

/// Почасовая работа: qty = норма-часы, price = цена нормо-часа наряда (ставка × коэффициент).
bool isHourly(Rec l) => l['kind'] == 'work' && l['hourly'] == true;

/// Округление времени до 0,25 ч (не меньше 0,25, если введено больше нуля).
double roundHours(double h) {
  if (h <= 0) return 0;
  final r = (h * 4).round() / 4;
  return r < 0.25 ? 0.25 : r;
}

/// Коэффициент без лишних нулей: 1, 1.5, 2.
String coefStr(num k) => k == k.roundToDouble() ? k.toInt().toString() : k.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

double round2(double v) => double.parse(v.toStringAsFixed(2));
const typeNames = {'repair': 'Ремонт', 'maintenance': 'ТО'};

DateTime addMonths(DateTime d, int m) {
  final y = d.year + ((d.month - 1 + m) ~/ 12);
  final mo = (d.month - 1 + m) % 12 + 1;
  final last = DateTime(y, mo + 1, 0).day;
  return DateTime(y, mo, d.day > last ? last : d.day);
}

/// Решение по ТО машины при закрытии наряда: периодичность и, если надо, к какому ТО присоединить.
class ToPlan {
  final int months;
  final String? joinEventId;
  const ToPlan(this.months, {this.joinEventId});
}

double lineSum(Rec l) => toD(l['qty']) * toD(l['price']);

class BalanceInfo {
  final double balance; // по лицевому счёту
  final double openSum; // согласованное в открытых нарядах
  final double limit;
  BalanceInfo(this.balance, this.openSum, this.limit);
  double get expected => balance - openSum;
  BalanceState? get state {
    final e = double.parse(expected.toStringAsFixed(2));
    if (e > 0) return BalanceState.plus;
    if (e == 0) return null;
    return e >= -limit ? BalanceState.warn : BalanceState.minus;
  }
}

/// Работа с облачной базой Firestore. Телефон держит её копию:
/// без связи всё пишется локально и уходит в облако при появлении сети.
/// Записи не ждём (await), чтобы ничего не зависало без связи.
class Repo {
  static FirebaseFirestore? _db;
  static FirebaseFirestore get _fs => _db ??= FirebaseFirestore.instance;

  /// Для тестов: подменить облачную базу на имитацию в памяти (FakeFirebaseFirestore).
  static void useDb(FirebaseFirestore db) => _db = db;
  static CollectionReference<Map<String, dynamic>> col(String name) => _fs.collection(name);

  static Rec _rec(DocumentSnapshot<Map<String, dynamic>> d) => {...?d.data(), 'id': d.id};

  static Future<List<Rec>> _list(Query<Map<String, dynamic>> q) async {
    final s = await q.get();
    return [
      for (final d in s.docs)
        if (d.data()['deleted'] != true) {...d.data(), 'id': d.id}
    ];
  }

  static Future<Rec?> _getRef(DocumentReference<Map<String, dynamic>> ref) async {
    final d = await ref.get();
    if (!d.exists || d.data()?['deleted'] == true) return null;
    return _rec(d);
  }

  static void _fire(Future<void> f) => unawaited(f.catchError((Object _) {}));

  // ───────── атомарные операции ─────────
  // Составная операция (закрыть наряд, итоговый счёт, перенос поступлений…) пишет несколько документов.
  // Внутри atomic() все записи копятся в одной пачке (WriteBatch) и уходят разом:
  // либо записалось всё, либо ничего — обрыв связи или сбой посередине не оставит половинчатых данных.
  // Пачка живёт в «зоне» операции, поэтому чужие записи, сделанные в это время, в неё не попадут.
  static const _zoneKey = #serviceBookBatch;
  static _Pack? get _pack {
    final p = Zone.current[_zoneKey] as _Pack?;
    return p == null || p.done ? null : p; // пачка уже ушла — запоздалые записи пишутся как обычно
  }

  /// Только для тестов: вызывается перед каждой записью; бросить исключение = «обрыв связи».
  static void Function()? writeHook;

  /// Для тестов: идёт ли сейчас составная операция (запись копится в пачке).
  static bool get inAtomic => _pack != null;

  /// Составная операция с ожиданиями (чтение базы внутри). Исключение внутри — ничего не записано.
  static Future<T> atomic<T>(Future<T> Function() body) async {
    if (_pack != null) return body(); // уже внутри пачки
    final p = _Pack(_fs.batch());
    try {
      final r = await runZoned(body, zoneValues: {_zoneKey: p});
      p.done = true;
      // на телефоне без сети пачка сразу применяется к локальной копии и уходит в облако позже
      _fire(p.b.commit().then((_) => Future.wait(p.recalc.map(recalc))));
      return r;
    } finally {
      p.done = true;
    }
  }

  /// То же для операций без чтения базы.
  static T atomicSync<T>(T Function() body) {
    if (_pack != null) return body();
    final p = _Pack(_fs.batch());
    try {
      final r = runZoned(body, zoneValues: {_zoneKey: p});
      p.done = true;
      _fire(p.b.commit().then((_) => Future.wait(p.recalc.map(recalc))));
      return r;
    } finally {
      p.done = true;
    }
  }

  static void _write(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> v, {bool create = false}) {
    writeHook?.call();
    final p = _pack;
    if (p != null) {
      create ? p.b.set(ref, v) : p.b.update(ref, v);
    } else {
      _fire(create ? ref.set(v) : ref.update(v));
    }
  }

  static String _create(CollectionReference<Map<String, dynamic>> c, Map<String, dynamic> v) {
    final ref = c.doc();
    _write(ref, {...v, 'createdAt': nowIso(), 'updatedAt': nowIso(), 'deleted': false}, create: true);
    return ref.id;
  }

  static void _upd(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> v) =>
      _write(ref, {...v, 'updatedAt': nowIso()});

  static void _softDelete(DocumentReference<Map<String, dynamic>> ref) =>
      _write(ref, {'deleted': true, 'updatedAt': nowIso()});

  static List<Rec> _sortBy(List<Rec> l, String field, {bool desc = false}) {
    l.sort((a, b) {
      final x = '${a[field] ?? ''}', y = '${b[field] ?? ''}';
      return desc ? y.compareTo(x) : x.compareTo(y);
    });
    return l;
  }

  static String _norm(String s) => s.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp(r'\s+'), ' ').trim();

  // ───────── нумерация (только при связи) ─────────
  static Future<void> assignNumbers() async {
    try {
      for (final c in ['orders', 'invoices']) {
        final pend = await col(c).where('number', isNull: true).get(const GetOptions(source: Source.server));
        for (final d in pend.docs) {
          if (d.data()['deleted'] == true) continue;
          final year = (d.data()['year'] as int?) ?? DateTime.now().year;
          final cref = col('counters').doc('$c-$year');
          await _fs.runTransaction((t) async {
            final cs = await t.get(cref);
            final n = ((cs.data()?['last'] as int?) ?? 0) + 1;
            t.set(cref, {'last': n});
            t.update(d.reference, {'number': n, 'updatedAt': nowIso()});
          });
        }
      }
      final eq = await col('equipment').where('ownNo', isNull: true).get(const GetOptions(source: Source.server));
      for (final d in eq.docs) {
        if (d.data()['deleted'] == true) continue;
        final cref = col('counters').doc('equipment');
        await _fs.runTransaction((t) async {
          final cs = await t.get(cref);
          final n = ((cs.data()?['last'] as int?) ?? 0) + 1;
          t.set(cref, {'last': n});
          t.update(d.reference, {'ownNo': 'SB-${n.toString().padLeft(4, '0')}', 'updatedAt': nowIso()});
        });
      }
    } catch (_) {
      // нет связи — попробуем позже
    }
  }

  // ───────── заказчики ─────────
  static Future<List<Rec>> customers() async => _sortBy(await _list(col('customers')), 'name');

  static Future<Rec?> customer(String? id) async => id == null ? null : _getRef(col('customers').doc(id));

  /// Новый заказчик сразу получает объект «Основной».
  static String createCustomer(String name, {String type = 'org'}) {
    final id = _create(col('customers'), {'name': name, 'type': type, 'creditLimit': 0});
    createObject(id, 'Основной', isDefault: true);
    return id;
  }

  static void updateCustomer(String id, Map<String, dynamic> v) => _upd(col('customers').doc(id), v);

  static Future<BalanceInfo> balance(String customerId) async {
    final led = await _list(col('ledger').where('customerId', isEqualTo: customerId));
    final open = await _list(col('orders').where('customerId', isEqualTo: customerId).where('status', isEqualTo: 'open'));
    final c = await customer(customerId);
    return BalanceInfo(
      led.fold<double>(0, (s, x) => s + toD(x['amount'])),
      open.fold<double>(0, (s, x) => s + toD(x['approvedTotal'])),
      toD(c?['creditLimit']),
    );
  }

  static Future<List<Rec>> ledger(String customerId) async =>
      _sortBy(await _list(col('ledger').where('customerId', isEqualTo: customerId)), 'date', desc: true);

  static String addPayment(String customerId, double amount, String method,
      {String? orderId, String? invoiceId, String? note, String? date}) => atomicSync(() {

    final when = date ?? nowIso();
    final pid = _create(col('payments'), {
      'customerId': customerId,
      'date': when,
      'amount': amount,
      'method': method,
      'orderId': orderId,
      'invoiceId': invoiceId,
      'note': note,
    });
    _create(col('ledger'), {
      'customerId': customerId,
      'date': when,
      'amount': amount,
      'kind': 'payment',
      'paymentId': pid,
      'orderId': orderId,
      'note': 'Поступление (${method == 'cash' ? 'нал' : 'безнал'})${note == null ? '' : ': $note'}',
    });
    return pid;
        });

  static Future<Rec?> payment(String id) => _getRef(col('payments').doc(id));

  // ───────── объекты ─────────
  static Future<List<Rec>> objects(String customerId) async =>
      _sortBy(await _list(col('objects').where('customerId', isEqualTo: customerId)), 'name');

  static Future<Rec?> object(String? id) async {
    if (id == null) return null;
    final o = await _getRef(col('objects').doc(id));
    if (o == null) return null;
    o['customerName'] = (await customer(o['customerId'] as String?))?['name'];
    return o;
  }

  static String createObject(String customerId, String name, {bool isDefault = false}) =>
      _create(col('objects'), {'customerId': customerId, 'name': name, 'isDefault': isDefault});

  /// Изменение объекта; название и заказчик обновляются в открытых нарядах.
  static Future<void> updateObject(String id, Map<String, dynamic> v) async {
    _upd(col('objects').doc(id), v);
    if (v.containsKey('km')) {
      final open = await _list(col('orders').where('objectId', isEqualTo: id).where('status', isEqualTo: 'open'));
      for (final x in open) {
        await applyRate(x['id'] as String);
      }
    }
    if (v.containsKey('name') || v.containsKey('customerId')) {
      final o = await object(id);
      if (o == null) return;
      final open = await _list(col('orders').where('objectId', isEqualTo: id).where('status', isEqualTo: 'open'));
      for (final x in open) {
        _upd(col('orders').doc(x['id'] as String), {
          'objectName': o['name'],
          'customerId': o['customerId'],
          'customerName': o['customerName'],
        });
      }
    }
  }

  static Future<bool> deleteObject(String id) async {
    final o = await _list(col('orders').where('objectId', isEqualTo: id));
    final e = await _list(col('equipment').where('objectId', isEqualTo: id));
    if (o.isNotEmpty || e.isNotEmpty) return false;
    _softDelete(col('objects').doc(id));
    return true;
  }

  // ───────── оборудование ─────────
  static Future<List<Rec>> equipmentList({String? customerId, String? objectId}) async {
    Query<Map<String, dynamic>> q = col('equipment');
    if (customerId != null) q = q.where('customerId', isEqualTo: customerId);
    if (objectId != null) q = q.where('objectId', isEqualTo: objectId);
    return _sortBy(await _list(q), 'name');
  }

  static Future<Rec?> equipment(String id) async {
    final e = await _getRef(col('equipment').doc(id));
    if (e == null) return null;
    e['objectName'] = (await object(e['objectId'] as String?))?['name'];
    e['customerName'] = (await customer(e['customerId'] as String?))?['name'];
    return e;
  }

  static String createEquipment(String customerId, String? objectId, String name) => _create(col('equipment'), {
        'customerId': customerId,
        'objectId': objectId,
        'name': name,
        'ownNo': null,
        'moves': <Map<String, dynamic>>[],
      });

  static void updateEquipment(String id, Map<String, dynamic> v) => _upd(col('equipment').doc(id), v);

  static Future<void> moveEquipment(String id, String toObjectId) async {
    final e = await equipment(id);
    if (e == null) return;
    final to = await object(toObjectId);
    _upd(col('equipment').doc(id), {
      'objectId': toObjectId,
      'moves': FieldValue.arrayUnion([
        {'from': e['objectName'], 'to': to?['name'], 'date': nowIso()}
      ]),
    });
  }

  static Future<List<Rec>> equipmentOrders(String eid) async =>
      _sortBy(await _list(col('orders').where('equipmentIds', arrayContains: eid)), 'openedAt', desc: true);

  /// До какой даты действует гарантия по оборудованию.
  static Future<DateTime?> warrantyUntil(String eid) async {
    final minW = Settings.instance.minWarranty;
    DateTime? best;
    for (final o in await equipmentOrders(eid)) {
      if (o['status'] != 'closed' || o['type'] != 'repair') continue;
      final c = DateTime.tryParse(o['closedAt'] as String? ?? '');
      if (c == null) continue;
      var m = minW;
      for (final l in await lines(o['id'] as String)) {
        if (l['kind'] == 'work' && l['done'] == true) {
          final w = l['warrantyMonths'] as int?;
          if (w != null && w > m) m = w;
        }
      }
      final until = addMonths(c, m);
      if (best == null || until.isAfter(best)) best = until;
    }
    return best;
  }

  // ───────── наряды ─────────
  static Future<List<Rec>> orders({String? status, String? customerId, String? objectId}) async {
    Query<Map<String, dynamic>> q = col('orders');
    if (status != null) q = q.where('status', isEqualTo: status);
    if (customerId != null) q = q.where('customerId', isEqualTo: customerId);
    if (objectId != null) q = q.where('objectId', isEqualTo: objectId);
    return _sortBy(await _list(q), 'openedAt', desc: true);
  }

  static DocumentReference<Map<String, dynamic>> _o(String id) => col('orders').doc(id);

  static Future<Rec?> order(String id) => _getRef(_o(id));

  static String createOrder({String type = 'repair', String? parentId}) => _create(col('orders'), {
        'year': DateTime.now().year,
        'number': null,
        'type': type,
        'status': 'open',
        'parentId': parentId,
        'customerId': null,
        'customerName': null,
        'objectId': null,
        'objectName': null,
        'equipmentIds': <String>[],
        'equipment': <Map<String, dynamic>>[],
        'seals': <String, dynamic>{},
        'comment': null,
        'rate': Settings.instance.laborRate,
        'coef': null,
        'approvedTotal': 0, // сумма всех строк открытого наряда (ожидаемое списание)
        'doneTotal': 0,
        'openedAt': nowIso(),
        'closedAt': null,
      });

  static void updateOrder(String id, Map<String, dynamic> v) => _upd(_o(id), v);

  /// Выбор заказчика: если объект у него один — подставляется сам.
  static Future<void> setCustomer(String orderId, String customerId) async {
    final c = await customer(customerId);
    final objs = await objects(customerId);
    final v = <String, dynamic>{
      'customerId': customerId,
      'customerName': c?['name'],
      'objectId': objs.length == 1 ? objs.first['id'] : null,
      'objectName': objs.length == 1 ? objs.first['name'] : null,
      'equipmentIds': <String>[],
      'equipment': <Map<String, dynamic>>[],
    };
    updateOrder(orderId, v);
    await applyRate(orderId);
  }

  static Future<void> setObject(String orderId, String objectId) async {
    final o = await object(objectId);
    if (o == null) return;
    updateOrder(orderId, {
      'objectId': objectId,
      'objectName': o['name'],
      'equipmentIds': <String>[],
      'equipment': <Map<String, dynamic>>[],
    });
    await applyRate(orderId);
  }

  /// Отметить / снять оборудование в наряде.
  static Future<void> setOrderEquipment(String orderId, List<String> ids) async {
    final snap = <Map<String, dynamic>>[];
    for (final id in ids) {
      final e = await equipment(id);
      if (e != null) snap.add({'id': id, 'name': e['name'], 'serial': e['serial'], 'ownNo': e['ownNo']});
    }
    updateOrder(orderId, {'equipmentIds': ids, 'equipment': snap});
  }

  static Future<List<String>> deleteOrder(String id) => atomic(() async {

    final o = await order(id);
    if (o == null) return [];
    if (o['status'] != 'open') throw StateError('Закрытый наряд сначала нужно переоткрыть');
    final ph = await photos(id);
    for (final inv in await invoices(orderId: id)) {
      await unlinkOrder(inv['id'] as String, id);
    }
    _softDelete(_o(id));
    // если это последний номер года — освобождаем его (только при связи)
    final n = o['number'] as int?;
    if (n != null) {
      final cref = col('counters').doc('orders-${o['year']}');
      unawaited(_fs.runTransaction((t) async {
        final cs = await t.get(cref);
        if ((cs.data()?['last'] as int?) == n) t.set(cref, {'last': n - 1});
      }).catchError((Object _) {}));
    }
    return [for (final p in ph) p['path'] as String];
        });

  // ───────── строки ─────────
  static CollectionReference<Map<String, dynamic>> _lines(String oid) => _o(oid).collection('lines');

  static Future<List<Rec>> lines(String orderId) async => _sortBy(await _list(_lines(orderId)), 'createdAt');

  static String addLine(String orderId, Map<String, dynamic> v) {
    final id = _create(_lines(orderId), {
      'kind': 'work',
      'description': '',
      'qty': 1,
      'price': 0,
      'buyPrice': null,
      'markup': null,
      'priceSource': null,
      'warrantyMonths': null,
      'comment': null,
      'done': false,
      'date': today(),
      ...v,
    });
    _recalcLater(orderId);
    return id;
  }

  static void updateLine(String orderId, String id, Map<String, dynamic> v, {bool recalc = true}) {
    _upd(_lines(orderId).doc(id), v);
    if (recalc) _recalcLater(orderId);
  }

  static void deleteLine(String orderId, String id) {
    _softDelete(_lines(orderId).doc(id));
    _recalcLater(orderId);
  }

  /// Пересчитать итоги наряда. Внутри составной операции — после того, как пачка ушла,
  /// иначе пересчёт прочитает строки ещё без её изменений.
  static void _recalcLater(String orderId) {
    final p = _pack;
    if (p != null) {
      p.recalc.add(orderId);
    } else {
      unawaited(recalc(orderId));
    }
  }

  /// Материал из наряда — целиком на склад (например, строку убрали, а заказ уже сделан).
  static void lineToStock(Rec l) {
    addStock({
      'description': l['description'],
      'qty': orderQty(l),
      'buyPrice': l['buyPrice'],
      'pstatus': partStatus(l),
      'comment': l['comment'],
    });
  }

  /// Пересчёт сумм наряда: смета, согласовано, выполнено.
  static Future<void> recalc(String orderId) async {
    final ls = await lines(orderId);
    double all = 0, done = 0;
    for (final l in ls) {
      final s = lineSum(l);
      all += s;
      if (l['done'] == true) done += s;
    }
    updateOrder(orderId, {'approvedTotal': all, 'doneTotal': done});
  }

  static double tripPrice(double km) {
    final s = Settings.instance;
    final v = km * s.kmRate * (s.roundTrip ? 2 : 1);
    return double.parse((v < s.minTrip ? s.minTrip : v).toStringAsFixed(2));
  }

  // ───────── нормо-час ─────────
  /// Коэффициент удалённости по км объекта (в одну сторону).
  static double distCoef(double? km) {
    final s = Settings.instance;
    if (km == null) return 1;
    if (km > s.coefKm2) return s.coef2;
    if (km > s.coefKm1) return s.coef1;
    return 1;
  }

  static double orderRate(Rec o) => o['rate'] == null ? Settings.instance.laborRate : toD(o['rate']);

  static Future<double?> objectKm(Rec o) async => ((await object(o['objectId'] as String?))?['km'] as num?)?.toDouble();

  /// Коэффициент наряда: вручную заданный или по км объекта.
  static Future<double> orderCoef(Rec o) async => o['coef'] != null ? toD(o['coef']) : distCoef(await objectKm(o));

  static Future<double> hourPrice(Rec o) async => round2(orderRate(o) * await orderCoef(o));

  /// Пересчитать цену нормо-часа во всех почасовых работах открытого наряда.
  static Future<void> applyRate(String orderId) async {
    final o = await order(orderId);
    if (o == null || o['status'] != 'open') return;
    final hp = await hourPrice(o);
    for (final l in await lines(orderId)) {
      if (isHourly(l) && toD(l['price']) != hp) updateLine(orderId, l['id'] as String, {'price': hp}, recalc: false);
    }
    await recalc(orderId);
  }

  // ───────── закрытие ─────────
  static Future<void> closeOrder(String orderId,
      {String? payMethod, Map<String, String?> seals = const {}, Map<String, ToPlan> toPlan = const {}}) async {
    await recalc(orderId);
    final o = (await order(orderId))!;
    final ls = await lines(orderId);
    final total = ls.where((l) => l['done'] == true).fold<double>(0, (s, l) => s + lineSum(l));
    final cid = o['customerId'] as String?;
    // снимок оборудования на момент закрытия
    final snap = <Map<String, dynamic>>[];
    for (final eid in List<String>.from(o['equipmentIds'] as List? ?? [])) {
      final e = await equipment(eid);
      if (e == null) continue;
      final seal = seals[eid];
      snap.add({'id': eid, 'name': e['name'], 'serial': e['serial'], 'ownNo': e['ownNo'], 'seal': seal});
      if (seal != null && seal.isNotEmpty) updateEquipment(eid, {'sealNo': seal});
    }
    // график ТО: следующее ТО — от даты этого визита
    final linkedEq = <String>{
      for (final ev in await _list(col('calendar').where('orderId', isEqualTo: orderId))) ...eventEq(ev)
    };
    final joins = <String, List<String>>{};
    final byDate = <String, List<String>>{};
    for (final eid in List<String>.from(o['equipmentIds'] as List? ?? [])) {
      final e = await equipment(eid);
      if (e == null) continue;
      final plan = toPlan[eid];
      if (plan != null) updateEquipment(eid, {'toMonths': plan.months});
      final months = plan?.months ?? (e['toMonths'] as int?) ?? 0;
      final due = plan != null || o['type'] == 'maintenance' || linkedEq.contains(eid);
      if (!due || months <= 0) continue;
      await _detachEq(eid, exceptOrder: orderId);
      if (plan?.joinEventId != null) {
        joins.putIfAbsent(plan!.joinEventId!, () => []).add(eid);
      } else {
        byDate.putIfAbsent(isoDate(addMonths(DateTime.now(), months)), () => []).add(eid);
      }
    }
    for (final j in joins.entries) {
      await scheduleTo(j.value, joinEventId: j.key, exceptOrder: orderId);
    }
    for (final g in byDate.entries) {
      await _newToEvent(g.key, g.value);
    }
    // промежуточные счета уже начислены — начисляем остаток
    final interim = (await _list(col('ledger').where('orderId', isEqualTo: orderId)))
        .where((x) => x['kind'] == 'charge' && x['invoiceId'] != null)
        .fold<double>(0, (s, x) => s - toD(x['amount']));
    final events = await _list(col('calendar').where('orderId', isEqualTo: orderId));
    // деньги, статус, склад — одной пачкой: обрыв связи посередине не оставит полузакрытый наряд
    atomicSync(() {
    // лишние заказанные материалы — на склад
    for (final l in ls) {
      if (l['kind'] != 'part') continue;
      final spare = spareQty(l);
      if (spare <= 0.0001) continue;
      addStock({
        'description': l['description'],
        'qty': spare,
        'buyPrice': l['buyPrice'],
        'pstatus': l['done'] == true ? 'stock' : partStatus(l),
        'comment': l['comment'],
        'fromOrder': orderNo(o),
      });
      updateLine(orderId, l['id'] as String, {'orderQty': null}, recalc: false);
    }
    updateOrder(orderId, {
      'status': 'closed',
      'closedAt': nowIso(),
      'total': total,
      'equipment': snap,
      'seals': seals,
    });
    final rest = double.parse((total - interim).toStringAsFixed(2));
    if (cid != null && rest.abs() > 0.004) {
      _create(col('ledger'), {
        'customerId': cid,
        'date': nowIso(),
        'amount': -rest,
        'kind': 'charge',
        'orderId': orderId,
        'note': interim > 0 ? 'Наряд ${orderNo(o)} (остаток после промежуточных счетов)' : 'Наряд ${orderNo(o)}',
      });
    }
    if (cid != null && total > 0) {
      if (payMethod != null) addPayment(cid, total, payMethod, orderId: orderId, note: 'оплата наряда ${orderNo(o)}');
    }
      for (final ev in events) {
        _upd(col('calendar').doc(ev['id'] as String), {'status': 'done'});
      }
    });
    // прайс: цены выполненных материалов и работ
    for (final l in ls) {
      if (l['done'] != true || (l['kind'] != 'part' && l['kind'] != 'work')) continue;
      if (isHourly(l)) {
        savePrice('work', l['description'] as String, null, hours: toD(l['qty']));
      } else if (l['kind'] == 'part') {
        savePrice('part', l['description'] as String, toD(l['price']), buy: l['buyPrice'] as num?);
      }
    }
  }

  static Future<void> reopenOrder(String orderId) => atomic(() async {

    for (final x in await _list(col('ledger').where('orderId', isEqualTo: orderId))) {
      // промежуточные счета (invoiceId) остаются начисленными
      if (x['kind'] == 'charge' && x['invoiceId'] == null) _softDelete(col('ledger').doc(x['id'] as String));
    }
    updateOrder(orderId, {'status': 'open', 'closedAt': null, 'total': null});
        });

  // ───────── фото ─────────
  static Future<List<Rec>> photos(String orderId) async =>
      _sortBy(await _list(_o(orderId).collection('photos')), 'createdAt');

  static void addPhoto(String orderId, String path, {String? caption}) =>
      _create(_o(orderId).collection('photos'), {'path': path, 'caption': caption, 'uploaded': false});

  static void deletePhoto(String orderId, String id) => _softDelete(_o(orderId).collection('photos').doc(id));

  // ───────── счета ─────────
  static Future<List<Rec>> invoices({String? customerId, String? orderId}) async {
    Query<Map<String, dynamic>> q = col('invoices');
    if (customerId != null) q = q.where('customerId', isEqualTo: customerId);
    if (orderId != null) q = q.where('orderIds', arrayContains: orderId);
    return _sortBy(await _list(q), 'date', desc: true);
  }

  static Future<Rec?> invoice(String id) => _getRef(col('invoices').doc(id));

  static String createInvoice(String customerId) => _create(col('invoices'), {
        'year': DateTime.now().year,
        'number': null,
        'customerId': customerId,
        'date': nowIso(),
        'comment': null,
        'orderIds': <String>[],
        'lines': <Map<String, dynamic>>[],
      });

  static void updateInvoice(String id, Map<String, dynamic> v) => _upd(col('invoices').doc(id), v);

  static void deleteInvoice(String id) => _softDelete(col('invoices').doc(id));

  /// Вернуть удалённый счёт.
  static void restoreInvoice(String id) => _upd(col('invoices').doc(id), {'deleted': false});

  // ───────── бухгалтерия (ПК) ─────────

  /// Кто сейчас работает — для журнала изменений. Задаётся при входе.
  static String currentUser = '';

  static void logChange(String entity, String entityId, String text) => _create(col('changes'), {
        'at': nowIso(),
        'by': currentUser,
        'entity': entity,
        'entityId': entityId,
        'text': text,
      });

  static Future<List<Rec>> changes() async => _sortBy(await allDocs('changes'), 'at', desc: true);

  /// Заявка администратору «забыл пароль» — можно оставить, не входя в программу.
  static Future<void> requestPassword(String email) =>
      col('requests').add({'kind': 'password', 'email': email.trim().toLowerCase(), 'at': nowIso(), 'status': 'new'});

  /// Открытые заявки — для администратора.
  static Future<List<Rec>> requests() async {
    final s = await col('requests').where('status', isEqualTo: 'new').get();
    final l = [for (final d in s.docs) _rec(d)];
    l.sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
    return l;
  }

  static Future<void> closeRequest(String id, String result) => col('requests')
      .doc(id)
      .update({'status': 'done', 'result': result, 'doneBy': currentUser, 'doneAt': nowIso()});

  static Future<Rec?> user(String email) async {
    final d = await col('users').doc(email).get();
    return d.exists ? _rec(d) : null;
  }

  static Future<List<Rec>> users() async => _sortBy(await allDocs('users'), 'email');

  /// [login] — как входит: 'google' или 'password'.
  static Future<void> saveUser(String email,
          {required List<String> roles, bool active = true, String? name, String? login}) =>
      col('users').doc(email).set({
        'email': email,
        'roles': roles,
        'active': active,
        'name': name,
        if (login != null) 'login': login,
        'updatedAt': nowIso(),
      }, SetOptions(merge: true));

  /// Общие настройки (реквизиты) — одни на телефоне и на ПК.
  static Future<Rec?> config() async {
    try {
      final d = await col('config').doc('shared').get();
      return d.exists ? d.data() : null;
    } catch (_) {
      return null;
    }
  }

  /// Реквизиты из облака → в настройки этого устройства.
  /// [seed] — владелец: если тарифов в облаке ещё нет, его тарифы становятся исходными.
  static Future<void> pullConfig({bool seed = false}) async {
    final c = await config();
    final s = Settings.instance;
    if (c?['tariffs'] is Map) {
      s.applyTariffs(Map<String, dynamic>.from(c!['tariffs'] as Map));
    } else if (seed) {
      pushTariffs();
    }
    if (c == null) return;
    if (c['reqKa'] is String && c['reqKa'] != s.requisitesKa) s.requisitesKa = c['reqKa'] as String;
    if (c['reqEn'] is String && c['reqEn'] != s.requisitesEn) s.requisitesEn = c['reqEn'] as String;
    if (c['reqRu'] is String && c['reqRu'] != s.requisitesRu) s.requisitesRu = c['reqRu'] as String;
  }

  static void pushTariffs() => saveConfig({'tariffs': Settings.instance.tariffs()});

  /// Личные настройки пользователя (вид, имя, телефон) — в его записи users/{почта}.
  static Future<void> savePersonal(String email, Map<String, dynamic> v) async {
    if (email.isEmpty) return;
    await col('users').doc(email).set({...v, 'updatedAt': nowIso()}, SetOptions(merge: true));
    if (email == currentUser && '${v['name'] ?? ''}'.trim().isNotEmpty) currentName = '${v['name']}';
  }

  static Future<void> pullPersonal(String email) async {
    if (email.isEmpty) return;
    try {
      final u = await user(email);
      if ('${u?['name'] ?? ''}'.trim().isNotEmpty) currentName = '${u!['name']}';
      if (u?['prefs'] is Map) Settings.instance.applyPersonal(Map<String, dynamic>.from(u!['prefs'] as Map));
    } catch (_) {}
  }

  static void pushRequisites() {
    final s = Settings.instance;
    saveConfig({'reqKa': s.requisitesKa, 'reqEn': s.requisitesEn, 'reqRu': s.requisitesRu});
  }

  static void saveConfig(Map<String, dynamic> v) =>
      _fire(col('config').doc('shared').set({...v, 'updatedAt': nowIso()}, SetOptions(merge: true)));

  /// Авансовый счёт под открытый наряд.
  static String createAdvance(String customerId, String orderId, double amount, String label) => atomicSync(() {

    final id = _create(col('invoices'), {
      'year': DateTime.now().year,
      'number': null,
      'customerId': customerId,
      'date': nowIso(),
      'comment': null,
      'kind': 'advance',
      'advanceFor': orderId,
      'orderIds': <String>[],
      'lines': [
        {'description': 'Аванс по наряду $label', 'qty': 1, 'price': amount, 'kind': 'advance', 'orderId': null}
      ],
    });
    logChange('invoice', id, 'Авансовый счёт на ${money(amount)} по наряду $label');
    return id;
        });

  /// Промежуточный счёт: выбранные выполненные строки открытого наряда.
  /// Строки помечаются счётом (на телефоне — замочек), сумма сразу начисляется заказчику.
  static Future<String> createInterim(String customerId, Rec order, List<Rec> lines,
      {List<Map<String, dynamic>> offsets = const []}) => atomic(() async {

    final oid = order['id'] as String;
    final sum = lines.fold<double>(0, (s, l) => s + lineSum(l));
    final id = _create(col('invoices'), {
      'year': DateTime.now().year,
      'number': null,
      'customerId': customerId,
      'date': nowIso(),
      'comment': null,
      'kind': 'interim',
      'orderIds': [oid],
      'lines': [
        for (final l in lines)
          {
            'description': l['description'],
            'qty': l['qty'],
            'price': l['price'],
            'kind': l['kind'],
            'hourly': l['hourly'] == true,
            'orderId': oid,
            'lineId': l['id'],
          },
        ...offsets,
      ],
    });
    for (final l in lines) {
      _upd(_lines(oid).doc(l['id'] as String), {'invoiceId': id});
    }
    _create(col('ledger'), {
      'customerId': customerId,
      'date': nowIso(),
      'amount': -sum,
      'kind': 'charge',
      'orderId': oid,
      'invoiceId': id,
      'note': 'Наряд ${orderNo(order)} — промежуточный счёт',
    });
    logChange('invoice', id, 'Промежуточный счёт по наряду ${orderNo(order)} на ${money(sum)}');
    return id;
        });

  /// Итоговый счёт по закрытому наряду: выполненные строки, кроме выставленных промежуточными, и зачёт авансов.
  static Future<String> createFinal(String customerId, String orderId,
      {List<Map<String, dynamic>> offsets = const []}) => atomic(() async {

    final o = (await order(orderId))!;
    final ls = await lines(orderId);
    final id = _create(col('invoices'), {
      'year': DateTime.now().year,
      'number': null,
      'customerId': customerId,
      'date': nowIso(),
      'comment': null,
      'kind': 'final',
      'orderIds': [orderId],
      'lines': [
        for (final l in ls)
          if (l['done'] == true && l['invoiceId'] == null)
            {
              'description': l['description'],
              'qty': l['qty'],
              'price': l['price'],
              'kind': l['kind'],
              'hourly': l['hourly'] == true,
              'orderId': orderId,
            },
        ...offsets,
      ],
    });
    logChange('invoice', id, 'Итоговый счёт по наряду ${orderNo(o)}');
    return id;
        });

  /// Произвольный счёт (без нарядов).
  static String createFree(String customerId, String description, double amount) => atomicSync(() {

    final id = _create(col('invoices'), {
      'year': DateTime.now().year,
      'number': null,
      'customerId': customerId,
      'date': nowIso(),
      'comment': null,
      'kind': 'free',
      'orderIds': <String>[],
      'lines': [
        {'description': description, 'qty': 1, 'price': amount, 'kind': 'misc', 'orderId': null}
      ],
    });
    logChange('invoice', id, 'Произвольный счёт на ${money(amount)}: $description');
    return id;
        });

  /// Сохранить правку счёта. У промежуточного — снять замочки с убранных строк и поправить начисление.
  static Future<void> saveInvoice(Rec inv, List<Map<String, dynamic>> newLines,
      {required String date, String? comment}) => atomic(() async {

    final id = inv['id'] as String;
    final old = invLines(inv);
    final oldT = invoiceTotal(inv);
    updateInvoice(id, {'lines': newLines, 'date': date, 'comment': comment});
    if (inv['kind'] == 'interim') {
      final keep = {for (final l in newLines) l['lineId']};
      for (final l in old) {
        final oid = l['orderId'] as String?, lid = l['lineId'] as String?;
        if (oid != null && lid != null && !keep.contains(lid)) {
          _upd(_lines(oid).doc(lid), {'invoiceId': null});
        }
      }
      final sum = newLines.where((l) => l['kind'] != 'offset').fold<double>(0, (s, l) => s + lineSum(l));
      for (final x in await _list(col('ledger').where('invoiceId', isEqualTo: id))) {
        _upd(col('ledger').doc(x['id'] as String), {'amount': -sum});
      }
    }
    final newT = newLines.fold<double>(0, (s, l) => s + lineSum(l));
    final what = <String>[
      if ((oldT - newT).abs() > 0.004) 'сумма ${money(oldT)} → ${money(newT)}',
      if (old.length != newLines.length) 'строк ${old.length} → ${newLines.length}',
      if (_day(inv['date']) != _day(date)) 'дата ${fmtDate(inv['date'] as String?)} → ${fmtDate(date)}',
      if ((inv['comment'] ?? '') != (comment ?? '')) 'комментарий',
    ];
    logChange('invoice', id, 'Счёт № ${invoiceNo(inv)} изменён${what.isEmpty ? '' : ': ${what.join(', ')}'}');
        });

  static String _day(Object? iso) => iso is String && iso.length >= 10 ? iso.substring(0, 10) : '';

  /// Строка «Зачтён аванс» для счёта.
  static Map<String, dynamic> offsetLine(Rec advance, double amount) => {
        'description': 'Зачтён аванс по счёту № ${invoiceNo(advance)}',
        'qty': 1,
        'price': -amount,
        'kind': 'offset',
        'orderId': null,
        'advanceId': advance['id'],
      };

  /// Удалить счёт полностью: у промежуточного — снять замочки со строк и убрать начисление.
  static Future<void> deleteInvoiceFull(String id, {String? why}) => atomic(() async {

    final inv = await invoice(id);
    deleteInvoice(id);
    if (inv == null) return;
    if (inv['kind'] == 'interim') {
      for (final l in invLines(inv)) {
        final oid = l['orderId'] as String?, lid = l['lineId'] as String?;
        if (oid != null && lid != null) {
          _upd(_lines(oid).doc(lid), {'invoiceId': null});
        }
      }
      for (final x in await _list(col('ledger').where('invoiceId', isEqualTo: id))) {
        _softDelete(col('ledger').doc(x['id'] as String));
      }
    }
    logChange('invoice', id, 'Счёт № ${invoiceNo(inv)} на ${money(invoiceTotal(inv))} удалён${why == null ? '' : ': $why'}');
        });

  /// Есть ли связь с облачной базой (читаем с сервера, не из копии). Для полосы «Нет связи» на ПК.
  static Future<bool> ping() async {
    try {
      await col('config').doc('shared').get(const GetOptions(source: Source.server)).timeout(const Duration(seconds: 6));
      return true;
    } on FirebaseException catch (e) {
      // сервер ответил (например, «нет прав») — значит, связь есть
      return e.code != 'unavailable';
    } catch (_) {
      return false; // таймаут или сеть
    }
  }

  /// Перекинуть поступления счёта на другие счета (или на баланс — null) и убрать счёт в корзину.
  /// Одной пачкой: либо всё, либо ничего.
  static Future<void> movePaymentsAndTrash(String invoiceId, Map<String, String?> moves,
          {String Function(String? to)? label}) =>
      atomic(() async {
        final inv = await invoice(invoiceId);
        final from = inv == null ? '' : invoiceNo(inv);
        for (final m in moves.entries) {
          final p = await _getRef(col('payments').doc(m.key));
          await updatePayment(m.key, {'invoiceId': m.value});
          if (p != null) {
            logChange('payment', m.key,
                'Поступление ${fmtDate(p['date'] as String?)} на ${money(toD(p['amount']))} перенесено со счёта № $from '
                '${label?.call(m.value) ?? (m.value == null ? 'на баланс заказчика' : 'на другой счёт')}');
          }
        }
        await deleteInvoiceFull(invoiceId, why: 'поступления перенесены');
      });

  /// Удалить счёт навсегда — только уже удалённый и без действующих оплат.
  /// Вместе с ним стираются его удалённые начисления и удалённые оплаты. null — готово, иначе причина.
  static Future<String?> purgeInvoice(String id) async {
    final d = await col('invoices').doc(id).get();
    if (!d.exists) return null;
    final inv = _rec(d);
    if (inv['deleted'] != true) return 'Сначала удалите счёт обычным способом';
    final pays = (await col('payments').where('invoiceId', isEqualTo: id).get()).docs;
    if (pays.any((p) => p.data()['deleted'] != true)) {
      return 'К счёту привязаны оплаты — сначала удалите их или перенесите на баланс';
    }
    final led = (await col('ledger').where('invoiceId', isEqualTo: id).get()).docs;
    if (led.any((x) => x.data()['deleted'] != true)) return 'По счёту есть действующее начисление';
    final b = _fs.batch();
    for (final p in pays) {
      b.delete(p.reference);
    }
    for (final x in led) {
      b.delete(x.reference);
    }
    b.delete(d.reference);
    await b.commit();
    logChange('invoice', id, 'Счёт № ${invoiceNo(inv)} на ${money(invoiceTotal(inv))} удалён навсегда');
    return null;
  }

  /// Вернуть удалённый счёт (у промежуточного — замочки и начисление тоже).
  static Future<void> restoreInvoiceFull(String id) => atomic(() async {

    restoreInvoice(id);
    final d = await col('invoices').doc(id).get();
    final inv = d.exists ? _rec(d) : null;
    if (inv == null) return;
    if (inv['kind'] == 'interim') {
      for (final l in invLines(inv)) {
        final oid = l['orderId'] as String?, lid = l['lineId'] as String?;
        if (oid != null && lid != null) {
          _upd(_lines(oid).doc(lid), {'invoiceId': id});
        }
      }
      for (final x in (await col('ledger').where('invoiceId', isEqualTo: id).get()).docs) {
        _upd(x.reference, {'deleted': false});
      }
    }
    logChange('invoice', id, 'Счёт № ${invoiceNo(inv)} возвращён');
        });

  /// Исправить поступление (сумма, дата, счёт, примечание) — движение по счёту меняется вместе с ним.
  static Future<void> updatePayment(String id, Map<String, dynamic> v) => atomic(() async {

    _upd(col('payments').doc(id), v);
    final led = <String, dynamic>{
      if (v.containsKey('amount')) 'amount': v['amount'],
      if (v.containsKey('date')) 'date': v['date'],
      if (v.containsKey('note'))
        'note': 'Поступление (безнал)${v['note'] == null || v['note'] == '' ? '' : ': ${v['note']}'}',
    };
    if (led.isEmpty) return;
    for (final x in await _list(col('ledger').where('paymentId', isEqualTo: id))) {
      _upd(col('ledger').doc(x['id'] as String), led);
    }
        });

  static Future<void> deletePayment(String id) => atomic(() async {

    _softDelete(col('payments').doc(id));
    for (final x in await _list(col('ledger').where('paymentId', isEqualTo: id))) {
      _softDelete(col('ledger').doc(x['id'] as String));
    }
        });

  /// Все строки нарядов (для раздела «В работе»): наряд → строки.
  static Future<Map<String, List<Rec>>> linesOf(Iterable<String> orderIds) async {
    final ids = orderIds.toList();
    final res = await Future.wait(ids.map(lines));
    return {for (var i = 0; i < ids.length; i++) ids[i]: res[i]};
  }

  /// Все документы коллекции, включая удалённые (для сверки на ПК).
  static Future<List<Rec>> allDocs(String name) async =>
      [for (final d in (await col(name).get()).docs) {...d.data(), 'id': d.id}];

  static List<Map<String, dynamic>> invLines(Rec inv) =>
      [for (final l in (inv['lines'] as List? ?? [])) Map<String, dynamic>.from(l as Map)];

  static double invoiceTotal(Rec inv) => invLines(inv).fold<double>(0, (s, l) => s + lineSum(l));

  /// Привязать наряд к счёту и скопировать его строки:
  /// закрытый — выполненные, открытый — все.
  static Future<void> linkOrder(String invId, String orderId) => atomic(() async {

    final inv = await invoice(invId);
    final o = await order(orderId);
    if (inv == null || o == null) return;
    final ls = await lines(orderId);
    final closed = o['status'] == 'closed';
    final keep = invLines(inv).where((l) => l['orderId'] != orderId).toList();
    for (final l in ls) {
      if (closed && l['done'] != true) continue;
      if (l['invoiceId'] != null && l['invoiceId'] != invId) continue; // уже в промежуточном счёте
      keep.add({
        'description': l['description'],
        'qty': l['qty'],
        'price': l['price'],
        'kind': l['kind'],
        'hourly': l['hourly'] == true,
        'orderId': orderId,
      });
    }
    final ids = List<String>.from(inv['orderIds'] as List? ?? []);
    if (!ids.contains(orderId)) ids.add(orderId);
    updateInvoice(invId, {'orderIds': ids, 'lines': keep});
        });

  static Future<void> unlinkOrder(String invId, String orderId) async {
    final inv = await invoice(invId);
    if (inv == null) return;
    updateInvoice(invId, {
      'orderIds': FieldValue.arrayRemove([orderId]),
      'lines': invLines(inv).where((l) => l['orderId'] != orderId).toList(),
    });
  }

  static Future<double> invoicePaid(String invId) async =>
      (await _list(col('payments').where('invoiceId', isEqualTo: invId))).fold<double>(0, (s, p) => s + toD(p['amount']));

  /// 'paid' | 'partial' | 'unpaid'
  static Future<String> invoiceStatus(Rec inv) async {
    final total = invoiceTotal(inv);
    final paid = await invoicePaid(inv['id'] as String);
    if (total > 0 && paid >= total - 0.005) return 'paid';
    return paid > 0 ? 'partial' : 'unpaid';
  }

  // ───────── материалы: склад и сводный список ─────────
  static Future<List<Rec>> stock() async => _sortBy(await _list(col('stock')), 'createdAt');

  static String addStock(Map<String, dynamic> v) => _create(col('stock'), {
        'description': '',
        'qty': 1,
        'buyPrice': null,
        'pstatus': 'order',
        'comment': null,
        ...v,
      });

  static void updateStock(String id, Map<String, dynamic> v) => _upd(col('stock').doc(id), v);
  static void deleteStock(String id) => _softDelete(col('stock').doc(id));

  /// Склад с тем же названием (без учёта регистра и пробелов).
  static Future<List<Rec>> stockMatches(String desc) async {
    final n = _norm(desc);
    if (n.isEmpty) return [];
    return (await stock()).where((x) => _norm(x['description'] as String? ?? '') == n).toList();
  }

  /// Взять со склада в наряд: строка материалы со статусом склада, на складе остаток.
  static String takeFromStock(String orderId, Rec item, double qty, {double? price}) => atomicSync(() {

    final have = toD(item['qty']);
    final take = qty > have ? have : qty;
    final buy = (item['buyPrice'] as num?)?.toDouble();
    final m = Settings.instance.markup;
    final id = addLine(orderId, {
      'kind': 'part',
      'description': item['description'],
      'qty': take,
      'buyPrice': buy,
      'markup': buy == null ? null : m,
      'price': price ?? (buy == null ? 0 : round2(buy * (1 + m / 100))),
      'priceSource': buy == null ? 'manual' : 'list',
      'pstatus': item['pstatus'] ?? 'stock',
      'comment': item['comment'],
      'pBy': whoName,
      'pAct': 'taken',
      'pAt': nowIso(),
    });
    if (have - take <= 0.0001) {
      deleteStock(item['id'] as String);
    } else {
      updateStock(item['id'] as String, {'qty': have - take});
    }
    // «Алексей · взял со склада» — видно снабженцу и бухгалтеру
    order(orderId).then((o) => logPurchase(
          act: 'taken',
          description: '${item['description']}',
          qty: take,
          orderId: orderId,
          orderNo: o == null ? null : orderNo(o),
          customerName: o?['customerName'] as String?,
          inOrder: take,
        ));
    return id;
        });

  // ───────── снабжение: покупки, поставщики ─────────
  /// Имя для подписи под действием («Алексей · купил 30.12»). Берётся из профиля, иначе из почты.
  static String currentName = '';
  static String get whoName {
    if (currentName.trim().isNotEmpty) return currentName.trim();
    final e = currentUser;
    return e.isEmpty ? '—' : e.split('@').first;
  }

  /// Какое действие означает смена статуса материала: заказал / купил / принял (или ничего).
  static String? partAct(String from, String to) {
    if (from == to) return null;
    if (to == 'transit') return 'ordered';
    if (to == 'stock') return from == 'transit' ? 'received' : 'bought';
    return null;
  }

  /// Сменить статус материала (строки наряда или склада) и записать это в «Закупки».
  /// [qty] — сколько купили: больше, чем нужно в наряд, — остаток сразу на склад.
  static Future<void> setPartStatus(String? orderId, Rec x, String to, {double? qty, String? supplier}) => atomic(() async {

    final from = partStatus(x);
    final act = partAct(from, to);
    final sign = {'pBy': whoName, 'pAct': act, 'pAt': nowIso()};
    String? orderNoS, customer;
    var inOrder = toD(x['qty']);
    if (orderId == null) {
      updateStock(x['id'] as String, {'pstatus': to, if (act != null) ...sign});
    } else {
      final o = await order(orderId);
      orderNoS = o == null ? null : orderNo(o);
      customer = o?['customerName'] as String?;
      final v = <String, dynamic>{'pstatus': to, if (act != null) ...sign};
      if (to == 'stock' && qty != null && qty > inOrder + 0.0001) {
        // купили больше, чем нужно в наряд: остаток — на склад сразу
        addStock({
          'description': x['description'],
          'qty': qty - inOrder,
          'buyPrice': x['buyPrice'],
          'pstatus': 'stock',
          'fromOrder': orderNoS,
          ...sign,
        });
        v['orderQty'] = null;
      }
      updateLine(orderId, x['id'] as String, v, recalc: false);
    }
    if (act == null) return;
    logPurchase(
      act: act,
      description: '${x['description'] ?? ''}',
      qty: qty ?? (orderId == null ? toD(x['qty']) : orderQty(x)),
      orderId: orderId,
      orderNo: orderNoS,
      customerName: customer,
      inOrder: orderId == null ? null : inOrder,
      supplier: supplier,
    );
        });

  /// Покупка впрок — сразу на склад, без наряда.
  static String buyToStock(String description, double qty, {String? supplier, String? comment}) => atomicSync(() {

    final id = addStock({
      'description': description.trim(),
      'qty': qty,
      'pstatus': 'stock',
      'comment': comment,
      'pBy': whoName,
      'pAct': 'bought',
      'pAt': nowIso(),
    });
    logPurchase(act: 'bought', description: description.trim(), qty: qty, supplier: supplier);
    return id;
        });

  /// Списать со склада (брак, потеря…) — тоже в журнал.
  static void writeOff(Rec item, double qty, String reason) => atomicSync(() {

    final have = toD(item['qty']);
    if (have - qty <= 0.0001) {
      deleteStock(item['id'] as String);
    } else {
      updateStock(item['id'] as String, {'qty': have - qty});
    }
    logPurchase(act: 'writeoff', description: '${item['description']}', qty: qty, note: reason);
        });

  /// Брак или потеря материала, который уже лежит под нарядом (ещё не установлен).
  /// [reorder] — нужна замена: строка снова «Заказать», снабженец купит новый.
  static Future<void> writeOffLine(String orderId, Rec line, double qty, String reason, {bool reorder = true}) => atomic(() async {

    final o = await order(orderId);
    final have = toD(line['qty']);
    final lid = line['id'] as String;
    if (reorder) {
      updateLine(orderId, lid, {'pstatus': 'order', 'pBy': whoName, 'pAct': 'writeoff', 'pAt': nowIso()}, recalc: false);
    } else if (have - qty <= 0.0001) {
      deleteLine(orderId, lid);
    } else {
      updateLine(orderId, lid, {'qty': have - qty});
    }
    logPurchase(
      act: 'writeoff',
      description: '${line['description']}',
      qty: qty,
      orderId: orderId,
      orderNo: o == null ? null : orderNo(o),
      customerName: o?['customerName'] as String?,
      note: '$reason${reorder ? ' · нужна замена' : ''}',
    );
        });

  static String logPurchase({
    required String act,
    required String description,
    required double qty,
    String? orderId,
    String? orderNo,
    String? customerName,
    double? inOrder,
    String? supplier,
    String? note,
  }) =>
      _create(col('purchases'), {
        'date': nowIso(),
        'act': act,
        'by': currentUser,
        'byName': whoName,
        'description': description,
        'qty': qty,
        'inOrder': inOrder,
        'orderId': orderId,
        'orderNo': orderNo,
        'customerName': customerName,
        'supplier': supplier,
        'amount': null,
        'note': note,
      });

  static Future<List<Rec>> purchases() async => _sortBy(await _list(col('purchases')), 'date', desc: true);
  static void updatePurchase(String id, Map<String, dynamic> v) => _upd(col('purchases').doc(id), v);
  static void deletePurchase(String id) => _softDelete(col('purchases').doc(id));

  static Future<List<Rec>> suppliers() async => _sortBy(await _list(col('suppliers')), 'name');
  static String addSupplier(Map<String, dynamic> v) => _create(col('suppliers'), {'name': '', 'phone': null, 'note': null, ...v});
  static void updateSupplier(String id, Map<String, dynamic> v) => _upd(col('suppliers').doc(id), v);
  static void deleteSupplier(String id) => _softDelete(col('suppliers').doc(id));

  /// Все неустановленные материалы: из открытых нарядов и со склада.
  static Future<List<Rec>> partsOverview() async {
    final out = <Rec>[];
    for (final o in await _list(col('orders').where('status', isEqualTo: 'open'))) {
      for (final l in await lines(o['id'] as String)) {
        if (l['kind'] != 'part' || l['done'] == true) continue;
        out.add({
          ...l,
          'orderId': o['id'],
          'orderNo': orderNo(o),
          'orderTitle': orderTitle(o),
          'customerName': o['customerName'],
        });
      }
    }
    for (final x in await stock()) {
      out.add({...x, 'orderId': null, 'orderNo': null, 'customerName': null});
    }
    return out;
  }

  // ───────── прайс ─────────
  static String _priceId(String kind, String desc) =>
      '$kind-${base64Url.encode(utf8.encode(_norm(desc))).replaceAll('=', '')}';

  static Future<Rec?> lookupPrice(String kind, String desc) async {
    final id = _priceId(kind, desc);
    if (id.length > 1400) return null;
    return _getRef(col('prices').doc(id));
  }

  /// Прайс: для материалов — цена и закупка, для работ — типовые норма-часы.
  static void savePrice(String kind, String desc, double? price, {num? buy, double? hours}) {
    final id = _priceId(kind, desc);
    if (id.length > 1400 || desc.trim().isEmpty) return;
    _fire(col('prices').doc(id).set({
      'kind': kind,
      'description': _norm(desc),
      if (price != null) 'price': price,
      if (buy != null) 'buyPrice': buy,
      if (hours != null) 'hours': hours,
      'uses': FieldValue.increment(1),
      'lastUsed': nowIso(),
      'deleted': false,
    }, SetOptions(merge: true)));
  }

  static Future<List<Rec>> prices() async {
    final l = await _list(col('prices'));
    l.sort((a, b) => ((b['uses'] as num?) ?? 0).compareTo((a['uses'] as num?) ?? 0));
    return l;
  }

  static void deletePrice(String id) => _softDelete(col('prices').doc(id));

  // ───────── календарь ─────────
  /// Машины события ТО (старые записи хранили одну машину в equipmentId).
  static List<String> eventEq(Rec ev) {
    final l = List<String>.from(ev['equipmentIds'] as List? ?? []);
    if (l.isEmpty && ev['equipmentId'] != null) l.add(ev['equipmentId'] as String);
    return l;
  }

  static Future<List<Rec>> calendar({bool onlyPlanned = true}) async {
    Query<Map<String, dynamic>> q = col('calendar');
    if (onlyPlanned) q = q.where('status', isEqualTo: 'planned');
    final l = _sortBy(await _list(q), 'date');
    for (final e in l) {
      final ob = await object(e['objectId'] as String?);
      e['objectName'] = ob?['name'];
      e['customerId'] ??= ob?['customerId'];
      final names = <String>[];
      for (final id in eventEq(e)) {
        final x = await _getRef(col('equipment').doc(id));
        if (x != null) names.add(x['name'] as String);
      }
      e['equipmentName'] = names.isEmpty ? null : names.join(', ');
      e['customerName'] = (await customer(e['customerId'] as String?))?['name'];
    }
    return l;
  }

  static String addEvent(String date, String title,
          {String? objectId, String? equipmentId, String? customerId, List<String>? equipmentIds}) =>
      _create(col('calendar'), {
        'date': date,
        'title': title,
        'objectId': objectId,
        'customerId': customerId,
        'equipmentId': equipmentId ?? ((equipmentIds?.isNotEmpty ?? false) ? equipmentIds!.first : null),
        'equipmentIds': equipmentIds ?? [if (equipmentId != null) equipmentId],
        'status': 'planned',
        'orderId': null,
      });

  static void updateEvent(String id, Map<String, dynamic> v) => _upd(col('calendar').doc(id), v);

  static void deleteEvent(String id) => _softDelete(col('calendar').doc(id));

  /// ТО для Главной: просроченные и запланированные до конца следующего месяца.
  static Future<List<Rec>> toUpcoming() async {
    final n = DateTime.now();
    final till = isoDate(DateTime(n.year, n.month + 2, 0));
    return (await calendar()).where((e) => (e['date'] as String).compareTo(till) <= 0).toList();
  }

  static Future<List<Rec>> eventsToday() async =>
      (await calendar()).where((e) => (e['date'] as String).compareTo(today()) <= 0).toList();

  // ───────── ТО: график, объединение, перенос ─────────
  static String toTitle(List<String> names) => 'ТО: ${names.join(', ')}';

  static String isoDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  /// Запланированные ТО заказчика (кроме привязанных к наряду orderId), по дате.
  static Future<List<Rec>> plannedTo(String customerId, {String? exceptOrder}) async {
    final out = <Rec>[];
    for (final e in await calendar()) {
      if (e['customerId'] != customerId) continue;
      if (exceptOrder != null && e['orderId'] == exceptOrder) continue;
      out.add(e);
    }
    return out;
  }

  /// Записать события ТО с новым составом машин: пустое — удалить.
  static Future<void> _setEventEq(Rec ev, List<String> ids) async {
    final evId = ev['id'] as String;
    if (ids.isEmpty) {
      deleteEvent(evId);
      return;
    }
    final names = <String>[];
    for (final i in ids) {
      final x = await _getRef(col('equipment').doc(i));
      if (x != null) names.add(x['name'] as String);
    }
    updateEvent(evId, {'equipmentIds': ids, 'equipmentId': ids.first, 'title': toTitle(names)});
    ev['equipmentIds'] = ids;
  }

  /// Убрать машину из всех её запланированных ТО (кроме событий наряда exceptOrder).
  static Future<void> _detachEq(String eqId, {String? exceptOrder, String? keepEvent}) async {
    for (final ev in await _list(col('calendar').where('status', isEqualTo: 'planned'))) {
      if (ev['id'] == keepEvent) continue;
      if (exceptOrder != null && ev['orderId'] == exceptOrder) continue;
      final ids = eventEq(ev);
      if (!ids.contains(eqId)) continue;
      await _setEventEq(ev, ids.where((x) => x != eqId).toList());
    }
  }

  /// Снять машину со всех запланированных ТО.
  static Future<void> unscheduleEq(String eqId) async {
    await _detachEq(eqId);
    updateEquipment(eqId, {'nextTo': null});
  }

  /// Назначить ТО машинам: в существующее событие joinEventId или новым событием на date.
  /// Возвращает id события.
  static Future<String> scheduleTo(List<String> eqIds, {String? date, String? joinEventId, String? exceptOrder}) async {
    if (eqIds.isEmpty) throw ArgumentError('нет машин');
    for (final e in eqIds) {
      await _detachEq(e, exceptOrder: exceptOrder, keepEvent: joinEventId);
    }
    if (joinEventId != null) {
      final ev = await _getRef(col('calendar').doc(joinEventId));
      if (ev != null) {
        final ids = {...eventEq(ev), ...eqIds}.toList();
        await _setEventEq(ev, ids);
        for (final e in eqIds) {
          updateEquipment(e, {'nextTo': ev['date']});
        }
        return joinEventId;
      }
    }
    final d = date ?? today();
    final recs = <Rec>[];
    for (final e in eqIds) {
      final x = await _getRef(col('equipment').doc(e));
      if (x != null) recs.add(x);
    }
    final first = recs.isEmpty ? null : recs.first;
    final id = addEvent(d, toTitle([for (final r in recs) r['name'] as String]),
        objectId: first?['objectId'] as String?, customerId: first?['customerId'] as String?, equipmentIds: eqIds);
    for (final e in eqIds) {
      updateEquipment(e, {'nextTo': d});
    }
    return id;
  }

  /// Перенести ТО на другую дату — вместе с «Следующим ТО» машин.
  static Future<void> moveEvent(String evId, String date) async {
    final ev = await _getRef(col('calendar').doc(evId));
    if (ev == null) return;
    updateEvent(evId, {'date': date});
    for (final e in eventEq(ev)) {
      updateEquipment(e, {'nextTo': date});
    }
  }

  /// Перенести машины события from в событие into, from удалить.
  static Future<void> mergeEvents(String fromId, String intoId) async {
    final from = await _getRef(col('calendar').doc(fromId));
    final into = await _getRef(col('calendar').doc(intoId));
    if (from == null || into == null) return;
    await _setEventEq(into, {...eventEq(into), ...eventEq(from)}.toList());
    for (final e in eventEq(from)) {
      updateEquipment(e, {'nextTo': into['date']});
    }
    deleteEvent(fromId);
  }

  /// Пропустить ТО: событие — «пропущено», следующее — по графику от его даты.
  static Future<void> skipEvent(String evId) async {
    final ev = await _getRef(col('calendar').doc(evId));
    if (ev == null) return;
    updateEvent(evId, {'status': 'skipped'});
    final base = DateTime.tryParse(ev['date'] as String) ?? DateTime.now();
    final byDate = <String, List<String>>{};
    for (final e in eventEq(ev)) {
      final x = await _getRef(col('equipment').doc(e));
      final m = x?['toMonths'] as int?;
      if (m == null || m <= 0) {
        updateEquipment(e, {'nextTo': null});
        continue;
      }
      byDate.putIfAbsent(isoDate(addMonths(base, m)), () => []).add(e);
    }
    for (final g in byDate.entries) {
      await _newToEvent(g.key, g.value);
    }
  }

  /// Новое событие ТО без пересмотра других (для массовой перепланировки).
  static Future<String> _newToEvent(String date, List<String> eqIds) async {
    final recs = <Rec>[];
    for (final e in eqIds) {
      final x = await _getRef(col('equipment').doc(e));
      if (x != null) recs.add(x);
    }
    final first = recs.isEmpty ? null : recs.first;
    final id = addEvent(date, toTitle([for (final r in recs) r['name'] as String]),
        objectId: first?['objectId'] as String?, customerId: first?['customerId'] as String?, equipmentIds: eqIds);
    for (final e in eqIds) {
      updateEquipment(e, {'nextTo': date});
    }
    return id;
  }

  /// Удалить ТО и снять машины eqIds с регулярного ТО. Остальные машины остаются в событии.
  static Future<void> stopTo(String evId, List<String> eqIds) async {
    final ev = await _getRef(col('calendar').doc(evId));
    if (ev == null) return;
    for (final e in eqIds) {
      updateEquipment(e, {'toMonths': null, 'nextTo': null});
    }
    await _setEventEq(ev, eventEq(ev).where((x) => !eqIds.contains(x)).toList());
  }

  /// ТО заказчика, которые стоит сделать в этот визит: просроченные и в ближайшие days дней, без наряда.
  static Future<List<Rec>> dueToFor(String customerId, {int days = 30}) async {
    final limit = isoDate(DateTime.now().add(Duration(days: days)));
    return [
      for (final e in await plannedTo(customerId))
        if (e['orderId'] == null && (e['date'] as String).compareTo(limit) <= 0) e
    ];
  }

  /// Привязать ТО к наряду: машины — в наряд, события — к наряду (закроются вместе с ним).
  static Future<void> attachEventsToOrder(String orderId, List<Rec> events) async {
    final o = await order(orderId);
    if (o == null) return;
    final ids = {...List<String>.from(o['equipmentIds'] as List? ?? [])};
    for (final ev in events) {
      ids.addAll(eventEq(ev));
      updateEvent(ev['id'] as String, {'orderId': orderId});
    }
    await setOrderEquipment(orderId, ids.toList());
  }

  // ───────── переводы для документов ─────────
  static String _trId(String lang, String src) => '$lang-${base64Url.encode(utf8.encode(src)).replaceAll('=', '')}';

  static Future<Map<String, String>> translations(String lang, List<String> src) async {
    final out = <String, String>{};
    for (final s in src.toSet()) {
      final id = _trId(lang, s);
      if (id.length > 1400) continue;
      final d = await _getRef(col('translations').doc(id));
      if (d != null) out[s] = d['text'] as String;
    }
    return out;
  }

  static void saveTranslation(String src, String lang, String text) {
    final id = _trId(lang, src);
    if (id.length > 1400) return;
    _fire(col('translations').doc(id).set({'src': src, 'lang': lang, 'text': text, 'deleted': false}));
  }
}

/// Пачка записей одной составной операции.
class _Pack {
  final WriteBatch b;
  bool done = false;
  final recalc = <String>{}; // наряды, чьи итоги пересчитать после записи пачки
  _Pack(this.b);
}
