import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../Data/repository.dart' show ApiFailure;
import 'media.dart';
import 'repository.dart';

Future<String?> pickShopAvatar() async {
  const types = ['png', 'jpg', 'jpeg', 'webp'];
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: types,
  );
  if (file == null) return null;
  final extension = (file.extension ?? '').toLowerCase();
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty ||
      bytes.length > 2 * 1024 * 1024 ||
      !types.contains(extension)) {
    throw ApiFailure('imageLimit');
  }
  final type = extension == 'jpg' ? 'jpeg' : extension;
  return 'data:image/$type;base64,${base64Encode(bytes)}';
}

Widget _portrait(ShopRepository repo, String url, double size) =>
    SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: ShopMedia(
          path: url,
          baseUrl: repo.baseUrl,
          packaged: true,
          fit: BoxFit.cover,
          cacheWidth: 240,
        ),
      ),
    );

class AdminAvatarButton extends StatelessWidget {
  const AdminAvatarButton({
    super.key,
    required this.repo,
    required this.t,
    required this.enabled,
  });
  final ShopRepository repo;
  final String Function(String) t;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      key: const ValueKey('profile-avatar'),
      tooltip: t('changeAvatar'),
      onPressed: !enabled
          ? null
          : () => showDialog<void>(
              context: context,
              builder: (_) => _AvatarGallery(repo: repo, t: t),
            ),
      icon: Stack(
        alignment: AlignmentDirectional.bottomEnd,
        children: [
          _portrait(repo, '${repo.user?['avatar_url'] ?? ''}', 80),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
              border: Border.all(color: colors.surface, width: 2),
            ),
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Icon(
                Icons.photo_camera_outlined,
                color: colors.onPrimary,
                size: 17,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarGallery extends StatefulWidget {
  const _AvatarGallery({required this.repo, required this.t});
  final ShopRepository repo;
  final String Function(String) t;

  @override
  State<_AvatarGallery> createState() => _AvatarGalleryState();
}

class _AvatarGalleryState extends State<_AvatarGallery> {
  ShopRepository get repo => widget.repo;
  String t(String key) => widget.t(key);
  late final int _session = repo.chatSession;
  DialogRoute<bool>? _confirmation;
  List<ShopAvatar> _items = [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    repo.addListener(_checkAccount);
    _run();
  }

  bool get _active => mounted && repo.admin && repo.chatSession == _session;

  void _checkAccount() {
    if (_active) return;
    _items = [];
    final confirmation = _confirmation;
    if (confirmation != null && confirmation.isActive) {
      confirmation.navigator?.removeRoute(confirmation);
    }
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    repo.removeListener(_checkAccount);
    super.dispose();
  }

  Future<void> _run([Future<void> Function()? action]) async {
    if (_busy || !_active) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (action != null) await action();
      if (!_active) return;
      _items = [];
      final items = await repo.avatarHistory();
      if (_active) _items = items;
    } catch (e) {
      if (!_active) return;
      final key = e is ApiFailure ? (e.code ?? e.message) : '';
      _error = t(
        const {
              'avatar_library_full',
              'avatar_not_found',
              'imageLimit',
            }.contains(key)
            ? key
            : 'avatarFailed',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final url = await pickShopAvatar();
    if (url != null && _active) await repo.changeAvatar(upload: url);
  }

  Future<void> _delete(ShopAvatar item) async {
    final confirmation = DialogRoute<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('deleteAvatar')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _portrait(repo, item.url, 76),
            const SizedBox(height: 16),
            Text(
              t(item.current ? 'deleteCurrentPrompt' : 'deleteAvatarPrompt'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const ValueKey('avatar-confirm-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('deleteAvatar')),
          ),
        ],
      ),
    );
    _confirmation = confirmation;
    final confirmed = await Navigator.of(context).push(confirmation);
    _confirmation = null;
    if (confirmed == true && _active) {
      await _run(() => repo.changeAvatar(deleteId: item.id));
    }
  }

  Widget _tile(ShopAvatar item, int index) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 96,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: AlignmentDirectional.bottomEnd,
            children: [
              IconButton(
                key: ValueKey('avatar-select-${item.id}'),
                padding: const EdgeInsets.all(4),
                tooltip: item.current
                    ? t('currentAvatar')
                    : '${t('useAvatar')} ${index + 1}',
                onPressed: _busy || item.current
                    ? null
                    : () => _run(() => repo.changeAvatar(selectId: item.id)),
                icon: _portrait(repo, item.url, 72),
              ),
              if (item.current)
                CircleAvatar(
                  radius: 12,
                  backgroundColor: colors.primary,
                  child: Icon(Icons.check, size: 16, color: colors.onPrimary),
                ),
            ],
          ),
          IconButton(
            key: ValueKey('avatar-delete-${item.id}'),
            tooltip: '${t('deleteAvatar')} ${index + 1}',
            onPressed: _busy ? null : () => _delete(item),
            icon: const Icon(Icons.delete_outline_rounded, size: 21),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      t('changeAvatar'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: FilledButton.icon(
                        key: const ValueKey('avatar-upload'),
                        onPressed: _busy ? null : () => _run(_upload),
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: Text(t('uploadAvatar')),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t('imageLimit'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      t('avatarHistory'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    if (_busy) const LinearProgressIndicator(),
                    if (_error != null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                      TextButton(onPressed: _run, child: Text(t('retry'))),
                    ],
                    if (_items.isEmpty && !_busy && _error == null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Text(
                          t('noAvatars'),
                          textAlign: TextAlign.center,
                        ),
                      )
                    else if (_items.isNotEmpty)
                      Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        runSpacing: 10,
                        children: [
                          for (final (i, item) in _items.indexed)
                            _tile(item, i),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
