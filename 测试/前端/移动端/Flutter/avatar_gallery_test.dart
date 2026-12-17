import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/media.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';

// 头像即时生效，独立于资料草稿和下一次登录。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'admin avatar selection and confirmed deletion never submit the username draft',
    (tester) async {
      final images = {'first': _black};
      final writes = <Map<String, dynamic>>[];
      var active = 'first';
      final repo = _admin((request) async {
        if (request.method == 'PUT') {
          expect(request.url.path, '/api/v1/auth/profile');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          writes.add(body);
          if (body.containsKey('avatar')) {
            active = 'second';
            images[active] = body['avatar'] as String;
          } else if (body.containsKey('avatar_id')) {
            active = body['avatar_id'] as String;
          } else {
            images.remove(body['delete_avatar_id']);
          }
        } else {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/auth/profile/avatars');
        }
        return _reply({
          'user': _profile(images[active]!),
          if (request.method == 'GET')
            'avatars': [
              for (final entry in images.entries)
                {
                  'id': entry.key,
                  'avatar_url': entry.value,
                  'current': entry.key == active,
                },
            ],
        });
      });
      await _openSettings(tester, repo);
      expect(find.text(shopText('zh', 'uploadAvatar')), findsNothing);
      await tester.enterText(_key('profile-username'), 'unsaved-name');
      await repo.changeAvatar(upload: _white);
      await tester.pumpAndSettle();
      expect(writes.single, {'avatar': _white});
      _expectPortraits(tester, _white);
      await _tap(tester, _key('profile-avatar'));
      expect(_key('avatar-upload'), findsOneWidget);
      expect(
        tester.widget<IconButton>(_key('avatar-select-second')).onPressed,
        isNull,
      );
      await _tap(tester, _key('avatar-select-first'));
      expect(writes[1], {'avatar_id': 'first'});
      expect(repo.user?['avatar_url'], _black);
      expect(
        tester.widget<IconButton>(_key('avatar-select-first')).onPressed,
        isNull,
      );
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await _tap(tester, _key('avatar-delete-second'));
      await _tap(tester, find.text(shopText('zh', 'cancel')));
      expect(writes, hasLength(2));
      await _tap(tester, _key('avatar-delete-second'));
      await _tap(tester, _key('avatar-confirm-delete'));
      expect(writes.last, {'delete_avatar_id': 'second'});
      expect(_key('avatar-select-second'), findsNothing);
      await _tap(tester, find.byIcon(Icons.close));
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      expect(writes, hasLength(3));
      expect(repo.user?['username'], 'admin');
      expect(find.text('unsaved-name'), findsOneWidget);
      _expectPortraits(tester, _black);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'logout also removes the deletion preview with the prior avatar',
    (tester) async {
      final repo = _admin((request) async {
        expect(request.method, 'GET');
        return _previousGallery();
      });
      await _openSettings(tester, repo);
      await _tap(tester, _key('profile-avatar'));
      await _tap(tester, _key('avatar-delete-previous'));
      expect(_key('avatar-confirm-delete'), findsOneWidget);
      repo.logout();
      await tester.pumpAndSettle();
      expect(_key('avatar-confirm-delete'), findsNothing);
      expect(_key('avatar-upload'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'logout dismisses the gallery and discards a late response on re-login',
    (tester) async {
      final pending = Completer<http.Response>();
      final repo = _admin((_) => pending.future);
      await _openSettings(tester, repo);
      await tester.tap(_key('profile-avatar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_key('avatar-upload'), findsOneWidget);
      repo.logout();
      repo
        ..user = _profile(_white)
        ..token = 'new-session';
      pending.complete(_previousGallery());
      await tester.pumpAndSettle();
      expect(_key('avatar-upload'), findsNothing);
      expect(_key('avatar-select-previous'), findsNothing);
      expect(repo.user?['avatar_url'], _white);
      expect(tester.takeException(), isNull);
    },
  );
}

const _black =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==';
const _white =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGP4DwABAQEAsTj2FAAAAABJRU5ErkJggg==';

Map<String, dynamic> _profile(String avatar) => {
  'id': 'staff',
  'role': 'admin',
  'username': 'admin',
  'avatar_url': avatar,
};

http.Response _reply(Map<String, dynamic> data) =>
    http.Response(jsonEncode(data), 200);

http.Response _previousGallery() => _reply({
  'user': _profile(_black),
  'avatars': [
    {
      'id': 'previous',
      'avatar_url': _black,
      'current': true,
    },
  ],
});

ShopRepository _admin(Future<http.Response> Function(http.Request) profile) =>
    ShopRepository(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((request) async {
          if (request.url.path.startsWith('/api/v1/auth/profile')) {
            expect(request.headers['authorization'], 'Bearer fixture');
            return profile(request);
          }
          return _reply({
            'demo_mode': false,
            'registration_email_verification_required': true,
            'email_delivery': 'unavailable',
            'products': [],
            'orders': [],
            'banners': [],
          });
        }),
      )
      ..token = 'fixture'
      ..user = _profile(_black);

Future<void> _openSettings(WidgetTester tester, ShopRepository repo) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 900);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ShopApp(adminMode: true, repository: repo, initialLocation: '/settings'),
  );
  await tester.pumpAndSettle();
}

Finder _key(String name) => find.byKey(ValueKey(name));

void _expectPortraits(WidgetTester tester, String url) {
  for (final name in ['profile-avatar', 'admin-account-menu']) {
    final portrait = find.descendant(
      of: _key(name),
      matching: find.byType(ShopMedia),
    );
    expect(tester.widget<ShopMedia>(portrait).path, url);
  }
}

Future<void> _tap(WidgetTester tester, Finder item) async {
  await tester.tap(item);
  await tester.pumpAndSettle();
}
