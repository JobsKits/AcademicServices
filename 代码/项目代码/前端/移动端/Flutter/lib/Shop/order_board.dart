import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../Data/models.dart';
import 'repository.dart';

// 作用：已付款人数按买方去重，各笔订单独立展示。收款和派发权限均以服务端确认为准。
String orderTime(Object? value) {
  final time = DateTime.tryParse('$value')?.toLocal();
  if (time == null) return '—';
  return time.toString().substring(0, 16);
}

String orderOwner(Json order) {
  final name = '${order['owner_name'] ?? ''}'.trim();
  return name.isEmpty ? '${order['owner_id']}' : name;
}

bool isPaidOrder(Json order) =>
    order['payment_status'] == 'received' ||
    '${order['course']?['trial_received_at'] ?? ''}'.isNotEmpty;

bool isOngoingOrder(Json order) =>
    ['pending_completion', 'pending_review'].contains(order['status']) ||
    (order['status'] == 'pending_payment' && isPaidOrder(order));

bool canAssign(Json order, String? teacherId) =>
    order['can_send_teacher'] == true &&
    order['status'] == 'pending_completion' &&
    order['payment_status'] == 'received' &&
    order['amount_minor'] == 990 &&
    order['course']?['workflow'] == 'mentoring' &&
    order['course']?['trial_amount_minor'] == 990 &&
    order['owner_id'] != teacherId &&
    (teacherId == null || order['course']?['teacher_id'] != teacherId);

class AdminOrderBoard extends StatefulWidget {
  const AdminOrderBoard({
    super.key,
    required this.repo,
    required this.t,
    required this.filter,
    required this.onFilter,
    required this.sellerState,
    required this.details,
    required this.statusFilters,
    required this.empty,
  });

  final ShopRepository repo;
  final String Function(String) t;
  final String filter;
  final ValueChanged<String> onFilter;
  final Widget Function(Json) details;
  final String Function(Json) sellerState;
  final Widget statusFilters, empty;

  @override
  State<AdminOrderBoard> createState() => _AdminOrderBoardState();
}

class _AdminOrderBoardState extends State<AdminOrderBoard> {
  Timer? _timer;
  final _horizontal = ScrollController();
  final _expanded = <String>{};
  bool _showFilters = false;
  bool _refreshing = false;
  String t(String key) => widget.t(key);

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    // 在前台重新核对收款、反馈截止与半小时角标，离开页面后不再轮询。
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refresh());
      }
    });
  }

  Future<void> _refresh() async {
    if (_refreshing || !widget.repo.admin || widget.repo.token == null) return;
    _refreshing = true;
    try {
      await widget.repo.reloadOrders();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    } finally {
      _refreshing = false;
    }
    if (mounted && _failed) setState(() => _failed = false);
  }

  bool _failed = false;

  @override
  void dispose() {
    _timer?.cancel();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AdminOrderBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filter != widget.filter) _expanded.clear();
    _expanded.retainAll(widget.repo.orders.map((row) => row['id'] as String));
  }

  // 同一次横向滚动带动表头与所有数据行，工具栏、展开详情始终留在可视宽度。
  Widget _viewport(double width, double extent, Widget child) {
    if (extent <= width) return child;
    return AnimatedBuilder(
      animation: _horizontal,
      child: SizedBox(width: width, child: child),
      builder: (_, content) {
        final offset = _horizontal.hasClients
            ? _horizontal.offset.clamp(0.0, extent - width)
            : 0.0;
        return Row(
          children: [
            SizedBox(width: offset),
            content!,
          ],
        );
      },
    );
  }

  String _status(Json order) {
    if (order['payment_status'] == 'paid') return t('paymentSubmitted');
    final state = widget.sellerState(order);
    final stage = order['course']?['stage'];
    if (state == 'pending_delivery' &&
        order['course']?['workflow'] == 'mentoring' &&
        stage is String &&
        [
          'awaiting_assignment',
          'awaiting_replacement',
          'trial',
          'awaiting_duration',
          'awaiting_quote',
        ].contains(stage)) {
      return t(stage);
    }
    return t(state);
  }

  Widget _line({Json? order, bool newBuyer = false}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final header = order == null;
    final id = order?['id'] as String?;
    final expanded = _expanded.contains(id);
    final columns = header
        ? [
            t('orderBuyer'),
            t('packageName'),
            t('orderedAt'),
            t('orderAmount'),
            t('orderStatus'),
            t('notes'),
            t('orderActions'),
          ]
        : [
            orderOwner(order),
            '${order['product_snapshot']['name']}',
            orderTime(order['created_at']),
            money(order['amount_minor']),
            _status(order),
            _notes(order),
          ];
    const widths = [14, 17, 18, 11, 14, 13, 13];
    final style = header
        ? theme.textTheme.titleMedium
        : theme.textTheme.bodyMedium;
    Widget cell(int index) {
      final value = columns[index];
      final text = Text(
        value,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
        child: header
            ? Semantics(header: true, child: text)
            : Row(
                children: [
                  Flexible(
                    child: Tooltip(
                      message: value,
                      excludeFromSemantics: true,
                      child: text,
                    ),
                  ),
                  if (index == 0 && newBuyer) ...[
                    const SizedBox(width: 4),
                    Transform.translate(
                      offset: const Offset(0, -7),
                      child: Badge(
                        backgroundColor: colors.primary,
                        textColor: colors.onPrimary,
                        label: const Text('new'),
                      ),
                    ),
                  ],
                ],
              ),
      );
    }

    final line = BorderSide(color: colors.outlineVariant);
    return Table(
      columnWidths: {
        for (var i = 0; i < widths.length; i++)
          i: FlexColumnWidth(widths[i].toDouble()),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(
        top: header ? line : BorderSide.none,
        left: line,
        right: line,
        bottom: line,
        verticalInside: line,
      ),
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: header
                ? colors.surfaceContainer
                : expanded
                ? colors.primaryContainer
                : colors.surface,
          ),
          children: [
            for (var i = 0; i < columns.length; i++) cell(i),
            if (id != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  expanded: expanded,
                  child: TextButton.icon(
                    key: ValueKey('order-toggle-$id'),
                    onPressed: () => setState(() {
                      if (!_expanded.add(id)) _expanded.remove(id);
                    }),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                    label: Text(t(expanded ? 'collapseDetails' : 'details')),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  String _notes(Json order) {
    final notes = [
      for (final row in objects(order['remarks']))
        if ('${row['text'] ?? ''}'.trim().isNotEmpty) '${row['text']}',
    ];
    return notes.isEmpty ? '—' : notes.join(' / ');
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.repo.orders;
    final paid = <String, List<Json>>{};
    for (final order in all.where(isPaidOrder)) {
      (paid[order['owner_id']] ??= []).add(order);
    }
    final customers = paid.values.toList()
      ..sort((a, b) => _receipt(b).compareTo(_receipt(a)));
    final active = all.where(isOngoingOrder).toList();
    final done = all.where((row) => row['status'] == 'completed').toList();
    final filter = widget.filter;
    final selected = switch (filter) {
      'ongoing' => active,
      'completed' => done,
      'paid_users' => customers.expand((rows) => rows).toList(),
      'all' => all,
      _ => all.where((row) => row['status'] == filter).toList(),
    };
    final showPaid = filter == 'paid_users';
    final allOrders = !['paid_users', 'ongoing', 'completed'].contains(filter);
    final showFilters = allOrders && (_showFilters || filter != 'all');
    final newBuyers = {
      if (showPaid)
        for (final rows in customers)
          if (rows.any((row) => row['is_new_paid'] == true)) rows.first['id'],
    };
    final tabs = [
      ('all', 'allOrders', all.length),
      ('paid_users', 'paidUsers', customers.length),
      ('ongoing', 'activeOrders', active.length),
      ('completed', 'finishedOrders', done.length),
    ];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final toolbar = Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          Row(
            children: [
              Expanded(
                child: Text(t('orders'), style: theme.textTheme.headlineMedium),
              ),
              if (allOrders)
                IconButton(
                  key: const ValueKey('admin-order-filters'),
                  tooltip: t('statusFilters'),
                  isSelected: showFilters,
                  icon: const Icon(Icons.filter_list_outlined),
                  selectedIcon: const Icon(Icons.filter_list_off),
                  onPressed: () {
                    setState(() => _showFilters = !showFilters);
                    if (filter != 'all') widget.onFilter('all');
                  },
                ),
              IconButton(
                onPressed: _refresh,
                tooltip: t('reload'),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (_failed)
            Text(t('updateFailed'), style: TextStyle(color: colors.error)),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              final width =
                  box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
              final columns = width >= 720
                  ? 4
                  : width >= 280
                  ? 2
                  : 1;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (key, label, count) in tabs)
                    SizedBox(
                      width: (box.maxWidth + 8) / columns - 8,
                      child: FilledButton(
                        key: ValueKey('order-tab-$key'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 14,
                          ),
                          backgroundColor:
                              filter == key || key == 'all' && allOrders
                              ? colors.primary
                              : colors.surfaceContainer,
                          foregroundColor:
                              filter == key || key == 'all' && allOrders
                              ? colors.onPrimary
                              : colors.onSurface,
                        ),
                        onPressed: () => widget.onFilter(key),
                        child: Text(
                          '${t(label)}（$count）',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (showFilters) ...[
            const SizedBox(height: 12),
            widget.statusFilters,
          ],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final extent = max(
            width,
            MediaQuery.textScalerOf(context).scale(920),
          );
          Widget fixed(Widget child) => _viewport(width, extent, child);
          return Scrollbar(
            controller: _horizontal,
            thumbVisibility: width < extent,
            notificationPredicate: (event) =>
                event.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              key: const ValueKey('admin-order-table'),
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: extent,
                child: CustomScrollView(
                  key: PageStorageKey('admin-orders-$filter'),
                  slivers: [
                    SliverToBoxAdapter(child: fixed(toolbar)),
                    SliverToBoxAdapter(child: _line()),
                    if (selected.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: fixed(widget.empty),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: 18),
                        sliver: SliverList.builder(
                          itemCount: selected.length,
                          itemBuilder: (_, index) {
                            final order = selected[index];
                            final id = order['id'] as String;
                            return AnimatedSize(
                              key: ValueKey('order-row-$id'),
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 160),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _line(
                                    order: order,
                                    newBuyer: newBuyers.contains(id),
                                  ),
                                  if (_expanded.contains(id))
                                    fixed(widget.details(order)),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _receipt(List<Json> rows) => rows
      .map(
        (order) =>
            '${order['received_at'] ?? order['course']?['trial_received_at'] ?? ''}',
      )
      .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
}
