import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jobsim_host_chat/jobsim_host_chat.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Data/models.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/repository.dart';

http.Response response(Json body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

Json manualOrder({String payment = 'pending_payment', bool remark = false}) => {
  'id': 'order-1',
  'owner_id': 'customer',
  'coordinator_id': 'admin',
  'product_snapshot': copy(shopSamples.first),
  'amount_minor': 49800,
  'currency': 'CNY',
  'status': 'pending_payment',
  'payment_status': payment,
  'fulfillment_status': 'pending',
  'version': switch (payment) {
    'paid' => 2,
    'received' => 3,
    _ => 1,
  },
  'course': {
    'stage': 'trial_payment',
    'teacher': '老师 A',
    'trial_amount_minor': 990,
    'trial_minutes': 10,
  },
  if (remark)
    'remarks': [
      {'author_role': 'payer', 'text': '备注', 'visible': false},
    ],
};

class Fixture {
  Fixture() {
    repository =
        ShopRepository(
            baseUrl: 'https://example.test/api/v1',
            client: MockClient(_request),
          )
          ..user = {'id': 'customer', 'role': 'customer', 'name': 'Customer'}
          ..token = 'test-token'
          ..demo = false;
  }

  late final ShopRepository repository;
  final actions = <Json>[];
  final chat = <Json>[];
  Json order = manualOrder();

  Future<http.Response> _request(http.Request request) async {
    switch (request.url.path) {
      case '/api/v1/shop-config':
        return response({
          'demo_mode': false,
          'payment_mode': 'manual',
          'jobsim_enabled': true,
        });
      case '/api/v1/products':
        return response({'products': shopSamples});
      case '/api/v1/banners':
        return response({'banners': []});
      case '/api/v1/shop-orders':
        return response({
          'orders': [order],
        });
      case '/api/v1/shop-orders/order-1':
        return response({'order': order});
      case '/api/v1/shop-orders/order-1/actions':
        expect(request.headers['Idempotency-Key'], isNotEmpty);
        final write = object(jsonDecode(request.body));
        actions.add(write);
        order = switch (write['action']) {
          'mark_paid' => manualOrder(payment: 'paid'),
          'confirm_received' => manualOrder(payment: 'received'),
          _ => manualOrder(remark: true),
        };
        return response({'order': order});
      case '/api/v1/jobsim/chat':
        expect(request.headers['Authorization'], 'Bearer test-token');
        final write = object(jsonDecode(request.body));
        chat.add(write);
        if (write['action'] == 'open') {
          return response({'conversation_id': 'test-chat'});
        }
        if (write['action'] == 'image') {
          return http.Response.bytes(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWioAAAAASUVORK5CYII=',
            ),
            200,
            headers: {'Content-Type': 'image/png'},
          );
        }
        return response({
          'messages': [
            {'id': 'proof-1', 'own': true, 'image': true},
          ],
        });
      default:
        return response({}, 404);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'guest support opens authentication before opening a conversation',
    (tester) async {
      final fixture = Fixture();
      fixture.repository.logout();
      await tester.pumpWidget(ShopApp(repository: fixture.repository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jobsim-contact-launcher')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (final tab in ['login', 'register', 'forgotPassword']) {
        expect(find.byKey(ValueKey('auth-tab-$tab')), findsOneWidget);
      }
      expect(fixture.chat, isEmpty);
      expect(find.byType(JobsIMChatPanel), findsNothing);
      await tester.pumpWidget(const SizedBox());
      fixture.repository.dispose();
    },
  );

  testWidgets(
    'home launcher drags, opens same-page chat, and preserves home on close',
    (tester) async {
      final fixture = Fixture();
      await tester.pumpWidget(ShopApp(repository: fixture.repository));
      await tester.pumpAndSettle();
      final launcher = find.byKey(const ValueKey('jobsim-contact-launcher'));
      final button = tester.widget<FloatingActionButton>(launcher);
      expect(button.shape, isA<CircleBorder>());
      expect(button.backgroundColor, const Color(0xff407fe2));
      expect(button.foregroundColor, Colors.white);
      expect(button.child, isA<CustomPaint>());
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.moveTo(tester.getCenter(launcher));
      await tester.pumpAndSettle();
      expect(find.text('联系客服'), findsOneWidget);
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(find.text('联系客服'), findsNothing);
      final before = tester.getCenter(launcher);
      await tester.drag(launcher, const Offset(-90, -40));
      await tester.pumpAndSettle();
      expect(tester.getCenter(launcher).dx, lessThan(before.dx));
      expect(fixture.chat, isEmpty);
      await tester.tap(launcher);
      await tester.pumpAndSettle();
      expect(find.byType(JobsIMChatPanel), findsOneWidget);
      expect(fixture.chat.first['order_id'], isNull);
      await tester.tap(
        find.descendant(
          of: find.byType(JobsIMChatPanel),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(JobsIMChatPanel), findsNothing);
      expect(launcher, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      fixture.repository.dispose();
    },
  );

  testWidgets('new-page mode delegates to the host navigator', (tester) async {
    final fixture = Fixture();
    JobsIMChatTarget? opened;
    await tester.pumpWidget(
      ShopApp(
        repository: fixture.repository,
        chatOpeningMode: JobsIMOpeningMode.newPage,
        onChatNavigate: (_, target) async => opened = target,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('jobsim-contact-launcher')));
    await tester.pumpAndSettle();
    expect(opened?.label, '联系客服');
    expect(find.byType(JobsIMChatPanel), findsNothing);
    await tester.pumpWidget(const SizedBox());
    fixture.repository.dispose();
  });

  testWidgets(
    'order note defaults visible and stores an explicit privacy toggle',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = Fixture();
      await tester.pumpWidget(
        ShopApp(
          repository: fixture.repository,
          initialLocation: '/orders/order-1',
        ),
      );
      await tester.pumpAndSettle();
      final notes = find.widgetWithText(OutlinedButton, '我的订单备注');
      await tester.ensureVisible(notes);
      await tester.pumpAndSettle();
      await tester.tap(notes);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        true,
      );
      await tester.enterText(find.byType(TextFormField), '备注');
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(fixture.actions.single, {
        'action': 'save_remark',
        'expected_version': 1,
        'text': '备注',
        'visible': false,
      });
      expect(find.text('我的订单备注 · 备注'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      fixture.repository.dispose();
    },
  );

  testWidgets(
    'coordinator confirms receipt only after acknowledging the receipt dialog',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = Fixture()..order = manualOrder(payment: 'paid');
      fixture.repository.user = {
        'id': 'admin',
        'role': 'admin',
        'name': 'Coordinator',
      };
      await tester.pumpWidget(
        ShopApp(
          repository: fixture.repository,
          adminMode: true,
          initialLocation: '/orders/order-1',
        ),
      );
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, '确认已收款');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(fixture.actions, isEmpty);
      expect(find.text('请先核对实际到账，再确认收款。'), findsOneWidget);
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: confirm),
      );
      await tester.pumpAndSettle();
      expect(fixture.actions.single, {
        'action': 'confirm_received',
        'expected_version': 2,
      });
      expect(find.textContaining('已收款'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      fixture.repository.dispose();
    },
  );

  testWidgets('viewing or selecting a screenshot does not submit payment', (
    tester,
  ) async {
    final fixture = Fixture();
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ShopApp(
        repository: fixture.repository,
        initialLocation: '/orders/order-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('¥9.90'), findsWidgets);
    final chatButton = find.widgetWithText(OutlinedButton, '联系客服');
    await tester.ensureVisible(chatButton);
    await tester.tap(chatButton);
    await tester.pumpAndSettle();
    expect(fixture.chat.first['order_id'], 'order-1');
    final screenshot = find.text('用作付款截图');
    await tester.ensureVisible(screenshot);
    await tester.tap(screenshot);
    await tester.pumpAndSettle();
    expect(fixture.actions, isEmpty);
    final mark = find.widgetWithText(FilledButton, '标记已付款');
    await tester.ensureVisible(mark);
    await tester.tap(mark);
    await tester.pumpAndSettle();
    expect(fixture.actions.single, {
      'action': 'mark_paid',
      'expected_version': 1,
      'conversation_id': 'test-chat',
      'message_id': 'proof-1',
    });
    expect(find.textContaining('已付款 · 待协调人员确认'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    fixture.repository.dispose();
  });
}
