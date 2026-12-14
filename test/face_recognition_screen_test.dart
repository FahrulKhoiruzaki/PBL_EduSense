import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:edu_sense/core/camera.dart';
import 'package:edu_sense/core/ml/face_analyzer.dart';
import 'package:edu_sense/core/ml/face_guide.dart';
import 'package:edu_sense/core/network/api_exception.dart';
import 'package:edu_sense/features/guru/providers/face_scan_provider.dart';
import 'package:edu_sense/features/guru/screens/face_recognition_screen.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/fakes.dart';

class _FakeCamera implements FaceCamera {
  _FakeCamera({this.initializeError});

  final CameraUnavailable? initializeError;
  var captures = 0;
  var initializations = 0;
  var disposals = 0;

  @override
  CameraLensDirection get lensDirection => CameraLensDirection.front;

  @override
  Future<void> initialize({
    CameraLensDirection preferred = CameraLensDirection.front,
  }) async {
    initializations++;
    final error = initializeError;
    if (error != null) throw error;
  }

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();

  @override
  Future<Uint8List> capture() async => Uint8List.fromList([++captures]);

  @override
  Future<void> dispose() async {
    disposals++;
  }
}

/// Maju [ms] milidetik lalu satu frame lagi supaya hasil pindai (async) ikut tergambar.
/// Tidak memakai pumpAndSettle karena layar ini memindai terus sampai ditutup.
Future<void> advance(WidgetTester tester, int ms) async {
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  Future<_FakeCamera> open(
    WidgetTester tester,
    FaceScanner scanner, {
    Future<void> Function()? onManual,
    _FakeCamera? suppliedCamera,
    bool startAtPermission = false,
    FaceAnalyzer? analyzer,
    bool enableLiveness = false,
    FaceGuideTarget? livenessTurn,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final camera = suppliedCamera ?? _FakeCamera();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          faceCameraFactoryProvider.overrideWithValue(() => camera),
          faceScannerProvider.overrideWithValue(scanner),
          if (analyzer != null)
            faceAnalyzerProvider.overrideWithValue(analyzer),
        ],
        child: harnessApp(
          FaceRecognitionScreen(
            startAtPermission: startAtPermission,
            onManualInput: onManual,
            enableLiveness: enableLiveness,
            livenessTurn: livenessTurn,
          ),
        ),
      ),
    );
    await tester.pump(); // kamera selesai dibuka
    return camera;
  }

  FaceMatched match(int id, String name) => FaceMatched(
    studentId: id,
    studentName: name,
    time: '07:41',
    studentNis: '12345',
    accuracy: 0.87,
  );

  testWidgets('izin kamera diminta sebelum pemindaian dimulai', (tester) async {
    final camera = _FakeCamera();
    await open(
      tester,
      (cls, image) async => const FaceNotRecognized(),
      suppliedCamera: camera,
      startAtPermission: true,
    );

    expect(find.text('Izin kamera diperlukan'), findsOneWidget);
    expect(camera.initializations, 0);

    await tester.tap(find.text('Izinkan Kamera'));
    await tester.pump();
    await tester.pump();

    expect(camera.initializations, 1);
    expect(find.text('Menunggu pindai…'), findsOneWidget);

    await close(tester);
  });

  testWidgets('error izin kamera ditampilkan dengan aksi coba lagi', (
    tester,
  ) async {
    final camera = _FakeCamera(initializeError: const CameraPermissionDenied());
    await open(
      tester,
      (cls, image) async => const FaceNotRecognized(),
      suppliedCamera: camera,
    );

    expect(find.text('Terjadi kesalahan kamera'), findsOneWidget);
    expect(find.textContaining('Izin kamera ditolak'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    expect(camera.disposals, 1);

    await close(tester);
  });

  testWidgets(
    'tidak ada tombol Mulai Scan; wajah dipindai otomatis lalu ditandai hijau',
    (tester) async {
      var scans = 0;
      final camera = await open(tester, (cls, image) async {
        scans++;
        return match(1, 'Ahmad Rizky');
      });

      expect(find.text('Mulai Scan'), findsNothing);
      expect(find.textContaining('berjalan otomatis'), findsOneWidget);
      expect(find.textContaining('Tercatat hadir: 0 siswa'), findsOneWidget);
      expect(scans, 0, reason: 'belum dipindai sebelum jeda posisi selesai');

      await advance(tester, 1900);

      expect(scans, 1);
      expect(camera.captures, 1);
      // Hasil hijau hanya muncul setelah pemindaian berhasil disimpan.
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.textContaining('Ahmad Rizky'), findsWidgets);
      expect(find.text('Hadir tercatat • 07:41'), findsOneWidget);
      // Identitas sesuai data tersimpan: NIS dan Kecocokan kemiripan.
      expect(find.textContaining('NIS 12345'), findsOneWidget);
      expect(find.text('Kecocokan'), findsOneWidget);
      expect(find.text('87.0%'), findsOneWidget);
      expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);
      expect(find.text('Absensi Berhasil dicatat'), findsNothing);

      await close(tester);
    },
  );

  testWidgets(
    'setelah tercatat langsung lanjut ke siswa berikutnya tanpa tombol scan ulang',
    (tester) async {
      final queue = [match(1, 'Ahmad Rizky'), match(2, 'Siti Aulia')];
      var scans = 0;
      await open(tester, (cls, image) async => queue[scans++]);

      await advance(tester, 1900);
      expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

      // Tanpa menyentuh apa pun: penanda tampil sebentar, lalu pindai berikutnya.
      await advance(tester, 2500);

      expect(scans, 2);
      expect(find.textContaining('Tercatat hadir: 2 siswa'), findsOneWidget);
      expect(find.textContaining('Siti Aulia'), findsWidgets);
      expect(find.text('Scan Ulang'), findsNothing);
      expect(find.text('Scan Siswa Berikutnya'), findsNothing);

      await close(tester);
    },
  );

  testWidgets(
    'siswa yang sudah tercatat ditandai kuning dan tidak menambah hitungan',
    (tester) async {
      var scans = 0;
      await open(tester, (cls, image) async {
        scans++;
        return scans == 1
            ? match(1, 'Ahmad Rizky')
            : const FaceDuplicate(
                studentId: 1,
                studentName: 'Ahmad Rizky',
                time: '07:41',
                studentNis: '12345',
                accuracy: 0.91,
              );
      });

      await advance(tester, 1900);
      await advance(tester, 2500);

      expect(scans, 2);
      expect(find.text('Sudah tercatat hari ini • 07:41'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      // Kecocokan tetap ditampilkan walau sudah absen: bukti model mengenali wajahnya.
      expect(find.textContaining('NIS 12345'), findsOneWidget);
      expect(find.text('91.0%'), findsOneWidget);
      expect(
        find.textContaining('Tercatat hadir: 1 siswa'),
        findsOneWidget,
        reason: 'siswa yang sama dipindai dua kali tetap dihitung satu',
      );

      await close(tester);
    },
  );

  testWidgets('siswa yang sudah tercatat sebelumnya ikut dihitung hadir', (
    tester,
  ) async {
    await open(tester, (cls, image) async {
      return const FaceDuplicate(
        studentId: 7,
        studentName: 'Alfan',
        time: '08:33',
      );
    });

    expect(find.textContaining('Tercatat hadir: 0 siswa'), findsOneWidget);
    await advance(tester, 1900);

    expect(find.textContaining('Alfan'), findsWidgets);
    expect(find.text('Sudah tercatat hari ini • 08:33'), findsOneWidget);
    expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

    await close(tester);
  });

  testWidgets(
    'hitungan menggabungkan siswa baru dan yang sudah tercatat tanpa ganda',
    (tester) async {
      final queue = <FaceScanResult>[
        const FaceDuplicate(studentId: 7, studentName: 'Alfan', time: '08:33'),
        FaceMatched(studentId: 8, studentName: 'Yanuar', time: '08:40'),
        const FaceDuplicate(studentId: 7, studentName: 'Alfan', time: '08:33'),
      ];
      var scans = 0;
      await open(tester, (cls, image) async => queue[scans++]);

      await advance(tester, 1900);
      expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);
      await advance(tester, 2500);
      expect(find.textContaining('Tercatat hadir: 2 siswa'), findsOneWidget);
      await advance(tester, 2500);
      expect(scans, 3);
      expect(
        find.textContaining('Tercatat hadir: 2 siswa'),
        findsOneWidget,
        reason: 'Alfan tidak dihitung dua kali',
      );

      await close(tester);
    },
  );

  testWidgets('server lama tanpa id: hasil duplikat dikunci dengan nama', (
    tester,
  ) async {
    await open(tester, (cls, image) async {
      return const FaceDuplicate(studentName: 'Alfan', time: '08:33');
    });

    await advance(tester, 1900);
    await advance(tester, 2500);

    expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

    await close(tester);
  });

  testWidgets(
    'wajah belum terdaftar: petunjuk merah di layar, lalu terus memindai',
    (tester) async {
      var scans = 0;
      await open(tester, (cls, image) async {
        scans++;
        return scans == 1 ? const FaceNotRecognized() : match(1, 'Ahmad Rizky');
      });

      await advance(tester, 1900);
      expect(find.text('Wajah belum terdaftar'), findsOneWidget);
      expect(
        find.text('Coba Lagi'),
        findsNothing,
        reason: 'tanpa kartu hasil yang memblokir kamera',
      );

      await advance(tester, 1600);

      expect(scans, 2);
      expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

      await close(tester);
    },
  );

  testWidgets('galat jaringan menghentikan pindai dan menawarkan Coba Lagi', (
    tester,
  ) async {
    var scans = 0;
    await open(tester, (cls, image) async {
      scans++;
      if (scans == 1) {
        throw const ApiException(
          type: ApiErrorType.network,
          message: 'Koneksi terputus',
        );
      }
      return match(1, 'Ahmad Rizky');
    });

    await advance(tester, 1900);
    expect(find.text('Scan tidak dapat diproses'), findsOneWidget);
    expect(find.text('Koneksi terputus'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    expect(scans, 1, reason: 'tidak mengulang sendiri saat galat');

    await tester.tap(find.text('Coba Lagi'));
    await advance(tester, 1900);

    expect(scans, 2);
    expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

    await close(tester);
  });

  testWidgets('Input Manual tersedia dan tombol Selesai menutup kamera', (
    tester,
  ) async {
    var manual = 0;
    final manualSheetClosed = Completer<void>();
    final camera = await open(
      tester,
      (cls, image) async => const FaceNotRecognized(),
      onManual: () async {
        manual++;
        await manualSheetClosed.future;
      },
    );

    await tester.tap(find.text('Input Manual'));
    await tester.pump();
    expect(manual, 1);
    expect(camera.disposals, 1);
    expect(
      camera.initializations,
      1,
      reason: 'kamera tetap mati selama input manual terbuka',
    );

    manualSheetClosed.complete();
    await tester.pump();
    await tester.pump();
    expect(
      camera.initializations,
      2,
      reason: 'kamera dibuka kembali setelah input manual ditutup',
    );
    expect(find.text('Selesai'), findsOneWidget);

    await tester.tap(find.text('Selesai'));
    await tester.pump();
    expect(camera.disposals, 2);

    await advance(tester, 2000);
    expect(find.byType(FaceRecognitionScreen), findsNothing);

    await close(tester);
  });

  testWidgets(
    'menutup layar sebelum jeda selesai tidak memindai dan tidak menyisakan timer',
    (tester) async {
      var scans = 0;
      await open(tester, (cls, image) async {
        scans++;
        return const FaceNotRecognized();
      });

      await close(tester);

      expect(scans, 0);
    },
  );

  testWidgets(
    'absensi tanpa tantangan gerakan mengirim foto pada frame pertama yang pas',
    (tester) async {
      var scans = 0;
      final analyzer = FakeFaceAnalyzer();
      await open(tester, (cls, image) async {
        scans++;
        return match(1, 'Ahmad Rizky');
      }, analyzer: analyzer);

      await advance(tester, 1900);
      // Tidak menunggu frame stabil kedua: satu frame bagus langsung dikirim.
      await advance(tester, 400);

      expect(analyzer.analyzed, hasLength(1));
      expect(scans, 1);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(
        analyzer.analyzed.every((target) => target.name == 'center'),
        isTrue,
      );

      await close(tester);
    },
  );

  testWidgets(
    'wajah belum pas di panduan tidak dikirim, lalu pindai diulang otomatis',
    (tester) async {
      var scans = 0;
      final analyzer = FakeFaceAnalyzer(
        // Wajah selalu terlalu kecil: panduan belum lolos.
        onFrame: (jpeg, target) => FrameAnalysis(
          observation: evaluateFrame(
            target: target,
            mirrored: true,
            limits: PoseLimits.attendance,
            box: const FaceBox(
              left: 0.42,
              top: 0.42,
              width: 0.10,
              height: 0.12,
            ),
            pose: const FacePose(yaw: 0, pitch: 0, rollDeg: 0),
            metrics: const FaceMetrics(
              brightness: 128,
              contrast: 40,
              sharpness: 30,
            ),
            faceCount: 1,
          ),
          sourceAspect: 0.75,
        ),
      );
      await open(tester, (cls, image) async {
        scans++;
        return match(1, 'Ahmad Rizky');
      }, analyzer: analyzer);

      await advance(tester, 1900);
      await advance(tester, 400);

      expect(scans, 0, reason: 'frame di luar panduan tidak dikirim ke server');
      expect(find.text('Mendekat ke kamera'), findsOneWidget);

      // Pindai diulang sendiri setelah penanda singkat.
      await advance(tester, 1600);
      expect(analyzer.analyzed.length, greaterThan(1));
      expect(find.textContaining('Tercatat hadir: 0 siswa'), findsOneWidget);

      await close(tester);
    },
  );

  testWidgets(
    'liveness: menoleh lalu kembali lurus sebelum foto dikirim ke server',
    (tester) async {
      var scans = 0;
      final analyzer = FakeFaceAnalyzer();
      await open(
        tester,
        (cls, image) async {
          scans++;
          return match(1, 'Ahmad Rizky');
        },
        analyzer: analyzer,
        enableLiveness: true,
        livenessTurn: FaceGuideTarget.left,
      );

      await advance(tester, 1900);
      // Menoleh (2 frame) lalu lurus (2 frame), jeda poll 0,65 dtk.
      await advance(tester, 2100);

      expect(scans, 1, reason: 'foto dikirim setelah tantangan gerakan selesai');
      expect(
        analyzer.analyzed.take(4),
        [
          FaceGuideTarget.left,
          FaceGuideTarget.left,
          FaceGuideTarget.center,
          FaceGuideTarget.center,
        ],
      );
      expect(find.byIcon(Icons.check_circle), findsOneWidget);

      await close(tester);
    },
  );

  testWidgets(
    'liveness: gerakan gagal menolak pindai tanpa mengirim foto ke server',
    (tester) async {
      var scans = 0;
      final analyzer = FakeFaceAnalyzer(
        // Wajah selalu lurus, jadi tantangan "menoleh" tidak pernah terpenuhi.
        onFrame: (jpeg, target) => FrameAnalysis(
          observation: evaluateFrame(
            target: target,
            mirrored: true,
            limits: PoseLimits.attendance,
            box: const FaceBox(
              left: 0.35,
              top: 0.30,
              width: 0.30,
              height: 0.40,
            ),
            pose: const FacePose(yaw: 0, pitch: 0, rollDeg: 0),
            metrics: const FaceMetrics(
              brightness: 128,
              contrast: 40,
              sharpness: 30,
            ),
            faceCount: 1,
          ),
          sourceAspect: 0.75,
        ),
      );
      await open(
        tester,
        (cls, image) async {
          scans++;
          return match(1, 'Ahmad Rizky');
        },
        analyzer: analyzer,
        enableLiveness: true,
        livenessTurn: FaceGuideTarget.left,
      );

      await advance(tester, 1900);
      await advance(tester, 12000);

      expect(scans, 0, reason: 'gambar statis tidak boleh dikirim ke server');
      expect(
        find.text('Gerakan verifikasi gagal, coba lagi'),
        findsOneWidget,
      );
      expect(find.textContaining('Tercatat hadir: 0 siswa'), findsOneWidget);

      await close(tester);
    },
  );
}
