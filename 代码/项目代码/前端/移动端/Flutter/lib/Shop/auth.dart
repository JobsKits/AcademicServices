import 'dart:async';

import 'package:flutter/material.dart';

import '../Data/repository.dart' show ApiFailure;
import '../Ui/demo_login_credentials.dart';
import 'repository.dart';

/// All account entry points share one dialog, preserving input on failure.
class ShopAuthDialog extends StatefulWidget {
  const ShopAuthDialog({
    super.key,
    required this.repo,
    required this.t,
    this.admin = false,
    this.initialMode = 'login',
    this.prefill,
  });
  final ShopRepository repo;
  final String Function(String) t;
  final bool admin;
  final String initialMode;
  final ({String account, String password})? prefill;
  @override
  State<ShopAuthDialog> createState() => _ShopAuthDialogState();
}

class _ShopAuthDialogState extends State<ShopAuthDialog> {
  late String mode = widget.initialMode;
  final account = TextEditingController(),
      email = TextEditingController(),
      username = TextEditingController(),
      code = TextEditingController(),
      password = TextEditingController(),
      confirm = TextEditingController();
  bool sending = false, requesting = false;
  final _visible = <String>{};

  void _restoreLogin() {
    final credentials = widget.prefill;
    if (credentials == null ||
        mode != 'login' ||
        credentials.account != (widget.admin ? 'admin' : 'customer')) {
      return;
    }
    account.text = credentials.account;
    password.text = credentials.password;
  }

  int cooldown = 0;
  Timer? timer;
  String? error, notice;
  String t(String key) => widget.t(key);
  String get _passwordRules =>
      t('passwordRules')
          .replaceAll('{min}', '${widget.repo.accountPasswordMinimum}');
  @override
  void initState() {
    super.initState();
    _restoreLogin();
    widget.repo.addListener(_configurationChanged);
  }

  void _configurationChanged() => setState(() {});

  @override
  void dispose() {
    widget.repo.removeListener(_configurationChanged);
    timer?.cancel();
    for (final field in [account, email, username, code, password, confirm]) {
      field.dispose();
    }
    super.dispose();
  }

  Widget field(
    String key,
    TextEditingController controller, {
    bool secret = false,
    bool mail = false,
  }) => Semantics(
    label: t(key),
    child: TextField(
      key: ValueKey('auth-$key'),
      controller: controller,
      obscureText: secret && !_visible.contains(key),
      autocorrect: false,
      enableSuggestions: !secret,
      keyboardType: mail ? TextInputType.emailAddress : TextInputType.text,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        suffixIcon: !secret || controller.text.isEmpty
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('auth-clear-$key'),
                    tooltip: t('clearPassword'),
                    icon: const Icon(Icons.cancel_outlined, size: 20),
                    onPressed: sending
                        ? null
                        : () {
                            controller.clear();
                            setState(() => _visible.remove(key));
                          },
                  ),
                  IconButton(
                    key: ValueKey('auth-visibility-$key'),
                    tooltip: t(
                      _visible.contains(key) ? 'hidePassword' : 'showPassword',
                    ),
                    icon: Icon(
                      _visible.contains(key)
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 21,
                    ),
                    onPressed: () => setState(() {
                      if (!_visible.add(key)) _visible.remove(key);
                    }),
                  ),
                ],
              ),
      ),
      onChanged: secret
          ? (value) => setState(() {
              if (value.isEmpty) _visible.remove(key);
            })
          : mail
          ? (_) => setState(() {
              code.clear();
              timer?.cancel();
              cooldown = 0;
              error = null;
              notice = null;
            })
          : null,
      onSubmitted: (_) {
        if (!sending && mode == 'login') unawaited(submit());
      },
    ),
  );

  Future<void> sendCode() async {
    final address = email.text.trim();
    if (requesting || cooldown > 0 || !isValidShopEmail(address)) {
      return;
    }
    setState(() {
      requesting = true;
      error = null;
      notice = null;
    });
    try {
      final result = await widget.repo.requestEmailCode(
        address,
        purpose: mode == 'register' ? 'register' : 'reset_password',
      );
      if (!mounted || address != email.text.trim()) return;
      setState(() {
        notice = result['demo_code'] is String
            ? '${t('demoEmailCode')}: ${result['demo_code']}'
            : t('codeSent');
        cooldown = 60;
      });
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 1), (tick) {
        if (!mounted) {
          tick.cancel();
          return;
        }
        setState(() => cooldown--);
        if (cooldown <= 0) tick.cancel();
      });
    } catch (e) {
      if (mounted && address == email.text.trim()) {
        setState(() {
          error = t(
            e is ApiFailure && e.code == 'email_unavailable'
                ? 'email_unavailable'
                : e.toString(),
          );
        });
      }
    } finally {
      if (mounted) setState(() => requesting = false);
    }
  }

  Future<void> submit() async {
    if (sending) return;
    setState(() {
      sending = true;
      error = null;
      notice = null;
    });
    try {
      if (mode == 'login') {
        if (account.text.trim().isEmpty || password.text.isEmpty) {
          throw Exception(t('required'));
        }
        await widget.repo.login(
          account.text.trim(),
          password.text,
          asAdmin: widget.admin,
        );
      } else {
        widget.repo.validateAccountPassword(password.text, confirm.text);
        if (!isValidShopEmail(email.text)) throw ApiFailure('invalidEmail');
        if (code.text.trim().isEmpty) {
          throw ApiFailure('required');
        }
        if (mode == 'register') {
          await widget.repo.register(
            email: email.text.trim(),
            code: code.text.trim(),
            username: username.text.trim(),
            password: password.text,
            confirmPassword: confirm.text,
          );
        } else {
          await widget.repo.resetPassword(
            email: email.text.trim(),
            code: code.text.trim(),
            password: password.text,
            confirmPassword: confirm.text,
          );
          if (!mounted) return;
          setState(() {
            mode = 'login';
            _visible.clear();
            account.text = email.text.trim();
            password.clear();
            confirm.clear();
            notice = t('passwordReset');
          });
          return;
        }
      }
      if (mounted && widget.repo.user != null) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = switch (e) {
            ApiFailure(code: 'jobsim_password_change_required') => t(
              'jobsim_password_change_required',
            ),
            ApiFailure(message: 'passwordRules') => _passwordRules,
            _ => t(e.toString()),
          };
        });
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void _changeMode(String next) {
    if (next == mode || sending || requesting) return;
    setState(() {
      timer?.cancel();
      cooldown = 0;
      mode = next;
      _visible.clear();
      error = null;
      notice = null;
      code.clear();
      password.clear();
      confirm.clear();
      _restoreLogin();
    });
  }

  Widget _tabs(bool wide) {
    final colors = Theme.of(context).colorScheme;
    final tabs = <Widget>[];
    for (final (tab, icon) in const [
      ('login', Icons.login_rounded),
      ('register', Icons.person_add_alt_outlined),
      ('forgotPassword', Icons.key_outlined),
    ]) {
      final selected = tab == mode;
      final label = Text(
        t(tab),
        textAlign: wide ? TextAlign.start : TextAlign.center,
      );
      final button = Semantics(
        selected: selected,
        child: TextButton(
          key: ValueKey('auth-tab-$tab'),
          onPressed: sending || requesting ? null : () => _changeMode(tab),
          style: TextButton.styleFrom(
            alignment: wide
                ? AlignmentDirectional.centerStart
                : Alignment.center,
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 12 : 4,
              vertical: 10,
            ),
            foregroundColor: selected
                ? colors.primary
                : colors.onSurfaceVariant,
            backgroundColor: selected
                ? (wide
                      ? colors.secondaryContainer
                      : colors.surfaceContainerLowest)
                : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          child: wide
              ? Row(
                  children: [
                    Icon(icon, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: label),
                  ],
                )
              : label,
        ),
      );
      if (tabs.isNotEmpty) {
        tabs.add(SizedBox(width: wide ? 0 : 4, height: wide ? 6 : 0));
      }
      tabs.add(
        wide
            ? button
            : Expanded(flex: tab == 'forgotPassword' ? 4 : 3, child: button),
      );
    }
    return Container(
      width: wide ? 180 : null,
      margin: wide ? null : const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: wide
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 24)
          : const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow.withValues(alpha: wide ? .48 : .76),
        border: wide
            ? BorderDirectional(end: BorderSide(color: colors.outlineVariant))
            : null,
        borderRadius: wide ? null : BorderRadius.circular(12),
      ),
      child: wide
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: tabs,
            )
          : Row(children: tabs),
    );
  }

  Widget _labelled(String key, Widget input) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(
        child: Text(t(key), style: Theme.of(context).textTheme.labelLarge),
      ),
      const SizedBox(height: 6),
      input,
    ],
  );

  Widget _form(bool wide) {
    final theme = Theme.of(context);
    final secret = _labelled(
      'password',
      field('password', password, secret: true),
    );
    final confirmation = _labelled(
      'confirmPassword',
      field('confirmPassword', confirm, secret: true),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 32 : 16,
        vertical: wide ? 26 : 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          if (mode == 'login') ...[
            _labelled('loginAccount', field('loginAccount', account)),
            secret,
            if (widget.prefill == null &&
                widget.repo.demoCredentials.isNotEmpty)
              DemoLoginCredentials(
                credentials: widget.repo.demoCredentials,
                hint: t('demoConfiguredHint'),
                customerLabel: t('demoCustomer'),
                adminLabel: t('merchant'),
                accountLabel: t('account'),
                passwordLabel: t('password'),
                copyLabel: t('copy'),
                copiedLabel: t('copied'),
                copyFailedLabel: t('copyFailed'),
              ),
          ] else ...[
            _labelled(
              'email',
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: field('email', email, mail: true)),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: wide ? 148 : 104,
                    height: 48,
                    child: OutlinedButton(
                      key: const ValueKey('auth-send-code'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed:
                          requesting ||
                              sending ||
                              cooldown > 0 ||
                              !isValidShopEmail(email.text)
                          ? null
                          : sendCode,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          cooldown > 0
                              ? '${t('sendCode')} ($cooldown)'
                              : t('sendCode'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _labelled('emailCode', field('emailCode', code)),
            if (mode == 'register')
              _labelled('username', field('username', username)),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(child: secret),
                  Expanded(child: confirmation),
                ],
              )
            else ...[
              secret,
              confirmation,
            ],
            Text(
              _passwordRules,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide =
        MediaQuery.sizeOf(context).width > 760 &&
        MediaQuery.textScalerOf(context).scale(1) < 1.4;
    final theme = Theme.of(context);
    final tabs = _tabs(wide);
    final form = _form(wide);
    final cancel = TextButton(
      style: TextButton.styleFrom(
        side: BorderSide(color: theme.colorScheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: sending ? null : () => Navigator.pop(context),
      child: Text(t('cancel')),
    );
    final submitButton = FilledButton(
      key: const ValueKey('auth-submit'),
      onPressed: sending || requesting ? null : submit,
      child: sending
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(t(mode == 'forgotPassword' ? 'resetPassword' : mode)),
    );
    return AlertDialog(
      semanticLabel: t(mode),
      constraints: const BoxConstraints(maxWidth: 800),
      alignment: wide ? Alignment.center : Alignment.bottomCenter,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(20),
          bottom: Radius.circular(wide ? 20 : 0),
        ),
      ),
      insetPadding: wide
          ? const EdgeInsets.all(24)
          : const EdgeInsets.only(top: 12),
      contentPadding: EdgeInsets.zero,
      content: SizedBox(
        width: 800,
        child: SingleChildScrollView(
          child: wide
              ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      tabs,
                      Expanded(child: form),
                    ],
                  ),
                )
              : Column(mainAxisSize: MainAxisSize.min, children: [tabs, form]),
        ),
      ),
      actionsPadding: EdgeInsets.zero,
      actions: [
        Container(
          width: 800,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 32 : 16,
            vertical: wide ? 16 : 12,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 10,
            children: wide
                ? [SizedBox(width: 100, child: cancel), submitButton]
                : [
                    Expanded(child: cancel),
                    Expanded(flex: 2, child: submitButton),
                  ],
          ),
        ),
      ],
    );
  }
}
