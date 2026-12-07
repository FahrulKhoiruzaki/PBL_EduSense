import 'package:flutter/foundation.dart';

@immutable
class LessonSchedule {
  const LessonSchedule({
    required this.id,
    this.classId,
    this.classCode,
    required this.day,
    required this.startTime,
    required this.endTime,
    this.subjectId,
    this.subjectName,
    this.teacherId,
    this.teacherName,
    this.room = '',
  });

  factory LessonSchedule.fromJson(Map<String, dynamic> json) => LessonSchedule(
        id: (json['id'] as num).toInt(),
        classId: (json['kelas_id'] as num?)?.toInt(),
        day: (json['hari'] as num).toInt(),
        startTime: json['jam_mulai'] as String,
        endTime: json['jam_selesai'] as String,
        subjectId: (json['mapel_id'] as num?)?.toInt(),
        subjectName: json['mapel'] as String?,
        teacherId: (json['guru_id'] as num?)?.toInt(),
        teacherName: json['guru'] as String?,
        room: json['ruangan'] as String? ?? '',
      );

  final int id;
  final int? classId;
  final String? classCode;
  final int day;
  final String startTime;
  final String endTime;
  final int? subjectId;
  final String? subjectName;
  final int? teacherId;
  final String? teacherName;
  final String room;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kode_kelas': classCode,
        'hari': day,
        'jam_mulai': startTime,
        'jam_selesai': endTime,
        'mapel_id': subjectId,
        'mapel': subjectName,
        'guru_id': teacherId,
        'guru': teacherName,
        'ruangan': room,
      };
}

const List<String> scheduleDayLabels = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

String scheduleDayLabel(int day) {
  if (day < 1 || day > 7) return '';
  return scheduleDayLabels[day - 1];
}
