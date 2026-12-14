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
    final isGuruDark = c.primary == AppColors.guruMapelDark.primary;
    final radius = BorderRadius.circular(isGuruDark ? 18 : 14);

    final decoration = BoxDecoration(
      borderRadius: radius,
      color: dark ? null : c.su,
      gradient: dark
          ? LinearGradient(
              begin: const Alignment(-0.8, -1),
              end: const Alignment(0.8, 1),
              colors: isGuruDark
                  ? const [Color(0xFF381653), Color(0xFF21132F)]
                  : const [AppColors.darkCardStart, AppColors.darkCardEnd],
            )
          : null,
      border: Border.all(
        color: dark
            ? (isGuruDark ? c.accent.withAlpha(70) : Colors.transparent)
            : c.mi,
      ),
      boxShadow: [
        BoxShadow(
          color: isGuruDark
              ? c.primary.withAlpha(dark ? 18 : 10)
              : const Color(0x1229272D),
          blurRadius: isGuruDark ? 16 : 2,
          offset: const Offset(0, 2),
        ),
      ],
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
