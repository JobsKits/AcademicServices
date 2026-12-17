import 'package:flutter/material.dart';

import 'repository.dart';

class ShopRegistrationSettingsPanel extends StatefulWidget {
  const ShopRegistrationSettingsPanel({
    super.key,
    required this.repository,
    required this.t,
  });

  final ShopRepository repository;
  final String Function(String) t;

  @override
  State<ShopRegistrationSettingsPanel> createState() =>
      _ShopRegistrationSettingsPanelState();
}

class _ShopRegistrationSettingsPanelState
    extends State<ShopRegistrationSettingsPanel> {
  String? _delivery;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = await widget.repository.registrationSettings();
      final required = settings['registration_email_verification_required'];
      if (required != true) throw const FormatException();
      if (!mounted) return;
      setState(() {
        _delivery = settings['email_delivery'] as String?;
      });
    } catch (_) {
      if (mounted) setState(() => _error = widget.t('registrationLoadFailed'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final deliveryText = switch (_delivery) {
      'smtp' => t('registrationMailConfigured'),
      'demo' => t('registrationMailDemo'),
      _ => t('registrationMailUnavailable'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('registrationSettings'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(t('requireEmailVerification')),
          subtitle: _loading || _error != null ? null : Text(deliveryText),
        ),
        if (_error case final error?) ...[
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(onPressed: _load, child: Text(t('retry'))),
        ],
      ],
    );
  }
}
