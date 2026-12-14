import 'package:flutter/material.dart';

/// Lambang SDN 02 Pakunden. Berkas: assets/images/logo.png (latar transparan).
class SchoolLogoMark extends StatelessWidget {
  const SchoolLogoMark({super.key, this.height = 36});

  /// Tinggi lambang; lebar mengikuti proporsi gambar.
  final double height;

  static const asset = 'assets/images/logo.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'Lambang SDN 02 Pakunden',
    );
  }
}
