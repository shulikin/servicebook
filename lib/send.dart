import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import 'gemini.dart';
import 'pdf_doc.dart';
import 'repo.dart';
import 'widgets.dart';

/// Отправка документа заказчику: язык → перевод (ka/en) → «проверить» или «сразу» → Поделиться.
Future<void> sendDocument(BuildContext context, DocRef doc, String? customerId) async {
  final c = await Repo.customer(customerId);
  if (!context.mounted) return;
  final last = c?['docLang'] as String?;
  final langs = ['ka', 'en', 'ru'];
  if (last != null) {
    langs
      ..remove(last)
      ..insert(0, last);
  }
  final lang = await pickFrom<String>(context, '${doc.title}: язык документа', [
    for (final l in langs) ('${langNames[l]}${l == last ? '  (как в прошлый раз)' : ''}', l),
  ]);
  if (lang == null || !context.mounted) return;
  if (customerId != null) Repo.updateCustomer(customerId, {'docLang': lang});

  // перевод: берём сохранённый, недостающее — через Gemini
  final texts = (await PdfDoc.textsFor(doc)).toSet().toList();
  var tr = <String, String>{};
  if (lang != 'ru' && texts.isNotEmpty) {
    tr = await Repo.translations(lang, texts);
    final missing = texts.where((t) => !tr.containsKey(t)).toList();
    if (missing.isNotEmpty) {
      if (!context.mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(children: [CircularProgressIndicator(), SizedBox(width: 20), Text('Перевожу…')]),
        ),
      );
      var spinner = true;
      try {
        final out = await Gemini.translateTo(lang, missing);
        for (var i = 0; i < missing.length; i++) {
          tr[missing[i]] = out[i];
          Repo.saveTranslation(missing[i], lang, out[i]);
        }
      } catch (e) {
        if (!context.mounted) return;
        Navigator.pop(context);
        spinner = false;
        final go = await confirm(context, 'Перевод не получился:\n$e\n\nСоставить документ с русскими строками?');
        if (!go) return;
      }
      if (spinner && context.mounted) Navigator.pop(context);
    }
  }
  if (!context.mounted) return;

  final check = await pickFrom<bool>(context, 'Перед отправкой', [
    ('Проверить документ', true),
    ('Отправить сразу', false),
  ]);
  if (check == null || !context.mounted) return;
  if (check) {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => DocPreviewScreen(doc: doc, lang: lang, texts: texts, tr: tr)));
  } else {
    await _share(doc, lang, tr);
  }
}

String _fileName(DocRef d, String lang) => '${switch (d.type) {
      'order' => 'WorkOrder',
      'invoice' => 'Invoice',
      _ => 'Receipt'
    }}_${d.id.substring(0, 6)}_$lang.pdf';

Future<void> _share(DocRef doc, String lang, Map<String, String> tr) async {
  final bytes = await PdfDoc.build(doc, lang, tr);
  await Printing.sharePdf(bytes: bytes, filename: _fileName(doc, lang));
}

/// Предпросмотр PDF с правкой перевода.
class DocPreviewScreen extends StatefulWidget {
  final DocRef doc;
  final String lang;
  final List<String> texts;
  final Map<String, String> tr;
  const DocPreviewScreen({super.key, required this.doc, required this.lang, required this.texts, required this.tr});
  @override
  State<DocPreviewScreen> createState() => _DocPreviewScreenState();
}

class _DocPreviewScreenState extends State<DocPreviewScreen> {
  late Map<String, String> _tr = Map.of(widget.tr);
  int _rev = 0;

  Future<void> _editTranslation() async {
    final ctrls = {for (final t in widget.texts) t: TextEditingController(text: _tr[t] ?? t)};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Перевод: ${langNames[widget.lang]}'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            for (final t in widget.texts) ...[
              Text(t, style: const TextStyle(fontWeight: FontWeight.bold)),
              TextField(controller: ctrls[t], maxLines: null),
              const SizedBox(height: 12),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
        ],
      ),
    );
    if (ok != true) return;
    final next = Map.of(_tr);
    for (final e in ctrls.entries) {
      final v = e.value.text.trim();
      if (v.isEmpty) continue;
      next[e.key] = v;
      Repo.saveTranslation(e.key, widget.lang, v);
    }
    setState(() {
      _tr = next;
      _rev++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = widget.lang != 'ru' && widget.texts.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.doc.title} · ${langNames[widget.lang]}'),
        actions: [
          if (canEdit)
            IconButton(icon: const Icon(Icons.translate), tooltip: 'Править перевод', onPressed: _editTranslation),
        ],
      ),
      body: PdfPreview(
        key: ValueKey(_rev),
        build: (_) => PdfDoc.build(widget.doc, widget.lang, _tr),
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        allowPrinting: true,
        allowSharing: false,
        pdfFileName: _fileName(widget.doc, widget.lang),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _share(widget.doc, widget.lang, _tr),
        icon: const Icon(Icons.send),
        label: const Text('Отправить'),
      ),
    );
  }
}
