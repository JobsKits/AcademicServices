import 'package:flutter/widgets.dart';

import 'package:zhixu/Data/debug_tls_stub.dart'
    if (dart.library.io) 'package:zhixu/Data/debug_tls_io.dart';
import 'package:zhixu/Shop/app.dart';
import 'package:zhixu/Shop/deployment_admin_prefill_stub.dart'
    if (dart.library.js_interop) 'package:zhixu/Shop/deployment_admin_prefill_web.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configureDebugTls();
  runApp(ShopApp(adminMode: true, adminPrefill: readDeploymentAdminPrefill()));
}
