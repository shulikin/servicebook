import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// Вход по почте и паролю. Первый раз — «Создать учётную запись».
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController(text: 'alex@shulikin.com');
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _go({required bool create}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final a = FirebaseAuth.instance;
      if (create) {
        await a.createUserWithEmailAndPassword(email: _email.text.trim(), password: _pass.text);
      } else {
        await a.signInWithEmailAndPassword(email: _email.text.trim(), password: _pass.text);
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = switch (e.code) {
            'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Неверная почта или пароль',
            'email-already-in-use' => 'Такая учётная запись уже есть — нажмите «Войти»',
            'weak-password' => 'Пароль слишком простой (минимум 6 символов)',
            'network-request-failed' => 'Нет связи. Первый вход нужен с интернетом',
            _ => '${e.code}: ${e.message}',
          });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const SizedBox(height: 40),
          Text('ServiceBook', style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 32),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Почта'),
          ),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Пароль'),
          ),
          const SizedBox(height: 16),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
          FilledButton(onPressed: _busy ? null : () => _go(create: false), child: const Text('Войти')),
          TextButton(
              onPressed: _busy ? null : () => _go(create: true), child: const Text('Создать учётную запись')),
          const SizedBox(height: 24),
          const Text('После входа приложение работает и без интернета: данные синхронизируются, '
              'когда появляется связь.'),
        ]),
      ),
    );
  }
}
