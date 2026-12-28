import 'package:flutter/material.dart';

import 'comment_field.dart';
import 'repo.dart';
import 'settings.dart';

/// Строка баланса: зелёный — аванс, жёлтый — долг в пределах лимита,
/// красный — лимит превышен. Ноль не показывается.
class BalanceView extends StatelessWidget {
  final BalanceInfo info;
  final bool big;
  const BalanceView(this.info, {super.key, this.big = false});

  @override
  Widget build(BuildContext context) {
    final st = info.state;
    if (st == null) return const SizedBox.shrink();
    final color = Settings.instance.balanceColor(st, Theme.of(context).brightness);
    final e = info.expected;
    final word = e > 0 ? 'Аванс' : 'Долг';
    final amount = '${e > 0 ? '+' : '−'}${money(e.abs())}';
    final style = (big ? Theme.of(context).textTheme.titleLarge : Theme.of(context).textTheme.bodyLarge)
        ?.copyWith(color: color, fontWeight: FontWeight.bold);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$word: $amount${st == BalanceState.minus ? '  · лимит превышен' : ''}', style: style),
        if (info.openSum > 0)
          Text('на счёте ${money(info.balance)}, открытые наряды ${money(info.openSum)}',
              style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Окно ввода на весь экран (вместо всплывающего): заголовок сверху, «назад» — отмена,
/// внизу кнопки окна; «OK» показывается как «Сохранить».
Future<T?> showFormPage<T>({required BuildContext context, required WidgetBuilder builder}) =>
    Navigator.push<T>(context, MaterialPageRoute<T>(builder: builder));

class FormDialog extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final bool scroll;
  const FormDialog({super.key, this.title, this.content, this.actions, this.scroll = true});

  static bool _isCancel(Widget a) => a is TextButton && a.child is Text && (a.child as Text).data == 'Отмена';

  @override
  Widget build(BuildContext context) {
    final acts = (actions ?? const <Widget>[]).where((a) => !_isCancel(a)).toList();
    Widget btn(Widget a) {
      if (a is FilledButton) {
        final label = a.child is Text && (a.child as Text).data == 'OK' ? const Text('Сохранить') : a.child;
        return Expanded(
            child: FilledButton(
                onPressed: a.onPressed,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: label));
      }
      return a;
    }

    final body = Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: content);
    return Scaffold(
      appBar: AppBar(title: title),
      body: scroll ? SingleChildScrollView(child: body) : body,
      bottomNavigationBar: acts.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
                child: Row(children: [
                  for (final a in acts) ...[btn(a), const SizedBox(width: 8)],
                ]),
              ),
            ),
    );
  }
}

/// Ввод текста. У текстовых полей — кнопка 🎤, у числовых — цифровая клавиатура без микрофона.
Future<String?> askText(BuildContext context, String title,
    {String initial = '', String? hint, TextInputType? keyboard, int maxLines = 1}) {
  final c = TextEditingController(text: initial);
  final numeric = keyboard != null && keyboard != TextInputType.text && keyboard != TextInputType.multiline;
  return showFormPage<String>(
    context: context,
    builder: (ctx) => FormDialog(
      title: Text(title),
      content: SizedBox(
        width: double.maxFinite,
        child: numeric
            ? TextField(
                controller: c,
                autofocus: true,
                keyboardType: keyboard,
                decoration: InputDecoration(hintText: hint),
              )
            : VoiceField(controller: c, hint: hint, maxLines: maxLines < 3 ? 3 : maxLines),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

Future<double?> askNumber(BuildContext context, String title, {double? initial}) async {
  final s = await askText(context, title,
      initial: initial == null ? '' : _trim(initial), keyboard: const TextInputType.numberWithOptions(decimal: true));
  if (s == null || s.isEmpty) return null;
  return double.tryParse(s.replaceAll(',', '.').replaceAll(' ', ''));
}

String _trim(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

Future<T?> pickFrom<T>(BuildContext context, String title, List<(String, T)> items) {
  return showDialog<T>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(title),
      children: [
        for (final it in items)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, it.$2), child: Text(it.$1)),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String text) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Да')),
      ],
    ),
  );
  return r ?? false;
}

void toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
        child: Row(children: [
          Expanded(
              child: Text(text,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w800))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Раскладывает плоский список «заголовок, строки, заголовок, строки…» по карточкам:
/// строки после каждого SectionTitle попадают в одну белую карточку.
List<Widget> groupIntoCards(List<Widget> items) {
  final out = <Widget>[];
  var group = <Widget>[];
  void flush() {
    if (group.isEmpty) return;
    out.add(Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: group)));
    group = <Widget>[];
  }

  for (final w in items) {
    if (w is SectionTitle) {
      flush();
      out.add(w);
    } else {
      group.add(w);
    }
  }
  flush();
  return out;
}

/// Поле в рамке с названием в верхнем левом углу — для всего, что не набирается с клавиатуры:
/// выбор из списка, дата, переключатель, варианты. Выглядит так же, как поле ввода.
class FieldBox extends StatelessWidget {
  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool enabled;
  const FieldBox({super.key, required this.label, required this.child, this.onTap, this.trailing, this.enabled = true});

  /// Значение текстом; пустое — бледная подсказка.
  factory FieldBox.text({
    Key? key,
    required String label,
    required String? value,
    String hint = 'выбрать',
    VoidCallback? onTap,
    Widget? trailing,
    bool enabled = true,
  }) =>
      FieldBox(
        key: key,
        label: label,
        onTap: onTap,
        enabled: enabled,
        trailing: trailing ?? (onTap == null ? null : const Icon(Icons.chevron_right)),
        child: Builder(
          builder: (context) => Text(
            value == null || value.isEmpty ? hint : value,
            style: TextStyle(
              fontSize: 16,
              color: value == null || value.isEmpty
                  ? Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6)
                  : null,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final box = InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        enabled: enabled,
        suffixIcon: trailing,
        contentPadding: EdgeInsets.fromLTRB(14, 14, trailing == null ? 14 : 4, 14),
      ),
      child: child,
    );
    return onTap == null || !enabled
        ? box
        : InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: box);
  }
}

/// Маленькая подпись группы заглавными буквами (как в настройках).
class GroupLabel extends StatelessWidget {
  final String text;
  final Color? color;
  const GroupLabel(this.text, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 16, 4),
        child: Text(text.toUpperCase(),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: color ?? Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// Плашка-статус: цветной фон, тёмный текст того же тона.
class Pill extends StatelessWidget {
  final String text;
  final Color bg, fg;
  final bool dot;
  final VoidCallback? onTap;
  const Pill(this.text, {super.key, required this.bg, required this.fg, this.dot = false, this.onTap});
  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot) ...[
          Container(width: 7, height: 7, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(text,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
    return onTap == null ? body : InkWell(borderRadius: BorderRadius.circular(999), onTap: onTap, child: body);
  }
}

/// Карточка раздела: заголовок с суммой и кнопкой, строки через разделитель.
class SectionCard extends StatelessWidget {
  final String title;
  final String? sub;
  final Widget? action;
  final List<Widget> children;
  const SectionCard({super.key, required this.title, this.sub, this.action, required this.children});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(children: [
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                if (sub != null)
                  TextSpan(
                      text: '  ·  $sub',
                      style: t.titleSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ])),
            ),
            if (action != null) action!,
          ]),
        ),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(indent: 16, endIndent: 16),
          children[i],
        ],
        const SizedBox(height: 6),
      ]),
    );
  }
}

/// Кнопка «+ Что-то» в заголовке карточки.
class AddButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const AddButton(this.label, {super.key, required this.onPressed});
  @override
  Widget build(BuildContext context) => FilledButton.tonal(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onPressed,
        child: Text('+ $label'),
      );
}

/// Одна «пилюля» фильтра: значок, число, подсказка; fg/bg — свой цвет (null — нейтральная «Все»).
class StatusChip<T> {
  final T value;
  final IconData icon;
  final String tip;
  final int count;
  final Color? fg;
  final Color? bg;
  const StatusChip(this.value, this.icon, this.tip, this.count, {this.fg, this.bg});
}

/// Фильтр-«пилюли» как во вкладке «Материалы»: у каждой свой цвет, значок и число.
class StatusChips<T> extends StatelessWidget {
  final List<StatusChip<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  const StatusChips({super.key, required this.items, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final it in items)
        Tooltip(
          message: it.tip,
          child: it.fg == null
              ? ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(it.icon, size: 20, color: selected == it.value ? cs.surface : cs.onSurface),
                  label: Text('${it.count}', semanticsLabel: '${it.tip}: ${it.count}'),
                  selected: selected == it.value,
                  selectedColor: cs.onSurface,
                  labelStyle: TextStyle(
                      color: selected == it.value ? cs.surface : cs.onSurface, fontWeight: FontWeight.w800),
                  onSelected: (_) => onSelected(it.value),
                )
              : ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(it.icon, size: 20, color: it.fg),
                  label: Text('${it.count}', semanticsLabel: '${it.tip}: ${it.count}'),
                  selected: selected == it.value,
                  backgroundColor: it.bg,
                  selectedColor: it.bg,
                  side: selected == it.value ? BorderSide(color: it.fg!, width: 2) : BorderSide.none,
                  labelStyle: TextStyle(color: it.fg, fontWeight: FontWeight.w800),
                  onSelected: (_) => onSelected(it.value),
                ),
        ),
    ]);
  }
}
