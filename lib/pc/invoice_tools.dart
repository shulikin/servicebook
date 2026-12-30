// Счета и поступления на ПК: карточка счёта, правка, PDF, новое поступление.
import 'package:flutter/material.dart';

import '../audit.dart';
import '../pdf_doc.dart';
import '../repo.dart';
import '../widgets.dart';
import 'common.dart';
import 'save_file.dart';

/// Скачать PDF документа (счёт, наряд-заказ, подтверждение оплаты) на выбранном языке.
Future<void> downloadPdf(BuildContext context, DocRef doc, String name) async {
  final lang = await pickFrom<String>(context, '${doc.title}: язык', [
    ('Русский', 'ru'),
    ('ქართული', 'ka'),
    ('English', 'en'),
  ]);
  if (lang == null) return;
  try {
    final texts = (await PdfDoc.textsFor(doc)).toSet().toList();
    // переводы — только сохранённые; чего нет, останется по-русски
    final tr = lang == 'ru' || texts.isEmpty ? <String, String>{} : await Repo.translations(lang, texts);
    final bytes = await PdfDoc.build(doc, lang, tr);
    final ok = saveBytes('${name}_$lang.pdf', bytes, 'application/pdf');
    if (context.mounted) toast(context, ok ? 'PDF сохранён в «Загрузки»' : 'Скачивание доступно только в браузере');
  } catch (e) {
    if (context.mounted) toast(context, 'Не получилось собрать PDF: $e');
  }
}

/// Карточка счёта: строки, поступления, замечания, история; правка, PDF, удаление.
Future<void> showInvoice(BuildContext context, AccData d, InvAudit a, Future<void> Function() reload) async {
  final pays = d.activePayments.where((p) => p['invoiceId'] == a.id).toList();
  final hist = (await Repo.changes()).where((c) => c['entityId'] == a.id).toList();
  if (!context.mounted) return;
  await wideDialog<void>(
    context,
    title: 'Счёт № ${invoiceNo(a.inv)} · ${invoiceKindName(a.inv)}${a.deleted ? ' (удалён)' : ''}',
    children: [
      Text('${fmtDate(a.inv['date'] as String?)} · ${d.customerName(a.inv['customerId'] as String?)}'),
      Text('Сумма ${money(a.total)} · оплачено ${money(a.paid)}'),
      if (a.inv['advanceFor'] != null) Text('Аванс по наряду ${d.orderLabel(a.inv['advanceFor'] as String)}'),
      if ((a.inv['comment'] as String?)?.isNotEmpty == true) Text('Комментарий: ${a.inv['comment']}'),
      const SizedBox(height: 12),
      issuesList(context, a.issues),
      const DlgTitle('Строки'),
      TableBox(
        empty: 'Строк нет',
        columns: const [
          DataColumn(label: Text('Наряд')),
          DataColumn(label: Text('Описание')),
          DataColumn(label: Text('Кол-во'), numeric: true),
          DataColumn(label: Text('Цена'), numeric: true),
          DataColumn(label: Text('Сумма'), numeric: true),
        ],
        rows: [
          for (final l in Repo.invLines(a.inv))
            DataRow(cells: [
              DataCell(Text(l['orderId'] == null ? '—' : d.orderLabel(l['orderId'] as String))),
              DataCell(wrapCell('${l['description'] ?? ''}', max: 340)),
              DataCell(Text(numStr(toD(l['qty'])))),
              DataCell(Text(money(toD(l['price'])))),
              DataCell(moneyText(context, lineSum(l))),
            ]),
        ],
      ),
      const DlgTitle('Поступления по счёту'),
      TableBox(
        empty: 'Поступлений нет',
        columns: const [
          DataColumn(label: Text('Дата')),
          DataColumn(label: Text('Примечание')),
          DataColumn(label: Text('Сумма'), numeric: true),
        ],
        rows: [
          for (final p in pays)
            DataRow(cells: [
              DataCell(Text(fmtDate(p['date'] as String?))),
              DataCell(wrapCell('${p['note'] ?? ''}')),
              DataCell(moneyText(context, toD(p['amount']))),
            ]),
        ],
      ),
      const DlgTitle('История'),
      if (hist.isEmpty) const Text('Изменений не записано'),
      for (final h in hist)
        Text('${fmtDate(h['at'] as String?)} ${(h['at'] as String? ?? '').length >= 16 ? (h['at'] as String).substring(11, 16) : ''}'
            ' · ${h['by'] ?? ''} · ${h['text'] ?? ''}'),
    ],
    actions: (ctx) => [
      // оплаченный счёт: вместо кнопки «Оплата» — зелёная плашка
      if (!a.deleted && a.total > 0 && a.paid >= a.total - 0.004)
        const Chip(
          avatar: Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 18),
          label: Text('Оплачен', style: TextStyle(color: Color(0xFF2E7D32), fontWeight: FontWeight.w700)),
          backgroundColor: Color(0xFFE8F5E9),
          side: BorderSide.none,
        ),
      if (!a.deleted && a.paid < a.total - 0.004)
        FilledButton.tonalIcon(
            onPressed: () async {
              Navigator.pop(ctx);
              if (await paymentDialog(context, d,
                  customerId: a.inv['customerId'] as String?, invoiceId: a.id)) {
                await reload();
              }
            },
            icon: const Icon(Icons.payments_outlined),
            label: const Text('Оплата')),
      TextButton.icon(
          onPressed: () => downloadPdf(ctx, DocRef('invoice', a.id), 'Invoice_${invoiceNo(a.inv)}'),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('PDF')),
      if (!a.deleted)
        TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              if (await editInvoice(context, a)) await reload();
            },
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Изменить')),
      if (!a.deleted)
        TextButton.icon(
            onPressed: () async {
              if (await deleteInvoiceAsk(ctx, d, a)) {
                if (ctx.mounted) Navigator.pop(ctx);
                await reload();
              }
            },
            icon: const Icon(Icons.delete_outline),
            label: const Text('В корзину'))
      else
        TextButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await Repo.restoreInvoiceFull(a.id);
              await Future<void>.delayed(const Duration(milliseconds: 400));
              await reload();
            },
            icon: const Icon(Icons.restore),
            label: const Text('Вернуть')),
      if (a.deleted)
        TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () async {
              if (!await confirm(ctx,
                  'Удалить счёт № ${invoiceNo(a.inv)} из корзины навсегда? Вернуть его будет нельзя. В «Изменениях» останется запись.')) {
                return;
              }
              final err = await Repo.purgeInvoice(a.id);
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) toast(context, err ?? 'Счёт удалён навсегда');
              await reload();
            },
            icon: const Icon(Icons.delete_forever_outlined),
            label: const Text('Удалить навсегда')),
    ],
  );
}

/// С чем связан счёт. [blockers] — что мешает убрать его в корзину, [info] — что произойдёт.
({List<String> blockers, List<String> info}) invoiceLinks(AccData d, InvAudit a) {
  final blockers = <String>[];
  final info = <String>[];
  final pays = d.payments.where((p) => p['invoiceId'] == a.id && p['deleted'] != true).toList();
  for (final p in pays) {
    blockers.add('Поступление ${fmtDate(p['date'] as String?)} на ${money(toD(p['amount']))}'
        '${(p['note'] ?? '').toString().isEmpty ? '' : ' («${p['note']}»)'} — удалите его или перенесите '
        'на баланс: «Поступления» → поступление → «Изменить» → «без счёта».');
  }
  for (final i in d.invoices.where((i) =>
      i['id'] != a.id && i['deleted'] != true && Repo.invLines(i).any((l) => l['advanceId'] == a.id))) {
    blockers.add('Аванс зачтён в счёте № ${invoiceNo(i)} — сначала уберите там строку «Зачтён аванс».');
  }
  final orders = {for (final l in Repo.invLines(a.inv)) l['orderId']}.whereType<String>();
  for (final o in orders) {
    info.add('Наряд № ${orderNo(d.orders[o] ?? const {})} не меняется'
        '${a.inv['kind'] == 'interim' ? ' — его строки снова станут свободными (без замочков)' : ''}.');
  }
  if (a.inv['kind'] == 'interim') info.add('Начисление заказчику по этому счёту уберётся.');
  return (blockers: blockers, info: info);
}

/// Кнопка «В корзину»: сначала показывает, с чем связан счёт.
Future<bool> deleteInvoiceAsk(BuildContext context, AccData d, InvAudit a) async {
  final k = invoiceLinks(d, a);
  final title = 'Счёт № ${invoiceNo(a.inv)} на ${money(a.total)} · ${d.customerName(a.inv['customerId'] as String?)}';
  final pays = d.payments.where((p) => p['invoiceId'] == a.id && p['deleted'] != true).toList();
  final offsets = k.blockers.length - pays.length;
  // к счёту привязаны только поступления — предложить перенести их и сразу убрать счёт в корзину
  if (pays.isNotEmpty && offsets == 0) {
    final ok = await showDialog<bool>(
        context: context, builder: (_) => _MovePayments(d: d, a: a, pays: pays, title: title, info: k.info));
    if (ok != true) return false;
    await Repo.deleteInvoiceFull(a.id);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return true;
  }
  if (k.blockers.isNotEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Пока нельзя в корзину'),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const Text('Сначала:'),
            for (final (i, b) in k.blockers.indexed)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text('${i + 1}. $b')),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Понятно'))],
      ),
    );
    return false;
  }
  if (!await confirm(
      context,
      'Убрать в корзину: $title?\n\n'
      '${k.info.isEmpty ? '' : '${k.info.join('\n')}\n\n'}'
      'Из корзины счёт можно вернуть или удалить навсегда.')) {
    return false;
  }
  await Repo.deleteInvoiceFull(a.id);
  await Future<void>.delayed(const Duration(milliseconds: 400));
  return true;
}

/// Правка счёта: дата, комментарий, строки.
Future<bool> editInvoice(BuildContext context, InvAudit a) async {
  final ok = await showDialog<bool>(context: context, builder: (_) => _InvoiceEditor(a));
  if (ok == true) await Future<void>.delayed(const Duration(milliseconds: 400));
  return ok == true;
}

class _EditLine {
  final Map<String, dynamic> src;
  final TextEditingController desc, qty, price;
  _EditLine(this.src)
      : desc = TextEditingController(text: '${src['description'] ?? ''}'),
        qty = TextEditingController(text: numStr(toD(src['qty']))),
        price = TextEditingController(text: numStr(toD(src['price'])));
  double get sum => parseNum(qty.text) * parseNum(price.text);
  Map<String, dynamic> get value =>
      {...src, 'description': desc.text.trim(), 'qty': parseNum(qty.text), 'price': parseNum(price.text)};
}

class _InvoiceEditor extends StatefulWidget {
  final InvAudit a;
  const _InvoiceEditor(this.a);
  @override
  State<_InvoiceEditor> createState() => _InvoiceEditorState();
}

class _InvoiceEditorState extends State<_InvoiceEditor> {
  late final _lines = [for (final l in Repo.invLines(widget.a.inv)) _EditLine(l)];
  late DateTime _date = DateTime.tryParse('${widget.a.inv['date'] ?? ''}') ?? DateTime.now();
  late final _comment = TextEditingController(text: widget.a.inv['comment'] as String? ?? '');

  double get _total => _lines.fold<double>(0, (s, l) => s + l.sum);

  Future<void> _save() async {
    final t = _total;
    if (widget.a.paid > 0 && (t - widget.a.total).abs() > 0.004) {
      final diff = widget.a.paid - t;
      final ok = await confirm(
          context,
          'Счёт уже оплачен на ${money(widget.a.paid)}. Новая сумма ${money(t)} — '
          '${diff > 0 ? 'переплата ${money(diff)}' : 'недоплата ${money(-diff)}'}. Сохранить?');
      if (!ok) return;
    }
    await Repo.saveInvoice(
      widget.a.inv,
      [for (final l in _lines) if (l.desc.text.trim().isNotEmpty) l.value],
      date: DateTime(_date.year, _date.month, _date.day, 12).toIso8601String(),
      comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    return AlertDialog(
      title: Text('Изменить счёт № ${invoiceNo(a.inv)}'),
      content: SizedBox(
        width: 860,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (a.paid > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('Счёт оплачен на ${money(a.paid)} — при изменении суммы появится переплата или недоплата.',
                    style: TextStyle(color: sevColor(context, Sev.warn), fontWeight: FontWeight.w700)),
              ),
            Wrap(spacing: 16, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                      context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime(2100));
                  if (d != null) setState(() => _date = d);
                },
                icon: const Icon(Icons.event),
                label: Text('Дата: ${fmtDate(_date.toIso8601String())}'),
              ),
              SizedBox(
                width: 420,
                child: TextField(controller: _comment, decoration: const InputDecoration(labelText: 'Комментарий')),
              ),
            ]),
            const DlgTitle('Строки'),
            for (final l in _lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: l.desc,
                      decoration: InputDecoration(
                          isDense: true,
                          labelText: l.src['orderId'] != null
                              ? 'наряд'
                              : l.src['kind'] == 'offset'
                                  ? 'зачёт аванса'
                                  : 'описание'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 80,
                    child: TextField(
                        controller: l.qty,
                        decoration: const InputDecoration(isDense: true, labelText: 'кол-во'),
                        onChanged: (_) => setState(() {})),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: TextField(
                        controller: l.price,
                        decoration: const InputDecoration(isDense: true, labelText: 'цена', suffixText: '₾'),
                        onChanged: (_) => setState(() {})),
                  ),
                  SizedBox(width: 110, child: Text(money(l.sum), textAlign: TextAlign.right)),
                  IconButton(
                      tooltip: 'Убрать строку',
                      onPressed: () => setState(() => _lines.remove(l)),
                      icon: const Icon(Icons.close)),
                ]),
              ),
            Row(children: [
              TextButton.icon(
                onPressed: () => setState(() => _lines.add(_EditLine(
                    {'description': '', 'qty': 1, 'price': 0, 'kind': 'misc', 'orderId': null}))),
                icon: const Icon(Icons.add),
                label: const Text('Строка'),
              ),
              const Spacer(),
              Text('Итого ${money(_total)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
        FilledButton(onPressed: _save, child: const Text('Сохранить')),
      ],
    );
  }
}

/// Новое поступление или правка существующего. Только безнал.
Future<bool> paymentDialog(BuildContext context, AccData d, {Rec? payment, String? customerId, String? invoiceId}) async {
  final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _PaymentDialog(d, payment: payment, customerId: customerId, invoiceId: invoiceId));
  if (ok == true) await Future<void>.delayed(const Duration(milliseconds: 400));
  return ok == true;
}

class _PaymentDialog extends StatefulWidget {
  final AccData d;
  final Rec? payment;
  final String? customerId, invoiceId;
  const _PaymentDialog(this.d, {this.payment, this.customerId, this.invoiceId});
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  late String? _cid = widget.payment?['customerId'] as String? ?? widget.customerId;
  late String? _inv = widget.payment?['invoiceId'] as String? ?? widget.invoiceId;
  late DateTime _date = DateTime.tryParse('${widget.payment?['date'] ?? ''}') ?? DateTime.now();
  late final _amount = TextEditingController(
      text: widget.payment != null ? numStr(toD(widget.payment!['amount'])) : _restOf(widget.invoiceId));

  String _restOf(String? id) {
    if (id == null) return '';
    final i = widget.d.activeInvoices.where((x) => x['id'] == id).firstOrNull;
    if (i == null) return '';
    final rest = Repo.invoiceTotal(i) - widget.d.paidOn(id);
    return rest > 0 ? numStr(double.parse(rest.toStringAsFixed(2))) : '';
  }
  late final _note = TextEditingController(text: widget.payment?['note'] as String? ?? '');

  List<Rec> get _invoices {
    final d = widget.d;
    return d.activeInvoices.where((i) => i['customerId'] == _cid).where((i) {
      final total = Repo.invoiceTotal(i);
      return i['id'] == _inv || d.paidOn(i['id'] as String) < total - 0.004;
    }).toList();
  }

  void _pickInvoice(String? id) {
    setState(() => _inv = id);
    if (id != null && _amount.text.trim().isEmpty) {
      final i = widget.d.activeInvoices.firstWhere((x) => x['id'] == id);
      final rest = Repo.invoiceTotal(i) - widget.d.paidOn(id);
      if (rest > 0) _amount.text = numStr(double.parse(rest.toStringAsFixed(2)));
    }
  }

  Future<void> _save() async {
    final a = parseNum(_amount.text);
    if (_cid == null || a <= 0) {
      toast(context, 'Выберите заказчика и сумму');
      return;
    }
    final date = DateTime(_date.year, _date.month, _date.day, 12).toIso8601String();
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final d = widget.d;
    if (widget.payment == null) {
      final id = Repo.addPayment(_cid!, a, 'bank', invoiceId: _inv, note: note, date: date);
      Repo.logChange('payment', id, 'Поступление ${money(a)} от ${d.customerName(_cid)}');
    } else {
      final p = widget.payment!;
      await Repo.updatePayment(p['id'] as String, {'amount': a, 'date': date, 'invoiceId': _inv, 'note': note});
      Repo.logChange('payment', p['id'] as String,
          'Поступление изменено: ${money(toD(p['amount']))} → ${money(a)}, ${fmtDate(p['date'] as String?)} → ${fmtDate(date)}');
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final customers = d.customers.values.where(alive).toList()
      ..sort((a, b) => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
    return AlertDialog(
      title: Text(widget.payment == null ? 'Новое поступление (безнал)' : 'Изменить поступление'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            initialValue: _cid,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Заказчик'),
            items: [
              for (final c in customers) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']}')),
            ],
            onChanged: widget.payment != null
                ? null
                : (v) => setState(() {
                      _cid = v;
                      _inv = null;
                    }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            key: ValueKey(_cid),
            initialValue: _inv,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Счёт'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Без счёта — на счёт заказчика')),
              for (final i in _invoices)
                DropdownMenuItem<String?>(
                    value: i['id'] as String,
                    child: Text('№ ${invoiceNo(i)} от ${fmtDate(i['date'] as String?)} · ${money(Repo.invoiceTotal(i))}'
                        ' · ${invoiceKindName(i)}')),
            ],
            onChanged: _pickInvoice,
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _amount,
                decoration: const InputDecoration(labelText: 'Сумма', suffixText: '₾'),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final x = await showDatePicker(
                    context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime(2100));
                if (x != null) setState(() => _date = x);
              },
              icon: const Icon(Icons.event),
              label: Text(fmtDate(_date.toIso8601String())),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _note, decoration: const InputDecoration(labelText: 'Примечание (из выписки банка)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
        FilledButton(onPressed: _save, child: const Text('Сохранить')),
      ],
    );
  }
}

/// Счёт с поступлениями → в корзину: все его поступления перекинуть на другой, ещё не оплаченный счёт
/// этого заказчика (или оставить на балансе), и счёт — в корзину.
class _MovePayments extends StatefulWidget {
  final AccData d;
  final InvAudit a;
  final List<Rec> pays;
  final String title;
  final List<String> info;
  const _MovePayments({required this.d, required this.a, required this.pays, required this.title, required this.info});
  @override
  State<_MovePayments> createState() => _MovePaymentsState();
}

class _MovePaymentsState extends State<_MovePayments> {
  static const _balance = '';
  bool _busy = false;

  /// Действующие счета этого заказчика: сначала не оплаченные, старые сверху.
  late final List<InvAudit> _open = auditInvoices(widget.d)
      .where((x) => !x.deleted && x.id != widget.a.id && x.inv['customerId'] == widget.a.inv['customerId'])
      .toList()
    ..sort((x, y) {
      final px = x.paid >= x.total - 0.004 ? 1 : 0, py = y.paid >= y.total - 0.004 ? 1 : 0;
      if (px != py) return px - py;
      return '${x.inv['date'] ?? x.inv['createdAt']}'.compareTo('${y.inv['date'] ?? y.inv['createdAt']}');
    });

  /// Для каждого поступления — свой счёт. Сначала предлагается самый старый неоплаченный.
  late final Map<String, String> _to = {
    for (final p in widget.pays)
      p['id'] as String:
          _open.isEmpty || _open.first.paid >= _open.first.total - 0.004 ? _balance : _open.first.id,
  };

  int _n = 0; // после «Всем» списки перерисовываются с новым выбором

  List<DropdownMenuItem<String>> _items() => [
        for (final x in _open)
          DropdownMenuItem(
            value: x.id,
            child: Text(
                'Счёт № ${invoiceNo(x.inv)} · ${fmtDate(x.inv['date'] as String?)} · ${money(x.total)} · '
                '${x.paid >= x.total - 0.004 ? 'оплачен — будет переплата' : 'не оплачено ${money(x.total - x.paid)}'}',
                overflow: TextOverflow.ellipsis),
          ),
        const DropdownMenuItem(value: _balance, child: Text('Без счёта — на баланс заказчика')),
      ];

  String _label(String to) =>
      to.isEmpty ? 'на баланс заказчика' : 'на счёт № ${invoiceNo(_open.firstWhere((x) => x.id == to).inv)}';

  Future<void> _apply() async {
    setState(() => _busy = true);
    final from = invoiceNo(widget.a.inv);
    for (final p in widget.pays) {
      final id = p['id'] as String;
      final to = _to[id]!;
      await Repo.updatePayment(id, {'invoiceId': to.isEmpty ? null : to});
      Repo.logChange('payment', id,
          'Поступление ${fmtDate(p['date'] as String?)} на ${money(toD(p['amount']))} перенесено со счёта № $from ${_label(to)}');
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final sum = widget.pays.fold<double>(0, (s, p) => s + toD(p['amount']));
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Счёт в корзину'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, minWidth: 560, maxHeight: 560),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text('К счёту привязаны поступления на ${money(sum)}. Куда перекинуть каждое?',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            // поступлений может быть много — сразу всем один счёт, потом поправить отдельные
            if (widget.pays.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('all$_n'),
                  isExpanded: true,
                  hint: const Text('Всем поступлениям сразу…'),
                  decoration: InputDecoration(
                    labelText: 'Всем (${widget.pays.length})',
                    isDense: true,
                    filled: true,
                    border: const OutlineInputBorder(),
                  ),
                  items: _items(),
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            for (final k in _to.keys) {
                              _to[k] = v ?? _balance;
                            }
                            _n++;
                          }),
                ),
              ),
            for (final p in widget.pays)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Поступление ${fmtDate(p['date'] as String?)} — ${money(toD(p['amount']))}'
                      '${(p['note'] ?? '').toString().isEmpty ? '' : ' · ${p['note']}'}'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    key: ValueKey('${p['id']}$_n'),
                    initialValue: _to[p['id']],
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Перекинуть на', isDense: true, border: OutlineInputBorder()),
                    items: _items(),
                    onChanged: _busy ? null : (v) => setState(() => _to[p['id'] as String] = v ?? _balance),
                  ),
                ]),
              ),
            if (_open.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Других счетов у заказчика нет — деньги останутся на его балансе.',
                    style: t.bodySmall),
              ),
            if (widget.info.isNotEmpty) ...[
              const SizedBox(height: 16),
              for (final x in widget.info) Text(x, style: t.bodySmall),
            ],
            const SizedBox(height: 8),
            Text('Счёт уйдёт в корзину: его можно вернуть или удалить навсегда. Перенос — в «Изменениях».',
                style: t.bodySmall),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Отмена')),
        FilledButton(onPressed: _busy ? null : _apply, child: const Text('Перекинуть и убрать счёт в корзину')),
      ],
    );
  }
}
