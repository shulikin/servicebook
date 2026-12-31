// Роли и пользователи.
// Ремонтник — телефон (наряды, материалы, работы, ТО). Бухгалтер — ПК (счета, авансы, оплаты).
// Снабженец — заявки на материалы, склад, поставщики, закупки.
// Администратор — пользователи и роли. Владелец (ownerEmail) всегда имеет все роли.
import 'dart:convert';

import 'package:flutter/material.dart';

import 'repo.dart';
import 'settings.dart';

enum Role { repair, accountant, supply, admin }

const ownerEmail = 'alex@shulikin.com';

const roleNames = {
  Role.repair: 'Ремонтник',
  Role.accountant: 'Бухгалтер',
  Role.supply: 'Снабженец',
  Role.admin: 'Администратор',
};

const roleColors = {
  Role.repair: Color(0xFF1565C0),
  Role.accountant: Color(0xFF2E7D32),
  Role.supply: Color(0xFFE65100),
  Role.admin: Color(0xFF546E7A),
};

const roleIcons = {
  Role.repair: Icons.build_outlined,
  Role.accountant: Icons.account_balance_outlined,
  Role.supply: Icons.local_shipping_outlined,
  Role.admin: Icons.admin_panel_settings_outlined,
};

/// Показывать ли деньги (счета, оплаты, баланс) в экранах телефона.
/// Телефон — рабочее место ремонтника: всегда false.
bool showMoney = false;

Role? roleByName(String? s) => Role.values.where((r) => r.name == s).firstOrNull;

String normEmail(String? e) => (e ?? '').trim().toLowerCase();

/// Похоже ли на почту: одна «@», точка в домене, без пробелов и «/» (почта — имя записи в базе).
/// Только латиница, цифры и обычные знаки — подмена буквы на похожую кириллическую не пройдёт.
bool validEmail(String? e) => RegExp(r"^[a-z0-9._%+'-]+@[a-z0-9-]+(\.[a-z0-9-]+)+$").hasMatch(normEmail(e));

/// Роли пользователя по почте. Владелец — всё; отключённый или неизвестный — ничего.
Future<Set<Role>> rolesFor(String? email) async {
  final e = normEmail(email);
  if (e == ownerEmail) return Role.values.toSet();
  if (e.isEmpty) return {};
  final u = await Repo.user(e);
  if (u == null || u['active'] == false) return {};
  return (u['roles'] as List? ?? []).map((r) => roleByName(r as String?)).whereType<Role>().toSet();
}

/// То же, но без связи берём последние известные роли с этого устройства.
Future<Set<Role>> rolesCached(String? email) async {
  final e = normEmail(email);
  if (e == ownerEmail) return Role.values.toSet();
  final s = Settings.instance;
  try {
    final r = await rolesFor(e).timeout(const Duration(seconds: 8));
    s.setCachedRoles(e, [for (final x in r) x.name]);
    return r;
  } catch (_) {
    return s.cachedRoles(e).map(roleByName).whereType<Role>().toSet();
  }
}

/// Личные настройки (тема, шрифт, цвет) уходят в облако при каждом изменении —
/// у пользователя они одинаковые на телефоне и на ПК.
bool _watchingPersonal = false;
String _lastPersonal = '';

void watchPersonal() {
  if (_watchingPersonal) return;
  _watchingPersonal = true;
  final s = Settings.instance;
  _lastPersonal = jsonEncode(s.personal());
  s.addListener(() {
    final now = jsonEncode(s.personal());
    if (now == _lastPersonal || Repo.currentUser.isEmpty) return;
    _lastPersonal = now;
    Repo.savePersonal(Repo.currentUser, {'prefs': s.personal()});
  });
}
