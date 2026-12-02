import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

void configureDebugTls() {
  const pem = String.fromEnvironment('DEBUG_CA_PEM');
  if (kDebugMode && Platform.isAndroid && pem.isNotEmpty) {
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      utf8.encode(pem),
    );
  }
}
