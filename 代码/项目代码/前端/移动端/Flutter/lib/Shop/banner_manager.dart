import 'package:flutter/material.dart';

import '../Data/models.dart';
import 'media.dart';
import 'repository.dart';
import 'strings.dart';

const _bannerActions = {
  'zh': ('前移', '后移', '删除', '确认删除这张轮播图？'),
  'zh-Hant': ('前移', '後移', '刪除', '確認刪除這張輪播圖？'),
  'bo': ('མདུན་སྤོ།', 'རྒྱབ་སྤོ།', 'སུབ།', 'པར་འདི་སུབ་རྒྱུ་ཡིན་ནམ།'),
  'en': ('Move up', 'Move down', 'Delete', 'Delete this banner?'),
  'ja': ('上に移動', '下に移動', '削除', 'このバナーを削除しますか？'),
  'fr': ('Monter', 'Descendre', 'Supprimer', 'Supprimer cette bannière ?'),
  'es': ('Subir', 'Bajar', 'Eliminar', '¿Eliminar este banner?'),
  'de': ('Nach oben', 'Nach unten', 'Löschen', 'Dieses Banner löschen?'),
  'ru': ('Выше', 'Ниже', 'Удалить', 'Удалить этот баннер?'),
  'ko': ('위로', '아래로', '삭제', '이 배너를 삭제하시겠습니까?'),
};

class ShopBannerManager extends StatelessWidget {
  const ShopBannerManager({
    super.key,
    required this.repo,
    required this.language,
    required this.busy,
    required this.onEdit,
    required this.onAction,
    this.embedded = false,
  });

  final bool embedded;
  final ShopRepository repo;
  final String language;
  final bool busy;
  final void Function([Json?]) onEdit;
  final void Function(Json, String, Json?) onAction;

  String t(String key) => shopText(language, key);
  (String, String, String, String) get labels =>
      _bannerActions[language] ?? _bannerActions['zh']!;

  Future<void> _delete(BuildContext context, Json row, String title) async {
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(labels.$4),
        content: Text(title),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const ValueKey('banner-confirm-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(labels.$3),
          ),
        ],
      ),
    );
    if (context.mounted && confirmed == true) onAction(row, 'delete', null);
  }

  @override
  Widget build(BuildContext context) {
    final rows = repo.orderedBanners;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        final padding = EdgeInsets.all(compact ? 12 : 20);
        final list = ListView.separated(
          shrinkWrap: true,
          primary: !embedded,
          physics: embedded ? const NeverScrollableScrollPhysics() : null,
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: padding,
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!embedded)
                      Text(t('banners'), style: theme.textTheme.headlineSmall),
                    FilledButton.icon(
                      onPressed: busy ? null : () => onEdit(),
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(t('newBanner')),
                    ),
                  ],
                ),
              );
            }
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(32),
                child: Center(child: Text(t('emptyBanners'))),
              );
            }
            return _row(context, rows, index - 1, compact);
          },
        );
        if (embedded) return list;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: padding,
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: list,
            ),
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, List<Json> rows, int index, bool compact) {
    final row = rows[index];
    final id = row['id'];
    final active = row['active'] == true;
    final title = row['title_key'] is String
        ? t(row['title_key'])
        : '${row['title']}';
    final link = '${row['target_url'] ?? ''}';
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final info = Row(
      children: [
        Text(
          '${index + 1}',
          style: theme.textTheme.labelLarge?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ColoredBox(
            color: colors.surfaceContainerLow,
            child: SizedBox(
              width: compact ? 108 : 152,
              height: compact ? 44 : 60,
              child: ShopMedia(
                path: row['image'],
                baseUrl: repo.baseUrl,
                packaged: true,
                brandSize: 32,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                [
                  t(active ? 'active' : 'inactive'),
                  if (link.isNotEmpty) link,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final controls = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tooltip(
          message: t('active'),
          child: Switch(
            key: ValueKey('banner-active-$id'),
            value: active,
            onChanged: busy
                ? null
                : (value) =>
                      onAction(row, value ? 'activate' : 'deactivate', null),
          ),
        ),
        IconButton(
          key: ValueKey('banner-move_up-$id'),
          tooltip: labels.$1,
          icon: const Icon(Icons.arrow_upward_rounded),
          onPressed: busy || index == 0
              ? null
              : () => onAction(row, 'move_up', rows[index - 1]),
        ),
        IconButton(
          key: ValueKey('banner-move_down-$id'),
          tooltip: labels.$2,
          icon: const Icon(Icons.arrow_downward_rounded),
          onPressed: busy || index + 1 == rows.length
              ? null
              : () => onAction(row, 'move_down', rows[index + 1]),
        ),
        IconButton(
          key: ValueKey('banner-edit-$id'),
          tooltip: t('editBanner'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: busy ? null : () => onEdit(row),
        ),
        IconButton(
          key: ValueKey('banner-delete-$id'),
          tooltip: labels.$3,
          color: colors.error,
          icon: const Icon(Icons.delete_outline),
          onPressed: busy ? null : () => _delete(context, row, title),
        ),
      ],
    );
    return Padding(
      key: ValueKey('banner-row-$id'),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 20,
        vertical: 14,
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [info, const SizedBox(height: 8), controls],
            )
          : Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: 12),
                controls,
              ],
            ),
    );
  }
}
