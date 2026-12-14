import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/ml/face_guide.dart';

/// Warna panduan, sama dengan `CAMERA_COLORS` notebook Bagian 7.2.
const faceColorNone = Color(0xFF94A3B8);
const faceColorAdjust = Color(0xFFF59E0B);
const faceColorOk = Color(0xFF22C55E);
const faceColorCaptured = Color(0xFF3B82F6);
const faceColorError = Color(0xFFEF4444);

/// Bingkai siluet kepala pada preview. Lebar 80% preview, rasio lebar:tinggi
/// 0,78; dipusatkan agar sejajar dengan gerbang posisi di analyzer. Bingkai
/// dibuat besar supaya pengguna cukup menahan HP dekat wajah, tidak perlu
/// menjulurkan tangan untuk "mengejar" bingkai. Batas tinggi mencegah bingkai
/// menyentuh tepi atas/bawah preview yang pendek.
Rect faceGuideRect(Size size) {
  final width = math.min(size.width * 0.80, size.height * 0.62);
  final height = width / 0.78;
  return Rect.fromCenter(
    center: Offset(size.width / 2, size.height / 2),
    width: width,
    height: height,
  );
}

/// Petakan kotak wajah ternormalisasi (frame analyzer) ke preview yang memakai
/// `BoxFit.cover`, lalu cerminkan bila kamera depan.
///
/// Untuk `BoxFit.cover`, sisi yang lebih sempit pada sumber diperbesar sampai
/// menutup preview; kelebihan sisi lainnya dipotong. Tanpa perhitungan ini,
/// kotak wajah tampak lebih kecil/geser dibandingkan wajah sebenarnya.
Rect? faceBoxRect(
  FaceBox box,
  Size size, {
  required double sourceAspect,
  required bool mirrored,
}) {
  if (size.isEmpty || !sourceAspect.isFinite || sourceAspect <= 0) return null;

  final viewAspect = size.width / size.height;
  final double displayWidth;
  final double displayHeight;
  if (sourceAspect > viewAspect) {
    displayHeight = size.height;
    displayWidth = displayHeight * sourceAspect;
  } else {
    displayWidth = size.width;
    displayHeight = displayWidth / sourceAspect;
  }
  final offsetX = (size.width - displayWidth) / 2;
  final offsetY = (size.height - displayHeight) / 2;

  final left = offsetX + box.left * displayWidth;
  final right = offsetX + (box.left + box.width) * displayWidth;
  final top = offsetY + box.top * displayHeight;
  final bottom = offsetY + (box.top + box.height) * displayHeight;
  final rect = Rect.fromLTRB(left, top, right, bottom);
  if (!mirrored) return rect;
  return Rect.fromLTRB(
    size.width - rect.right,
    rect.top,
    size.width - rect.left,
    rect.bottom,
  );
}

/// Kurva siluet kepala: cranium membulat, pipi menyempit, dagu membulat.
/// Setiap entri = kontrol 1, kontrol 2, titik akhir (koordinat -1..1).
const _headCurve = <(double, double, double, double, double, double)>[
  (0.62, -1.00, 0.98, -0.72, 0.98, -0.15),
  (0.98, 0.25, 0.74, 0.62, 0.34, 0.88),
  (0.20, 0.97, 0.06, 1.00, 0.00, 1.00),
  (-0.06, 1.00, -0.20, 0.97, -0.34, 0.88),
  (-0.74, 0.62, -0.98, 0.25, -0.98, -0.15),
  (-0.98, -0.72, -0.62, -1.00, 0.00, -1.00),
];

Path _headPath(Rect guide) {
  final cx = guide.center.dx;
  final cy = guide.center.dy;
  final rx = guide.width / 2;
  final ry = guide.height / 2;
  Offset point(double x, double y) => Offset(cx + rx * x, cy + ry * y);

  final path = Path()..moveTo(cx, cy - ry);
  for (final (c1x, c1y, c2x, c2y, endx, endy) in _headCurve) {
    path.cubicTo(
      point(c1x, c1y).dx,
      point(c1x, c1y).dy,
      point(c2x, c2y).dx,
      point(c2x, c2y).dy,
      point(endx, endy).dx,
      point(endx, endy).dy,
    );
  }
  path.close();
  return path;
}

class FaceGuideOverlayPainter extends CustomPainter {
  const FaceGuideOverlayPainter({
    this.observation,
    this.sourceAspect,
    this.mirrored = true,
    this.gateState = FaceGateState.adjust,
    this.progress = 0,
    this.scanProgress,
    this.dimColor = const Color(0x55000000),
    this.colorOverride,
    this.showFaceBox = true,
    super.repaint,
  });

  final FaceObservation? observation;
  final double? sourceAspect;
  final bool mirrored;
  final FaceGateState gateState;
  final double progress;
  final double? scanProgress;
  final Color dimColor;

  /// Gambar kotak pembatas di sekitar wajah hasil deteksi. `false` = hanya
  /// siluet panduan (face mask) yang tampil.
  final bool showFaceBox;

  /// Warna tetap, mis. hijau saat absensi berhasil, mengabaikan status analyzer.
  final Color? colorOverride;

  Color get statusColor {
    final override = colorOverride;
    if (override != null) return override;
    final observation = this.observation;
    if (observation == null) return faceColorNone;
    if (observation.status == FaceStatus.error) return faceColorError;
    if (gateState == FaceGateState.captured) return faceColorCaptured;
    if (observation.status == FaceStatus.noFace) return faceColorNone;
    return observation.ok ? faceColorOk : faceColorAdjust;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final guide = faceGuideRect(size);
    final head = _headPath(guide);
    final color = statusColor;

    // Redupkan area di luar panduan agar fokus pada wajah.
    final mask = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      head,
    );
    canvas.drawPath(mask, Paint()..color = dimColor);

    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.drawPath(head, border);

    final box = showFaceBox ? observation?.box : null;
    final aspect = sourceAspect;
    if (box != null && aspect != null) {
      final rect = faceBoxRect(
        box,
        size,
        sourceAspect: aspect,
        mirrored: mirrored,
      );
      if (rect != null) {
        final face = RRect.fromRectAndRadius(rect, const Radius.circular(10));
        canvas.drawRRect(
          face,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = color,
        );
      }
    }

    final arrow = observation?.arrow ?? FaceArrow.none;
    if (arrow != FaceArrow.none) _paintArrow(canvas, arrow, guide, color);

    final scan = scanProgress;
    if (scan != null) {
      canvas.save();
      canvas.clipPath(head);
      final y = guide.top + guide.height * (0.08 + 0.84 * scan);
      canvas.drawLine(
        Offset(guide.left + guide.width * 0.08, y),
        Offset(guide.right - guide.width * 0.08, y),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2
          ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 6),
      );
      canvas.drawLine(
        Offset(guide.left + guide.width * 0.08, y),
        Offset(guide.right - guide.width * 0.08, y),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2,
      );
      canvas.restore();
    }

    // Bar kemajuan kestabilan di dasar preview.
    final barHeight = 6.0;
    final barTop = size.height - barHeight;
    canvas.drawRect(
      Rect.fromLTWH(0, barTop, size.width, barHeight),
      Paint()..color = const Color(0xFFE2E8F0),
    );
    if (progress > 0) {
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          barTop,
          size.width * progress.clamp(0.0, 1.0),
          barHeight,
        ),
        Paint()..color = color,
      );
    }
  }

  void _paintArrow(Canvas canvas, FaceArrow arrow, Rect guide, Color color) {
    final rx = guide.width / 2;
    final ry = guide.height / 2;
    final offset = math.max(18.0, rx * 0.18);
    final cx = guide.center.dx;
    final cy = guide.center.dy;
    final (double x, double y, double angle) = switch (arrow) {
      FaceArrow.right => (cx + rx + offset, cy, 0.0),
      FaceArrow.left => (cx - rx - offset, cy, math.pi),
      FaceArrow.up => (cx, cy - ry - offset, -math.pi / 2),
      FaceArrow.down => (cx, cy + ry + offset, math.pi / 2),
      FaceArrow.none => (cx, cy, 0.0),
    };

    const shape = <(double, double)>[(18, 0), (-8, -14), (-2, 0), (-8, 14)];
    final path = Path();
    for (var i = 0; i < shape.length; i++) {
      final (px, py) = shape[i];
      final dx = x + px * math.cos(angle) - py * math.sin(angle);
      final dy = y + px * math.sin(angle) + py * math.cos(angle);
      if (i == 0) {
        path.moveTo(dx, dy);
      } else {
        path.lineTo(dx, dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(FaceGuideOverlayPainter old) =>
      old.observation != observation ||
      old.sourceAspect != sourceAspect ||
      old.mirrored != mirrored ||
      old.gateState != gateState ||
      old.progress != progress ||
      old.scanProgress != scanProgress ||
      old.dimColor != dimColor ||
      old.colorOverride != colorOverride ||
      old.showFaceBox != showFaceBox;
}

/// Panduan kamera: siluet kepala, kotak wajah live, panah arah, pesan, dan bar
/// kemajuan. Dipakai registrasi wajah dan absensi.
class FaceGuideOverlay extends StatefulWidget {
  const FaceGuideOverlay({
    super.key,
    this.observation,
    this.sourceAspect,
    this.mirrored = true,
    this.gateState = FaceGateState.adjust,
    this.progress = 0,
    this.message,
    this.showMessage = true,
    this.scanning = false,
    this.dimColor = const Color(0x55000000),
    this.colorOverride,
    this.showFaceBox = true,
    this.plainTopMessage = false,
  });

  final FaceObservation? observation;
  final double? sourceAspect;
  final bool mirrored;
  final FaceGateState gateState;
  final double progress;

  /// Pesan dari gerbang capture; bila `null`, dipakai instruksi analyzer.
  final String? message;
  final bool showMessage;

  /// Animasi garis pindai; dipakai saat analyzer tidak tersedia (fallback timer).
  final bool scanning;
  final Color dimColor;

  /// Warna tetap untuk seluruh panduan, mis. hijau saat absensi berhasil.
  final Color? colorOverride;

  /// Kotak pembatas di sekitar wajah hasil deteksi. `false` = hanya siluet
  /// panduan (face mask) yang tampil.
  final bool showFaceBox;

  /// Teks instruksi polos (putih, bayangan) di tepi atas preview, bukan
  /// kapsul mengambang di atas siluet. Dipakai kamera absensi.
  final bool plainTopMessage;

  @override
  State<FaceGuideOverlay> createState() => _FaceGuideOverlayState();
}

class _FaceGuideOverlayState extends State<FaceGuideOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
    value: 0.5,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(FaceGuideOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final animate = widget.scanning && !MediaQuery.disableAnimationsOf(context);
    if (animate) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller
        ..stop()
        ..value = 0.5;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.message ?? widget.observation?.instruction ?? '';
    final color = FaceGuideOverlayPainter(
      observation: widget.observation,
      gateState: widget.gateState,
    ).statusColor;

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          // Banner tepat di atas siluet kepala: tidak menempel di tepi atas
          // layar dan tidak menutup wajah. Dijaga supaya tetap di bawah bar
          // atas (tombol tutup/judul) pada layar pendek.
          var bannerBottom = size.height - faceGuideRect(size).top + 10;
          final maxBottom =
              size.height - MediaQuery.of(context).padding.top - 112;
          if (bannerBottom > maxBottom) {
            bannerBottom = maxBottom < 0 ? 0 : maxBottom;
          }

          final showText = widget.showMessage && text.isNotEmpty;

          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  size: Size.infinite,
                  painter: FaceGuideOverlayPainter(
                    observation: widget.observation,
                    sourceAspect: widget.sourceAspect,
                    mirrored: widget.mirrored,
                    gateState: widget.gateState,
                    progress: widget.progress,
                    scanProgress: widget.scanning
                        ? Curves.easeInOut.transform(_controller.value)
                        : null,
                    dimColor: widget.dimColor,
                    colorOverride: widget.colorOverride,
                    showFaceBox: widget.showFaceBox,
                  ),
                ),
              ),
              // Teks polos di tepi atas preview (di luar puncak siluet),
              // dengan sisi kiri-kanan cukup jauh dari tombol ganti kamera.
              if (showText && widget.plainTopMessage)
                Positioned(
                  top: 16,
                  left: 56,
                  right: 56,
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                      height: 1.25,
                      shadows: [
                        Shadow(
                          color: Color(0xB3000000),
                          blurRadius: 6,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                )
              else if (showText)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: bannerBottom,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xCC0F172A),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: color.withValues(alpha: 0.8),
                        width: 1.2,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
