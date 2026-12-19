import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/responsive_shell.dart';
import '../../widgets/ui_kit.dart';

class ExamScreen extends StatefulWidget {
  final PortalService portal;

  const ExamScreen({super.key, required this.portal});

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> with WidgetsBindingObserver {
  late List<Map<String, dynamic>> _questions;
  final Map<int, String> _saveStatus = {};
  late int _remainingSeconds;
  late int _violationCount;
  late int _maxViolations;
  late int _totalQuestions;
  late DateTime _targetEnd;

  Timer? _tickTimer;
  Timer? _syncTimer;
  bool _isSubmitting = false;
  bool _isAway = false;
  DateTime _lastViolationAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _warningShowing = false;
  final List<BuildContext> _openDialogContexts = [];

  void _closeAnyOpenDialog() {
    for (final ctx in List<BuildContext>.from(_openDialogContexts.reversed)) {
      if (ctx.mounted && (ModalRoute.of(ctx)?.isCurrent ?? false)) {
        Navigator.of(ctx).pop();
      }
    }
    _openDialogContexts.clear();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final session = widget.portal.studentSession ?? {};
    final attempt = Map<String, dynamic>.from((session['attempt'] as Map?) ?? {});
    _questions = (session['questions'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    for (final q in _questions) {
      final qid = q['question_id'] as int;
      _saveStatus[qid] = q['selected_option'] != null ? 'Saved' : 'Not answered';
    }

    _remainingSeconds = (attempt['remaining_seconds'] as int?) ?? 0;
    _violationCount = (attempt['violation_count'] as int?) ?? 0;
    _maxViolations = (attempt['max_violations'] as int?) ?? 3;
    _totalQuestions = (attempt['total_questions'] as int?) ?? _questions.length;
    _targetEnd = DateTime.now().add(Duration(seconds: _remainingSeconds));

    _tickTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_isSubmitting) return;
      final left = (_targetEnd.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      final clamped = left < 0 ? 0 : left;
      if (mounted && clamped != _remainingSeconds) {
        setState(() => _remainingSeconds = clamped);
      }
      if (clamped <= 0) {
        _tickTimer?.cancel();
        _submitExam('time_up');
      }
    });

    _syncTimer = Timer.periodic(const Duration(seconds: 20), (_) => _syncWithServer());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickTimer?.cancel();
    _syncTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isDesktopOrWebFocusLoss = (kIsWeb ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS) &&
        state == AppLifecycleState.inactive;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        isDesktopOrWebFocusLoss) {
      _reportLeave('app_switch');
    } else if (state == AppLifecycleState.resumed) {
      _isAway = false;
      _syncWithServer();
    }
  }

  Future<void> _reportLeave(String eventType) async {
    if (_isSubmitting) return;
    final now = DateTime.now();
    if (_isAway || now.difference(_lastViolationAt).inMilliseconds < 1500) {
      return;
    }
    _isAway = true;
    _lastViolationAt = now;

    try {
      final data = await widget.portal.recordViolation(eventType);
      if (data['submitted'] == true) {
        _isSubmitting = true;
        _closeAnyOpenDialog();
        return;
      }
      final count = (data['violation_count'] as int?) ?? _violationCount;
      if (mounted) {
        setState(() => _violationCount = count);
        _showWarningDialog(count);
      }
    } catch (_) {}
  }

  Future<void> _showWarningDialog(int count) async {
    if (_warningShowing || !mounted) return;
    _warningShowing = true;
    final allowedWarnings = _maxViolations - 1;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        _openDialogContexts.add(ctx);
        return AlertDialog(
          title: Text(
            'Warning $count of $allowedWarnings: Stay on the Exam Screen',
            style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
          ),
          content: Text(
            count >= allowedWarnings
                ? 'You left the exam screen. This is your final warning. If you leave one more time, your exam will be submitted automatically.'
                : 'You left the exam screen (switched apps or windows). Do not leave this screen. After 2 warnings, a 3rd violation will submit your exam automatically.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                _openDialogContexts.remove(ctx);
                Navigator.of(ctx).pop();
              },
              child: const Text('I Understand — Return to Exam'),
            ),
          ],
        );
      },
    );
    _warningShowing = false;
    _isAway = false;
  }

  Future<void> _syncWithServer() async {
    if (_isSubmitting) return;
    try {
      final data = await widget.portal.getExamStatus();
      if (data['status'] == 'submitted') {
        _isSubmitting = true;
        _closeAnyOpenDialog();
        return;
      }
      if (data['remaining_seconds'] is int) {
        final rem = data['remaining_seconds'] as int;
        _targetEnd = DateTime.now().add(Duration(seconds: rem));
        if (mounted) setState(() => _remainingSeconds = rem);
      }
      if (data['violation_count'] is int && mounted) {
        setState(() => _violationCount = data['violation_count'] as int);
      }
    } catch (_) {}
  }

  Future<void> _selectOption(int questionId, String optionKey) async {
    if (_isSubmitting) return;
    setState(() {
      _questions = _questions
          .map((q) => q['question_id'] == questionId ? {...q, 'selected_option': optionKey} : q)
          .toList();
      _saveStatus[questionId] = 'Saving...';
    });

    try {
      final res = await widget.portal.saveAnswer(questionId, optionKey);
      if (res['ok'] == true && mounted) {
        setState(() => _saveStatus[questionId] = 'Saved');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saveStatus[questionId] = 'Save failed - retry');
      }
    }
  }

  Future<void> _confirmSubmit() async {
    final answered = _questions.where((q) => q['selected_option'] != null).length;
    final skipped = _totalQuestions - answered;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        _openDialogContexts.add(ctx);
        return AlertDialog(
          title: const Text('Submit Exam?'),
          content: Text(
            skipped > 0
                ? 'You have answered $answered of $_totalQuestions questions ($skipped unanswered). Once submitted, you cannot change your answers.'
                : 'You have answered all $_totalQuestions questions. Once submitted, you cannot change your answers.',
          ),
          actions: [
            OutlinedButton(
              onPressed: () {
                _openDialogContexts.remove(ctx);
                Navigator.of(ctx).pop(false);
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
              onPressed: () {
                _openDialogContexts.remove(ctx);
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Yes, Submit Exam'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await _submitExam('manual');
    }
  }

  Future<void> _submitExam(String reason) async {
    if (_isSubmitting) return;
    _closeAnyOpenDialog();
    setState(() => _isSubmitting = true);
    try {
      await widget.portal.submitExam(reason);
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Submit failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.portal.studentSession ?? {};
    final student = Map<String, dynamic>.from((session['student'] as Map?) ?? {});
    final examTitle = session['exam_name']?.toString() ??
        session['exam_title']?.toString() ??
        widget.portal.examTitle;
    final answeredCount = _questions.where((q) => q['selected_option'] != null).length;

    final Color timerBg;
    final Color timerFg;
    if (_remainingSeconds <= 60) {
      timerBg = AppColors.dangerBg;
      timerFg = AppColors.danger;
    } else if (_remainingSeconds <= 300) {
      timerBg = AppColors.warningBg;
      timerFg = AppColors.warning;
    } else {
      timerBg = AppColors.surfaceAlt;
      timerFg = AppColors.primary;
    }

    final hud = Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
        boxShadow: [BoxShadow(color: Color(0x0D0F172A), blurRadius: 6, offset: Offset(0, 2))],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final titleRow = Row(
                children: [
                  Image.asset('assets/accutai-logo.png', height: 30, fit: BoxFit.contain),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          examTitle,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          '${student['name']} (${student['student_id']})',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final pills = Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _hudPill('Time Left: ${formatMMSS(_remainingSeconds)}', timerBg, timerFg),
                  _hudPill(
                    'Answered: $answeredCount / $_totalQuestions',
                    AppColors.surfaceAlt,
                    AppColors.primary,
                  ),
                  _hudPill(
                    'Warnings: $_violationCount / ${_maxViolations - 1}',
                    _violationCount > 0 ? AppColors.dangerBg : AppColors.surfaceAlt,
                    _violationCount > 0 ? AppColors.danger : AppColors.primary,
                  ),
                ],
              );
              if (constraints.maxWidth < 720) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleRow,
                    const SizedBox(height: 8),
                    pills,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: titleRow),
                  const SizedBox(width: 12),
                  pills,
                ],
              );
            },
          ),
        ),
      ),
    );

    return ResponsiveShell(
      title: examTitle,
      hideTopbar: true,
      beforeBody: hud,
      child: Column(
        children: [
          const AlertBanner(
            'Stay on this screen. Switching apps or windows 3 times will automatically submit your exam.',
            variant: AlertVariant.warning,
          ),
          ..._questions.map((q) {
            final qid = q['question_id'] as int;
            final statusText = _saveStatus[qid] ?? 'Not answered';
            final selected = q['selected_option']?.toString();
            final options = [
              ['A', q['option_a']?.toString() ?? ''],
              ['B', q['option_b']?.toString() ?? ''],
              ['C', q['option_c']?.toString() ?? ''],
              ['D', q['option_d']?.toString() ?? ''],
            ];

            return PortalCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Question ${q['question_order']} of $_totalQuestions',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: statusText == 'Saved' ? AppColors.success : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    q['question_text']?.toString() ?? '',
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  ...options.map((opt) {
                    final key = opt[0];
                    final text = opt[1];
                    final isSelected = selected == key;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _selectOption(qid, key),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.accent.withValues(alpha: 0.08)
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSelected ? AppColors.accent : AppColors.border,
                              width: isSelected ? 1.6 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isSelected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                size: 20,
                                color: isSelected ? AppColors.accent : AppColors.muted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '$key. $text',
                                  style: TextStyle(
                                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            );
          }),
          PortalCard(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Review your answers before submitting. You cannot change answers after submission.',
                  style: TextStyle(color: AppColors.muted),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                  onPressed: _isSubmitting ? null : _confirmSubmit,
                  child: Text(_isSubmitting ? 'Submitting...' : 'Submit exam'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _hudPill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}
