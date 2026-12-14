// Impor bersyarat: `tflite_flutter` memakai dart:ffi sehingga tidak boleh ikut dikompilasi
// untuk web (website dan portal orang tua). Web otomatis memakai versi stub.
export 'face_embedder_stub.dart' if (dart.library.io) 'face_embedder_device.dart';
