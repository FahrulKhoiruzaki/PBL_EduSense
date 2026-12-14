import 'package:flutter/material.dart';

import '../core/theme.dart';

class CustomCard extends StatelessWidget {
  const CustomCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(bottom: 12),
    this.onTap,
    this.dark = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(12);
    final decoration = BoxDecoration(
      color: dark ? AppColors.darkCardStart : c.su,
      borderRadius: radius,
      border: Border.all(color: dark ? AppColors.darkCardStart : c.mi),
    );

    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: decoration,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: SizedBox(
              width: double.infinity,
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
