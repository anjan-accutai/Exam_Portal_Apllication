import 'package:flutter/material.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/responsive_shell.dart';
import '../../widgets/ui_kit.dart';

class GuidelinesScreen extends StatefulWidget {
  final PortalService portal;
  final Map<String, dynamic> selectedExam;
  final VoidCallback onBack;

  const GuidelinesScreen({
    super.key,
    required this.portal,
    required this.selectedExam,
    required this.onBack,
  });

  @override
  State<GuidelinesScreen> createState() => _GuidelinesScreenState();
}

class _GuidelinesScreenState extends State<GuidelinesScreen> {
  bool _accepted = false;
  bool _starting = false;
  String _error = '';

  Future<void> _startExam() async {
    if (!_accepted || _starting) return;
    setState(() {
      _error = '';
      _starting = true;
    });
    try {
      await widget.portal.acceptGuidelinesAndStart(
        examConfigId: widget.selectedExam['exam_config_id'] as int?,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _starting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.portal.studentSession ?? {};
    final student = Map<String, dynamic>.from((session['student'] as Map?) ?? {});
    final examTitle = widget.selectedExam['exam_name']?.toString() ?? widget.portal.examTitle;
    final board = widget.selectedExam['board']?.toString() ?? '';
    final className = widget.selectedExam['class_name']?.toString() ?? '';
    final guidelines =
        (widget.selectedExam['guidelines'] as List? ?? []).map((e) => e.toString()).toList();

    return ResponsiveShell(
      title: examTitle,
      userLabel: '${student['name']} (${student['student_id']})',
      navItems: [
        NavActionItem(
          label: 'Back to Exams',
          onTap: _starting ? () {} : widget.onBack,
        ),
        NavActionItem(
          label: 'Log out',
          isDestructive: true,
          onTap: () => widget.portal.studentLogout(),
        ),
      ],
      child: PortalCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Exam Guidelines — $examTitle', style: Theme.of(context).textTheme.headlineSmall),
            if (className.isNotEmpty || board.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '$className${board.isNotEmpty ? ' · $board Board' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary),
              ),
            ],
            const SizedBox(height: 6),
            const Text(
              'Please read all rules carefully before starting. Your 20-minute timer starts as soon as you press Accept and start exam.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
            ...guidelines.asMap().entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${entry.key + 1}.',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    Expanded(child: Text(entry.value)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _accepted = !_accepted),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: _accepted,
                      onChanged: (v) => setState(() => _accepted = v ?? false),
                    ),
                    const Expanded(
                      child: Text(
                        'I have read and understood the guidelines',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                  onPressed: (!_accepted || _starting) ? null : _startExam,
                  child: Text(_starting ? 'Starting...' : 'Accept and start exam'),
                ),
                OutlinedButton(
                  onPressed: _starting ? null : widget.onBack,
                  child: const Text('Back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
