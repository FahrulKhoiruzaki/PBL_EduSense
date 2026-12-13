import 'dart:typed_data';

import 'package:edu_sense/core/ml/face_embedder.dart';
import 'package:edu_sense/core/ml/face_frame.dart';
import 'package:edu_sense/core/ml/face_guide.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Kotak crop di sekitar dua titik mata buatan pada gambar uji.
const _eyeLeft = FacePoint(90, 100);
const _eyeRight = FacePoint(150, 120);
const _box = (left: 60, top: 50, right: 180, bottom: 170);

/// Y pusat piksel gelap pada separuh kiri/kanan gambar.
(double, double) _eyeRows(img.Image image) {
  var leftSum = 0.0;
  var leftCount = 0;
  var rightSum = 0.0;
  var rightCount = 0;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      if (pixel.r > 80 || pixel.g > 80 || pixel.b > 80) continue;
      if (x < image.width / 2) {
        leftSum += y;
        leftCount++;
      } else {
        rightSum += y;
        rightCount++;
      }
    }
  }
  expect(leftCount, greaterThan(0));
  expect(rightCount, greaterThan(0));
  return (leftSum / leftCount, rightSum / rightCount);
}

void main() {
  group('decodeFaceFrame', () {
    test('berkas bukan gambar ditolak', () {
      expect(
        decodeFaceFrame(Uint8List.fromList([1, 2, 3]), maxSide: 800),
        isNull,
      );
    });

    test('sisi terpanjang diperkecil sampai maxSide, aspek dipertahankan', () {
      final source = img.Image(width: 1000, height: 500);
      img.fill(source, color: img.ColorRgb8(120, 120, 120));

      final frame = decodeFaceFrame(img.encodePng(source), maxSide: 800)!;

      expect(frame.image.width, 800);
      expect(frame.image.height, 400);
      expect(frame.aspect, closeTo(2, 1e-9));
    });

    test('gambar yang sudah kecil tidak diperbesar', () {
      final source = img.Image(width: 100, height: 80);
      img.fill(source, color: img.ColorRgb8(120, 120, 120));

      final frame = decodeFaceFrame(img.encodePng(source), maxSide: 800)!;

      expect(frame.image.width, 100);
      expect(frame.image.height, 80);
      expect(frame.aspect, closeTo(1.25, 1e-9));
    });
  });

  group('eyeRollDegrees', () {
    test('mata sejajar bernilai nol', () {
      expect(
        eyeRollDegrees(const FacePoint(40, 50), const FacePoint(60, 50)),
        closeTo(0, 1e-12),
      );
    });

    test('mata kanan lebih rendah bernilai positif', () {
      final roll = eyeRollDegrees(
        const FacePoint(40, 50),
        const FacePoint(60, 70),
      )!;
      expect(roll, closeTo(45, 1e-9));
    });

    test('mata kanan lebih tinggi bernilai negatif', () {
      final roll = eyeRollDegrees(
        const FacePoint(40, 70),
        const FacePoint(60, 50),
      )!;
      expect(roll, closeTo(-45, 1e-9));
    });

    test('titik terlalu berdekatan tidak bisa diukur', () {
      expect(
        eyeRollDegrees(const FacePoint(40, 50), const FacePoint(40.5, 50.5)),
        isNull,
      );
    });
  });

  group('alignedFaceCrop', () {
    test('tanpa titik mata memakai crop biasa 160x160', () {
      final source = img.Image(width: 240, height: 240);
      img.fill(source, color: img.ColorRgb8(200, 180, 160));

      final crop = alignedFaceCrop(image: source, box: _box)!;

      expect(crop.width, faceInputSize);
      expect(crop.height, faceInputSize);
    });

    test('kemiringan kepala dikoreksi: kedua mata menjadi sejajar', () {
      final source = img.Image(width: 240, height: 240);
      img.fill(source, color: img.ColorRgb8(240, 240, 240));
      for (final eye in [_eyeLeft, _eyeRight]) {
        img.fillRect(
          source,
          x1: eye.x.toInt() - 5,
          y1: eye.y.toInt() - 5,
          x2: eye.x.toInt() + 5,
          y2: eye.y.toInt() + 5,
          color: img.ColorRgb8(0, 0, 0),
        );
      }

      final crop = alignedFaceCrop(
        image: source,
        box: _box,
        leftEye: _eyeLeft,
        rightEye: _eyeRight,
      )!;

      expect(crop.width, faceInputSize);
      expect(crop.height, faceInputSize);
      final (leftRow, rightRow) = _eyeRows(crop);
      expect(
        (leftRow - rightRow).abs(),
        lessThan(4),
        reason: 'setelah rotasi, kedua mata harus berada pada baris yang sama',
      );
    });

    test('kemiringan di bawah ambang memakai crop biasa yang tetap 160x160', () {
      final source = img.Image(width: 240, height: 240);
      img.fill(source, color: img.ColorRgb8(200, 180, 160));

      final crop = alignedFaceCrop(
        image: source,
        box: _box,
        leftEye: const FacePoint(90, 100),
        rightEye: const FacePoint(150, 100.5),
      )!;

      expect(crop.width, faceInputSize);
      expect(crop.height, faceInputSize);
    });

    test('wajah dekat tepi memakai crop biasa tanpa error', () {
      final source = img.Image(width: 240, height: 240);
      img.fill(source, color: img.ColorRgb8(200, 180, 160));

      final crop = alignedFaceCrop(
        image: source,
        box: (left: 0, top: 0, right: 120, bottom: 120),
        leftEye: const FacePoint(40, 40),
        rightEye: const FacePoint(80, 70),
      )!;

      expect(crop.width, faceInputSize);
      expect(crop.height, faceInputSize);
    });

    test('kotak kosong ditolak', () {
      final source = img.Image(width: 240, height: 240);
      expect(
        alignedFaceCrop(
          image: source,
          box: (left: 100, top: 100, right: 100, bottom: 100),
        ),
        isNull,
      );
    });
  });
}
