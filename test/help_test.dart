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

  for (final book in [phoneHelp, webHelp]) {
    test('${book.title}: каждая ссылка ведёт на термин глоссария', () {
      helpBook = book;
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
      helpBook = phoneHelp;
      expect(missing, isEmpty);
      expect(links, greaterThan(15));
    });

    test('${book.title}: глоссарий отдельно от глав', () {
      expect(book.chapters.any((c) => c.title.contains('Глоссарий')), isFalse);
      expect(book.glossary.length, greaterThan(15));
    });

    test('${book.title}: брошюра PDF собирается', () async {
      helpBook = book;
      final b = await buildHelpPdf(version: 'Версия test');
      helpBook = phoneHelp;
      expect(b.length, greaterThan(20000));
      expect(ascii.decode(b.sublist(0, 4)), '%PDF');
    });
  }

  test('в инструкции телефона нет денег ремонтника: оплат, баланса, наценки в настройках', () {
    final ch = phoneHelp.chapters.firstWhere((c) => c.title.startsWith('9.'));
    final text = ch.blocks.map((b) => b.$3).join(' ');
    expect(text, contains('администратор'));
    expect(phoneHelp.glossary.any((g) => g.$1 == 'Баланс заказчика'), isFalse);
    expect(webHelp.glossary.any((g) => g.$1 == 'Баланс заказчика'), isTrue);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('экран «Инструкция» · шрифт ${(scale * 100).round()} %', (t) async {
      await pumpAt(t, const HelpScreen(), scale);
      expect(find.text('Скачать брошюру (PDF)'), findsOneWidget);
      expect(find.text('1. Вход и роль'), findsOneWidget);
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
