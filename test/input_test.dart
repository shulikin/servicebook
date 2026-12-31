// Странный ввод: спецсимволы, разные письменности, огромные строки, «формулы», плохие числа.
// Ничего не должно падать: сохранение, поиск, сверка, PDF на трёх языках, Excel.
import 'dart:convert';

import 'package:excel/excel.dart' show Excel;
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/audit.dart';
import 'package:servicebook/pc/common.dart' as pc show matches, parseNum;
import 'package:servicebook/pc/export.dart';
import 'package:servicebook/pdf_doc.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/roles.dart';

import 'helpers.dart';

/// Строки, на которых обычно что-то ломается.
final weird = <String>[
  ' ',
  "O'Reilly \"Ltd\" `x`",
  r'C:\temp\$HOME {0} %s %d ${x}',
  '<script>alert(1)</script><b>жирный</b>',
  '=HYPERLINK("http://evil","клик")',
  '+7-999-000',
  '-5 штук',
  '@SUM(A1:A9)',
  'строка 1\nстрока 2\r\nстрока 3\tтаб',
  'ქართული ტექსტი — სერვისი',
  'مرحبا بالعالم עברית',
  '😀🔧⚙️ 👨‍🔧',
  '\u200B\u200E\u202E\uFEFFневидимые',
  'Ёлка ё Й й',
  '../../etc/passwd',
  'NULL undefined null NaN',
  'x' * 5000,
];

bool isPdf(List<int> b) => b.length > 1000 && ascii.decode(b.sublist(0, 4)) == '%PDF';

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);

  test('числа: мусор, бесконечность, NaN, отрицательные — не проходят', () {
    expect(safeNum('12,5'), 12.5);
    expect(safeNum('1 000,50'), 1000.5);
    expect(safeNum('1\u00A0000'), 1000);
    expect(safeNum(' 7 '), 7);
    for (final bad in ['', ' ', 'abc', '12abc', '1e309', 'NaN', 'Infinity', '1,2,3', '--5', '0x10', '1e3', '½']) {
      expect(safeNum(bad), isNull, reason: bad);
    }
    expect(safeNum('-5'), isNull);
    expect(safeNum('-5', negative: true), -5);
    expect(safeNum('99999999999'), isNull); // больше миллиарда — опечатка
    expect(pc.parseNum('мусор'), 0);
    expect(pc.parseNum('1e309'), 0);
  });

  test('почта: подмена букв, пробелы и «/» не проходят', () {
    expect(validEmail('alex@shulikin.com'), isTrue);
    expect(validEmail(' Alex@Shulikin.COM '), isTrue);
    for (final bad in ['alex@shulikin', 'alex shulikin@x.com', 'a/b@x.com', 'аlex@shulikin.com', '@x.com', 'a@@x.com', '']) {
      expect(validEmail(bad), isFalse, reason: bad);
    }
  });

  test('владелец: почта с кириллической «а» владельцем не считается', () async {
    expect(await rolesCached('alex@shulikin.com'), containsAll(Role.values));
    final fake = await rolesFor('аlex@shulikin.com'); // первая буква — кириллица
    expect(fake, isEmpty);
  });

  test('Excel: текст, похожий на формулу, выгружается как текст', () async {
    final (c, _) = await makeCustomer('=HYPERLINK("http://evil","клик")');
    final o = await makeOrder(c);
    await addLine(o, {'kind': 'work', 'description': '@SUM(A1)', 'qty': 1, 'price': 10, 'done': true});
    await Repo.closeOrder(o);
    await settle();
    final d = await AccData.load();
    final n = DateTime.now();
    final book = Excel.decodeBytes(buildMonthXlsx(d, n.year, n.month));
    final cells = [
      for (final row in book.tables['Наряды']!.rows)
        for (final c in row)
          if (c?.value != null) '${c!.value}'
    ];
    expect(cells.any((s) => s.startsWith('=')), isFalse);
    expect(cells.any((s) => s.startsWith('@')), isFalse);
    expect(cells, contains("'=HYPERLINK(\"http://evil\",\"клик\")"));
  });

  for (final (i, w) in weird.indexed) {
    test('странный ввод #$i (${w.length > 30 ? '${w.substring(0, 30)}…' : w.replaceAll('\n', '⏎')}): '
        'сохраняется, ищется, сверка, PDF, Excel', () async {
      final (c, _) = await makeCustomer(w);
      final o = await makeOrder(c);
      Repo.updateOrder(o, {'comment': w});
      await addLine(o, {'kind': 'work', 'description': w, 'qty': 1, 'price': 10, 'done': true, 'comment': w});
      await addLine(o, {'kind': 'part', 'description': w, 'qty': 2, 'orderQty': 3, 'price': 5, 'done': true});
      await Repo.closeOrder(o);
      await settle();
      final inv = await Repo.createFinal(c, o);
      final free = Repo.createFree(c, w, 15);
      final pay = Repo.addPayment(c, 10, 'bank', invoiceId: inv, note: w);
      Repo.buyToStock(w, 1, supplier: w);
      Repo.addSupplier({'name': w, 'note': w});
      await settle();

      // сохранилось как есть — без обрезки и «экранирования»
      expect(await Repo.customer(c), isNotNull);
      expect((await Repo.lines(o)).any((l) => l['description'] == w), isTrue);

      // поиск не падает и находит
      expect(pc.matches(w.length > 20 ? w.substring(0, 20) : w, [w]), isTrue);
      expect(pc.matches(w, ['другое']), w.trim().isEmpty);

      // сверка и Excel
      final d = await AccData.load();
      expect(() => auditInvoices(d), returnsNormally);
      expect(() => auditCustomers(d), returnsNormally);
      final n = DateTime.now();
      expect(buildMonthXlsx(d, n.year, n.month), isNotEmpty);

      // документы на трёх языках
      for (final lang in ['ru', 'ka', 'en']) {
        expect(isPdf(await PdfDoc.build(DocRef('order', o), lang, {})), isTrue, reason: 'наряд $lang');
        expect(isPdf(await PdfDoc.build(DocRef('invoice', inv), lang, {})), isTrue, reason: 'счёт $lang');
        expect(isPdf(await PdfDoc.build(DocRef('invoice', free), lang, {})), isTrue, reason: 'произвольный $lang');
        expect(isPdf(await PdfDoc.build(DocRef('receipt', pay), lang, {})), isTrue, reason: 'квитанция $lang');
      }
    });
  }

  test('количество и цена: огромные значения не ломают итоги', () async {
    final (c, _) = await makeCustomer('Числа');
    final o = await makeOrder(c);
    await addLine(o, {'kind': 'work', 'description': 'Много', 'qty': 999999, 'price': 999999, 'done': true});
    final ord = (await Repo.order(o))!;
    expect((ord['approvedTotal'] as num).isFinite, isTrue);
    await Repo.closeOrder(o);
    await settle();
    final d = await AccData.load();
    expect(() => auditCustomers(d), returnsNormally);
  });
}
