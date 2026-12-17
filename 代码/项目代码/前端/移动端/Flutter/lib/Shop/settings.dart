import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../Data/repository.dart' show ApiFailure;
import 'avatar_gallery.dart';
import 'media.dart';
import 'registration_settings.dart';
import 'columns.dart';
import 'repository.dart';
import 'strings.dart';

class ShopSettings extends StatefulWidget {
  const ShopSettings({
    super.key,
    required this.repo,
    required this.t,
    required this.adminMode,
    required this.displayName,
    required this.language,
    required this.mode,
    required this.onPreferences,
    required this.onSwitch,
    this.banners,
    this.expandBanners = false,
  });
  final ShopRepository repo;
  final String Function(String) t;
  final bool adminMode;
  final String displayName, language;
  final ThemeMode mode;
  final Future<void> Function(String, ThemeMode) onPreferences;
  final VoidCallback onSwitch;
  final Widget? banners;
  final bool expandBanners;

  @override
  State<ShopSettings> createState() => _ShopSettingsState();
}

class _ShopSettingsState extends State<ShopSettings> {
  ShopRepository get repo => widget.repo;
  String t(String key) => widget.t(key);
  String? error;
  bool saving = false;
  late String username = widget.displayName,
      language = widget.language,
      url = repo.baseUrl,
      timeout = repo.timeoutMs.toString();
  late ThemeMode mode = widget.mode;

  Future<void> _save() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final parsed = int.tryParse(timeout);
      if (parsed == null) throw ApiFailure('required');
      if (repo.user != null && username != widget.displayName) {
        await repo.updateProfile(username: username);
      }
      if (repo.demoMode && (url != repo.baseUrl || parsed != repo.timeoutMs)) {
        repo.configure(url, parsed);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('shop-api', repo.baseUrl);
        await prefs.setInt('shop-timeout', parsed);
      }

      if (!mounted) return;
      if (widget.adminMode) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('savedChanges'))));
      } else {
        await widget.onPreferences(language, mode);
        if (mounted) Navigator.pop(context);
      }
      await repo.refresh();
    } catch (e) {
      if (mounted) setState(() => error = t(e.toString()));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _section(Widget content) => Card(
    margin: const EdgeInsets.only(bottom: 20),
    child: Padding(padding: const EdgeInsets.all(20), child: content),
  );

  @override
  Widget build(BuildContext context) {
    final admin = widget.adminMode;
    final save = FilledButton(
      onPressed: saving ? null : _save,
      child: Text(t('save')),
    );
    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (admin) ...[
          Text(
            t('profileSettings'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
        ],
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (repo.user != null) ...[
          Center(
            child: admin
                ? AdminAvatarButton(repo: repo, t: t, enabled: !saving)
                : SizedBox.square(
                    dimension: 72,
                    child: ClipOval(
                      child: ShopMedia(
                        path: '${repo.user?['avatar_url'] ?? ''}',
                        baseUrl: repo.baseUrl,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('profile-username'),
            initialValue: username,
            decoration: InputDecoration(labelText: t('username')),
            onChanged: (value) => username = value,
          ),
          const SizedBox(height: 12),
          if (!admin) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.upload_outlined),
              label: Text(t('uploadAvatar')),
              onPressed: saving
                  ? null
                  : () async {
                      final session = repo.chatSession;
                      try {
                        final uploaded = await pickShopAvatar();
                        if (uploaded == null ||
                            !mounted ||
                            session != repo.chatSession) {
                          return;
                        }
                        setState(() => saving = true);
                        await repo.updateProfile(
                          username: username,
                          avatar: uploaded,
                        );
                        if (mounted) setState(() => error = null);
                      } catch (e) {
                        if (mounted) setState(() => error = t(e.toString()));
                      } finally {
                        if (mounted) setState(() => saving = false);
                      }
                    },
            ),
            Text(t('avatarHint')),
          ],
          const SizedBox(height: 16),
        ],

        if (!admin) ...[
          DropdownButtonFormField<String>(
            initialValue: language,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('language')),
            items: shopLanguages.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => language = v);
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ThemeMode>(
            initialValue: mode,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('theme')),
            items: ThemeMode.values
                .map((v) => DropdownMenuItem(value: v, child: Text(t(v.name))))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => mode = v);
            },
          ),
        ],
        if (repo.demoMode) ...[
          const SizedBox(height: 16),
          TextFormField(
            initialValue: url,
            decoration: InputDecoration(labelText: t('api')),
            onChanged: (v) => url = v,
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: timeout,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: t('timeout')),
            onChanged: (v) => timeout = v,
          ),
        ],
        const SizedBox(height: 16),

        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!admin && repo.user != null) ...[
              TextButton(
                onPressed: saving
                    ? null
                    : () {
                        Navigator.pop(context);
                        widget.onSwitch();
                      },
                child: Text(t('switchAccount')),
              ),
              TextButton(
                onPressed: saving
                    ? null
                    : () {
                        repo.logout();
                        Navigator.pop(context);
                      },
                child: Text(t('logout')),
              ),
            ],
            if (admin) save,
          ],
        ),
      ],
    );
    if (!admin) {
      return AlertDialog(
        title: Text(t('settings')),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(child: fields),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: Text(t('cancel')),
          ),
          save,
        ],
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('admin-settings-page'),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('settings'),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 20),
          if (widget.banners case final banners?)
            Card(
              margin: const EdgeInsets.only(bottom: 20),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                key: ValueKey('admin-banners-${widget.expandBanners}'),
                initiallyExpanded: widget.expandBanners,
                leading: const Icon(Icons.view_carousel_outlined),
                title: Text(
                  t('banners'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                children: [banners],
              ),
            ),
          if (repo.admin)
            ShopColumns(
              first: _section(fields),
              second: _section(
                ShopRegistrationSettingsPanel(repository: repo, t: t),
              ),
            )
          else
            _section(fields),
        ],
      ),
    );
  }
}
