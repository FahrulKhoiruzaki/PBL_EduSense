import 'dart:convert';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:edu_sense/core/camera.dart';
import 'package:edu_sense/core/media_picker.dart';
import 'package:edu_sense/core/network/api_client.dart';
import 'package:edu_sense/core/network/token_storage.dart';
import 'package:edu_sense/features/admin/data/cms_models.dart';
import 'package:edu_sense/features/guru/screens/face_enrollment_screen.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    requests.add('${o.method} ${o.uri.path}');
    final body = o.method == 'POST'
        ? {'siswa_id': 1, 'jumlah_foto': 2, 'model_version': 'v'}
        : {'siswa_id': 1, 'jumlah_foto': 2, 'maksimum': 5};
    final status = o.method == 'DELETE' ? 204 : (o.method == 'POST' ? 201 : 200);
    return ResponseBody.fromString(
      o.method == 'DELETE' ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoCamera implements FaceCamera {
  @override
  CameraLensDirection get lensDirection => CameraLensDirection.front;

  @override
  Future<void> initialize({CameraLensDirection preferred = CameraLensDirection.front}) async {
    throw const CameraUnavailable();
  }

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.shrink();

  @override
  Future<Uint8List> capture() async => throw const CameraUnavailable();

  @override
  Future<void> dispose() async {}
}

class _FakeCamera implements FaceCamera {
  var captures = 0;

  @override
  CameraLensDirection get lensDirection => CameraLensDirection.front;

  @override
  Future<void> initialize({CameraLensDirection preferred = CameraLensDirection.front}) async {}

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();

  @override
  Future<Uint8List> capture() async => Uint8List.fromList([++captures]);

  @override
  Future<void> dispose() async {}
}

class _Picker implements MediaPicker {
  @override
  Future<PickedImage?> pick() async =>
      PickedImage(name: 'wajah.jpg', bytes: Uint8List.fromList([1, 2, 3]));
}

void main() {
  testWidgets('mode gerakan memberi instruksi dan mendaftarkan 5 foto otomatis', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = FakeGuruRepository();
    final camera = _FakeCamera();
    const student = Student(
      id: 1,
      name: 'Ahmad Rizky',
      classification: null,
      status: AttendanceStatus.hadir,
      literasi: 0,
      numerasi: 0,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          guruRepositoryProvider.overrideWithValue(repo),
          mediaPickerProvider.overrideWithValue(_Picker()),
          faceCameraFactoryProvider.overrideWithValue(() => camera),
        ],
        child: harnessApp(const FaceEnrollCaptureScreen(classCode: '5A', student: student)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Daftar dengan Gerakan (Otomatis)'));
    await tester.pump();
    expect(find.text('Bersiap…'), findsWidgets);

    // Jeda persiapan 2 detik, lalu tiap gerakan menunggu 2,5 detik sebelum foto diambil.
    await tester.pump(const Duration(milliseconds: 2100));
    // Instruksi tampil di kamera dan di daftar gerakan.
    expect(find.text('Hadap lurus ke kamera'), findsNWidgets(2));
    // Foto pertama terdeteksi: tanda hijau muncul.
    await tester.pump(const Duration(milliseconds: 2600));
    expect(find.text('Wajah terdeteksi'), findsOneWidget);
    for (var i = 1; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 2600));
    }
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(repo.enrolledFaces.length, 5);
    expect(find.text('Foto terdaftar: 5 dari 5'), findsOneWidget);
    expect(find.text('Selesai: 5 foto terdaftar.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  test('ApiGuruRepository memakai endpoint pendaftaran wajah', () async {
    final adapter = _Adapter();
    final tokens = MemoryTokenStorage();
    await tokens.write('tok');
    final repo = ApiGuruRepository(
      ApiClient(
        tokens: tokens,
        dio: Dio()..httpClientAdapter = adapter,
        baseUrl: 'http://api.test/api/v1',
      ),
    );

    final result = await repo.enrollFace(
      classCode: '5A',
      studentId: 1,
      image: Uint8List.fromList([1, 2, 3]),
    );
    await repo.resetFace(classCode: '5A', studentId: 1);

    expect(result.photoCount, 2);
    expect(result.maxPhotos, 5);
    expect(adapter.requests, [
      'POST /api/v1/guru/classes/5A/students/1/face',
      'GET /api/v1/guru/classes/5A/students/1/face',
      'DELETE /api/v1/guru/classes/5A/students/1/face',
    ]);
  });

  testWidgets('wali kelas mendaftarkan wajah dari galeri dan jumlah foto bertambah',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = FakeGuruRepository();
    const student = Student(
      id: 1,
      name: 'Ahmad Rizky',
      classification: null,
      status: AttendanceStatus.hadir,
      literasi: 0,
      numerasi: 0,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          guruRepositoryProvider.overrideWithValue(repo),
          mediaPickerProvider.overrideWithValue(_Picker()),
          faceCameraFactoryProvider.overrideWithValue(_NoCamera.new),
        ],
        child: harnessApp(const FaceEnrollCaptureScreen(classCode: '5A', student: student)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Foto terdaftar: 0 dari 5'), findsOneWidget);
    expect(find.text('Kamera tidak tersedia pada perangkat ini.'), findsOneWidget);

    await tester.tap(find.text('Pilih dari Galeri'));
    await tester.pumpAndSettle();

    expect(repo.enrolledFaces.length, 1);
    expect(repo.enrolledFaces.first.$1, '5A');
    expect(repo.enrolledFaces.first.$2, 1);
    expect(find.text('Foto terdaftar: 1 dari 5'), findsOneWidget);
    expect(find.text('Foto berhasil didaftarkan.'), findsOneWidget);

    // Biarkan timer toast selesai agar tidak ada timer tertunda di akhir tes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
