import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'repo.dart';
import 'settings.dart';

/// Какой документ отправляем.
class DocRef {
  final String type; // order | invoice | receipt
  final String id;
  const DocRef(this.type, this.id);

  String get title => switch (type) {
        'order' => 'Наряд-заказ',
        'invoice' => 'Счёт на оплату',
        _ => 'Квитанция',
      };
}

const langNames = {'ka': 'ქართული', 'en': 'English', 'ru': 'Русский'};

/// Подписи в документах на трёх языках.
const _l = <String, Map<String, String>>{
  'order': {'ka': 'სამუშაო შეკვეთა №', 'en': 'Work order No.', 'ru': 'Наряд-заказ №'},
  'invoice': {'ka': 'ინვოისი №', 'en': 'Invoice No.', 'ru': 'Счёт на оплату №'},
  'receipt': {'ka': 'გადახდის ქვითარი №', 'en': 'Payment receipt No.', 'ru': 'Квитанция №'},
  'repair': {'ka': 'შეკეთება', 'en': 'Repair', 'ru': 'Ремонт'},
  'maintenance': {'ka': 'ტექნიკური მომსახურება', 'en': 'Maintenance', 'ru': 'Техническое обслуживание'},
  'type': {'ka': 'სახე', 'en': 'Type', 'ru': 'Вид работ'},
  'date': {'ka': 'თარიღი', 'en': 'Date', 'ru': 'Дата'},
  'opened': {'ka': 'გახსნის თარიღი', 'en': 'Opened', 'ru': 'Дата открытия'},
  'completed': {'ka': 'შესრულების თარიღი', 'en': 'Completed', 'ru': 'Дата выполнения'},
  'customer': {'ka': 'დამკვეთი', 'en': 'Customer', 'ru': 'Заказчик'},
  'payer': {'ka': 'გადამხდელი', 'en': 'Payer', 'ru': 'Плательщик'},
  'site': {'ka': 'ობიექტი', 'en': 'Site', 'ru': 'Объект'},
  'equipment': {'ka': 'მოწყობილობა', 'en': 'Equipment', 'ru': 'Оборудование'},
  'seal': {'ka': 'ლუქი', 'en': 'seal', 'ru': 'пломба'},
  'desc': {'ka': 'დასახელება', 'en': 'Description', 'ru': 'Наименование'},
  'qty': {'ka': 'რაოდ.', 'en': 'Qty', 'ru': 'Кол-во'},
  'price': {'ka': 'ფასი', 'en': 'Price', 'ru': 'Цена'},
  'amount': {'ka': 'ჯამი', 'en': 'Amount', 'ru': 'Сумма'},
  'warranty': {'ka': 'გარანტია', 'en': 'Warranty', 'ru': 'Гарантия'},
  'parts': {'ka': 'მასალები', 'en': 'Materials', 'ru': 'Материалы'},
  'works': {'ka': 'სამუშაოები', 'en': 'Works', 'ru': 'Работы'},
  'trips': {'ka': 'გამოძახება', 'en': 'Call-out', 'ru': 'Выезд'},
  'other': {'ka': 'სხვა', 'en': 'Other', 'ru': 'Прочее'},
  'work': {'ka': 'სამუშაო', 'en': 'Work', 'ru': 'Работа'},
  'hours': {'ka': 'ნორმა-საათი', 'en': 'Standard hours', 'ru': 'Норма-часы'},
  'rateText': {
    'ka': 'სამუშაოს ღირებულება გამოითვლება ნორმა-საათის ღირებულებიდან — {rate} GEL.',
    'en': 'The cost of work is calculated at the labour rate of {rate} GEL per standard hour.',
    'ru': 'Стоимость работ рассчитана исходя из стоимости нормо-часа — {rate} GEL.',
  },
  'coefText': {
    'ka': 'გამოყენებულია ობიექტის დაშორების კოეფიციენტი {k} — {hp} GEL ნორმა-საათზე.',
    'en': 'A site distance coefficient of {k} applies — {hp} GEL per standard hour.',
    'ru': 'Применён коэффициент удалённости объекта {k} — {hp} GEL за нормо-час.',
  },
  'sepText': {
    'ka': 'მასალებისა და გამოძახების ღირებულება მითითებულია ცალკე.',
    'en': 'Materials and call-outs are listed separately.',
    'ru': 'Стоимость материалов и выездов указана отдельно.',
  },
  'months': {'ka': 'თვე', 'en': 'mo.', 'ru': 'мес.'},
  'total': {'ka': 'სულ', 'en': 'Total', 'ru': 'Итого'},
  'due': {'ka': 'გადასახდელი თანხა', 'en': 'Amount due', 'ru': 'К оплате'},
  'novat': {'ka': 'არ არის დღგ-ს გადამხდელი', 'en': 'Not a VAT payer', 'ru': 'Не является плательщиком НДС'},
  'warrantyText': {
    'ka': 'გარანტია: {n} თვე სამუშაოს შესრულების თარიღიდან, თუ სხვა ვადა არ არის მითითებული.',
    'en': 'Warranty: {n} months from the completion date unless another term is stated.',
    'ru': 'Гарантия: {n} мес. с даты выполнения работ, если не указан иной срок.',
  },
  'sealText': {
    'ka': 'გარანტია ძალაშია ლუქის მთლიანობის შემთხვევაში.',
    'en': 'The warranty is valid only if the seal is intact.',
    'ru': 'Гарантия действительна при целостности пломбы.',
  },
  'contractor': {'ka': 'შემსრულებელი', 'en': 'Contractor', 'ru': 'Исполнитель'},
  'signDate': {'ka': 'ხელმოწერა, თარიღი', 'en': 'signature, date', 'ru': 'подпись, дата'},
  'method': {'ka': 'გადახდის ფორმა', 'en': 'Payment method', 'ru': 'Способ оплаты'},
  'cash': {'ka': 'ნაღდი', 'en': 'Cash', 'ru': 'Наличные'},
  'bank': {'ka': 'უნაღდო', 'en': 'Bank transfer', 'ru': 'Безналичный расчёт'},
  'received': {'ka': 'მიიღო', 'en': 'Received by', 'ru': 'Получил'},
  'payTo': {'ka': 'გადახდის რეკვიზიტები', 'en': 'Payment details', 'ru': 'Реквизиты для оплаты'},
  'orders': {'ka': 'სამუშაო შეკვეთები', 'en': 'Work orders', 'ru': 'Наряды-заказы'},
  'orderRef': {'ka': 'სამუშაო შეკვეთა', 'en': 'Work order', 'ru': 'Наряд-заказ'},
  'invoiceRef': {'ka': 'ინვოისი', 'en': 'Invoice', 'ru': 'Счёт'},
};

/// Символы, которых нет в шрифтах документа, заменяем на похожие (стрелка → тире).
/// Текст для PDF: без стрелок и замочка (нет в шрифте), без невидимых управляющих символов,
/// не длиннее 600 знаков, а слово без пробелов длиннее 60 знаков разбивается —
/// иначе одна строка таблицы может не поместиться на страницу и документ не соберётся.
String _safe(String s) {
  var t = s
      .replaceAll('→', '–')
      .replaceAll('←', '–')
      .replaceAll('🔒', '')
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]'), '');
  if (t.runes.length > 600) t = '${String.fromCharCodes(t.runes.take(600))}…'; // не разрезая эмодзи пополам
  return t.replaceAllMapped(RegExp(r'\S{60}'), (m) => '${m[0]} ');
}

class PdfDoc {
  static pw.ThemeData? _theme;

  /// Шрифты документов (Noto Sans + грузинский) — и для брошюры инструкции.
  static Future<pw.ThemeData> theme() => _loadTheme();

  static Future<pw.ThemeData> _loadTheme() async {
    if (_theme != null) return _theme!;
    Future<pw.Font> f(String n) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$n'));
    final base = await f('NotoSans-Regular.ttf');
    final bold = await f('NotoSans-Bold.ttf');
    final ka = await f('NotoSansGeorgian-Regular.ttf');
    final kaBold = await f('NotoSansGeorgian-Bold.ttf');
    _theme = pw.ThemeData.withFont(base: base, bold: bold, fontFallback: [ka, kaBold]);
    return _theme!;
  }

  /// Строки наряда для документа: открытый наряд — все строки, закрытый — выполненные.
  static Future<({Rec order, List<Rec> lines})> _orderData(String id) async {
    final o = (await Repo.order(id))!;
    final closed = o['status'] == 'closed';
    final ls = (await Repo.lines(id)).where((l) => l['kind'] != 'diag' && (!closed || l['done'] == true)).toList();
    return (order: o, lines: ls);
  }

  /// Тексты документа для перевода.
  static Future<List<String>> textsFor(DocRef d) async {
    switch (d.type) {
      case 'order':
        final x = await _orderData(d.id);
        return [for (final l in x.lines) l['description'] as String];
      case 'invoice':
        final inv = await Repo.invoice(d.id);
        return [if (inv != null) for (final l in Repo.invLines(inv)) l['description'] as String];
      default:
        return [];
    }
  }

  static Future<Uint8List> build(DocRef d, String lang, Map<String, String> tr) => switch (d.type) {
        'order' => _orderDoc(d.id, lang, tr),
        'invoice' => _invoice(d.id, lang, tr),
        _ => _receipt(d.id, lang),
      };

  static String _n(num v) => numStr(v);

  static pw.Widget _header(String lang) =>
      pw.Text(Settings.instance.requisites(lang), style: const pw.TextStyle(fontSize: 8));

  static pw.Widget _field(String label, String? value) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(
              width: 140, child: pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700))),
          pw.Expanded(child: pw.Text(_safe(value ?? '—'), style: const pw.TextStyle(fontSize: 10))),
        ]),
      );

  static pw.Widget _cell(String t, {bool bold = false, pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(t,
            textAlign: align, style: pw.TextStyle(fontSize: 8.5, fontWeight: bold ? pw.FontWeight.bold : null)),
      );

  static pw.Widget _title(String t) => pw.Text(t, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold));

  static pw.Widget _small(String s) => pw.Text(s, style: const pw.TextStyle(fontSize: 8.5));

  static pw.Widget _totalLine(String label, double total) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('$label: ${_n(total)} GEL', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      );

  static pw.Widget _grid(List<Rec> ls, List<(String, pw.TableColumnWidth, pw.TextAlign, String Function(Rec, int))> cols) {
    final widths = <int, pw.TableColumnWidth>{for (var i = 0; i < cols.length; i++) i: cols[i].$2};
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
      columnWidths: widths,
      children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey200), children: [
          for (final c in cols) _cell(c.$1, bold: true, align: c.$3),
        ]),
        for (var i = 0; i < ls.length; i++)
          pw.TableRow(children: [for (final c in cols) _cell(c.$4(ls[i], i), align: c.$3)]),
      ],
    );
  }

  static pw.Widget _sectionTitle(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8, bottom: 3),
        child: pw.Text(t, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
      );

  /// Таблицы по разделам: выезд, материалы, работы (норма-часы), прочее.
  static List<pw.Widget> _sections(
    List<Rec> ls,
    String lang,
    String Function(Rec) desc, {
    bool warranty = false,
    int minW = 3,
  }) {
    String l(String k) => _l[k]![lang]!;
    const left = pw.TextAlign.left, right = pw.TextAlign.right;
    final no = ('#', const pw.FixedColumnWidth(18) as pw.TableColumnWidth, left, (Rec r, int i) => '${i + 1}');
    final amount =
        (l('amount'), const pw.FixedColumnWidth(56) as pw.TableColumnWidth, right, (Rec r, int i) => _n(lineSum(r)));
    final trips = ls.where((x) => x['kind'] == 'trip').toList();
    final parts = ls.where((x) => x['kind'] == 'part').toList();
    final works = ls.where((x) => x['kind'] == 'work').toList();
    final other = ls.where((x) => !const {'trip', 'part', 'work'}.contains(x['kind'])).toList();
    return [
      if (trips.isNotEmpty) ...[
        _sectionTitle(l('trips')),
        _grid(trips, [
          no,
          (l('desc'), const pw.FlexColumnWidth(5), left, (r, i) => desc(r)),
          amount,
        ]),
      ],
      if (parts.isNotEmpty) ...[
        _sectionTitle(l('parts')),
        _grid(parts, [
          no,
          (l('desc'), const pw.FlexColumnWidth(5), left, (r, i) => desc(r)),
          (l('qty'), const pw.FixedColumnWidth(40), right, (r, i) => _n(toD(r['qty']))),
          (l('price'), const pw.FixedColumnWidth(50), right, (r, i) => _n(toD(r['price']))),
          amount,
        ]),
      ],
      if (works.isNotEmpty) ...[
        _sectionTitle(l('works')),
        _grid(works, [
          no,
          (l('work'), const pw.FlexColumnWidth(5), left, (r, i) => desc(r)),
          (l('hours'), const pw.FixedColumnWidth(62), right, (r, i) => isHourly(r) ? _n(toD(r['qty'])) : ''),
          amount,
          if (warranty)
            (l('warranty'), const pw.FixedColumnWidth(54), right, (r, i) {
              final w = r['warrantyMonths'] as int?;
              return w != null && w > minW ? '$w ${l('months')}' : '';
            }),
        ]),
      ],
      if (other.isNotEmpty) ...[
        _sectionTitle(l('other')),
        _grid(other, [
          no,
          (l('desc'), const pw.FlexColumnWidth(5), left, (r, i) => desc(r)),
          amount,
        ]),
      ],
    ];
  }

  /// Мелкий текст о нормо-часе: ставка, коэффициент удалённости (если не 1), материалы и выезд отдельно.
  static String? _rateNote(Rec o, List<Rec> ls, String lang) {
    final hourly = ls.where(isHourly).toList();
    if (hourly.isEmpty) return null;
    String l(String k) => _l[k]![lang]!;
    String fmt(num v) => lang == 'en' ? numStr(v) : numStr(v).replaceAll('.', ',');
    final rate = Repo.orderRate(o);
    final hp = toD(hourly.first['price']);
    final k = rate > 0 ? hp / rate : 1.0;
    final kStr = lang == 'en' ? coefStr(k) : coefStr(k).replaceAll('.', ',');
    return [
      l('rateText').replaceAll('{rate}', fmt(rate)),
      if ((k - 1).abs() > 0.001) l('coefText').replaceAll('{k}', kStr).replaceAll('{hp}', fmt(hp)),
      l('sepText'),
    ].join(' ');
  }

  static Future<Uint8List> _orderDoc(String id, String lang, Map<String, String> tr) async {
    const type = 'order';
    String l(String k) => _l[k]![lang]!;
    String t(String s) => _safe(lang == 'ru' ? s : (tr[s] ?? s));
    final theme = await _loadTheme();
    final x = await _orderData(id);
    final o = x.order;
    final isRepair = o['type'] == 'repair';
    final minW = Settings.instance.minWarranty;
    final total = x.lines.fold<double>(0, (s, l) => s + lineSum(l));
    final no = orderNo(o);
    final eq = (o['equipment'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final hasSeal = eq.any((e) => (e['seal'] as String?)?.isNotEmpty ?? false);
    final eqText = eq.isEmpty
        ? null
        : eq.map((e) {
            final ids = <String>[
              if ((e['serial'] as String?)?.isNotEmpty ?? false) 'S/N ${e['serial']}',
              if ((e['ownNo'] as String?)?.isNotEmpty ?? false) 'ID ${e['ownNo']}',
              if ((e['seal'] as String?)?.isNotEmpty ?? false) '${l('seal')} ${e['seal']}',
            ];
            return '${e['name']}${ids.isEmpty ? '' : ' (${ids.join(', ')})'}';
          }).join('\n');
    final rateNote = _rateNote(o, x.lines, lang);

    pw.Widget signs() => pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _small('${l('contractor')}:'),
            pw.SizedBox(height: 24),
            _small('____________________ (${l('signDate')})'),
          ])),
          pw.SizedBox(width: 16),
          pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _small('${l('customer')}:'),
            pw.SizedBox(height: 24),
            _small('____________________ (${l('signDate')})'),
          ])),
        ]);

    final doc = pw.Document(theme: theme, title: '${l(type)} $no');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => [
        _header(lang),
        pw.Divider(),
        _title('${l(type)} $no'),
        pw.SizedBox(height: 8),
        _field(l('type'), l(isRepair ? 'repair' : 'maintenance')),
        _field(l('opened'), fmtDate(o['openedAt'] as String?)),
        if (o['closedAt'] != null) _field(l('completed'), fmtDate(o['closedAt'] as String?)),
        _field(l('customer'), o['customerName'] as String?),
        if (o['objectName'] != null && o['objectName'] != 'Основной') _field(l('site'), o['objectName'] as String?),
        if (eqText != null) _field(l('equipment'), eqText),
        ..._sections(
          x.lines,
          lang,
          (r) => t(r['description'] as String),
          warranty: isRepair,
          minW: minW,
        ),
        pw.SizedBox(height: 6),
        _totalLine(l('total'), total),
        pw.SizedBox(height: 6),
        if (rateNote != null) _small(rateNote),
        _small(l('novat')),
        pw.SizedBox(height: 10),
        if (isRepair) _small(l('warrantyText').replaceAll('{n}', '$minW')),
        if (isRepair && hasSeal) _small(l('sealText')),
        pw.SizedBox(height: 28),
        signs(),
      ],
    ));
    return doc.save();
  }

  static Future<Uint8List> _invoice(String id, String lang, Map<String, String> tr) async {
    String l(String k) => _l[k]![lang]!;
    String t(String s) => _safe(lang == 'ru' ? s : (tr[s] ?? s));
    final theme = await _loadTheme();
    final inv = (await Repo.invoice(id))!;
    final c = await Repo.customer(inv['customerId'] as String?);
    final ls = Repo.invLines(inv);
    final orders = <Rec>[];
    for (final oid in List<String>.from(inv['orderIds'] as List? ?? [])) {
      final o = await Repo.order(oid);
      if (o != null) orders.add(o);
    }
    final no = invoiceNo(inv);
    final doc = pw.Document(theme: theme, title: '${l('invoice')} $no');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => [
        _header(lang),
        pw.Divider(),
        _title('${l('invoice')} $no'),
        pw.SizedBox(height: 8),
        _field(l('date'), fmtDate(inv['date'] as String?)),
        _field(l('payer'), c?['name'] as String?),
        if ((c?['taxId'] as String?)?.isNotEmpty ?? false) _field('ID', c!['taxId'] as String),
        if (orders.isNotEmpty) _field(l('orders'), orders.map(orderNo).join(', ')),
        pw.SizedBox(height: 4),
        ..._sections(ls, lang, (r) => t(r['description'] as String)),
        pw.SizedBox(height: 6),
        _totalLine(l('due'), Repo.invoiceTotal(inv)),
        pw.SizedBox(height: 6),
        _small(l('novat')),
        pw.SizedBox(height: 16),
        pw.Text(l('payTo'), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        _small(Settings.instance.requisites(lang)),
      ],
    ));
    return doc.save();
  }

  static Future<Uint8List> _receipt(String paymentId, String lang) async {
    String l(String k) => _l[k]![lang]!;
    final theme = await _loadTheme();
    final p = (await Repo.payment(paymentId))!;
    final c = await Repo.customer(p['customerId'] as String?);
    final o = p['orderId'] == null ? null : await Repo.order(p['orderId'] as String);
    final inv = p['invoiceId'] == null ? null : await Repo.invoice(p['invoiceId'] as String);
    final no = paymentId.substring(0, 6).toUpperCase();
    final doc = pw.Document(theme: theme, title: '${l('receipt')} $no');
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        _header(lang),
        pw.Divider(),
        _title('${l('receipt')} $no'),
        pw.SizedBox(height: 8),
        _field(l('date'), fmtDate(p['date'] as String?)),
        _field(l('payer'), c?['name'] as String?),
        _field(l('total'), '${_n(toD(p['amount']))} GEL'),
        _field(l('method'), l(p['method'] == 'cash' ? 'cash' : 'bank')),
        if (o != null) _field(l('orderRef'), orderNo(o)),
        if (inv != null) _field(l('invoiceRef'), invoiceNo(inv)),
        pw.SizedBox(height: 8),
        _small(l('novat')),
        pw.SizedBox(height: 36),
        _small('${l('received')}: ____________________'),
      ]),
    ));
    return doc.save();
  }
}
