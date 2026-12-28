import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../commands.dart';
import '../repo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'to_actions.dart';

/// Календарь ТО и визитов.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  /// plan — предстоящие в этом и следующем месяце, overdue — только просроченные, all — все, с выполненными
  String _mode = 'plan';

  Future<void> _add() async {
    final d = await showDatePicker(
        context: context, initialDate: DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d == null || !mounted) return;
    final cid = await chooseCustomer(context);
    if (cid == null || !mounted) return;
    final objs = await Repo.objects(cid);
    if (!mounted) return;
    final obj = objs.length == 1 ? objs.first['id'] as String : await chooseObject(context, cid);
    if (!mounted) return;
    String? eqId;
    if (obj != null) {
      final eq = await Repo.equipmentList(objectId: obj);
      if (!mounted) return;
      if (eq.isNotEmpty) {
        eqId = await pickFrom<String>(context, 'Оборудование',
            [('— весь объект —', '-'), for (final e in eq) (e['name'] as String, e['id'] as String)]);
        if (eqId == '-') eqId = null;
      }
    }
    if (!mounted) return;
    final title = await askText(context, 'Что запланировано', initial: 'ТО');
    if (title == null || title.isEmpty) return;
    Repo.addEvent(DateFormat('yyyy-MM-dd').format(d), title,
        objectId: obj, customerId: cid, equipmentIds: [if (eqId != null) eqId]);
    dataChanged();
  }

  Future<void> _actions(Rec ev) => toEventActions(context, ev);

  @override
  Widget build(BuildContext context) {
    final todayIso = today();
    return Scaffold(
      appBar: AppBar(title: const Text('Календарь')),
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.add)),
      body: ListenableBuilder(
        listenable: dataVersion,
        builder: (context, _) => FutureBuilder(
          future: Repo.calendar(onlyPlanned: false),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Ошибка: ${snap.error}'));
            final all = snap.data ?? [];
            // план: предстоящие ТО с сегодняшнего дня до конца следующего месяца
            final n = DateTime.now();
            final till = Repo.isoDate(DateTime(n.year, n.month + 2, 0));
            final planned = all.where((e) => e['status'] == 'planned').toList();
            final overdueL = planned.where((e) => (e['date'] as String).compareTo(todayIso) < 0).toList();
            final planL = planned
                .where((e) => (e['date'] as String).compareTo(todayIso) >= 0 && (e['date'] as String).compareTo(till) <= 0)
                .toList();
            final list = switch (_mode) { 'overdue' => overdueL, 'plan' => planL, _ => all };
            final cs = Theme.of(context).colorScheme;
            final children = <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                // цветные «пилюли» как в «Материалах»: план — часы, просроченные — треугольник, все — список
                child: StatusChips<String>(
                  selected: _mode,
                  onSelected: (v) => setState(() => _mode = v),
                  items: [
                    StatusChip('plan', Icons.schedule, 'План', planL.length, fg: AppColors.blueFg, bg: AppColors.blueBg),
                    StatusChip('overdue', Icons.warning_amber_rounded, 'Просроченные', overdueL.length,
                        fg: AppColors.redFg, bg: AppColors.redBg),
                    StatusChip('all', Icons.format_list_bulleted, 'Все, с выполненными', all.length),
                  ],
                ),
              ),
            ];
            if (snap.hasData && list.isEmpty) {
              children.add(Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                    child: Text(_mode == 'overdue' ? 'Просроченных ТО нет' : 'На этот и следующий месяц ТО нет')),
              ));
            }
            String? lastMonth;
            for (final ev in list) {
              final d = DateTime.tryParse(ev['date'] as String) ?? DateTime.now();
              final m = DateFormat('LLLL yyyy', 'ru').format(d);
              if (m != lastMonth) {
                children.add(SectionTitle(m[0].toUpperCase() + m.substring(1)));
                lastMonth = m;
              }
              final overdue = ev['status'] == 'planned' && (ev['date'] as String).compareTo(todayIso) < 0;
              children.add(ListTile(
                leading: CircleAvatar(
                  backgroundColor: overdue ? cs.errorContainer : cs.secondaryContainer,
                  child: Text('${d.day}'),
                ),
                title: Text(ev['title'] as String,
                    style: ev['status'] != 'planned' ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
                subtitle: Text([
                  ev['customerName'],
                  ev['objectName'],
                  ev['equipmentName'],
                  if (overdue) 'просрочено',
                  if (ev['status'] == 'skipped') 'пропущено',
                ].whereType<String>().join(' · ')),
                onTap: ev['status'] == 'planned' ? () => _actions(ev) : null,
              ));
            }
            return ListView(padding: const EdgeInsets.only(bottom: 100), children: children);
          },
        ),
      ),
    );
  }
}
