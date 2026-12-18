import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Data/models.dart';
import 'navigation.dart';
import 'order_board.dart';
import 'repository.dart';

// 管理台复用订单页的同一份授权快照。人数、进行中等交叉指标不作为扇区。
const _shortcuts = [
  ('products', Icons.inventory_2_outlined, 0),
  ('orders', Icons.receipt_long_outlined, 1),
  ('teachers', Icons.contacts_outlined, 5),
  ('messages', Icons.forum_outlined, 3),
  ('settings', Icons.settings_outlined, 4),
];

extension _DashboardColors on ColorScheme {
  bool get _dark => brightness == Brightness.dark;
  Color get warning => Color(_dark ? 0xffffc470 : 0xffa34c00);
  Color get healthy => Color(_dark ? 0xff64daba : 0xff08765b);
  List<Color> get chart => _dark
      ? const [
          Color(0xffffb765),
          Color(0xff76baff),
          Color(0xffc6a6ff),
          Color(0xff5ad7b0),
          Color(0xffa4afc6),
        ]
      : const [
          Color(0xffef963c),
          Color(0xff397add),
          Color(0xff8d68d6),
          Color(0xff18a781),
          Color(0xff97a3b6),
        ];
}

class AdminWorkbench extends StatefulWidget {
  const AdminWorkbench({
    super.key,
    required this.repo,
    required this.t,
    required this.navigate,
  });
  final ShopRepository repo;
  final String Function(String) t;
  final ValueChanged<ShopLocation> navigate;

  @override
  State<AdminWorkbench> createState() => _AdminWorkbenchState();
}

class _AdminWorkbenchState extends State<AdminWorkbench>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  Timer? _timer;
  bool _loadingOrders = false, _orderError = false, _probing = false;
  int _tick = 0;
  Json? _snapshot;
  int _epoch = 0;

  String t(String name) => widget.t(name);
  ColorScheme get colors => Theme.of(context).colorScheme;
  TextTheme get text => Theme.of(context).textTheme;
  List<Json> get orders => widget.repo.orders;
  void _open(String status) =>
      widget.navigate(ShopLocation(page: 1, status: status));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    if (_timer != null) return;
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_probe());
      if (++_tick % 6 == 0) unawaited(_orders());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
      _timer = null;
      _epoch++;
      _probing = false;
      _snapshot = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    unawaited(_orders());
    unawaited(_probe());
  }

  Future<void> _orders() async {
    if (_loadingOrders || widget.repo.demo || widget.repo.token == null) return;
    _loadingOrders = true;
    try {
      await widget.repo.reloadOrders();
      if (mounted && _orderError) setState(() => _orderError = false);
    } catch (_) {
      if (mounted) setState(() => _orderError = true);
    } finally {
      _loadingOrders = false;
    }
  }

  Future<void> _probe() async {
    if (_probing) return;
    _probing = true;
    final epoch = _epoch;
    Json result;
    try {
      result = await widget.repo.jobsIMMonitor().timeout(
        const Duration(seconds: 4),
      );
      if (result['status'] != 'unconfigured' &&
          (result['services'] is! List ||
              result['services'].length != 10 ||
              DateTime.tryParse('${result['checkedAt']}') == null)) {
        throw const FormatException();
      }
    } catch (_) {
      result = {'status': 'unavailable'};
    }
    if (!mounted || epoch != _epoch) return;
    _probing = false;
    setState(() => _snapshot = result);
  }

  Widget _card(String title, Widget content, {Widget? trailing}) => Material(
    color: colors.surfaceContainerLowest,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: colors.outlineVariant.withValues(alpha: .7)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: text.titleLarge)),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          content,
        ],
      ),
    ),
  );

  Widget _overview() {
    final metrics = [
      (
        'allOrders',
        'all',
        orders.length,
        Icons.receipt_long_outlined,
        colors.primary,
      ),
      (
        'activeOrders',
        'ongoing',
        orders.where(isOngoingOrder).length,
        Icons.timelapse,
        colors.warning,
      ),
      (
        'paidUsers',
        'paid_users',
        orders.where(isPaidOrder).map((o) => o['owner_id']).toSet().length,
        Icons.people_outline,
        colors.healthy,
      ),
    ];
    return _card(
      t('wbOverview'),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, status, n, icon, tint) in metrics)
                Expanded(
                  child: InkWell(
                    key: ValueKey('wb-counter-$status'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _open(status),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t(label), style: text.bodySmall),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(icon, color: tint, size: 21),
                              const SizedBox(width: 6),
                              Flexible(
                                child: FittedBox(
                                  child: Text('$n', style: text.headlineSmall),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (_orderError)
            Text(
              t('updateFailed'),
              style: text.bodySmall?.copyWith(color: colors.error),
            ),
        ],
      ),
    );
  }

  Widget _shortcutsCard() => _card(
    t('wbShortcuts'),
    LayoutBuilder(
      builder: (context, bounds) {
        final palette = colors.chart;
        final columns = bounds.maxWidth >= 405 ? 5 : 3;
        return Wrap(
          runSpacing: 12,
          children: [
            for (final (i, (label, icon, page)) in _shortcuts.indexed)
              SizedBox(
                width: bounds.maxWidth / columns,
                child: InkWell(
                  key: ValueKey('wb-link-$page'),
                  onTap: () => widget.navigate(ShopLocation(page: page)),
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette[i].withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Icon(
                            icon,
                            size: 22,
                            color: Color.lerp(
                              palette[i],
                              colors.onSurface,
                              .22,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        t(label),
                        style: text.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _distribution() {
    final groups = shopStatuses.skip(1).toList();
    final counts = [
      for (final s in groups) orders.where((o) => o['status'] == s).length,
    ];
    final total = orders.length;
    final palette = colors.chart;
    final legend = Column(
      children: [
        for (final (i, s) in groups.indexed)
          InkWell(
            key: ValueKey('wb-status-$s'),
            onTap: () => _open(s),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 11, color: palette[i]),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t(s), style: text.bodyMedium)),
                  Text('${counts[i]}', style: text.titleMedium),
                  SizedBox(
                    width: 64,
                    child: Text(
                      total == 0
                          ? '—'
                          : '${(counts[i] * 100 / total).toStringAsFixed(1)}%',
                      textAlign: TextAlign.end,
                      style: text.bodySmall,
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: colors.outline),
                ],
              ),
            ),
          ),
      ],
    );
    return _card(
      t('wbStatus'),
      LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 430;
          final diameter = wide
              ? math.min(bounds.maxWidth * .40, 218.0)
              : math.min(bounds.maxWidth, 176.0);
          final painter = _OrderChart(counts, palette, colors.surfaceContainer);
          final chart = MouseRegion(
            cursor: total > 0
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: GestureDetector(
              excludeFromSemantics: true,
              key: const ValueKey('wb-donut'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (event) {
                final index = painter.indexAt(event.localPosition, diameter);
                if (index != null) _open(groups[index]);
              },
              child: CustomPaint(
                painter: painter,
                child: SizedBox.square(
                  dimension: diameter,
                  child: Center(
                    child: SizedBox(
                      width: diameter * .65,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              total == 0 ? t('emptyOrders') : t('allOrders'),
                              style: text.bodySmall,
                            ),
                            Text('$total', style: text.headlineMedium),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          return Flex(
            direction: wide ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            children: [
              chart,
              const SizedBox(height: 16, width: 18),
              if (wide) Expanded(child: legend) else legend,
            ],
          );
        },
      ),
    );
  }

  Widget _monitor() {
    final status = _snapshot?['status'];
    final snapshotTime = DateTime.tryParse('${_snapshot?['checkedAt']}')
        ?.toLocal();
    final services = (_snapshot?['services'] as List? ?? []).cast<Json>();
    return _card(
      'JobsIM · ${t('wbMonitor')}',
      services.isEmpty
          ? Container(
              constraints: const BoxConstraints(minHeight: 208),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      status == 'unavailable'
                          ? Icons.warning_amber
                          : Icons.monitor_heart_outlined,
                      color: status == 'unavailable'
                          ? colors.error
                          : colors.outline,
                      size: 34,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      t(
                        status == null
                            ? 'wbChecking'
                            : status == 'unconfigured'
                            ? 'wbOff'
                            : 'wbUnavailable',
                      ),
                      style: text.bodyMedium?.copyWith(
                        color: status == 'unavailable'
                            ? colors.error
                            : colors.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, bounds) {
                final columns = bounds.maxWidth >= 425 ? 2 : 1;
                return Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final p in services)
                      SizedBox(
                        width: (bounds.maxWidth - 10 * (columns - 1)) / columns,
                        child: _service(p),
                      ),
                  ],
                );
              },
            ),
      trailing: snapshotTime == null
          ? null
          : Text(
              snapshotTime.toString().substring(11, 19),
              style: text.bodySmall,
            ),
    );
  }

  Widget _service(Json p) {
    final status = p['status'];
    final tint = switch (status) {
      'healthy' => colors.healthy,
      'overloaded' => colors.warning,
      _ => colors.error,
    };
    final role = '${p['role']}';
    final stage = switch (p['stage']) {
      'http' => 'HTTP',
      'jetstream' => 'JetStream',
      'ok' => '',
      final s => t('wb:$s'),
    };
    final healthy = status == 'healthy';
    return Tooltip(
      message: '$role · ${p['latencyMs']} ms',
      child: Container(
        key: ValueKey('wb-service-$role'),
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: healthy ? colors.surface : tint.withValues(alpha: .12),
          border: Border.all(
            color: healthy ? Colors.transparent : tint.withValues(alpha: .45),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        child: Row(
          children: [
            Icon(
              healthy ? Icons.circle : Icons.warning_rounded,
              color: tint,
              size: healthy ? 8 : 15,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                t('wb:$role'),
                style: text.bodySmall?.copyWith(color: colors.onSurface),
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                t('wb:$status'),
                style: text.bodySmall?.copyWith(
                  color: tint,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                stage.isEmpty ? '${p['latencyMs']} ms' : stage,
                style: text.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<(String, IconData, ShopLocation)> _matches() {
    final q = _search.text.trim().toLowerCase();
    bool matches(String value) => value.toLowerCase().contains(q);
    return [
      for (final (name, icon, page) in _shortcuts)
        if (matches(t(name))) (t(name), icon, ShopLocation(page: page)),
      for (final status in shopStatuses.skip(1))
        if (matches(t(status)))
          (t(status), Icons.donut_large, ShopLocation(page: 1, status: status)),
      for (final order in orders)
        if (matches(
          '${order['id']} ${orderOwner(order)} ${order['product_snapshot']?['name']}',
        ))
          (
            '${orderOwner(order)} · ${order['product_snapshot']?['name']} · ${order['id']}',
            Icons.receipt_outlined,
            ShopLocation(page: 1, orderId: order['id']),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final wide = bounds.maxWidth >= 1000;
      final compact = bounds.maxWidth < 580;
      final searching = _search.text.trim().isNotEmpty;
      final results = searching
          ? _matches()
          : const <(String, IconData, ShopLocation)>[];
      final search = TextField(
        key: const ValueKey('wb-search'),
        controller: _search,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (results.isNotEmpty) widget.navigate(results.first.$3);
        },
        textInputAction: TextInputAction.search,
        style: text.bodyMedium,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: t('wbSearch'),
          hintStyle: text.bodySmall,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .deleteButtonTooltip,
                  onPressed: () => setState(_search.clear),
                  icon: const Icon(Icons.close),
                ),
        ),
      );
      final title = Row(
        children: [
          Flexible(child: Text(t('workbench'), style: text.headlineSmall)),
          IconButton(
            tooltip: t('wbRefresh'),
            onPressed: _refresh,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      );
      return ListView(
        padding: EdgeInsets.all(compact ? 12 : 20),
        children: [
          if (compact) ...[
            title,
            const SizedBox(height: 10),
            search,
          ] else
            Row(
              children: [
                Expanded(child: title),
                SizedBox(
                  width: math.min(440, bounds.maxWidth * .56),
                  child: search,
                ),
              ],
            ),
          const SizedBox(height: 18),
          if (searching) ...[
            Material(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              child: Column(
                children: [
                  if (results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(t('wbNoMatch')),
                    ),
                  for (final (label, icon, location) in results.take(8))
                    ListTile(
                      leading: Icon(icon),
                      title: Text(label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.navigate(location),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (wide) ...[
            _row(_overview(), _shortcutsCard()),
            const SizedBox(height: 16),
            _row(_distribution(), _monitor()),
          ] else ...[
            _overview(),
            const SizedBox(height: 12),
            _shortcutsCard(),
            const SizedBox(height: 12),
            _distribution(),
            const SizedBox(height: 12),
            _monitor(),
          ],
        ],
      );
    },
  );

  Widget _row(Widget first, Widget second) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: first),
      const SizedBox(width: 16),
      Expanded(child: second),
    ],
  );
}

class _OrderChart extends CustomPainter {
  _OrderChart(this.counts, this.palette, this.empty);
  final List<int> counts;
  final List<Color> palette;
  final Color empty;

  // 扇区绘制和点击都从十二点顺时针计算，空心区域不触发跳转。
  Iterable<(int, double, double)> get slices sync* {
    final total = counts.reduce((a, b) => a + b);
    double start = 0;
    for (final (i, count) in counts.indexed) {
      if (count == 0) continue;
      final sweep = 2 * math.pi * count / total;
      yield (i, start, sweep);
      start += sweep;
    }
  }

  int? indexAt(Offset point, double diameter) {
    final delta = point - Offset(diameter / 2, diameter / 2);
    if (delta.distance < diameter * .36 || delta.distance > diameter * .5) {
      return null;
    }
    final angle = (delta.direction + math.pi / 2) % (2 * math.pi);
    for (final (i, start, sweep) in slices) {
      if (angle >= start && angle < start + sweep) return i;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final d = size.shortestSide;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: d * .43,
    );
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = d * .14
      ..color = empty;
    canvas.drawOval(rect, brush);
    for (final (i, start, sweep) in slices) {
      final gap = sweep >= 2 * math.pi ? 0.0 : math.min(.018, sweep * .1);
      canvas.drawArc(
        rect,
        start - math.pi / 2 + gap / 2,
        sweep - gap,
        false,
        brush..color = palette[i],
      );
    }
  }

  @override
  bool shouldRepaint(_OrderChart oldDelegate) => true;
}
