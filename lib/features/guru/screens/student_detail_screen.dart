import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../widgets/period_selector.dart';
import '../widgets/student_target_view.dart';
import '../../../models/app_models.dart';
import '../../../core/theme.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/report_sections.dart';
import '../../../widgets/avatar.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/status_badge.dart';
import 'grades_screen.dart';
import 'history_screen.dart';

/// Detail akademik siswa. Semua angka berasal dari rapor backend pada periode terpilih; wali
/// kelas melihat seluruh mapel, guru mapel hanya mapel yang diampu (dibatasi backend).
///
/// Grafik perkembangan memakai [StudentDevelopmentSection] (riwayat sudah dibatasi server
/// sesuai peran).
class StudentDetailScreen extends StatelessWidget {
  const StudentDetailScreen({super.key, required this.target});

  final StudentTarget target;

  @override
  Widget build(BuildContext context) => StudentTargetView(
    title: 'Detail Siswa', target: target,
    builder: (ref, student) => _detail(context, ref, student),
  );

  Widget _detail(BuildContext context, WidgetRef ref, Student s) {
    final cls = target.$1;
    final isWali = ref.watch(isWaliProvider);
    final key = target;

    return ScreenScaffold(
      title: 'Detail Siswa',
      banner: ref.watch(waliBannerProvider),
      children: [
        CustomCard(
          child: Column(
            children: [
              Avatar(name: s.name, size: 72, fontSize: 22),
              const SizedBox(height: 8),
              Text(s.name, style: context.styleH2),
              Text('Kelas $cls', style: context.styleMuted),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  StatusBadge.classification(s.classification),
                  StatusBadge.attendance(s.status),
                ],
              ),
              Text('Kehadiran hari ini: ${s.status.label}${s.time.isEmpty ? '' : ' · ${s.time}'}',
                  style: context.styleCaption),
            ],
          ),
        ),
        const PeriodSelector(),
        ref.watch(studentReportProvider(key)).when(
              loading: () => const LoadingList(count: 3),
              error: (e, _) =>
                  ErrorRetry(error: e, onRetry: () => ref.invalidate(studentReportProvider(key))),
              data: (report) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StudentReportView(
                    report: report,
                    subjectsTitle:
                        isWali ? 'Nilai seluruh mata pelajaran' : 'Nilai mata pelajaran yang Anda ampu',
                    noSubjectsMessage: isWali
                        ? 'Belum ada mata pelajaran yang berlaku pada periode ini.'
                        : 'Anda belum ditugaskan mengajar mata pelajaran di kelas ini.',
                    // Grafik khusus Literasi/Numerasi dipertahankan hanya di portal orang tua.
                    showCategoryScores: false,
                  ),
                  // Grafik perkembangan akademik siswa (revisi final): riwayat sudah dibatasi
                  // server sesuai peran — wali kelas semua mapel sejak data tersedia; guru mapel
                  // hanya sejak semester pertama ia mencatat nilai siswa itu.
                  StudentDevelopmentSection(report: report),
                ],
              ),
            ),
        Row(
          children: [
            if (!isWali) ...[
              Expanded(
                child: CustomButton(
                  label: 'Tambah Nilai',
                  variant: ButtonVariant.outline,
                  expanded: true,
                  onPressed: () => showGradeFormSheet(context, target: target, openGradesAfter: true),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: CustomButton(
                label: 'Riwayat Perkembangan',
                expanded: true,
                onPressed: () => pushPage(context, HistoryScreen(target: target)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
