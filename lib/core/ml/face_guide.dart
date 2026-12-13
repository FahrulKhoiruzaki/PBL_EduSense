import 'dart:math' as math;
import 'dart:typed_data';

import 'face_embedder.dart' show laplacianVariance;

/// Aturan panduan kamera, diambil dari notebook 00 Bagian 7.2.
///
/// Berkas ini sengaja tidak mengimpor Flutter, ML Kit, atau kamera supaya pose,
/// pemilihan wajah, dan gerbang pengambilan foto bisa diuji tanpa perangkat.

/// Lebar kotak wajah relatif lebar frame. Rentangnya dibuat cukup lebar supaya
/// pengguna bisa memegang HP dekat wajah tanpa perlu menjulurkan tangan.
const faceGuideMinWidth = 0.20;

/// Batas atas dibuat longgar supaya HP bisa ditahan dekat wajah tanpa perlu
/// menjulurkan tangan. Wajah baru dianggap terlalu dekat bila hampir memenuhi
/// seluruh lebar frame.
const faceGuideMaxWidth = 0.72;

/// Toleransi posisi wajah terhadap pusat panduan (bagian 0-1 dari frame).
const faceGuideCenterXTolerance = 0.18;
const faceGuideCenterYTolerance = 0.20;
const faceGuideOffsetTolerance = 0.28;

/// Gerbang kualitas foto, sama dengan backend (`MIN_BRIGHTNESS`, `MIN_CONTRAST`,
/// `MIN_SHARPNESS`).
const faceGuideMinBrightness = 40.0;
const faceGuideMaxBrightness = 215.0;
const faceGuideMinContrast = 18.0;
const faceGuideMinSharpness = 15.0;

/// Koreksi pitch karena ML Kit memberi `noseBase` (pangkal hidung), sedangkan
/// notebook memakai ujung hidung MTCNN. Terlalu negatif membuat gerakan
/// "menunduk" menuntut anggukan yang dalam; nilai ini dibuat ringan supaya pose
/// bawah masih terjangkau tanpa menengadahkan HP. Hanya memengaruhi rentang
/// "tengah/atas/bawah".
const faceGuidePitchOffset = -0.06;

/// Gerbang kestabilan sebelum foto diambil otomatis.
const faceGateStableFrames = 2;
const faceGateCooldownSeconds = 1.0;
const faceGateStableTolerance = 0.035;
const faceGateChangeTolerance = 0.035;
const faceGateWidthChangeTolerance = 0.05;
const faceGatePoseChangeYawPitch = 0.05;
const faceGatePoseChangeRollDeg = 6.0;

/// Batas sudut untuk validasi registrasi/absensi (`POSE_LIMITS` di notebook).
class PoseLimits {
  const PoseLimits({
    required this.yaw,
    required this.pitch,
    required this.rollDeg,
  });

  final double yaw;
  final double pitch;
  final double rollDeg;

  static const enrollment = PoseLimits(yaw: 0.35, pitch: 0.30, rollDeg: 20);
  static const attendance = PoseLimits(yaw: 0.55, pitch: 0.40, rollDeg: 35);
}

/// Lima gerakan yang diminta. Urutan tampilan aplikasi:
/// [center, left, right, down, up] (label lama tetap dipakai).
enum FaceGuideTarget {
  center(
    chipLabel: 'Hadap lurus ke kamera',
    hint: 'Hadapkan wajah lurus ke kamera',
    shortLabel: 'lurus ke kamera',
    yawMin: -0.12,
    yawMax: 0.12,
    pitchMin: -0.12,
    pitchMax: 0.12,
  ),
  left(
    chipLabel: 'Tengok sedikit ke kiri',
    hint: 'Tengok ke KIRI Anda (putar kepala, bukan geser badan)',
    shortLabel: 'menoleh ke kiri',
    yawMin: 0.14,
    yawMax: 0.34,
    pitchMin: -0.24,
    pitchMax: 0.24,
  ),
  right(
    chipLabel: 'Tengok sedikit ke kanan',
    hint: 'Tengok ke KANAN Anda (putar kepala, bukan geser badan)',
    shortLabel: 'menoleh ke kanan',
    yawMin: -0.34,
    yawMax: -0.14,
    pitchMin: -0.24,
    pitchMax: 0.24,
  ),
  down(
    chipLabel: 'Menunduk sedikit',
    hint: 'Tundukkan kepala, lihat sedikit ke bawah',
    shortLabel: 'tunduk ke bawah',
    yawMin: -0.24,
    yawMax: 0.24,
    pitchMin: 0.10,
    pitchMax: 0.28,
  ),
  up(
    chipLabel: 'Angkat dagu sedikit',
    hint: 'Dongakkan kepala, lihat sedikit ke atas',
    shortLabel: 'dongak ke atas',
    yawMin: -0.24,
    yawMax: 0.24,
    pitchMin: -0.28,
    pitchMax: -0.10,
  );

  const FaceGuideTarget({
    required this.chipLabel,
    required this.hint,
    required this.shortLabel,
    required this.yawMin,
    required this.yawMax,
    required this.pitchMin,
    required this.pitchMax,
  });

  final String chipLabel;
  final String hint;
  final String shortLabel;
  final double yawMin;
  final double yawMax;
  final double pitchMin;
  final double pitchMax;

  /// Arah panah pada layar. Preview depan dicerminkan (seperti selfie), sehingga
  /// "menoleh ke kanan Anda" tampil sebagai panah ke kanan layar.
  FaceArrow arrow({required bool mirrored}) {
    return switch (this) {
      FaceGuideTarget.center => FaceArrow.none,
      FaceGuideTarget.up => FaceArrow.up,
      FaceGuideTarget.down => FaceArrow.down,
      FaceGuideTarget.left => mirrored ? FaceArrow.left : FaceArrow.right,
      FaceGuideTarget.right => mirrored ? FaceArrow.right : FaceArrow.left,
    };
  }
}

enum FaceArrow { none, left, right, up, down }

/// Urutan pengambilan di aplikasi; label mengikuti UI lama.
const faceEnrollmentTargets = <FaceGuideTarget>[
  FaceGuideTarget.center,
  FaceGuideTarget.left,
  FaceGuideTarget.right,
  FaceGuideTarget.down,
  FaceGuideTarget.up,
];

class FacePoint {
  const FacePoint(this.x, this.y);

  final double x;
  final double y;
}

class FacePose {
  const FacePose({
    required this.yaw,
    required this.pitch,
    required this.rollDeg,
  });

  final double yaw;
  final double pitch;
  final double rollDeg;
}

/// Hitung yaw/pitch (rasio) dan roll (derajat) dari lima titik wajah.
///
/// Rumus sama dengan `pose_from_landmarks` notebook. Mata diurutkan kiri-ke-kanan
/// pada gambar agar roll tidak melompat 180 derajat. [pitchOffset] menyesuaikan
/// perbedaan titik hidung ML Kit vs MTCNN.
FacePose? poseFromLandmarks({
  required FacePoint leftEye,
  required FacePoint rightEye,
  required FacePoint nose,
  required FacePoint leftMouth,
  required FacePoint rightMouth,
  double pitchOffset = faceGuidePitchOffset,
}) {
  final leftFirst = leftEye.x <= rightEye.x;
  final firstEye = leftFirst ? leftEye : rightEye;
  final secondEye = leftFirst ? rightEye : leftEye;
  final eyeMid = FacePoint(
    (firstEye.x + secondEye.x) / 2,
    (firstEye.y + secondEye.y) / 2,
  );
  final eyeDistance = math.sqrt(
    math.pow(secondEye.x - firstEye.x, 2) +
        math.pow(secondEye.y - firstEye.y, 2),
  );
  final mouthMid = FacePoint(
    (leftMouth.x + rightMouth.x) / 2,
    (leftMouth.y + rightMouth.y) / 2,
  );
  final faceHeight = mouthMid.y - eyeMid.y;
  if (eyeDistance < 1 || faceHeight < 1) return null;

  final yaw = (nose.x - eyeMid.x) / eyeDistance;
  final pitch =
      (nose.y - (eyeMid.y + 0.5 * faceHeight)) / faceHeight + pitchOffset;
  final rollDeg =
      math.atan2(secondEye.y - firstEye.y, secondEye.x - firstEye.x) *
      180 /
      math.pi;
  return FacePose(yaw: yaw, pitch: pitch, rollDeg: rollDeg);
}

/// Masalah pose umum terhadap [limits]; `null` bila masih dalam batas.
String? poseProblem(FacePose? pose, PoseLimits limits) {
  if (pose == null) return 'Landmark wajah tidak lengkap';
  if (pose.rollDeg.abs() > limits.rollDeg) {
    return 'Tegakkan kepala (jangan miring)';
  }
  if (pose.yaw.abs() > limits.yaw || pose.pitch.abs() > limits.pitch) {
    return 'Hadapkan wajah lurus ke kamera';
  }
  return null;
}

/// Masalah sudut terhadap target gerakan; `null` bila sudah pas.
String? targetAngleProblem(
  FacePose? pose,
  FaceGuideTarget target, {
  PoseLimits limits = PoseLimits.enrollment,
}) {
  if (pose == null) return 'Hadapkan wajah lurus ke kamera';

  final yaw = pose.yaw;
  final pitch = pose.pitch;
  if (pose.rollDeg.abs() > limits.rollDeg) {
    return 'Tegakkan kepala (jangan miring)';
  }

  if (yaw < target.yawMin || yaw > target.yawMax) {
    switch (target) {
      case FaceGuideTarget.right:
        return yaw > target.yawMax
            ? 'Hadapkan wajah lebih ke KANAN Anda'
            : 'Kurangi sedikit, kembali ke tengah';
      case FaceGuideTarget.left:
        return yaw < target.yawMin
            ? 'Hadapkan wajah lebih ke KIRI Anda'
            : 'Kurangi sedikit, kembali ke tengah';
      case FaceGuideTarget.up:
      case FaceGuideTarget.down:
        if (yaw.abs() > math.max(target.yawMin.abs(), target.yawMax.abs())) {
          return 'Hadapkan wajah lurus dulu';
        }
      case FaceGuideTarget.center:
        break;
    }
    return yaw > 0
        ? 'Hadapkan wajah sedikit ke KANAN Anda'
        : 'Hadapkan wajah sedikit ke KIRI Anda';
  }

  if (pitch < target.pitchMin || pitch > target.pitchMax) {
    switch (target) {
      case FaceGuideTarget.up:
        return pitch > target.pitchMax
            ? 'Dongakkan kepala lebih ke atas'
            : 'Kurangi sedikit, kembali ke tengah';
      case FaceGuideTarget.down:
        return pitch < target.pitchMin
            ? 'Tundukkan kepala lebih ke bawah'
            : 'Kurangi sedikit, kembali ke tengah';
      case FaceGuideTarget.left:
      case FaceGuideTarget.right:
        if (pitch.abs() >
            math.max(target.pitchMin.abs(), target.pitchMax.abs())) {
          return 'Jaga wajah tetap sejajar';
        }
      case FaceGuideTarget.center:
        break;
    }
    return pitch > 0
        ? 'Angkat dagu sedikit (lihat ke atas)'
        : 'Turunkan dagu sedikit (lihat ke bawah)';
  }
  return null;
}

/// Kotak wajah ternormalisasi (0-1) terhadap frame yang dianalisis.
class FaceBox {
  const FaceBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  double get centerX => left + width / 2;
  double get centerY => top + height / 2;
}

/// Pilih wajah yang paling dekat pusat panduan, bukan yang terbesar.
///
/// Wajah sangat kecil (biasanya orang di latar belakang) diberi penalti.
/// [weights] biasanya probabilitas/kepercayaan detektor; dipakai hanya untuk
/// memecah nilai yang sama.
int selectGuideFace({required List<FaceBox> boxes, List<double>? weights}) {
  if (boxes.isEmpty) return 0;
  var best = 0;
  var bestScore = double.infinity;
  var bestWeight = double.negativeInfinity;

  for (var i = 0; i < boxes.length; i++) {
    final box = boxes[i];
    final distance = math.sqrt(
      math.pow(box.centerX - 0.5, 2) + math.pow(box.centerY - 0.5, 2),
    );
    final small = box.width < faceGuideMinWidth * 0.6;
    final score =
        distance - 0.20 * math.min(box.width, 0.5) + (small ? 0.35 : 0.0);
    final weight = weights != null && i < weights.length ? weights[i] : 0.0;

    if (score < bestScore || (score == bestScore && weight > bestWeight)) {
      best = i;
      bestScore = score;
      bestWeight = weight;
    }
  }
  return best;
}

class FaceMetrics {
  const FaceMetrics({
    required this.brightness,
    required this.contrast,
    required this.sharpness,
  });

  final double brightness;
  final double contrast;
  final double sharpness;
}

/// Rata-rata, simpangan baku, dan variansi Laplacian dari piksel RGB.
FaceMetrics imageMetrics(Uint8List rgb, int width, int height) {
  if (width < 3 || height < 3 || rgb.length < width * height * 3) {
    return const FaceMetrics(brightness: 0, contrast: 0, sharpness: 0);
  }

  final gray = Float64List(width * height);
  for (var i = 0, p = 0; i < gray.length; i++, p += 3) {
    gray[i] = (rgb[p] * 299 + rgb[p + 1] * 587 + rgb[p + 2] * 114) / 1000;
  }

  var sum = 0.0;
  for (final value in gray) {
    sum += value;
  }
  final mean = sum / gray.length;
  var squares = 0.0;
  for (final value in gray) {
    squares += (value - mean) * (value - mean);
  }

  return FaceMetrics(
    brightness: mean,
    contrast: math.sqrt(squares / gray.length),
    sharpness: laplacianVariance(rgb, width, height),
  );
}

enum FaceStatus {
  ok,
  noFace,
  faceTooSmall,
  faceTooClose,
  offCenter,
  targetAngle,
  badCrop,
  dark,
  bright,
  lowContrast,
  blurry,
  error,
}

/// Hasil satu frame kamera: status, pesan yang bisa ditindaklanjuti, kotak wajah,
/// pose, dan metrik kualitas.
class FaceObservation {
  const FaceObservation({
    required this.ok,
    required this.status,
    required this.instruction,
    required this.target,
    required this.arrow,
    this.box,
    this.pose,
    this.metrics,
    this.faceCount = 0,
  });

  final bool ok;
  final FaceStatus status;
  final String instruction;
  final FaceGuideTarget target;
  final FaceArrow arrow;
  final FaceBox? box;
  final FacePose? pose;
  final FaceMetrics? metrics;
  final int faceCount;
}

FaceObservation _observation({
  required FaceGuideTarget target,
  required bool mirrored,
  required FaceStatus status,
  required String instruction,
  FaceBox? box,
  FacePose? pose,
  FaceMetrics? metrics,
  int faceCount = 0,
}) {
  return FaceObservation(
    ok: status == FaceStatus.ok,
    status: status,
    instruction: instruction,
    target: target,
    arrow: target.arrow(mirrored: mirrored),
    box: box,
    pose: pose,
    metrics: metrics,
    faceCount: faceCount,
  );
}

String? _positionProblem(FaceBox box, bool mirrored, FaceGuideTarget target) {
  final screenX = mirrored ? 1.0 - box.centerX : box.centerX;
  final horizontal = screenX - 0.5;
  final vertical = box.centerY - 0.5;

  if (target == FaceGuideTarget.center) {
    if (horizontal.abs() > faceGuideCenterXTolerance) {
      return horizontal < 0
          ? 'Geser wajah ke kanan layar'
          : 'Geser wajah ke kiri layar';
    }
    if (vertical.abs() > faceGuideCenterYTolerance) {
      return vertical < 0 ? 'Turunkan wajah sedikit' : 'Naikkan wajah sedikit';
    }
    return null;
  }

  if (horizontal.abs() > faceGuideOffsetTolerance ||
      vertical.abs() > faceGuideOffsetTolerance) {
    return 'Posisikan wajah di dalam panduan kepala';
  }
  return null;
}

/// Masalah kualitas crop wajah beserta status yang cocok untuk overlay.
///
/// Dipakai bersama oleh analyzer (petunjuk di layar) dan embedder (menolak
/// embedding), sehingga foto yang diterima/ditolak di layar sama dengan yang
/// diterima/ditolak model. `null` berarti lolos semua gerbang.
(FaceStatus, String)? faceQualityProblem(FaceMetrics? metrics) {
  if (metrics == null) {
    return (FaceStatus.badCrop, 'Wajah belum terbaca jelas');
  }
  if (metrics.brightness < faceGuideMinBrightness) {
    return (FaceStatus.dark, 'Cari cahaya yang lebih terang');
  }
  if (metrics.brightness > faceGuideMaxBrightness) {
    return (FaceStatus.bright, 'Kurangi cahaya langsung ke wajah');
  }
  if (metrics.contrast < faceGuideMinContrast) {
    return (FaceStatus.lowContrast, 'Cari latar belakang yang lebih kontras');
  }
  if (metrics.sharpness < faceGuideMinSharpness) {
    return (FaceStatus.blurry, 'Tahan posisi, gambar sedikit buram');
  }
  return null;
}

/// Validasi satu frame. Urutannya mengikuti `analyze_camera_frame` notebook:
/// ukuran wajah, posisi, sudut, lalu kualitas foto.
FaceObservation evaluateFrame({
  required FaceGuideTarget target,
  required bool mirrored,
  PoseLimits limits = PoseLimits.enrollment,
  bool requireTargetAngle = true,
  FaceBox? box,
  FacePose? pose,
  FaceMetrics? metrics,
  int faceCount = 0,
  bool error = false,
  String errorMessage = '',
}) {
  if (error) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: FaceStatus.error,
      instruction: errorMessage.isEmpty
          ? 'Kamera gagal membaca frame'
          : errorMessage,
    );
  }
  if (box == null) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: FaceStatus.noFace,
      instruction: target.hint,
    );
  }

  final width = box.width;
  if (width < faceGuideMinWidth) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: FaceStatus.faceTooSmall,
      instruction: 'Mendekat ke kamera',
      box: box,
      pose: pose,
      metrics: metrics,
      faceCount: faceCount,
    );
  }
  if (width > faceGuideMaxWidth) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: FaceStatus.faceTooClose,
      instruction: 'Mundur sedikit dari kamera',
      box: box,
      pose: pose,
      metrics: metrics,
      faceCount: faceCount,
    );
  }

  final position = _positionProblem(box, mirrored, target);
  if (position != null) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: FaceStatus.offCenter,
      instruction: position,
      box: box,
      pose: pose,
      metrics: metrics,
      faceCount: faceCount,
    );
  }

  final angle = requireTargetAngle
      ? targetAngleProblem(pose, target, limits: limits)
      : poseProblem(pose, limits);
  if (angle != null) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: FaceStatus.targetAngle,
      instruction: angle,
      box: box,
      pose: pose,
      metrics: metrics,
      faceCount: faceCount,
    );
  }

  final quality = faceQualityProblem(metrics);
  if (quality != null) {
    return _observation(
      target: target,
      mirrored: mirrored,
      status: quality.$1,
      instruction: quality.$2,
      box: box,
      pose: pose,
      metrics: metrics,
      faceCount: faceCount,
    );
  }

  return _observation(
    target: target,
    mirrored: mirrored,
    status: FaceStatus.ok,
    instruction: 'Posisi bagus, tahan sebentar...',
    box: box,
    pose: pose,
    metrics: metrics,
    faceCount: faceCount,
  );
}

/// Hasil analisis satu frame beserta aspek gambar sumber (lebar/tinggi).
///
/// Overlay memakai [sourceAspect] untuk memetakan koordinat wajah ke preview
/// yang memakai `BoxFit.cover`.
class FrameAnalysis {
  const FrameAnalysis({required this.observation, required this.sourceAspect});

  final FaceObservation observation;
  final double sourceAspect;
}

enum FaceGateState { adjust, ok, captured }

class CaptureDecision {
  const CaptureDecision({
    required this.capture,
    required this.progress,
    required this.message,
    required this.status,
  });

  final bool capture;
  final double progress;
  final String message;
  final FaceGateState status;
}

/// Gerbang kestabilan + pengambilan foto otomatis, port dari `CaptureGate`.
class CaptureGate {
  CaptureGate({
    this.stableFrames = faceGateStableFrames,
    this.cooldown = faceGateCooldownSeconds,
    this.stableTolerance = faceGateStableTolerance,
    this.changeTolerance = faceGateChangeTolerance,
  });

  final int stableFrames;
  final double cooldown;
  final double stableTolerance;
  final double changeTolerance;

  int count = 0;
  int captured = 0;
  FaceBox? _lastBox;
  FaceBox? _lastCaptureBox;
  FacePose? _lastCapturePose;
  double _lastCaptureTime = -1e9;

  void reset() {
    count = 0;
    _lastBox = null;
  }

  CaptureDecision update(FaceObservation observation, {required double now}) {
    if (!observation.ok || observation.box == null) {
      reset();
      return CaptureDecision(
        capture: false,
        progress: 0,
        message: observation.instruction.isEmpty
            ? 'Posisikan wajah'
            : observation.instruction,
        status: FaceGateState.adjust,
      );
    }

    final box = observation.box!;
    final last = _lastBox;
    if (last != null) {
      final moved = _distance(box, last);
      final resized = (box.width - last.width).abs();
      if (moved > stableTolerance || resized > faceGateWidthChangeTolerance) {
        count = 0;
        _lastBox = box;
        return const CaptureDecision(
          capture: false,
          progress: 0,
          message: 'Tahan posisi sebentar...',
          status: FaceGateState.adjust,
        );
      }
    }

    count++;
    _lastBox = box;
    final progress = math.min(1.0, count / math.max(1, stableFrames));
    if (progress < 1.0) {
      return CaptureDecision(
        capture: false,
        progress: progress,
        message: 'Tahan posisi... ($count/$stableFrames)',
        status: FaceGateState.ok,
      );
    }

    if (now - _lastCaptureTime < cooldown) {
      return const CaptureDecision(
        capture: false,
        progress: 1,
        message: 'Sebentar, menyiapkan foto berikutnya...',
        status: FaceGateState.ok,
      );
    }

    final lastCapture = _lastCaptureBox;
    if (lastCapture != null && captured > 0) {
      final moved = _distance(box, lastCapture);
      final resized = (box.width - lastCapture.width).abs();
      var poseMoved = false;
      final oldPose = _lastCapturePose;
      final pose = observation.pose;
      if (oldPose != null && pose != null) {
        poseMoved =
            (pose.yaw - oldPose.yaw).abs() >= faceGatePoseChangeYawPitch ||
            (pose.pitch - oldPose.pitch).abs() >= faceGatePoseChangeYawPitch ||
            (pose.rollDeg - oldPose.rollDeg).abs() >= faceGatePoseChangeRollDeg;
      }
      if (moved < changeTolerance &&
          resized < faceGateWidthChangeTolerance &&
          !poseMoved) {
        return const CaptureDecision(
          capture: false,
          progress: 1,
          message: 'Foto tersimpan. Ubah sedikit sudut wajah.',
          status: FaceGateState.ok,
        );
      }
    }

    count = 0;
    _lastCaptureBox = box;
    _lastCapturePose = observation.pose;
    _lastCaptureTime = now;
    captured++;
    return const CaptureDecision(
      capture: true,
      progress: 1,
      message: 'Foto tersimpan!',
      status: FaceGateState.captured,
    );
  }

  static double _distance(FaceBox a, FaceBox b) {
    return math.sqrt(
      math.pow(a.centerX - b.centerX, 2) + math.pow(a.centerY - b.centerY, 2),
    );
  }
}

/// Frame stabil yang dibutuhkan tiap langkah tantangan gerakan absensi.
const faceLivenessFramesPerStep = 2;

/// Batas waktu menyelesaikan tantangan gerakan sebelum pindai dianggap gagal.
const faceLivenessTimeout = Duration(seconds: 12);

/// Urutan tantangan anti-spoofing untuk absensi: menoleh ke satu sisi, lalu
/// kembali lurus. Foto/dokumen statis yang dihadapkan ke kamera tidak bisa
/// menoleh, sehingga tidak lolos.
///
/// Ini liveness aktif sederhana, bukan anti-spoofing tingkat lanjut (kedipan,
/// tekstur kulit, dan depth tidak diperiksa).
List<FaceGuideTarget> livenessSteps({required bool turnLeft}) {
  return [
    turnLeft ? FaceGuideTarget.left : FaceGuideTarget.right,
    FaceGuideTarget.center,
  ];
}

/// Hasil satu pembaruan [LivenessChallenge].
class LivenessUpdate {
  const LivenessUpdate({
    required this.passed,
    required this.stepChanged,
    required this.target,
    required this.progress,
    required this.message,
  });

  /// Seluruh langkah tantangan sudah selesai.
  final bool passed;

  /// Pembaruan ini menyelesaikan satu langkah; layar dapat menampilkan petunjuk
  /// langkah berikutnya.
  final bool stepChanged;

  /// Gerakan yang diminta sekarang (langkah terakhir bila sudah lulus).
  final FaceGuideTarget target;

  final double progress;
  final String message;
}

/// Tantangan gerakan berurutan: tiap langkah harus pas (sudut wajah sesuai
/// target) dan stabil beberapa frame sebelum lanjut. Langkah pertama biasanya
/// menoleh, langkah terakhir lurus ke kamera sehingga foto yang dikirim ke
/// model adalah wajah tegak.
///
/// Kestabilan memakai toleransi gerak yang sama dengan [CaptureGate], jadi
/// tantangan ini menggantikan gerbang kestabilan untuk absensi.
class LivenessChallenge {
  LivenessChallenge({
    required List<FaceGuideTarget> steps,
    this.framesPerStep = faceLivenessFramesPerStep,
  }) : assert(steps.isNotEmpty),
       _steps = List<FaceGuideTarget>.unmodifiable(steps);

  final List<FaceGuideTarget> _steps;
  final int framesPerStep;

  int _index = 0;
  int _count = 0;
  FaceBox? _lastBox;

  bool get passed => _index >= _steps.length;

  FaceGuideTarget get target => _steps[math.min(_index, _steps.length - 1)];

  double get progress =>
      passed ? 1.0 : (_index + _count / framesPerStep) / _steps.length;

  LivenessUpdate update(FaceObservation observation) {
    if (passed) {
      return LivenessUpdate(
        passed: true,
        stepChanged: false,
        target: _steps.last,
        progress: 1,
        message: 'Verifikasi gerakan selesai.',
      );
    }

    final idle = observation.instruction.isEmpty
        ? target.hint
        : observation.instruction;
    if (!observation.ok || observation.box == null) {
      _count = 0;
      _lastBox = null;
      return LivenessUpdate(
        passed: false,
        stepChanged: false,
        target: target,
        progress: progress,
        message: idle,
      );
    }

    final box = observation.box!;
    final last = _lastBox;
    _lastBox = box;
    if (last != null && _distance(box, last) > faceGateStableTolerance) {
      _count = 0;
      return LivenessUpdate(
        passed: false,
        stepChanged: false,
        target: target,
        progress: progress,
        message: 'Tahan posisi sebentar...',
      );
    }

    _count++;
    if (_count >= framesPerStep) {
      _index++;
      _count = 0;
      _lastBox = null;
      final done = passed;
      return LivenessUpdate(
        passed: done,
        stepChanged: true,
        target: target,
        progress: progress,
        message: done ? 'Verifikasi gerakan selesai.' : target.hint,
      );
    }

    return LivenessUpdate(
      passed: false,
      stepChanged: false,
      target: target,
      progress: progress,
      message: 'Tahan posisi... ($_count/$framesPerStep)',
    );
  }

  static double _distance(FaceBox a, FaceBox b) {
    return math.sqrt(
      math.pow(a.centerX - b.centerX, 2) + math.pow(a.centerY - b.centerY, 2),
    );
  }
}
