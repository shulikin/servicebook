// Снабжение: заявки на материалы, склад, поставщики, журнал закупок.
// Одна запись видна всем: ремонтник отметил «купил» — снабженец видит приход, бухгалтер — расход.
import 'package:flutter/material.dart';

import '../commands.dart';
import '../repo.dart';
import '../widgets.dart';
import 'common.dart';

/// Диалог покупки: сколько купили и у кого. null — отмена.
Future<({double qty, String? supplier})?> buyDialog(BuildContext context,
    {required String title, double? qty, bool askName = false, TextEditingController? name}) async {
  final q = TextEditingController(text: qty == null ? '' : numStr(qty));
  final sup = TextEditingController();
  final sups = await Repo.suppliers().catchError((_) => <Rec>[]);
  if (!context.mounted) return null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (askName && name != null) ...[
            TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Что купили (как договорились называть)')),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: q,
            autofocus: !askName,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Сколько',
              helperText: qty == null ? null : 'Больше, чем нужно в наряд, — остаток ляжет на склад',
            ),
          ),
          const SizedBox(height: 8),
          Autocomplete<String>(
            optionsBuilder: (v) => [
              for (final s in sups)
                if ('${s['name']}'.toLowerCase().contains(v.text.toLowerCase())) '${s['name']}'
            ],
            onSelected: (v) => sup.text = v,
            fieldViewBuilder: (ctx, c, f, _) => TextField(
              controller: c,
              focusNode: f,
              onChanged: (v) => sup.text = v,
              decoration: const InputDecoration(labelText: 'Где купили (необязательно)'),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Готово')),
      ],
    ),
  );
  if (ok != true) return null;
  final n = parseNum(q.text);
  if (n <= 0) return null;
  return (qty: n, supplier: sup.text.trim().isEmpty ? null : sup.text.trim());
}

/// Покупка впрок — сразу на склад.
Future<bool> buyToStockDialog(BuildContext context) async {
  final name = TextEditingController();
  final r = await buyDialog(context, title: 'Покупка на склад', askName: true, name: name);
  if (r == null || name.text.trim().isEmpty) return false;
  Repo.buyToStock(name.text, r.qty, supplier: r.supplier);
  return true;
}

/// Кнопка-действие для материала в заявке.
Future<bool> partAction(BuildContext context, Rec x, String to) async {
  final oid = x['orderId'] as String?;
  if (to == 'stock') {
    final r = await buyDialog(context,
        title: '${partStatus(x) == 'transit' ? 'Принял' : 'Купил'}: ${x['description']}',
        qty: oid == null ? toD(x['qty']) : orderQty(x));
    if (r == null) return false;
    await Repo.setPartStatus(oid, x, 'stock', qty: oid == null ? null : r.qty, supplier: r.supplier);
  } else {
    await Repo.setPartStatus(oid, x, to);
  }
  dataChanged();
  return true;
}

String _qty(Rec x) => numStr(x['orderId'] == null ? toD(x['qty']) : orderQty(x));

/// Заявки: что нужно купить и что едет.
class RequestsPage extends StatefulWidget {
  const RequestsPage({super.key});
  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  late Future<List<Rec>> _f = Repo.partsOverview();
  String _q = '';
  String _mode = 'order';

  void _reload() => setState(() => _f = Repo.partsOverview());

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Rec>>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Не удалось прочитать базу:\n${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!.where((x) => partStatus(x) != 'stock').toList();
          final toOrder = all.where((x) => partStatus(x) == 'order').toList();
          final transit = all.where((x) => partStatus(x) == 'transit').toList();
          final list = (_mode == 'order' ? toOrder : transit)
              .where((x) => matches(_q, ['${x['description']}', '${x['orderNo'] ?? ''}', '${x['customerName'] ?? ''}']))
              .toList();
          return ListView(children: [
            PageHead(
              title: 'Заявки',
              searchHint: 'Материал, наряд, заказчик',
              onSearch: (v) => setState(() => _q = v),
              filters: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'order', label: Text('Заказать (${toOrder.length})')),
                  ButtonSegment(value: 'transit', label: Text('Доставляется (${transit.length})')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              actions: [
                FilledButton.icon(
                  onPressed: () async {
                    if (await buyToStockDialog(context)) _reload();
                  },
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Покупка'),
                ),
              ],
            ),
            const PageNote('Материалы из открытых нарядов. «Заказал» — едет, «Купил» / «Принял» — материал на фирме, '
                'ремонтник может ставить. Под каждым действием — кто и когда.'),
            TableBox(
              empty: _mode == 'order' ? 'Заказывать нечего' : 'Ничего не едет',
              columns: const [
                DataColumn(label: Text('Материал')),
                DataColumn(label: Text('Кол-во'), numeric: true),
                DataColumn(label: Text('Наряд')),
                DataColumn(label: Text('Заказчик')),
                DataColumn(label: Text('Кто, когда')),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (final x in list)
                  DataRow(cells: [
                    DataCell(wrapCell('${x['description']}', bold: true)),
                    DataCell(Text(_qty(x))),
                    DataCell(Text(x['orderNo'] == null ? 'склад' : '№ ${x['orderNo']}')),
                    DataCell(wrapCell('${x['customerName'] ?? ''}', max: 200)),
                    DataCell(Text(partSign(x) ?? '')),
                    DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                      if (_mode == 'order')
                        OutlinedButton(
                          onPressed: () async {
                            if (await partAction(context, x, 'transit')) _reload();
                          },
                          child: const Text('Заказал'),
                        ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          if (await partAction(context, x, 'stock')) _reload();
                        },
                        child: Text(_mode == 'order' ? 'Купил' : 'Принял'),
                      ),
                    ])),
                  ]),
              ],
            ),
            const SizedBox(height: 24),
          ]);
        },
      );
}

/// Склад: что есть на фирме. Свободное и уже под нарядами (ещё не установлено).
class StockPage extends StatefulWidget {
  const StockPage({super.key});
  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  late Future<List<Rec>> _f = Repo.partsOverview();
  String _q = '';

  void _reload() => setState(() => _f = Repo.partsOverview());

  Future<void> _writeOff(Rec x) async {
    final q = TextEditingController(text: numStr(toD(x['qty'])));
    final why = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Списать: ${x['description']}'),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: q,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Сколько (есть ${numStr(toD(x['qty']))})')),
            const SizedBox(height: 8),
            TextField(controller: why, decoration: const InputDecoration(labelText: 'Причина (брак, потеря…)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Списать')),
        ],
      ),
    );
    final n = parseNum(q.text);
    if (ok != true || n <= 0) return;
    Repo.writeOff(x, n, why.text.trim());
    dataChanged();
    _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Rec>>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Не удалось прочитать базу:\n${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final onHand = snap.data!.where((x) => partStatus(x) == 'stock').toList();
          bool ok(Rec x) => matches(_q, ['${x['description']}', '${x['orderNo'] ?? ''}', '${x['customerName'] ?? ''}']);
          final free = onHand.where((x) => x['orderId'] == null && ok(x)).toList()
            ..sort((a, b) => '${a['description']}'.toLowerCase().compareTo('${b['description']}'.toLowerCase()));
          final reserved = onHand.where((x) => x['orderId'] != null && ok(x)).toList();
          return ListView(children: [
            PageHead(
              title: 'Склад',
              searchHint: 'Материал или наряд',
              onSearch: (v) => setState(() => _q = v),
              actions: [
                FilledButton.icon(
                  onPressed: () async {
                    if (await buyToStockDialog(context)) _reload();
                  },
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Покупка'),
                ),
              ],
            ),
            const PageNote('Склад условный: материал на фирме — у снабженца, в машине или у ремонтника. '
                'Отметка «установлен» в наряде — материал ушёл к заказчику.'),
            const Padding(padding: EdgeInsets.fromLTRB(24, 8, 24, 0), child: DlgTitle('Свободно')),
            TableBox(
              empty: 'Свободных материалов нет',
              columns: const [
                DataColumn(label: Text('Материал')),
                DataColumn(label: Text('Кол-во'), numeric: true),
                DataColumn(label: Text('Откуда')),
                DataColumn(label: Text('Кто, когда')),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (final x in free)
                  DataRow(cells: [
                    DataCell(wrapCell('${x['description']}', bold: true)),
                    DataCell(Text(numStr(toD(x['qty'])))),
                    DataCell(Text(x['fromOrder'] == null ? 'покупка' : 'остаток наряда № ${x['fromOrder']}')),
                    DataCell(Text(partSign(x) ?? '')),
                    DataCell(TextButton(onPressed: () => _writeOff(x), child: const Text('Списать'))),
                  ]),
              ],
            ),
            const Padding(
                padding: EdgeInsets.fromLTRB(24, 16, 24, 0), child: DlgTitle('Под нарядами — ещё не установлено')),
            TableBox(
              empty: 'Нет',
              columns: const [
                DataColumn(label: Text('Материал')),
                DataColumn(label: Text('Кол-во'), numeric: true),
                DataColumn(label: Text('Наряд')),
                DataColumn(label: Text('Заказчик')),
                DataColumn(label: Text('Кто, когда')),
              ],
              rows: [
                for (final x in reserved)
                  DataRow(cells: [
                    DataCell(wrapCell('${x['description']}', bold: true)),
                    DataCell(Text(numStr(toD(x['qty'])))),
                    DataCell(Text('№ ${x['orderNo']}')),
                    DataCell(wrapCell('${x['customerName'] ?? ''}', max: 200)),
                    DataCell(Text(partSign(x) ?? '')),
                  ]),
              ],
            ),
            const SizedBox(height: 24),
          ]);
        },
      );
}

/// Поставщики: где берём материалы.
class SuppliersPage extends StatefulWidget {
  const SuppliersPage({super.key});
  @override
  State<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends State<SuppliersPage> {
  late Future<(List<Rec>, List<Rec>)> _f = _load();
  String _q = '';

  Future<(List<Rec>, List<Rec>)> _load() async => (await Repo.suppliers(), await Repo.purchases());
  void _reload() => setState(() => _f = _load());

  Future<void> _edit([Rec? s]) async {
    final name = TextEditingController(text: s?['name'] as String? ?? '');
    final phone = TextEditingController(text: s?['phone'] as String? ?? '');
    final note = TextEditingController(text: s?['note'] as String? ?? '');
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s == null ? 'Новый поставщик' : 'Поставщик'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Название')),
            const SizedBox(height: 8),
            TextField(controller: phone, decoration: const InputDecoration(labelText: 'Телефон')),
            const SizedBox(height: 8),
            TextField(
                controller: note,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Что у них берём, адрес, заметки')),
          ]),
        ),
        actions: [
          if (s != null) TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('Сохранить')),
        ],
      ),
    );
    if (r == 'del' && s != null) {
      if (mounted && await confirm(context, 'Удалить поставщика ${s['name']}?')) Repo.deleteSupplier(s['id'] as String);
    } else if (r == 'ok' && name.text.trim().isNotEmpty) {
      final v = {
        'name': name.text.trim(),
        'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      };
      if (s == null) {
        Repo.addSupplier(v);
      } else {
        Repo.updateSupplier(s['id'] as String, v);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(List<Rec>, List<Rec>)>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Не удалось прочитать базу:\n${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (sups, buys) = snap.data!;
          final list = sups.where((s) => matches(_q, ['${s['name']}', '${s['phone'] ?? ''}', '${s['note'] ?? ''}'])).toList();
          List<Rec> of(Rec s) => buys
              .where((b) => '${b['supplier'] ?? ''}'.trim().toLowerCase() == '${s['name']}'.trim().toLowerCase())
              .toList();
          return ListView(children: [
            PageHead(
              title: 'Поставщики',
              searchHint: 'Название, телефон, товар',
              onSearch: (v) => setState(() => _q = v),
              actions: [
                FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Поставщик')),
              ],
            ),
            const PageNote('История — покупки, где в поле «Где купили» указан этот поставщик.'),
            TableBox(
              empty: 'Поставщиков пока нет',
              columns: const [
                DataColumn(label: Text('Название')),
                DataColumn(label: Text('Телефон')),
                DataColumn(label: Text('Заметки')),
                DataColumn(label: Text('Покупок'), numeric: true),
                DataColumn(label: Text('Последняя')),
              ],
              rows: [
                for (final s in list)
                  DataRow(onSelectChanged: (_) => _edit(s), cells: [
                    DataCell(wrapCell('${s['name']}', bold: true)),
                    DataCell(Text('${s['phone'] ?? ''}')),
                    DataCell(wrapCell('${s['note'] ?? ''}', max: 320)),
                    DataCell(Text('${of(s).length}')),
                    DataCell(Text(of(s).isEmpty
                        ? '—'
                        : '${fmtDate(of(s).first['date'] as String?)} · ${of(s).first['description']}')),
                  ]),
              ],
            ),
            const SizedBox(height: 24),
          ]);
        },
      );
}

/// Журнал закупок. Бухгалтер вписывает сумму и пометку.
class PurchasesPage extends StatefulWidget {
  final bool money;
  const PurchasesPage({super.key, this.money = false});
  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> {
  late Future<List<Rec>> _f = Repo.purchases();
  String _q = '';
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  void _reload() => setState(() => _f = Repo.purchases());

  Future<void> _edit(Rec p) async {
    final amount = TextEditingController(text: p['amount'] == null ? '' : numStr(toD(p['amount'])));
    final note = TextEditingController(text: p['note'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${p['byName']} · ${purchaseActNames[p['act']] ?? p['act']} · ${p['description']}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Сумма, ₾', helperText: 'Сколько заплатили за эту покупку'),
            ),
            const SizedBox(height: 8),
            TextField(controller: note, maxLines: 2, decoration: const InputDecoration(labelText: 'Пометка')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
        ],
      ),
    );
    if (ok != true) return;
    final a = amount.text.trim().isEmpty ? null : parseNum(amount.text);
    Repo.updatePurchase(p['id'] as String, {'amount': a, 'note': note.text.trim().isEmpty ? null : note.text.trim()});
    Repo.logChange('purchase', p['id'] as String,
        'Закупка «${p['description']}» (${p['byName']}): сумма ${a == null ? '—' : money(a)}');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _reload();
  }

  static const _months = [
    'январь', 'февраль', 'март', 'апрель', 'май', 'июнь',
    'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'
  ];

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Rec>>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Не удалось прочитать базу:\n${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final key = '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
          final list = snap.data!
              .where((p) => '${p['date'] ?? ''}'.startsWith(key))
              .where((p) => matches(_q, [
                    '${p['description']}',
                    '${p['byName']}',
                    '${p['orderNo'] ?? ''}',
                    '${p['customerName'] ?? ''}',
                    '${p['supplier'] ?? ''}'
                  ]))
              .toList();
          final sum = list.fold<double>(0, (s, p) => s + toD(p['amount']));
          final noSum = list.where((p) => p['amount'] == null && p['act'] != 'ordered' && p['act'] != 'writeoff').length;
          return ListView(children: [
            PageHead(
              title: 'Закупки',
              searchHint: 'Материал, кто, наряд, поставщик',
              onSearch: (v) => setState(() => _q = v),
              filters: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                    icon: const Icon(Icons.chevron_left)),
                Text('${_months[_month.month - 1]} ${_month.year}', style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(
                    onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                    icon: const Icon(Icons.chevron_right)),
              ]),
              actions: [
                FilledButton.icon(
                  onPressed: () async {
                    if (await buyToStockDialog(context)) _reload();
                  },
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Покупка'),
                ),
              ],
            ),
            PageNote(widget.money
                ? 'Записей: ${list.length} · сумма ${money(sum)}${noSum == 0 ? '' : ' · без суммы: $noSum'}. '
                    'Нажмите на строку, чтобы вписать сумму и пометку.'
                : 'Каждое действие с материалом: кто, что, сколько, для какого наряда. Суммы вписывает бухгалтер.'),
            TableBox(
              empty: 'За этот месяц записей нет',
              columns: [
                const DataColumn(label: Text('Дата')),
                const DataColumn(label: Text('Кто')),
                const DataColumn(label: Text('Действие')),
                const DataColumn(label: Text('Материал')),
                const DataColumn(label: Text('Кол-во'), numeric: true),
                const DataColumn(label: Text('Куда')),
                const DataColumn(label: Text('Где купили')),
                if (widget.money) const DataColumn(label: Text('Сумма'), numeric: true),
                const DataColumn(label: Text('Пометка')),
              ],
              rows: [
                for (final p in list)
                  DataRow(onSelectChanged: widget.money ? (_) => _edit(p) : null, cells: [
                    DataCell(Text(fmtDate(p['date'] as String?))),
                    DataCell(Text('${p['byName'] ?? ''}')),
                    DataCell(Text(purchaseActNames[p['act']] ?? '${p['act']}')),
                    DataCell(wrapCell('${p['description']}', bold: true)),
                    DataCell(Text(numStr(toD(p['qty'])))),
                    DataCell(wrapCell(_where(p), max: 260)),
                    DataCell(Text('${p['supplier'] ?? ''}')),
                    if (widget.money) DataCell(Text(p['amount'] == null ? '—' : money(toD(p['amount'])))),
                    DataCell(wrapCell('${p['note'] ?? ''}', max: 220)),
                  ]),
              ],
            ),
            const SizedBox(height: 24),
          ]);
        },
      );

  /// «наряд № 26-0005 (2), склад 8» — куда ушло купленное.
  static String _where(Rec p) {
    if (p['act'] == 'writeoff') return 'списано со склада';
    if (p['orderNo'] == null) return 'на склад';
    final q = toD(p['qty']);
    final inOrder = p['inOrder'] == null ? q : toD(p['inOrder']);
    final spare = q - inOrder;
    return 'наряд № ${p['orderNo']}${p['customerName'] == null ? '' : ' · ${p['customerName']}'}'
        '${spare > 0.0001 ? ' (${numStr(inOrder)}), склад ${numStr(spare)}' : ''}';
  }
}
