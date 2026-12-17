import 'package:flutter/material.dart';

/// 只改变分组的宽度，缩放窗口时保持输入框、焦点和校验状态。
class ShopColumns extends StatelessWidget {
  const ShopColumns({super.key, required this.first, required this.second});

  final Widget first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 24.0;
      final width = constraints.maxWidth;
      final pair = width >= 740 * MediaQuery.textScalerOf(context).scale(1);
      final column = pair ? (width - gap) / 2 : width;
      return Wrap(
        spacing: gap,
        runSpacing: 16,
        children: [
          SizedBox(width: column, child: first),
          SizedBox(width: column, child: second),
        ],
      );
    },
  );
}
