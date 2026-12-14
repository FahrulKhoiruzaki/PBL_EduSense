// Impor bersyarat: `google_mlkit_face_detection` memakai FFI sehingga tidak boleh
// ikut dikompilasi untuk web (website dan portal orang tua). Web memakai stub.
export 'face_analyzer_stub.dart'
    if (dart.library.io) 'face_analyzer_device.dart';
