import 'package:flutter/material.dart';

import 'strings.dart';
import 'language_flag.dart';

String systemShopLanguage(List<Locale> locales) {
  for (final locale in locales) {
    if (locale.languageCode == 'zh' &&
        (locale.scriptCode == 'Hant' ||
            ['TW', 'HK', 'MO'].contains(locale.countryCode))) {
      return 'zh-Hant';
    }
    if (shopLanguages.containsKey(locale.languageCode)) {
      return locale.languageCode;
    }
  }
  return 'zh';
}

const _themes = {
  'system': Icons.brightness_auto_outlined,
  'light': Icons.light_mode_outlined,
  'dark': Icons.dark_mode_outlined,
  'glass': Icons.blur_on,
};

class ShopAppearanceMenu extends StatelessWidget {
  const ShopAppearanceMenu({
    super.key,
    required this.t,
    required this.value,
    required this.onSelected,
    this.language = false,
  });
  final String Function(String) t;
  final String value;
  final ValueChanged<String> onSelected;
  final bool language;

  @override
  Widget build(BuildContext context) {
    final labels = language
        ? {'system': t('system'), ...shopLanguages}
        : {for (final key in _themes.keys) key: t(key)};
    return PopupMenuButton<String>(
      tooltip: t(language ? 'language' : 'theme'),
      position: PopupMenuPosition.under,
      icon: Icon(language ? Icons.translate : _themes[value]),
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final entry in labels.entries)
          PopupMenuItem(
            value: entry.key,
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: language && entry.key != 'system'
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: CustomPaint(
                            size: const Size(24, 16),
                            painter: ShopLanguageFlag(entry.key),
                          ),
                        )
                      : Icon(
                          language ? Icons.language : _themes[entry.key],
                          size: 20,
                        ),
                ),
                Expanded(child: Text(entry.value)),
                if (entry.key == value) const Icon(Icons.check, size: 18),
              ],
            ),
          ),
      ],
    );
  }
}
