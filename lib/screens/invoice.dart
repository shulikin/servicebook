import 'package:flutter/material.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../pdf_doc.dart';
import '../repo.dart';
import '../send.dart';
import '../settings.dart';
import '../widgets.dart';
import 'home.dart';

const _statusNames = {'paid': 'оплачен', 'partial': 'оплачен частично', 'unpaid': 'не оплачен'};
const _statusColor = {'paid': BalanceState.plus, 'partial': BalanceState.warn, 'unpaid': BalanceState.minus};

/// Выбор нескольких пунктов.
Future<List<T>?> pickMany<T>(BuildContext context, String title, List<(String, T)> items, {Set<T> locked = const {}}) {
  final sel = <T>{};
  return showFormPage<List<T>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => FormDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: items.isEmpty
              ? const Text('Нет подходящих нарядов')
              : ListView(shrinkWrap: true, children: [
                  for (final it in items)
                    if (locked.contains(it.$2))
                      ListTile(
                        enabled: false,
                        title: Text(it.$1),
                        trailing: const Icon(Icons.inventory_2_outlined),
                      )
                    else
                      CheckboxListTile(
                        value: sel.contains(it.$2),
                        title: Text(it.$1),
                        onChanged: (v) => setD(() => v == true ? sel.add(it.$2) : sel.remove(it.$2)),
                      ),
                ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, sel.toList()), child: const Text('OK')),
        ],
      ),
    ),
  );
}

/// Новый счёт клиенту: по нарядам или произвольный (аванс).
Future<String?> createInvoiceFlow(BuildContext context, String customerId) async {
  final mode = await pickFrom<String>(context, 'Новый счёт', [
    ('По нарядам', 'orders'),
    ('Произвольный (аванс и т. п.)', 'free'),
  ]);
  if (mode == null || !context.mounted) return null;
  if (mode == 'orders') {
    final all = await Repo.orders(customerId: customerId);
    final invs = await Repo.invoices(customerId: customerId);
    if (!context.mounted) return null;
    final inInv = <String, String>{
      for (final inv in invs)
        for (final oid in List<String>.from(inv['orderIds'] as List? ?? [])) oid: invoiceNo(inv),
    };
    final ids = await pickMany<String>(context, 'Какие наряды включить', [
      for (final o in all)
        ('№ ${orderNo(o)} · ${orderTitle(o) ?? ''} · ${o['status'] == 'open' ? 'открыт' : 'закрыт'}'
            '${inInv[o['id']] != null ? ' · уже в счёте ${inInv[o['id']]}' : ''}', o['id'] as String),
    ], locked: inInv.keys.toSet());
    if (ids == null || ids.isEmpty) return null;
    final inv = Repo.createInvoice(customerId);
    for (final oid in ids) {
      await Repo.linkOrder(inv, oid);
    }
    dataChanged();
    return inv;
  }
  final desc = await askText(context, 'Назначение', initial: 'Аванс за сервисное обслуживание');
  if (desc == null || desc.isEmpty || !context.mounted) return null;
  final amount = await askNumber(context, 'Сумма, ₾');
  if (amount == null || amount <= 0) return null;
  final inv = Repo.createInvoice(customerId);
  Repo.updateInvoice(inv, {
    'lines': [
      {'description': desc, 'qty': 1, 'price': amount, 'kind': 'misc', 'orderId': null}
    ]
  });
  dataChanged();
  return inv;
}

/// Строка счёта в списках.
class InvoiceTile extends StatelessWidget {
  final Rec inv;
  final VoidCallback? onReturn;
  const InvoiceTile({super.key, required this.inv, this.onReturn});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Repo.invoiceStatus(inv),
      builder: (context, snap) {
        final st = snap.data ?? 'unpaid';
        final color = Settings.instance.balanceColor(_statusColor[st]!, Theme.of(context).brightness);
        return ListTile(
          leading: const Icon(Icons.request_quote_outlined),
          title: Text('Счёт № ${invoiceNo(inv)} · ${fmtDate(inv['date'] as String?)}'),
          subtitle: Text('${money(Repo.invoiceTotal(inv))} · ${_statusNames[st]}',
              style: TextStyle(color: color, fontWeight: FontWeight.bold)),
          onTap: () async {
            await Navigator.push(
                context, MaterialPageRoute(builder: (_) => InvoiceScreen(invoiceId: inv['id'] as String)));
            onReturn?.call();
          },
        );
      },
    );
  }
}

class InvoiceScreen extends StatefulWidget {
  final String invoiceId;
  const InvoiceScreen({super.key, required this.invoiceId});
  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  String get id => widget.invoiceId;

  void _changed() {
    dataChanged();
    if (mounted) setState(() {});
  }

  Future<void> _editLine(Rec inv, {int? index}) async {
    final ls = Repo.invLines(inv);
    final line = index == null ? null : ls[index];
    final desc = TextEditingController(text: line?['description'] as String? ?? '');
    final qty = TextEditingController(text: line == null ? '1' : numStr(toD(line['qty'])));
    final price = TextEditingController(text: line == null ? '' : numStr(toD(line['price'])));
    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => FormDialog(
        title: Text(line == null ? 'Новая строка счёта' : 'Строка счёта'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          VoiceField(controller: desc, label: 'Наименование', maxLines: 3),
          TextField(
              controller: qty,
              decoration: const InputDecoration(labelText: 'Количество'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true)),
          TextField(
              controller: price,
              decoration: const InputDecoration(labelText: 'Цена, ₾'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        ]),
        actions: [
          if (line != null) TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
        ],
      ),
    );
    double d(String s) => double.tryParse(s.replaceAll(',', '.').trim()) ?? 0;
    if (res == 'del' && index != null) {
      ls.removeAt(index);
    } else if (res == 'ok' && desc.text.trim().isNotEmpty) {
      final v = {
        'description': desc.text.trim(),
        'qty': d(qty.text),
        'price': d(price.text),
        'kind': line?['kind'] ?? 'work',
        'orderId': line?['orderId'],
      };
      if (index == null) {
        ls.add(v);
      } else {
        ls[index] = v;
      }
    } else {
      return;
    }
    Repo.updateInvoice(id, {'lines': ls});
    _changed();
  }

  Future<void> _linkOrders(Rec inv, List<Rec> linked) async {
    final linkedIds = linked.map((o) => o['id']).toSet();
    final all = (await Repo.orders(customerId: inv['customerId'] as String))
        .where((o) => !linkedIds.contains(o['id']))
        .toList();
    if (!mounted) return;
    final ids = await pickMany<String>(context, 'Добавить наряды в счёт', [
      for (final o in all) ('№ ${orderNo(o)} · ${orderTitle(o) ?? ''}', o['id'] as String),
    ]);
    if (ids == null) return;
    for (final oid in ids) {
      await Repo.linkOrder(id, oid);
    }
    _changed();
  }

  Future<void> _pay(Rec inv, double rest) async {
    final amount = await askNumber(context, 'Оплата по счёту, ₾', initial: rest > 0 ? rest : null);
    if (amount == null || amount <= 0 || !mounted) return;
    final method = await pickFrom<String>(context, 'Способ', [('Безнал', 'bank'), ('Наличные', 'cash')]);
    if (method == null) return;
    Repo.addPayment(inv['customerId'] as String, amount, method, invoiceId: id, note: 'по счёту ${invoiceNo(inv)}');
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: () async {
        final inv = await Repo.invoice(id);
        if (inv == null) return <Object?>[null];
        final orders = <Rec>[];
        for (final oid in List<String>.from(inv['orderIds'] as List? ?? [])) {
          final o = await Repo.order(oid);
          if (o != null) orders.add(o);
        }
        return <Object?>[
          inv,
          orders,
          await Repo.invoicePaid(id),
          await Repo.invoiceStatus(inv),
          await Repo.customer(inv['customerId'] as String),
        ];
      }(),
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(body: Center(child: Text('Ошибка: ${snap.error}')));
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final inv = snap.data![0] as Rec?;
        if (inv == null) return const Scaffold(body: Center(child: Text('Счёт не найден')));
        final orders = snap.data![1] as List<Rec>;
        final paid = snap.data![2] as double;
        final st = snap.data![3] as String;
        final cust = snap.data![4] as Rec?;
        final total = Repo.invoiceTotal(inv);
        final ls = Repo.invLines(inv);
        final color = Settings.instance.balanceColor(_statusColor[st]!, Theme.of(context).brightness);
        final cid = inv['customerId'] as String;
        return Scaffold(
          appBar: AppBar(
            title: Text('Счёт № ${invoiceNo(inv)}'),
            actions: [
              IconButton(
                icon: const Icon(Icons.send),
                tooltip: 'Отправить заказчику',
                onPressed: () => sendDocument(context, DocRef('invoice', id), cid),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'del' && await confirm(context, 'Удалить счёт? Поступления останутся на счёте клиента.')) {
                    Repo.deleteInvoice(id);
                    dataChanged();
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 'del', child: Text('Удалить счёт'))],
              ),
            ],
          ),
          floatingActionButton: st == 'paid'
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _pay(inv, total - paid),
                  icon: const Icon(Icons.payments),
                  label: const Text('Оплата'),
                ),
          body: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
            ListTile(
              title: Text(cust?['name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text('от ${fmtDate(inv['date'] as String?)}'),
            ),
            ListTile(
              title: Text('Сумма: ${money(total)}', style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text('${_statusNames[st]}${paid > 0 && st != 'paid' ? ' · оплачено ${money(paid)}' : ''}',
                  style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            ),
            ListTile(
              leading: const Icon(Icons.sticky_note_2_outlined),
              title: const Text('Комментарий 🔒'),
              subtitle: Text(inv['comment'] as String? ?? '—'),
              onTap: () async {
                final c = await askComment(context, 'Комментарий к счёту', initial: inv['comment'] as String? ?? '');
                if (c != null) Repo.updateInvoice(id, {'comment': c.isEmpty ? null : c});
                _changed();
              },
            ),
            SectionTitle('Наряды',
                trailing: IconButton(icon: const Icon(Icons.add_link), onPressed: () => _linkOrders(inv, orders))),
            if (orders.isEmpty) const ListTile(title: Text('Без нарядов (аванс)')),
            for (final o in orders)
              GestureDetector(
                onLongPress: () async {
                  if (await confirm(context, 'Убрать наряд № ${orderNo(o)} и его строки из счёта?')) {
                    await Repo.unlinkOrder(id, o['id'] as String);
                    _changed();
                  }
                },
                child: OrderTile(o: o),
              ),
            if (orders.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.sync),
                  label: const Text('Обновить строки из нарядов'),
                  onPressed: () async {
                    if (!await confirm(context, 'Перезаписать строки нарядов в счёте по текущему состоянию нарядов?')) {
                      return;
                    }
                    for (final o in orders) {
                      await Repo.linkOrder(id, o['id'] as String);
                    }
                    _changed();
                  },
                ),
              ),
            SectionTitle('Строки', trailing: IconButton(icon: const Icon(Icons.add), onPressed: () => _editLine(inv))),
            for (var i = 0; i < ls.length; i++)
              ListTile(
                dense: true,
                title: Text(ls[i]['description'] as String? ?? ''),
                subtitle: Text('${numStr(toD(ls[i]['qty']))} × ${money(toD(ls[i]['price']))}'),
                trailing: Text(money(lineSum(ls[i]))),
                onTap: () => _editLine(inv, index: i),
              ),
          ]),
        );
      },
    );
  }
}
