// Сверка для бухгалтерии (версия для ПК): счета, взаиморасчёты, журнал.
// Только чтение и расчёт — ничего в базе не меняет.
import 'repo.dart';

/// Важность замечания: bad — похоже на ошибку или лишний документ, warn — проверить, info — к сведению.
enum Sev { bad, warn, info }

class Issue {
  final Sev sev;
  final String text;
  const Issue(this.sev, this.text);
}

bool alive(Rec? r) => r != null && r['deleted'] != true;

String _day(String? iso) => (iso == null || iso.length < 10) ? '' : iso.substring(0, 10);

/// Вся база одним снимком, включая удалённые записи.
class AccData {
  final List<Rec> invoices;
  final Map<String, Rec> orders;
  final Map<String, Rec> customers;
  final List<Rec> payments; // все, включая удалённые
  final List<Rec> ledger; // все, включая удалённые
  final Map<String, List<Rec>> lines; // строки открытых и ещё не выставленных закрытых нарядов
  final List<Rec> objects;
  final List<Rec> purchases; // журнал закупок, включая удалённые

  AccData({
    required this.invoices,
    required this.orders,
    required this.customers,
    required this.payments,
    required this.ledger,
    this.lines = const {},
    this.objects = const [],
    this.purchases = const [],
  });

  static Future<AccData> load() async {
    final r = await Future.wait([
      Repo.allDocs('invoices'),
      Repo.allDocs('orders'),
      Repo.allDocs('customers'),
      Repo.allDocs('payments'),
      Repo.allDocs('ledger'),
      Repo.allDocs('objects'),
    ]);
    final orders = {for (final o in r[1]) o['id'] as String: o};
    final finalInv = <String>{
      for (final i in r[0])
        if (alive(i) && i['kind'] != 'interim' && i['kind'] != 'advance')
          for (final oid in List<String>.from(i['orderIds'] as List? ?? [])) oid
    };
    final need = orders.values
        .where((o) => alive(o) && (o['status'] == 'open' || !finalInv.contains(o['id'])))
        .map((o) => o['id'] as String);
    return AccData(
      invoices: r[0],
      orders: orders,
      customers: {for (final c in r[2]) c['id'] as String: c},
      payments: r[3],
      ledger: r[4],
      objects: r[5],
      lines: await Repo.linesOf(need),
      purchases: await Repo.allDocs('purchases').catchError((_) => <Rec>[]),
    );
  }

  /// Оплачено по счёту.
  double paidOn(String invoiceId) => activePayments
      .where((p) => p['invoiceId'] == invoiceId)
      .fold<double>(0, (s, p) => s + toD(p['amount']));

  String customerName(String? id) {
    final c = id == null ? null : customers[id];
    if (c == null) return id == null ? '— без заказчика —' : '— нет в базе —';
    return '${c['name'] ?? ''}${alive(c) ? '' : ' (удалён)'}';
  }

  String orderLabel(String id) {
    final o = orders[id];
    return o == null ? '?' : orderNo(o);
  }

  List<Rec> get activeInvoices => invoices.where(alive).toList();
  List<Rec> get activePayments => payments.where(alive).toList();
  List<Rec> get activeLedger => ledger.where(alive).toList();
}

/// Счёт после проверки.
class InvAudit {
  final Rec inv;
  final double total;
  final double paid;
  final List<Issue> issues;
  InvAudit(this.inv, this.total, this.paid, this.issues);

  String get id => inv['id'] as String;
  bool get deleted => !alive(inv);
  List<String> get orderIds => List<String>.from(inv['orderIds'] as List? ?? []);
  Sev? get worst => issues.isEmpty
      ? null
      : issues.map((i) => i.sev).reduce((a, b) => a.index < b.index ? a : b);
  bool get hasProblems => issues.any((i) => i.sev != Sev.info);
}

/// Проверка всех счетов. Возвращает и удалённые (без замечаний) — для восстановления.
List<InvAudit> auditInvoices(AccData d) {
  final act = d.activeInvoices;
  final paidBy = <String, double>{};
  for (final p in d.activePayments) {
    final iid = p['invoiceId'] as String?;
    if (iid != null) paidBy[iid] = (paidBy[iid] ?? 0) + toD(p['amount']);
  }
  final issues = {for (final i in d.invoices) i['id'] as String: <Issue>[]};
  final totals = {for (final i in d.invoices) i['id'] as String: Repo.invoiceTotal(i)};

  // дубли: тот же заказчик, те же наряды, та же сумма (у произвольного — те же строки и день)
  String key(Rec i) {
    final ids = List<String>.from(i['orderIds'] as List? ?? [])..sort();
    final t = totals[i['id']]!.toStringAsFixed(2);
    final extra = ids.isEmpty
        ? '${Repo.invLines(i).map((l) => '${l['description']}').join(';')}|${_day(i['date'] as String?)}'
        : ids.join(',');
    return '${i['customerId']}|$t|$extra';
  }

  final groups = <String, List<Rec>>{};
  for (final i in act) {
    groups.putIfAbsent(key(i), () => []).add(i);
  }
  final dupOf = <String, String>{}; // лишний → основной
  for (final g in groups.values.where((g) => g.length > 1)) {
    // основным считаем счёт с оплатой, иначе самый ранний
    g.sort((a, b) {
      final pa = (paidBy[a['id']] ?? 0) > 0 ? 0 : 1, pb = (paidBy[b['id']] ?? 0) > 0 ? 0 : 1;
      if (pa != pb) return pa - pb;
      return '${a['createdAt'] ?? a['date'] ?? ''}'.compareTo('${b['createdAt'] ?? b['date'] ?? ''}');
    });
    final main = g.first;
    for (final x in g.skip(1)) {
      dupOf[x['id'] as String] = main['id'] as String;
      issues[x['id']]!.add(Issue(Sev.bad, 'Дубль счёта № ${invoiceNo(main)} — похоже, лишний'));
    }
    issues[main['id']]!.add(Issue(Sev.warn,
        'Есть дубли: ${g.skip(1).map(invoiceNo).join(', ')}'));
  }

  // наряд в нескольких счетах
  final byOrder = <String, List<Rec>>{};
  for (final i in act.where((i) => i['kind'] != 'interim')) {
    for (final oid in List<String>.from(i['orderIds'] as List? ?? [])) {
      byOrder.putIfAbsent(oid, () => []).add(i);
    }
  }
  for (final e in byOrder.entries.where((e) => e.value.length > 1)) {
    for (final i in e.value) {
      final others = e.value.where((x) => x['id'] != i['id']).toList();
      // пары «дубль — основной» уже отмечены выше
      final iid = i['id'] as String;
      final onlyDups = others.every((x) => dupOf[iid] == x['id'] || dupOf[x['id']] == iid);
      if (onlyDups) continue;
      issues[iid]!.add(Issue(Sev.bad,
          'Наряд ${d.orderLabel(e.key)} также в счёте ${others.map(invoiceNo).join(', ')}'));
    }
  }

  final orderInInvoices = <String, double>{};
  for (final i in act) {
    for (final x in Repo.invLines(i)) {
      final oid = x['orderId'] as String?;
      if (oid != null) orderInInvoices[oid] = (orderInInvoices[oid] ?? 0) + lineSum(x);
    }
  }
  // зачёт аванса больше полученного
  final offsetBy = <String, double>{};
  for (final i in act) {
    for (final x in Repo.invLines(i).where((x) => x['kind'] == 'offset')) {
      final a = x['advanceId'] as String?;
      if (a != null) offsetBy[a] = (offsetBy[a] ?? 0) - lineSum(x);
    }
  }
  for (final i in act.where((i) => i['kind'] == 'advance')) {
    final used = offsetBy[i['id']] ?? 0, got = paidBy[i['id']] ?? 0;
    if (used > got + 0.005) {
      issues[i['id']]!.add(Issue(Sev.warn, 'Зачтено ${money(used)}, а получено по авансу ${money(got)}'));
    }
  }

  for (final i in act) {
    final id = i['id'] as String;
    final l = issues[id]!;
    final ids = List<String>.from(i['orderIds'] as List? ?? []);
    final lines = Repo.invLines(i);
    final total = totals[id]!;
    final paid = paidBy[id] ?? 0;
    final cid = i['customerId'] as String?;

    if (cid == null) {
      l.add(const Issue(Sev.bad, 'Счёт без заказчика'));
    } else if (!alive(d.customers[cid])) {
      l.add(Issue(Sev.bad, 'Заказчик ${d.customers[cid] == null ? 'не найден' : 'удалён'}'));
    }
    if (ids.isEmpty && lines.isEmpty) {
      l.add(const Issue(Sev.bad, 'Пустой счёт: нет нарядов и строк'));
    } else if (total.abs() < 0.005 && !lines.any((x) => x['kind'] == 'offset')) {
      l.add(const Issue(Sev.bad, 'Сумма счёта 0'));
    }
    for (final oid in ids) {
      final o = d.orders[oid];
      if (o == null) {
        l.add(const Issue(Sev.bad, 'Наряд из счёта не найден в базе'));
        continue;
      }
      if (!alive(o)) {
        l.add(Issue(Sev.bad, 'Наряд ${orderNo(o)} удалён, а в счёте остался'));
        continue;
      }
      if (o['customerId'] != cid) {
        l.add(Issue(Sev.warn, 'Наряд ${orderNo(o)} другого заказчика: ${d.customerName(o['customerId'] as String?)}'));
      }
      if (o['status'] == 'closed') {
        // строки наряда во всех действующих счетах (промежуточные + итоговый)
        final inInv = orderInInvoices[oid] ?? 0;
        final ot = toD(o['total']);
        if ((inInv - ot).abs() > 0.009) {
          l.add(Issue(Sev.warn, 'Наряд ${orderNo(o)}: в счетах ${money(inInv)}, в наряде ${money(ot)}'));
        }
      } else if (i['kind'] != 'interim') {
        l.add(Issue(Sev.info, 'Наряд ${orderNo(o)} ещё открыт'));
      }
    }
    if (paid > total + 0.005) {
      l.add(Issue(Sev.warn, 'Оплачено больше суммы: ${money(paid)} из ${money(total)}'));
    }
    if (i['number'] == null) l.add(const Issue(Sev.info, 'Номер ещё не присвоен (не было связи)'));
  }

  final out = [
    for (final i in d.invoices) InvAudit(i, totals[i['id']]!, paidBy[i['id']] ?? 0, issues[i['id']]!)
  ];
  out.sort((a, b) => '${b.inv['date'] ?? ''}'.compareTo('${a.inv['date'] ?? ''}'));
  return out;
}

/// Взаиморасчёты с одним заказчиком.
class CustAudit {
  final String customerId;
  final String name;
  final bool deleted;
  final double charged; // начислено по нарядам
  final double paid; // поступления
  final double balance; // по лицевому счёту (плюс — аванс, минус — долг)
  final double limit;
  final double invoiced; // выставлено счетов
  final double invoicePaid; // оплачено по счетам
  final List<Issue> issues;
  CustAudit(this.customerId, this.name, this.deleted, this.charged, this.paid, this.balance, this.limit,
      this.invoiced, this.invoicePaid, this.issues);
  bool get hasProblems => issues.any((i) => i.sev != Sev.info);
  Sev? get worst => issues.isEmpty
      ? null
      : issues.map((i) => i.sev).reduce((a, b) => a.index < b.index ? a : b);
}

List<CustAudit> auditCustomers(AccData d) {
  final led = d.activeLedger;
  final pays = d.activePayments;
  final ids = <String>{
    ...d.customers.values.where(alive).map((c) => c['id'] as String),
    for (final x in led)
      if (x['customerId'] != null) x['customerId'] as String,
  };
  final paymentIds = {for (final p in pays) p['id'] as String};
  final ledgerPaymentIds = {
    for (final x in led)
      if (x['kind'] == 'payment' && x['paymentId'] != null) x['paymentId'] as String
  };
  final invById = {for (final i in d.invoices) i['id'] as String: i};

  final out = <CustAudit>[];
  for (final cid in ids) {
    final c = d.customers[cid];
    final my = led.where((x) => x['customerId'] == cid).toList();
    final issues = <Issue>[];
    double charged = 0, paid = 0, bal = 0;
    final chargesByOrder = <String, List<Rec>>{};
    for (final x in my) {
      final a = toD(x['amount']);
      bal += a;
      if (x['kind'] == 'charge') {
        charged -= a;
        final oid = x['orderId'] as String?;
        if (oid != null) chargesByOrder.putIfAbsent(oid, () => []).add(x);
      } else if (x['kind'] == 'payment') {
        paid += a;
        final pid = x['paymentId'] as String?;
        if (pid != null && !paymentIds.contains(pid)) {
          issues.add(Issue(Sev.warn, 'Движение «${x['note'] ?? 'поступление'}» ${fmtDate(x['date'] as String?)}: '
              'самого поступления нет в базе'));
        }
      }
    }
    for (final e in chargesByOrder.entries) {
      final o = d.orders[e.key];
      final no = o == null ? '?' : orderNo(o);
      final finals = e.value.where((x) => x['invoiceId'] == null).length;
      if (finals > 1) {
        issues.add(Issue(Sev.bad, 'Двойное начисление по наряду $no: $finals раза'));
      }
      if (o == null || !alive(o)) {
        issues.add(Issue(Sev.bad, 'Начисление по удалённому наряду $no'));
      } else if (o['status'] != 'closed') {
        if (finals > 0) issues.add(Issue(Sev.bad, 'Начисление по открытому наряду $no'));
      } else {
        final sum = e.value.fold<double>(0, (s, x) => s - toD(x['amount']));
        final ot = toD(o['total']);
        if ((sum - ot).abs() > 0.009) {
          issues.add(Issue(Sev.warn, 'Наряд $no: начислено ${money(sum)}, сумма наряда ${money(ot)}'));
        }
      }
    }
    for (final o in d.orders.values) {
      if (!alive(o) || o['customerId'] != cid || o['status'] != 'closed') continue;
      if (toD(o['total']) > 0 && !chargesByOrder.containsKey(o['id'])) {
        issues.add(Issue(Sev.warn, 'Наряд ${orderNo(o)} закрыт, но не начислен'));
      }
    }
    for (final p in pays.where((p) => p['customerId'] == cid)) {
      if (p['method'] == 'cash') {
        issues.add(Issue(Sev.warn, 'Поступление наличными ${money(toD(p['amount']))} от ${fmtDate(p['date'] as String?)}'
            ' — ИП принимает только безнал, проверьте'));
      }
      if (!ledgerPaymentIds.contains(p['id'])) {
        issues.add(Issue(Sev.warn, 'Поступление ${money(toD(p['amount']))} от ${fmtDate(p['date'] as String?)} '
            'не попало в движение по счёту'));
      }
      final iid = p['invoiceId'] as String?;
      if (iid != null && !alive(invById[iid])) {
        final inv = invById[iid];
        issues.add(Issue(Sev.warn, 'Поступление ${money(toD(p['amount']))} по '
            '${inv == null ? 'несуществующему' : 'удалённому'} счёту${inv == null ? '' : ' № ${invoiceNo(inv)}'}'));
      }
    }
    if (c == null) {
      issues.add(const Issue(Sev.bad, 'Заказчика нет в базе, а движения есть'));
    } else if (!alive(c) && my.isNotEmpty) {
      issues.add(const Issue(Sev.warn, 'Заказчик удалён, а движения остались'));
    }
    final limit = toD(c?['creditLimit']);
    if (bal < -limit - 0.005) issues.add(Issue(Sev.info, 'Долг сверх лимита ${money(limit)}'));

    double invoiced = 0, invPaid = 0;
    for (final i in d.activeInvoices.where((i) => i['customerId'] == cid)) {
      invoiced += Repo.invoiceTotal(i);
    }
    for (final p in pays.where((p) => p['customerId'] == cid && p['invoiceId'] != null)) {
      if (alive(invById[p['invoiceId']])) invPaid += toD(p['amount']);
    }
    out.add(CustAudit(cid, c == null ? '— нет в базе —' : '${c['name'] ?? ''}', !alive(c), charged, paid, bal,
        limit, invoiced, invPaid, issues));
  }
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

/// Документы за месяц (для журнала и выгрузки).
class MonthDocs {
  final List<Rec> orders; // закрытые в этом месяце
  final List<Rec> invoices; // выставленные в этом месяце
  final List<Rec> payments; // поступившие в этом месяце
  MonthDocs(this.orders, this.invoices, this.payments);
}

MonthDocs monthDocs(AccData d, int year, int month) {
  final p = '$year-${month.toString().padLeft(2, '0')}';
  bool inM(Object? iso) => iso is String && iso.startsWith(p);
  int byDate(Rec a, Rec b, String f) => '${a[f] ?? ''}'.compareTo('${b[f] ?? ''}');
  return MonthDocs(
    d.orders.values.where((o) => alive(o) && o['status'] == 'closed' && inM(o['closedAt'])).toList()
      ..sort((a, b) => byDate(a, b, 'closedAt')),
    d.activeInvoices.where((i) => inM(i['date'])).toList()..sort((a, b) => byDate(a, b, 'date')),
    d.activePayments.where((x) => inM(x['date'])).toList()..sort((a, b) => byDate(a, b, 'date')),
  );
}

String payMethodName(String? m) => switch (m) { 'cash' => 'Наличные', 'bank' => 'Безнал', _ => m ?? '' };


// ───────── в работе, к выставлению, авансы ─────────

/// Аванс по наряду: счёт, получено, уже зачтено, осталось зачесть.
class AdvanceInfo {
  final Rec inv;
  final double amount, paid, used;
  AdvanceInfo(this.inv, this.amount, this.paid, this.used);
  double get available => paid - used > 0.004 ? paid - used : 0;
}

List<AdvanceInfo> advancesFor(AccData d, String orderId) {
  final act = d.activeInvoices;
  final used = <String, double>{};
  for (final i in act) {
    for (final x in Repo.invLines(i).where((x) => x['kind'] == 'offset')) {
      final a = x['advanceId'] as String?;
      if (a != null) used[a] = (used[a] ?? 0) - lineSum(x);
    }
  }
  return [
    for (final i in act.where((i) => i['kind'] == 'advance' && i['advanceFor'] == orderId))
      AdvanceInfo(i, Repo.invoiceTotal(i), d.paidOn(i['id'] as String), used[i['id']] ?? 0)
  ];
}

/// Открытый наряд глазами бухгалтера.
class WorkInfo {
  final Rec order;
  final List<Rec> lines;
  final List<AdvanceInfo> advances;
  WorkInfo(this.order, this.lines, this.advances);

  String get id => order['id'] as String;
  double get approved => toD(order['approvedTotal']);
  double get linesSum => lines.fold<double>(0, (s, l) => s + lineSum(l));
  List<Rec> get doneFree => lines.where((l) => l['done'] == true && l['invoiceId'] == null).toList();
  double get doneFreeSum => doneFree.fold<double>(0, (s, l) => s + lineSum(l));
  double get invoicedSum =>
      lines.where((l) => l['invoiceId'] != null).fold<double>(0, (s, l) => s + lineSum(l));
  /// материалы, которые ещё надо купить (по цене продажи)
  double get toBuy => lines
      .where((l) => l['kind'] == 'part' && partStatus(l) == 'order' && l['done'] != true)
      .fold<double>(0, (s, l) => s + lineSum(l));
  double get advancePaid => advances.fold<double>(0, (s, a) => s + a.paid);
  int get days {
    final t = DateTime.tryParse('${order['openedAt'] ?? order['createdAt'] ?? ''}');
    return t == null ? 0 : DateTime.now().difference(t).inDays;
  }
}

List<WorkInfo> workOrders(AccData d) {
  final out = [
    for (final o in d.orders.values.where((o) => alive(o) && o['status'] == 'open'))
      WorkInfo(o, d.lines[o['id']] ?? const [], advancesFor(d, o['id'] as String))
  ];
  out.sort((a, b) => b.days.compareTo(a.days));
  return out;
}

/// Закрытый наряд, по которому ещё нет итогового счёта.
class ToInvoice {
  final Rec order;
  final double total; // сумма наряда
  final double interim; // уже выставлено промежуточными
  final List<AdvanceInfo> advances;
  ToInvoice(this.order, this.total, this.interim, this.advances);
  double get advanceAvail => advances.fold<double>(0, (s, a) => s + a.available);
  double get rest => total - interim;
  double get due => rest - (advanceAvail > rest ? rest : advanceAvail);
}

List<ToInvoice> toInvoice(AccData d) {
  final finalInv = <String>{
    for (final i in d.activeInvoices.where((i) => i['kind'] != 'interim' && i['kind'] != 'advance'))
      for (final oid in List<String>.from(i['orderIds'] as List? ?? [])) oid
  };
  final out = <ToInvoice>[];
  for (final o in d.orders.values) {
    if (!alive(o) || o['status'] != 'closed' || finalInv.contains(o['id'])) continue;
    final ls = d.lines[o['id']] ?? const <Rec>[];
    final interim = ls
        .where((l) => l['done'] == true && l['invoiceId'] != null)
        .fold<double>(0, (s, l) => s + lineSum(l));
    final t = ToInvoice(o, toD(o['total']), interim, advancesFor(d, o['id'] as String));
    if (t.rest.abs() < 0.005 && t.advanceAvail < 0.005) continue; // всё уже выставлено
    out.add(t);
  }
  out.sort((a, b) => '${a.order['closedAt'] ?? ''}'.compareTo('${b.order['closedAt'] ?? ''}'));
  return out;
}

/// Тип счёта для таблиц.
String invoiceKindName(Rec i) => switch (i['kind']) {
      'advance' => 'аванс',
      'interim' => 'промежуточный',
      _ => (i['orderIds'] as List? ?? []).isEmpty ? 'произвольный' : 'итоговый',
    };
