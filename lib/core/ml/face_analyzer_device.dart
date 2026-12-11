import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

import 'face_analyzer.dart';
import 'face_embedder.dart' show faceCropBox, faceInputSize;
import 'face_guide.dart';

FaceAnalyzer createFaceAnalyzer() => DeviceFaceAnalyzer();

/// Sisi terpanjang frame yang dianalisis. Frame kamera penuh terlalu besar untuk
/// dianalisis tiap ~700 ms; 800 px cukup untuk wajah 18-45% lebar frame.
const _analyzeMaxSide = 800;

/// Analisis wajah di HP memakai ML Kit mode cepat.
///
/// Detektor menerima berkas gambar, jadi frame JPEG dinormalkan orientasinya
/// lebih dulu lalu ditulis ke berkas sementara. Crop 160x160 dari wajah terpilih
/// dipakai untuk mengukur kecerahan, kontras, dan ketajaman.
class DeviceFaceAnalyzer implements FaceAnalyzer {
  FaceDetector? _detector;
  Future<bool>? _ready;
  Future<void> _tail = Future<void>.value();

  @override
  Future<bool> isAvailable() => _ready ??= _load();

  Future<bool> _load() async {
    // ML Kit hanya ada di Android/iOS. Desktop dan web memakai perilaku lama.
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      _detector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.fast,
          enableLandmarks: true,
          enableContours: false,
          enableTracking: false,
          minFaceSize: 0.05,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('FaceAnalyzer: detektor tidak tersedia ($e).');
      return false;
    }
  }

  @override
  Future<FrameAnalysis> analyze(
    Uint8List jpeg, {
    required FaceGuideTarget target,
    required bool mirrored,
    PoseLimits limits = PoseLimits.enrollment,
    bool requireTargetAngle = true,
  }) {
    // Detektor tidak aman dipakai paralel; antrekan seperti embedder.
    final run = _tail.then(
      (_) => _analyze(
        jpeg,
        target: target,
        mirrored: mirrored,
        limits: limits,
        requireTargetAngle: requireTargetAngle,
      ),
    );
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  Future<FrameAnalysis> _analyze(
    Uint8List jpeg, {
    required FaceGuideTarget target,
    required bool mirrored,
    required PoseLimits limits,
    required bool requireTargetAngle,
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

    final decoded = img.decodeImage(jpeg);
    if (decoded == null) {
      return _error(
        target,
        mirrored,
        limits,
        requireTargetAngle,
        'Frame kamera tidak valid.',
      );
    }
    var image = img.bakeOrientation(decoded);
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > _analyzeMaxSide) {
      image = image.width >= image.height
          ? img.copyResize(
              image,
              width: _analyzeMaxSide,
              interpolation: img.Interpolation.linear,
            )
          : img.copyResize(
              image,
              height: _analyzeMaxSide,
              interpolation: img.Interpolation.linear,
            );
    }
    final aspect = image.width / image.height;

    final dir = await Directory.systemTemp.createTemp('panduan_');
    try {
      final file = File('${dir.path}/frame.jpg');
      await file.writeAsBytes(img.encodeJpg(image, quality: 90));
      final faces = await _detector!.processImage(
        InputImage.fromFilePath(file.path),
      );
      if (faces.isEmpty) {
        return FrameAnalysis(
          observation: evaluateFrame(
            target: target,
            mirrored: mirrored,
            limits: limits,
            requireTargetAngle: requireTargetAngle,
          ),
          sourceAspect: aspect,
        );
      }

      final width = image.width.toDouble();
      final height = image.height.toDouble();
      final boxes = [
        for (final face in faces)
          FaceBox(
            left: face.boundingBox.left / width,
            top: face.boundingBox.top / height,
            width: face.boundingBox.width / width,
            height: face.boundingBox.height / height,
          ),
      ];
      final index = selectGuideFace(boxes: boxes);
      final face = faces[index];
      final box = boxes[index];
      final pose = _poseOf(face);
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
        sourceAspect: aspect,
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
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Berkas sementara; sistem akan membersihkannya.
      }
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

  FacePose? _poseOf(Face face) {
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
    if (leftEye == null ||
        rightEye == null ||
        nose == null ||
        leftMouth == null ||
        rightMouth == null) {
      return null;
    }

    return poseFromLandmarks(
      leftEye: leftEye,
      rightEye: rightEye,
      nose: nose,
      leftMouth: leftMouth,
      rightMouth: rightMouth,
    );
  }

  /// Kualitas diukur pada crop wajah 160x160, sama seperti foto yang dikirim ke
  /// model; dengan begitu bayangan/buram pada wajah ikut terdeteksi.
  FaceMetrics? _metricsOf(Face face, img.Image image) {
    final box = faceCropBox(
      left: face.boundingBox.left,
      top: face.boundingBox.top,
      right: face.boundingBox.right,
      bottom: face.boundingBox.bottom,
      imageWidth: image.width,
      imageHeight: image.height,
    );
    final cropWidth = box.right - box.left;
    final cropHeight = box.bottom - box.top;
    if (cropWidth <= 0 || cropHeight <= 0) return null;

    final crop = img.copyResize(
      img.copyCrop(
        image,
        x: box.left,
        y: box.top,
        width: cropWidth,
        height: cropHeight,
      ),
      width: faceInputSize,
      height: faceInputSize,
      interpolation: img.Interpolation.linear,
    );
    return imageMetrics(
      crop.getBytes(order: img.ChannelOrder.rgb),
      faceInputSize,
      faceInputSize,
    );
  }

  @override
  Future<void> dispose() async {
    _detector?.close();
    _detector = null;
    _ready = null;
  }
}
