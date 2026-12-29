import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _reqKa = 'ი/მ ალექსეი შულიკინ\n'
    'ს/ნ: 304813762\n'
    'იურ. მისამართი: საქართველო, თბილისი, კრწანისის რ-ნი, კრწანისის ქ. N20, ბ. 18ა\n'
    'ტელ.: +995 544 44 65 11\n'
    'ელ. ფოსტა: alex@shulikin.com\n'
    'ბანკი: ს.ს „თიბისი ბანკი“, TBCBGE22\n'
    'IBAN: GE75TB7072445064300114\n'
    'არ არის დღგ-ს გადამხდელი';

const _reqEn = 'IE Aleksei Shulikin\n'
    'ID No.: 304813762\n'
    'Legal address: Krtsanisi St. 20, apt. 18a, Krtsanisi district, Tbilisi, Georgia\n'
    'Tel.: +995 544 44 65 11\n'
    'E-mail: alex@shulikin.com\n'
    'Bank: JSC TBC Bank, SWIFT TBCBGE22\n'
    'IBAN: GE75TB7072445064300114\n'
    'Not a VAT payer';

const _reqRu = 'ИП Алексей Шуликин\n'
    'Идентификационный номер: 304813762\n'
    'Юр. адрес: Грузия, Тбилиси, Крцанисский р-н, ул. Крцаниси, 20, кв. 18а\n'
    'Тел.: +995 544 44 65 11\n'
    'E-mail: alex@shulikin.com\n'
    'Банк: АО «TBC Bank», SWIFT TBCBGE22\n'
    'IBAN: GE75TB7072445064300114\n'
    'Не является плательщиком НДС';

/// Настройки приложения: внешний вид, цвета баланса, Gemini, выезд,
/// гарантия, реквизиты. Хранятся в SharedPreferences.
class Settings extends ChangeNotifier {
  Settings._();
  static final Settings instance = Settings._();
  late SharedPreferences _p;

  // значения по умолчанию
  static const defPlusLight = 0xFF2E7D32, defWarnLight = 0xFFB26A00, defMinusLight = 0xFFC62828;
  static const defPlusDark = 0xFF81C784, defWarnDark = 0xFFFFB74D, defMinusDark = 0xFFEF9A9A;

  Future<void> load() async => _p = await SharedPreferences.getInstance();

  /// Последние известные роли (для входа без связи).
  List<String> cachedRoles(String email) => _p.getStringList('roles:$email') ?? const [];
  void setCachedRoles(String email, List<String> r) => _p.setStringList('roles:$email', r);

  /// Роль, выбранная в версии для ПК.
  String? get pcRole => _p.getString('pcRole');
  set pcRole(String? v) => v == null ? _p.remove('pcRole') : _p.setString('pcRole', v);

  double get fontScale => _p.getDouble('fontScale') ?? 1.0;
  set fontScale(double v) => _setD('fontScale', v);

  ThemeMode get themeMode => ThemeMode.values[_p.getInt('themeMode') ?? 0];
  set themeMode(ThemeMode v) => _setI('themeMode', v.index);

  Color get seed => Color(_p.getInt('seed') ?? 0xFF1E6FD9);
  set seed(Color v) => _setI('seed', v.toARGB32());

  Color balanceColor(BalanceState s, Brightness b) {
    final dark = b == Brightness.dark;
    switch (s) {
      case BalanceState.plus:
        return Color(_p.getInt(dark ? 'plusDark' : 'plusLight') ?? (dark ? defPlusDark : defPlusLight));
      case BalanceState.warn:
        return Color(_p.getInt(dark ? 'warnDark' : 'warnLight') ?? (dark ? defWarnDark : defWarnLight));
      case BalanceState.minus:
        return Color(_p.getInt(dark ? 'minusDark' : 'minusLight') ?? (dark ? defMinusDark : defMinusLight));
    }
  }

  void setBalanceColor(BalanceState s, Brightness b, Color c) {
    final dark = b == Brightness.dark;
    final key = '${s.name}${dark ? 'Dark' : 'Light'}';
    _setI(key, c.toARGB32());
  }

  Future<void> resetBalanceColors() async {
    for (final k in ['plusLight', 'warnLight', 'minusLight', 'plusDark', 'warnDark', 'minusDark']) {
      await _p.remove(k);
    }
    notifyListeners();
  }

  String get geminiKey => _p.getString('geminiKey') ?? '';
  set geminiKey(String v) => _setS('geminiKey', v.trim());

  String get geminiModel => _p.getString('geminiModel') ?? 'gemini-4-hydrogen';
  set geminiModel(String v) => _setS('geminiModel', v.trim());

  double get kmRate => _p.getDouble('kmRate') ?? 0.6;
  set kmRate(double v) => _setD('kmRate', v);

  bool get roundTrip => _p.getBool('roundTrip') ?? true;
  set roundTrip(bool v) {
    _p.setBool('roundTrip', v);
    notifyListeners();
  }

  double get minTrip => _p.getDouble('minTrip') ?? 20;
  set minTrip(double v) => _setD('minTrip', v);

  String get masterHome => _p.getString('masterHome') ?? 'Тбилиси';
  set masterHome(String v) => _setS('masterHome', v);

  /// Нормо-час и коэффициенты удалённости объекта (км в одну сторону).
  double get laborRate => _p.getDouble('laborRate') ?? 40;
  set laborRate(double v) => _setD('laborRate', v);

  double get coefKm1 => _p.getDouble('coefKm1') ?? 100;
  set coefKm1(double v) => _setD('coefKm1', v);
  double get coef1 => _p.getDouble('coef1') ?? 1.5;
  set coef1(double v) => _setD('coef1', v);

  double get coefKm2 => _p.getDouble('coefKm2') ?? 250;
  set coefKm2(double v) => _setD('coefKm2', v);
  double get coef2 => _p.getDouble('coef2') ?? 2.0;
  set coef2(double v) => _setD('coef2', v);

  double get markup => _p.getDouble('markup') ?? 25;
  set markup(double v) => _setD('markup', v);


  int get minWarranty => _p.getInt('minWarranty') ?? 3;
  set minWarranty(int v) => _setI('minWarranty', v);

  /// Периодичность ТО по умолчанию, месяцев (предлагается при закрытии наряда).
  int get toDefMonths => _p.getInt('toDefMonths') ?? 6;
  set toDefMonths(int v) => _setI('toDefMonths', v);

  /// Тарифы — общие для всех, задаёт администратор (хранятся в облаке, config/shared.tariffs).
  Map<String, dynamic> tariffs() => {
        'kmRate': kmRate,
        'roundTrip': roundTrip,
        'minTrip': minTrip,
        'masterHome': masterHome,
        'laborRate': laborRate,
        'coefKm1': coefKm1,
        'coef1': coef1,
        'coefKm2': coefKm2,
        'coef2': coef2,
        'markup': markup,
        'minWarranty': minWarranty,
        'toDefMonths': toDefMonths,
      };

  /// true, пока применяются тарифы из облака (это не правка администратора).
  bool applyingRemote = false;

  /// Применить тарифы из облака. true — что-то изменилось.
  bool applyTariffs(Map<String, dynamic> t) {
    var changed = false;
    t.forEach((k, v) {
      if (v is bool) {
        if (_p.getBool(k) != v) {
          _p.setBool(k, v);
          changed = true;
        }
      } else if (v is String) {
        if (_p.getString(k) != v) {
          _p.setString(k, v);
          changed = true;
        }
      } else if (v is num) {
        if (k == 'minWarranty' || k == 'toDefMonths') {
          if (_p.getInt(k) != v.toInt()) {
            _p.setInt(k, v.toInt());
            changed = true;
          }
        } else if (_p.getDouble(k) != v.toDouble()) {
          _p.setDouble(k, v.toDouble());
          changed = true;
        }
      }
    });
    if (changed) {
      applyingRemote = true;
      notifyListeners();
      applyingRemote = false;
    }
    return changed;
  }

  /// Личные настройки вида — у каждого пользователя свои (users/{почта}.prefs).
  Map<String, dynamic> personal() => {'themeMode': themeMode.index, 'fontScale': fontScale, 'seed': seed.toARGB32()};

  void applyPersonal(Map<String, dynamic> m) {
    if (m['themeMode'] is int) _p.setInt('themeMode', m['themeMode'] as int);
    if (m['fontScale'] is num) _p.setDouble('fontScale', (m['fontScale'] as num).toDouble());
    if (m['seed'] is int) _p.setInt('seed', m['seed'] as int);
    notifyListeners();
  }

  String get requisitesKa => _p.getString('reqKa') ?? _reqKa;
  set requisitesKa(String v) => _setS('reqKa', v);

  String get requisitesEn => _p.getString('reqEn') ?? _reqEn;
  set requisitesEn(String v) => _setS('reqEn', v);

  String get requisitesRu => _p.getString('reqRu') ?? _reqRu;
  set requisitesRu(String v) => _setS('reqRu', v);

  String requisites(String lang) => switch (lang) {
        'ka' => requisitesKa,
        'en' => requisitesEn,
        _ => requisitesRu,
      };

  void _setD(String k, double v) {
    _p.setDouble(k, v);
    notifyListeners();
  }

  void _setI(String k, int v) {
    _p.setInt(k, v);
    notifyListeners();
  }

  void _setS(String k, String v) {
    _p.setString(k, v);
    notifyListeners();
  }
}

enum BalanceState { plus, warn, minus }
