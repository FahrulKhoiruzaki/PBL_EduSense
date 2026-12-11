import 'package:shared_preferences/shared_preferences.dart';

abstract interface class TokenStorage {
  Future<String?> read();

  /// [remember] menentukan apakah token disimpan ke perangkat (sesi bertahan
  /// setelah aplikasi ditutup) atau hanya di memori (harus login ulang).
  Future<void> write(String token, {bool remember = true});

  Future<void> clear();
}

class MemoryTokenStorage implements TokenStorage {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token, {bool remember = true}) async =>
      _token = token;

  @override
  Future<void> clear() async => _token = null;
}

/// Penyimpanan token di perangkat (SharedPreferences) untuk fitur "Ingat saya".
///
/// [SharedPreferences] diberikan sudah jadi (dimuat di `main`) karena memuatnya
/// secara malas lewat platform channel tidak pernah selesai di widget test.
///
/// Token selalu disalin ke memori agar pembacaan berikutnya cepat; penulisan
/// ke disk hanya dilakukan bila [remember] aktif. Menulis dengan
/// [remember] == false sekaligus menghapus token tersimpan sebelumnya supaya
/// sesi lama tidak ikut terpulihkan.
class PrefsTokenStorage implements TokenStorage {
  PrefsTokenStorage(this._prefs);

  static const _key = 'auth_token';

  final SharedPreferences _prefs;
  String? _token;
  var _read = false;

  @override
  Future<String?> read() async {
    if (_read) return _token;
    _read = true;
    return _token = _prefs.getString(_key);
  }

  @override
  Future<void> write(String token, {bool remember = true}) async {
    _read = true;
    _token = token;
    if (remember) {
      await _prefs.setString(_key, token);
    } else {
      await _prefs.remove(_key);
    }
  }

  @override
  Future<void> clear() async {
    _read = true;
    _token = null;
    await _prefs.remove(_key);
  }
}

/// Penyimpanan email terakhir yang sukses login per role/portal, untuk prefill
/// kolom email di layar login. Email hanya diisi otomatis pada role yang memang
/// pernah berhasil login dengan akun tersebut — akun tanpa akses ke role itu
/// tidak ikut terisi. Berbeda dengan token: TIDAK dihapus saat logout.
abstract interface class LastEmailStorage {
  /// [scope] membedakan portal/role, misalnya `guru.waliKelas` atau `web.admin`.
  Future<String?> read(String scope);

  Future<void> write(String scope, String email);
}

class MemoryLastEmailStorage implements LastEmailStorage {
  final _emails = <String, String>{};

  @override
  Future<String?> read(String scope) async => _emails[scope];

  @override
  Future<void> write(String scope, String email) async => _emails[scope] = email;
}

class PrefsLastEmailStorage implements LastEmailStorage {
  PrefsLastEmailStorage(this._prefs);

  static const _prefix = 'last_login_email.';

  final SharedPreferences _prefs;

  @override
  Future<String?> read(String scope) async => _prefs.getString('$_prefix$scope');

  @override
  Future<void> write(String scope, String email) =>
      _prefs.setString('$_prefix$scope', email);
}
