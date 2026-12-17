import 'package:flutter/widgets.dart';

import 'Data/debug_tls_stub.dart' if (dart.library.io) 'Data/debug_tls_io.dart';
import 'Shop/app.dart';
import 'Shop/deployment_admin_prefill_stub.dart'
    if (dart.library.js_interop) 'Shop/deployment_admin_prefill_web.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configureDebugTls();
  runApp(ShopApp(customerPrefill: readDeploymentCustomerPrefill()));
}
