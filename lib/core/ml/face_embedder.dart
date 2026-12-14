import 'dart:math' as math;
import 'dart:typed_data';

/// Versi embedding. HARUS sama dengan `FACENET_MODEL_VERSION` di backend
/// (`backend/app/services/ml_service.py`) dan `model_version` di metadata model TFLite
/// (notebook 00, Bagian 10). Embedding hanya dibandingkan dengan versi yang sama.
const faceModelVersion = 'facenet-vggface2-512-v1';

const faceEmbeddingSize = 512;
const faceInputSize = 160;

/// Letak berkas model; dibuat oleh notebook 00 Bagian 10 lalu disalin ke `assets/ml/`.
const faceModelAsset = 'assets/ml/facenet_vggface2_512.tflite';

/// Margin crop relatif terhadap ukuran wajah, sama dengan `MARGIN` di notebook dan
/// `FaceNetEmbedder.MARGIN` backend. Nilai 20 berarti total margin = 20/140 dari sisi wajah,
/// dibagi dua per sisi (bukan 20 piksel tetap).
const faceCropMargin = 20;

/// Gerbang kualitas, sama dengan backend (`MIN_FACE_PX`, `MIN_SHARPNESS`).
const faceMinPixels = 60;
const faceMinSharpness = 15.0;

/// Sisi terpanjang foto yang diproses; lebih besar diperkecil (sama dengan `MAX_IMAGE_SIDE`).
const faceMaxImageSide = 1600;

class FaceEmbedding {
  const FaceEmbedding(this.vector);

  /// 512 angka, sudah L2-normalisasi.
  final List<double> vector;

  String get modelVersion => faceModelVersion;
}

sealed class FaceEmbedOutcome {
  const FaceEmbedOutcome();
}

class FaceEmbedded extends FaceEmbedOutcome {
  const FaceEmbedded(this.embedding);

  final FaceEmbedding embedding;
}

/// Tidak ada wajah yang layak dipakai pada foto (tidak terdeteksi, terlalu kecil, atau buram).
class FaceNotFound extends FaceEmbedOutcome {
  const FaceNotFound(this.message);

  final String message;
}

/// Menghitung embedding wajah di perangkat dari satu foto JPEG.
abstract interface class FaceEmbedder {
  /// `true` bila model dan detektor siap di perangkat ini. Hasilnya di-cache.
  ///
  /// `false` pada web/desktop, atau bila berkas model belum ada di `assets/ml/`; pemanggil
  /// lalu mengirim foto ke server seperti sebelumnya.
  Future<bool> isAvailable();

  /// Hanya boleh dipanggil bila [isAvailable] `true`.
  Future<FaceEmbedOutcome> embed(Uint8List jpeg);
}

/// Dipakai di platform tanpa dukungan ML perangkat (web) dan di tes.
class UnavailableFaceEmbedder implements FaceEmbedder {
  const UnavailableFaceEmbedder();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<FaceEmbedOutcome> embed(Uint8List jpeg) =>
      throw StateError('FaceEmbedder tidak tersedia di platform ini.');
}

typedef CropBox = ({int left, int top, int right, int bottom});

/// Kotak crop wajah: kotak deteksi diperlebar dengan margin proporsional terhadap ukuran wajah,
/// sama dengan `facenet_pytorch.models.utils.detect_face.extract_face` yang dipakai notebook:
///
///   total margin = margin * sisi_wajah / (160 - margin)
///   per sisi     = total margin / 2
///
/// Margin horizontal dan vertikal dihitung terpisah karena kotak wajah tidak selalu persegi.
/// Hasilnya dipotong ke batas gambar, lalu diubah ke 160x160 tanpa mempertahankan rasio.
CropBox faceCropBox({
  required double left,
  required double top,
  required double right,
  required double bottom,
  required int imageWidth,
  required int imageHeight,
  int margin = faceCropMargin,
}) {
  final scale = margin / (faceInputSize - margin);
  final halfX = (right - left) * scale / 2;
  final halfY = (bottom - top) * scale / 2;
  return (
    left: math.max(0, (left - halfX).toInt()),
    top: math.max(0, (top - halfY).toInt()),
    right: math.min(imageWidth, (right + halfX).toInt()),
    bottom: math.min(imageHeight, (bottom + halfY).toInt()),
  );
}

/// Variansi filter Laplacian pada skala abu-abu (ukuran ketajaman). Sama dengan
/// `laplacian_variance` di backend: abu-abu ITU-R 601, tetangga 4, variansi populasi.
double laplacianVariance(Uint8List rgb, int width, int height) {
  if (width < 3 || height < 3 || rgb.length < width * height * 3) return 0;

  final gray = Float64List(width * height);
  for (var i = 0, p = 0; i < gray.length; i++, p += 3) {
    gray[i] = ((rgb[p] * 299 + rgb[p + 1] * 587 + rgb[p + 2] * 114) ~/ 1000).toDouble();
  }

  var sum = 0.0;
  var sumSquares = 0.0;
  var count = 0;
  for (var y = 1; y < height - 1; y++) {
    for (var x = 1; x < width - 1; x++) {
      final i = y * width + x;
      final lap = gray[i - width] + gray[i + width] + gray[i - 1] + gray[i + 1] - 4 * gray[i];
      sum += lap;
      sumSquares += lap * lap;
      count++;
    }
  }
  final mean = sum / count;
  return sumSquares / count - mean * mean;
}

/// Input model: piksel RGB mentah 0-255 sebagai float32, urutan NHWC. Praproses
/// `(x - 127.5) / 128` dan L2-normalisasi sudah ada di dalam model, jadi tidak diulang di sini.
Float32List faceModelInput(Uint8List rgb) {
  const expected = faceInputSize * faceInputSize * 3;
  if (rgb.length != expected) {
    throw ArgumentError('Crop harus $faceInputSize x $faceInputSize RGB ($expected byte).');
  }
  final input = Float32List(expected);
  for (var i = 0; i < expected; i++) {
    input[i] = rgb[i].toDouble();
  }
  return input;
}

/// L2-normalisasi; `null` bila vektor bukan angka terbatas atau berpanjang nol.
List<double>? l2Normalize(List<double> values) {
  var sumSquares = 0.0;
  for (final v in values) {
    if (!v.isFinite) return null;
    sumSquares += v * v;
  }
  final norm = math.sqrt(sumSquares);
  if (!norm.isFinite || norm == 0) return null;
  return [for (final v in values) v / norm];
}
