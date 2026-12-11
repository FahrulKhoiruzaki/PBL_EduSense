import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/camera.dart';
import '../../../core/formatters.dart';
import '../../../core/ml/face_analyzer.dart';
import '../../../core/ml/face_guide.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../providers/face_scan_provider.dart';
import '../widgets/face_guide_overlay.dart';

enum _Phase { permission, starting, ready, scanning, error }

enum _ScanStep { detecting, processing }

/// Hasil pindai terakhir yang ditampilkan pada panel di bawah preview kamera.
enum _Mark { none, matched, duplicate, unknown, otherClass }

const _markGreen = Color(0xFF22C55E);
const _markAmber = Color(0xFFF59E0B);
const _markRed = Color(0xFFEF4444);

class FaceRecognitionScreen extends ConsumerStatefulWidget {
  const FaceRecognitionScreen({
    super.key,
    required this.startAtPermission,
    this.onManualInput,
  });

  final bool startAtPermission;
  final Future<void> Function()? onManualInput;

  @override
  ConsumerState<FaceRecognitionScreen> createState() =>
      _FaceRecognitionScreenState();
}

class _FaceRecognitionScreenState extends ConsumerState<FaceRecognitionScreen>
    with WidgetsBindingObserver {
  late _Phase _phase = widget.startAtPermission
      ? _Phase.permission
      : _Phase.starting;
  FaceCamera? _camera;
  var _releasedForPause = false;

  /// Jeda sebelum pindai otomatis, agar siswa sempat menghadap kamera.
  static const _autoScanDelay = Duration(milliseconds: 1800);

  /// Lama penanda hasil tampil sebelum kamera memindai siswa berikutnya.
  static const _holdKnown = Duration(milliseconds: 2400);
  static const _holdUnknown = Duration(milliseconds: 1500);

  Timer? _autoScan;
  var _message = '';
  var _cameraFailure = false;
  var _stopping = false;
  var _scanGeneration = 0;
  var _scanStep = _ScanStep.detecting;
  var _mark = _Mark.none;
  var _markName = '';
  var _markTime = '';
  String? _markNis;
  double? _markAccuracy;

  /// Siswa yang hadir menurut pindai di layar ini, termasuk yang sudah tercatat sebelumnya
  /// (kunci = id siswa, atau nama bila server tidak mengirim id). Urutan = urutan pindai.
  final _recorded = <Object, String>{};

  /// Panduan kamera: analyzer, hasil frame live, dan gerbang capture.
  FaceAnalyzer? _analyzer;
  var _analyzerReady = false;
  FrameAnalysis? _frameAnalysis;
  FaceObservation? _observation;
  FaceGateState _gateState = FaceGateState.adjust;
  var _gateProgress = 0.0;
  String? _guideMessage;

  static const _guidePollInterval = Duration(milliseconds: 650);
  static const _guideScanTimeout = Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.startAtPermission) _openCamera();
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
    _scanGeneration++;
    _autoScan?.cancel();
    final camera = _camera;
    _camera = null;
    if (camera != null) unawaited(camera.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _camera != null) {
      _releasedForPause = true;
      _scanGeneration++;
      _autoScan?.cancel();
      final camera = _camera;
      _camera = null;
      if (_phase == _Phase.scanning) {
        setState(() => _phase = _Phase.starting);
      }
      if (camera != null) unawaited(camera.dispose());
    } else if (state == AppLifecycleState.resumed && _releasedForPause) {
      _releasedForPause = false;
      _openCamera(
        keepPhase: _phase != _Phase.ready && _phase != _Phase.scanning,
      );
    }
  }

  CameraLensDirection _lensDirection = CameraLensDirection.front;

  Future<void> _openCamera({bool keepPhase = false}) async {
    if (!keepPhase && _phase != _Phase.starting) {
      setState(() => _phase = _Phase.starting);
    }
    final camera = ref.read(faceCameraFactoryProvider)();
    try {
      await camera.initialize(preferred: _lensDirection);
    } on CameraUnavailable catch (e) {
      await camera.dispose();
      if (mounted) {
        _fail(e.message, cameraFailure: true);
      }
      return;
    }
    if (!mounted) {
      await camera.dispose();
      return;
    }
    setState(() {
      _camera = camera;
      if (_phase == _Phase.starting) _phase = _Phase.ready;
      _frameAnalysis = null;
      _observation = null;
      _guideMessage = null;
      _gateState = FaceGateState.adjust;
      _gateProgress = 0;
    });
    if (_phase == _Phase.ready) _armAutoScan();
  }

  /// Memindai otomatis sebentar setelah layar siap; tidak perlu menekan tombol.
  void _armAutoScan([Duration delay = _autoScanDelay]) {
    _autoScan?.cancel();
    _autoScan = Timer(delay, () {
      if (mounted) _scan();
    });
  }

  Future<void> _switchCamera() async {
    _autoScan?.cancel();
    _scanGeneration++;
    final camera = _camera;
    _camera = null;
    await camera?.dispose();
    _lensDirection = _lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    await _openCamera(keepPhase: true);
  }

  void _fail(String message, {bool cameraFailure = false}) {
    _autoScan?.cancel();
    setState(() {
      _message = message;
      _cameraFailure = cameraFailure;
      _phase = _Phase.error;
    });
  }

  Future<void> _scan() async {
    final camera = _camera;
    if (camera == null || _phase != _Phase.ready || _stopping) return;
    _autoScan?.cancel();
    final generation = ++_scanGeneration;
    setState(() {
      _phase = _Phase.scanning;
      _scanStep = _ScanStep.detecting;
      _mark = _Mark.none;
      _guideMessage = null;
      _observation = null;
      _frameAnalysis = null;
      _gateState = FaceGateState.adjust;
      _gateProgress = 0;
    });

    final cls = ref.read(selectedClassProvider);
    final analyzer = _analyzer;
    try {
      var image = await camera.capture();
      if (!mounted || generation != _scanGeneration) return;

      // Di HP, tunggu wajah berada di panduan dan stabil sebelum mengirim foto.
      // Bila panduan tidak tersedia atau belum lolos dalam batas waktu, frame
      // terakhir tetap dikirim agar pengenalan berjalan seperti sebelumnya.
      if (_analyzerReady && analyzer != null) {
        final gate = CaptureGate();
        final clock = Stopwatch()..start();
        final mirrored = _lensDirection == CameraLensDirection.front;

        while (mounted && _phase == _Phase.scanning) {
          final analysis = await analyzer.analyze(
            image,
            target: FaceGuideTarget.center,
            mirrored: mirrored,
            limits: PoseLimits.attendance,
            requireTargetAngle: false,
          );
          if (!mounted || generation != _scanGeneration) return;

          final decision = gate.update(
            analysis.observation,
            now: clock.elapsed.inMilliseconds / 1000,
          );
          setState(() {
            _frameAnalysis = analysis;
            _observation = analysis.observation;
            _gateState = decision.status;
            _gateProgress = decision.progress;
            _guideMessage = decision.message;
          });
          if (decision.capture || clock.elapsed > _guideScanTimeout) break;

          await Future<void>.delayed(_guidePollInterval);
          final next = _camera;
          if (!mounted ||
              next == null ||
              _phase != _Phase.scanning ||
              generation != _scanGeneration) {
            return;
          }
          image = await next.capture();
        }
      }

      if (!mounted || generation != _scanGeneration) return;
      setState(() => _scanStep = _ScanStep.processing);
      final result = await ref.read(faceScannerProvider)(cls, image);
      if (!mounted || generation != _scanGeneration) return;
      var hold = _holdKnown;
      setState(() {
        _markNis = null;
        _markAccuracy = null;
        switch (result) {
          case FaceMatched(
            :final studentId,
            :final studentName,
            :final time,
            :final studentNis,
            :final accuracy,
          ):
            _recorded[studentId] = studentName;
            _mark = _Mark.matched;
            _markName = studentName;
            _markTime = time;
            _markNis = studentNis;
            _markAccuracy = accuracy;
          case FaceDuplicate(
            :final studentId,
            :final studentName,
            :final time,
            :final studentNis,
            :final accuracy,
          ):
            _recorded[studentId ?? studentName] = studentName;
            _mark = _Mark.duplicate;
            _markName = studentName;
            _markTime = time;
            _markNis = studentNis;
            _markAccuracy = accuracy;
          case FaceNotRecognized():
            _mark = _Mark.unknown;
            hold = _holdUnknown;
          case FaceOtherClass():
            _mark = _Mark.otherClass;
        }
        _phase = _Phase.ready;
        _observation = null;
        _frameAnalysis = null;
        _guideMessage = null;
        _gateState = FaceGateState.adjust;
        _gateProgress = 0;
      });
      _armAutoScan(hold);
    } on CameraUnavailable catch (e) {
      if (mounted && generation == _scanGeneration) {
        _fail(e.message, cameraFailure: true);
      }
    } on ApiException catch (e) {
      if (mounted && generation == _scanGeneration) _fail(e.message);
    }
  }

  void _retry() {
    if (_stopping) return;
    _cameraFailure = false;
    if (_camera == null) {
      setState(() => _phase = _Phase.starting);
      _openCamera();
    } else {
      setState(() {
        _phase = _Phase.ready;
        _mark = _Mark.none;
      });
      _armAutoScan();
    }
  }

  Future<void> _stopScan() async {
    if (_stopping) return;
    _autoScan?.cancel();
    _scanGeneration++;
    final camera = _camera;
    _camera = null;
    setState(() => _stopping = true);
    try {
      await camera?.dispose();
    } finally {
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _openManualInput() async {
    if (_stopping) return;
    _autoScan?.cancel();
    _scanGeneration++;
    final camera = _camera;
    _camera = null;
    setState(() {
      _stopping = true;
      _phase = _Phase.starting;
    });
    await camera?.dispose();
    if (!mounted) return;

    try {
      await widget.onManualInput?.call();
    } finally {
      if (mounted) {
        setState(() {
          _stopping = false;
          _phase = _Phase.starting;
        });
        await _openCamera();
      }
    }
  }

  void _showCameraInfo() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Penggunaan kamera'),
        content: const Text(
          'Kamera digunakan untuk memindai wajah siswa dan mencatat kehadiran '
          'pada kelas yang sedang dipilih.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cls = ref.watch(selectedClassProvider);
    final today = ref.watch(todayProvider);

    return switch (_phase) {
      _Phase.permission => _permissionScreen(context, cls, today),
      _Phase.starting => _startingScreen(context, cls, today),
      _Phase.ready ||
      _Phase.scanning ||
      _Phase.error => _stage(context, cls, today),
    };
  }

  Widget _faceHeader(BuildContext context, String classCode, DateTime today) {
    final colors = context.colors;
    return Row(
      children: [
        IconButton(
          tooltip: 'Kembali ke Absensi Kelas',
          onPressed: _stopping ? null : _stopScan,
          icon: const Icon(Icons.arrow_back_rounded),
          style: IconButton.styleFrom(
            backgroundColor: colors.primarySoft,
            foregroundColor: colors.ink,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Face Recognition', style: context.styleH2),
              const SizedBox(height: 2),
              Text(
                'Absensi Kelas $classCode · ${formatDate(today)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.styleCaption.copyWith(color: colors.lavender),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Informasi penggunaan kamera',
          onPressed: _showCameraInfo,
          icon: const Icon(Icons.info_outline_rounded),
          style: IconButton.styleFrom(
            backgroundColor: colors.primarySoft,
            foregroundColor: colors.accent,
          ),
        ),
      ],
    );
  }

  Widget _instructionCard(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      dark: true,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(Icons.camera_alt_rounded, color: colors.accent, size: 26),
          const SizedBox(width: 12),
          Container(width: 1, height: 40, color: colors.si),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Arahkan wajah siswa ke dalam frame.',
                  style: context.styleMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  'Pastikan wajah terlihat jelas dan tidak tertutup.',
                  style: context.styleCaption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _permissionScreen(
    BuildContext context,
    String classCode,
    DateTime today,
  ) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _faceHeader(context, classCode, today),
            const SizedBox(height: 14),
            _instructionCard(context),
            const SizedBox(height: 18),
            CustomCard(
              dark: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.no_photography_outlined,
                    color: colors.accent,
                    size: 30,
                  ),
                  const SizedBox(height: 10),
                  Text('Izin kamera diperlukan', style: context.styleH2),
                  const SizedBox(height: 6),
                  Text(
                    'Izinkan akses kamera agar pemindaian wajah dapat dimulai.',
                    style: context.styleMuted,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: CustomButton(
                          label: 'Kembali',
                          variant: ButtonVariant.outline,
                          expanded: true,
                          onPressed: _stopScan,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: CustomButton(
                          label: 'Izinkan Kamera',
                          expanded: true,
                          onPressed: () {
                            ref.read(cameraPermissionProvider.notifier).grant();
                            _openCamera();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _startingScreen(
    BuildContext context,
    String classCode,
    DateTime today,
  ) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _faceHeader(context, classCode, today),
              const Spacer(),
              CircularProgressIndicator(color: colors.accent),
              const SizedBox(height: 14),
              Text('Membuka kamera...', style: context.styleMedium),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context, String cls, DateTime today) {
    final scanning = _phase == _Phase.scanning;
    final camera = _camera;
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: Column(
            children: [
              _faceHeader(context, cls, today),
              const SizedBox(height: 10),
              _instructionCard(context),
              const SizedBox(height: 10),
              Expanded(child: _cameraFrame(context, camera, scanning)),
              const SizedBox(height: 10),
              if (_phase == _Phase.error)
                _errorCard(context)
              else if (_mark != _Mark.none)
                _resultCard(context, cls)
              else
                _scanStatusCard(context, scanning),
              const SizedBox(height: 10),
              _recordedBar(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cameraFrame(BuildContext context, FaceCamera? camera, bool scanning) {
    final colors = context.colors;
    final borderColor = _markColor ?? colors.accent;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border.all(color: borderColor, width: 1.5),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(color: borderColor.withAlpha(35), blurRadius: 16),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (camera != null)
            camera.buildPreview(context)
          else
            ColoredBox(
              color: colors.su,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.videocam_off_outlined,
                      size: 42,
                      color: colors.st,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Preview kamera tidak tersedia',
                      style: context.styleCaption,
                    ),
                  ],
                ),
              ),
            ),
          if (camera != null)
            FaceGuideOverlay(
              observation: _observation,
              sourceAspect: _frameAnalysis?.sourceAspect,
              mirrored: _lensDirection == CameraLensDirection.front,
              gateState: _gateState,
              progress: _gateProgress,
              message: scanning ? _guideMessage : null,
              showMessage: scanning && _mark == _Mark.none,
              scanning: scanning && !_analyzerReady,
              colorOverride: _markColor,
              showFaceBox: false,
              plainTopMessage: true,
            ),
          if (camera != null)
            Positioned(
              top: 10,
              right: 10,
              child: Material(
                color: Colors.black.withAlpha(110),
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Ganti kamera',
                  color: Colors.white,
                  icon: const Icon(Icons.flip_camera_ios_rounded),
                  onPressed: scanning || _stopping ? null : _switchCamera,
                ),
              ),
            ),
          if (camera != null)
            Positioned(
              left: 10,
              top: 16,
              child: _CameraActiveBadge(scanning: scanning),
            ),
        ],
      ),
    );
  }

  Color? get _markColor => switch (_mark) {
    _Mark.none => null,
    _Mark.matched => _markGreen,
    _Mark.duplicate => _markAmber,
    _Mark.unknown || _Mark.otherClass => _markRed,
  };

  Widget _scanStatusCard(BuildContext context, bool scanning) {
    final colors = context.colors;
    final title = scanning
        ? _scanStep == _ScanStep.detecting
              ? 'Mendeteksi wajah'
              : 'Memproses identitas'
        : 'Menunggu wajah';
    final description = scanning
        ? _scanStep == _ScanStep.detecting
              ? 'Tahan posisi sebentar.'
              : 'Mohon tunggu, identitas sedang diperiksa.'
        : 'Pemindaian berjalan otomatis. Arahkan wajah siswa ke dalam frame.';

    return CustomCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          if (scanning)
            SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: colors.accent,
              ),
            )
          else
            Icon(Icons.face_retouching_natural_rounded, color: colors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.styleBold),
                const SizedBox(height: 2),
                Text(description, style: context.styleCaption),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultCard(BuildContext context, String classCode) {
    final colors = context.colors;
    final (title, detail, color, icon) = switch (_mark) {
      _Mark.matched => (
        'Absensi Berhasil',
        'Hadir tercatat${_markTime.isEmpty ? '' : ' • $_markTime'}',
        colors.success,
        Icons.check_circle,
      ),
      _Mark.duplicate => (
        'Absensi sudah tercatat',
        _markTime.isEmpty
            ? 'Sudah tercatat hari ini.'
            : 'Sudah tercatat hari ini • $_markTime',
        colors.amber,
        Icons.info_outline_rounded,
      ),
      _Mark.unknown => (
        'Wajah belum terdaftar',
        'Pastikan wajah terlihat jelas, atau minta wali kelas mendaftarkannya.',
        colors.danger,
        Icons.error_outline_rounded,
      ),
      _Mark.otherClass => (
        'Siswa terdaftar di kelas lain',
        'Pastikan kelas aktif sudah sesuai sebelum melanjutkan.',
        colors.danger,
        Icons.school_outlined,
      ),
      _Mark.none => ('', '', colors.st, Icons.info_outline_rounded),
    };
    final hasStudent = _mark == _Mark.matched || _mark == _Mark.duplicate;
    final accuracy = _markAccuracy;
    final nis = _markNis ?? '';

    return CustomCard(
      dark: true,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withAlpha(35),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.styleBold.copyWith(color: color),
                ),
                if (hasStudent) ...[
                  const SizedBox(height: 2),
                  Text(_markName, style: context.styleMedium),
                  Text(detail, style: context.styleCaption),
                  Text('Kelas $classCode', style: context.styleCaption),
                  if (nis.isNotEmpty)
                    Text('NIS $nis', style: context.styleCaption),
                  if (accuracy != null)
                    Text(
                      'Akurasi ${(accuracy * 100).toStringAsFixed(1)}%',
                      style: context.styleCaption,
                    ),
                ] else
                  Text(detail, style: context.styleCaption),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      dark: true,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _cameraFailure
                    ? Icons.videocam_off_outlined
                    : Icons.error_outline_rounded,
                color: colors.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _cameraFailure
                      ? 'Terjadi kesalahan kamera'
                      : 'Scan tidak dapat diproses',
                  style: context.styleBold.copyWith(color: colors.danger),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(_message, style: context.styleCaption),
          const SizedBox(height: 8),
          Row(
            children: [
              if (widget.onManualInput != null) ...[
                Expanded(
                  child: CustomButton(
                    label: 'Input Manual',
                    variant: ButtonVariant.outline,
                    expanded: true,
                    onPressed: _stopping ? null : _openManualInput,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: CustomButton(
                  label: 'Coba Lagi',
                  expanded: true,
                  onPressed: _stopping ? null : _retry,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _recordedBar(BuildContext context) {
    final colors = context.colors;
    final names = _recorded.values.toList().reversed.take(4).toList();
    return CustomCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tercatat hadir: ${_recorded.length} siswa',
                      style: context.styleBold,
                    ),
                    if (names.isNotEmpty)
                      Text(
                        names.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.styleCaption,
                      ),
                  ],
                ),
              ),
              if (widget.onManualInput != null)
                TextButton.icon(
                  onPressed: _stopping || _phase == _Phase.scanning
                      ? null
                      : _openManualInput,
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: const Text('Input Manual'),
                  style: TextButton.styleFrom(foregroundColor: colors.accent),
                ),
            ],
          ),
          const SizedBox(height: 6),
          CustomButton(
            label: _stopping ? 'Menghentikan...' : 'Hentikan Scan',
            icon: Icons.stop_circle_outlined,
            expanded: true,
            onPressed: _stopping ? null : _stopScan,
          ),
        ],
      ),
    );
  }
}

class _CameraActiveBadge extends StatelessWidget {
  const _CameraActiveBadge({required this.scanning});

  final bool scanning;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(125),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: scanning ? colors.accent : colors.success,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              scanning ? 'Memindai' : 'Kamera aktif',
              style: context.styleCaption.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
