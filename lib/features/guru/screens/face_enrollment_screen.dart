import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/camera.dart';
import '../../../core/media_picker.dart';
import '../../../core/ml/face_analyzer.dart';
import '../../../core/ml/face_guide.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme.dart';
import '../../../core/user_facing_error.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../repositories/guru_repository.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../navigation/app_router.dart';
import '../widgets/face_guide_overlay.dart';

/// Daftar siswa kelas aktif untuk didaftarkan wajahnya. Hanya wali kelas yang boleh
/// (backend menolak guru lain dengan 403).
class FaceEnrollmentScreen extends ConsumerWidget {
  const FaceEnrollmentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cls = ref.watch(selectedClassProvider);
    final students = ref.watch(studentsProvider);

    return ScreenScaffold(
      title: 'Daftarkan Wajah · Kelas $cls',
      children: [
        CustomCard(
          child: Text(
            'Pilih siswa, lalu ambil 3–5 foto wajah dari sudut dan cahaya yang sedikit berbeda. '
            'Foto hanya diubah menjadi data pengenal wajah; fotonya sendiri tidak disimpan.',
            style: context.styleMuted,
          ),
        ),
        CustomCard(
          child: students.isEmpty
              ? const EmptyState('Belum ada siswa di kelas ini.')
              : RowList(
                  children: [
                    for (final s in students)
                      PersonRow(
                        name: s.name,
                        subtitle: 'Ketuk untuk mendaftarkan wajah',
                        onTap: () => pushPage(
                          context,
                          FaceEnrollCaptureScreen(classCode: cls, student: s),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Pilihan pengguna ketika satu gerakan tetap belum terdeteksi setelah fase
/// ketat dan fase longgar. Tidak ada pilihan "lewati" agar foto tetap lengkap.
enum _PoseFallback { retry, captureAnyway, stop }

/// Hasil satu fase pengambilan untuk satu gerakan.
class _PhaseResult {
  const _PhaseResult._({
    this.captured = false,
    this.timedOut = false,
    this.stopped = false,
    this.stopMessage = '',
    this.photoCount = 0,
    this.maxPhotos = 0,
    this.relaxed = false,
  });

  const _PhaseResult.captured({
    required int photoCount,
    required int maxPhotos,
    required bool relaxed,
  }) : this._(
         captured: true,
         photoCount: photoCount,
         maxPhotos: maxPhotos,
         relaxed: relaxed,
       );

  const _PhaseResult.timedOut() : this._(timedOut: true);

  const _PhaseResult.stopped() : this._(stopped: true);

  const _PhaseResult.failed(String message) : this._(stopMessage: message);

  final bool captured;
  final bool timedOut;
  final bool stopped;

  /// Bila tidak kosong, sesi harus berhenti dan pesan ini ditampilkan.
  final String stopMessage;
  final int photoCount;
  final int maxPhotos;

  /// Foto diambil pada fase longgar atau tombol darurat, bukan fase ketat.
  final bool relaxed;
}

/// Ambil foto (kamera atau galeri) untuk satu siswa dan kirim ke backend.
class FaceEnrollCaptureScreen extends ConsumerStatefulWidget {
  const FaceEnrollCaptureScreen({
    super.key,
    required this.classCode,
    required this.student,
  });

  final String classCode;
  final Student student;

  @override
  ConsumerState<FaceEnrollCaptureScreen> createState() =>
      _FaceEnrollCaptureScreenState();
}

class _FaceEnrollCaptureScreenState
    extends ConsumerState<FaceEnrollCaptureScreen>
    with WidgetsBindingObserver {
  FaceCamera? _camera;
  var _cameraStarting = true;
  var _cameraMessage = '';
  CameraLensDirection _lensDirection = CameraLensDirection.front;
  var _busy = false;
  var _releasedForPause = false;
  FaceEnrollment? _status;
  var _statusMessage = '';
  var _lastResult = '';

  /// Mode gerakan: aplikasi memberi instruksi dan mengambil foto otomatis.
  var _auto = false;
  var _autoStep = '';

  static const _poses = [
    'Hadap lurus ke kamera',
    'Tengok sedikit ke kiri',
    'Tengok sedikit ke kanan',
    'Menunduk sedikit',
    'Angkat dagu sedikit',
  ];

  /// Umpan balik singkat di atas kamera: true = terdeteksi (hijau), false = gagal (oranye).
  bool? _flash;
  var _flashToken = 0;

  void _showFlash(bool ok) {
    final token = ++_flashToken;
    setState(() => _flash = ok);
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (mounted && token == _flashToken) setState(() => _flash = null);
    });
  }

  static const _prepareDelay = Duration(milliseconds: 1500);
  static const _poseDelay = Duration(milliseconds: 2500);
  static const _attemptsPerPose = 2;

  /// Panduan kamera: analyzer, hasil frame live, dan gerbang capture.
  FaceAnalyzer? _analyzer;
  var _analyzerReady = false;
  FrameAnalysis? _frameAnalysis;
  FaceObservation? _observation;
  FaceGateState _gateState = FaceGateState.adjust;
  var _gateProgress = 0.0;
  String? _guideMessage;

  static const _guidePollInterval = Duration(milliseconds: 550);

  /// Anggaran tiap fase dihitung dari jumlah frame yang diperiksa, bukan jam
  /// dinding. Dengan jeda 550 ms + waktu jepret/analisis, batas ini kira-kira
  /// 12 detik untuk fase ketat dan 10 detik untuk fase longgar, tetapi tetap
  /// dapat diuji tanpa menunggu waktu nyata.
  static const _strictPoseFrames = 20;
  static const _relaxedPoseFrames = 16;

  /// Batas total satu sesi. Cukup untuk beberapa kali "Coba Lagi" tanpa
  /// membuat pengguna menunggu tanpa akhir.
  static const _sessionTimeout = Duration(seconds: 240);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openCamera();
    _loadStatus();
    _initAnalyzer();
  }

  Future<void> _initAnalyzer() async {
    final analyzer = ref.read(faceAnalyzerProvider);
    final ready = await analyzer.isAvailable();
    if (!mounted) return;
    setState(() {
      _analyzer = analyzer;
      _analyzerReady = ready;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    _camera = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _camera != null) {
      _releasedForPause = true;
      _camera?.dispose();
      _camera = null;
    } else if (state == AppLifecycleState.resumed && _releasedForPause) {
      _releasedForPause = false;
      _openCamera();
    }
  }

  Future<void> _openCamera() async {
    setState(() {
      _cameraStarting = true;
      _cameraMessage = '';
    });
    final camera = ref.read(faceCameraFactoryProvider)();
    try {
      await camera.initialize(preferred: _lensDirection);
    } on CameraUnavailable catch (e) {
      await camera.dispose();
      if (mounted) {
        setState(() {
          _cameraStarting = false;
          _cameraMessage = e.message;
        });
      }
      return;
    }
    if (!mounted) {
      await camera.dispose();
      return;
    }
    setState(() {
      _camera = camera;
      _cameraStarting = false;
      _frameAnalysis = null;
      _observation = null;
      _guideMessage = null;
      _gateProgress = 0;
      _gateState = FaceGateState.adjust;
    });
  }

  Future<void> _switchCamera() async {
    final camera = _camera;
    _camera = null;
    await camera?.dispose();
    _lensDirection = _lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    await _openCamera();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await ref
          .read(guruRepositoryProvider)
          .fetchFaceEnrollment(
            classCode: widget.classCode,
            studentId: widget.student.id,
          );
      if (mounted) setState(() => _status = status);
    } on UserFacingError catch (e) {
      if (mounted) setState(() => _statusMessage = e.message);
    }
  }

  Future<void> _enroll(Uint8List image) async {
    setState(() {
      _busy = true;
      _lastResult = '';
    });
    try {
      final status = await ref
          .read(guruRepositoryProvider)
          .enrollFace(
            classCode: widget.classCode,
            studentId: widget.student.id,
            image: image,
          );
      if (!mounted) return;
      setState(() {
        _status = status;
        _lastResult = 'Foto berhasil didaftarkan.';
      });
      _showFlash(true);
      AppToast.show('Foto ${status.photoCount}/${status.maxPhotos} tersimpan');
    } on UserFacingError catch (e) {
      if (mounted) {
        setState(() => _lastResult = e.message);
        _showFlash(false);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Beri instruksi gerakan kepala satu per satu dan ambil foto otomatis. Bila
  /// analyzer tersedia, foto diambil saat pose sudah pas dan stabil; bila tidak
  /// (web/desktop), dipakai timer lama agar alur tetap berjalan.
  Future<void> _autoCapture() async {
    if (_camera == null || _busy || _auto) return;
    final status = _status;
    final free = status == null
        ? _poses.length
        : status.maxPhotos - status.photoCount;
    if (free <= 0) return;

    if (_analyzerReady) {
      await _autoCaptureGuided(free);
    } else {
      await _autoCaptureTimed(free);
    }
  }

  Future<void> _autoCaptureTimed(int free) async {
    setState(() {
      _auto = true;
      _lastResult = '';
      _autoStep = 'Bersiap…';
    });

    var done = 0;
    var skipped = 0;
    var stopMessage = '';
    final repo = ref.read(guruRepositoryProvider);

    // Beri waktu pengguna menghadap kamera sebelum instruksi pertama.
    await Future<void>.delayed(_prepareDelay);

    poses:
    for (var i = 0; i < _poses.length && done < free; i++) {
      for (var attempt = 0; attempt < _attemptsPerPose; attempt++) {
        if (!mounted || !_auto) break poses;
        setState(() => _autoStep = _poses[i]);
        await Future<void>.delayed(_poseDelay);
        final camera = _camera;
        if (!mounted || !_auto || camera == null) break poses;

        try {
          final image = await camera.capture();
          final result = await repo.enrollFace(
            classCode: widget.classCode,
            studentId: widget.student.id,
            image: image,
          );
          if (!mounted) return;
          done++;
          setState(() {
            _status = result;
          });
          _showFlash(true);
          break; // pose ini berhasil, lanjut ke pose berikutnya
        } on CameraUnavailable catch (e) {
          stopMessage = e.message;
          break poses;
        } on ApiException catch (e) {
          // 409 = wajah milik siswa lain atau batas penuh: berhenti. Lainnya (mis. wajah
          // tidak terdeteksi): coba pose yang sama sekali lagi.
          if (e.statusCode == 409) {
            stopMessage = e.message;
            break poses;
          }
          if (!mounted) return;
          _showFlash(false);
          if (attempt == _attemptsPerPose - 1) {
            skipped++;
          }
        }
      }
    }

    _finishAuto(done: done, unfinished: skipped, stopMessage: stopMessage);
  }

  /// Jalur utama: analyzer memeriksa pose, posisi, dan kualitas tiap frame, lalu
  /// gerbang kestabilan memutuskan kapan foto diambil. JPEG yang lolos gerbang
  /// adalah foto yang diunggah, sehingga wajah yang divalidasi = wajah yang dikirim.
  ///
  /// Tiap gerakan ditempuh bertahap supaya tidak ada pose yang dilewati diam-diam:
  /// 1. fase ketat 12 detik menuntut sudut gerakan;
  /// 2. fase longgar 10 detik hanya menuntut wajah menghadap depan;
  /// 3. bila dua fase gagal, pengguna memilih Coba Lagi / Ambil Foto Saja /
  ///    Hentikan lewat bottom sheet.
  Future<void> _autoCaptureGuided(int free) async {
    final analyzer = _analyzer;
    if (analyzer == null) return;
    setState(() {
      _auto = true;
      _lastResult = '';
      _autoStep = 'Bersiap…';
      _guideMessage = null;
      _observation = null;
      _frameAnalysis = null;
      _gateState = FaceGateState.adjust;
      _gateProgress = 0;
    });

    var done = 0;
    var relaxedCount = 0;
    var stopMessage = '';
    final session = Stopwatch()..start();
    final mirrored = _lensDirection == CameraLensDirection.front;

    // Beri waktu pengguna menghadap kamera sebelum instruksi pertama.
    await Future<void>.delayed(_prepareDelay);

    poses:
    for (var i = 0; i < faceEnrollmentTargets.length && done < free; i++) {
      final target = faceEnrollmentTargets[i];
      if (!mounted || !_auto) break;
      setState(() => _autoStep = target.chipLabel);

      while (mounted && _auto) {
        // Fase 1: sudut gerakan harus pas.
        final strict = await _runGuidedPhase(
          target: target,
          analyzer: analyzer,
          relaxed: false,
          maxFrames: _strictPoseFrames,
          mirrored: mirrored,
          session: session,
        );
        if (!mounted || !_auto) break poses;
        if (strict.stopMessage.isNotEmpty) {
          stopMessage = strict.stopMessage;
          break poses;
        }
        if (strict.stopped) break poses;
        if (strict.captured) {
          done++;
          if (strict.relaxed) relaxedCount++;
          break;
        }

        // Fase 2: tetap minta wajah menghadap depan, tanpa sudut gerakan.
        setState(() {
          _guideMessage =
              'Pose ini sulit terdeteksi. Tahan wajah di dalam bingkai.';
        });
        final relaxed = await _runGuidedPhase(
          target: target,
          analyzer: analyzer,
          relaxed: true,
          maxFrames: _relaxedPoseFrames,
          mirrored: mirrored,
          session: session,
        );
        if (!mounted || !_auto) break poses;
        if (relaxed.stopMessage.isNotEmpty) {
          stopMessage = relaxed.stopMessage;
          break poses;
        }
        if (relaxed.stopped) break poses;
        if (relaxed.captured) {
          done++;
          relaxedCount++;
          break;
        }

        // Dua fase gagal: minta keputusan pengguna, jangan lewati diam-diam.
        final choice = await _askPoseFallback(target);
        if (!mounted || !_auto) break poses;
        if (choice == null || choice == _PoseFallback.stop) {
          setState(() => _auto = false);
          break poses;
        }
        if (choice == _PoseFallback.retry) continue;

        final manual = await _capturePoseAnyway();
        if (!mounted || !_auto) break poses;
        if (manual.stopMessage.isNotEmpty) {
          stopMessage = manual.stopMessage;
          break poses;
        }
        if (manual.stopped) break poses;
        if (manual.captured) {
          done++;
          relaxedCount++;
          break;
        }
        // Foto tetap ditolak backend: tampilkan pilihan lagi.
      }

      if (!mounted) return;
      // Jeda singkat agar pengguna sempat mengubah gerakan sebelum hitungan
      // kestabilan untuk pose berikutnya dimulai.
      await Future<void>.delayed(_guidePollInterval);
    }

    if (mounted) {
      setState(() {
        _observation = null;
        _frameAnalysis = null;
        _guideMessage = null;
        _gateProgress = 0;
        _gateState = FaceGateState.adjust;
      });
    }
    _finishAuto(
      done: done,
      relaxed: relaxedCount,
      stopMessage: stopMessage,
      stopped: !_auto,
    );
  }

  /// Jalankan satu fase pengambilan untuk [target] sampai foto terunggah,
  /// waktu fase habis, sesi habis, atau pengguna menghentikan.
  ///
  /// [relaxed] = false menuntut sudut gerakan yang diminta; true hanya menuntut
  /// wajah menghadap depan dalam batas pose registrasi.
  Future<_PhaseResult> _runGuidedPhase({
    required FaceGuideTarget target,
    required FaceAnalyzer analyzer,
    required bool relaxed,
    required int maxFrames,
    required bool mirrored,
    required Stopwatch session,
  }) async {
    final repo = ref.read(guruRepositoryProvider);
    var gate = CaptureGate();
    var uploads = 0;
    var frames = 0;

    while (mounted && _auto) {
      if (session.elapsed > _sessionTimeout) {
        return const _PhaseResult.failed(
          'Waktu pendaftaran habis. Coba lagi dengan cahaya lebih terang.',
        );
      }
      if (frames >= maxFrames) return const _PhaseResult.timedOut();
      final camera = _camera;
      if (camera == null) {
        return const _PhaseResult.failed('Kamera terputus. Coba lagi.');
      }
      frames++;

      Uint8List jpeg;
      try {
        jpeg = await camera.capture();
      } on CameraUnavailable catch (e) {
        return _PhaseResult.failed(e.message);
      }
      if (!mounted || !_auto) return const _PhaseResult.stopped();

      final analysis = await analyzer.analyze(
        jpeg,
        target: target,
        mirrored: mirrored,
        requireTargetAngle: !relaxed,
      );
      if (!mounted || !_auto) return const _PhaseResult.stopped();

      // Waktu gerbang memakai perkiraan dari jumlah frame; jeda antar-jepretan
      // sudah tetap, jadi cukup untuk mencegah pengambilan beruntun.
      final decision = gate.update(
        analysis.observation,
        now: frames * _guidePollInterval.inMilliseconds / 1000,
      );
      setState(() {
        _frameAnalysis = analysis;
        _observation = analysis.observation;
        _gateState = decision.status;
        _gateProgress = decision.progress;
        _guideMessage = decision.message;
      });

      if (!decision.capture) {
        await Future<void>.delayed(_guidePollInterval);
        continue;
      }

      uploads++;
      setState(() => _busy = true);
      try {
        final result = await repo.enrollFace(
          classCode: widget.classCode,
          studentId: widget.student.id,
          image: jpeg,
        );
        if (!mounted) return const _PhaseResult.stopped();
        setState(() => _status = result);
        _showFlash(true);
        AppToast.show(
          'Foto ${result.photoCount}/${result.maxPhotos} tersimpan',
        );
        return _PhaseResult.captured(
          photoCount: result.photoCount,
          maxPhotos: result.maxPhotos,
          relaxed: relaxed,
        );
      } on UserFacingError catch (e) {
        if (!mounted) return const _PhaseResult.stopped();
        _showFlash(false);
        if (e is ApiException && e.statusCode == 409) {
          return _PhaseResult.failed(e.message);
        }
        // Ditolak backend (mis. wajah tidak terbaca): ulangi pose yang sama.
        setState(() => _lastResult = e.message);
        gate = CaptureGate();
        if (uploads >= _attemptsPerPose) return const _PhaseResult.timedOut();
        await Future<void>.delayed(_guidePollInterval);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    return const _PhaseResult.stopped();
  }

  /// Tombol darurat "Ambil Foto Saja": unggah frame saat ini tanpa menunggu pose.
  /// Backend tetap memvalidasi wajah; bila ditolak, pengguna diminta memilih lagi.
  Future<_PhaseResult> _capturePoseAnyway() async {
    final camera = _camera;
    if (camera == null) {
      return const _PhaseResult.failed('Kamera terputus. Coba lagi.');
    }
    Uint8List jpeg;
    try {
      jpeg = await camera.capture();
    } on CameraUnavailable catch (e) {
      return _PhaseResult.failed(e.message);
    }
    if (!mounted || !_auto) return const _PhaseResult.stopped();

    final repo = ref.read(guruRepositoryProvider);
    setState(() => _busy = true);
    try {
      final result = await repo.enrollFace(
        classCode: widget.classCode,
        studentId: widget.student.id,
        image: jpeg,
      );
      if (!mounted) return const _PhaseResult.stopped();
      setState(() => _status = result);
      _showFlash(true);
      AppToast.show('Foto ${result.photoCount}/${result.maxPhotos} tersimpan');
      return _PhaseResult.captured(
        photoCount: result.photoCount,
        maxPhotos: result.maxPhotos,
        relaxed: true,
      );
    } on UserFacingError catch (e) {
      if (!mounted) return const _PhaseResult.stopped();
      setState(() => _lastResult = e.message);
      _showFlash(false);
      if (e is ApiException && e.statusCode == 409) {
        return _PhaseResult.failed(e.message);
      }
      return const _PhaseResult.timedOut();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_PoseFallback?> _askPoseFallback(FaceGuideTarget target) {
    return showModalBottomSheet<_PoseFallback>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Belum berhasil: ${target.chipLabel.toLowerCase()}',
              style: sheetContext.styleH2,
            ),
            const SizedBox(height: 8),
            Text(
              'Kami belum bisa memastikan posisi wajah untuk gerakan ini. '
              'Coba lagi dengan cahaya lebih terang, ambil foto apa adanya, '
              'atau hentikan pendaftaran.',
              style: sheetContext.styleMuted,
            ),
            const SizedBox(height: 16),
            CustomButton(
              label: 'Coba Lagi',
              expanded: true,
              onPressed: () => Navigator.pop(sheetContext, _PoseFallback.retry),
            ),
            const SizedBox(height: 8),
            CustomButton(
              label: 'Ambil Foto Saja',
              variant: ButtonVariant.outline,
              expanded: true,
              onPressed: () =>
                  Navigator.pop(sheetContext, _PoseFallback.captureAnyway),
            ),
            const SizedBox(height: 8),
            CustomButton(
              label: 'Hentikan',
              variant: ButtonVariant.danger,
              expanded: true,
              onPressed: () => Navigator.pop(sheetContext, _PoseFallback.stop),
            ),
          ],
        ),
      ),
    );
  }

  void _finishAuto({
    required int done,
    int relaxed = 0,
    int unfinished = 0,
    String stopMessage = '',
    bool stopped = false,
  }) {
    if (!mounted) return;
    setState(() {
      _auto = false;
      _autoStep = '';
      _guideMessage = null;
      if (stopMessage.isNotEmpty) {
        _lastResult = stopMessage;
      } else if (done == 0) {
        _lastResult = stopped
            ? 'Pendaftaran dihentikan. Belum ada foto tersimpan.'
            : 'Wajah belum terdeteksi. Pastikan wajah terang, besar, dan tidak buram.';
      } else {
        final extra = [
          if (relaxed > 0) '$relaxed foto dengan panduan lebih longgar.',
          if (unfinished > 0)
            '$unfinished gerakan belum berhasil; ulangi untuk melengkapinya.',
        ];
        _lastResult =
            'Selesai: $done foto terdaftar.'
            '${extra.isEmpty ? '' : ' ${extra.join(' ')}'}';
      }
    });
    if (done > 0) AppToast.show('$done foto terdaftar');
  }

  void _stopAuto() => setState(() => _auto = false);

  Future<void> _capture() async {
    final camera = _camera;
    if (camera == null || _busy) return;
    try {
      final image = await camera.capture();
      final observation = await _validateManual(image);
      if (observation != null && !observation.ok) {
        if (mounted) {
          setState(() => _lastResult = observation.instruction);
          _showFlash(false);
        }
        return;
      }
      await _enroll(image);
    } on CameraUnavailable catch (e) {
      if (mounted) setState(() => _lastResult = e.message);
    }
  }

  /// Validasi foto manual: pose harus dalam batas registrasi, tetapi sudut
  /// gerakan tidak dituntut (boleh menghadap lurus atau sedikit menoleh).
  Future<FaceObservation?> _validateManual(Uint8List image) async {
    final analyzer = _analyzer;
    if (!_analyzerReady || analyzer == null) return null;
    final analysis = await analyzer.analyze(
      image,
      target: FaceGuideTarget.center,
      mirrored: _lensDirection == CameraLensDirection.front,
      requireTargetAngle: false,
    );
    if (mounted) {
      setState(() {
        _frameAnalysis = analysis;
        _observation = analysis.observation;
        _gateState = analysis.observation.ok
            ? FaceGateState.ok
            : FaceGateState.adjust;
        _gateProgress = 0;
        _guideMessage = null;
      });
    }
    return analysis.observation;
  }

  Future<void> _pickFromGallery() async {
    if (_busy) return;
    final picked = await ref.read(mediaPickerProvider).pick();
    if (picked == null) return;
    await _enroll(picked.bytes);
  }

  void _confirmReset() {
    showConfirmDialog(
      context,
      message:
          'Hapus semua foto wajah ${widget.student.name}? Siswa harus didaftarkan ulang.',
      confirmLabel: 'Hapus',
      onConfirm: () async {
        try {
          await ref
              .read(guruRepositoryProvider)
              .resetFace(
                classCode: widget.classCode,
                studentId: widget.student.id,
              );
          if (!mounted) return;
          setState(() => _lastResult = 'Pendaftaran wajah dihapus.');
          await _loadStatus();
        } on UserFacingError catch (e) {
          if (mounted) setState(() => _lastResult = e.message);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final full = status?.isFull ?? false;

    return ScreenScaffold(
      title: widget.student.name,
      children: [
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status == null
                    ? (_statusMessage.isEmpty
                          ? 'Memuat status…'
                          : _statusMessage)
                    : 'Foto terdaftar: ${status.photoCount} dari ${status.maxPhotos}',
                style: context.styleH2,
              ),
              const SizedBox(height: 4),
              Text(
                'Kelas ${widget.classCode}. Tekan "Daftar dengan Gerakan", lalu ikuti instruksi: hadap lurus, '
                'tengok kiri, tengok kanan, menunduk, dan angkat dagu sedikit. Wajah harus terang dan terlihat jelas.',
                style: context.styleMuted,
              ),
            ],
          ),
        ),
        _preview(context),
        if (_lastResult.isNotEmpty)
          CustomCard(child: Text(_lastResult, style: context.styleBold)),
        if (_auto)
          CustomButton(
            label: 'Hentikan',
            variant: ButtonVariant.danger,
            expanded: true,
            onPressed: _stopAuto,
          )
        else
          CustomButton(
            label: full
                ? 'Foto sudah penuh'
                : 'Daftar dengan Gerakan (Otomatis)',
            expanded: true,
            onPressed: (_busy || full || _camera == null) ? null : _autoCapture,
          ),
        CustomButton(
          label: _busy ? 'Memproses…' : 'Ambil Satu Foto',
          variant: ButtonVariant.outline,
          expanded: true,
          onPressed: (_busy || _auto || full || _camera == null)
              ? null
              : _capture,
        ),
        CustomButton(
          label: 'Pilih dari Galeri',
          variant: ButtonVariant.outline,
          expanded: true,
          onPressed: (_busy || _auto || full) ? null : _pickFromGallery,
        ),
        CustomButton(
          label: 'Hapus Pendaftaran Wajah',
          variant: ButtonVariant.danger,
          expanded: true,
          onPressed: (_busy || _auto) ? null : _confirmReset,
        ),
      ],
    );
  }

  /// Bingkai hijau + centang saat wajah terdeteksi, oranye saat tidak.
  Widget _flashOverlay(bool ok) {
    final color = ok ? const Color(0xFF22C55E) : const Color(0xFFF59E0B);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 8),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  ok ? Icons.check_circle : Icons.error_outline,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 6),
                Text(
                  ok ? 'Wajah terdeteksi' : 'Wajah tidak terdeteksi',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _preview(BuildContext context) {
    final camera = _camera;
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: Colors.black,
          child: _cameraStarting
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : camera != null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    camera.buildPreview(context),
                    FaceGuideOverlay(
                      observation: _observation,
                      sourceAspect: _frameAnalysis?.sourceAspect,
                      mirrored: _lensDirection == CameraLensDirection.front,
                      gateState: _gateState,
                      progress: _gateProgress,
                      message: _guideMessage,
                      showMessage: _flash == null,
                      scanning: _auto && !_analyzerReady,
                    ),
                    Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: IconButton(
                          tooltip: 'Ganti kamera',
                          color: Colors.white,
                          icon: const Icon(Icons.flip_camera_ios),
                          onPressed: _switchCamera,
                        ),
                      ),
                    ),
                    if (_flash != null) _flashOverlay(_flash!),
                    if (_auto)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          color: Colors.black54,
                          child: Text(
                            _autoStep,
                            textAlign: TextAlign.center,
                            style: context.styleH2.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                )
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _cameraMessage.isEmpty
                              ? 'Kamera tidak tersedia.'
                              : _cameraMessage,
                          textAlign: TextAlign.center,
                          style: context.styleMuted.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 12),
                        CustomButton(
                          label: 'Coba Lagi',
                          variant: ButtonVariant.outline,
                          onDark: true,
                          onPressed: _openCamera,
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
