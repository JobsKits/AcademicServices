import 'dart:convert';
import 'dart:js_interop';

import 'package:http/http.dart' as http;

@JS('history')
external _BrowserHistory get _history;

extension type _BrowserHistory(JSObject _) implements JSObject {
  external void replaceState(JSAny? state, String title, String url);
}

Future<({String account, String password})?> readDeploymentAdminPrefill() async {
  final address = Uri.base;
  const prefix = 'academic-admin=';
  if (address.scheme != 'https' ||
      address.path != '/admin/' ||
      !address.fragment.startsWith(prefix)) {
    return null;
  }
  final ticket = address.fragment.substring(prefix.length);
  _history.replaceState(null, '', address.removeFragment().toString());
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(ticket)) return null;
  try {
    final response = await http
        .post(
          address.resolve('/api/v1/deployment/admin-prefill'),
          headers: {'Authorization': 'Bearer $ticket'},
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) return null;
    final payload = jsonDecode(response.body);
    if (payload case {
      'account': 'admin',
      'password': final String password,
    } when password.isNotEmpty) {
      return (account: 'admin', password: password);
    }
  } on Exception {
    // The ordinary login form is still available if the prefill expired.
  }
  return null;
}
