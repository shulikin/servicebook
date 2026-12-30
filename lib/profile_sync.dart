// Вход через Google: имя и фото берутся из Google-аккаунта. Имя — только если его ещё не вписали.
import 'package:firebase_auth/firebase_auth.dart';

import 'repo.dart';
import 'roles.dart';

/// Ссылка на фото из Google (или null) — для аватара в верхней полосе.
Future<String?> syncGoogleProfile() async {
  try {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return null;
    final email = normEmail(u.email);
    final d = await Repo.user(email);
    if (d == null) return u.photoURL; // нет в «Пользователях» — записывать некуда
    final v = <String, dynamic>{};
    final gName = (u.displayName ?? '').trim();
    if ('${d['name'] ?? ''}'.trim().isEmpty && gName.isNotEmpty) v['name'] = gName;
    final photo = u.photoURL;
    if (photo != null && photo.isNotEmpty && d['photo'] != photo) v['photo'] = photo;
    if (v.isNotEmpty) await Repo.savePersonal(email, v);
    return photo;
  } catch (_) {
    return null;
  }
}
