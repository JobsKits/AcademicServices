import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/navigation.dart';
import 'package:zhixu/Shop/repository.dart';
import 'package:zhixu/Shop/strings.dart';

ShopRepository _offline() => ShopRepository(
  baseUrl: 'https://example.test/api/v1',
  demoMode: true,
  client: MockClient((_) async => throw Exception('offline')),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'responsive product editor retains its draft and orders fill the available space',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1360, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repo = _offline();
      await repo.login('admin', '1234', asAdmin: true);
      await tester.pumpWidget(
        ShopApp(adminMode: true, repository: repo, initialLocation: '/products'),
      );
      await tester.pumpAndSettle();
      Future<void> press(Finder item) async {
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      Finder name(String key) => find.text(shopText('zh', key));
      final create = name('newProduct');
      expect(tester.getCenter(create).dx, greaterThan(1150));
      expect(find.byIcon(Icons.school_outlined), findsWidgets);
      await press(name('journal'));
      expect(find.byIcon(Icons.menu_book_rounded), findsWidgets);
      await press(name('editing'));
      expect(find.byIcon(Icons.translate_rounded), findsWidgets);
      await press(create);
      final title = find.byKey(const ValueKey('product-field-name'));
      final other = name('sections');
      expect(
        tester.getTopLeft(other).dx,
        greaterThan(tester.getTopRight(title).dx),
      );
      await tester.enterText(title, 'Paper draft');
      for (final size in [const Size(340, 700), const Size(1360, 900)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.text('Paper draft'), findsOneWidget);
        if (size.width < 600) {
          expect(
            tester.getTopLeft(other).dy,
            greaterThan(tester.getBottomLeft(title).dy),
          );
        }
        expect(tester.takeException(), isNull);
      }
      await press(name('cancel').last);
      await press(find.widgetWithText(ListTile, shopText('zh', 'orders')));
      expect(
        find.byKey(const ValueKey('order-tab-paid_users')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('order-filter-all')), findsNothing);
      await press(find.byKey(const ValueKey('admin-order-filters')));
      Rect filter(String key) =>
          tester.getRect(find.byKey(ValueKey('order-filter-$key')));
      expect(filter('all').top, filter('cancelled').top);
      expect(filter('cancelled').right, greaterThan(1300));
      expect(filter('all').width, closeTo(filter('cancelled').width, 1));
      expect(tester.getCenter(name('emptyOrders')).dy, greaterThan(450));
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(filter('cancelled').top, greaterThan(filter('all').bottom));
      await press(name('cancelled'));
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, shopText('zh', 'cancelled')),
            )
            .selected,
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      repo.dispose();
    },
  );

  testWidgets('wide admin uses the workspace and category covers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2160, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _offline();
    await repo.login('admin', '1234', asAdmin: true);
    await tester.pumpWidget(
      ShopApp(adminMode: true, repository: repo, initialLocation: '/products'),
    );
    await tester.pumpAndSettle();
    final products = find.widgetWithText(ListTile, '商品');
    expect(
      tester.widget<ListTile>(products).titleTextStyle!.fontSize,
      greaterThanOrEqualTo(20),
    );
    expect(find.text('首页轮播'), findsNothing);
    expect(tester.getTopRight(find.text('新增商品')).dx, greaterThan(2060));
    for (final key in shopCategories) {
      final icon = find.byKey(ValueKey('category-icon-$key'));
      expect(icon, findsOneWidget);
      expect(
        tester.getCenter(icon).dx,
        lessThan(tester.getCenter(find.text(shopText('zh', key))).dx),
      );
    }
    await tester.tap(find.widgetWithText(ListTile, '设置'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('admin-settings-page'))).width,
      greaterThan(1800),
    );
    await tester.enterText(
      find.byKey(const ValueKey('profile-username')),
      'unsubmitted',
    );
    await tester.tap(find.text('首页轮播'));
    await tester.pumpAndSettle();
    expect(find.text('新增轮播'), findsOneWidget);
    expect(find.text('unsubmitted'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
  });

  test('only admin routes accept settings and inbox deep links', () {
    for (final entry in {'messages': 3, 'settings': 4}.entries) {
      final uri = Uri.parse('/${entry.key}');
      final location = ShopLocation.parse(uri, admin: true);
      expect(location.page, entry.value);
      expect(location.uri(admin: true), uri);
      expect(ShopLocation.parse(uri).page, 0);
    }
  });

  testWidgets(
    'admin password resets visibility and restores the original prefill across tabs and reopening',
    (tester) async {
      final repo = _offline();
      await tester.pumpWidget(
        ShopApp(
          adminMode: true,
          repository: repo,
          adminPrefill: Future.value((account: 'admin', password: '1234')),
        ),
      );
      await tester.pumpAndSettle();
      Finder key(String name) => find.byKey(ValueKey(name));
      EditableText secret() =>
          tester.widgetList<EditableText>(find.byType(EditableText)).last;
      Future<void> press(String name) async {
        await tester.tap(key(name));
        await tester.pumpAndSettle();
      }

      void restored() {
        expect(
          tester
              .widgetList<EditableText>(find.byType(EditableText))
              .map((field) => field.controller.text),
          ['admin', '1234'],
        );
        expect(secret().obscureText, isTrue);
        expect(repo.admin, isFalse);
      }

      restored();
      await press('auth-visibility-password');
      expect(secret().obscureText, isFalse);
      await press('auth-clear-password');
      expect(secret().controller.text, isEmpty);
      expect(key('auth-clear-password'), findsNothing);
      expect(key('auth-visibility-password'), findsNothing);
      await tester.enterText(key('auth-password'), 'test-only');
      await tester.pumpAndSettle();
      expect(secret().obscureText, isTrue);
      for (final other in ['register', 'forgotPassword']) {
        await press('auth-visibility-password');
        await press('auth-tab-$other');
        expect(find.text('1234'), findsNothing);
        await press('auth-tab-login');
        restored();
      }
      await tester.tap(find.text(shopText('zh', 'cancel')).last);
      await tester.pumpAndSettle();
      await press('shop-login-entry');
      restored();
      await press('auth-submit');
      expect(repo.admin, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
      await tester.pumpWidget(const SizedBox());
      repo.dispose();
    },
  );

  testWidgets(
    'admin sidebar and gear share one settings page with separate preference menus',
    (tester) async {
      tester.view.physicalSize = const Size(1320, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _offline();
      await repo.login('admin', '1234', asAdmin: true);
      await tester.pumpWidget(ShopApp(adminMode: true, repository: repo));
      await tester.pumpAndSettle();
      Future<void> click(Finder item) async {
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      Finder tool(String key, [String lang = 'zh']) =>
          find.byTooltip(shopText(lang, key));
      Finder tile(String key) =>
          find.widgetWithText(ListTile, shopText('zh', key));
      final settings = find.byKey(const ValueKey('admin-settings-page'));
      await click(tile('settings'));
      expect(settings, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(tile('messages'), findsOneWidget);
      expect(tile('customerMessages'), findsNothing);
      expect(find.text('首页轮播'), findsOneWidget);
      await click(tile('products'));
      expect(settings, findsNothing);
      await click(tool('settings'));
      expect(settings, findsOneWidget);
      expect(tool('theme'), findsOneWidget);
      expect(tool('language'), findsOneWidget);
      expect(tool('settings'), findsNothing);
      expect(find.text(shopText('zh', 'logout')), findsNothing);
      final account = find.byKey(const ValueKey('admin-account-menu'));
      expect(account, findsOneWidget);
      await click(account);
      expect(find.text(shopText('zh', 'switchAccount')), findsOneWidget);
      expect(find.text(shopText('zh', 'logout')), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await click(tile('products'));
      await click(tool('theme'));
      await click(find.text(shopText('zh', 'dark')).last);
      await click(tool('language'));
      await click(find.text('English').last);
      expect(tool('theme', 'en'), findsOneWidget);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('shop-language'), 'en');
      expect(prefs.getString('shop-theme'), 'dark');
      await click(tool('settings', 'en'));
      tester.view.physicalSize = const Size(350, 740);
      await tester.pumpAndSettle();
      expect(settings, findsOneWidget);
      expect(tester.takeException(), isNull);
      await click(account);
      await click(find.text(shopText('en', 'logout')));
      expect(repo.user, isNull);
      expect(account, findsNothing);
      await tester.pumpWidget(const SizedBox());
      repo.dispose();
    },
  );
}
