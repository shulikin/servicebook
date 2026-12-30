import 'package:flutter/material.dart';

import '../commands.dart';
import '../pdf_doc.dart';
import '../repo.dart';
import '../roles.dart';
import '../send.dart';
import '../settings.dart';
import '../widgets.dart';
import 'to_actions.dart';
import 'order.dart' show takePhoto;

/// Закрытие наряда: итог по выполненным строкам, пломбы, оплата.
class CloseOrderScreen extends StatefulWidget {
  final String orderId;
  const CloseOrderScreen({super.key, required this.orderId});
  @override
  State<CloseOrderScreen> createState() => _CloseOrderScreenState();
}

class _CloseOrderScreenState extends State<CloseOrderScreen> {
  Rec? _o;
  List<Rec> _done = [];
  List<Rec> _notDone = [];
  BalanceInfo? _bal;
  final _seal = <String, TextEditingController>{};
  String _pay = 'balance';
  bool _busy = false;
  // график ТО
  final _toRows = <_ToRow>[];
  List<Rec> _toEvents = [];

  String get id => widget.orderId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final o = await Repo.order(id);
    final ls = await Repo.lines(id);
    final approved = ls.where((l) => l['kind'] != 'diag').toList();
    final cid = o?['customerId'] as String?;
    final bal = cid == null || !showMoney ? null : await Repo.balance(cid);
    final seals = Map<String, dynamic>.from(o?['seals'] as Map? ?? {});
    for (final e in (o?['equipment'] as List? ?? [])) {
      final eid = (e as Map)['id'] as String;
      _seal[eid] = TextEditingController(text: seals[eid] as String? ?? '');
    }
    // ТО: машины без графика — предложить поставить; машины, чьё ТО делается сейчас, — следующее ТО
    final rows = <_ToRow>[];
    var evs = <Rec>[];
    if (cid != null && o != null) {
      final all = await Repo.plannedTo(cid);
      final linked = <String>{
        for (final ev in all)
          if (ev['orderId'] == id) ...Repo.eventEq(ev)
      };
      evs = [for (final ev in all) if (ev['orderId'] != id) ev];
      for (final x in (o['equipment'] as List? ?? [])) {
        final e = await Repo.equipment((x as Map)['id'] as String);
        if (e == null) continue;
        final m = e['toMonths'] as int?;
        if (m == null || m <= 0) {
          rows.add(_ToRow(e, onTo: false, months: Settings.instance.toDefMonths));
        } else if (o['type'] == 'maintenance' || linked.contains(e['id'])) {
          rows.add(_ToRow(e, onTo: true, months: m));
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _toRows
        ..clear()
        ..addAll(rows);
      _toEvents = evs;
      _o = o;
      _done = approved.where((l) => l['done'] == true).toList();
      _notDone = approved.where((l) => l['done'] != true).toList();
      _bal = bal;
    });
  }

  double get _total => _done.fold<double>(0, (s, l) => s + lineSum(l));

  Future<void> _close() async {
    final o = _o!;
    if (o['customerId'] == null) {
      toast(context, 'Выберите заказчика');
      return;
    }
    if (_notDone.isNotEmpty &&
        !await confirm(
            context,
            '${_notDone.length} строк не отмечены как выполненные — они не попадут в наряд-заказ.\n\n'
            'Закрыть всё равно?')) {
      return;
    }
    setState(() => _busy = true);
    try {
      await Repo.closeOrder(id,
          payMethod: _pay == 'balance' ? null : _pay,
          seals: {for (final e in _seal.entries) e.key: e.value.text.trim().isEmpty ? null : e.value.text.trim()},
          toPlan: {
            for (final r in _toRows)
              if (r.onTo || r.add)
                r.eq['id'] as String: ToPlan(r.monthsValue, joinEventId: r.join.isEmpty ? null : r.join),
          });
      dataChanged();
      if (!mounted) return;
      if (await confirm(context, 'Наряд закрыт. Отправить наряд-заказ заказчику?') && mounted) {
        await sendDocument(context, DocRef('order', id), o['customerId'] as String?);
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _nextDate(_ToRow r) => Repo.isoDate(addMonths(DateTime.now(), r.monthsValue));

  Widget _toCard(_ToRow r) {
    final own = r.eq['id'] as String;
    final evs = [
      for (final e in _toEvents)
        if (!(Repo.eventEq(e).length == 1 && Repo.eventEq(e).first == own)) e
    ];
    if (!evs.any((e) => e['id'] == r.join)) r.join = '';
    final active = r.onTo || r.add;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (r.onTo)
            ListTile(
              title: Text(r.eq['name'] as String),
              subtitle: Text('на ТО каждые ${r.monthsValue} мес.'),
            )
          else
            CheckboxListTile(
              value: r.add,
              title: Text(r.eq['name'] as String),
              subtitle: const Text('не на ТО — поставить в график?'),
              onChanged: (v) => setState(() => r.add = v ?? false),
            ),
          if (r.add)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: TextField(
                controller: r.monthsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Периодичность ТО, мес.'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          if (active)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: FieldBox(
                label: 'Следующее ТО',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    isDense: true,
                    value: r.join,
                    items: [
                      DropdownMenuItem(value: '', child: Text(fmtDate(_nextDate(r)))),
                      for (final e in evs)
                        DropdownMenuItem(
                          value: e['id'] as String,
                          child: Text('вместе с ТО ${toEventLabel(e)}', overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => r.join = v ?? ''),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    if (o == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final bal = _bal;
    BalanceInfo? after;
    if (bal != null) {
      after = BalanceInfo(bal.balance - _total + (_pay == 'balance' ? 0 : _total),
          (bal.openSum - toD(o['approvedTotal'])).clamp(0, double.infinity).toDouble(), bal.limit);
    }
    final eq = (o['equipment'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return Scaffold(
      appBar: AppBar(title: Text('Закрытие № ${orderNo(o)}')),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        const SectionTitle('Выполнено — войдёт в наряд-заказ'),
        if (_done.isEmpty) const ListTile(title: Text('Нет строк, отмеченных как выполненные')),
        for (final l in _done)
          ListTile(
            dense: true,
            title: Text(l['description'] as String),
            subtitle: Text(isHourly(l)
                ? 'Работа · ${numStr(toD(l['qty']))} н/ч × ${money(toD(l['price']))}'
                : '${kindNames[l['kind']]} · ${numStr(toD(l['qty']))} × ${money(toD(l['price']))}'),
            trailing: Text(money(lineSum(l))),
          ),
        ListTile(title: Text('Итого: ${money(_total)}', style: Theme.of(context).textTheme.titleLarge)),
        if (_notDone.isNotEmpty) ...[
          const SectionTitle('Не выполнено — в наряд-заказ не войдёт'),
          for (final l in _notDone)
            ListTile(
              dense: true,
              leading: const Icon(Icons.warning_amber),
              title: Text(l['description'] as String),
              trailing: Text(money(lineSum(l))),
            ),
        ],
        if (eq.isNotEmpty) const SectionTitle('Пломбы (необязательно)'),
        for (final e in eq)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _seal[e['id']],
                  decoration: InputDecoration(labelText: 'Пломба: ${e['name']}', hintText: 'без пломбы'),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_a_photo, size: 28),
                tooltip: 'Фото пломбы',
                onPressed: () async {
                  final path = await takePhoto(o);
                  if (path == null) return;
                  Repo.addPhoto(id, path, caption: 'Пломба ${e['name']}');
                  if (!context.mounted) return;
                  toast(context, 'Фото пломбы сохранено в наряде');
                },
              ),
            ]),
          ),
        if (_toRows.isNotEmpty) const SectionTitle('График ТО'),
        for (final r in _toRows) _toCard(r),
        // оплата — у бухгалтера (ПК), ремонтник её не отмечает
        if (showMoney)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: FieldBox(
            label: 'Оплата',
            child: RadioGroup<String>(
              groupValue: _pay,
              onChanged: (v) => setState(() => _pay = v ?? 'balance'),
              child: const Column(children: [
                RadioListTile<String>(
                    value: 'balance', contentPadding: EdgeInsets.zero, title: Text('В счёт баланса клиента')),
                RadioListTile<String>(
                    value: 'cash', contentPadding: EdgeInsets.zero, title: Text('Оплачено полностью — наличные')),
                RadioListTile<String>(
                    value: 'bank', contentPadding: EdgeInsets.zero, title: Text('Оплачено полностью — безнал')),
              ]),
            ),
          ),
        ),
        if (after != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Баланс клиента после закрытия:'),
              const SizedBox(height: 4),
              after.state == null ? const Text('0 ₾') : BalanceView(after, big: true),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _busy ? null : _close,
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.task_alt),
            label: const Text('Закрыть наряд'),
          ),
        ),
      ]),
    );
  }
}

/// Строка блока «График ТО» на экране закрытия.
class _ToRow {
  final Rec eq;
  final bool onTo; // уже на ТО — только выбор даты следующего
  bool add = false; // не на ТО — поставить
  String join = ''; // '' — отдельная дата, иначе id события ТО
  final TextEditingController monthsCtrl;
  final int _months;
  _ToRow(this.eq, {required this.onTo, required int months})
      : _months = months,
        monthsCtrl = TextEditingController(text: '$months');
  int get monthsValue => onTo ? _months : (int.tryParse(monthsCtrl.text.trim()) ?? _months).clamp(1, 120);
}
