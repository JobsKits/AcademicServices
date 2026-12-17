import 'dart:convert';
import 'dart:js_interop';

import 'package:http/http.dart' as http;

import '../Ui/app.dart' show defaultApiUrl;

@JS('document.querySelector')
external _PageTicket? _queryTicket(String selector);

extension type _PageTicket(JSObject _) implements JSObject {
  external String get content;
  external void remove();
}

@JS('history')
external _BrowserHistory get _history;

extension type _BrowserHistory(JSObject _) implements JSObject {
  external void replaceState(JSAny? state, String title, String url);
}

Future<({String account, String password})?> readDeploymentAdminPrefill() =>
    _readPrefill('/admin/', 'admin');

Future<({String account, String password})?> readDeploymentCustomerPrefill() =>
    _readPrefill('/client/', 'customer');

Future<({String account, String password})?> _readPrefill(
  String path,
  String account,
) async {
  final address = Uri.base;
  final prefix = 'academic-$account=';
  if (address.scheme != 'https' || address.path != path) return null;
  // 运行菜单的票据优先。页面票据独立于路由，刷新时保留当前业务页。
  final marker = _queryTicket('meta[name="academic-$account-prefill"]');
  final fromMenu = address.fragment.startsWith(prefix);
  final ticket = fromMenu
      ? address.fragment.substring(prefix.length)
      : marker?.content;
  marker?.remove();
  if (fromMenu) {
    _history.replaceState(null, '', address.removeFragment().toString());
  }
  if (ticket == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(ticket)) {
    return null;
  }
  try {
    if (defaultApiUrl() != '${address.origin}/api/v1') return null;
    final response = await http
        .post(
          address.resolve('/api/v1/deployment/$account-prefill'),
          headers: {'Authorization': 'Bearer $ticket'},
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) return null;
    final payload = jsonDecode(response.body);
    if (payload
        case {'account': final String owner, 'password': final String password}
        when owner == account && password.isNotEmpty) {
      return (account: account, password: password);
    }
  } on Exception {
    // The ordinary login form is still available if the prefill expired.
  }
  return null;
}
