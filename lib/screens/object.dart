import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../comment_field.dart';
import '../commands.dart';
import '../repo.dart';
import '../widgets.dart';
import 'equipment.dart';
import 'home.dart';

/// Текущие координаты телефона или null (с сообщением).
Future<Position?> currentPosition(BuildContext context) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (context.mounted) toast(context, 'Включите геолокацию на телефоне');
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      if (context.mounted) toast(context, 'Нет разрешения на геолокацию');
      return null;
    }
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 30)),
    );
  } catch (e) {
    if (context.mounted) toast(context, 'Не удалось получить координаты: $e');
    return null;
  }
}

/// Карточка объекта.
class ObjectScreen extends StatefulWidget {
  final String objectId;
  const ObjectScreen({super.key, required this.objectId});
  @override
  State<ObjectScreen> createState() => _ObjectScreenState();
}

class _ObjectScreenState extends State<ObjectScreen> {
  String get id => widget.objectId;
  bool _gps = false;

  void _changed() {
    dataChanged();
    if (mounted) setState(() {});
  }

  Future<void> _text(Rec o, String field, String title, {TextInputType? keyboard}) async {
    final v = await askText(context, title, initial: o[field] as String? ?? '', keyboard: keyboard);
    if (v == null) return;
    if (field == 'name' && v.isEmpty) return;
    await Repo.updateObject(id, {field: v.isEmpty ? null : v});
    _changed();
  }

  Future<void> _coords() async {
    setState(() => _gps = true);
    final p = await currentPosition(context);
    if (mounted) setState(() => _gps = false);
    if (p == null) return;
    await Repo.updateObject(id, {'lat': p.latitude, 'lng': p.longitude});
    _changed();
    if (mounted) toast(context, 'Координаты записаны (точность ~${p.accuracy.round()} м)');
  }

  Future<void> _openMap(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      toast(context, 'Не удалось открыть карту');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Удалить объект?')) return;
    final ok = await Repo.deleteObject(id);
    if (!mounted) return;
    if (!ok) {
      toast(context, 'Нельзя удалить: на объекте есть наряды или оборудование');
      return;
    }
    dataChanged();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: (() async => <Object?>[
        await Repo.object(id),
        await Repo.equipmentList(objectId: id),
        await Repo.orders(objectId: id),
      ])(),
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(body: Center(child: Text('Ошибка: ${snap.error}')));
        if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final o = snap.data![0] as Rec?;
        if (o == null) return const Scaffold(body: Center(child: Text('Объект не найден')));
        final eq = snap.data![1] as List<Rec>;
        final orders = snap.data![2] as List<Rec>;
        final lat = (o['lat'] as num?)?.toDouble();
        final lng = (o['lng'] as num?)?.toDouble();
        final phone = o['phone'] as String?;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Объект'),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'del') _delete();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'del',
                      child: Text('Удалить объект', style: TextStyle(color: Theme.of(context).colorScheme.error))),
                ],
              ),
            ],
          ),
          body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
            ListTile(
              title: const Text('Название'),
              subtitle: Text(o['name'] as String, style: Theme.of(context).textTheme.titleLarge),
              trailing: const Icon(Icons.edit),
              onTap: () => _text(o, 'name', 'Название объекта'),
            ),
            ListTile(title: const Text('Заказчик'), subtitle: Text(o['customerName'] as String? ?? '')),
            ListTile(
              title: const Text('Адрес'),
              subtitle: Text(o['address'] as String? ?? '—'),
              onTap: () => _text(o, 'address', 'Адрес объекта'),
            ),
            ListTile(
              title: const Text('Координаты 🔒'),
              subtitle: Text(lat == null || lng == null
                  ? 'не записаны'
                  : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)} · открыть на карте'),
              onTap: lat == null || lng == null ? null : () => _openMap(lat, lng),
              onLongPress: lat == null
                  ? null
                  : () async {
                      if (await confirm(context, 'Стереть координаты?')) {
                        await Repo.updateObject(id, {'lat': null, 'lng': null});
                        _changed();
                      }
                    },
              trailing: _gps
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(
                      icon: const Icon(Icons.my_location),
                      tooltip: 'Записать текущие координаты',
                      onPressed: () async {
                        if (lat != null && !await confirm(context, 'Заменить координаты текущими?')) return;
                        await _coords();
                      },
                    ),
            ),
            ListTile(
              title: const Text('Расстояние для выезда'),
              subtitle: Text(o['km'] == null ? '—' : '${numStr(toD(o['km']))} км в одну сторону'),
              onTap: () async {
                final v = await askNumber(context, 'Расстояние, км (в одну сторону)', initial: (o['km'] as num?)?.toDouble());
                if (v != null) await Repo.updateObject(id, {'km': v});
                _changed();
              },
            ),
            ListTile(
              title: const Text('Контактное лицо'),
              subtitle: Text(o['contact'] as String? ?? '—'),
              onTap: () => _text(o, 'contact', 'Контактное лицо на объекте'),
            ),
            ListTile(
              title: const Text('Телефон'),
              subtitle: Text(phone ?? '—'),
              onTap: () => _text(o, 'phone', 'Телефон', keyboard: TextInputType.phone),
              trailing: phone == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.call),
                      onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(' ', '')))),
            ),
            ListTile(
              leading: const Icon(Icons.sticky_note_2_outlined),
              title: const Text('Комментарий 🔒'),
              subtitle: Text(o['comment'] as String? ?? '—'),
              onTap: () async {
                final c = await askComment(context, 'Комментарий к объекту', initial: o['comment'] as String? ?? '');
                if (c != null) await Repo.updateObject(id, {'comment': c.isEmpty ? null : c});
                _changed();
              },
            ),
            SectionTitle('Оборудование · ${eq.length}',
                trailing: IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () async {
                    final n = await askText(context, 'Новое оборудование', hint: 'например, болгарка Makita 9558');
                    if (n != null && n.isNotEmpty) Repo.createEquipment(o['customerId'] as String, id, n);
                    _changed();
                  },
                )),
            for (final e in eq)
              ListTile(
                leading: const Icon(Icons.build_circle_outlined),
                title: Text(e['name'] as String),
                subtitle: Text(e['ownNo'] as String? ?? ''),
                onTap: () async {
                  await Navigator.push(
                      context, MaterialPageRoute(builder: (_) => EquipmentScreen(equipmentId: e['id'] as String)));
                  _changed();
                },
              ),
            SectionTitle('Наряды · ${orders.length}'),
            for (final x in orders) OrderTile(o: x),
          ]),
        );
      },
    );
  }
}
