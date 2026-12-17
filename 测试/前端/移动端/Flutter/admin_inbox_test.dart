import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jobsim_host_chat/jobsim_host_chat.dart';
import 'package:zhixu/Data/models.dart';
import 'package:zhixu/Data/repository.dart' show ApiFailure;
import 'package:zhixu/Shop/admin_inbox.dart';
import 'package:zhixu/Shop/admin_inbox_strings.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';

// 模拟学术服务端，检查收件箱、历史和回复使用同一会话，切换账号时不保留内容。
http.Response _json(Json row, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(row)), status);

Json _row(String id, [String role = 'customer']) => {
  'conversation_id': id,
  'customer_name': 'Customer $id',
  'last_sender': role,
  'updated_at': '2026-12-14T11:59:55Z',
};

ShopRepository _shop(FutureOr<http.Response> Function(Json) send) =>
    ShopRepository(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/jobsim/chat');
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer fixture');
          final body = object(jsonDecode(request.body));
          expect(body.containsKey('actor_id'), isFalse);
          expect(body.containsKey('peer_id'), isFalse);
          expect(body.containsKey('order_id'), isFalse);
          return send(body);
        }),
      )
      ..user = {'role': 'admin', 'id': 'admin'}
      ..token = 'fixture';

Widget _inbox(ShopRepository repo) => MaterialApp(
  home: Scaffold(
    body: AdminInbox(
      repo: repo,
      language: 'zh',
      text: (key) => shopText('zh', key),
      pickImage: () async => null,
    ),
  ),
);

void main() {
  test('all storefront languages include inbox labels', () {
    for (final list in inboxWords.values) {
      expect(list, hasLength(shopLanguages.length));
      expect(list.every((word) => word.isNotEmpty), isTrue);
    }
  });

  testWidgets(
    'empty inbox has two outlined panes on desktop and only the list on mobile',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final shop = _shop((_) => _json({'conversations': []}));
      await tester.pumpWidget(_inbox(shop));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('inbox-empty-panel'));
      final list = find.byType(Card).first;
      expect(find.byType(Card), findsNWidgets(2));
      expect(tester.getSize(panel).height, tester.getSize(list).height);
      expect(
        tester.getTopLeft(panel).dx,
        greaterThan(tester.getTopRight(list).dx),
      );
      final surface = find.descendant(
        of: panel,
        matching: find.byType(Material),
      );
      final shape = tester.widget<Material>(surface).shape! as OutlinedBorder;
      expect(shape.side.style, BorderStyle.solid);
      expect(shape.side.width, greaterThan(0));
      expect(
        tester.getCenter(find.text(inboxText('zh', 'chooseChat'))),
        tester.getCenter(panel),
      );
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(find.text(inboxText('zh', 'emptyInbox')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      shop.dispose();
    },
  );

  testWidgets('server role separates conversations and resets the draft', (
    tester,
  ) async {
    final opened = <String>[];
    final shop = _shop((body) {
      if (body['action'] == 'inbox') {
        return _json({
          'conversations': [
            _row('buyer'),
            {
              ..._row('teacher'),
              'peer_role': 'teacher',
              'customer_name': 'Customer buyer',
            },
          ],
        });
      }
      opened.add(body['conversation_id']);
      return _json({'messages': []});
    });
    await tester.pumpWidget(_inbox(shop));
    await tester.pumpAndSettle();
    expect(find.text('Customer buyer'), findsOneWidget);
    await tester.tap(find.text('Customer buyer'));
    await tester.pumpAndSettle();
    final empty = find.byKey(const ValueKey('jobsim-chat-empty'));
    final send = find.byKey(const ValueKey('jobsim-chat-send'));
    expect(tester.getCenter(empty), tester.getCenter(find.text('empty')));
    expect(tester.getSize(find.byType(TextField)).height, lessThan(54));
    expect(
      tester.getBottomLeft(send).dy,
      lessThan(tester.getBottomLeft(find.byType(JobsIMChatPanel)).dy - 10),
    );
    expect(tester.widget<IconButton>(send).style!.backgroundColor, isNotNull);
    await tester.enterText(find.byType(TextField), 'private draft');
    await tester.tap(find.text('老师消息'));
    await tester.pumpAndSettle();
    expect(find.text('private draft'), findsNothing);
    expect(find.text('Customer buyer'), findsOneWidget);
    expect(find.text(inboxText('zh', 'chooseTeacherChat')), findsOneWidget);
    await tester.tap(find.text('Customer buyer'));
    await tester.pumpAndSettle();
    expect(opened, ['buyer', 'teacher']);
    expect(find.text('private draft'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    shop.dispose();
  });

  testWidgets(
    'mixed message is staged, sent once and displayed inline with customer and staff labels',
    (tester) async {
      final writes = <Json>[];
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWioAAAAASUVORK5CYII=',
      );
      var loads = 0;
      final shop = _shop((body) {
        switch (body['action']) {
          case 'inbox':
            return _json({
              'conversations': [_row('A')],
            });
          case 'messages':
            return _json({
              'messages': [
                {
                  'id': 'q',
                  'own': false,
                  'text': 'Hello',
                  'senderName': 'JobsMe',
                },
                if (writes.isNotEmpty)
                  {
                    'id': 'sent',
                    'own': true,
                    'text': writes.single['text'],
                    'image': true,
                    'senderName': 'debug_001',
                  },
              ],
            });
          case 'send_image':
            writes.add(body);
            return _json({'id': 'sent'});
          case 'image':
            loads++;
            expect(body['message_id'], 'sent');
            return http.Response.bytes(
              bytes,
              200,
              headers: {'Content-Type': 'image/png'},
            );
          default:
            fail('unexpected action $body');
        }
      });
      final target = JobsIMChatTarget(
        label: 'Customer A',
        selfName: '客服',
        transport: shop.inboxChat((await shop.chatInbox()).single),
        text: (key) => key,
        pickImage: () async => JobsIMImage(
          bytes: bytes,
          filename: 'sample.png',
          contentType: 'image/png',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: JobsIMChatPanel(target: target)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(find.text('sample.png'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'One caption');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(writes.single['client_id'], isNotEmpty);
      expect(writes.single['text'], 'One caption');
      expect(writes.single['data_base64'], base64Encode(bytes));
      expect(loads, 1);
      expect(find.text('One caption'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('客服'), findsOneWidget);
      expect(find.text('JobsMe'), findsOneWidget);
      expect(find.textContaining('debug_'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      shop.dispose();
    },
  );

  testWidgets('shows active customers, replies and expires on logout', (
    tester,
  ) async {
    final replies = <String>[];
    final shop = _shop((body) {
      final id = body['conversation_id'];
      switch (body['action']) {
        case 'inbox':
          return _json({
            'conversations': [
              _row('A', replies.isEmpty ? 'customer' : 'admin'),
              _row('B', ''),
            ],
          });
        case 'messages':
          return _json({
            'messages': [
              {'id': 'question', 'own': false, 'text': 'question-$id'},
              if (id == 'A' && replies.isNotEmpty)
                {'id': 'sent', 'own': true, 'text': replies.single},
            ],
          });
        case 'send_text':
          expect(id, 'A');
          expect(body['client_id'], isNotEmpty);
          replies.add(body['text']);
          return _json({'id': 'sent'});
        default:
          fail('unexpected action $body');
      }
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_inbox(shop));
    await tester.pumpAndSettle();
    expect(find.text('待回复'), findsOneWidget);
    expect(find.text('新会话'), findsOneWidget);
    await tester.tap(find.text('Customer A'));
    await tester.pumpAndSettle();
    expect(find.text('question-A'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'answer-A');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(replies, ['answer-A']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('已回复'), findsOneWidget);
    expect(find.text('answer-A'), findsOneWidget);
    await tester.tap(find.text('Customer B'));
    await tester.pumpAndSettle();
    expect(find.text('answer-A'), findsNothing);
    expect(find.text('question-B'), findsOneWidget);
    final oldTransport = shop.inboxChat((await shop.chatInbox()).first);
    shop.logout();
    await tester.pumpAndSettle();
    expect(find.text('question-B'), findsNothing);
    expect(find.text('Customer A'), findsNothing);
    await expectLater(oldTransport.messages(), throwsA(isA<ApiFailure>()));
    await expectLater(shop.chatInbox(), throwsA(isA<ApiFailure>()));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'narrow inbox retries failures, returns to list, clears revoked chat',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 630));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var unavailable = true;
      var assigned = true;
      final shop = _shop((body) {
        if (unavailable) return _json({}, 503);
        if (body['action'] == 'messages') {
          return _json({
            'messages': [
              {'id': 'one', 'text': 'narrow-question'},
            ],
          });
        }
        return _json({
          'conversations': [if (assigned) _row('C')],
        });
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(_inbox(shop));
      await tester.pumpAndSettle();
      expect(find.text(shopText('zh', 'chatUnavailable')), findsOneWidget);
      unavailable = false;
      await tester.tap(find.text(shopText('zh', 'retry')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Customer C'));
      await tester.pumpAndSettle();
      expect(find.text('narrow-question'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('narrow-question'), findsNothing);
      await tester.tap(find.text('Customer C'));
      await tester.pumpAndSettle();
      assigned = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('narrow-question'), findsNothing);
      expect(find.text('暂无客户会话'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
