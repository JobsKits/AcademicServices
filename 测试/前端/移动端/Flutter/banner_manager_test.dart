import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Data/models.dart';
import 'package:zhixu/Data/repository.dart' show ApiFailure;
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/banner_manager.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';

const _baseUrl = 'https://example.test/api/v1';
const _first = 'seed-graduation',
    _second = 'seed-journal',
    _last = 'seed-editing';

ShopRepository _offline() => ShopRepository(
  baseUrl: _baseUrl,
  demoMode: true,
  client: MockClient((_) async => throw Exception('offline')),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'banner manager moves, publishes and confirms removal in one list',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repo = _offline();
      addTearDown(repo.dispose);
      await repo.login('admin', '1234', asAdmin: true);
      await tester.pumpWidget(ShopApp(adminMode: true, repository: repo));
      await tester.pumpAndSettle();
      expect(find.text('首页轮播'), findsNothing);
      await tester.tap(find.byIcon(Icons.settings_outlined).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('首页轮播'));
      await tester.pumpAndSettle();

      Finder keyed(String key) => find.byKey(ValueKey('banner-$key'));
      Future<void> tap(String key) async {
        await tester.ensureVisible(keyed(key));
        await tester.pumpAndSettle();
        await tester.tap(keyed(key));
        await tester.pumpAndSettle();
      }

      expect(find.byType(ShopBannerManager), findsOneWidget);
      expect(
        tester.widget<IconButton>(keyed('move_up-$_first')).onPressed,
        isNull,
      );
      expect(
        tester.widget<IconButton>(keyed('move_down-$_last')).onPressed,
        isNull,
      );
      await tap('move_up-$_second');
      expect(repo.visibleBanners.first['id'], _second);
      expect(
        tester.getTopLeft(keyed('row-$_second')).dy,
        lessThan(tester.getTopLeft(keyed('row-$_first')).dy),
      );
      await tap('move_down-$_second');
      expect(repo.visibleBanners.first['id'], _first);
      await tap('active-$_first');
      expect(repo.visibleBanners.first['id'], _second);
      await tap('active-$_first');
      expect(repo.visibleBanners.first['id'], _first);
      await tap('delete-$_first');
      expect(find.text('确认删除这张轮播图？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.banners, hasLength(3));
      for (final id in [_first, _second, _last]) {
        await tap('delete-$id');
        await tap('confirm-delete');
        expect(keyed('row-$id'), findsNothing);
      }
      expect(repo.visibleBanners, isEmpty);
      expect(find.text(shopText('zh', 'emptyBanners')), findsOneWidget);
      expect(find.text('新增轮播'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'desktop row aligns thumbnail and actions, controls adapt on narrow screens',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repo = _offline();
      addTearDown(repo.dispose);
      repo.banners.first.addAll({
        'title_key': null,
        'title': 'long title ' * 10,
        'target_url': 'https://example.test/${'section/' * 12}',
      });
      for (final width in [1100.0, 720.0, 320.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ShopBannerManager(
                repo: repo,
                language: 'de',
                busy: true,
                onEdit: ([Json? _]) {},
                onAction: (_, _, _) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final edit = find.byKey(const ValueKey('banner-edit-$_first'));
        final row = find.byKey(const ValueKey('banner-row-$_first'));
        expect(tester.widget<IconButton>(edit).onPressed, isNull);
        if (width >= 720) {
          expect(
            tester.getCenter(edit).dy,
            closeTo(tester.getCenter(row).dy, 1),
          );
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'stale action reloads current order and does not become an offline success',
    () async {
      final first = defaultShopBanners().first;
      final latest = {...first, 'version': 9, 'sort_order': 30};
      final requests = <http.Request>[];
      final repo =
          ShopRepository(
              baseUrl: _baseUrl,
              client: MockClient((request) async {
                requests.add(request);
                if (request.method == 'POST') {
                  return http.Response(
                    '{"error":{"code":"version_conflict"}}',
                    409,
                  );
                }
                return http.Response(
                  jsonEncode({
                    'banners': [latest],
                  }),
                  200,
                );
              }),
            )
            ..user = {'id': 'staff', 'role': 'admin'}
            ..demo = false;
      addTearDown(repo.dispose);
      await expectLater(
        repo.actBanner(first, 'move_down', neighbor: repo.orderedBanners[1]),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 409)),
      );
      expect(requests, hasLength(2));
      expect(requests.first.url.path, '/api/v1/admin/banners/$_first/actions');
      expect(requests.first.headers['Idempotency-Key'], isNotEmpty);
      expect(jsonDecode(requests.first.body), {
        'action': 'move_down',
        'expected_version': 1,
        'neighbor_id': _second,
        'neighbor_version': 1,
      });
      expect(requests.last.url.path, '/api/v1/admin/banners');
      expect(repo.banners.single, latest);
      expect(repo.nextBannerOrder, 31);
      expect(repo.pending, isNull);
    },
  );

  test(
    'uncertain write reconciles the banner list without repeating deletion',
    () async {
      final requests = <http.Request>[];
      final repo =
          ShopRepository(
              baseUrl: _baseUrl,
              client: MockClient((request) async {
                requests.add(request);
                if (request.method == 'POST') throw Exception('response lost');
                return http.Response('{"banners":[]}', 200);
              }),
            )
            ..user = {'id': 'staff', 'role': 'admin'}
            ..demo = false;
      addTearDown(repo.dispose);
      await expectLater(
        repo.actBanner(repo.banners.first, 'delete'),
        throwsA(isA<ApiFailure>()),
      );
      final key = repo.pending!.key;
      await repo.reconcilePending();
      expect(requests, hasLength(2));
      expect(requests.last.url.path, '/api/v1/shop-operations/$key');
      expect(repo.pending, isNull);
      expect(repo.visibleBanners, isEmpty);
    },
  );
}
