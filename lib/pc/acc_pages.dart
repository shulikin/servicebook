// Разделы бухгалтера: в работе, к выставлению, счета, поступления, расчёты, журнал.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../audit.dart';
import '../pdf_doc.dart';
import '../repo.dart';
import '../widgets.dart';
import 'common.dart';
import 'export.dart';
import 'invoice_tools.dart';
import 'save_file.dart';

typedef Reload = Future<void> Function();

// ───────── в работе ─────────

class WorkPage extends StatefulWidget {
  final AccData data;
  final Reload reload;
  const WorkPage({super.key, required this.data, required this.reload});
  @override
  State<WorkPage> createState() => _WorkPageState();
}

class _WorkPageState extends State<WorkPage> {
  String _q = '';

  Rec? _customer(WorkInfo w) => widget.data.customers[w.order['customerId']];

  Future<void> _advance(WorkInfo w) async {
    final cid = w.order['customerId'] as String?;
    if (cid == null) {
      toast(context, 'В наряде не выбран заказчик');
      return;
    }
    final base = w.approved > 0 ? w.approved : w.linesSum;
    final a = await askMoney(context, 'Авансовый счёт по наряду ${orderNo(w.order)}',
        hint: base > 0
            ? 'Согласовано ${money(base)}: 30% — ${money(base * .3)}, 50% — ${money(base * .5)}.'
                '${w.toBuy > 0 ? ' Материалы к закупке — ${money(w.toBuy)}.' : ''}'
            : null);
    if (a == null || a <= 0) return;
    Repo.createAdvance(cid, w.id, a, orderNo(w.order));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await widget.reload();
    if (mounted) toast(context, 'Авансовый счёт создан — он в разделе «Счета»');
  }

  Future<void> _interim(WorkInfo w) async {
    final cid = w.order['customerId'] as String?;
    final free = w.doneFree;
    if (cid == null || free.isEmpty) {
      toast(context, 'Нет выполненных строк, которые ещё не выставлены');
      return;
    }
    final pick = {for (final l in free) l['id'] as String};
    final useAdv = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final sum = free.where((l) => pick.contains(l['id'])).fold<double>(0, (s, l) => s + lineSum(l));
        var off = 0.0;
        for (final a in w.advances.where((a) => useAdv.contains(a.inv['id']))) {
          off += a.available;
        }
        if (off > sum) off = sum;
        return AlertDialog(
          title: Text('Промежуточный счёт по наряду ${orderNo(w.order)}'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Выполненные строки, которые ещё не выставлены:'),
                for (final l in free)
                  CheckboxListTile(
                    dense: true,
                    value: pick.contains(l['id']),
                    onChanged: (v) => setD(() => v == true ? pick.add(l['id'] as String) : pick.remove(l['id'])),
                    title: Text('${l['description']}'),
                    secondary: Text(money(lineSum(l))),
                  ),
                if (w.advances.any((a) => a.available > 0)) ...[
                  const DlgTitle('Зачесть аванс'),
                  for (final a in w.advances.where((a) => a.available > 0))
                    CheckboxListTile(
                      dense: true,
                      value: useAdv.contains(a.inv['id']),
                      onChanged: (v) =>
                          setD(() => v == true ? useAdv.add(a.inv['id'] as String) : useAdv.remove(a.inv['id'])),
                      title: Text('Аванс № ${invoiceNo(a.inv)}: получено ${money(a.paid)}, свободно ${money(a.available)}'),
                    ),
                ],
                const SizedBox(height: 8),
                Text('Строки ${money(sum)}${off > 0 ? ' − аванс ${money(off)}' : ''} = к оплате ${money(sum - off)}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text('Строки будут помечены «выставлено» — ремонтник не сможет их изменить.'),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            FilledButton(onPressed: pick.isEmpty ? null : () => Navigator.pop(ctx, true), child: const Text('Выставить')),
          ],
        );
      }),
    );
    if (ok != true) return;
    final lines = free.where((l) => pick.contains(l['id'])).toList();
    var left = lines.fold<double>(0, (s, l) => s + lineSum(l));
    final offsets = <Map<String, dynamic>>[];
    for (final a in w.advances.where((a) => useAdv.contains(a.inv['id']))) {
      final x = a.available < left ? a.available : left;
      if (x <= 0.004) continue;
      offsets.add(Repo.offsetLine(a.inv, x));
      left -= x;
    }
    await Repo.createInterim(cid, w.order, lines, offsets: offsets);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await widget.reload();
    if (mounted) toast(context, 'Промежуточный счёт создан');
  }

  Future<void> _contact(String scheme, String? v) async {
    if (v == null || v.trim().isEmpty) return;
    await launchUrl(Uri(scheme: scheme, path: v.trim()));
  }

  void _details(WorkInfo w) {
    final d = widget.data;
    final c = _customer(w);
    String state(Rec l) {
      if (l['invoiceId'] != null) return 'выставлено';
      if (l['done'] == true) return 'выполнено';
      if (l['kind'] == 'part') return partStatusNames[partStatus(l)] ?? '';
      return 'в работе';
    }

    wideDialog<void>(
      context,
      title: 'Наряд № ${orderNo(w.order)} · ${w.days} дн. в работе',
      children: [
        Text('${d.customerName(w.order['customerId'] as String?)} · ${w.order['objectName'] ?? ''}'),
        if (orderTitle(w.order) != null) Text(orderTitle(w.order)!),
        Text('Согласовано ${money(w.approved)} · по строкам ${money(w.linesSum)} · '
            'выполнено и не выставлено ${money(w.doneFreeSum)} · выставлено ${money(w.invoicedSum)}'),
        if (c != null)
          Wrap(spacing: 8, children: [
            if ((c['phone'] as String?)?.isNotEmpty == true)
              ActionChip(
                  avatar: const Icon(Icons.phone, size: 18),
                  label: Text(c['phone'] as String),
                  onPressed: () => _contact('tel', c['phone'] as String?)),
            if ((c['email'] as String?)?.isNotEmpty == true)
              ActionChip(
                  avatar: const Icon(Icons.mail_outline, size: 18),
                  label: Text(c['email'] as String),
                  onPressed: () => _contact('mailto', c['email'] as String?)),
          ]),
        const DlgTitle('Строки наряда'),
        TableBox(
          empty: 'Строк нет',
          columns: const [
            DataColumn(label: Text('Раздел')),
            DataColumn(label: Text('Описание')),
            DataColumn(label: Text('Кол-во'), numeric: true),
            DataColumn(label: Text('Сумма'), numeric: true),
            DataColumn(label: Text('Состояние')),
          ],
          rows: [
            for (final l in w.lines)
              DataRow(cells: [
                DataCell(Text(kindNames[l['kind']] ?? '${l['kind'] ?? ''}')),
                DataCell(wrapCell('${l['description'] ?? ''}', max: 320)),
                DataCell(Text(numStr(toD(l['qty'])))),
                DataCell(moneyText(context, lineSum(l))),
                DataCell(Text(state(l))),
              ]),
          ],
        ),
        const DlgTitle('Авансы'),
        TableBox(
          empty: 'Авансов нет',
          columns: const [
            DataColumn(label: Text('Счёт')),
            DataColumn(label: Text('Сумма'), numeric: true),
            DataColumn(label: Text('Получено'), numeric: true),
            DataColumn(label: Text('Зачтено'), numeric: true),
          ],
          rows: [
            for (final a in w.advances)
              DataRow(cells: [
                DataCell(Text('№ ${invoiceNo(a.inv)} от ${fmtDate(a.inv['date'] as String?)}')),
                DataCell(moneyText(context, a.amount)),
                DataCell(moneyText(context, a.paid)),
                DataCell(moneyText(context, a.used)),
              ]),
          ],
        ),
      ],
      actions: (ctx) => [
        TextButton.icon(
            onPressed: () => downloadPdf(ctx, DocRef('order', w.id), 'WorkOrder_${orderNo(w.order)}'),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Наряд-заказ')),
        TextButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _advance(w);
            },
            icon: const Icon(Icons.savings_outlined),
            label: const Text('Аванс')),
        TextButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _interim(w);
            },
            icon: const Icon(Icons.receipt_outlined),
            label: const Text('Промежуточный счёт')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final all = workOrders(d);
    final list = all
        .where((w) => matches(_q, [orderNo(w.order), d.customerName(w.order['customerId'] as String?), orderTitle(w.order)]))
        .toList();
    final cs = Theme.of(context).colorScheme;
    return ListView(children: [
      PageHead(title: 'В работе', onSearch: (v) => setState(() => _q = v)),
      PageNote('Открытых нарядов: ${all.length} · согласовано на ${money(all.fold<double>(0, (s, w) => s + w.approved))}'
          ' · получено авансов ${money(all.fold<double>(0, (s, w) => s + w.advancePaid))}'
          ' · выполнено и не выставлено ${money(all.fold<double>(0, (s, w) => s + w.doneFreeSum))}'),
      TableBox(
        empty: 'Открытых нарядов нет',
        columns: const [
          DataColumn(label: Text('№')),
          DataColumn(label: Text('Дней'), numeric: true),
          DataColumn(label: Text('Заказчик')),
          DataColumn(label: Text('Название')),
          DataColumn(label: Text('Согласовано'), numeric: true),
          DataColumn(label: Text('Выполнено,\nне выставлено'), numeric: true),
          DataColumn(label: Text('Закупить'), numeric: true),
          DataColumn(label: Text('Аванс\nполучен'), numeric: true),
        ],
        rows: [
          for (final w in list)
            DataRow(onSelectChanged: (_) => _details(w), cells: [
              DataCell(Text(orderNo(w.order), style: const TextStyle(fontWeight: FontWeight.w700))),
              DataCell(Text('${w.days}',
                  style: w.days > 30 ? TextStyle(color: cs.error, fontWeight: FontWeight.w800) : null)),
              DataCell(wrapCell(d.customerName(w.order['customerId'] as String?), max: 220)),
              DataCell(wrapCell(orderTitle(w.order) ?? '', max: 260)),
              DataCell(moneyText(context, w.approved)),
              DataCell(moneyText(context, w.doneFreeSum, bold: w.doneFreeSum > 0)),
              DataCell(moneyText(context, w.toBuy)),
              DataCell(moneyText(context, w.advancePaid)),
            ]),
        ],
      ),
      const SizedBox(height: 24),
    ]);
  }
}

// ───────── к выставлению ─────────

class ToInvoicePage extends StatefulWidget {
  final AccData data;
  final Reload reload;
  const ToInvoicePage({super.key, required this.data, required this.reload});
  @override
  State<ToInvoicePage> createState() => _ToInvoicePageState();
}

class _ToInvoicePageState extends State<ToInvoicePage> {
  Future<void> _issue(ToInvoice t) async {
    final cid = t.order['customerId'] as String?;
    if (cid == null) {
      toast(context, 'В наряде не выбран заказчик');
      return;
    }
    final avail = t.advances.where((a) => a.available > 0).toList();
    if (!await confirm(
        context,
        'Выставить итоговый счёт по наряду ${orderNo(t.order)} '
        '(${widget.data.customerName(cid)})?\n\n'
        'Наряд: ${money(t.total)}'
        '${t.interim > 0 ? '\nУже выставлено промежуточными: ${money(t.interim)}' : ''}'
        '${avail.isEmpty ? '' : '\nЗачесть авансы: ${money(t.advanceAvail)}'}'
        '\nК оплате: ${money(t.due)}')) {
      return;
    }
    var left = t.rest;
    final offsets = <Map<String, dynamic>>[];
    for (final a in avail) {
      final x = a.available < left ? a.available : left;
      if (x <= 0.004) continue;
      offsets.add(Repo.offsetLine(a.inv, x));
      left -= x;
    }
    await Repo.createFinal(cid, t.order['id'] as String, offsets: offsets);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await widget.reload();
    if (mounted) toast(context, 'Счёт создан — он в разделе «Счета»');
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final list = toInvoice(d);
    return ListView(children: [
      const PageHead(title: 'К выставлению'),
      PageNote('Закрытые наряды без итогового счёта: ${list.length} · к оплате '
          '${money(list.fold<double>(0, (s, t) => s + t.due))}'),
      TableBox(
        empty: 'Все закрытые наряды выставлены',
        columns: const [
          DataColumn(label: Text('№')),
          DataColumn(label: Text('Закрыт')),
          DataColumn(label: Text('Заказчик')),
          DataColumn(label: Text('Название')),
          DataColumn(label: Text('Наряд'), numeric: true),
          DataColumn(label: Text('Промежуточные'), numeric: true),
          DataColumn(label: Text('Аванс к зачёту'), numeric: true),
          DataColumn(label: Text('К оплате'), numeric: true),
          DataColumn(label: Text('')),
        ],
        rows: [
          for (final t in list)
            DataRow(cells: [
              DataCell(Text(orderNo(t.order), style: const TextStyle(fontWeight: FontWeight.w700))),
              DataCell(Text(fmtDate(t.order['closedAt'] as String?))),
              DataCell(wrapCell(d.customerName(t.order['customerId'] as String?), max: 220)),
              DataCell(wrapCell(orderTitle(t.order) ?? '', max: 240)),
              DataCell(moneyText(context, t.total)),
              DataCell(moneyText(context, t.interim)),
              DataCell(moneyText(context, t.advanceAvail)),
              DataCell(moneyText(context, t.due, bold: true)),
              DataCell(FilledButton.tonal(onPressed: () => _issue(t), child: const Text('Выставить'))),
            ]),
        ],
      ),
      const SizedBox(height: 24),
    ]);
  }
}

// ───────── счета (сверка и правка) ─────────

class InvoicesPage extends StatefulWidget {
  final AccData data;
  final Reload reload;
  const InvoicesPage({super.key, required this.data, required this.reload});
  @override
  State<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends State<InvoicesPage> {
  String _mode = 'current'; // по умолчанию — счета, по которым нужно действие
  String _q = '';

  Future<void> _newFree() async {
    final d = widget.data;
    final customers = d.customers.values.where(alive).toList()
      ..sort((a, b) => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
    final cid = await pickFrom<String>(context, 'Счёт — заказчик', [
      for (final c in customers) ('${c['name']}', c['id'] as String),
    ]);
    if (cid == null || !mounted) return;
    final desc = await askText(context, 'Назначение', initial: 'Аванс за сервисное обслуживание');
    if (desc == null || desc.trim().isEmpty || !mounted) return;
    final a = await askMoney(context, 'Сумма');
    if (a == null || a <= 0) return;
    Repo.createFree(cid, desc.trim(), a);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await widget.reload();
  }

  /// Очистить корзину: все удалённые счета — навсегда (кроме тех, где ещё что-то привязано).
  Future<void> _purgeAll(List<InvAudit> list) async {
    if (!await confirm(context,
        'Удалить навсегда все счета в корзине (${list.length})? Вернуть их будет нельзя. В «Изменениях» останутся записи.')) {
      return;
    }
    var done = 0;
    final left = <String>[];
    for (final a in list) {
      final err = await Repo.purgeInvoice(a.id);
      if (err == null) {
        done++;
      } else {
        left.add('№ ${invoiceNo(a.inv)}: $err');
      }
    }
    if (mounted) toast(context, 'Удалено навсегда: $done${left.isEmpty ? '' : '. Осталось: ${left.join('; ')}'}');
    await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final all = auditInvoices(d);
    final active = all.where((a) => !a.deleted).toList();
    final problems = active.where((a) => a.hasProblems).toList();
    // текущие: не оплачены полностью или с замечаниями — по ним нужно движение
    final current = active.where((a) => a.paid < a.total - 0.004 || a.hasProblems).toList();
    final paid = active.where((a) => a.paid >= a.total - 0.004 && !a.hasProblems).toList();
    final deleted = all.where((a) => a.deleted).toList();
    final list = (switch (_mode) {
      'current' => current,
      'paid' => paid,
      'problems' => problems,
      'deleted' => deleted,
      _ => active,
    })
        .where((a) => matches(_q, [invoiceNo(a.inv), d.customerName(a.inv['customerId'] as String?)]))
        .toList();
    final cs = Theme.of(context).colorScheme;

    return ListView(children: [
      PageHead(
        title: 'Счета',
        onSearch: (v) => setState(() => _q = v),
        filters: StatusChips<String>(
          selected: _mode,
          onSelected: (v) => setState(() => _mode = v),
          items: [
            StatusChip('current', Icons.schedule, 'Текущие: не оплачены или с замечаниями', current.length,
                fg: const Color(0xFF1565C0), bg: const Color(0x221565C0)),
            StatusChip('paid', Icons.check_circle_outline, 'Оплаченные', paid.length,
                fg: const Color(0xFF2E7D32), bg: const Color(0x222E7D32)),
            StatusChip('problems', Icons.warning_amber_rounded, 'С замечаниями', problems.length,
                fg: sevColor(context, Sev.bad), bg: cs.errorContainer.withValues(alpha: .5)),
            StatusChip('all', Icons.format_list_bulleted, 'Все действующие', active.length),
            StatusChip('deleted', Icons.delete_outline, 'Корзина', deleted.length),
          ],
        ),
        actions: [
          if (_mode == 'deleted' && deleted.isNotEmpty)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: cs.error),
              onPressed: () => _purgeAll(deleted),
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Очистить корзину'),
            ),
          OutlinedButton.icon(onPressed: _newFree, icon: const Icon(Icons.add), label: const Text('Произвольный счёт')),
        ],
      ),
      PageNote('Счетов: ${active.length} на ${money(active.fold<double>(0, (s, a) => s + a.total))}'
          ' · не оплачено ${money(active.fold<double>(0, (s, a) => s + (a.total > a.paid ? a.total - a.paid : 0.0)))}'),
      TableBox(
        empty: _mode == 'problems' ? 'Замечаний нет — счета в порядке' : 'Счетов нет',
        columns: const [
          DataColumn(label: Text('')),
          DataColumn(label: Text('№')),
          DataColumn(label: Text('Дата')),
          DataColumn(label: Text('Тип')),
          DataColumn(label: Text('Заказчик')),
          DataColumn(label: Text('Наряды')),
          DataColumn(label: Text('Сумма'), numeric: true),
          DataColumn(label: Text('Оплачено'), numeric: true),
          DataColumn(label: Text('Замечания')),
        ],
        rows: [
          for (final a in list)
            DataRow(
              onSelectChanged: (_) => showInvoice(context, d, a, widget.reload),
              cells: [
                DataCell(Icon(sevIcon(a.worst), color: sevColor(context, a.worst), size: 20)),
                DataCell(Text(invoiceNo(a.inv), style: const TextStyle(fontWeight: FontWeight.w700))),
                DataCell(Text(fmtDate(a.inv['date'] as String?))),
                DataCell(Text(invoiceKindName(a.inv))),
                DataCell(wrapCell(d.customerName(a.inv['customerId'] as String?), max: 220)),
                DataCell(wrapCell(
                    a.inv['advanceFor'] != null
                        ? d.orderLabel(a.inv['advanceFor'] as String)
                        : a.orderIds.map(d.orderLabel).join(', '),
                    max: 160)),
                DataCell(moneyText(context, a.total)),
                DataCell(moneyText(context, a.paid)),
                DataCell(issuesCell(context, a.issues)),
              ],
            ),
        ],
      ),
      const SizedBox(height: 24),
    ]);
  }
}

// ───────── поступления ─────────

class PaymentsPage extends StatefulWidget {
  final AccData data;
  final Reload reload;
  const PaymentsPage({super.key, required this.data, required this.reload});
  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  String _q = '';

  Future<void> _delete(Rec p) async {
    if (!await confirm(context,
        'Удалить поступление ${money(toD(p['amount']))} от ${fmtDate(p['date'] as String?)}? Баланс заказчика изменится.')) {
      return;
    }
    await Repo.deletePayment(p['id'] as String);
    Repo.logChange('payment', p['id'] as String,
        'Поступление ${money(toD(p['amount']))} от ${fmtDate(p['date'] as String?)} удалено');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final invById = {for (final i in d.invoices) i['id'] as String: i};
    final list = d.activePayments
        .where((p) => matches(_q, [d.customerName(p['customerId'] as String?), '${p['note'] ?? ''}']))
        .toList()
      ..sort((a, b) => '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}'));
    return ListView(children: [
      PageHead(
        title: 'Поступления',
        searchHint: 'Заказчик или примечание',
        onSearch: (v) => setState(() => _q = v),
        actions: [
          FilledButton.icon(
              onPressed: () async {
                if (await paymentDialog(context, d)) await widget.reload();
              },
              icon: const Icon(Icons.add),
              label: const Text('Поступление')),
        ],
      ),
      const PageNote('Все оплаты — безналичные, дата и сумма по выписке банка.'),
      TableBox(
        empty: 'Поступлений нет',
        columns: const [
          DataColumn(label: Text('Дата')),
          DataColumn(label: Text('Заказчик')),
          DataColumn(label: Text('Счёт')),
          DataColumn(label: Text('Примечание')),
          DataColumn(label: Text('Сумма'), numeric: true),
          DataColumn(label: Text('')),
        ],
        rows: [
          for (final p in list)
            DataRow(cells: [
              DataCell(Text(fmtDate(p['date'] as String?))),
              DataCell(wrapCell(d.customerName(p['customerId'] as String?), max: 220)),
              DataCell(Text(invById[p['invoiceId']] == null
                  ? '—'
                  : '№ ${invoiceNo(invById[p['invoiceId']]!)}${alive(invById[p['invoiceId']]) ? '' : ' (удалён)'}')),
              DataCell(wrapCell('${p['note'] ?? ''}${p['method'] == 'cash' ? ' · наличные' : ''}', max: 260)),
              DataCell(moneyText(context, toD(p['amount']))),
              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    tooltip: 'Изменить',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () async {
                      if (await paymentDialog(context, d, payment: p)) await widget.reload();
                    }),
                IconButton(
                    tooltip: 'Подтверждение оплаты (PDF)',
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    onPressed: () => downloadPdf(context, DocRef('receipt', p['id'] as String), 'Payment')),
                IconButton(tooltip: 'Удалить', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(p)),
              ])),
            ]),
        ],
      ),
      const SizedBox(height: 24),
    ]);
  }
}

// ───────── взаиморасчёты ─────────

class CustomersAuditPage extends StatefulWidget {
  final AccData data;
  final Reload reload;
  const CustomersAuditPage({super.key, required this.data, required this.reload});
  @override
  State<CustomersAuditPage> createState() => _CustomersAuditPageState();
}

class _CustomersAuditPageState extends State<CustomersAuditPage> {
  String _mode = 'all';
  String _q = '';

  void _details(CustAudit c) {
    final d = widget.data;
    final led = d.activeLedger.where((x) => x['customerId'] == c.customerId).toList()
      ..sort((a, b) => '${a['date'] ?? ''}'.compareTo('${b['date'] ?? ''}'));
    double run = 0;
    final rows = <DataRow>[];
    for (final x in led) {
      run += toD(x['amount']);
      rows.add(DataRow(cells: [
        DataCell(Text(fmtDate(x['date'] as String?))),
        DataCell(wrapCell('${x['note'] ?? x['kind'] ?? ''}', max: 360)),
        DataCell(moneyText(context, toD(x['amount']), signColor: true)),
        DataCell(moneyText(context, run)),
      ]));
    }
    wideDialog<void>(
      context,
      title: c.name,
      children: [
        Text('Начислено ${money(c.charged)} · оплачено ${money(c.paid)} · баланс ${money(c.balance)}'),
        Text('Выставлено счетов ${money(c.invoiced)} · оплачено по счетам ${money(c.invoicePaid)}'),
        const SizedBox(height: 12),
        issuesList(context, c.issues),
        const DlgTitle('Движение по счёту'),
        TableBox(
          empty: 'Движений нет',
          columns: const [
            DataColumn(label: Text('Дата')),
            DataColumn(label: Text('Операция')),
            DataColumn(label: Text('Сумма'), numeric: true),
            DataColumn(label: Text('Остаток'), numeric: true),
          ],
          rows: rows,
        ),
      ],
      actions: (ctx) => [
        TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              if (await paymentDialog(context, d, customerId: c.customerId)) await widget.reload();
            },
            icon: const Icon(Icons.add),
            label: const Text('Поступление')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = auditCustomers(widget.data);
    final problems = all.where((c) => c.hasProblems).toList();
    final debt = all.where((c) => c.balance < -0.005).toList();
    final list = (switch (_mode) { 'problems' => problems, 'debt' => debt, _ => all })
        .where((c) => matches(_q, [c.name]))
        .toList();
    final cs = Theme.of(context).colorScheme;
    double sum(List<CustAudit> l, double Function(CustAudit) f) => l.fold<double>(0, (s, c) => s + f(c));

    return ListView(children: [
      PageHead(
        title: 'Взаиморасчёты',
        searchHint: 'Заказчик',
        onSearch: (v) => setState(() => _q = v),
        filters: StatusChips<String>(
          selected: _mode,
          onSelected: (v) => setState(() => _mode = v),
          items: [
            StatusChip('all', Icons.format_list_bulleted, 'Все заказчики', all.length),
            StatusChip('debt', Icons.trending_down, 'Должники', debt.length,
                fg: sevColor(context, Sev.bad), bg: cs.errorContainer.withValues(alpha: .5)),
            StatusChip('problems', Icons.warning_amber_rounded, 'С замечаниями', problems.length,
                fg: sevColor(context, Sev.warn), bg: const Color(0x33FFB300)),
          ],
        ),
      ),
      PageNote('Начислено ${money(sum(all, (c) => c.charged))} · оплачено ${money(sum(all, (c) => c.paid))}'
          ' · долг ${money(-sum(debt, (c) => c.balance))}'),
      TableBox(
        columns: const [
          DataColumn(label: Text('')),
          DataColumn(label: Text('Заказчик')),
          DataColumn(label: Text('Начислено'), numeric: true),
          DataColumn(label: Text('Оплачено'), numeric: true),
          DataColumn(label: Text('Баланс'), numeric: true),
          DataColumn(label: Text('Лимит'), numeric: true),
          DataColumn(label: Text('Счетов на'), numeric: true),
          DataColumn(label: Text('Замечания')),
        ],
        rows: [
          for (final c in list)
            DataRow(onSelectChanged: (_) => _details(c), cells: [
              DataCell(Icon(sevIcon(c.worst), color: sevColor(context, c.worst), size: 20)),
              DataCell(wrapCell(c.name + (c.deleted ? ' (удалён)' : ''), max: 240, bold: true)),
              DataCell(moneyText(context, c.charged)),
              DataCell(moneyText(context, c.paid)),
              DataCell(moneyText(context, c.balance, signColor: true)),
              DataCell(moneyText(context, c.limit)),
              DataCell(moneyText(context, c.invoiced)),
              DataCell(issuesCell(context, c.issues)),
            ]),
        ],
      ),
      const SizedBox(height: 24),
    ]);
  }
}

// ───────── журнал за месяц и изменения ─────────

class JournalPage extends StatefulWidget {
  final AccData data;
  const JournalPage({super.key, required this.data});
  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  late DateTime _m = DateTime(DateTime.now().year, DateTime.now().month);
  String _part = 'orders';
  Future<List<Rec>>? _changes;

  void _shift(int k) => setState(() => _m = DateTime(_m.year, _m.month + k));

  void _excel() {
    final bytes = buildMonthXlsx(widget.data, _m.year, _m.month);
    final name = 'ServiceBook-${DateFormat('yyyy-MM').format(_m)}.xlsx';
    final ok = saveBytes(name, bytes, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    toast(context, ok ? 'Файл $name сохранён в «Загрузки»' : 'Скачивание доступно только в браузере');
  }

  Widget _changesTable() {
    _changes ??= Repo.changes();
    final p = '${_m.year}-${_m.month.toString().padLeft(2, '0')}';
    return FutureBuilder<List<Rec>>(
      future: _changes,
      builder: (context, snap) {
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator());
        final list = snap.data!.where((c) => '${c['at'] ?? ''}'.startsWith(p)).toList();
        return TableBox(
          empty: 'За этот месяц изменений нет',
          columns: const [
            DataColumn(label: Text('Когда')),
            DataColumn(label: Text('Кто')),
            DataColumn(label: Text('Что')),
          ],
          rows: [
            for (final c in list)
              DataRow(cells: [
                DataCell(Text('${fmtDate(c['at'] as String?)} '
                    '${(c['at'] as String? ?? '').length >= 16 ? (c['at'] as String).substring(11, 16) : ''}')),
                DataCell(Text('${c['by'] ?? ''}')),
                DataCell(wrapCell('${c['text'] ?? ''}', max: 560)),
              ]),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final m = monthDocs(d, _m.year, _m.month);
    final invById = {for (final i in d.invoices) i['id'] as String: i};
    final ordersSum = m.orders.fold<double>(0, (s, o) => s + toD(o['total']));
    final invSum = m.invoices.fold<double>(0, (s, i) => s + Repo.invoiceTotal(i));
    final paySum = m.payments.fold<double>(0, (s, p) => s + toD(p['amount']));
    final label = DateFormat('LLLL yyyy', 'ru').format(_m);

    Widget table() => switch (_part) {
          'orders' => TableBox(
              empty: 'За этот месяц ничего нет',
              columns: const [
                DataColumn(label: Text('№')),
                DataColumn(label: Text('Закрыт')),
                DataColumn(label: Text('Заказчик')),
                DataColumn(label: Text('Тип')),
                DataColumn(label: Text('Название')),
                DataColumn(label: Text('Сумма'), numeric: true),
              ],
              rows: [
                for (final o in m.orders)
                  DataRow(cells: [
                    DataCell(Text(orderNo(o), style: const TextStyle(fontWeight: FontWeight.w700))),
                    DataCell(Text(fmtDate(o['closedAt'] as String?))),
                    DataCell(Text(d.customerName(o['customerId'] as String?))),
                    DataCell(Text(typeNames[o['type']] ?? '')),
                    DataCell(wrapCell(orderTitle(o) ?? '', max: 300)),
                    DataCell(moneyText(context, toD(o['total']))),
                  ]),
              ]),
          'invoices' => TableBox(
              empty: 'За этот месяц ничего нет',
              columns: const [
                DataColumn(label: Text('№')),
                DataColumn(label: Text('Дата')),
                DataColumn(label: Text('Тип')),
                DataColumn(label: Text('Заказчик')),
                DataColumn(label: Text('Наряды')),
                DataColumn(label: Text('Сумма'), numeric: true),
              ],
              rows: [
                for (final i in m.invoices)
                  DataRow(cells: [
                    DataCell(Text(invoiceNo(i), style: const TextStyle(fontWeight: FontWeight.w700))),
                    DataCell(Text(fmtDate(i['date'] as String?))),
                    DataCell(Text(invoiceKindName(i))),
                    DataCell(Text(d.customerName(i['customerId'] as String?))),
                    DataCell(Text(
                        [for (final o in List<String>.from(i['orderIds'] as List? ?? [])) d.orderLabel(o)].join(', '))),
                    DataCell(moneyText(context, Repo.invoiceTotal(i))),
                  ]),
              ]),
          'payments' => TableBox(
              empty: 'За этот месяц ничего нет',
              columns: const [
                DataColumn(label: Text('Дата')),
                DataColumn(label: Text('Заказчик')),
                DataColumn(label: Text('Счёт')),
                DataColumn(label: Text('Примечание')),
                DataColumn(label: Text('Сумма'), numeric: true),
              ],
              rows: [
                for (final p in m.payments)
                  DataRow(cells: [
                    DataCell(Text(fmtDate(p['date'] as String?))),
                    DataCell(Text(d.customerName(p['customerId'] as String?))),
                    DataCell(Text(invById[p['invoiceId']] == null ? '' : invoiceNo(invById[p['invoiceId']]!))),
                    DataCell(wrapCell('${p['note'] ?? ''}', max: 300)),
                    DataCell(moneyText(context, toD(p['amount']))),
                  ]),
              ]),
          _ => _changesTable(),
        };

    return ListView(children: [
      PageHead(
        title: 'Журнал',
        filters: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Предыдущий месяц', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
          SizedBox(
            width: 150,
            child: Text(label[0].toUpperCase() + label.substring(1),
                textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          IconButton(tooltip: 'Следующий месяц', onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
        ]),
        actions: [
          FilledButton.icon(onPressed: _excel, icon: const Icon(Icons.table_view), label: const Text('Excel')),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: Wrap(spacing: 12, runSpacing: 12, children: [
          _SumCard('Закрыто нарядов', '${m.orders.length}', money(ordersSum)),
          _SumCard('Выставлено счетов', '${m.invoices.length}', money(invSum)),
          _SumCard('Поступило (безнал)', money(paySum), '${m.payments.length} платежей'),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'orders', icon: Icon(Icons.assignment_outlined), label: Text('Наряды')),
            ButtonSegment(value: 'invoices', icon: Icon(Icons.receipt_long_outlined), label: Text('Счета')),
            ButtonSegment(value: 'payments', icon: Icon(Icons.payments_outlined), label: Text('Поступления')),
            ButtonSegment(value: 'changes', icon: Icon(Icons.history), label: Text('Изменения')),
          ],
          selected: {_part},
          onSelectionChanged: (s) => setState(() => _part = s.first),
        ),
      ),
      table(),
      const SizedBox(height: 24),
    ]);
  }
}

class _SumCard extends StatelessWidget {
  final String title, big, small;
  const _SumCard(this.title, this.big, this.small);

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 260,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(big, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text(small),
            ]),
          ),
        ),
      );
}
