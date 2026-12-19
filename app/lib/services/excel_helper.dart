import 'dart:typed_data';
import 'package:excel/excel.dart';

class ExcelParseResult {
  final List<Map<String, dynamic>> questions;
  final List<String> skippedRows;
  ExcelParseResult({required this.questions, required this.skippedRows});
}

class ExcelHelper {
  static const List<String> templateHeaders = [
    'Class',
    'Board',
    'Chapter',
    'Sub Topic',
    'Question',
    'Option A',
    'Option B',
    'Option C',
    'Option D',
    'Correct Answer',
  ];

  static const Map<String, String> _headerAliases = {
    'class': 'class_name',
    'classname': 'class_name',
    'grade': 'class_name',
    'board': 'board',
    'educationboard': 'board',
    'syllabus': 'board',
    'chapter': 'chapter',
    'chaptername': 'chapter',
    'subtopic': 'sub_topic',
    'subtopics': 'sub_topic',
    'topic': 'sub_topic',
    'question': 'question_text',
    'questiontext': 'question_text',
    'optiona': 'option_a',
    'opta': 'option_a',
    'a': 'option_a',
    'optionb': 'option_b',
    'optb': 'option_b',
    'b': 'option_b',
    'optionc': 'option_c',
    'optc': 'option_c',
    'c': 'option_c',
    'optiond': 'option_d',
    'optd': 'option_d',
    'd': 'option_d',
    'options': 'options_combined',
    'correctanswer': 'correct_option',
    'correctoption': 'correct_option',
    'answer': 'correct_option',
    'correct': 'correct_option',
  };

  static String _normalizeHeader(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  static String _cellStr(Data? cell) {
    final val = cell?.value;
    if (val == null) return '';
    return switch (val) {
      TextCellValue(value: final span) =>
        (span.text ?? span.children?.map((c) => c.text ?? '').join() ?? '').trim(),
      IntCellValue(value: final v) => v.toString(),
      DoubleCellValue(value: final v) =>
        v == v.truncateToDouble() ? v.toInt().toString() : v.toString(),
      BoolCellValue(value: final v) => v.toString(),
      DateCellValue(year: final y, month: final m, day: final d) =>
        '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}',
      DateTimeCellValue(year: final y, month: final m, day: final d) =>
        '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}',
      FormulaCellValue(formula: final f) => f.trim(),
      _ => val.toString().trim(),
    };
  }

  static String _normalizeCorrectOption(String raw) {
    final cleaned = raw.trim().toUpperCase();
    if (cleaned == 'A' || cleaned == 'B' || cleaned == 'C' || cleaned == 'D') {
      return cleaned;
    }
    final m = RegExp(r'^(?:OPTION\s+)?([ABCD])[\).:\s]*$').firstMatch(cleaned);
    return m?.group(1) ?? '';
  }

  static List<String> _splitCombinedOptions(String raw) {
    final parts = raw
        .split(RegExp(r'[\r\n]+|\s*\|\s*'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return parts
        .map((p) => p.replaceFirst(RegExp(r'^[ABCD][\).:\-\s]+', caseSensitive: false), '').trim())
        .toList();
  }

  static Uint8List generateTemplateBytes() {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    excel.rename(defaultSheet, 'Questions');

    final ws = excel['Questions'];
    final headerStyle = CellStyle(
      backgroundColorHex: ExcelColor.fromHexString('#1E3A5F'),
      fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
      bold: true,
      horizontalAlign: HorizontalAlign.Center,
    );

    ws.appendRow(templateHeaders.map((h) => TextCellValue(h)).toList());
    for (var col = 0; col < templateHeaders.length; col++) {
      final cell = ws.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0));
      cell.cellStyle = headerStyle;
    }

    final inst = excel['Instructions'];
    inst.appendRow([TextCellValue('How to Fill the Questions Sheet')]);
    inst.appendRow([TextCellValue("1. Enter your questions starting on row 2 of the 'Questions' sheet.")]);
    inst.appendRow([
      TextCellValue(
        '2. All 10 columns are required: Class, Board, Chapter, Sub Topic, Question, Option A, Option B, Option C, Option D, Correct Answer (A, B, C, or D).',
      ),
    ]);
    inst.appendRow([
      TextCellValue(
        '3. Strict validation: If ANY cell in a row is blank or Correct Answer is not A/B/C/D, that row will NOT be uploaded and will be listed as rejected.',
      ),
    ]);
    inst.appendRow([]);
    inst.appendRow(templateHeaders.map((h) => TextCellValue(h)).toList());
    inst.appendRow([
      TextCellValue('Class 5'),
      TextCellValue('ICSE'),
      TextCellValue('Chapter 1: Evolution of Computers'),
      TextCellValue('Mechanical Counting Devices'),
      TextCellValue('Which of the following is one of the earliest mechanical counting devices?'),
      TextCellValue('Microprocessor'),
      TextCellValue('Abacus'),
      TextCellValue('ENIAC'),
      TextCellValue('Vacuum Tube'),
      TextCellValue('B'),
    ]);

    final encoded = excel.encode();
    if (encoded == null) {
      throw Exception('Failed to generate Excel template.');
    }
    return Uint8List.fromList(encoded);
  }

  static ExcelParseResult parseQuestionsExcel(Uint8List bytes) {
    final Excel wb;
    try {
      wb = Excel.decodeBytes(bytes);
    } catch (e) {
      throw FormatException('Could not read Excel file: $e');
    }

    if (wb.tables.isEmpty) {
      throw const FormatException('The uploaded Excel file is empty.');
    }

    final sheet = wb.tables['Questions'] ?? wb.tables.values.first;
    final rows = sheet.rows;
    if (rows.isEmpty) {
      throw const FormatException('The uploaded Excel file is empty.');
    }

    final colMap = <String, int>{};
    final headerRow = rows.first;
    for (var i = 0; i < headerRow.length; i++) {
      final key = _headerAliases[_normalizeHeader(_cellStr(headerRow[i]))];
      if (key != null && !colMap.containsKey(key)) {
        colMap[key] = i;
      }
    }

    const requiredHeaders = [
      'class_name',
      'board',
      'chapter',
      'sub_topic',
      'question_text',
      'correct_option',
    ];
    final hasOptions =
        ['option_a', 'option_b', 'option_c', 'option_d'].every(colMap.containsKey) ||
            colMap.containsKey('options_combined');

    if (requiredHeaders.any((k) => !colMap.containsKey(k)) || !hasOptions) {
      throw const FormatException(
        'Missing required columns. Download the Excel template and include all 10 columns: '
        'Class, Board, Chapter, Sub Topic, Question, Option A, Option B, Option C, Option D, Correct Answer.',
      );
    }

    final parsed = <Map<String, dynamic>>[];
    final skippedRows = <String>[];

    for (var rIdx = 1; rIdx < rows.length; rIdx++) {
      final row = rows[rIdx];
      final rowNum = rIdx + 1;
      if (row.every((c) => _cellStr(c).isEmpty)) continue;

      String getField(String name) {
        final idx = colMap[name];
        if (idx == null || idx >= row.length) return '';
        return _cellStr(row[idx]);
      }

      final className = getField('class_name');
      final board = getField('board');
      final chapter = getField('chapter');
      final subTopic = getField('sub_topic');
      final questionText = getField('question_text');
      var optA = getField('option_a');
      var optB = getField('option_b');
      var optC = getField('option_c');
      var optD = getField('option_d');

      if ((optA.isEmpty || optB.isEmpty || optC.isEmpty || optD.isEmpty) &&
          colMap.containsKey('options_combined')) {
        final splitOpts = _splitCombinedOptions(getField('options_combined'));
        if (splitOpts.length == 4) {
          optA = splitOpts[0];
          optB = splitOpts[1];
          optC = splitOpts[2];
          optD = splitOpts[3];
        }
      }

      final correctRaw = getField('correct_option');
      final correctOption = _normalizeCorrectOption(correctRaw);

      final issues = <String>[];
      if (className.isEmpty) issues.add('Empty Class');
      if (board.isEmpty) issues.add('Empty Board');
      if (chapter.isEmpty) issues.add('Empty Chapter');
      if (subTopic.isEmpty) issues.add('Empty Sub Topic');
      if (questionText.isEmpty) issues.add('Empty Question');
      if (optA.isEmpty) issues.add('Empty Option A');
      if (optB.isEmpty) issues.add('Empty Option B');
      if (optC.isEmpty) issues.add('Empty Option C');
      if (optD.isEmpty) issues.add('Empty Option D');
      if (correctRaw.isEmpty) {
        issues.add('Empty Correct Answer');
      } else if (correctOption.isEmpty) {
        issues.add("Invalid Correct Answer '$correctRaw' (must be A, B, C, or D)");
      }

      if (issues.isNotEmpty) {
        skippedRows.add('Row $rowNum: ${issues.join(', ')}');
        continue;
      }

      parsed.add({
        'class_name': className,
        'board': board,
        'chapter': chapter,
        'sub_topic': subTopic,
        'question_text': questionText,
        'option_a': optA,
        'option_b': optB,
        'option_c': optC,
        'option_d': optD,
        'correct_option': correctOption,
      });
    }

    if (parsed.isEmpty) {
      if (skippedRows.isNotEmpty) {
        final preview = skippedRows.take(10).join('\n');
        final suffix =
            skippedRows.length > 10 ? '\n...and ${skippedRows.length - 10} more invalid row(s).' : '';
        throw FormatException(
          'No valid questions imported. All non-empty rows were rejected due to missing or invalid data:\n$preview$suffix',
        );
      }
      throw const FormatException('No question rows found in the uploaded Excel sheet.');
    }

    return ExcelParseResult(questions: parsed, skippedRows: skippedRows);
  }
}
