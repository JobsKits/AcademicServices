import 'package:flutter/widgets.dart';

import 'package:zhixu/Data/debug_tls_stub.dart'
    if (dart.library.io) 'package:zhixu/Data/debug_tls_io.dart';
import 'package:zhixu/Shop/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configureDebugTls();
  runApp(const ShopApp(adminMode: true));
}
