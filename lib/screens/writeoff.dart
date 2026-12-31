// Брак и списание материала — общее окно для ремонтника (телефон, ПК) и снабженца.
import 'package:flutter/material.dart';

import '../commands.dart';
import '../repo.dart';

/// Списать материал: брак, потеря, другое. Со склада — уменьшает остаток;
/// из-под наряда — по умолчанию строка снова «Заказать» (нужна замена).
Future<bool> writeOffDialog(BuildContext context, Rec x) async {
  final inOrder = x['orderId'] != null;
  final have = toD(x['qty']);
  final q = TextEditingController(text: numStr(have));
  final other = TextEditingController();
  var reason = 'брак';
  var reorder = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text('Списать: ${x['description']}'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (inOrder) Text('Под нарядом № ${x['orderNo']}${x['customerName'] == null ? '' : ' · ${x['customerName']}'}'),
            const SizedBox(height: 8),
            TextField(
                controller: q,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Сколько (есть ${numStr(have)})')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final r in ['брак', 'потеря', 'другое'])
                ChoiceChip(label: Text(r), selected: reason == r, onSelected: (_) => setD(() => reason = r)),
            ]),
            if (reason == 'другое')
              TextField(controller: other, decoration: const InputDecoration(labelText: 'Причина')),
            if (inOrder)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: reorder,
                onChanged: (v) => setD(() => reorder = v ?? true),
                title: const Text('Нужна замена — снова в «Заказать»'),
                subtitle: const Text('Материал останется в наряде, снабженец увидит его в заявках'),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Списать')),
        ],
      ),
    ),
  );
  final n = safeNum(q.text) ?? 0;
  if (ok != true || n <= 0) return false;
  final why = reason == 'другое' ? (other.text.trim().isEmpty ? 'другое' : other.text.trim()) : reason;
  if (inOrder) {
    await Repo.writeOffLine(x['orderId'] as String, x, n > have ? have : n, why, reorder: reorder);
  } else {
    Repo.writeOff(x, n > have ? have : n, why);
  }
  dataChanged();
  return true;
}

