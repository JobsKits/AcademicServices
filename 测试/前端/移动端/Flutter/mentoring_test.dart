import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Data/models.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/navigation.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';
import 'package:zhixu/Shop/teacher_directory.dart';

// 作用：通过真实 Flutter 组件与隔离 HTTP 替身验证订单分组、教师资料、派单、反馈和授课工单。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('teacher and order routes are role-specific', () {
    final teachers = Uri.parse('/teachers');
    expect(ShopLocation.parse(teachers).page, 0);
    expect(
      ShopLocation.parse(teachers, admin: true).uri(admin: true),
      teachers,
    );
    final paid = Uri.parse('/orders?status=paid_users');
    expect(ShopLocation.parse(paid).status, 'all');
    expect(ShopLocation.parse(paid, admin: true).uri(admin: true), paid);
    expect(shopTranslationsComplete, isTrue);
  });

  testWidgets('paid users deduplicate buyers and exclude unconfirmed claims', (
    tester,
  ) async {
    final fixture = _Fixture();
    await fixture.start(tester, '/orders?status=paid_users');
    expect(find.text('全部订单（3）'), findsOneWidget);
    expect(find.text('已付费用户（1）'), findsOneWidget);
    expect(find.text('进行中的订单（1）'), findsOneWidget);
    expect(find.text('已完成的订单（1）'), findsOneWidget);
    expect(find.text('new'), findsOneWidget);
    for (final label in ['付款人', '套餐', '订单时间', '金额', '状态', '备注', '操作']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('已沟通'), findsOneWidget);
    expect(find.text('查看详情'), findsNWidgets(2));
    expect(find.text('发送老师联系方式'), findsNothing);
    await _tap(tester, _key('order-toggle-order-1'));
    expect(find.text('发送老师联系方式'), findsOneWidget);
    expect(find.text('收起详情'), findsOneWidget);
    expect(find.text('已付费用户（1）'), findsOneWidget);
    expect(find.text('未核款'), findsNothing);
    await _tap(tester, find.text('发送老师联系方式'));
    expect(find.textContaining('林老师'), findsWidgets);
    await _tap(tester, find.text('取消'));
    expect(fixture.actions, isEmpty);
    await _tap(tester, _key('order-toggle-order-1'));
    expect(find.text('发送老师联系方式'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    fixture.order['is_new_paid'] = false;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.text('new'), findsNothing);
    await fixture.close(tester);
  });

  testWidgets(
    'teacher nickname saves on blur and chat is scoped to the teacher',
    (tester) async {
      final fixture = _Fixture();
      await fixture.start(tester, '/teachers');
      expect(find.text('IM-20'), findsOneWidget);
      await tester.enterText(_key('teacher-name-t'), '刘老师');
      await tester.pumpAndSettle();
      expect(fixture.edits, isEmpty);
      await tester.tapAt(const Offset(350, 420));
      await tester.pumpAndSettle();
      expect(fixture.edits.single, {'nickname': '刘老师', 'expected_version': 1});
      await _tap(tester, _key('teacher-chat-t'));
      expect(fixture.chats.first, {'action': 'open', 'teacher_id': 't'});
      expect(fixture.chats.last['teacher_id'], 't');
      expect(fixture.chats.last['conversation_id'], 'dialog-1');
      await fixture.close(tester);
    },
  );

  testWidgets(
    'order rows expand in place on narrow screens without duplicate status',
    (tester) async {
      final fixture = _Fixture();
      fixture.order['fulfillment_status'] = 'in_progress';
      await fixture.start(tester, '/orders', width: 375);
      expect(find.text('查看详情'), findsNWidgets(3));
      final status = shopText('zh', 'in_progress');
      expect(find.text(status), findsOneWidget);
      await tester.drag(_key('admin-order-table'), const Offset(-750, 0));
      await tester.pumpAndSettle();
      await _tap(tester, _key('order-toggle-order-1'));
      expect(find.text(status), findsOneWidget);
      expect(find.text('全部订单（3）'), findsOneWidget);
      expect(find.text('收起详情'), findsOneWidget);
      expect(tester.getCenter(find.text('发送老师联系方式')).dx, lessThan(375));
      await _tap(tester, _key('order-toggle-order-1'));
      expect(find.text('收起详情'), findsNothing);
      expect(find.text('发送老师联系方式'), findsNothing);
      await _tap(tester, _key('order-tab-ongoing'));
      expect(find.text('查看详情'), findsOneWidget);
      await _tap(tester, _key('order-tab-completed'));
      expect(_key('order-toggle-order-2'), findsOneWidget);
      await fixture.close(tester);
    },
  );

  testWidgets(
    'empty nickname uses a specific tip and clears as soon as corrected',
    (tester) async {
      final fixture = _Fixture();
      await fixture.start(tester, '/teachers');
      final field = _key('teacher-name-t');
      expect(tester.getSize(field).width, lessThan(260));
      await tester.enterText(field, '');
      await tester.tapAt(const Offset(300, 420));
      await tester.pumpAndSettle();
      expect(find.textContaining('老师昵称须'), findsOneWidget);
      expect(find.textContaining('价格最多'), findsNothing);
      expect(fixture.edits, isEmpty);
      await tester.enterText(field, '陈老师');
      await tester.pump();
      expect(find.textContaining('老师昵称须'), findsNothing);
      expect(fixture.edits, isEmpty);
      await tester.tapAt(const Offset(300, 420));
      await tester.pumpAndSettle();
      expect(fixture.edits.single['nickname'], '陈老师');
      await fixture.close(tester);
    },
  );

  testWidgets(
    'registration shows the initial password once and blocks use before change',
    (tester) async {
      final fixture = _Fixture();
      await fixture.start(tester, '/teachers', width: 360);
      await _tap(tester, find.text('添加老师'));
      await _tap(tester, _key('teacher-register'));
      expect(_key('teacher-account'), findsNothing);
      await _tap(tester, find.text('保存'));
      expect(find.textContaining('老师昵称须'), findsOneWidget);
      await tester.enterText(_key('teacher-nickname'), '马老师');
      await tester.pump();
      expect(find.textContaining('老师昵称须'), findsNothing);
      await _tap(tester, find.text('保存'));
      expect(fixture.edits.single, {'nickname': '马老师'});
      expect(find.text('one-time-test-value'), findsOneWidget);
      expect(
        fixture.repo.teachers.last.containsKey('initial_password'),
        isFalse,
      );
      expect(fixture.repo.pending, isNull);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('one-time-test-value'), findsOneWidget);
      await _tap(tester, find.text('关闭'));
      expect(find.text('one-time-test-value'), findsNothing);
      expect(find.textContaining('先登录 JobsIM 修改初始密码'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('teacher-send-new')).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(_key('teacher-chat-new')).onPressed,
        isNull,
      );
      await fixture.close(tester);
    },
  );

  for (final retry in [true, false]) {
    testWidgets(
      'pending registration ${retry ? "retry" : "receipt"} never persists secrets',
      (tester) async {
        final fixture = _Fixture();
        await fixture.start(tester, '/teachers');
        final repo = fixture.repo;
        repo.pending = ShopPending('/admin/teachers/register', 'POST', {
          'nickname': '马老师',
        }, 'same-registration-key');
        await repo.loadTeachers();
        await tester.pumpAndSettle();
        await _tap(tester, find.text(retry ? '重试原请求' : '查询原操作'));
        expect(find.text('老师账号已注册'), findsOneWidget);
        expect(
          find.text('one-time-test-value'),
          retry ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('无法再次查看'),
          retry ? findsNothing : findsOneWidget,
        );
        expect(repo.pending, isNull);
        expect(repo.teachers.last.containsKey('initial_password'), isFalse);
        repo.logout();
        await tester.pumpAndSettle();
        expect(find.text('老师账号已注册'), findsNothing);
        expect(find.text('one-time-test-value'), findsNothing);
        await fixture.close(tester);
      },
    );
  }

  testWidgets('new teacher requires a registered username and nickname', (
    tester,
  ) async {
    final fixture = _Fixture();
    await fixture.start(tester, '/teachers', width: 340);
    await _tap(tester, find.text('添加老师'));
    await tester.enterText(_key('teacher-account'), 'existing');
    await tester.enterText(_key('teacher-nickname'), '陈老师');
    await _tap(tester, find.text('保存'));
    expect(fixture.edits.single, {'id': 'existing', 'nickname': '陈老师'});
    expect(find.text('IM-30'), findsOneWidget);
    await fixture.close(tester);
  });

  testWidgets(
    'send unavailable for unconfirmed orders, unbound teachers and prior teacher',
    (tester) async {
      final fixture = _Fixture(stage: 'awaiting_replacement');
      fixture.order['can_send_teacher'] = true;
      await fixture.start(tester, '/teachers');
      await _tap(tester, _key('teacher-send-t'));
      expect(find.textContaining('普通课程不参与'), findsOneWidget);
      expect(_key('teacher-recipient'), findsNothing);
      await _tap(tester, find.text('取消'));
      fixture.teacher['jobsim_number'] = '';
      await fixture.repo.loadTeachers();
      await tester.pumpAndSettle();
      expect(find.text('未绑定'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('teacher-send-t')).onPressed,
        isNull,
      );
      expect(fixture.actions, isEmpty);
      await fixture.close(tester);
    },
  );

  testWidgets(
    'an ordinary paid order does not appear in the trial buyer list',
    (tester) async {
      final fixture = _Fixture();
      fixture.order['course'] = null;
      fixture.order['amount_minor'] = 1;
      fixture.order['can_send_teacher'] = false;
      await fixture.start(tester, '/teachers');
      await _tap(tester, _key('teacher-send-t'));
      expect(_key('trial-send-buyer'), findsNothing);
      expect(find.textContaining('普通课程不参与'), findsOneWidget);
      await _tap(tester, find.text('取消'));
      expect(fixture.actions, isEmpty);
      await fixture.close(tester);
    },
  );

  testWidgets('the public guide includes sections and the actual trial price', (
    tester,
  ) async {
    final fixture = _Fixture(user: 'buyer');
    await fixture.start(tester, '/products/demo-graduation-mentoring');
    expect(find.text('服务说明'), findsOneWidget);
    expect(find.textContaining('¥9.90'), findsOneWidget);
    expect(find.text('服务内容'), findsOneWidget);
    await fixture.close(tester);
  });

  testWidgets('logout removes private dispatch choices and blocks submission', (
    tester,
  ) async {
    final fixture = _Fixture();
    await fixture.start(tester, '/teachers');
    await _tap(tester, _key('teacher-send-t'));
    expect(_key('trial-send-buyer'), findsOneWidget);
    fixture.repo.logout();
    await tester.pumpAndSettle();
    expect(_key('trial-send-buyer'), findsNothing);
    expect(_key('teacher-recipient'), findsNothing);
    expect(fixture.repo.teachers, isEmpty);
    expect(fixture.actions, isEmpty);
    await fixture.close(tester);
  });

  testWidgets(
    'commission is recorded only after delivery with amount and reference',
    (tester) async {
      final fixture = _Fixture(stage: 'course_confirmed');
      fixture.order['fulfillment_status'] = 'delivered';
      fixture.order['amount_minor'] = 70000;
      fixture.order['course']['settlement_due_at'] =
          '2026-12-28T10:00:00+08:00';
      await fixture.start(tester, '/orders/order-1');
      expect(find.textContaining('结算期限'), findsOneWidget);
      await _tap(tester, find.text('登记与老师结算'));
      await tester.enterText(find.byType(TextFormField).first, '788');
      await _tap(tester, find.text('保存'));
      expect(fixture.actions, isEmpty);
      await tester.enterText(find.byType(TextFormField).first, '320.7');
      await tester.enterText(find.byType(TextFormField).last, 'rec-9');
      await _tap(tester, find.text('保存'));
      expect(fixture.actions.single, {
        'action': 'record_teacher_settlement',
        'expected_version': 4,
        'amount_minor': 32070,
        'text': 'rec-9',
      });
      await fixture.close(tester);
    },
  );

  testWidgets('teacher opens the staff inbox without sending student IDs', (
    tester,
  ) async {
    final fixture = _Fixture(stage: 'trial', user: 't');
    await fixture.start(tester, '/orders?status=teaching');
    await _tap(tester, find.text('联系客服'));
    expect(fixture.chats.first, {'action': 'open'});
    expect(fixture.chats.last['teacher_id'], isNull);
    expect(fixture.chats.last['order_id'], isNull);
    await fixture.close(tester);
  });

  testWidgets('avatar picker uses the current teacher version', (tester) async {
    final fixture = _Fixture();
    final repo = fixture.repo;
    const image =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWioAAAAASUVORK5CYII=';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeacherDirectory(
            repo: repo,
            t: (key) => shopText('zh', key),
            chat: (_, _) {},
            pickAvatar: () async => image,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, _key('teacher-avatar-t'));
    expect(fixture.edits.single, {'avatar_url': image, 'expected_version': 1});
    await fixture.close(tester);
  });

  testWidgets(
    'same buyer and package keep the selected order number visible on narrow screens',
    (tester) async {
      final fixture = _Fixture();
      const first = 'order-cc87dd6e24f346aa98f250e0854b7cff';
      const second = 'order-cc87dd6e24f346aa98f250e0854b7cf2';
      fixture.order['id'] = first;
      fixture.otherPaidOrder = {...fixture.order, 'id': second};
      await fixture.start(tester, '/teachers', width: 340);
      await _tap(tester, _key('teacher-send-t'));
      expect(_key('trial-send-buyer'), findsOneWidget);
      expect(_key('trial-minutes'), findsNothing);
      await _tap(tester, _key('trial-send-buyer'));
      final choices = _key('teacher-recipient');
      await _tap(tester, choices);
      expect(find.text('#$first'), findsWidgets);
      await _tap(tester, find.text('#$second').last);
      expect(find.text('#$first'), findsNothing);
      final selected = tester.getRect(find.text('#$second'));
      final field = tester.getRect(choices);
      expect(field.contains(selected.topLeft), isTrue);
      expect(field.contains(selected.bottomRight), isTrue);
      expect(find.byTooltip('减少 1 分钟'), findsOneWidget);
      expect(find.byTooltip('增加 1 分钟'), findsOneWidget);
      await _tap(tester, find.text('取消'));
      expect(fixture.actions, isEmpty);
      expect(_key('trial-send-buyer'), findsOneWidget);
      await _tap(tester, find.text('取消'));
      await fixture.close(tester);
    },
  );

  testWidgets(
    'send requires explicit confirmation and at least 15 whole minutes',
    (tester) async {
      final fixture = _Fixture();
      await fixture.start(tester, '/teachers', width: 390);
      await _tap(tester, _key('teacher-send-t'));
      expect(_key('trial-minutes'), findsNothing);
      expect(find.text('已核收 ¥9.90 试讲费的用户'), findsOneWidget);
      expect(find.text('未核款'), findsNothing);
      await _tap(tester, _key('trial-send-buyer'));
      expect(find.text('15'), findsOneWidget);
      expect(tester.widget<IconButton>(_key('trial-less')).onPressed, isNull);
      expect(find.textContaining('未核款'), findsNothing);
      await tester.enterText(_key('trial-minutes'), '14');
      final send = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('发送'),
      );
      await _tap(tester, send);
      expect(fixture.actions, isEmpty);
      await _tap(tester, _key('trial-more'));
      await _tap(tester, _key('trial-more'));
      expect(find.text('16'), findsOneWidget);
      await _tap(tester, send);
      expect(fixture.actions.single, {
        'action': 'send_teacher',
        'expected_version': 4,
        'teacher_id': 't',
        'trial_minutes': 16,
        'voice_enabled': true,
      });
      await fixture.close(tester);
    },
  );

  testWidgets(
    'coordinator can send a message-only contact and revoke a live trial',
    (tester) async {
      final fixture = _Fixture();
      await fixture.start(tester, '/teachers');
      await _tap(tester, _key('teacher-send-t'));
      await _tap(tester, _key('trial-send-buyer'));
      await _tap(tester, find.byType(SwitchListTile));
      expect(_key('trial-minutes'), findsNothing);
      await _tap(
        tester,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('发送'),
        ),
      );
      expect(fixture.actions.single['voice_enabled'], false);
      await fixture.close(tester);
      final trial = _Fixture(stage: 'trial');
      await trial.start(tester, '/orders/order-1');
      await _tap(tester, find.text('允许语音试讲'));
      expect(trial.actions.single, {
        'action': 'set_trial_voice',
        'expected_version': 4,
        'voice_enabled': false,
      });
      await trial.close(tester);
    },
  );

  testWidgets(
    'teacher duration and staff quote use separate permissions and units',
    (tester) async {
      final teacher = _Fixture(stage: 'awaiting_duration', user: 't');
      await teacher.start(tester, '/orders?status=teaching');
      expect(find.text('标记已付款'), findsNothing);
      expect(find.text('确认已收款'), findsNothing);
      await _tap(tester, find.text('授课时长（分钟）'));
      await tester.enterText(find.byType(TextFormField), '90');
      await _tap(tester, find.text('保存'));
      expect(teacher.actions.single, {
        'action': 'confirm_duration',
        'lesson_minutes': 90,
        'expected_version': 4,
      });
      expect(teacher.repo.orders, isEmpty);
      expect(teacher.repo.teachingOrders.single['version'], 5);
      await teacher.close(tester);
      final admin = _Fixture(stage: 'awaiting_quote');
      await admin.start(tester, '/orders/order-1');
      await _tap(tester, find.text('核定正式课费'));
      await tester.enterText(find.byType(TextFormField), '78.21');
      await _tap(tester, find.text('保存'));
      expect(admin.actions.single['amount_minor'], 7821);
      await admin.close(tester);
    },
  );

  testWidgets(
    'second decline displays the non-refundable fee before submitting',
    (tester) async {
      final fixture = _Fixture(stage: 'trial', user: 'buyer');
      fixture.order['course']['replacements'] = 1;
      await fixture.start(tester, '/orders/order-1');
      expect(find.text('浏览器语音试讲'), findsOneWidget);
      expect(find.textContaining('可跳过试讲'), findsOneWidget);
      await _tap(tester, find.text('再次不满意，结束服务'));
      expect(fixture.actions, isEmpty);
      expect(find.textContaining('¥9.90 不退'), findsOneWidget);
      await _tap(tester, find.text('再次不满意，结束服务').last);
      expect(fixture.actions.single['action'], 'decline_trial');
      await fixture.close(tester);
    },
  );
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, Finder item) async {
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

class _Fixture {
  _Fixture({String stage = 'awaiting_assignment', String user = 'admin'}) {
    repo =
        ShopRepository(
            baseUrl: 'https://example.test/api/v1',
            client: MockClient(_request),
          )
          ..user = {'id': user, 'role': user == 'admin' ? 'admin' : 'customer'}
          ..token = 'test-token'
          ..demo = false;
    order = {
      'id': 'order-1',
      'owner_id': 'buyer',
      'owner_name': '乔同学',
      'product_snapshot': shopSamples[2],
      'amount_minor': 990,
      'status': 'pending_completion',
      'payment_status': 'received',
      'created_at': '2026-12-12T10:00:00+08:00',
      'coordinator_id': 'admin',
      'is_new_paid': true,
      'can_send_teacher': stage == 'awaiting_assignment',
      'remarks': [
        {'author_role': 'payer', 'text': '已沟通', 'visible': true},
      ],
      'version': 4,
      'course': {
        'workflow': 'mentoring',
        'stage': stage,
        'trial_received_at': '2026-12-12T11:00:00+08:00',
        'trial_amount_minor': 990,
        'voice_enabled': true,
        if (stage != 'awaiting_assignment') ...{
          'teacher': '林老师',
          'teacher_id': 't',
          'jobsim_number': 'IM-20',
        },
      },
    };
  }
  late final ShopRepository repo;
  late Json order;
  Json? otherPaidOrder;
  final actions = <Json>[], edits = <Json>[], chats = <Json>[];
  Json teacher = {
    'id': 't',
    'nickname': '林老师',
    'jobsim_number': 'IM-20',
    'version': 1,
  };

  Future<void> start(
    WidgetTester tester,
    String route, {
    double width = 1160,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ShopApp(adminMode: repo.admin, initialLocation: route, repository: repo),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  }

  Future<http.Response> _request(http.Request req) async {
    http.Response ok(Json body) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    switch (req.url.path) {
      case '/api/v1/products':
        return ok({
          'products': [
            for (final sample in shopSamples)
              {
                ...sample,
                'mentoring': sample['id'] == 'demo-graduation-mentoring',
              },
          ],
        });
      case '/api/v1/shop-config':
        return ok({'demo_mode': false, 'payment_mode': 'manual'});
      case '/api/v1/banners':
      case '/api/v1/admin/banners':
        return ok({'banners': []});
      case '/api/v1/admin/teachers':
        if (req.method == 'POST') {
          final body = object(jsonDecode(req.body));
          edits.add(body);
          return ok({
            'teacher': {...body, 'jobsim_number': 'IM-30', 'version': 1},
          });
        }
        return ok({
          'teachers': [teacher],
        });
      case '/api/v1/shop-operations/same-registration-key':
        expect(req.method, 'GET');
        return ok({
          'teacher': {
            'id': 'new',
            'nickname': '马老师',
            'version': 1,
            'jobsim_number': 'IM-40',
            'temporary': true,
            'initial_password_required': true,
          },
        });
      case '/api/v1/admin/teachers/register':
        expect(req.headers['Idempotency-Key'], isNotEmpty);
        final submitted = object(jsonDecode(req.body));
        edits.add(submitted);
        return ok({
          'teacher': {
            ...submitted,
            'id': 'new',
            'version': 1,
            'jobsim_number': 'IM-40',
            'temporary': true,
            'initial_password_required': true,
          },
          'account': 'IM-40',
          'initial_password': 'one-time-test-value',
        });
      case '/api/v1/admin/teachers/t':
        expect(req.method, 'PUT');
        final body = object(jsonDecode(req.body));
        edits.add(body);
        teacher = {...teacher, ...body, 'version': 2};
        return ok({'teacher': teacher});
      case '/api/v1/teacher-orders':
        return ok({
          'teacher': teacher,
          'orders': [order],
        });
      case '/api/v1/shop-orders':
        return ok({
          'orders': [
            if (repo.user?['id'] != 't') order,
            if (repo.admin) ...[
              if (otherPaidOrder != null) otherPaidOrder,
              {
                ...order,
                'id': 'order-2',
                'course': null,
                'status': 'completed',
                'remarks': [],
                'is_new_paid': false,
                'can_send_teacher': false,
              },
              {
                ...order,
                'id': 'order-3',
                'course': null,
                'owner_name': '未核款',
                'owner_id': 'other',
                'status': 'pending_payment',
                'payment_status': 'paid',
                'can_send_teacher': false,
              },
            ],
          ],
        });
      case '/api/v1/shop-orders/order-1/actions':
        expect(req.headers['Idempotency-Key'], isNotEmpty);
        actions.add(object(jsonDecode(req.body)));
        order['version'] = 5;
        return ok({'order': order});
      case '/api/v1/jobsim/chat':
        chats.add(object(jsonDecode(req.body)));
        return ok({'conversation_id': 'dialog-1', 'messages': []});
    }
    return http.Response('', 404);
  }
}
