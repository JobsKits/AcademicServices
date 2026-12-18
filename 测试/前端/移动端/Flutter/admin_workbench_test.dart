import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Shop/admin_workbench.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/navigation.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'workbench is the admin landing page and preserves product deep links',
    () {
      expect(ShopLocation.parse(Uri.parse('/'), admin: true).page, 6);
      expect(ShopLocation.parse(Uri.parse('/workbench')).page, 0);
      for (final page in [0, 1, 3, 4, 5, 6]) {
        final uri = ShopLocation(page: page).uri(admin: true);
        expect(ShopLocation.parse(uri, admin: true).page, page);
      }
      expect(shopTranslationsComplete, isTrue);
    },
  );

  testWidgets('all five sectors, legend and search use existing order routes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1260, 880);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repo = ShopRepository(baseUrl: 'https://example.test/api/v1')
      ..token = 'temporary'
      ..user = {'id': 'admin', 'role': 'admin'}
      ..orders = [
        for (final s in shopStatuses.skip(1))
          {
            'id': 'id-$s',
            'status': s,
            'owner_id': 'owner',
            'product_snapshot': {'name': '课程'},
          },
      ];
    addTearDown(repo.dispose);
    ShopLocation? destination;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminWorkbench(
            repo: repo,
            t: (k) => shopText('zh', k),
            navigate: (target) => destination = target,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String name) => find.byKey(ValueKey('wb-$name'));
    expect(find.text('20.0%'), findsNWidgets(5));
    final donut = tester.getRect(key('donut'));
    await tester.tapAt(donut.center);
    expect(destination, isNull);
    for (final (i, s) in shopStatuses.skip(1).indexed) {
      await tester.tapAt(
        donut.center +
            Offset.fromDirection(
              (i + .5) * 2 * math.pi / 5 - math.pi / 2,
              donut.width * .43,
            ),
      );
      expect(destination?.page, 1);
      expect(destination?.status, s);
      destination = null;
      await tester.tap(key('status-$s'));
      expect(destination?.status, s);
    }
    await tester.enterText(key('search'), 'id-completed');
    await tester.pumpAndSettle();
    await tester.tap(find.text('owner · 课程 · id-completed'));
    expect(destination?.orderId, 'id-completed');
    await tester.enterText(key('search'), '老师');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '老师通讯录'));
    expect(destination?.page, 5);
    await tester.enterText(key('search'), '');
    await tester.pumpAndSettle();
    await tester.tap(key('link-3'));
    expect(destination?.page, 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'monitor refreshes independently, fails closed and stops on exit',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var calls = 0;
      final repo =
          ShopRepository(
              baseUrl: 'https://example.test/api/v1',
              client: MockClient((r) async {
                if (r.url.path == '/api/v1/admin/jobsim/monitor') {
                  expect(r.headers['Authorization'], 'Bearer local');
                  calls++;
                  if (calls == 2) return http.Response('{}', 503);
                  return http.Response(
                    jsonEncode({
                      'checkedAt': DateTime.now().toUtc().toIso8601String(),
                      'status': 'overloaded',
                      'services': [
                        for (final role in [
                          'gateway',
                          'identity',
                          'directory',
                          'conversation',
                          'message',
                          'media',
                          'control',
                          'journal',
                          'governance',
                          'sync',
                        ])
                          {
                            'role': role,
                            'latencyMs': 1,
                            'status': role == 'message'
                                ? 'overloaded'
                                : 'healthy',
                            'stage': role == 'message' ? 'pool' : 'ok',
                          },
                      ],
                    }),
                    200,
                  );
                }
                return http.Response(
                  '{"products":[],"orders":[],"banners":[],"demo_mode":false}',
                  200,
                );
              }),
            )
            ..token = 'local'
            ..user = {'role': 'admin', 'id': 'admin'}
            ..demo = false;
      addTearDown(repo.dispose);
      await tester.pumpWidget(ShopApp(repository: repo, adminMode: true));
      await tester.pumpAndSettle();
      expect(find.text(shopText('zh', 'emptyOrders')), findsOneWidget);
      expect(find.text('超载'), findsOneWidget);
      expect(find.text('连接池'), findsOneWidget);
      expect(find.text('正常'), findsNWidgets(9));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('正常'), findsNothing);
      expect(find.text(shopText('zh', 'wbUnavailable')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('正常'), findsNWidgets(9));
      await tester.tap(find.byKey(const ValueKey('wb-link-1')));
      await tester.pumpAndSettle();
      expect(find.byType(AdminWorkbench), findsNothing);
      await tester.pump(const Duration(seconds: 11));
      expect(calls, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
