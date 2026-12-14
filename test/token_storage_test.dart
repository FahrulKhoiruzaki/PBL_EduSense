import 'package:edu_sense/core/network/token_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<PrefsTokenStorage> _storage() async =>
    PrefsTokenStorage(await SharedPreferences.getInstance());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('token dengan "Ingat saya" bertahan di instance baru (restart aplikasi)', () async {
    final first = await _storage();
    await first.write('token-123', remember: true);

    // Simulasi aplikasi ditutup lalu dibuka lagi: instance baru, memori kosong.
    final second = await _storage();
    expect(await second.read(), 'token-123');
  });

  test('token tanpa "Ingat saya" hanya hidup di memori', () async {
    final first = await _storage();
    await first.write('token-123', remember: false);
    expect(await first.read(), 'token-123');

    final second = await _storage();
    expect(await second.read(), isNull);
  });

  test('login ulang tanpa "Ingat saya" menghapus token tersimpan sebelumnya', () async {
    final first = await _storage();
    await first.write('token-lama', remember: true);
    await first.write('token-baru', remember: false);

    final second = await _storage();
    expect(await second.read(), isNull);
  });

  test('clear menghapus token dari memori dan perangkat', () async {
    final first = await _storage();
    await first.write('token-123', remember: true);
    await first.clear();

    expect(await first.read(), isNull);
    final second = await _storage();
    expect(await second.read(), isNull);
  });

  test('email terakhir bertahan di instance baru (restart aplikasi)', () async {
    final first = PrefsLastEmailStorage(await SharedPreferences.getInstance());
    await first.write('guru.waliKelas', 'guru@sdn02.sch.id');

    final second = PrefsLastEmailStorage(await SharedPreferences.getInstance());
    expect(await second.read('guru.waliKelas'), 'guru@sdn02.sch.id');
  });

  test('email terakhir tersimpan per role: role lain tidak ikut terisi', () async {
    final storage = PrefsLastEmailStorage(await SharedPreferences.getInstance());
    await storage.write('guru.waliKelas', 'wali@sdn02.sch.id');
    await storage.write('web.admin', 'admin@sdn02.sch.id');

    expect(await storage.read('guru.waliKelas'), 'wali@sdn02.sch.id');
    expect(await storage.read('guru.guruMapel'), isNull);
    expect(await storage.read('web.admin'), 'admin@sdn02.sch.id');
    expect(await storage.read('web.ortu'), isNull);
  });

  test('email terakhir tidak ikut terhapus saat token di-clear (logout)', () async {
    final prefs = await SharedPreferences.getInstance();
    final tokens = PrefsTokenStorage(prefs);
    final emails = PrefsLastEmailStorage(prefs);
    await emails.write('guru.waliKelas', 'guru@sdn02.sch.id');
    await tokens.write('token-123', remember: true);

    await tokens.clear();

    expect(await tokens.read(), isNull);
    expect(await emails.read('guru.waliKelas'), 'guru@sdn02.sch.id');
  });
}
