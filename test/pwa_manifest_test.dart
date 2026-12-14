import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Membaca file dari folder `web/` proyek ini, terlepas dari direktori kerja
/// tempat test dijalankan.
String _readWebFile(String name) {
  // Cari folder web/ dari direktori kerja atau naik sampai ditemukan.
  var dir = Directory.current;
  while (!Directory('${dir.path}/web').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail('Folder web/ tidak ditemukan dari ${Directory.current.path}');
    }
    dir = parent;
  }
  final file = File('${dir.path}/web/$name');
  expect(file.existsSync(), true, reason: 'web/$name harus ada');
  return file.readAsStringSync();
}

void main() {
  group('PWA manifest (web/manifest.json)', () {
    late Map<String, dynamic> manifest;

    setUpAll(() {
      manifest = jsonDecode(_readWebFile('manifest.json')) as Map<String, dynamic>;
    });

    test('memuat field identitas yang disyaratkan PWA', () {
      expect(manifest['name'], isA<String>().having((s) => s.length, 'len', greaterThan(0)));
      expect(manifest['short_name'], isA<String>().having((s) => s.length, 'len', greaterThan(0)));
      expect(manifest['start_url'], isA<String>());
      expect(manifest['description'], isA<String>().having((s) => s.length, 'len', greaterThan(0)));
    });

    test('display mode standalone agar terasa seperti aplikasi terinstall', () {
      expect(manifest['display'], 'standalone');
    });

    test('warna tema dan latar valid (format #RRGGBB)', () {
      for (final key in ['theme_color', 'background_color']) {
        final value = manifest[key] as String;
        expect(
          RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value),
          isTrue,
          reason: '$key harus berformat #RRGGBB, dapat: $value',
        );
      }
    });

    test('menyediakan ikon 192 dan 512 (termasuk maskable)', () {
      final icons = (manifest['icons'] as List).cast<Map<String, dynamic>>();
      String? iconFor(int size, String? purpose) {
        for (final icon in icons) {
          final purposes = (icon['purpose'] as String?)?.split(' ') ?? ['any'];
          final sizes = (icon['sizes'] as String).split(' ');
          final sizeMatch = sizes.any(
            (s) => s == '${size}x$size' || s == 'any',
          );
          if (sizeMatch && purposes.contains(purpose ?? 'any')) {
            return icon['src'] as String;
          }
        }
        return null;
      }

      expect(iconFor(192, null), isNotNull, reason: 'butuh ikon 192x192');
      expect(iconFor(512, null), isNotNull, reason: 'butuh ikon 512x512');
      expect(iconFor(192, 'maskable'), isNotNull, reason: 'butuh ikon maskable 192');
      expect(iconFor(512, 'maskable'), isNotNull, reason: 'butuh ikon maskable 512');
    });
  });

  group('PWA index.html (web/index.html)', () {
    late String html;

    setUpAll(() {
      html = _readWebFile('index.html');
    });

    test('menautkan manifest dan tema warna', () {
      expect(html, contains('rel="manifest"'));
      expect(
        html,
        contains('name="theme-color"'),
        reason: 'meta theme-color diperlukan agar warna UI browser mengikuti aplikasi',
      );
    });

    test('judul dan deskripsi bukan templat bawaan Flutter', () {
      expect(html, isNot(contains('<title>edu_sense</title>')));
      expect(html, isNot(contains('A new Flutter project.')));
    });
  });
}
