import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../repo.dart';
import '../roles.dart';

/// Вход: через Google или по паролю. Учётные записи заводит администратор — открытой регистрации нет.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final a = FirebaseAuth.instance;
      await a.signInWithEmailAndPassword(email: _email.text.trim(), password: _pass.text);
    } on FirebaseAuthException catch (e) {
      setState(() => _error = switch (e.code) {
            'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Неверная почта или пароль',
            'network-request-failed' => 'Нет связи. Первый вход нужен с интернетом',
            _ => '${e.code}: ${e.message}',
          });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _hide = true;

  /// Забыл пароль: заявка администратору, он отправит письмо со ссылкой для нового пароля.
  Future<void> _forgot() async {
    final e = _email.text.trim();
    if (!validEmail(e)) {
      setState(() => _error = 'Впишите свою почту — по ней администратор найдёт вас');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Repo.requestPassword(e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Заявка отправлена. Администратор пришлёт на $e письмо для нового пароля')));
      }
    } catch (x) {
      if (mounted) setState(() => _error = 'Заявка не ушла: $x');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Вход через Google: в браузере — всплывающее окно, на телефоне — страница Google.
  Future<void> _google() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final g = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
      if (kIsWeb) {
        await FirebaseAuth.instance.signInWithPopup(g);
      } else {
        await FirebaseAuth.instance.signInWithProvider(g);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() => _error = switch (e.code) {
              'popup-closed-by-user' || 'cancelled-popup-request' || 'web-context-canceled' => null,
              'operation-not-allowed' => 'Вход через Google не включён в Firebase',
              'account-exists-with-different-credential' =>
                'Эта почта уже входит по паролю — войдите паролем',
              'network-request-failed' => 'Нет связи',
              _ => '${e.code}: ${e.message}',
            });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    void enter() => _busy ? null : _go();
    return Scaffold(
      backgroundColor: cs.surfaceContainerLow,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Card(
                elevation: 0,
                color: cs.surface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20), side: BorderSide(color: cs.outlineVariant)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
                  child: AutofillGroup(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: cs.primaryContainer,
                        child: Icon(Icons.build_outlined, size: 30, color: cs.onPrimaryContainer),
                      ),
                      const SizedBox(height: 16),
                      Text('ServiceBook', textAlign: TextAlign.center, style: t.headlineSmall),
                      const SizedBox(height: 4),
                      Text('Выездной ремонт и обслуживание оборудования',
                          textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                      const SizedBox(height: 28),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _google,
                          icon: const Text('G',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF4285F4))),
                          label: const Text('Войти через Google'),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text('или по паролю', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                        ),
                        const Expanded(child: Divider()),
                      ]),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                            labelText: 'Почта', prefixIcon: Icon(Icons.mail_outline), border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _pass,
                        obscureText: _hide,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => enter(),
                        decoration: InputDecoration(
                          labelText: 'Пароль',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _hide ? 'Показать пароль' : 'Скрыть пароль',
                            icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _hide = !_hide),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: TextStyle(color: cs.error)),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        height: 48,
                        child: FilledButton(
                          onPressed: _busy ? null : enter,
                          child: _busy
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Text('Войти'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                          onPressed: _busy ? null : _forgot, child: const Text('Забыл пароль — заявка администратору')),
                      const SizedBox(height: 12),
                      Text(
                        kIsWeb
                            ? 'Войдите той же почтой, что и в телефоне. Доступ открывает администратор.'
                            : 'Доступ открывает администратор. После входа приложение работает и без интернета.',
                        textAlign: TextAlign.center,
                        style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
