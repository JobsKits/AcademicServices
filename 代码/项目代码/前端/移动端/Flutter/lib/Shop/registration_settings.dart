import 'package:flutter/material.dart';

import 'repository.dart';

class ShopRegistrationSettingsDialog extends StatefulWidget {
  const ShopRegistrationSettingsDialog({
    super.key,
    required this.repository,
    required this.t,
  });

  final ShopRepository repository;
  final String Function(String) t;

  @override
  State<ShopRegistrationSettingsDialog> createState() =>
      _ShopRegistrationSettingsDialogState();
}

class _ShopRegistrationSettingsDialogState
    extends State<ShopRegistrationSettingsDialog> {
  bool? _required;
  bool? _original;
  String? _delivery;
  String? _error;
  bool _loading = true;
  bool _saving = false;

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
      if (required is! bool) throw const FormatException();
      if (!mounted) return;
      setState(() {
        _required = required;
        _original = required;
        _delivery = settings['email_delivery'] as String?;
      });
    } catch (_) {
      if (mounted) setState(() => _error = widget.t('registrationLoadFailed'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final required = _required;
    if (required == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.setRegistrationEmailVerification(required);
      if (mounted) {
        setState(() {
          _original = required;
          _saving = false;
        });
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = widget.t('registrationSaveFailed');
        });
      }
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
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(t('registrationSettings')),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (_required case final required?) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('requireEmailVerification')),
                  value: required,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _required = value),
                ),
                Text(deliveryText),
              ],
              if (_error case final error?) ...[
                const SizedBox(height: 8),
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                if (_required == null && !_loading)
                  TextButton(onPressed: _load, child: Text(t('retry'))),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: _loading || _saving || _required == _original
                ? null
                : _save,
            child: Text(t('save')),
          ),
        ],
      ),
    );
  }
}
