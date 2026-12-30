import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'widgets.dart';

/// Распознавание речи — только для внутренних комментариев.
class Dictation {
  Dictation._();
  static final SpeechToText _stt = SpeechToText();
  static bool _ready = false;
  static String? _locale;

  static Future<bool> init() async {
    if (_ready) return true;
    _ready = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
    if (_ready) {
      final ru = (await _stt.locales()).where((l) => l.localeId.toLowerCase().startsWith('ru'));
      _locale = ru.isEmpty ? null : ru.first.localeId;
    }
    return _ready;
  }

  static bool get isListening => _stt.isListening;

  static Future<void> start(void Function(String words, bool done) onWords) async {
    await _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: _locale,
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(seconds: 5),
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: true,
      ),
      onResult: (SpeechRecognitionResult r) => onWords(r.recognizedWords, r.finalResult),
    );
  }

  static Future<void> stop() => _stt.stop();
}

/// Текстовое поле с кнопкой 🎤: наговорённый текст дописывается в поле.
/// Нажатие в само поле — обычная клавиатура.
class VoiceField extends StatefulWidget {
  final TextEditingController controller;
  final String? label;
  final String? hint;
  final int minLines;
  final int maxLines;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  const VoiceField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.minLines = 1,
    this.maxLines = 6,
    this.autofocus = false,
    this.onChanged,
  });

  @override
  State<VoiceField> createState() => _VoiceFieldState();
}

class _VoiceFieldState extends State<VoiceField> {
  bool _on = false;
  String _base = '';

  Future<void> _toggle() async {
    if (_on) {
      await Dictation.stop();
      if (mounted) setState(() => _on = false);
      return;
    }
    FocusScope.of(context).unfocus(); // клавиатуру не открываем
    if (!await Dictation.init()) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('Распознавание речи недоступно на этом телефоне')));
      }
      return;
    }
    _base = widget.controller.text.trimRight();
    setState(() => _on = true);
    await Dictation.start((words, done) {
      if (!mounted) return;
      final sep = _base.isEmpty || words.isEmpty ? '' : ' ';
      var text = '$_base$sep$words';
      if (_base.isEmpty && text.isNotEmpty) text = text[0].toUpperCase() + text.substring(1);
      widget.controller.text = text;
      widget.controller.selection = TextSelection.collapsed(offset: text.length);
      widget.onChanged?.call(text);
      if (done) setState(() => _on = false);
    });
    // остановка по тишине
    Future.doWhile(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted || !_on) return false;
      if (!Dictation.isListening) {
        setState(() => _on = false);
        return false;
      }
      return true;
    });
  }

  @override
  void dispose() {
    if (_on) Dictation.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      minLines: widget.minLines,
      maxLines: widget.maxLines < widget.minLines ? widget.minLines : widget.maxLines,
      textCapitalization: TextCapitalization.sentences,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        suffixIcon: IconButton(
          tooltip: _on ? 'Остановить' : 'Надиктовать',
          icon: Icon(_on ? Icons.stop_circle : Icons.mic, color: _on ? cs.error : null, size: 28),
          onPressed: _toggle,
        ),
      ),
    );
  }
}

/// Поле внутреннего комментария.
class CommentField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final int minLines;
  const CommentField({super.key, required this.controller, this.label = 'Комментарий (внутренний)', this.minLines = 2});

  @override
  Widget build(BuildContext context) => VoiceField(controller: controller, label: label, minLines: minLines);
}

/// Диалог редактирования комментария.
Future<String?> askComment(BuildContext context, String title, {String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showFormPage<String>(
    context: context,
    builder: (ctx) => FormDialog(
      title: Text(title),
      content: SizedBox(width: double.maxFinite, child: CommentField(controller: c, minLines: 3)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}
