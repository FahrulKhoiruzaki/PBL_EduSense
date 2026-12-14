import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/common_widgets.dart';

/// Identitas pada route: kode kelas dan ID backend, bukan indeks hasil filter.
typedef StudentTarget = (String, int);

class StudentTargetView extends ConsumerWidget {
  const StudentTargetView({super.key, required this.target, required this.title, required this.builder});

  final StudentTarget target;
  final String title;
  final Widget Function(WidgetRef, Student) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget state(Widget child) => ScreenScaffold(title: title, children: [child]);
    if (ref.watch(selectedClassProvider) != target.$1) {
      return state(const EmptyState('Kelas telah berubah. Buka kembali siswa dari daftar kelas.'));
    }
    final provider = classDataAsyncProvider(target.$1);
    return ref.watch(provider).when(
      skipLoadingOnRefresh: false,
      loading: () => state(const LoadingList()),
      error: (error, _) => state(ErrorRetry(error: error, onRetry: () => ref.invalidate(provider))),
      data: (data) {
        final student = data.students.where((s) => s.id == target.$2).firstOrNull;
        return student == null
            ? state(const EmptyState('Siswa tidak ditemukan di kelas ini.'))
            : builder(ref, student);
      },
    );
  }
}
