import 'package:flutter/widgets.dart';

import 'Shop/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ShopApp(adminMode: true, initialLocation: '/orders'));
}
