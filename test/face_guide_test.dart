import 'dart:typed_data';
import 'dart:ui' show Rect, Size;

import 'package:edu_sense/core/ml/face_guide.dart';
import 'package:edu_sense/features/guru/widgets/face_guide_overlay.dart';
import 'package:flutter_test/flutter_test.dart';

FaceObservation _good({
  FaceGuideTarget target = FaceGuideTarget.center,
  FaceBox? box,
  FacePose pose = const FacePose(yaw: 0, pitch: 0, rollDeg: 0),
  FaceMetrics metrics = const FaceMetrics(
    brightness: 120,
    contrast: 40,
    sharpness: 60,
  ),
  bool mirrored = false,
  PoseLimits limits = PoseLimits.enrollment,
  bool requireTargetAngle = true,
}) {
  return evaluateFrame(
    target: target,
    mirrored: mirrored,
    limits: limits,
    requireTargetAngle: requireTargetAngle,
    box: box ?? const FaceBox(left: 0.35, top: 0.35, width: 0.3, height: 0.4),
    pose: pose,
    metrics: metrics,
  );
}

void main() {
  group('faceGuideRect', () {
    test('bingkai lebar dan tetap menyisakan tepi atas-bawah', () {
      final rect = faceGuideRect(const Size(300, 400));
      expect(rect.width, closeTo(240, 0.01));
      expect(rect.height, closeTo(307.69, 0.01));
      expect(rect.top, greaterThan(40));
      expect(rect.bottom, lessThan(360));
    });
  });

  group('faceBoxRect', () {
    // Perbandingan toleran: pemetaan BoxFit.cover memakai pembagian pecahan.
    void expectRect(Rect? actual, Rect expected) {
      expect(actual, isNotNull);
      expect(actual!.left, closeTo(expected.left, 0.01));
      expect(actual.top, closeTo(expected.top, 0.01));
      expect(actual.right, closeTo(expected.right, 0.01));
      expect(actual.bottom, closeTo(expected.bottom, 0.01));
    }

    test('memetakan BoxFit.cover saat sumber lebih lebar dari preview', () {
      const box = FaceBox(left: 0.1, top: 0.1, width: 0.3, height: 0.2);
      final rect = faceBoxRect(
        box,
        const Size(300, 400),
        sourceAspect: 1,
        mirrored: false,
      );
      expectRect(rect, const Rect.fromLTRB(-10, 40, 110, 120));

      final mirrored = faceBoxRect(
        box,
        const Size(300, 400),
        sourceAspect: 1,
        mirrored: true,
      );
      expectRect(mirrored, const Rect.fromLTRB(190, 40, 310, 120));
    });

    test('memetakan BoxFit.cover saat sumber lebih tinggi dari preview', () {
      const box = FaceBox(left: 0.2, top: 0.2, width: 0.4, height: 0.2);
      final rect = faceBoxRect(
        box,
        const Size(300, 400),
        sourceAspect: 0.5,
        mirrored: false,
      );
      expectRect(rect, const Rect.fromLTRB(60, 20, 180, 140));
    });

    test('mengembalikan null untuk aspek tidak valid', () {
      expect(
        faceBoxRect(
          const FaceBox(left: 0.1, top: 0.1, width: 0.3, height: 0.3),
          const Size(300, 400),
          sourceAspect: 0,
          mirrored: false,
        ),
        isNull,
      );
    });
  });

  group('poseFromLandmarks', () {
    const eyeA = FacePoint(40, 50);
    const eyeB = FacePoint(60, 50);
    const mouthA = FacePoint(42, 70);
    const mouthB = FacePoint(58, 70);

    test('wajah lurus menghasilkan yaw/pitch/roll nol', () {
      final pose = poseFromLandmarks(
        leftEye: eyeA,
        rightEye: eyeB,
        nose: const FacePoint(50, 60),
        leftMouth: mouthA,
        rightMouth: mouthB,
        pitchOffset: 0,
      )!;
      expect(pose.yaw, closeTo(0, 1e-12));
      expect(pose.pitch, closeTo(0, 1e-12));
      expect(pose.rollDeg, closeTo(0, 1e-12));
    });

    test('hidung bergeser membentuk yaw sesuai rumus notebook', () {
      final pose = poseFromLandmarks(
        leftEye: eyeA,
        rightEye: eyeB,
        nose: const FacePoint(54, 60),
        leftMouth: mouthA,
        rightMouth: mouthB,
        pitchOffset: 0,
      )!;
      expect(pose.yaw, closeTo(0.2, 1e-12));
    });

    test('urutan mata tidak mengubah yaw/pitch maupun roll', () {
      final normal = poseFromLandmarks(
        leftEye: eyeA,
        rightEye: eyeB,
        nose: const FacePoint(54, 62),
        leftMouth: mouthA,
        rightMouth: mouthB,
        pitchOffset: 0,
      )!;
      final swapped = poseFromLandmarks(
        leftEye: eyeB,
        rightEye: eyeA,
        nose: const FacePoint(54, 62),
        leftMouth: mouthB,
        rightMouth: mouthA,
        pitchOffset: 0,
      )!;
      expect(swapped.yaw, closeTo(normal.yaw, 1e-12));
      expect(swapped.pitch, closeTo(normal.pitch, 1e-12));
      expect(swapped.rollDeg, closeTo(normal.rollDeg, 1e-12));
      expect(swapped.rollDeg, closeTo(0, 1e-12));
    });

    test('kepala miring menghasilkan roll dalam derajat', () {
      final pose = poseFromLandmarks(
        leftEye: const FacePoint(40, 40),
        rightEye: const FacePoint(60, 50),
        nose: const FacePoint(50, 60),
        leftMouth: mouthA,
        rightMouth: mouthB,
        pitchOffset: 0,
      )!;
      expect(pose.rollDeg, closeTo(26.565, 0.01));
    });

    test('offset pitch dipakai untuk menyesuaikan titik hidung ML Kit', () {
      final pose = poseFromLandmarks(
        leftEye: eyeA,
        rightEye: eyeB,
        nose: const FacePoint(50, 60),
        leftMouth: mouthA,
        rightMouth: mouthB,
      )!;
      expect(pose.pitch, closeTo(faceGuidePitchOffset, 1e-12));
    });

    test('landmark terlalu rapat ditolak', () {
      expect(
        poseFromLandmarks(
          leftEye: const FacePoint(50, 50),
          rightEye: const FacePoint(50.5, 50),
          nose: const FacePoint(50, 55),
          leftMouth: mouthA,
          rightMouth: mouthB,
        ),
        isNull,
      );
      expect(
        poseFromLandmarks(
          leftEye: eyeA,
          rightEye: eyeB,
          nose: const FacePoint(50, 50),
          leftMouth: const FacePoint(42, 50.5),
          rightMouth: const FacePoint(58, 50.5),
        ),
        isNull,
      );
    });
  });

  group('targetAngleProblem', () {
    FacePose pose(double yaw, double pitch, [double roll = 0]) =>
        FacePose(yaw: yaw, pitch: pitch, rollDeg: roll);

    test('setiap target menerima sudut di dalam rentangnya', () {
      expect(targetAngleProblem(pose(0, 0), FaceGuideTarget.center), isNull);
      expect(targetAngleProblem(pose(0.2, 0), FaceGuideTarget.left), isNull);
      expect(targetAngleProblem(pose(-0.2, 0), FaceGuideTarget.right), isNull);
      expect(targetAngleProblem(pose(0, 0.2), FaceGuideTarget.down), isNull);
      expect(targetAngleProblem(pose(0, -0.2), FaceGuideTarget.up), isNull);
    });

    test('target tengah menolak yaw dan pitch di luar rentang', () {
      expect(
        targetAngleProblem(pose(0.2, 0), FaceGuideTarget.center),
        contains('KANAN'),
      );
      expect(
        targetAngleProblem(pose(-0.2, 0), FaceGuideTarget.center),
        contains('KIRI'),
      );
      expect(
        targetAngleProblem(pose(0, 0.2), FaceGuideTarget.center),
        contains('dagu'),
      );
    });

    test('target kiri/kanan memberi arahan yang benar', () {
      expect(
        targetAngleProblem(pose(0.05, 0), FaceGuideTarget.left),
        contains('KIRI'),
      );
      expect(
        targetAngleProblem(pose(0.4, 0), FaceGuideTarget.left),
        contains('Kurangi'),
      );
      expect(
        targetAngleProblem(pose(-0.05, 0), FaceGuideTarget.right),
        contains('KANAN'),
      );
      expect(
        targetAngleProblem(pose(-0.4, 0), FaceGuideTarget.right),
        contains('Kurangi'),
      );
    });

    test('target atas/bawah memberi arahan yang benar', () {
      expect(
        targetAngleProblem(pose(0, -0.05), FaceGuideTarget.up),
        contains('Dongakkan'),
      );
      expect(
        targetAngleProblem(pose(0, 0.05), FaceGuideTarget.down),
        contains('Tundukkan'),
      );
    });

    test('kepala miring selalu ditolak lebih dulu', () {
      expect(
        targetAngleProblem(pose(0.2, 0, 25), FaceGuideTarget.left),
        contains('Tegakkan'),
      );
    });

    test('batas absensi lebih longgar daripada registrasi', () {
      expect(poseProblem(pose(0.4, 0.2), PoseLimits.attendance), isNull);
      expect(poseProblem(pose(0.4, 0.2), PoseLimits.enrollment), isNotNull);
    });
  });

  group('selectGuideFace', () {
    test('memilih wajah terdekat pusat, bukan yang terbesar', () {
      final boxes = [
        const FaceBox(left: 0.48, top: 0.48, width: 0.15, height: 0.15),
        const FaceBox(left: 0.05, top: 0.05, width: 0.5, height: 0.5),
      ];
      expect(selectGuideFace(boxes: boxes), 0);
    });

    test('wajah sangat kecil di latar belakang kena penalti', () {
      final boxes = [
        const FaceBox(left: 0.495, top: 0.495, width: 0.05, height: 0.05),
        const FaceBox(left: 0.3, top: 0.3, width: 0.25, height: 0.35),
      ];
      expect(selectGuideFace(boxes: boxes), 1);
    });

    test('probabilitas hanya dipakai untuk memecah skor yang sama', () {
      final boxes = [
        const FaceBox(left: 0.35, top: 0.35, width: 0.3, height: 0.4),
        const FaceBox(left: 0.35, top: 0.35, width: 0.3, height: 0.4),
      ];
      expect(selectGuideFace(boxes: boxes, weights: [0.7, 0.95]), 1);
    });
  });

  group('imageMetrics', () {
    test('gambar rata: terang sesuai nilai, kontras dan ketajaman nol', () {
      final rgb = Uint8List(32 * 32 * 3)..fillRange(0, 32 * 32 * 3, 128);
      final metrics = imageMetrics(rgb, 32, 32);
      expect(metrics.brightness, closeTo(128, 0.001));
      expect(metrics.contrast, closeTo(0, 1e-9));
      expect(metrics.sharpness, closeTo(0, 1e-9));
    });

    test('papan catur kontras tinggi dan tajam', () {
      const w = 32, h = 32;
      final rgb = Uint8List(w * h * 3);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final v = (x + y).isEven ? 255 : 0;
          final i = (y * w + x) * 3;
          rgb[i] = rgb[i + 1] = rgb[i + 2] = v;
        }
      }
      final metrics = imageMetrics(rgb, w, h);
      expect(metrics.brightness, closeTo(127.5, 0.5));
      expect(metrics.contrast, greaterThan(100));
      expect(metrics.sharpness, greaterThan(faceGuideMinSharpness * 100));
    });

    test('data terlalu kecil tidak error', () {
      final metrics = imageMetrics(Uint8List(4), 1, 1);
      expect(metrics.brightness, 0);
      expect(metrics.contrast, 0);
      expect(metrics.sharpness, 0);
    });
  });

  group('evaluateFrame', () {
    test('tanpa wajah', () {
      final result = evaluateFrame(
        target: FaceGuideTarget.center,
        mirrored: false,
      );
      expect(result.ok, isFalse);
      expect(result.status, FaceStatus.noFace);
      expect(result.instruction, FaceGuideTarget.center.hint);
    });

    test('wajah terlalu jauh atau terlalu dekat', () {
      final far = _good(
        box: const FaceBox(left: 0.4, top: 0.4, width: 0.1, height: 0.2),
      );
      expect(far.status, FaceStatus.faceTooSmall);
      expect(far.instruction, contains('Mendekat'));

      final close = _good(
        box: const FaceBox(left: 0.1, top: 0.1, width: 0.8, height: 0.8),
      );
      expect(close.status, FaceStatus.faceTooClose);
      expect(close.instruction, contains('Mundur'));
    });

    test('wajah di luar pusat panduan diberi arahan geser', () {
      final left = _good(
        box: const FaceBox(left: 0.05, top: 0.4, width: 0.3, height: 0.4),
      );
      expect(left.status, FaceStatus.offCenter);
      expect(left.instruction, contains('ke kanan layar'));

      final low = _good(
        box: const FaceBox(left: 0.35, top: 0.05, width: 0.3, height: 0.4),
      );
      expect(low.instruction, contains('Turunkan'));
    });

    test('posisi dicerminkan agar sesuai preview selfie', () {
      final result = _good(
        box: const FaceBox(left: 0.1, top: 0.4, width: 0.3, height: 0.4),
        mirrored: true,
      );
      expect(result.status, FaceStatus.offCenter);
      expect(result.instruction, contains('ke kiri layar'));
    });

    test('sudut tidak sesuai target ditolak, sudut sesuai diterima', () {
      final wrong = _good(
        target: FaceGuideTarget.left,
        pose: const FacePose(yaw: 0.02, pitch: 0, rollDeg: 0),
      );
      expect(wrong.status, FaceStatus.targetAngle);

      final right = _good(
        target: FaceGuideTarget.left,
        pose: const FacePose(yaw: 0.2, pitch: 0, rollDeg: 0),
      );
      expect(right.ok, isTrue);
      expect(right.status, FaceStatus.ok);
      expect(right.instruction, contains('tahan'));
    });

    test('absensi cukup pose dalam batas tanpa sudut target', () {
      final result = _good(
        target: FaceGuideTarget.center,
        pose: const FacePose(yaw: 0.45, pitch: 0.2, rollDeg: 10),
        limits: PoseLimits.attendance,
        requireTargetAngle: false,
      );
      expect(result.ok, isTrue);
    });

    test('kualitas foto: gelap, terlalu terang, kontras rendah, buram', () {
      FaceStatus statusOf(FaceMetrics metrics) =>
          _good(metrics: metrics).status;

      expect(
        statusOf(
          const FaceMetrics(brightness: 30, contrast: 40, sharpness: 60),
        ),
        FaceStatus.dark,
      );
      expect(
        statusOf(
          const FaceMetrics(brightness: 230, contrast: 40, sharpness: 60),
        ),
        FaceStatus.bright,
      );
      expect(
        statusOf(
          const FaceMetrics(brightness: 120, contrast: 10, sharpness: 60),
        ),
        FaceStatus.lowContrast,
      );
      expect(
        statusOf(
          const FaceMetrics(brightness: 120, contrast: 40, sharpness: 5),
        ),
        FaceStatus.blurry,
      );
    });

    test('error kamera diteruskan sebagai status error', () {
      final result = evaluateFrame(
        target: FaceGuideTarget.center,
        mirrored: false,
        error: true,
        errorMessage: 'Frame kamera tidak valid',
      );
      expect(result.status, FaceStatus.error);
      expect(result.instruction, 'Frame kamera tidak valid');
    });

    test('panah mengikuti target dan mirror', () {
      expect(FaceGuideTarget.center.arrow(mirrored: true), FaceArrow.none);
      expect(FaceGuideTarget.left.arrow(mirrored: true), FaceArrow.left);
      expect(FaceGuideTarget.left.arrow(mirrored: false), FaceArrow.right);
      expect(FaceGuideTarget.right.arrow(mirrored: true), FaceArrow.right);
      expect(FaceGuideTarget.up.arrow(mirrored: true), FaceArrow.up);
      expect(FaceGuideTarget.down.arrow(mirrored: true), FaceArrow.down);
    });
  });

  group('faceQualityProblem', () {
    test('metrik kosong dianggap crop belum terbaca', () {
      expect(faceQualityProblem(null)?.$1, FaceStatus.badCrop);
    });

    test('gerbang kecerahan, kontras, dan ketajaman sama dengan overlay', () {
      expect(
        faceQualityProblem(
          const FaceMetrics(brightness: 39, contrast: 40, sharpness: 60),
        )?.$1,
        FaceStatus.dark,
      );
      expect(
        faceQualityProblem(
          const FaceMetrics(brightness: 216, contrast: 40, sharpness: 60),
        )?.$1,
        FaceStatus.bright,
      );
      expect(
        faceQualityProblem(
          const FaceMetrics(brightness: 120, contrast: 17, sharpness: 60),
        )?.$1,
        FaceStatus.lowContrast,
      );
      expect(
        faceQualityProblem(
          const FaceMetrics(brightness: 120, contrast: 40, sharpness: 14),
        )?.$1,
        FaceStatus.blurry,
      );
      expect(
        faceQualityProblem(
          const FaceMetrics(brightness: 120, contrast: 40, sharpness: 60),
        ),
        isNull,
      );
    });
  });

  group('LivenessChallenge', () {
    const box = FaceBox(left: 0.35, top: 0.35, width: 0.3, height: 0.4);
    const moved = FaceBox(left: 0.5, top: 0.35, width: 0.3, height: 0.4);

    FaceObservation lookAt(FaceGuideTarget target, {FaceBox? at}) {
      final (yaw, pitch) = switch (target) {
        FaceGuideTarget.center => (0.0, 0.0),
        FaceGuideTarget.left => (0.2, 0.0),
        FaceGuideTarget.right => (-0.2, 0.0),
        FaceGuideTarget.down => (0.0, 0.18),
        FaceGuideTarget.up => (0.0, -0.18),
      };
      return _good(
        target: target,
        box: at ?? box,
        pose: FacePose(yaw: yaw, pitch: pitch, rollDeg: 0),
        limits: PoseLimits.attendance,
      );
    }

    test('urutan tantangan: menoleh ke sisi terpilih lalu kembali lurus', () {
      expect(livenessSteps(turnLeft: true), [
        FaceGuideTarget.left,
        FaceGuideTarget.center,
      ]);
      expect(livenessSteps(turnLeft: false), [
        FaceGuideTarget.right,
        FaceGuideTarget.center,
      ]);
    });

    test('dua frame stabil per langkah menyelesaikan tantangan', () {
      final challenge = LivenessChallenge(
        steps: livenessSteps(turnLeft: true),
      );

      final first = challenge.update(lookAt(FaceGuideTarget.left));
      expect(first.passed, isFalse);
      expect(first.stepChanged, isFalse);
      expect(first.progress, closeTo(0.25, 1e-9));
      expect(first.target, FaceGuideTarget.left);

      final second = challenge.update(lookAt(FaceGuideTarget.left));
      expect(second.stepChanged, isTrue);
      expect(second.passed, isFalse);
      expect(second.target, FaceGuideTarget.center);
      expect(second.message, FaceGuideTarget.center.hint);

      expect(challenge.update(lookAt(FaceGuideTarget.center)).passed, isFalse);
      final done = challenge.update(lookAt(FaceGuideTarget.center));
      expect(done.passed, isTrue);
      expect(done.stepChanged, isTrue);
      expect(done.progress, 1);
      expect(challenge.passed, isTrue);
      expect(challenge.update(lookAt(FaceGuideTarget.center)).passed, isTrue);
    });

    test('gerakan wajah mereset hitungan kestabilan', () {
      final challenge = LivenessChallenge(
        steps: livenessSteps(turnLeft: true),
      );
      challenge.update(lookAt(FaceGuideTarget.left));

      final shifted = challenge.update(
        lookAt(FaceGuideTarget.left, at: moved),
      );
      expect(shifted.stepChanged, isFalse);
      expect(shifted.message, contains('Tahan posisi'));
      expect(shifted.progress, closeTo(0, 1e-9));

      // Butuh dua frame stabil lagi setelah bergerak.
      expect(
        challenge.update(lookAt(FaceGuideTarget.left, at: moved)).passed,
        isFalse,
      );
      final second = challenge.update(
        lookAt(FaceGuideTarget.left, at: moved),
      );
      expect(second.stepChanged, isTrue);
      expect(second.target, FaceGuideTarget.center);
    });

    test('frame yang belum pas sudutnya tidak dihitung', () {
      final challenge = LivenessChallenge(
        steps: livenessSteps(turnLeft: true),
      );

      final idle = challenge.update(
        _good(
          target: FaceGuideTarget.left,
          box: box,
          pose: const FacePose(yaw: 0, pitch: 0, rollDeg: 0),
          limits: PoseLimits.attendance,
        ),
      );
      expect(idle.passed, isFalse);
      expect(idle.stepChanged, isFalse);
      expect(idle.progress, closeTo(0, 1e-9));
      expect(idle.message, isNotEmpty);
    });

    test('wajah hilang mereset tantangan', () {
      final challenge = LivenessChallenge(
        steps: livenessSteps(turnLeft: true),
      );
      challenge.update(lookAt(FaceGuideTarget.left));

      final none = challenge.update(
        evaluateFrame(target: FaceGuideTarget.left, mirrored: false),
      );
      expect(none.passed, isFalse);
      expect(none.message, FaceGuideTarget.left.hint);
    });
  });

  group('CaptureGate', () {
    const box = FaceBox(left: 0.35, top: 0.35, width: 0.3, height: 0.4);
    const moved = FaceBox(left: 0.5, top: 0.35, width: 0.3, height: 0.4);

    test('butuh dua frame stabil, lalu mengambil foto', () {
      final gate = CaptureGate();
      final first = gate.update(_good(box: box), now: 0);
      expect(first.capture, isFalse);
      expect(first.progress, 0.5);
      expect(first.message, contains('(1/2)'));

      final second = gate.update(_good(box: box), now: 0.5);
      expect(second.capture, isTrue);
      expect(gate.captured, 1);
      expect(second.status, FaceGateState.captured);
    });

    test('gerakan mereset hitungan kestabilan', () {
      final gate = CaptureGate();
      gate.update(_good(box: box), now: 0);
      final shifted = gate.update(_good(box: moved), now: 0.5);
      expect(shifted.capture, isFalse);
      expect(shifted.progress, 0);
      expect(shifted.message, contains('Tahan posisi'));

      gate.update(_good(box: moved), now: 1.0);
      final captured = gate.update(_good(box: moved), now: 1.5);
      expect(captured.capture, isTrue);
    });

    test('frame tidak valid mereset gerbang', () {
      final gate = CaptureGate();
      gate.update(_good(box: box), now: 0);
      final none = gate.update(
        evaluateFrame(target: FaceGuideTarget.center, mirrored: false),
        now: 0.5,
      );
      expect(none.capture, isFalse);
      expect(none.status, FaceGateState.adjust);
      expect(gate.count, 0);
    });

    test(
      'jeda cooldown dan wajah yang belum berubah tidak mengambil foto lagi',
      () {
        final gate = CaptureGate();
        gate.update(_good(box: box), now: 0);
        gate.update(_good(box: box), now: 0.5);
        expect(gate.captured, 1);

        gate.update(_good(box: box), now: 2.0);
        final again = gate.update(_good(box: box), now: 2.1);
        expect(again.capture, isFalse);
        expect(again.progress, 1);
        expect(again.message, contains('Ubah sedikit'));
      },
    );

    test('pose berubah setelah foto tersimpan boleh diambil lagi', () {
      final gate = CaptureGate();
      gate.update(_good(box: box), now: 0);
      gate.update(_good(box: box), now: 0.5);

      gate.update(
        _good(
          target: FaceGuideTarget.left,
          box: box,
          pose: const FacePose(yaw: 0.2, pitch: 0, rollDeg: 0),
        ),
        now: 2.0,
      );
      final captured = gate.update(
        _good(
          target: FaceGuideTarget.left,
          box: box,
          pose: const FacePose(yaw: 0.2, pitch: 0, rollDeg: 0),
        ),
        now: 2.1,
      );
      expect(captured.capture, isTrue);
      expect(gate.captured, 2);
    });

    test('cooldown mencegah foto beruntun', () {
      final gate = CaptureGate();
      gate.update(_good(box: box), now: 0);
      gate.update(_good(box: box), now: 0.5);

      // Frame baru sudah stabil, tetapi belum lewat 1 detik sejak foto terakhir.
      gate.update(
        _good(
          target: FaceGuideTarget.left,
          box: box,
          pose: const FacePose(yaw: 0.2, pitch: 0, rollDeg: 0),
        ),
        now: 0.7,
      );
      final decision = gate.update(
        _good(
          target: FaceGuideTarget.left,
          box: box,
          pose: const FacePose(yaw: 0.2, pitch: 0, rollDeg: 0),
        ),
        now: 0.8,
      );
      expect(decision.capture, isFalse);
      expect(decision.message, contains('Sebentar'));
    });
  });
}
