// Разделённый экран для ПК: слева список (как в телефоне), справа открытый наряд или заказчик.
// На телефоне PcSplit нет — экраны открываются как обычно, поверх.
import 'package:flutter/material.dart';

class PcSplit extends InheritedWidget {
  final void Function(Widget page) open;
  const PcSplit({super.key, required this.open, required super.child});

  static PcSplit? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PcSplit>();

  @override
  bool updateShouldNotify(PcSplit old) => false;
}

/// Открыть экран: на ПК — в правой половине, на телефоне — поверх.
Future<void> openPage(BuildContext context, Widget page) async {
  final s = PcSplit.maybeOf(context);
  if (s != null) {
    s.open(page);
    return;
  }
  await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
}

/// Левая половина — список с собственной навигацией, правая — выбранный экран.
class SplitView extends StatefulWidget {
  final Widget list;
  final String empty;
  final double listWidth;
  const SplitView({super.key, required this.list, required this.empty, this.listWidth = 440});
  @override
  State<SplitView> createState() => _SplitViewState();
}

class _SplitViewState extends State<SplitView> {
  Widget? _page;
  int _n = 0;

  Widget _nav(Widget child, Key key) => Navigator(
        key: key,
        onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => child),
      );

  @override
  Widget build(BuildContext context) {
    return PcSplit(
      open: (p) => setState(() {
        _page = p;
        _n++;
      }),
      child: Row(children: [
        SizedBox(width: widget.listWidth, child: _nav(widget.list, const ValueKey('list'))),
        const VerticalDivider(width: 1),
        Expanded(
          child: _page == null
              ? _Empty(widget.empty)
              // под экраном — заглушка: «назад» или удаление наряда просто закрывают правую половину
              : Navigator(
                  key: ValueKey('page$_n'),
                  onGenerateInitialRoutes: (_, __) => [
                    MaterialPageRoute(builder: (_) => _Empty(widget.empty)),
                    MaterialPageRoute(builder: (_) => _page!),
                  ],
                ),
        ),
      ]),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      );
}
