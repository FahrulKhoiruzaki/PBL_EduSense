import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

import 'face_analyzer.dart';
import 'face_embedder.dart' show faceCropBox, faceInputSize;
import 'face_frame.dart';
import 'face_frame_device.dart';
import 'face_guide.dart';

FaceAnalyzer createFaceAnalyzer() => DeviceFaceAnalyzer();

/// Sisi terpanjang frame yang dianalisis. Frame kamera penuh terlalu besar untuk
/// dianalisis tiap ~700 ms; 800 px cukup untuk wajah 18-45% lebar frame.
const _analyzeMaxSide = 800;

/// Analisis wajah di HP memakai ML Kit mode cepat.
///
/// Detektor menerima berkas gambar, jadi frame JPEG dinormalkan orientasinya
/// lebih dulu lalu ditulis ke berkas sementara. Crop 160x160 dari wajah terpilih
/// (dengan kemiringan kepala dikoreksi dari posisi mata) dipakai untuk mengukur
/// kecerahan, kontras, dan ketajaman — jalur yang sama dengan embedder.
class DeviceFaceAnalyzer implements FaceAnalyzer {
  final _detector = FaceFrameDetector(mode: FaceDetectorMode.fast);

  @override
  Future<bool> isAvailable() => _detector.isAvailable();

  @override
  Future<FrameAnalysis> analyze(
    Uint8List jpeg, {
    required FaceGuideTarget target,
    required bool mirrored,
    PoseLimits limits = PoseLimits.enrollment,
    bool requireTargetAngle = true,
  }) async {
    if (!await isAvailable()) {
      return _error(
        target,
        mirrored,
        limits,
        requireTargetAngle,
        'Panduan kamera tidak tersedia di perangkat ini.',
      );
    }

    final frame = decodeFaceFrame(jpeg, maxSide: _analyzeMaxSide);
    if (frame == null) {
      return _error(
        target,
        mirrored,
        limits,
        requireTargetAngle,
        'Frame kamera tidak valid.',
      );
    }
    final image = frame.image;

    try {
      final faces = await _detector.detect(image);
      if (faces.isEmpty) {
        return FrameAnalysis(
          observation: evaluateFrame(
            target: target,
            mirrored: mirrored,
            limits: limits,
            requireTargetAngle: requireTargetAngle,
          ),
          sourceAspect: frame.aspect,
        );
      }

      final index = selectGuideFace(
        boxes: [for (final face in faces) face.box],
      );
      final face = faces[index];
      final box = face.box;
      final pose = face.pose;
      final metrics = _metricsOf(face, image);

      // SEMENTARA: kalibrasi pitch di HP. Hapus setelah nilai final ditetapkan.
      if (kDebugMode) {
        debugPrint(
          'FaceCal target=${target.name} '
          'yaw=${pose?.yaw.toStringAsFixed(3)} '
          'pitch=${pose?.pitch.toStringAsFixed(3)} '
          'roll=${pose?.rollDeg.toStringAsFixed(1)} '
          'w=${box.width.toStringAsFixed(3)} '
          'h=${box.height.toStringAsFixed(3)}',
        );
      }

      return FrameAnalysis(
        observation: evaluateFrame(
          target: target,
          mirrored: mirrored,
          limits: limits,
          requireTargetAngle: requireTargetAngle,
          box: box,
          pose: pose,
          metrics: metrics,
          faceCount: faces.length,
        ),
        sourceAspect: frame.aspect,
      );
    } catch (e) {
      debugPrint('FaceAnalyzer: gagal menganalisis frame ($e).');
      return _error(
        target,
        mirrored,
        limits,
        requireTargetAngle,
        'Kamera gagal membaca frame.',
      );
    }
  }

  FrameAnalysis _error(
    FaceGuideTarget target,
    bool mirrored,
    PoseLimits limits,
    bool requireTargetAngle,
    String message,
  ) {
    return FrameAnalysis(
      observation: evaluateFrame(
        target: target,
        mirrored: mirrored,
        limits: limits,
        requireTargetAngle: requireTargetAngle,
        error: true,
        errorMessage: message,
      ),
      sourceAspect: 1,
    );
  }

  /// Kualitas diukur pada crop wajah 160x160 yang sama dengan yang dikirim ke
  /// model, setelah koreksi kemiringan kepala; dengan begitu bayangan/buram
  /// pada wajah ikut terdeteksi.
  FaceMetrics? _metricsOf(DetectedFace face, img.Image image) {
    final box = faceCropBox(
      left: face.box.left * image.width,
      top: face.box.top * image.height,
      right: (face.box.left + face.box.width) * image.width,
      bottom: (face.box.top + face.box.height) * image.height,
      imageWidth: image.width,
      imageHeight: image.height,
    );
    final crop = alignedFaceCrop(
      image: image,
      box: box,
      leftEye: face.leftEye,
      rightEye: face.rightEye,
    );
    if (crop == null) return null;
    return imageMetrics(
      crop.getBytes(order: img.ChannelOrder.rgb),
      faceInputSize,
      faceInputSize,
    );
  }

  @override
  Future<void> dispose() => _detector.dispose();
}
