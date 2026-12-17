import 'dart:convert';

import 'package:flutter/material.dart';

class ShopMedia extends StatelessWidget {
  const ShopMedia({
    super.key,
    this.path = '',
    this.category,
    required this.baseUrl,
    this.packaged = false,
    this.fit = BoxFit.contain,
    this.brandSize = 88,
    this.cacheWidth,
  });
  final String path, baseUrl;
  final String? category;
  final bool packaged;
  final BoxFit fit;
  final double brandSize;
  final int? cacheWidth;
  Widget _brand() => Center(
    child: Image.asset(
      'Assets/shop-brand.png',
      package: packaged ? 'zhixu' : null,
      width: brandSize,
      height: brandSize,
      fit: BoxFit.contain,
    ),
  );
  @override
  Widget build(BuildContext context) {
    final symbol = switch (category) {
      'graduation' => Icons.school_outlined,
      'journal' => Icons.menu_book_rounded,
      'editing' => Icons.translate_rounded,
      _ => null,
    };
    final fallback = symbol == null
        ? _brand()
        : Center(
            child: Icon(
              symbol,
              size: brandSize * .78,
              color: Theme.of(context).colorScheme.primary,
            ),
          );
    Uri? uri = Uri.tryParse(path);
    if (path.startsWith('/') && !path.startsWith('//')) {
      uri = Uri.parse(baseUrl).resolve(path);
    }
    if (path.startsWith('data:image/')) {
      try {
        return Image.memory(
          base64Decode(path.split(',').last),
          cacheWidth: cacheWidth,
          fit: fit,
          errorBuilder: (_, _, _) => fallback,
        );
      } catch (_) {
        return fallback;
      }
    }
    if (uri != null &&
        path.isNotEmpty &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty) {
      return Image.network(
        uri.toString(),
        fit: fit,
        errorBuilder: (_, _, _) => fallback,
        loadingBuilder: (_, image, progress) =>
            progress == null ? image : fallback,
      );
    }
    if (path.isNotEmpty &&
        uri != null &&
        !uri.hasScheme &&
        !path.startsWith('/')) {
      return Image.asset(
        path,
        package: packaged ? 'zhixu' : null,
        fit: fit,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return fallback;
  }
}
