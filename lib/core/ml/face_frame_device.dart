import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

import 'face_guide.dart';

/// Deteksi wajah ML Kit yang dipakai bersama analyzer dan embedder.
///
/// Sebelumnya kedua jalur punya salinan kode tulis-berkas-sementara, pemetaan
/// kotak, dan perhitungan pose yang sama. Semua itu kini di sini, sehingga
/// wajah yang divalidasi overlay persis wajah yang di-crop untuk model.

/// Satu wajah hasil detektor: kotak ternormalisasi (0-1), pose, dan posisi mata
/// dalam piksel gambar yang dianalisis.
class DetectedFace {
  const DetectedFace({
    required this.box,
    this.pose,
    this.leftEye,
    this.rightEye,
  });

  final FaceBox box;
  final FacePose? pose;
  final FacePoint? leftEye;
  final FacePoint? rightEye;
}

/// Pembungkus [FaceDetector] dengan antrean internal (ML Kit tidak aman
/// dipakai paralel) dan pembersihan berkas sementara.
class FaceFrameDetector {
  FaceFrameDetector({
    required this.mode,
    this.enableTracking = false,
    this.minFaceSize = 0.05,
  });

  final FaceDetectorMode mode;
  final bool enableTracking;
  final double minFaceSize;

  FaceDetector? _detector;
  Future<bool>? _ready;
  Future<void> _tail = Future<void>.value();

  Future<bool> isAvailable() => _ready ??= _load();

  Future<bool> _load() async {
    // ML Kit hanya ada di Android/iOS. Desktop dan web memakai server.
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      _detector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: mode,
          enableLandmarks: true,
          enableContours: false,
          enableTracking: enableTracking,
          minFaceSize: minFaceSize,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('FaceFrameDetector: detektor tidak tersedia ($e).');
      return false;
    }
  }

  /// Deteksi semua wajah pada [image]. Pemanggilan diantrekan.
  Future<List<DetectedFace>> detect(img.Image image) {
    final run = _tail.then((_) => _detect(image));
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  Future<List<DetectedFace>> _detect(img.Image image) async {
    if (!await isAvailable()) return const [];

    final dir = await Directory.systemTemp.createTemp('wajah_');
    try {
      final file = File('${dir.path}/frame.jpg');
      await file.writeAsBytes(img.encodeJpg(image, quality: 92));
      final faces = await _detector!.processImage(
        InputImage.fromFilePath(file.path),
      );
      final width = image.width.toDouble();
      final height = image.height.toDouble();
      return [for (final face in faces) _convert(face, width, height)];
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Berkas sementara; sistem akan membersihkannya.
      }
    }
  }

  DetectedFace _convert(Face face, double width, double height) {
    FacePoint? point(FaceLandmarkType type) {
      final landmark = face.landmarks[type];
      if (landmark == null) return null;
      return FacePoint(
        landmark.position.x.toDouble(),
        landmark.position.y.toDouble(),
      );
    }

    final leftEye = point(FaceLandmarkType.leftEye);
    final rightEye = point(FaceLandmarkType.rightEye);
    final nose = point(FaceLandmarkType.noseBase);
    final leftMouth = point(FaceLandmarkType.leftMouth);
    final rightMouth = point(FaceLandmarkType.rightMouth);
    final pose = leftEye == null ||
            rightEye == null ||
            nose == null ||
            leftMouth == null ||
            rightMouth == null
        ? null
        : poseFromLandmarks(
            leftEye: leftEye,
            rightEye: rightEye,
            nose: nose,
            leftMouth: leftMouth,
            rightMouth: rightMouth,
          );

    final box = face.boundingBox;
    return DetectedFace(
      box: FaceBox(
        left: box.left / width,
        top: box.top / height,
        width: box.width / width,
        height: box.height / height,
      ),
      pose: pose,
      leftEye: leftEye,
      rightEye: rightEye,
    );
  }

  Future<void> dispose() async {
    _detector?.close();
    _detector = null;
    _ready = null;
  }
}
