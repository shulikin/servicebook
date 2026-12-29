import 'package:flutter/material.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../pc_split.dart';
import '../repo.dart';
import '../widgets.dart';
import 'order.dart';
import 'to_actions.dart';

/// Новый наряд — отдельный экран: вид работ, название, комментарий, заказчик, объект, оборудование.
/// Наряд создаётся только по кнопке «Создать наряд»; «назад» ничего не создаёт.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key});
  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  String _type = 'repair';
  final _title = TextEditingController();
  final _comment = TextEditingController();
  Rec? _customer;
  List<Rec> _objects = [];
  Rec? _object;
  List<Rec> _equipment = [];
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickCustomer() async {
    final cid = await chooseCustomer(context);
    if (cid == null) return;
    final c = await Repo.customer(cid);
    final objs = await Repo.objects(cid);
    if (!mounted) return;
    setState(() {
      _customer = c;
      _objects = objs;
      _object = objs.length == 1 ? objs.first : null;
      _equipment = [];
    });
  }

  Future<void> _pickObject() async {
    final c = _customer;
    if (c == null) return;
    final oid = await chooseObject(context, c['id'] as String);
    if (oid == null) return;
    final objs = await Repo.objects(c['id'] as String);
    if (!mounted) return;
    setState(() {
      _objects = objs;
      final m = objs.where((o) => o['id'] == oid);
      _object = m.isEmpty ? null : m.first;
      _equipment = [];
    });
  }

  Future<void> _pickEquipment() async {
    final c = _customer;
    if (c == null) return;
    final ids = await chooseEquipment(
        context, c['id'] as String, _object?['id'] as String?, [for (final e in _equipment) e['id'] as String]);
    if (ids == null) return;
    final all = await Repo.equipmentList(customerId: c['id'] as String);
    if (!mounted) return;
    setState(() => _equipment = all.where((e) => ids.contains(e['id'])).toList());
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    final id = newOrder();
    final title = _title.text.trim(), comment = _comment.text.trim();
    final text = [if (title.isNotEmpty) title, if (comment.isNotEmpty) comment].join('\n');
    Repo.updateOrder(id, {'type': _type, if (text.isNotEmpty) 'comment': text});
    final c = _customer;
    if (c != null) {
      await Repo.setCustomer(id, c['id'] as String);
      final o = _object;
      if (o != null && _objects.length > 1) await Repo.setObject(id, o['id'] as String);
      if (_equipment.isNotEmpty) await Repo.setOrderEquipment(id, [for (final e in _equipment) e['id'] as String]);
    }
    dataChanged();
    // у заказчика скоро ТО — предложить сделать его в этот визит
    if (c != null && mounted) await offerDueTo(context, id, c['id'] as String);
    if (!mounted) return;
    // на ПК новый наряд открывается справа, а слева снова список
    final split = PcSplit.maybeOf(context);
    if (split != null) {
      Navigator.pop(context);
      split.open(OrderScreen(key: ValueKey(id), orderId: id));
      return;
    }
    await Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final c = _customer;
    const gap = SizedBox(height: 16);

    return Scaffold(
      appBar: AppBar(title: const Text('Новый наряд')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        FieldBox(
          label: 'Вид работ',
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'repair', label: Text('Ремонт'), icon: Icon(Icons.build)),
              ButtonSegment(value: 'maintenance', label: Text('ТО'), icon: Icon(Icons.event_repeat)),
            ],
            selected: {_type},
            onSelectionChanged: (v) => setState(() => _type = v.first),
          ),
        ),
        gap,
        VoiceField(controller: _title, label: 'Название (внутреннее)', hint: 'например, перфоратор — искрит'),
        gap,
        CommentField(controller: _comment, label: 'Комментарий (внутренний)', minLines: 3),
        gap,
        FieldBox.text(label: 'Заказчик', value: c?['name'] as String?, hint: 'выбрать заказчика', onTap: _pickCustomer),
        if (c != null && _objects.length > 1) ...[
          gap,
          FieldBox.text(label: 'Объект', value: _object?['name'] as String?, hint: 'выбрать объект', onTap: _pickObject),
        ],
        gap,
        FieldBox.text(
          label: 'Оборудование',
          value: _equipment.isEmpty ? null : _equipment.map((e) => e['name']).join(', '),
          hint: c == null ? 'сначала выберите заказчика' : 'выбрать',
          enabled: c != null,
          onTap: c == null ? null : _pickEquipment,
        ),
        gap,
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
                'После создания откроется наряд: там добавляются выезд, материалы и работы — сразу или потом.',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: _busy ? null : _create,
            icon: const Icon(Icons.check),
            label: const Text('Создать наряд'),
          ),
        ),
      ),
    );
  }
}
