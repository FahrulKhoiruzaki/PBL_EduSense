import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'face_analyzer_factory.dart';
import 'face_guide.dart';

/// Analisis satu frame kamera: deteksi wajah, pose, posisi, dan kualitas foto.
///
/// Antarmuka ini sengaja terpisah dari ML Kit supaya layar registrasi/absensi
/// bisa diuji dengan analyzer palsu tanpa kamera sungguhan.
abstract interface class FaceAnalyzer {
  Future<bool> isAvailable();

  /// [jpeg] adalah foto JPEG dari kamera. [target] menentukan gerakan yang
  /// diminta; [mirrored] menandakan preview kamera depan dicerminkan.
  Future<FrameAnalysis> analyze(
    Uint8List jpeg, {
    required FaceGuideTarget target,
    required bool mirrored,
    PoseLimits limits,
    bool requireTargetAngle,
  });

  Future<void> dispose();
}

/// Dipakai di web/desktop dan saat ML Kit gagal dimuat. Selalu mengembalikan
/// status error agar layar dapat jatuh ke perilaku lama berbasis timer.
class UnavailableFaceAnalyzer implements FaceAnalyzer {
  const UnavailableFaceAnalyzer();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<FrameAnalysis> analyze(
    Uint8List jpeg, {
    required FaceGuideTarget target,
    required bool mirrored,
    PoseLimits limits = PoseLimits.enrollment,
    bool requireTargetAngle = true,
  }) async {
    return FrameAnalysis(
      observation: evaluateFrame(
        target: target,
        mirrored: mirrored,
        limits: limits,
        requireTargetAngle: requireTargetAngle,
        error: true,
        errorMessage: 'Panduan kamera tidak tersedia di perangkat ini.',
      ),
      sourceAspect: 1,
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Satu instance seumur aplikasi; detektor baru dibuat saat pemakaian pertama.
final faceAnalyzerProvider = Provider<FaceAnalyzer>((ref) {
  final analyzer = createFaceAnalyzer();
  ref.onDispose(analyzer.dispose);
  return analyzer;
});
