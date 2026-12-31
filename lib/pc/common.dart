// Общие элементы экранов версии для ПК.
import 'package:flutter/material.dart';

import '../audit.dart';
import '../repo.dart';

Color sevColor(BuildContext context, Sev? s) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (s) {
    Sev.bad => dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828),
    Sev.warn => dark ? const Color(0xFFFFCC80) : const Color(0xFFB26A00),
    Sev.info => Theme.of(context).colorScheme.onSurfaceVariant,
    null => const Color(0xFF2E7D32),
  };
}

IconData sevIcon(Sev? s) => switch (s) {
      Sev.bad => Icons.error_outline,
      Sev.warn => Icons.warning_amber_rounded,
      Sev.info => Icons.info_outline,
      null => Icons.check_circle_outline,
    };

/// Заголовок страницы: название, фильтры, поиск, кнопки.
class PageHead extends StatelessWidget {
  final String title;
  final Widget? filters;
  final List<Widget> actions;
  final ValueChanged<String>? onSearch;
  final String searchHint;
  const PageHead(
      {super.key,
      required this.title,
      this.filters,
      this.actions = const [],
      this.onSearch,
      this.searchHint = 'Номер или заказчик'});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        child: Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            if (filters != null) filters!,
            if (onSearch != null)
              SizedBox(
                width: 280,
                child: TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: searchHint, isDense: true),
                  onChanged: onSearch,
                ),
              ),
            ...actions,
          ],
        ),
      );
}

/// Строка-пояснение под заголовком.
class PageNote extends StatelessWidget {
  final String text;
  const PageNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(text));
}

/// Таблица с прокруткой в обе стороны.
class TableBox extends StatelessWidget {
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final String empty;
  const TableBox({super.key, required this.columns, required this.rows, this.empty = 'Ничего нет'});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Padding(padding: const EdgeInsets.all(24), child: Text(empty));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          headingTextStyle: const TextStyle(fontWeight: FontWeight.w800),
          columnSpacing: 24,
          dataRowMinHeight: 44,
          dataRowMaxHeight: double.infinity,
          columns: columns,
          rows: rows,
        ),
      ),
    );
  }
}

Widget issuesCell(BuildContext context, List<Issue> issues, {int max = 2}) {
  if (issues.isEmpty) return Icon(sevIcon(null), color: sevColor(context, null), size: 20);
  final shown = issues.take(max).toList();
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final i in shown)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(sevIcon(i.sev), size: 18, color: sevColor(context, i.sev)),
            const SizedBox(width: 6),
            Flexible(child: Text(i.text, style: TextStyle(color: sevColor(context, i.sev)))),
          ]),
        if (issues.length > max) Text('и ещё ${issues.length - max}…'),
      ]),
    ),
  );
}

Widget issuesList(BuildContext context, List<Issue> issues) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (issues.isEmpty)
          Row(children: [
            Icon(sevIcon(null), color: sevColor(context, null)),
            const SizedBox(width: 8),
            const Text('Замечаний нет'),
          ]),
        for (final i in issues)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(sevIcon(i.sev), color: sevColor(context, i.sev)),
              const SizedBox(width: 8),
              Expanded(child: Text(i.text)),
            ]),
          ),
      ],
    );

Text moneyText(BuildContext context, double v, {bool signColor = false, bool bold = false}) => Text(
      money(v),
      style: TextStyle(
        fontFeatures: const [FontFeature.tabularFigures()],
        color: !signColor || v.abs() < 0.005 ? null : (v < 0 ? sevColor(context, Sev.bad) : sevColor(context, null)),
        fontWeight: signColor || bold ? FontWeight.w700 : null,
      ),
    );

Widget wrapCell(String text, {double max = 260, bool bold = false}) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: max),
    child: Text(text, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null));

bool matches(String q, List<String?> fields) {
  final s = q.trim().toLowerCase();
  if (s.isEmpty) return true;
  return fields.any((f) => (f ?? '').toLowerCase().contains(s));
}

/// Диалог с таблицами внутри (широкий).
Future<T?> wideDialog<T>(BuildContext context,
        {required String title, required List<Widget> children, List<Widget> Function(BuildContext)? actions}) =>
    showDialog<T>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 820,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ),
        actions: [
          ...?actions?.call(ctx),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Закрыть')),
        ],
      ),
    );

/// Подзаголовок внутри диалога.
class DlgTitle extends StatelessWidget {
  final String text;
  const DlgTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      );
}

/// Ввод суммы.
Future<double?> askMoney(BuildContext context, String title, {double? initial, String? hint}) async {
  final c = TextEditingController(text: initial == null ? '' : numStr(initial));
  final v = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (hint != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(hint)),
        TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: '₾'),
          onSubmitted: (x) => Navigator.pop(ctx, x),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
      ],
    ),
  );
  if (v == null) return null;
  return safeNum(v, negative: true);
}

/// Число из поля ввода; не число, NaN, бесконечность — 0. Отрицательные допускаются (скидка в счёте).
double parseNum(String s) => safeNum(s, negative: true) ?? 0;
