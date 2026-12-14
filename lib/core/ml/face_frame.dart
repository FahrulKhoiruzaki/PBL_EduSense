import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'face_embedder.dart' show CropBox, faceCropBox, faceInputSize;
import 'face_guide.dart';

/// Pengolahan frame wajah yang murni Dart (tanpa ML Kit/kamera) supaya bisa
/// diuji tanpa perangkat.
///
/// Analyzer (overlay panduan) dan embedder (model TFLite) memakai jalur yang
/// sama: decode + koreksi orientasi + perkecil, lalu crop 160x160 dengan
/// kemiringan kepala dikoreksi dari posisi mata. Dengan begitu kualitas yang
/// divalidasi di layar sama dengan gambar yang dikirim ke model.

/// Frame yang sudah dinormalkan orientasinya dan diperkecil sampai [aspect].
class DecodedFaceFrame {
  const DecodedFaceFrame({required this.image, required this.aspect});

  final img.Image image;

  /// Lebar / tinggi frame; dipakai overlay untuk memetakan kotak wajah.
  final double aspect;
}

/// Decode JPEG/PNG, koreksi orientasi EXIF, lalu perkecil sisi terpanjang ke
/// [maxSide] (tidak diperbesar). `null` bila berkas bukan gambar valid.
DecodedFaceFrame? decodeFaceFrame(Uint8List bytes, {required int maxSide}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;

  var image = img.bakeOrientation(decoded);
  final longest = math.max(image.width, image.height);
  if (longest > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(
            image,
            width: maxSide,
            interpolation: img.Interpolation.linear,
          )
        : img.copyResize(
            image,
            height: maxSide,
            interpolation: img.Interpolation.linear,
          );
  }
  return DecodedFaceFrame(
    image: image,
    aspect: image.width / image.height,
  );
}

/// Kemiringan garis mata dalam derajat (-90..90], atau `null` bila kedua titik
/// terlalu berdekatan untuk diukur.
///
/// Nilai positif berarti mata kanan (di layar) lebih rendah; [alignedFaceCrop]
/// memutar crop sebesar nilai ini agar garis mata kembali horizontal.
double? eyeRollDegrees(FacePoint leftEye, FacePoint rightEye) {
  final dx = rightEye.x - leftEye.x;
  final dy = rightEye.y - leftEye.y;
  if (dx.abs() < 1 && dy.abs() < 1) return null;

  final angle = math.atan2(dy, dx) * 180 / math.pi;
  if (angle > 90) return angle - 180;
  if (angle <= -90) return angle + 180;
  return angle;
}

/// Sudut terkecil yang dianggap perlu dikoreksi; di bawah ini crop biasa sudah
/// cukup dan lebih cepat (tidak ada rotasi).
const faceAlignMinRollDeg = 1.0;

/// Crop wajah 160x160 untuk model.
///
/// Kotak deteksi diperlebar dengan margin proporsional [faceCropBox], lalu
/// diputar sebesar kemiringan garis mata bila [leftEye]/[rightEye] tersedia.
/// Rotasi dilakukan pada potongan kecil di sekitar wajah (bukan seluruh frame)
/// sehingga cepat, dan crop akhir tetap persis 160x160. Bila wajah terlalu
/// dekat tepi gambar sehingga potongan rotasi tidak utuh, dipakai crop biasa.
img.Image? alignedFaceCrop({
  required img.Image image,
  required CropBox box,
  FacePoint? leftEye,
  FacePoint? rightEye,
  int size = faceInputSize,
}) {
  final width = box.right - box.left;
  final height = box.bottom - box.top;
  if (width <= 0 || height <= 0) return null;

  final roll = leftEye == null || rightEye == null
      ? null
      : eyeRollDegrees(leftEye, rightEye);
  if (roll == null || roll.abs() < faceAlignMinRollDeg) {
    return _resizeCrop(image, box, size);
  }

  // Potongan persegi yang memuat seluruh kotak pada sudut apa pun.
  final centerX = (box.left + box.right) / 2;
  final centerY = (box.top + box.bottom) / 2;
  final half = (math.sqrt(width * width + height * height) / 2).ceil() + 2;
  final left = (centerX - half).round();
  final top = (centerY - half).round();
  final side = half * 2;
  if (left < 0 ||
      top < 0 ||
      left + side > image.width ||
      top + side > image.height) {
    return _resizeCrop(image, box, size);
  }

  final patch = img.copyCrop(
    image,
    x: left,
    y: top,
    width: side,
    height: side,
  );
  final rotated = img.copyRotate(
    patch,
    angle: -roll,
    interpolation: img.Interpolation.linear,
  );

  // Rotasi mengembang-kan kanvas tetapi pusatnya tetap di tengah, jadi crop
  // seukuran kotak margin di tengah kanvas berisi wajah yang sudah tegak.
  final cropLeft = ((rotated.width - width) / 2).round();
  final cropTop = ((rotated.height - height) / 2).round();
  final crop = img.copyCrop(
    rotated,
    x: cropLeft.clamp(0, math.max(0, rotated.width - width)),
    y: cropTop.clamp(0, math.max(0, rotated.height - height)),
    width: width,
    height: height,
  );
  return img.copyResize(
    crop,
    width: size,
    height: size,
    interpolation: img.Interpolation.linear,
  );
}

img.Image _resizeCrop(img.Image image, CropBox box, int size) {
  return img.copyResize(
    img.copyCrop(
      image,
      x: box.left,
      y: box.top,
      width: box.right - box.left,
      height: box.bottom - box.top,
    ),
    width: size,
    height: size,
    interpolation: img.Interpolation.linear,
  );
}
