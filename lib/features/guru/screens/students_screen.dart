import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../../../core/theme.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/avatar.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/status_badge.dart';
import 'student_detail_screen.dart';

/// Daftar siswa satu kelas.
///
/// Data, pencarian, dan filter memakai provider yang sudah ada
/// ([studentListProvider] menangani pencarian nama + klasifikasi sekaligus).
/// Perubahan hanya pada tata letak/visual, bukan pada data atau navigasi.
class StudentsScreen extends ConsumerWidget {
  const StudentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final cls = ref.watch(selectedClassProvider);
    final isWali = ref.watch(isWaliProvider);
    final filter = ref.watch(filterProvider(Scopes.students));
    final query = ref.watch(searchQueryProvider(Scopes.students));
    final list = ref.watch(studentListProvider);
    final total = ref.watch(studentsProvider).length;
    final isFiltered = query.trim().isNotEmpty || filter != 'all';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ColoredBox(
          color: c.fo,
          child: Column(
            children: [
              _Header(
                title: isWali ? 'Siswa' : 'Daftar Siswa',
                classCode: cls,
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: SearchField(scope: Scopes.students, hint: 'Cari siswa'),
              ),
              _CategoryFilter(
                selected: filter,
                onSelected: (v) =>
                    ref.read(filterProvider(Scopes.students).notifier).set(v),
              ),
              Expanded(
                child: AsyncBody<ClassData>(
                  value: ref.watch(currentClassAsyncProvider),
                  onRetry: () {
                    if (cls.isNotEmpty) {
                      ref.invalidate(classDataAsyncProvider(cls));
                    }
                  },
                  loading: const Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: LoadingList(count: 4, height: 68),
                  ),
                  builder: (_) => ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      if (total > 0)
                        _ResultCount(
                          visible: list.length,
                          total: total,
                          filtered: isFiltered,
                        ),
                      if (list.isEmpty)
                        CustomCard(
                          child: EmptyState(
                            isFiltered
                                ? 'Tidak ada siswa yang cocok dengan pencarian atau filter ini.'
                                : 'Belum ada siswa pada kelas ini.',
                          ),
                        )
                      else
                        _StudentCard(students: list, classCode: cls),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.classCode});

  final String title;
  final String classCode;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 16, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kembali',
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, size: 22),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.styleH2,
            ),
          ),
          if (classCode.isNotEmpty) _ClassTag(classCode),
        ],
      ),
    );
  }
}

class _ClassTag extends StatelessWidget {
  const _ClassTag(this.classCode);

  final String classCode;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.primarySoft,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.mi),
      ),
      child: Text(
        'Kelas $classCode',
        style: context.styleBadge.copyWith(
          color: c.secondaryInk,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _CategoryFilter extends StatelessWidget {
  const _CategoryFilter({required this.selected, required this.onSelected});

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final options = <(String, String)>[
      ('all', 'Semua'),
      for (final k in Classification.values) (k.code, k.label),
    ];

    // Grid 2 kolom: Semua | Mahir, lalu Cukup | Perlu Pendampingan.
    // Semua pilihan tampil tanpa perlu digeser ke samping.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 8.0;
          final itemWidth = (constraints.maxWidth - gap) / 2;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final (value, label) in options)
                SizedBox(
                  width: itemWidth,
                  height: 44,
                  child: _CategoryPill(
                    key: ValueKey('student-filter-$value'),
                    label: label,
                    selected: value == selected,
                    onTap: () => onSelected(value),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.primary : Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? c.primary : c.si),
        ),
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              // Teks tetap satu baris; pada layar sangat sempit ikut mengecil,
              // bukan terpotong.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: context.styleBadge.copyWith(
                    fontSize: 13,
                    color: selected ? c.onPrimary : c.sl,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultCount extends StatelessWidget {
  const _ResultCount({
    required this.visible,
    required this.total,
    required this.filtered,
  });

  final int visible;
  final int total;
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        filtered ? 'Menampilkan $visible dari $total siswa' : '$total siswa',
        style: context.styleCaption,
      ),
    );
  }
}

class _StudentCard extends StatelessWidget {
  const _StudentCard({required this.students, required this.classCode});

  final List<IndexedStudent> students;
  final String classCode;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CustomCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < students.length; i++) ...[
            if (i > 0)
              // Pemisah halus, dimulai setelah avatar agar daftar tetap terbaca.
              Padding(
                padding: const EdgeInsets.only(left: 70),
                child: Divider(height: 1, thickness: 1, color: c.mi),
              ),
            _StudentRow(student: students[i].student, classCode: classCode),
          ],
        ],
      ),
    );
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow({required this.student, required this.classCode});

  final Student student;
  final String classCode;

  @override
  Widget build(BuildContext context) {
    final badge = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: StatusBadge.classification(student.classification),
    );

    return InkWell(
      onTap: () => pushPage(
        context,
        StudentDetailScreen(target: (classCode, student.id)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Di layar sempit badge pindah ke bawah nama agar label kategori
            // tidak terpotong dan nama siswa tetap lega.
            final stacked = constraints.maxWidth < 320;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Avatar(name: student.name, size: 44, fontSize: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        student.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.styleBold.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text('Kelas $classCode', style: context.styleCaption),
                      if (stacked) ...[
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerLeft, child: badge),
                      ],
                    ],
                  ),
                ),
                if (!stacked) ...[const SizedBox(width: 10), badge],
              ],
            );
          },
        ),
      ),
    );
  }
}
