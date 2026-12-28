import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'help_text.dart';
import 'pdf_doc.dart';

/// Кусок строки инструкции: обычный текст, жирный или ссылка на термин глоссария.
class HelpRun {
  final String text;
  final bool bold;
  final String? term;
  const HelpRun(this.text, {this.bold = false, this.term});
}

final _re = RegExp(r'\*\*(.+?)\*\*|\[\[(.+?)\|(.+?)\]\]');

/// Разобрать разметку: **жирный**, [[текст|Термин]].
List<HelpRun> parseHelp(String s) {
  final out = <HelpRun>[];
  var pos = 0;
  for (final m in _re.allMatches(s)) {
    if (m.start > pos) out.add(HelpRun(s.substring(pos, m.start)));
    if (m.group(1) != null) {
      // внутри жирного тоже могут быть ссылки
      for (final r in parseHelp(m.group(1)!)) {
        out.add(HelpRun(r.text, bold: true, term: r.term));
      }
    } else {
      out.add(HelpRun(m.group(2)!, term: m.group(3)));
    }
    pos = m.end;
  }
  if (pos < s.length) out.add(HelpRun(s.substring(pos)));
  return out;
}

/// Текст без разметки — для поиска.
String plainHelp(String s) => parseHelp(s).map((r) => r.text).join();

/// Номер термина в глоссарии или -1.
int glossaryIndex(String term) => helpGlossary.indexWhere((g) => g.$1 == term);

/// Символы, которых нет в шрифте PDF.
String _pdfSafe(String s) => s
    .replaceAll('→', '›')
    .replaceAll('⋮', '(меню)')
    .replaceAll('ⓘ', '(i)')
    .replaceAll('✔', 'V')
    .replaceAll('⧉', '(копировать)')
    .replaceAll('＋', '+');

/// Брошюра инструкции в PDF: оглавление, главы, глоссарий; термины в тексте — ссылки на глоссарий.
Future<Uint8List> buildHelpPdf({String version = ''}) async {
  final theme = await PdfDoc.theme();
  final doc = pw.Document(title: 'ServiceBook — инструкция', theme: theme);
  const accent = PdfColor.fromInt(0xFF1E6FD9);

  pw.Widget para(String s, {double size = 10.5, pw.FontWeight? weight}) {
    return pw.RichText(
      text: pw.TextSpan(
        style: pw.TextStyle(fontSize: size, fontWeight: weight, lineSpacing: 2),
        children: [
          for (final r in parseHelp(s))
            pw.TextSpan(
              text: _pdfSafe(r.text),
              style: r.term != null
                  ? pw.TextStyle(color: accent, decoration: pw.TextDecoration.underline,
                      fontWeight: r.bold ? pw.FontWeight.bold : null)
                  : (r.bold ? pw.TextStyle(fontWeight: pw.FontWeight.bold) : null),
              annotation: r.term != null && glossaryIndex(r.term!) >= 0
                  ? pw.AnnotationLink('g${glossaryIndex(r.term!)}')
                  : null,
            ),
        ],
      ),
    );
  }

  pw.Widget block(HelpBlock b) {
    final (type, level, text, n) = b;
    switch (type) {
      case 'h':
        return pw.Padding(
            padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
            child: para(text, size: 12.5, weight: pw.FontWeight.bold));
      case 'li':
      case 'ol':
        return pw.Padding(
          padding: pw.EdgeInsets.only(left: 12.0 + level * 16, bottom: 3),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.SizedBox(width: 16, child: pw.Text(type == 'ol' ? '$n.' : '•', style: const pw.TextStyle(fontSize: 10.5))),
            pw.Expanded(child: para(text)),
          ]),
        );
      default:
        return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 6), child: para(text));
    }
  }

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 48, marginRight: 48, marginTop: 48, marginBottom: 48),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
    ),
    build: (ctx) => [
      pw.Text('ServiceBook — инструкция', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
      if (version.isNotEmpty) pw.Text(version, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.SizedBox(height: 14),
      pw.Text('Содержание', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      for (var i = 0; i < helpChapters.length; i++)
        pw.Link(
          destination: 'c$i',
          child: pw.Text(_pdfSafe(helpChapters[i].title), style: const pw.TextStyle(fontSize: 10.5, color: accent)),
        ),
      pw.Link(destination: 'glossary', child: pw.Text('Глоссарий', style: const pw.TextStyle(fontSize: 10.5, color: accent))),
      for (var i = 0; i < helpChapters.length; i++) ...[
        pw.Outline(
          name: 'c$i',
          title: _pdfSafe(helpChapters[i].title),
          child: pw.Padding(
            padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
            child: pw.Text(_pdfSafe(helpChapters[i].title),
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          ),
        ),
        for (final b in helpChapters[i].blocks) block(b),
      ],
      pw.Outline(
        name: 'glossary',
        title: 'Глоссарий',
        child: pw.Padding(
          padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
          child: pw.Text('Глоссарий', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        ),
      ),
      for (var i = 0; i < helpGlossary.length; i++)
        pw.Anchor(
          name: 'g$i',
          child: pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(_pdfSafe(helpGlossary[i].$1), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              para(helpGlossary[i].$2),
            ]),
          ),
        ),
    ],
  ));
  return doc.save();
}
