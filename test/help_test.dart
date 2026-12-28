// Инструкция: разметка, ссылки на глоссарий, брошюра PDF, экраны.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/help.dart';
import 'package:servicebook/help_text.dart';
import 'package:servicebook/screens/help.dart';

import 'helpers.dart';

Future<void> pumpAt(WidgetTester t, Widget w, double scale) async {
  await t.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(
    builder: (c, child) => MediaQuery(
      data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: w,
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(initTestEnv);

  test('разметка: жирный и ссылки на термины', () {
    final r = parseHelp('Это **жирно** и [[наряды|Наряд]].');
    expect(r.map((x) => x.text).join(), 'Это жирно и наряды.');
    expect(r.firstWhere((x) => x.bold).text, 'жирно');
    expect(r.firstWhere((x) => x.term != null).term, 'Наряд');
  });

  test('каждая ссылка в тексте ведёт на существующий термин глоссария', () {
    final missing = <String>[];
    var links = 0;
    for (final c in helpChapters) {
      for (final b in c.blocks) {
        for (final r in parseHelp(b.$3)) {
          if (r.term == null) continue;
          links++;
          if (glossaryIndex(r.term!) < 0) missing.add(r.term!);
        }
      }
    }
    expect(missing, isEmpty);
    expect(links, greaterThan(40));
  });

  test('глава 12 — глоссарий, а не текст: в главах его нет, терминов больше 50', () {
    expect(helpChapters.any((c) => c.title.contains('Глоссарий')), isFalse);
    expect(helpGlossary.length, greaterThan(50));
  });

  test('брошюра PDF собирается', () async {
    final b = await buildHelpPdf(version: 'Версия test');
    expect(b.length, greaterThan(20000));
    expect(ascii.decode(b.sublist(0, 4)), '%PDF');
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('экран «Инструкция» · шрифт ${(scale * 100).round()} %', (t) async {
      await pumpAt(t, const HelpScreen(), scale);
      expect(find.text('Скачать брошюру (PDF)'), findsOneWidget);
      expect(find.text('1. Начало работы'), findsOneWidget);
    });

    testWidgets('глава «Наряд» и переход «Далее» · шрифт ${(scale * 100).round()} %', (t) async {
      final i = helpChapters.indexWhere((c) => c.title.startsWith('4.'));
      await pumpAt(t, HelpChapterScreen(index: i), scale);
      expect(find.text(helpChapters[i].title), findsOneWidget);
      await t.tap(find.text('Далее'));
      await t.pumpAndSettle();
      expect(find.text(helpChapters[i + 1].title), findsOneWidget);
    });

    testWidgets('глоссарий открывается на нужном термине · шрифт ${(scale * 100).round()} %', (t) async {
      await pumpAt(t, const GlossaryScreen(focus: 'Нормо-час'), scale);
      expect(find.text('Нормо-час'), findsOneWidget);
    });
  }
}
