import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../pc_split.dart';
import '../repo.dart';
import '../settings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'order.dart';
import 'writeoff.dart';

/// Вкладка «Материалы»: все неустановленные материалы из открытых нарядов и склада.
/// Статусы: 🔴 Заказать → 🟡 Доставляется → 🟢 На складе. Установленная (✔ в наряде) отсюда уходит.
class PartsScreen extends StatefulWidget {
  const PartsScreen({super.key});
  @override
  State<PartsScreen> createState() => _PartsScreenState();
}

class _PartsScreenState extends State<PartsScreen> {
  String _filter = 'all'; // all | order | transit | stock
  String _sort = 'status'; // status | order | customer | name
  String _q = '';
  final Set<String> _sel = {};
  List<Rec>? _items;
  Object? _error;

  static String _key(Rec x) => x['orderId'] == null ? 'stock/${x['id']}' : '${x['orderId']}/${x['id']}';

  @override
  void initState() {
    super.initState();
    dataVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await Repo.partsOverview();
      if (!mounted) return;
      setState(() {
        _items = list;
        _error = null;
        _sel.removeWhere((k) => !list.any((x) => _key(x) == k));
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _setStatus(Iterable<Rec> items, String st) {
    for (final x in items) {
      // смена статуса подписывается («Алексей · купил 30.12») и пишется в «Закупки»
      Repo.setPartStatus(x['orderId'] as String?, x, st);
    }
    _sel.clear();
    dataChanged();
  }

  List<Rec> _shown() {
    var list = List<Rec>.of(_items ?? []);
    if (_filter != 'all') list = list.where((x) => partStatus(x) == _filter).toList();
    if (_q.isNotEmpty) {
      list = list
          .where((x) => '${x['description']} ${x['orderNo'] ?? 'склад'} ${x['customerName'] ?? ''}'
              .toLowerCase()
              .contains(_q))
          .toList();
    }
    int byName(Rec a, Rec b) =>
        (a['description'] as String).toLowerCase().compareTo((b['description'] as String).toLowerCase());
    int byStatus(Rec a, Rec b) => partStatuses.indexOf(partStatus(a)).compareTo(partStatuses.indexOf(partStatus(b)));
    int byOrder(Rec a, Rec b) => ((a['orderNo'] as String?) ?? '~').compareTo((b['orderNo'] as String?) ?? '~');
    int byCustomer(Rec a, Rec b) =>
        ((a['customerName'] as String?) ?? '~').compareTo((b['customerName'] as String?) ?? '~');
    list.sort((a, b) {
      final first = switch (_sort) {
        'order' => byOrder(a, b),
        'customer' => byCustomer(a, b),
        'name' => byName(a, b),
        _ => byStatus(a, b),
      };
      return first != 0 ? first : byName(a, b);
    });
    return list;
  }

  /// Список к закупке (всё со статусом «Заказать») — в буфер обмена, чтобы вставить в мессенджер.
  Future<void> _copyToOrder() async {
    final list = (_items ?? []).where((x) => partStatus(x) == 'order').toList();
    if (list.isEmpty) {
      toast(context, 'Заказывать нечего');
      return;
    }
    // одинаковые названия складываем
    final sum = <String, double>{};
    for (final x in list) {
      final n = (x['description'] as String).trim();
      sum[n] = (sum[n] ?? 0) + (x['orderId'] == null ? toD(x['qty']) : orderQty(x));
    }
    final text = [
      'Заказать:',
      for (final e in sum.entries) '• ${e.key} — ${numStr(e.value)} шт.',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Скопировано'),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  /// Материал впрок (на склад) — новая или правка.
  Future<void> _stockDialog({Rec? item}) async {
    final desc = TextEditingController(text: item?['description'] as String? ?? '');
    final qty = TextEditingController(text: item == null ? '1' : numStr(toD(item['qty'])));
    final buy = TextEditingController(text: item?['buyPrice'] == null ? '' : numStr(toD(item!['buyPrice'])));
    final comment = TextEditingController(text: item?['comment'] as String? ?? '');
    var status = item == null ? 'order' : partStatus(item);
    double? d(String v) => safeNum(v);
    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => FormDialog(
          title: Text(item == null ? 'Материал на склад' : 'Склад'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              VoiceField(controller: desc, label: 'Материал'),
              TextField(
                  controller: qty,
                  decoration: const InputDecoration(labelText: 'Количество'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              TextField(
                  controller: buy,
                  decoration: const InputDecoration(labelText: 'Закупка за шт., ₾ 🔒'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              const SizedBox(height: 12),
              FieldBox(label: 'Статус', child: RadioGroup<String>(
                groupValue: status,
                onChanged: (v) => setD(() => status = v ?? status),
                child: Column(children: [
                  for (final st in partStatuses)
                    RadioListTile<String>(
                      value: st,
                      contentPadding: EdgeInsets.zero,
                      title: Text(partStatusNames[st]!),
                      secondary: Icon(Icons.circle, size: 14, color: _statusColors(st).$1),
                    ),
                ]),
              )),
              const SizedBox(height: 8),
              CommentField(controller: comment, label: 'Расшифровка (артикул, где купил) 🔒'),
            ]),
          ),
          actions: [
            if (item != null) TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
          ],
        ),
      ),
    );
    if (res == 'del' && item != null) {
      if (mounted && await confirm(context, 'Удалить со склада?')) Repo.deleteStock(item['id'] as String);
    } else if (res == 'ok' && desc.text.trim().isNotEmpty) {
      final v = <String, dynamic>{
        'description': desc.text.trim(),
        'qty': d(qty.text) ?? 1,
        'buyPrice': d(buy.text),
        'pstatus': status,
        'comment': comment.text.trim().isEmpty ? null : comment.text.trim(),
      };
      if (item == null) {
        if (status == 'stock') {
          // покупка впрок — сразу на склад, запись в «Закупки»
          Repo.buyToStock(v['description'] as String, toD(v['qty']), comment: v['comment'] as String?);
        } else {
          final nid = Repo.addStock({...v, 'pstatus': 'order'});
          if (status != 'order') await Repo.setPartStatus(null, {...v, 'id': nid, 'pstatus': 'order'}, status);
        }
      } else {
        Repo.updateStock(item['id'] as String, {...v, 'pstatus': partStatus(item)});
        if (Repo.partAct(partStatus(item), status) != null) {
          await Repo.setPartStatus(null, {...item, ...v, 'pstatus': partStatus(item)}, status);
        }
      }
    }
    dataChanged();
  }

  /// Нажатие на материал — её карточка (наряд или склад).
  Future<void> _open(Rec x) async {
    if (x['orderId'] == null) {
      await _stockDialog(item: x);
    } else {
      await _partDialog(x);
    }
  }

  /// Стрелка › — переход в наряд.
  Future<void> _goOrder(Rec x) async {
    await openPage(context, OrderScreen(orderId: x['orderId'] as String));
    dataChanged();
  }

  /// Карточка материалы из наряда: название, количество, закупка, наценка, цена, статус, расшифровка.
  Future<void> _partDialog(Rec x) async {
    final s = Settings.instance;
    final desc = TextEditingController(text: x['description'] as String? ?? '');
    final qty = TextEditingController(text: numStr(toD(x['qty'])));
    final oqty = TextEditingController(text: numStr(orderQty(x)));
    final buy = TextEditingController(text: x['buyPrice'] == null ? '' : numStr(toD(x['buyPrice'])));
    final markup = TextEditingController(text: numStr(x['markup'] == null ? s.markup : toD(x['markup'])));
    final price = TextEditingController(text: numStr(toD(x['price'])));
    final comment = TextEditingController(text: x['comment'] as String? ?? '');
    var status = partStatus(x);
    var source = x['priceSource'] as String?;
    double? d(String v) => safeNum(v);
    void fromBuy() {
      final b = d(buy.text), m = d(markup.text);
      if (b != null && m != null) price.text = numStr(double.parse((b * (1 + m / 100)).toStringAsFixed(2)));
    }

    void fromPrice() {
      final b = d(buy.text), pr = d(price.text);
      if (b != null && b > 0 && pr != null) markup.text = numStr(double.parse(((pr / b - 1) * 100).toStringAsFixed(1)));
    }

    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => FormDialog(
          title: Text('Материал · № ${x['orderNo']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (x['customerName'] != null)
                Text(x['customerName'] as String, style: Theme.of(ctx).textTheme.bodySmall),
              VoiceField(controller: desc, label: 'Материал'),
              const SizedBox(height: 14),
              TextField(
                  controller: qty,
                  decoration: const InputDecoration(labelText: 'В наряд, шт.'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setD(() {})),
              const SizedBox(height: 14),
              TextField(
                  controller: oqty,
                  decoration: const InputDecoration(labelText: 'Заказать, шт.'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setD(() {})),
              Builder(builder: (_) {
                final q = d(qty.text) ?? 0, oq = d(oqty.text) ?? 0;
                return oq > q
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('${numStr(oq - q)} шт. после закрытия наряда уйдёт на склад 📦',
                            style: Theme.of(ctx).textTheme.bodySmall),
                      )
                    : const SizedBox.shrink();
              }),
              const SizedBox(height: 14),
              TextField(
                controller: buy,
                decoration: const InputDecoration(labelText: 'Закупка, ₾ 🔒'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setD(fromBuy),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: markup,
                decoration: const InputDecoration(labelText: 'Наценка, %'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setD(fromBuy),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: price,
                decoration: const InputDecoration(labelText: 'Цена для заказчика, ₾'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setD(() {
                  source = 'manual';
                  fromPrice();
                }),
              ),
              const SizedBox(height: 12),
              FieldBox(label: 'Статус', child: RadioGroup<String>(
                groupValue: status,
                onChanged: (v) => setD(() => status = v ?? status),
                child: Column(children: [
                  for (final st in partStatuses)
                    RadioListTile<String>(
                      value: st,
                      contentPadding: EdgeInsets.zero,
                      title: Text(partStatusNames[st]!),
                      secondary: Icon(Icons.circle, size: 14, color: _statusColors(st).$1),
                    ),
                ]),
              )),
              const SizedBox(height: 8),
              CommentField(controller: comment, label: 'Расшифровка (артикул, где купил) 🔒'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
          ],
        ),
      ),
    );
    final oid = x['orderId'] as String, lid = x['id'] as String;
    if (res == 'del') {
      if (!mounted) return;
      if (partStatus(x) != 'order') {
        final v = await pickFrom<String>(context, 'Удалить из наряда № ${x['orderNo']}', [
          ('Перенести ${numStr(orderQty(x))} шт. на склад 📦', 'stock'),
          ('Просто удалить', 'del'),
        ]);
        if (v == null) return;
        if (v == 'stock') Repo.lineToStock(x);
        Repo.deleteLine(oid, lid);
      } else if (await confirm(context, 'Удалить материал из наряда № ${x['orderNo']}?')) {
        Repo.deleteLine(oid, lid);
      }
    } else if (res == 'ok' && desc.text.trim().isNotEmpty) {
      final q = d(qty.text) ?? 1;
      final oq = d(oqty.text);
      Repo.updateLine(oid, lid, {
        'description': desc.text.trim(),
        'qty': q,
        'orderQty': oq != null && oq > q ? oq : null,
        'buyPrice': d(buy.text),
        'markup': d(markup.text),
        'price': d(price.text) ?? 0,
        'priceSource': source ?? 'manual',
        'pstatus': partStatus(x),
        'comment': comment.text.trim().isEmpty ? null : comment.text.trim(),
      });
      if (Repo.partAct(partStatus(x), status) != null) {
        await Repo.setPartStatus(oid, {...x, 'qty': q, 'pstatus': partStatus(x)}, status);
      }
    }
    dataChanged();
  }

  Future<void> _statusOne(Rec x) async {
    final v = await pickFrom<String>(context, x['description'] as String, [
      for (final st in partStatuses) ('${partStatusIcons[st]} ${partStatusNames[st]}', st),
      if (partStatus(x) == 'stock') ('⚠️ Брак / списать', 'writeoff'),
    ]);
    if (v == null) return;
    if (v == 'writeoff') {
      if (!mounted) return;
      await writeOffDialog(context, x);
      return;
    }
    if (v == 'stock' && partStatus(x) != 'stock' && x['orderId'] != null) {
      if (!mounted) return;
      final q = await askNumber(context, 'Сколько купили? В наряд нужно ${numStr(toD(x['qty']))}', initial: orderQty(x));
      if (q == null || q <= 0) return;
      await Repo.setPartStatus(x['orderId'] as String, x, v, qty: q);
      dataChanged();
      return;
    }
    _setStatus([x], v);
  }

  /// (точка, текст, фон) для статуса.
  static (Color, Color, Color) _statusColors(String st) => switch (st) {
        'transit' => (AppColors.amber, AppColors.amberFg, AppColors.amberBg),
        'stock' => (AppColors.green, AppColors.greenFg, AppColors.greenBg),
        _ => (AppColors.red, AppColors.redFg, AppColors.redBg),
      };

  /// Значок статуса: заказать — корзина, доставляется — грузовик, на складе — склад.
  static IconData _statusIcon(String st) => switch (st) {
        'transit' => Icons.local_shipping_outlined,
        'stock' => Icons.warehouse_outlined,
        _ => Icons.shopping_cart_outlined,
      };

  static Widget _dot(Color c, double size) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: c, shape: BoxShape.circle));

  Widget _row(Rec x, bool selecting, ColorScheme cs) {
    final key = _key(x);
    void toggle() => setState(() => _sel.contains(key) ? _sel.remove(key) : _sel.add(key));
    return ListTile(
      selected: _sel.contains(key),
      selectedTileColor: cs.secondaryContainer,
      contentPadding: const EdgeInsets.only(left: 4, right: 4),
      leading: selecting
          ? Checkbox(value: _sel.contains(key), onChanged: (_) => toggle())
          : IconButton(
              tooltip: 'Статус: ${partStatusNames[partStatus(x)]}',
              icon: _dot(_statusColors(partStatus(x)).$1, 12),
              onPressed: () => _statusOne(x),
            ),
      title: Text(x['description'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text([
        x['orderId'] != null && spareQty(x) > 0
            ? '${numStr(orderQty(x))} шт. (${numStr(toD(x['qty']))} в наряд, ${numStr(spareQty(x))} на склад)'
            : '${numStr(toD(x['qty']))} шт.',
        if (x['buyPrice'] != null) '${money(toD(x['buyPrice']))} 🔒',
        x['orderId'] == null
            ? 'склад${x['fromOrder'] == null ? '' : ' (остаток № ${x['fromOrder']})'}'
            : '№ ${x['orderNo']}${x['customerName'] == null ? '' : ' · ${x['customerName']}'}',
      ].join(' · ')),
      trailing: x['orderId'] == null || selecting
          ? null
          : IconButton(
              tooltip: 'Открыть наряд',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _goOrder(x),
            ),
      onTap: selecting ? toggle : () => _open(x),
      onLongPress: () => setState(() => _sel.add(key)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = _items;
    final shown = _shown();
    final selecting = _sel.isNotEmpty;
    final counts = {for (final st in partStatuses) st: (items ?? []).where((x) => partStatus(x) == st).length};

    return Scaffold(
      appBar: selecting
          ? AppBar(
              leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_sel.clear)),
              title: Text('Выбрано: ${_sel.length}'),
              actions: [
                for (final st in partStatuses)
                  IconButton(
                    tooltip: partStatusNames[st],
                    icon: _dot(_statusColors(st).$1, 16),
                    onPressed: () => _setStatus((items ?? []).where((x) => _sel.contains(_key(x))), st),
                  ),
              ],
            )
          : AppBar(
              title: const Text('Материалы'),
              actions: [
                IconButton(
                    tooltip: 'Список к закупке', icon: const Icon(Icons.copy_all), onPressed: _copyToOrder),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.sort),
                  tooltip: 'Сортировка',
                  initialValue: _sort,
                  onSelected: (v) => setState(() => _sort = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'status', child: Text('По статусу')),
                    PopupMenuItem(value: 'order', child: Text('По наряду')),
                    PopupMenuItem(value: 'customer', child: Text('По заказчику')),
                    PopupMenuItem(value: 'name', child: Text('По названию')),
                  ],
                ),
              ],
            ),
      floatingActionButton: selecting
          ? null
          : FloatingActionButton(
              tooltip: 'Материал на склад',
              onPressed: () => _stockDialog(),
              child: const Icon(Icons.add),
            ),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Tooltip(
                message: 'Все',
                child: ChoiceChip(
                  avatar: Icon(Icons.format_list_bulleted,
                      size: 20, color: _filter == 'all' ? cs.surface : cs.onSurface),
                  label: Text('${items?.length ?? 0}', semanticsLabel: 'Все: ${items?.length ?? 0}'),
                  selected: _filter == 'all',
                  selectedColor: cs.onSurface,
                  labelStyle: TextStyle(
                      color: _filter == 'all' ? cs.surface : cs.onSurface, fontWeight: FontWeight.w800),
                  onSelected: (_) => setState(() => _filter = 'all'),
                ),
              ),
            ),
            for (final st in partStatuses)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Tooltip(
                  message: partStatusNames[st]!,
                  child: ChoiceChip(
                    avatar: Icon(_statusIcon(st), size: 20, color: _statusColors(st).$2),
                    label: Text('${counts[st]}', semanticsLabel: '${partStatusNames[st]}: ${counts[st]}'),
                    selected: _filter == st,
                    backgroundColor: _statusColors(st).$3,
                    selectedColor: _statusColors(st).$3,
                    side: _filter == st ? BorderSide(color: _statusColors(st).$2, width: 2) : BorderSide.none,
                    labelStyle: TextStyle(color: _statusColors(st).$2, fontWeight: FontWeight.w800),
                    onSelected: (_) => setState(() => _filter = _filter == st ? 'all' : st),
                  ),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Материал, наряд, заказчик'),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: _error != null
              ? Center(child: Text('Ошибка: $_error'))
              : items == null
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                      ? const Center(
                          child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Пусто. Здесь появляются материалы из открытых нарядов, пока они не использованы, '
                              'и материалы на складе (＋).', textAlign: TextAlign.center),
                        ))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
                            if (_sort == 'status') ...[
                              for (final st in partStatuses)
                                if (shown.any((x) => partStatus(x) == st)) ...[
                                  GroupLabel(partStatusNames[st]!, color: _statusColors(st).$2),
                                  Card(
                                    child: Column(children: [
                                      for (final (i, x) in shown.where((x) => partStatus(x) == st).indexed) ...[
                                        if (i > 0) const Divider(indent: 16, endIndent: 16),
                                        _row(x, selecting, cs),
                                      ],
                                    ]),
                                  ),
                                ],
                            ] else
                              Card(
                                child: Column(children: [
                                  for (final (i, x) in shown.indexed) ...[
                                    if (i > 0) const Divider(indent: 16, endIndent: 16),
                                    _row(x, selecting, cs),
                                  ],
                                ]),
                              ),
                          ]),
                        ),
        ),
      ]),
    );
  }
}
