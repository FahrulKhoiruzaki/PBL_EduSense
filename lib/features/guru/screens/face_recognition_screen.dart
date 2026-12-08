import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/camera.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../providers/face_scan_provider.dart';
import '../widgets/face_oval_overlay.dart';

enum _Phase { permission, starting, ready, scanning, error }

/// Hasil pindai terakhir yang ditandai langsung di layar kamera (tanpa kartu hasil).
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
  final VoidCallback? onManualInput;

  @override
  ConsumerState<FaceRecognitionScreen> createState() => _FaceRecognitionScreenState();
}

class _FaceRecognitionScreenState extends ConsumerState<FaceRecognitionScreen>
    with WidgetsBindingObserver {
  late _Phase _phase = widget.startAtPermission ? _Phase.permission : _Phase.starting;
  FaceCamera? _camera;
  var _releasedForPause = false;

  /// Jeda sebelum pindai otomatis, agar siswa sempat menghadap kamera.
  static const _autoScanDelay = Duration(milliseconds: 1800);

  /// Lama penanda hasil tampil sebelum kamera memindai siswa berikutnya.
  static const _holdKnown = Duration(milliseconds: 2400);
  static const _holdUnknown = Duration(milliseconds: 1500);
  Timer? _autoScan;
  var _message = '';
  var _mark = _Mark.none;
  var _markName = '';
  var _markTime = '';

  /// Siswa yang hadir menurut pindai di layar ini, termasuk yang sudah tercatat sebelumnya
  /// (kunci = id siswa, atau nama bila server tidak mengirim id). Urutan = urutan pindai.
  final _recorded = <Object, String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.startAtPermission) _openCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoScan?.cancel();
    _camera?.dispose();
    _camera = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _camera != null) {
      _releasedForPause = true;
      _autoScan?.cancel();
      _camera?.dispose();
      _camera = null;
    } else if (state == AppLifecycleState.resumed && _releasedForPause) {
      _releasedForPause = false;
      _openCamera(keepPhase: _phase != _Phase.ready && _phase != _Phase.scanning);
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
      if (mounted) _fail(e.message);
      return;
    }
    if (!mounted) {
      await camera.dispose();
      return;
    }
    setState(() {
      _camera = camera;
      if (_phase == _Phase.starting) _phase = _Phase.ready;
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
    final camera = _camera;
    _camera = null;
    await camera?.dispose();
    _lensDirection = _lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    await _openCamera(keepPhase: true);
  }

  void _fail(String message) => setState(() {
        _message = message;
        _phase = _Phase.error;
      });

  Future<void> _scan() async {
    final camera = _camera;
    if (camera == null || _phase != _Phase.ready) return;
    _autoScan?.cancel();
    setState(() {
      _phase = _Phase.scanning;
      _mark = _Mark.none;
    });

    final cls = ref.read(selectedClassProvider);
    try {
      final image = await camera.capture();
      final result = await ref.read(faceScannerProvider)(cls, image);
      if (!mounted) return;
      var hold = _holdKnown;
      setState(() {
        switch (result) {
          case FaceMatched(:final studentId, :final studentName, :final time):
            _recorded[studentId] = studentName;
            _mark = _Mark.matched;
            _markName = studentName;
            _markTime = time;
          case FaceDuplicate(:final studentId, :final studentName, :final time):
            _recorded[studentId ?? studentName] = studentName;
            _mark = _Mark.duplicate;
            _markName = studentName;
            _markTime = time;
          case FaceNotRecognized():
            _mark = _Mark.unknown;
            hold = _holdUnknown;
          case FaceOtherClass():
            _mark = _Mark.otherClass;
        }
        _phase = _Phase.ready;
      });
      // Kamera tetap terbuka dan lanjut ke siswa berikutnya sendiri.
      _armAutoScan(hold);
    } on CameraUnavailable catch (e) {
      if (mounted) _fail(e.message);
    } on ApiException catch (e) {
      if (mounted) _fail(e.message);
    }
  }

  void _retry() {
    if (_camera == null) {
      _openCamera();
    } else {
      setState(() => _phase = _Phase.ready);
      _armAutoScan();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cls = ref.watch(selectedClassProvider);

    return switch (_phase) {
      _Phase.permission => ScreenScaffold(
          title: 'Kelas $cls',
          barIcon: Icons.close,
          barTooltip: 'Tutup',
          children: [_permissionCard(context)],
        ),
      _Phase.starting => const Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
      _Phase.ready || _Phase.scanning => _stage(context, cls),
      _Phase.error => ScreenScaffold(
          title: 'Kelas $cls',
          barIcon: Icons.close,
          barTooltip: 'Tutup',
          children: [_errorCard(context)],
        ),
    };
  }

  Widget _stage(BuildContext context, String cls) {
    final scanning = _phase == _Phase.scanning;
    final camera = _camera;

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, box) {
          final oval = faceOvalRect(box.biggest);
          const shadow = [Shadow(color: Color(0x99000000), blurRadius: 6)];

          return Stack(
            fit: StackFit.expand,
            children: [
              if (camera != null) camera.buildPreview(context),
              FaceOvalOverlay(
                scanning: scanning,
                borderColor: _markColor,
                borderWidth: _mark == _Mark.none ? null : 5,
                fillColor: _markColor?.withValues(alpha: 0.18),
              ),
              if (_mark == _Mark.matched)
                Positioned.fromRect(
                  rect: oval,
                  child: const Center(
                    child: Icon(Icons.check_circle, size: 88, color: _markGreen),
                  ),
                ),
              Positioned(
                top: oval.bottom + 20,
                left: 24,
                right: 24,
                child: _statusText(context, scanning, shadow),
              ),
              if (scanning)
                Positioned.fromRect(
                  rect: oval,
                  child: const Center(child: CircularProgressIndicator(color: Colors.white)),
                ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Tutup',
                          color: Colors.white,
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Text(
                          'Kelas $cls',
                          style: context.styleBold.copyWith(color: Colors.white, shadows: shadow),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 4, 0),
                    child: IconButton(
                      tooltip: 'Ganti kamera',
                      color: Colors.white,
                      icon: const Icon(Icons.flip_camera_ios),
                      onPressed: _switchCamera,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: _recordedBar(context),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Color? get _markColor => switch (_mark) {
        _Mark.none => null,
        _Mark.matched => _markGreen,
        _Mark.duplicate => _markAmber,
        _Mark.unknown || _Mark.otherClass => _markRed,
      };

  /// Teks di bawah area wajah: petunjuk, atau hasil pindai terakhir.
  Widget _statusText(BuildContext context, bool scanning, List<Shadow> shadow) {
    final base = context.styleBold.copyWith(
      color: Colors.white,
      fontWeight: FontWeight.w600,
      shadows: shadow,
    );
    final (String title, String? subtitle, Color color) = switch (_mark) {
      _ when scanning => ('Memindai wajah…', null, Colors.white),
      _Mark.matched => (_markName, 'Hadir tercatat • $_markTime', _markGreen),
      _Mark.duplicate => (_markName, 'Sudah tercatat hari ini • $_markTime', _markAmber),
      _Mark.unknown => (
          'Wajah belum terdaftar',
          'Pastikan wajah terlihat jelas, atau minta wali kelas mendaftarkannya.',
          _markRed,
        ),
      _Mark.otherClass => ('Siswa ini terdaftar di kelas lain', null, _markRed),
      _Mark.none => (
          'Posisikan wajah siswa di dalam area.',
          'Pemindaian berjalan otomatis.',
          Colors.white,
        ),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: base.copyWith(color: color, fontSize: _mark == _Mark.matched ? 22 : null),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: base.copyWith(fontWeight: FontWeight.w400),
          ),
        ],
      ],
    );
  }

  /// Ringkasan siswa yang sudah tercatat selama sesi ini, plus jalan keluar.
  Widget _recordedBar(BuildContext context) {
    final names = _recorded.values.toList().reversed.take(6).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tercatat hadir: ${_recorded.length} siswa',
            style: context.styleBold.copyWith(color: Colors.white),
          ),
          if (names.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              names.join(' • '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.styleMuted.copyWith(color: Colors.white70),
            ),
          ],
          Row(
            children: [
              if (widget.onManualInput != null)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: widget.onManualInput,
                  child: const Text('Input Manual'),
                ),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Selesai'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _permissionCard(BuildContext context) {
    return CustomCard(
      margin: const EdgeInsets.only(top: 24, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Izinkan akses kamera', style: context.styleH2),
          const SizedBox(height: 8),
          Text(
            'Wajah hanya dipakai untuk mengenali identitas dan mencatat kehadiran.',
            style: context.styleMuted,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: CustomButton(
                  label: 'Nanti',
                  variant: ButtonVariant.outline,
                  expanded: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CustomButton(
                  label: 'Izinkan',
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
    );
  }

  Widget _errorCard(BuildContext context) {
    return CustomCard(
      margin: const EdgeInsets.only(top: 16, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Scan tidak dapat diproses', style: context.styleH2),
          const SizedBox(height: 8),
          Text(_message, style: context.styleMuted),
          const SizedBox(height: 16),
          Row(
            children: [
              if (widget.onManualInput != null) ...[
                Expanded(
                  child: CustomButton(
                    label: 'Input Manual',
                    variant: ButtonVariant.outline,
                    expanded: true,
                    onPressed: widget.onManualInput,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: CustomButton(label: 'Coba Lagi', expanded: true, onPressed: _retry),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
