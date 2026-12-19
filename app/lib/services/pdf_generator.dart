import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../utils/formatters.dart';

class PdfGenerator {
  static final PdfColor _navy = PdfColor.fromHex('#1E3A5F');
  static final PdfColor _muted = PdfColor.fromHex('#4B5563');
  static final PdfColor _headerBg = PdfColor.fromHex('#E2E8F0');
  static final PdfColor _labelBg = PdfColor.fromHex('#F3F6FA');
  static final PdfColor _border = PdfColor.fromHex('#CBD5E1');
  static final PdfColor _zebra = PdfColor.fromHex('#F8FAFC');

  static PdfColor _outcomeColor(String outcome) {
    switch (outcome) {
      case 'Correct':
        return PdfColor.fromHex('#15803D');
      case 'Wrong':
        return PdfColor.fromHex('#B91C1C');
      case 'Skipped':
        return PdfColor.fromHex('#B45309');
      default:
        return PdfColors.black;
    }
  }

  static String _pdfSafe(String input) {
    if (input.isEmpty) return input;
    const replacements = {
      '\u2018': "'",
      '\u2019': "'",
      '\u201C': '"',
      '\u201D': '"',
      '\u2013': '-',
      '\u2014': '-',
      '\u2026': '...',
      '\u2022': '*',
      '\u20B9': 'Rs.',
      '\u221A': 'sqrt',
      '\u2264': '<=',
      '\u2265': '>=',
      '\u2260': '!=',
      '\u2248': '~=',
      '\u2192': '->',
      '\u2190': '<-',
      '\u03C0': 'pi',
      '\u03B8': 'theta',
      '\u03B1': 'alpha',
      '\u03B2': 'beta',
      '\u03A9': 'Ohm',
      '\u00A0': ' ',
    };
    final out = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      if (replacements.containsKey(ch)) {
        out.write(replacements[ch]);
      } else if (rune <= 0xFF) {
        out.write(ch);
      } else {
        out.write('?');
      }
    }
    return out.toString();
  }

  static pw.Widget _cell(String text, {bool bold = false, PdfColor? color}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(
        _pdfSafe(text),
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? PdfColor.fromHex('#111827'),
        ),
      ),
    );
  }

  /// Student Result PDF — intentionally hides correct answers to maintain integrity.
  static Future<Uint8List> generateResultPdf(Map<String, dynamic> result) async {
    final doc = pw.Document(title: _pdfSafe('Exam Result - ${result['student_id']}'));
    final examHeading = _pdfSafe(result['exam_name']?.toString() ?? 'General Assessment Exam');
    final attemptNum = result['attempt_number'] ?? 1;

    var studentDisplay = result['student_name']?.toString() ?? '';
    final className = result['class_name']?.toString() ?? '';
    if (className.isNotEmpty) {
      studentDisplay = '$studentDisplay ($className)';
    }

    final startDisplay = formatLocalDt(result['start_time']?.toString());
    final endDisplay = formatLocalDt(result['end_time']?.toString());
    final timeTaken = formatDuration(result['time_taken_seconds'] as int?);
    final questions = (result['questions'] as List? ?? []).cast<Map>();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(16 * PdfPageFormat.mm),
        build: (context) => [
          pw.Text(
            _pdfSafe('$examHeading (Attempt #$attemptNum) - Result Report'),
            style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: _navy),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Generated on ${formatLocalDt(DateTime.now().toUtc().toIso8601String())}',
            style: pw.TextStyle(fontSize: 9.5, color: _muted),
          ),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.6),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.2),
              1: pw.FlexColumnWidth(1.8),
              2: pw.FlexColumnWidth(1.2),
              3: pw.FlexColumnWidth(1.8),
            },
            children: [
              _summaryRow('Student Name', studentDisplay, 'Student ID', '${result['student_id']}'),
              _summaryRow(
                'Score',
                '${result['score']} / ${result['total_questions']}',
                'Percentage',
                '${result['percentage_display']}',
                valBold: true,
              ),
              _summaryRow('Exam Start Time', startDisplay, 'Exam Finish Time', endDisplay),
              _summaryRow(
                'Time Taken',
                timeTaken,
                'How Exam Ended',
                '${result['submission_reason_label']}',
              ),
              _summaryRow(
                'Tab Violations',
                '${result['violation_count']}',
                'Summary',
                'Correct: ${result['correct_count']} | Wrong: ${result['wrong_count']} | Skipped: ${result['skipped_count']}',
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Question-by-Question Breakdown',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _navy),
          ),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.5),
            columnWidths: const {
              0: pw.FixedColumnWidth(26),
              1: pw.FlexColumnWidth(3.6),
              2: pw.FlexColumnWidth(2.0),
              3: pw.FixedColumnWidth(62),
            },
            children: [
              pw.TableRow(
                decoration: pw.BoxDecoration(color: _headerBg),
                children: [
                  _cell('#', bold: true),
                  _cell('Question', bold: true),
                  _cell('Your Answer', bold: true),
                  _cell('Status', bold: true),
                ],
              ),
              ...questions.asMap().entries.map((entry) {
                final idx = entry.key;
                final q = entry.value;
                final outcome = q['outcome']?.toString() ?? '-';
                return pw.TableRow(
                  decoration: pw.BoxDecoration(color: idx.isOdd ? _zebra : PdfColors.white),
                  children: [
                    _cell('${q['question_order']}'),
                    _cell('${q['question_text'] ?? ''}'),
                    _cell('${q['selected_answer_display'] ?? 'Skipped'}'),
                    _cell(outcome, bold: true, color: _outcomeColor(outcome)),
                  ],
                );
              }),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'Note: Correct answers are intentionally hidden to maintain assessment integrity.',
            style: pw.TextStyle(fontSize: 9, color: _muted),
          ),
        ],
      ),
    );

    return doc.save();
  }

  /// Admin Exam Paper & Answer Key PDF — includes all 4 options & correct answer.
  static Future<Uint8List> generateExamPaperPdf(Map<String, dynamic> result) async {
    final attemptNum = result['attempt_number'] ?? 1;
    final doc = pw.Document(
      title: _pdfSafe('Exam Paper - ${result['student_id']} - Attempt $attemptNum'),
    );
    final examHeading = _pdfSafe(result['exam_name']?.toString() ?? 'General Assessment Exam');

    var studentDisplay = result['student_name']?.toString() ?? '';
    final className = result['class_name']?.toString() ?? '';
    final board = result['board']?.toString() ?? '';
    if (className.isNotEmpty) studentDisplay = '$studentDisplay ($className)';
    if (board.isNotEmpty) studentDisplay = '$studentDisplay · $board';

    final endDisplay = formatLocalDt(result['end_time']?.toString());
    final questions = (result['questions'] as List? ?? []).cast<Map>();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(16 * PdfPageFormat.mm),
        build: (context) => [
          pw.Text(
            _pdfSafe('$examHeading (Attempt #$attemptNum) - Past Exam Paper & Key'),
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _navy),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Admin Record Exported on ${formatLocalDt(DateTime.now().toUtc().toIso8601String())}',
            style: pw.TextStyle(fontSize: 9.5, color: _muted),
          ),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.6),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.0),
              1: pw.FlexColumnWidth(2.1),
              2: pw.FlexColumnWidth(1.0),
              3: pw.FlexColumnWidth(1.9),
            },
            children: [
              _summaryRow('Student', studentDisplay, 'Student ID', '${result['student_id']}'),
              _summaryRow(
                'Phone',
                '${result['phone'] ?? '-'}',
                'Email',
                '${result['email'] ?? '-'}',
              ),
              _summaryRow(
                'Score',
                '${result['score']} / ${result['total_questions']} (${result['percentage_display']})',
                'Date Finished',
                endDisplay,
                valBold: true,
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.5),
            columnWidths: const {
              0: pw.FixedColumnWidth(24),
              1: pw.FlexColumnWidth(3.5),
              2: pw.FlexColumnWidth(1.4),
              3: pw.FlexColumnWidth(1.4),
              4: pw.FixedColumnWidth(54),
            },
            children: [
              pw.TableRow(
                decoration: pw.BoxDecoration(color: _headerBg),
                children: [
                  _cell('#', bold: true),
                  _cell('Question & Options', bold: true),
                  _cell('Student Answer', bold: true),
                  _cell('Correct Answer', bold: true),
                  _cell('Result', bold: true),
                ],
              ),
              ...questions.asMap().entries.map((entry) {
                final idx = entry.key;
                final q = entry.value;
                final outcome = q['outcome']?.toString() ?? '-';
                final buffer = StringBuffer(q['question_text']?.toString() ?? '');
                for (final pair in [
                  ['A', 'option_a'],
                  ['B', 'option_b'],
                  ['C', 'option_c'],
                  ['D', 'option_d'],
                ]) {
                  if (q[pair[1]] != null) {
                    buffer.write('\n${pair[0]}. ${q[pair[1]]}');
                  }
                }
                return pw.TableRow(
                  decoration: pw.BoxDecoration(color: idx.isOdd ? _zebra : PdfColors.white),
                  children: [
                    _cell('${q['question_order']}'),
                    _cell(buffer.toString()),
                    _cell('${q['selected_answer_display'] ?? 'Skipped'}'),
                    _cell('${q['correct_answer_display'] ?? '-'}'),
                    _cell(outcome, bold: true, color: _outcomeColor(outcome)),
                  ],
                );
              }),
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.TableRow _summaryRow(
    String k1,
    String v1,
    String k2,
    String v2, {
    bool valBold = false,
  }) {
    return pw.TableRow(
      children: [
        pw.Container(color: _labelBg, child: _cell(k1, bold: true)),
        _cell(v1, bold: valBold),
        pw.Container(color: _labelBg, child: _cell(k2, bold: true)),
        _cell(v2, bold: valBold),
      ],
    );
  }
}
