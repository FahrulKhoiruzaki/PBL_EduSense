import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/camera.dart';
import '../../../core/media_picker.dart';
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

/// Ambil foto (kamera atau galeri) untuk satu siswa dan kirim ke backend.
class FaceEnrollCaptureScreen extends ConsumerStatefulWidget {
  const FaceEnrollCaptureScreen({super.key, required this.classCode, required this.student});

  final String classCode;
  final Student student;

  @override
  ConsumerState<FaceEnrollCaptureScreen> createState() => _FaceEnrollCaptureScreenState();
}

class _FaceEnrollCaptureScreenState extends ConsumerState<FaceEnrollCaptureScreen>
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
  /// Status tiap gerakan: 0 menunggu, 1 terdeteksi, 2 dilewati (wajah tidak terdeteksi).
  var _poseState = List<int>.filled(_poses.length, 0);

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

  static const _prepareDelay = Duration(seconds: 2);
  static const _poseDelay = Duration(milliseconds: 2500);
  static const _attemptsPerPose = 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openCamera();
    _loadStatus();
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
      final status = await ref.read(guruRepositoryProvider).fetchFaceEnrollment(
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
      final status = await ref.read(guruRepositoryProvider).enrollFace(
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
      AppToast.show('Foto ${status.photoCount}/${status.maxPhotos} terdaftar');
    } on UserFacingError catch (e) {
      if (mounted) {
        setState(() => _lastResult = e.message);
        _showFlash(false);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Beri instruksi gerakan kepala satu per satu dan ambil foto otomatis. Foto yang wajahnya
  /// tidak terdeteksi (ditolak backend) diulang, bukan dihitung.
  Future<void> _autoCapture() async {
    if (_camera == null || _busy || _auto) return;
    final status = _status;
    final free = status == null ? _poses.length : status.maxPhotos - status.photoCount;
    if (free <= 0) return;

    setState(() {
      _auto = true;
      _lastResult = '';
      _autoStep = 'Bersiap…';
      _poseState = List<int>.filled(_poses.length, 0);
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
            _poseState[i] = 1;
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
            setState(() => _poseState[i] = 2);
          }
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _auto = false;
      _autoStep = '';
      if (stopMessage.isNotEmpty) {
        _lastResult = stopMessage;
      } else if (done == 0) {
        _lastResult = 'Wajah belum terdeteksi. Pastikan wajah terang, besar, dan tidak buram.';
      } else {
        _lastResult = 'Selesai: $done foto terdaftar.'
            '${skipped > 0 ? ' $skipped gerakan dilewati karena wajah tidak terdeteksi.' : ''}';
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
      await _enroll(image);
    } on CameraUnavailable catch (e) {
      if (mounted) setState(() => _lastResult = e.message);
    }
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
      message: 'Hapus semua foto wajah ${widget.student.name}? Siswa harus didaftarkan ulang.',
      confirmLabel: 'Hapus',
      onConfirm: () async {
        try {
          await ref.read(guruRepositoryProvider).resetFace(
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
                    ? (_statusMessage.isEmpty ? 'Memuat status…' : _statusMessage)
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
        _poseChecklist(context),
        if (_lastResult.isNotEmpty) CustomCard(child: Text(_lastResult, style: context.styleBold)),
        if (_auto)
          CustomButton(
            label: 'Hentikan',
            variant: ButtonVariant.danger,
            expanded: true,
            onPressed: _stopAuto,
          )
        else
          CustomButton(
            label: full ? 'Foto sudah penuh' : 'Daftar dengan Gerakan (Otomatis)',
            expanded: true,
            onPressed: (_busy || full || _camera == null) ? null : _autoCapture,
          ),
        CustomButton(
          label: _busy ? 'Memproses…' : 'Ambil Satu Foto',
          variant: ButtonVariant.outline,
          expanded: true,
          onPressed: (_busy || _auto || full || _camera == null) ? null : _capture,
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
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(24)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(ok ? Icons.check_circle : Icons.error_outline, color: Colors.white, size: 20),
                const SizedBox(width: 6),
                Text(
                  ok ? 'Wajah terdeteksi' : 'Wajah tidak terdeteksi',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Daftar gerakan: hijau bila sudah terdeteksi, oranye bila dilewati.
  Widget _poseChecklist(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < _poses.length; i++)
          Chip(
            avatar: Icon(
              switch (_poseState[i]) {
                1 => Icons.check_circle,
                2 => Icons.error_outline,
                _ => Icons.radio_button_unchecked,
              },
              size: 18,
              color: switch (_poseState[i]) {
                1 => const Color(0xFF22C55E),
                2 => const Color(0xFFF59E0B),
                _ => Colors.grey,
              },
            ),
            label: Text(_poses[i]),
          ),
      ],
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
              ? const Center(child: CircularProgressIndicator(color: Colors.white))
              : camera != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        camera.buildPreview(context),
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
                                style: context.styleH2.copyWith(color: Colors.white),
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
                              _cameraMessage.isEmpty ? 'Kamera tidak tersedia.' : _cameraMessage,
                              textAlign: TextAlign.center,
                              style: context.styleMuted.copyWith(color: Colors.white70),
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
