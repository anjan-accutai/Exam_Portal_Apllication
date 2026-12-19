import 'package:flutter/material.dart';
import '../../services/file_saver.dart';
import '../../services/pdf_generator.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/responsive_shell.dart';
import '../../widgets/ui_kit.dart';

class ResultScreen extends StatefulWidget {
  final PortalService portal;

  const ResultScreen({super.key, required this.portal});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  int? _loadingAttemptId;
  bool _downloadingPdf = false;
  String _error = '';

  Future<void> _viewAttempt(int attemptId) async {
    setState(() {
      _error = '';
      _loadingAttemptId = attemptId;
    });
    try {
      await widget.portal.getStudentResult(attemptId: attemptId, openView: true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingAttemptId = null);
    }
  }

  Future<void> _downloadPdf(Map<String, dynamic> result) async {
    setState(() {
      _error = '';
      _downloadingPdf = true;
    });
    try {
      final bytes = await PdfGenerator.generateResultPdf(result);
      final name =
          'exam_result_${result['student_id']}_attempt${result['attempt_number'] ?? 1}.pdf';
      await FileSaver.saveAndOpen(bytes, name);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _downloadingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.portal.studentSession ?? {};
    final result = widget.portal.viewingResult ?? {};
    final pastResults = (session['past_results'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final examTitle = session['exam_title']?.toString() ?? widget.portal.examTitle;
    final questions = (result['questions'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final classSuffix = (result['class_name']?.toString() ?? '').isNotEmpty
        ? ' · ${result['class_name']}'
        : '';

    return ResponsiveShell(
      title: examTitle,
      userLabel: '${result['student_name']} (${result['student_id']})',
      navItems: [
        NavActionItem(
          label: 'Back to Exams & Results',
          onTap: () => widget.portal.closeResultView(),
        ),
        NavActionItem(
          label: 'Log out',
          isDestructive: true,
          onTap: () => widget.portal.studentLogout(),
        ),
      ],
      child: Column(
        children: [
          if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
          PortalCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${result['exam_name'] ?? 'Exam Result'} (Attempt #${result['attempt_number'] ?? 1})',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${result['student_name']} (${result['student_id']}$classSuffix)',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => widget.portal.closeResultView(),
                          icon: const Icon(Icons.arrow_back, size: 18),
                          label: const Text('Exams & Results'),
                        ),
                        ElevatedButton.icon(
                          onPressed: _downloadingPdf ? null : () => _downloadPdf(result),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                          label: Text(_downloadingPdf ? 'Generating...' : 'Download result PDF'),
                        ),
                      ],
                    ),
                  ],
                ),
                const Divider(height: 28, color: AppColors.border),
                StatGrid(
                  items: [
                    StatBox(
                      label: 'Score',
                      value: '${result['score']} / ${result['total_questions']}',
                    ),
                    StatBox(
                      label: 'Percentage',
                      value: '${result['percentage_display']}',
                    ),
                    StatBox(
                      label: 'How Exam Ended',
                      value: '${result['submission_reason_label']}',
                    ),
                    StatBox(
                      label: 'Time Taken',
                      value: formatDuration(result['time_taken_seconds'] as int?),
                    ),
                    StatBox(
                      label: 'Tab Violations',
                      value: '${result['violation_count']}',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Started: ${formatLocalDt(result['start_time']?.toString())}  |  Finished: ${formatLocalDt(result['end_time']?.toString())}',
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
          PortalCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Question-by-Question Summary', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Summary of your answers (${result['correct_count']} Correct, ${result['wrong_count']} Wrong, ${result['skipped_count']} Skipped). Correct answers are hidden.',
                  style: const TextStyle(fontSize: 13.5, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                ...questions.map((q) {
                  final outcome = q['outcome']?.toString() ?? 'Skipped';
                  final variant = outcome == 'Correct'
                      ? BadgeVariant.success
                      : outcome == 'Wrong'
                          ? BadgeVariant.danger
                          : BadgeVariant.warning;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Question #${q['question_order'] ?? ''}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusBadge(outcome, variant: variant),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('${q['question_text']}'),
                        const SizedBox(height: 6),
                        Text(
                          'Your Answer: ${q['selected_answer_display']}',
                          style: const TextStyle(fontSize: 13, color: AppColors.muted),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
          if (pastResults.length > 1)
            PortalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All Your Exam Attempts (${pastResults.length})',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  ...pastResults.map((p) {
                    final aid = p['attempt_id'] as int;
                    final isCurrent = aid == result['attempt_id'];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '#${p['attempt_number']} · ${p['exam_name']}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${p['score']} / ${p['total_questions']} (${p['percentage_display']}) · ${formatLocalDt(p['end_time']?.toString())}',
                                style: const TextStyle(fontSize: 13, color: AppColors.muted),
                              ),
                            ],
                          ),
                          OutlinedButton(
                            onPressed: (isCurrent || _loadingAttemptId == aid)
                                ? null
                                : () => _viewAttempt(aid),
                            child: Text(isCurrent ? 'Viewing' : 'View'),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
