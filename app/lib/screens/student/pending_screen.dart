import 'package:flutter/material.dart';
import '../../services/file_saver.dart';
import '../../services/pdf_generator.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/responsive_shell.dart';
import '../../widgets/ui_kit.dart';

class PendingScreen extends StatefulWidget {
  final PortalService portal;
  final void Function(Map<String, dynamic> exam) onOpenGuidelines;

  const PendingScreen({
    super.key,
    required this.portal,
    required this.onOpenGuidelines,
  });

  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  int _sectionIndex = 0; // 0 = Exams, 1 = Previous Results
  String _error = '';
  int? _busyAttemptId;

  Future<void> _viewPastResult(int attemptId) async {
    setState(() {
      _error = '';
      _busyAttemptId = attemptId;
    });
    try {
      await widget.portal.getStudentResult(attemptId: attemptId, openView: true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busyAttemptId = null);
    }
  }

  Future<void> _downloadPastPdf(int attemptId, int attemptNumber) async {
    setState(() {
      _error = '';
      _busyAttemptId = attemptId;
    });
    try {
      final res = await widget.portal.getStudentResult(attemptId: attemptId);
      final result = Map<String, dynamic>.from(res['result'] as Map);
      final bytes = await PdfGenerator.generateResultPdf(result);
      final fileName = 'exam_result_${result['student_id']}_attempt$attemptNumber.pdf';
      await FileSaver.saveAndOpen(bytes, fileName);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busyAttemptId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.portal.studentSession ?? {};
    final student = Map<String, dynamic>.from((session['student'] as Map?) ?? {});
    final examTitle = session['exam_title']?.toString() ?? widget.portal.examTitle;
    final assignedExams = (session['assigned_exams'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final pastResults = (session['past_results'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final cls = student['class_name']?.toString() ?? '';
    final brd = student['board']?.toString() ?? '';
    final metaParts = [if (cls.isNotEmpty) cls, if (brd.isNotEmpty) brd].join(' · ');

    return ResponsiveShell(
      title: examTitle,
      userLabel: '${student['name']} (${student['student_id']})',
      navItems: [
        NavActionItem(
          label: 'Exams (${assignedExams.length})',
          isSelected: _sectionIndex == 0,
          onTap: () => setState(() => _sectionIndex = 0),
        ),
        NavActionItem(
          label: 'Previous Results (${pastResults.length})',
          isSelected: _sectionIndex == 1,
          onTap: () => setState(() => _sectionIndex = 1),
        ),
        NavActionItem(
          label: 'Refresh',
          onTap: () => widget.portal.refreshStudentSession().catchError((e) {
            if (mounted) setState(() => _error = e.toString());
            return <String, dynamic>{};
          }),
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

          // Student Welcome + 2-Section Switcher Card
          PortalCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Welcome, ${student['name']}',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${student['student_id']}${metaParts.isNotEmpty ? ' · $metaParts' : ''}',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                    StatusBadge(
                      assignedExams.isEmpty
                          ? 'No Exam Assigned'
                          : '${assignedExams.length} Exam(s) Assigned',
                      variant:
                          assignedExams.isEmpty ? BadgeVariant.neutral : BadgeVariant.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('1. Exams (${assignedExams.length})'),
                      selected: _sectionIndex == 0,
                      onSelected: (_) => setState(() => _sectionIndex = 0),
                    ),
                    ChoiceChip(
                      label: Text('2. Previous Results (${pastResults.length})'),
                      selected: _sectionIndex == 1,
                      onSelected: (_) => setState(() => _sectionIndex = 1),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_sectionIndex == 0) ...[
            if (assignedExams.isEmpty)
              PortalCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No Exam Assigned', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Text(
                      'You currently have no exams assigned. Please check back later or check the Previous Results section to view past attempts.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              )
            else
              ...assignedExams.map((exam) {
                final eName = exam['exam_name']?.toString() ?? examTitle;
                final eClass = exam['class_name']?.toString() ?? '';
                final eBoard = exam['board']?.toString() ?? '';
                final qCount = exam['question_count'] ?? 10;
                final durMins = exam['duration_minutes'] ?? 20;

                return PortalCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(eName, style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 2),
                              Text(
                                '$eClass${eBoard.isNotEmpty ? ' · $eBoard Board' : ''}',
                                style: const TextStyle(color: AppColors.muted),
                              ),
                            ],
                          ),
                          const StatusBadge('Pending', variant: BadgeVariant.warning),
                        ],
                      ),
                      const SizedBox(height: 12),
                      StatGrid(
                        items: [
                          StatBox(label: 'Questions', value: '$qCount MCQs'),
                          StatBox(label: 'Time Limit', value: '$durMins Minutes'),
                          const StatBox(label: 'Attempts', value: '1 Attempt'),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Click Open exam to read the guidelines. Your 20-minute timer starts only after you accept.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => widget.onOpenGuidelines(exam),
                        child: const Text('Open exam'),
                      ),
                    ],
                  ),
                );
              }),
          ] else ...[
            PortalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Previous Exam Results (${pastResults.length})',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (pastResults.isEmpty)
                    const Text(
                      'You have not completed any exams yet.',
                      style: TextStyle(color: AppColors.muted),
                    )
                  else
                    ...pastResults.map((p) {
                      final attemptId = p['attempt_id'] as int;
                      final attemptNum = p['attempt_number'] as int? ?? 1;
                      final busy = _busyAttemptId == attemptId;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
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
                                  '#$attemptNum · ${p['exam_name']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Score: ${p['score']} / ${p['total_questions']} (${p['percentage_display']}) · ${p['submission_reason_label']} · ${formatLocalDt(p['end_time']?.toString())}',
                                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                ElevatedButton(
                                  onPressed: busy ? null : () => _viewPastResult(attemptId),
                                  child: Text(busy ? 'Loading...' : 'View Result'),
                                ),
                                OutlinedButton(
                                  onPressed:
                                      busy ? null : () => _downloadPastPdf(attemptId, attemptNum),
                                  child: const Text('Download PDF'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
