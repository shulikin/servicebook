import 'dart:convert';

import 'package:http/http.dart' as http;

import 'settings.dart';

class GeminiException implements Exception {
  final String message;
  GeminiException(this.message);
  @override
  String toString() => message;
}

/// Gemini: подсказка цен и перевод документов на ka/en.
class Gemini {
  static Future<Map<String, dynamic>> _call(String instruction, String text, Map<String, dynamic> schema) async {
    final s = Settings.instance;
    if (s.geminiKey.isEmpty) {
      throw GeminiException('Не задан ключ Gemini (Настройки → Gemini)');
    }
    final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/${s.geminiModel}:generateContent');
    final body = {
      'systemInstruction': {
        'parts': [
          {'text': instruction}
        ]
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': text}
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': schema,
        'temperature': 0.1,
      },
    };
    final http.Response r;
    try {
      r = await http
          .post(uri,
              headers: {'Content-Type': 'application/json', 'x-goog-api-key': s.geminiKey},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 40));
    } catch (e) {
      throw GeminiException('Нет связи с Gemini: $e');
    }
    if (r.statusCode != 200) {
      throw GeminiException('Gemini ответил ${r.statusCode}: ${utf8.decode(r.bodyBytes)}');
    }
    final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    try {
      final parts = data['candidates'][0]['content']['parts'] as List;
      final txt = parts.map((p) => (p as Map)['text'] ?? '').join();
      return jsonDecode(txt) as Map<String, dynamic>;
    } catch (_) {
      throw GeminiException('Не удалось прочитать ответ Gemini');
    }
  }

  /// Ориентировочная цена за единицу в лари для Тбилиси.
  static Future<({double price, double? min, double? max, String note})> estimatePrice({
    required String kind, // work | part
    required String description,
    String? equipment,
  }) async {
    const instr = 'Ты помогаешь мастеру сервисной службы в Тбилиси (Грузия) оценить цену. '
        'Сервис ремонтирует электроинструмент и промышленное оборудование, работает с выездом. '
        'Дай ориентировочную рыночную цену в лари (GEL) за единицу: для работы — стоимость '
        'работы без материалов, для материала (запчасти, расходники) — розничная цена в Грузии. '
        'Укажи также разумный диапазон min–max и короткое пояснение (до 15 слов, по-русски). '
        'Если данных мало — всё равно дай оценку, но отметь это в пояснении.';
    final schema = {
      'type': 'OBJECT',
      'properties': {
        'price': {'type': 'NUMBER'},
        'min': {'type': 'NUMBER', 'nullable': true},
        'max': {'type': 'NUMBER', 'nullable': true},
        'note': {'type': 'STRING'},
      },
      'required': ['price', 'note'],
    };
    final text = '${kind == 'part' ? 'Материал (запчасть)' : 'Работа'}: $description'
        '${equipment == null || equipment.isEmpty ? '' : '\nОборудование: $equipment'}';
    final j = await _call(instr, text, schema);
    double? d(dynamic v) => v == null ? null : (v as num).toDouble();
    return (
      price: double.parse((d(j['price']) ?? 0).toStringAsFixed(0)),
      min: d(j['min']),
      max: d(j['max']),
      note: (j['note'] as String? ?? '').trim(),
    );
  }

  /// Ориентировочная трудоёмкость работы в норма-часах.
  static Future<({double hours, double? min, double? max, String note})> estimateHours({
    required String description,
    String? equipment,
  }) async {
    const instr = 'Ты помогаешь мастеру сервисной службы оценить трудоёмкость работы. '
        'Сервис ремонтирует электроинструмент и промышленное оборудование. '
        'Оцени время выполнения работы опытным мастером в норма-часах (без дороги и без диагностики), '
        'с шагом 0.25 часа. Укажи разумный диапазон min–max и короткое пояснение (до 15 слов, по-русски). '
        'Если данных мало — всё равно дай оценку, но отметь это в пояснении.';
    final schema = {
      'type': 'OBJECT',
      'properties': {
        'hours': {'type': 'NUMBER'},
        'min': {'type': 'NUMBER', 'nullable': true},
        'max': {'type': 'NUMBER', 'nullable': true},
        'note': {'type': 'STRING'},
      },
      'required': ['hours', 'note'],
    };
    final text = 'Работа: $description'
        '${equipment == null || equipment.isEmpty ? '' : '\nОборудование: $equipment'}';
    final j = await _call(instr, text, schema);
    double? d(dynamic v) => v == null ? null : (v as num).toDouble();
    final h = d(j['hours']) ?? 1;
    return (
      hours: (h * 4).round() / 4 < 0.25 ? 0.25 : (h * 4).round() / 4,
      min: d(j['min']),
      max: d(j['max']),
      note: (j['note'] as String? ?? '').trim(),
    );
  }

  /// Перевод строк документа с русского на грузинский (ka) или английский (en).
  static Future<List<String>> translateTo(String lang, List<String> texts) async {
    if (texts.isEmpty) return [];
    final target = lang == 'ka' ? 'грузинский' : 'английский';
    final instr = 'Переведи каждую строку документа сервисной службы (ремонт и обслуживание '
        'электроинструмента и промышленного оборудования) с русского на $target язык. '
        'Сохраняй порядок и количество строк, марки и модели не переводи. '
        'Стиль — короткий деловой, как в акте выполненных работ или счёте.';
    final schema = {
      'type': 'OBJECT',
      'properties': {
        'items': {
          'type': 'ARRAY',
          'items': {'type': 'STRING'}
        },
      },
      'required': ['items'],
    };
    final input = [for (var i = 0; i < texts.length; i++) '${i + 1}. ${texts[i]}'].join('\n');
    final j = await _call(instr, input, schema);
    final out = [
      for (final x in (j['items'] as List? ?? [])) (x as String).replaceFirst(RegExp(r'^\d+\.\s*'), '').trim()
    ];
    while (out.length < texts.length) {
      out.add(texts[out.length]);
    }
    return out.sublist(0, texts.length);
  }
}
