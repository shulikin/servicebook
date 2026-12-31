// Выгрузка в Excel (.xlsx) для бухгалтерии.
import 'package:excel/excel.dart';

import '../audit.dart';
import '../repo.dart';

/// Текст в ячейку. Начинается с = + - @ — Excel/LibreOffice могут принять его за формулу
/// (подставная ссылка, команда). Такой текст пишем с апострофом впереди.
CellValue _t(Object? v) {
  final s = '${v ?? ''}';
  return TextCellValue(RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s);
}
CellValue _n(num v) => DoubleCellValue(double.parse(v.toStringAsFixed(2)));

/// Книга за месяц: наряды, счета, поступления, взаиморасчёты (на сегодня).
List<int> buildMonthXlsx(AccData d, int year, int month) {
  final m = monthDocs(d, year, month);
  final ex = Excel.createExcel();
  final first = ex.getDefaultSheet() ?? 'Sheet1';
  ex.rename(first, 'Наряды');
  final bold = CellStyle(bold: true);

  void head(Sheet s, List<String> h) {
    s.appendRow([for (final x in h) _t(x)]);
    for (var i = 0; i < h.length; i++) {
      s.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: s.maxRows - 1)).cellStyle = bold;
    }
  }

  final so = ex['Наряды'];
  head(so, ['№', 'Закрыт', 'Заказчик', 'Тип', 'Название', 'Сумма, ₾']);
  double t = 0;
  for (final o in m.orders) {
    t += toD(o['total']);
    so.appendRow([
      _t(orderNo(o)),
      _t(fmtDate(o['closedAt'] as String?)),
      _t(d.customerName(o['customerId'] as String?)),
      _t(o['type'] == 'maintenance' ? 'ТО' : 'Ремонт'),
      _t(orderTitle(o)),
      _n(toD(o['total'])),
    ]);
  }
  so.appendRow([_t('Итого'), null, null, null, null, _n(t)]);

  final si = ex['Счета'];
  head(si, ['№', 'Дата', 'Заказчик', 'Наряды', 'Сумма, ₾', 'Оплачено, ₾']);
  final paidBy = <String, double>{};
  for (final p in d.activePayments) {
    final iid = p['invoiceId'] as String?;
    if (iid != null) paidBy[iid] = (paidBy[iid] ?? 0) + toD(p['amount']);
  }
  double ti = 0, tp = 0;
  for (final i in m.invoices) {
    final sum = Repo.invoiceTotal(i), pd = paidBy[i['id']] ?? 0;
    ti += sum;
    tp += pd;
    si.appendRow([
      _t(invoiceNo(i)),
      _t(fmtDate(i['date'] as String?)),
      _t(d.customerName(i['customerId'] as String?)),
      _t([for (final o in List<String>.from(i['orderIds'] as List? ?? [])) d.orderLabel(o)].join(', ')),
      _n(sum),
      _n(pd),
    ]);
  }
  si.appendRow([_t('Итого'), null, null, null, _n(ti), _n(tp)]);

  final sp = ex['Поступления'];
  head(sp, ['Дата', 'Заказчик', 'Способ', 'Счёт', 'Примечание', 'Сумма, ₾']);
  final invById = {for (final i in d.invoices) i['id'] as String: i};
  double tpay = 0;
  for (final p in m.payments) {
    tpay += toD(p['amount']);
    final inv = invById[p['invoiceId']];
    sp.appendRow([
      _t(fmtDate(p['date'] as String?)),
      _t(d.customerName(p['customerId'] as String?)),
      _t(payMethodName(p['method'] as String?)),
      _t(inv == null ? '' : invoiceNo(inv)),
      _t(p['note']),
      _n(toD(p['amount'])),
    ]);
  }
  sp.appendRow([_t('Итого'), null, null, null, null, _n(tpay)]);

  // закупки материалов за месяц: кто, что, куда, сколько заплатили (сумму вписывает бухгалтер)
  final sz = ex['Закупки'];
  head(sz, ['Дата', 'Кто', 'Действие', 'Материал', 'Кол-во', 'Наряд', 'Где купили', 'Сумма, ₾', 'Пометка']);
  final key = '$year-${month.toString().padLeft(2, '0')}';
  double tz = 0;
  for (final x in d.purchases.where((x) => alive(x) && '${x['date'] ?? ''}'.startsWith(key)).toList()
    ..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'))) {
    tz += toD(x['amount']);
    sz.appendRow([
      _t(fmtDate(x['date'] as String?)),
      _t(x['byName']),
      _t(purchaseActNames[x['act']] ?? x['act']),
      _t(x['description']),
      _n(toD(x['qty'])),
      _t(x['orderNo'] ?? 'склад'),
      _t(x['supplier']),
      x['amount'] == null ? null : _n(toD(x['amount'])),
      _t(x['note']),
    ]);
  }
  sz.appendRow([_t('Итого'), null, null, null, null, null, null, _n(tz), null]);

  final sc = ex['Взаиморасчёты'];
  head(sc, ['Заказчик', 'Начислено, ₾', 'Оплачено, ₾', 'Баланс, ₾', 'Лимит, ₾', 'Выставлено счетов, ₾']);
  for (final c in auditCustomers(d)) {
    sc.appendRow([_t(c.name), _n(c.charged), _n(c.paid), _n(c.balance), _n(c.limit), _n(c.invoiced)]);
  }
  return ex.encode() ?? <int>[];
}
