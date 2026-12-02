import 'package:flutter/widgets.dart';

import 'Data/debug_tls_stub.dart' if (dart.library.io) 'Data/debug_tls_io.dart';
import 'Shop/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configureDebugTls();
  runApp(const ShopApp(adminMode: true, initialLocation: '/orders'));
}
