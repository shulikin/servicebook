// Расчёты: нормо-час, коэффициенты, выезд, материалы, баланс, форматы.
import 'package:flutter_test/flutter_test.dart';
import 'package:servicebook/repo.dart';
import 'package:servicebook/settings.dart';

import 'helpers.dart';

/// Пробелы-разделители тысяч бывают неразрывными — приводим к обычным.
String plain(String s) => s.replaceAll('\u00a0', ' ').replaceAll('\u202f', ' ');

void main() {
  setUpAll(initTestEnv);

  group('Норма-часы', () {
    test('округление до 0,25 ч', () {
      expect(roundHours(1.0), 1.0);
      expect(roundHours(1.1), 1.0);
      expect(roundHours(1.13), 1.25);
      expect(roundHours(1.5), 1.5);
      expect(roundHours(2.9), 3.0);
    });
    test('меньше 0,25 — всё равно 0,25; ноль и минус — 0', () {
      expect(roundHours(0.05), 0.25);
      expect(roundHours(0), 0);
      expect(roundHours(-1), 0);
    });
    test('сумма работы = часы × нормо-час', () {
      expect(lineSum({'qty': 1.5, 'price': 60}), 90);
      expect(isHourly({'kind': 'work', 'hourly': true}), isTrue);
      expect(isHourly({'kind': 'work'}), isFalse);
      expect(isHourly({'kind': 'part', 'hourly': true}), isFalse);
    });
    test('ставка: из наряда, иначе из настроек (40 ₾)', () {
      expect(Settings.instance.laborRate, 40);
      expect(Repo.orderRate({'rate': 50}), 50);
      expect(Repo.orderRate({}), 40);
    });
  });

  group('Коэффициент удалённости (до 100 / 100–250 / свыше 250 км)', () {
    test('границы', () {
      expect(Repo.distCoef(null), 1);
      expect(Repo.distCoef(0), 1);
      expect(Repo.distCoef(99), 1);
      expect(Repo.distCoef(100), 1);
      expect(Repo.distCoef(101), 1.5);
      expect(Repo.distCoef(250), 1.5);
      expect(Repo.distCoef(251), 2);
      expect(Repo.distCoef(600), 2);
    });
    test('запись коэффициента', () {
      expect(coefStr(1), '1');
      expect(coefStr(1.5), '1.5');
      expect(coefStr(2.0), '2');
      expect(coefStr(1.25), '1.25');
    });
  });

  group('Выезд', () {
    tearDown(() {
      final s = Settings.instance;
      s.roundTrip = true;
      s.kmRate = 0.6;
      s.minTrip = 20;
    });
    test('туда и обратно: 2 × 130 км × 0,60 = 156 ₾', () {
      expect(Repo.tripPrice(130), 156);
    });
    test('в одну сторону: 130 км × 0,60 = 78 ₾', () {
      Settings.instance.roundTrip = false;
      expect(Repo.tripPrice(130), 78);
    });
    test('не меньше минимального выезда (20 ₾)', () {
      expect(Repo.tripPrice(5), 20);
      expect(Repo.tripPrice(0), 20);
    });
    test('другая цена за км', () {
      Settings.instance.kmRate = 1;
      expect(Repo.tripPrice(100), 200);
    });
  });

  group('Материалы: «в наряд» и «заказать»', () {
    test('по умолчанию заказываем столько же', () {
      expect(orderQty({'qty': 1}), 1);
      expect(spareQty({'qty': 1}), 0);
    });
    test('заказали 2, в наряд 1 — 1 уйдёт на склад', () {
      expect(orderQty({'qty': 1, 'orderQty': 2}), 2);
      expect(spareQty({'qty': 1, 'orderQty': 2}), 1);
    });
    test('«заказать» меньше, чем в наряде, — считается как в наряде', () {
      expect(orderQty({'qty': 3, 'orderQty': 2}), 3);
      expect(spareQty({'qty': 3, 'orderQty': 2}), 0);
    });
    test('статус по умолчанию — «Заказать»', () {
      expect(partStatus({}), 'order');
      expect(partStatus({'pstatus': 'transit'}), 'transit');
      expect(partStatusNames['stock'], 'На складе');
    });
  });

  group('Баланс заказчика', () {
    test('аванс — зелёный', () => expect(BalanceInfo(100, 0, 0).state, BalanceState.plus));
    test('ноль — без цвета', () => expect(BalanceInfo(0, 0, 0).state, isNull));
    test('долг в пределах лимита — жёлтый', () => expect(BalanceInfo(0, 50, 100).state, BalanceState.warn));
    test('ровно на лимите — ещё жёлтый', () => expect(BalanceInfo(-100, 0, 100).state, BalanceState.warn));
    test('сверх лимита — красный', () => expect(BalanceInfo(0, 150, 100).state, BalanceState.minus));
    test('лимит 0 — любой долг красный', () => expect(BalanceInfo(0, 1, 0).state, BalanceState.minus));
    test('ожидаемый баланс = счёт − открытые наряды', () => expect(BalanceInfo(300, 431, 0).expected, -131));
  });

  group('Номера, названия, форматы', () {
    test('временный номер до синхронизации', () {
      expect(orderNo({'id': 'abcdef', 'number': null}), 'Т-ABCD');
    });
    test('постоянный номер', () {
      expect(orderNo({'id': 'x', 'number': 48, 'year': 2026}), '26-0048');
      expect(orderNo({'id': 'x', 'number': 1234, 'year': 2027}), '27-1234');
    });
    test('название — первая строка комментария', () {
      expect(orderTitle({'comment': 'Перфоратор — якорь\nискрит'}), 'Перфоратор — якорь');
      expect(orderTitle({'comment': null}), isNull);
      expect(orderTitle({'comment': '   '}), isNull);
    });
    test('деньги', () {
      expect(plain(money(40)), '40 ₾');
      expect(plain(money(1234.5)), '1 234,5 ₾');
      expect(plain(money(0)), '0 ₾');
    });
    test('числа', () {
      expect(numStr(2), '2');
      expect(numStr(2.0), '2');
      expect(numStr(1.5), '1.50');
    });
    test('даты', () {
      expect(fmtDate('2026-12-25'), '25.12.2026');
      expect(fmtDate(null), '');
    });
    test('прибавить месяцы (ТО)', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2026, 12, 15), 2), DateTime(2027, 2, 15));
      expect(addMonths(DateTime(2026, 6, 1), 12), DateTime(2027, 6, 1));
    });
  });
}
