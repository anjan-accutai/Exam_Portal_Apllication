import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../services/excel_helper.dart';
import '../../services/file_saver.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/ui_kit.dart';

class AdminQuestionsTab extends StatefulWidget {
  final PortalService portal;

  const AdminQuestionsTab({super.key, required this.portal});

  @override
  State<AdminQuestionsTab> createState() => _AdminQuestionsTabState();
}

class _AdminQuestionsTabState extends State<AdminQuestionsTab> {
  List<Map<String, dynamic>> _questions = [];
  int _activeCount = 0;
  String _classFilter = 'ALL';
  String _boardFilter = 'ALL';
  String _chapterFilter = 'ALL';
  String _subTopicFilter = 'ALL';
  bool _replaceExisting = false;
  bool _loading = true;
  bool _uploading = false;
  String _error = '';
  String _msg = '';
  List<String> _skippedRowsReport = [];

  @override
  void initState() {
    super.initState();
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    setState(() {
      _loading = _questions.isEmpty;
      _error = '';
    });
    try {
      final res = await widget.portal.listQuestions();
      final list = (res['questions'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (mounted) {
        setState(() {
          _questions = list;
          _activeCount = res['active_count'] as int? ?? 0;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _downloadTemplate() async {
    try {
      final bytes = ExcelHelper.generateTemplateBytes();
      await FileSaver.saveAndOpen(bytes, 'question_template.xlsx');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _pickAndUploadExcel() async {
    setState(() {
      _error = '';
      _msg = '';
      _skippedRowsReport = [];
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xlsm'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;

      final file = picked.files.first;
      final bytes = await FileSaver.readPickedBytes(file);
      if (!mounted) return;
      if (bytes == null) {
        setState(() => _error = 'Could not read selected Excel file.');
        return;
      }

      setState(() => _uploading = true);
      final parsed = ExcelHelper.parseQuestionsExcel(bytes);
      final res = await widget.portal.uploadQuestions(
        parsed.questions,
        replaceExisting: _replaceExisting,
      );
      if (!mounted) return;
      final skipped = parsed.skippedRows;
      setState(() {
        _skippedRowsReport = skipped;
        _msg = skipped.isNotEmpty
            ? 'Uploaded ${res['imported_count']} valid question(s). ${skipped.length} invalid row(s) were rejected and NOT inserted (see details below).'
            : 'Uploaded all ${res['imported_count']} question(s) from Excel.';
      });
      await _loadQuestions();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Question Bank?'),
        content: const Text('Delete all unused questions and deactivate referenced ones?'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final res = await widget.portal.clearQuestions();
      if (!mounted) return;
      final deact = res['deactivated_referenced'] as int? ?? 0;
      setState(() {
        _skippedRowsReport = [];
        _msg = deact > 0
            ? 'Deleted ${res['deleted']} unused questions and deactivated $deact referenced questions.'
            : 'Deleted all ${res['deleted']} question(s).';
      });
      await _loadQuestions();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _deleteOne(int id) async {
    try {
      await widget.portal.deleteQuestion(id);
      if (!mounted) return;
      setState(() => _msg = 'Question deleted.');
      await _loadQuestions();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _editQuestion(Map<String, dynamic> q) async {
    final clsCtrl = TextEditingController(text: q['class_name']?.toString() ?? '');
    final brdCtrl = TextEditingController(text: q['board']?.toString() ?? '');
    final chCtrl = TextEditingController(text: q['chapter']?.toString() ?? '');
    final subCtrl = TextEditingController(text: q['sub_topic']?.toString() ?? '');
    final qCtrl = TextEditingController(text: q['question_text']?.toString() ?? '');
    final aCtrl = TextEditingController(text: q['option_a']?.toString() ?? '');
    final bCtrl = TextEditingController(text: q['option_b']?.toString() ?? '');
    final cCtrl = TextEditingController(text: q['option_c']?.toString() ?? '');
    final dCtrl = TextEditingController(text: q['option_d']?.toString() ?? '');
    var correct = q['correct_option']?.toString() ?? 'A';
    var isActive = q['is_active'] == true;
    var saving = false;
    var err = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Edit Question'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (err.isNotEmpty) AlertBanner(err, variant: AlertVariant.danger),
                  TextField(controller: clsCtrl, decoration: const InputDecoration(labelText: 'Class')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: brdCtrl,
                    decoration: const InputDecoration(labelText: 'Board (e.g., ICSE, CBSE)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: chCtrl, decoration: const InputDecoration(labelText: 'Chapter')),
                  const SizedBox(height: 8),
                  TextField(controller: subCtrl, decoration: const InputDecoration(labelText: 'Sub Topic')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: qCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Question'),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: aCtrl, decoration: const InputDecoration(labelText: 'Option A')),
                  const SizedBox(height: 8),
                  TextField(controller: bCtrl, decoration: const InputDecoration(labelText: 'Option B')),
                  const SizedBox(height: 8),
                  TextField(controller: cCtrl, decoration: const InputDecoration(labelText: 'Option C')),
                  const SizedBox(height: 8),
                  TextField(controller: dCtrl, decoration: const InputDecoration(labelText: 'Option D')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: correct,
                    decoration: const InputDecoration(labelText: 'Correct Answer'),
                    items: ['A', 'B', 'C', 'D']
                        .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                        .toList(),
                    onChanged: (v) => setDlg(() => correct = v ?? 'A'),
                  ),
                  CheckboxListTile(
                    title: const Text('Active'),
                    value: isActive,
                    onChanged: (v) => setDlg(() => isActive = v ?? true),
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDlg(() {
                        saving = true;
                        err = '';
                      });
                      try {
                        await widget.portal.updateQuestion(q['id'] as int, {
                          'class_name': clsCtrl.text,
                          'board': brdCtrl.text,
                          'chapter': chCtrl.text,
                          'sub_topic': subCtrl.text,
                          'question_text': qCtrl.text,
                          'option_a': aCtrl.text,
                          'option_b': bCtrl.text,
                          'option_c': cCtrl.text,
                          'option_d': dCtrl.text,
                          'correct_option': correct,
                          'is_active': isActive,
                        });
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) setState(() => _msg = 'Question updated.');
                        await _loadQuestions();
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlg(() {
                            err = e.toString();
                            saving = false;
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );

    clsCtrl.dispose();
    brdCtrl.dispose();
    chCtrl.dispose();
    subCtrl.dispose();
    qCtrl.dispose();
    aCtrl.dispose();
    bCtrl.dispose();
    cCtrl.dispose();
    dCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final classOptions = extractSortedClasses(_questions);
    final boardOptions = extractSortedClasses(
      _questions.where((q) => _classFilter == 'ALL' || q['class_name'] == _classFilter),
      (q) => q['board']?.toString() ?? '',
    );
    final chapterOptions = extractSortedClasses(
      _questions.where((q) =>
          (_classFilter == 'ALL' || q['class_name'] == _classFilter) &&
          (_boardFilter == 'ALL' || q['board'] == _boardFilter)),
      (q) => q['chapter']?.toString() ?? '',
    );
    final subOptions = extractSortedClasses(
      _questions.where((q) =>
          (_classFilter == 'ALL' || q['class_name'] == _classFilter) &&
          (_boardFilter == 'ALL' || q['board'] == _boardFilter) &&
          (_chapterFilter == 'ALL' || q['chapter'] == _chapterFilter)),
      (q) => q['sub_topic']?.toString() ?? '',
    );

    final filtered = _questions.where((q) {
      if (_classFilter != 'ALL' && q['class_name'] != _classFilter) return false;
      if (_boardFilter != 'ALL' && q['board'] != _boardFilter) return false;
      if (_chapterFilter != 'ALL' && q['chapter'] != _chapterFilter) return false;
      if (_subTopicFilter != 'ALL' && q['sub_topic'] != _subTopicFilter) return false;
      return true;
    }).toList();

    return Column(
      children: [
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Question Bank (Excel Upload)', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                'Active Questions: $_activeCount · Total Rows: ${_questions.length}. Required 10 columns: Class, Board, Chapter, Sub Topic, Question, Option A-D, Correct Answer.',
                style: const TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
              if (_msg.isNotEmpty) AlertBanner(_msg, variant: AlertVariant.success),
              if (_skippedRowsReport.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Rows Not Inserted / Rejected (${_skippedRowsReport.length}):',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.warning,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: _skippedRowsReport
                                .map(
                                  (r) => Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Text(
                                      '• $r',
                                      style: const TextStyle(fontSize: 13, color: AppColors.warning),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _downloadTemplate,
                    icon: const Icon(Icons.table_view_outlined, size: 18),
                    label: const Text('Download Excel Template'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _uploading ? null : _pickAndUploadExcel,
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: Text(_uploading ? 'Uploading...' : 'Select & Upload .xlsx'),
                  ),
                  OutlinedButton(
                    onPressed: _clearAll,
                    child: const Text('Clear Bank', style: TextStyle(color: AppColors.danger)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                value: _replaceExisting,
                onChanged: (v) => setState(() => _replaceExisting = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Replace existing questions (deactivates old questions used in past attempts)',
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Questions (${filtered.length})', style: Theme.of(context).textTheme.titleLarge),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SizedBox(
                        width: 145,
                        child: DropdownButtonFormField<String>(
                          value: classOptions.contains(_classFilter) ? _classFilter : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Class'),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Classes', overflow: TextOverflow.ellipsis)),
                            ...classOptions.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                          ],
                          onChanged: (v) => setState(() {
                            _classFilter = v ?? 'ALL';
                            _boardFilter = 'ALL';
                            _chapterFilter = 'ALL';
                            _subTopicFilter = 'ALL';
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 145,
                        child: DropdownButtonFormField<String>(
                          value: boardOptions.contains(_boardFilter) ? _boardFilter : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Board'),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Boards', overflow: TextOverflow.ellipsis)),
                            ...boardOptions.map((b) => DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis))),
                          ],
                          onChanged: (v) => setState(() {
                            _boardFilter = v ?? 'ALL';
                            _chapterFilter = 'ALL';
                            _subTopicFilter = 'ALL';
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: DropdownButtonFormField<String>(
                          value: chapterOptions.contains(_chapterFilter) ? _chapterFilter : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Chapter'),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Chapters', overflow: TextOverflow.ellipsis)),
                            ...chapterOptions.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                          ],
                          onChanged: (v) => setState(() {
                            _chapterFilter = v ?? 'ALL';
                            _subTopicFilter = 'ALL';
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: DropdownButtonFormField<String>(
                          value: subOptions.contains(_subTopicFilter) ? _subTopicFilter : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Sub Topic'),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Sub-Topics', overflow: TextOverflow.ellipsis)),
                            ...subOptions.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                          ],
                          onChanged: (v) => setState(() => _subTopicFilter = v ?? 'ALL'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (filtered.isEmpty)
                const Text('No questions found.', style: TextStyle(color: AppColors.muted))
              else
                ...filtered.take(100).toList().asMap().entries.map((entry) {
                  final idx = entry.key + 1;
                  final q = entry.value;
                  final boardLabel = (q['board']?.toString() ?? '').trim();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '#$idx · ${q['class_name']}${boardLabel.isNotEmpty ? ' · $boardLabel' : ''} · ${q['chapter']} · ${q['sub_topic']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                StatusBadge(
                                  'Ans: ${q['correct_option']}',
                                  variant: BadgeVariant.success,
                                ),
                                if (q['is_active'] != true)
                                  const StatusBadge('Inactive', variant: BadgeVariant.neutral),
                                OutlinedButton(
                                  onPressed: () => _editQuestion(q),
                                  child: const Text('Edit'),
                                ),
                                OutlinedButton(
                                  onPressed: () => _deleteOne(q['id'] as int),
                                  child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${q['question_text']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'A. ${q['option_a']}  |  B. ${q['option_b']}  |  C. ${q['option_c']}  |  D. ${q['option_d']}',
                          style: const TextStyle(fontSize: 13, color: AppColors.muted),
                        ),
                      ],
                    ),
                  );
                }),
              if (filtered.length > 100)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Showing first 100 of ${filtered.length} matching questions. Narrow filters above to view specific chapters/topics.',
                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
