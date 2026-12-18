import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Data/models.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/carousel.dart';
import 'package:zhixu/Shop/navigation.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';

http.Response response(Json body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

class AccountService {
  AccountService({
    this.demo = false,
    this.rejectLogin = false,
    this.configuration,
  });

  final bool demo;
  final bool rejectLogin;
  final Future<http.Response> Function(int)? configuration;
  int configurationReads = 0;
  final requests = <http.Request>[];

  late final repository = ShopRepository(
    baseUrl: 'https://account.test/api/v1',
    demoMode: demo,
    client: MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (path.endsWith('/shop-config')) {
        configurationReads++;
        if (configuration != null) return configuration!(configurationReads);
        return response({
          'demo_mode': demo,
          'payment_mode': 'mock',
          if (demo)
            'demo_credentials': [
              {'role': 'admin', 'account': 'admin', 'password': '1234'},
            ],
        });
      }
      if (path.endsWith('/products')) {
        return response({'products': shopSamples});
      }
      if (path.endsWith('/shop-orders')) return response({'orders': []});
      if (path.endsWith('/banners')) {
        return response({'banners': defaultShopBanners()});
      }
      if (path.endsWith('/auth/email-code')) return response({});
      if (path.endsWith('/auth/register')) return response({}, 201);
      if (path.endsWith('/auth/login')) {
        if (rejectLogin) {
          return response({
            'error': {'message': 'invalid_credentials'},
          }, 401);
        }
        final body = object(jsonDecode(request.body));
        final admin = body['account'] == 'admin';
        return response({
          'token': 'fixture-session',
          'user': {
            'id': admin ? 'admin-id' : 'river-id',
            'role': admin ? 'admin' : 'customer',
            'name': admin ? 'admin' : 'river-user',
            'username': admin ? 'admin' : 'river-user',
            'avatar_url': '',
          },
        });
      }
      return response({
        'error': {'message': 'fixture route missing'},
      }, 404);
    }),
  );

  int get productReads => requests
      .where((r) => r.method == 'GET' && r.url.path.endsWith('/products'))
      .length;
}

Future<void> openShop(
  WidgetTester tester,
  ShopRepository repository, {
  bool admin = false,
  String location = '/',
  bool settle = true,
  Future<({String account, String password})?>? customerPrefill,
}) async {
  tester.view.physicalSize = const Size(1440, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    repository.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ShopApp(
      repository: repository,
      adminMode: admin,
      initialLocation: location,
      customerPrefill: customerPrefill,
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Finder get loginEntry => find.byKey(const ValueKey('shop-login-entry'));

Future<void> openAccountDoor(WidgetTester tester) async {
  await tester.tap(loginEntry);
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('visitors browse the catalogue with one settings entry', (
    tester,
  ) async {
    final service = AccountService();
    await openShop(tester, service.repository);

    expect(service.repository.user, isNull);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(ShopCarousel), findsOneWidget);
    expect(find.byType(TabBar), findsOneWidget);
    expect(loginEntry, findsOneWidget);
    expect(find.byTooltip(shopText('zh', 'settings')), findsOneWidget);
    expect(find.text(shopText('zh', 'reload')), findsNothing);
    expect(tester.widget(loginEntry), isA<FilledButton>());
    expect(service.productReads, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the account door keeps login register and recovery reachable', (
    tester,
  ) async {
    final service = AccountService();
    await openShop(tester, service.repository);
    await openAccountDoor(tester);

    for (final tab in ['login', 'register', 'forgotPassword']) {
      expect(find.byKey(ValueKey('auth-tab-$tab')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('auth-tab-forgotPassword')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-email')), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-emailCode')), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-confirmPassword')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('auth-tab-register')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-username')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('auth-tab-login')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-loginAccount')), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-emailCode')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'buyer Door reflows, restores only login credentials and waits for submit',
    (tester) async {
      final service = AccountService();
      await openShop(
        tester,
        service.repository,
        customerPrefill: Future.value((
          account: 'customer',
          password: 'fixture-only',
        )),
      );
      Finder key(String name) => find.byKey(ValueKey('auth-$name'));
      Rect bounds(String name) => tester.getRect(key(name));
      Future<void> press(String name) async {
        await tester.tap(key(name));
        await tester.pumpAndSettle();
      }

      void checkLogin() {
        expect(service.repository.user, isNull);
        expect(
          tester.widget<AlertDialog>(find.byType(AlertDialog)).title,
          isNull,
        );
        expect(
          tester.widget<TextField>(key('loginAccount')).controller!.text,
          'customer',
        );
        final secret = tester.widget<TextField>(key('password'));
        expect(secret.controller!.text, 'fixture-only');
        expect(secret.obscureText, isTrue);
      }

      await openAccountDoor(tester);
      checkLogin();
      expect(bounds('tab-login').right, lessThan(bounds('loginAccount').left));
      expect(
        bounds('tab-register').top,
        greaterThan(bounds('tab-login').bottom),
      );
      await tester.enterText(key('password'), 'edited');
      await press('tab-register');
      expect(
        tester.widget<TextField>(key('password')).controller!.text,
        isEmpty,
      );
      expect(
        bounds('password').right,
        lessThan(bounds('confirmPassword').left),
      );
      await press('tab-login');
      checkLogin();
      await press('tab-forgotPassword');
      expect(
        tester.widget<TextField>(key('password')).controller!.text,
        isEmpty,
      );
      await tester.enterText(key('email'), 'draft@example.test');
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(bounds('tab-register').top, bounds('tab-login').top);
      expect(
        bounds('tab-forgotPassword').bottom,
        lessThan(bounds('email').top),
      );
      expect(bounds('email').right, lessThan(bounds('send-code').left));
      expect(
        bounds('confirmPassword').top,
        greaterThan(bounds('password').bottom),
      );
      expect(find.text('draft@example.test'), findsOneWidget);
      await press('tab-login');
      checkLogin();
      await tester.tap(find.text(shopText('zh', 'cancel')).last);
      await tester.pumpAndSettle();
      await openAccountDoor(tester);
      checkLogin();
      final logins = service.requests.where(
        (r) => r.url.path.endsWith('/auth/login'),
      );
      expect(logins, isEmpty);
      await press('submit');
      expect(jsonDecode(logins.single.body), {
        'account': 'customer',
        'password': 'fixture-only',
      });
      expect(service.repository.user?['role'], 'customer');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guest personal navigation asks for login and cancel stays home',
    (tester) async {
      final service = AccountService();
      await openShop(tester, service.repository);
      tester.view.physicalSize = const Size(390, 900);
      await tester.pumpAndSettle();
      await tester.tap(find.text(shopText('zh', 'mine')).last);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byKey(const PageStorageKey('shop-profile')), findsNothing);
      await tester.tap(
        find.widgetWithText(TextButton, shopText('zh', 'cancel')),
      );
      await tester.pumpAndSettle();

      final router =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerDelegate!
              as ShopRouterDelegate;
      expect(router.currentConfiguration.page, 0);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ShopCarousel), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guest profile deep link hides private cards and cancels to home',
    (tester) async {
      final service = AccountService();
      await openShop(tester, service.repository, location: '/profile');

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byKey(const PageStorageKey('shop-profile')), findsNothing);
      expect(
        find.byKey(const ValueKey('profile-pending_payment')),
        findsNothing,
      );
      await tester.tap(
        find.widgetWithText(TextButton, shopText('zh', 'cancel')),
      );
      await tester.pumpAndSettle();

      final router =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerDelegate!
              as ShopRouterDelegate;
      expect(router.currentConfiguration.page, 0);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ShopCarousel), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('registration mismatch preserves the draft and visible error', (
    tester,
  ) async {
    final service = AccountService();
    await openShop(tester, service.repository);
    await openAccountDoor(tester);
    await tester.tap(find.byKey(const ValueKey('auth-tab-register')));
    await tester.pumpAndSettle();

    final draft = {
      'email': 'river@example.test',
      'emailCode': '123456',
      'username': 'river',
      'password': 'password-one',
      'confirmPassword': 'password-two',
    };
    for (final entry in draft.entries) {
      await tester.enterText(
        find.byKey(ValueKey('auth-${entry.key}')),
        entry.value,
      );
      if (entry.key == 'email') await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('auth-submit')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(shopText('zh', 'passwordMismatch')),
      findsOneWidget,
    );
    for (final entry in draft.entries) {
      expect(
        tester
            .widget<TextField>(find.byKey(ValueKey('auth-${entry.key}')))
            .controller!
            .text,
        entry.value,
      );
    }
    expect(
      service.requests.where((r) => r.url.path.endsWith('/auth/register')),
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 6));
    expect(
      find.textContaining(shopText('zh', 'passwordMismatch')),
      findsOneWidget,
    );
  });

  testWidgets(
    'registration and reset require valid email, retain drafts at breakpoints and separate purpose',
    (tester) async {
      final service = AccountService();
      await openShop(tester, service.repository);
      await openAccountDoor(tester);
      await tester.tap(find.byKey(const ValueKey('auth-tab-register')));
      await tester.pumpAndSettle();

      final code = find.byKey(const ValueKey('auth-emailCode'));
      final address = find.byKey(const ValueKey('auth-email'));
      final send = find.byKey(const ValueKey('auth-send-code'));
      bool enabled() => tester.widget<OutlinedButton>(send).onPressed != null;
      expect(code, findsOneWidget);
      expect(enabled(), isFalse);
      for (final invalid in [
        'a@b',
        '@test.com',
        'a b@site.org',
        'a..b@example.org',
        'a@host-.org',
        'a@a..com',
      ]) {
        await tester.enterText(address, invalid);
        await tester.pump();
        expect(enabled(), isFalse);
      }
      await tester.enterText(address, 'river@example.test');
      await tester.pumpAndSettle();
      for (final size in [
        const Size(1440, 1100),
        const Size(350, 780),
        const Size(1440, 1100),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(enabled(), isTrue);
        expect(
          tester.getTopLeft(send).dx,
          greaterThan(tester.getTopRight(address).dx),
        );
        expect(
          tester.getTopLeft(send).dy,
          closeTo(tester.getTopLeft(address).dy, 2),
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(enabled(), isFalse);
      for (final tab in ['forgotPassword', 'register']) {
        await tester.tap(find.byKey(ValueKey('auth-tab-$tab')));
        await tester.pumpAndSettle();
        expect(enabled(), isTrue);
      }
      await tester.enterText(code, '123456');
      await tester.enterText(address, '');
      await tester.pumpAndSettle();
      expect(enabled(), isFalse);
      expect(tester.widget<TextField>(code).controller!.text, isEmpty);
      await tester.enterText(address, 'river@example.test');
      await tester.enterText(code, '123456');
      for (final entry in {
        'username': 'river-user',
        'password': 'password-one',
        'confirmPassword': 'password-one',
      }.entries) {
        await tester.enterText(
          find.byKey(ValueKey('auth-${entry.key}')),
          entry.value,
        );
      }
      await tester.tap(find.byKey(const ValueKey('auth-submit')));
      await tester.pumpAndSettle();
      final registration = service.requests.singleWhere(
        (r) => r.url.path.endsWith('/auth/register'),
      );
      expect(jsonDecode(registration.body), {
        'email': 'river@example.test',
        'code': '123456',
        'username': 'river-user',
        'password': 'password-one',
        'confirm_password': 'password-one',
      });
      final login = service.requests.singleWhere(
        (r) => r.url.path.endsWith('/auth/login'),
      );
      expect(jsonDecode(login.body)['account'], 'river-user');
      expect(service.repository.user?['username'], 'river-user');
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  for (final debug in [false, true]) {
    testWidgets('registration applies the server debug policy ($debug)', (
      tester,
    ) async {
      final service = AccountService(
        configuration: (_) async =>
            response({'demo_mode': false, 'debug_mode': debug}),
      );
      await openShop(tester, service.repository);
      await openAccountDoor(tester);
      await tester.tap(find.byKey(const ValueKey('auth-tab-register')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('auth-email')),
        'user@example.test',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-emailCode')),
        '123456',
      );
      final minimum = debug ? 4 : 8;
      final rules = shopText(
        'zh',
        'passwordRules',
      ).replaceAll('{min}', '$minimum');
      expect(find.text(rules), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('auth-username')),
        'river-user',
      );
      Future<void> attempt(String value) async {
        await tester.enterText(
          find.byKey(const ValueKey('auth-password')),
          value,
        );
        await tester.enterText(
          find.byKey(const ValueKey('auth-confirmPassword')),
          value,
        );
        await tester.tap(find.byKey(const ValueKey('auth-submit')));
        await tester.pumpAndSettle();
      }

      await attempt(debug ? '字😊a' : '字😊ab');
      expect(
        service.requests.where((r) => r.url.path.endsWith('/auth/register')),
        isEmpty,
      );
      expect(find.text(rules), findsNWidgets(2));
      final password = debug ? '字😊ab' : 'password';
      await attempt(password);
      final registration = service.requests.singleWhere(
        (r) => r.url.path.endsWith('/auth/register'),
      );
      expect(jsonDecode(registration.body)['password'], password);
    });
  }

  testWidgets('legacy verification flag cannot bypass verified registration', (
    tester,
  ) async {
    final service = AccountService(
      configuration: (_) async => response({
        'demo_mode': false,
        'registration_email_verification_required': false,
      }),
    );
    await openShop(tester, service.repository);
    await openAccountDoor(tester);
    await tester.tap(find.byKey(const ValueKey('auth-tab-register')));
    await tester.pumpAndSettle();
    for (final entry in {
      'email': 'river@example.test',
      'username': 'river-user',
      'password': 'password-one',
      'confirmPassword': 'password-one',
    }.entries) {
      await tester.enterText(
        find.byKey(ValueKey('auth-${entry.key}')),
        entry.value,
      );
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-emailCode')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('auth-submit')));
    await tester.pumpAndSettle();
    expect(
      service.requests.where((r) => r.url.path.endsWith('/auth/register')),
      isEmpty,
    );
    expect(service.repository.user, isNull);
  });

  for (final location in ['/workbench', '/products', '/orders', '/banners']) {
    testWidgets(
      'formal admin deep link $location stays behind the account gate',
      (tester) async {
        final service = AccountService();
        await openShop(
          tester,
          service.repository,
          admin: true,
          location: location,
        );

        expect(service.repository.user, isNull);
        expect(find.text(shopText('zh', 'adminSignIn')), findsOneWidget);
        expect(find.byType(TabBar), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text(shopText('zh', 'newProduct')), findsNothing);
        expect(find.byType(ShopCarousel), findsNothing);
        expect(
          service.requests.where((r) => r.url.path.endsWith('/auth/login')),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'explicit Demo admin opens the workspace with its sample account',
    (tester) async {
      final service = AccountService(demo: true);
      await openShop(tester, service.repository, admin: true);

      expect(service.repository.admin, isTrue);
      expect(find.text(shopText('zh', 'adminSignIn')), findsNothing);
      expect(find.text(shopText('zh', 'wbShortcuts')), findsOneWidget);
      expect(loginEntry, findsNothing);
      final logins = service.requests
          .where((r) => r.url.path.endsWith('/auth/login'))
          .toList();
      expect(logins, hasLength(1));
      expect(jsonDecode(logins.single.body), {
        'account': 'admin',
        'password': '1234',
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'late Demo discovery still opens admin after an earlier config is superseded',
    (tester) async {
      final first = Completer<http.Response>();
      final second = Completer<http.Response>();
      final service = AccountService(
        configuration: (read) async {
          if (read == 1) return first.future;
          if (read == 2) return second.future;
          return response({'demo_mode': true, 'payment_mode': 'mock'});
        },
      );
      await openShop(tester, service.repository, admin: true, settle: false);
      await tester.pump();
      expect(service.configurationReads, 2);
      expect(find.text(shopText('zh', 'newProduct')), findsNothing);

      // A newer pending request invalidates the workspace's early Demo result.
      first.complete(response({'demo_mode': true, 'payment_mode': 'mock'}));
      await tester.pump();
      expect(service.repository.user, isNull);
      expect(service.repository.demoMode, isFalse);
      expect(find.text(shopText('zh', 'adminSignIn')), findsOneWidget);
      expect(find.text(shopText('zh', 'newProduct')), findsNothing);

      second.complete(response({'demo_mode': true, 'payment_mode': 'mock'}));
      await tester.pumpAndSettle();
      expect(service.repository.demoMode, isTrue);
      expect(service.repository.admin, isTrue);
      expect(find.text(shopText('zh', 'adminSignIn')), findsNothing);
      expect(find.text(shopText('zh', 'wbShortcuts')), findsOneWidget);
      expect(loginEntry, findsNothing);
      expect(
        service.requests.where((r) => r.url.path.endsWith('/auth/login')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final demo in [false, true]) {
    testWidgets(
      'connection settings are ${demo ? 'visible in Demo' : 'hidden in formal mode'}',
      (tester) async {
        final service = AccountService(demo: demo);
        await openShop(tester, service.repository);
        await tester.tap(find.byTooltip(shopText('zh', 'settings')));
        await tester.pumpAndSettle();

        expect(find.text(shopText('zh', 'language')), findsOneWidget);
        expect(find.text(shopText('zh', 'theme')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(TextButton, shopText('zh', 'login')),
          ),
          findsNothing,
        );
        expect(find.text(shopText('zh', 'switchAccount')), findsNothing);
        expect(
          find.text(shopText('zh', 'api')),
          demo ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(shopText('zh', 'timeout')),
          demo ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('successful login replaces entry and refreshes current data', (
    tester,
  ) async {
    final service = AccountService();
    await openShop(tester, service.repository);
    final readsBefore = service.productReads;
    await openAccountDoor(tester);
    await tester.enterText(
      find.byKey(const ValueKey('auth-loginAccount')),
      'river@example.test',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auth-password')),
      'password-one',
    );
    await tester.tap(find.byKey(const ValueKey('auth-submit')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(loginEntry, findsNothing);
    expect(find.text('river-user'), findsWidgets);
    expect(find.byType(ClipOval), findsWidgets);
    expect(find.text(shopText('zh', 'myOrders')), findsOneWidget);
    expect(service.productReads, greaterThan(readsBefore));
    if (kIsWeb) {
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('river-user'),
        ),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'home carousel advances automatically with dots inside lower right',
    (tester) async {
      final service = AccountService();
      await openShop(tester, service.repository);
      final pages = find.byKey(const ValueKey('shop-banner-pages'));
      final first = find.byKey(const ValueKey('carousel-indicator-0'));
      final second = find.byKey(const ValueKey('carousel-indicator-1'));

      IconData? indicator(Finder finder) => tester
          .widget<Icon>(
            find.descendant(of: finder, matching: find.byType(Icon)),
          )
          .icon;
      expect(indicator(first), Icons.circle);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 450));
      expect(indicator(second), Icons.circle);
      expect(indicator(first), Icons.radio_button_unchecked);

      final banner = tester.getRect(pages);
      final dots = tester
          .getRect(first)
          .expandToInclude(tester.getRect(second));
      expect(banner.contains(dots.topLeft), isTrue);
      expect(banner.contains(dots.bottomRight), isTrue);
      expect(dots.center.dx, greaterThan(banner.center.dx));
      expect(dots.center.dy, greaterThan(banner.center.dy));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('mouse can drag banners and autoplay resumes after leaving', (
    tester,
  ) async {
    final service = AccountService();
    await openShop(tester, service.repository);
    final pages = find.byKey(const ValueKey('shop-banner-pages'));
    final bounds = tester.getRect(pages);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final start = Offset(bounds.left + bounds.width * .8, bounds.center.dy);
    await mouse.addPointer(location: start);
    await tester.pump();
    await mouse.down(start);
    await mouse.moveTo(
      Offset(bounds.left + bounds.width * .15, bounds.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await mouse.up();
    await tester.pumpAndSettle();

    IconData? indicator(int index) => tester
        .widget<Icon>(
          find.descendant(
            of: find.byKey(ValueKey('carousel-indicator-$index')),
            matching: find.byType(Icon),
          ),
        )
        .icon;
    expect(indicator(1), Icons.circle);
    await mouse.moveTo(const Offset(5, 5));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 450));
    expect(indicator(2), Icons.circle);
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  });
}
