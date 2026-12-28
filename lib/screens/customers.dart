import 'package:flutter/material.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../pdf_doc.dart';
import '../repo.dart';
import '../send.dart';
import '../widgets.dart';
import 'equipment.dart';
import 'home.dart';
import '../roles.dart';
import 'invoice.dart';
import 'object.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _q = '';

  Future<void> _add() async {
    final name = await askText(context, 'Новый заказчик');
    if (name == null || name.isEmpty || !mounted) return;
    final type = await pickFrom<String>(context, 'Тип', [('Организация', 'org'), ('Физлицо', 'person')]) ?? 'org';
    final id = Repo.createCustomer(name, type: type);
    dataChanged();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerScreen(customerId: id)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Заказчики')),
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.person_add)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Поиск'),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: dataVersion,
            builder: (context, _) => FutureBuilder(
              future: Repo.customers(),
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text('Ошибка: ${snap.error}'));
                final list = (snap.data ?? []).where((c) => (c['name'] as String).toLowerCase().contains(_q)).toList();
                if (list.isEmpty) return const Center(child: Text('Заказчиков нет'));
                return ListView(children: [
                  for (final c in list)
                    ListTile(
                      leading: Icon(c['type'] == 'person' ? Icons.person : Icons.business),
                      title: Text(c['name'] as String),
                      subtitle: !showMoney
                          ? null
                          : FutureBuilder(
                              future: Repo.balance(c['id'] as String),
                              builder: (_, b) => b.hasData ? BalanceView(b.data!) : const SizedBox.shrink(),
                            ),
                      onTap: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => CustomerScreen(customerId: c['id'] as String))),
                    ),
                ]);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

/// Карточка заказчика: реквизиты, баланс, объекты → оборудование, наряды, счета, деньги.
class CustomerScreen extends StatefulWidget {
  final String customerId;
  const CustomerScreen({super.key, required this.customerId});
  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  String get id => widget.customerId;

  void _changed() {
    dataChanged();
    if (mounted) setState(() {});
  }

  Future<void> _edit(Rec c, String field, String title, {TextInputType? keyboard}) async {
    final v = await askText(context, title, initial: c[field] as String? ?? '', keyboard: keyboard);
    if (v == null) return;
    if (field == 'name' && v.isEmpty) return;
    Repo.updateCustomer(id, {field: v.isEmpty ? null : v});
    _changed();
  }

  /// Поступление денег — отдельный экран: сумма, способ, по какому счёту, комментарий.
  Future<void> _payment() async {
    final unpaid = <Rec>[];
    for (final i in await Repo.invoices(customerId: id)) {
      if (await Repo.invoiceStatus(i) != 'paid') unpaid.add(i);
    }
    if (!mounted) return;
    final amount = TextEditingController();
    final note = TextEditingController();
    var method = 'cash';
    var invoiceId = '-';
    double? d(String v) => double.tryParse(v.replaceAll(',', '.').replaceAll(' ', '').trim());
    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => FormDialog(
          title: const Text('Поступление'),
          content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: amount,
              autofocus: true,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              decoration: const InputDecoration(labelText: 'Сумма, ₾'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 14),
            FieldBox(
              label: 'Способ',
              child: RadioGroup<String>(
                groupValue: method,
                onChanged: (v) => setD(() => method = v ?? method),
                child: const Column(children: [
                  RadioListTile<String>(value: 'cash', contentPadding: EdgeInsets.zero, title: Text('Наличные')),
                  RadioListTile<String>(value: 'bank', contentPadding: EdgeInsets.zero, title: Text('Безнал')),
                ]),
              ),
            ),
            if (unpaid.isNotEmpty) ...[
              const SizedBox(height: 14),
              FieldBox(label: 'По счёту', child: RadioGroup<String>(
                groupValue: invoiceId,
                onChanged: (v) => setD(() => invoiceId = v ?? invoiceId),
                child: Column(children: [
                  const RadioListTile<String>(
                      value: '-', contentPadding: EdgeInsets.zero, title: Text('Без счёта (на баланс)')),
                  for (final i in unpaid)
                    RadioListTile<String>(
                      value: i['id'] as String,
                      contentPadding: EdgeInsets.zero,
                      title: Text('Счёт № ${invoiceNo(i)} от ${fmtDate(i['date'] as String?)}'),
                      subtitle: Text(money(Repo.invoiceTotal(i))),
                    ),
                ]),
              )),
            ],
            const SizedBox(height: 14),
            CommentField(controller: note, label: 'Комментарий (необязательно)'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
          ],
        ),
      ),
    );
    final a = d(amount.text);
    if (res != 'ok' || a == null || a <= 0) return;
    Repo.addPayment(id, a, method,
        invoiceId: invoiceId == '-' ? null : invoiceId, note: note.text.trim().isEmpty ? null : note.text.trim());
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: () async {
        final objs = await Repo.objects(id);
        final eq = await Repo.equipmentList(customerId: id);
        return [
          await Repo.customer(id),
          showMoney ? await Repo.balance(id) : BalanceInfo(0, 0, 0),
          objs,
          eq,
          await Repo.orders(customerId: id),
          showMoney ? await Repo.invoices(customerId: id) : <Rec>[],
          showMoney ? await Repo.ledger(id) : <Rec>[],
        ];
      }(),
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(body: Center(child: Text('Ошибка: ${snap.error}')));
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final c = snap.data![0] as Rec?;
        if (c == null) return const Scaffold(body: Center(child: Text('Не найден')));
        final bal = snap.data![1] as BalanceInfo;
        final objs = snap.data![2] as List<Rec>;
        final eq = snap.data![3] as List<Rec>;
        final orders = snap.data![4] as List<Rec>;
        final invoices = snap.data![5] as List<Rec>;
        final led = snap.data![6] as List<Rec>;
        return Scaffold(
          appBar: AppBar(title: Text(c['name'] as String)),
          body: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
            // деньги (баланс, счета, оплаты) — у бухгалтера в версии для ПК
            if (showMoney) Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Баланс',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  bal.state == null
                      ? Text('0 ₾', style: Theme.of(context).textTheme.headlineSmall)
                      : BalanceView(bal, big: true),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: FilledButton.tonal(onPressed: _payment, child: const Text('+ Поступление')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final inv = await createInvoiceFlow(context, id);
                          if (inv != null && context.mounted) {
                            await Navigator.push(
                                context, MaterialPageRoute(builder: (_) => InvoiceScreen(invoiceId: inv)));
                          }
                          _changed();
                        },
                        child: const Text('Выставить счёт'),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
            Card(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(title: const Text('Название'), subtitle: Text(c['name'] as String), onTap: () => _edit(c, 'name', 'Название')),
            ListTile(
              title: const Text('Тип'),
              subtitle: Text(c['type'] == 'person' ? 'Физлицо' : 'Организация'),
              onTap: () {
                Repo.updateCustomer(id, {'type': c['type'] == 'person' ? 'org' : 'person'});
                _changed();
              },
            ),
            ListTile(
                title: const Text('Налоговый номер / ID'),
                subtitle: Text(c['taxId'] as String? ?? '—'),
                onTap: () => _edit(c, 'taxId', 'Налоговый номер / ID', keyboard: TextInputType.number)),
            ListTile(
                title: const Text('Телефон'),
                subtitle: Text(c['phone'] as String? ?? '—'),
                onTap: () => _edit(c, 'phone', 'Телефон', keyboard: TextInputType.phone)),
            ListTile(
                title: const Text('E-mail (необязательно)'),
                subtitle: Text(c['email'] as String? ?? '—'),
                onTap: () => _edit(c, 'email', 'E-mail', keyboard: TextInputType.emailAddress)),
            ListTile(
              title: const Text('Кредитный лимит'),
              subtitle: Text('можно уйти в минус до ${money(toD(c['creditLimit']))}'),
              onTap: () async {
                final v = await askNumber(context, 'Кредитный лимит, ₾', initial: toD(c['creditLimit']));
                if (v != null) Repo.updateCustomer(id, {'creditLimit': v});
                _changed();
              },
            ),
              ]),
            ),
            // объекты и оборудование на них
            SectionTitle('Объекты и оборудование',
                trailing: IconButton(
                  icon: const Icon(Icons.add_location_alt_outlined),
                  onPressed: () async {
                    final n = await askText(context, 'Новый объект');
                    if (n != null && n.isNotEmpty) Repo.createObject(id, n);
                    _changed();
                  },
                )),
            for (final o in objs)
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(o['name'] as String, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: o['address'] == null ? null : Text(o['address'] as String),
                    trailing: IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      tooltip: 'Добавить оборудование',
                      onPressed: () async {
                        final n = await askText(context, 'Оборудование на «${o['name']}»',
                            hint: 'например, болгарка Makita 9558');
                        if (n != null && n.isNotEmpty) Repo.createEquipment(id, o['id'] as String, n);
                        _changed();
                      },
                    ),
                    onTap: () async {
                      await Navigator.push(
                          context, MaterialPageRoute(builder: (_) => ObjectScreen(objectId: o['id'] as String)));
                      _changed();
                    },
                  ),
                  for (final e in eq.where((e) => e['objectId'] == o['id']))
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 56, right: 16),
                      leading: const Icon(Icons.build_circle_outlined, size: 20),
                      title: Text(e['name'] as String),
                      subtitle: Text([
                        if (e['serial'] != null) 'S/N ${e['serial']}',
                        e['ownNo'] ?? 'номер присвоится при синхронизации',
                      ].join(' · ')),
                      onTap: () async {
                        await Navigator.push(context,
                            MaterialPageRoute(builder: (_) => EquipmentScreen(equipmentId: e['id'] as String)));
                        _changed();
                      },
                    ),
                ]),
              ),
            SectionTitle('Наряды · ${orders.length}'),
            for (final o in orders.take(20)) OrderTile(o: o),
            if (showMoney) ...[
            SectionTitle('Счета',
                trailing: IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    final inv = await createInvoiceFlow(context, id);
                    if (inv != null && context.mounted) {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceScreen(invoiceId: inv)));
                    }
                    _changed();
                  },
                )),
            for (final inv in invoices) InvoiceTile(inv: inv, onReturn: _changed),
            const SectionTitle('Движение по счёту'),
            if (led.isEmpty) const ListTile(title: Text('—')),
            for (final l in led)
              ListTile(
                dense: true,
                title: Text(l['note'] as String? ?? ''),
                subtitle: Text(fmtDate(l['date'] as String?)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${toD(l['amount']) > 0 ? '+' : '−'}${money(toD(l['amount']).abs())}'),
                  if (l['paymentId'] != null)
                    IconButton(
                      icon: const Icon(Icons.receipt_long),
                      tooltip: 'Отправить квитанцию',
                      onPressed: () => sendDocument(context, DocRef('receipt', l['paymentId'] as String), id),
                    ),
                ]),
              ),
            ],
          ]),
        );
      },
    );
  }
}
