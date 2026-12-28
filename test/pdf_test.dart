// Документы: наряд-заказ, счёт, квитанция собираются на трёх языках без ошибок.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/pdf_doc.dart';
import 'package:servicebook/repo.dart';

import 'helpers.dart';

/// PDF начинается с «%PDF».
bool isPdf(List<int> b) => b.length > 1000 && ascii.decode(b.sublist(0, 4)) == '%PDF';

void main() {
  setUpAll(initTestEnv);
  setUp(freshDb);

  /// Наряд со всеми видами строк: выезд, материал (с закупкой и расшифровкой 🔒), работа по часам.
  Future<(String, String)> fullOrder({bool close = false}) async {
    final (c, _) = await makeCustomer('Цемзавод', km: 130);
    final id = await makeOrder(c);
    Repo.updateOrder(id, {'comment': 'Внутреннее название\nвнутренний комментарий'});
    await addLine(id, {'kind': 'trip', 'description': 'Выезд Тбилиси → Цемзавод, 2 × 130 км', 'qty': 1, 'price': 156, 'done': true});
    await addLine(id, {
      'kind': 'part',
      'description': 'Якорь Makita 516385-1',
      'qty': 1,
      'buyPrice': 76,
      'price': 95,
      'comment': 'купил в Makita-Центр',
      'done': true,
    });
    await addLine(id, {
      'kind': 'work',
      'hourly': true,
      'description': 'Замена якоря',
      'qty': 1.5,
      'price': 60,
      'warrantyMonths': 6,
      'done': true,
    });
    await addLine(id, {'kind': 'work', 'hourly': true, 'description': 'Не выполнено', 'qty': 1, 'price': 60});
    if (close) {
      await Repo.closeOrder(id);
      await settle();
    }
    return (c, id);
  }

  for (final lang in ['ru', 'ka', 'en']) {
    test('наряд-заказ ($lang)', () async {
      final (_, id) = await fullOrder();
      expect(isPdf(await PdfDoc.build(DocRef('order', id), lang, {})), isTrue);
    });

    test('счёт ($lang)', () async {
      final (c, id) = await fullOrder(close: true);
      final inv = Repo.createInvoice(c);
      await settle();
      await Repo.linkOrder(inv, id);
      await settle();
      expect(isPdf(await PdfDoc.build(DocRef('invoice', inv), lang, {})), isTrue);
    });

    test('квитанция ($lang)', () async {
      final (c, _) = await makeCustomer('Цемзавод');
      final pid = Repo.addPayment(c, 300, 'cash', note: 'передал прораб');
      await settle();
      expect(isPdf(await PdfDoc.build(DocRef('receipt', pid), lang, {})), isTrue);
    });
  }

  test('пустой наряд — документ всё равно собирается', () async {
    final (c, _) = await makeCustomer('Стройсервис');
    final id = await makeOrder(c);
    expect(isPdf(await PdfDoc.build(DocRef('order', id), 'ru', {})), isTrue);
  });

  test('на перевод уходят только названия строк — без внутренних полей', () async {
    final (_, id) = await fullOrder();
    final texts = await PdfDoc.textsFor(DocRef('order', id));
    expect(texts, containsAll(['Замена якоря', 'Якорь Makita 516385-1']));
    for (final t in texts) {
      expect(t, isNot(contains('Внутреннее название')));
      expect(t, isNot(contains('Makita-Центр')), reason: 'расшифровка 🔒 не уходит в документ');
    }
  });

  test('закрытый наряд: в документ только выполненные строки', () async {
    final (_, id) = await fullOrder(close: true);
    final texts = await PdfDoc.textsFor(DocRef('order', id));
    expect(texts, isNot(contains('Не выполнено')));
    expect(texts.length, 3);
  });

  test('открытый наряд: в документ все строки (смета)', () async {
    final (_, id) = await fullOrder();
    expect(await PdfDoc.textsFor(DocRef('order', id)), contains('Не выполнено'));
  });
}
