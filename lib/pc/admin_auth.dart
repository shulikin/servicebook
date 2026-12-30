// Администратор заводит вход по паролю для нового человека — сам, без «Создать учётную запись».
// Учётная запись создаётся во втором, отдельном подключении к Firebase, чтобы администратор не вышел из своей.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// null — готово; иначе текст ошибки.
Future<String?> createLogin(String email, String password) async {
  try {
    final app = Firebase.apps.where((a) => a.name == 'admin').firstOrNull ??
        await Firebase.initializeApp(name: 'admin', options: Firebase.app().options);
    final auth = FirebaseAuth.instanceFor(app: app);
    await auth.createUserWithEmailAndPassword(email: email, password: password);
    await auth.signOut();
    return null;
  } on FirebaseAuthException catch (e) {
    return switch (e.code) {
      'email-already-in-use' => 'Вход для этой почты уже есть — пароль не изменён',
      'weak-password' => 'Пароль слишком простой (минимум 6 символов)',
      'invalid-email' => 'Почта записана с ошибкой',
      'operation-not-allowed' => 'Вход по паролю не включён в Firebase',
      _ => '${e.code}: ${e.message}',
    };
  } catch (e) {
    return '$e';
  }
}

/// Человек забыл пароль: письмо со ссылкой, по ней он задаёт новый. Задать пароль за него
/// без сервера нельзя — Firebase позволяет это только из серверной части.
Future<String?> sendPasswordReset(String email) async {
  try {
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
    return null;
  } on FirebaseAuthException catch (e) {
    return '${e.code}: ${e.message}';
  }
}
