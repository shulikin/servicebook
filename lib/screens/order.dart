import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../gemini.dart';
import '../pdf_doc.dart';
import '../repo.dart';
import '../theme.dart';
import '../send.dart';
import '../settings.dart';
import '../widgets.dart';
import 'close_order.dart';
import 'customers.dart';
import 'equipment.dart';
import '../roles.dart';
import 'invoice.dart';
import 'object.dart';
import 'writeoff.dart';

const sourceNames = {'list': 'прайс', 'ai': 'ИИ, оценка', 'manual': 'вручную', 'km': 'по км', 'stock': 'со склада'};

/// Фото с камеры в папку приложения: <номер>_<дата>_<n>.jpg
Future<String?> takePhoto(Rec order) async {
  final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1600);
  if (x == null) return null;
  final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'photos'));
  await dir.create(recursive: true);
  final base = '${orderNo(order)}_${DateFormat('yyyy-MM-dd').format(DateTime.now())}';
  var n = 1;
  String path;
  do {
    path = p.join(dir.path, '${base}_${n.toString().padLeft(2, '0')}.jpg');
    n++;
  } while (await File(path).exists());
  await File(x.path).copy(path);
  return path;
}

/// Подсказка цены: свой прайс, иначе оценка ИИ.
Future<({double price, double? buy, String source, String note})?> suggestPrice(
    BuildContext context, String kind, String desc, String? equipment) async {
  final known = await Repo.lookupPrice(kind, desc);
  if (known != null) {
    return (
      price: toD(known['price']),
      buy: (known['buyPrice'] as num?)?.toDouble(),
      source: 'list',
      note: 'из прайса'
    );
  }
  try {
    final e = await Gemini.estimatePrice(kind: kind, description: desc, equipment: equipment);
    final range = (e.min != null && e.max != null) ? ' (${numStr(e.min!)}–${numStr(e.max!)} ₾)' : '';
    return (price: e.price, buy: null, source: 'ai', note: 'ИИ: ${e.note}$range');
  } catch (err) {
    if (context.mounted) toast(context, '$err');
    return null;
  }
}

/// Подсказка времени работы: свой прайс (типовые часы), иначе оценка ИИ.
Future<({double hours, String source, String note})?> suggestHours(
    BuildContext context, String desc, String? equipment) async {
  final known = await Repo.lookupPrice('work', desc);
  if (known != null && known['hours'] != null) {
    return (hours: toD(known['hours']), source: 'list', note: 'из прайса');
  }
  try {
    final e = await Gemini.estimateHours(description: desc, equipment: equipment);
    final range = (e.min != null && e.max != null) ? ' (${numStr(e.min!)}–${numStr(e.max!)} ч)' : '';
    return (hours: e.hours, source: 'ai', note: 'ИИ: ${e.note}$range');
  } catch (err) {
    if (context.mounted) toast(context, '$err');
    return null;
  }
}

class OrderScreen extends StatefulWidget {
  final String orderId;
  final bool isNew;
  const OrderScreen({super.key, required this.orderId, this.isNew = false});
  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  String get id => widget.orderId;
  Rec? _o;
  List<Rec> _ls = [];

  void _changed() {
    dataChanged();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    // пустой новый наряд, из которого вышли, не сохраняем
    final o = _o;
    if (widget.isNew &&
        o != null &&
        o['customerId'] == null &&
        (o['comment'] as String?) == null &&
        _ls.isEmpty) {
      Repo.updateOrder(id, {'deleted': true});
      dataChanged();
    }
    super.dispose();
  }

  // ───────── строки ─────────

  /// Материал (и старая работа с фиксированной ценой): закупка, наценка, цена, статус.
  Future<void> _lineDialog(Rec o, {Rec? line, required String kind}) async {
    final s = Settings.instance;
    final isPart = kind == 'part';
    final desc = TextEditingController(text: line?['description'] as String? ?? '');
    final qty = TextEditingController(text: line == null ? '1' : numStr(toD(line['qty'])));
    final oqty = TextEditingController(text: line == null || spareQty(line) <= 0 ? '' : numStr(orderQty(line)));
    final buy = TextEditingController(text: line?['buyPrice'] == null ? '' : numStr(toD(line!['buyPrice'])));
    final markup = TextEditingController(
        text: numStr(line?['markup'] == null ? s.markup : toD(line!['markup'])));
    final price = TextEditingController(text: line == null ? '' : numStr(toD(line['price'])));
    final war = TextEditingController(text: line?['warrantyMonths'] == null ? '' : '${line!['warrantyMonths']}');
    final comment = TextEditingController(text: line?['comment'] as String? ?? '');
    String? source = line?['priceSource'] as String?;
    String hint = source == null ? '' : (sourceNames[source] ?? '');
    String status = line == null ? 'order' : partStatus(line);
    var loading = false;
    List<Rec> matches = [];
    final eqText = (o['equipment'] as List? ?? []).map((e) => (e as Map)['name']).join(', ');
    double? d(String v) => safeNum(v);
    void fromBuy() {
      final b = d(buy.text), m = d(markup.text);
      if (b != null && m != null) price.text = numStr(double.parse((b * (1 + m / 100)).toStringAsFixed(2)));
    }

    void fromPrice() {
      final b = d(buy.text), pr = d(price.text);
      if (b != null && b > 0 && pr != null) markup.text = numStr(double.parse(((pr / b - 1) * 100).toStringAsFixed(1)));
    }

    Future<void> checkStock(void Function(void Function()) setD) async {
      if (!isPart || line != null) return;
      final m = await Repo.stockMatches(desc.text);
      setD(() => matches = m);
    }

    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => FormDialog(
          title: Text(isPart ? (line == null ? 'Новый материал' : 'Материал') : (line == null ? 'Новая работа' : 'Работа')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              VoiceField(
                  controller: desc,
                  label: isPart ? 'Материал' : 'Работа',
                  onChanged: (_) {
                    setD(() {});
                    checkStock(setD);
                  }),
              if (isPart && line == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: Text(matches.isEmpty ? 'Взять со склада…' : 'На складе есть: ${matches.length} — взять'),
                    onPressed: () => Navigator.pop(ctx, 'stock'),
                  ),
                ),
              const SizedBox(height: 14),
              TextField(
                  controller: qty,
                  decoration: InputDecoration(labelText: isPart ? 'В наряд, шт.' : 'Количество'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              if (isPart) ...[
                const SizedBox(height: 14),
                TextField(
                    controller: oqty,
                    decoration: const InputDecoration(labelText: 'Заказать, шт.', hintText: 'столько же'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true)),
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
              ],
              const SizedBox(height: 14),
              TextField(
                controller: price,
                decoration: InputDecoration(
                    labelText: isPart ? 'Цена для заказчика, ₾' : 'Цена, ₾', helperText: hint, helperMaxLines: 3),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setD(() {
                  source = 'manual';
                  hint = '';
                  fromPrice();
                }),
              ),
              Align(alignment: Alignment.centerLeft, child:
                loading
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)))
                    : TextButton.icon(
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('Подсказать цену (ИИ)'),
                        onPressed: desc.text.trim().isEmpty
                            ? null
                            : () async {
                                setD(() => loading = true);
                                final r = await suggestPrice(ctx, kind, desc.text.trim(), eqText);
                                setD(() {
                                  loading = false;
                                  if (r != null) {
                                    price.text = numStr(r.price);
                                    if (r.buy != null && buy.text.isEmpty) buy.text = numStr(r.buy!);
                                    source = r.source;
                                    hint = r.note;
                                    fromPrice();
                                  }
                                });
                              },
                      )),
              if (isPart) ...[
                const SizedBox(height: 14),
                FieldBox(label: 'Статус', child: RadioGroup<String>(
                groupValue: status,
                onChanged: (v) => setD(() => status = v ?? status),
                child: Column(children: [
                  for (final st in partStatuses)
                    RadioListTile<String>(
                      value: st,
                      contentPadding: EdgeInsets.zero,
                      title: Text(partStatusNames[st]!),
                      secondary: Icon(Icons.circle, size: 14, color: switch (st) { 'transit' => AppColors.amber, 'stock' => AppColors.green, _ => AppColors.red }),
                    ),
                ]),
              )),
              ],
              if (!isPart)
                TextField(
                    controller: war,
                    decoration: InputDecoration(labelText: 'Гарантия, мес. (пусто — ${s.minWarranty})'),
                    keyboardType: TextInputType.number),
              const SizedBox(height: 8),
              CommentField(controller: comment, label: isPart ? 'Расшифровка (артикул, где купил) 🔒' : 'Расшифровка 🔒'),
            ]),
          ),
          actions: [
            if (line != null) TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
          ],
        ),
      ),
    );
    if (res == 'stock') {
      await _fromStock(o, desc.text.trim());
      return;
    }
    if (res == 'del' && line != null) {
      await _deletePart(line);
    } else if (res == 'ok' && desc.text.trim().isNotEmpty) {
      final w = int.tryParse(war.text.trim());
      if (w != null && w < s.minWarranty && mounted) toast(context, 'Гарантия не меньше ${s.minWarranty} мес.');
      final q = d(qty.text) ?? 1;
      final oq = d(oqty.text);
      final v = <String, dynamic>{
        'kind': kind,
        'description': desc.text.trim(),
        'qty': q,
        if (isPart) 'orderQty': oq != null && oq > q ? oq : null,
        'price': d(price.text) ?? 0,
        'buyPrice': isPart ? d(buy.text) : null,
        'markup': isPart ? d(markup.text) : null,
        'priceSource': source ?? 'manual',
        'warrantyMonths': (!isPart && w != null && w > s.minWarranty) ? w : null,
        if (isPart) 'pstatus': status,
        'comment': comment.text.trim().isEmpty ? null : comment.text.trim(),
      };
      if (line == null) {
        final nid = Repo.addLine(id, v);
        // материал сразу «купил»/«заказал» — подпись и запись в «Закупки»
        if (isPart && status != 'order') {
          await Repo.setPartStatus(id, {...v, 'id': nid, 'pstatus': 'order'}, status);
        }
      } else {
        Repo.updateLine(id, line['id'] as String, v);
        if (isPart && Repo.partAct(partStatus(line), status) != null) {
          await Repo.setPartStatus(id, {...line, ...v, 'pstatus': partStatus(line)}, status);
        }
      }
    }
    _changed();
  }

  /// Удаление материалы: если она уже заказана или куплена — предложить перенести на склад.
  Future<void> _deletePart(Rec line) async {
    if (line['kind'] == 'part' && partStatus(line) != 'order' && line['done'] != true) {
      final v = await pickFrom<String>(context, 'Удалить «${line['description']}»', [
        ('Перенести ${numStr(orderQty(line))} шт. на склад 📦', 'stock'),
        ('Просто удалить', 'del'),
      ]);
      if (v == null) return;
      if (v == 'stock') Repo.lineToStock(line);
    }
    Repo.deleteLine(id, line['id'] as String);
  }

  /// Выбор материалы со склада: сначала совпадающие по названию, потом остальные.
  Future<void> _fromStock(Rec o, String desc) async {
    final all = await Repo.stock();
    if (!mounted) return;
    if (all.isEmpty) {
      toast(context, 'Склад пуст. Материалы впрок добавляются во вкладке «Материалы» (＋).');
      return;
    }
    final n = desc.toLowerCase();
    all.sort((a, b) {
      final am = (a['description'] as String).toLowerCase().contains(n) ? 0 : 1;
      final bm = (b['description'] as String).toLowerCase().contains(n) ? 0 : 1;
      return am.compareTo(bm);
    });
    final item = await pickFrom<Rec>(context, 'Со склада', [
      for (final x in all)
        ('${partStatusIcons[partStatus(x)]} ${x['description']} — ${numStr(toD(x['qty']))} шт.', x),
    ]);
    if (item == null || !mounted) return;
    var q = toD(item['qty']);
    if (q > 1) {
      final v = await askNumber(context, 'Сколько взять (есть ${numStr(q)})', initial: 1);
      if (v == null || v <= 0) return;
      q = v;
    }
    Repo.takeFromStock(id, item, q);
    _changed();
  }

  /// Статус материалы по нажатию на значок.
  Future<void> _partStatus(Rec l) async {
    final v = await pickFrom<String>(context, l['description'] as String, [
      for (final st in partStatuses) ('${partStatusIcons[st]} ${partStatusNames[st]}', st),
      // ремонтник первым видит брак — списать прямо из наряда
      if (partStatus(l) == 'stock') ('⚠️ Брак / списать', 'writeoff'),
    ]);
    if (v == null) return;
    if (v == 'writeoff') {
      if (!mounted) return;
      if (await writeOffDialog(context, {...l, 'orderId': id, 'orderNo': _o == null ? null : orderNo(_o!)})) _changed();
      return;
    }
    double? q;
    if (v == 'stock' && partStatus(l) != 'stock') {
      if (!mounted) return;
      // купили больше, чем нужно в наряд, — остаток сразу на склад
      q = await askNumber(context, 'Сколько купили? В наряд нужно ${numStr(toD(l['qty']))}', initial: orderQty(l));
      if (q == null || q <= 0) return;
    }
    await Repo.setPartStatus(id, l, v, qty: q);
    _changed();
  }

  Future<void> _workDialog(Rec o, double hourPrice, {Rec? line}) async {
    final s = Settings.instance;
    final desc = TextEditingController(text: line?['description'] as String? ?? '');
    final hours = TextEditingController(text: line == null ? '' : numStr(toD(line['qty'])));
    final war = TextEditingController(text: line?['warrantyMonths'] == null ? '' : '${line!['warrantyMonths']}');
    final comment = TextEditingController(text: line?['comment'] as String? ?? '');
    String? source = line?['priceSource'] as String?;
    String hint = source == null ? '' : (sourceNames[source] ?? '');
    var loading = false;
    final eqText = (o['equipment'] as List? ?? []).map((e) => (e as Map)['name']).join(', ');
    double? d(String v) => safeNum(v);

    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final h = roundHours(d(hours.text) ?? 0);
        return FormDialog(
          title: Text(line == null ? 'Новая работа' : 'Работа'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              VoiceField(controller: desc, label: 'Работа', onChanged: (_) => setD(() {})),
              const SizedBox(height: 14),
              TextField(
                controller: hours,
                decoration: InputDecoration(labelText: 'Норма-часы (шаг 0,25)', helperText: hint, helperMaxLines: 3),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setD(() {
                  source = 'manual';
                  hint = '';
                }),
              ),
              Align(alignment: Alignment.centerLeft, child:
                loading
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)))
                    : TextButton.icon(
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('Подсказать время (ИИ)'),
                        onPressed: desc.text.trim().isEmpty
                            ? null
                            : () async {
                                setD(() => loading = true);
                                final r = await suggestHours(ctx, desc.text.trim(), eqText);
                                setD(() {
                                  loading = false;
                                  if (r != null) {
                                    hours.text = numStr(r.hours);
                                    source = r.source;
                                    hint = r.note;
                                  }
                                });
                              },
                      )),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${numStr(h)} ч × ${money(hourPrice)} = ${money(h * hourPrice)}',
                    style: Theme.of(ctx).textTheme.titleMedium),
              ),
              const SizedBox(height: 14),
              TextField(
                  controller: war,
                  decoration: InputDecoration(labelText: 'Гарантия, мес. (пусто — ${s.minWarranty})'),
                  keyboardType: TextInputType.number),
              const SizedBox(height: 14),
              CommentField(controller: comment, label: 'Расшифровка 🔒'),
            ]),
          ),
          actions: [
            if (line != null) TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
          ],
        );
      }),
    );
    if (res == 'del' && line != null) {
      Repo.deleteLine(id, line['id'] as String);
    } else if (res == 'ok' && desc.text.trim().isNotEmpty) {
      final w = int.tryParse(war.text.trim());
      if (w != null && w < s.minWarranty && mounted) toast(context, 'Гарантия не меньше ${s.minWarranty} мес.');
      final h = roundHours(d(hours.text) ?? 0);
      final v = <String, dynamic>{
        'kind': 'work',
        'hourly': true,
        'description': desc.text.trim(),
        'qty': h,
        'price': hourPrice,
        'buyPrice': null,
        'markup': null,
        'priceSource': source ?? 'manual',
        'warrantyMonths': (w != null && w > s.minWarranty) ? w : null,
        'comment': comment.text.trim().isEmpty ? null : comment.text.trim(),
      };
      if (line == null) {
        Repo.addLine(id, v);
      } else {
        Repo.updateLine(id, line['id'] as String, v);
      }
    }
    _changed();
  }

  /// Нормо-час наряда: коэффициент удалённости (авто по км или вручную) и ставка.
  Future<void> _rateDialog(Rec o, double? km) async {
    final s = Settings.instance;
    final auto = Repo.distCoef(km);
    final rate = Repo.orderRate(o);
    final v = await pickFrom<String>(context, 'Нормо-час · ставка ${money(rate)}', [
      ('Авто по расстоянию: ×${coefStr(auto)}${km == null ? ' (км не указаны)' : ' (${numStr(km)} км)'}', 'auto'),
      ('×1 — до ${numStr(s.coefKm1)} км', '1'),
      ('×${coefStr(s.coef1)} — ${numStr(s.coefKm1)}–${numStr(s.coefKm2)} км', '${s.coef1}'),
      ('×${coefStr(s.coef2)} — свыше ${numStr(s.coefKm2)} км', '${s.coef2}'),
      ('Другой коэффициент…', 'other'),
      ('Ставка нормо-часа для этого наряда…', 'rate'),
    ]);
    if (v == null || !mounted) return;
    switch (v) {
      case 'auto':
        Repo.updateOrder(id, {'coef': null});
      case 'other':
        final k = await askNumber(context, 'Коэффициент', initial: o['coef'] == null ? auto : toD(o['coef']));
        if (k == null || k <= 0) return;
        Repo.updateOrder(id, {'coef': k});
      case 'rate':
        final r = await askNumber(context, 'Нормо-час, ₾ (в настройках ${money(s.laborRate)})', initial: rate);
        if (r == null || r <= 0) return;
        Repo.updateOrder(id, {'rate': r});
      default:
        Repo.updateOrder(id, {'coef': double.parse(v)});
    }
    await Repo.applyRate(id);
    _changed();
  }

  /// Выезд — отдельный экран: км (запоминаются в объекте), туда-обратно, цена за км, дата, сумма.
  Future<void> _addTrip(Rec o) => _tripForm(o);
  Future<void> _editSimple(Rec l) => _tripForm(_o!, line: l);

  Future<void> _tripForm(Rec o, {Rec? line}) async {
    final s = Settings.instance;
    final obj = await Repo.object(o['objectId'] as String?);
    final objKm = (obj?['km'] as num?)?.toDouble();
    if (!mounted) return;
    double? d(String v) => safeNum(v);
    final km = TextEditingController(text: line?['km'] != null ? numStr(toD(line!['km'])) : (objKm == null ? '' : numStr(objKm)));
    final rate = TextEditingController(text: numStr(line?['kmRate'] != null ? toD(line!['kmRate']) : s.kmRate));
    var round = (line?['roundTrip'] as bool?) ?? s.roundTrip;
    var date = DateTime.tryParse(line?['date'] as String? ?? '') ?? DateTime.now();
    final sum = TextEditingController(text: line == null ? '' : numStr(toD(line['price'])));
    var manual = line != null && line['priceSource'] == 'manual';
    double formula() {
      final v = (d(km.text) ?? 0) * (d(rate.text) ?? 0) * (round ? 2 : 1);
      return double.parse((v < s.minTrip ? s.minTrip : v).toStringAsFixed(2));
    }

    void recount() {
      if (!manual) sum.text = numStr(formula());
    }

    if (line == null) recount();
    final where = '${s.masterHome} → ${o['customerName'] ?? ''}'
        '${o['objectName'] != null && o['objectName'] != 'Основной' ? ' · ${o['objectName']}' : ''}';

    final res = await showFormPage<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => FormDialog(
          title: Text(line == null ? 'Новый выезд' : 'Выезд'),
          content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldBox.text(label: 'Откуда → куда', value: where),
            const SizedBox(height: 14),
            TextField(
              controller: km,
              decoration: const InputDecoration(
                  labelText: 'Расстояние до объекта, км (в одну сторону)',
                  helperText: 'запомнится в объекте',
                  helperMaxLines: 2),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setD(recount),
            ),
            const SizedBox(height: 14),
            FieldBox(
              label: 'Туда и обратно',
              onTap: () => setD(() {
                round = !round;
                recount();
              }),
              trailing: Switch(
                value: round,
                onChanged: (v) => setD(() {
                  round = v;
                  recount();
                }),
              ),
              child: Text(round ? 'да — км × 2' : 'нет — только в одну сторону', style: const TextStyle(fontSize: 16)),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: rate,
              decoration: const InputDecoration(labelText: 'Цена за км, ₾'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setD(recount),
            ),
            const SizedBox(height: 14),
            FieldBox.text(
              label: 'Дата',
              value: DateFormat('dd.MM.yyyy').format(date),
              trailing: const Icon(Icons.event),
              onTap: () async {
                final dt = await showDatePicker(
                    context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime(2100));
                if (dt != null) setD(() => date = dt);
              },
            ),
            const SizedBox(height: 14),
            TextField(
              controller: sum,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              decoration: InputDecoration(
                labelText: 'Сумма, ₾ (0 — бесплатно)',
                helperText: manual
                    ? 'исправлено вручную · по формуле ${money(formula())}'
                    : 'по формуле: ${round ? '2 × ' : ''}${km.text.isEmpty ? '0' : km.text} км × ${rate.text} ₾'
                        '${formula() == s.minTrip ? ' (минимум ${money(s.minTrip)})' : ''}',
                helperMaxLines: 2,
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setD(() => manual = true),
            ),
            if (manual)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setD(() {
                    manual = false;
                    recount();
                  }),
                  child: const Text('Вернуть сумму по формуле'),
                ),
              ),
          ]),
          actions: [
            if (line != null) TextButton(onPressed: () => Navigator.pop(ctx, 'del'), child: const Text('Удалить')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('OK')),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (res == 'del' && line != null) {
      if (await confirm(context, 'Удалить выезд?')) Repo.deleteLine(id, line['id'] as String);
    } else if (res == 'ok') {
      final k = d(km.text);
      if (k != null && obj != null && k != objKm) await Repo.updateObject(obj['id'] as String, {'km': k});
      final v = <String, dynamic>{
        'kind': 'trip',
        'description': 'Выезд $where${k == null ? '' : ', ${round ? '2 × ' : ''}${numStr(k)} км'}',
        'qty': 1,
        'price': d(sum.text) ?? 0,
        'priceSource': manual ? 'manual' : 'km',
        'km': k,
        'kmRate': d(rate.text),
        'roundTrip': round,
        'date': DateFormat('yyyy-MM-dd').format(date),
      };
      if (line == null) {
        Repo.addLine(id, v);
      } else {
        Repo.updateLine(id, line['id'] as String, v);
      }
    }
    _changed();
  }

  // ───────── прочее ─────────

  Future<void> _send(Rec o) =>
      sendDocument(context, DocRef('order', id), o['customerId'] as String?);

  Future<void> _newInvoice(Rec o) async {
    final cid = o['customerId'] as String?;
    if (cid == null) {
      toast(context, 'Сначала выберите заказчика');
      return;
    }
    // наряд уже в счёте — открываем тот счёт, второй не создаём
    final have = await Repo.invoices(orderId: id);
    if (!mounted) return;
    if (have.isNotEmpty) {
      toast(context, 'Наряд уже в счёте № ${invoiceNo(have.first)}');
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => InvoiceScreen(invoiceId: have.first['id'] as String)));
      _changed();
      return;
    }
    final inv = Repo.createInvoice(cid);
    await Repo.linkOrder(inv, id);
    dataChanged();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceScreen(invoiceId: inv)));
    _changed();
  }

  Future<void> _delete(Rec o) async {
    if (o['status'] != 'open') {
      toast(context, 'Закрытый наряд сначала переоткройте (⋮ → Переоткрыть)');
      return;
    }
    final t = orderTitle(o);
    final inInv = (await Repo.invoices(orderId: id)).isNotEmpty;
    if (!mounted) return;
    if (!await confirm(
        context,
        'Удалить наряд № ${orderNo(o)}${t == null ? '' : ' «$t»'}?'
        '${inInv ? '\n\nНаряд входит в счёт — его строки будут убраны из счёта.' : ''}')) {
      return;
    }
    final files = await Repo.deleteOrder(id);
    for (final f in files) {
      try {
        await File(f).delete();
      } catch (_) {}
    }
    dataChanged();
    if (mounted) Navigator.pop(context);
  }

  // ───────── экран ─────────

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: () async {
        final o = await Repo.order(id);
        final cid = o?['customerId'] as String?;
        return <Object?>[
          o,
          await Repo.lines(id),
          await Repo.photos(id),
          showMoney ? await Repo.invoices(orderId: id) : <Rec>[],
          cid == null ? <Rec>[] : await Repo.objects(cid),
          cid == null || !showMoney ? null : await Repo.balance(cid),
          await Repo.object(o?['objectId'] as String?),
        ];
      }(),
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(body: Center(child: Text('Ошибка: ${snap.error}')));
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final o = snap.data![0] as Rec?;
        if (o == null) return const Scaffold(body: Center(child: Text('Наряд не найден')));
        final ls = (snap.data![1] as List<Rec>).where((l) => l['kind'] != 'diag').toList();
        _o = o;
        _ls = ls;
        return _build(context, o, ls, snap.data![2] as List<Rec>, snap.data![3] as List<Rec>,
            snap.data![4] as List<Rec>, snap.data![5] as BalanceInfo?, snap.data![6] as Rec?);
      },
    );
  }

  Widget _build(BuildContext context, Rec o, List<Rec> ls, List<Rec> photos, List<Rec> invoices, List<Rec> objs,
      BalanceInfo? bal, Rec? obj) {
    final km = (obj?['km'] as num?)?.toDouble();
    final coef = o['coef'] != null ? toD(o['coef']) : Repo.distCoef(km);
    final rate = Repo.orderRate(o);
    final hourPrice = round2(rate * coef);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final closed = o['status'] == 'closed';
    final edit = !closed;
    final cid = o['customerId'] as String?;
    double sum(Iterable<Rec> x) => x.fold<double>(0, (s, l) => s + lineSum(l));
    final doneLines = ls.where((l) => l['done'] == true).toList();

    bool locked(Rec l) => l['invoiceId'] != null;
    void lockedToast() => toast(context, 'Строка выставлена в счёте — изменить может бухгалтер');

    Widget doneBox(Rec l) => locked(l)
        ? const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Tooltip(message: 'Выставлено в счёте', child: Icon(Icons.lock_outline, size: 20)),
          )
        : Tooltip(
          message: l['kind'] == 'part' ? 'Использован' : 'Выполнено',
          child: Checkbox(
            value: l['done'] == true,
            activeColor: AppColors.done,
            onChanged: !edit
                ? null
                : (v) {
                    Repo.updateLine(id, l['id'] as String, {'done': v == true});
                    _changed();
                  },
          ),
        );

    Widget statusPill(Rec l) {
      final st = partStatus(l);
      final (bg, fg) = switch (st) {
        'transit' => (AppColors.amberBg, AppColors.amberFg),
        'stock' => (AppColors.greenBg, AppColors.greenFg),
        _ => (AppColors.redBg, AppColors.redFg),
      };
      return Pill(partStatusNames[st]!, bg: bg, fg: fg, dot: true, onTap: edit ? () => _partStatus(l) : null);
    }

    Widget lineTile(Rec l) {
      final isPart = l['kind'] == 'part';
      final parts = <String>[
        isHourly(l)
            ? '${numStr(toD(l['qty']))} н/ч'
            : '${numStr(toD(l['qty']))} × ${money(toD(l['price']))}',
        if (isPart && spareQty(l) > 0) 'заказано ${numStr(orderQty(l))}, ${numStr(spareQty(l))} — на склад',
        if (isPart && l['buyPrice'] != null) 'закупка ${money(toD(l['buyPrice']))} 🔒',
        if (isPart && partSign(l) != null) partSign(l)!,
        if (l['warrantyMonths'] != null) 'гарантия ${l['warrantyMonths']} мес.',
      ];
      return ListTile(
        contentPadding: const EdgeInsets.only(left: 16, right: 4),
        title: Text(l['description'] as String),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(parts.join(' · ') + (l['comment'] == null ? '' : '\n💬 ${l['comment']}')),
          if (isPart && l['done'] != true) ...[const SizedBox(height: 4), statusPill(l)],
        ]),
        onTap: !edit
            ? null
            : locked(l)
                ? lockedToast
            : isHourly(l)
                ? () => _workDialog(o, hourPrice, line: l)
                : () => _lineDialog(o, line: l, kind: l['kind'] as String),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(money(lineSum(l)), style: t.titleSmall),
          doneBox(l),
        ]),
      );
    }

    Widget section(String title, String kind, {Widget? action, List<Widget> extra = const []}) {
      final items = ls.where((l) => l['kind'] == kind).toList();
      return SectionCard(
        title: title,
        sub: items.isEmpty ? null : money(sum(items)),
        action: edit ? action : null,
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text('Пусто', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          for (final l in items) lineTile(l),
          ...extra,
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('№ ${orderNo(o)}${closed ? ' · закрыт' : ''}'),
        actions: [
          IconButton(icon: const Icon(Icons.send), tooltip: 'Отправить наряд-заказ', onPressed: () => _send(o)),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'add':
                  final nid = newOrder(parentId: id);
                  Repo.updateOrder(nid, {
                    'customerId': o['customerId'],
                    'customerName': o['customerName'],
                    'objectId': o['objectId'],
                    'objectName': o['objectName'],
                    'type': o['type'],
                  });
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: nid)));
                  _changed();
                case 'invoice':
                  await _newInvoice(o);
                case 'reopen':
                  final inv = await Repo.invoices(orderId: id);
                  if (inv.any((i) => i['kind'] != 'interim')) {
                    if (context.mounted) toast(context, 'Наряд уже выставлен в счёте — переоткрыть может бухгалтер');
                    return;
                  }
                  if (!context.mounted) return;
                  if (await confirm(context, 'Переоткрыть наряд?')) {
                    await Repo.reopenOrder(id);
                    _changed();
                  }
                case 'delete':
                  await _delete(o);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'add', child: Text('Дополнительный наряд')),
              if (showMoney) const PopupMenuItem(value: 'invoice', child: Text('Выставить счёт')),
              if (closed) const PopupMenuItem(value: 'reopen', child: Text('Переоткрыть')),
              PopupMenuItem(value: 'delete', child: Text('Удалить наряд', style: TextStyle(color: cs.error))),
            ],
          ),
        ],
      ),
      bottomNavigationBar: closed || cid == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => CloseOrderScreen(orderId: id)));
                    _changed();
                  },
                  icon: const Icon(Icons.task_alt),
                  label: const Text('Закрыть наряд'),
                ),
              ),
            ),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        // 1. Ремонт / ТО
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'repair', label: Text('Ремонт'), icon: Icon(Icons.build)),
              ButtonSegment(value: 'maintenance', label: Text('ТО'), icon: Icon(Icons.event_repeat)),
            ],
            selected: {o['type'] as String},
            onSelectionChanged: !edit
                ? null
                : (v) {
                    Repo.updateOrder(id, {'type': v.first});
                    _changed();
                  },
          ),
        ),
        Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // 2. Название / комментарий
        ListTile(
          leading: const Icon(Icons.sticky_note_2_outlined),
          title: Text(orderTitle(o) ?? 'Название наряда',
              style: t.titleLarge?.copyWith(color: orderTitle(o) == null ? cs.outline : null)),
          subtitle: () {
            final rest = ((o['comment'] as String?) ?? '').split('\n').skip(1).join('\n').trim();
            return rest.isEmpty ? null : Text(rest);
          }(),
          onTap: () async {
            final c = await askComment(context, 'Название и комментарий (первая строка — название)',
                initial: o['comment'] as String? ?? '');
            if (c != null) Repo.updateOrder(id, {'comment': c.isEmpty ? null : c});
            _changed();
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
              'Открыт ${fmtDate(o['openedAt'] as String?)}'
              '${closed ? ' · закрыт ${fmtDate(o['closedAt'] as String?)}' : ''}'
              '${o['parentId'] != null ? ' · дополнительный' : ''}',
              style: t.bodySmall),
        ),
        // 3. Заказчик
        ListTile(
          leading: const Icon(Icons.business),
          title: Text(o['customerName'] as String? ?? 'Выберите заказчика',
              style: cid == null ? TextStyle(color: cs.primary, fontWeight: FontWeight.bold) : null),
          trailing: cid == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.info_outline),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerScreen(customerId: cid)));
                    _changed();
                  }),
          onTap: !edit
              ? null
              : () async {
                  final c = await chooseCustomer(context);
                  if (c != null && c != cid) {
                    await Repo.setCustomer(id, c);
                    _changed();
                  }
                },
        ),
        // 4. Объект — только если у заказчика их несколько
        if (cid != null && (objs.length > 1 || (o['objectId'] == null && objs.isNotEmpty)))
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(o['objectName'] as String? ?? 'Выберите объект'),
            trailing: o['objectId'] == null
                ? null
                : IconButton(
                    icon: const Icon(Icons.info_outline),
                    onPressed: () async {
                      await Navigator.push(context,
                          MaterialPageRoute(builder: (_) => ObjectScreen(objectId: o['objectId'] as String)));
                      _changed();
                    }),
            onTap: !edit
                ? null
                : () async {
                    final ob = await chooseObject(context, cid);
                    if (ob != null) {
                      await Repo.setObject(id, ob);
                      _changed();
                    }
                  },
          ),
        // 5. Оборудование: каждая машина отдельной строкой, ⓘ — карточка оборудования
        if (cid != null) ...() {
          final eqList = (o['equipment'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          Future<void> pick() async {
            final sel = await chooseEquipment(
                context, cid, o['objectId'] as String?, List<String>.from(o['equipmentIds'] as List? ?? []));
            if (sel != null) {
              await Repo.setOrderEquipment(id, sel);
              _changed();
            }
          }

          if (eqList.isEmpty) {
            return [
              ListTile(
                leading: const Icon(Icons.build_circle_outlined),
                title: Text('Оборудование', style: TextStyle(color: cs.onSurfaceVariant)),
                onTap: edit ? pick : null,
              ),
            ];
          }
          return [
            for (var i = 0; i < eqList.length; i++)
              ListTile(
                leading: i == 0 ? const Icon(Icons.build_circle_outlined) : const SizedBox(width: 24),
                title: Text(eqList[i]['name'] as String? ?? '—'),
                trailing: IconButton(
                  icon: const Icon(Icons.info_outline),
                  tooltip: 'Карточка оборудования',
                  onPressed: () async {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => EquipmentScreen(equipmentId: eqList[i]['id'] as String)));
                    _changed();
                  },
                ),
                onTap: edit ? pick : null,
              ),
          ];
        }(),
          ]),
        ),
        // Выезд
        SectionCard(
          title: 'Выезд',
          sub: ls.any((l) => l['kind'] == 'trip') ? money(sum(ls.where((l) => l['kind'] == 'trip'))) : null,
          action: edit && cid != null ? AddButton('Выезд', onPressed: () => _addTrip(o)) : null,
          children: [
            if (!ls.any((l) => l['kind'] == 'trip'))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text('Без выезда', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
            for (final l in ls.where((l) => l['kind'] == 'trip'))
              ListTile(
                contentPadding: const EdgeInsets.only(left: 16, right: 4),
                title: Text(l['description'] as String),
                subtitle: Text(fmtDate(l['date'] as String?)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(toD(l['price']) == 0 ? 'бесплатно' : money(toD(l['price'])), style: t.titleSmall),
                  doneBox(l),
                ]),
                onTap: !edit ? null : (locked(l) ? lockedToast : () => _editSimple(l)),
              ),
          ],
        ),
        // Материалы
        section('Материалы', 'part', action: AddButton('Материал', onPressed: () => _lineDialog(o, kind: 'part'))),
        // Работы + нормо-час
        section('Работы', 'work', action: AddButton('Работа', onPressed: () => _workDialog(o, hourPrice)), extra: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: edit ? () => _rateDialog(o, km) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    Icon(Icons.schedule, size: 18, color: cs.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant), children: [
                          const TextSpan(text: 'Нормо-час '),
                          TextSpan(
                              text: money(hourPrice),
                              style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurface)),
                          TextSpan(
                              text: ' = ${money(rate)} × ${coefStr(coef)}'
                                  '${o['coef'] != null ? ' (вручную)' : km == null ? ' · км не указаны' : ' · ${numStr(km)} км'}'),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
        if (ls.any((l) => l['kind'] == 'misc')) section('Прочее', 'misc'),
        // Итоги
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('Сумма', style: t.titleSmall?.copyWith(color: cs.onSurfaceVariant))),
                Text(money(sum(ls)), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: ls.isEmpty ? 0 : doneLines.length / ls.length),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: Text('Выполнено ${doneLines.length} из ${ls.length}',
                        style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant))),
                Text(money(sum(doneLines)),
                    style: t.titleSmall?.copyWith(color: AppColors.greenFg, fontWeight: FontWeight.w800)),
              ]),
              if (ls.any((l) => l['kind'] == 'part' && l['buyPrice'] != null)) ...[
                const SizedBox(height: 6),
                Text(
                    '🔒 материалы: закупка ${money(ls.where((l) => l['kind'] == 'part').fold<double>(0, (s, l) => s + toD(l['qty']) * toD(l['buyPrice'])))}'
                    ' → продажа ${money(sum(ls.where((l) => l['kind'] == 'part')))}',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ]),
          ),
        ),
        // Счета — у бухгалтера (ПК)
        if (showMoney) ...[
          SectionTitle('Счета',
              trailing: IconButton(icon: const Icon(Icons.request_quote_outlined), onPressed: () => _newInvoice(o))),
          for (final inv in invoices) InvoiceTile(inv: inv, onReturn: _changed),
        ],
        // Фото
        SectionTitle('Фото',
            trailing: IconButton(
              icon: const Icon(Icons.add_a_photo),
              onPressed: () async {
                final path = await takePhoto(o);
                if (path != null) Repo.addPhoto(id, path);
                _changed();
              },
            )),
        if (photos.isNotEmpty)
          SizedBox(
            height: 110,
            child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final ph in photos)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: GestureDetector(
                        onTap: () => showDialog(
                            context: context, builder: (_) => Dialog(child: Image.file(File(ph['path'] as String)))),
                        onLongPress: () async {
                          if (await confirm(context, 'Удалить фото?')) {
                            Repo.deletePhoto(id, ph['id'] as String);
                            _changed();
                          }
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(File(ph['path'] as String),
                              width: 100,
                              height: 100,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox(width: 100, child: Icon(Icons.image_not_supported_outlined))),
                        ),
                      ),
                    ),
                ]),
          ),
      ]),
    );
  }
}
