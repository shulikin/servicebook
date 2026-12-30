import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../help.dart';
import '../help_text.dart';
import '../widgets.dart';

const appVersion = '0.24';

/// Текст с разметкой инструкции: жирный и ссылки на глоссарий.
class HelpText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const HelpText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyLarge;
    final link = Theme.of(context).colorScheme.primary;
    return Text.rich(TextSpan(style: base, children: [
      for (final r in parseHelp(text))
        TextSpan(
          text: r.text,
          style: TextStyle(
            fontWeight: r.bold ? FontWeight.w700 : null,
            color: r.term != null ? link : null,
            decoration: r.term != null ? TextDecoration.underline : null,
          ),
          recognizer: r.term == null
              ? null
              : (TapGestureRecognizer()
                ..onTap = () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => GlossaryScreen(focus: r.term)))),
        ),
    ]));
  }
}

Future<void> shareHelpPdf(BuildContext context) async {
  final bytes = await buildHelpPdf(version: 'Версия $appVersion');
  await Printing.sharePdf(bytes: bytes, filename: '${helpBook.file}-$appVersion.pdf');
}

/// Настройки → Инструкция: главы, глоссарий, поиск, скачать брошюру.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});
  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  String _q = '';
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    bool hit(HelpChapter c) =>
        q.isEmpty ||
        c.title.toLowerCase().contains(q) ||
        c.blocks.any((b) => plainHelp(b.$3).toLowerCase().contains(q));
    final terms = q.isEmpty
        ? const <(String, String)>[]
        : helpGlossary.where((g) => g.$1.toLowerCase().contains(q) || plainHelp(g.$2).toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Инструкция')),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      await shareHelpPdf(context);
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download),
            label: const Text('Скачать брошюру (PDF)'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            decoration: const InputDecoration(labelText: 'Поиск по инструкции', prefixIcon: Icon(Icons.search)),
            onChanged: (v) => setState(() => _q = v.trim()),
          ),
        ),
        const SectionTitle('Главы'),
        for (var i = 0; i < helpChapters.length; i++)
          if (hit(helpChapters[i]))
            ListTile(
              title: Text(helpChapters[i].title),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HelpChapterScreen(index: i))),
            ),
        ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: const Text('Глоссарий'),
          subtitle: Text('${helpGlossary.length} терминов'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GlossaryScreen())),
        ),
        if (terms.isNotEmpty) ...[
          const SectionTitle('Термины'),
          for (final g in terms)
            ListTile(
              title: Text(g.$1),
              subtitle: Text(plainHelp(g.$2), maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GlossaryScreen(focus: g.$1))),
            ),
        ],
      ]),
    );
  }
}

/// Глава инструкции с переходом «Назад» / «Далее».
/// Открыть справку сразу на нужной главе (по началу названия, например «5.»)
/// и, если задан, на подзаголовке внутри главы («Счета»). Не нашлась — оглавление.
void openHelpAt(BuildContext context, String chapterPrefix, {String? heading}) {
  final i = helpChapters.indexWhere((c) => c.title.startsWith(chapterPrefix));
  Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => i < 0 ? const HelpScreen() : HelpChapterScreen(index: i, heading: heading)));
}

class HelpChapterScreen extends StatelessWidget {
  final int index;
  final String? heading;
  const HelpChapterScreen({super.key, required this.index, this.heading});

  @override
  Widget build(BuildContext context) {
    final c = helpChapters[index];
    final t = Theme.of(context).textTheme;
    Widget block(HelpBlock b) {
      final (type, level, text, n) = b;
      switch (type) {
        case 'h':
          final h = Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: HelpText(text, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          );
          // подзаголовок, про который спросили «?», — прокрутить к нему и подсветить
          if (heading != null && text.startsWith(heading!)) {
            return _ScrollHere(
                child: ColoredBox(color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .5), child: h));
          }
          return h;
        case 'li':
        case 'ol':
          return Padding(
            padding: EdgeInsets.fromLTRB(16.0 + level * 20, 3, 16, 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 24, child: Text(type == 'ol' ? '$n.' : '•', style: t.bodyLarge)),
              Expanded(child: HelpText(text)),
            ]),
          );
        default:
          return Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 6), child: HelpText(text));
      }
    }

    void go(int i) => Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => HelpChapterScreen(index: i)));

    return Scaffold(
      appBar: AppBar(title: Text(c.title)),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [for (final b in c.blocks) block(b)]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: index > 0 ? () => go(index - 1) : null,
                icon: const Icon(Icons.arrow_back),
                label: const Text('Назад'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: index < helpChapters.length - 1
                    ? () => go(index + 1)
                    : () => Navigator.pushReplacement(
                        context, MaterialPageRoute(builder: (_) => const GlossaryScreen())),
                icon: const Icon(Icons.arrow_forward),
                label: Text(index < helpChapters.length - 1 ? 'Далее' : 'Глоссарий'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Глоссарий; focus — термин, к которому прокрутить и который подсветить.
class GlossaryScreen extends StatefulWidget {
  final String? focus;
  const GlossaryScreen({super.key, this.focus});
  @override
  State<GlossaryScreen> createState() => _GlossaryScreenState();
}

class _GlossaryScreenState extends State<GlossaryScreen> {
  final _keys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    for (final g in helpGlossary) {
      _keys[g.$1] = GlobalKey();
    }
    final f = widget.focus;
    if (f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _keys[f]?.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Глоссарий')),
      // все термины строятся сразу, чтобы можно было прокрутить к нужному
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final g in helpGlossary)
            Container(
              key: _keys[g.$1],
              color: g.$1 == widget.focus ? cs.primaryContainer.withValues(alpha: 0.5) : null,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g.$1, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                HelpText(g.$2),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Прокручивает список так, чтобы этот блок оказался вверху экрана.
class _ScrollHere extends StatefulWidget {
  final Widget child;
  const _ScrollHere({required this.child});
  @override
  State<_ScrollHere> createState() => _ScrollHereState();
}

class _ScrollHereState extends State<_ScrollHere> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 300));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
