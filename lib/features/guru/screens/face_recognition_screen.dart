import 'dart:async';
import 'dart:math' as math;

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
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../providers/face_scan_provider.dart';
import '../widgets/face_guide_overlay.dart';

enum _Phase { permission, starting, ready, scanning, error }

/// Hasil pindai terakhir yang ditandai langsung di layar kamera (tanpa kartu hasil).
enum _Mark { none, matched, duplicate, unknown, otherClass, liveness }

const _markGreen = Color(0xFF22C55E);
const _markAmber = Color(0xFFF59E0B);
const _markRed = Color(0xFFEF4444);

class FaceRecognitionScreen extends ConsumerStatefulWidget {
  const FaceRecognitionScreen({
    super.key,
    required this.startAtPermission,
    this.onManualInput,
    this.enableLiveness = false,
    this.livenessTurn,
  });

  final bool startAtPermission;
  final Future<void> Function()? onManualInput;

  /// Tantangan gerakan (menoleh lalu lurus) sebelum foto dikirim. Menolak
  /// foto/dokumen statis yang dihadapkan ke kamera.
  ///
  /// Default mati untuk absensi: cukup wajah pas di panduan lalu foto dikirim.
  /// Validasi lima pose tetap dilakukan saat registrasi wajah di portal wali
  /// kelas. Nyalakan bila layar ini perlu pemeriksaan gerakan tambahan.
  final bool enableLiveness;

  /// Arah tolehan yang dipakai (untuk tes yang butuh hasil pasti). Bila null,
  /// arah dipilih acak tiap pindai.
  final FaceGuideTarget? livenessTurn;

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

  /// Jam real-time di kartu absensi, diperbarui tiap detik.
  Timer? _clockTick;
  var _message = '';
  var _cameraFailure = false;
  var _stopping = false;
  var _scanGeneration = 0;
  var _mark = _Mark.none;
  var _markName = '';
  var _markTime = '';
  String _markClass = '';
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

  /// Jeda pemeriksaan yang lebih rapat untuk absensi tanpa tantangan gerakan,
  /// supaya foto terkirim secepat wajah pas di panduan.
  static const _quickPollInterval = Duration(milliseconds: 300);
  static const _guideScanTimeout = Duration(seconds: 8);

  final math.Random _random = math.Random();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.startAtPermission) _openCamera();
    _initAnalyzer();
    _clockTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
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
    _clockTick?.cancel();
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

      // Di HP, foto baru dikirim setelah wajah pas di panduan dan lolos gerbang
      // kualitas. Bila tantangan gerakan dinyalakan, siswa harus menyelesaikan
      // tolehan dulu; bila gagal, foto TIDAK dikirim sehingga gambar/dokumen
      // statis tidak bisa dicocokkan. Untuk absensi (tantangan mati) cukup satu
      // frame bagus, diperiksa tiap 300 ms agar terasa langsung. Bila panduan
      // tidak tersedia, frame terakhir tetap dikirim seperti perilaku lama.
      if (_analyzerReady && analyzer != null) {
        final turnLeft =
            widget.livenessTurn == FaceGuideTarget.left ||
            (widget.livenessTurn == null && _random.nextBool());
        final challenge = LivenessChallenge(
          steps: widget.enableLiveness
              ? livenessSteps(turnLeft: turnLeft)
              : const [FaceGuideTarget.center],
          framesPerStep: widget.enableLiveness ? faceLivenessFramesPerStep : 1,
        );
        final timeout = widget.enableLiveness
            ? faceLivenessTimeout
            : _guideScanTimeout;
        final poll = widget.enableLiveness
            ? _guidePollInterval
            : _quickPollInterval;
        // Batas jumlah frame selain batas waktu: menjaga antrean tetap berakhir
        // walau jam dinding tidak bertambah (mis. frame diproses seketika).
        final maxFrames = math.max(
          2,
          timeout.inMilliseconds ~/ poll.inMilliseconds,
        );
        final clock = Stopwatch()..start();
        final mirrored = _lensDirection == CameraLensDirection.front;
        var passed = false;
        var frames = 0;

        while (mounted && _phase == _Phase.scanning) {
          final analysis = await analyzer.analyze(
            image,
            target: challenge.target,
            mirrored: mirrored,
            limits: PoseLimits.attendance,
            requireTargetAngle: true,
          );
          if (!mounted || generation != _scanGeneration) return;

          final update = challenge.update(analysis.observation);
          passed = update.passed;
          setState(() {
            _frameAnalysis = analysis;
            _observation = analysis.observation;
            _gateState = passed
                ? FaceGateState.captured
                : analysis.observation.ok
                ? FaceGateState.ok
                : FaceGateState.adjust;
            _gateProgress = update.progress;
            _guideMessage = update.message;
          });
          frames++;
          if (passed) break;
          if (clock.elapsed > timeout || frames >= maxFrames) break;

          await Future<void>.delayed(poll);
          final next = _camera;
          if (!mounted ||
              next == null ||
              _phase != _Phase.scanning ||
              generation != _scanGeneration) {
            return;
          }
          image = await next.capture();
        }

        // Panduan tidak pernah pas: tantangan gerakan gagal, wajah belum di
        // dalam area, atau kualitas foto di bawah ambang. Frame seperti itu
        // tidak dikirim ke server; petunjuk di layar dibiarkan sebentar agar
        // siswa bisa membetulkan posisi, lalu pindai diulang otomatis.
        if (!passed) {
          if (!mounted || generation != _scanGeneration) return;
          setState(() {
            _mark = widget.enableLiveness ? _Mark.liveness : _Mark.none;
            _markName = '';
            _markTime = '';
            _markNis = null;
            _markAccuracy = null;
            _phase = _Phase.ready;
            _gateState = FaceGateState.adjust;
            _gateProgress = 0;
          });
          _armAutoScan(_holdUnknown);
          return;
        }
      }

      if (!mounted || generation != _scanGeneration) return;
      final result = await ref.read(faceScannerProvider)(cls, image);
      if (!mounted || generation != _scanGeneration) return;
      var hold = _holdKnown;
      setState(() {
        _markNis = null;
        _markAccuracy = null;
        _markClass = cls;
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
      _Phase.ready || _Phase.scanning => _page(context, cls),
      _Phase.error => ScreenScaffold(
        title: 'Kelas $cls',
        barIcon: Icons.close,
        barTooltip: 'Tutup',
        children: [_errorCard(context)],
      ),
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
                style: context.styleCaption.copyWith(color: colors.secondaryInk),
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

  /// Halaman absensi: frame kamera rounded di atas, data hasil pindai di
  /// bawahnya, lalu tombol "Input Manual"/"Selesai" — alur khas absensi wajah.
  Widget _page(BuildContext context, String cls) {
    final scanning = _phase == _Phase.scanning;

    return ScreenScaffold(
      title: 'Kelas $cls',
      barIcon: Icons.close,
      barTooltip: 'Tutup',
      children: [
        _cameraFrame(context, scanning),
        const SizedBox(height: 12),
        _infoCard(context, scanning),
        const SizedBox(height: 16),
        _bottomButtons(context),
      ],
    );
  }

  String get _clockLabel {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  /// Kartu data hasil pindai: identitas siswa sesuai data tersimpan, status
  /// kehadiran, tingkat Kecocokan kemiripan wajah, dan jam real-time.
  Widget _infoCard(BuildContext context, bool scanning) {
    final identified = _mark == _Mark.matched || _mark == _Mark.duplicate;
    final accuracy = _markAccuracy;
    final statusColor = _markColor;
    final statusText = scanning
        ? 'Memindai wajah…'
        : switch (_mark) {
            _Mark.matched => 'Hadir tercatat • $_markTime',
            _Mark.duplicate => 'Sudah tercatat hari ini • $_markTime',
            _Mark.unknown => 'Wajah belum terdaftar',
            _Mark.otherClass => 'Siswa terdaftar di kelas lain',
            _Mark.liveness => 'Gerakan verifikasi gagal, coba lagi',
            _Mark.none => 'Menunggu pindai…',
          };
    final recordedNames = _recorded.values.toList().reversed.take(6).toList();

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _infoRow(
            context,
            'Nama',
            identified
                ? [
                    _markName,
                    if ((_markNis ?? '').isNotEmpty) 'NIS $_markNis',
                  ].join(' • ')
                : '—',
          ),
          const SizedBox(height: 6),
          _infoRow(context, 'Kelas', identified ? _markClass : '—'),
          const SizedBox(height: 6),
          _infoRow(context, 'Status', statusText, valueColor: statusColor),
          const SizedBox(height: 6),
          _infoRow(
            context,
            'Kecocokan',
            accuracy != null ? '${(accuracy * 100).toStringAsFixed(1)}%' : '—',
            valueColor: statusColor,
          ),
          const SizedBox(height: 6),
          _infoRow(context, 'Jam', _clockLabel),
          if (_mark == _Mark.none && !scanning) ...[
            const SizedBox(height: 10),
            Text(
              'Posisikan wajah siswa di dalam area. Pemindaian berjalan otomatis.',
              style: context.styleMuted,
            ),
          ],
          const SizedBox(height: 10),
          Text(
            recordedNames.isEmpty
                ? 'Tercatat hadir: ${_recorded.length} siswa'
                : 'Tercatat hadir: ${_recorded.length} siswa — ${recordedNames.join(' • ')}',
            style: context.styleMuted,
          ),
        ],
      ),
    );
  }

  Widget _infoRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 96, child: Text(label, style: context.styleMuted)),
        Text(': ', style: context.styleMuted),
        Expanded(
          child: Text(
            value,
            style: context.styleBold.copyWith(color: valueColor),
          ),
        ),
      ],
    );
  }

  /// Tombol aksi di bawah, sama seperti di pendaftaran wajah.
  Widget _bottomButtons(BuildContext context) {
    return Row(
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
            label: 'Selesai',
            expanded: true,
            onPressed: _stopping ? null : _stopScan,
          ),
        ),
      ],
    );
  }

  /// Frame kamera kotak rounded, seperti di pendaftaran wajah.
  Widget _cameraFrame(BuildContext context, bool scanning) {
    final camera = _camera;
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: Colors.black,
          child: camera == null
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : Stack(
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
                      showMessage: _mark == _Mark.none && _guideMessage != null,
                      scanning: scanning && !_analyzerReady,
                      colorOverride: _markColor,
                      showFaceBox: false,
                      plainTopMessage: true,
                    ),
                    if (_mark == _Mark.matched)
                      const Center(
                        child: Icon(
                          Icons.check_circle,
                          size: 88,
                          color: _markGreen,
                        ),
                      ),
                    if (scanning && !_analyzerReady)
                      const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: IconButton(
                          tooltip: 'Ganti kamera',
                          color: Colors.white,
                          icon: const Icon(Icons.flip_camera_ios),
                          onPressed: scanning || _stopping
                              ? null
                              : _switchCamera,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Color? get _markColor => switch (_mark) {
    _Mark.none => null,
    _Mark.matched => _markGreen,
    _Mark.duplicate => _markAmber,
    _Mark.unknown || _Mark.otherClass => _markRed,
    _Mark.liveness => _markAmber,
  };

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
}
