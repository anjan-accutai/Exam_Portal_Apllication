import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accutai_exam_portal/screens/admin/admin_login_screen.dart';
import 'package:accutai_exam_portal/screens/admin/admin_shell.dart';
import 'package:accutai_exam_portal/screens/admin/admin_students_tab.dart';
import 'package:accutai_exam_portal/screens/student/exam_screen.dart';
import 'package:accutai_exam_portal/screens/student/guidelines_screen.dart';
import 'package:accutai_exam_portal/screens/student/pending_screen.dart';
import 'package:accutai_exam_portal/screens/student/result_screen.dart';
import 'package:accutai_exam_portal/screens/student/student_login_screen.dart';
import 'package:accutai_exam_portal/services/csv_helper.dart';
import 'package:accutai_exam_portal/services/excel_helper.dart';
import 'package:accutai_exam_portal/services/pdf_generator.dart';
import 'package:accutai_exam_portal/services/portal_service.dart';
import 'package:accutai_exam_portal/theme/app_theme.dart';
import 'package:accutai_exam_portal/utils/formatters.dart';

void main() {
  test('formatDuration and formatMMSS format times cleanly', () {
    expect(formatDuration(125), '2m 05s');
    expect(formatDuration(-5), '0m 00s');
    expect(formatDuration(null), '-');
    expect(formatMMSS(65), '01:05');
  });

  test('DobInputFormatter auto-inserts slashes and validates DD/MM/YYYY', () {
    final fmt = DobInputFormatter();
    var val = const TextEditingValue();
    for (final ch in ['1', '5', '0', '5', '2', '0', '1', '2']) {
      val = fmt.formatEditUpdate(
        val,
        TextEditingValue(
          text: '${val.text}$ch',
          selection: TextSelection.collapsed(offset: val.text.length + 1),
        ),
      );
    }
    expect(val.text, '15/05/2012');
    expect(parseDobToIso(val.text), '2012-05-15');
    expect(formatDobDisplay('2012-05-15'), '15/05/2012');
    expect(parseDobToIso('31/02/2012'), isNull);
    expect(parseDobToIso('15/13/2012'), isNull);

    // Backspace from '15/' removes trailing slash cleanly to '15'
    final backspaced = fmt.formatEditUpdate(
      const TextEditingValue(text: '15/', selection: TextSelection.collapsed(offset: 3)),
      const TextEditingValue(text: '15', selection: TextSelection.collapsed(offset: 2)),
    );
    expect(backspaced.text, '15');

    // Compact 8-digit DOB password (no spaces or special chars)
    expect(parseCompactDobToIso('15052012'), '2012-05-15');
    expect(parseCompactDobToIso('15/05/2012'), isNull);
    expect(parseCompactDobToIso('15.05.2012'), isNull);
    expect(parseCompactDobToIso('15 05 2012'), isNull);
    expect(parseCompactDobToIso('31022012'), isNull);
  });

  test('CsvHelper filters and escapes CSV properly', () {
    final csvBytes = CsvHelper.buildResultsCsv(
      [
        {
          'attempt_number': 1,
          'exam_name': 'Unit Test 1, "ICSE"',
          'student_id': '1050123456',
          'name': 'Priya Nair',
          'class_name': 'Class 5',
          'status': 'submitted',
          'score': 8,
          'total_questions': 10,
          'percentage_display': '80%',
          'start_time': '2026-12-18T10:00:00Z',
          'end_time': '2026-12-18T10:12:00Z',
          'time_taken_seconds': 720,
          'reason_label': 'Manual submission',
          'violation_count': 0,
        },
        {
          'attempt_number': 2,
          'exam_name': 'Unit Test 2',
          'student_id': '1050123457',
          'name': 'Rohan',
          'class_name': 'Class 6',
          'status': 'in_progress',
        },
      ],
      classFilter: 'Class 5',
    );
    final csv = utf8.decode(csvBytes);
    expect(csv, contains('"Unit Test 1, ""ICSE"""'));
    expect(csv, isNot(contains('Rohan')));
  });

  test('PdfGenerator handles Unicode symbols and multi-page 30-question exam', () async {
    final questions = List.generate(
      30,
      (i) => {
        'question_order': i + 1,
        'question_text': 'Q${i + 1}: Find √16 when x ≥ 0 and π ≈ 3.14 → price ₹${i + 10}:',
        'option_a': '₹ ${i + 1}',
        'option_b': '≤ ${i + 2}',
        'option_c': '≠ ${i + 3}',
        'option_d': 'α + β',
        'selected_answer_display': 'A. ₹ ${i + 1}',
        'correct_answer_display': 'A. ₹ ${i + 1}',
        'outcome': i % 3 == 0 ? 'Correct' : (i % 3 == 1 ? 'Wrong' : 'Skipped'),
      },
    );

    final sample = <String, dynamic>{
      'student_id': '1050123456',
      'student_name': 'Aarav — Sharma',
      'class_name': 'Class 8',
      'board': 'ICSE',
      'email': 'aarav@example.com',
      'phone': '9876543210',
      'attempt_number': 1,
      'exam_name': 'Maths “Unit 1” • ₹100 Quiz',
      'score': 10,
      'total_questions': 30,
      'percentage_display': '33.3%',
      'start_time': '2026-12-18T10:00:00Z',
      'end_time': '2026-12-18T10:15:00Z',
      'time_taken_seconds': 900,
      'submission_reason_label': 'Manual submission',
      'violation_count': 1,
      'correct_count': 10,
      'wrong_count': 10,
      'skipped_count': 10,
      'questions': questions,
    };

    final resultPdf = await PdfGenerator.generateResultPdf(sample);
    final paperPdf = await PdfGenerator.generateExamPaperPdf(sample);
    expect(resultPdf.length, greaterThan(1000));
    expect(paperPdf.length, greaterThan(1000));
  });

  test('ExcelHelper template includes Board and rejects rows with blank cells', () {
    final tplBytes = ExcelHelper.generateTemplateBytes();
    expect(tplBytes.isNotEmpty, isTrue);

    final excel = Excel.createExcel();
    final sheet = excel[excel.getDefaultSheet() ?? 'Sheet1'];
    sheet.appendRow(ExcelHelper.templateHeaders.map((h) => TextCellValue(h)).toList());
    sheet.appendRow([
      TextCellValue('Class 5'),
      TextCellValue('CBSE'),
      TextCellValue('Ch 1'),
      TextCellValue('Topic A'),
      TextCellValue('2 + 2 = ?'),
      TextCellValue('3'),
      TextCellValue('4'),
      TextCellValue('5'),
      TextCellValue('6'),
      TextCellValue('B'),
    ]);
    sheet.appendRow([
      TextCellValue('Class 5'),
      TextCellValue(''),
      TextCellValue('Ch 1'),
      TextCellValue('Topic A'),
      TextCellValue('Incomplete?'),
      TextCellValue('1'),
      TextCellValue('2'),
      TextCellValue('3'),
      TextCellValue('4'),
      TextCellValue('A'),
    ]);

    final encoded = excel.encode()!;
    final parsed = ExcelHelper.parseQuestionsExcel(Uint8List.fromList(encoded));
    expect(parsed.questions.length, 1);
    expect(parsed.questions.first['board'], 'CBSE');
    expect(parsed.skippedRows.length, 1);
    expect(parsed.skippedRows.first, contains('Empty Board'));
  });

  testWidgets('All student & login screens render cleanly at 360x640 phone viewport without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final sessionData = <String, dynamic>{
      'authenticated': true,
      'state': 'in_progress',
      'exam_title': 'General Assessment Portal Examination Very Long Title For Mobile Test',
      'exam_name': 'ICSE Class 10 Science & Mathematics Comprehensive Assessment 2026',
      'student': {
        'student_id': '1050123456',
        'name': 'Priya Venkataraman Subramanian',
        'class_name': 'Class 10',
        'board': 'ICSE',
      },
      'assigned_exams': [
        {
          'exam_config_id': 1,
          'exam_name': 'ICSE Class 10 Science & Mathematics Comprehensive Assessment',
          'class_name': 'Class 10',
          'board': 'ICSE',
          'question_count': 10,
          'duration_minutes': 20,
          'guidelines': ['Read each question carefully.', 'Do not switch apps.'],
        },
      ],
      'past_results': [
        {
          'attempt_id': 11,
          'attempt_number': 1,
          'exam_name': 'Unit Test 1',
          'score': 9,
          'total_questions': 10,
          'percentage_display': '90%',
          'submission_reason_label': 'Manual submission',
          'end_time': '2026-12-18T09:00:00Z',
        },
      ],
      'attempt': {
        'attempt_id': 12,
        'remaining_seconds': 900,
        'violation_count': 1,
        'max_violations': 3,
        'total_questions': 2,
      },
      'questions': [
        {
          'question_id': 1,
          'question_order': 1,
          'question_text': 'What is the capital of India?',
          'option_a': 'Mumbai',
          'option_b': 'New Delhi',
          'option_c': 'Kolkata',
          'option_d': 'Chennai',
          'selected_option': 'B',
        },
        {
          'question_id': 2,
          'question_order': 2,
          'question_text': 'Which planet is known as the Red Planet?',
          'option_a': 'Earth',
          'option_b': 'Venus',
          'option_c': 'Mars',
          'option_d': 'Jupiter',
          'selected_option': null,
        },
      ],
    };

    final portal = PortalService(
      initialStudentSession: sessionData,
      initialized: true,
    );

    // 1. Student Login (must say Password, not DOB/Date of Birth, and strip /, ., spaces)
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: StudentLoginScreen(portal: portal, onSwitchToAdmin: () {}),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Password'), findsOneWidget);
    expect(find.textContaining('Date of Birth'), findsNothing);
    expect(find.textContaining('DOB'), findsNothing);
    final pwField = find.byType(TextFormField).at(1);
    await tester.enterText(pwField, '15/05.2012 ');
    await tester.pump();
    expect(find.text('15052012'), findsOneWidget);

    // 2. Admin Login
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: AdminLoginScreen(portal: portal, onSwitchToStudent: () {}),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 3. Pending (Exams & Previous Results)
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: PendingScreen(portal: portal, onOpenGuidelines: (_) {}),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 4. Guidelines
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: GuidelinesScreen(
        portal: portal,
        selectedExam: (sessionData['assigned_exams'] as List).first as Map<String, dynamic>,
        onBack: () {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 5. Exam Screen (long exam title & name + timers)
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: ExamScreen(portal: portal),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);

    final resultData = <String, dynamic>{
      'student_id': '1050123456',
      'student_name': 'Priya Venkataraman Subramanian',
      'class_name': 'Class 10',
      'board': 'ICSE',
      'attempt_id': 11,
      'attempt_number': 1,
      'exam_name': 'ICSE Class 10 Science & Mathematics Comprehensive Assessment',
      'score': 9,
      'total_questions': 10,
      'percentage_display': '90%',
      'submission_reason_label': 'Manual submission',
      'time_taken_seconds': 720,
      'violation_count': 1,
      'start_time': '2026-12-18T09:00:00Z',
      'end_time': '2026-12-18T09:12:00Z',
      'correct_count': 9,
      'wrong_count': 1,
      'skipped_count': 0,
      'questions': [
        {
          'question_order': 1,
          'question_text': 'What is the capital of India?',
          'selected_answer_display': 'B. New Delhi',
          'outcome': 'Correct',
        },
      ],
    };

    // 6. Result Screen
    final portalWithResult = PortalService(
      initialStudentSession: sessionData,
      initialViewingResult: resultData,
      initialized: true,
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: ResultScreen(portal: portalWithResult),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('AdminStudentsTab renders Class and ICSE/CBSE Board dropdowns at 360x640',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final portal = PortalService(
      initialAdminAuthenticated: true,
      initialized: true,
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: AdminStudentsTab(portal: portal),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify Class dropdown only contains Class 5..Class 12
    final classDropdown = find.byType(DropdownButtonFormField<String>).at(0);
    await tester.ensureVisible(classDropdown);
    await tester.tap(classDropdown);
    await tester.pumpAndSettle();
    expect(find.text('Class 5').last, findsOneWidget);
    expect(find.text('Class 12').last, findsOneWidget);
    expect(find.text('Class 4'), findsNothing);
    expect(find.text('Class 1'), findsNothing);
    await tester.tap(find.text('Class 5').last);
    await tester.pumpAndSettle();

    // Open Board dropdown in Add Student form and verify only ICSE and CBSE exist.
    final boardDropdown = find.byType(DropdownButtonFormField<String>).at(1);
    await tester.ensureVisible(boardDropdown);
    await tester.tap(boardDropdown);
    await tester.pumpAndSettle();
    expect(find.text('ICSE').last, findsOneWidget);
    expect(find.text('CBSE').last, findsOneWidget);
    expect(find.text('State Board'), findsNothing);
    expect(find.text('IB'), findsNothing);
    await tester.tap(find.text('ICSE').last);
    await tester.pumpAndSettle();

    // Verify phone field accepts digits only and limits length to 10 digits
    final phoneField = find.byKey(const ValueKey('student_phone_field'));
    await tester.ensureVisible(phoneField);
    await tester.enterText(phoneField, '98ab76543210999');
    await tester.pumpAndSettle();
    final phoneWidget = tester.widget<TextFormField>(phoneField);
    expect(phoneWidget.controller?.text, '9876543210');

    // Verify search bar renders cleanly without overflow and clears input
    final searchField = find.byKey(const ValueKey('student_search_field'));
    await tester.ensureVisible(searchField);
    expect(searchField, findsOneWidget);
    await tester.enterText(searchField, 'Priya');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final clearBtn = find.byTooltip('Clear search');
    expect(clearBtn, findsOneWidget);
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear search'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('matchesStudentQuery filters students by name, ID, phone, and email', () {
    final student = <String, dynamic>{
      'name': 'Priya Nair',
      'student_id': '1050123456',
      'phone': '9876543210',
      'email': 'priya.nair@example.com',
    };
    expect(matchesStudentQuery(student, ''), isTrue);
    expect(matchesStudentQuery(student, 'priya'), isTrue);
    expect(matchesStudentQuery(student, '1050123'), isTrue);
    expect(matchesStudentQuery(student, '98765'), isTrue);
    expect(matchesStudentQuery(student, 'example.com'), isTrue);
    expect(matchesStudentQuery(student, 'priya 1050'), isTrue);
    expect(matchesStudentQuery(student, 'rohan'), isFalse);
  });

  testWidgets('AdminShell excludes Passcode nav item and renders cleanly at 1280x800',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final portal = PortalService(
      initialAdminAuthenticated: true,
      initialized: true,
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: AdminShell(portal: portal),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.text('Results'), findsOneWidget);
    expect(find.text('Students'), findsOneWidget);
    expect(find.text('Exams'), findsOneWidget);
    expect(find.text('Question Bank'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
    expect(find.text('Passcode'), findsNothing);

    await tester.tap(find.text('Students'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('student_search_field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
