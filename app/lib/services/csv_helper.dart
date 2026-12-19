import 'dart:convert';
import 'dart:typed_data';
import '../utils/formatters.dart';

class CsvHelper {
  static String _escapeCsv(dynamic value) {
    final s = value?.toString() ?? '';
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  static Uint8List buildResultsCsv(
    List<Map<String, dynamic>> attempts, {
    String? classFilter,
    String? examFilter,
  }) {
    final cleanClass = (classFilter == null || classFilter == 'ALL') ? '' : classFilter.trim().toLowerCase();
    final cleanExam = (examFilter == null || examFilter == 'ALL') ? '' : examFilter.trim().toLowerCase();

    final rows = attempts.where((a) {
      if (cleanClass.isNotEmpty &&
          (a['class_name']?.toString().trim().toLowerCase() ?? '') != cleanClass) {
        return false;
      }
      if (cleanExam.isNotEmpty &&
          (a['exam_name']?.toString().trim().toLowerCase() ?? '') != cleanExam) {
        return false;
      }
      return true;
    }).toList();

    final lines = <String>[
      [
        'Attempt #',
        'Exam Name',
        'Student ID',
        'Student Name',
        'Class',
        'Status',
        'Score',
        'Total Questions',
        'Percentage',
        'Start Time',
        'End Time',
        'Time Taken',
        'Submission Reason',
        'Tab Violations',
      ].map(_escapeCsv).join(','),
    ];

    for (final r in rows) {
      final isSub = r['status'] == 'submitted';
      lines.add(
        [
          r['attempt_number'] ?? 1,
          r['exam_name'] ?? '',
          r['student_id'] ?? '',
          r['name'] ?? '',
          r['class_name'] ?? '',
          isSub ? 'Submitted' : 'In Progress',
          isSub ? (r['score'] ?? 0) : '',
          r['total_questions'] ?? 10,
          isSub ? (r['percentage_display'] ?? '-') : '',
          formatLocalDt(r['start_time']?.toString()),
          isSub ? formatLocalDt(r['end_time']?.toString()) : '',
          isSub ? formatDuration(r['time_taken_seconds'] as int?) : '',
          isSub ? (r['reason_label'] ?? '') : '',
          r['violation_count'] ?? 0,
        ].map(_escapeCsv).join(','),
      );
    }

    return Uint8List.fromList(utf8.encode(lines.join('\r\n')));
  }
}
