import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Kept outside account state: signing out must not erase a device preference.
const themeModeKey = 'edusense.theme.mode';
final themePrefsProvider = Provider<SharedPreferences?>((ref) => null);
final appThemeModeProvider = NotifierProvider<DeviceTheme, ThemeMode>(
  DeviceTheme.new,
);

class DeviceTheme extends Notifier<ThemeMode> {
  @override
  ThemeMode build() =>
      switch (ref.watch(themePrefsProvider)?.getString(themeModeKey)) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };

  Future<bool> choose(ThemeMode mode) async {
    final storage = ref.read(themePrefsProvider);
    state = mode;
    try {
      return await storage?.setString(themeModeKey, mode.name) ?? false;
    } on Exception {
      return false;
    }
  }
}

class ThemeMenuButton extends ConsumerWidget {
  const ThemeMenuButton({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appThemeModeProvider);
    const names = {
      ThemeMode.system: 'Sistem',
      ThemeMode.light: 'Terang',
      ThemeMode.dark: 'Gelap',
    };
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Tema: ${names[current]}',
      icon: Icon(Icons.brightness_6_outlined, color: color),
      onSelected: (mode) async {
        final saved = await ref
            .read(appThemeModeProvider.notifier)
            .choose(mode);
        if (!saved && context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'Tema berubah, tetapi belum tersimpan di perangkat.',
              ),
            ),
          );
        }
      },
      itemBuilder: (_) => [
        for (final mode in names.keys)
          CheckedPopupMenuItem<ThemeMode>(
            value: mode,
            checked: mode == current,
            child: Text(names[mode]!),
          ),
      ],
    );
  }
}
